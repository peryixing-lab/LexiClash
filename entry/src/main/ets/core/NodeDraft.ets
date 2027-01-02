import { taskpool } from '@kit.ArkTS';
import { ClashProfileProxyItem, ClashProxyEntry, ClashUriParser } from './ClashUriParser';
import type { ProfileSubscriptionModel } from './CoreProtocol';
import type { NodeEditReceipt, NodeEditSession, NodeInsertPosition } from './NodeEdits';
import type { NodeDestination } from './NodeImports';

export type DraftView = 'all' | 'local' | 'added' | 'removed';
export type DraftSection = 'original' | 'prepend' | 'append';

interface CatalogEntry {
  name: string;
  protocol: string;
}

interface NodeCatalog {
  nodes: CatalogEntry[];
  groups: string[];
  selectors: string[];
}

interface StagedNode {
  entry: ClashProxyEntry;
  group: string;
}

export interface DraftNodeRow {
  name: string;
  protocol: string;
  address: string;
  section: DraftSection;
  index: number;
  last: boolean;
  local: boolean;
  group: string;
  removed: boolean;
}

export interface DraftRows {
  items: DraftNodeRow[];
  marked: number;
  removable: number;
}

@Concurrent
function readNodeCatalog(text: string): NodeCatalog {
  const nodes: CatalogEntry[] = ClashUriParser.listProfileProxyBlocks(text, true)
    .map((item: ClashProfileProxyItem): CatalogEntry => {
      return { name: item.name, protocol: item.protocol };
    });
  const groups: string[] = [];
  const selectors: string[] = [];
  for (const item of ClashUriParser.listProfileGroupBlocks(text)) {
    groups.push(item.name);
    const type: string = item.protocol.toLowerCase();
    if (type === 'select' || type === 'selector') { selectors.push(item.name); }
  }
  return { nodes: nodes, groups: groups, selectors: selectors };
}

// Keep editing operations independent of what the filtered list happens to show.
// Only staged entries carry credentials. Rows visible to ArkUI contain display fields.
export class NodeDraft {
  private catalog: NodeCatalog;
  private pinned: Set<string>;
  private session: NodeEditSession;
  private label: string;
  private removed: Set<string> = new Set<string>();
  private assigned: Map<string, string> = new Map<string, string>();
  private front: StagedNode[] = [];
  private back: StagedNode[] = [];
  private revision: number = 0;

  private constructor(profile: ProfileSubscriptionModel, session: NodeEditSession, catalog: NodeCatalog) {
    this.catalog = catalog;
    this.session = session;
    this.label = profile.label;
    this.pinned = new Set<string>((profile.localProxyNames?.prepend ?? []).concat(profile.localProxyNames?.append ?? []));
    for (const pin of profile.localProxyNames?.groupPins ?? []) { this.assigned.set(pin.nodeName, pin.groupName); }
  }

  static async open(profile: ProfileSubscriptionModel, session: NodeEditSession): Promise<NodeDraft> {
    const text: string = profile.yamlContent;
    let catalog: NodeCatalog;
    if (text.length >= 32768) {
      try { catalog = await taskpool.execute(readNodeCatalog, text) as NodeCatalog; }
      catch (_error) { catalog = readNodeCatalog(text); }
    } else { catalog = readNodeCatalog(text); }
    return new NodeDraft(profile, session, catalog);
  }

  get addedCount(): number { return this.front.length + this.back.length; }
  get removedCount(): number { return this.removed.size; }
  get hasPinned(): boolean { return this.pinned.size > 0; }
  get remaining(): number { return this.catalog.nodes.length - this.removed.size + this.addedCount; }

  destination(): NodeDestination {
    const snapshot: number = this.revision;
    const occupied: string[] = this.catalog.nodes.map((item: CatalogEntry): string => item.name);
    if (!this.catalog.groups.length) { occupied.push('Proxy'); }
    for (const group of this.catalog.groups) { occupied.push(group); }
    for (const item of this.front) { occupied.push(item.entry.name); }
    for (const item of this.back) { occupied.push(item.entry.name); }
    return { label: this.label, reserved: occupied, groups: this.catalog.selectors.slice(),
      current: (): boolean => this.session.current() && snapshot === this.revision };
  }

  add(entries: ClashProxyEntry[], position: NodeInsertPosition, group: string = ''): boolean {
    if (!entries.length || !this.session.current() || (group && !this.catalog.selectors.includes(group))) { return false; }
    const staged: StagedNode[] = entries.map((entry: ClashProxyEntry): StagedNode => {
      return { entry: entry, group: group };
    });
    if (position === 'prepend') { this.front = staged.concat(this.front); }
    else { this.back = this.back.concat(staged); }
    this.revision++;
    return true;
  }

  changeAdded(row: DraftNodeRow, delta: number): boolean {
    if (row.section === 'original') { return false; }
    const list: StagedNode[] = row.section === 'prepend' ? this.front : this.back;
    const next: number = row.index + delta;
    if (list[row.index]?.entry.name !== row.name || next < 0 || next >= list.length) { return false; }
    const entry: StagedNode = list.splice(row.index, 1)[0];
    if (delta) { list.splice(next, 0, entry); }
    this.revision++;
    return true;
  }

  mark(rows: DraftNodeRow[], remove: boolean): void {
    for (const row of rows) {
      if (row.section !== 'original' || this.catalog.nodes[row.index]?.name !== row.name) { continue; }
      if (remove) { this.removed.add(row.name); }
      else { this.removed.delete(row.name); }
    }
    this.revision++;
  }

  rows(search: string, filter: DraftView): DraftRows {
    const result: DraftRows = { items: [], marked: 0, removable: 0 };
    const query: string = search.trim().toLowerCase();
    const matches = (name: string, protocol: string): boolean =>
      !query || name.toLowerCase().includes(query) || protocol.toLowerCase().includes(query);
    const append = (entries: StagedNode[], section: NodeInsertPosition): void => {
      if (filter !== 'all' && filter !== 'added') { return; }
      for (let i: number = 0; i < entries.length; i++) {
        const item: ClashProxyEntry = entries[i].entry;
        if (!matches(item.name, item.type)) { continue; }
        result.items.push({
          name: item.name, protocol: item.type, section: section, address: item.server + ':' + item.port,
          index: i, last: i === entries.length - 1, local: false, group: entries[i].group, removed: false
        });
      }
    };
    append(this.front, 'prepend');
    if (filter !== 'added') {
      for (let i: number = 0; i < this.catalog.nodes.length; i++) {
        const item: CatalogEntry = this.catalog.nodes[i];
        const local: boolean = this.pinned.has(item.name);
        const deleted: boolean = this.removed.has(item.name);
        if ((filter === 'local' && !local) || (filter === 'removed' && !deleted) || !matches(item.name, item.protocol)) {
          continue;
        }
        result.removable++;
        if (deleted) { result.marked++; }
        result.items.push({
          name: item.name, protocol: item.protocol, section: 'original', address: '', index: i,
          last: i === this.catalog.nodes.length - 1, local: local, group: this.assigned.get(item.name) ?? '', removed: deleted
        });
      }
    }
    append(this.back, 'append');
    return result;
  }

  save(): Promise<NodeEditReceipt> {
    const groups: string[] = this.front.concat(this.back).map((item: StagedNode): string => item.group);
    return this.session.save(this.front.map((item: StagedNode): ClashProxyEntry => item.entry),
      this.back.map((item: StagedNode): ClashProxyEntry => item.entry), Array.from(this.removed), groups);
  }
}
