import type { CoreLogRecordItem, LogLevelKind } from './CoreProtocol';
import { LogPrivacy } from './LogPrivacy';
import { localDateTime } from '../common/LocalTime';

export type LogSource = 'app' | 'ui' | 'vpn';
export type LogSourceFilter = LogSource | 'all';
export type LogSeverity = LogLevelKind | 'event';
export type LogLevelFilter = LogSeverity | 'all';

export interface LogEntry {
  id: string;
  timestamp: number;
  timeText: string;
  level: LogSeverity;
  channel: LogSource;
  tag: string;
  sourceText: string;
  payloadText: string;
}

export interface LogGroup {
  newest: LogEntry;
  oldest: LogEntry;
  count: number;
}

export interface LogQuery {
  source: LogSourceFilter;
  level: LogLevelFilter;
  search: string;
  minutes: number;
  now: number;
}

export class LogMonitor {
  private static safe(raw: string): string {
    return LogPrivacy.sanitize(raw).replace(/[\n\r\t\u2028\u2029]+/g, ' ').trim();
  }

  static appEvents(logs: CoreLogRecordItem[]): LogEntry[] {
    return logs.map((item: CoreLogRecordItem): LogEntry => ({
      id: item.id, timestamp: item.timestamp ?? 0, timeText: item.timeText, level: item.level,
      channel: 'app', tag: LogMonitor.safe(item.tag), sourceText: LogMonitor.safe(item.sourceText),
      payloadText: LogMonitor.safe(item.payloadText)
    }));
  }

  static journal(source: 'ui' | 'vpn', lines: string[]): LogEntry[] {
    const records: LogEntry[] = [];
    for (let i: number = lines.length - 1; i >= 0; i--) {
      const line: string = LogMonitor.safe(lines[i]);
      if (!line) { continue; }
      const prefix: RegExpMatchArray | null = line.match(/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d+)?Z\s+/);
      const time: number = prefix ? Date.parse(prefix[0].trim()) : 0;
      const valid: boolean = Number.isFinite(time) && time > 0;
      const body: string = valid && prefix ? line.substring(prefix[0].length) : line;
      // Journals record lifecycle events. They contain no severity field.
      records.push({
        id: source + '_' + i + '_' + (valid ? time : 0), timestamp: valid ? time : 0,
        timeText: valid ? new Date(time).toTimeString().slice(0, 8) : '—',
        level: 'event', channel: source, tag: source === 'ui' ? 'UI' : 'VPN',
        sourceText: '', payloadText: body
      });
    }
    return records;
  }

  static merge(app: LogEntry[], ui: LogEntry[], vpn: LogEntry[]): LogEntry[] {
    return app.concat(ui, vpn).sort((a: LogEntry, b: LogEntry): number => b.timestamp - a.timestamp);
  }

  static visible(records: LogEntry[], query: LogQuery): LogEntry[] {
    const keyword: string = query.search.trim().toLowerCase();
    const cutoff: number = query.now - query.minutes * 60000;
    return records.filter((item: LogEntry): boolean => {
      if (query.source !== 'all' && item.channel !== query.source) { return false; }
      if (query.level !== 'all' && item.level !== query.level) { return false; }
      if (query.minutes > 0 && (!item.timestamp || item.timestamp < cutoff)) { return false; }
      return !keyword || item.tag.toLowerCase().includes(keyword) || item.sourceText.toLowerCase().includes(keyword) ||
        item.payloadText.toLowerCase().includes(keyword) || item.timeText.includes(keyword);
    });
  }

  // Fold only neighboring events of the same origin and severity, within one minute of the newest.
  static group(records: LogEntry[], collapse: boolean): LogGroup[] {
    const groups: LogGroup[] = [];
    for (const item of records) {
      const group: LogGroup | undefined = groups[groups.length - 1];
      const newer: LogEntry | undefined = group?.newest;
      if (collapse && newer && group && item.timestamp > 0 && newer.timestamp - item.timestamp <= 60000 &&
        newer.timestamp >= item.timestamp && item.channel === newer.channel && item.level === newer.level &&
        item.tag === newer.tag && item.sourceText === newer.sourceText && item.payloadText === newer.payloadText) {
        group.count++;
        group.oldest = item;
      } else {
        groups.push({ newest: item, oldest: item, count: 1 });
      }
    }
    return groups;
  }

  static timestamp(entry: LogEntry): string {
    return entry.timestamp > 0 ? localDateTime(entry.timestamp, true) : entry.timeText;
  }

  static line(entry: LogEntry): string {
    const source: string = entry.channel === 'app' ?
      'APP · ' + entry.tag + (entry.sourceText ? '/' + entry.sourceText : '') : entry.channel.toUpperCase();
    return '[' + LogMonitor.timestamp(entry) + '] [' + entry.level.toUpperCase() + '] [' +
      source + '] ' + entry.payloadText;
  }

  static exportText(records: LogEntry[]): string {
    const lines: string[] = records.map((entry: LogEntry): string => LogMonitor.line(entry));
    return LogPrivacy.sanitize(lines.join('\n'));
  }
}

// The live app buffer and each journal are replaced as immutable snapshots.
// Pausing the view never turns off diagnostic collection in either process.
export class LogTimeline {
  private app: LogEntry[] = [];
  private ui: LogEntry[] = [];
  private vpn: LogEntry[] = [];
  private appReference: CoreLogRecordItem[] | null = null;
  private active: LogEntry[] = [];
  private snapshot: LogEntry[] | null = null;
  private pausedAt: number = 0;

  private update(): void {
    this.active = LogMonitor.merge(this.app, this.ui, this.vpn);
  }

  syncApp(items: CoreLogRecordItem[]): void {
    if (this.appReference === items) { return; }
    this.appReference = items;
    this.app = LogMonitor.appEvents(items);
    this.update();
  }

  setJournals(ui: string[], vpn: string[]): void {
    this.ui = LogMonitor.journal('ui', ui);
    this.vpn = LogMonitor.journal('vpn', vpn);
    this.update();
  }

  pause(now: number = Date.now()): void {
    if (this.snapshot !== null) { return; }
    this.snapshot = this.active;
    this.pausedAt = now;
  }

  resume(): void {
    this.snapshot = null;
  }

  pending(): number {
    if (this.snapshot === null) { return 0; }
    const previous: LogEntry | undefined = this.snapshot.find((entry: LogEntry): boolean => entry.channel === 'app');
    if (!previous) { return this.app.length; }
    const index: number = this.app.findIndex((item: LogEntry): boolean => item.id === previous.id);
    return index >= 0 ? index : this.app.length;
  }

  now(): number {
    return this.snapshot === null ? Date.now() : this.pausedAt;
  }

  records(): LogEntry[] {
    return this.snapshot ?? this.active;
  }
}
