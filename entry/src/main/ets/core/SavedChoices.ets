import { ClashProfileProxyItem, ClashUriParser } from './ClashUriParser';
import type { LexiSavedProxySelection, ProxyGroupItem } from './CoreProtocol';
import { RuntimeDiagnostics } from './RuntimeDiagnostics';
import { ParsedYamlSummary, YamlProfileParser } from './YamlProfileParser';

export type ChoiceIssue = 'group' | 'node' | 'member';

export interface UnavailableChoice {
  index: number;
  group: string;
  node: string;
  reason: ChoiceIssue;
}

export interface ChoiceReport {
  checked: number;
  unknown: number;
  unavailable: UnavailableChoice[];
}

export interface ChoiceReview {
  report: ChoiceReport;
  forget: () => string;
  undo: () => string;
}

// A remembered choice belongs to one group in one profile. A subscription
// can keep a node and still remove it from the originally chosen group.
export class SavedChoices {
  static displayName(name: string): string {
    const safe: string = RuntimeDiagnostics.sanitizeText(name.replace(/[\r\n\t]+/g, ' '));
    if (/[a-z][\w+-]*:\/\//i.test(safe)) { return '[…]'; }
    return safe.length <= 160 ? safe : safe.substring(0, 159) + '…';
  }

  // Provider membership, YAML aliases and fields unsupported by the local
  // parser are not sufficient evidence for deleting a user's preference.
  private static complete(text: string, summary: ParsedYamlSummary): boolean {
    if (!summary.valid || !summary.parsedNodes.length ||
      /(^|[\s,{])["']?(?:proxy-providers|include-all-providers|use|<<)["']?\s*:/m.test(text) ||
      /(^|[\s,[{])(?:&|\*)[^\s,}\]]+/m.test(text)) { return false; }
    try {
      const groups: ClashProfileProxyItem[] = ClashUriParser.listProfileGroupBlocks(text);
      const nodes: ClashProfileProxyItem[] = ClashUriParser.listProfileProxyBlocks(text);
      if (summary.parsedNodes.length !== nodes.length || summary.parsedGroups.length !== groups.length) { return false; }
      const keys: Set<string> = new Set<string>();
      for (let i: number = 0; i < groups.length; i++) {
        if (summary.parsedGroups[i].name !== groups[i].name || keys.has(groups[i].name)) { return false; }
        keys.add(groups[i].name);
      }
      for (let i: number = 0; i < nodes.length; i++) {
        if (summary.parsedNodes[i].name !== nodes[i].name || keys.has(nodes[i].name)) { return false; }
        keys.add(nodes[i].name);
      }
      return true;
    } catch (_error) { return false; }
  }

  static inspect(text: string, saved: LexiSavedProxySelection[], parsed?: ParsedYamlSummary): ChoiceReport {
    const result: ChoiceReport = { checked: saved.length, unknown: 0, unavailable: [] };
    if (!saved.length) { return result; }
    const summary: ParsedYamlSummary = parsed ?? YamlProfileParser.parseYaml(text);
    const clear: boolean = SavedChoices.complete(text, summary);
    const groups: Map<string, ProxyGroupItem> = new Map<string, ProxyGroupItem>();
    const known: Set<string> = new Set<string>(['DIRECT', 'REJECT', 'REJECT-DROP', 'PASS', 'PASS-RULE', 'COMPATIBLE']);
    for (const group of summary.parsedGroups) {
      groups.set(group.name, group);
      known.add(group.name);
    }
    for (const node of summary.parsedNodes) { known.add(node.name); }
    for (let i: number = 0; i < saved.length; i++) {
      const choice: LexiSavedProxySelection = saved[i];
      const group: ProxyGroupItem | undefined = groups.get(choice.groupName);
      const global: boolean = choice.groupName === 'GLOBAL';
      const missing: boolean = !known.has(choice.nodeName);
      if (summary.valid && !missing && (global || group?.nodeNames.includes(choice.nodeName))) { continue; }
      if (!clear || !choice.groupName || !choice.nodeName) { result.unknown++; continue; }
      result.unavailable.push({
        index: i, group: SavedChoices.displayName(choice.groupName), node: SavedChoices.displayName(choice.nodeName),
        reason: !global && !group ? 'group' : missing ? 'node' : 'member'
      });
    }
    return result;
  }
}
