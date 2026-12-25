export type LexiVideoQuality = 'original' | '1080p' | '720p';
export type LexiVideoExportPhase = 'idle' | 'preparing' | 'trimming' | 'encoding' | 'completed' | 'cancelled' | 'failed';

export interface LexiVideoSource {
  uri: string;
  name: string;
  durationMs: number;
  width: number;
  height: number;
  rotation: number;
  hasAudio?: boolean;
}

export interface LexiVideoExportOptions {
  startMs: number;
  endMs: number;
  quality: LexiVideoQuality;
  background: boolean;
}

export interface LexiVideoDimensions {
  width: number;
  height: number;
}

export interface LexiVideoExportSnapshot {
  phase: LexiVideoExportPhase;
  progress: number;
  message: string;
  outputUri: string;
  outputPath: string;
  outputBytes: number;
  actualStartMs: number;
  actualEndMs: number;
  background: boolean;
  outputWidth?: number;
  outputHeight?: number;
  outputDurationMs?: number;
  remuxOnly?: boolean;
}

export class VideoEditingModel {
  static emptySource(): LexiVideoSource {
    return { uri: '', name: '', durationMs: 0, width: 0, height: 0, rotation: 0, hasAudio: true };
  }

  static idle(): LexiVideoExportSnapshot {
    return { phase: 'idle', progress: 0, message: '选择视频，制作你的片段', outputUri: '', outputPath: '',
      outputBytes: 0, actualStartMs: 0, actualEndMs: 0, background: false, outputWidth: 0, outputHeight: 0,
      outputDurationMs: 0, remuxOnly: false };
  }

  static busy(phase: LexiVideoExportPhase): boolean {
    return phase === 'preparing' || phase === 'trimming' || phase === 'encoding';
  }

  static validate(source: LexiVideoSource, options: LexiVideoExportOptions): string {
    if (source.uri.length === 0 || !Number.isFinite(source.durationMs) || source.durationMs <= 0) {
      return '请先选择可读取的视频';
    }
    if (source.width < 240 || source.height < 240) { return '视频宽高均需至少 240 像素'; }
    if (!Number.isFinite(options.startMs) || !Number.isFinite(options.endMs) ||
      options.startMs < 0 || options.endMs > source.durationMs || options.endMs - options.startMs < 1000) {
      return '请选择至少 1 秒、且不超出原视频的裁剪范围';
    }
    if (options.endMs > 86400000) { return '暂不支持超过 24 小时的视频'; }
    if (options.quality !== 'original' && options.quality !== '1080p' && options.quality !== '720p') {
      return '请选择有效的导出清晰度';
    }
    return '';
  }

  static dimensions(source: LexiVideoSource, quality: LexiVideoQuality): LexiVideoDimensions {
    const longEdge: number = quality === '720p' ? 1280 : quality === '1080p' ? 1920 : 3840;
    const scale: number = Math.min(1, longEdge / Math.max(source.width, source.height),
      3840 / source.width, 2160 / source.height);
    return { width: Math.floor(source.width * scale / 2) * 2,
      height: Math.floor(source.height * scale / 2) * 2 };
  }

  static time(milliseconds: number): string {
    const tenths: number = Math.round(Math.max(0, milliseconds) / 100);
    const minutes: number = Math.floor(tenths / 600);
    return `${minutes.toString().padStart(2, '0')}:${((tenths % 600) / 10).toFixed(1).padStart(4, '0')}`;
  }
}
