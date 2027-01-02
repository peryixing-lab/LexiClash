import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo as fs, fileUri, picker } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { media } from '@kit.MediaKit';
import { clipVideo, probeVideo, cancelVideoClip, getVideoClipProgress } from 'libvideo_editor.so';
import { LexiVideoMetadata } from '../../cpp/types/libvideo_editor/index';
import { LexiVideoSource, LexiVideoExportOptions, LexiVideoExportSnapshot, LexiVideoExportPhase,
  LexiVideoDimensions, VideoEditingModel } from './VideoEditingModel';
import { VideoExportBackground } from './VideoExportBackground';
import { RuntimeDiagnostics } from './RuntimeDiagnostics';

export class VideoEditorService {
  private static instance: VideoEditorService = new VideoEditorService();
  private source: LexiVideoSource = VideoEditingModel.emptySource();
  private state: LexiVideoExportSnapshot = VideoEditingModel.idle();
  private listeners: Set<(state: LexiVideoExportSnapshot) => void> = new Set<(state: LexiVideoExportSnapshot) => void>();
  private transcoder: media.AVTranscoder | null = null;
  private rejectEncoding: ((error: Error) => void) | null = null;
  private cancelPending: Promise<void> = Promise.resolve();
  private cancelled: boolean = false;
  private cancelReason: string = '导出已取消';
  private progressTimer: number = -1;
  private background: VideoExportBackground = new VideoExportBackground();
  private running: boolean = false;
  private lastEncodeErrorCode: number = 0;

  static getInstance(): VideoEditorService { return VideoEditorService.instance; }
  getSource(): LexiVideoSource { return this.source; }
  snapshot(): LexiVideoExportSnapshot { return this.state; }

  supportsTranscode(): boolean {
    try {
      return canIUse('SystemCapability.Multimedia.Media.Core') && canIUse('SystemCapability.Multimedia.Media.AVTranscoder');
    } catch (_error) {
      return false;
    }
  }

  private supportsRemux(): boolean {
    try {
      return canIUse('SystemCapability.Multimedia.Media.Spliter') &&
        canIUse('SystemCapability.Multimedia.Media.Muxer');
    } catch (_error) {
      return true;
    }
  }

  subscribe(listener: (state: LexiVideoExportSnapshot) => void): void {
    this.listeners.add(listener);
    listener(this.state);
  }

  unsubscribe(listener: (state: LexiVideoExportSnapshot) => void): void { this.listeners.delete(listener); }

  private emit(): void {
    this.listeners.forEach((listener: (state: LexiVideoExportSnapshot) => void): void => { listener(this.state); });
  }

  private update(phase: LexiVideoExportPhase, progress: number, message: string): void {
    this.state = { phase: phase, progress: progress, message: message, outputUri: this.state.outputUri,
      outputPath: this.state.outputPath, outputBytes: this.state.outputBytes, actualStartMs: this.state.actualStartMs,
      actualEndMs: this.state.actualEndMs, background: this.state.background, outputWidth: this.state.outputWidth,
      outputHeight: this.state.outputHeight, outputDurationMs: this.state.outputDurationMs,
      remuxOnly: this.state.remuxOnly };
    this.emit();
  }

  private checkCancelled(): void {
    if (this.cancelled) { throw new Error(this.cancelReason); }
  }

  private extractDisplayName(uri: string, fallback: string): string {
    const clean: string = uri.split('?')[0];
    const slash: number = clean.lastIndexOf('/');
    if (slash < 0 || slash === clean.length - 1) { return fallback; }
    try {
      const decoded: string = decodeURIComponent(clean.substring(slash + 1)).trim();
      return decoded.length > 0 ? decoded : fallback;
    } catch (_error) {
      return fallback;
    }
  }

  async chooseVideo(_context: common.UIAbilityContext): Promise<LexiVideoSource | null> {
    if (this.running) { throw new Error('请先完成或取消当前导出'); }
    let result: photoAccessHelper.PhotoSelectResult;
    try {
      const photoPicker: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
      result = await photoPicker.select({
        MIMEType: photoAccessHelper.PhotoViewMIMETypes.VIDEO_TYPE, maxSelectNumber: 1
      });
    } catch (error) {
      if (Number((error as BusinessError)?.code) === 13900001) { return null; }
      throw new Error((error as BusinessError).message || String(error));
    }
    if (!result || !result.photoUris || result.photoUris.length === 0) { return null; }
    const uri: string = result.photoUris[0];
    return await this.openSource(uri, this.extractDisplayName(uri, '相册视频'));
  }

  async chooseVideoFile(context: common.UIAbilityContext): Promise<LexiVideoSource | null> {
    if (this.running) { throw new Error('请先完成或取消当前导出'); }
    try {
      const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
      const uris: string[] = await documentPicker.select({
        maxSelectNumber: 1,
        fileSuffixFilters: ['视频文件 (.mp4, .mov, .mkv, .m4v)|.mp4,.mov,.mkv,.m4v']
      });
      if (!uris || uris.length === 0) { return null; }
      const uri: string = uris[0];
      return await this.openSource(uri, this.extractDisplayName(uri, '本地视频'));
    } catch (error) {
      const code: number = Number((error as BusinessError)?.code ?? 0);
      if (code === 13900001) { return null; }
      throw new Error((error as BusinessError).message || String(error));
    }
  }

  async openSource(uri: string, name: string): Promise<LexiVideoSource> {
    if (this.running) { throw new Error('请先完成或取消当前导出'); }
    let metadata: LexiVideoMetadata;
    try {
      const file: fs.File = await fs.open(uri, fs.OpenMode.READ_ONLY);
      try {
        const probeTask: Promise<LexiVideoMetadata> = probeVideo(file.fd);
        metadata = await probeTask;
      } finally { await fs.close(file); }
    } catch (error) {
      // Preserve picker cancellation codes for chooseVideoFile.
      if (Number((error as BusinessError)?.code) === 13900001) { throw error as Error; }
      throw new Error((error as BusinessError).message || String(error));
    }
    if (metadata.durationMs < 1000) { throw new Error('请选择至少 1 秒的视频'); }
    this.source = { uri: uri, name: name, durationMs: metadata.durationMs, width: metadata.width,
      height: metadata.height, rotation: metadata.rotation, hasAudio: metadata.hasAudio !== false };
    this.state = VideoEditingModel.idle();
    this.emit();
    return this.source;
  }

  async openExample(context: common.UIAbilityContext): Promise<LexiVideoSource> {
    if (this.running) { throw new Error('请先完成或取消当前导出'); }
    const path: string = `${context.cacheDir}/video-demo.mp4`;
    let opened: boolean = false;
    try {
      const bytes: Uint8Array = await context.resourceManager.getRawFileContent('video_demo.mp4');
      const output: fs.File = await fs.open(path, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      opened = true;
      try { await fs.write(output.fd, bytes.buffer); } finally { await fs.close(output); }
    } catch (error) {
      if (opened) { this.removeFile(path); }
      throw new Error('载入示例视频失败：' + ((error as BusinessError).message || String(error)));
    }
    return await this.openSource(fileUri.getUriFromPath(path), '20 秒示例视频');
  }

  // SDK 26.0.1 includes "[since 12]" in the media namespace SysCap diagnostic.
  // Check the actual Media.Core and AVImageGenerator capabilities before accessing MediaKit.
  async createThumbnail(uri: string, timeMs: number = 0): Promise<image.PixelMap | null> {
    if (uri.length === 0) { return null; }
    let file: fs.File | null = null;
    let generator: media.AVImageGenerator | null = null;
    try {
      if (!canIUse('SystemCapability.Multimedia.Media.Core') ||
        !canIUse('SystemCapability.Multimedia.Media.AVImageGenerator')) { return null; }
      file = await fs.open(uri, fs.OpenMode.READ_ONLY);
      const size: number = fs.statSync(file.fd).size;
      if (size <= 0) { return null; }
      // @SuppressWarnings syscap
      generator = await media.createAVImageGenerator();
      generator.fdSrc = { fd: file.fd, offset: 0, length: size };
      const timeUs: number = Math.max(0, Math.round(timeMs * 1000));
      const params: media.PixelMapParams = { width: 640, height: 360 };
      try {
        // @SuppressWarnings syscap
        return await generator.fetchFrameByTime(timeUs, media.AVImageQueryOptions.AV_IMAGE_QUERY_NEXT_SYNC, params);
      } catch (_firstError) {
        // @SuppressWarnings syscap
        return await generator.fetchFrameByTime(0, media.AVImageQueryOptions.AV_IMAGE_QUERY_CLOSEST_SYNC, params);
      }
    } catch (_error) {
      return null;
    } finally {
      if (generator !== null) {
        try { await generator.release(); } catch (_releaseError) {}
      }
      if (file !== null) {
        try { await fs.close(file); } catch (_closeError) {}
      }
    }
  }

  async exportVideo(context: common.UIAbilityContext, options: LexiVideoExportOptions): Promise<void> {
    if (this.running) { return; }
    const validation: string = VideoEditingModel.validate(this.source, options);
    if (validation.length > 0) { throw new Error(validation); }
    const dimensions: LexiVideoDimensions = VideoEditingModel.dimensions(this.source, options.quality);
    if (dimensions.width < 240 || dimensions.height < 240) { throw new Error('该视频比例暂不支持此清晰度，请选择高画质'); }
    this.running = true;
    this.cancelled = false;
    this.cancelReason = '导出已取消';
    this.cancelPending = Promise.resolve();
    this.state = { phase: 'preparing', progress: 0, message: '正在准备导出', outputUri: '', outputPath: '',
      outputBytes: 0, actualStartMs: 0, actualEndMs: 0, background: options.background, outputWidth: 0,
      outputHeight: 0, outputDurationMs: 0, remuxOnly: false };
    this.emit();
    const directory: string = `${context.filesDir}/video-exports`;
    const identity: string = `${Date.now()}`;
    const trimmed: string = `${directory}/clip-${identity}.temporary.mp4`;
    const partial: string = `${directory}/LexiClip-${identity}.partial.mp4`;
    const output: string = `${directory}/LexiClip-${identity}.mp4`;
    let successful: boolean = false;
    try {
      const canTranscode: boolean = this.supportsTranscode();
      if (!canTranscode && !this.supportsRemux()) { throw new Error('当前设备不支持视频导出'); }
      if (!fs.accessSync(directory)) { fs.mkdirSync(directory, true); }
      if (options.background) {
        await this.background.start(context, (): void => { this.cancel('后台导出已被系统停止'); });
      }
      this.checkCancelled();
      let remuxOnly: boolean = !canTranscode;
      const trimDestination: string = remuxOnly ? partial : trimmed;
      this.update('trimming', 2, remuxOnly ? '正在截取并封装 MP4' : '正在截取片段');
      this.progressTimer = setInterval((): void => {
        if (this.state.phase === 'trimming') {
          const factor: number = remuxOnly ? 0.92 : 0.18;
          this.update('trimming', 2 + Math.floor(getVideoClipProgress() * factor),
            remuxOnly ? '正在截取并封装 MP4' : '正在截取片段');
        }
      }, 250);
      const input: fs.File = await fs.open(this.source.uri, fs.OpenMode.READ_ONLY);
      let intermediate: fs.File | null = null;
      let result: LexiVideoMetadata;
      try {
        // OH_AVMuxer_Create requires an O_RDWR file descriptor.
        intermediate = await fs.open(trimDestination, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
        const clipTask: Promise<LexiVideoMetadata> = clipVideo(
          input.fd, intermediate.fd, Math.round(options.startMs), Math.round(options.endMs)
        );
        result = await clipTask;
      } finally {
        await fs.close(input);
        if (intermediate !== null) { await fs.close(intermediate); }
        this.clearProgressTimer();
      }
      this.checkCancelled();
      if (!remuxOnly) {
        this.update('encoding', 20, '正在编码并导出 MP4');
        const hasAudio: boolean = result.hasAudio !== false && this.source.hasAudio !== false;
        try {
          await this.encode(trimmed, partial, dimensions, options.quality === '720p' ? 3000000 : 6000000, hasAudio);
        } catch (encodeError) {
          const code: number = this.lastEncodeErrorCode !== 0
            ? this.lastEncodeErrorCode
            : Number((encodeError as BusinessError)?.code ?? 0);
          if (!this.cancelled && code === 801) {
            // Runtime reported AVTranscoder unsupported (801); publish the lossless trimmed MP4.
            this.removeFile(partial);
            fs.renameSync(trimmed, partial);
            remuxOnly = true;
            RuntimeDiagnostics.record('Video export fell back to remux-only after AVTranscoder 801');
          } else {
            throw new Error((encodeError as BusinessError).message || String(encodeError));
          }
        }
      }
      this.checkCancelled();
      fs.renameSync(partial, output);
      const completedFile: fs.File = await fs.open(output, fs.OpenMode.READ_ONLY);
      let verified: LexiVideoMetadata;
      try {
        const verifyTask: Promise<LexiVideoMetadata> = probeVideo(completedFile.fd);
        verified = await verifyTask;
      } finally { await fs.close(completedFile); }
      this.checkCancelled();
      const bytes: number = fs.statSync(output).size;
      if (bytes <= 0) { throw new Error('导出文件为空，请重新尝试'); }
      successful = true;
      const clipDurationMs: number = verified.durationMs > 0
        ? verified.durationMs
        : Math.max(0, result.actualEndMs - result.actualStartMs);
      this.state = { phase: 'completed', progress: 100, message: remuxOnly ? '片段已导出（原画直出）' : '片段已导出',
        outputPath: output, outputUri: fileUri.getUriFromPath(output), outputBytes: bytes,
        actualStartMs: result.actualStartMs, actualEndMs: result.actualEndMs, background: options.background,
        outputWidth: verified.width, outputHeight: verified.height, outputDurationMs: clipDurationMs,
        remuxOnly: remuxOnly };
      RuntimeDiagnostics.record(
        `Video export completed mode=${remuxOnly ? 'remux' : 'transcode'} durationMs=${clipDurationMs} bytes=${bytes}`
      );
    } catch (error) {
      const detail: string = this.cancelled ? this.cancelReason : ((error as BusinessError).message || String(error));
      this.update(this.cancelled ? 'cancelled' : 'failed', this.state.progress, detail);
      RuntimeDiagnostics.record(`Video export ${this.cancelled ? 'cancelled' : 'failed'}: ${detail}`);
    } finally {
      this.clearProgressTimer();
      this.removeFile(trimmed);
      this.removeFile(partial);
      if (!successful) { this.removeFile(output); }
      try { await this.background.stop(context); } catch (error) {
        RuntimeDiagnostics.record(`Video export task cleanup failed: ${String(error)}`);
      }
      this.running = false;
      this.emit();
    }
  }

  private runEncoder(active: media.AVTranscoder, config: media.AVTranscoderConfig): Promise<void> {
    return new Promise<void>((resolve: () => void, reject: (error: Error) => void): void => {
      let settled: boolean = false;
      const finishResolve = (): void => {
        if (settled) { return; }
        settled = true;
        resolve();
      };
      const finishReject = (error: Error): void => {
        if (settled) { return; }
        settled = true;
        reject(error);
      };
      this.rejectEncoding = finishReject;
      active.on('complete', (): void => { finishResolve(); });
      active.on('error', (error: BusinessError): void => {
        const code: number = Number(error?.code ?? 0);
        this.lastEncodeErrorCode = code;
        finishReject(new Error(error.message || `视频编码失败 (${code})`));
      });
      active.on('progressUpdate', (progress: number): void => {
        if (!this.cancelled && this.transcoder === active && this.state.phase === 'encoding') {
          this.update('encoding', Math.min(99, 20 + Math.round(progress * 0.79)), '正在编码并导出 MP4');
        }
      });
      active.prepare(config).then((): Promise<void> => {
        this.checkCancelled();
        return active.start();
      }).catch((error: Error): void => { finishReject(error); });
    });
  }

  private async encode(
    inputPath: string,
    outputPath: string,
    dimensions: LexiVideoDimensions,
    bitrate: number,
    hasAudio: boolean
  ): Promise<void> {
    this.lastEncodeErrorCode = 0;
    // exportVideo checks Media.Core and AVTranscoder before calling this method.
    try {
      const input: fs.File = await fs.open(inputPath, fs.OpenMode.READ_ONLY);
      let output: fs.File | null = null;
      let transcoder: media.AVTranscoder | null = null;
      try {
        // AVTranscoder fdDst requires READ_WRITE mode per MediaKit contract.
        output = await fs.open(outputPath, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
        // @SuppressWarnings syscap
        transcoder = await media.createAVTranscoder();
        this.transcoder = transcoder;
        this.checkCancelled();
        transcoder.fdSrc = { fd: input.fd, offset: 0, length: fs.statSync(input.fd).size };
        transcoder.fdDst = output.fd;
        // @SuppressWarnings syscap
        const config: media.AVTranscoderConfig = {
          fileFormat: media.ContainerFormatType.CFT_MPEG_4,
          videoCodec: media.CodecMimeType.VIDEO_AVC,
          videoBitrate: bitrate,
          videoFrameWidth: dimensions.width,
          videoFrameHeight: dimensions.height
        };
        if (hasAudio) {
          // @SuppressWarnings syscap
          config.audioCodec = media.CodecMimeType.AUDIO_AAC;
          config.audioBitrate = 128000;
        }
        await this.runEncoder(transcoder, config);
      } finally {
        this.rejectEncoding = null;
        try {
          await this.cancelPending;
          if (transcoder !== null) { await transcoder.release(); }
        } finally {
          this.transcoder = null;
          try { await fs.close(input); } finally { if (output !== null) { await fs.close(output); } }
        }
      }
    } catch (error) {
      // Keep 801 for the remux fallback, including failures during setup or release.
      if (this.lastEncodeErrorCode === 0) { this.lastEncodeErrorCode = Number((error as BusinessError)?.code ?? 0); }
      throw new Error((error as BusinessError).message || String(error));
    }
  }

  cancel(reason: string = '导出已取消'): void {
    if (!VideoEditingModel.busy(this.state.phase) || this.cancelled) { return; }
    this.cancelled = true;
    this.cancelReason = reason;
    cancelVideoClip();
    const transcoder: media.AVTranscoder | null = this.transcoder;
    const reject: ((error: Error) => void) | null = this.rejectEncoding;
    if (transcoder !== null) {
      this.cancelPending = transcoder.cancel().catch((): void => {}).then((): void => {
        if (reject !== null) { reject(new Error(reason)); }
      });
    }
  }

  onAppBackground(): void {
    if (VideoEditingModel.busy(this.state.phase) && !this.state.background) {
      this.cancel('前台导出已停止，请保持应用在前台或开启后台导出');
    }
  }

  async saveOutput(context: common.UIAbilityContext): Promise<boolean> {
    if (this.state.phase !== 'completed' || this.state.outputPath.length === 0) { return false; }
    let destinations: string[];
    try {
      const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
      destinations = await documentPicker.save({
        newFileNames: [`LexiClip-${Date.now()}.mp4`], fileSuffixChoices: ['MP4 视频|.mp4']
      });
    } catch (error) {
      const code: number = Number((error as BusinessError)?.code ?? 0);
      if (code === 13900001) { return false; }
      throw new Error((error as BusinessError).message || String(error));
    }
    if (!destinations || destinations.length === 0) { return false; }
    try {
      const input: fs.File = await fs.open(this.state.outputPath, fs.OpenMode.READ_ONLY);
      let output: fs.File | null = null;
      try {
        output = await fs.open(destinations[0], fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
        await fs.copyFile(input.fd, output.fd);
        return true;
      } finally {
        try { await fs.close(input); } finally { if (output !== null) { await fs.close(output); } }
      }
    } catch (error) {
      throw new Error('保存视频失败：' + ((error as BusinessError).message || String(error)));
    }
  }

  private removeFile(path: string): void {
    try { if (fs.accessSync(path)) { fs.unlinkSync(path); } } catch (_error) {}
  }

  private clearProgressTimer(): void {
    if (this.progressTimer !== -1) { clearInterval(this.progressTimer); this.progressTimer = -1; }
  }
}
