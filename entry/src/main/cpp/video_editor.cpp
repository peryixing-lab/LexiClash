#include "napi/native_api.h"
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
    int64_t startMs = 0;
    int64_t endMs = 0;
    int64_t durationMs = 0;
    int64_t actualStartMs = 0;
    int width = 0;
    int height = 0;
    int rotation = 0;
    std::string error;
    ~VideoJob() {
        if (sourceFd >= 0) close(sourceFd);
        if (targetFd >= 0) close(targetFd);
    }
};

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
          buffer(OH_AVBuffer_Create(16 * 1024 * 1024), OH_AVBuffer_Destroy) {}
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
        Check(OH_AVDemuxer_ReadSampleBuffer(demuxer, track.input, track.buffer.get()), "读取视频帧失败");
        Check(OH_AVBuffer_GetBufferAttr(track.buffer.get(), &track.sample), "读取帧信息失败");
        if ((track.sample.flags & AVCODEC_BUFFER_FLAGS_EOS) || track.sample.pts >= endUs) {
            track.ended = true;
            return;
        }
        if (track.sample.size <= 0 || track.sample.pts < minimumUs ||
            (track.sample.flags & AVCODEC_BUFFER_FLAGS_CODEC_DATA)) continue;
        track.ready = true;
        return;
    }
}

void ProcessVideo(VideoJob &job) {
    struct stat sourceStat{};
    if (fstat(job.sourceFd, &sourceStat) != 0 || sourceStat.st_size <= 0) {
        throw std::runtime_error("无法读取所选视频");
    }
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
        } else if (type == MEDIA_TYPE_AUD && !foundAudio) {
            foundAudio = true;
        } else continue;
        if (!job.probe) {
            tracks.emplace_back(i, type, format.release());
            if (!tracks.back().buffer) throw std::runtime_error("视频处理内存不足");
        }
    }
    if (!foundVideo || job.width <= 0 || job.height <= 0) throw std::runtime_error("请选择包含画面的视频文件");
    if (job.probe) return;
    CheckCancelled();
    job.endMs = std::min(job.endMs, job.durationMs);
    if (job.startMs < 0 || job.endMs <= job.startMs) throw std::runtime_error("裁剪时间范围无效");
    Demuxer demuxer(OH_AVDemuxer_CreateWithSource(source.get()), OH_AVDemuxer_Destroy);
    if (!demuxer) throw std::runtime_error("无法创建视频解封装器");
    for (auto &track : tracks) Check(OH_AVDemuxer_SelectTrackByID(demuxer.get(), track.input), "选择媒体轨道失败");
    // Never export frames preceding the user's selected start. Compressed-video
    // cuts align to the next keyframe; the actual start is returned to the UI.
    Check(OH_AVDemuxer_SeekToTime(demuxer.get(), job.startMs, SEEK_MODE_NEXT_SYNC), "所选区间内没有关键帧，请扩大裁剪范围");
    const int64_t endUs = job.endMs * 1000;
    int64_t baseUs = -1;
    for (auto &track : tracks) {
        if (track.type != MEDIA_TYPE_VID) continue;
        ReadFrame(demuxer.get(), track, job.startMs * 1000, endUs);
        while (track.ready && !(track.sample.flags & AVCODEC_BUFFER_FLAGS_SYNC_FRAME)) {
            ReadFrame(demuxer.get(), track, job.startMs * 1000, endUs);
        }
        if (track.ready) baseUs = track.sample.pts;
    }
    if (baseUs < 0) throw std::runtime_error("所选区间内没有完整关键帧，请扩大裁剪范围");
    job.actualStartMs = baseUs / 1000;
    Muxer muxer(OH_AVMuxer_Create(job.targetFd, AV_OUTPUT_FORMAT_MPEG_4), OH_AVMuxer_Destroy);
    if (!muxer) throw std::runtime_error("无法创建 MP4 导出文件");
    Check(OH_AVMuxer_SetRotation(muxer.get(), job.rotation), "设置视频方向失败");
    for (auto &track : tracks) {
        OH_AVFormat_SetLongValue(track.format.get(), OH_MD_KEY_DURATION, endUs - baseUs);
        Check(OH_AVMuxer_AddTrack(muxer.get(), &track.output, track.format.get()), "该视频编码暂不支持裁剪导出");
        if (track.type == MEDIA_TYPE_AUD) ReadFrame(demuxer.get(), track, baseUs, endUs);
    }
    Check(OH_AVMuxer_Start(muxer.get()), "开始封装视频失败");
    size_t videoFrames = 0;
    while (true) {
        CheckCancelled();
        Track *next = nullptr;
        for (auto &track : tracks) {
            if (track.ready && (!next || track.sample.pts < next->sample.pts)) next = &track;
        }
        if (!next) break;
        OH_AVCodecBufferAttr adjusted = next->sample;
        adjusted.pts -= baseUs;
        Check(OH_AVBuffer_SetBufferAttr(next->buffer.get(), &adjusted), "设置视频时间戳失败");
        Format parameters(OH_AVBuffer_GetParameter(next->buffer.get()), OH_AVFormat_Destroy);
        int64_t dts = 0;
        if (parameters && OH_AVFormat_GetLongValue(parameters.get(), OH_MD_KEY_DECODING_TIMESTAMP, &dts)) {
            OH_AVFormat_SetLongValue(parameters.get(), OH_MD_KEY_DECODING_TIMESTAMP, dts - baseUs);
            Check(OH_AVBuffer_SetParameter(next->buffer.get(), parameters.get()), "设置解码时间戳失败");
        }
        Check(OH_AVMuxer_WriteSampleBuffer(muxer.get(), next->output, next->buffer.get()), "写入裁剪视频失败");
        if (next->type == MEDIA_TYPE_VID) ++videoFrames;
        clipProgress.store(std::clamp(static_cast<int>(adjusted.pts * 100 / (endUs - baseUs)), 0, 99));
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
        SetNumber(env, result, "actualEndMs", job->endMs);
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
