import { fileIo as fs } from '@kit.CoreFileKit';
import { writeTextAtomic } from './AtomicTextFile';
import { TrafficHistory } from './TrafficHistory';

export interface UsageTotals {
  upload: number;
  download: number;
}

export interface UsageDay extends UsageTotals {
  date: string;
  recorded?: boolean;
}

interface UsageFile {
  version: number;
  limitGB: number;
  days: UsageDay[];
}

export interface UsageReport {
  today: UsageDay;
  week: UsageDay[];
  month: UsageDay[];
  monthTotal: number;
  limitGB: number;
  storageIssue: boolean;
}

// The short-lived graph needs contiguous samples. Daily usage can also count an
// increase between two known counters on the same local day, even across a pause.
export class LocalUsage {
  static readonly GB: number = 1024 * 1024 * 1024;
  private static readonly KEEP: number = 31;
  private static readonly SAVE_INTERVAL: number = 60000;
  private days: Map<string, UsageDay> = new Map<string, UsageDay>();
  private today: string = '';
  private limitGB: number = 0;
  private path: string = '';
  private session: string = '';
  private previousAt: number = 0;
  private previousUp: number = 0;
  private previousDown: number = 0;
  private lastSave: number = 0;
  private dirty: boolean = false;
  private unreadable: boolean = false;
  private failed: boolean = false;
  revision: number = 0;

  private static dateKey(date: Date): string {
    const month: number = date.getMonth() + 1;
    const day: number = date.getDate();
    return date.getFullYear().toString() + (month < 10 ? '-0' : '-') + month + (day < 10 ? '-0' : '-') + day;
  }

  private static offset(key: string, days: number): string {
    const date: Date = new Date(key + 'T12:00:00');
    date.setDate(date.getDate() + days);
    return LocalUsage.dateKey(date);
  }

  static parseLimit(raw: string): number {
    const text: string = raw.trim().replace(',', '.');
    if (!/^[0-9]{1,5}(\.[0-9])?$/.test(text)) { return -1; }
    const gb: number = Number(text);
    return gb >= 0.1 && gb <= 10000 ? gb : -1;
  }

  static sum(days: UsageDay[]): UsageTotals {
    const result: UsageTotals = { upload: 0, download: 0 };
    for (const day of days) {
      result.upload += day.upload;
      result.download += day.download;
    }
    return result;
  }

  static percent(report: UsageReport): number {
    if (!report.limitGB) { return 0; }
    return Math.floor(report.monthTotal * 100 / Math.round(report.limitGB * LocalUsage.GB));
  }

  private static validBytes(n: number): boolean {
    return Number.isSafeInteger(n) && n >= 0 && n <= Number.MAX_SAFE_INTEGER / (2 * LocalUsage.KEEP);
  }

  open(filesDir: string, now: number): void {
    this.path = filesDir + '/yueying-usage.json';
    this.days.clear();
    this.today = '';
    this.session = '';
    this.limitGB = 0;
    this.dirty = false;
    this.unreadable = false;
    this.failed = false;
    this.lastSave = 0;
    try {
      if (fs.accessSync(this.path)) {
        if (fs.statSync(this.path).size > 16384) { throw new Error('Usage file too large'); }
        const data: UsageFile = JSON.parse(fs.readTextSync(this.path)) as UsageFile;
        if (data.version !== 1 || !Array.isArray(data.days) || data.days.length > LocalUsage.KEEP ||
          typeof data.limitGB !== 'number' ||
          (data.limitGB !== 0 && LocalUsage.parseLimit(String(data.limitGB)) !== data.limitGB)) {
          throw new Error('Invalid usage file');
        }
        for (const d of data.days) {
          if (typeof d.date !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(d.date) ||
            LocalUsage.offset(d.date, 0) !== d.date || this.days.has(d.date) ||
            !LocalUsage.validBytes(d.upload) || !LocalUsage.validBytes(d.download)) {
            throw new Error('Invalid usage day');
          }
          this.days.set(d.date, { date: d.date, upload: d.upload, download: d.download });
        }
        this.limitGB = data.limitGB;
      }
    } catch (_readError) {
      // Keep an unreadable or newer file intact until the user explicitly clears it.
      this.days.clear();
      this.unreadable = true;
    }
    this.rollDay(now);
  }

  rollDay(now: number): boolean {
    const next: string = LocalUsage.dateKey(new Date(now));
    if (next === this.today) { return false; }
    this.today = next;
    const oldest: string = LocalUsage.offset(next, 1 - LocalUsage.KEEP);
    for (const day of this.days.keys()) {
      if (day < oldest) { this.days.delete(day); this.dirty = true; }
    }
    this.revision++;
    this.flush(now);
    return true;
  }

  begin(session: string, now: number): void {
    if (!session || session === this.session) { return; }
    this.baseline(session, now, 0, 0);
  }

  private baseline(session: string, now: number, up: number, down: number): void {
    this.session = session;
    this.previousAt = now;
    this.previousUp = up;
    this.previousDown = down;
  }

  record(session: string, now: number, up: number, down: number): void {
    if (!session || !Number.isSafeInteger(now) || now <= 0 || now > 8640000000000000 ||
      !Number.isSafeInteger(up) || up < 0 || !Number.isSafeInteger(down) || down < 0) { return; }
    this.rollDay(now);
    const elapsed: number = now - this.previousAt;
    const deltaUp: number = up - this.previousUp;
    const deltaDown: number = down - this.previousDown;
    // Don't backfill historical counters on cold attach, or guess how a long
    // unsampled interval spanning midnight was distributed between days.
    const known: boolean = session === this.session && elapsed >= 0 && deltaUp >= 0 && deltaDown >= 0 &&
      (elapsed < TrafficHistory.MAX_INTERVAL_MS || LocalUsage.dateKey(new Date(this.previousAt)) === this.today);
    this.baseline(session, now, up, down);
    if (!known || this.unreadable) { return; }
    const existing: UsageDay | undefined = this.days.get(this.today);
    if (existing && !deltaUp && !deltaDown) { return; }
    const upload: number = (existing?.upload ?? 0) + deltaUp;
    const download: number = (existing?.download ?? 0) + deltaDown;
    if (!LocalUsage.validBytes(upload) || !LocalUsage.validBytes(download)) { return; }
    if (!existing && this.days.size >= LocalUsage.KEEP) {
      // A clock rollback can leave future days outside the current 31-day window.
      this.days.delete(Array.from(this.days.keys()).sort().pop() as string);
    }
    this.days.set(this.today, { date: this.today, upload: upload, download: download });
    this.dirty = true;
    this.revision++;
    if (!this.lastSave || now < this.lastSave || now - this.lastSave >= LocalUsage.SAVE_INTERVAL) {
      this.flush(now);
    }
  }

  private write(days: UsageDay[], limit: number, now: number): boolean {
    if (!this.path) { return false; }
    const file: UsageFile = { version: 1, limitGB: limit, days: days };
    this.lastSave = now;
    try {
      writeTextAtomic(this.path, JSON.stringify(file), fs.OpenMode.WRITE_ONLY);
      if (this.failed) { this.revision++; }
      this.failed = false;
      this.dirty = false;
      return true;
    } catch (_writeError) {
      this.failed = true;
      this.revision++;
      return false;
    }
  }

  flush(now: number): void {
    if (this.dirty && !this.unreadable) { this.write(Array.from(this.days.values()), this.limitGB, now); }
  }

  setLimit(gb: number, now: number): boolean {
    if (this.unreadable || (gb !== 0 && LocalUsage.parseLimit(String(gb)) !== gb)) { return false; }
    if (!this.write(Array.from(this.days.values()), gb, now)) { return false; }
    this.limitGB = gb;
    this.revision++;
    return true;
  }

  clear(now: number): boolean {
    if (!this.write([], this.limitGB, now)) { return false; }
    this.days.clear();
    this.unreadable = false;
    this.session = '';
    this.revision++;
    return true;
  }

  private day(key: string): UsageDay {
    const item: UsageDay | undefined = this.days.get(key);
    return { date: key, upload: item?.upload ?? 0, download: item?.download ?? 0, recorded: item !== undefined };
  }

  report(): UsageReport {
    const key: string = this.today || LocalUsage.dateKey(new Date());
    const week: UsageDay[] = [];
    for (let i: number = -6; i <= 0; i++) { week.push(this.day(LocalUsage.offset(key, i))); }
    const month: UsageDay[] = [];
    for (const date of Array.from(this.days.keys()).sort()) {
      if (date <= key && date.slice(0, 7) === key.slice(0, 7)) { month.push(this.day(date)); }
    }
    const total: UsageTotals = LocalUsage.sum(month);
    return { today: week[6], week: week, month: month, monthTotal: total.upload + total.download,
      limitGB: this.limitGB, storageIssue: this.unreadable || this.failed };
  }
}
