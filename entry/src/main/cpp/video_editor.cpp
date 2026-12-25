#include "napi/native_api.h"
#include <hilog/log.h>
#include <multimedia/player_framework/native_avsource.h>
#include <multimedia/player_framework/native_avdemuxer.h>
#include <multimedia/player_framework/native_avmuxer.h>
#include <multimedia/player_framework/native_avbuffer.h>
#include <multimedia/player_framework/native_avformat.h>
#include <algorithm>
#include <atomic>
#include <cmath>
#include <memory>
#include <stdexcept>
#include <string>
#include <sys/stat.h>
#include <unistd.h>
#include <vector>

namespace {
std::atomic<bool> clipBusy{false};
std::atomic<bool> clipCancelled{false};
std::atomic<int> clipProgress{0};
using Source = std::unique_ptr<OH_AVSource, decltype(&OH_AVSource_Destroy)>;
using Demuxer = std::unique_ptr<OH_AVDemuxer, decltype(&OH_AVDemuxer_Destroy)>;
using Muxer = std::unique_ptr<OH_AVMuxer, decltype(&OH_AVMuxer_Destroy)>;
using Format = std::unique_ptr<OH_AVFormat, decltype(&OH_AVFormat_Destroy)>;
using Buffer = std::unique_ptr<OH_AVBuffer, decltype(&OH_AVBuffer_Destroy)>;

struct VideoJob {
    napi_async_work work = nullptr;
    napi_deferred deferred = nullptr;
    int sourceFd = -1;
    int targetFd = -1;
    bool probe = false;
    bool hasAudio = false;
    int64_t startMs = 0;
    int64_t endMs = 0;
    int64_t durationMs = 0;
    int64_t actualStartMs = 0;
    int64_t actualEndMs = 0;
    int width = 0;
    int height = 0;
    int rotation = 0;
    std::string error;
    ~VideoJob() {
        if (sourceFd >= 0) close(sourceFd);
        if (targetFd >= 0) close(targetFd);
    }
};

int32_t ResolveBufferCapacity(int32_t mediaType, OH_AVFormat *metadata) {
    int32_t maxInputSize = 0;
    if (metadata && OH_AVFormat_GetIntValue(metadata, OH_MD_KEY_MAX_INPUT_SIZE, &maxInputSize) && maxInputSize > 0) {
        int32_t padded = maxInputSize + (maxInputSize / 4);
        if (mediaType == MEDIA_TYPE_VID) {
            return std::clamp(padded, 4 * 1024 * 1024, 16 * 1024 * 1024);
        }
        return std::clamp(padded, 512 * 1024, 4 * 1024 * 1024);
    }
    return mediaType == MEDIA_TYPE_VID ? 8 * 1024 * 1024 : 1 * 1024 * 1024;
}

int32_t NormalizeRotation(int32_t rotation) {
    int32_t normalized = ((rotation % 360) + 360) % 360;
    if (normalized != 0 && normalized != 90 && normalized != 180 && normalized != 270) {
        return 0;
    }
    return normalized;
}

struct Track {
    uint32_t input;
    int32_t output = -1;
    int32_t type;
    Format format;
    Buffer buffer;
    OH_AVCodecBufferAttr sample{};
    bool ready = false;
    bool ended = false;
    Track(uint32_t index, int32_t mediaType, OH_AVFormat *metadata)
        : input(index), type(mediaType), format(metadata, OH_AVFormat_Destroy),
          buffer(OH_AVBuffer_Create(ResolveBufferCapacity(mediaType, metadata)), OH_AVBuffer_Destroy) {}
};

void Check(OH_AVErrCode result, const char *operation) {
    if (result != AV_ERR_OK) {
        throw std::runtime_error(std::string(operation) + " (" + std::to_string(result) + ")");
    }
}

void CheckCancelled() {
    if (clipCancelled.load()) throw std::runtime_error("导出已取消");
}

void ReadFrame(OH_AVDemuxer *demuxer, Track &track, int64_t minimumUs, int64_t endUs) {
    track.ready = false;
    while (!track.ended) {
        CheckCancelled();
        OH_AVErrCode readRet = OH_AVDemuxer_ReadSampleBuffer(demuxer, track.input, track.buffer.get());
        if (readRet != AV_ERR_OK) {
            Check(readRet, "读取视频帧失败");
        }
        Check(OH_AVBuffer_GetBufferAttr(track.buffer.get(), &track.sample), "读取帧信息失败");
        if ((track.sample.flags & AVCODEC_BUFFER_FLAGS_EOS) || track.sample.pts >= endUs) {
            track.ended = true;
            return;
        }
        const bool codecDataOnly = (track.sample.flags & AVCODEC_BUFFER_FLAGS_CODEC_DATA) &&
            !(track.sample.flags & AVCODEC_BUFFER_FLAGS_SYNC_FRAME);
        if (track.sample.size <= 0 || track.sample.pts < minimumUs || codecDataOnly) continue;
        track.ready = true;
        return;
    }
}

bool FindVideoSyncFrame(OH_AVDemuxer *demuxer, Track &videoTrack, int64_t minimumUs, int64_t endUs) {
    videoTrack.ended = false;
    videoTrack.ready = false;
    ReadFrame(demuxer, videoTrack, minimumUs, endUs);
    while (videoTrack.ready && !(videoTrack.sample.flags & AVCODEC_BUFFER_FLAGS_SYNC_FRAME)) {
        ReadFrame(demuxer, videoTrack, minimumUs, endUs);
    }
    return videoTrack.ready;
}

void ProcessVideo(VideoJob &job) {
    struct stat sourceStat{};
    if (fstat(job.sourceFd, &sourceStat) != 0 || sourceStat.st_size <= 0) {
        throw std::runtime_error("无法读取所选视频");
    }
    lseek(job.sourceFd, 0, SEEK_SET);
    Source source(OH_AVSource_CreateWithFD(job.sourceFd, 0, sourceStat.st_size), OH_AVSource_Destroy);
    if (!source) throw std::runtime_error("不支持的视频文件");
    Format sourceFormat(OH_AVSource_GetSourceFormat(source.get()), OH_AVFormat_Destroy);
    int32_t count = 0;
    int64_t durationUs = 0;
    if (!sourceFormat || !OH_AVFormat_GetIntValue(sourceFormat.get(), OH_MD_KEY_TRACK_COUNT, &count) ||
        !OH_AVFormat_GetLongValue(sourceFormat.get(), OH_MD_KEY_DURATION, &durationUs) || durationUs <= 0) {
        throw std::runtime_error("无法读取视频时长");
    }
    job.durationMs = durationUs / 1000;
    std::vector<Track> tracks;
    bool foundVideo = false;
    bool foundAudio = false;
    for (int32_t i = 0; i < count; ++i) {
        Format format(OH_AVSource_GetTrackFormat(source.get(), i), OH_AVFormat_Destroy);
        int32_t type = -1;
        if (!format || !OH_AVFormat_GetIntValue(format.get(), OH_MD_KEY_TRACK_TYPE, &type)) continue;
        if (type == MEDIA_TYPE_VID && !foundVideo) {
            foundVideo = true;
            OH_AVFormat_GetIntValue(format.get(), OH_MD_KEY_WIDTH, &job.width);
            OH_AVFormat_GetIntValue(format.get(), OH_MD_KEY_HEIGHT, &job.height);
            OH_AVFormat_GetIntValue(format.get(), OH_MD_KEY_ROTATION, &job.rotation);
            job.rotation = NormalizeRotation(job.rotation);
        } else if (type == MEDIA_TYPE_AUD && !foundAudio) {
            foundAudio = true;
        } else continue;
        if (!job.probe) {
            tracks.emplace_back(i, type, format.release());
            if (!tracks.back().buffer) throw std::runtime_error("视频处理内存不足");
        }
    }
    job.hasAudio = foundAudio;
    if (!foundVideo || job.width <= 0 || job.height <= 0) throw std::runtime_error("请选择包含画面的视频文件");
    if (job.probe) return;
    CheckCancelled();
    job.endMs = std::min(job.endMs, job.durationMs);
    if (job.startMs < 0 || job.endMs <= job.startMs) throw std::runtime_error("裁剪时间范围无效");
    Demuxer demuxer(OH_AVDemuxer_CreateWithSource(source.get()), OH_AVDemuxer_Destroy);
    if (!demuxer) throw std::runtime_error("无法创建视频解封装器");
    Track *videoTrack = nullptr;
    for (auto &track : tracks) {
        Check(OH_AVDemuxer_SelectTrackByID(demuxer.get(), track.input), "选择媒体轨道失败");
        if (track.type == MEDIA_TYPE_VID) videoTrack = &track;
    }
    if (!videoTrack) throw std::runtime_error("未找到有效视频轨道");

    const int64_t startUs = job.startMs * 1000;
    const int64_t endUs = job.endMs * 1000;
    bool locatedSync = false;
    if (job.startMs == 0) {
        locatedSync = FindVideoSyncFrame(demuxer.get(), *videoTrack, 0, endUs);
        if (!locatedSync && OH_AVDemuxer_SeekToTime(demuxer.get(), 0, SEEK_MODE_PREVIOUS_SYNC) == AV_ERR_OK) {
            locatedSync = FindVideoSyncFrame(demuxer.get(), *videoTrack, 0, endUs);
        }
    } else {
        if (OH_AVDemuxer_SeekToTime(demuxer.get(), job.startMs, SEEK_MODE_NEXT_SYNC) == AV_ERR_OK) {
            locatedSync = FindVideoSyncFrame(demuxer.get(), *videoTrack, startUs, endUs);
        }
        // If no keyframe exists inside [startMs, endMs), fall back to the preceding
        // keyframe so short clips or clips near the end of long-GOP videos still export.
        if (!locatedSync && OH_AVDemuxer_SeekToTime(demuxer.get(), job.startMs, SEEK_MODE_PREVIOUS_SYNC) == AV_ERR_OK) {
            locatedSync = FindVideoSyncFrame(demuxer.get(), *videoTrack, 0, endUs);
        }
    }
    if (!locatedSync || !videoTrack->ready) {
        throw std::runtime_error("所选区间内没有完整关键帧，请扩大裁剪范围");
    }

    const int64_t baseUs = videoTrack->sample.pts;
    OH_LOG_Print(LOG_APP, LOG_INFO, 0xF1C1, "VideoEditor",
        "Clip sync frame found: pts=%{public}lld flags=0x%{public}x size=%{public}d startMs=%{public}lld endMs=%{public}lld",
        static_cast<long long>(videoTrack->sample.pts), videoTrack->sample.flags, videoTrack->sample.size,
        static_cast<long long>(job.startMs), static_cast<long long>(job.endMs));
    job.actualStartMs = std::max<int64_t>(0, baseUs / 1000);
    job.actualEndMs = std::max(job.actualStartMs, job.endMs);
    const int64_t clipDurationUs = std::max<int64_t>(1000, endUs - baseUs);

    lseek(job.targetFd, 0, SEEK_SET);
    Muxer muxer(OH_AVMuxer_Create(job.targetFd, AV_OUTPUT_FORMAT_MPEG_4), OH_AVMuxer_Destroy);
    if (!muxer) throw std::runtime_error("无法创建 MP4 导出文件");
    Check(OH_AVMuxer_SetRotation(muxer.get(), job.rotation), "设置视频方向失败");
    for (auto &track : tracks) {
        OH_AVFormat_SetLongValue(track.format.get(), OH_MD_KEY_DURATION, clipDurationUs);
        OH_AVErrCode addRet = OH_AVMuxer_AddTrack(muxer.get(), &track.output, track.format.get());
        if (addRet != AV_ERR_OK) {
            if (track.type == MEDIA_TYPE_VID) {
                Check(addRet, "该视频编码暂不支持裁剪导出");
            }
            // Skip audio tracks whose codec cannot be muxed into MP4 rather than aborting video export.
            track.output = -1;
            track.ended = true;
            track.ready = false;
            job.hasAudio = false;
            continue;
        }
        if (track.type == MEDIA_TYPE_AUD) {
            ReadFrame(demuxer.get(), track, baseUs, endUs);
        }
    }
    Check(OH_AVMuxer_Start(muxer.get()), "开始封装视频失败");
    size_t videoFrames = 0;
    int lastPercent = 0;
    while (true) {
        CheckCancelled();
        Track *next = nullptr;
        for (auto &track : tracks) {
            if (track.output >= 0 && track.ready && (!next || track.sample.pts < next->sample.pts)) {
                next = &track;
            }
        }
        if (!next) break;
        OH_AVCodecBufferAttr adjusted = next->sample;
        adjusted.pts = std::max<int64_t>(0, adjusted.pts - baseUs);
        // Strip CODEC_DATA when paired with SYNC_FRAME so AVMuxer writes the IDR frame instead of treating it as extradata-only.
        adjusted.flags &= ~static_cast<uint32_t>(AVCODEC_BUFFER_FLAGS_CODEC_DATA);
        Check(OH_AVBuffer_SetBufferAttr(next->buffer.get(), &adjusted), "设置视频时间戳失败");
        Format parameters(OH_AVBuffer_GetParameter(next->buffer.get()), OH_AVFormat_Destroy);
        int64_t dts = 0;
        if (parameters && OH_AVFormat_GetLongValue(parameters.get(), OH_MD_KEY_DECODING_TIMESTAMP, &dts)) {
            OH_AVFormat_SetLongValue(parameters.get(), OH_MD_KEY_DECODING_TIMESTAMP, dts - baseUs);
            OH_AVBuffer_SetParameter(next->buffer.get(), parameters.get());
        }
        Check(OH_AVMuxer_WriteSampleBuffer(muxer.get(), next->output, next->buffer.get()), "写入裁剪视频失败");
        if (next->type == MEDIA_TYPE_VID) ++videoFrames;
        int percent = std::clamp(static_cast<int>(adjusted.pts * 100 / clipDurationUs), 0, 99);
        if (percent > lastPercent) {
            lastPercent = percent;
            clipProgress.store(percent);
        }
        ReadFrame(demuxer.get(), *next, baseUs, endUs);
    }
    if (!videoFrames) throw std::runtime_error("所选区间没有可导出的画面");
    Check(OH_AVMuxer_Stop(muxer.get()), "完成 MP4 封装失败");
    clipProgress.store(100);
}

void Execute(napi_env, void *data) {
    auto &job = *static_cast<VideoJob *>(data);
    try { ProcessVideo(job); } catch (const std::exception &error) { job.error = error.what(); }
    catch (...) { job.error = "视频处理失败"; }
}

void SetNumber(napi_env env, napi_value object, const char *name, double number) {
    napi_value value;
    napi_create_double(env, number, &value);
    napi_set_named_property(env, object, name, value);
}

void SetBool(napi_env env, napi_value object, const char *name, bool flag) {
    napi_value value;
    napi_get_boolean(env, flag, &value);
    napi_set_named_property(env, object, name, value);
}

void Complete(napi_env env, napi_status status, void *data) {
    std::unique_ptr<VideoJob> job(static_cast<VideoJob *>(data));
    if (!job->probe) clipBusy.store(false);
    if (status != napi_ok && job->error.empty()) job->error = "视频处理已中断";
    napi_value result;
    if (!job->error.empty()) {
        napi_value message;
        napi_create_string_utf8(env, job->error.c_str(), NAPI_AUTO_LENGTH, &message);
        napi_create_error(env, nullptr, message, &result);
        napi_reject_deferred(env, job->deferred, result);
    } else {
        napi_create_object(env, &result);
        SetNumber(env, result, "durationMs", job->durationMs);
        SetNumber(env, result, "width", job->width);
        SetNumber(env, result, "height", job->height);
        SetNumber(env, result, "rotation", job->rotation);
        SetNumber(env, result, "actualStartMs", job->actualStartMs);
        SetNumber(env, result, "actualEndMs", job->actualEndMs);
        SetBool(env, result, "hasAudio", job->hasAudio);
        napi_resolve_deferred(env, job->deferred, result);
    }
    napi_delete_async_work(env, job->work);
}

napi_value QueueJob(napi_env env, napi_callback_info info, bool probe) {
    size_t count = 4;
    napi_value arguments[4];
    napi_get_cb_info(env, info, &count, arguments, nullptr, nullptr);
    int32_t sourceFd = -1, targetFd = -1;
    double start = 0, end = 0;
    if (count < (probe ? 1 : 4) || napi_get_value_int32(env, arguments[0], &sourceFd) != napi_ok || sourceFd < 0 ||
        (!probe && (napi_get_value_int32(env, arguments[1], &targetFd) != napi_ok || targetFd < 0 ||
        napi_get_value_double(env, arguments[2], &start) != napi_ok || napi_get_value_double(env, arguments[3], &end) != napi_ok ||
        !std::isfinite(start) || !std::isfinite(end) || start < 0 || end <= start || end > 86400000))) {
        napi_throw_type_error(env, nullptr, "Invalid video file or trim range");
        return nullptr;
    }
    if (!probe && clipBusy.exchange(true)) {
        napi_throw_error(env, nullptr, "已有视频正在导出");
        return nullptr;
    }
    auto job = std::make_unique<VideoJob>();
    job->probe = probe;
    job->sourceFd = dup(sourceFd);
    if (!probe) {
        clipCancelled.store(false);
        clipProgress.store(0);
        job->targetFd = dup(targetFd);
        job->startMs = static_cast<int64_t>(start);
        job->endMs = static_cast<int64_t>(end);
    }
    if (job->sourceFd < 0 || (!probe && job->targetFd < 0)) {
        if (!probe) clipBusy.store(false);
        napi_throw_error(env, nullptr, "无法打开视频文件句柄");
        return nullptr;
    }
    napi_value promise, name;
    napi_create_promise(env, &job->deferred, &promise);
    napi_create_string_utf8(env, probe ? "ProbeVideo" : "ClipVideo", NAPI_AUTO_LENGTH, &name);
    if (napi_create_async_work(env, nullptr, name, Execute, Complete, job.get(), &job->work) != napi_ok ||
        napi_queue_async_work(env, job->work) != napi_ok) {
        if (job->work) napi_delete_async_work(env, job->work);
        if (!probe) clipBusy.store(false);
        napi_value message, error;
        napi_create_string_utf8(env, "无法创建视频处理任务", NAPI_AUTO_LENGTH, &message);
        napi_create_error(env, nullptr, message, &error);
        napi_reject_deferred(env, job->deferred, error);
    } else job.release();
    return promise;
}

napi_value Probe(napi_env env, napi_callback_info info) { return QueueJob(env, info, true); }
napi_value Clip(napi_env env, napi_callback_info info) { return QueueJob(env, info, false); }
napi_value Cancel(napi_env env, napi_callback_info) {
    clipCancelled.store(true);
    napi_value result;
    napi_get_undefined(env, &result);
    return result;
}
napi_value Progress(napi_env env, napi_callback_info) {
    napi_value result;
    napi_create_int32(env, clipProgress.load(), &result);
    return result;
}
napi_value Init(napi_env env, napi_value exports) {
    napi_property_descriptor descriptors[] = {
        {"probeVideo", nullptr, Probe, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"clipVideo", nullptr, Clip, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"cancelVideoClip", nullptr, Cancel, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"getVideoClipProgress", nullptr, Progress, nullptr, nullptr, nullptr, napi_default, nullptr}
    };
    napi_define_properties(env, exports, sizeof(descriptors) / sizeof(descriptors[0]), descriptors);
    return exports;
}
napi_module module = {1, 0, nullptr, Init, "video_editor", nullptr, {0}};
}

extern "C" __attribute__((constructor)) void RegisterVideoEditor() { napi_module_register(&module); }
