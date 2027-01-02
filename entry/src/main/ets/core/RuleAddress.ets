// Pure parsing for the offline rule simulator. Never resolves host names.
export interface RuleEndpoint {
  host: string;
  address: number[];
  port: number;
}

export class RuleAddress {
  private static ipv4(raw: string): number[] {
    const parts: string[] = raw.split('.');
    if (parts.length !== 4) { return []; }
    const bytes: number[] = [];
    for (const part of parts) {
      if (!/^(0|[1-9]\d{0,2})$/.test(part) || Number(part) > 255) { return []; }
      bytes.push(Number(part));
    }
    return bytes;
  }

  // Expand :: and an optional dotted tail before comparing any partial bytes.
  static bytes(raw: string): number[] {
    if (!raw || raw.length > 45) { return []; }
    if (!raw.includes(':')) { return RuleAddress.ipv4(raw); }
    let input: string = raw;
    if (input.includes('.')) {
      const splitAt: number = input.lastIndexOf(':') + 1;
      const tail: number[] = RuleAddress.ipv4(input.substring(splitAt));
      if (tail.length !== 4) { return []; }
      input = input.substring(0, splitAt) + (tail[0] * 256 + tail[1]).toString(16) +
        ':' + (tail[2] * 256 + tail[3]).toString(16);
    }
    const halves: string[] = input.split('::');
    if (halves.length > 2) { return []; }
    const left: string[] = halves[0] ? halves[0].split(':') : [];
    const right: string[] = halves.length === 2 && halves[1] ? halves[1].split(':') : [];
    const missing: number = 8 - left.length - right.length;
    if (halves.length === 2 ? missing < 1 : missing !== 0) { return []; }
    for (let i: number = 0; i < missing; i++) { left.push('0'); }
    const bytes: number[] = [];
    for (const part of left.concat(right)) {
      if (!/^[0-9a-fA-F]{1,4}$/.test(part)) { return []; }
      const word: number = parseInt(part, 16);
      bytes.push(word >>> 8, word & 255);
    }
    return bytes;
  }

  static inRange(address: number[], payload: string, suffix: boolean = false): boolean {
    if (address.length === 0) { return false; }
    const segments: string[] = payload.split('/');
    if (segments.length > 2 || (segments.length === 2 && !/^(0|[1-9]\d{0,2})$/.test(segments[1]))) {
      return false;
    }
    const network: number[] = RuleAddress.bytes(segments[0]);
    if (address.length !== network.length) { return false; }
    const bits: number = segments.length === 2 ? Number(segments[1]) : address.length * 8;
    if (bits > address.length * 8) { return false; }
    for (let offset: number = 0; offset < bits; offset += 8) {
      const index: number = suffix ? address.length - 1 - offset / 8 : offset / 8;
      const count: number = Math.min(8, bits - offset);
      const mask: number = suffix ? (1 << count) - 1 : 255 << (8 - count);
      if ((address[index] & mask) !== (network[index] & mask)) { return false; }
    }
    return true;
  }

  // Mirrors the embedded core's GEOIP,LAN branch, which uses netip rather than a GeoIP database.
  static isLan(bytes: number[]): boolean {
    if (bytes.length === 4) {
      return bytes[0] === 10 || bytes[0] === 127 || (bytes[0] === 192 && bytes[1] === 168) ||
        (bytes[0] === 172 && bytes[1] >= 16 && bytes[1] <= 31) ||
        (bytes[0] === 169 && bytes[1] === 254) || (bytes[0] >= 224 && bytes[0] <= 239) ||
        bytes.every((value: number): boolean => value === 0);
    }
    if (bytes.length !== 16) { return false; }
    if (bytes[10] === 255 && bytes[11] === 255 && bytes.slice(0, 10).every((n: number): boolean => n === 0)) {
      return RuleAddress.isLan(bytes.slice(12));
    }
    return (bytes[0] & 254) === 252 || bytes[0] === 255 || (bytes[0] === 254 && (bytes[1] & 192) === 128) ||
      (bytes[15] <= 1 && bytes.slice(0, 15).every((n: number): boolean => n === 0));
  }

  static endpoint(raw: string, source: boolean = false): RuleEndpoint | null {
    const text: string = raw.trim().toLowerCase();
    if (!text || text.length > 8192) { return null; }
    const url: boolean = /^https?:\/\//.test(text);
    if (source && (url || /[\/?#]/.test(text))) { return null; }
    let host: string = text.replace(/^https?:\/\//, '').split(/[\/?#]/)[0];
    let port: number = url ? (text.startsWith('https:') ? 443 : 80) : 0;
    let portPart: string = '';
    const bracketed: boolean = host.startsWith('[');
    if (bracketed) {
      const end: number = host.indexOf(']');
      if (end <= 1) { return null; }
      portPart = host.substring(end + 1);
      host = host.substring(1, end);
    } else if (host.includes(':') && host.indexOf(':') === host.lastIndexOf(':')) {
      portPart = host.substring(host.indexOf(':'));
      host = host.substring(0, host.indexOf(':'));
    }
    if (portPart.length > 0) {
      if (!/^:\d{1,5}$/.test(portPart)) { return null; }
      port = Number(portPart.substring(1));
      if (port < 1 || port > 65535) { return null; }
    }
    if (host.endsWith('.') && !host.includes(':')) { host = host.substring(0, host.length - 1); }
    const address: number[] = RuleAddress.bytes(host);
    if (bracketed && address.length !== 16) { return null; }
    if (!address.length) {
      if (source || !host || host.length > 253 || /^\d+(\.\d+){3}$/.test(host) ||
        /[\s:\[\]@,\\%\x00-\x1f]/.test(host)) { return null; }
      for (const label of host.split('.')) {
        if (!label || label.length > 63 || label.startsWith('-') || label.endsWith('-')) { return null; }
      }
    }
    return { host: host, address: address, port: port };
  }

  static portMatches(port: number, payload: string): boolean {
    if (port <= 0 || port > 65535) { return false; }
    const ranges: string[] = payload.split(/[\/,]/);
    if (ranges.length > 28) { return false; }
    let matches: boolean = false;
    for (const range of ranges) {
      const parts: string[] = range.trim().split('-');
      if (parts.length > 2 || parts.some((part: string): boolean => !/^\d{1,5}$/.test(part))) { return false; }
      const start: number = Number(parts[0]);
      const end: number = parts.length === 2 ? Number(parts[1]) : start;
      if (Math.max(start, end) > 65535) { return false; }
      if (port >= Math.min(start, end) && port <= Math.max(start, end)) { matches = true; }
    }
    return matches;
  }
}
