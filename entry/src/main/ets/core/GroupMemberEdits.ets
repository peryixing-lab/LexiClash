import { SelectorPlacement } from './LocalProxyGroups';
import { LexiYamlField, ProxyChainConfig } from './ProxyChainConfig';

export type SequenceIssue = 'emptyGroup' | 'group' | 'sequence';

export class SequenceError extends Error {
  readonly issue: SequenceIssue;

  constructor(issue: SequenceIssue, message: string) {
    super(message);
    this.issue = issue;
  }
}

function unsupported(): SequenceError {
  return new SequenceError('sequence', '不支持的策略组节点列表，已保留原配置');
}

function checkRemaining(removed: boolean, count: number, external: boolean): void {
  if (removed && !count && !external) {
    throw new SequenceError('emptyGroup', '移除后策略组将没有可用成员，请先调整策略组');
  }
}

function commentSuffix(line: string): string {
  return line.substring(ProxyChainConfig.stripComment(line).length);
}

// Do not reinterpret an alias, an anchor or a nested collection as a literal
// proxy name. For those constructs the full YAML editor is the safe option.
function plainMember(value: string): string {
  if (/^[*&!\[{\|>]/.test(value)) { throw unsupported(); }
  const name: string = ProxyChainConfig.scalar(value);
  if (!name) { throw unsupported(); }
  return name;
}

function usesOtherMembers(field: LexiYamlField, block: string[], index: number, minIndent: number): boolean {
  const value: string = ProxyChainConfig.scalar(field.rawValue);
  if (field.key === 'use') {
    if (value.startsWith('[') && value.endsWith(']')) {
      return ProxyChainConfig.splitFlow(value.slice(1, -1)).some((item: string): boolean =>
        ProxyChainConfig.scalar(item).length > 0);
    }
    if (!value) {
      for (let i: number = index + 1; i < block.length; i++) {
        const next: string = ProxyChainConfig.stripComment(block[i]);
        if (!next.trim()) { continue; }
        return next.search(/\S/) >= minIndent && /^-\s+\S/.test(next.trim());
      }
      return false;
    }
    return value.startsWith('*');
  }
  return ['include-all', 'include-all-proxies', 'include-all-providers'].includes(field.key) &&
    value.toLowerCase() === 'true';
}

interface GroupEdit {
  added: string[];
  removed: Set<string>;
  external: boolean;
}

function updateArray(raw: string, edit: GroupEdit): string {
  if (!raw.startsWith('[') || !raw.endsWith(']')) { throw unsupported(); }
  const items: string[] = ProxyChainConfig.splitFlow(raw.substring(1, raw.length - 1));
  const names: Set<string> = new Set<string>(edit.added);
  const values: string[] = edit.added.map((name: string): string => JSON.stringify(name));
  let changed: boolean = false;
  for (const item of items) {
    const name: string = plainMember(item);
    if (edit.removed.has(name)) { changed = true; }
    else if (!names.has(name)) { values.push(item); }
  }
  if (!changed && !edit.added.length) { return raw; }
  checkRemaining(changed, values.length, edit.external);
  return '[' + values.join(', ') + ']';
}

function groupEdit(fields: string[], block: string[], indent: number, removed: Set<string>,
  placement: SelectorPlacement): GroupEdit {
  let name: string = '';
  let type: string = '';
  let external: boolean = false;
  let members: boolean = false;
  for (let i: number = 0; i < fields.length; i++) {
    if (!fields[i]) { continue; }
    const field: LexiYamlField = ProxyChainConfig.field(fields[i]);
    if (field.key === 'name') { name = ProxyChainConfig.scalar(field.rawValue); }
    if (field.key === 'type') { type = ProxyChainConfig.scalar(field.rawValue).toLowerCase(); }
    if (field.key === 'proxies') {
      if (members) { throw unsupported(); }
      members = true;
    }
    if (usesOtherMembers(field, block, i, indent + 2)) { external = true; }
  }
  const added: string[] = placement.take(name, type === 'select' || type === 'selector');
  return { added: added, removed: removed, external: external };
}

function updateFlow(block: string[], indent: number, removed: Set<string>, placement: SelectorPlacement): string[] {
  let last: number = block.length - 1;
  while (last > 0 && !ProxyChainConfig.stripComment(block[last]).trim()) { last--; }
  const raw: string = block.slice(0, last + 1)
    .map((line: string): string => ProxyChainConfig.stripComment(line)).join(' ').trim().substring(1).trim();
  if (!raw.endsWith('}')) { throw unsupported(); }
  const fields: string[] = ProxyChainConfig.splitFlow(raw.slice(1, -1));
  const edit: GroupEdit = groupEdit(fields, [], indent, removed, placement);
  if (!edit.added.length && !removed.size) { return block; }
  let found: boolean = false;
  let changed: boolean = false;
  for (let i: number = 0; i < fields.length; i++) {
    const field: LexiYamlField = ProxyChainConfig.field(fields[i]);
    if (field.key !== 'proxies') { continue; }
    found = true;
    const next: string = updateArray(field.rawValue, edit);
    if (field.rawValue !== next) {
      fields[i] = 'proxies: ' + next;
      changed = true;
    }
  }
  if (!found && edit.added.length) {
    fields.push('proxies: ' + JSON.stringify(edit.added));
    changed = true;
  }
  if (!changed) { return block; }
  const prefix: string = ' '.repeat(indent);
  const result: string[] = [];
  for (let i: number = 0; i < last; i++) {
    const comment: string = commentSuffix(block[i]).trim();
    if (comment) { result.push(prefix + comment); }
  }
  result.push(prefix + '- {' + fields.join(', ') + '}' + commentSuffix(block[last]));
  return result.concat(block.slice(last + 1));
}

function updateBlockMembers(block: string[], index: number, indent: number, edit: GroupEdit): string[] {
  const header: string = block[index];
  const key: string = header.substring(0, header.indexOf(':') + 1);
  const raw: string = ProxyChainConfig.stripComment(header.substring(key.length)).trim();
  if (raw) {
    const next: string = updateArray(raw, edit);
    if (next === raw) { return block; }
    const updated: string[] = block.slice();
    updated[index] = key + ' ' + next + commentSuffix(header);
    return updated;
  }
  const kept: string[] = [];
  const added: Set<string> = new Set<string>(edit.added);
  let count: number = edit.added.length;
  let removed: boolean = false;
  let level: number = -1;
  let end: number = index + 1;
  for (; end < block.length; end++) {
    const line: string = block[end];
    const text: string = ProxyChainConfig.stripComment(line).trim();
    if (!text) { kept.push(line); continue; }
    const current: number = line.search(/\S/);
    if (current < indent + 2 || (current === indent + 2 && !text.startsWith('-'))) { break; }
    if (!/^-\s+/.test(text) || (level >= 0 && current !== level)) { throw unsupported(); }
    level = current;
    const name: string = plainMember(text.substring(1).trim());
    if (edit.removed.has(name)) { removed = true; }
    else if (!added.has(name)) {
      count++;
      kept.push(line);
    } else {
      const suffix: string = commentSuffix(line);
      if (suffix.trim()) { kept.push(' '.repeat(level) + suffix.trim()); }
    }
  }
  if (!removed && !edit.added.length) { return block; }
  checkRemaining(removed, count, edit.external);
  const result: string[] = block.slice(0, index);
  result.push(count > 0 ? header : key + ' []' + commentSuffix(header));
  const prefix: string = ' '.repeat(level >= 0 ? level : indent + 4) + '- ';
  for (const name of edit.added) { result.push(prefix + JSON.stringify(name)); }
  return result.concat(kept).concat(block.slice(end));
}

export class GroupMemberEdits {
  // Keep original lines for every unaffected group. For a block list keep the
  // spelling, comments, indentation and order of every unmodified member.
  static apply(block: string[], indent: number, removed: Set<string>, placement: SelectorPlacement): string[] {
    const first: string = block[0].trim().substring(1).trim();
    if (first.startsWith('{')) { return updateFlow(block, indent, removed, placement); }
    const fields: string[] = [first];
    for (let i: number = 1; i < block.length; i++) {
      fields.push(block[i].search(/\S/) === indent + 2 ? block[i].trim() : '');
    }
    const edit: GroupEdit = groupEdit(fields, block, indent, removed, placement);
    if (!edit.added.length && !removed.size) { return block; }
    for (let i: number = 0; i < fields.length; i++) {
      if (fields[i] && ProxyChainConfig.field(fields[i]).key === 'proxies') {
        return updateBlockMembers(block, i, indent, edit);
      }
    }
    if (!edit.added.length) { return block; }
    let insert: number = block.length;
    while (insert > 1 && !ProxyChainConfig.stripComment(block[insert - 1]).trim()) { insert--; }
    const line: string = ' '.repeat(indent + 2) + 'proxies: ' + JSON.stringify(edit.added);
    return block.slice(0, insert).concat([line]).concat(block.slice(insert));
  }
}
