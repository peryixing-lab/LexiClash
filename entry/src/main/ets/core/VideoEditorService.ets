import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo as fs, fileUri, picker } from '@kit.CoreFileKit';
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

  static getInstance(): VideoEditorService { return VideoEditorService.instance; }
  getSource(): LexiVideoSource { return this.source; }
  snapshot(): LexiVideoExportSnapshot { return this.state; }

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
      actualEndMs: this.state.actualEndMs, background: this.state.background };
    this.emit();
  }

  private checkCancelled(): void {
    if (this.cancelled) { throw new Error(this.cancelReason); }
  }

  async chooseVideo(context: common.UIAbilityContext): Promise<LexiVideoSource | null> {
    if (this.running) { throw new Error('请先完成或取消当前导出'); }
    const photoPicker: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
    const result: photoAccessHelper.PhotoSelectResult = await photoPicker.select({
      MIMEType: photoAccessHelper.PhotoViewMIMETypes.VIDEO_TYPE, maxSelectNumber: 1
    });
    if (result.photoUris.length === 0) { return null; }
    return await this.openSource(result.photoUris[0], '相册视频');
  }

  async openSource(uri: string, name: string): Promise<LexiVideoSource> {
    if (this.running) { throw new Error('请先完成或取消当前导出'); }
    const file: fs.File = await fs.open(uri, fs.OpenMode.READ_ONLY);
    let metadata: LexiVideoMetadata;
    try {
      const probeTask: Promise<LexiVideoMetadata> = probeVideo(file.fd);
      metadata = await probeTask;
    } finally { await fs.close(file); }
    if (metadata.durationMs < 1000) { throw new Error('请选择至少 1 秒的视频'); }
    this.source = { uri: uri, name: name, durationMs: metadata.durationMs, width: metadata.width,
      height: metadata.height, rotation: metadata.rotation };
    this.state = VideoEditingModel.idle();
    this.emit();
    return this.source;
  }

  async openExample(context: common.UIAbilityContext): Promise<LexiVideoSource> {
    if (this.running) { throw new Error('请先完成或取消当前导出'); }
    const path: string = `${context.cacheDir}/video-demo.mp4`;
    const bytes: Uint8Array = await context.resourceManager.getRawFileContent('video_demo.mp4');
    const output: fs.File = await fs.open(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    try { await fs.write(output.fd, bytes.buffer); } finally { await fs.close(output); }
    return await this.openSource(fileUri.getUriFromPath(path), '20 秒示例视频');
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
      outputBytes: 0, actualStartMs: 0, actualEndMs: 0, background: options.background };
    this.emit();
    const directory: string = `${context.filesDir}/video-exports`;
    const identity: string = `${Date.now()}`;
    const trimmed: string = `${directory}/clip-${identity}.temporary.mp4`;
    const partial: string = `${directory}/LexiClip-${identity}.partial.mp4`;
    const output: string = `${directory}/LexiClip-${identity}.mp4`;
    let successful: boolean = false;
    try {
      if (!canIUse('SystemCapability.Multimedia.Media.AVTranscoder')) { throw new Error('当前设备不支持视频导出'); }
      if (!fs.accessSync(directory)) { fs.mkdirSync(directory, true); }
      if (options.background) {
        await this.background.start(context, (): void => { this.cancel('后台导出已被系统停止'); });
      }
      this.checkCancelled();
      this.update('trimming', 2, '正在截取片段');
      this.progressTimer = setInterval((): void => {
        if (this.state.phase === 'trimming') {
          this.update('trimming', 2 + Math.floor(getVideoClipProgress() * 0.18), '正在截取片段');
        }
      }, 250);
      const input: fs.File = await fs.open(this.source.uri, fs.OpenMode.READ_ONLY);
      let intermediate: fs.File | null = null;
      let result: LexiVideoMetadata;
      try {
        intermediate = await fs.open(trimmed, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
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
      this.update('encoding', 20, '正在编码并导出 MP4');
      await this.encode(trimmed, partial, dimensions, options.quality === '720p' ? 3000000 : 6000000);
      this.checkCancelled();
      fs.renameSync(partial, output);
      const completedFile: fs.File = await fs.open(output, fs.OpenMode.READ_ONLY);
      try {
        const verifyTask: Promise<LexiVideoMetadata> = probeVideo(completedFile.fd);
        await verifyTask;
      } finally { await fs.close(completedFile); }
      this.checkCancelled();
      const bytes: number = fs.statSync(output).size;
      if (bytes <= 0) { throw new Error('导出文件为空，请重新尝试'); }
      successful = true;
      this.state = { phase: 'completed', progress: 100, message: '片段已导出', outputPath: output,
        outputUri: fileUri.getUriFromPath(output), outputBytes: bytes, actualStartMs: result.actualStartMs,
        actualEndMs: result.actualEndMs, background: options.background };
      RuntimeDiagnostics.record(`Video export completed durationMs=${result.actualEndMs - result.actualStartMs} bytes=${bytes}`);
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

  private async encode(inputPath: string, outputPath: string, dimensions: LexiVideoDimensions, bitrate: number): Promise<void> {
    const input: fs.File = await fs.open(inputPath, fs.OpenMode.READ_ONLY);
    let output: fs.File | null = null;
    let transcoder: media.AVTranscoder | null = null;
    try {
      output = await fs.open(outputPath, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      transcoder = await media.createAVTranscoder();
      this.transcoder = transcoder;
      this.checkCancelled();
      transcoder.fdSrc = { fd: input.fd, offset: 0, length: fs.statSync(input.fd).size };
      transcoder.fdDst = output.fd;
      const config: media.AVTranscoderConfig = {
        fileFormat: media.ContainerFormatType.CFT_MPEG_4,
        videoCodec: media.CodecMimeType.VIDEO_AVC,
        audioCodec: media.CodecMimeType.AUDIO_AAC,
        audioBitrate: 128000,
        videoBitrate: bitrate,
        videoFrameWidth: dimensions.width,
        videoFrameHeight: dimensions.height
      };
      const active: media.AVTranscoder = transcoder;
      await new Promise<void>((resolve: () => void, reject: (error: Error) => void): void => {
        this.rejectEncoding = reject;
        active.on('complete', (): void => { resolve(); });
        active.on('error', (error: BusinessError): void => { reject(new Error(error.message)); });
        active.on('progressUpdate', (progress: number): void => {
          if (!this.cancelled && this.transcoder === active && this.state.phase === 'encoding') {
            this.update('encoding', Math.min(99, 20 + Math.round(progress * 0.79)), '正在编码并导出 MP4');
          }
        });
        active.prepare(config).then((): Promise<void> => {
          this.checkCancelled();
          return active.start();
        }).catch((error: Error): void => { reject(error); });
      });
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
    const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
    const destinations: string[] = await documentPicker.save({
      newFileNames: [`LexiClip-${Date.now()}.mp4`], fileSuffixChoices: ['MP4 视频|.mp4']
    });
    if (destinations.length === 0) { return false; }
    const input: fs.File = await fs.open(this.state.outputPath, fs.OpenMode.READ_ONLY);
    let output: fs.File | null = null;
    try {
      output = await fs.open(destinations[0], fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      await fs.copyFile(input.fd, output.fd);
      return true;
    } finally {
      await fs.close(input);
      if (output !== null) { await fs.close(output); }
    }
  }

  private removeFile(path: string): void {
    try { if (fs.accessSync(path)) { fs.unlinkSync(path); } } catch (_error) {}
  }

  private clearProgressTimer(): void {
    if (this.progressTimer !== -1) { clearInterval(this.progressTimer); this.progressTimer = -1; }
  }
}
