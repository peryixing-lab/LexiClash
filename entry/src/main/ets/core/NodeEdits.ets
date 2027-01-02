import { ClashProxyEntry, ClashSeqEditResult, ClashUriParser } from './ClashUriParser';
import type { LocalProxyNames } from './CoreProtocol';
import { ProxyChainConfig } from './ProxyChainConfig';
import { LexiRuleEntry, RuleMatcher } from './RuleMatcher';
import { ParsedYamlSummary, YamlProfileParser } from './YamlProfileParser';

export type NodeInsertPosition = 'prepend' | 'append';

export interface NodeEditRequest {
  original: string;
  prepend: ClashProxyEntry[];
  append: ClashProxyEntry[];
  deleted: string[];
  targetGroup: string;
  // Index by final prepend-then-append position, before name disambiguation.
  destinations?: string[];
}

export interface NodeEditReceipt {
  error: string;
  added: string[];
  renamed: number;
  removed: number;
}

export interface NodeEditSession {
  current: () => boolean;
  save: (prepend: ClashProxyEntry[], append: ClashProxyEntry[], deleted: string[],
    destinations?: string[]) => Promise<NodeEditReceipt>;
}

type EditProblem = 'sequence' | 'missing' | 'emptyGroup' | 'rule' | 'dialer' | 'group' | 'format' | 'none';

export interface NodeProposal {
  problem: EditProblem;
  yaml: string;
  summary?: ParsedYamlSummary;
  local: LocalProxyNames;
  renamed: number;
  removed: number;
}

function invalid(problem: EditProblem): NodeProposal {
  return { problem: problem, yaml: '', local: { prepend: [], append: [] }, renamed: 0, removed: 0 };
}

function dependency(yaml: string, removed: Set<string>): EditProblem {
  if (!removed.size) { return 'none'; }
  let missing: boolean = false;
  RuleMatcher.inspectYamlRules(yaml, (rule: LexiRuleEntry | null): void => {
    if (rule && rule.ruleType !== 'SUB-RULE' && removed.has(rule.targetProxy)) { missing = true; }
  });
  if (missing) { return 'rule'; }
  if (ProxyChainConfig.referencesDialer(yaml, removed)) { return 'dialer'; }
  return 'none';
}

// Only operate on declared nodes. A name reused by an added node remains a valid
// rule destination. An absent name indicates an old selection or an incomplete parse.
function buildProposal(input: NodeEditRequest): NodeProposal {
  const result: ClashSeqEditResult = ClashUriParser.applyProxiesSequenceEdit(input.original, input.prepend,
    input.append, input.deleted, input.targetGroup, input.destinations);
  if (result.errorMessage || !result.addedNames) {
    return invalid(result.issue ?? 'sequence');
  }
  const removed: Set<string> = new Set<string>(input.deleted);
  if (removed.size !== result.removedCount || removed.size !== input.deleted.length) { return invalid('missing'); }
  const names: string[] = result.addedNames.prepend.concat(result.addedNames.append);
  const original: ClashProxyEntry[] = input.prepend.concat(input.append);
  let renamed: number = 0;
  for (let i: number = 0; i < names.length; i++) {
    removed.delete(names[i]);
    if (names[i] !== original[i].name) { renamed++; }
  }
  const issue: EditProblem = dependency(result.yamlContent, removed);
  if (issue !== 'none') { return invalid(issue); }
  const summary: ParsedYamlSummary = YamlProfileParser.parseYaml(result.yamlContent);
  if (!summary.valid) { return invalid('format'); }
  const unique: Set<string> = new Set<string>();
  for (const node of summary.parsedNodes) {
    if (unique.has(node.name) || removed.has(node.name)) { return invalid('format'); }
    unique.add(node.name);
  }
  if (!names.every((name: string): boolean => unique.has(name))) { return invalid('format'); }
  for (const group of summary.parsedGroups) {
    if (group.nodeNames.some((name: string): boolean => removed.has(name))) { return invalid('group'); }
  }
  return {
    problem: 'none', yaml: result.yamlContent, summary: summary, local: result.addedNames,
    renamed: renamed, removed: result.removedCount
  };
}

export class NodeEdits {
  static prepare(input: NodeEditRequest): NodeProposal {
    try { return buildProposal(input); }
    catch (_error) { return invalid('sequence'); }
  }

  static failure(message: string): NodeEditReceipt {
    return { error: message, added: [], renamed: 0, removed: 0 };
  }

  static describe(problem: EditProblem, en: boolean): string {
    switch (problem) {
      case 'emptyGroup': return en ? 'A group would be empty. Edit its members first.' : '移除后会留下空策略组，请先调整组成员。';
      case 'rule': return en ? 'A rule still uses this node. Edit its destination first.' : '分流规则仍指向待移除的节点，请先调整规则。';
      case 'dialer': return en ? 'Another node uses this node as its dialer.' : '其他节点仍通过待移除的节点拨号，请先调整 dialer-proxy。';
      case 'group': return en ? 'Cannot update the target group. Check its members.' : '无法更新目标策略组，请检查组成员。';
      case 'missing': return en ? 'Node list changed. Reopen the editor.' : '节点列表已变更，请重新打开编辑器。';
      case 'format': return en ? 'The resulting profile is invalid. Nothing was saved.' : '编辑后的配置无效，未保存修改。';
      default: return en ? 'Cannot safely edit these nodes. Check the YAML.' : '无法完整编辑此节点列表，请检查 YAML。';
    }
  }
}
