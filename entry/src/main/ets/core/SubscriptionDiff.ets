import { ClashProfileProxyItem, ClashUriParser } from './ClashUriParser';
import type { SubscriptionFetchResult } from './CoreController';
import type { LexiSavedProxySelection, ProfileSubscriptionModel, ProxyGroupItem } from './CoreProtocol';
import { ProxyChainConfig } from './ProxyChainConfig';
import { ProfileSummary } from './ProfileSummary';
import type { ProfileVersionInfo } from './ProfileVersions';
import type { LocalGroupMove, ReassignedNodes } from './LocalProxyGroups';
import { RuleComparison, RuleMatcher } from './RuleMatcher';
import { SavedChoices } from './SavedChoices';
import { ParsedYamlSummary, YamlProfileParser } from './YamlProfileParser';

export type SubscriptionChangeKind = 'add' | 'remove' | 'edit';

export interface SubscriptionChange {
  id: string;
  entity: 'node' | 'group';
  kind: SubscriptionChangeKind;
  name: string;
  wasSelected: boolean;
  favorite: boolean;
}

export interface SubscriptionCounts {
  nodes: number;
  groups: number;
  rules: number;
  usedBytes: number;
  totalBytes: number;
  expires: number;
  hasUsage: boolean;
  suggestedLabel: string;
  suggestedInterval: number;
}

export interface ProfileRestoreInfo {
  version: ProfileVersionInfo;
  currentLocal: number;
  canUndo: boolean;
  remote: boolean;
}

export interface SubscriptionReport {
  label: string;
  previous: SubscriptionCounts;
  next: SubscriptionCounts;
  changes: SubscriptionChange[];
  added: number;
  removed: number;
  edited: number;
  affectedSelections: number;
  unavailableChoices: number;
  keptLocal: number;
  changedRules: boolean;
  contentChanged: boolean;
  partial: boolean;
  viaProxy: boolean;
  missingTargets: string[];
  reassigned?: ReassignedNodes;
  restore?: ProfileRestoreInfo;
}

export interface SubscriptionReview {
  report: SubscriptionReport;
  // Only indices cross the preview boundary. Never match on a masked name.
  reassign?: (sourceIndex: number, targetIndex: number) => Promise<SubscriptionReview>;
  // The UI receives no raw YAML or HTTP response. An accepted review is single-use.
  apply: (confirmReassignment?: boolean) => Promise<string>;
}

// Compare definitions locally, retaining only display names and counts in the UI model.
export class SubscriptionDiff {
  static displayMoves(change: ReassignedNodes): ReassignedNodes {
    return {
      count: change.count, destination: SubscriptionDiff.displayName(change.destination),
      groups: change.groups.map((name: string): string => SubscriptionDiff.displayName(name)),
      moves: change.moves.map((move: LocalGroupMove): LocalGroupMove => {
        return {
          previous: SubscriptionDiff.displayName(move.previous), count: move.count, target: move.target,
          examples: move.examples.map((name: string): string => SubscriptionDiff.displayName(name))
        };
      })
    };
  }

  static displayName(name: string): string {
    return SavedChoices.displayName(name);
  }

  // Flag only a dependency that was present in the source profile. A group
  // invented by the display parser (e.g. Proxy for loose nodes) is not an outbound.
  static removedTargets(before: string, after: string, next: ParsedYamlSummary, targets: string[]): string[] {
    const custom: Set<string> = new Set<string>();
    for (const target of targets) {
      if (!['DIRECT', 'REJECT', 'REJECT-DROP', 'GLOBAL', 'PASS', 'COMPATIBLE'].includes(target)) {
        custom.add(target);
      }
    }
    if (!custom.size || before === after) { return []; }
    try {
      const oldNames: Set<string> = new Set<string>();
      for (const group of ClashUriParser.listProfileGroupBlocks(before)) { oldNames.add(group.name); }
      const nextNames: Set<string> = new Set<string>();
      for (const group of ClashUriParser.listProfileGroupBlocks(after)) { nextNames.add(group.name); }
      // Delegate aliases and other unrecognized group syntax to the core.
      if (!nextNames.size && /^proxy-groups\s*:/m.test(after) && !/^proxy-groups\s*:\s*\[\s*\]/m.test(after)) {
        return [];
      }
      for (const node of next.parsedNodes) { nextNames.add(node.name); }
      const missing: string[] = [];
      for (const name of custom) {
        if (oldNames.has(name) && !nextNames.has(name)) { missing.push(SubscriptionDiff.displayName(name)); }
      }
      return missing;
    } catch (_error) { return []; }
  }

  // Capture settings omitted by the display model, including credentials and group probe options.
  // These maps stay inside compare() and are never persisted or passed to a UI component.
  private static includeDefinitions(definitions: Map<string, string>, blocks: ClashProfileProxyItem[]): void {
    for (const block of blocks) {
      const lines: string[] = [];
      for (const line of block.rawBlockLines) {
        const clean: string = ProxyChainConfig.stripComment(line);
        if (clean.trim()) { lines.push(clean.substring(block.indent)); }
      }
      definitions.set(block.name, (definitions.get(block.name) ?? '') + '\n' + lines.join('\n'));
    }
  }

  private static nodes(yaml: string, summary: ParsedYamlSummary): Map<string, string> {
    const definitions: Map<string, string> = new Map<string, string>();
    for (const node of summary.parsedNodes) {
      definitions.set(node.name, JSON.stringify([node.protocol, node.server, String(node.port), String(node.udp)]));
    }
    SubscriptionDiff.includeDefinitions(definitions, ClashUriParser.listProfileProxyBlocks(yaml));
    return definitions;
  }

  private static groups(yaml: string, groups: ProxyGroupItem[]): Map<string, string> {
    const definitions: Map<string, string> = new Map<string, string>();
    for (const group of groups) {
      definitions.set(group.name, JSON.stringify([group.groupType, group.testUrl, String(group.hidden)]
        .concat(group.nodeNames)));
    }
    SubscriptionDiff.includeDefinitions(definitions, ClashUriParser.listProfileGroupBlocks(yaml));
    return definitions;
  }

  private static compareNames(before: Map<string, string>, after: Map<string, string>, entity: 'node' | 'group',
    selected: Set<string>, favorites: Set<string>, report: SubscriptionReport): void {
    const append = (name: string, kind: SubscriptionChangeKind): void => {
      const wasSelected: boolean = entity === 'node' && kind !== 'add' && selected.has(name);
      report.changes.push({
        id: entity + '_' + kind + '_' + report.changes.length,
        entity: entity, kind: kind, name: SubscriptionDiff.displayName(name),
        wasSelected: wasSelected, favorite: entity === 'node' && favorites.has(name)
      });
      if (wasSelected) { report.affectedSelections++; }
      if (kind === 'add') { report.added++; }
      if (kind === 'remove') { report.removed++; }
      if (kind === 'edit') { report.edited++; }
    };
    before.forEach((definition: string, name: string): void => {
      if (!after.has(name)) { append(name, 'remove'); }
      else if (after.get(name) !== definition) { append(name, 'edit'); }
    });
    after.forEach((_definition: string, name: string): void => {
      if (!before.has(name)) { append(name, 'add'); }
    });
  }

  static compare(current: ProfileSubscriptionModel, updated: string, parsed: ParsedYamlSummary,
    response: SubscriptionFetchResult | null, keptLocal: number, selections: LexiSavedProxySelection[],
    favoriteNames: string[], targets: string[] = []): SubscriptionReport {
    const original: ParsedYamlSummary = YamlProfileParser.parseYaml(current.yamlContent);
    const beforeNodes: Map<string, string> = SubscriptionDiff.nodes(current.yamlContent, original);
    const afterNodes: Map<string, string> = SubscriptionDiff.nodes(updated, parsed);
    const beforeGroups: Map<string, string> = SubscriptionDiff.groups(current.yamlContent, original.parsedGroups);
    const afterGroups: Map<string, string> = SubscriptionDiff.groups(updated, parsed.parsedGroups);
    const rules: RuleComparison = RuleMatcher.compareYamlRules(current.yamlContent, updated);
    const selected: Set<string> = new Set<string>();
    for (const selection of selections) {
      if (selection.profileId === current.id) { selected.add(selection.nodeName); }
    }
    const favorites: Set<string> = new Set<string>(favoriteNames);
    const report: SubscriptionReport = {
      label: SubscriptionDiff.displayName(current.label),
      previous: {
        nodes: current.proxiesCount, groups: current.groupsCount, rules: Math.max(current.rulesCount, rules.previous),
        usedBytes: current.usedUploadBytes + current.usedDownloadBytes, totalBytes: current.totalBytes,
        expires: current.expireTimestamp, hasUsage: ProfileSummary.hasUsage(current),
        suggestedLabel: current.suggestedLabel ?? '', suggestedInterval: current.suggestedIntervalMinutes ?? 0
      },
      next: {
        nodes: parsed.proxiesCount, groups: parsed.groupsCount, rules: Math.max(parsed.rulesCount, rules.next),
        usedBytes: response ? response.uploadBytes + response.downloadBytes : current.usedUploadBytes + current.usedDownloadBytes,
        totalBytes: response ? response.totalBytes : current.totalBytes,
        expires: response ? response.expireTimestamp : current.expireTimestamp,
        hasUsage: response ? (response.usageReported ??
          (response.uploadBytes + response.downloadBytes > 0 || response.totalBytes > 0)) : ProfileSummary.hasUsage(current),
        suggestedLabel: (response ? response.suggestedLabel : current.suggestedLabel) ?? '',
        suggestedInterval: (response ? response.suggestedIntervalMinutes : current.suggestedIntervalMinutes) ?? 0
      },
      changes: [], added: 0, removed: 0, edited: 0, keptLocal: keptLocal, affectedSelections: 0,
      unavailableChoices: SavedChoices.inspect(updated, selections.filter(
        (choice: LexiSavedProxySelection): boolean => choice.profileId === current.id), parsed).unavailable.length,
      changedRules: rules.changed,
      contentChanged: current.yamlContent !== updated,
      partial: !original.valid || beforeNodes.size !== current.proxiesCount || afterNodes.size !== parsed.proxiesCount ||
        beforeGroups.size !== current.groupsCount || afterGroups.size !== parsed.groupsCount ||
        rules.previous < current.rulesCount || rules.next < parsed.rulesCount,
      viaProxy: response?.usedChannel === 'proxy',
      missingTargets: SubscriptionDiff.removedTargets(current.yamlContent, updated, parsed, targets)
    };
    SubscriptionDiff.compareNames(beforeNodes, afterNodes, 'node', selected, favorites, report);
    SubscriptionDiff.compareNames(beforeGroups, afterGroups, 'group', selected, favorites, report);
    return report;
  }
}
