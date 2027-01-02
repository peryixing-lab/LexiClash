import type { OverrideRuleItem } from './CoreProtocol';
import { ProxyChainConfig } from './ProxyChainConfig';
import { RuleAddress, RuleEndpoint } from './RuleAddress';

export interface LexiRuleEntry {
  index: number;
  ruleType: string;
  payload: string;
  targetProxy: string;
  options?: string;
  hitCount: number;
  disabled: boolean;
  source: 'override' | 'profile' | 'live';
  liveOverride?: boolean;
}

export type RuleNetwork = 'TCP' | 'UDP' | '';
export type RuleFilter = 'all' | 'hit' | 'disabled' | 'override';

export interface LexiRuleContext {
  network?: RuleNetwork;
  source?: string;
  resolvedIp?: string;
  processName?: string;
  inboundType?: string;
}

interface RuleTestTarget {
  destination: RuleEndpoint;
  source: RuleEndpoint | null;
  address: number[];
  network: RuleNetwork;
  processName: string;
  inboundType: string;
}

export interface LexiRuleMatchResult {
  matched: boolean;
  rule: LexiRuleEntry | null;
  normalizedInput: string;
  skippedDynamicRules: number;
  note: string;
}

// Controller JSON uses Go names (DomainSuffix, IPCIDR), YAML uses separated names.
// Canonical names let rules from either source share the same search and simulation.
const RULE_NAMES: Record<string, string> = {
  'DOMAINSUFFIX': 'DOMAIN-SUFFIX', 'DOMAINKEYWORD': 'DOMAIN-KEYWORD', 'DOMAINREGEX': 'DOMAIN-REGEX',
  'DOMAINWILDCARD': 'DOMAIN-WILDCARD', 'IPCIDR': 'IP-CIDR', 'IPCIDR6': 'IP-CIDR6',
  'SRCIPCIDR': 'SRC-IP-CIDR', 'IPSUFFIX': 'IP-SUFFIX', 'SRCIPSUFFIX': 'SRC-IP-SUFFIX',
  'IPASN': 'IP-ASN', 'SRCIPASN': 'SRC-IP-ASN', 'SRCGEOIP': 'SRC-GEOIP', 'DSTPORT': 'DST-PORT',
  'SRCPORT': 'SRC-PORT', 'INPORT': 'IN-PORT', 'INTYPE': 'IN-TYPE', 'INNAME': 'IN-NAME', 'INUSER': 'IN-USER',
  'PROCESSNAME': 'PROCESS-NAME', 'PROCESSNAMEWILDCARD': 'PROCESS-NAME-WILDCARD',
  'PROCESSNAMEREGEX': 'PROCESS-NAME-REGEX', 'PROCESSPATH': 'PROCESS-PATH',
  'PROCESSPATHWILDCARD': 'PROCESS-PATH-WILDCARD', 'PROCESSPATHREGEX': 'PROCESS-PATH-REGEX',
  'RULESET': 'RULE-SET', 'SUBRULES': 'SUB-RULE', 'REMATCHNAME': 'REMATCH-NAME'
};

export interface RuleComparison {
  previous: number;
  next: number;
  changed: boolean;
}

export class RuleMatcher {
  static canonicalType(raw: string): string {
    const upper: string = raw.trim().toUpperCase();
    return RULE_NAMES[upper] ?? upper;
  }

  private static withSource(type: string, params: string[]): string {
    if (!params.includes('src')) { return type; }
    if (type === 'IP-CIDR6') { return 'SRC-IP-CIDR'; }
    if (['IP-CIDR', 'IP-SUFFIX', 'IP-ASN', 'GEOIP'].includes(type)) { return 'SRC-' + type; }
    return type;
  }

  private static parseRuleLine(raw: string, index: number): LexiRuleEntry | null {
    const parts: string[] = ProxyChainConfig.scalar(raw).split(',').map((part: string): string => part.trim());
    let type: string = RuleMatcher.canonicalType(parts[0]);
    const final: boolean = type === 'MATCH' || type === 'FINAL';
    if (!type || parts.length < (final ? 2 : 3)) { return null; }
    const complex: boolean = ['AND', 'OR', 'NOT', 'SUB-RULE'].includes(type) || type.endsWith('-REGEX');
    const targetIndex: number = final ? 1 : (complex ? parts.length - 1 : 2);
    if (!parts[targetIndex]) { return null; }
    type = RuleMatcher.withSource(type, parts.slice(targetIndex + 1));
    return {
      index: index, ruleType: type, payload: parts.slice(1, targetIndex).join(','),
      targetProxy: parts[targetIndex], options: parts.slice(targetIndex + 1).join(','),
      hitCount: 0, disabled: false, source: 'profile'
    };
  }

  private static visitRuleLines(yaml: string, visit: (line: string, number: number) => void): void {
    const lines: string[] = yaml.replace(/^\uFEFF/, '').split(/\r?\n/);
    let inRules: boolean = false;
    for (let i: number = 0; i < lines.length; i++) {
      const line: string = lines[i];
      const trimmed: string = line.trim();
      if (!trimmed || trimmed.startsWith('#')) { continue; }
      if (!/^\s/.test(line) && !trimmed.startsWith('-')) {
        inRules = /^(rules|"rules"|'rules')\s*:/i.test(line);
        if (!inRules) { continue; }
        let flow: string = ProxyChainConfig.field(ProxyChainConfig.stripComment(line)).rawValue;
        const headerLine: number = i + 1;
        if (!flow.startsWith('[')) { continue; }
        while (!flow.endsWith(']') && i + 1 < lines.length) {
          flow += ' ' + ProxyChainConfig.stripComment(lines[++i]).trim();
          flow = flow.trimEnd();
        }
        if (!flow.endsWith(']')) { return; }
        try {
          for (const token of ProxyChainConfig.splitFlow(flow.substring(1, flow.length - 1))) {
            visit(token, headerLine);
          }
        } catch (_err) {
          // Invalid flow collections are left to the native configuration validator.
        }
        inRules = false;
      } else if (inRules && /^-\s/.test(trimmed)) {
        visit(trimmed.substring(1).trimStart(), i + 1);
      }
    }
  }

  static parseYamlRules(yaml: string): LexiRuleEntry[] {
    const entries: LexiRuleEntry[] = [];
    RuleMatcher.visitRuleLines(yaml, (line: string): void => {
      const rule: LexiRuleEntry | null = RuleMatcher.parseRuleLine(line, entries.length);
      if (rule) { entries.push(rule); }
    });
    return entries;
  }

  static inspectYamlRules(yaml: string, visit: (rule: LexiRuleEntry | null, line: number) => void): void {
    let index: number = 0;
    RuleMatcher.visitRuleLines(yaml, (value: string, line: number): void => {
      visit(RuleMatcher.parseRuleLine(value, index++), line);
    });
  }

  // A comparison needs counts and ordering only. For ordinary three-field lines
  // with no quoting, comments or empty fields, equality of the input implies
  // equality of the parsed rule. Use the full parser whenever it could matter.
  static compareYamlRules(before: string, after: string): RuleComparison {
    const previous: string[] = [];
    const simple: RegExp = /^[a-zA-Z][a-zA-Z0-9-]*,[^,\s"'#]+,[^,\s"'#]+$/;
    RuleMatcher.visitRuleLines(before, (line: string): void => {
      if (simple.test(line) || RuleMatcher.parseRuleLine(line, previous.length)) { previous.push(line); }
    });
    let next: number = 0;
    let changed: boolean = false;
    RuleMatcher.visitRuleLines(after, (line: string): void => {
      const old: string = previous[next];
      if (line === old) { next++; return; }
      if (changed && simple.test(line)) { next++; return; }
      const current: LexiRuleEntry | null = RuleMatcher.parseRuleLine(line, next);
      if (!current) { return; }
      if (!changed) {
        const prior: LexiRuleEntry | null = old ? RuleMatcher.parseRuleLine(old, next) : null;
        changed = !prior || current.ruleType !== prior.ruleType || current.payload !== prior.payload ||
          current.targetProxy !== prior.targetProxy || current.options !== prior.options;
      }
      next++;
    });
    return { previous: previous.length, next: next, changed: changed || previous.length !== next };
  }

  private static sameOverride(local: LexiRuleEntry, live: LexiRuleEntry): boolean {
    if (local.index !== live.index || local.targetProxy !== live.targetProxy) { return false; }
    const type: string = local.ruleType;
    if (live.ruleType !== type && !(type === 'IP-CIDR6' && live.ruleType === 'IP-CIDR')) { return false; }
    if (local.payload.toLowerCase() === live.payload.toLowerCase()) { return true; }
    if (type === 'AND') {
      // Logic.Payload uses Go names and && between subrules.
      const normalized: string = live.payload.toUpperCase().replace(/\s+/g, '').replace(/&&/g, ',')
        .replace(/DSTPORT/g, 'DST-PORT');
      return normalized === local.payload.toUpperCase();
    }
    if (type === 'IP-CIDR6' || type === 'SRC-IP-CIDR') {
      const first: string[] = local.payload.split('/');
      const second: string[] = live.payload.split('/');
      const bytes: number[] = RuleAddress.bytes(first[0]);
      return first[1] === second[1] && bytes.length > 0 && bytes.join('.') === RuleAddress.bytes(second[0]).join('.');
    }
    return false;
  }

  static combineRules(overrides: OverrideRuleItem[], yaml: string, live?: LexiRuleEntry[]): LexiRuleEntry[] {
    if (live?.length && overrides.length === 0) { return live; }
    const combined: LexiRuleEntry[] = [];
    for (const rule of overrides) {
      if (rule.enabled) {
        combined.push({
          index: combined.length, ruleType: RuleMatcher.canonicalType(rule.ruleType), payload: rule.payload,
          targetProxy: rule.targetGroup, options: rule.noResolve ? 'no-resolve' : '',
          hitCount: 0, disabled: false, source: 'override'
        });
      }
    }
    if (live?.length) {
      // mihomo prepends the complete effective policy. An old snapshot or another
      // controller may have a different order. In that case show only what it reports.
      if (combined.length > live.length || !combined.every((rule: LexiRuleEntry, i: number): boolean =>
        RuleMatcher.sameOverride(rule, live[i]))) { return live; }
      for (let i: number = 0; i < combined.length; i++) {
        combined[i].source = 'live';
        combined[i].liveOverride = true;
        combined[i].hitCount = live[i].hitCount;
        combined[i].disabled = live[i].disabled;
        combined[i].ruleType = live[i].ruleType;
        combined[i].payload = live[i].payload;
      }
      return combined.concat(live.slice(combined.length));
    }
    for (const rule of RuleMatcher.parseYamlRules(yaml)) {
      rule.index = combined.length;
      combined.push(rule);
    }
    return combined;
  }

  static visible(rules: LexiRuleEntry[], query: string, filter: RuleFilter, byHits: boolean): LexiRuleEntry[] {
    const kw: string = query.trim().toLowerCase();
    const result: LexiRuleEntry[] = rules.filter((rule: LexiRuleEntry): boolean => {
      if (filter === 'hit' && !rule.hitCount) { return false; }
      if (filter === 'disabled' && !rule.disabled) { return false; }
      if (filter === 'override' && rule.source !== 'override' && !rule.liveOverride) { return false; }
      if (/^#\d+$/.test(kw)) { return '#' + (rule.index + 1) === kw; }
      return !kw || rule.ruleType.toLowerCase().includes(kw) ||
        rule.payload.toLowerCase().includes(kw) || rule.targetProxy.toLowerCase().includes(kw) ||
        (rule.options ?? '').toLowerCase().includes(kw);
    });
    if (byHits) {
      result.sort((a: LexiRuleEntry, b: LexiRuleEntry): number => b.hitCount - a.hitCount || a.index - b.index);
    }
    return result;
  }

  private static wildcard(value: string, pattern: string): boolean {
    // Iterative glob matching avoids converting user-provided wildcards to a regex.
    let text: number = 0;
    let pos: number = 0;
    let star: number = -1;
    let restart: number = 0;
    while (text < value.length) {
      if (pattern[pos] === '*') {
        star = pos++;
        restart = text;
      } else if (pattern[pos] === '?' || pattern[pos] === value[text]) {
        pos++;
        text++;
      } else if (star >= 0) {
        pos = star + 1;
        text = ++restart;
      } else { return false; }
    }
    while (pattern[pos] === '*') { pos++; }
    return pos === pattern.length;
  }

  // Unknown results propagate through NOT. For AND/OR a later decisive child still wins.
  private static logical(type: string, raw: string, target: RuleTestTarget, depth: number): boolean | null {
    if (depth >= 12 || raw.length > 8192 || !raw.startsWith('(') || !raw.endsWith(')')) { return null; }
    let body: string = raw.substring(1, raw.length - 1).trim();
    if (type === 'NOT' && body.startsWith('!')) { body = body.substring(1).trim(); }
    const parts: string[] = [];
    let level: number = 0;
    let start: number = -1;
    let next: number = 0;
    for (let i: number = 0; i < body.length; i++) {
      if (body[i] === '\\') { i++; continue; }
      if (body[i] === '(') {
        if (level === 0) {
          const separator: string = body.substring(next, i).trim();
          if (parts.length === 0 ? separator.length > 0 :
            (separator !== ',' && separator !== (type === 'AND' ? '&&' : '||'))) { return null; }
          start = i + 1;
        }
        level++;
      } else if (body[i] === ')') {
        if (--level < 0) { return null; }
        if (level === 0) {
          parts.push(body.substring(start, i).trim());
          next = i + 1;
        }
      }
    }
    if (level !== 0 || next !== body.length || !parts.length || (type === 'NOT' && parts.length !== 1)) {
      return null;
    }
    let uncertain: boolean = false;
    for (const child of parts) {
      const comma: number = child.indexOf(',');
      if (comma <= 0) { return null; }
      let childType: string = RuleMatcher.canonicalType(child.substring(0, comma));
      let payload: string = child.substring(comma + 1).trim();
      if (!childType.endsWith('-REGEX') && !['AND', 'OR', 'NOT'].includes(childType)) {
        const tokens: string[] = payload.split(',').map((part: string): string => part.trim());
        childType = RuleMatcher.withSource(childType, tokens.slice(1));
        payload = tokens[0];
      }
      const result: boolean | null = RuleMatcher.evaluate(childType, payload, target, depth + 1);
      if (type === 'NOT') { return result === null ? null : !result; }
      if (result === null) { uncertain = true; }
      else if (type === 'AND' && !result) { return false; }
      else if (type === 'OR' && result) { return true; }
    }
    return uncertain ? null : type === 'AND';
  }

  private static evaluate(type: string, raw: string, target: RuleTestTarget, depth: number): boolean | null {
    if (type === 'MATCH' || type === 'FINAL') { return true; }
    if (type === 'AND' || type === 'OR' || type === 'NOT') {
      return RuleMatcher.logical(type, raw, target, depth);
    }
    const payload: string = raw.trim().toLowerCase();
    if (type.startsWith('DOMAIN') || type.startsWith('PROCESS-NAME')) {
      const process: boolean = type.startsWith('PROCESS-NAME');
      if (process && !target.processName) { return null; }
      if (!process && target.destination.address.length > 0) { return false; }
      const value: string = process ? target.processName : target.destination.host;
      if (!payload) { return false; }
      if (type === 'DOMAIN' || type === 'PROCESS-NAME') { return value === payload; }
      if (type === 'DOMAIN-SUFFIX') { return value === payload || value.endsWith('.' + payload); }
      if (type === 'DOMAIN-KEYWORD') { return value.includes(payload); }
      if (type.endsWith('-WILDCARD')) { return RuleMatcher.wildcard(value, payload); }
      if (type.endsWith('-REGEX')) {
        // Avoid unbounded nested repetitions on the UI thread. The kernel is authoritative.
        if (raw.length > 512 || /\([^)]*[*+{|][^)]*\)[*+{]/.test(raw)) { return null; }
        try { return new RegExp(raw, 'i').test(value); } catch (_err) { return null; }
      }
    }
    if (type === 'NETWORK') { return target.network ? target.network === payload.toUpperCase() : null; }
    if ((type === 'GEOIP' || type === 'SRC-GEOIP') && payload === 'lan') {
      const bytes: number[] = type === 'SRC-GEOIP' ? (target.source?.address ?? []) : target.address;
      return bytes.length ? RuleAddress.isLan(bytes) : null;
    }
    if (type === 'IN-TYPE') {
      if (!target.inboundType) { return null; }
      const kinds: string[] = payload.split('/').map((kind: string): string => kind.trim());
      return kinds.includes(target.inboundType) || (kinds.includes('socks') && /^socks[45]$/.test(target.inboundType));
    }
    if (type === 'DST-PORT' || type === 'SRC-PORT') {
      const port: number = type === 'DST-PORT' ? target.destination.port : (target.source?.port ?? 0);
      return port > 0 ? RuleAddress.portMatches(port, payload) : null;
    }
    if (['IP-CIDR', 'IP-CIDR6', 'SRC-IP-CIDR', 'IP-SUFFIX', 'SRC-IP-SUFFIX'].includes(type)) {
      const bytes: number[] = type.startsWith('SRC-') ? (target.source?.address ?? []) : target.address;
      return bytes.length > 0 ? RuleAddress.inRange(bytes, payload, type.endsWith('SUFFIX')) : null;
    }
    return null;
  }

  static testMatch(rawInput: string, rules: LexiRuleEntry[], english: boolean = false,
    context: LexiRuleContext = {}): LexiRuleMatchResult {
    const dst: RuleEndpoint | null = RuleAddress.endpoint(rawInput);
    const source: string = context.source?.trim() ?? '';
    const src: RuleEndpoint | null = source ? RuleAddress.endpoint(source, true) : null;
    const resolved: string = context.resolvedIp?.trim() ?? '';
    const address: number[] = resolved ? RuleAddress.bytes(resolved) : [];
    const result: LexiRuleMatchResult = {
      matched: false, rule: null, normalizedInput: '', skippedDynamicRules: 0, note: ''
    };
    if (!dst || (source && !src) || (resolved && !address.length)) {
      result.note = english ? 'Check the host, IP address and port. Use [IPv6]:port with a port number.'
        : '请检查域名、IP 地址和端口。IPv6 带端口时请使用 [地址]:端口。';
      return result;
    }
    result.normalizedInput = dst.host;
    const target: RuleTestTarget = {
      destination: dst, source: src, address: dst.address.length ? dst.address : address,
      network: context.network ?? '', processName: context.processName?.trim().toLowerCase() ?? '',
      inboundType: context.inboundType?.trim().toLowerCase() ?? ''
    };
    const skipped: string[] = [];
    for (const rule of rules) {
      if (rule.disabled) { continue; }
      const type: string = RuleMatcher.canonicalType(rule.ruleType);
      const outcome: boolean | null = RuleMatcher.evaluate(type, rule.payload, target, 0);
      if (outcome === null) {
        result.skippedDynamicRules++;
        if (skipped.length < 3) { skipped.push('#' + (rule.index + 1) + ' ' + type); }
      } else if (outcome && rule.targetProxy !== 'PASS-RULE') {
        result.matched = true;
        result.rule = rule;
        break;
      }
    }
    if (!result.matched) {
      result.note = english ? 'No static rule matched. ' : '未命中可判定的静态规则。';
    }
    if (skipped.length) {
      result.note += english
        ? 'Skipped ' + result.skippedDynamicRules + ' earlier rules requiring context or the core (' +
          skipped.join(', ') + '). The live route may differ.'
        : '前面有 ' + result.skippedDynamicRules + ' 条规则缺少条件或需内核判定（' +
          skipped.join('、') + '），实际分流可能不同。';
    }
    return result;
  }
}
