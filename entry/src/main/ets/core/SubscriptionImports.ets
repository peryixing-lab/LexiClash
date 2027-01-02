import { url } from '@kit.ArkTS';
import type { ProfileSubscriptionModel, SubscriptionUpdateChannel } from './CoreProtocol';
import { ImportCoordinator, LexiIncomingImportIntent } from './ImportCoordinator';
import { SubscriptionHeaders } from './SubscriptionHeaders';
import type { ParsedYamlSummary } from './YamlProfileParser';

export type ImportStep = 'choose' | 'fetch' | 'review' | 'done';
export type ImportProblem = 'invalid' | 'exists' | 'duplicate' | 'network' | 'format' | 'limit' | 'proxy';
export type ImportStatus = ImportProblem | 'new' | 'queued' | 'loading' | 'skipped' | 'ready';

export interface ImportRow {
  line: number;
  name: string;
  origin: string;
  status: ImportStatus;
  selected: boolean;
  nodes: number;
  groups: number;
  rules: number;
}

export interface ImportList {
  step: ImportStep;
  rows: ImportRow[];
  selected: number;
  available: number;
  retry: number;
  active: number;
  queued: number;
  cancelling: boolean;
  plain: boolean;
}

export interface SubscriptionImportReview {
  snapshot: () => ImportList;
  select: (line: number, selected: boolean) => void;
  download: (channel: SubscriptionUpdateChannel, notify: () => void) => Promise<void>;
  cancel: () => void;
  apply: () => string;
  close: () => void;
}

export interface StagedProfile {
  profile: ProfileSubscriptionModel;
  summary: ParsedYamlSummary;
}

export interface ProfileFetch {
  item?: StagedProfile;
  error?: ImportProblem;
}

interface ImportSource {
  url: string;
  key: string;
  origin: string;
  label: string;
}

interface ImportEntry {
  line: number;
  status: ImportStatus;
  selected: boolean;
  name: string;
  source: ImportSource | null;
  item?: StagedProfile;
}

type DownloadProfile = (link: string, label: string, channel: SubscriptionUpdateChannel) => Promise<ProfileFetch>;
type SaveImports = (profiles: StagedProfile[]) => string;

export class SubscriptionImports {
  static readonly MAX_LINKS: number = 30;
  static readonly MAX_INPUT: number = 256 * 1024;
  private static readonly MAX_STAGED_TEXT: number = 12 * 1024 * 1024;
  private entries: ImportEntry[] = [];
  private step: ImportStep = 'choose';
  private stopped: boolean = false;
  private stagedText: number = 0;
  private profiles: () => ProfileSubscriptionModel[];
  private fetch: DownloadProfile;
  private save: SaveImports;
  private en: boolean;

  private constructor(raw: string, profiles: () => ProfileSubscriptionModel[], fetch: DownloadProfile,
    save: SaveImports, en: boolean) {
    this.profiles = profiles;
    this.fetch = fetch;
    this.save = save;
    this.en = en;
    if (raw.length > SubscriptionImports.MAX_INPUT) {
      throw new Error(en ? 'The list is too long. Split it into smaller batches.' : '输入内容过长，请分批添加。');
    }
    const existing: Set<string> = this.keys();
    const seen: Set<string> = new Set<string>();
    const names: Set<string> = new Set<string>();
    for (const profile of profiles()) { names.add(profile.label); }
    const lines: string[] = raw.replace(/^\uFEFF/, '').split(/\r\n?|\n/);
    let seq: number = profiles().length + 1;
    for (let i: number = 0; i < lines.length; i++) {
      const line: string = lines[i].trim();
      if (!line || line.startsWith('#')) { continue; }
      if (this.entries.length >= SubscriptionImports.MAX_LINKS) {
        throw new Error(en ? 'Check up to 30 links at a time.' : '一次最多检查 30 条链接，请分批添加。');
      }
      const source: ImportSource | null = SubscriptionImports.parse(line);
      let state: ImportStatus = 'invalid';
      let label: string = source?.label ?? '';
      if (source) {
        state = existing.has(source.key) ? 'exists' : seen.has(source.key) ? 'duplicate' : 'new';
        seen.add(source.key);
        if (state === 'new') {
          if (!label) {
            do { label = (en ? 'Profile ' : '配置 ') + seq++; } while (names.has(label));
          }
          const base: string = label;
          let suffix: number = 2;
          while (names.has(label)) {
            const extra: string = ' (' + suffix++ + ')';
            const prefix: string = base.slice(0, 80 - extra.length).replace(/[\uD800-\uDBFF]$/, '').trimEnd();
            label = prefix + extra;
          }
          names.add(label);
        }
      }
      this.entries.push({
        line: i + 1, source: source, name: label, status: state, selected: state === 'new'
      });
    }
    if (!this.entries.length) {
      throw new Error(en ? 'Paste one subscription URL per line.' : '请每行粘贴一个订阅地址。');
    }
  }

  // The view receives copies of labels and counts. Raw addresses and downloaded
  // YAML remain private to this short-lived review. Nothing is fetched on open.
  static open(raw: string, profiles: () => ProfileSubscriptionModel[], fetch: DownloadProfile,
    save: SaveImports, english: boolean): SubscriptionImportReview {
    const plan: SubscriptionImports = new SubscriptionImports(raw, profiles, fetch, save, english);
    return {
      snapshot: (): ImportList => plan.snapshot(),
      select: (line: number, selected: boolean): void => { plan.select(line, selected); },
      download: (channel: SubscriptionUpdateChannel, notify: () => void): Promise<void> => plan.download(channel, notify),
      cancel: (): void => { if (plan.step === 'fetch') { plan.stopped = true; } },
      apply: (): string => plan.apply(),
      close: (): void => { plan.close(); }
    };
  }

  // Lowercase scheme and host, fold default ports and ignore URL fragments
  // for identity. Preserve path, query case, order and escapes for signed URLs.
  private static parse(line: string): ImportSource | null {
    if (line.length > 8192) { return null; }
    let address: string = line;
    let name: string = '';
    if (!/^[a-z][a-z0-9+.-]*:\/\//i.test(line) && line.includes('|')) {
      const divider: number = line.indexOf('|');
      name = SubscriptionHeaders.safeLabel(line.substring(0, divider));
      if (!name) { return null; }
      address = line.substring(divider + 1).trim();
    }
    if (/^(?:clash|flclash|clashmeta|yueying):\/\/install-config\?/i.test(address)) {
      const intent: LexiIncomingImportIntent | null = ImportCoordinator.parseDeepLink(address);
      if (!intent || intent.kind !== 'subscription_url') { return null; }
      address = intent.url;
      if (!name) { name = SubscriptionHeaders.safeLabel(intent.name); }
    }
    if (/[\s\\\x00-\x1f\x7f-\x9f\u200b-\u200f\u2028-\u202e\u2060-\u206f\ufeff]/.test(address)) { return null; }
    const plain: string = address.split('#')[0];
    const match: RegExpMatchArray | null = plain.match(/^(https?):\/\/([^/?#]+)(.*)$/i);
    if (!match || /[@%|]/.test(match[2]) || /%(?![\da-f]{2})/i.test(plain)) { return null; }
    // Some URL parsers normalize an empty port or drop a zero port.
    const authority: RegExpMatchArray | null = match[2].match(/^(\[[^\]]+\]|[^\[\]:]+)(?::([0-9]{1,5}))?$/);
    if (!authority || (authority[2] && (Number(authority[2]) < 1 || Number(authority[2]) > 65535))) { return null; }
    const protocol: string = match[1].toLowerCase() + '://';
    const exact: string = protocol + match[2] + match[3];
    try {
      const parsed: url.URL = url.URL.parseURL(exact);
      if (!parsed.hostname || parsed.username || parsed.password || parsed.port === '0') { return null; }
      let host: string = parsed.hostname.toLowerCase();
      if (host.includes(':') && !host.startsWith('[')) { host = '[' + host + ']'; }
      const port: number = Number(authority[2] ?? 0);
      const custom: boolean = port !== 0 && port !== (protocol === 'https://' ? 443 : 80);
      const origin: string = protocol + host + (custom ? ':' + port : '');
      const suffix: string = match[3].startsWith('/') ? match[3] : '/' + match[3];
      return { url: exact, key: origin + suffix, origin: origin, label: name };
    } catch (_error) { return null; }
  }

  private keys(): Set<string> {
    const keys: Set<string> = new Set<string>();
    for (const item of this.profiles()) {
      if (item.sourceType !== 'url' || !item.url) { continue; }
      const address: ImportSource | null = SubscriptionImports.parse(item.url.trim());
      if (address) { keys.add(address.key); }
    }
    return keys;
  }

  private eligible(entry: ImportEntry): boolean {
    return this.step === 'choose' ? entry.status === 'new' : this.step === 'review' && entry.status === 'ready';
  }

  static canRetry(status: ImportStatus): boolean {
    return status === 'network' || status === 'proxy' || status === 'format' || status === 'skipped';
  }

  private snapshot(): ImportList {
    const result: ImportList = {
      step: this.step, rows: [], selected: 0, available: 0, active: 0, queued: 0,
      retry: 0, cancelling: this.stopped && this.step === 'fetch', plain: false
    };
    for (const entry of this.entries) {
      const item: ProfileSubscriptionModel | undefined = entry.item?.profile;
      result.rows.push({
        line: entry.line, name: entry.name, origin: entry.source?.origin ?? '', status: entry.status,
        selected: entry.selected, nodes: item?.proxiesCount ?? 0, groups: item?.groupsCount ?? 0,
        rules: item?.rulesCount ?? 0
      });
      if (this.eligible(entry)) {
        result.available++;
        if (entry.selected) { result.selected++; }
      }
      if (entry.status === 'loading') { result.active++; }
      if (entry.status === 'queued') { result.queued++; }
      if (SubscriptionImports.canRetry(entry.status)) { result.retry++; }
      if (((this.step === 'choose' && entry.selected) || SubscriptionImports.canRetry(entry.status)) &&
        entry.source?.url.startsWith('http://')) {
        result.plain = true;
      }
    }
    return result;
  }

  private select(line: number, selected: boolean): void {
    for (const entry of this.entries) {
      if ((line === 0 || line === entry.line) && this.eligible(entry)) { entry.selected = selected; }
    }
  }

  private async download(channel: SubscriptionUpdateChannel, notify: () => void): Promise<void> {
    if (this.step !== 'choose' && this.step !== 'review') { return; }
    const checking: boolean = this.step === 'choose';
    const queue: ImportEntry[] = [];
    const existing: Set<string> = this.keys();
    for (const entry of this.entries) {
      const planned: boolean = checking ? entry.status === 'new' && entry.selected :
        SubscriptionImports.canRetry(entry.status);
      if (!planned || !entry.source) { continue; }
      entry.selected = false;
      if (existing.has(entry.source.key)) { entry.status = 'exists'; continue; }
      entry.status = 'queued';
      queue.push(entry);
    }
    if (!queue.length) { notify(); return; }
    this.step = 'fetch';
    this.stopped = false;
    notify();
    let cursor: number = 0;
    const worker = async (): Promise<void> => {
      while (cursor < queue.length && !this.stopped && this.step === 'fetch') {
        const entry: ImportEntry = queue[cursor++];
        const source: ImportSource | null = entry.source;
        if (!source) { continue; }
        entry.status = 'loading';
        notify();
        let result: ProfileFetch;
        try { result = await this.fetch(source.url, entry.name, channel); }
        catch (_error) { result = { error: 'network' }; }
        if (this.step !== 'fetch') { return; }
        if (!result.item) { entry.status = result.error ?? 'network'; }
        else if (this.stagedText + result.item.profile.yamlContent.length > SubscriptionImports.MAX_STAGED_TEXT) {
          entry.status = 'limit';
        } else {
          this.stagedText += result.item.profile.yamlContent.length;
          entry.status = 'ready';
          entry.item = result.item;
          entry.selected = true;
        }
        notify();
      }
    };
    await Promise.all([worker(), worker()]);
    if (this.step !== 'fetch') { return; }
    for (const entry of queue) {
      if (entry.status === 'queued') { entry.status = 'skipped'; }
    }
    this.step = 'review';
    notify();
  }

  private apply(): string {
    if (this.step !== 'review') { return this.en ? 'Complete the download first.' : '请先完成下载。'; }
    const existing: Set<string> = this.keys();
    const chosen: StagedProfile[] = [];
    let changed: boolean = false;
    for (const entry of this.entries) {
      if (entry.status !== 'ready' || !entry.selected || !entry.item || !entry.source) { continue; }
      if (existing.has(entry.source.key)) {
        entry.status = 'exists';
        entry.selected = false;
        this.stagedText -= entry.item.profile.yamlContent.length;
        entry.item = undefined;
        changed = true;
      } else { chosen.push(entry.item); }
    }
    if (changed) {
      return this.en ? 'A link was added elsewhere. Review the updated list before saving.' :
        '已有链接通过其他入口添加，请核对剩余项目后再保存。';
    }
    if (!chosen.length) { return this.en ? 'Select a profile to import.' : '请先选择要导入的配置。'; }
    const error: string = this.save(chosen);
    if (!error) { this.close(); }
    return error;
  }

  private close(): void {
    this.stopped = true;
    this.step = 'done';
    this.stagedText = 0;
    for (const entry of this.entries) {
      entry.item = undefined;
      entry.source = null;
    }
    this.entries = [];
  }
}
