import { LexiSavedProxySelection, ProxyGroupItem } from './CoreProtocol';

export type QuickFilter = 'all' | 'favorites' | 'recent';

// The saved route remains authoritative. This bounded, process-only list just lets a
// user go back to a recent choice without exporting a history of node names.
export class QuickNodes {
  private recent: LexiSavedProxySelection[] = [];

  static eligible(group: ProxyGroupItem): boolean {
    return !group.hidden && group.groupType !== 'LoadBalance' && group.nodeNames.length > 0;
  }

  static preferred(groups: ProxyGroupItem[], viewed: string): ProxyGroupItem | undefined {
    return groups.find((g: ProxyGroupItem): boolean => g.id === viewed && QuickNodes.eligible(g)) ??
      groups.find((g: ProxyGroupItem): boolean => g.groupType === 'Selector' && QuickNodes.eligible(g)) ??
      groups.find((g: ProxyGroupItem): boolean => QuickNodes.eligible(g));
  }

  record(profile: string, group: string, previous: string, selected: string): void {
    if (!profile || !group || !selected || previous === selected) { return; }
    const choices: LexiSavedProxySelection[] = [{ profileId: profile, groupName: group, nodeName: selected }];
    if (previous) { choices.push({ profileId: profile, groupName: group, nodeName: previous }); }
    this.recent = choices.concat(this.recent.filter((s: LexiSavedProxySelection): boolean =>
      s.profileId !== profile || s.groupName !== group || (s.nodeName !== selected && s.nodeName !== previous)
    )).slice(0, 64);
  }

  forget(profile: string): void {
    this.recent = this.recent.filter((s: LexiSavedProxySelection): boolean => s.profileId !== profile);
  }

  names(profile: string, group: ProxyGroupItem, favorites: string[], filter: QuickFilter, query: string): string[] {
    if (!QuickNodes.eligible(group)) { return []; }
    const members: Set<string> = new Set<string>(group.nodeNames);
    const keyword: string = query.trim().toLowerCase();
    const result: string[] = [];
    const include = (name: string): void => {
      if (members.delete(name) && (!keyword || name.toLowerCase().includes(keyword))) { result.push(name); }
    };
    if (filter !== 'recent') { favorites.forEach(include); }
    if (filter !== 'favorites') {
      let count: number = 0;
      for (const item of this.recent) {
        if (item.profileId === profile && item.groupName === group.name && members.has(item.nodeName)) {
          include(item.nodeName);
          if (++count >= 8) { break; }
        }
      }
    }
    if (filter === 'all') { group.nodeNames.forEach(include); }
    return result;
  }
}
