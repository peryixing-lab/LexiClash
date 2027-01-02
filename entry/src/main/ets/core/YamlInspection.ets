import { ClashProfileProxyItem, ClashUriParser } from './ClashUriParser';
import { LexiYamlField, ProxyChainConfig } from './ProxyChainConfig';
import { LexiRuleEntry, RuleMatcher } from './RuleMatcher';
import { ParsedYamlSummary, YamlProfileParser } from './YamlProfileParser';

export type YamlIssueKind = 'tab' | 'duplicateKey' | 'duplicateName' | 'port' | 'groupMember' |
  'ruleFormat' | 'ruleTarget' | 'missingOverride' | 'flow';

export interface YamlIssue {
  line: number;
  kind: YamlIssueKind;
  relatedLine: number;
  count: number;
}

export interface YamlScan {
  summary: ParsedYamlSummary;
  issues: YamlIssue[];
  ruleCount: number;
  issueCount: number;
}

export type NativeYamlStatus = 'readable' | 'unreadable' | 'unavailable';

export interface YamlReview {
  valid: boolean;
  nativeStatus: NativeYamlStatus;
  nodes: number;
  groups: number;
  rules: number;
  issues: YamlIssue[];
  issueCount: number;
  save: () => Promise<string>;
}

export interface YamlSession {
  original: string;
  inspect: (text: string) => Promise<YamlReview>;
}

// Hints for common editing mistakes, never a replacement for the core's own parser.
// Do not pass YAML excerpts, addresses or arbitrary parser errors into the diagnostics.
export class YamlInspection {
  static message(kind: YamlIssueKind, en: boolean): string {
    switch (kind) {
      case 'tab': return en ? 'Use spaces for indentation' : '缩进请使用空格';
      case 'duplicateKey': return en ? 'Repeated top-level key' : '顶层字段重复';
      case 'duplicateName': return en ? 'Repeated node or group name' : '节点或策略组重名';
      case 'port': return en ? 'Check the port number (0–65535)' : '请检查端口号（0–65535）';
      case 'groupMember': return en ? 'Group member not found in this profile' : '当前配置中未找到策略组成员';
      case 'ruleFormat': return en ? 'Check rule fields and commas' : '请检查规则字段和逗号';
      case 'ruleTarget': return en ? 'Rule target not found in this profile' : '当前配置中未找到规则的出站策略';
      case 'missingOverride': return en ? 'An active override would lose its target' : '启用的覆写将失去出站策略';
      case 'flow': return en ? 'Check brackets and quotes' : '请检查括号和引号';
    }
  }

  static scan(text: string): YamlScan {
    const summary: ParsedYamlSummary = YamlProfileParser.parseYaml(text);
    const issues: YamlIssue[] = [];
    const counts: Map<string, YamlIssue> = new Map<string, YamlIssue>();
    let issueCount: number = 0;
    const mark = (kind: YamlIssueKind, line: number, relatedLine: number = 0, combine: string = ''): void => {
      issueCount++;
      const key: string = kind + ':' + (combine || String(line));
      const previous: YamlIssue | undefined = counts.get(key);
      if (previous) { previous.count++; return; }
      if (issues.length >= 48) { return; }
      const item: YamlIssue = { line: line, kind: kind, relatedLine: relatedLine, count: 1 };
      counts.set(key, item);
      issues.push(item);
    };

    const lines: string[] = text.replace(/^\uFEFF/, '').split(/\r?\n/);
    const keys: Map<string, number> = new Map<string, number>();
    let literalIndent: number = -1;
    let flowLine: number = 0;
    let closing: string = '';
    let indirect: boolean = false;
    for (let i: number = 0; i < lines.length; i++) {
      const raw: string = lines[i];
      const indent: number = raw.search(/\S/);
      if (indent < 0) { continue; }
      if (literalIndent >= 0 && indent > literalIndent) { continue; }
      literalIndent = -1;
      const line: string = ProxyChainConfig.stripComment(raw);
      if (!line) { continue; }
      if (/^ *\t/.test(line)) { mark('tab', i + 1); }
      if (/:\s*[|>][0-9+-]*$/.test(line)) { literalIndent = indent; }
      if (/(?:^|[\s[,])[*&][^\s,]+/.test(line)) { indirect = true; }
      const topLevel: boolean = indent === 0 && !line.startsWith('-');
      if (flowLine && (topLevel || line.endsWith(closing))) {
        if (topLevel) { mark('flow', flowLine); }
        flowLine = 0;
      }
      if (!flowLine) {
        const opening: RegExpMatchArray | null = line.match(/(?:^ *- +|:\s*)([[{])/);
        if (opening) {
          closing = opening[1] === '[' ? ']' : '}';
          if (!line.endsWith(closing) && !line.includes(closing)) { flowLine = i + 1; }
        }
      }
      if (!topLevel || !line.includes(':')) { continue; }
      const field: LexiYamlField = ProxyChainConfig.field(line);
      if (!field.key || field.key === '<<') { continue; }
      const first: number | undefined = keys.get(field.key);
      if (first) { mark('duplicateKey', i + 1, first); }
      else { keys.set(field.key, i + 1); }
      if (['mixed-port', 'port', 'socks-port', 'redir-port', 'tproxy-port'].includes(field.key)) {
        const value: string = ProxyChainConfig.scalar(field.rawValue);
        if (value && !value.startsWith('*') && !value.startsWith('&') &&
          (!/^\d+$/.test(value) || Number(value) > 65535)) { mark('port', i + 1); }
      }
    }
    if (flowLine) { mark('flow', flowLine); }

    const names: Map<string, number> = new Map<string, number>();
    const groups: Map<string, number> = new Map<string, number>();
    const builtins: string[] = ['DIRECT', 'REJECT', 'REJECT-DROP', 'PASS', 'COMPATIBLE', 'GLOBAL'];
    let checkNames: boolean = !indirect && !keys.has('proxy-providers') && summary.valid;
    const addName = (node: ClashProfileProxyItem): void => {
      const line: number = node.sourceLine ?? 1;
      const first: number | undefined = names.get(node.name);
      if (first) { mark('duplicateName', line, first); }
      else { names.set(node.name, line); }
    };
    try {
      const nodes: ClashProfileProxyItem[] = ClashUriParser.listProfileProxyBlocks(text);
      const defined: ClashProfileProxyItem[] = ClashUriParser.listProfileGroupBlocks(text);
      for (const item of nodes) { addName(item); }
      for (const item of defined) {
        addName(item);
        groups.set(item.name, item.sourceLine ?? 1);
      }
      if (nodes.length !== summary.proxiesCount ||
        (keys.has('proxy-groups') && defined.length !== summary.groupsCount)) { checkNames = false; }
    } catch (_error) {
      checkNames = false;
    }
    const known = (name: string): boolean => names.has(name) || builtins.includes(name);
    if (checkNames) {
      for (const group of summary.parsedGroups) {
        const line: number | undefined = groups.get(group.name);
        if (line && group.nodeNames.some((name: string): boolean => !known(name))) { mark('groupMember', line); }
      }
    }
    let ruleCount: number = 0;
    RuleMatcher.inspectYamlRules(text, (rule: LexiRuleEntry | null, line: number): void => {
      if (!rule) {
        if (!indirect) { mark('ruleFormat', line); }
        return;
      }
      ruleCount++;
      if (checkNames && rule.ruleType !== 'SUB-RULE' && !known(rule.targetProxy)) {
        mark('ruleTarget', line, 0, rule.targetProxy);
      }
    });
    issues.sort((a: YamlIssue, b: YamlIssue): number => a.line - b.line);
    return { summary: summary, issues: issues, ruleCount: Math.max(ruleCount, summary.rulesCount), issueCount: issueCount };
  }
}
