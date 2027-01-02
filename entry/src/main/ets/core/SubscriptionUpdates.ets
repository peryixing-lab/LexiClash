import type { ProfileSubscriptionModel } from './CoreProtocol';
import { ProfileSummary } from './ProfileSummary';

export type SubscriptionIssue = 'network' | 'proxy' | 'format' | 'overrides' | 'apply' | 'changed' | 'localGroup';

export interface SubscriptionFailure {
  issue: SubscriptionIssue;
  scheduled: boolean;
  time: number;
  httpStatus: number;
}

export interface SubscriptionBatch {
  total: number;
  active: number;
  updated: number;
  failed: number;
  skipped: number;
  running: boolean;
  stopped: boolean;
}

interface SubscriptionTicket {
  profile: ProfileSubscriptionModel;
  stamp: number;
  url: string;
  channel: string;
}

// Only this session's counters and error categories are retained. Never store a URL,
// HTTP response or a parser/controller error in the UI status or a persistent snapshot.
export class SubscriptionUpdates {
  private failures: Map<string, SubscriptionFailure> = new Map<string, SubscriptionFailure>();
  private batch: SubscriptionBatch | null = null;

  static due(p: ProfileSubscriptionModel, now: number): boolean {
    if (p.isUpdating || p.sourceType !== 'url' || !p.autoUpdate || !p.url.trim()) { return false; }
    const next: number = ProfileSummary.nextSync(p);
    return next > 0 && next <= now;
  }

  static describe(issue: SubscriptionIssue, en: boolean): string {
    switch (issue) {
      case 'network': return en ? 'Check the network and update channel' : '请检查网络与更新通道';
      case 'proxy': return en ? 'Proxy updates need an active VPN' : '仅代理更新需要先开启 VPN';
      case 'format': return en ? 'Unsupported or incomplete subscription' : '订阅格式不支持或内容不完整';
      case 'overrides': return en ? 'An override target was removed' : '新订阅缺少覆写使用的出站策略';
      case 'localGroup': return en ? 'A local node lost its group. Review the update first.' :
        '本地节点的策略组已变更，请先预览更新。';
      case 'changed': return en ? 'Profile changed during update' : '更新期间配置发生变化';
      case 'apply': return en ? 'Could not apply the configuration' : '配置未能生效，请检查连接和配置';
    }
  }

  get progress(): SubscriptionBatch | null { return this.batch; }

  get failedCount(): number { return this.failures.size; }

  failure(id: string): SubscriptionFailure | undefined { return this.failures.get(id); }

  record(id: string, issue: SubscriptionIssue, scheduled: boolean, status: number = 0): void {
    const httpStatus: number = Number.isInteger(status) && status >= 100 && status <= 599 ? status : 0;
    this.failures.set(id, { issue: issue, scheduled: scheduled, time: Date.now(), httpStatus: httpStatus });
  }

  forget(id: string): void { this.failures.delete(id); }

  clear(): void {
    this.batch = null;
    this.failures.clear();
  }

  dismiss(): void {
    if (!this.batch?.running) { this.batch = null; }
  }

  stop(): void {
    if (this.batch?.running) { this.batch.stopped = true; }
  }

  async run(profiles: ProfileSubscriptionModel[], retry: boolean,
    present: (profile: ProfileSubscriptionModel) => boolean,
    sync: (profile: ProfileSubscriptionModel) => Promise<string>, notify: () => void): Promise<void> {
    if (this.batch?.running) { return; }
    const tickets: SubscriptionTicket[] = [];
    for (const p of profiles) {
      if (p.sourceType === 'url' && p.url.trim() && (!retry || this.failures.has(p.id))) {
        tickets.push({ profile: p, stamp: p.lastUpdatedTimestamp ?? 0, url: p.url, channel: p.updateChannel ?? 'auto' });
      }
    }
    const batch: SubscriptionBatch = {
      total: tickets.length, active: 0, updated: 0, failed: 0, skipped: 0, running: true, stopped: false
    };
    this.batch = batch;
    let cursor: number = 0;
    const worker = async (): Promise<void> => {
      while (this.batch === batch && !batch.stopped && cursor < tickets.length) {
        const ticket: SubscriptionTicket = tickets[cursor++];
        const p: ProfileSubscriptionModel = ticket.profile;
        if (!present(p) || p.isUpdating || ticket.url !== p.url || ticket.channel !== (p.updateChannel ?? 'auto') ||
          ticket.stamp !== (p.lastUpdatedTimestamp ?? 0) || (retry && !this.failures.has(p.id))) {
          batch.skipped++;
          continue;
        }
        batch.active++;
        try {
          const error: string = await sync(p);
          if (!present(p)) { batch.skipped++; }
          else if (error) { batch.failed++; }
          else { batch.updated++; }
        } catch (_error) {
          if (this.batch === batch && present(p)) {
            this.record(p.id, 'network', false);
            batch.failed++;
          } else { batch.skipped++; }
        } finally {
          batch.active--;
          if (this.batch === batch) { notify(); }
        }
      }
    };
    const workers: Promise<void>[] = [];
    for (let i: number = 0; i < Math.min(3, tickets.length); i++) { workers.push(worker()); }
    await Promise.all(workers);
    if (this.batch !== batch) { return; }
    batch.skipped += tickets.length - cursor;
    batch.running = false;
    notify();
  }
}
