export interface LexiVideoMetadata {
  durationMs: number;
  width: number;
  height: number;
  rotation: number;
  actualStartMs: number;
  actualEndMs: number;
  hasAudio?: boolean;
}

export const probeVideo: (sourceFd: number) => Promise<LexiVideoMetadata>;
export const clipVideo: (sourceFd: number, destinationFd: number,
  startMs: number, endMs: number) => Promise<LexiVideoMetadata>;
export const cancelVideoClip: () => void;
export const getVideoClipProgress: () => number;
