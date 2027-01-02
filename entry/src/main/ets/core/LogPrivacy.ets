import { RuleAddress } from './RuleAddress';

// Apply at log collection, before replay of older journals, and again at export.
// This is deliberately conservative for malformed headers and partial JSON strings.
export class LogPrivacy {
  private static fieldEnd(line: string, index: number, header: boolean): number {
    const quote: string = line[index];
    if (quote === '"' || quote === "'") {
      for (let i: number = index + 1; i < line.length; i++) {
        if (line[i] === '\\') { i++; continue; }
        if (line[i] === quote) { return i + 1; }
      }
      return line.length;
    }
    if (header || quote === '{' || quote === '[' || quote === '\\') {
      if (line.substring(index, index + 10) === '[redacted]') { return index + 10; }
      return line.length;
    }
    let end: number = index;
    while (end < line.length && !/[\s,;}\]]/.test(line[end])) { end++; }
    return end;
  }

  private static fields(line: string): string {
    const keys: RegExp = /\b((?:access[-_]?|refresh[-_]?|id[-_]?|auth[-_]?)?token|secret|client[-_]?secret|api[-_]?key|private[-_]?key|pre[-_]?shared[-_]?key|password|passwd|passphrase|uuid|session(?:[-_]?id)?|(?:proxy[-_])?authorization|(?:set[-_])?cookie|authentication)(?:\\*["'])?\s*[:=]\s*/gi;
    let match: RegExpExecArray | null = keys.exec(line);
    let offset: number = 0;
    let result: string = '';
    while (match) {
      const header: boolean = /authorization|cookie|authentication/i.test(match[1]);
      result += line.substring(offset, match.index) + match[0] + '[redacted]';
      offset = LogPrivacy.fieldEnd(line, keys.lastIndex, header);
      keys.lastIndex = offset;
      match = keys.exec(line);
    }
    return result + line.substring(offset);
  }

  static sanitize(raw: string): string {
    const plain: string = raw.replace(/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f\u202a-\u202e\u2066-\u2069]/g, '')
      .replace(/-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\s\S]*?(?:-----END [A-Z0-9 ]*PRIVATE KEY-----|$)/g,
        '[private key redacted]').replace(/\\+\//g, '/');
    return plain.split(/\r\n?|\n/).map((line: string): string => {
      const safe: string = LogPrivacy.fields(line);
      return safe
        .replace(/\b(?:https?|wss?|tls|quic):\/\/[^\s"'<>]+/gi, '[URL]')
        .replace(/\b(ss|ssr|ssconf|vmess|vless|trojan|hy2?|hysteria2?|tuic|wireguard|wg|anytls|socks[45a-z]*|snell|mieru|ssh|clash|clash-verge|flclash|lexiclash):\/\/[^\s"'<>]+/gi,
          '$1://[redacted]')
        .replace(/\b(Bearer|Basic)\s+[A-Za-z0-9._~+\/=-]+/gi, '$1 [redacted]');
    }).join('\n');
  }

  static hideAddresses(text: string): string {
    // Match dotted IPv6 tails before IPv4 so the address cannot be split in half.
    return text.replace(/[a-f0-9:]+(?:\.\d{1,3}){0,3}(?:%[a-z0-9_.-]+)?/gi, (word: string): string => {
      if (!word.includes(':')) { return word; }
      const literal: string = word.split('%')[0];
      if (RuleAddress.bytes(literal).length === 16) { return '[IP]'; }
      if (literal.startsWith(':') && RuleAddress.bytes(literal.substring(1)).length === 16) { return ':[IP]'; }
      return word;
    }).replace(/\b(?:\d{1,3}\.){3}\d{1,3}\b/g, '[IP]')
      .replace(/[a-z0-9_@%+.-]+/gi, (word: string): string => {
        if (word.includes('@') && word.includes('.')) { return '[email]'; }
        return /^[a-z0-9_-]+(?:\.[a-z0-9_-]+)*\.(?:[a-z]{2,}|xn--[a-z0-9-]+)\.?$/i.test(word) ? '[host]' : word;
      });
  }
}
