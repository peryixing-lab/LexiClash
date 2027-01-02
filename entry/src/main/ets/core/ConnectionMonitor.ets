import type { TrackerRecordItem } from './CoreProtocol';
import { YamlProfileParser } from './YamlProfileParser';

export type ConnectionOrder = 'default' | 'speed' | 'download' | 'upload' | 'duration' | 'newest';
export type ConnectionStatus = 'all' | 'active' | 'closed';
export type ConnectionDimension = 'host' | 'process' | 'exit' | 'rule';

export interface ConnectionTotals {
  name: string;
  count: number;
  uploadBytes: number;
  downloadBytes: number;
  uploadSpeed: number;
  downloadSpeed: number;
}

export interface ConnectionSnapshot {
  active: TrackerRecordItem[];
  recent: TrackerRecordItem[];
}

interface ConnectionTerm {
  field: string;
  keyword: string;
  exclude: boolean;
}

// Derived only from successful controller snapshots. No persistent browsing history.
export class ConnectionMonitor {
  private static readonly HISTORY_LIMIT: number = 200;

  private static counter(raw: Object | undefined): number {
    const value: number = Number(raw);
    return Number.isFinite(value) && value > 0 ? Math.floor(value) : 0;
  }

  private static port(raw: Object | undefined): string {
    const port: number = Number(raw);
    return Number.isInteger(port) && port > 0 && port <= 65535 ? String(port) : '';
  }

  private static clockText(startedAt: number): string {
    if (startedAt === 0) { return '—'; }
    const date: Date = new Date(startedAt);
    return [date.getHours(), date.getMinutes(), date.getSeconds()]
      .map((part: number): string => String(part).padStart(2, '0')).join(':');
  }

  private static readEntry(entry: Record<string, Object>, id: string, previous: TrackerRecordItem | undefined,
    now: number, elapsedMs: number): TrackerRecordItem {
    const raw: Object | undefined = entry['metadata'];
    const meta: Record<string, Object> = raw !== null && typeof raw === 'object'
      ? raw as Record<string, Object> : {};
    const chains: string[] = Array.isArray(entry['chains'])
      ? (entry['chains'] as Object[]).filter((name: Object): boolean => typeof name === 'string' && name.length > 0)
        .map((name: Object): string => String(name)) : [];
    // mihomo appends selectors after the leaf. Chain.Last() returns element zero.
    const exit: string = chains.length > 0 ? chains[0] : '—';
    const sourceIp: string = String(meta['sourceIP'] ?? '').trim();
    const source: string = String(meta['process'] ?? '').trim() || sourceIp || 'System';
    const ip: string = String(meta['destinationIP'] ?? '').trim();
    const host: string = String(meta['host'] ?? '').trim() || ip;
    const uploaded: number = ConnectionMonitor.counter(entry['upload']);
    const downloaded: number = ConnectionMonitor.counter(entry['download']);
    // RFC 3339Nano timestamps from Go may have more precision than Date.parse accepts.
    const stamp: string = String(entry['start'] ?? '').replace(/(\.\d{3})\d+/, '$1');
    const parsed: number = Date.parse(stamp);
    const startedAt: number = Number.isFinite(parsed) && parsed > 0 ? parsed : 0;
    let down: number = 0;
    let up: number = 0;
    if (previous && previous.startedAt === startedAt && elapsedMs > 0 && elapsedMs < 10000 &&
      uploaded >= previous.uploadBytes && downloaded >= previous.downloadBytes) {
      up = Math.round((uploaded - previous.uploadBytes) * 1000 / elapsedMs);
      down = Math.round((downloaded - previous.downloadBytes) * 1000 / elapsedMs);
    }
    return {
      id: id,
      sourceProcess: source,
      sourceIconLetter: source.substring(0, 1).toUpperCase(),
      sourceIp: sourceIp,
      sourcePort: ConnectionMonitor.port(meta['sourcePort']),
      targetHost: host,
      destinationIp: ip,
      destinationPort: ConnectionMonitor.port(meta['destinationPort']),
      inboundType: String(meta['type'] ?? ''),
      network: String(meta['network'] ?? '').toUpperCase() === 'UDP' ? 'UDP' : 'TCP',
      ruleName: String(entry['rule'] ?? '') || 'MATCH',
      rulePayload: String(entry['rulePayload'] ?? ''),
      exitNodeName: exit,
      exitRegionCode: YamlProfileParser.inferRegionFromName(exit),
      downloadBytes: downloaded,
      uploadBytes: uploaded,
      downloadSpeed: down,
      uploadSpeed: up,
      startedAt: startedAt,
      startTimeText: ConnectionMonitor.clockText(startedAt),
      durationSeconds: startedAt > 0 ? Math.max(0, Math.floor((now - startedAt) / 1000)) : 0,
      asnInfo: String(meta['destinationIPASN'] ?? ''),
      proxyChain: chains,
      isActive: true
    };
  }

  private static closed(item: TrackerRecordItem): TrackerRecordItem {
    if (!item.isActive) { return item; }
    // Do not mutate earlier snapshots: the UI may be inspecting a paused list.
    return {
      id: item.id, sourceProcess: item.sourceProcess, sourceIconLetter: item.sourceIconLetter,
      sourceIp: item.sourceIp, sourcePort: item.sourcePort, targetHost: item.targetHost,
      destinationIp: item.destinationIp, destinationPort: item.destinationPort, inboundType: item.inboundType,
      network: item.network, ruleName: item.ruleName, rulePayload: item.rulePayload,
      exitNodeName: item.exitNodeName, exitRegionCode: item.exitRegionCode, downloadBytes: item.downloadBytes,
      uploadBytes: item.uploadBytes, downloadSpeed: 0, uploadSpeed: 0, startedAt: item.startedAt,
      startTimeText: item.startTimeText, durationSeconds: item.durationSeconds, asnInfo: item.asnInfo,
      proxyChain: item.proxyChain, isActive: false
    };
  }

  static markClosed(recent: TrackerRecordItem[], id: string = ''): TrackerRecordItem[] {
    return recent.map((item: TrackerRecordItem): TrackerRecordItem =>
      id.length === 0 || id === item.id ? ConnectionMonitor.closed(item) : item);
  }

  static sample(entries: Record<string, Object>[], previous: TrackerRecordItem[], history: TrackerRecordItem[],
    now: number, elapsedMs: number): ConnectionSnapshot {
    const before: Map<string, TrackerRecordItem> = new Map<string, TrackerRecordItem>();
    for (const item of previous) { before.set(item.id, item); }
    const seen: Set<string> = new Set<string>();
    for (const item of history) { seen.add(item.id); }
    const current: Map<string, TrackerRecordItem> = new Map<string, TrackerRecordItem>();
    const added: TrackerRecordItem[] = [];
    const active: TrackerRecordItem[] = [];
    for (const entry of entries) {
      if (!entry || typeof entry !== 'object') { continue; }
      const id: string = String(entry['id'] ?? '').trim();
      if (!id || current.has(id)) { continue; }
      const item: TrackerRecordItem = ConnectionMonitor.readEntry(entry, id, before.get(id), now, elapsedMs);
      active.push(item);
      current.set(id, item);
      // Long-lived rows evicted by the limit must not reappear as new on every poll.
      if (!seen.has(id) && !before.has(id)) { added.push(item); }
    }
    added.sort((a: TrackerRecordItem, b: TrackerRecordItem): number => b.startedAt - a.startedAt);
    const recent: TrackerRecordItem[] = added.slice(0, ConnectionMonitor.HISTORY_LIMIT);
    for (const item of history) {
      if (recent.length >= ConnectionMonitor.HISTORY_LIMIT) { break; }
      recent.push(current.get(item.id) ?? ConnectionMonitor.closed(item));
    }
    return { active: active, recent: recent };
  }

  static endpoint(ip: string, port: string): string {
    if (!ip || !port) { return ip; }
    return ip.includes(':') ? '[' + ip + ']:' + port : ip + ':' + port;
  }

  static ruleLabel(item: TrackerRecordItem): string {
    return item.rulePayload.length > 0 ? item.ruleName + '(' + item.rulePayload + ')' : item.ruleName;
  }

  static dimensionLabel(item: TrackerRecordItem, dimension: ConnectionDimension): string {
    if (dimension === 'process') { return item.sourceProcess; }
    if (dimension === 'exit') { return item.exitNodeName; }
    if (dimension === 'rule') { return ConnectionMonitor.ruleLabel(item); }
    return item.targetHost || '—';
  }

  private static parseTerms(raw: string): ConnectionTerm[] {
    const text: string = raw.trim().toLowerCase();
    if (!text) { return []; }
    // A plain query remains one literal substring, including whitespace and IPv6 colons.
    if (!/(^|\s)-?(host|ip|port|app|rule|via|net):/.test(text)) {
      return [{ field: '', keyword: text, exclude: false }];
    }
    const parts: string[] = text.match(/(?:[^\s"]+|"[^"]*")+/g) ?? [];
    return parts.map((word: string): ConnectionTerm => {
      const match: RegExpMatchArray | null = word.match(/^(-?)(host|ip|port|app|rule|via|net):(.+)$/);
      if (!match) { return { field: '', keyword: word, exclude: false }; }
      return { field: match[2], keyword: match[3].replace(/^"|"$/g, ''), exclude: match[1] === '-' };
    });
  }

  private static matches(item: TrackerRecordItem, term: ConnectionTerm): boolean {
    const kw: string = term.keyword;
    const field: string = term.field;
    if (field === 'port') { return item.destinationPort === kw; }
    if (field === 'net') { return item.network.toLowerCase() === kw; }
    if ((!field || field === 'host') && item.targetHost.toLowerCase().includes(kw)) { return true; }
    if ((!field || field === 'ip') && item.destinationIp.toLowerCase().includes(kw)) { return true; }
    if ((!field || field === 'app') && item.sourceProcess.toLowerCase().includes(kw)) { return true; }
    if ((!field || field === 'rule') && ConnectionMonitor.ruleLabel(item).toLowerCase().includes(kw)) { return true; }
    if ((!field || field === 'via') && item.proxyChain.some((hop: string): boolean =>
      hop.toLowerCase().includes(kw))) { return true; }
    return !field && (item.sourceIp.toLowerCase().includes(kw) || item.destinationPort.includes(kw) ||
      item.network.toLowerCase().includes(kw) || item.inboundType.toLowerCase().includes(kw) ||
      item.asnInfo.toLowerCase().includes(kw));
  }

  static select(items: TrackerRecordItem[], query: string, network: string, status: ConnectionStatus,
    order: ConnectionOrder): TrackerRecordItem[] {
    const terms: ConnectionTerm[] = ConnectionMonitor.parseTerms(query);
    const filtered: TrackerRecordItem[] = items.filter((item: TrackerRecordItem): boolean => {
      if (network !== 'ALL' && item.network !== network) { return false; }
      if (status !== 'all' && item.isActive !== (status === 'active')) { return false; }
      for (const term of terms) {
        if (ConnectionMonitor.matches(item, term) === term.exclude) { return false; }
      }
      return true;
    });
    if (order !== 'default') {
      filtered.sort((a: TrackerRecordItem, b: TrackerRecordItem): number => {
        if (order === 'newest') { return b.startedAt - a.startedAt; }
        if (order === 'duration') { return b.durationSeconds - a.durationSeconds; }
        if (order === 'download') { return b.downloadBytes - a.downloadBytes; }
        if (order === 'upload') { return b.uploadBytes - a.uploadBytes; }
        return (b.downloadSpeed + b.uploadSpeed) - (a.downloadSpeed + a.uploadSpeed);
      });
    }
    return filtered;
  }

  private static emptyTotals(name: string): ConnectionTotals {
    return { name: name, count: 0, uploadBytes: 0, downloadBytes: 0, uploadSpeed: 0, downloadSpeed: 0 };
  }

  private static accumulate(total: ConnectionTotals, item: TrackerRecordItem): void {
    total.count++;
    total.uploadBytes += item.uploadBytes;
    total.downloadBytes += item.downloadBytes;
    total.uploadSpeed += item.uploadSpeed;
    total.downloadSpeed += item.downloadSpeed;
  }

  static totals(items: TrackerRecordItem[]): ConnectionTotals {
    const total: ConnectionTotals = ConnectionMonitor.emptyTotals('');
    for (const item of items) { ConnectionMonitor.accumulate(total, item); }
    return total;
  }

  static rank(items: TrackerRecordItem[], dimension: ConnectionDimension): ConnectionTotals[] {
    const groups: Map<string, ConnectionTotals> = new Map<string, ConnectionTotals>();
    for (const item of items) {
      const name: string = ConnectionMonitor.dimensionLabel(item, dimension);
      let group: ConnectionTotals | undefined = groups.get(name);
      if (!group) {
        group = ConnectionMonitor.emptyTotals(name);
        groups.set(name, group);
      }
      ConnectionMonitor.accumulate(group, item);
    }
    return Array.from(groups.values()).sort((a: ConnectionTotals, b: ConnectionTotals): number =>
      b.downloadBytes + b.uploadBytes - a.downloadBytes - a.uploadBytes);
  }
}
