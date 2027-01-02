import type {
  AppAccessItem, ColorStyleKind, DashboardWidgetConfigItem, LexiProxyChainDraft, LexiSavedProxySelection,
  NavBarStyleKind, OutboundModeType, OverrideRuleItem, ProfileSubscriptionModel, ProxiesSortKind, ProxiesViewStyle,
  ProxyChainPlan, ThemeModeKind
} from '../core/CoreProtocol';
import type { LexiAppAccessMode } from '../core/AppAccessControl';
import type { LexiRuntimePolicy } from '../core/RuntimeConfig';
import type { LexiBackupDecodeResult } from '../core/BackupSyncService';
import { LexiTunSettings, TunConfig } from '../core/TunConfig';
import { LogPrivacy } from '../core/LogPrivacy';
import { LocalProxyGroups } from '../core/LocalProxyGroups';
import { ChainPlans } from '../core/ChainPlans';

export interface LexiPersistedState {
  tunSettings?: LexiTunSettings;
  accessControlEnabled?: boolean;
  accessControlMode?: LexiAppAccessMode;
  appAccessList?: AppAccessItem[];
  networkSettings?: LexiRuntimePolicy;
  version: number;
  profiles: ProfileSubscriptionModel[];
  currentProfileId: string;
  chains: LexiProxyChainDraft[];
  selections: LexiSavedProxySelection[];
  localeLang: string;
  themeMode: ThemeModeKind;
  seedColorId: string;
  colorStyle: ColorStyleKind;
  pureBlack: boolean;
  liquidGlass: boolean;
  navBarStyle: NavBarStyleKind;
  dashboardWidgets: DashboardWidgetConfigItem[];
  outboundMode: OutboundModeType;
  proxiesViewStyle: ProxiesViewStyle;
  proxiesSortKind: ProxiesSortKind;
  hideTimeoutProxies: boolean;
  testUrl: string;
  overrideRules: OverrideRuleItem[];
  favoriteNodeNames?: string[];
  webdavUrl?: string;
  webdavUser?: string;
  webdavRemoteDir?: string;
  webdavUseProxy?: boolean;
  autoRun: boolean;
  unifiedDelay?: boolean;
  tcpConcurrent?: boolean;
  autoCloseConnections?: boolean;
  chainWarningAcknowledged?: boolean;
}


export type RestoreMode = 'copy' | 'replace';
export type BackupMatch = 'new' | 'same' | 'changed' | 'name';

export interface BackupProfileRow {
  ordinal: number;
  label: string;
  match: BackupMatch;
  active: boolean;
  nodes: number;
  scopedRules: number;
  localNodes: number;
  savedChains: number;
  remote: boolean;
}

export interface BackupReport {
  encrypted: boolean;
  exported: number;
  appVersion: string;
  current: number;
  replaced: number;
  removed: number;
  removedLabels: string[];
  duplicates: number;
  rules: number;
  favorites: number;
  chains: number;
  savedChains: number;
  scheduled: number;
  rows: BackupProfileRow[];
}

export interface BackupReview {
  error: string;
  report?: BackupReport;
  apply: (mode: RestoreMode, chosen: number[]) => Promise<string>;
  discard: () => void;
}

function validStrings(list: string[]): boolean {
  return Array.isArray(list) && list.every((name: string): boolean => typeof name === 'string');
}

function validNumber(value: number | undefined): boolean {
  return value === undefined || (Number.isSafeInteger(value) && value >= 0);
}

function text(value: string): boolean {
  return typeof value === 'string' && value.trim().length > 0;
}

function stringsOrNone(values: string[] | undefined): boolean {
  return values === undefined || validStrings(values);
}

function allowed(value: string | undefined, options: string[]): boolean {
  return value === undefined || options.includes(value);
}

function safeTitle(label: string): string {
  const safe: string = LogPrivacy.sanitize(label.replace(/[\t\r\n]/g, ' ')).trim();
  if (/[a-z][\w+-]*:\/\//i.test(safe) || /^[\w-]{36,}$/.test(safe)) { return '[…]'; }
  return safe.length > 80 ? safe.slice(0, 79) + '…' : safe;
}

function validProfile(p: ProfileSubscriptionModel): boolean {
  if (!p || !text(p.id) || !text(p.label) || !text(p.yamlContent) || typeof p.url !== 'string') { return false; }
  if (!['url', 'file', 'custom'].includes(p.sourceType) || !allowed(p.updateChannel, ['auto', 'direct', 'proxy'])) {
    return false;
  }
  if (p.localProxyNames !== undefined && (!p.localProxyNames ||
    !validStrings(p.localProxyNames.prepend) || !validStrings(p.localProxyNames.append) ||
    !LocalProxyGroups.valid(p.localProxyNames))) { return false; }
  if (p.savedChains !== undefined && !ChainPlans.valid(p.savedChains)) { return false; }
  if (!validNumber(p.autoUpdateIntervalMinutes) || !validNumber(p.usedUploadBytes) ||
    !validNumber(p.usedDownloadBytes) || !validNumber(p.totalBytes) || !validNumber(p.expireTimestamp) ||
    !validNumber(p.proxiesCount) || !validNumber(p.groupsCount) || !validNumber(p.rulesCount)) { return false; }
  if (p.autoUpdate !== undefined && typeof p.autoUpdate !== 'boolean') { return false; }
  if (p.lastUpdatedText !== undefined && typeof p.lastUpdatedText !== 'string') { return false; }
  return true;
}

function validSettings(s: LexiPersistedState): boolean {
  const policy: LexiRuntimePolicy | undefined = s.networkSettings;
  if (policy !== undefined && (!policy || !validStrings(policy.nameservers) || !validStrings(policy.fallback) ||
    typeof policy.ipv6 !== 'boolean' || typeof policy.blockStun !== 'boolean' || typeof policy.sniffer !== 'boolean' ||
    typeof policy.forceDnsMapping !== 'boolean' || typeof policy.parsePureIp !== 'boolean' ||
    !text(policy.enhancedMode))) { return false; }
  if (s.appAccessList !== undefined && !Array.isArray(s.appAccessList)) { return false; }
  if (s.dashboardWidgets !== undefined && (!Array.isArray(s.dashboardWidgets) ||
    !s.dashboardWidgets.every((w: DashboardWidgetConfigItem): boolean =>
      !!w && text(w.id) && text(w.titleKey) && typeof w.enabled === 'boolean'))) { return false; }
  return allowed(s.themeMode, ['auto', 'dark', 'light']) && allowed(s.navBarStyle, ['floating', 'docked']) &&
    allowed(s.outboundMode, ['rule', 'global', 'direct']) && allowed(s.proxiesViewStyle, ['tab', 'list']) &&
    allowed(s.proxiesSortKind, ['none', 'delay', 'name']) && allowed(s.accessControlMode, ['blacklist', 'whitelist']) &&
    allowed(s.colorStyle, ['vivid', 'tinted', 'soft', 'monochrome']) && stringsOrNone(s.favoriteNodeNames);
}

export class BackupPlan {
  static unavailable(message: string): BackupReview {
    return { error: message, apply: async (): Promise<string> => message, discard: (): void => {} };
  }

  // The envelope, a raw v1 state file and a WebDAV download all use this same model.
  // Nothing is assigned to the running store until every selected record has been checked.
  static prepare(s: LexiPersistedState, en: boolean): string {
    if (!s || s.version !== 1 || !Array.isArray(s.profiles)) {
      return en ? 'Unsupported snapshot or missing profiles.' : '快照版本不受支持或缺少配置列表';
    }
    if (TunConfig.validationError(s.tunSettings ?? TunConfig.defaults())) {
      return en ? 'Invalid TUN settings.' : '快照中的 TUN 配置无效';
    }
    if (!validSettings(s)) { return en ? 'Invalid backup settings.' : '备份中的应用或网络设置格式无效'; }
    const ids: Set<string> = new Set<string>();
    for (let i: number = 0; i < s.profiles.length; i++) {
      const p: ProfileSubscriptionModel = s.profiles[i];
      if (!validProfile(p) || ids.has(p.id)) {
        return en ? 'Invalid or duplicate profile at position ' + (i + 1) : '第 ' + (i + 1) + ' 份配置无效或标识重复';
      }
      ids.add(p.id);
      if (p.savedChains) {
        p.savedChains = p.savedChains.map((plan: ProxyChainPlan): ProxyChainPlan => ChainPlans.copy(plan));
      }
      p.isUpdating = false;
      p.autoUpdate = p.autoUpdate === true;
      p.autoUpdateIntervalMinutes = p.autoUpdateIntervalMinutes || 1440;
      p.lastUpdatedText = p.lastUpdatedText ?? '';
      p.usedUploadBytes = p.usedUploadBytes ?? 0;
      p.usedDownloadBytes = p.usedDownloadBytes ?? 0;
      p.totalBytes = p.totalBytes ?? 0;
      p.expireTimestamp = p.expireTimestamp ?? 0;
      p.proxiesCount = p.proxiesCount ?? 0;
      p.groupsCount = p.groupsCount ?? 0;
      p.rulesCount = p.rulesCount ?? 0;
    }
    s.chains = s.chains ?? [];
    s.selections = s.selections ?? [];
    s.overrideRules = s.overrideRules ?? [];
    if (!Array.isArray(s.chains) || !s.chains.every((chain: LexiProxyChainDraft): boolean => !!chain &&
      ids.has(chain.profileId) && typeof chain.targetGroup === 'string' && validStrings(chain.nodeNames)) ||
      !Array.isArray(s.selections) || !s.selections.every((choice: LexiSavedProxySelection): boolean =>
        !!choice && ids.has(choice.profileId) && text(choice.groupName) && text(choice.nodeName))) {
      return en ? 'Invalid chain or saved node selection.' : '备份中的链式代理或节点选择无效';
    }
    if (!Array.isArray(s.overrideRules) || !s.overrideRules.every((rule: OverrideRuleItem): boolean =>
      !!rule && text(rule.id) && (rule.profileId === undefined || rule.profileId === '' || ids.has(rule.profileId)) &&
        text(rule.ruleType) && typeof rule.payload === 'string' && text(rule.targetGroup) &&
        typeof rule.enabled === 'boolean' && typeof rule.noResolve === 'boolean')) {
      return en ? 'Invalid override rules.' : '备份中的覆写规则无效';
    }
    if (!ids.has(s.currentProfileId)) { s.currentProfileId = s.profiles.length ? s.profiles[0].id : ''; }
    return '';
  }

  static report(incoming: LexiPersistedState, local: LexiPersistedState, decoded: LexiBackupDecodeResult): BackupReport {
    const byId: Map<string, ProfileSubscriptionModel> = new Map<string, ProfileSubscriptionModel>();
    const labels: Set<string> = new Set<string>();
    const scopes: Map<string, number> = new Map<string, number>();
    for (const p of local.profiles) { byId.set(p.id, p); labels.add(p.label); }
    for (const rule of incoming.overrideRules) {
      if (rule.profileId) { scopes.set(rule.profileId, (scopes.get(rule.profileId) ?? 0) + 1); }
    }
    const rows: BackupProfileRow[] = [];
    let duplicates: number = 0;
    let replaced: number = 0;
    let scheduled: number = 0;
    let savedChains: number = 0;
    for (const p of incoming.profiles) {
      const old: ProfileSubscriptionModel | undefined = byId.get(p.id);
      let match: BackupMatch = labels.has(p.label) ? 'name' : 'new';
      if (old) {
        match = old.yamlContent === p.yamlContent && old.url === p.url &&
          JSON.stringify(old.localProxyNames ?? null) === JSON.stringify(p.localProxyNames ?? null) &&
          JSON.stringify(old.savedChains ?? []) === JSON.stringify(p.savedChains ?? []) ? 'same' : 'changed';
        if (match === 'same') { duplicates++; } else { replaced++; }
      }
      if (p.autoUpdate && p.sourceType === 'url') { scheduled++; }
      savedChains += p.savedChains?.length ?? 0;
      rows.push({
        ordinal: rows.length, label: safeTitle(p.label), match: match,
        active: incoming.currentProfileId === p.id, nodes: p.proxiesCount,
        scopedRules: scopes.get(p.id) ?? 0, remote: p.sourceType === 'url', savedChains: p.savedChains?.length ?? 0,
        localNodes: (p.localProxyNames?.prepend.length ?? 0) + (p.localProxyNames?.append.length ?? 0)
      });
    }
    const retained: Set<string> = new Set<string>(incoming.profiles.map((p: ProfileSubscriptionModel): string => p.id));
    const removed: string[] = local.profiles.filter((p: ProfileSubscriptionModel): boolean => !retained.has(p.id))
      .map((p: ProfileSubscriptionModel): string => safeTitle(p.label));
    const time: number = Date.parse(decoded.exportedAt);
    return {
      encrypted: decoded.encrypted, exported: Number.isFinite(time) && time > 0 ? time : 0,
      appVersion: /^[\w.+-]{1,32}$/.test(decoded.appVersion) ? decoded.appVersion : '',
      current: local.profiles.length, replaced: replaced, removed: removed.length, removedLabels: removed,
      duplicates: duplicates, scheduled: scheduled, rules: incoming.overrideRules.length,
      favorites: incoming.favoriteNodeNames?.length ?? 0,
      chains: incoming.chains.filter((c: LexiProxyChainDraft): boolean => c.nodeNames.length > 0).length,
      savedChains: savedChains,
      rows: rows
    };
  }

  // Both objects here are private to a single commit. Only incoming, selected profiles
  // may be relabeled. Preexisting objects stay reference-identical for in-flight edits.
  static appendCopies(target: LexiPersistedState, incoming: LexiPersistedState,
    selected: number[], en: boolean): boolean {
    const chosen: Set<number> = new Set<number>(selected);
    if (!chosen.size || chosen.size !== selected.length || !selected.every((n: number): boolean =>
      Number.isInteger(n) && n >= 0 && n < incoming.profiles.length)) { return false; }

    const mapping: Map<string, string> = new Map<string, string>();
    const ids: Set<string> = new Set<string>();
    const names: Set<string> = new Set<string>();
    target.profiles = target.profiles.slice();
    target.chains = target.chains.slice();
    target.selections = target.selections.slice();
    target.overrideRules = target.overrideRules.slice();
    for (const p of target.profiles) { names.add(p.label); ids.add(p.id); }
    for (const p of incoming.profiles) { ids.add(p.id); }
    for (const rule of target.overrideRules) { ids.add(rule.id); }
    for (const rule of incoming.overrideRules) { ids.add(rule.id); }
    const stamp: string = String(Date.now());
    let sequence: number = 0;
    const unique = (prefix: string): string => {
      let id: string = '';
      do { id = prefix + stamp + '_' + (++sequence); } while (ids.has(id));
      ids.add(id);
      return id;
    };
    const suffixes: Map<string, number> = new Map<string, number>();
    for (let i: number = 0; i < incoming.profiles.length; i++) {
      if (!chosen.has(i)) { continue; }
      const item: ProfileSubscriptionModel = incoming.profiles[i];
      const id: string = unique('prof_copy_');
      mapping.set(item.id, id);
      item.id = id;
      item.autoUpdate = false;
      const base: string = item.label;
      let index: number = suffixes.get(base) ?? 0;
      while (names.has(item.label)) {
        index++;
        const suffix: string = (en ? ' (Copy' : '（副本') + (index === 1 ? '' : ' ' + index) + (en ? ')' : '）');
        item.label = base.slice(0, 80 - suffix.length).replace(/[\uD800-\uDBFF]$/, '') + suffix;
      }
      suffixes.set(base, index);
      names.add(item.label);
      if (!target.profiles.length) { target.currentProfileId = id; }
      target.profiles.push(item);
    }
    for (const chain of incoming.chains) {
      const id: string | undefined = mapping.get(chain.profileId);
      if (id) { target.chains.push({ profileId: id, targetGroup: chain.targetGroup, nodeNames: chain.nodeNames.slice() }); }
    }
    for (const choice of incoming.selections) {
      const id: string | undefined = mapping.get(choice.profileId);
      if (id) { target.selections.push({ profileId: id, groupName: choice.groupName, nodeName: choice.nodeName }); }
    }
    for (const rule of incoming.overrideRules) {
      const id: string | undefined = rule.profileId ? mapping.get(rule.profileId) : undefined;
      if (!id) { continue; }
      target.overrideRules.push({
        id: unique('or_copy_'), profileId: id, ruleType: rule.ruleType, payload: rule.payload,
        targetGroup: rule.targetGroup, noResolve: rule.noResolve, enabled: rule.enabled
      });
    }
    return true;
  }
}
