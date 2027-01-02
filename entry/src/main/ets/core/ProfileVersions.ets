import type { LocalGroupPin, LocalProxyNames, ProfileSubscriptionModel } from './CoreProtocol';

export type ProfileEditKind = 'update' | 'yaml' | 'nodes' | 'restore';

export interface ProfileVersionInfo {
  id: number;
  savedAt: number;
  before: ProfileEditKind;
  nodes: number;
  groups: number;
  rules: number;
  localNodes: number;
}

export interface ProfileVersion {
  profileId: string;
  info: ProfileVersionInfo;
  yaml: string;
  local?: LocalProxyNames;
  units: number;
}

// Historical configurations may contain credentials. Keep only a short, process-local
// undo stack. UI, logging and backup code receive no YAML from this stack.
export class ProfileVersions {
  private entries: ProfileVersion[] = [];
  private sequence: number = 0;
  private static readonly MAX_ENTRIES: number = 24;
  private static readonly PER_PROFILE: number = 3;
  private static readonly MAX_UNITS: number = 4 * 1024 * 1024;

  static action(kind: ProfileEditKind, en: boolean): string {
    switch (kind) {
      case 'update': return en ? 'Before update' : '订阅更新前';
      case 'yaml': return en ? 'Before YAML edit' : '编辑 YAML 前';
      case 'nodes': return en ? 'Before node edit' : '编辑节点前';
      case 'restore': return en ? 'Before restore' : '恢复前';
    }
  }

  static localCount(local?: LocalProxyNames): number {
    return local ? local.prepend.length + local.append.length : 0;
  }

  static copyNames(local?: LocalProxyNames): LocalProxyNames | undefined {
    if (!local) { return undefined; }
    const names: LocalProxyNames = { prepend: local.prepend.slice(), append: local.append.slice() };
    if (local.groupPins?.length) {
      names.groupPins = local.groupPins.map((pin: LocalGroupPin): LocalGroupPin => {
        return { nodeName: pin.nodeName, groupName: pin.groupName };
      });
    }
    return names;
  }

  private static units(profile: ProfileSubscriptionModel): number {
    let units: number = profile.yamlContent.length;
    if (profile.localProxyNames) {
      for (const name of profile.localProxyNames.prepend) { units += name.length + 1; }
      for (const name of profile.localProxyNames.append) { units += name.length + 1; }
      for (const pin of profile.localProxyNames.groupPins ?? []) {
        units += pin.nodeName.length + pin.groupName.length + 2;
      }
    }
    return units;
  }

  static canSave(profile: ProfileSubscriptionModel): boolean {
    return profile.yamlContent.length > 0 && ProfileVersions.units(profile) <= ProfileVersions.MAX_UNITS;
  }

  static summary(entry: ProfileVersion): ProfileVersionInfo {
    const info: ProfileVersionInfo = entry.info;
    return {
      id: info.id, savedAt: info.savedAt, before: info.before, nodes: info.nodes,
      groups: info.groups, rules: info.rules, localNodes: info.localNodes
    };
  }

  list(profileId: string): ProfileVersionInfo[] {
    return this.entries.filter((entry: ProfileVersion): boolean => entry.profileId === profileId)
      .map((entry: ProfileVersion): ProfileVersionInfo => ProfileVersions.summary(entry));
  }

  find(profileId: string, id: number): ProfileVersion | undefined {
    return this.entries.find((entry: ProfileVersion): boolean => entry.profileId === profileId && entry.info.id === id);
  }

  clear(profileId?: string): void {
    this.entries = profileId === undefined ? [] :
      this.entries.filter((entry: ProfileVersion): boolean => entry.profileId !== profileId);
  }

  // Called after successful validation and runtime acceptance, immediately before replacing the profile.
  save(profile: ProfileSubscriptionModel, next: string, before: ProfileEditKind): void {
    if (profile.yamlContent === next) { return; }
    const kept: ProfileVersion[] = [];
    let total: number = 0;
    let count: number = 0;
    if (ProfileVersions.canSave(profile)) {
      total = ProfileVersions.units(profile);
      kept.push({
        profileId: profile.id,
        yaml: profile.yamlContent,
        local: ProfileVersions.copyNames(profile.localProxyNames),
        units: total,
        info: {
          id: ++this.sequence, savedAt: Date.now(), before: before, nodes: profile.proxiesCount,
          groups: profile.groupsCount, rules: profile.rulesCount, localNodes: ProfileVersions.localCount(profile.localProxyNames)
        }
      });
      count++;
    }
    for (const entry of this.entries) {
      if (entry.profileId === profile.id && (count >= ProfileVersions.PER_PROFILE ||
        entry.yaml === next || entry.yaml === profile.yamlContent)) { continue; }
      if (kept.length >= ProfileVersions.MAX_ENTRIES) { break; }
      if (total + entry.units > ProfileVersions.MAX_UNITS) { continue; }
      if (entry.profileId === profile.id) { count++; }
      kept.push(entry);
      total += entry.units;
    }
    this.entries = kept;
  }
}
