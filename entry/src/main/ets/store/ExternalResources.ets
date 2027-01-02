import { taskpool } from '@kit.ArkTS';
import type { ExternalResourceItem } from '../core/CoreProtocol';
import { GeoDataAssets, LexiGeoAssetInfo } from '../core/GeoDataAssets';
import { ProviderCategory, ProviderReport } from '../core/ProviderCatalog';
import { VpnRuntimeManager } from '../core/VpnRuntimeManager';

@Concurrent
function inspectDatabases(dir: string): LexiGeoAssetInfo[] {
  return GeoDataAssets.inspectLocalAssets(dir);
}

async function localResources(dir: string): Promise<ExternalResourceItem[]> {
  let local: LexiGeoAssetInfo[] = [];
  if (dir.length) {
    try { local = await taskpool.execute(inspectDatabases, dir) as LexiGeoAssetInfo[]; }
    catch (_error) { local = GeoDataAssets.inspectLocalAssets(dir); }
  }
  return local.map((geo: LexiGeoAssetInfo): ExternalResourceItem => {
    return {
      id: geo.id, name: geo.name, category: 'GeoData',
      vehicleType: geo.exists ? 'File' : 'Inline',
      behaviorText: geo.valid ? '已校验' : (geo.exists ? '校验异常' : '离线内置'),
      entriesCount: 0, sizeText: geo.sizeText, updatedAtText: geo.updatedAtText,
      url: geo.downloadUrl, isUpdating: false
    };
  });
}

interface ResourceOperation {
  category: string;
  checking: boolean;
}

export class ExternalResources {
  items: ExternalResourceItem[] = [];
  unavailable: ProviderCategory[] = [];
  revision: number = 0;
  private scope: string = '';
  private pending: Map<string, ResourceOperation> = new Map<string, ResourceOperation>();
  private request: number = 0;
  private vpn: VpnRuntimeManager;
  private current: () => string;
  private changed: () => void;

  constructor(vpn: VpnRuntimeManager, current: () => string, changed: () => void) {
    this.vpn = vpn;
    this.current = current;
    this.changed = changed;
  }

  // Databases are app-wide. Providers, including pending operations, belong to a specific core and profile.
  invalidate(): void {
    this.request++;
    this.scope = '';
    this.items = this.items.filter((entry: ExternalResourceItem): boolean => entry.category === 'GeoData');
    this.unavailable = [];
    this.pending.forEach((work: ResourceOperation, id: string): void => {
      if (work.category !== 'GeoData') { this.pending.delete(id); }
    });
    this.revision++;
  }

  private publish(): void {
    for (const item of this.items) {
      const busy: ResourceOperation | undefined = this.pending.get(item.id);
      item.isUpdating = busy !== undefined && !busy.checking;
      item.checking = busy?.checking ?? false;
    }
    this.revision++;
    this.changed();
  }

  async refresh(): Promise<ExternalResourceItem[]> {
    const scope: string = this.current();
    if (this.scope !== scope) {
      this.invalidate();
      this.scope = scope;
      this.publish();
    }
    const attempt: number = ++this.request;
    const local: Promise<ExternalResourceItem[]> = localResources(this.vpn.getFilesDir());
    let report: ProviderReport = { items: [], unavailable: [] };
    if (scope.length) { report = await this.vpn.getProviderReport(); }
    const geo: ExternalResourceItem[] = await local;
    if (attempt !== this.request) { return this.items; }
    if (this.current() !== scope) {
      this.invalidate();
      this.items = geo;
    } else {
      // A successful empty response removes old entries. Only an unavailable endpoint may retain stale data.
      for (const item of this.items) {
        if (item.category !== 'GeoData' && report.unavailable.includes(item.category)) {
          item.stale = true;
          report.items.push(item);
        }
      }
      this.unavailable = report.unavailable;
      this.items = geo.concat(report.items);
    }
    this.publish();
    return this.items;
  }

  private active(id: string, work: ResourceOperation): boolean {
    if (this.pending.get(id) !== work) { return false; }
    if (work.category === 'GeoData') { return true; }
    if (this.scope.length && this.scope === this.current()) { return true; }
    this.invalidate();
    this.publish();
    return false;
  }

  async perform(id: string, check: boolean, port: number, english: boolean): Promise<string> {
    const item: ExternalResourceItem | undefined = this.items.find((entry: ExternalResourceItem): boolean => entry.id === id);
    const stale: string = english ? 'Resource changed. Refresh and try again.' : '资源状态已变化，请刷新后重试';
    if (!item || item.stale) { return stale; }
    if (this.pending.has(id)) { return english ? 'Already in progress' : '该资源已有任务在进行'; }
    if (check && (item.category !== 'ProxyProvider' || !item.provider?.testable)) {
      return english ? 'No health check is configured for this provider.' : '该提供方没有可用的健康检查';
    }
    if (!check && item.category !== 'GeoData' && item.vehicleType === 'Inline') {
      return english ? 'Edit this inline resource in the profile.' : '请在配置中编辑内联资源';
    }
    const work: ResourceOperation = { category: item.category, checking: check };
    this.pending.set(id, work);
    try {
      if (!this.active(id, work)) { return stale; }
      this.publish();
      if (item.category === 'GeoData') {
        const kind: 'geoip' | 'geosite' = item.id === 'geo_geoip' ? 'geoip' : 'geosite';
        await GeoDataAssets.downloadAndReplaceAsset(this.vpn.getFilesDir(), kind, item.url, port);
      } else if (check) {
        await this.vpn.checkProxyProvider(item.name);
      } else if (item.category === 'ProxyProvider') {
        await this.vpn.updateProxyProvider(item.name);
      } else {
        await this.vpn.updateRuleProvider(item.name);
      }
      if (!this.active(id, work)) { return stale; }
      await this.refresh();
      if (!this.active(id, work)) { return stale; }
      return '';
    } catch (error) {
      if (!this.active(id, work)) { return stale; }
      // A controller error may contain a subscription URL and response body.
      if (item.category === 'GeoData') {
        const message: string = error instanceof Error ? error.message : String(error);
        if (message.includes('校验失败')) {
          return english ? 'Download failed validation. The original database was kept.' : '下载内容校验失败，已保留原数据库';
        }
        return english ? 'Unable to update the database. Check the network or storage.' : '数据库更新失败，请检查网络或存储空间';
      }
      return check ? (english ? 'Check not confirmed. Refresh later.' : '未能确认检测结果，请稍后刷新') :
        (english ? 'Unable to update this provider. Refresh to verify.' : '提供方更新未确认，请刷新查看');
    } finally {
      if (this.pending.get(id) === work) {
        this.pending.delete(id);
        this.publish();
      }
    }
  }
}
