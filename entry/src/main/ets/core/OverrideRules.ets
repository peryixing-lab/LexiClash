import type { OverrideRuleItem } from './CoreProtocol';
import { RuleAddress, RuleEndpoint } from './RuleAddress';

export type OverrideAction = 'save' | 'remove' | 'toggle' | 'up' | 'down' | 'quic' | 'stun' | 'lan' | 'services';

export interface OverrideChange {
  kind: OverrideAction;
  id?: string;
  rule?: OverrideRuleItem;
  profileOnly?: boolean;
}

export interface OverridePlan {
  items: OverrideRuleItem[];
  blockStun: boolean;
}

export class OverrideRules {
  static readonly TYPES: string[] = [
    'DOMAIN-SUFFIX', 'DOMAIN', 'DOMAIN-KEYWORD', 'DOMAIN-WILDCARD', 'IP-CIDR', 'IP-CIDR6',
    'SRC-IP-CIDR', 'DST-PORT', 'SRC-PORT', 'NETWORK', 'PROCESS-NAME', 'GEOIP', 'GEOSITE'
  ];
  private static readonly QUIC: string = '((NETWORK,UDP),(DST-PORT,443))';

  static applies(item: OverrideRuleItem, profileId: string): boolean {
    return !item.profileId || item.profileId === profileId;
  }

  static canSkipResolve(type: string): boolean {
    return type === 'GEOIP' || type === 'IP-CIDR' || type === 'IP-CIDR6';
  }

  static validTarget(name: string): boolean {
    return !!name && name.trim() === name && !/[,\x00-\x1f\x7f]/.test(name);
  }

  private static copy(item: OverrideRuleItem): OverrideRuleItem {
    return {
      id: item.id, ruleType: item.ruleType, payload: item.payload, targetGroup: item.targetGroup,
      enabled: item.enabled, noResolve: item.noResolve, profileId: item.profileId
    };
  }

  // A GEOSITE rule accepts one set. The legacy Apple/Microsoft preset stored both in
  // one value, which the core interpreted as a proxy named "microsoft". Expand at compile time.
  static effective(items: OverrideRuleItem[], profileId: string): OverrideRuleItem[] {
    const result: OverrideRuleItem[] = [];
    for (const rule of items) {
      if (!rule.enabled || !OverrideRules.applies(rule, profileId)) { continue; }
      if (rule.ruleType === 'GEOSITE' && rule.payload.includes(',')) {
        for (const category of rule.payload.split(',')) {
          const item: OverrideRuleItem = OverrideRules.copy(rule);
          item.payload = category.trim();
          if (item.payload) { result.push(item); }
        }
      } else {
        result.push(rule);
      }
    }
    return result;
  }

  static lines(items: OverrideRuleItem[], profileId: string): string[] {
    return OverrideRules.effective(items, profileId).map((rule: OverrideRuleItem): string =>
      rule.ruleType + ',' + (rule.ruleType === 'MATCH' ? '' : rule.payload + ',') + rule.targetGroup +
        (rule.noResolve ? ',no-resolve' : ''));
  }

  private static validPort(value: string): boolean {
    const parts: string[] = value.split('/');
    if (parts.length > 28) { return false; }
    for (const part of parts) {
      if (!/^\d{1,5}(-\d{1,5})?$/.test(part)) { return false; }
      const numbers: string[] = part.split('-');
      const start: number = Number(numbers[0]);
      const end: number = Number(numbers[numbers.length - 1]);
      if (start < 1 || end > 65535 || start > end) { return false; }
    }
    return true;
  }

  static normalized(rule: OverrideRuleItem, targets: string[], english: boolean): OverrideRuleItem {
    const result: OverrideRuleItem = OverrideRules.copy(rule);
    const type: string = rule.ruleType.trim().toUpperCase();
    let value: string = rule.payload.trim();
    const target: string = rule.targetGroup.trim();
    if (!OverrideRules.validTarget(target) || !targets.includes(target)) {
      throw new Error(english ? 'Choose an available outbound target.' : '请选择此配置中可用的出站策略。');
    }
    if (!value || value.length > 1024 || /[\x00-\x1f\x7f]/.test(value) ||
      (value.includes(',') && type !== 'GEOSITE' && type !== 'AND')) {
      throw new Error(english ? 'Check the rule value and remove any extra fields.' : '请检查规则内容，去掉多余的字段。');
    }
    if (type === 'DOMAIN' || type === 'DOMAIN-SUFFIX' || type === 'DOMAIN-WILDCARD') {
      value = value.toLowerCase().replace(/\.$/, '');
      if (type === 'DOMAIN-SUFFIX') { value = value.replace(/^\+?\./, ''); }
      const clean: string = type === 'DOMAIN-WILDCARD' ? value.replace(/[?*]/g, 'x') : value;
      const host: RuleEndpoint | null = RuleAddress.endpoint(clean);
      if (!host || host.address.length || host.host !== clean || /[!$&()*+;=~'"<>^|`{}]/.test(clean)) {
        throw new Error(english ? 'Use a host name without URL, port or path.' : '请填写域名，去掉协议、端口和路径。');
      }
    } else if (type === 'DOMAIN-KEYWORD') {
      if (/[\s/:?#]/.test(value)) { throw new Error(english ? 'Invalid domain keyword.' : '请输入有效的域名关键词。'); }
      value = value.toLowerCase();
    } else if (['IP-CIDR', 'IP-CIDR6', 'SRC-IP-CIDR'].includes(type)) {
      const bytes: number[] = RuleAddress.bytes(value.split('/')[0]);
      if ((type === 'IP-CIDR' && bytes.length !== 4) || (type === 'IP-CIDR6' && bytes.length !== 16) ||
        !RuleAddress.inRange(bytes, value)) {
        throw new Error(english ? 'Check the IP version and prefix length.' : '请检查 IP 版本、地址和前缀长度。');
      }
      if (!value.includes('/')) { value += '/' + bytes.length * 8; }
    } else if (type === 'DST-PORT' || type === 'SRC-PORT') {
      if (!OverrideRules.validPort(value)) {
        throw new Error(english ? 'Use ports 1–65535, for example 80/443/8000-8100.' :
          '端口范围为 1–65535，可填写 80/443/8000-8100。');
      }
    } else if (type === 'NETWORK') {
      value = value.toUpperCase();
      if (value !== 'TCP' && value !== 'UDP') { throw new Error(english ? 'Use TCP or UDP.' : '请选择 TCP 或 UDP。'); }
    } else if (type === 'GEOIP') {
      value = value.toUpperCase();
      if (!/^[A-Z0-9_-]+$/.test(value)) { throw new Error(english ? 'Invalid GEOIP code.' : '请输入有效的 GEOIP 代码。'); }
    } else if (type === 'GEOSITE') {
      const names: string[] = value.toLowerCase().split(',').map((part: string): string => part.trim());
      if (names.some((name: string): boolean => !/^[a-z0-9_!@.-]+$/.test(name))) {
        throw new Error(english ? 'Invalid GEOSITE category.' : '请输入有效的 GEOSITE 分类。');
      }
      value = Array.from(new Set<string>(names)).join(',');
    } else if (type !== 'PROCESS-NAME' && !(type === 'AND' && value === OverrideRules.QUIC)) {
      throw new Error(english ? 'Unsupported rule type.' : '该规则类型暂不支持编辑。');
    }
    result.ruleType = type;
    result.payload = value;
    result.targetGroup = target;
    result.noResolve = OverrideRules.canSkipResolve(type) && rule.noResolve;
    return result;
  }

  private static shortcut(kind: OverrideAction, scope: string): OverrideRuleItem {
    const item: OverrideRuleItem = {
      id: '', ruleType: 'DST-PORT', payload: '3478', targetGroup: 'REJECT', noResolve: false,
      enabled: true, profileId: scope
    };
    if (kind === 'quic') { item.ruleType = 'AND'; item.payload = OverrideRules.QUIC; }
    if (kind === 'lan') {
      item.ruleType = 'GEOIP'; item.payload = 'LAN'; item.targetGroup = 'DIRECT'; item.noResolve = true;
    }
    if (kind === 'services') {
      item.ruleType = 'GEOSITE'; item.payload = 'apple,microsoft'; item.targetGroup = 'DIRECT';
    }
    return item;
  }

  // Build a new array first. On a failed hot reload the UI and the saved rules stay in sync.
  static plan(current: OverrideRuleItem[], blockStun: boolean, profileId: string, targets: string[],
    change: OverrideChange, english: boolean): OverridePlan {
    const items: OverrideRuleItem[] = current.slice();
    const result: OverridePlan = { items: items, blockStun: blockStun };
    const stale: string = english ? 'This rule changed. Reopen the editor.' : '规则已变更，请重新打开编辑器。';
    const index: number = items.findIndex((entry: OverrideRuleItem): boolean =>
      entry.id === change.id && OverrideRules.applies(entry, profileId));
    if (change.id && index < 0) { throw new Error(stale); }
    if (change.kind === 'up' || change.kind === 'down') {
      if (index < 0) { throw new Error(stale); }
      const step: number = change.kind === 'up' ? -1 : 1;
      let other: number = index + step;
      while (other >= 0 && other < items.length && !OverrideRules.applies(items[other], profileId)) { other += step; }
      if (other >= 0 && other < items.length) {
        const item: OverrideRuleItem = items.splice(index, 1)[0];
        items.splice(other, 0, item);
      }
      return result;
    }
    if (change.kind === 'remove' || change.kind === 'toggle') {
      if (index < 0) { throw new Error(stale); }
      if (change.kind === 'remove') { items.splice(index, 1); }
      else {
        const next: OverrideRuleItem = OverrideRules.copy(items[index]);
        next.enabled = !next.enabled;
        items[index] = next.enabled ? OverrideRules.normalized(next, targets, english) : next;
      }
      return result;
    }
    const scope: string = change.profileOnly ? profileId : '';
    if (change.kind === 'save' && !change.rule) { throw new Error(stale); }
    const draft: OverrideRuleItem = change.kind === 'save' && change.rule ?
      change.rule : OverrideRules.shortcut(change.kind, scope);
    const item: OverrideRuleItem = OverrideRules.normalized(draft, targets, english);
    item.profileId = scope;
    const duplicate: number = items.findIndex((other: OverrideRuleItem, position: number): boolean =>
      position !== index && (other.profileId ?? '') === scope && other.ruleType === item.ruleType &&
      other.payload.toLowerCase() === item.payload.toLowerCase());
    if (duplicate >= 0) {
      if (change.kind === 'save' || items[duplicate].targetGroup !== item.targetGroup) {
        throw new Error(english ? 'A rule with this condition already exists. Edit it instead.' :
          '相同范围内已有此条件，请编辑原规则。');
      }
      item.id = items[duplicate].id;
      items[duplicate] = item;
    } else if (index >= 0) {
      item.id = items[index].id;
      items[index] = item;
    } else {
      item.id = 'or_' + Date.now() + '_' + Math.floor(Math.random() * 1000000);
      items.unshift(item);
    }
    if (change.kind === 'stun' && !scope) { result.blockStun = true; }
    return result;
  }
}
