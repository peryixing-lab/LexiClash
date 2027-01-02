// ArkUI TextAreaController counts UTF-16 offsets. Keep offsets in the original text,
// including the extra character of a CRLF line ending.
export interface YamlRange {
  start: number;
  end: number;
}

export interface YamlSection {
  name: string;
  line: number;
}

export interface YamlMatches {
  items: YamlRange[];
  truncated: boolean;
}

export class YamlDocument {
  readonly text: string;
  readonly sections: YamlSection[] = [];
  private starts: number[] = [0];

  constructor(text: string) {
    this.text = text;
    let next: number = text.indexOf('\n');
    while (next !== -1) {
      this.starts.push(next + 1);
      next = text.indexOf('\n', next + 1);
    }
    const header: RegExp = /^\uFEFF?["']?(proxies|proxy-groups|proxy-providers|rules|rule-providers|sub-rules|dns|tun|hosts|listeners|sniffer|profile|experimental|geox-url)["']?[ \t]*:/gm;
    let found: RegExpExecArray | null = header.exec(text);
    while (found && this.sections.length < 32) {
      this.sections.push({ name: found[1], line: this.lineAt(found.index) });
      found = header.exec(text);
    }
  }

  get lineCount(): number { return this.starts.length; }

  lineAt(offset: number): number {
    let lo: number = 0;
    let hi: number = this.starts.length;
    while (lo + 1 < hi) {
      const mid: number = Math.floor((lo + hi) / 2);
      if (this.starts[mid] <= offset) { lo = mid; }
      else { hi = mid; }
    }
    return lo + 1;
  }

  lineRange(line: number): YamlRange | null {
    if (!Number.isInteger(line) || line < 1 || line > this.starts.length) { return null; }
    const start: number = this.starts[line - 1];
    let end: number = line < this.starts.length ? this.starts[line] - 1 : this.text.length;
    if (end > start && this.text[end - 1] === '\r') { end--; }
    return { start: start, end: end };
  }

  find(keyword: string, exactCase: boolean, limit: number = 2000): YamlMatches {
    const result: YamlMatches = { items: [], truncated: false };
    if (!keyword) { return result; }
    // Literal search. Case folding the entire source could change character offsets.
    const literal: string = keyword.replace(/[.*+?^$(){}|[\]\\]/g, '\\$&');
    const pattern: RegExp = new RegExp(literal, exactCase ? 'gu' : 'giu');
    let match: RegExpExecArray | null = pattern.exec(this.text);
    while (match) {
      if (result.items.length >= limit) { result.truncated = true; break; }
      result.items.push({ start: match.index, end: match.index + match[0].length });
      match = pattern.exec(this.text);
    }
    return result;
  }
}
