import type { OverrideRuleItem } from './CoreProtocol';

export interface LexiRuleEntry {
  index: number;
  ruleType: string;
  payload: string;
  targetProxy: string;
  hitCount: number;
  disabled: boolean;
  source: 'override' | 'profile' | 'live';
}

export interface LexiRuleMatchResult {
  matched: boolean;
  rule: LexiRuleEntry | null;
  normalizedInput: string;
  skippedDynamicRules: number;
  note: string;
}

export class RuleMatcher {
  private static readonly DYNAMIC_TYPES: string[] = ['GEOIP', 'GEOSITE', 'RULE-SET', 'PROCESS-NAME', 'PROCESS-PATH'];

  private static stripQuotes(raw: string): string {
    const trimmed: string = raw.trim();
    if (trimmed.length >= 2 &&
      ((trimmed.startsWith('"') && trimmed.endsWith('"')) ||
        (trimmed.startsWith('\'') && trimmed.endsWith('\'')))) {
      return trimmed.substring(1, trimmed.length - 1).trim();
    }
    return trimmed;
  }

  private static parseRuleLine(rawLine: string, idx: number, source: 'override' | 'profile'): LexiRuleEntry | null {
    const cleaned: string = RuleMatcher.stripQuotes(rawLine);
    if (cleaned.length === 0) {
      return null;
    }
    const parts: string[] = cleaned.split(',').map((segment: string): string => segment.trim());
    if (parts.length < 2) {
      return null;
    }
    const ruleType: string = parts[0].toUpperCase();
    if (ruleType === 'MATCH' || ruleType === 'FINAL') {
      return {
        index: idx,
        ruleType: ruleType,
        payload: '',
        targetProxy: parts[1],
        hitCount: 0,
        disabled: false,
        source: source
      };
    }
    if (parts.length < 3) {
      return null;
    }
    return {
      index: idx,
      ruleType: ruleType,
      payload: parts[1],
      targetProxy: parts[2],
      hitCount: 0,
      disabled: false,
      source: source
    };
  }

  static parseYamlRules(yaml: string): LexiRuleEntry[] {
    if (yaml.trim().length === 0) {
      return [];
    }
    const lines: string[] = yaml.replace(/^\uFEFF/, '').split(/\r?\n/);
    const entries: LexiRuleEntry[] = [];
    let inRules: boolean = false;
    for (let i: number = 0; i < lines.length; i++) {
      const line: string = lines[i];
      const trimmed: string = line.trim();
      if (trimmed.length === 0 || trimmed.startsWith('#')) {
        continue;
      }
      const isRootLine: boolean = !/^\s/.test(line) && !trimmed.startsWith('-');
      if (isRootLine) {
        inRules = /^rules\s*:/i.test(trimmed);
        continue;
      }
      if (!inRules) {
        continue;
      }
      if (!trimmed.startsWith('-')) {
        continue;
      }
      let rawItem: string = trimmed.substring(1).trim();
      // Strip trailing inline comment outside quotes.
      const commentIdx: number = rawItem.indexOf(' #');
      if (commentIdx >= 0) {
        rawItem = rawItem.substring(0, commentIdx).trim();
      }
      const parsed: LexiRuleEntry | null = RuleMatcher.parseRuleLine(rawItem, entries.length, 'profile');
      if (parsed !== null) {
        entries.push(parsed);
      }
    }
    return entries;
  }

  static combineRules(
    overrides: OverrideRuleItem[],
    profileYaml: string,
    liveRules?: LexiRuleEntry[]
  ): LexiRuleEntry[] {
    if (liveRules !== undefined && liveRules.length > 0) {
      return liveRules;
    }
    const combined: LexiRuleEntry[] = [];
    for (let i: number = 0; i < overrides.length; i++) {
      const rule: OverrideRuleItem = overrides[i];
      if (!rule.enabled) {
        continue;
      }
      combined.push({
        index: combined.length,
        ruleType: rule.ruleType.toUpperCase(),
        payload: rule.payload,
        targetProxy: rule.targetGroup,
        hitCount: 0,
        disabled: false,
        source: 'override'
      });
    }
    const profileRules: LexiRuleEntry[] = RuleMatcher.parseYamlRules(profileYaml);
    for (let i: number = 0; i < profileRules.length; i++) {
      const entry: LexiRuleEntry = profileRules[i];
      combined.push({
        index: combined.length,
        ruleType: entry.ruleType,
        payload: entry.payload,
        targetProxy: entry.targetProxy,
        hitCount: 0,
        disabled: false,
        source: 'profile'
      });
    }
    return combined;
  }

  private static parseIpv4ToUint32(ip: string): number {
    const parts: string[] = ip.split('.');
    if (parts.length !== 4) {
      return -1;
    }
    let result: number = 0;
    for (let i: number = 0; i < 4; i++) {
      if (!/^\d{1,3}$/.test(parts[i])) {
        return -1;
      }
      const octet: number = Number(parts[i]);
      if (octet < 0 || octet > 255) {
        return -1;
      }
      result = (result * 256) + octet;
    }
    return result;
  }

  private static matchIpv4Cidr(ip: string, cidr: string): boolean {
    const ipVal: number = RuleMatcher.parseIpv4ToUint32(ip);
    if (ipVal < 0) {
      return false;
    }
    const slashIdx: number = cidr.indexOf('/');
    const baseIp: string = slashIdx >= 0 ? cidr.substring(0, slashIdx) : cidr;
    const prefixLen: number = slashIdx >= 0 ? Number(cidr.substring(slashIdx + 1)) : 32;
    if (!Number.isInteger(prefixLen) || prefixLen < 0 || prefixLen > 32) {
      return false;
    }
    const baseVal: number = RuleMatcher.parseIpv4ToUint32(baseIp);
    if (baseVal < 0) {
      return false;
    }
    if (prefixLen === 0) {
      return true;
    }
    const mask: number = prefixLen === 32 ? 0xffffffff : ((0xffffffff << (32 - prefixLen)) >>> 0);
    return ((ipVal >>> 0) & mask) === ((baseVal >>> 0) & mask);
  }

  private static matchRule(normalized: string, isIpv4: boolean, isIpv6: boolean, rule: LexiRuleEntry): boolean {
    const type: string = rule.ruleType.toUpperCase();
    const payload: string = rule.payload.trim().toLowerCase();
    if (type === 'MATCH' || type === 'FINAL') {
      return true;
    }
    if (type === 'DOMAIN') {
      return !isIpv4 && !isIpv6 && normalized === payload;
    }
    if (type === 'DOMAIN-SUFFIX') {
      if (isIpv4 || isIpv6 || payload.length === 0) {
        return false;
      }
      return normalized === payload || normalized.endsWith('.' + payload);
    }
    if (type === 'DOMAIN-KEYWORD') {
      return !isIpv4 && !isIpv6 && payload.length > 0 && normalized.includes(payload);
    }
    if (type === 'DOMAIN-REGEX') {
      if (isIpv4 || isIpv6 || payload.length === 0) {
        return false;
      }
      try {
        return new RegExp(rule.payload, 'i').test(normalized);
      } catch (_regexErr) {
        return false;
      }
    }
    if (type === 'IP-CIDR' || type === 'SRC-IP-CIDR') {
      return isIpv4 && RuleMatcher.matchIpv4Cidr(normalized, payload);
    }
    if (type === 'IP-CIDR6') {
      if (!isIpv6) {
        return false;
      }
      const slashIdx: number = payload.indexOf('/');
      const base: string = slashIdx >= 0 ? payload.substring(0, slashIdx) : payload;
      return normalized === base || (base.endsWith('::') && normalized.startsWith(base.substring(0, base.length - 1)));
    }
    return false;
  }

  static testMatch(rawInput: string, rules: LexiRuleEntry[], english: boolean = false): LexiRuleMatchResult {
    let clean: string = rawInput.trim().replace(/^https?:\/\//i, '').split('/')[0].trim();
    if (clean.startsWith('[') && clean.includes(']')) {
      clean = clean.substring(1, clean.indexOf(']'));
    } else if (!clean.includes('::') && clean.indexOf(':') === clean.lastIndexOf(':') && clean.includes(':')) {
      clean = clean.split(':')[0];
    }
    clean = clean.trim().toLowerCase();
    if (clean.length === 0) {
      return {
        matched: false,
        rule: null,
        normalizedInput: '',
        skippedDynamicRules: 0,
        note: english ? 'Enter a domain or IP address to test.' : '请输入要测试的域名或 IP 地址。'
      };
    }
    const isIpv4: boolean = RuleMatcher.parseIpv4ToUint32(clean) >= 0;
    const isIpv6: boolean = !isIpv4 && clean.includes(':') && /^[0-9a-f:]+$/.test(clean);
    let skippedDynamic: number = 0;

    for (let i: number = 0; i < rules.length; i++) {
      const rule: LexiRuleEntry = rules[i];
      if (rule.disabled) {
        continue;
      }
      if (RuleMatcher.DYNAMIC_TYPES.includes(rule.ruleType.toUpperCase())) {
        skippedDynamic++;
        continue;
      }
      if (RuleMatcher.matchRule(clean, isIpv4, isIpv6, rule)) {
        const dynamicHint: string = skippedDynamic > 0
          ? (english
            ? `Note: ${skippedDynamic} GeoIP/GeoSite/Rule-Set rules above require live kernel database lookup.`
            : `提示：此规则前有 ${skippedDynamic} 条 GeoIP / GeoSite / Rule-Set 规则需由内核运行期数据库判定。`)
          : '';
        return {
          matched: true,
          rule: rule,
          normalizedInput: clean,
          skippedDynamicRules: skippedDynamic,
          note: dynamicHint
        };
      }
    }

    return {
      matched: false,
      rule: null,
      normalizedInput: clean,
      skippedDynamicRules: skippedDynamic,
      note: skippedDynamic > 0
        ? (english
          ? `No static domain/IP rule matched (${skippedDynamic} GeoIP/GeoSite/Rule-Set rules skipped locally).`
          : `未命中静态域名/IP 规则（本地跳过了 ${skippedDynamic} 条 GeoIP/GeoSite/Rule-Set 规则）。`)
        : (english ? 'No matching rule in current configuration.' : '当前规则列表中无匹配项。')
    };
  }
}
