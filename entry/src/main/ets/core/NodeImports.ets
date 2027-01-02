import { taskpool } from '@kit.ArkTS';
import { ClashProxyEntry, ClashUriBatchResult, ClashUriParser } from './ClashUriParser';
import { LogPrivacy } from './LogPrivacy';
import { ProxyNames } from './ProxyNames';

export interface NodeDestination {
  label: string;
  reserved: string[];
  groups?: string[];
  current: () => boolean;
}

export interface NodeImportRow {
  index: number;
  line: number;
  label: string;
  protocol: string;
  renamed: boolean;
}

export interface NodeImportPlan {
  destination: string;
  group: string;
  rows: NodeImportRow[];
  rejected: number[];
  renamed: number;
  current: () => boolean;
  selected: (indices: number[]) => ClashProxyEntry[];
}

@Concurrent
function parseLines(text: string): ClashUriBatchResult {
  return ClashUriParser.parseBatchUris(text, false);
}

// Only names, line numbers and protocols enter the observable list.
// Preserve allocated names and source order even when the user selects a subset.
export class NodeImports {
  static async review(text: string, destination: NodeDestination, group: string = ''): Promise<NodeImportPlan> {
    let batch: ClashUriBatchResult;
    if (text.length >= 16384) {
      try { batch = await taskpool.execute(parseLines, text) as ClashUriBatchResult; }
      catch (_error) { batch = parseLines(text); }
    } else {
      batch = parseLines(text);
    }
    return NodeImports.plan(batch.entries, batch.sourceLines, batch.invalidLines, destination, group);
  }

  static manual(entry: ClashProxyEntry, destination: NodeDestination, group: string = ''): NodeImportPlan {
    return NodeImports.plan([entry], [0], [], destination, group);
  }

  private static label(raw: string): string {
    return LogPrivacy.sanitize(raw).replace(/[\r\n\t]+/g, ' ').trim().slice(0, 180);
  }

  private static plan(input: ClashProxyEntry[], lines: number[], rejected: number[],
    destination: NodeDestination, group: string): NodeImportPlan {
    const eligible: boolean = !group || destination.groups?.includes(group) === true;
    const current = (): boolean => eligible && destination.current();
    const reserved: ProxyNames = ProxyNames.forProfile(destination.reserved);
    const entries: ClashProxyEntry[] = ClashUriParser.nameEntries(input, reserved);
    const rows: NodeImportRow[] = [];
    let renamed: number = 0;
    for (let i: number = 0; i < entries.length; i++) {
      const changed: boolean = entries[i].name !== input[i].name;
      if (changed) { renamed++; }
      rows.push({
        index: i, line: lines[i], label: NodeImports.label(entries[i].name), protocol: entries[i].type, renamed: changed
      });
    }
    return {
      destination: NodeImports.label(destination.label) + (group ? ' · ' + NodeImports.label(group) : ''),
      group: group, rows: rows, rejected: rejected.slice(), renamed: renamed, current: current,
      selected: (indices: number[]): ClashProxyEntry[] => {
        if (!current() || !indices.length || indices.some((n: number): boolean =>
          !Number.isInteger(n) || n < 0 || n >= entries.length)) { return []; }
        const chosen: Set<number> = new Set<number>(indices);
        if (chosen.size !== indices.length) { return []; }
        return entries.filter((_entry: ClashProxyEntry, index: number): boolean => chosen.has(index));
      }
    };
  }
}
