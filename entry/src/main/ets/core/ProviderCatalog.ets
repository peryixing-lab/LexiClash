import type { ExternalResourceItem } from './CoreProtocol';
import { localDateTime } from '../common/LocalTime';
import { LogPrivacy } from './LogPrivacy';

export type ProviderCategory = 'ProxyProvider' | 'RuleProvider';
export type ProviderState = 'passed' | 'failed' | 'unknown';

export interface ProviderMember {
  index: number;
  name: string;
  protocol: string;
  state: ProviderState;
  lastTest: number;
  delay: number;
  udp: boolean;
}

export interface ProviderUsage {
  upload: number;
  download: number;
  total: number;
  expires: number;
}

export interface ProviderInfo {
  updated: number;
  format: string;
  testable: boolean;
  passed: number;
  failed: number;
  unknown: number;
  median: number;
  lastTest: number;
  members: ProviderMember[];
  usage?: ProviderUsage;
  rules: string[];
}

export interface ProviderReport {
  items: ExternalResourceItem[];
  unavailable: ProviderCategory[];
}

export class ProviderCatalog {
  static readonly DETAIL_LIMIT: number = 5000;

  private static record(value: Object | undefined): boolean {
    return value !== null && typeof value === 'object' && !Array.isArray(value);
  }

  static display(raw: string): string {
    const safe: string = LogPrivacy.sanitize(raw.replace(/[\r\n\t]/g, ' ')).trim();
    if (/[a-z][\w+-]*:\/\//i.test(safe)) { return '[…]'; }
    return safe.length > 160 ? safe.slice(0, 159) + '…' : (safe || '—');
  }

  private static time(value: Object | undefined): number {
    if (typeof value !== 'string' || value.length > 64) { return 0; }
    const ms: number = Date.parse(value.replace(/(\.\d{3})\d+/, '$1'));
    return Number.isFinite(ms) && ms > 0 && ms <= 253402300799999 ? ms : 0;
  }

  private static count(value: Object | undefined): number {
    if (typeof value !== 'number' && (typeof value !== 'string' || !/^\d+$/.test(value))) { return 0; }
    const n: number = Number(value);
    return Number.isSafeInteger(n) && n > 0 ? n : 0;
  }

  private static usage(value: Object | undefined): ProviderUsage | undefined {
    if (!ProviderCatalog.record(value)) { return undefined; }
    const data: Record<string, Object> = value as Record<string, Object>;
    const upload: number = ProviderCatalog.count(data['Upload'] ?? data['upload']);
    const download: number = ProviderCatalog.count(data['Download'] ?? data['download']);
    const total: number = ProviderCatalog.count(data['Total'] ?? data['total']);
    const expires: number = ProviderCatalog.count(data['Expire'] ?? data['expire']);
    if (!upload && !download && !total && !expires) { return undefined; }
    return { upload: upload, download: download, total: total, expires: expires <= 253402300799 ? expires : 0 };
  }

  private static member(value: Object, index: number, url: string): ProviderMember {
    const node: Record<string, Object> = ProviderCatalog.record(value) ? value as Record<string, Object> : {};
    const result: ProviderMember = {
      index: index,
      name: typeof node['name'] === 'string' ? ProviderCatalog.display(String(node['name'])) : '#' + (index + 1),
      protocol: typeof node['type'] === 'string' ? ProviderCatalog.display(String(node['type'])) : '',
      udp: node['udp'] === true, delay: 0, lastTest: 0, state: 'unknown'
    };
    let source: Record<string, Object> = node;
    if (url && ProviderCatalog.record(node['extra'])) {
      // A successful delay on another URL does not imply this provider's expected status was met.
      const extra: Record<string, Object> = node['extra'] as Record<string, Object>;
      if (!ProviderCatalog.record(extra[url])) { return result; }
      source = extra[url] as Record<string, Object>;
    }
    if (!Array.isArray(source['history'])) { return result; }
    const history: Object[] = source['history'] as Object[];
    if (!history.length || !ProviderCatalog.record(history[history.length - 1])) { return result; }
    const last: Record<string, Object> = history[history.length - 1] as Record<string, Object>;
    result.lastTest = ProviderCatalog.time(last['time']);
    const delay: Object = last['delay'];
    if (typeof delay !== 'number' || !Number.isInteger(delay) || delay < 0 || delay > 65535) { return result; }
    if (source['alive'] === false || delay === 65535 || (delay === 0 && source['alive'] !== true)) {
      result.state = 'failed';
    } else {
      result.state = 'passed';
      result.delay = delay;
    }
    return result;
  }

  private static describe(data: Record<string, Object>, category: ProviderCategory, limit: number): ProviderInfo {
    const url: string = typeof data['testUrl'] === 'string' ? String(data['testUrl']).trim() : '';
    const format: string = typeof data['format'] === 'string' ? String(data['format']) : '';
    const info: ProviderInfo = {
      updated: ProviderCatalog.time(data['updatedAt']),
      format: ProviderCatalog.display(format.replace(/Rule$/i, '').toUpperCase()),
      testable: false, passed: 0, failed: 0, unknown: 0, median: 0, lastTest: 0, members: [], rules: []
    };
    if (category === 'ProxyProvider') {
      info.usage = ProviderCatalog.usage(data['subscriptionInfo']);
      const proxies: Object[] = Array.isArray(data['proxies']) ? data['proxies'] as Object[] : [];
      info.testable = /^https?:\/\//i.test(url) && proxies.length > 0;
      const delays: number[] = [];
      for (let i: number = 0; i < proxies.length; i++) {
        const member: ProviderMember = ProviderCatalog.member(proxies[i], i, url);
        if (member.state === 'passed') { info.passed++; delays.push(member.delay); }
        else if (member.state === 'failed') { info.failed++; }
        else { info.unknown++; }
        info.lastTest = Math.max(info.lastTest, member.lastTest);
        if (i < limit) { info.members.push(member); }
      }
      if (delays.length) {
        delays.sort((a: number, b: number): number => a - b);
        info.median = Math.round((delays[Math.floor(delays.length / 2)] + delays[Math.floor((delays.length - 1) / 2)]) / 2);
      }
    } else if (Array.isArray(data['payload'])) {
      const payload: Object[] = data['payload'] as Object[];
      for (let i: number = 0; i < Math.min(payload.length, limit); i++) {
        if (typeof payload[i] === 'string') { info.rules.push(ProviderCatalog.display(String(payload[i]))); }
      }
    }
    return info;
  }

  // GET /providers/{proxies,rules} returns a keyed map. Keep the operational key,
  // never retain payload objects, proxy endpoints, test URLs, or provider download URLs.
  static parse(raw: string, category: ProviderCategory): ExternalResourceItem[] {
    const root: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
    if (!root || !ProviderCatalog.record(root['providers'])) { throw new Error('Invalid provider response'); }
    const map: Record<string, Object> = root['providers'] as Record<string, Object>;
    const result: ExternalResourceItem[] = [];
    let remaining: number = 20000;
    for (const name of Object.keys(map)) {
      if (!name.trim() || !ProviderCatalog.record(map[name])) { continue; }
      const entry: Record<string, Object> = map[name] as Record<string, Object>;
      const source: string = String(entry['vehicleType'] ?? 'HTTP').toLowerCase();
      if (source === 'compatible') { continue; }
      const vehicle: 'HTTP' | 'File' | 'Inline' = source === 'file' ? 'File' : (source === 'inline' ? 'Inline' : 'HTTP');
      const info: ProviderInfo = ProviderCatalog.describe(entry, category, Math.min(remaining, ProviderCatalog.DETAIL_LIMIT));
      remaining -= info.members.length + info.rules.length;
      result.push({
        id: category + '_' + name, name: name, category: category, vehicleType: vehicle,
        behaviorText: typeof entry['behavior'] === 'string' ? ProviderCatalog.display(String(entry['behavior'])) :
          (category === 'ProxyProvider' ? 'Proxy' : 'Rule'),
        entriesCount: category === 'ProxyProvider' ? info.passed + info.failed + info.unknown :
          ProviderCatalog.count(entry['ruleCount']),
        sizeText: vehicle, updatedAtText: info.updated ? localDateTime(info.updated) : '—',
        url: '', isUpdating: false, provider: info
      });
    }
    return result;
  }

  static filter(members: ProviderMember[], query: string, state: ProviderState | 'all', byDelay: boolean): ProviderMember[] {
    const keyword: string = query.trim().toLowerCase();
    const visible: ProviderMember[] = members.filter((m: ProviderMember): boolean =>
      (state === 'all' || state === m.state) && (!keyword ||
        m.name.toLowerCase().includes(keyword) || m.protocol.toLowerCase().includes(keyword)));
    if (byDelay) {
      visible.sort((a: ProviderMember, b: ProviderMember): number => {
        const first: number = a.state === 'passed' ? a.delay : (a.state === 'failed' ? 65536 : 65537);
        const second: number = b.state === 'passed' ? b.delay : (b.state === 'failed' ? 65536 : 65537);
        return first - second || a.index - b.index;
      });
    }
    return visible;
  }
}
