import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { fileIo as fs } from '@kit.CoreFileKit';

// ImportCoordinator.ets — Unified parser for DeepLinks, opened YAML files, and QR payloads.

export type LexiIncomingImportKind = 'subscription_url' | 'share_uris' | 'yaml_content' | 'file_uri';

export interface LexiIncomingImportIntent {
  kind: LexiIncomingImportKind;
  url: string;
  name: string;
  content: string;
  fileUri: string;
}

export class ImportCoordinator {
  static async readProfileText(uri: string, limit: number = 4 * 1024 * 1024): Promise<string> {
    try {
      const file: fs.File = await fs.open(uri, fs.OpenMode.READ_ONLY);
      try {
        const st: fs.Stat = fs.statSync(file.fd);
        const len: number = Math.min(Number(st.size ?? 0), limit);
        if (len <= 0) {
          return '';
        }
        const buf: ArrayBuffer = new ArrayBuffer(len);
        const readBytes: number = fs.readSync(file.fd, buf);
        const bytes: Uint8Array = new Uint8Array(buf, 0, readBytes);
        return util.TextDecoder.create('utf-8').decodeToString(bytes);
      } finally {
        await fs.close(file);
      }
    } catch (error) {
      // Pickers report cancellation through a BusinessError. Keep its code for the caller.
      if (error instanceof Error || (error as BusinessError)?.code !== undefined) {
        throw error as Error;
      }
      throw new Error(String(error));
    }
  }

  private static readonly DEEP_LINK_PREFIXES: string[] = [
    'clash://',
    'flclash://',
    'clashmeta://',
    'yueying://'
  ];

  private static readonly SHARE_URI_PREFIXES: string[] = [
    'ss://',
    'ssr://',
    'vmess://',
    'vless://',
    'trojan://',
    'hy2://',
    'hysteria2://',
    'hysteria://',
    'tuic://',
    'wg://',
    'wireguard://',
    'anytls://',
    'socks5://',
    'socks://'
  ];

  static extractQueryParam(rawQuery: string, targetKey: string): string {
    const cleanQuery: string = rawQuery.startsWith('?') ? rawQuery.substring(1) : rawQuery;
    if (cleanQuery.length === 0) {
      return '';
    }
    const lowerTarget: string = targetKey.toLowerCase();
    const pairs: string[] = cleanQuery.split('&');
    for (let i: number = 0; i < pairs.length; i++) {
      const part: string = pairs[i];
      if (part.length === 0) {
        continue;
      }
      const eqIdx: number = part.indexOf('=');
      const rawKey: string = (eqIdx >= 0 ? part.substring(0, eqIdx) : part).trim().toLowerCase();
      if (rawKey !== lowerTarget) {
        continue;
      }
      const rawVal: string = eqIdx >= 0 ? part.substring(eqIdx + 1) : '';
      try {
        return decodeURIComponent(rawVal.replace(/\+/g, '%20')).trim();
      } catch (_err) {
        return rawVal.trim();
      }
    }
    return '';
  }

  static extractFileNameFromUri(rawUri: string): string {
    const clean: string = rawUri.trim();
    if (clean.length === 0) {
      return '';
    }
    const qIdx: number = clean.indexOf('?');
    const noQuery: string = qIdx >= 0 ? clean.substring(0, qIdx) : clean;
    const slashIdx: number = noQuery.lastIndexOf('/');
    const baseName: string = slashIdx >= 0 ? noQuery.substring(slashIdx + 1) : noQuery;
    let decoded: string = baseName;
    try {
      decoded = decodeURIComponent(baseName);
    } catch (_err) {
      decoded = baseName;
    }
    return decoded.replace(/\.(ya?ml|txt|conf)$/i, '').trim();
  }

  static hasShareUri(rawText: string): boolean {
    const lines: string[] = rawText.split(/\r?\n/);
    for (let i: number = 0; i < lines.length; i++) {
      const lower: string = lines[i].trim().toLowerCase();
      if (lower.length === 0) {
        continue;
      }
      for (let j: number = 0; j < ImportCoordinator.SHARE_URI_PREFIXES.length; j++) {
        if (lower.startsWith(ImportCoordinator.SHARE_URI_PREFIXES[j])) {
          return true;
        }
      }
    }
    return false;
  }

  static parseDeepLink(rawUri: string): LexiIncomingImportIntent | null {
    const trimmed: string = rawUri.trim();
    if (trimmed.length === 0) {
      return null;
    }
    const lower: string = trimmed.toLowerCase();

    for (let i: number = 0; i < ImportCoordinator.DEEP_LINK_PREFIXES.length; i++) {
      if (lower.startsWith(ImportCoordinator.DEEP_LINK_PREFIXES[i])) {
        const qIdx: number = trimmed.indexOf('?');
        const queryStr: string = qIdx >= 0 ? trimmed.substring(qIdx + 1) : '';
        const targetUrl: string = ImportCoordinator.extractQueryParam(queryStr, 'url');
        const profileName: string = ImportCoordinator.extractQueryParam(queryStr, 'name');
        if (targetUrl.startsWith('http://') || targetUrl.startsWith('https://')) {
          return {
            kind: 'subscription_url',
            url: targetUrl,
            name: profileName,
            content: '',
            fileUri: ''
          };
        }
        return null;
      }
    }

    if (lower.startsWith('file://') || lower.startsWith('datashare://') || /\.(ya?ml|conf|txt)$/i.test(trimmed)) {
      return {
        kind: 'file_uri',
        url: '',
        name: ImportCoordinator.extractFileNameFromUri(trimmed),
        content: '',
        fileUri: trimmed
      };
    }

    return ImportCoordinator.classifyScannedPayload(trimmed);
  }

  static classifyScannedPayload(rawText: string): LexiIncomingImportIntent | null {
    const trimmed: string = rawText.trim();
    if (trimmed.length === 0) {
      return null;
    }
    const lower: string = trimmed.toLowerCase();

    for (let i: number = 0; i < ImportCoordinator.DEEP_LINK_PREFIXES.length; i++) {
      if (lower.startsWith(ImportCoordinator.DEEP_LINK_PREFIXES[i])) {
        return ImportCoordinator.parseDeepLink(trimmed);
      }
    }

    if (!trimmed.includes('\n') && (lower.startsWith('http://') || lower.startsWith('https://'))) {
      return {
        kind: 'subscription_url',
        url: trimmed,
        name: '',
        content: '',
        fileUri: ''
      };
    }

    if (ImportCoordinator.hasShareUri(trimmed)) {
      return {
        kind: 'share_uris',
        url: '',
        name: '',
        content: trimmed,
        fileUri: ''
      };
    }

    if (
      /^\s*(proxies|proxy-groups|rules|mixed-port|port)\s*:/m.test(trimmed) ||
      (/^[A-Za-z0-9+/=_\-\r\n]{24,}$/.test(trimmed) && trimmed.length >= 24)
    ) {
      return {
        kind: 'yaml_content',
        url: '',
        name: '',
        content: trimmed,
        fileUri: ''
      };
    }

    return null;
  }
}
