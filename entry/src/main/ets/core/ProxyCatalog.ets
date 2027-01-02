import type { ProxiesSortKind, ProxyGroupItem, ProxyNodeItem } from './CoreProtocol';
import { YamlProfileParser } from './YamlProfileParser';

export interface ProxyFilter {
  keyword: string;
  onlyFavorites: boolean;
  protocol: string;
  region: string;
  hideTimeout: boolean;
}

export type GroupKindFilter = 'all' | 'manual' | 'automatic' | 'balance';

export interface ProxyGroupMatch {
  id: string;
  name: string;
  type: string;
  selected: string;
  total: number;
  count: number;
  examples: string[];
  canSelect: boolean;
}

export interface ProxyGroupSearch {
  groups: ProxyGroupMatch[];
  matches: number;
}

interface ProxyListSection {
  group: ProxyGroupItem;
  start: number;
  header: boolean;
  expanded: boolean;
  members: ProxyNodeItem[];
}

export interface ProxyListRow {
  groupId: string;
  groupName: string;
  groupType: string;
  icon: string;
  selected: string;
  expanded: boolean;
  count: number;
  offset: number;
  nodes: ProxyNodeItem[];
}

// Store one section per group. Only the rows requested by ArkUI allocate
// cells, even when several expanded groups share thousands of members.
export class ProxyListLayout {
  private sections: ProxyListSection[] = [];
  private columns: number;
  length: number = 0;

  constructor(columns: number) {
    this.columns = Math.max(1, Math.floor(columns));
  }

  // Tabs have no repeated header and show their empty state outside the list.
  static tab(group: ProxyGroupItem, members: ProxyNodeItem[], columns: number): ProxyListLayout {
    const result: ProxyListLayout = new ProxyListLayout(columns);
    result.sections.push({ group: group, start: 0, header: false, expanded: true, members: members });
    result.length = Math.ceil(members.length / result.columns);
    return result;
  }

  add(group: ProxyGroupItem, expanded: boolean, members: ProxyNodeItem[]): void {
    this.sections.push({ group: group, start: this.length, header: true, expanded: expanded, members: members });
    this.length += 1 + (expanded ? Math.max(1, Math.ceil(members.length / this.columns)) : 0);
  }

  indexOf(groupId: string): number {
    const section: ProxyListSection | undefined =
      this.sections.find((item: ProxyListSection): boolean => item.group.id === groupId);
    return section?.start ?? -1;
  }

  memberRow(groupId: string, name: string): number {
    const section: ProxyListSection | undefined =
      this.sections.find((item: ProxyListSection): boolean => item.group.id === groupId);
    if (!section || !section.expanded) { return -1; }
    const member: number = section.members.findIndex((node: ProxyNodeItem): boolean => node.name === name);
    return member < 0 ? -1 : section.start + (section.header ? 1 : 0) + Math.floor(member / this.columns);
  }

  row(index: number): ProxyListRow {
    let low: number = 0;
    let high: number = this.sections.length;
    while (low + 1 < high) {
      const mid: number = Math.floor((low + high) / 2);
      if (this.sections[mid].start <= index) { low = mid; }
      else { high = mid; }
    }
    const section: ProxyListSection = this.sections[low];
    const group: ProxyGroupItem = section.group;
    const relative: number = index - section.start - (section.header ? 1 : 0);
    const offset: number = relative < 0 ? -1 : relative * this.columns;
    return {
      groupId: group.id, groupName: group.name, groupType: group.groupType, icon: group.iconText,
      selected: group.selectedName, expanded: section.expanded, count: section.members.length, offset: offset,
      nodes: offset < 0 ? [] : section.members.slice(offset, offset + this.columns)
    };
  }
}

// A single filter implementation keeps tab, list, directory and delay-test
// results in agreement. Each pass looks up and checks a shared node once.
export class ProxyCatalog {
  private query: ProxyFilter;
  private keyword: string;
  private favorites: Set<string>;
  private matching: Map<string, ProxyNodeItem | null> = new Map<string, ProxyNodeItem | null>();
  private lookup: (name: string) => ProxyNodeItem | null;

  constructor(query: ProxyFilter, favorites: string[], lookup: (name: string) => ProxyNodeItem | null) {
    this.query = query;
    this.keyword = query.keyword.trim().toLowerCase();
    this.favorites = new Set<string>(favorites);
    this.lookup = lookup;
  }

  static filtered(query: ProxyFilter): boolean {
    return !!query.keyword.trim() || query.onlyFavorites || query.protocol !== 'ALL' ||
      query.region !== 'ALL' || query.hideTimeout;
  }

  private resolve(name: string): ProxyNodeItem | null {
    const cached: ProxyNodeItem | null | undefined = this.matching.get(name);
    if (cached !== undefined) { return cached; }
    const node: ProxyNodeItem = this.lookup(name) ?? {
      id: 'ref_' + name, name: name, protocol: name === 'DIRECT' || name === 'REJECT' ? name : 'Group',
      regionCode: YamlProfileParser.inferRegionFromName(name), server: '', port: 0,
      udp: true, delayMs: 0, isTesting: false, providerName: 'Profile'
    };
    const accepted: boolean = (!this.query.onlyFavorites || this.favorites.has(node.name)) &&
      (!this.query.hideTimeout || node.delayMs >= 0) &&
      (this.query.protocol === 'ALL' || node.protocol === this.query.protocol) &&
      (this.query.region === 'ALL' || node.regionCode === this.query.region) &&
      (!this.keyword || node.name.toLowerCase().includes(this.keyword) || node.protocol.toLowerCase().includes(this.keyword));
    this.matching.set(name, accepted ? node : null);
    return accepted ? node : null;
  }

  members(group: ProxyGroupItem, sort: ProxiesSortKind): ProxyNodeItem[] {
    const first: ProxyNodeItem[] = [];
    const rest: ProxyNodeItem[] = [];
    for (const name of group.nodeNames) {
      const node: ProxyNodeItem | null = this.resolve(name);
      if (node) {
        if (this.favorites.has(name)) { first.push(node); }
        else { rest.push(node); }
      }
    }
    if (sort !== 'none') {
      const compare = (a: ProxyNodeItem, b: ProxyNodeItem): number => {
        if (sort === 'name') { return a.name.localeCompare(b.name); }
        return (a.delayMs <= 0 ? 999999 : a.delayMs) - (b.delayMs <= 0 ? 999999 : b.delayMs);
      };
      first.sort(compare);
      rest.sort(compare);
    }
    return first.length === 0 ? rest : first.concat(rest);
  }

  layout(groups: ProxyGroupItem[], expanded: string[], columns: number, sort: ProxiesSortKind): ProxyListLayout {
    const open: Set<string> = new Set<string>(expanded);
    const list: ProxyListLayout = new ProxyListLayout(columns);
    for (const group of groups) {
      const show: boolean = open.has(group.id);
      list.add(group, show, show ? this.members(group, sort) : []);
    }
    return list;
  }

  private include(group: ProxyGroupItem, kind: GroupKindFilter, name: string): boolean {
    if (name && !group.name.toLowerCase().includes(name)) { return false; }
    if (kind === 'manual') { return group.groupType === 'Selector'; }
    if (kind === 'balance') { return group.groupType === 'LoadBalance'; }
    if (kind === 'automatic') { return group.groupType === 'URLTest' || group.groupType === 'Fallback'; }
    return true;
  }

  // A confirmation dialog can remain open while a delay test or a live
  // selection changes. Recheck uniqueness and the old exit in that group.
  async stillMatches(item: ProxyGroupMatch, group: ProxyGroupItem, name: string, kind: GroupKindFilter,
    current: () => boolean): Promise<boolean> {
    if (!item.canSelect || item.id !== group.id || item.name !== group.name ||
      item.type !== group.groupType || item.selected !== group.selectedName) { return false; }
    const fresh: ProxyGroupSearch | null = await this.search([group], name, kind, current);
    if (!fresh || fresh.groups.length !== 1) { return false; }
    const match: ProxyGroupMatch = fresh.groups[0];
    return match.canSelect && match.examples[0] === item.examples[0] && group.selectedName === item.selected;
  }

  async search(groups: ProxyGroupItem[], groupName: string, kind: GroupKindFilter,
    current: () => boolean): Promise<ProxyGroupSearch | null> {
    const name: string = groupName.trim().toLowerCase();
    const filtered: boolean = ProxyCatalog.filtered(this.query);
    const results: ProxyGroupMatch[] = [];
    const distinct: Set<string> = new Set<string>();
    let start: number = Date.now();
    let checked: number = 0;
    for (const group of groups) {
      if (!current()) { return null; }
      if (!this.include(group, kind, name)) { continue; }
      const examples: string[] = [];
      let count: number = 0;
      for (const member of group.nodeNames) {
        // Yield during a large include-all expansion. A new query or a
        // replaced profile cancels the old scan before publishing anything.
        if (++checked % 1024 === 0 && Date.now() - start >= 8) {
          await new Promise<void>((resume: () => void): void => { setTimeout(resume, 0); });
          if (!current()) { return null; }
          start = Date.now();
        }
        if (filtered && !this.resolve(member)) { continue; }
        count++;
        distinct.add(member);
        if (examples.length < 3) { examples.push(member); }
      }
      if (!count && filtered) { continue; }
      const canSelect: boolean = (!!this.keyword || this.query.onlyFavorites || this.query.protocol !== 'ALL' ||
        this.query.region !== 'ALL') && count === 1 && group.groupType !== 'LoadBalance' &&
        group.selectedName !== examples[0];
      results.push({
        id: group.id, name: group.name, type: group.groupType, selected: group.selectedName,
        total: group.nodeNames.length, count: count, examples: examples, canSelect: canSelect
      });
    }
    return current() ? { groups: results, matches: distinct.size } : null;
  }
}

export interface ProxyRowRequest {
  groups: ProxyGroupItem[];
  current: ProxyGroupItem;
  nodes: ProxyNodeItem[];
  favorites: string[];
  filter: ProxyFilter;
  sort: ProxiesSortKind;
  expanded: string[];
  columns: number;
  tab: boolean;
  delays: number;
  language: string;
  size: string;
}

export interface ProxyRows {
  layout: ProxyListLayout;
  tabCount: number;
}

// Keep only the current layout. A progress tick can repaint delay values
// without sorting the same membership again. The store replaces the arrays
// on a profile reload and increments its delay revision for live samples.
export class ProxyRowCache {
  private groups: ProxyGroupItem[] | null = null;
  private nodes: ProxyNodeItem[] | null = null;
  private membership: string = '';
  private presentation: string = '';
  private rows: ProxyRows | null = null;

  clear(): void {
    this.groups = null;
    this.nodes = null;
    this.rows = null;
    this.membership = '';
    this.presentation = '';
  }

  update(input: ProxyRowRequest, lookup: (name: string) => ProxyNodeItem | null): ProxyRows | null {
    const q: ProxyFilter = input.filter;
    const filters: string[] = [
      q.keyword.trim().toLowerCase(), String(q.onlyFavorites), q.protocol, q.region, String(q.hideTimeout),
      input.sort, String(input.columns), input.tab ? 'tab' : 'list',
      input.tab ? input.current.id : JSON.stringify(input.expanded),
      JSON.stringify(input.favorites), String(input.nodes.length),
      input.sort === 'delay' || q.hideTimeout ? String(input.delays) : ''
    ];
    const membership: string = JSON.stringify(filters);
    const labels: string[] = input.tab ? [input.current.selectedName] :
      input.groups.map((group: ProxyGroupItem): string => group.selectedName);
    const presentation: string = JSON.stringify([input.language, input.size, String(input.delays)].concat(labels));
    if (this.rows && input.groups === this.groups && input.nodes === this.nodes && membership === this.membership) {
      if (presentation === this.presentation) { return null; }
      this.presentation = presentation;
      return this.rows;
    }
    const catalog: ProxyCatalog = new ProxyCatalog(q, input.favorites, lookup);
    if (input.tab) {
      const items: ProxyNodeItem[] = catalog.members(input.current, input.sort);
      this.rows = { layout: ProxyListLayout.tab(input.current, items, input.columns), tabCount: items.length };
    } else {
      this.rows = {
        layout: catalog.layout(input.groups, input.expanded, input.columns, input.sort), tabCount: 0
      };
    }
    this.groups = input.groups;
    this.nodes = input.nodes;
    this.membership = membership;
    this.presentation = presentation;
    return this.rows;
  }
}
