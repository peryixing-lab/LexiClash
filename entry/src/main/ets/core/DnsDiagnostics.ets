import type { DnsAnswerItem, DnsOutcome, DnsQueryRecordItem, DnsQueryType } from './CoreProtocol';
import { RuleAddress, RuleEndpoint } from './RuleAddress';

export type DnsFilter = 'all' | 'issue' | 'changed' | 'system' | 'core' | DnsQueryType;

export interface DnsLookupResult {
  record: DnsQueryRecordItem;
  error?: Error;
}

export interface DnsObservation {
  domain: string;
  qtype: DnsQueryType;
  scope: string;
  initiator: 'app' | 'proxy' | 'direct';
  durationMs: number;
  answers: DnsAnswerItem[];
  status: number;
  truncated?: boolean;
  fakeMode: boolean;
}

export class DnsDiagnostics {
  private static nextId: number = 0;
  static readonly CAPACITY: number = 100;
  static readonly MAX_ANSWERS: number = 64;
  static readonly MAX_CHARS: number = 8192;

  static domain(raw: string): string {
    const text: string = raw.trim();
    if (/[\x00-\x1f\x7f]/.test(text)) { return ''; }
    const endpoint: RuleEndpoint | null = RuleAddress.endpoint(text);
    if (!endpoint || endpoint.address.length || !endpoint.host.includes('.') ||
      /[^a-z0-9_.\-\u0080-\uffff]/i.test(endpoint.host) ||
      /[\u0080-\u009f\u200b-\u200f\u202a-\u202e\u2060-\u206f\ufeff]/.test(endpoint.host)) { return ''; }
    return endpoint.host;
  }

  static rcode(status: number): string {
    const names: string[] = ['NOERROR', 'FORMERR', 'SERVFAIL', 'NXDOMAIN', 'NOTIMP', 'REFUSED',
      'YXDOMAIN', 'YXRRSET', 'NXRRSET', 'NOTAUTH', 'NOTZONE'];
    return names[status] ?? 'RCODE=' + status;
  }

  static typeName(type: number): string {
    if (type === 1) { return 'A'; }
    if (type === 28) { return 'AAAA'; }
    if (type === 5) { return 'CNAME'; }
    if (type === 65) { return 'HTTPS'; }
    if (type === 64) { return 'SVCB'; }
    return 'TYPE' + type;
  }

  private static possibleFake(item: DnsAnswerItem): boolean {
    const ip: number[] = RuleAddress.bytes(item.data);
    if (ip.length === 4) { return ip[0] === 198 && (ip[1] === 18 || ip[1] === 19); }
    return ip.length === 16 && ((ip[0] === 252 && ip[1] === 0) || (ip[0] === 253 && ip[1] === 254));
  }

  private static signature(answers: DnsAnswerItem[]): string {
    const keys: Set<string> = new Set<string>();
    for (const answer of answers) {
      const bytes: number[] = RuleAddress.bytes(answer.data);
      const value: string = bytes.length ? bytes.join('.') :
        (answer.type === 5 ? answer.data.toLowerCase().replace(/\.$/, '') : answer.data);
      keys.add(JSON.stringify([String(answer.type), answer.name.toLowerCase().replace(/\.$/, ''), value]));
    }
    return JSON.stringify(Array.from(keys).sort());
  }

  static record(input: DnsObservation, history: DnsQueryRecordItem[], en: boolean): DnsQueryRecordItem {
    const answers: DnsAnswerItem[] = [];
    let chars: number = 0;
    let truncated: boolean = input.truncated ?? false;
    for (const answer of input.answers) {
      chars += answer.name.length + answer.data.length;
      if (answers.length >= DnsDiagnostics.MAX_ANSWERS || chars > DnsDiagnostics.MAX_CHARS) {
        truncated = true;
        break;
      }
      answers.push(answer);
    }
    const system: boolean = input.initiator === 'app';
    const code: string = system || input.status < 0 ? '' : DnsDiagnostics.rcode(input.status);
    const outcome: DnsOutcome = input.status < 0 ? 'failed' : (input.status > 0 ? 'error' :
      (answers.length ? 'answer' : 'empty'));
    const fake: boolean = !system && input.fakeMode &&
      answers.some((item: DnsAnswerItem): boolean => DnsDiagnostics.possibleFake(item));
    const label: string = system ? (en ? 'System DNS' : '系统 DNS') : 'mihomo DNS' +
      (fake ? (en ? ' · Possible Fake-IP' : ' · 疑似 Fake-IP') : '') + (code ? ' (' + code + ')' : '');
    let text: string = answers.map((item: DnsAnswerItem): string =>
      item.ttl > 0 ? item.data + ' (TTL ' + item.ttl + 's)' : item.data).join(', ');
    if (outcome === 'failed') {
      text = en ? 'Lookup failed. Check the network and resolver.' : '查询失败，请检查网络和解析服务。';
    } else if (outcome === 'empty') {
      text = truncated ? (en ? 'Incomplete response' : '响应不完整') :
        (system ? (en ? 'No addresses returned' : '未返回匹配地址') :
          (en ? 'No records returned (NOERROR)' : '无匹配记录（NOERROR）'));
    } else if (outcome === 'error' && !text) { text = code; }
    let compared: 'same' | 'changed' | '' = '';
    if (!truncated && (outcome === 'answer' || outcome === 'empty')) {
      const previous: DnsQueryRecordItem | undefined = history.find((entry: DnsQueryRecordItem): boolean =>
        entry.domain === input.domain && entry.qtype === input.qtype && entry.scope === input.scope &&
          entry.initiator === input.initiator && !entry.truncated &&
          (entry.outcome === 'answer' || entry.outcome === 'empty'));
      if (previous) {
        compared = DnsDiagnostics.signature(answers) === DnsDiagnostics.signature(previous.answers) ? 'same' : 'changed';
      }
    }
    const now: Date = new Date();
    return {
      id: 'dns_' + now.getTime() + '_' + DnsDiagnostics.nextId++, domain: input.domain, qtype: input.qtype,
      scope: input.scope, initiator: input.initiator, durationMs: Math.max(0, Math.round(input.durationMs)),
      answerText: text, answers: answers, upstreamServer: label, cacheHit: false, outcome: outcome, responseCode: code,
      possibleFakeIp: fake, comparison: compared, truncated: truncated,
      timeText: String(now.getHours()).padStart(2, '0') + ':' + String(now.getMinutes()).padStart(2, '0') +
        ':' + String(now.getSeconds()).padStart(2, '0')
    };
  }

  static visible(items: DnsQueryRecordItem[], keyword: string, filter: DnsFilter): DnsQueryRecordItem[] {
    const kw: string = keyword.trim().toLowerCase();
    return items.filter((item: DnsQueryRecordItem): boolean => {
      if (filter === 'issue' && item.outcome === 'answer' && !item.truncated) { return false; }
      if (filter === 'changed' && item.comparison !== 'changed') { return false; }
      if (filter === 'system' && item.initiator !== 'app') { return false; }
      if (filter === 'core' && item.initiator === 'app') { return false; }
      if (['A', 'AAAA', 'CNAME', 'HTTPS'].includes(filter) && item.qtype !== filter) { return false; }
      return !kw || item.domain.includes(kw) || item.answerText.toLowerCase().includes(kw) ||
        item.upstreamServer.toLowerCase().includes(kw) || item.qtype.toLowerCase().includes(kw) ||
        item.answers.some((answer: DnsAnswerItem): boolean => answer.name.toLowerCase().includes(kw));
    });
  }
}
