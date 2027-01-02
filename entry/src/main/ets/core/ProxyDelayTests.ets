import type { CoreController } from './CoreController';
import type { ProxyGroupItem, ProxyNodeItem } from './CoreProtocol';
import type { VpnRuntimeManager } from './VpnRuntimeManager';

export type DelaySource = 'online' | 'offline' | 'core';
export type DelayStatus = 'running' | 'finished' | 'cancelled' | 'incomplete';

export interface DelayContext {
  profileId: string;
  source: DelaySource;
  url: string;
  yaml: string;
  valid: () => boolean;
}

export interface DelaySample {
  id: number;
  at: number;
  ms: number;
}

export interface DelaySummary {
  samples: DelaySample[];
  source: DelaySource;
  successful: number;
  median: number;
  minimum: number;
  maximum: number;
}

interface DelaySeries {
  profileId: string;
  source: DelaySource;
  url: string;
  samples: DelaySample[];
}

export interface DelayProgress {
  groupId: string;
  status: DelayStatus;
  total: number;
  complete: number;
  failed: number;
  skipped: number;
}

class DelayBatch {
  group: ProxyGroupItem;
  pending: Map<string, ProxyNodeItem> = new Map<string, ProxyNodeItem>();
  progress: DelayProgress;
  failed: string[] = [];
  nativeId: string = '';
  lastNotification: number = 0;
  timer: number = -1;

  constructor(group: ProxyGroupItem) {
    this.group = group;
    this.progress = { groupId: group.id, status: 'running', total: 0, complete: 0, failed: 0, skipped: 0 };
  }
}

// Shared by individual tests and batches. History is memory-only, bounded, and isolated by
// profile and test method. Stale requests cannot release a node claimed by a newer batch.
export class ProxyDelayTests {
  private core: CoreController;
  private vpn: VpnRuntimeManager;
  private changed: () => void;
  private batches: Map<string, DelayBatch> = new Map<string, DelayBatch>();
  private series: Map<string, DelaySeries> = new Map<string, DelaySeries>();
  private sampleId: number = 0;
  private generation: number = 0;

  constructor(core: CoreController, vpn: VpnRuntimeManager, changed: () => void) {
    this.core = core;
    this.vpn = vpn;
    this.changed = changed;
  }

  private record(ctx: DelayContext, node: ProxyNodeItem, value: number): void {
    const ms: number = isFinite(value) && value > 0 ? Math.max(1, Math.round(value)) : -1;
    node.delayMs = ms;
    const key: string = JSON.stringify([ctx.profileId, node.name]);
    let series: DelaySeries | undefined = this.series.get(key);
    if (!series || series.source !== ctx.source || series.url !== ctx.url) {
      series = { profileId: ctx.profileId, source: ctx.source, url: ctx.url, samples: [] };
    }
    series.samples.push({ id: ++this.sampleId, at: Date.now(), ms: ms });
    if (series.samples.length > 12) { series.samples.shift(); }
    this.series.delete(key);
    if (this.series.size >= 2048) { this.series.delete(this.series.keys().next().value); }
    this.series.set(key, series);
  }

  history(profileId: string, name: string): DelaySummary {
    const series: DelaySeries | undefined = this.series.get(JSON.stringify([profileId, name]));
    const samples: DelaySample[] = series ? series.samples.slice() : [];
    const passed: number[] = samples.filter((item: DelaySample): boolean => item.ms > 0)
      .map((item: DelaySample): number => item.ms).sort((a: number, b: number): number => a - b);
    const mid: number = Math.floor(passed.length / 2);
    const median: number = passed.length === 0 ? 0 : (passed.length % 2 === 1 ? passed[mid] :
      Math.round((passed[mid] + passed[mid - 1]) / 2));
    return {
      samples: samples, source: series?.source ?? 'core', successful: passed.length, median: median,
      minimum: passed[0] ?? 0, maximum: passed[passed.length - 1] ?? 0
    };
  }

  forget(profileId: string, name?: string): void {
    if (name !== undefined) {
      this.series.delete(JSON.stringify([profileId, name]));
      return;
    }
    this.series.forEach((series: DelaySeries, key: string): void => {
      if (series.profileId === profileId) { this.series.delete(key); }
    });
  }

  progress(groupId: string): DelayProgress | null {
    const p: DelayProgress | undefined = this.batches.get(groupId)?.progress;
    if (!p) { return null; }
    return {
      groupId: p.groupId, status: p.status, total: p.total, complete: p.complete, failed: p.failed, skipped: p.skipped
    };
  }

  failedNames(groupId: string): string[] {
    return this.batches.get(groupId)?.failed.slice() ?? [];
  }

  dismiss(groupId: string): void {
    if (this.batches.get(groupId)?.progress.status !== 'running') { this.batches.delete(groupId); }
  }

  private async probe(ctx: DelayContext, node: ProxyNodeItem, batch?: DelayBatch): Promise<number> {
    try {
      if (ctx.source === 'online') {
        const generation: number = this.generation;
        return await this.vpn.testProxyDelay(node.name, ctx.url, batch ? 3500 : 5000, 1,
          (): boolean => generation === this.generation && ctx.valid() && (!batch || this.active(batch)));
      }
      if (ctx.source === 'offline') {
        return await this.core.testOfflineDelayNative(ctx.yaml, node.name, ctx.url);
      }
      return await this.core.testNodeDelay(node.name, node.regionCode, ctx.url, 5000);
    } catch (_error) {
      return -1;
    }
  }

  async single(ctx: DelayContext, node: ProxyNodeItem): Promise<void> {
    if (node.isTesting) { return; }
    const generation: number = this.generation;
    node.isTesting = true;
    this.changed();
    try {
      const delay: number = await this.probe(ctx, node);
      if (generation === this.generation && ctx.valid()) { this.record(ctx, node, delay); }
    } finally {
      node.isTesting = false;
      if (generation === this.generation) { this.changed(); }
    }
  }

  private active(batch: DelayBatch): boolean {
    return batch.progress.status === 'running' && this.batches.get(batch.group.id) === batch;
  }

  private finish(batch: DelayBatch, status: DelayStatus, notify: boolean): void {
    if (!this.active(batch)) { return; }
    batch.progress.status = status;
    if (batch.timer !== -1) { clearTimeout(batch.timer); batch.timer = -1; }
    if (batch.nativeId) {
      this.core.cancelOfflineDelayJobNative(batch.nativeId);
      batch.nativeId = '';
    }
    batch.pending.forEach((node: ProxyNodeItem): void => { node.isTesting = false; });
    batch.pending.clear();
    batch.group.isTestingGroup = false;
    if (notify) { this.changed(); }
  }

  cancel(groupId: string): void {
    const batch: DelayBatch | undefined = this.batches.get(groupId);
    if (batch) { this.finish(batch, 'cancelled', true); }
  }

  reset(clearHistory: boolean = false): void {
    this.generation++;
    this.batches.forEach((batch: DelayBatch): void => { this.finish(batch, 'cancelled', false); });
    this.batches.clear();
    if (clearHistory) { this.series.clear(); }
  }

  private update(batch: DelayBatch): void {
    if (!this.active(batch)) { return; }
    const elapsed: number = Date.now() - batch.lastNotification;
    if (elapsed >= 100) {
      if (batch.timer !== -1) { clearTimeout(batch.timer); batch.timer = -1; }
      batch.lastNotification = Date.now();
      this.changed();
    } else if (batch.timer === -1) {
      batch.timer = setTimeout((): void => {
        batch.timer = -1;
        if (!this.active(batch)) { return; }
        batch.lastNotification = Date.now();
        this.changed();
      }, Math.min(100, 100 - elapsed));
    }
  }

  private accept(ctx: DelayContext, batch: DelayBatch, name: string, ms: number): void {
    // Offline polling can return duplicates. Never synthesize unknown nodes from a response.
    const node: ProxyNodeItem | undefined = batch.pending.get(name);
    if (!node || !this.active(batch) || !ctx.valid()) { return; }
    batch.pending.delete(name);
    this.record(ctx, node, ms);
    node.isTesting = false;
    batch.progress.complete++;
    if (node.delayMs < 0) {
      batch.progress.failed++;
      batch.failed.push(name);
    }
    this.update(batch);
  }

  private async pollNative(ctx: DelayContext, batch: DelayBatch, names: string[]): Promise<void> {
    batch.nativeId = this.core.beginOfflineDelayJobNative(ctx.yaml, names, ctx.url);
    if (!batch.nativeId) { return; }
    // The Go job expires at ten minutes. Also bound stalled or malformed controller replies.
    const end: number = Date.now() + 605000;
    while (this.active(batch) && ctx.valid() && Date.now() < end) {
      const raw: string = this.core.pollOfflineDelayJobNative(batch.nativeId);
      const snap: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
      if (!snap || !Array.isArray(snap['results']) || typeof snap['done'] !== 'boolean') { return; }
      const results: Record<string, Object>[] = snap['results'] as Record<string, Object>[];
      for (const item of results) {
        if (!item || typeof item['name'] !== 'string') { continue; }
        this.accept(ctx, batch, String(item['name']), item['error'] ? -1 : Number(item['delay'] ?? 0));
      }
      if (snap['done'] === true) { batch.nativeId = ''; return; }
      if (batch.pending.size === 0 || !this.active(batch)) { return; }
      await new Promise<void>((resolve: () => void): void => { setTimeout(resolve, 80); });
    }
  }

  private async workers(ctx: DelayContext, batch: DelayBatch, names: string[]): Promise<void> {
    let cursor: number = 0;
    const worker = async (): Promise<void> => {
      while (this.active(batch) && ctx.valid() && cursor < names.length) {
        const name: string = names[cursor++];
        const node: ProxyNodeItem | undefined = batch.pending.get(name);
        if (!node) { continue; }
        const value: number = await this.probe(ctx, node, batch);
        this.accept(ctx, batch, name, value);
      }
    };
    const tasks: Promise<void>[] = [];
    for (let i: number = 0; i < Math.min(16, names.length); i++) { tasks.push(worker()); }
    await Promise.all(tasks);
  }

  async group(ctx: DelayContext, group: ProxyGroupItem, nodes: ProxyNodeItem[]): Promise<void> {
    if (this.batches.get(group.id)?.progress.status === 'running') { return; }
    const batch: DelayBatch = new DelayBatch(group);
    for (const node of nodes) {
      if (node.name === 'REJECT' || batch.pending.has(node.name)) { continue; }
      if (node.isTesting) { batch.progress.skipped++; continue; }
      node.isTesting = true;
      batch.pending.set(node.name, node);
    }
    const names: string[] = Array.from(batch.pending.keys());
    batch.progress.total = names.length;
    this.batches.set(group.id, batch);
    group.isTestingGroup = true;
    this.changed();
    try {
      if (names.length === 0 || !this.active(batch) || !ctx.valid()) { return; }
      if (ctx.source === 'offline') { await this.pollNative(ctx, batch, names); }
      else { await this.workers(ctx, batch, names); }
    } catch (_error) {
      // A failed batch is distinct from a completed node timeout. Keep the previous delay.
      this.finish(batch, 'incomplete', true);
    } finally {
      this.finish(batch, !ctx.valid() ? 'cancelled' : batch.pending.size > 0 ? 'incomplete' : 'finished', true);
    }
  }
}
