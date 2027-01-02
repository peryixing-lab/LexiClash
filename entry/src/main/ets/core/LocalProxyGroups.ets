import type { LocalGroupPin, LocalProxyNames, ProxyGroupItem } from './CoreProtocol';

export interface ReassignedNodes {
  count: number;
  destination: string;
  groups: string[];
  moves: LocalGroupMove[];
}

export interface LocalGroupMove {
  previous: string;
  examples: string[];
  count: number;
  target: number;
}

export interface ResolvedLocalGroups {
  names: LocalProxyNames;
  change?: ReassignedNodes;
}

// Unassigned nodes follow the first manual selector. Explicit assignments
// from individual batches and chain imports keep their original order.
export class SelectorPlacement {
  private standard: string[] = [];
  private assigned: Map<string, string[]> = new Map<string, string[]>();
  private order: Map<string, number> = new Map<string, number>();
  private foundFirst: boolean = false;

  constructor(names: string[], target: string, pins: LocalGroupPin[]) {
    const byNode: Map<string, string> = new Map<string, string>();
    for (const pin of pins) { byNode.set(pin.nodeName, pin.groupName); }
    for (let i: number = 0; i < names.length; i++) {
      const name: string = names[i];
      const group: string = target || byNode.get(name) || '';
      this.order.set(name, i);
      if (!group) { this.standard.push(name); continue; }
      const list: string[] = this.assigned.get(group) ?? [];
      list.push(name);
      this.assigned.set(group, list);
    }
  }

  take(group: string, manual: boolean): string[] {
    if (!manual) { return []; }
    const bound: string[] = this.assigned.get(group) ?? [];
    this.assigned.delete(group);
    if (this.foundFirst) { return bound; }
    this.foundFirst = true;
    if (!bound.length) { return this.standard; }
    if (!this.standard.length) { return bound; }
    return this.standard.concat(bound).sort((a: string, b: string): number =>
      (this.order.get(a) ?? 0) - (this.order.get(b) ?? 0));
  }

  get incomplete(): boolean { return this.assigned.size > 0; }
}

export class LocalProxyGroups {
  static valid(local: LocalProxyNames): boolean {
    if (local.groupPins === undefined) { return true; }
    if (!Array.isArray(local.groupPins)) { return false; }
    const names: Set<string> = new Set<string>(local.prepend.concat(local.append));
    for (const pin of local.groupPins) {
      if (!pin || typeof pin.nodeName !== 'string' || typeof pin.groupName !== 'string' ||
        !pin.groupName.trim() || !names.delete(pin.nodeName)) { return false; }
    }
    return true;
  }

  static inherit(local: LocalProxyNames, next: LocalProxyNames, added?: LocalProxyNames, group: string = ''): void {
    if (!local.groupPins?.length && !group && !added?.groupPins?.length) { return; }
    const active: Set<string> = new Set<string>(next.prepend.concat(next.append));
    const fresh: Set<string> = new Set<string>(added ? added.prepend.concat(added.append) : []);
    const pins: LocalGroupPin[] = [];
    for (const pin of local.groupPins ?? []) {
      if (active.has(pin.nodeName) && !fresh.has(pin.nodeName)) {
        pins.push({ nodeName: pin.nodeName, groupName: pin.groupName });
      }
    }
    if (group) {
      for (const name of fresh) {
        if (active.has(name)) { pins.push({ nodeName: name, groupName: group }); }
      }
    } else {
      for (const pin of added?.groupPins ?? []) {
        if (active.has(pin.nodeName) && fresh.has(pin.nodeName)) {
          pins.push({ nodeName: pin.nodeName, groupName: pin.groupName });
        }
      }
    }
    if (pins.length) { next.groupPins = pins; }
  }

  static forUpdate(local: LocalProxyNames, groups: ProxyGroupItem[], choices: number[] = []): ResolvedLocalGroups {
    if (!local.groupPins?.length) { return { names: local }; }
    const selectors: Set<string> = new Set<string>();
    for (const group of groups) {
      if (group.groupType === 'Selector') {
        selectors.add(group.name);
      }
    }
    const names: string[] = Array.from(selectors);
    const byGroup: Map<string, LocalGroupMove> = new Map<string, LocalGroupMove>();
    const moves: LocalGroupMove[] = [];
    const replacements: LocalGroupPin[] = [];
    let count: number = 0;
    for (const pin of local.groupPins) {
      if (selectors.has(pin.groupName)) {
        replacements.push({ nodeName: pin.nodeName, groupName: pin.groupName });
      } else {
        let move: LocalGroupMove | undefined = byGroup.get(pin.groupName);
        if (!move) {
          const index: number = choices[moves.length] ?? 0;
          if (!Number.isInteger(index) || index < 0 || (choices.length && index >= names.length)) {
            throw new Error('目标策略组无效');
          }
          move = { previous: pin.groupName, target: index, count: 0, examples: [] };
          byGroup.set(pin.groupName, move);
          moves.push(move);
        }
        if (move.examples.length < 3) { move.examples.push(pin.nodeName); }
        move.count++;
        count++;
        if (names.length) { replacements.push({ nodeName: pin.nodeName, groupName: names[move.target] }); }
      }
    }
    if (choices.length && choices.length !== moves.length) { throw new Error('策略组数量已变更'); }
    if (!count) { return { names: local }; }
    return {
      names: { prepend: local.prepend.slice(), append: local.append.slice(), groupPins: replacements },
      change: { count: count, destination: names[moves[0].target] ?? '', groups: names, moves: moves }
    };
  }
}
