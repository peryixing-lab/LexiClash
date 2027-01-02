// Foreground observations from the existing /connections poll. Keep counters in
// bytes, with time in milliseconds. No host names or per-flow data are retained.
export interface TrafficPoint {
  startAt: number;
  endAt: number;
  upload: number;
  download: number;
  uploadSpeed: number;
  downloadSpeed: number;
  connections: number;
}

export interface TrafficFrame {
  firstAt: number;
  lastAt: number;
  totalUpload: number;
  totalDownload: number;
  points: TrafficPoint[];
}

export interface TrafficReading {
  newSession: boolean;
  elapsedMs: number;
  uploadSpeed: number;
  downloadSpeed: number;
}

export interface TrafficWindow {
  from: number;
  to: number;
  coveredMs: number;
  upload: number;
  download: number;
  uploadPeak: number;
  downloadPeak: number;
  uploadAverage: number;
  downloadAverage: number;
  connectionPeak: number;
  points: TrafficPoint[];
}

export class TrafficHistory {
  static readonly RETENTION_MS: number = 15 * 60000;
  static readonly CAPACITY: number = 1200;
  static readonly MAX_INTERVAL_MS: number = 10000;
  private points: TrafficPoint[] = [];
  private session: string = '';
  private firstAt: number = 0;
  private lastAt: number = 0;
  private lastUpload: number = 0;
  private lastDownload: number = 0;
  private interrupted: boolean = true;
  revision: number = 0;

  isSession(session: string): boolean {
    return session === this.session;
  }

  get totalUpload(): number { return this.lastUpload; }
  get totalDownload(): number { return this.lastDownload; }

  reset(session: string): void {
    this.session = session;
    this.points = [];
    this.firstAt = 0;
    this.lastAt = 0;
    this.lastUpload = 0;
    this.lastDownload = 0;
    this.interrupted = true;
    this.revision++;
  }

  // Always start a new baseline on resume, even after a short background stay.
  interrupt(): void {
    this.interrupted = true;
  }

  record(session: string, at: number, up: number, down: number, connections: number): TrafficReading {
    const changed: boolean = !this.isSession(session);
    if (changed) { this.reset(session); }
    const result: TrafficReading = { newSession: changed, elapsedMs: 0, uploadSpeed: 0, downloadSpeed: 0 };
    if (!Number.isSafeInteger(at) || at <= 0 || !Number.isSafeInteger(up) || !Number.isSafeInteger(down) ||
      up < 0 || down < 0) {
      this.interrupt();
      return result;
    }
    // A backwards wall-clock adjustment makes old plot coordinates ambiguous.
    if (at < this.lastAt) { this.reset(session); }
    if (!this.firstAt) { this.firstAt = at; }
    const elapsed: number = at - this.lastAt;
    if (!this.interrupted && elapsed > 0 && elapsed < TrafficHistory.MAX_INTERVAL_MS &&
      up >= this.lastUpload && down >= this.lastDownload) {
      result.elapsedMs = elapsed;
      result.uploadSpeed = Math.round((up - this.lastUpload) * 1000 / elapsed);
      result.downloadSpeed = Math.round((down - this.lastDownload) * 1000 / elapsed);
      this.points.push({
        startAt: this.lastAt, endAt: at, upload: up - this.lastUpload, download: down - this.lastDownload,
        uploadSpeed: result.uploadSpeed, downloadSpeed: result.downloadSpeed,
        connections: Math.max(0, Math.floor(connections))
      });
    }
    this.lastAt = at;
    this.lastUpload = up;
    this.lastDownload = down;
    this.interrupted = false;
    const cutoff: number = at - TrafficHistory.RETENTION_MS;
    while (this.points.length && (this.points.length > TrafficHistory.CAPACITY || this.points[0].endAt <= cutoff)) {
      this.points.shift();
    }
    this.revision++;
    return result;
  }

  // Points are immutable after insertion. Copy the index only when a detail view requests data.
  capture(): TrafficFrame {
    return {
      firstAt: this.firstAt, lastAt: this.lastAt, totalUpload: this.lastUpload,
      totalDownload: this.lastDownload, points: this.points.slice()
    };
  }

  static window(frame: TrafficFrame, minutes: number): TrafficWindow {
    const span: number = Math.min(TrafficHistory.RETENTION_MS, Math.max(1, minutes) * 60000);
    const from: number = Math.max(frame.firstAt, frame.lastAt - span);
    const stats: TrafficWindow = {
      from: from, to: frame.lastAt, coveredMs: 0, upload: 0, download: 0,
      uploadPeak: 0, downloadPeak: 0, uploadAverage: 0, downloadAverage: 0,
      connectionPeak: 0, points: []
    };
    for (const point of frame.points) {
      // Count only complete intervals. We cannot know which bytes in an interval
      // straddling the left boundary arrived inside the selected window.
      if (point.startAt < from) { continue; }
      stats.points.push(point);
      stats.coveredMs += point.endAt - point.startAt;
      stats.upload += point.upload;
      stats.download += point.download;
      stats.uploadPeak = Math.max(stats.uploadPeak, point.uploadSpeed);
      stats.downloadPeak = Math.max(stats.downloadPeak, point.downloadSpeed);
      stats.connectionPeak = Math.max(stats.connectionPeak, point.connections);
    }
    if (stats.coveredMs > 0) {
      stats.uploadAverage = Math.round(stats.upload * 1000 / stats.coveredMs);
      stats.downloadAverage = Math.round(stats.download * 1000 / stats.coveredMs);
    }
    return stats;
  }

  // A touch inside a missing interval must not select a distant sample.
  static indexAt(stats: TrafficWindow, fraction: number): number {
    if (!(fraction >= 0 && fraction <= 1) || stats.to <= stats.from) { return -1; }
    const time: number = stats.from + fraction * (stats.to - stats.from);
    let left: number = 0;
    let right: number = stats.points.length - 1;
    while (left <= right) {
      const mid: number = Math.floor((left + right) / 2);
      const point: TrafficPoint = stats.points[mid];
      if (time < point.startAt) { right = mid - 1; }
      else if (time > point.endAt) { left = mid + 1; }
      else { return mid; }
    }
    return -1;
  }
}
