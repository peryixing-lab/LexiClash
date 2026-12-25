// IpPurityService.ets — Keyless multi-dimensional IP purity, risk matrix, streaming/AI unlock,
// DNS leak, DNSBL blacklist, and SMTP mail connectivity engine (inspired by IPQuality & MyIP).

import { util } from '@kit.ArkTS';
import { http, socket } from '@kit.NetworkKit';
import { CoreController, LexiIpClassification, LexiIpIntelFlags } from './CoreController';

export type LexiIpPurityChannel = 'auto' | 'proxy' | 'direct' | 'custom';
export type LexiIpPurityPhase = 'idle' | 'running' | 'completed' | 'failed';
export type LexiIpNativeKind = 'native' | 'broadcast' | 'unknown';
export type LexiIpPurityGrade = 'excellent' | 'clean' | 'moderate' | 'high_risk';
export type LexiIpFraudRiskLevel = 'low' | 'medium' | 'high' | 'very_high' | 'unknown';
export type LexiIpFactorTriState = 'yes' | 'no' | 'na';
export type LexiIpUnlockStatus = 'unlocked' | 'partial' | 'blocked' | 'unreachable' | 'checking' | 'skipped';
export type LexiIpDnsLeakStatus =
  'idle' | 'checking' | 'safe' | 'leaked' | 'cross_region' | 'direct_baseline' | 'unavailable' | 'skipped';
export type LexiIpSectionStatus = 'idle' | 'checking' | 'done' | 'skipped';
export type LexiIpPort25Status = 'open' | 'blocked' | 'unknown' | 'skipped';

export interface LexiIpExitEndpointSummary {
  available: boolean;
  ip: string;
  countryCode: string;
  countryName: string;
  regionText: string;
  asn: string;
  isp: string;
  sourceName: string;
}

export interface LexiIpPuritySourceRecord {
  id: string;
  sourceName: string;
  countryCode: string;
  lineType: string;
  scoreText: string;
  proxy: LexiIpFactorTriState;
  vpn: LexiIpFactorTriState;
  tor: LexiIpFactorTriState;
  server: LexiIpFactorTriState;
  abuser: LexiIpFactorTriState;
  bot: LexiIpFactorTriState;
  riskScore?: number;
  hasRiskFields?: boolean;
  broadcastHint?: 'native' | 'broadcast' | '';
}

export interface LexiIpMediaUnlockItem {
  id: string;
  name: string;
  category: 'ai' | 'streaming';
  iconName: string;
  status: LexiIpUnlockStatus;
  detailCode: string;
  regionCode: string;
  unlockMode: 'native' | 'dns' | '';
  delayMs: number;
}

export interface LexiIpDnsResolverHit {
  ip: string;
  countryCode: string;
  countryName: string;
  asn: string;
  isp: string;
  providerName: string;
  isDomestic: boolean;
}

export interface LexiIpDnsLeakReport {
  status: LexiIpDnsLeakStatus;
  resolvers: LexiIpDnsResolverHit[];
  summaryZh: string;
  summaryEn: string;
}

export interface LexiIpDnsblHit {
  zone: string;
  label: string;
  returnCode: string;
}

export interface LexiIpMailCheckItem {
  id: string;
  providerName: string;
  domain: string;
  mxHost: string;
  port25Reachable: boolean;
  submissionReachable: boolean;
  status: 'reachable' | 'submission_only' | 'blocked' | 'checking' | 'skipped';
}

export interface LexiIpReputationReport {
  dnsblStatus: LexiIpSectionStatus;
  dnsblTotal: number;
  dnsblClean: number;
  dnsblListed: number;
  listedZones: LexiIpDnsblHit[];
  mailStatus: LexiIpSectionStatus;
  port25Status: LexiIpPort25Status;
  mailProviders: LexiIpMailCheckItem[];
}

export interface LexiIpPurityReport {
  runId: number;
  phase: LexiIpPurityPhase;
  progressPercent: number;
  progressZh: string;
  progressEn: string;
  errorMessage: string;
  checkedAtText: string;
  channel: LexiIpPurityChannel;
  usedProxy: boolean;
  activeNodeName: string;

  targetIp: string;
  ipVersion: 'IPv4' | 'IPv6' | '';
  countryCode: string;
  countryName: string;
  region: string;
  city: string;
  timezone: string;
  latitude: string;
  longitude: string;
  reverseDns: string;
  asn: string;
  organization: string;
  isp: string;
  registeredCountryCode: string;
  netblockName: string;
  nativeKind: LexiIpNativeKind;
  geoConsensusConsistent: boolean;
  lineType: string;

  purityScore: number;
  purityGrade: LexiIpPurityGrade;
  fraudScore: number;
  fraudScoreSource: string;
  fraudRiskLevel: LexiIpFraudRiskLevel;
  factorProxy: boolean;
  factorVpn: boolean;
  factorTor: boolean;
  factorServer: boolean;
  factorAbuser: boolean;
  factorBot: boolean;
  sourceMatrix: LexiIpPuritySourceRecord[];

  globalIpv4Exit: LexiIpExitEndpointSummary;
  globalIpv6Exit: LexiIpExitEndpointSummary;
  domesticDirectExit: LexiIpExitEndpointSummary;

  mediaUnlocks: LexiIpMediaUnlockItem[];
  dnsLeak: LexiIpDnsLeakReport;
  reputation: LexiIpReputationReport;
}

export interface LexiIpPurityRunContext {
  channel: LexiIpPurityChannel;
  customIp?: string;
  isVpnRunning: boolean;
  mixedPort: number;
  activeNodeName: string;
  canFallbackToSystemTun?: boolean;
}

export interface LexiScamalyticsParsed {
  found: boolean;
  fraudScore: number;
  riskLevel: LexiIpFraudRiskLevel;
  countryCode: string;
  asn: string;
  isp: string;
  isBlacklistedExternal: boolean;
  isVpn: LexiIpFactorTriState;
  isTor: LexiIpFactorTriState;
  isServer: LexiIpFactorTriState;
  isDatacenter: LexiIpFactorTriState;
  isPublicProxy: LexiIpFactorTriState;
  isWebProxy: LexiIpFactorTriState;
  isResidentialProxy: LexiIpFactorTriState;
  isRobot: LexiIpFactorTriState;
  fireholListed: LexiIpFactorTriState;
  ip2ProxyListed: LexiIpFactorTriState;
  ipsumListed: LexiIpFactorTriState;
  spamhausListed: LexiIpFactorTriState;
  x4bnetSpambot: LexiIpFactorTriState;
}

interface LexiHttpFetchReply {
  ok: boolean;
  status: number;
  body: string;
  headersJson: string;
  delayMs: number;
}

interface LexiDnsblZoneDef {
  zone: string;
  label: string;
}

interface LexiMailProviderDef {
  id: string;
  name: string;
  domain: string;
  mxHost: string;
  smtpHost: string;
  submissionPort: number;
}

interface LexiGeoCandidateInfo {
  sourceName: string;
  ip: string;
  countryCode: string;
  countryName: string;
  region: string;
  city: string;
  timezone: string;
  lat: string;
  lon: string;
  reverseDns: string;
  asn: string;
  org: string;
  isp: string;
  lineType: string;
  registeredCountry: string;
  scoreText: string;
  proxy: LexiIpFactorTriState;
  vpn: LexiIpFactorTriState;
  tor: LexiIpFactorTriState;
  server: LexiIpFactorTriState;
  abuser: LexiIpFactorTriState;
  bot: LexiIpFactorTriState;
  riskScore?: number;
  hasRiskFields?: boolean;
  broadcastHint?: 'native' | 'broadcast' | '';
}

export interface LexiPurityScoreInput {
  fraudScore: number;
  lineType: string;
  nativeKind: LexiIpNativeKind;
  factorProxy: boolean;
  factorVpn: boolean;
  factorTor: boolean;
  factorServer: boolean;
  factorAbuser: boolean;
  factorBot: boolean;
  dnsblListed: number;
  googleCaptcha: boolean;
  redditBlocked: boolean;
}

export interface LexiPurityScoreResult {
  score: number;
  grade: LexiIpPurityGrade;
}

export interface LexiNativeStatusEval {
  nativeKind: LexiIpNativeKind;
  geoConsensusConsistent: boolean;
}

export interface LexiParsedMediaUnlock {
  status: LexiIpUnlockStatus;
  detailCode: string;
  regionCode: string;
  unlockMode: 'native' | 'dns' | '';
}

interface LexiRdapRegistrationInfo {
  country: string;
  netName: string;
}

interface LexiDohQueryResult {
  ok: boolean;
  status: number;
  answers: string[];
}

export type LexiIpPurityListener = (report: LexiIpPurityReport) => void;

export class IpPurityService {
  private static instance: IpPurityService | null = null;
  static timeoutScale: number = 1;
  private static readonly BROWSER_UA: string =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/135.0.0.0 Safari/537.36';
  private static readonly CURL_UA: string = 'curl/8.6.0';

  static readonly DNSBL_ZONES: LexiDnsblZoneDef[] = [
    { zone: 'bl.spamcop.net', label: 'SpamCop' },
    { zone: 'b.barracudacentral.org', label: 'Barracuda' },
    { zone: 'dnsbl.sorbs.net', label: 'SORBS' },
    { zone: 'dnsbl-1.uceprotect.net', label: 'UCEPROTECT L1' },
    { zone: 'psbl.surriel.com', label: 'PSBL' },
    { zone: 'bl.blocklist.de', label: 'Blocklist.de' },
    { zone: 'all.s5h.net', label: 'S5H.net' },
    { zone: 'bl.0spam.org', label: '0Spam' },
    { zone: 'db.wpbl.info', label: 'WPBL' },
    { zone: 'ix.dnsbl.manitu.net', label: 'NiX Spam' },
    { zone: 'drone.abuse.ch', label: 'Abuse.ch Drone' },
    { zone: 'spam.spamrats.com', label: 'SpamRats' },
    { zone: 'dyna.spamrats.com', label: 'SpamRats Dyna' },
    { zone: 'bl.mailspike.net', label: 'Mailspike' }
  ];

  private static readonly MAIL_PROVIDERS: LexiMailProviderDef[] = [
    { id: 'gmail', name: 'Gmail', domain: 'gmail.com', mxHost: 'gmail-smtp-in.l.google.com', smtpHost: 'smtp.gmail.com', submissionPort: 587 },
    { id: 'outlook', name: 'Outlook', domain: 'outlook.com', mxHost: 'outlook-com.olc.protection.outlook.com', smtpHost: 'smtp-mail.outlook.com', submissionPort: 587 },
    { id: 'icloud', name: 'iCloud', domain: 'icloud.com', mxHost: 'mx01.mail.icloud.com', smtpHost: 'smtp.mail.me.com', submissionPort: 587 },
    { id: 'yahoo', name: 'Yahoo', domain: 'yahoo.com', mxHost: 'mta5.am0.yahoodns.net', smtpHost: 'smtp.mail.yahoo.com', submissionPort: 587 },
    { id: 'qq', name: 'QQ Mail', domain: 'qq.com', mxHost: 'mx3.qq.com', smtpHost: 'smtp.qq.com', submissionPort: 587 },
    { id: 'netease', name: '163 Mail', domain: '163.com', mxHost: '163mx01.mxmail.netease.com', smtpHost: 'smtp.163.com', submissionPort: 25 }
  ];

  private listeners: LexiIpPurityListener[] = [];
  private activeRunSeq: number = 0;
  private currentReport: LexiIpPurityReport = IpPurityService.createEmptyReport();

  static getInstance(): IpPurityService {
    if (IpPurityService.instance === null) {
      IpPurityService.instance = new IpPurityService();
    }
    return IpPurityService.instance;
  }

  getReport(): LexiIpPurityReport {
    return this.currentReport;
  }

  subscribe(listener: LexiIpPurityListener): void {
    if (!this.listeners.includes(listener)) {
      this.listeners.push(listener);
    }
  }

  unsubscribe(listener: LexiIpPurityListener): void {
    const idx: number = this.listeners.indexOf(listener);
    if (idx >= 0) {
      this.listeners.splice(idx, 1);
    }
  }

  cancelActiveCheck(): void {
    if (this.currentReport.phase === 'running') {
      this.activeRunSeq += 1;
      this.currentReport.phase = 'idle';
      this.currentReport.progressZh = '已取消检测';
      this.currentReport.progressEn = 'Check cancelled';
      this.emit();
    }
  }

  private emit(): void {
    for (let i: number = 0; i < this.listeners.length; i++) {
      try {
        this.listeners[i](this.currentReport);
      } catch (_err) {
        // Listener exception must not break detection pipeline.
      }
    }
  }

  static emptyExitSummary(sourceName: string = ''): LexiIpExitEndpointSummary {
    return {
      available: false,
      ip: '',
      countryCode: '',
      countryName: '',
      regionText: '',
      asn: '',
      isp: '',
      sourceName: sourceName
    };
  }

  static defaultMediaItems(): LexiIpMediaUnlockItem[] {
    return [
      { id: 'chatgpt', name: 'ChatGPT', category: 'ai', iconName: 'openai', status: 'skipped', detailCode: '', regionCode: '', unlockMode: '', delayMs: 0 },
      { id: 'claude', name: 'Claude', category: 'ai', iconName: 'claude', status: 'skipped', detailCode: '', regionCode: '', unlockMode: '', delayMs: 0 },
      { id: 'gemini', name: 'Gemini', category: 'ai', iconName: 'gemini', status: 'skipped', detailCode: '', regionCode: '', unlockMode: '', delayMs: 0 },
      { id: 'google_captcha', name: 'Google Search', category: 'ai', iconName: 'google', status: 'skipped', detailCode: '', regionCode: '', unlockMode: '', delayMs: 0 },
      { id: 'netflix', name: 'Netflix', category: 'streaming', iconName: 'netflix', status: 'skipped', detailCode: '', regionCode: '', unlockMode: '', delayMs: 0 },
      { id: 'youtube', name: 'YouTube Premium', category: 'streaming', iconName: 'youtube', status: 'skipped', detailCode: '', regionCode: '', unlockMode: '', delayMs: 0 },
      { id: 'tiktok', name: 'TikTok', category: 'streaming', iconName: 'tiktok', status: 'skipped', detailCode: '', regionCode: '', unlockMode: '', delayMs: 0 },
      { id: 'disney', name: 'Disney+', category: 'streaming', iconName: 'disneyplus', status: 'skipped', detailCode: '', regionCode: '', unlockMode: '', delayMs: 0 },
      { id: 'primevideo', name: 'Prime Video', category: 'streaming', iconName: 'primevideo', status: 'skipped', detailCode: '', regionCode: '', unlockMode: '', delayMs: 0 },
      { id: 'spotify', name: 'Spotify', category: 'streaming', iconName: 'spotify', status: 'skipped', detailCode: '', regionCode: '', unlockMode: '', delayMs: 0 },
      { id: 'reddit', name: 'Reddit', category: 'streaming', iconName: 'reddit', status: 'skipped', detailCode: '', regionCode: '', unlockMode: '', delayMs: 0 }
    ];
  }

  static defaultMailItems(): LexiIpMailCheckItem[] {
    const list: LexiIpMailCheckItem[] = [];
    for (let i: number = 0; i < IpPurityService.MAIL_PROVIDERS.length; i++) {
      const def: LexiMailProviderDef = IpPurityService.MAIL_PROVIDERS[i];
      list.push({
        id: def.id,
        providerName: def.name,
        domain: def.domain,
        mxHost: def.smtpHost,
        port25Reachable: false,
        submissionReachable: false,
        status: 'skipped'
      });
    }
    return list;
  }

  static createEmptyReport(): LexiIpPurityReport {
    return {
      runId: 0,
      phase: 'idle',
      progressPercent: 0,
      progressZh: '准备就绪',
      progressEn: 'Ready',
      errorMessage: '',
      checkedAtText: '',
      channel: 'auto',
      usedProxy: false,
      activeNodeName: '',
      targetIp: '',
      ipVersion: '',
      countryCode: '',
      countryName: '',
      region: '',
      city: '',
      timezone: '',
      latitude: '',
      longitude: '',
      reverseDns: '',
      asn: '',
      organization: '',
      isp: '',
      registeredCountryCode: '',
      netblockName: '',
      nativeKind: 'unknown',
      geoConsensusConsistent: true,
      lineType: '',
      purityScore: 0,
      purityGrade: 'clean',
      fraudScore: -1,
      fraudScoreSource: '',
      fraudRiskLevel: 'unknown',
      factorProxy: false,
      factorVpn: false,
      factorTor: false,
      factorServer: false,
      factorAbuser: false,
      factorBot: false,
      sourceMatrix: [],
      globalIpv4Exit: IpPurityService.emptyExitSummary(),
      globalIpv6Exit: IpPurityService.emptyExitSummary(),
      domesticDirectExit: IpPurityService.emptyExitSummary(),
      mediaUnlocks: IpPurityService.defaultMediaItems(),
      dnsLeak: {
        status: 'idle',
        resolvers: [],
        summaryZh: '',
        summaryEn: ''
      },
      reputation: {
        dnsblStatus: 'idle',
        dnsblTotal: 0,
        dnsblClean: 0,
        dnsblListed: 0,
        listedZones: [],
        mailStatus: 'idle',
        port25Status: 'unknown',
        mailProviders: IpPurityService.defaultMailItems()
      }
    };
  }

  // =========================================================================
  // Pure Validation, Masking & Parsing Helpers (Deterministic & Unit-Testable)
  // =========================================================================

  static isValidIpv4(raw: string): boolean {
    const trimmed: string = raw.trim();
    const parts: string[] = trimmed.split('.');
    if (parts.length !== 4) {
      return false;
    }
    for (let i: number = 0; i < 4; i++) {
      const seg: string = parts[i];
      if (!/^\d{1,3}$/.test(seg)) {
        return false;
      }
      if (seg.length > 1 && seg.startsWith('0')) {
        return false;
      }
      const num: number = Number(seg);
      if (isNaN(num) || num < 0 || num > 255) {
        return false;
      }
    }
    return true;
  }

  static isPrivateOrReservedIpv4(raw: string): boolean {
    if (!IpPurityService.isValidIpv4(raw)) {
      return true;
    }
    const p: number[] = raw.trim().split('.').map((s: string): number => Number(s));
    if (p[0] === 0 || p[0] === 10 || p[0] === 127) { return true; }
    if (p[0] === 100 && p[1] >= 64 && p[1] <= 127) { return true; }
    if (p[0] === 169 && p[1] === 254) { return true; }
    if (p[0] === 172 && p[1] >= 16 && p[1] <= 31) { return true; }
    if (p[0] === 192 && p[1] === 168) { return true; }
    if (p[0] === 198 && (p[1] === 18 || p[1] === 19)) { return true; }
    if (p[0] >= 224) { return true; }
    return false;
  }

  static isValidIpv6(raw: string): boolean {
    const trimmed: string = raw.trim();
    if (trimmed.length < 2 || !trimmed.includes(':')) {
      return false;
    }
    if (!/^[0-9a-fA-F:.]+$/.test(trimmed)) {
      return false;
    }
    const doubleColonCount: number = trimmed.split('::').length - 1;
    if (doubleColonCount > 1) {
      return false;
    }
    const groups: string[] = trimmed.split(':').filter((g: string): boolean => g.length > 0);
    if (doubleColonCount === 0 && groups.length !== 8) {
      return false;
    }
    if (groups.length > 8) {
      return false;
    }
    for (let i: number = 0; i < groups.length; i++) {
      const g: string = groups[i];
      if (g.includes('.')) {
        if (!IpPurityService.isValidIpv4(g)) {
          return false;
        }
      } else if (g.length > 4 || !/^[0-9a-fA-F]{1,4}$/.test(g)) {
        return false;
      }
    }
    return true;
  }

  static isPublicIp(raw: string): boolean {
    const trimmed: string = raw.trim();
    if (IpPurityService.isValidIpv4(trimmed)) {
      return !IpPurityService.isPrivateOrReservedIpv4(trimmed);
    }
    if (IpPurityService.isValidIpv6(trimmed)) {
      const low: string = trimmed.toLowerCase();
      if (low === '::1' || low === '::' || low.startsWith('fe80:') ||
        low.startsWith('fc') || low.startsWith('fd') || low.startsWith('ff')) {
        return false;
      }
      return true;
    }
    return false;
  }

  static reverseIpv4ForDnsbl(ip: string): string {
    if (!IpPurityService.isValidIpv4(ip)) {
      return '';
    }
    const parts: string[] = ip.trim().split('.');
    return `${parts[3]}.${parts[2]}.${parts[1]}.${parts[0]}`;
  }

  static maskIpAddress(ip: string, hide: boolean): string {
    if (!hide || ip.trim().length === 0) {
      return ip;
    }
    const trimmed: string = ip.trim();
    if (IpPurityService.isValidIpv4(trimmed)) {
      const parts: string[] = trimmed.split('.');
      return `${parts[0]}.${parts[1]}.*.*`;
    }
    if (trimmed.includes(':')) {
      const segs: string[] = trimmed.split(':').filter((s: string): boolean => s.length > 0);
      if (segs.length >= 2) {
        return `${segs[0]}:${segs[1]}:*:*`;
      }
      return '*:*:*:*';
    }
    return '*****';
  }

  static parseCloudflareTrace(body: string): Record<string, string> {
    const map: Record<string, string> = {};
    const lines: string[] = body.split('\n');
    for (let i: number = 0; i < lines.length; i++) {
      const line: string = lines[i].trim();
      const eq: number = line.indexOf('=');
      if (eq > 0) {
        const k: string = line.substring(0, eq).trim();
        const v: string = line.substring(eq + 1).trim();
        map[k] = v;
      }
    }
    return map;
  }

  static parseScamalyticsHtml(html: string): LexiScamalyticsParsed {
    const empty: LexiScamalyticsParsed = {
      found: false,
      fraudScore: -1,
      riskLevel: 'unknown',
      countryCode: '',
      asn: '',
      isp: '',
      isBlacklistedExternal: false,
      isVpn: 'na',
      isTor: 'na',
      isServer: 'na',
      isDatacenter: 'na',
      isPublicProxy: 'na',
      isWebProxy: 'na',
      isResidentialProxy: 'na',
      isRobot: 'na',
      fireholListed: 'na',
      ip2ProxyListed: 'na',
      ipsumListed: 'na',
      spamhausListed: 'na',
      x4bnetSpambot: 'na'
    };
    if (html.length === 0) {
      return empty;
    }

    let score: number = -1;
    const preScoreMatch: RegExpMatchArray | null = html.match(/"score"\s*:\s*"(\d{1,3})"/i);
    if (preScoreMatch && preScoreMatch.length > 1) {
      score = Number(preScoreMatch[1]);
    } else {
      const divScoreMatch: RegExpMatchArray | null = html.match(/Fraud\s+Score:\s*(\d{1,3})/i);
      if (divScoreMatch && divScoreMatch.length > 1) {
        score = Number(divScoreMatch[1]);
      }
    }
    if (isNaN(score) || score < 0 || score > 100) {
      score = -1;
    }

    let risk: LexiIpFraudRiskLevel = 'unknown';
    if (score >= 0) {
      if (score < 20) {
        risk = 'low';
      } else if (score < 60) {
        risk = 'medium';
      } else if (score < 90) {
        risk = 'high';
      } else {
        risk = 'very_high';
      }
    }

    const extBlackMatch: RegExpMatchArray | null = html.match(/"is_blacklisted_external"\s*:\s*(true|false)/i);
    const isExtBlack: boolean = extBlackMatch !== null && extBlackMatch[1].toLowerCase() === 'true';

    const countryMatch: RegExpMatchArray | null =
      html.match(/<th>\s*Country\s+Code\s*<\/th>\s*<td>\s*([A-Z]{2})\s*<\/td>/i);
    const asnMatch: RegExpMatchArray | null =
      html.match(/<th>\s*ASN\s*<\/th>\s*<td>(?:<a[^>]*>)?\s*(\d{1,10})\s*(?:<\/a>)?<\/td>/i);
    const ispMatch: RegExpMatchArray | null =
      html.match(/<th>\s*ISP\s+Name\s*<\/th>\s*<td>(?:<a[^>]*>)?\s*([^<]{1,100})\s*(?:<\/a>)?<\/td>/i);

    const extractTableRisk = (headerPattern: string): LexiIpFactorTriState => {
      const re: RegExp = new RegExp(
        `<th>\\s*(?:${headerPattern})\\s*<\\/th>[\\s\\S]{0,180}?<div[^>]*class="risk[^"]*"[^>]*>\\s*(Yes|No)\\s*<\\/div>`,
        'i'
      );
      const m: RegExpMatchArray | null = html.match(re);
      if (m === null || m.length < 2 || typeof m[1] !== 'string') {
        return 'na';
      }
      return m[1].toLowerCase() === 'yes' ? 'yes' : 'no';
    };

    const isVpn: LexiIpFactorTriState = extractTableRisk('Anonymizing\\s+VPN|VPN');
    const isTor: LexiIpFactorTriState = extractTableRisk('Tor\\s+Exit\\s+Node');
    const isServer: LexiIpFactorTriState = extractTableRisk('Server');
    const isDatacenter: LexiIpFactorTriState = extractTableRisk('Datacenter');
    const isPubProxy: LexiIpFactorTriState = extractTableRisk('Public\\s+Proxy');
    const isWebProxy: LexiIpFactorTriState = extractTableRisk('Web\\s+Proxy');
    const isResProxy: LexiIpFactorTriState = extractTableRisk('Residential\\s+Proxy(?:\\s+Detected)?');
    const isRobot: LexiIpFactorTriState = extractTableRisk('Search\\s+Engine\\s+Robot');
    const firehol: LexiIpFactorTriState = extractTableRisk('Firehol');
    const ip2proxy: LexiIpFactorTriState = extractTableRisk('IP2ProxyLite');
    const ipsum: LexiIpFactorTriState = extractTableRisk('IPsum');
    const spamhaus: LexiIpFactorTriState = extractTableRisk('Spamhaus');
    const x4bnet: LexiIpFactorTriState = extractTableRisk('X4Bnet\\s+Spambot');
    const effectiveServer: LexiIpFactorTriState =
      (isServer === 'yes' || isDatacenter === 'yes') ? 'yes'
        : ((isServer === 'no' || isDatacenter === 'no') ? 'no' : 'na');

    return {
      found: score >= 0 || effectiveServer !== 'na' || firehol !== 'na' || isVpn !== 'na' || isPubProxy !== 'na',
      fraudScore: score,
      riskLevel: risk,
      countryCode: countryMatch && countryMatch[1] ? countryMatch[1].toUpperCase() : '',
      asn: asnMatch && asnMatch[1] ? `AS${asnMatch[1]}` : '',
      isp: ispMatch && ispMatch[1] ? ispMatch[1].trim() : '',
      isBlacklistedExternal: isExtBlack,
      isVpn: isVpn,
      isTor: isTor,
      isServer: effectiveServer,
      isDatacenter: isDatacenter,
      isPublicProxy: isPubProxy,
      isWebProxy: isWebProxy,
      isResidentialProxy: isResProxy,
      isRobot: isRobot,
      fireholListed: firehol,
      ip2ProxyListed: ip2proxy,
      ipsumListed: ipsum,
      spamhausListed: spamhaus,
      x4bnetSpambot: x4bnet
    };
  }

  static classifyDnsblAnswers(status: number, answerIps: string[]): string {
    if (status === 3 || answerIps.length === 0) {
      return '';
    }
    for (let i: number = 0; i < answerIps.length; i++) {
      const ans: string = answerIps[i].trim();
      // RFC 5782 & Spamhaus/SORBS convention: 127.255.255.x indicates open-resolver policy rejection, NOT a listing.
      if (ans.startsWith('127.255.255.')) {
        continue;
      }
      if (ans.startsWith('127.0.')) {
        return ans;
      }
    }
    return '';
  }

  static countryNameToIso(raw: string): string {
    const trimmed: string = raw.trim();
    if (trimmed.length === 0) {
      return '';
    }
    if (/^[A-Za-z]{2}$/.test(trimmed)) {
      return trimmed.toUpperCase();
    }
    const key: string = trimmed.toLowerCase().replace(/[.,]+$/g, '').replace(/\s+/g, ' ');
    const map: Record<string, string> = {
      'united states': 'US',
      'united states of america': 'US',
      'usa': 'US',
      'u.s.a': 'US',
      'u.s': 'US',
      'canada': 'CA',
      'mexico': 'MX',
      'brazil': 'BR',
      'argentina': 'AR',
      'chile': 'CL',
      'colombia': 'CO',
      'peru': 'PE',
      'japan': 'JP',
      'south korea': 'KR',
      'korea, republic of': 'KR',
      'republic of korea': 'KR',
      'korea': 'KR',
      'singapore': 'SG',
      'hong kong': 'HK',
      'hong kong sar': 'HK',
      'hong kong sar china': 'HK',
      'taiwan': 'TW',
      'taiwan, province of china': 'TW',
      'macao': 'MO',
      'macau': 'MO',
      'china': 'CN',
      'people\'s republic of china': 'CN',
      'mainland china': 'CN',
      'united kingdom': 'GB',
      'great britain': 'GB',
      'england': 'GB',
      'uk': 'GB',
      'ireland': 'IE',
      'germany': 'DE',
      'deutschland': 'DE',
      'france': 'FR',
      'netherlands': 'NL',
      'the netherlands': 'NL',
      'belgium': 'BE',
      'luxembourg': 'LU',
      'switzerland': 'CH',
      'austria': 'AT',
      'italy': 'IT',
      'spain': 'ES',
      'portugal': 'PT',
      'sweden': 'SE',
      'norway': 'NO',
      'finland': 'FI',
      'denmark': 'DK',
      'iceland': 'IS',
      'poland': 'PL',
      'czech republic': 'CZ',
      'czechia': 'CZ',
      'hungary': 'HU',
      'romania': 'RO',
      'bulgaria': 'BG',
      'greece': 'GR',
      'ukraine': 'UA',
      'russia': 'RU',
      'russian federation': 'RU',
      'turkey': 'TR',
      'türkiye': 'TR',
      'turkiye': 'TR',
      'israel': 'IL',
      'united arab emirates': 'AE',
      'uae': 'AE',
      'saudi arabia': 'SA',
      'qatar': 'QA',
      'india': 'IN',
      'pakistan': 'PK',
      'bangladesh': 'BD',
      'thailand': 'TH',
      'vietnam': 'VN',
      'viet nam': 'VN',
      'malaysia': 'MY',
      'indonesia': 'ID',
      'philippines': 'PH',
      'australia': 'AU',
      'new zealand': 'NZ',
      'south africa': 'ZA',
      'egypt': 'EG',
      'nigeria': 'NG',
      'kenya': 'KE',
      'estonia': 'EE',
      'latvia': 'LV',
      'lithuania': 'LT',
      'croatia': 'HR',
      'slovakia': 'SK',
      'slovenia': 'SI',
      'serbia': 'RS',
      'cyprus': 'CY',
      'malta': 'MT',
      'kazakhstan': 'KZ',
      'georgia': 'GE',
      'armenia': 'AM'
    };
    return map[key] ?? '';
  }

  static parseRdapCountry(data: Record<string, Object>): string {
    if (typeof data['country'] === 'string') {
      const topCode: string = IpPurityService.countryNameToIso(String(data['country']));
      if (topCode.length === 2) {
        return topCode;
      }
    }
    if (Array.isArray(data['remarks'])) {
      const rawRemarks: string = JSON.stringify(data['remarks']);
      const cm: RegExpMatchArray | null = rawRemarks.match(/\bcountry:\s*([A-Z]{2})\b/i);
      if (cm && cm[1]) {
        return cm[1].toUpperCase();
      }
    }
    // ARIN RDAP records omit top-level "country" for native North American blocks and store the
    // registrant country inside entities[].vcardArray[1] ("adr" label / value array).
    if (Array.isArray(data['entities'])) {
      const entities: Array<Record<string, Object>> = data['entities'] as Array<Record<string, Object>>;
      const extractEntityCountry = (ent: Record<string, Object>): string => {
        const va: Object | undefined = ent['vcardArray'];
        if (Array.isArray(va) && va.length >= 2 && Array.isArray(va[1])) {
          const props: Array<Object> = va[1] as Array<Object>;
          for (let p: number = 0; p < props.length; p++) {
            const prop: Object = props[p];
            if (!Array.isArray(prop) || prop.length < 4 || prop[0] !== 'adr') {
              continue;
            }
            const valArr: Object = prop[3];
            if (Array.isArray(valArr) && valArr.length >= 7 && typeof valArr[6] === 'string') {
              const isoFromField: string = IpPurityService.countryNameToIso(String(valArr[6]));
              if (isoFromField.length === 2) {
                return isoFromField;
              }
            }
            const paramsObj: Object = prop[1];
            if (paramsObj !== undefined && paramsObj !== null && typeof paramsObj === 'object' && !Array.isArray(paramsObj)) {
              const labelRaw: Object | undefined = (paramsObj as Record<string, Object>)['label'];
              if (typeof labelRaw === 'string') {
                const lines: string[] = String(labelRaw).split(/\r?\n/)
                  .map((s: string): string => s.trim())
                  .filter((s: string): boolean => s.length > 0);
                if (lines.length > 0) {
                  const isoFromLabel: string = IpPurityService.countryNameToIso(lines[lines.length - 1]);
                  if (isoFromLabel.length === 2) {
                    return isoFromLabel;
                  }
                }
              }
            }
          }
        }
        if (Array.isArray(ent['entities'])) {
          const subEnts: Array<Record<string, Object>> = ent['entities'] as Array<Record<string, Object>>;
          for (let s: number = 0; s < subEnts.length; s++) {
            const subIso: string = extractEntityCountry(subEnts[s]);
            if (subIso.length === 2) {
              return subIso;
            }
          }
        }
        return '';
      };

      for (let i: number = 0; i < entities.length; i++) {
        const roles: Object | undefined = entities[i]['roles'];
        if (Array.isArray(roles) && (roles as string[]).includes('registrant')) {
          const iso: string = extractEntityCountry(entities[i]);
          if (iso.length === 2) {
            return iso;
          }
        }
      }
      for (let i: number = 0; i < entities.length; i++) {
        const iso: string = extractEntityCountry(entities[i]);
        if (iso.length === 2) {
          return iso;
        }
      }
    }
    return '';
  }

  static evaluateNativeStatus(
    geoCountryCode: string,
    registeredCountryCode: string,
    allGeoCountries: string[],
    broadcastHint: 'native' | 'broadcast' | '' = ''
  ): LexiNativeStatusEval {
    const primaryGeo: string = geoCountryCode.trim().toUpperCase();
    const regCode: string = registeredCountryCode.trim().toUpperCase();
    const uniqueGeos: string[] = [];
    for (let i: number = 0; i < allGeoCountries.length; i++) {
      const c: string = allGeoCountries[i].trim().toUpperCase();
      if (c.length === 2 && !uniqueGeos.includes(c)) {
        uniqueGeos.push(c);
      }
    }
    const consensus: boolean = uniqueGeos.length <= 1;
    if (primaryGeo.length !== 2) {
      return { nativeKind: 'unknown', geoConsensusConsistent: consensus };
    }
    if (regCode.length === 2) {
      if (primaryGeo === regCode && consensus) {
        return { nativeKind: 'native', geoConsensusConsistent: true };
      }
      if (primaryGeo !== regCode) {
        return { nativeKind: 'broadcast', geoConsensusConsistent: consensus };
      }
      // Registered country matches primary GeoIP, but secondary GeoIP DBs disagree (recent BGP broadcast / anycast).
      return { nativeKind: 'broadcast', geoConsensusConsistent: false };
    }
    if (!consensus) {
      return { nativeKind: 'broadcast', geoConsensusConsistent: false };
    }
    if (broadcastHint === 'broadcast') {
      return { nativeKind: 'broadcast', geoConsensusConsistent: true };
    }
    if (broadcastHint === 'native') {
      return { nativeKind: 'native', geoConsensusConsistent: true };
    }
    return { nativeKind: 'unknown', geoConsensusConsistent: true };
  }

  static computePurityScore(input: LexiPurityScoreInput): LexiPurityScoreResult {
    let score: number = 100;

    // 1. Fraud score impact (up to -45 pts)
    if (input.fraudScore >= 0) {
      score -= Math.round(input.fraudScore * 0.45);
    }

    // 2. Line type baseline
    if (input.lineType === 'DataCenter') {
      score -= 14;
    } else if (input.lineType === 'Business') {
      score -= 4;
    } else if (input.lineType === 'Residential' || input.lineType === 'Mobile') {
      score += 4;
    }

    // 3. Native vs Broadcast IP
    if (input.nativeKind === 'broadcast') {
      score -= 6;
    } else if (input.nativeKind === 'native') {
      score += 2;
    }

    // 4. Risk factors
    if (input.factorTor) { score -= 28; }
    if (input.factorAbuser) { score -= 20; }
    if (input.factorProxy) { score -= 12; }
    if (input.factorVpn) { score -= 8; }
    if (input.factorBot) { score -= 12; }

    // 5. DNSBL hits
    if (input.dnsblListed > 0) {
      score -= Math.min(30, input.dnsblListed * 8);
    }

    // 6. Real-world friction signals (MyIP ScenarioFriction style)
    if (input.googleCaptcha) { score -= 12; }
    if (input.redditBlocked) { score -= 6; }

    const clamped: number = Math.max(0, Math.min(100, score));
    let grade: LexiIpPurityGrade = 'clean';
    if (clamped >= 85) {
      grade = 'excellent';
    } else if (clamped >= 65) {
      grade = 'clean';
    } else if (clamped >= 42) {
      grade = 'moderate';
    } else {
      grade = 'high_risk';
    }
    return { score: clamped, grade: grade };
  }

  static evaluateDnsLeak(
    usedProxy: boolean,
    exitCountryCode: string,
    resolvers: LexiIpDnsResolverHit[]
  ): LexiIpDnsLeakReport {
    if (resolvers.length === 0) {
      return {
        status: 'unavailable',
        resolvers: [],
        summaryZh: '未能获取上游递归 DNS 出口记录',
        summaryEn: 'Could not retrieve upstream recursive DNS resolver records'
      };
    }
    const exitCode: string = exitCountryCode.trim().toUpperCase();
    let hasDomesticResolver: boolean = false;
    let allSameAsExit: boolean = exitCode.length === 2;
    for (let i: number = 0; i < resolvers.length; i++) {
      const r: LexiIpDnsResolverHit = resolvers[i];
      if (r.isDomestic) {
        hasDomesticResolver = true;
      }
      if (exitCode.length === 2 && r.countryCode.toUpperCase() !== exitCode) {
        allSameAsExit = false;
      }
    }

    if (!usedProxy) {
      return {
        status: 'direct_baseline',
        resolvers: resolvers,
        summaryZh: `直连模式：共探测到 ${resolvers.length} 个运营商/公共 DNS 解析出口`,
        summaryEn: `Direct mode: detected ${resolvers.length} ISP/public DNS resolver exit(s)`
      };
    }

    if (hasDomesticResolver && exitCode !== 'CN') {
      return {
        status: 'leaked',
        resolvers: resolvers,
        summaryZh: '检测到中国大陆 DNS 解析出口！海外域名解析可能存在本地 DNS 泄漏，建议开启 Fake-IP 或检查 DNS 分流配置。',
        summaryEn: 'Mainland China DNS resolver detected while proxying abroad! Enable Fake-IP or inspect DNS routing rules.'
      };
    }

    if (!allSameAsExit && exitCode.length === 2) {
      return {
        status: 'cross_region',
        resolvers: resolvers,
        summaryZh: `无国内 DNS 泄漏（探测到 ${resolvers.length} 个海外解析节点，与代理出口地区存在跨区调度）`,
        summaryEn: `No domestic DNS leak (${resolvers.length} overseas resolver(s), cross-region from proxy exit)`
      };
    }

    return {
      status: 'safe',
      resolvers: resolvers,
      summaryZh: `无 DNS 泄漏：${resolvers.length} 个解析出口均与代理网络一致`,
      summaryEn: `No DNS leak: all ${resolvers.length} DNS resolver exit(s) align with proxy tunnel`
    };
  }

  static parseNetflixUnlock(
    nonOriginalStatus: number,
    nonOriginalBody: string,
    originalStatus: number,
    originalBody: string,
    exitCountry: string
  ): LexiParsedMediaUnlock {
    if (nonOriginalStatus <= 0 && originalStatus <= 0) {
      return { status: 'unreachable', detailCode: 'timeout', regionCode: '', unlockMode: '' };
    }
    const extractRegion = (html: string): string => {
      const m1: RegExpMatchArray | null = html.match(/"id"\s*:\s*"([a-zA-Z]{2})"\s*,\s*"countryName"/);
      if (m1 && m1[1]) { return m1[1].toUpperCase(); }
      const m2: RegExpMatchArray | null = html.match(/netflix\.com\/([a-z]{2})(?:-[a-z]+)?\/title\//i);
      if (m2 && m2[1]) { return m2[1].toUpperCase(); }
      const m3: RegExpMatchArray | null = html.match(/"requestCountry"\s*:\s*\{\s*"id"\s*:\s*"([A-Za-z]{2})"/);
      if (m3 && m3[1]) { return m3[1].toUpperCase(); }
      return '';
    };
    const region: string = extractRegion(nonOriginalBody) || extractRegion(originalBody);
    const nonOrigBlocked: boolean =
      nonOriginalStatus === 403 || nonOriginalStatus === 404 ||
      nonOriginalBody.includes('Oh no!') || nonOriginalBody.includes('Not Available') ||
      nonOriginalBody.includes('nsfw-');
    const origBlocked: boolean =
      originalStatus === 403 || originalStatus === 404 ||
      originalBody.includes('Oh no!') || originalBody.includes('Not Available');

    const mode: 'native' | 'dns' | '' = (region.length === 2 && exitCountry.length === 2)
      ? (region === exitCountry.toUpperCase() ? 'native' : 'dns')
      : '';

    if (!nonOrigBlocked && nonOriginalStatus >= 200 && nonOriginalStatus < 400) {
      return { status: 'unlocked', detailCode: 'full', regionCode: region, unlockMode: mode };
    }
    if (!origBlocked && originalStatus >= 200 && originalStatus < 400) {
      return { status: 'partial', detailCode: 'originals_only', regionCode: region, unlockMode: mode };
    }
    return { status: 'blocked', detailCode: 'region_blocked', regionCode: region, unlockMode: '' };
  }

  static parseYouTubePremiumUnlock(
    status: number,
    body: string,
    exitCountry: string
  ): LexiParsedMediaUnlock {
    if (status <= 0 || body.length === 0) {
      return { status: 'unreachable', detailCode: 'timeout', regionCode: '', unlockMode: '' };
    }
    if (body.includes('www.google.cn')) {
      return { status: 'blocked', detailCode: 'cn_redirect', regionCode: 'CN', unlockMode: '' };
    }
    const regionMatch: RegExpMatchArray | null = body.match(/"contentRegion"\s*:\s*"([A-Z]{2})"/i) ??
      body.match(/"GL"\s*:\s*"([A-Z]{2})"/);
    const region: string = regionMatch && regionMatch[1] ? regionMatch[1].toUpperCase() : '';
    if (body.includes('Premium is not available in your country') || body.includes('YouTube Music is not available')) {
      return { status: 'partial', detailCode: 'no_premium', regionCode: region, unlockMode: '' };
    }
    const mode: 'native' | 'dns' | '' = (region.length === 2 && exitCountry.length === 2)
      ? (region === exitCountry.toUpperCase() ? 'native' : 'dns')
      : '';
    if (body.includes('ad-free') || body.includes('YouTube Premium') || region.length === 2) {
      return { status: 'unlocked', detailCode: 'full', regionCode: region, unlockMode: mode };
    }
    return { status: 'partial', detailCode: 'reachable', regionCode: region, unlockMode: mode };
  }

  static parseOpenAiUnlock(
    traceBody: string,
    complianceStatus: number,
    complianceBody: string,
    iosStatus: number,
    iosBody: string,
    exitCountry: string
  ): LexiParsedMediaUnlock {
    if (complianceStatus <= 0 && iosStatus <= 0 && traceBody.length === 0) {
      return { status: 'unreachable', detailCode: 'timeout', regionCode: '', unlockMode: '' };
    }
    const trace: Record<string, string> = IpPurityService.parseCloudflareTrace(traceBody);
    const loc: string = (trace['loc'] ?? '').toUpperCase();
    const unsupportedWeb: boolean = complianceBody.includes('unsupported_country') ||
      loc === 'CN' || loc === 'HK' || loc === 'MO' || loc === 'RU' || loc === 'BY' || loc === 'IR';
    const iosExplicitBlock: boolean = iosBody.includes('VPN') || iosBody.includes('vpn_not_supported') ||
      iosBody.includes('disallowed_isp') || iosBody.includes('unsupported_country');
    const vpnBlockedIos: boolean = iosExplicitBlock ||
      (iosStatus === 403 && !iosBody.includes('cf_details') && complianceStatus <= 0);
    const mode: 'native' | 'dns' | '' = (loc.length === 2 && exitCountry.length === 2)
      ? (loc === exitCountry.toUpperCase() ? 'native' : 'dns')
      : '';

    if (!unsupportedWeb && !vpnBlockedIos && (complianceStatus > 0 || iosStatus > 0 || loc.length === 2)) {
      return { status: 'unlocked', detailCode: 'full', regionCode: loc, unlockMode: mode };
    }
    if (!unsupportedWeb && vpnBlockedIos && (complianceStatus > 0 || loc.length === 2)) {
      return { status: 'partial', detailCode: 'web_only', regionCode: loc, unlockMode: mode };
    }
    if (unsupportedWeb && !vpnBlockedIos && iosStatus >= 200 && iosStatus < 400) {
      return { status: 'partial', detailCode: 'app_only', regionCode: loc, unlockMode: mode };
    }
    return {
      status: 'blocked',
      detailCode: loc === 'CN' || loc === 'HK' || loc === 'MO' ? 'region_blocked' : 'idc_blocked',
      regionCode: loc,
      unlockMode: ''
    };
  }

  // =========================================================================
  // Live Detection Pipeline (Non-Blocking Streaming + Strict JS Hard Deadlines)
  // =========================================================================

  static extractHttpRttMs(timing: http.PerformanceTiming | undefined, wallElapsedMs: number): number {
    const safeWall: number = Math.max(1, Math.round(wallElapsedMs));
    if (timing === undefined || timing === null) {
      return safeWall;
    }
    const firstSend: number = Number(timing.firstSendTiming ?? 0);
    const firstRecv: number = Number(timing.firstReceiveTiming ?? 0);
    const headerDone: number = Number(timing.responseHeaderTiming ?? 0);
    const tlsDone: number = Number(timing.tlsTiming ?? 0);
    const tcpDone: number = Number(timing.tcpTiming ?? 0);
    const totalDone: number = Number(timing.totalFinishTiming ?? 0);
    const upperBound: number = (Number.isFinite(totalDone) && totalDone > 0)
      ? Math.max(safeWall, Math.round(totalDone))
      : safeWall;

    let candidate: number = 0;
    if (Number.isFinite(firstRecv) && Number.isFinite(firstSend) && firstSend > 0 && firstRecv > firstSend) {
      candidate = Math.round(firstRecv - firstSend);
    } else if (Number.isFinite(headerDone) && Number.isFinite(firstSend) && firstSend > 0 && headerDone > firstSend) {
      candidate = Math.round(headerDone - firstSend);
    } else if (Number.isFinite(firstRecv) && Number.isFinite(tlsDone) && tlsDone > 0 && firstRecv > tlsDone) {
      candidate = Math.round(firstRecv - tlsDone);
    } else if (Number.isFinite(firstRecv) && Number.isFinite(tcpDone) && tcpDone > 0 && firstRecv > tcpDone) {
      candidate = Math.round(firstRecv - tcpDone);
    } else if (Number.isFinite(firstRecv) && firstRecv > 0) {
      candidate = Math.round(firstRecv);
    }
    if (candidate > 0) {
      return Math.max(1, Math.min(upperBound, candidate));
    }
    return safeWall;
  }

  private static pickBestPositiveDelay(delays: number[]): number {
    let best: number = -1;
    for (let i: number = 0; i < delays.length; i++) {
      const d: number = delays[i];
      if (d > 0 && (best < 0 || d < best)) {
        best = d;
      }
    }
    return best;
  }

  private buildProxyOption(useProxy: boolean, mixedPort: number): boolean | http.HttpProxy {
    if (useProxy && mixedPort > 0) {
      return { host: '127.0.0.1', port: mixedPort, exclusionList: [] };
    }
    return false;
  }

  private static scaleTimeout(ms: number, floorMs: number = 160): number {
    const scale: number = Number.isFinite(IpPurityService.timeoutScale) && IpPurityService.timeoutScale > 0
      ? IpPurityService.timeoutScale
      : 1;
    return Math.max(floorMs, Math.round(ms * scale));
  }

  private httpFetch(
    url: string,
    proxyOpt: boolean | http.HttpProxy,
    connectTimeout: number = 4800,
    readTimeout: number = 7200,
    headers?: Record<string, string>,
    family: http.AddressFamily = http.AddressFamily.ONLY_V4,
    reuseConn: boolean = false,
    abortHandles?: Array<() => void>
  ): Promise<LexiHttpFetchReply> {
    const client: http.HttpRequest = http.createHttp();
    const startAt: number = Date.now();
    const scaledConnect: number = IpPurityService.scaleTimeout(connectTimeout, 180);
    // Note: in HarmonyOS @ohos.net.http (libcurl), readTimeout maps to CURLOPT_TIMEOUT_MS,
    // which bounds the ENTIRE transfer (DNS + proxy handshake + TLS + redirects + full body download).
    const scaledRead: number = IpPurityService.scaleTimeout(readTimeout, 220);
    const hardLimitMs: number = Math.max(
      260,
      Math.min(15000, Math.max(scaledConnect, scaledRead) + IpPurityService.scaleTimeout(1200, 80))
    );
    const reqHeaders: Record<string, string> = headers ?? {
      'User-Agent': IpPurityService.BROWSER_UA,
      'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,application/json,*/*;q=0.8',
      'Accept-Language': 'en-US,en;q=0.9',
      'Cache-Control': 'no-cache'
    };

    return new Promise<LexiHttpFetchReply>((resolve: (val: LexiHttpFetchReply) => void): void => {
      let settled: boolean = false;
      let timerId: number = -1;
      const finish = (reply: LexiHttpFetchReply): void => {
        if (settled) {
          return;
        }
        settled = true;
        if (timerId !== -1) {
          clearTimeout(timerId);
          timerId = -1;
        }
        try {
          client.destroy();
        } catch (_destroyErr) {
          // Ignore teardown errors on timed-out native handles.
        }
        resolve(reply);
      };

      if (abortHandles !== undefined) {
        abortHandles.push((): void => {
          finish({
            ok: false,
            status: -1,
            body: '',
            headersJson: '{}',
            delayMs: -1
          });
        });
      }

      timerId = setTimeout((): void => {
        finish({
          ok: false,
          status: -1,
          body: '',
          headersJson: '{}',
          delayMs: -1
        });
      }, hardLimitMs);

      client.request(url, {
        usingProxy: proxyOpt,
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.STRING,
        usingCache: false,
        reuseConnections: reuseConn,
        addressFamily: family,
        maxLimit: 6 * 1024 * 1024,
        header: reqHeaders,
        connectTimeout: scaledConnect,
        readTimeout: scaledRead
      }).then((resp: http.HttpResponse): void => {
        const elapsed: number = Math.max(1, Date.now() - startAt);
        const rttMs: number = IpPurityService.extractHttpRttMs(resp.performanceTiming, elapsed);
        const bodyStr: string = resp.result !== undefined && resp.result !== null ? String(resp.result) : '';
        finish({
          ok: resp.responseCode >= 200 && resp.responseCode < 400,
          status: resp.responseCode,
          body: bodyStr,
          headersJson: JSON.stringify(resp.header ?? {}),
          delayMs: rttMs
        });
      }).catch((): void => {
        finish({
          ok: false,
          status: -1,
          body: '',
          headersJson: '{}',
          delayMs: -1
        });
      });
    });
  }

  private async httpFetchResilient(
    url: string,
    proxyOpt: boolean | http.HttpProxy,
    connectTimeout: number = 5500,
    readTimeout: number = 9500,
    headers?: Record<string, string>,
    primaryFamily: http.AddressFamily = http.AddressFamily.ONLY_V4,
    allowTunFallback: boolean = false
  ): Promise<LexiHttpFetchReply> {
    const first: LexiHttpFetchReply = await this.httpFetch(
      url,
      proxyOpt,
      connectTimeout,
      readTimeout,
      headers,
      primaryFamily
    );
    if (first.status > 0 || IpPurityService.timeoutScale < 0.5) {
      return first;
    }
    const fallbackProxy: boolean | http.HttpProxy = (allowTunFallback && proxyOpt !== false) ? false : proxyOpt;
    return await this.httpFetch(
      url,
      fallbackProxy,
      connectTimeout,
      readTimeout,
      headers,
      http.AddressFamily.DEFAULT
    );
  }

  private raceFirstValid<T>(tasks: Array<Promise<T | null>>, abortHandles?: Array<() => void>): Promise<T | null> {
    if (tasks.length === 0) {
      return Promise.resolve<T | null>(null);
    }
    return new Promise<T | null>((resolve: (val: T | null) => void): void => {
      let settled: boolean = false;
      let remaining: number = tasks.length;
      const cancelLosers = (): void => {
        if (abortHandles === undefined) {
          return;
        }
        const pending: Array<() => void> = abortHandles.splice(0, abortHandles.length);
        for (let k: number = 0; k < pending.length; k++) {
          try { pending[k](); } catch (_err) {}
        }
      };
      for (let i: number = 0; i < tasks.length; i++) {
        tasks[i].then((res: T | null): void => {
          if (!settled && res !== null) {
            settled = true;
            cancelLosers();
            resolve(res);
            return;
          }
          remaining -= 1;
          if (!settled && remaining <= 0) {
            settled = true;
            resolve(null);
          }
        }).catch((): void => {
          remaining -= 1;
          if (!settled && remaining <= 0) {
            settled = true;
            resolve(null);
          }
        });
      }
    });
  }

  private async runBoundedPoolAsync(jobs: Array<() => Promise<void>>, concurrency: number, seq: number): Promise<void> {
    if (jobs.length === 0) {
      return;
    }
    let cursor: number = 0;
    const workerCount: number = Math.max(1, Math.min(concurrency, jobs.length));
    const workers: Promise<void>[] = [];
    for (let w: number = 0; w < workerCount; w++) {
      workers.push((async (): Promise<void> => {
        while (cursor < jobs.length && seq === this.activeRunSeq) {
          const idx: number = cursor++;
          try {
            await jobs[idx]();
          } catch (_jobErr) {
            // Individual probe errors must never stall the pool.
          }
        }
      })());
    }
    await Promise.all(workers);
  }

  private randomAlphaNum(len: number): string {
    const alphabet: string = 'abcdefghijklmnopqrstuvwxyz0123456789';
    let out: string = '';
    for (let i: number = 0; i < len; i++) {
      out += alphabet.charAt(Math.floor(Math.random() * alphabet.length));
    }
    return out;
  }

  private formatNowTime(): string {
    const d: Date = new Date();
    const pad = (n: number): string => (n < 10 ? `0${n}` : `${n}`);
    return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}:${pad(d.getSeconds())}`;
  }

  async runFullCheckAsync(ctx: LexiIpPurityRunContext): Promise<LexiIpPurityReport> {
    const seq: number = ++this.activeRunSeq;
    const isCustom: boolean = ctx.channel === 'custom';
    const wantProxy: boolean = ctx.channel === 'proxy' || (ctx.channel === 'auto' && ctx.isVpnRunning);
    const allowTunFallback: boolean = ctx.canFallbackToSystemTun === true && ctx.isVpnRunning;
    const useProxy: boolean = !isCustom && wantProxy && ctx.isVpnRunning && (ctx.mixedPort > 0 || allowTunFallback);
    let proxyOpt: boolean | http.HttpProxy = this.buildProxyOption(useProxy, ctx.mixedPort);
    let usedSystemTunFallback: boolean = useProxy && ctx.mixedPort <= 0;

    const report: LexiIpPurityReport = IpPurityService.createEmptyReport();
    report.runId = seq;
    report.phase = 'running';
    report.channel = ctx.channel;
    report.usedProxy = useProxy;
    report.activeNodeName = useProxy ? ctx.activeNodeName : '';
    report.checkedAtText = this.formatNowTime();
    report.progressPercent = 8;
    report.progressZh = '正在快速定位出口 IP…';
    report.progressEn = 'Locating exit IP…';
    this.currentReport = report;
    this.emit();

    try {
      if (ctx.channel === 'proxy' && (!ctx.isVpnRunning || (ctx.mixedPort <= 0 && !allowTunFallback))) {
        report.phase = 'failed';
        report.errorMessage = '代理未启动，请先在仪表盘连接 VPN 或切换至「直连对照 / 指定 IP」模式';
        report.progressZh = '代理未启动';
        report.progressEn = 'Proxy tunnel is not running';
        this.emit();
        return report;
      }

      let deferSideExitsToPool: boolean = false;
      if (isCustom) {
        const candidateIp: string = (ctx.customIp ?? '').trim();
        if (!IpPurityService.isPublicIp(candidateIp)) {
          report.phase = 'failed';
          report.errorMessage = '请输入有效的公网 IPv4 或 IPv6 地址（不含局域网/保留段）';
          report.progressZh = '无效的公网 IP';
          report.progressEn = 'Invalid public IP address';
          this.emit();
          return report;
        }
        report.targetIp = candidateIp;
        report.ipVersion = candidateIp.includes(':') ? 'IPv6' : 'IPv4';
      } else {
        // Race primary IPv4 exit across 4 fast sources and immediately destroy losing clients
        // so HarmonyOS NETSTACK threads are completely free for the unlock/intel wave!
        await this.discoverPrimaryExitAsync(report, proxyOpt);
        if (seq !== this.activeRunSeq) { return report; }

        // If local HTTP proxy port failed (e.g. port mismatch / auth) while system VPN TUN is active,
        // automatically fall back to routing directly through the system VPN TUN interface!
        if (!report.globalIpv4Exit.available && useProxy && proxyOpt !== false && allowTunFallback) {
          await this.discoverPrimaryExitAsync(report, false);
          if (seq !== this.activeRunSeq) { return report; }
          if (report.globalIpv4Exit.available) {
            proxyOpt = false;
            usedSystemTunFallback = true;
          }
        }

        if (report.globalIpv4Exit.available) {
          report.targetIp = report.globalIpv4Exit.ip;
          report.ipVersion = 'IPv4';
          deferSideExitsToPool = true;
          // Seed Hero Card immediately from winning exit metadata without folding city into region.
          report.countryCode = report.globalIpv4Exit.countryCode;
          report.countryName = report.globalIpv4Exit.countryName;
          const regionSegs: string[] = report.globalIpv4Exit.regionText
            .split('·')
            .map((s: string): string => s.trim())
            .filter((s: string): boolean => s.length > 0);
          report.region = regionSegs[0] ?? '';
          report.city = regionSegs.length > 1 ? regionSegs[regionSegs.length - 1] : '';
          report.asn = report.globalIpv4Exit.asn;
          report.isp = report.globalIpv4Exit.isp;
          report.organization = report.globalIpv4Exit.isp;
          const quickClass: LexiIpClassification = CoreController.classifyOutboundIp(report.isp, report.asn);
          report.lineType = quickClass.ipType || 'Residential';
          this.recomputeCompositePurity(report);
        } else {
          // Wait for IPv6 / Domestic fallback only if IPv4 completely failed
          await Promise.all<void>([
            this.discoverIpv6ExitAsync(report, proxyOpt, seq),
            this.discoverDomesticDirectExitAsync(report, seq)
          ]);
          if (seq !== this.activeRunSeq) { return report; }
          if (!report.globalIpv6Exit.available && useProxy && proxyOpt !== false && allowTunFallback) {
            await this.discoverIpv6ExitAsync(report, false, seq);
            if (report.globalIpv6Exit.available) {
              proxyOpt = false;
              usedSystemTunFallback = true;
            }
          }
          if (report.globalIpv6Exit.available) {
            report.targetIp = report.globalIpv6Exit.ip;
            report.ipVersion = 'IPv6';
          } else if (!useProxy && report.domesticDirectExit.available) {
            report.targetIp = report.domesticDirectExit.ip;
            report.ipVersion = report.targetIp.includes(':') ? 'IPv6' : 'IPv4';
          }
        }

        if (report.targetIp.length === 0) {
          report.phase = 'failed';
          report.errorMessage = useProxy
            ? '无法通过当前代理节点获取出口 IP，请检查节点连通性或切换节点后重试'
            : '无法获取当前网络出口 IP，请检查网络连接';
          report.progressZh = '出口 IP 获取失败';
          report.progressEn = 'Failed to detect exit IP';
          this.emit();
          return report;
        }
      }

      // Initialize live statuses immediately so all cards appear and stream results progressively
      if (!isCustom) {
        for (let i: number = 0; i < report.mediaUnlocks.length; i++) {
          report.mediaUnlocks[i].status = 'checking';
        }
        report.dnsLeak.status = 'checking';
        report.reputation.mailStatus = 'checking';
        for (let i: number = 0; i < report.reputation.mailProviders.length; i++) {
          report.reputation.mailProviders[i].status = 'checking';
        }
      }
      report.reputation.dnsblStatus = report.ipVersion === 'IPv4' ? 'checking' : 'skipped';

      const intelProxyOpt: boolean | http.HttpProxy = usedSystemTunFallback
        ? false
        : ((ctx.isVpnRunning && ctx.mixedPort > 0) ? this.buildProxyOption(true, ctx.mixedPort) : proxyOpt);
      const probeFamily: http.AddressFamily =
        report.ipVersion === 'IPv6' ? http.AddressFamily.DEFAULT : http.AddressFamily.ONLY_V4;

      // Build unified streaming job list with smooth per-task progress (15% -> 96%)
      const intelJobsCount: number = isCustom ? 8 : 9;
      const dnsblJobsCount: number = report.ipVersion === 'IPv4' ? IpPurityService.DNSBL_ZONES.length : 0;
      const totalSteps: number = intelJobsCount + dnsblJobsCount + (isCustom ? 0 : (11 + 1 + IpPurityService.MAIL_PROVIDERS.length));
      let doneSteps: number = 0;

      const tickProgress = (zh: string, en: string): void => {
        if (seq !== this.activeRunSeq) { return; }
        doneSteps += 1;
        const ratio: number = Math.min(1, doneSteps / Math.max(1, totalSteps));
        report.progressPercent = Math.min(97, Math.max(15, Math.round(15 + ratio * 82)));
        report.progressZh = zh;
        report.progressEn = en;
        this.emit();
      };

      report.progressPercent = 15;
      report.progressZh = `已识别出口 ${report.targetIp}，正在并发核验多源数据…`;
      report.progressEn = `Exit ${report.targetIp} found, running parallel checks…`;
      this.emit();

      // Shared mutable collector for progressive multi-DB intelligence
      const candidates: LexiGeoCandidateInfo[] = [];
      let latestScam: LexiScamalyticsParsed = IpPurityService.parseScamalyticsHtml('');
      let latestRdap: LexiRdapRegistrationInfo = { country: '', netName: '' };

      const refreshIntelMatrix = (): void => {
        if (seq !== this.activeRunSeq) { return; }
        this.rebuildIntelState(report, candidates, latestScam, latestRdap);
      };

      const allJobs: Array<() => Promise<void>> = [];
      const ip: string = report.targetIp;
      const encodedIp: string = encodeURIComponent(ip);

      // Priority Wave 1: Multi-DB Intelligence, Risk Factor & WHOIS/RIR Registry tasks
      allJobs.push(async (): Promise<void> => {
        const c: LexiGeoCandidateInfo | null = await this.fetchIpApiComDetailAsync(ip, intelProxyOpt, allowTunFallback);
        if (c !== null) { candidates.push(c); refreshIntelMatrix(); }
        tickProgress('已完成 ip-api 基础与机房画像…', 'Checked ip-api intelligence…');
      });
      allJobs.push(async (): Promise<void> => {
        const c: LexiGeoCandidateInfo | null = await this.fetchIpQueryDetailAsync(ip, intelProxyOpt, allowTunFallback);
        if (c !== null) { candidates.push(c); refreshIntelMatrix(); }
        tickProgress('已完成 ipquery.io 风险因子核验…', 'Checked ipquery.io risk factors…');
      });
      allJobs.push(async (): Promise<void> => {
        const c: LexiGeoCandidateInfo | null = await this.fetchProxyCheckDetailAsync(ip, intelProxyOpt, allowTunFallback);
        if (c !== null) { candidates.push(c); refreshIntelMatrix(); }
        tickProgress('已完成 proxycheck.io 代理与风险核验…', 'Checked proxycheck.io intelligence…');
      });
      if (!isCustom) {
        allJobs.push(async (): Promise<void> => {
          const c: LexiGeoCandidateInfo | null = await this.fetchIpPureDetailAsync(ip, proxyOpt, allowTunFallback);
          if (c !== null) { candidates.push(c); refreshIntelMatrix(); }
          tickProgress('已完成 IPPure 纯净度与广播属性核验…', 'Checked IPPure purity & origin…');
        });
      }
      allJobs.push(async (): Promise<void> => {
        const r: LexiHttpFetchReply = await this.httpFetchResilient(
          `https://scamalytics.com/ip/${encodedIp}`,
          intelProxyOpt,
          6000,
          10500,
          undefined,
          probeFamily,
          allowTunFallback
        );
        if (r.ok) {
          latestScam = IpPurityService.parseScamalyticsHtml(r.body);
          if (latestScam.found) { refreshIntelMatrix(); }
        }
        tickProgress('已完成 Scamalytics 欺诈风险核验…', 'Checked Scamalytics fraud score…');
      });
      allJobs.push(async (): Promise<void> => {
        const c: LexiGeoCandidateInfo | null = await this.fetchIpapiIsDetailAsync(ip, intelProxyOpt, allowTunFallback);
        if (c !== null) { candidates.push(c); refreshIntelMatrix(); }
        tickProgress('已完成 ipapi.is 运营商与归属核验…', 'Checked ipapi.is intelligence…');
      });
      allJobs.push(async (): Promise<void> => {
        const c: LexiGeoCandidateInfo | null = await this.fetchIpWhoIsDetailAsync(ip, intelProxyOpt, allowTunFallback);
        if (c !== null) { candidates.push(c); refreshIntelMatrix(); }
        tickProgress('已完成 IPWHOIS 归属核验…', 'Checked IPWHOIS database…');
      });
      allJobs.push(async (): Promise<void> => {
        const c: LexiGeoCandidateInfo | null = await this.fetchIpSbDetailAsync(ip, intelProxyOpt, allowTunFallback);
        if (c !== null) { candidates.push(c); refreshIntelMatrix(); }
        tickProgress('已完成 MaxMind (IP.SB) 路由核验…', 'Checked MaxMind (IP.SB)…');
      });
      allJobs.push(async (): Promise<void> => {
        const rdap: LexiRdapRegistrationInfo = await this.fetchRdapRegistrationAsync(ip, intelProxyOpt, allowTunFallback);
        if (rdap.country.length === 2 || rdap.netName.length > 0) {
          latestRdap = rdap;
          refreshIntelMatrix();
        }
        tickProgress('已完成 RIR WHOIS 原生/广播鉴定…', 'Checked RIR RDAP registration…');
      });

      // Wave 2: Streaming & AI Unlocks + DNS Leak + Side Exit Comparison
      if (!isCustom) {
        if (deferSideExitsToPool) {
          allJobs.push(async (): Promise<void> => {
            await this.discoverDomesticDirectExitAsync(report, seq);
          });
          allJobs.push(async (): Promise<void> => {
            await this.discoverIpv6ExitAsync(report, proxyOpt, seq);
          });
        }

        allJobs.push(async (): Promise<void> => {
          await this.runDnsLeakCheckAsync(report, proxyOpt, useProxy, seq);
          tickProgress('已完成 DNS 泄漏探测…', 'Completed DNS leak test…');
        });

        const mediaJobs: Array<() => Promise<void>> = this.buildMediaUnlockJobs(
          report,
          proxyOpt,
          probeFamily,
          allowTunFallback,
          seq,
          (srvName: string): void => {
            this.recomputeCompositePurity(report);
            tickProgress(`已完成 ${srvName} 解锁检测…`, `Checked ${srvName} unlock…`);
          }
        );
        for (let i: number = 0; i < mediaJobs.length; i++) {
          allJobs.push(mediaJobs[i]);
        }
      }

      // Wave 3: Fast DoH DNSBL zones
      let dnsblChecked: number = 0;
      let dnsblClean: number = 0;
      const revIpv4: string = IpPurityService.reverseIpv4ForDnsbl(ip);
      if (report.ipVersion === 'IPv4' && revIpv4.length > 0) {
        const preferGlobalDoh: boolean = useProxy || ctx.isVpnRunning;
        for (let i: number = 0; i < IpPurityService.DNSBL_ZONES.length; i++) {
          const zoneDef: LexiDnsblZoneDef = IpPurityService.DNSBL_ZONES[i];
          allJobs.push(async (): Promise<void> => {
            const res: LexiDohQueryResult = await this.queryDohJsonAsync(
              `${revIpv4}.${zoneDef.zone}`,
              1,
              'A',
              intelProxyOpt,
              preferGlobalDoh
            );
            if (seq !== this.activeRunSeq) { return; }
            if (res.ok) {
              dnsblChecked += 1;
              const hitCode: string = IpPurityService.classifyDnsblAnswers(res.status, res.answers);
              if (hitCode.length > 0) {
                const exists: boolean = report.reputation.listedZones.some(
                  (z: LexiIpDnsblHit): boolean => z.zone === zoneDef.zone
                );
                if (!exists) {
                  report.reputation.listedZones.push({
                    zone: zoneDef.zone,
                    label: zoneDef.label,
                    returnCode: hitCode
                  });
                }
              } else {
                dnsblClean += 1;
              }
              report.reputation.dnsblListed = report.reputation.listedZones.length;
              report.reputation.dnsblClean = dnsblClean;
              report.reputation.dnsblTotal = dnsblClean + report.reputation.listedZones.length;
            }
            tickProgress(`正在扫描 DNSBL 黑名单 (${zoneDef.label})…`, `Scanning DNSBL (${zoneDef.label})…`);
          });
        }
      }

      // Wave 4: Parallel SMTP Mail Connectivity (fast TCP 25 + 587)
      let anyPort25Open: boolean = false;
      let mailTestedCount: number = 0;
      if (!isCustom) {
        for (let i: number = 0; i < IpPurityService.MAIL_PROVIDERS.length; i++) {
          const def: LexiMailProviderDef = IpPurityService.MAIL_PROVIDERS[i];
          const mailIdx: number = i;
          allJobs.push(async (): Promise<void> => {
            await this.checkSingleMailProviderAsync(
              report,
              def,
              mailIdx,
              intelProxyOpt,
              useProxy && !usedSystemTunFallback,
              usedSystemTunFallback ? 0 : ctx.mixedPort,
              seq
            );
            if (seq !== this.activeRunSeq) { return; }
            mailTestedCount += 1;
            if (report.reputation.mailProviders[mailIdx].port25Reachable) {
              anyPort25Open = true;
            }
            report.reputation.port25Status = anyPort25Open ? 'open' : (mailTestedCount >= IpPurityService.MAIL_PROVIDERS.length ? 'blocked' : 'unknown');
            tickProgress(`已完成 ${def.name} 邮局端口探测…`, `Probed ${def.name} SMTP ports…`);
          });
        }
      }

      // Run all jobs through a bounded 4-worker pool so HarmonyOS NETSTACK threads are never queued/starved
      await this.runBoundedPoolAsync(allJobs, 4, seq);
      if (seq !== this.activeRunSeq) { return report; }

      if (report.ipVersion === 'IPv4') {
        report.reputation.dnsblListed = report.reputation.listedZones.length;
        report.reputation.dnsblClean = dnsblClean;
        report.reputation.dnsblTotal = Math.max(dnsblChecked, dnsblClean + report.reputation.listedZones.length);
        report.reputation.dnsblStatus = 'done';
      }
      if (!isCustom) {
        report.reputation.port25Status = mailTestedCount > 0 ? (anyPort25Open ? 'open' : 'blocked') : 'unknown';
        report.reputation.mailStatus = 'done';
        // Re-evaluate DNS leak against finalized exit countryCode
        if (report.dnsLeak.resolvers.length > 0) {
          report.dnsLeak = IpPurityService.evaluateDnsLeak(useProxy, report.countryCode, report.dnsLeak.resolvers);
        }
      }

      this.recomputeCompositePurity(report);
      report.phase = 'completed';
      report.progressPercent = 100;
      report.progressZh = '检测完成';
      report.progressEn = 'Inspection complete';
      this.emit();
      return report;
    } catch (err) {
      if (seq === this.activeRunSeq) {
        report.phase = 'failed';
        report.errorMessage = err instanceof Error ? err.message : String(err);
        report.progressZh = '检测中断';
        report.progressEn = 'Check interrupted';
        this.emit();
      }
      return report;
    }
  }

  private rebuildIntelState(
    report: LexiIpPurityReport,
    candidates: LexiGeoCandidateInfo[],
    scam: LexiScamalyticsParsed,
    rdapInfo: LexiRdapRegistrationInfo
  ): void {
    const ip: string = report.targetIp;
    const geoCountries: string[] = [];

    for (let i: number = 0; i < candidates.length; i++) {
      const c: LexiGeoCandidateInfo = candidates[i];
      if (c.countryCode.length === 2) {
        geoCountries.push(c.countryCode);
      }
      if (report.countryCode.length === 0 && c.countryCode.length === 2) { report.countryCode = c.countryCode; }
      if (report.countryName.length === 0 && c.countryName.length > 0) { report.countryName = c.countryName; }
      if (report.region.length === 0 && c.region.length > 0) { report.region = c.region; }
      if (report.city.length === 0 && c.city.length > 0) { report.city = c.city; }
      if (report.timezone.length === 0 && c.timezone.length > 0) { report.timezone = c.timezone; }
      if (report.latitude.length === 0 && c.lat.length > 0) { report.latitude = c.lat; }
      if (report.longitude.length === 0 && c.lon.length > 0) { report.longitude = c.lon; }
      if (report.reverseDns.length === 0 && c.reverseDns.length > 0) { report.reverseDns = c.reverseDns; }
      if (report.asn.length === 0 && c.asn.length > 0) { report.asn = c.asn; }
      if (report.organization.length === 0 && c.org.length > 0) { report.organization = c.org; }
      if (report.isp.length === 0 && c.isp.length > 0) { report.isp = c.isp; }
      if (report.registeredCountryCode.length === 0 && c.registeredCountry.length === 2) {
        report.registeredCountryCode = c.registeredCountry;
      }
    }
    if (scam.countryCode.length === 2) {
      geoCountries.push(scam.countryCode);
      if (report.countryCode.length === 0) { report.countryCode = scam.countryCode; }
    }
    if (report.asn.length === 0 && scam.asn.length > 0) { report.asn = scam.asn; }
    if (report.isp.length === 0 && scam.isp.length > 0) { report.isp = scam.isp; }
    if (report.organization.length === 0 && report.isp.length > 0) { report.organization = report.isp; }

    if (rdapInfo.country.length === 2) {
      report.registeredCountryCode = rdapInfo.country;
    }
    if (rdapInfo.netName.length > 0) {
      report.netblockName = rdapInfo.netName;
    }

    if (report.globalIpv4Exit.available && report.globalIpv4Exit.ip === ip) {
      if (report.globalIpv4Exit.countryCode.length === 0) { report.globalIpv4Exit.countryCode = report.countryCode; }
      if (report.globalIpv4Exit.countryName.length === 0) { report.globalIpv4Exit.countryName = report.countryName; }
      if (report.globalIpv4Exit.asn.length === 0) { report.globalIpv4Exit.asn = report.asn; }
      if (report.globalIpv4Exit.isp.length === 0) { report.globalIpv4Exit.isp = report.isp || report.organization; }
    }

    const matrix: LexiIpPuritySourceRecord[] = [];
    const addThreatHitOnce = (zone: string, label: string, code: string): void => {
      const exists: boolean = report.reputation.listedZones.some((z: LexiIpDnsblHit): boolean => z.zone === zone);
      if (!exists) {
        report.reputation.listedZones.push({ zone: zone, label: label, returnCode: code });
        report.reputation.dnsblListed = report.reputation.listedZones.length;
      }
    };

    if (scam.found) {
      if (scam.fraudScore >= 0) {
        report.fraudScore = scam.fraudScore;
        report.fraudScoreSource = 'Scamalytics';
        report.fraudRiskLevel = scam.riskLevel;
      }
      const scamProxy: LexiIpFactorTriState =
        (scam.isPublicProxy === 'yes' || scam.isWebProxy === 'yes' || scam.isResidentialProxy === 'yes' || scam.ip2ProxyListed === 'yes') ? 'yes'
          : ((scam.isPublicProxy === 'no' || scam.isWebProxy === 'no' || scam.isResidentialProxy === 'no') ? 'no' : 'na');
      const scamAbuse: LexiIpFactorTriState =
        (scam.isBlacklistedExternal || scam.fireholListed === 'yes' || scam.ipsumListed === 'yes' || scam.spamhausListed === 'yes') ? 'yes' : 'no';
      const scamBot: LexiIpFactorTriState =
        (scam.isRobot === 'yes' || scam.x4bnetSpambot === 'yes') ? 'yes'
          : ((scam.isRobot === 'no' && scam.x4bnetSpambot === 'no') ? 'no' : 'na');
      matrix.push({
        id: 'scamalytics',
        sourceName: 'Scamalytics',
        countryCode: scam.countryCode || report.countryCode,
        lineType: scam.isServer === 'yes' ? 'DataCenter' : '',
        scoreText: scam.fraudScore >= 0 ? `${scam.fraudScore} / 100` : '—',
        proxy: scamProxy,
        vpn: scam.isVpn,
        tor: scam.isTor,
        server: scam.isServer,
        abuser: scamAbuse,
        bot: scamBot
      });

      if (scam.fireholListed === 'yes') { addThreatHitOnce('firehol.org', 'FireHOL Blocklist', 'Listed'); }
      if (scam.ipsumListed === 'yes') { addThreatHitOnce('ipsum.stamparm', 'IPsum Blocklist', 'Listed'); }
      if (scam.spamhausListed === 'yes') { addThreatHitOnce('spamhaus.org', 'Spamhaus', 'Listed'); }
      if (scam.x4bnetSpambot === 'yes') { addThreatHitOnce('x4bnet.spambot', 'X4Bnet Spambot', 'Listed'); }
      if (scam.ip2ProxyListed === 'yes') { addThreatHitOnce('ip2proxy.lite', 'IP2ProxyLite', 'Proxy'); }
    }

    const hasOtherRiskRows: boolean = scam.found || candidates.some((c: LexiGeoCandidateInfo): boolean => c.hasRiskFields === true);
    let broadcastHint: 'native' | 'broadcast' | '' = '';
    let fallbackRiskScore: number = -1;
    let fallbackRiskSource: string = '';

    for (let i: number = 0; i < candidates.length; i++) {
      const c: LexiGeoCandidateInfo = candidates[i];
      if (c.broadcastHint === 'broadcast' || c.broadcastHint === 'native') {
        broadcastHint = c.broadcastHint;
      }
      if (typeof c.riskScore === 'number' && c.riskScore >= 0 && c.riskScore <= 100) {
        const pickPreferred: boolean =
          fallbackRiskScore < 0 ||
          c.sourceName === 'IPPure' ||
          (fallbackRiskSource !== 'IPPure' && c.sourceName === 'proxycheck.io');
        if (pickPreferred) {
          fallbackRiskScore = Math.round(c.riskScore);
          fallbackRiskSource = c.sourceName;
        }
      }
      // Omit stripped free-tier ipapi.is rows (no risk booleans) once real risk DBs are present.
      if (c.sourceName === 'ipapi.is' && c.hasRiskFields === false && hasOtherRiskRows) {
        continue;
      }
      matrix.push({
        id: `src_${i}_${c.sourceName}`,
        sourceName: c.sourceName,
        countryCode: c.countryCode,
        lineType: c.lineType,
        scoreText: c.scoreText.length > 0 ? c.scoreText : '—',
        proxy: c.proxy,
        vpn: c.vpn,
        tor: c.tor,
        server: c.server,
        abuser: c.abuser,
        bot: c.bot
      });
    }

    if ((!scam.found || scam.fraudScore < 0) && fallbackRiskScore >= 0) {
      report.fraudScore = fallbackRiskScore;
      report.fraudScoreSource = fallbackRiskSource;
      report.fraudRiskLevel = fallbackRiskScore < 20
        ? 'low'
        : (fallbackRiskScore < 60 ? 'medium' : (fallbackRiskScore < 90 ? 'high' : 'very_high'));
    }

    if (rdapInfo.country.length === 2 || rdapInfo.netName.length > 0) {
      matrix.push({
        id: 'rdap_whois',
        sourceName: 'IANA RDAP',
        countryCode: rdapInfo.country,
        lineType: rdapInfo.netName,
        scoreText: 'WHOIS',
        proxy: 'na',
        vpn: 'na',
        tor: 'na',
        server: 'na',
        abuser: 'na',
        bot: 'na'
      });
    }
    report.sourceMatrix = matrix;

    let anyProxy: boolean = false;
    let anyVpn: boolean = false;
    let anyTor: boolean = false;
    let anyServer: boolean = false;
    let anyAbuser: boolean = false;
    let anyBot: boolean = false;
    let mobileHint: boolean = false;
    let explicitType: string = '';

    for (let i: number = 0; i < matrix.length; i++) {
      const row: LexiIpPuritySourceRecord = matrix[i];
      if (row.proxy === 'yes') { anyProxy = true; }
      if (row.vpn === 'yes') { anyVpn = true; }
      if (row.tor === 'yes') { anyTor = true; }
      if (row.server === 'yes') { anyServer = true; }
      if (row.abuser === 'yes') { anyAbuser = true; }
      if (row.bot === 'yes') { anyBot = true; }
      if (row.lineType === 'Mobile') { mobileHint = true; }
      if (explicitType.length === 0 &&
        (row.lineType === 'Residential' || row.lineType === 'DataCenter' ||
          row.lineType === 'Mobile' || row.lineType === 'Business')) {
        explicitType = row.lineType;
      }
    }

    report.factorProxy = anyProxy;
    report.factorVpn = anyVpn;
    report.factorTor = anyTor;
    report.factorServer = anyServer;
    report.factorAbuser = anyAbuser;
    report.factorBot = anyBot;

    const flags: LexiIpIntelFlags = {
      isHosting: anyServer,
      isDatacenter: anyServer,
      isMobile: mobileHint,
      isProxy: anyProxy || anyVpn,
      isTor: anyTor,
      isAbuser: anyAbuser,
      hasIntelFlags: matrix.length > 0
    };
    const classified: LexiIpClassification = CoreController.classifyOutboundIp(
      `${report.organization} ${report.isp}`,
      report.asn,
      flags
    );
    report.lineType = classified.ipType.length > 0 ? classified.ipType : (explicitType || report.lineType || 'Residential');
    if (report.lineType === 'DataCenter') {
      report.factorServer = true;
    }

    const nativeEval: LexiNativeStatusEval = IpPurityService.evaluateNativeStatus(
      report.countryCode,
      report.registeredCountryCode,
      geoCountries,
      broadcastHint
    );
    report.nativeKind = nativeEval.nativeKind;
    report.geoConsensusConsistent = nativeEval.geoConsensusConsistent;
    this.recomputeCompositePurity(report);
  }

  private recomputeCompositePurity(report: LexiIpPurityReport): void {
    let googleCaptcha: boolean = false;
    let redditBlocked: boolean = false;
    for (let i: number = 0; i < report.mediaUnlocks.length; i++) {
      const m: LexiIpMediaUnlockItem = report.mediaUnlocks[i];
      if (m.id === 'google_captcha' && m.detailCode === 'captcha') {
        googleCaptcha = true;
      }
      if (m.id === 'reddit' && m.status === 'blocked') {
        redditBlocked = true;
      }
    }
    const evaluated: LexiPurityScoreResult = IpPurityService.computePurityScore({
      fraudScore: report.fraudScore,
      lineType: report.lineType,
      nativeKind: report.nativeKind,
      factorProxy: report.factorProxy,
      factorVpn: report.factorVpn,
      factorTor: report.factorTor,
      factorServer: report.factorServer,
      factorAbuser: report.factorAbuser,
      factorBot: report.factorBot,
      dnsblListed: report.reputation.dnsblListed,
      googleCaptcha: googleCaptcha,
      redditBlocked: redditBlocked
    });
    report.purityScore = evaluated.score;
    report.purityGrade = evaluated.grade;
  }

  private async discoverPrimaryExitAsync(
    report: LexiIpPurityReport,
    proxyOpt: boolean | http.HttpProxy
  ): Promise<void> {
    const aborts: Array<() => void> = [];
    const ipApiTask: Promise<LexiIpExitEndpointSummary | null> = (async (): Promise<LexiIpExitEndpointSummary | null> => {
      const r: LexiHttpFetchReply = await this.httpFetch(
        'http://ip-api.com/json/?fields=status,country,countryCode,regionName,city,isp,org,as,query',
        proxyOpt,
        4200,
        5800,
        { 'User-Agent': IpPurityService.CURL_UA },
        http.AddressFamily.ONLY_V4,
        false,
        aborts
      );
      if (!r.ok) { return null; }
      try {
        const d: Record<string, Object> = JSON.parse(r.body) as Record<string, Object>;
        const ip: string = String(d['query'] ?? '');
        if (d['status'] !== 'success' || !IpPurityService.isValidIpv4(ip)) { return null; }
        const asRaw: string = String(d['as'] ?? '');
        const sp: number = asRaw.indexOf(' ');
        const asn: string = asRaw.startsWith('AS') ? (sp > 0 ? asRaw.substring(0, sp) : asRaw) : '';
        return {
          available: true,
          ip: ip,
          countryCode: String(d['countryCode'] ?? '').toUpperCase(),
          countryName: String(d['country'] ?? ''),
          regionText: [String(d['regionName'] ?? ''), String(d['city'] ?? '')]
            .filter((s: string): boolean => s.length > 0).join(' · '),
          asn: asn,
          isp: String(d['isp'] ?? d['org'] ?? ''),
          sourceName: 'ip-api'
        };
      } catch (_e) {
        return null;
      }
    })();

    const cfTask: Promise<LexiIpExitEndpointSummary | null> = (async (): Promise<LexiIpExitEndpointSummary | null> => {
      const r: LexiHttpFetchReply = await this.httpFetch(
        'https://1.0.0.1/cdn-cgi/trace',
        proxyOpt,
        4200,
        5800,
        { 'User-Agent': IpPurityService.CURL_UA },
        http.AddressFamily.ONLY_V4,
        false,
        aborts
      );
      if (!r.ok) { return null; }
      const kv: Record<string, string> = IpPurityService.parseCloudflareTrace(r.body);
      const ip: string = kv['ip'] ?? '';
      if (!IpPurityService.isValidIpv4(ip)) { return null; }
      return {
        available: true,
        ip: ip,
        countryCode: (kv['loc'] ?? '').toUpperCase(),
        countryName: '',
        regionText: kv['colo'] ? `CF-${kv['colo']}` : '',
        asn: '',
        isp: '',
        sourceName: 'Cloudflare'
      };
    })();

    const ipSbTask: Promise<LexiIpExitEndpointSummary | null> = (async (): Promise<LexiIpExitEndpointSummary | null> => {
      const r: LexiHttpFetchReply = await this.httpFetch(
        'https://api.ip.sb/geoip',
        proxyOpt,
        4500,
        6200,
        { 'User-Agent': IpPurityService.BROWSER_UA, 'Accept': 'application/json' },
        http.AddressFamily.ONLY_V4,
        false,
        aborts
      );
      if (!r.ok) { return null; }
      try {
        const d: Record<string, Object> = JSON.parse(r.body) as Record<string, Object>;
        const ip: string = String(d['ip'] ?? '');
        if (!IpPurityService.isValidIpv4(ip)) { return null; }
        const asnNum: number = Number(d['asn'] ?? 0);
        return {
          available: true,
          ip: ip,
          countryCode: String(d['country_code'] ?? '').toUpperCase(),
          countryName: String(d['country'] ?? ''),
          regionText: String(d['city'] ?? d['region'] ?? ''),
          asn: asnNum > 0 ? `AS${asnNum}` : '',
          isp: String(d['isp'] ?? d['organization'] ?? ''),
          sourceName: 'IP.SB'
        };
      } catch (_e) {
        return null;
      }
    })();

    const ipWhoTask: Promise<LexiIpExitEndpointSummary | null> = (async (): Promise<LexiIpExitEndpointSummary | null> => {
      const r: LexiHttpFetchReply = await this.httpFetch(
        'https://ipwho.is/',
        proxyOpt,
        4800,
        6500,
        { 'User-Agent': IpPurityService.CURL_UA },
        http.AddressFamily.ONLY_V4,
        false,
        aborts
      );
      if (!r.ok) { return null; }
      try {
        const d: Record<string, Object> = JSON.parse(r.body) as Record<string, Object>;
        const ip: string = String(d['ip'] ?? '');
        if (d['success'] === false || !IpPurityService.isValidIpv4(ip)) { return null; }
        const conn: Record<string, Object> = (d['connection'] as Record<string, Object>) ?? {};
        const asnNum: number = Number(conn['asn'] ?? 0);
        return {
          available: true,
          ip: ip,
          countryCode: String(d['country_code'] ?? '').toUpperCase(),
          countryName: String(d['country'] ?? ''),
          regionText: String(d['city'] ?? d['region'] ?? ''),
          asn: asnNum > 0 ? `AS${asnNum}` : '',
          isp: String(conn['isp'] ?? conn['org'] ?? ''),
          sourceName: 'ipwho.is'
        };
      } catch (_e) {
        return null;
      }
    })();

    const winner: LexiIpExitEndpointSummary | null = await this.raceFirstValid<LexiIpExitEndpointSummary>([
      ipApiTask,
      cfTask,
      ipSbTask,
      ipWhoTask
    ], aborts);
    if (winner !== null) {
      report.globalIpv4Exit = winner;
    }
  }

  private async discoverIpv6ExitAsync(
    report: LexiIpPurityReport,
    proxyOpt: boolean | http.HttpProxy,
    seq: number
  ): Promise<void> {
    const aborts: Array<() => void> = [];
    const cf6Task: Promise<LexiIpExitEndpointSummary | null> = (async (): Promise<LexiIpExitEndpointSummary | null> => {
      const r: LexiHttpFetchReply = await this.httpFetch(
        'https://[2606:4700:4700::1111]/cdn-cgi/trace',
        proxyOpt,
        2400,
        3200,
        { 'User-Agent': IpPurityService.CURL_UA },
        http.AddressFamily.ONLY_V6,
        false,
        aborts
      );
      if (!r.ok) { return null; }
      const kv: Record<string, string> = IpPurityService.parseCloudflareTrace(r.body);
      const ip6: string = kv['ip'] ?? '';
      if (!IpPurityService.isValidIpv6(ip6)) { return null; }
      return {
        available: true,
        ip: ip6,
        countryCode: (kv['loc'] ?? '').toUpperCase(),
        countryName: '',
        regionText: kv['colo'] ? `CF-${kv['colo']}` : 'IPv6',
        asn: '',
        isp: '',
        sourceName: 'Cloudflare IPv6'
      };
    })();

    const ipw6Task: Promise<LexiIpExitEndpointSummary | null> = (async (): Promise<LexiIpExitEndpointSummary | null> => {
      const r: LexiHttpFetchReply = await this.httpFetch(
        'https://6.ipw.cn',
        proxyOpt,
        2400,
        3200,
        { 'User-Agent': IpPurityService.CURL_UA },
        http.AddressFamily.ONLY_V6,
        false,
        aborts
      );
      const trimmed6: string = r.body.trim();
      if (!r.ok || !IpPurityService.isValidIpv6(trimmed6)) { return null; }
      return {
        available: true,
        ip: trimmed6,
        countryCode: '',
        countryName: '',
        regionText: 'IPv6',
        asn: '',
        isp: '',
        sourceName: 'ipw.cn IPv6'
      };
    })();

    const winner: LexiIpExitEndpointSummary | null = await this.raceFirstValid<LexiIpExitEndpointSummary>([
      cf6Task,
      ipw6Task
    ], aborts);
    if (winner !== null && seq === this.activeRunSeq) {
      report.globalIpv6Exit = winner;
      this.emit();
    }
  }

  private async discoverDomesticDirectExitAsync(report: LexiIpPurityReport, seq: number): Promise<void> {
    const aborts: Array<() => void> = [];
    const ipipTask: Promise<LexiIpExitEndpointSummary | null> = (async (): Promise<LexiIpExitEndpointSummary | null> => {
      const ipipResp: LexiHttpFetchReply = await this.httpFetch(
        'https://myip.ipip.net/json',
        false,
        3200,
        4500,
        { 'User-Agent': IpPurityService.BROWSER_UA },
        http.AddressFamily.ONLY_V4,
        false,
        aborts
      );
      if (!ipipResp.ok) { return null; }
      try {
        const parsed: Record<string, Object> = JSON.parse(ipipResp.body) as Record<string, Object>;
        const dataObj: Record<string, Object> = (parsed['data'] as Record<string, Object>) ?? {};
        const ip: string = String(dataObj['ip'] ?? '').trim();
        const locArr: string[] = Array.isArray(dataObj['location']) ? (dataObj['location'] as string[]) : [];
        if (!IpPurityService.isValidIpv4(ip)) { return null; }
        const countryStr: string = String(locArr[0] ?? '');
        const provStr: string = String(locArr[1] ?? '');
        const cityStr: string = String(locArr[2] ?? '');
        const ispStr: string = String(locArr[4] ?? locArr[3] ?? '');
        const zhCountryCode: string = countryStr.includes('中国')
          ? (countryStr.includes('香港') ? 'HK' : (countryStr.includes('台湾') ? 'TW' : (countryStr.includes('澳门') ? 'MO' : 'CN')))
          : (countryStr.includes('美国') ? 'US'
            : (countryStr.includes('日本') ? 'JP'
              : (countryStr.includes('新加坡') ? 'SG'
                : (countryStr.includes('韩国') ? 'KR'
                  : (countryStr.includes('英国') ? 'GB'
                    : (countryStr.includes('德国') ? 'DE' : IpPurityService.countryNameToIso(countryStr)))))));
        return {
          available: true,
          ip: ip,
          countryCode: zhCountryCode,
          countryName: countryStr,
          regionText: [provStr, cityStr].filter((s: string): boolean => s.length > 0).join(' '),
          asn: '',
          isp: ispStr,
          sourceName: 'IPIP.net'
        };
      } catch (_e) {
        return null;
      }
    })();

    const ipw4Task: Promise<LexiIpExitEndpointSummary | null> = (async (): Promise<LexiIpExitEndpointSummary | null> => {
      const ipw4: LexiHttpFetchReply = await this.httpFetch(
        'https://4.ipw.cn',
        false,
        3200,
        4500,
        { 'User-Agent': IpPurityService.CURL_UA },
        http.AddressFamily.ONLY_V4,
        false,
        aborts
      );
      const directIp: string = ipw4.body.trim();
      if (!ipw4.ok || !IpPurityService.isValidIpv4(directIp)) { return null; }
      return {
        available: true,
        ip: directIp,
        countryCode: 'CN',
        countryName: '',
        regionText: '',
        asn: '',
        isp: '',
        sourceName: 'ipw.cn'
      };
    })();

    const winner: LexiIpExitEndpointSummary | null = await this.raceFirstValid<LexiIpExitEndpointSummary>([
      ipipTask,
      ipw4Task
    ], aborts);
    if (winner !== null && seq === this.activeRunSeq) {
      report.domesticDirectExit = winner;
      this.emit();
    }
  }

  private async fetchIpApiComDetailAsync(
    ip: string,
    proxyOpt: boolean | http.HttpProxy,
    allowTunFallback: boolean = false
  ): Promise<LexiGeoCandidateInfo | null> {
    const r: LexiHttpFetchReply = await this.httpFetchResilient(
      `http://ip-api.com/json/${encodeURIComponent(ip)}?fields=status,country,countryCode,regionName,city,lat,lon,timezone,isp,org,as,reverse,mobile,proxy,hosting,query`,
      proxyOpt,
      4800,
      7000,
      { 'User-Agent': IpPurityService.CURL_UA },
      http.AddressFamily.DEFAULT,
      allowTunFallback
    );
    if (!r.ok) { return null; }
    try {
      const d: Record<string, Object> = JSON.parse(r.body) as Record<string, Object>;
      if (d['status'] !== 'success') { return null; }
      const isHosting: boolean = d['hosting'] === true;
      const isMobile: boolean = d['mobile'] === true;
      const isProxy: boolean = d['proxy'] === true;
      const asText: string = String(d['as'] ?? '');
      const sp: number = asText.indexOf(' ');
      const asn: string = asText.startsWith('AS') ? (sp > 0 ? asText.substring(0, sp) : asText) : '';
      let lineType: string = '';
      if (isHosting) { lineType = 'DataCenter'; }
      else if (isMobile) { lineType = 'Mobile'; }
      else { lineType = 'Residential'; }

      return {
        sourceName: 'ip-api',
        ip: String(d['query'] ?? ip),
        countryCode: String(d['countryCode'] ?? '').toUpperCase(),
        countryName: String(d['country'] ?? ''),
        region: String(d['regionName'] ?? ''),
        city: String(d['city'] ?? ''),
        timezone: String(d['timezone'] ?? ''),
        lat: d['lat'] !== undefined ? String(d['lat']) : '',
        lon: d['lon'] !== undefined ? String(d['lon']) : '',
        reverseDns: String(d['reverse'] ?? ''),
        asn: asn,
        org: String(d['org'] ?? d['isp'] ?? ''),
        isp: String(d['isp'] ?? ''),
        lineType: lineType,
        registeredCountry: '',
        scoreText: isHosting ? 'IDC' : (isMobile ? 'Mobile' : 'ISP'),
        proxy: isProxy ? 'yes' : 'no',
        vpn: 'na',
        tor: 'na',
        server: isHosting ? 'yes' : 'no',
        abuser: 'na',
        bot: 'na',
        hasRiskFields: true
      };
    } catch (_e) {
      return null;
    }
  }

  private async fetchIpQueryDetailAsync(
    ip: string,
    proxyOpt: boolean | http.HttpProxy,
    allowTunFallback: boolean = false
  ): Promise<LexiGeoCandidateInfo | null> {
    const r: LexiHttpFetchReply = await this.httpFetchResilient(
      `https://api.ipquery.io/${encodeURIComponent(ip)}`,
      proxyOpt,
      5000,
      7500,
      { 'User-Agent': IpPurityService.BROWSER_UA, 'Accept': 'application/json' },
      http.AddressFamily.DEFAULT,
      allowTunFallback
    );
    if (!r.ok) { return null; }
    try {
      const d: Record<string, Object> = JSON.parse(r.body) as Record<string, Object>;
      const ispObj: Record<string, Object> =
        (typeof d['isp'] === 'object' && d['isp'] !== null) ? (d['isp'] as Record<string, Object>) : {};
      const locObj: Record<string, Object> =
        (typeof d['location'] === 'object' && d['location'] !== null) ? (d['location'] as Record<string, Object>) : {};
      const riskObj: Record<string, Object> | undefined =
        (typeof d['risk'] === 'object' && d['risk'] !== null) ? (d['risk'] as Record<string, Object>) : undefined;
      const tri = (val: Object | undefined): LexiIpFactorTriState => {
        if (typeof val === 'boolean') {
          return val ? 'yes' : 'no';
        }
        return 'na';
      };
      const riskScoreNum: number = riskObj && typeof riskObj['risk_score'] === 'number'
        ? Number(riskObj['risk_score'])
        : -1;
      const isDc: boolean = riskObj?.['is_datacenter'] === true;
      const isMobile: boolean = riskObj?.['is_mobile'] === true;
      const asnStr: string = String(ispObj['asn'] ?? '');
      const orgStr: string = String(ispObj['org'] ?? ispObj['isp'] ?? '');
      const ispStr: string = String(ispObj['isp'] ?? orgStr);
      const lineType: string = isDc
        ? 'DataCenter'
        : (isMobile ? 'Mobile' : (riskObj !== undefined ? 'Residential' : CoreController.classifyOutboundIp(`${orgStr} ${ispStr}`, asnStr).ipType));
      const ccRaw: string = String(locObj['country_code'] ?? '');
      const cc: string = ccRaw.length === 2 ? ccRaw.toUpperCase() : IpPurityService.countryNameToIso(String(locObj['country'] ?? ''));
      const hasRisk: boolean = riskObj !== undefined;
      return {
        sourceName: 'ipquery.io',
        ip: String(d['ip'] ?? ip),
        countryCode: cc,
        countryName: String(locObj['country'] ?? ''),
        region: String(locObj['state'] ?? ''),
        city: String(locObj['city'] ?? ''),
        timezone: String(locObj['timezone'] ?? ''),
        lat: locObj['latitude'] !== undefined ? String(locObj['latitude']) : '',
        lon: locObj['longitude'] !== undefined ? String(locObj['longitude']) : '',
        reverseDns: '',
        asn: asnStr,
        org: orgStr,
        isp: ispStr,
        lineType: lineType,
        registeredCountry: '',
        scoreText: riskScoreNum >= 0 ? `${Math.round(riskScoreNum)} / 100` : '',
        proxy: tri(riskObj?.['is_proxy']),
        vpn: tri(riskObj?.['is_vpn']),
        tor: tri(riskObj?.['is_tor']),
        server: tri(riskObj?.['is_datacenter']),
        abuser: 'na',
        bot: 'na',
        riskScore: riskScoreNum,
        hasRiskFields: hasRisk
      };
    } catch (_e) {
      return null;
    }
  }

  private async fetchProxyCheckDetailAsync(
    ip: string,
    proxyOpt: boolean | http.HttpProxy,
    allowTunFallback: boolean = false
  ): Promise<LexiGeoCandidateInfo | null> {
    const r: LexiHttpFetchReply = await this.httpFetchResilient(
      `https://proxycheck.io/v2/${encodeURIComponent(ip)}?vpn=1&asn=1&risk=1`,
      proxyOpt,
      5000,
      8000,
      { 'User-Agent': IpPurityService.BROWSER_UA, 'Accept': 'application/json' },
      http.AddressFamily.DEFAULT,
      allowTunFallback
    );
    if (!r.ok) { return null; }
    try {
      const d: Record<string, Object> = JSON.parse(r.body) as Record<string, Object>;
      const statusStr: string = String(d['status'] ?? '').toLowerCase();
      if (statusStr !== 'ok' && statusStr !== 'warning') {
        return null;
      }
      const entryRaw: Object | undefined = d[ip];
      if (entryRaw === undefined || entryRaw === null || typeof entryRaw !== 'object' || Array.isArray(entryRaw)) {
        return null;
      }
      const e: Record<string, Object> = entryRaw as Record<string, Object>;
      const typeStr: string = String(e['type'] ?? '').toLowerCase();
      const proxyStr: string = String(e['proxy'] ?? '').toLowerCase();
      const riskNum: number = typeof e['risk'] === 'number' ? Number(e['risk']) : -1;
      const isVpn: boolean = typeStr === 'vpn';
      const isTor: boolean = typeStr === 'tor';
      const isHosting: boolean = typeStr === 'hosting' || typeStr === 'datacenter' || typeStr === 'dch' || typeStr === 'cloud' || typeStr === 'server';
      const isMobile: boolean = typeStr === 'wireless' || typeStr === 'mobile';
      const isBusiness: boolean = typeStr === 'business' || typeStr === 'education' || typeStr === 'government';
      const isRes: boolean = typeStr === 'residential' || typeStr === 'isp';
      const hasAttack: boolean = e['compromised'] === 'yes' || (Array.isArray(e['attack_history']) && (e['attack_history'] as Object[]).length > 0);
      const proxyState: LexiIpFactorTriState =
        (proxyStr === 'yes' || isVpn || isTor) ? 'yes'
          : (proxyStr === 'no' ? 'no' : 'na');
      const serverState: LexiIpFactorTriState =
        isHosting ? 'yes'
          : ((isRes || isMobile || isBusiness) ? 'no' : 'na');
      const lineType: string = isHosting
        ? 'DataCenter'
        : (isMobile ? 'Mobile' : (isBusiness ? 'Business' : (isRes ? 'Residential' : '')));
      const ccRaw: string = String(e['isocode'] ?? '');
      const cc: string = ccRaw.length === 2 ? ccRaw.toUpperCase() : IpPurityService.countryNameToIso(String(e['country'] ?? ''));
      return {
        sourceName: 'proxycheck.io',
        ip: ip,
        countryCode: cc,
        countryName: String(e['country'] ?? ''),
        region: String(e['region'] ?? ''),
        city: String(e['city'] ?? ''),
        timezone: String(e['timezone'] ?? ''),
        lat: e['latitude'] !== undefined ? String(e['latitude']) : '',
        lon: e['longitude'] !== undefined ? String(e['longitude']) : '',
        reverseDns: typeof e['hostname'] === 'string' ? String(e['hostname']) : '',
        asn: String(e['asn'] ?? ''),
        org: String(e['organisation'] ?? e['provider'] ?? ''),
        isp: String(e['provider'] ?? e['organisation'] ?? ''),
        lineType: lineType,
        registeredCountry: '',
        scoreText: riskNum >= 0 ? `${Math.round(riskNum)} / 100` : '',
        proxy: proxyState,
        vpn: isVpn ? 'yes' : (proxyStr === 'no' ? 'no' : 'na'),
        tor: isTor ? 'yes' : (proxyStr === 'no' ? 'no' : 'na'),
        server: serverState,
        abuser: hasAttack ? 'yes' : 'na',
        bot: 'na',
        riskScore: riskNum,
        hasRiskFields: proxyState !== 'na' || serverState !== 'na' || riskNum >= 0
      };
    } catch (_e) {
      return null;
    }
  }

  private async fetchIpPureDetailAsync(
    expectedIp: string,
    proxyOpt: boolean | http.HttpProxy,
    allowTunFallback: boolean = false
  ): Promise<LexiGeoCandidateInfo | null> {
    const r: LexiHttpFetchReply = await this.httpFetchResilient(
      'https://my.ippure.com/v1/info',
      proxyOpt,
      5000,
      7500,
      { 'User-Agent': IpPurityService.BROWSER_UA, 'Accept': 'application/json' },
      http.AddressFamily.DEFAULT,
      allowTunFallback
    );
    if (!r.ok) { return null; }
    try {
      const d: Record<string, Object> = JSON.parse(r.body) as Record<string, Object>;
      const returnedIp: string = String(d['ip'] ?? '').trim();
      // my.ippure.com/v1/info inspects the connecting exit IP only; never mix mismatched IPs.
      if (returnedIp.length === 0 || returnedIp !== expectedIp.trim()) {
        return null;
      }
      const asnNum: number = Number(d['asn'] ?? 0);
      const asnStr: string = asnNum > 0 ? `AS${asnNum}` : '';
      const orgStr: string = String(d['asOrganization'] ?? '');
      const fraudScoreNum: number = typeof d['fraudScore'] === 'number' ? Number(d['fraudScore']) : -1;
      const hasResFlag: boolean = typeof d['isResidential'] === 'boolean';
      const isRes: boolean = d['isResidential'] === true;
      const hasBcFlag: boolean = typeof d['isBroadcast'] === 'boolean';
      const bcHint: 'native' | 'broadcast' | '' = hasBcFlag ? (d['isBroadcast'] === true ? 'broadcast' : 'native') : '';
      const ccRaw: string = String(d['countryCode'] ?? '');
      const cc: string = ccRaw.length === 2 ? ccRaw.toUpperCase() : IpPurityService.countryNameToIso(String(d['country'] ?? ''));
      return {
        sourceName: 'IPPure',
        ip: returnedIp,
        countryCode: cc,
        countryName: String(d['country'] ?? ''),
        region: String(d['region'] ?? ''),
        city: String(d['city'] ?? ''),
        timezone: String(d['timezone'] ?? ''),
        lat: d['latitude'] !== undefined ? String(d['latitude']) : '',
        lon: d['longitude'] !== undefined ? String(d['longitude']) : '',
        reverseDns: '',
        asn: asnStr,
        org: orgStr,
        isp: orgStr,
        lineType: hasResFlag ? (isRes ? 'Residential' : 'DataCenter') : '',
        registeredCountry: '',
        scoreText: fraudScoreNum >= 0 ? `${Math.round(fraudScoreNum)} / 100` : (hasResFlag ? (isRes ? 'ISP' : 'IDC') : ''),
        proxy: 'na',
        vpn: 'na',
        tor: 'na',
        server: hasResFlag ? (isRes ? 'no' : 'yes') : 'na',
        abuser: 'na',
        bot: 'na',
        riskScore: fraudScoreNum,
        hasRiskFields: hasResFlag || fraudScoreNum >= 0,
        broadcastHint: bcHint
      };
    } catch (_e) {
      return null;
    }
  }

  private async fetchIpWhoIsDetailAsync(
    ip: string,
    proxyOpt: boolean | http.HttpProxy,
    allowTunFallback: boolean = false
  ): Promise<LexiGeoCandidateInfo | null> {
    const r: LexiHttpFetchReply = await this.httpFetchResilient(
      `https://ipwho.is/${encodeURIComponent(ip)}`,
      proxyOpt,
      4800,
      7000,
      { 'User-Agent': IpPurityService.CURL_UA },
      http.AddressFamily.DEFAULT,
      allowTunFallback
    );
    if (!r.ok) { return null; }
    try {
      const d: Record<string, Object> = JSON.parse(r.body) as Record<string, Object>;
      if (d['success'] === false) { return null; }
      const conn: Record<string, Object> = (d['connection'] as Record<string, Object>) ?? {};
      const tz: Record<string, Object> = (d['timezone'] as Record<string, Object>) ?? {};
      const sec: Record<string, Object> | undefined =
        (typeof d['security'] === 'object' && d['security'] !== null) ? (d['security'] as Record<string, Object>) : undefined;
      const asnNum: number = Number(conn['asn'] ?? 0);
      const connType: string = typeof conn['type'] === 'string' ? String(conn['type']).toLowerCase() : '';
      const orgStr: string = String(conn['org'] ?? conn['isp'] ?? '');
      const ispStr: string = String(conn['isp'] ?? '');
      const asnStr: string = asnNum > 0 ? `AS${asnNum}` : '';
      const cls: LexiIpClassification = CoreController.classifyOutboundIp(`${orgStr} ${ispStr}`, asnStr, {
        asnType: connType,
        companyType: connType
      });
      const serverFlag: LexiIpFactorTriState = sec && typeof sec['hosting'] === 'boolean'
        ? (sec['hosting'] === true ? 'yes' : 'no')
        : (cls.ipType === 'DataCenter' ? 'yes'
          : ((connType === 'isp' || connType === 'mobile' || connType === 'business') ? 'no' : 'na'));
      return {
        sourceName: 'IPWHOIS',
        ip: String(d['ip'] ?? ip),
        countryCode: String(d['country_code'] ?? '').toUpperCase(),
        countryName: String(d['country'] ?? ''),
        region: String(d['region'] ?? ''),
        city: String(d['city'] ?? ''),
        timezone: String(tz['id'] ?? ''),
        lat: d['latitude'] !== undefined ? String(d['latitude']) : '',
        lon: d['longitude'] !== undefined ? String(d['longitude']) : '',
        reverseDns: '',
        asn: asnStr,
        org: orgStr,
        isp: ispStr,
        lineType: cls.ipType,
        registeredCountry: '',
        scoreText: connType.length > 0 ? connType.toUpperCase() : '',
        proxy: sec && typeof sec['proxy'] === 'boolean' ? (sec['proxy'] === true ? 'yes' : 'no') : 'na',
        vpn: sec && typeof sec['vpn'] === 'boolean' ? (sec['vpn'] === true ? 'yes' : 'no') : 'na',
        tor: sec && typeof sec['tor'] === 'boolean' ? (sec['tor'] === true ? 'yes' : 'no') : 'na',
        server: serverFlag,
        abuser: 'na',
        bot: 'na',
        hasRiskFields: sec !== undefined || serverFlag !== 'na'
      };
    } catch (_e) {
      return null;
    }
  }

  private async fetchIpSbDetailAsync(
    ip: string,
    proxyOpt: boolean | http.HttpProxy,
    allowTunFallback: boolean = false
  ): Promise<LexiGeoCandidateInfo | null> {
    const r: LexiHttpFetchReply = await this.httpFetchResilient(
      `https://api.ip.sb/geoip/${encodeURIComponent(ip)}`,
      proxyOpt,
      4800,
      7000,
      { 'User-Agent': IpPurityService.BROWSER_UA, 'Accept': 'application/json' },
      http.AddressFamily.DEFAULT,
      allowTunFallback
    );
    if (!r.ok) { return null; }
    try {
      const d: Record<string, Object> = JSON.parse(r.body) as Record<string, Object>;
      const asnNum: number = Number(d['asn'] ?? 0);
      const asnStr: string = asnNum > 0 ? `AS${asnNum}` : '';
      const orgStr: string = String(d['asn_organization'] ?? d['organization'] ?? '');
      const ispStr: string = String(d['isp'] ?? '');
      const cls: LexiIpClassification = CoreController.classifyOutboundIp(`${orgStr} ${ispStr}`, asnStr);
      return {
        sourceName: 'MaxMind (IP.SB)',
        ip: String(d['ip'] ?? ip),
        countryCode: String(d['country_code'] ?? '').toUpperCase(),
        countryName: String(d['country'] ?? ''),
        region: String(d['region'] ?? ''),
        city: String(d['city'] ?? ''),
        timezone: String(d['timezone'] ?? ''),
        lat: d['latitude'] !== undefined ? String(d['latitude']) : '',
        lon: d['longitude'] !== undefined ? String(d['longitude']) : '',
        reverseDns: '',
        asn: asnStr,
        org: orgStr,
        isp: ispStr,
        lineType: cls.ipType,
        registeredCountry: '',
        scoreText: '',
        proxy: 'na',
        vpn: 'na',
        tor: 'na',
        server: cls.ipType === 'DataCenter' ? 'yes' : 'no',
        abuser: 'na',
        bot: 'na',
        hasRiskFields: cls.ipType === 'DataCenter'
      };
    } catch (_e) {
      return null;
    }
  }

  private async fetchIpapiIsDetailAsync(
    ip: string,
    proxyOpt: boolean | http.HttpProxy,
    allowTunFallback: boolean = false
  ): Promise<LexiGeoCandidateInfo | null> {
    const r: LexiHttpFetchReply = await this.httpFetchResilient(
      `https://api.ipapi.is/?q=${encodeURIComponent(ip)}`,
      proxyOpt,
      4800,
      7000,
      { 'User-Agent': IpPurityService.BROWSER_UA, 'Accept': 'application/json' },
      http.AddressFamily.DEFAULT,
      allowTunFallback
    );
    if (!r.ok) { return null; }
    try {
      const d: Record<string, Object> = JSON.parse(r.body) as Record<string, Object>;
      const locObj: Record<string, Object> | undefined =
        (typeof d['location'] === 'object' && d['location'] !== null) ? (d['location'] as Record<string, Object>) : undefined;
      const asnObj: Record<string, Object> | undefined =
        (typeof d['asn'] === 'object' && d['asn'] !== null) ? (d['asn'] as Record<string, Object>) : undefined;
      const compObj: Record<string, Object> | undefined =
        (typeof d['company'] === 'object' && d['company'] !== null) ? (d['company'] as Record<string, Object>) : undefined;

      let asnStr: string = '';
      let orgStr: string = '';
      if (asnObj !== undefined) {
        const num: number = Number(asnObj['asn'] ?? 0);
        asnStr = num > 0 ? `AS${num}` : '';
        orgStr = String(asnObj['org'] ?? '');
      } else if (typeof d['asn'] === 'string') {
        const rawAsn: string = String(d['asn']);
        const sp: number = rawAsn.indexOf(' ');
        asnStr = sp > 0 ? rawAsn.substring(0, sp) : rawAsn;
        orgStr = sp > 0 ? rawAsn.substring(sp + 1).trim() : '';
      }
      const companyStr: string = compObj !== undefined
        ? String(compObj['name'] ?? '')
        : (typeof d['company'] === 'string' ? String(d['company']) : '');
      const abuserScore: string = compObj && typeof compObj['abuser_score'] === 'string'
        ? String(compObj['abuser_score']) : '';
      const compType: string = compObj && typeof compObj['type'] === 'string'
        ? String(compObj['type']).toLowerCase() : '';
      const asnType: string = asnObj && typeof asnObj['type'] === 'string'
        ? String(asnObj['type']).toLowerCase() : '';
      const regCountry: string = asnObj && typeof asnObj['country'] === 'string'
        ? String(asnObj['country']).toUpperCase() : '';

      let lineType: string = '';
      if (d['is_datacenter'] === true || compType === 'hosting' || asnType === 'hosting') {
        lineType = 'DataCenter';
      } else if (d['is_mobile'] === true) {
        lineType = 'Mobile';
      } else if (compType === 'isp' || asnType === 'isp') {
        lineType = 'Residential';
      } else if (compType === 'business' || compType === 'education' || compType === 'government') {
        lineType = 'Business';
      } else {
        lineType = CoreController.classifyOutboundIp(`${companyStr} ${orgStr}`, asnStr).ipType;
      }

      const countryCode: string = locObj && typeof locObj['country_code'] === 'string'
        ? String(locObj['country_code']).toUpperCase()
        : IpPurityService.countryNameToIso(String(d['country'] ?? ''));
      const countryName: string = locObj && typeof locObj['country'] === 'string'
        ? String(locObj['country'])
        : String(d['country'] ?? '');

      const tri = (val: Object | undefined): LexiIpFactorTriState => {
        if (typeof val === 'boolean') {
          return val ? 'yes' : 'no';
        }
        return 'na';
      };

      const hasRisk: boolean =
        typeof d['is_proxy'] === 'boolean' ||
        typeof d['is_vpn'] === 'boolean' ||
        typeof d['is_tor'] === 'boolean' ||
        typeof d['is_datacenter'] === 'boolean' ||
        typeof d['is_abuser'] === 'boolean' ||
        typeof d['is_crawler'] === 'boolean';

      return {
        sourceName: 'ipapi.is',
        ip: String(d['ip'] ?? ip),
        countryCode: countryCode,
        countryName: countryName,
        region: String(locObj?.['state'] ?? d['region'] ?? ''),
        city: String(locObj?.['city'] ?? d['city'] ?? ''),
        timezone: String(locObj?.['timezone'] ?? d['timezone'] ?? ''),
        lat: String(locObj?.['latitude'] ?? d['lat'] ?? ''),
        lon: String(locObj?.['longitude'] ?? d['lon'] ?? ''),
        reverseDns: typeof d['hostname'] === 'string' ? String(d['hostname']) : '',
        asn: asnStr,
        org: companyStr || orgStr,
        isp: orgStr || companyStr,
        lineType: lineType,
        registeredCountry: regCountry,
        scoreText: abuserScore,
        proxy: tri(d['is_proxy']),
        vpn: tri(d['is_vpn']),
        tor: tri(d['is_tor']),
        server: typeof d['is_datacenter'] === 'boolean'
          ? (d['is_datacenter'] === true ? 'yes' : 'no')
          : (lineType === 'DataCenter' ? 'yes' : 'na'),
        abuser: tri(d['is_abuser']),
        bot: tri(d['is_crawler']),
        hasRiskFields: hasRisk
      };
    } catch (_e) {
      return null;
    }
  }

  private async fetchRdapRegistrationAsync(
    ip: string,
    proxyOpt: boolean | http.HttpProxy,
    allowTunFallback: boolean = false
  ): Promise<LexiRdapRegistrationInfo> {
    const aborts: Array<() => void> = [];
    let fallbackNetName: string = '';
    const encodedIp: string = encodeURIComponent(ip);
    const parseRdap = (url: string): Promise<LexiRdapRegistrationInfo | null> => (async (): Promise<LexiRdapRegistrationInfo | null> => {
      const r: LexiHttpFetchReply = await this.httpFetch(
        url,
        proxyOpt,
        5500,
        8500,
        { 'User-Agent': IpPurityService.BROWSER_UA, 'Accept': 'application/rdap+json, application/json' },
        http.AddressFamily.DEFAULT,
        false,
        aborts
      );
      if (!r.ok) { return null; }
      try {
        const d: Record<string, Object> = JSON.parse(r.body) as Record<string, Object>;
        const country: string = IpPurityService.parseRdapCountry(d);
        const netName: string = typeof d['name'] === 'string' ? String(d['name']).trim() : '';
        if (netName.length > 0 && fallbackNetName.length === 0) {
          fallbackNetName = netName;
        }
        // Keep racing until we obtain an authoritative 2-letter registered country code.
        if (country.length === 2) {
          return { country: country, netName: netName };
        }
        return null;
      } catch (_e) {
        return null;
      }
    })();

    // Race ARIN, APNIC, and RIPE directly to avoid slow cross-RIR 302 redirects.
    const winner: LexiRdapRegistrationInfo | null = await this.raceFirstValid<LexiRdapRegistrationInfo>([
      parseRdap(`https://rdap.arin.net/registry/ip/${encodedIp}`),
      parseRdap(`https://rdap.apnic.net/ip/${encodedIp}`),
      parseRdap(`https://rdap.db.ripe.net/ip/${encodedIp}`)
    ], aborts);
    if (winner !== null) {
      return winner;
    }

    // Fallback to ip.guide (keyless BGP/AS registration metadata) if RDAP endpoints failed or omitted country.
    const guideReply: LexiHttpFetchReply = await this.httpFetchResilient(
      `https://ip.guide/${encodedIp}`,
      proxyOpt,
      4800,
      7000,
      { 'User-Agent': IpPurityService.BROWSER_UA, 'Accept': 'application/json' },
      http.AddressFamily.DEFAULT,
      allowTunFallback
    );
    if (guideReply.ok) {
      try {
        const gd: Record<string, Object> = JSON.parse(guideReply.body) as Record<string, Object>;
        const netObj: Record<string, Object> | undefined =
          (typeof gd['network'] === 'object' && gd['network'] !== null) ? (gd['network'] as Record<string, Object>) : undefined;
        const asObj: Record<string, Object> | undefined =
          (netObj && typeof netObj['autonomous_system'] === 'object' && netObj['autonomous_system'] !== null)
            ? (netObj['autonomous_system'] as Record<string, Object>)
            : undefined;
        const asCountry: string = asObj && typeof asObj['country'] === 'string'
          ? IpPurityService.countryNameToIso(String(asObj['country']))
          : '';
        const rirName: string = asObj && typeof asObj['rir'] === 'string' ? String(asObj['rir']).trim() : '';
        if (asCountry.length === 2 || fallbackNetName.length > 0 || rirName.length > 0) {
          return { country: asCountry, netName: fallbackNetName || rirName };
        }
      } catch (_e) {}
    }

    return { country: '', netName: fallbackNetName };
  }

  // =========================================================================
  // Module 2: Streaming & AI Deep Unlock Probes (Fast Parallel Per-Service Jobs)
  // =========================================================================

  private buildMediaUnlockJobs(
    report: LexiIpPurityReport,
    proxyOpt: boolean | http.HttpProxy,
    probeFamily: http.AddressFamily,
    allowTunFallback: boolean,
    seq: number,
    onDone: (serviceName: string) => void
  ): Array<() => Promise<void>> {
    const resolveMode = (region: string): 'native' | 'dns' | '' => {
      const exitCountry: string = report.countryCode;
      if (region.length === 2 && exitCountry.length === 2) {
        return region.toUpperCase() === exitCountry.toUpperCase() ? 'native' : 'dns';
      }
      return '';
    };

    const setItem = (
      id: string,
      status: LexiIpUnlockStatus,
      detailCode: string,
      regionCode: string,
      unlockMode: 'native' | 'dns' | '',
      delayMs: number
    ): void => {
      if (seq !== this.activeRunSeq) { return; }
      for (let i: number = 0; i < report.mediaUnlocks.length; i++) {
        if (report.mediaUnlocks[i].id === id) {
          const srvLabel: string = report.mediaUnlocks[i].name;
          report.mediaUnlocks[i] = {
            id: report.mediaUnlocks[i].id,
            name: srvLabel,
            category: report.mediaUnlocks[i].category,
            iconName: report.mediaUnlocks[i].iconName,
            status: status,
            detailCode: detailCode,
            regionCode: regionCode,
            unlockMode: unlockMode,
            delayMs: delayMs
          };
          onDone(srvLabel);
          return;
        }
      }
    };

    // Limit concurrent multi-MB SSR HTML downloads to 2 at a time so proxy tunnel bandwidth
    // is never saturated by 6 simultaneous heavy streams (avoiding TCP bufferbloat inflation).
    let activeHeavyHtml: number = 0;
    const heavyWaiters: Array<() => void> = [];
    const runHeavyHtmlFetch = async (
      url: string,
      connectTimeout: number,
      readTimeout: number,
      headers?: Record<string, string>
    ): Promise<LexiHttpFetchReply> => {
      if (activeHeavyHtml >= 2) {
        await new Promise<void>((resolve: () => void): void => {
          heavyWaiters.push(resolve);
        });
      }
      activeHeavyHtml += 1;
      try {
        return await this.httpFetchResilient(
          url,
          proxyOpt,
          connectTimeout,
          readTimeout,
          headers,
          probeFamily,
          allowTunFallback
        );
      } finally {
        activeHeavyHtml -= 1;
        if (heavyWaiters.length > 0) {
          const next: (() => void) | undefined = heavyWaiters.shift();
          if (next !== undefined) {
            next();
          }
        }
      }
    };

    const runLightUnlockFetch = (
      url: string,
      connectTimeout: number,
      readTimeout: number,
      headers?: Record<string, string>
    ): Promise<LexiHttpFetchReply> => {
      return this.httpFetchResilient(
        url,
        proxyOpt,
        connectTimeout,
        readTimeout,
        headers,
        probeFamily,
        allowTunFallback
      );
    };

    return [
      // 1. ChatGPT
      async (): Promise<void> => {
        const pair: LexiHttpFetchReply[] = await Promise.all<LexiHttpFetchReply>([
          runLightUnlockFetch('https://chatgpt.com/cdn-cgi/trace', 5000, 7500),
          runLightUnlockFetch('https://api.openai.com/compliance/cookie_requirements', 5000, 7500, {
            'User-Agent': IpPurityService.BROWSER_UA,
            'Accept': 'application/json, text/plain, */*',
            'Origin': 'https://platform.openai.com',
            'Referer': 'https://platform.openai.com/'
          }),
          runLightUnlockFetch('https://ios.chat.openai.com/public-api/mobile/server_status/v1', 5000, 7500)
        ]);
        const parsed: LexiParsedMediaUnlock = IpPurityService.parseOpenAiUnlock(
          pair[0].body, pair[1].status, pair[1].body, pair[2].status, pair[2].body, report.countryCode
        );
        const bestDelay: number = pair[0].delayMs > 0
          ? pair[0].delayMs
          : IpPurityService.pickBestPositiveDelay([pair[1].delayMs, pair[2].delayMs]);
        setItem('chatgpt', parsed.status, parsed.detailCode, parsed.regionCode, parsed.unlockMode,
          parsed.status === 'unreachable' ? -1 : bestDelay);
      },
      // 2. Claude (trace edge check + landing check)
      async (): Promise<void> => {
        const traceR: LexiHttpFetchReply = await runLightUnlockFetch('https://claude.ai/cdn-cgi/trace', 5000, 7500);
        const mainR: LexiHttpFetchReply = await runHeavyHtmlFetch('https://claude.ai/', 5500, 9000);
        if (traceR.status <= 0 && mainR.status <= 0) {
          setItem('claude', 'unreachable', 'timeout', '', '', -1);
          return;
        }
        const kv: Record<string, string> = IpPurityService.parseCloudflareTrace(traceR.body);
        const loc: string = (kv['loc'] ?? '').toUpperCase();
        const blockedLocs: string[] = ['CN', 'HK', 'MO', 'RU', 'BY', 'IR', 'KP', 'SY', 'CU'];
        const unavailable: boolean = mainR.body.includes('app-unavailable-in-region') ||
          blockedLocs.includes(loc);
        const dMs: number = traceR.delayMs > 0
          ? traceR.delayMs
          : IpPurityService.pickBestPositiveDelay([mainR.delayMs]);
        if (unavailable) {
          setItem('claude', 'blocked', 'region_blocked', loc, '', dMs);
        } else if (loc.length === 2 || (mainR.status >= 200 && mainR.status < 400)) {
          // Note: Cloudflare's non-browser TLS JA3 challenge on claude.ai/ returns 403 without
          // app-unavailable-in-region even when real browsers on the same IP load Claude normally.
          setItem('claude', 'unlocked', 'full', loc, resolveMode(loc), dMs);
        } else if (mainR.status === 403 && mainR.body.includes('Just a moment')) {
          setItem('claude', 'partial', 'cf_challenge', loc, resolveMode(loc), dMs);
        } else {
          setItem('claude', 'unlocked', 'full', loc, resolveMode(loc), dMs);
        }
      },
      // 3. Gemini
      async (): Promise<void> => {
        const r: LexiHttpFetchReply = await runHeavyHtmlFetch('https://gemini.google.com/?hl=en', 6000, 10500);
        if (r.status <= 0) {
          setItem('gemini', 'unreachable', 'timeout', '', '', -1);
          return;
        }
        const blocked: boolean = r.status === 451 || r.status === 403 ||
          r.body.includes('isn\'t currently supported') || r.body.includes('not available in your country');
        const regMatch: RegExpMatchArray | null = r.body.match(/"([A-Z]{2})"\s*,\s*"en"/);
        const reg: string = regMatch && regMatch[1] ? regMatch[1].toUpperCase() : '';
        if (blocked) {
          setItem('gemini', 'blocked', 'region_blocked', reg, '', r.delayMs);
        } else {
          setItem('gemini', 'unlocked', 'full', reg, resolveMode(reg), r.delayMs);
        }
      },
      // 4. Google Search CAPTCHA / Sorry risk
      async (): Promise<void> => {
        const r: LexiHttpFetchReply = await runHeavyHtmlFetch(
          'https://www.google.com/search?q=harmonyos&hl=en',
          5500,
          9500
        );
        if (r.status <= 0) {
          setItem('google_captcha', 'unreachable', 'timeout', '', '', -1);
          return;
        }
        const isCaptcha: boolean = r.status === 429 || r.body.includes('/sorry/') ||
          r.body.includes('g-recaptcha') || r.body.includes('unusual traffic');
        if (isCaptcha) {
          setItem('google_captcha', 'partial', 'captcha', '', '', r.delayMs);
        } else {
          setItem('google_captcha', 'unlocked', 'clean_search', '', '', r.delayMs);
        }
      },
      // 5. Netflix (fast-path non-original check avoids downloading a second 900KB SSR page when already unlocked)
      async (): Promise<void> => {
        const nonOrig: LexiHttpFetchReply = await runHeavyHtmlFetch('https://www.netflix.com/title/81280792', 6500, 11000);
        const quickEval: LexiParsedMediaUnlock = IpPurityService.parseNetflixUnlock(
          nonOrig.status, nonOrig.body, nonOrig.status, nonOrig.body, report.countryCode
        );
        if (quickEval.status === 'unlocked') {
          setItem('netflix', quickEval.status, quickEval.detailCode, quickEval.regionCode, quickEval.unlockMode, nonOrig.delayMs);
          return;
        }
        const orig: LexiHttpFetchReply = await runHeavyHtmlFetch('https://www.netflix.com/title/80018499', 6500, 11000);
        const parsed: LexiParsedMediaUnlock = IpPurityService.parseNetflixUnlock(
          nonOrig.status, nonOrig.body, orig.status, orig.body, report.countryCode
        );
        const bestDelay: number = IpPurityService.pickBestPositiveDelay([nonOrig.delayMs, orig.delayMs]);
        setItem('netflix', parsed.status, parsed.detailCode, parsed.regionCode, parsed.unlockMode,
          parsed.status === 'unreachable' ? -1 : bestDelay);
      },
      // 6. YouTube Premium
      async (): Promise<void> => {
        const r: LexiHttpFetchReply = await runHeavyHtmlFetch(
          'https://www.youtube.com/premium',
          6000,
          11000,
          {
            'User-Agent': IpPurityService.BROWSER_UA,
            'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
            'Accept-Language': 'en-US,en;q=0.9',
            'Cookie': 'CONSENT=YES+cb.20220301-11-p0.en+FX+700'
          }
        );
        const parsed: LexiParsedMediaUnlock = IpPurityService.parseYouTubePremiumUnlock(r.status, r.body, report.countryCode);
        setItem('youtube', parsed.status, parsed.detailCode, parsed.regionCode, parsed.unlockMode,
          parsed.status === 'unreachable' ? -1 : r.delayMs);
      },
      // 7. TikTok
      async (): Promise<void> => {
        const r: LexiHttpFetchReply = await runHeavyHtmlFetch('https://www.tiktok.com/explore', 6000, 10500);
        if (r.status <= 0) {
          setItem('tiktok', 'unreachable', 'timeout', '', '', -1);
          return;
        }
        const rm: RegExpMatchArray | null = r.body.match(/"region"\s*:\s*"([A-Z]{2})"/i);
        const reg: string = rm && rm[1] ? rm[1].toUpperCase() : '';
        if (reg === 'CN' || reg === 'HK' || r.status === 403) {
          setItem('tiktok', 'blocked', 'region_blocked', reg, '', r.delayMs);
        } else if (reg.length === 2) {
          setItem('tiktok', 'unlocked', 'full', reg, resolveMode(reg), r.delayMs);
        } else {
          setItem('tiktok', 'partial', 'idc_limited', '', '', r.delayMs);
        }
      },
      // 8. Disney+
      async (): Promise<void> => {
        const r: LexiHttpFetchReply = await runHeavyHtmlFetch('https://www.disneyplus.com/', 6500, 11000);
        if (r.status <= 0) {
          setItem('disney', 'unreachable', 'timeout', '', '', -1);
          return;
        }
        if (r.body.includes('disneyplus.com/unavailable') || r.body.includes('is not available in your region') || r.status === 403) {
          setItem('disney', 'blocked', 'region_blocked', '', '', r.delayMs);
          return;
        }
        const rm: RegExpMatchArray | null =
          r.body.match(/disneyplus\.com\/[a-z]{2,3}(?:-[a-z]{4})?-([a-z]{2})(?=[\/"'?#]|$)/i) ??
          r.body.match(/"countryCode"\s*:\s*"([A-Z]{2})"/i) ??
          r.body.match(/"region"\s*:\s*"([A-Z]{2})"/i);
        const reg: string = rm && rm[1] ? rm[1].toUpperCase() : '';
        // Match real preview-market markers only; bare "preview" falsely matches "skypeuripreview" in bot UA lists.
        const isPreviewRegion: boolean =
          r.body.includes('disneyplus.com/preview') ||
          /"isPreview"\s*:\s*true/i.test(r.body) ||
          r.body.includes('preview_region');
        if (isPreviewRegion) {
          setItem('disney', 'partial', 'preview_region', reg, resolveMode(reg), r.delayMs);
        } else {
          setItem('disney', 'unlocked', 'full', reg, resolveMode(reg), r.delayMs);
        }
      },
      // 9. Amazon Prime Video
      async (): Promise<void> => {
        const r: LexiHttpFetchReply = await runHeavyHtmlFetch('https://www.primevideo.com/', 6500, 11500);
        if (r.status <= 0) {
          setItem('primevideo', 'unreachable', 'timeout', '', '', -1);
          return;
        }
        const rm: RegExpMatchArray | null = r.body.match(/"currentTerritory"\s*:\s*"([A-Z]{2})"/i);
        const reg: string = rm && rm[1] ? rm[1].toUpperCase() : '';
        if (reg.length === 2) {
          setItem('primevideo', 'unlocked', 'full', reg, resolveMode(reg), r.delayMs);
        } else if (r.status >= 200 && r.status < 400) {
          setItem('primevideo', 'partial', 'reachable', '', '', r.delayMs);
        } else {
          setItem('primevideo', 'blocked', 'region_blocked', '', '', r.delayMs);
        }
      },
      // 10. Spotify
      async (): Promise<void> => {
        const r: LexiHttpFetchReply = await runHeavyHtmlFetch('https://open.spotify.com/', 5500, 9500);
        if (r.status <= 0) {
          setItem('spotify', 'unreachable', 'timeout', '', '', -1);
          return;
        }
        const rm: RegExpMatchArray | null = r.body.match(/"(?:market|countryCode|userCountry)"\s*:\s*"([A-Z]{2})"/i);
        const reg: string = rm && rm[1] ? rm[1].toUpperCase() : '';
        if (r.status === 403 || r.body.includes('Spotify is not available')) {
          setItem('spotify', 'blocked', 'region_blocked', reg, '', r.delayMs);
        } else {
          setItem('spotify', 'unlocked', 'full', reg, resolveMode(reg), r.delayMs);
        }
      },
      // 11. Reddit
      async (): Promise<void> => {
        let r: LexiHttpFetchReply = await runLightUnlockFetch(
          'https://www.reddit.com/svc/shreddit/reddit-chat',
          5500,
          9500,
          {
            'User-Agent': IpPurityService.BROWSER_UA,
            'Accept': 'text/html,application/json,*/*;q=0.8',
            'Referer': 'https://www.reddit.com/',
            'Origin': 'https://www.reddit.com'
          }
        );
        if (r.status <= 0) {
          r = await runLightUnlockFetch('https://www.reddit.com/r/popular.json?limit=1', 5000, 8000);
        }
        if (r.status <= 0) {
          setItem('reddit', 'unreachable', 'timeout', '', '', -1);
          return;
        }
        const rm: RegExpMatchArray | null = r.body.match(/country="([A-Z]{2})"/i);
        const reg: string = rm && rm[1] ? rm[1].toUpperCase() : '';
        if (r.status === 403 || r.status === 429) {
          setItem('reddit', 'blocked', 'idc_blocked', reg, '', r.delayMs);
        } else {
          setItem('reddit', 'unlocked', 'full', reg, resolveMode(reg), r.delayMs);
        }
      }
    ];
  }

  // =========================================================================
  // Module 3: Fast Single-Round-Trip DNS Leak Detection
  // =========================================================================

  private async runDnsLeakCheckAsync(
    report: LexiIpPurityReport,
    proxyOpt: boolean | http.HttpProxy,
    usedProxy: boolean,
    seq: number
  ): Promise<void> {
    const discovered: Map<string, string> = new Map<string, string>();
    const preEnrichedGeo: Map<string, string> = new Map<string, string>();

    const probeEdns = async (tag: string): Promise<void> => {
      // edns.ip-api.com strictly requires a 32-char [a-z0-9] subdomain (any other length returns HTTP 404).
      const prefix: string = this.randomAlphaNum(32);
      let r: LexiHttpFetchReply = await this.httpFetch(
        `https://${prefix}.edns.ip-api.com/json`,
        proxyOpt,
        4500,
        6500,
        { 'User-Agent': IpPurityService.CURL_UA },
        http.AddressFamily.DEFAULT
      );
      if (!r.ok) {
        r = await this.httpFetch(
          `http://${prefix}.edns.ip-api.com/json`,
          proxyOpt,
          4200,
          6000,
          { 'User-Agent': IpPurityService.CURL_UA },
          http.AddressFamily.DEFAULT
        );
      }
      if (!r.ok) { return; }
      try {
        const d: Record<string, Object> = JSON.parse(r.body) as Record<string, Object>;
        const dnsObj: Record<string, Object> = (d['dns'] as Record<string, Object>) ?? {};
        const ip: string = String(dnsObj['ip'] ?? '').trim();
        const geo: string = String(dnsObj['geo'] ?? '').trim();
        if (IpPurityService.isPublicIp(ip)) {
          if (!discovered.has(ip)) { discovered.set(ip, tag); }
          if (geo.length > 0) { preEnrichedGeo.set(ip, geo); }
        }
      } catch (_e) {}
    };

    const probeIpleak = async (): Promise<void> => {
      const sess: string = this.randomAlphaNum(40);
      const r: LexiHttpFetchReply = await this.httpFetch(
        `https://${sess}-1.ipleak.net/dnsdetection/`,
        proxyOpt,
        4800,
        7000,
        undefined,
        http.AddressFamily.DEFAULT
      );
      if (!r.ok) { return; }
      try {
        const d: Record<string, Object> = JSON.parse(r.body) as Record<string, Object>;
        const ipObj: Object | undefined = d['ip'];
        if (ipObj !== undefined && ipObj !== null && typeof ipObj === 'object' && !Array.isArray(ipObj)) {
          const keys: string[] = Object.keys(ipObj as Record<string, Object>);
          for (let i: number = 0; i < keys.length; i++) {
            const k: string = keys[i].trim();
            if (IpPurityService.isPublicIp(k) && !discovered.has(k)) {
              discovered.set(k, 'ipleak.net');
            }
          }
        }
      } catch (_e) {}
    };

    await Promise.all<void>([
      probeEdns('ip-api EDNS #1'),
      probeEdns('ip-api EDNS #2'),
      probeIpleak()
    ]);
    if (seq !== this.activeRunSeq) { return; }

    const resolverIps: string[] = Array.from(discovered.keys());
    const hits: LexiIpDnsResolverHit[] = [];

    await Promise.all<void>(resolverIps.map(async (resIp: string): Promise<void> => {
      const providerName: string = discovered.get(resIp) ?? 'EDNS';
      const detail: LexiGeoCandidateInfo | null = await this.fetchIpApiComDetailAsync(resIp, proxyOpt);
      if (detail !== null) {
        const code: string = detail.countryCode;
        hits.push({
          ip: resIp,
          countryCode: code,
          countryName: detail.countryName,
          asn: detail.asn,
          isp: detail.isp || detail.org,
          providerName: providerName,
          isDomestic: code === 'CN'
        });
        return;
      }
      const fallbackGeo: string = preEnrichedGeo.get(resIp) ?? '';
      const dashIdx: number = fallbackGeo.indexOf(' - ');
      const countryStr: string = dashIdx > 0 ? fallbackGeo.substring(0, dashIdx).trim() : fallbackGeo;
      const ispStr: string = dashIdx > 0 ? fallbackGeo.substring(dashIdx + 3).trim() : '';
      const isCn: boolean = countryStr.toLowerCase() === 'china' || countryStr.includes('中国');
      hits.push({
        ip: resIp,
        countryCode: isCn ? 'CN' : '',
        countryName: countryStr,
        asn: '',
        isp: ispStr,
        providerName: providerName,
        isDomestic: isCn
      });
    }));

    if (seq !== this.activeRunSeq) { return; }
    report.dnsLeak = IpPurityService.evaluateDnsLeak(usedProxy, report.countryCode, hits);
    this.emit();
  }

  // =========================================================================
  // Module 4: Fast DoH DNSBL & Parallel SMTP Port Probes
  // =========================================================================

  private async queryDohJsonAsync(
    qname: string,
    qtypeNum: number,
    qtypeStr: string,
    proxyOpt: boolean | http.HttpProxy,
    preferGlobalDoh: boolean
  ): Promise<LexiDohQueryResult> {
    const primaryUrl: string = preferGlobalDoh
      ? `https://cloudflare-dns.com/dns-query?name=${encodeURIComponent(qname)}&type=${qtypeStr}`
      : `https://dns.alidns.com/resolve?name=${encodeURIComponent(qname)}&type=${qtypeNum}`;
    const fallbackUrl: string = preferGlobalDoh
      ? `https://dns.alidns.com/resolve?name=${encodeURIComponent(qname)}&type=${qtypeNum}`
      : `https://doh.pub/dns-query?name=${encodeURIComponent(qname)}&type=${qtypeStr}`;

    const tryEndpoint = async (url: string, pOpt: boolean | http.HttpProxy): Promise<LexiDohQueryResult | null> => {
      const r: LexiHttpFetchReply = await this.httpFetch(
        url,
        pOpt,
        3500,
        5000,
        { 'Accept': 'application/dns-json', 'User-Agent': IpPurityService.CURL_UA },
        http.AddressFamily.DEFAULT,
        true
      );
      if (!r.ok || r.body.length === 0) { return null; }
      try {
        const d: Record<string, Object> = JSON.parse(r.body) as Record<string, Object>;
        const st: number = Number(d['Status'] ?? -1);
        if (st < 0) { return null; }
        const ansList: string[] = [];
        if (Array.isArray(d['Answer'])) {
          const rawAns: Array<Record<string, Object>> = d['Answer'] as Array<Record<string, Object>>;
          for (let k: number = 0; k < rawAns.length; k++) {
            const rec: Record<string, Object> = rawAns[k];
            if (Number(rec['type'] ?? 0) === qtypeNum && typeof rec['data'] === 'string') {
              ansList.push(String(rec['data']).trim());
            }
          }
        }
        return { ok: true, status: st, answers: ansList };
      } catch (_e) {
        return null;
      }
    };

    const first: LexiDohQueryResult | null = await tryEndpoint(primaryUrl, proxyOpt);
    if (first !== null) {
      return first;
    }
    const second: LexiDohQueryResult | null = await tryEndpoint(fallbackUrl, false);
    return second !== null ? second : { ok: false, status: -1, answers: [] };
  }

  private async probeSmtpPortAsync(
    host: string,
    port: number,
    useProxy: boolean,
    mixedPort: number,
    directIpFallback: string
  ): Promise<boolean> {
    if (typeof socket?.constructTCPSocketInstance !== 'function') {
      return false;
    }
    const connectHost: string = useProxy && mixedPort > 0 ? '127.0.0.1' : directIpFallback;
    const connectPort: number = useProxy && mixedPort > 0 ? mixedPort : port;
    if (connectHost.length === 0 || connectPort <= 0) {
      return false;
    }

    const tcp: socket.TCPSocket = socket.constructTCPSocketInstance();
    let timerId: number = -1;
    try {
      return await new Promise<boolean>((resolve: (ok: boolean) => void): void => {
        let settled: boolean = false;
        let bufferText: string = '';
        let tunnelEstablished: boolean = !(useProxy && mixedPort > 0);
        const finish = (ok: boolean): void => {
          if (settled) { return; }
          settled = true;
          if (timerId !== -1) {
            clearTimeout(timerId);
            timerId = -1;
          }
          resolve(ok);
        };

        const smtpDeadlineMs: number = IpPurityService.scaleTimeout(4500, 240);
        const smtpConnectMs: number = IpPurityService.scaleTimeout(3500, 200);
        timerId = setTimeout((): void => {
          finish(false);
        }, smtpDeadlineMs);

        tcp.on('message', (info: socket.SocketMessageInfo): void => {
          try {
            const chunk: string = util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(info.message));
            bufferText += chunk;
            const lowBuf: string = bufferText.toLowerCase();
            if (!tunnelEstablished) {
              if (lowBuf.includes('200 connection established') || lowBuf.includes('http/1.1 200') || lowBuf.includes('http/1.0 200')) {
                tunnelEstablished = true;
                if (bufferText.includes('220')) {
                  tcp.send({ data: 'QUIT\r\n' }).catch((): void => {});
                  finish(true);
                }
              } else if (lowBuf.includes('http/1.1 4') || lowBuf.includes('http/1.1 5') || lowBuf.includes('http/1.0 4') || lowBuf.includes('http/1.0 5')) {
                finish(false);
              }
            } else if (bufferText.includes('220')) {
              tcp.send({ data: 'QUIT\r\n' }).catch((): void => {});
              finish(true);
            }
          } catch (_decodeErr) {
            finish(tunnelEstablished);
          }
        });

        tcp.on('error', (): void => {
          finish(false);
        });

        // Fail fast when the peer resets/closes SMTP TCP sockets (e.g. proxy blocks 25/587)
        // instead of stalling for the full 4.5s timeout per port.
        tcp.on('close', (): void => {
          finish(false);
        });

        tcp.connect({
          address: { address: connectHost, port: connectPort, family: 1 },
          timeout: smtpConnectMs
        }).then((): void => {
          if (useProxy && mixedPort > 0) {
            const connectReq: string = `CONNECT ${host}:${port} HTTP/1.1\r\nHost: ${host}:${port}\r\nProxy-Connection: Keep-Alive\r\n\r\n`;
            tcp.send({ data: connectReq }).catch((): void => { finish(false); });
          }
        }).catch((): void => {
          finish(false);
        });
      });
    } catch (_err) {
      return false;
    } finally {
      try { await tcp.close(); } catch (_closeErr) {}
    }
  }

  private async resolveHostIpv4ViaDohAsync(
    host: string,
    proxyOpt: boolean | http.HttpProxy
  ): Promise<string> {
    const res: LexiDohQueryResult = await this.queryDohJsonAsync(host, 1, 'A', proxyOpt, false);
    for (let i: number = 0; i < res.answers.length; i++) {
      if (IpPurityService.isValidIpv4(res.answers[i])) {
        return res.answers[i];
      }
    }
    return '';
  }

  private async checkSingleMailProviderAsync(
    report: LexiIpPurityReport,
    def: LexiMailProviderDef,
    idx: number,
    proxyOpt: boolean | http.HttpProxy,
    useProxy: boolean,
    mixedPort: number,
    seq: number
  ): Promise<void> {
    let mxIp: string = '';
    let subIp: string = '';
    if (!useProxy) {
      const resolvedPair: string[] = await Promise.all<string>([
        this.resolveHostIpv4ViaDohAsync(def.mxHost, proxyOpt),
        def.submissionPort === 25 ? Promise.resolve<string>('') : this.resolveHostIpv4ViaDohAsync(def.smtpHost, proxyOpt)
      ]);
      mxIp = resolvedPair[0];
      subIp = resolvedPair[1];
    }
    if (seq !== this.activeRunSeq) { return; }

    // Test Port 25 and Port 587 simultaneously instead of waiting 3.2s + 3.2s sequentially!
    const portPair: boolean[] = await Promise.all<boolean>([
      this.probeSmtpPortAsync(def.mxHost, 25, useProxy, mixedPort, mxIp),
      def.submissionPort === 25
        ? Promise.resolve<boolean>(false)
        : this.probeSmtpPortAsync(def.smtpHost, def.submissionPort, useProxy, mixedPort, subIp)
    ]);
    const port25Ok: boolean = portPair[0];
    const subOk: boolean = def.submissionPort === 25 ? port25Ok : portPair[1];

    if (seq !== this.activeRunSeq) { return; }
    report.reputation.mailProviders[idx] = {
      id: def.id,
      providerName: def.name,
      domain: def.domain,
      mxHost: def.mxHost,
      port25Reachable: port25Ok,
      submissionReachable: subOk,
      status: port25Ok ? 'reachable' : (subOk ? 'submission_only' : 'blocked')
    };
    this.emit();
  }

  // =========================================================================
  // Sanitized Shareable Report Builder (Supports IP Masking)
  // =========================================================================

  static buildShareReportText(report: LexiIpPurityReport, lang: string, hideIp: boolean): string {
    const isEn: boolean = lang === 'en_US';
    const maskedTarget: string = IpPurityService.maskIpAddress(report.targetIp, hideIp);
    const lines: string[] = [];

    lines.push(isEn
      ? `# LexiClash IP Purity Inspection Report`
      : `# 跃萤 LexiClash · IP 纯净度体检报告`);
    lines.push(`${isEn ? 'Time' : '检测时间'}: ${report.checkedAtText}`);
    lines.push(`${isEn ? 'Channel' : '检测通道'}: ${
      report.channel === 'custom'
        ? (isEn ? 'Custom IP Lookup' : '指定 IP 查询')
        : (report.usedProxy
          ? `${isEn ? 'Proxy Exit' : '代理出口'}${report.activeNodeName ? ` (${report.activeNodeName})` : ''}`
          : (isEn ? 'Direct Exit' : '直连出口'))
    }`);
    lines.push('');

    lines.push(isEn ? '## 1. Basic & Purity Overview' : '## 一、基础信息与纯净度评分');
    lines.push(`- IP: ${maskedTarget} (${report.ipVersion || 'IPv4'})`);
    lines.push(`- ${isEn ? 'Purity Score' : '综合纯净度'}: ${report.purityScore} / 100 (${report.purityGrade})`);
    if (report.fraudScore >= 0) {
      const scoreSrc: string = report.fraudScoreSource.length > 0 ? report.fraudScoreSource : 'Scamalytics';
      lines.push(`- ${scoreSrc} ${isEn ? 'Fraud Score' : '欺诈风险分'}: ${report.fraudScore} / 100 (${report.fraudRiskLevel})`);
    }
    const locParts: string[] = [report.countryCode, report.countryName, report.region, report.city]
      .filter((s: string): boolean => s.length > 0);
    lines.push(`- ${isEn ? 'Location' : '地理位置'}: ${locParts.join(' · ') || '—'}`);
    lines.push(`- ASN / ISP: ${[report.asn, report.organization || report.isp].filter((s: string): boolean => s.length > 0).join(' ') || '—'}`);
    const nativeText: string = report.nativeKind === 'native'
      ? (isEn ? 'Native IP' : '原生 IP')
      : (report.nativeKind === 'broadcast'
        ? `${isEn ? 'Broadcast IP' : '广播 IP'}${report.registeredCountryCode ? ` (WHOIS: ${report.registeredCountryCode} -> Geo: ${report.countryCode})` : ''}`
        : (isEn ? 'Unknown' : '待确认'));
    lines.push(`- ${isEn ? 'IP Origin & Type' : 'IP 属性与类型'}: ${nativeText} · ${report.lineType || 'Unknown'}`);
    lines.push(`- ${isEn ? 'Risk Factors' : '风险因子'}: Proxy=${report.factorProxy ? 'Yes' : 'No'}, VPN=${report.factorVpn ? 'Yes' : 'No'}, Tor=${report.factorTor ? 'Yes' : 'No'}, IDC=${report.factorServer ? 'Yes' : 'No'}, Abuse=${report.factorAbuser ? 'Yes' : 'No'}, Bot=${report.factorBot ? 'Yes' : 'No'}`);

    if (report.channel !== 'custom') {
      lines.push('');
      lines.push(isEn ? '## 2. Streaming & AI Unlocks' : '## 二、流媒体与 AI 解锁');
      for (let i: number = 0; i < report.mediaUnlocks.length; i++) {
        const m: LexiIpMediaUnlockItem = report.mediaUnlocks[i];
        const regTag: string = m.regionCode.length > 0 ? ` [${m.regionCode}]` : '';
        const modeTag: string = m.unlockMode === 'native'
          ? (isEn ? ' (Native)' : ' (原生)')
          : (m.unlockMode === 'dns' ? ' (DNS)' : '');
        lines.push(`- ${m.name}: ${m.status}${regTag}${modeTag}${m.detailCode ? ` · ${m.detailCode}` : ''}`);
      }

      lines.push('');
      lines.push(isEn ? '## 3. DNS Leak Test' : '## 三、DNS 泄漏检测');
      lines.push(`- ${isEn ? 'Verdict' : '结论'}: ${isEn ? report.dnsLeak.summaryEn : report.dnsLeak.summaryZh}`);
      for (let i: number = 0; i < report.dnsLeak.resolvers.length; i++) {
        const r: LexiIpDnsResolverHit = report.dnsLeak.resolvers[i];
        lines.push(`  - ${IpPurityService.maskIpAddress(r.ip, hideIp)} [${r.countryCode || '—'}] ${r.asn} ${r.isp}`);
      }
    }

    lines.push('');
    lines.push(isEn ? '## 4. DNSBL Blacklists & Mail Connectivity' : '## 四、黑名单 (DNSBL) 与邮局连通性');
    if (report.reputation.dnsblStatus === 'done') {
      lines.push(`- DNSBL: ${isEn ? 'Checked' : '已检测'} ${report.reputation.dnsblTotal}, ${isEn ? 'Clean' : '干净'} ${report.reputation.dnsblClean}, ${isEn ? 'Listed' : '命中'} ${report.reputation.dnsblListed}`);
      if (report.reputation.listedZones.length > 0) {
        const hitNames: string[] = report.reputation.listedZones.map((z: LexiIpDnsblHit): string => `${z.label} (${z.returnCode})`);
        lines.push(`  - ${isEn ? 'Hits' : '命中列表'}: ${hitNames.join(', ')}`);
      }
    }
    if (report.channel !== 'custom' && report.reputation.mailStatus === 'done') {
      lines.push(`- SMTP Port 25: ${report.reputation.port25Status === 'open' ? (isEn ? 'Open' : '开放') : (isEn ? 'Blocked (Anti-Spam)' : '封禁 (防垃圾邮件策略)')}`);
      const mailStr: string = report.reputation.mailProviders
        .map((p: LexiIpMailCheckItem): string => `${p.providerName}:${p.status === 'reachable' ? '25+587' : (p.status === 'submission_only' ? '587' : 'Blocked')}`)
        .join(', ');
      lines.push(`- ${isEn ? 'Mail Providers' : '邮局连通性'}: ${mailStr}`);
    }

    lines.push('');
    lines.push(isEn
      ? '> Disclaimer: IP inspection results are gathered from public third-party sources and current network conditions. For reference only.'
      : '> 声明：IP 检测结果均来自公开第三方数据源与当前网络环境，仅供参考。');

    return lines.join('\n');
  }
}
