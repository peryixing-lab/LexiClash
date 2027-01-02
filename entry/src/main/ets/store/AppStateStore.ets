// AppStateStore.ets — Application state and runtime persistence.

import { connection } from '@kit.NetworkKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { VERSION_NAME } from 'BuildProfile';
import {
  AppAccessItem,
  ColorStyleKind,
  CoreLogRecordItem,
  CoreMemorySnapshot,
  CoreMethodNames,
  CoreStatusType,
  DashboardFeedKind,
  DashboardWidgetConfigItem,
  DnsQueryRecordItem,
  DnsQueryType,
  DnsQuerySelection,
  DnsAnswerItem,
  ExternalResourceItem,
  LogLevelKind,
  LexiProxyChainDraft,
  LexiSavedProxySelection,
  LocalProxyNames,
  NavBarStyleKind,
  OutboundIpModel,
  OutboundModeType,
  OverrideRuleItem,
  ProfileSourceKind,
  ProfileSubscriptionModel,
  ProxyChainPlan,
  ProxiesLayoutDensity,
  ProxiesSortKind,
  ProxiesViewStyle,
  ProxyCardSizeKind,
  ProxyGroupItem,
  ProxyNodeItem,
  ServiceProbeItem,
  SubscriptionUpdateChannel,
  ThemeModeKind,
  TrackerRecordItem
} from '../core/CoreProtocol';
import {
  CoreController,
  LexiIpClassification,
  LexiServiceCheckResult,
  SubscriptionFetchResult
} from '../core/CoreController';
import { ProfileFetch, StagedProfile, SubscriptionImports, SubscriptionImportReview } from '../core/SubscriptionImports';
import { SubscriptionDiff, SubscriptionReport, SubscriptionReview } from '../core/SubscriptionDiff';
import { DelayContext, DelayProgress, DelaySummary, ProxyDelayTests } from '../core/ProxyDelayTests';
import { OverrideChange, OverridePlan, OverrideRules } from '../core/OverrideRules';
import { RuleAddress, RuleEndpoint } from '../core/RuleAddress';
import { ConnectionMonitor, ConnectionSnapshot } from '../core/ConnectionMonitor';
import { LocalUsage, UsageReport } from '../core/LocalUsage';
import { TrafficFrame, TrafficHistory, TrafficReading } from '../core/TrafficHistory';
import { SubscriptionHeaders } from '../core/SubscriptionHeaders';
import { ParsedYamlSummary, YamlProfileParser } from '../core/YamlProfileParser';
import { NodeEditReceipt, NodeEdits, NodeEditSession, NodeInsertPosition, NodeProposal } from '../core/NodeEdits';
import type { NodeDestination } from '../core/NodeImports';
import { LocalGroupMove, LocalProxyGroups, ResolvedLocalGroups } from '../core/LocalProxyGroups';
import { ClashProxyEntry, ClashSeqEditResult, ClashUriBatchResult, ClashUriParser } from '../core/ClashUriParser';
import { LexiChainBuildResult, ProxyChainConfig } from '../core/ProxyChainConfig';
import { ChainCatalog, ChainLibrary, ChainPlans, ChainStatus } from '../core/ChainPlans';
import {
  LexiSpecialScenarioActivationResult,
  LexiSpecialScenarioState
} from '../core/BackgroundKeepAlive';
import {
  LexiControllerTraffic,
  LexiDnsQueryResponse,
  LexiVpnRuntimeStatus,
  VpnRuntimeManager
} from '../core/VpnRuntimeManager';
import { StagedState, StateRepository } from './StateRepository';
import { LexiRuntimePolicy, RuntimeConfig, RuntimeProfile } from '../core/RuntimeConfig';
import { DnsDiagnostics, DnsObservation, DnsLookupResult } from '../core/DnsDiagnostics';
import type { ChoiceReport, ChoiceReview } from '../core/SavedChoices';
import { ProfileSummary } from '../core/ProfileSummary';
import { ProfileStartup, StartupProfiles } from '../core/ProfileStartup';
import { MergedProfile, ProfileAnalysis, ProfileInput } from '../core/ProfileAnalysis';
import { NativeYamlStatus, YamlReview, YamlScan, YamlSession } from '../core/YamlInspection';
import { ProfileEditKind, ProfileVersion, ProfileVersionInfo, ProfileVersions } from '../core/ProfileVersions';
import { SubscriptionIssue, SubscriptionUpdates } from '../core/SubscriptionUpdates';
import { AppAccessControl, LexiAppAccessMode, LexiAppAccessPolicy } from '../core/AppAccessControl';
import { AppAccessPresets, LexiAppPresetItem } from '../core/AppAccessPresets';
import { BackupSyncService, LexiBackupDecodeResult, LexiWebdavConfig } from '../core/BackupSyncService';
import { BackupPlan, BackupReport, BackupReview, RestoreMode, LexiPersistedState } from './BackupPlan';
import { ExternalResources } from './ExternalResources';
import { QuickFilter, QuickNodes } from '../core/QuickNodes';
import { writeTextAtomic } from '../core/AtomicTextFile';
import {
  IpPurityService,
  LexiIpPurityChannel,
  LexiIpPurityReport
} from '../core/IpPurityService';
import { LexiRuleContext, LexiRuleEntry, LexiRuleMatchResult, RuleMatcher } from '../core/RuleMatcher';
import { LexiDiagnosticSummary, RuntimeDiagnostics } from '../core/RuntimeDiagnostics';
import { LexiTunSettings, LexiTunStack, TunConfig } from '../core/TunConfig';
import { LexiWidgetSnapshot, WidgetStateBridge } from '../core/WidgetStateBridge';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';

export interface LexiQuickRuleResult {
  ok: boolean;
  ruleText: string;
  message: string;
  appliedImmediately: boolean;
}

export interface LexiFastestNodeResult {
  ok: boolean;
  nodeName: string;
  delayMs: number;
  message: string;
}

interface LexiProfileParseOutcome {
  ok: boolean;
  yamlContent: string;
  summary: ParsedYamlSummary;
  errorMessage: string;
}

interface LexiPreparedSubscription {
  yaml: string;
  local: LocalProxyNames;
  summary: ParsedYamlSummary;
}

interface DownloadedSubscription {
  target: ProfileSubscriptionModel;
  converted: LexiProfileParseOutcome;
  response: SubscriptionFetchResult;
  isCurrent: () => boolean;
  english: boolean;
  invalid: string;
  stale: string;
}

interface ManagedRouteChange {
  kind: 'proxy' | 'mode' | 'leave';
  mode: OutboundModeType;
  group: string;
  pick: string;
}

interface TunnelPlan {
  yaml: string;
  selected: Record<string, string>;
  group: string;
  exit: string;
}

export interface ChainPreview {
  current: () => boolean;
  build: () => Promise<LexiChainBuildResult>;
}

interface ChainPreviewState {
  policy: LexiRuntimePolicy;
  live?: ProxyChainPlan;
  selections: LexiSavedProxySelection[];
  groups: string[][];
}

interface StartupSnapshot {
  revision: number;
  profiles: ProfileSubscriptionModel[];
  texts: string[];
  active: number;
  removedSample: boolean;
}

interface LexiRuntimeConfiguration {
  yaml: string;
  selectedMap: Record<string, string>;
  testUrl: string;
}

export type StateChangeListener = () => void;

export class AppStateStore {
  static readonly DEFAULT_TEST_URL: string = 'https://www.gstatic.com/generate_204';
  private static instance: AppStateStore | null = null;
  private listeners: StateChangeListener[] = [];
  private liveStatsListeners: StateChangeListener[] = [];
  private core: CoreController = CoreController.getInstance();
  private repository: StateRepository = new StateRepository();
  private chains: LexiProxyChainDraft[] = [];
  private selections: LexiSavedProxySelection[] = [];
  private persistenceTimer: number = -1;
  private startupTask: Promise<void> | null = null;
  private restoreSessionTask: Promise<void> | null = null;
  private startupRevision: number = 0;
  private coreHomeDir: string = '';
  private vpnManager: VpnRuntimeManager = new VpnRuntimeManager();
  private delayRevision: number = 0;
  get nodeDelayRevision(): number { return this.delayRevision; }
  private delayTests: ProxyDelayTests = new ProxyDelayTests(this.core, this.vpnManager, (): void => {
    this.delayRevision++;
    // Selecting a node can replace a group object during a running batch.
    for (const group of this.proxyGroups) {
      if (group.isTestingGroup && this.delayTests.progress(group.id)?.status !== 'running') {
        group.isTestingGroup = false;
      }
    }
    this.notify(false);
  });
  private trafficHistory: TrafficHistory = new TrafficHistory();
  private localUsage: LocalUsage = new LocalUsage();
  private trafficPollEpoch: number = 0;
  private isPollingLiveStats: boolean = false;
  private managedRuntime: boolean = false;
  private outboundProbeSeq: number = 0;
  private lastWidgetSignature: string = '';
  private lastWidgetTrafficPushAt: number = 0;
  private autoUpdateInFlight: boolean = false;
  readonly subscriptionUpdates: SubscriptionUpdates = new SubscriptionUpdates();
  private profileVersions: ProfileVersions = new ProfileVersions();
  lastOperationError: string = '';
  isVpnTransitioning: boolean = false;
  isChainConnecting: boolean = false;
  pendingProxyGroup: string = '';
  pendingProxyName: string = '';
  pendingOutboundMode: OutboundModeType | '' = '';
  pendingProfileId: string = '';
  get routeBusy(): boolean {
    return this.isChainConnecting || this.isVpnTransitioning || this.pendingProxyGroup.length > 0 ||
      this.pendingOutboundMode.length > 0 || this.pendingProfileId.length > 0;
  }
  chainWarningAcknowledged: boolean = false;
  chainConnected: boolean = false;
  private connectedChainNames: string[] = [];
  private connectedChainGroup: string = '';
  private connectedChainMode: OutboundModeType = 'rule';

  // Core & Tunnel lifecycle state (clean initial state on install: stopped, no profile)
  isRunning: boolean = false;
  coreStatus: CoreStatusType = 'disconnected';
  runTimeSeconds: number = 0;
  outboundMode: OutboundModeType = 'rule';
  vpnEnabled: boolean = false;
  systemProxyEnabled: boolean = false;
  allowLan: boolean = false;
  intranetIp: string = '—';
  hideIp: boolean = false;
  isProbingIp: boolean = false;
  outboundProbeFailed: boolean = false;

  // Network & Advanced config (mihomo defaults)
  mixedPort: number = 7890;
  socksPort: number = 7891;
  redirPort: number = 7892;
  tproxyPort: number = 7893;
  ipv6Enabled: boolean = false;
  tcpConcurrent: boolean = true;
  unifiedDelay: boolean = true;
  appendSystemDns: boolean = false;
  blockStun: boolean = true;
  bypassPrivateRoute: boolean = true;
  findProcessMode: string = 'off';
  tunStack: LexiTunStack = 'system';
  tunMtu: number = 1400;
  dnsHijack: string = 'any:53';
  dnsEnhancedMode: string = 'fake-ip';
  dnsNameserver: string = 'https://1.1.1.1/dns-query';
  dnsFallback: string = 'https://1.0.0.1/dns-query';
  snifferEnabled: boolean = true;
  forceDnsMapping: boolean = true;
  parsePureIp: boolean = true;
  ntpEnabled: boolean = false;
  ntpServer: string = 'time.apple.com';
  testUrl: string = 'https://www.gstatic.com/generate_204';
  userAgent: string = 'FlClash/v0.8.92 clash.meta/v1.19.15';
  externalControllerOpen: boolean = false;
  externalControllerAddress: string = '127.0.0.1:9090';
  externalControllerSecret: string = '';
  autoLaunch: boolean = false;
  autoRun: boolean = false;
  logcatEnabled: boolean = true;
  autoCloseConnections: boolean = true;
  onlyStatisticsProxy: boolean = false;
  developerMode: boolean = false;
  disclaimerAccepted: boolean = true;

  // Theme & UI preferences (follow system by default)
  localeLang: string = 'zh_CN';
  themeMode: ThemeModeKind = 'auto';
  seedColorId: string = 'amber';
  colorStyle: ColorStyleKind = 'vivid';
  pureBlack: boolean = false;
  liquidGlass: boolean = true;
  navBarStyle: NavBarStyleKind = 'floating';
  dashboardFeed: DashboardFeedKind = 'connections';

  // Proxies view preferences
  proxiesViewStyle: ProxiesViewStyle = 'tab';
  proxiesSortKind: ProxiesSortKind = 'none';
  proxiesLayout: ProxiesLayoutDensity = 'standard';
  proxyCardSize: ProxyCardSizeKind = 'expand';
  hideTimeoutProxies: boolean = false;
  currentGroupId: string = '';

  // Traffic & Waveform state (all zero until tunnel starts)
  currentUploadSpeed: number = 0;
  currentDownloadSpeed: number = 0;
  peakUploadSpeed: number = 0;
  peakDownloadSpeed: number = 0;
  totalUploadBytes: number = 0;
  totalDownloadBytes: number = 0;
  uploadWaveHistory: number[] = [
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
  ];
  downloadWaveHistory: number[] = [
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
  ];

  // Memory state (core is 0 when stopped)
  memorySnapshot: CoreMemorySnapshot = {
    appBytes: 0,
    coreRssBytes: 0,
    heapInuseBytes: 0,
    heapIdleBytes: 0,
    stackInuseBytes: 0,
    runtimeOtherBytes: 0
  };

  // Outbound IP state (empty until probed)
  outboundIpInfo: OutboundIpModel = {
    ip: '',
    countryCode: '',
    countryName: '',
    ipType: '',
    qualityLevel: 'normal',
    qualityScore: 0,
    organization: '',
    asn: '',
    timezone: ''
  };

  // Mobile Dashboard widgets (matching FlClash Android DashboardWidget list)
  dashboardWidgets: DashboardWidgetConfigItem[] = [
    { id: 'currentOutbound', titleKey: 'status', descKey: '出口 IP、运行时长与启动按钮', enabled: true, removable: false, desktopOnly: false },
    { id: 'networkSpeed', titleKey: 'networkSpeed', descKey: '实时上传与下载速度统计', enabled: true, removable: true, desktopOnly: false },
    { id: 'outboundMode', titleKey: 'outboundMode', descKey: '规则 / 全局 / 直连 出站模式切换', enabled: true, removable: true, desktopOnly: false },
    { id: 'vpnButton', titleKey: 'VPN', descKey: 'VPN 开关控制', enabled: false, removable: true, desktopOnly: false },
    { id: 'profiles', titleKey: 'profile', descKey: '当前配置与订阅信息', enabled: true, removable: true, desktopOnly: false },
    { id: 'serviceStatus', titleKey: 'serviceStatus', descKey: '常用服务连通性状态检测', enabled: true, removable: true, desktopOnly: false },
    { id: 'proxyGroups', titleKey: 'proxyGroup', descKey: '策略组概览', enabled: true, removable: true, desktopOnly: false },
    { id: 'connectionStats', titleKey: 'liveConnections', descKey: '实时连接、最近请求与 DNS 查询统计', enabled: true, removable: true, desktopOnly: false },
    { id: 'intranetIp', titleKey: 'intranetIp', descKey: '内网 IP 与局域网代理开关', enabled: true, removable: true, desktopOnly: false },
    { id: 'memoryInfo', titleKey: 'memoryInfo', descKey: '应用与内核内存占用统计', enabled: true, removable: true, desktopOnly: false }
  ];

  // Service Probes (all pending / delayMs = 0 until tested)
  serviceProbes: ServiceProbeItem[] = [
    { id: 'srv_google', name: 'Google', iconName: 'google', url: 'https://www.google.com/generate_204', status: 'unavailable', delayMs: 0, regionCode: '', enabled: true },
    { id: 'srv_github', name: 'GitHub', iconName: 'github', url: 'https://api.github.com', status: 'unavailable', delayMs: 0, regionCode: '', enabled: true },
    { id: 'srv_openai', name: 'OpenAI', iconName: 'openai', url: 'https://chat.openai.com', status: 'unavailable', delayMs: 0, regionCode: '', enabled: true },
    { id: 'srv_claude', name: 'Claude', iconName: 'claude', url: 'https://claude.ai', status: 'unavailable', delayMs: 0, regionCode: '', enabled: true },
    { id: 'srv_youtube', name: 'YouTube', iconName: 'youtube', url: 'https://www.youtube.com', status: 'unavailable', delayMs: 0, regionCode: '', enabled: true },
    { id: 'srv_netflix', name: 'Netflix', iconName: 'netflix', url: 'https://www.netflix.com', status: 'unavailable', delayMs: 0, regionCode: '', enabled: true },
    { id: 'srv_spotify', name: 'Spotify', iconName: 'spotify', url: 'https://open.spotify.com', status: 'unavailable', delayMs: 0, regionCode: '', enabled: true },
    { id: 'srv_disney', name: 'Disney+', iconName: 'disneyplus', url: 'https://www.disneyplus.com', status: 'unavailable', delayMs: 0, regionCode: '', enabled: true },
    { id: 'srv_gemini', name: 'Gemini', iconName: 'gemini', url: 'https://gemini.google.com', status: 'unavailable', delayMs: 0, regionCode: '', enabled: true },
    { id: 'srv_discord', name: 'Discord', iconName: 'discord', url: 'https://discord.com', status: 'unavailable', delayMs: 0, regionCode: '', enabled: true },
    { id: 'srv_bilibili', name: 'Bilibili', iconName: 'bilibili', url: 'https://www.bilibili.com', status: 'unavailable', delayMs: 0, regionCode: '', enabled: true },
    { id: 'srv_tiktok', name: 'TikTok', iconName: 'tiktok', url: 'https://www.tiktok.com', status: 'unavailable', delayMs: 0, regionCode: '', enabled: true }
  ];

  // Empty on install — populated only when user imports/creates a profile
  proxyNodes: ProxyNodeItem[] = [];
  proxyGroups: ProxyGroupItem[] = [];
  currentProfileId: string = '';
  profiles: ProfileSubscriptionModel[] = [];

  // Empty on install — populated only when running
  liveConnections: TrackerRecordItem[] = [];
  recentRequests: TrackerRecordItem[] = [];
  recentRequestsCount: number = 0;
  dnsQueriesCount: number = 0;
  dnsQueries: DnsQueryRecordItem[] = [];
  coreLogs: CoreLogRecordItem[] = [];
  private logSequence: number = 0;
  readonly resources: ExternalResources = new ExternalResources(this.vpnManager,
    (): string => this.isRunning && this.hasManagedRuntime() && !this.isVpnTransitioning ?
      JSON.stringify([this.currentProfileId, this.vpnManager.getRuntimeStatus().sessionId]) : '',
    (): void => { this.notify(false); });
  overrideRules: OverrideRuleItem[] = [];
  favoriteNodeNames: string[] = [];
  private quickNodes: QuickNodes = new QuickNodes();
  liveRules: LexiRuleEntry[] = [];
  private ruleRequestId: number = 0;

  // Access Control (Disabled by default on install)
  accessControlEnabled: boolean = false;
  accessControlMode: LexiAppAccessMode = 'blacklist';
  appAccessList: AppAccessItem[] = [];

  // WebDAV Backup (Unbound by default on install)
  webdavUrl: string = '';
  webdavUser: string = '';
  webdavPassword: string = '';
  webdavRemoteDir: string = 'Yueying';
  webdavUseProxy: boolean = false;
  webdavConnected: boolean = false;
  webdavBackups: string[] = [];
  lastBackupTimeText: string = '暂无信息';

  private tickerId: number = -1;
  private isAppInForeground: boolean = true;
  private lastSystemVpnCheckAt: number = 0;
  private liveStatsFailureCount: number = 0;

  // Isolated restore candidates have no timers, files or listeners. They use the
  // same policy compiler as the active store without publishing changes to it.
  private constructor(live: boolean = true) {
    if (live) { this.startLiveTicker(); }
  }

  setAppInForeground(inForeground: boolean): void {
    if (this.isAppInForeground === inForeground) {
      return;
    }
    this.isAppInForeground = inForeground;
    if (!inForeground) {
      if (this.tickerId !== -1) {
        clearInterval(this.tickerId);
        this.tickerId = -1;
      }
      this.liveConnections = [];
      this.interruptTraffic();
      this.persistState();
      return;
    }
    if (this.tickerId === -1) {
      this.resumeFromBackgroundAsync();
    } else {
      this.restoreExistingVpnSessionAsync();
    }
  }

  private async resumeFromBackgroundAsync(): Promise<void> {
    if (this.startupTask) { await this.startupTask; }
    if (!this.isAppInForeground) { return; }
    this.adoptWidgetPendingMode();
    await this.restoreExistingVpnSessionAsync();
    if (!this.isAppInForeground) {
      return;
    }
    if (this.tickerId === -1) {
      this.startLiveTicker();
    }
    if (this.isRunning) {
      if (this.outboundIpInfo.ip.length === 0) {
        this.refreshOutboundIp();
      }
      await this.pollLiveVpnStatsAsync();
    }
    this.checkAndRunAutoUpdateProfilesAsync();
  }

  private adoptWidgetPendingMode(): void {
    const filesDir: string = this.vpnManager.getFilesDir();
    if (filesDir.length === 0) {
      return;
    }
    const pendingMode: OutboundModeType | null = WidgetStateBridge.consumePendingMode(filesDir);
    if (pendingMode !== null && pendingMode !== this.outboundMode) {
      this.outboundMode = pendingMode;
      this.persistState();
    }
  }

  syncWidgetSnapshot(forcePush: boolean = false): void {
    const filesDir: string = this.vpnManager.getFilesDir();
    if (filesDir.length === 0 || this.startupTask !== null) {
      return;
    }
    const isEn: boolean = this.localeLang === 'en_US';
    const activeNode: ProxyNodeItem | null = this.getActiveSelectedProxyNode();
    const nodeLabel: string = this.chainConnected && this.connectedChainNames.length > 0
      ? this.connectedChainNames[this.connectedChainNames.length - 1]
      : (activeNode !== null ? activeNode.name : (isEn ? 'No active node' : '未选择节点'));
    const prof: ProfileSubscriptionModel | null = this.getCurrentProfile();
    const profLabel: string = prof !== null ? prof.label : (isEn ? 'No profile' : '未添加配置');
    const trafficText: string = WidgetStateBridge.formatCompactBytes(this.totalUploadBytes + this.totalDownloadBytes);
    const wp: FlClashColorPalette = ThemeManager.resolvePalette('light', this.seedColorId, this.colorStyle, false);
    const accentHex: string = this.colorStyle === 'monochrome' ? '' : wp.primary;
    const onAccentHex: string = this.colorStyle === 'monochrome' ? '' : wp.onPrimary;
    const snapshot: LexiWidgetSnapshot = {
      running: this.isRunning,
      transitioning: this.isVpnTransitioning,
      mode: this.outboundMode,
      modeLabel: WidgetStateBridge.modeLabel(this.outboundMode, this.localeLang),
      statusLabel: WidgetStateBridge.statusLabel(this.isRunning, this.isVpnTransitioning, this.localeLang),
      nodeName: nodeLabel,
      profileName: profLabel,
      trafficText: trafficText,
      localeLang: this.localeLang,
      accentHex: accentHex,
      onAccentHex: onAccentHex,
      updatedAt: Date.now()
    };
    const coreSignature: string =
      `${snapshot.running}|${snapshot.transitioning}|${snapshot.mode}|${snapshot.nodeName}|${snapshot.profileName}|${snapshot.localeLang}|${snapshot.accentHex}`;
    const now: number = Date.now();
    const shouldPush: boolean = forcePush ||
      coreSignature !== this.lastWidgetSignature ||
      (this.isRunning && now - this.lastWidgetTrafficPushAt >= 8000);
    if (!shouldPush) {
      return;
    }
    this.lastWidgetSignature = coreSignature;
    this.lastWidgetTrafficPushAt = now;
    WidgetStateBridge.writeSnapshot(filesDir, snapshot);
    WidgetStateBridge.pushAllForms(filesDir, snapshot).catch((): void => {});
  }

  async awaitStartupReadyAsync(maxWaitMs: number = 320): Promise<void> {
    // The timeout limits the optional session probe. Profile data is required
    // before consuming a widget action, shortcut, import or automatic refresh.
    if (this.startupTask) { await this.startupTask; }
    let waitTimerId: number = -1;
    try {
      await Promise.race<void>([
        this.restoreExistingVpnSessionAsync(),
        new Promise<void>((resolve: () => void): void => {
          waitTimerId = setTimeout((): void => {
            waitTimerId = -1;
            resolve();
          }, Math.max(0, maxWaitMs));
        })
      ]);
    } finally {
      if (waitTimerId !== -1) {
        clearTimeout(waitTimerId);
      }
    }
  }

  private removeLegacySample(): boolean {
    const id: string = 'prof_default_sample';
    const sample: ProfileSubscriptionModel | undefined = this.profiles.find(
      (p: ProfileSubscriptionModel): boolean => p.id === id);
    if (!sample || sample.sourceType !== 'custom' || sample.url !== '' || sample.proxiesCount !== 0 ||
      (sample.label !== '示例配置' && sample.label !== 'Sample Profile') ||
      (sample.lastUpdatedText !== '默认内置' && sample.lastUpdatedText !== 'Built-in')) {
      return false;
    }
    // Match the original YAML even when a backup has stale node counts or edit metadata.
    const yaml: string = sample.yamlContent;
    if (typeof yaml !== 'string' || yaml.length !== 634) { return false; }
    let checksum: number = 0;
    for (let i: number = 0; i < yaml.length; i++) {
      checksum = (checksum * 31 + yaml.charCodeAt(i)) >>> 0;
    }
    if (checksum !== 72426573) { return false; }
    this.profiles = this.profiles.filter((p: ProfileSubscriptionModel): boolean => p !== sample);
    this.chains = this.chains.filter((draft: LexiProxyChainDraft): boolean => draft.profileId !== id);
    this.selections = this.selections.filter((selection: LexiSavedProxySelection): boolean => selection.profileId !== id);
    if (this.currentProfileId === id) {
      this.currentProfileId = this.profiles.length > 0 ? this.profiles[0].id : '';
    }
    return true;
  }

  initialize(filesDir: string, deferLargeProfiles: boolean = false): void {
    this.startupRevision++;
    this.startupTask = null;
    this.coreHomeDir = filesDir + '/clash';
    this.localUsage.open(filesDir, Date.now());
    this.core.initCore(this.coreHomeDir);
    this.vpnManager.setFilesDir(filesDir);
    this.vpnManager.enableBackgroundWatchdog();
    const raw: string = this.repository.initialize(filesDir, VpnRuntimeManager.BUNDLE_NAME);
    if (raw.length === 0) {
      this.adoptWidgetPendingMode();
      this.syncWidgetSnapshot(true);
      this.refreshIntranetIpAsync();
      return;
    }
    try {
      const saved: LexiPersistedState = JSON.parse(raw) as LexiPersistedState;
      if (saved.version !== 1 || !Array.isArray(saved.profiles)) { throw new Error('本地配置版本不受支持'); }
      this.profiles = saved.profiles;
      this.currentProfileId = saved.currentProfileId;
      this.chains = saved.chains ?? [];
      this.selections = saved.selections ?? [];
      const removedSample: boolean = this.removeLegacySample();
      this.localeLang = saved.localeLang;
      this.themeMode = saved.themeMode;
      this.seedColorId = saved.seedColorId;
      this.colorStyle = saved.colorStyle;
      this.pureBlack = saved.pureBlack;
      this.liquidGlass = saved.liquidGlass;
      this.navBarStyle = saved.navBarStyle;
      this.dashboardWidgets = saved.dashboardWidgets;
      this.outboundMode = saved.outboundMode;
      this.proxiesViewStyle = saved.proxiesViewStyle;
      this.proxiesSortKind = saved.proxiesSortKind;
      this.hideTimeoutProxies = saved.hideTimeoutProxies;
      this.testUrl = saved.testUrl;
      this.overrideRules = saved.overrideRules ?? [];
      this.favoriteNodeNames = Array.isArray(saved.favoriteNodeNames)
        ? saved.favoriteNodeNames.filter((n: string): boolean => typeof n === 'string' && n.trim().length > 0)
        : [];
      this.webdavUrl = typeof saved.webdavUrl === 'string' ? saved.webdavUrl : '';
      this.webdavUser = typeof saved.webdavUser === 'string' ? saved.webdavUser : '';
      this.webdavRemoteDir = typeof saved.webdavRemoteDir === 'string' && saved.webdavRemoteDir.trim().length > 0
        ? saved.webdavRemoteDir.trim() : 'Yueying';
      this.webdavUseProxy = saved.webdavUseProxy === true;
      this.loadPrivateWebdavPassword();
      this.accessControlEnabled = saved.accessControlEnabled === true;
      this.accessControlMode = saved.accessControlMode === 'whitelist' ? 'whitelist' : 'blacklist';
      this.appAccessList = AppAccessControl.restoreEntries(saved.appAccessList);
      const tunSettings: LexiTunSettings = saved.tunSettings ?? TunConfig.defaults();
      if (TunConfig.validationError(tunSettings).length > 0) { throw new Error('保存的 TUN 配置无效'); }
      this.tunStack = tunSettings.stack;
      this.tunMtu = tunSettings.mtu;
      if (saved.networkSettings !== undefined) {
        const settings: LexiRuntimePolicy = saved.networkSettings;
        this.ipv6Enabled = settings.ipv6;
        this.blockStun = settings.blockStun;
        this.snifferEnabled = settings.sniffer;
        this.forceDnsMapping = settings.forceDnsMapping;
        this.parsePureIp = settings.parsePureIp;
        this.dnsEnhancedMode = settings.enhancedMode;
        this.dnsNameserver = settings.nameservers.join(', ');
        this.dnsFallback = settings.fallback.join(', ');
        if (typeof settings.unifiedDelay === 'boolean') { this.unifiedDelay = settings.unifiedDelay; }
        if (typeof settings.tcpConcurrent === 'boolean') { this.tcpConcurrent = settings.tcpConcurrent; }
      }
      this.autoRun = saved.autoRun ?? false;
      if (typeof saved.unifiedDelay === 'boolean') { this.unifiedDelay = saved.unifiedDelay; }
      if (typeof saved.tcpConcurrent === 'boolean') { this.tcpConcurrent = saved.tcpConcurrent; }
      if (typeof saved.autoCloseConnections === 'boolean') { this.autoCloseConnections = saved.autoCloseConnections; }
      this.chainWarningAcknowledged = saved.chainWarningAcknowledged ?? false;
      const texts: string[] = [];
      for (const item of this.profiles) {
        item.isUpdating = false;
        this.validateProfileHints(item);
        texts.push(item.yamlContent);
      }
      const profile: ProfileSubscriptionModel | null = this.getCurrentProfile();
      if (profile !== null) { this.currentProfileId = profile.id; }
      // Adopting the widget mode may persist immediately. Restore all saved
      // settings first so a cold start cannot replace them with defaults.
      this.adoptWidgetPendingMode();
      const snapshot: StartupSnapshot = {
        revision: this.startupRevision, profiles: this.profiles.slice(), texts: texts,
        active: profile === null ? -1 : this.profiles.indexOf(profile), removedSample: removedSample
      };
      if (deferLargeProfiles && ProfileStartup.large(texts)) {
        this.startupTask = this.loadStartupProfilesAsync(snapshot);
        return;
      }
      this.installStartupProfiles(snapshot, ProfileStartup.scan(texts, snapshot.active));
    } catch (error) {
      this.lastOperationError = '读取本地配置失败：' + (error as Error).message;
      this.appendLog('error', 'Storage', 'Load', this.lastOperationError);
    }
    this.continueStartup();
  }

  private async loadStartupProfilesAsync(snapshot: StartupSnapshot): Promise<void> {
    try {
      const result: StartupProfiles = await ProfileStartup.scanAsync(snapshot.texts, snapshot.active);
      if (snapshot.revision !== this.startupRevision) { return; }
      await this.installStartupProfiles(snapshot, result);
    } catch (_error) {
      if (snapshot.revision !== this.startupRevision) { return; }
      this.lastOperationError = this.localeLang === 'en_US' ? 'Unable to read saved profiles' : '读取本地配置失败';
      this.appendLog('error', 'Storage', 'Load', this.lastOperationError);
    } finally {
      if (snapshot.revision === this.startupRevision) {
        this.startupTask = null;
        this.continueStartup();
        this.notify(false);
      }
    }
  }

  private installStartupProfiles(snapshot: StartupSnapshot, result: StartupProfiles): Promise<void> | null {
    const active: ProfileSubscriptionModel | undefined = snapshot.profiles[snapshot.active];
    const apply: boolean = active !== undefined && active === this.getCurrentProfile() &&
      active.yamlContent === snapshot.texts[snapshot.active] && !active.isUpdating;
    let changed: boolean = snapshot.removedSample;
    if (result.repairs.length > 0) {
      const retained: Set<ProfileSubscriptionModel> = new Set<ProfileSubscriptionModel>(this.profiles);
      for (const repair of result.repairs) {
        const item: ProfileSubscriptionModel = snapshot.profiles[repair.index];
        if (!retained.has(item) || item.isUpdating || item.yamlContent !== snapshot.texts[repair.index]) { continue; }
        item.yamlContent = repair.yaml;
        if (repair.valid) {
          item.proxiesCount = repair.proxies;
          item.groupsCount = repair.groups;
          item.rulesCount = repair.rules;
        }
        changed = true;
      }
    }
    if (changed) { this.persistState(); }
    if (apply && active && result.active) {
      if (result.active.valid) {
        this.applyParsedProfileToRuntime(result.active);
      } else if (this.core.hasOfflineNativeProbes()) {
        return this.restoreSummaryFromNativeAsync(active);
      }
    }
    return null;
  }

  private continueStartup(): void {
    this.refreshIntranetIpAsync();
    if (this.autoRun && this.core.isReady() && this.profiles.length > 0) {
      this.restoreExistingVpnSessionAsync().then((): void => {
        if (this.autoRun && this.core.isReady() && this.profiles.length > 0 && !this.isRunning && !this.isVpnTransitioning) {
          this.toggleRunningAsync();
        }
      });
    } else {
      this.restoreExistingVpnSessionAsync();
    }
  }

  persistState(): void {
    if (this.persistenceTimer !== -1) { clearTimeout(this.persistenceTimer); this.persistenceTimer = -1; }
    this.repository.save(JSON.stringify(this.snapshot()));
    if (this.repository.errorMessage.length > 0) { this.lastOperationError = this.repository.errorMessage; }
  }

  private snapshot(portable: boolean = false): LexiPersistedState {
    return {
      tunSettings: this.getTunSettings(),
      accessControlEnabled: this.accessControlEnabled, accessControlMode: this.accessControlMode,
      appAccessList: this.appAccessList,
      networkSettings: this.networkPolicy(''),
      version: 1, profiles: this.profiles, currentProfileId: this.currentProfileId,
      chains: this.chains, selections: this.selections, localeLang: this.localeLang,
      themeMode: this.themeMode, seedColorId: this.seedColorId, colorStyle: this.colorStyle,
      pureBlack: this.pureBlack, liquidGlass: this.liquidGlass, navBarStyle: this.navBarStyle,
      dashboardWidgets: this.dashboardWidgets, outboundMode: this.outboundMode,
      proxiesViewStyle: this.proxiesViewStyle, proxiesSortKind: this.proxiesSortKind,
      hideTimeoutProxies: this.hideTimeoutProxies, testUrl: this.testUrl, overrideRules: this.overrideRules,
      favoriteNodeNames: this.favoriteNodeNames,
      webdavUrl: portable ? undefined : this.webdavUrl,
      webdavUser: portable ? undefined : this.webdavUser,
      webdavRemoteDir: portable ? undefined : this.webdavRemoteDir,
      webdavUseProxy: portable ? undefined : this.webdavUseProxy,
      autoRun: this.autoRun,
      unifiedDelay: this.unifiedDelay,
      tcpConcurrent: this.tcpConcurrent,
      autoCloseConnections: this.autoCloseConnections,
      chainWarningAcknowledged: this.chainWarningAcknowledged
    };
  }

  private buildPortablePersistedStateJson(): string {
    return JSON.stringify(this.snapshot(true));
  }

  private loadPrivateWebdavPassword(): void {
    const dir: string = this.vpnManager.getFilesDir();
    if (dir.length === 0) {
      return;
    }
    try {
      const credPath: string = `${dir}/webdav-creds.json`;
      if (!fs.accessSync(credPath)) {
        return;
      }
      const parsed: Record<string, Object> = JSON.parse(fs.readTextSync(credPath)) as Record<string, Object>;
      if (typeof parsed['password'] === 'string') {
        this.webdavPassword = String(parsed['password']);
      }
    } catch (_err) {
      // Ignore unreadable credentials file.
    }
  }

  saveWebdavSettings(url: string, username: string, password: string, remoteDir: string, useProxy: boolean): boolean {
    const account: string = username.trim();
    const folder: string = remoteDir.trim() || 'Yueying';
    const dir: string = this.vpnManager.getFilesDir();
    if (dir.length > 0) {
      try {
        writeTextAtomic(dir + '/webdav-creds.json', JSON.stringify({ password: password }), fs.OpenMode.WRITE_ONLY);
      } catch (_err) {
        this.lastOperationError = this.localeLang === 'en_US' ? 'Could not save WebDAV settings. Check free space.' :
          '无法保存 WebDAV 设置，请检查存储空间。';
        return false;
      }
    }
    if (url.trim() !== this.webdavUrl || account !== this.webdavUser || password !== this.webdavPassword ||
      folder !== this.webdavRemoteDir) {
      this.webdavBackups = [];
      this.webdavConnected = false;
    }
    this.webdavUrl = url.trim();
    this.webdavUser = account;
    this.webdavPassword = password;
    this.webdavRemoteDir = folder;
    this.webdavUseProxy = useProxy;
    this.notify();
    return true;
  }

  getWebdavConfig(): LexiWebdavConfig {
    return {
      url: this.webdavUrl,
      username: this.webdavUser,
      password: this.webdavPassword,
      remoteDir: this.webdavRemoteDir,
      useProxy: this.webdavUseProxy
    };
  }

  async exportBackupContentAsync(passphrase: string = '', appVersion: string = VERSION_NAME): Promise<string> {
    return await BackupSyncService.encodeBackup(this.buildPortablePersistedStateJson(), passphrase, appVersion);
  }

  private readBackupSettings(parsed: LexiPersistedState): void {
    const tunSettings: LexiTunSettings = parsed.tunSettings ?? TunConfig.defaults();
    this.profiles = parsed.profiles.map((p: ProfileSubscriptionModel): ProfileSubscriptionModel => {
      p.isUpdating = false;
      this.validateProfileHints(p);
      return p;
    });
    this.currentProfileId = typeof parsed.currentProfileId === 'string' ? parsed.currentProfileId : '';
    this.chains = Array.isArray(parsed.chains) ? parsed.chains : [];
    this.selections = Array.isArray(parsed.selections) ? parsed.selections : [];
    this.removeLegacySample();
    if (typeof parsed.localeLang === 'string' && parsed.localeLang.length > 0) { this.localeLang = parsed.localeLang; }
    if (parsed.themeMode) { this.themeMode = parsed.themeMode; }
    if (typeof parsed.seedColorId === 'string' && parsed.seedColorId.length > 0) { this.seedColorId = parsed.seedColorId; }
    if (parsed.colorStyle) { this.colorStyle = parsed.colorStyle; }
    if (typeof parsed.pureBlack === 'boolean') { this.pureBlack = parsed.pureBlack; }
    if (typeof parsed.liquidGlass === 'boolean') { this.liquidGlass = parsed.liquidGlass; }
    if (parsed.navBarStyle) { this.navBarStyle = parsed.navBarStyle; }
    if (Array.isArray(parsed.dashboardWidgets) && parsed.dashboardWidgets.length > 0) {
      this.dashboardWidgets = parsed.dashboardWidgets;
    }
    if (parsed.outboundMode) { this.outboundMode = parsed.outboundMode; }
    if (parsed.proxiesViewStyle) { this.proxiesViewStyle = parsed.proxiesViewStyle; }
    if (parsed.proxiesSortKind) { this.proxiesSortKind = parsed.proxiesSortKind; }
    if (typeof parsed.hideTimeoutProxies === 'boolean') { this.hideTimeoutProxies = parsed.hideTimeoutProxies; }
    if (typeof parsed.testUrl === 'string' && parsed.testUrl.length > 0) { this.testUrl = parsed.testUrl; }
    this.overrideRules = Array.isArray(parsed.overrideRules) ? parsed.overrideRules : [];
    this.favoriteNodeNames = Array.isArray(parsed.favoriteNodeNames)
      ? parsed.favoriteNodeNames.filter((n: string): boolean => typeof n === 'string' && n.trim().length > 0)
      : [];
    this.accessControlEnabled = parsed.accessControlEnabled === true;
    this.accessControlMode = parsed.accessControlMode === 'whitelist' ? 'whitelist' : 'blacklist';
    this.appAccessList = AppAccessControl.restoreEntries(parsed.appAccessList);
    this.tunStack = tunSettings.stack;
    this.tunMtu = tunSettings.mtu;
    if (parsed.networkSettings !== undefined) {
      const settings: LexiRuntimePolicy = parsed.networkSettings;
      this.ipv6Enabled = settings.ipv6;
      this.blockStun = settings.blockStun;
      this.snifferEnabled = settings.sniffer;
      this.forceDnsMapping = settings.forceDnsMapping;
      this.parsePureIp = settings.parsePureIp;
      this.dnsEnhancedMode = settings.enhancedMode;
      this.dnsNameserver = settings.nameservers.join(', ');
      this.dnsFallback = settings.fallback.join(', ');
      if (typeof settings.unifiedDelay === 'boolean') { this.unifiedDelay = settings.unifiedDelay; }
      if (typeof settings.tcpConcurrent === 'boolean') { this.tcpConcurrent = settings.tcpConcurrent; }
    }
    this.autoRun = parsed.autoRun === true;
    if (typeof parsed.unifiedDelay === 'boolean') { this.unifiedDelay = parsed.unifiedDelay; }
    if (typeof parsed.tcpConcurrent === 'boolean') { this.tcpConcurrent = parsed.tcpConcurrent; }
    if (typeof parsed.autoCloseConnections === 'boolean') { this.autoCloseConnections = parsed.autoCloseConnections; }
    this.chainWarningAcknowledged = parsed.chainWarningAcknowledged === true;
  }

  private restoring: boolean = false;
  private restoreGeneration: number = 0;

  async previewBackupAsync(raw: string, passphrase: string = ''): Promise<BackupReview> {
    const en: boolean = this.localeLang === 'en_US';
    try {
      const decoded: LexiBackupDecodeResult = await BackupSyncService.decodeBackup(raw, passphrase);
      if (!decoded.ok) {
        const message: string = decoded.needsPassphrase ? 'Enter the backup passphrase.' :
          (decoded.encrypted ? 'Cannot open the backup. Check the passphrase and file.' : 'Unrecognized backup file.');
        return BackupPlan.unavailable(en ? message : decoded.errorMessage);
      }
      const incoming: LexiPersistedState = JSON.parse(decoded.stateJson) as LexiPersistedState;
      const error: string = BackupPlan.prepare(incoming, en);
      if (error) { return BackupPlan.unavailable(error); }
      const draft: AppStateStore = new AppStateStore(false);
      // Old backups omit some interface preferences. Inherit their current values
      // without handing the draft any of the current mutable profile objects.
      const defaults: LexiPersistedState = this.snapshot();
      defaults.profiles = [];
      draft.readBackupSettings(defaults);
      draft.readBackupSettings(incoming);
      const current: LexiPersistedState = this.snapshot();
      const report: BackupReport = BackupPlan.report(draft.snapshot(), current, decoded);
      return this.createBackupReview(draft, report, JSON.stringify(current), en);
    } catch (_error) {
      return BackupPlan.unavailable(en ? 'Cannot read the backup data.' : '备份内容无法解析，请检查文件。');
    }
  }

  async restoreBackupContentAsync(rawContent: string, passphrase: string = ''): Promise<string> {
    const review: BackupReview = await this.previewBackupAsync(rawContent, passphrase);
    return review.error || await review.apply('replace', []);
  }

  private createBackupReview(candidate: AppStateStore, report: BackupReport, baseline: string, en: boolean): BackupReview {
    let pending: AppStateStore | null = candidate;
    const generation: number = this.restoreGeneration;
    const stale: string = en ? 'The data changed. Open the backup again.' : '本机数据已变更，请重新打开备份。';
    const unchanged = (): boolean => generation === this.restoreGeneration && JSON.stringify(this.snapshot()) === baseline;
    return {
      report: report, error: '',
      discard: (): void => { pending = null; baseline = ''; },
      apply: async (mode: RestoreMode, selected: number[]): Promise<string> => {
        if (pending === null || this.restoring || !unchanged()) { return stale; }
        if (this.routeBusy) {
          return en ? 'Please wait until the connection is stable.' : '连接状态切换中，请稍后再试。';
        }
        const draft: AppStateStore = pending;
        pending = null;
        this.restoring = true;
        try {
          if (mode !== 'copy' && mode !== 'replace') { return stale; }
          return await this.commitBackup(draft, mode, selected.slice(), unchanged, stale, en);
        } catch (_error) {
          return en ? 'Restore failed. Check the file and available space.' : '恢复失败，请检查备份内容和可用空间。';
        } finally {
          baseline = '';
          this.restoring = false;
        }
      }
    };
  }

  private async commitBackup(draft: AppStateStore, mode: RestoreMode, selected: number[],
    unchanged: () => boolean, stale: string, en: boolean): Promise<string> {
    const replace: boolean = mode === 'replace';
    const live: boolean = this.isRunning;
    const managed: boolean = this.hasManagedRuntime();
    const sessionId: string = managed ? this.vpnManager.getRuntimeStatus().sessionId : '';
    const sameSession = (): boolean => !this.routeBusy &&
      live === this.isRunning && managed === this.hasManagedRuntime() &&
      (!managed || this.vpnManager.getRuntimeStatus().sessionId === sessionId);
    const local: LexiPersistedState = this.snapshot();
    if (!replace && !BackupPlan.appendCopies(local, draft.snapshot(), selected, en)) {
      return en ? 'Select at least one valid profile.' : '请至少选择一份有效配置。';
    }
    const target: ProfileSubscriptionModel[] = replace ? draft.profiles : local.profiles.slice(this.profiles.length);
    if (replace && !target.length && live) {
      return en ? 'An empty backup has no active profile. Disconnect before replacing all data.' :
        '空备份没有可供运行的配置，请断开连接后再整份恢复。';
    }
    let active: ParsedYamlSummary | null = null;
    for (let i: number = 0; i < target.length; i++) {
      const p: ProfileSubscriptionModel = target[i];
      let parsed: ParsedYamlSummary | null = await ProfileAnalysis.parse(p.yamlContent);
      if (!parsed.valid) { parsed = await this.parseWithNativeFallback(p.yamlContent); }
      if (!parsed || !parsed.valid) {
        return en ? 'Cannot parse selected profile ' + (i + 1) : '无法解析所选的第 ' + (i + 1) + ' 份配置';
      }
      p.proxiesCount = parsed.proxiesCount;
      p.groupsCount = parsed.groupsCount;
      p.rulesCount = parsed.rulesCount;
      if (p.id === (replace ? draft.currentProfileId : local.currentProfileId)) { active = parsed; }
    }
    if (!unchanged() || !sameSession()) { return stale; }
    if (replace && active !== null) { draft.mixedPort = active.mixedPort; }
    const next: LexiPersistedState = replace ? draft.snapshot() : local;
    if (!replace && active && next.networkSettings) { next.networkSettings.mixedPort = active.mixedPort; }
    // Remote storage accounts and private credentials belong to the destination device.
    next.webdavUrl = this.webdavUrl;
    next.webdavUser = this.webdavUser;
    next.webdavUseProxy = this.webdavUseProxy;
    next.webdavRemoteDir = this.webdavRemoteDir;
    const staged: StagedState = this.repository.stageRestore(JSON.stringify(next));
    let reloaded: boolean = false;
    try {
      if (live && replace) {
        const error: string = await this.loadRestoreCandidate(draft, (): boolean => sameSession() && unchanged(), en);
        if (error) { return error; }
        reloaded = true;
      }
      if (!unchanged() || !sameSession()) {
        if (reloaded && sameSession()) { await this.reapplyPreviousRuntime(); }
        return stale;
      }
      try { staged.commit(); }
      catch (_error) {
        if (reloaded) { await this.reapplyPreviousRuntime(); }
        return en ? 'Cannot replace the local state file.' : '无法替换本地配置文件，已保留原文件。';
      }
    } finally {
      staged.discard();
    }
    if (replace) {
      this.delayTests.reset(true);
      this.subscriptionUpdates.clear();
      this.profileVersions.clear();
      this.readBackupSettings(next);
      this.resetLiveConnections();
      if (!live) { this.chainConnected = false; this.connectedChainNames = []; this.connectedChainGroup = ''; }
    } else {
      this.profiles = next.profiles;
      this.currentProfileId = next.currentProfileId;
      this.chains = next.chains;
      this.selections = next.selections;
      this.overrideRules = next.overrideRules;
    }
    if (active !== null) {
      this.applyParsedProfileToRuntime(active);
    } else if (!this.profiles.length) {
      this.invalidateLiveConfig();
      this.nodeIndex.clear();
      this.indexedNodes = null;
      this.proxyNodes = [];
      this.proxyGroups = [];
      this.currentGroupId = '';
    }
    this.quickNodes = new QuickNodes();
    this.restoreGeneration++;
    this.appendLog('info', 'Backup', replace ? 'Restore' : 'Import', String(target.length) + ' profiles');
    this.notify(false);
    return '';
  }

  private async reapplyPreviousRuntime(): Promise<void> {
    if (this.hasManagedRuntime()) { await this.restartVpnAfterConfigChangeAsync(false); return; }
    const profile: ProfileSubscriptionModel | null = this.getCurrentProfile();
    if (profile) { this.lastOperationError = this.setupRuntimeYaml(profile.yamlContent); }
  }

  private async loadRestoreCandidate(draft: AppStateStore, current: () => boolean, en: boolean): Promise<string> {
    const failed: string = en ? 'The core did not accept the restored profile.' : '内核未接受备份配置，本机配置未替换。';
    const profile: ProfileSubscriptionModel | null = draft.getCurrentProfile();
    if (!profile) { return failed; }
    const managed: boolean = this.hasManagedRuntime();
    try {
      if (managed && !await this.vpnManager.isSessionHealthy()) { return failed; }
      if (!current()) { return en ? 'Connection or profile changed.' : '连接或配置已变更。'; }
      let group: string = '';
      let exit: string = '';
      if (this.chainConnected) {
        draft.chainConnected = true;
        draft.connectedChainNames = this.connectedChainNames.slice();
        draft.connectedChainGroup = this.connectedChainGroup;
        group = this.connectedChainGroup;
        exit = this.connectedChainNames[this.connectedChainNames.length - 1] ?? '';
      }
      let yaml: string = draft.runtimeYaml(profile.yamlContent, exit, draft.mixedPort, profile.id, undefined, group);
      if (this.chainConnected) {
        const compiled: LexiChainBuildResult = ProxyChainConfig.build(yaml, draft.connectedChainNames);
        const selectable: boolean = group === 'GLOBAL' || YamlProfileParser.parseYaml(profile.yamlContent).parsedGroups.some(
          (g: ProxyGroupItem): boolean => g.name === group && g.groupType === 'Selector' && g.nodeNames.includes(exit));
        if (!exit || !selectable || compiled.errorMessage || !compiled.yamlContent || draft.outboundMode !== this.outboundMode) {
          return en ? 'The active chain is incompatible with this backup.' : '备份与当前代理链不兼容，未替换配置。';
        }
        yaml = compiled.yamlContent;
      }
      const choices: Record<string, string> = draft.buildSelectedMap(yaml, profile.id, true);
      if (group) { choices[group] = exit; }
      if (managed) {
        await this.vpnManager.reloadRuntimeConfig(yaml, choices, draft.outboundMode, group, exit);
        return '';
      }
      if (this.core.execute(CoreMethodNames.CONFIG_VALIDATE, JSON.stringify({ yaml: yaml }))) { return failed; }
      const config: LexiRuntimeConfiguration = { yaml: yaml, selectedMap: choices, testUrl: draft.testUrl };
      return this.core.execute(CoreMethodNames.CONFIG_SETUP, JSON.stringify(config)) ? failed : '';
    } catch (_error) { return failed; }
  }

  async testWebdavConnectionAsync(): Promise<string> {
    const proxyPort: number = this.isRunning ? this.mixedPort : 0;
    const err: string = await BackupSyncService.testWebdavConnection(this.getWebdavConfig(), proxyPort);
    this.webdavConnected = err.length === 0;
    if (this.webdavConnected) {
      try {
        this.webdavBackups = await BackupSyncService.listWebdavBackups(this.getWebdavConfig(), proxyPort);
      } catch (_listErr) {
        this.webdavBackups = [];
      }
    }
    this.notify(false);
    return err;
  }

  async listWebdavBackupsAsync(): Promise<string[]> {
    const proxyPort: number = this.isRunning ? this.mixedPort : 0;
    const list: string[] = await BackupSyncService.listWebdavBackups(this.getWebdavConfig(), proxyPort);
    this.webdavBackups = list;
    this.webdavConnected = true;
    this.notify(false);
    return list;
  }

  async uploadBackupToWebdavAsync(passphrase: string = '', appVersion: string = VERSION_NAME): Promise<string> {
    try {
      const content: string = await this.exportBackupContentAsync(passphrase, appVersion);
      const fileName: string = BackupSyncService.buildBackupFileName(passphrase.trim().length > 0);
      const proxyPort: number = this.isRunning ? this.mixedPort : 0;
      const err: string = await BackupSyncService.uploadWebdavBackup(this.getWebdavConfig(), fileName, content, proxyPort);
      if (err.length === 0) {
        this.webdavConnected = true;
        try {
          this.webdavBackups = await BackupSyncService.listWebdavBackups(this.getWebdavConfig(), proxyPort);
        } catch (_listErr) {}
        this.notify(false);
      }
      return err;
    } catch (err) {
      return err instanceof Error ? err.message : String(err);
    }
  }

  async previewBackupFromWebdavAsync(fileName: string, passphrase: string = ''): Promise<BackupReview> {
    const en: boolean = this.localeLang === 'en_US';
    if (fileName.trim().length === 0) {
      return BackupPlan.unavailable(en ? 'Select a backup file.' : '请先选择要恢复的云端备份文件');
    }
    try {
      const proxyPort: number = this.isRunning ? this.mixedPort : 0;
      const content: string = await BackupSyncService.downloadWebdavBackup(this.getWebdavConfig(), fileName, proxyPort);
      return await this.previewBackupAsync(content, passphrase);
    } catch (_error) {
      return BackupPlan.unavailable(en ? 'Could not download the backup.' : '下载备份失败，请检查云端文件和网络。');
    }
  }

  async restoreBackupFromWebdavAsync(fileName: string, passphrase: string = ''): Promise<string> {
    const review: BackupReview = await this.previewBackupFromWebdavAsync(fileName, passphrase);
    return review.error || await review.apply('replace', []);
  }

  static getInstance(): AppStateStore {
    if (AppStateStore.instance === null) {
      AppStateStore.instance = new AppStateStore();
    }
    return AppStateStore.instance;
  }

  subscribe(listener: StateChangeListener): void {
    if (!this.listeners.includes(listener)) {
      this.listeners.push(listener);
    }
  }

  unsubscribe(listener: StateChangeListener): void {
    const idx: number = this.listeners.indexOf(listener);
    if (idx >= 0) {
      this.listeners.splice(idx, 1);
    }
  }

  subscribeLiveStats(listener: StateChangeListener): void {
    if (!this.liveStatsListeners.includes(listener)) {
      this.liveStatsListeners.push(listener);
    }
  }

  unsubscribeLiveStats(listener: StateChangeListener): void {
    const idx: number = this.liveStatsListeners.indexOf(listener);
    if (idx >= 0) {
      this.liveStatsListeners.splice(idx, 1);
    }
  }

  private notifyLiveStats(): void {
    this.syncWidgetSnapshot(false);
    for (let i: number = 0; i < this.liveStatsListeners.length; i++) {
      this.liveStatsListeners[i]();
    }
  }

  notify(persist: boolean = true): void {
    if (persist && this.persistenceTimer === -1) {
      this.persistenceTimer = setTimeout((): void => { this.persistenceTimer = -1; this.persistState(); }, 250);
    }
    this.syncWidgetSnapshot(false);
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i]();
    }
    for (let i = 0; i < this.liveStatsListeners.length; i++) {
      this.liveStatsListeners[i]();
    }
  }

  hasProfiles(): boolean {
    return this.profiles.length > 0;
  }

  getRuntimeUnavailableReason(): string { return this.core.getUnavailableReason(); }

  private networkPolicy(dnsProxy: string, profileId: string = this.currentProfileId, plan?: OverridePlan): LexiRuntimePolicy {
    const rules: string[] = OverrideRules.lines(plan?.items ?? this.overrideRules, profileId);
    return {
      mixedPort: this.mixedPort, version: 1, mode: this.outboundMode, dnsProxy: dnsProxy, ipv6: this.ipv6Enabled,
      blockStun: plan?.blockStun ?? this.blockStun, sniffer: this.snifferEnabled, forceDnsMapping: this.forceDnsMapping,
      parsePureIp: this.parsePureIp, enhancedMode: this.dnsEnhancedMode,
      nameservers: RuntimeConfig.servers(this.dnsNameserver), fallback: RuntimeConfig.servers(this.dnsFallback), rules: rules,
      selections: {},
      unifiedDelay: this.unifiedDelay,
      tcpConcurrent: this.tcpConcurrent
    };
  }

  setTestUrl(rawUrl: string): boolean {
    const trimmed: string = rawUrl.trim();
    if (!/^https?:\/\/[^\s/$.?#].[^\s]*$/i.test(trimmed)) {
      return false;
    }
    if (this.testUrl !== trimmed) {
      this.testUrl = trimmed;
      this.notify();
    }
    return true;
  }

  resetTestUrl(): string {
    if (this.testUrl !== AppStateStore.DEFAULT_TEST_URL) {
      this.testUrl = AppStateStore.DEFAULT_TEST_URL;
      this.notify();
    }
    return this.testUrl;
  }

  private resolveGroupTestUrl(grp: ProxyGroupItem): string {
    const custom: string = this.testUrl.trim();
    if (custom.length > 0 && custom !== AppStateStore.DEFAULT_TEST_URL) {
      return custom;
    }
    return grp.testUrl && grp.testUrl.trim().length > 0
      ? grp.testUrl.trim()
      : (custom.length > 0 ? custom : AppStateStore.DEFAULT_TEST_URL);
  }

  applyNetworkSettings(): void {
    this.invalidateLiveConfig();
    this.notify();
    if (this.isRunning && this.hasManagedRuntime()) {
      this.restartVpnAfterConfigChangeAsync().catch((error: Error): void => {
        this.lastOperationError = error.message;
        this.notify(false);
      });
    }
  }

  private runtimeYaml(yaml: string, dnsProxy: string = '', candidatePort?: number,
    profileId: string = this.currentProfileId, plan?: OverridePlan, chainGroup: string = ''): string {
    const source: RuntimeProfile = RuntimeConfig.source(yaml);
    const policy: LexiRuntimePolicy = this.runtimePolicy(source.parsed, profileId, dnsProxy, chainGroup, candidatePort, plan);
    return RuntimeConfig.attach(source.yaml, policy);
  }

  private runtimePolicy(parsed: ParsedYamlSummary, profileId: string, dnsProxy: string, chainGroup: string,
    candidatePort?: number, plan?: OverridePlan): LexiRuntimePolicy {
    const selected: Record<string, string> = this.selectFromSummary(parsed, profileId, candidatePort !== undefined);
    const target: string = dnsProxy || this.resolvePreferredGlobalTarget(parsed, selected,
      profileId !== this.currentProfileId, this.outboundMode, profileId);
    if (dnsProxy.length > 0) {
      selected[chainGroup || (this.outboundMode === 'global' ? 'GLOBAL' : this.getProxyChainDraft().targetGroup)] = dnsProxy;
    }
    const policy: LexiRuntimePolicy = this.networkPolicy(target, profileId, plan);
    if (candidatePort !== undefined) { policy.mixedPort = candidatePort; }
    policy.selections = selected;
    return policy;
  }

  private buildVpnRuntimeYaml(yaml: string, candidatePort?: number, plan?: OverridePlan): string {
    const group: string = this.chainConnected ? this.connectedChainGroup : '';
    const exit: string = this.chainConnected ? (this.connectedChainNames[this.connectedChainNames.length - 1] ?? '') : '';
    return this.runtimeYaml(yaml, exit, candidatePort, this.currentProfileId, plan, group);
  }

  // A draft can be incomplete or target another group while the active tunnel is
  // carrying traffic. Only an explicit first connection may consume that draft.
  private prepareTunnel(profile: ProfileSubscriptionModel, firstConnection: boolean): TunnelPlan {
    const chained: boolean = this.chainConnected || firstConnection;
    const names: string[] = firstConnection ? this.getProxyChainDraft().nodeNames : this.connectedChainNames;
    const group: string = chained ? ((!firstConnection && this.connectedChainGroup) ||
      (this.outboundMode === 'global' ? 'GLOBAL' : this.getProxyChainDraft().targetGroup)) : '';
    const exit: string = chained ? (names[names.length - 1] ?? '') : '';
    const source: RuntimeProfile = RuntimeConfig.source(profile.yamlContent);
    const policy: LexiRuntimePolicy = this.runtimePolicy(source.parsed, profile.id, exit, group);
    let yaml: string = RuntimeConfig.attach(source.yaml, policy);
    if (chained) {
      const selectable: boolean = group === 'GLOBAL' || source.parsed.parsedGroups.some(
        (g: ProxyGroupItem): boolean => g.name === group && g.groupType === 'Selector' && g.nodeNames.includes(exit));
      const compiled: LexiChainBuildResult = ProxyChainConfig.build(yaml, names);
      if (!group || !exit || names.length < 2 || !selectable || compiled.errorMessage || !compiled.yamlContent) {
        throw new Error(this.localeLang === 'en_US' ? 'The active chain is unavailable. Check its group and nodes.' :
          '当前代理链不可用，请检查节点和策略组。');
      }
      yaml = compiled.yamlContent;
    }
    // Applying dialer-proxy never changes group membership. Hand both layers
    // the same selection snapshot instead of parsing the generated YAML again.
    return { yaml: yaml, selected: policy.selections, group: group, exit: exit };
  }

  private setupRuntimeYaml(yaml: string, profileId: string = this.currentProfileId, plan?: OverridePlan): string {
    const selected: Record<string, string> = {};
    const parsed: ParsedYamlSummary = YamlProfileParser.parseYaml(yaml);
    for (let i: number = 0; i < parsed.parsedGroups.length; i++) {
      const group: ProxyGroupItem = parsed.parsedGroups[i];
      if (group.nodeNames.length === 0) { continue; }
      const saved: LexiSavedProxySelection | undefined = this.selections.find((entry: LexiSavedProxySelection): boolean =>
        entry.profileId === profileId && entry.groupName === group.name && group.nodeNames.includes(entry.nodeName));
      selected[group.name] = saved?.nodeName ?? group.selectedName;
    }
    const global: LexiSavedProxySelection | undefined = this.selections.find((entry: LexiSavedProxySelection): boolean =>
      entry.profileId === profileId && entry.groupName === 'GLOBAL');
    if (global !== undefined && (global.nodeName === 'DIRECT' || parsed.parsedNodes.some((node: ProxyNodeItem): boolean => node.name === global.nodeName))) {
      selected['GLOBAL'] = global.nodeName;
    }
    if (!selected['GLOBAL'] || (this.outboundMode === 'global' && selected['GLOBAL'] === 'DIRECT')) {
      const globalTarget: string = this.resolvePreferredGlobalTarget(parsed, selected,
        profileId !== this.currentProfileId, this.outboundMode, profileId);
      if (globalTarget.length > 0) {
        selected['GLOBAL'] = globalTarget;
      }
    }
    const args: LexiRuntimeConfiguration = { yaml: this.runtimeYaml(yaml, '', undefined, profileId, plan), selectedMap: selected, testUrl: this.testUrl };
    return this.core.execute(CoreMethodNames.CONFIG_SETUP, JSON.stringify(args));
  }

  private resolveGroupLeafFromList(
    startName: string,
    groups: ProxyGroupItem[],
    selectionsMap?: Record<string, string>,
    depth: number = 0
  ): string {
    if (depth > 8 || startName.length === 0) {
      return '';
    }
    const grp: ProxyGroupItem | undefined = groups.find((candidate: ProxyGroupItem): boolean => candidate.name === startName);
    if (grp === undefined) {
      return startName;
    }
    const picked: string = selectionsMap && selectionsMap[grp.name] ? selectionsMap[grp.name] : grp.selectedName;
    if (picked.length === 0) {
      return '';
    }
    return this.resolveGroupLeafFromList(picked, groups, selectionsMap, depth + 1);
  }

  private resolvePreferredGlobalTarget(parsed?: ParsedYamlSummary, selectionsMap?: Record<string, string>,
    leavingChain: boolean = false, mode: OutboundModeType = this.outboundMode,
    profileId: string = this.currentProfileId): string {
    if (!leavingChain && this.chainConnected && this.connectedChainGroup === 'GLOBAL' && this.connectedChainNames.length > 0) {
      return this.connectedChainNames[this.connectedChainNames.length - 1];
    }
    const groups: ProxyGroupItem[] = parsed ? parsed.parsedGroups : this.proxyGroups;
    const nodes: ProxyNodeItem[] = parsed ? parsed.parsedNodes : this.proxyNodes;
    const isRealNode = (name: string): boolean =>
      name.length > 0 &&
        name !== 'DIRECT' &&
        name !== 'REJECT' &&
        nodes.some((n: ProxyNodeItem): boolean => n.name === name && n.port > 0 && n.providerName !== 'Group');

    // A global selection may come from a secondary group. Keep a confirmed
    // exit in both the restart map and DNS policy while the node still exists.
    if (mode === 'global' && selectionsMap && isRealNode(selectionsMap['GLOBAL'] ?? '')) {
      return selectionsMap['GLOBAL'];
    }
    if (!parsed && this.currentGroupId.length > 0) {
      const viewed: ProxyGroupItem | null = this.getGroupById(this.currentGroupId);
      if (viewed !== null && viewed.groupType === 'Selector') {
        const viewedLeaf: string = this.resolveGroupLeafFromList(viewed.name, groups, selectionsMap);
        if (isRealNode(viewedLeaf)) {
          return viewedLeaf;
        }
      }
    }
    for (let i: number = 0; i < groups.length; i++) {
      if (groups[i].groupType === 'Selector') {
        const leaf: string = this.resolveGroupLeafFromList(groups[i].name, groups, selectionsMap);
        if (isRealNode(leaf)) {
          return leaf;
        }
      }
    }
    const savedGlobal: LexiSavedProxySelection | undefined = this.selections.find(
      (entry: LexiSavedProxySelection): boolean => entry.profileId === profileId && entry.groupName === 'GLOBAL'
    );
    if (savedGlobal !== undefined && isRealNode(savedGlobal.nodeName)) {
      return savedGlobal.nodeName;
    }
    for (let i: number = 0; i < nodes.length; i++) {
      if (
        nodes[i].port > 0 &&
          nodes[i].providerName !== 'Group' &&
          nodes[i].name !== 'DIRECT' &&
          nodes[i].name !== 'REJECT' &&
          !/^(剩余流量|距离下次重置|套餐到期)/.test(nodes[i].name)
      ) {
        return nodes[i].name;
      }
    }
    for (let i: number = 0; i < nodes.length; i++) {
      if (nodes[i].port > 0 && nodes[i].providerName !== 'Group' && nodes[i].name !== 'DIRECT' && nodes[i].name !== 'REJECT') {
        return nodes[i].name;
      }
    }
    return '';
  }

  private buildSelectedMap(yaml: string, profileId: string = this.currentProfileId, candidateOnly: boolean = false): Record<string, string> {
    return this.selectFromSummary(YamlProfileParser.parseYaml(yaml), profileId, candidateOnly);
  }

  private selectFromSummary(parsed: ParsedYamlSummary, profileId: string, candidateOnly: boolean): Record<string, string> {
    const selected: Record<string, string> = {};
    for (let i: number = 0; i < parsed.parsedGroups.length; i++) {
      const group: ProxyGroupItem = parsed.parsedGroups[i];
      if (group.nodeNames.length === 0) { continue; }
      const saved: LexiSavedProxySelection | undefined = this.selections.find((entry: LexiSavedProxySelection): boolean =>
        entry.profileId === profileId && entry.groupName === group.name && group.nodeNames.includes(entry.nodeName));
      selected[group.name] = saved?.nodeName ?? group.selectedName;
    }
    for (let i: number = 0; !candidateOnly && i < this.proxyGroups.length; i++) {
      const g: ProxyGroupItem = this.proxyGroups[i];
      if (!selected[g.name] && g.selectedName.length > 0) {
        selected[g.name] = g.selectedName;
      }
    }
    const global: LexiSavedProxySelection | undefined = this.selections.find((entry: LexiSavedProxySelection): boolean =>
      entry.profileId === profileId && entry.groupName === 'GLOBAL');
    if (global !== undefined && (global.nodeName === 'DIRECT' || parsed.parsedNodes.some((node: ProxyNodeItem): boolean => node.name === global.nodeName) ||
      (!candidateOnly && this.proxyNodes.some((node: ProxyNodeItem): boolean => node.name === global.nodeName)))) {
      selected['GLOBAL'] = global.nodeName;
    }
    const changing: boolean = profileId !== this.currentProfileId;
    if (!selected['GLOBAL'] || (this.outboundMode === 'global' && (changing || !this.chainConnected))) {
      const fallbackGlobal: string = this.resolvePreferredGlobalTarget(parsed, selected, changing, this.outboundMode, profileId);
      if (fallbackGlobal.length > 0) {
        selected['GLOBAL'] = fallbackGlobal;
      }
    }
    return selected;
  }

  private async refreshIntranetIpAsync(): Promise<void> {
    const ip: string = await this.vpnManager.getLocalIntranetIp();
    if (ip !== this.intranetIp) {
      this.intranetIp = ip;
      this.notify(false);
    }
  }

  private restoreExistingVpnSessionAsync(): Promise<void> {
    if (this.restoreSessionTask !== null) {
      return this.restoreSessionTask;
    }
    const task: Promise<void> = this.doRestoreExistingVpnSessionAsync().finally((): void => {
      if (this.restoreSessionTask === task) {
        this.restoreSessionTask = null;
      }
    });
    this.restoreSessionTask = task;
    return task;
  }

  private async doRestoreExistingVpnSessionAsync(): Promise<void> {
    if (this.vpnManager.getFilesDir().length === 0) {
      return;
    }
    let healthy: boolean;
    try {
      healthy = await this.vpnManager.isSessionHealthy();
    } catch (error) {
      RuntimeDiagnostics.record(`Cannot verify VPN on resume: ${String(error)}`);
      return;
    }
    if (!healthy) {
      if (this.isRunning && this.hasManagedRuntime() && !this.isVpnTransitioning) {
        this.markVpnDisconnected('系统 VPN 连接已断开，请重新连接');
      }
      return;
    }
    this.isRunning = true;
    this.managedRuntime = true;
    this.vpnEnabled = true;
    this.coreStatus = 'connected';
    this.core.setVpnTunnelActive(true);
    this.core.setSystemTunFallbackAllowed(this.isSelfCoveredByVpn());
    this.core.setRuntimeProxyPort(this.mixedPort);
    const startedAt: number = this.vpnManager.getSessionStartedAt();
    this.runTimeSeconds = startedAt > 0 ? Math.max(0, Math.floor((Date.now() - startedAt) / 1000)) : 0;
    this.beginTrafficSession(this.vpnManager.getRuntimeStatus().sessionId, true);
    this.reportBackgroundError();
    this.appendLog('info', 'VPN', 'LexiVpnExtension', 'Reattached to running VPN session');
    this.notify(false);
    this.syncLiveRuntimeProxyPortAsync().then((): void => {
      this.refreshOutboundIp();
    }).catch((): void => {
      this.refreshOutboundIp();
    });
  }

  private async restoreSummaryFromNativeAsync(profile: ProfileSubscriptionModel): Promise<void> {
    const text: string = profile.yamlContent;
    const summary: ParsedYamlSummary | null = await this.parseWithNativeFallback(text);
    if (summary !== null && summary.valid && this.getCurrentProfile() === profile && profile.yamlContent === text) {
      this.applyParsedProfileToRuntime(summary);
      this.notify(false);
    }
  }

  private async parseWithNativeFallback(rawContent: string, existing?: ParsedYamlSummary): Promise<ParsedYamlSummary | null> {
    if (!this.core.hasOfflineNativeProbes()) {
      return null;
    }
    const previewRaw: string = await this.core.inspectProfileNative(rawContent);
    if (previewRaw.length === 0) {
      return null;
    }
    try {
      const parsedObj: Record<string, Object> = JSON.parse(previewRaw) as Record<string, Object>;
      if (typeof parsedObj['error'] === 'string' && String(parsedObj['error']).length > 0) {
        return null;
      }
      const rawEntries: Array<Record<string, Object>> = Array.isArray(parsedObj['entries'])
        ? (parsedObj['entries'] as Array<Record<string, Object>>)
        : [];
      const rawGroups: Array<Record<string, Object>> = Array.isArray(parsedObj['groups'])
        ? (parsedObj['groups'] as Array<Record<string, Object>>)
        : [];
      if (rawEntries.length === 0 && rawGroups.length === 0) {
        return null;
      }
      const nodes: ProxyNodeItem[] = [];
      for (let i: number = 0; i < rawEntries.length; i++) {
        const e: Record<string, Object> = rawEntries[i];
        const name: string = String(e['name'] ?? '');
        const kind: string = String(e['type'] ?? 'Proxy');
        if (name.length === 0 || name === 'DIRECT' || name === 'REJECT') {
          continue;
        }
        nodes.push({
          id: `node_${i}_${name}`,
          name: name,
          protocol: kind.length > 0 ? kind : 'Proxy',
          regionCode: YamlProfileParser.inferRegionFromName(name),
          server: 'mihomo',
          port: 443,
          udp: true,
          delayMs: Number(e['delay'] ?? 0),
          isTesting: false,
          providerName: 'Profile'
        });
      }
      const groups: ProxyGroupItem[] = [];
      for (let i: number = 0; i < rawGroups.length; i++) {
        const g: Record<string, Object> = rawGroups[i];
        const gName: string = String(g['name'] ?? '');
        const rawType: string = String(g['type'] ?? 'select').toLowerCase();
        const allMembers: string[] = Array.isArray(g['all'])
          ? (g['all'] as Object[]).map((item: Object): string => String(item))
          : [];
        if (gName.length === 0 || allMembers.length === 0) {
          continue;
        }
        const groupType: 'Selector' | 'URLTest' | 'Fallback' | 'LoadBalance' =
          rawType === 'urltest' || rawType === 'url-test' ? 'URLTest'
            : rawType === 'fallback' ? 'Fallback'
              : rawType === 'load-balance' || rawType === 'loadbalance' ? 'LoadBalance'
                : 'Selector';
        const nowName: string = String(g['now'] ?? '');
        const defaultPick: string = (nowName.length > 0 && allMembers.includes(nowName))
          ? nowName
          : YamlProfileParser.pickDefaultSelected(allMembers);
        groups.push({
          id: `grp_${i}_${gName}`,
          name: gName,
          groupType: groupType,
          iconText: gName.substring(0, 1).toUpperCase(),
          selectedName: defaultPick,
          fixedName: '',
          testUrl: this.testUrl,
          isTestingGroup: false,
          nodeNames: allMembers,
          hidden: false
        });
      }
      const headerSummary: ParsedYamlSummary = existing ?? await ProfileAnalysis.parse(rawContent);
      return {
        valid: nodes.length > 0 || groups.length > 0,
        errorMessage: '',
        mixedPort: headerSummary.mixedPort > 0 ? headerSummary.mixedPort : this.mixedPort,
        allowLan: headerSummary.allowLan,
        mode: this.outboundMode,
        ipv6: headerSummary.ipv6,
        proxiesCount: nodes.length,
        groupsCount: groups.length,
        rulesCount: Math.max(1, headerSummary.rulesCount),
        parsedNodes: nodes,
        parsedGroups: groups
      };
    } catch (_err) {
      return null;
    }
  }

  private startLiveTicker(): void {
    if (this.tickerId !== -1) {
      return;
    }
    this.tickerId = setInterval((): void => {
      const newDay: boolean = this.localUsage.rollDay(Date.now());
      if (this.isRunning) {
        if (this.hasManagedRuntime()) {
          const startedAt: number = this.vpnManager.getSessionStartedAt();
          this.runTimeSeconds = startedAt > 0 ? Math.max(0, Math.floor((Date.now() - startedAt) / 1000)) : this.runTimeSeconds + 1;
          this.pollLiveVpnStatsAsync();
        } else {
          this.runTimeSeconds += 1;
          this.memorySnapshot = this.core.queryMemoryStats(true);
        }
      }
      if (this.isRunning || newDay) { this.notifyLiveStats(); }
    }, 1000);
  }

  private reportBackgroundError(): void {
    const warning: string = this.vpnManager.getBackgroundError();
    if (warning.length > 0 && warning !== this.lastOperationError) {
      this.lastOperationError = warning;
      this.appendLog('warning', 'VPN', 'Background', warning);
    }
  }

  get usageRevision(): number { return this.localUsage.revision; }

  usageReport(): UsageReport { return this.localUsage.report(); }

  setMonthlyUsageLimit(gb: number): boolean {
    const saved: boolean = this.localUsage.setLimit(gb, Date.now());
    this.notifyLiveStats();
    return saved;
  }

  clearLocalUsage(): boolean {
    const cleared: boolean = this.localUsage.clear(Date.now());
    this.notifyLiveStats();
    return cleared;
  }

  get trafficRevision(): number {
    return this.trafficHistory.revision;
  }

  captureTraffic(): TrafficFrame {
    return this.trafficHistory.capture();
  }

  private interruptTraffic(): void {
    this.trafficPollEpoch++;
    this.trafficHistory.interrupt();
    this.localUsage.flush(Date.now());
    this.currentUploadSpeed = 0;
    this.currentDownloadSpeed = 0;
  }

  private resetTrafficDisplay(): void {
    this.peakUploadSpeed = 0;
    this.peakDownloadSpeed = 0;
    this.totalUploadBytes = 0;
    this.totalDownloadBytes = 0;
    this.uploadWaveHistory = this.uploadWaveHistory.map((): number => 0);
    this.downloadWaveHistory = this.downloadWaveHistory.map((): number => 0);
  }

  private beginTrafficSession(session: string, resume: boolean = false): void {
    this.interruptTraffic();
    if (resume && this.trafficHistory.isSession(session)) { return; }
    if (!resume) { this.localUsage.begin(session, Date.now()); }
    this.trafficHistory.reset(session);
    this.resetTrafficDisplay();
  }

  private updateTraffic(session: string, now: number, snap: LexiControllerTraffic): number {
    this.localUsage.record(session, now, snap.uploadTotal, snap.downloadTotal);
    const data: TrafficReading = this.trafficHistory.record(session, now, snap.uploadTotal,
      snap.downloadTotal, snap.connections.length);
    if (data.newSession) {
      this.resetTrafficDisplay();
      this.invalidateLiveConfig();
    }
    this.currentUploadSpeed = data.uploadSpeed;
    this.currentDownloadSpeed = data.downloadSpeed;
    this.peakUploadSpeed = Math.max(this.peakUploadSpeed, this.currentUploadSpeed);
    this.peakDownloadSpeed = Math.max(this.peakDownloadSpeed, this.currentDownloadSpeed);
    this.totalUploadBytes = this.trafficHistory.totalUpload;
    this.totalDownloadBytes = this.trafficHistory.totalDownload;
    this.uploadWaveHistory = this.uploadWaveHistory.slice(1).concat([this.currentUploadSpeed]);
    this.downloadWaveHistory = this.downloadWaveHistory.slice(1).concat([this.currentDownloadSpeed]);
    return data.elapsedMs;
  }

  private resetLiveConnections(): void {
    this.liveConnections = [];
    this.recentRequests = ConnectionMonitor.markClosed(this.recentRequests);
  }

  clearClosedRequests(): void {
    this.recentRequests = this.recentRequests.filter((item: TrackerRecordItem): boolean => item.isActive);
    this.recentRequestsCount = this.recentRequests.length;
    this.notify(false);
  }

  private markVpnDisconnected(message: string): void {
    this.invalidateLiveConfig();
    this.isRunning = false;
    this.vpnEnabled = false;
    this.managedRuntime = false;
    this.coreStatus = 'disconnected';
    this.core.setVpnTunnelActive(false);
    this.core.setRuntimeProxyPort(0);
    this.interruptTraffic();
    this.resetLiveConnections();
    this.liveStatsFailureCount = 0;
    this.lastSystemVpnCheckAt = 0;
    this.lastOperationError = message;
    this.vpnManager.requestVpnStop();
    this.vpnManager.stopKeepAlive();
    RuntimeDiagnostics.record(message);
    this.appendLog('warning', 'VPN', 'Disconnect', message);
    this.notify(false);
  }

  private async pollLiveVpnStatsAsync(): Promise<void> {
    if (this.isPollingLiveStats || !this.isRunning || !this.hasManagedRuntime() ||
      this.isVpnTransitioning) {
      return;
    }
    this.isPollingLiveStats = true;
    const epoch: number = this.trafficPollEpoch;
    try {
      this.reportBackgroundError();
      const status: LexiVpnRuntimeStatus = this.vpnManager.getRuntimeStatus();
      if (status.status === 'stopped' || status.status === 'error') {
        this.invalidateLiveConfig();
        this.isRunning = false;
        this.vpnEnabled = false;
        this.managedRuntime = false;
        this.coreStatus = 'disconnected';
        this.core.setVpnTunnelActive(false);
        this.core.setRuntimeProxyPort(0);
        this.vpnManager.stopKeepAlive();
        this.interruptTraffic();
        this.resetLiveConnections();
        if (status.error.length > 0) {
          this.lastOperationError = status.error;
        }
        this.notify(false);
        return;
      }
      if (Date.now() - this.lastSystemVpnCheckAt >= 5000) {
        const active: boolean = await this.vpnManager.systemVpnIsActive();
        if (epoch !== this.trafficPollEpoch || this.isVpnTransitioning || !this.isRunning ||
          this.vpnManager.getRuntimeStatus().sessionId !== status.sessionId) { return; }
        this.lastSystemVpnCheckAt = Date.now();
        if (!active) {
          if (this.vpnManager.shouldKeepVpnRunning()) {
            const recovered: boolean = await this.vpnManager.recoverVpnIfInterrupted('foreground-system-vpn-lost');
            if (recovered) {
              this.lastSystemVpnCheckAt = Date.now();
              return;
            }
          }
          this.markVpnDisconnected('系统 VPN 连接已断开，请重新连接');
          return;
        }
      }
      const snap: LexiControllerTraffic = await this.vpnManager.getConnectionsSnapshot();
      // A late response must not restore rows from a stopped or replaced tunnel.
      if (epoch !== this.trafficPollEpoch || !this.isAppInForeground || this.isVpnTransitioning || !this.isRunning ||
        this.vpnManager.getRuntimeStatus().sessionId !== status.sessionId) { return; }
      this.liveStatsFailureCount = 0;
      const now: number = Date.now();
      const elapsedMs: number = this.updateTraffic(status.sessionId, now, snap);

      const snapshot: ConnectionSnapshot = ConnectionMonitor.sample(
        snap.connections, this.liveConnections, this.recentRequests, now, elapsedMs);
      this.liveConnections = snapshot.active;
      this.recentRequests = snapshot.recent;
      this.recentRequestsCount = this.recentRequests.length;
      this.dnsQueriesCount = this.dnsQueries.length;
      this.notifyLiveStats();
    } catch (error) {
      if (epoch !== this.trafficPollEpoch || !this.isAppInForeground || !this.isRunning) { return; }
      this.liveStatsFailureCount++;
      const status: LexiVpnRuntimeStatus = this.vpnManager.getRuntimeStatus();
      // Keep a single transient query failure from clearing a live tunnel, but
      // do not display a dead extension's cached 'running' state indefinitely.
      if (this.liveStatsFailureCount >= 3 && !this.vpnManager.runtimeIsFresh(status) && !this.isVpnTransitioning) {
        if (this.vpnManager.shouldKeepVpnRunning()) {
          const recovered: boolean = await this.vpnManager.recoverVpnIfInterrupted('foreground-controller-stalled');
          if (recovered) {
            this.liveStatsFailureCount = 0;
            return;
          }
        }
        this.markVpnDisconnected('VPN 服务已停止响应，请重新连接');
      } else if (this.liveStatsFailureCount === 1) {
        RuntimeDiagnostics.record(`VPN health query failed: ${String(error)}`);
      }
    } finally {
      this.isPollingLiveStats = false;
    }
  }

  getAppAccessPolicy(): LexiAppAccessPolicy {
    return { enabled: this.accessControlEnabled, mode: this.accessControlMode,
      bundleNames: this.appAccessList.filter((app: AppAccessItem): boolean => app.isSelected)
        .map((app: AppAccessItem): string => app.bundleName) };
  }

  getTunSettings(): LexiTunSettings {
    return { stack: this.tunStack, mtu: this.tunMtu };
  }

  getActiveTunSettings(): LexiTunSettings {
    return this.vpnManager.getRuntimeStatus().tun ?? TunConfig.defaults();
  }

  setTunSettings(stack: LexiTunStack, mtu: number): string {
    if (this.isVpnTransitioning) { return 'VPN 正在连接，请稍后修改'; }
    const settings: LexiTunSettings = { stack: stack, mtu: mtu };
    const error: string = TunConfig.validationError(settings);
    if (error.length > 0) { return error; }
    this.tunStack = stack;
    this.tunMtu = mtu;
    this.notify();
    return '';
  }

  hasPendingTunChanges(): boolean {
    if (!this.isRunning || !this.vpnEnabled) { return false; }
    const applied: LexiTunSettings = this.getActiveTunSettings();
    return TunConfig.fingerprint(applied) !== TunConfig.fingerprint(this.getTunSettings());
  }

  hasManagedRuntime(): boolean {
    return this.managedRuntime || this.vpnEnabled;
  }

  async applyTunSettingsAsync(): Promise<boolean> {
    const error: string = TunConfig.validationError(this.getTunSettings());
    if (error.length > 0) { this.lastOperationError = error; this.notify(false); return false; }
    if (this.isVpnTransitioning) { return false; }
    this.persistState();
    if (!this.isRunning || !this.vpnEnabled) { return true; }
    if (!this.hasPendingTunChanges() && !this.hasPendingAppAccessChanges()) { return true; }
    return this.toggleRunningAsync(true);
  }

  hasPendingAppAccessChanges(): boolean {
    if (!this.isRunning || !this.vpnEnabled) { return false; }
    const applied: LexiAppAccessPolicy = this.vpnManager.getRuntimeStatus().accessControl ?? AppAccessControl.unrestricted();
    return AppAccessControl.fingerprint(applied) !== AppAccessControl.fingerprint(this.getAppAccessPolicy());
  }

  setAppAccessEnabled(nextEnabled: boolean): void {
    if (this.isVpnTransitioning) { return; }
    this.accessControlEnabled = nextEnabled;
    this.notify();
  }

  setAppAccessMode(nextMode: LexiAppAccessMode): void {
    if (this.isVpnTransitioning) { return; }
    this.accessControlMode = nextMode;
    this.notify();
  }

  addAppAccessEntry(bundleInput: string, nameInput: string): string {
    if (this.isVpnTransitioning) { return 'VPN 正在连接，请稍后修改'; }
    const bundleName: string = bundleInput.trim();
    if (!AppAccessControl.isBundleName(bundleName)) { return '请输入正确的应用包名，例如 com.example.app'; }
    if (this.appAccessList.some((app: AppAccessItem): boolean => app.bundleName === bundleName)) {
      return '该应用已在列表中';
    }
    if (this.appAccessList.length >= AppAccessControl.MAX_APPS) { return '最多可添加 256 个应用'; }
    const appName: string = nameInput.trim().slice(0, 64) || bundleName;
    this.appAccessList.push({ bundleName: bundleName, appName: appName, iconLetter: appName.charAt(0),
      iconBgColor: '', isSystemApp: false, isSelected: true });
    this.notify();
    return '';
  }

  setAppAccessSelected(bundleName: string, nextSelected: boolean): void {
    if (this.isVpnTransitioning) { return; }
    const app: AppAccessItem | undefined = this.appAccessList.find((entry: AppAccessItem): boolean =>
      entry.bundleName === bundleName);
    if (app) { app.isSelected = nextSelected; this.notify(); }
  }

  removeAppAccessEntry(bundleName: string): void {
    if (this.isVpnTransitioning) { return; }
    this.appAccessList = this.appAccessList.filter((app: AppAccessItem): boolean => app.bundleName !== bundleName);
    this.notify();
  }

  setAppAccessBatchSelected(bundleNames: string[], nextSelected: boolean): number {
    if (this.isVpnTransitioning || bundleNames.length === 0) {
      return 0;
    }
    const targetSet: Set<string> = new Set<string>(bundleNames);
    let changed: number = 0;
    for (let i: number = 0; i < this.appAccessList.length; i++) {
      const entry: AppAccessItem = this.appAccessList[i];
      if (targetSet.has(entry.bundleName) && entry.isSelected !== nextSelected) {
        entry.isSelected = nextSelected;
        changed++;
      }
    }
    if (changed > 0) {
      this.notify();
    }
    return changed;
  }

  setAllAppAccessSelected(nextSelected: boolean): number {
    if (this.isVpnTransitioning || this.appAccessList.length === 0) {
      return 0;
    }
    let changed: number = 0;
    for (let i: number = 0; i < this.appAccessList.length; i++) {
      if (this.appAccessList[i].isSelected !== nextSelected) {
        this.appAccessList[i].isSelected = nextSelected;
        changed++;
      }
    }
    if (changed > 0) {
      this.notify();
    }
    return changed;
  }

  clearAppAccessList(onlyUnselected: boolean = false): number {
    if (this.isVpnTransitioning || this.appAccessList.length === 0) {
      return 0;
    }
    const before: number = this.appAccessList.length;
    this.appAccessList = onlyUnselected
      ? this.appAccessList.filter((app: AppAccessItem): boolean => app.isSelected)
      : [];
    const removed: number = before - this.appAccessList.length;
    if (removed > 0) {
      this.notify();
    }
    return removed;
  }

  importAppAccessBatch(entries: LexiAppPresetItem[]): number {
    if (this.isVpnTransitioning || entries.length === 0) {
      return 0;
    }
    const isEn: boolean = this.localeLang === 'en_US';
    let changed: number = 0;
    for (let i: number = 0; i < entries.length; i++) {
      const item: LexiAppPresetItem = entries[i];
      const bundleName: string = item.bundleName.trim();
      if (!AppAccessControl.isBundleName(bundleName)) {
        continue;
      }
      const existing: AppAccessItem | undefined = this.appAccessList.find(
        (entry: AppAccessItem): boolean => entry.bundleName === bundleName
      );
      if (existing !== undefined) {
        if (!existing.isSelected) {
          existing.isSelected = true;
          changed++;
        }
        continue;
      }
      if (this.appAccessList.length >= AppAccessControl.MAX_APPS) {
        break;
      }
      const label: string = AppAccessPresets.displayName(item, isEn).slice(0, 64) || bundleName;
      this.appAccessList.push({
        bundleName: bundleName,
        appName: label,
        iconLetter: label.charAt(0),
        iconBgColor: '',
        isSystemApp: item.category === 'system',
        isSelected: true
      });
      changed++;
    }
    if (changed > 0) {
      this.notify();
    }
    return changed;
  }

  exportAppAccessListText(): string {
    return AppAccessPresets.exportEntriesText(this.appAccessList);
  }

  async applyAppAccessChangesAsync(): Promise<boolean> {
    if (this.isVpnTransitioning) { return false; }
    const error: string = AppAccessControl.validationError(this.getAppAccessPolicy());
    if (error.length > 0) { this.lastOperationError = error; this.notify(false); return false; }
    this.persistState();
    if (!this.isRunning || !this.hasManagedRuntime() ||
      (!this.hasPendingAppAccessChanges() && !this.hasPendingTunChanges())) { return true; }
    // Recreate the system connection: a mihomo YAML reload cannot update per-app routes.
    // Starting directly preserves the active proxy-chain draft and selected exit.
    return this.toggleRunningAsync(true);
  }

  async toggleRunningAsync(reconnect: boolean = false): Promise<boolean> {
    if (this.startupTask) { await this.startupTask; }
    if (this.isVpnTransitioning) {
      return this.isRunning;
    }
    this.lastOperationError = '';
    if (!this.isRunning || reconnect) {
      const accessError: string = AppAccessControl.validationError(this.getAppAccessPolicy());
      if (accessError.length > 0) { this.lastOperationError = accessError; this.notify(false); return false; }
      const tunError: string = TunConfig.validationError(this.getTunSettings());
      if (tunError.length > 0) { this.lastOperationError = tunError; this.notify(false); return false; }
      if (this.profiles.length === 0) {
        this.lastOperationError = '请先添加配置';
        this.notify(false);
        return false;
      }
      if (!this.core.isReady()) {
        this.lastOperationError = this.core.getUnavailableReason();
        this.appendLog('error', 'Core', 'Start', this.lastOperationError);
        this.notify(false);
        return false;
      }
      if (!this.core.supportsVpnPrivacy()) {
        this.lastOperationError = '当前原生内核不支持防泄露策略，请安装包含新版内核的应用';
        this.notify(false);
        return false;
      }
      const profile: ProfileSubscriptionModel | null = this.getCurrentProfile();
      if (profile === null) {
        this.lastOperationError = '当前配置不存在';
        this.notify(false);
        return false;
      }
      let tunnel: TunnelPlan;
      try {
        tunnel = this.prepareTunnel(profile, this.isChainConnecting && !this.chainConnected);
      } catch (error) {
        this.lastOperationError = error instanceof Error ? error.message : String(error);
        this.notify(false);
        return false;
      }

      this.isVpnTransitioning = true;
      this.coreStatus = 'connecting';
      this.invalidateLiveConfig();
      this.notify(false);
      try {
        await this.vpnManager.startVpn(tunnel.yaml, tunnel.selected, this.getAppAccessPolicy(), this.getTunSettings());
        this.isRunning = true;
        this.vpnEnabled = true;
        this.managedRuntime = true;
        this.coreStatus = 'connected';
        this.core.setVpnTunnelActive(true);
        this.core.setSystemTunFallbackAllowed(this.isSelfCoveredByVpn());
        this.core.setRuntimeProxyPort(this.mixedPort);
        const startedAt: number = this.vpnManager.getSessionStartedAt();
        this.runTimeSeconds = startedAt > 0 ? Math.max(0, Math.floor((Date.now() - startedAt) / 1000)) : 0;
        this.beginTrafficSession(this.vpnManager.getRuntimeStatus().sessionId);
        this.appendLog('info', 'Core', 'Runtime', `VPN TUN & mihomo connected (${this.vpnManager.getKeepAliveStatus()})`);
        this.isVpnTransitioning = false;
        this.notify();
        this.syncLiveRuntimeProxyPortAsync().then((): void => {
          this.refreshOutboundAndServices();
        }).catch((): void => {
          this.refreshOutboundAndServices();
        });
        return true;
      } catch (err) {
        this.isRunning = false;
        this.vpnEnabled = false;
        this.managedRuntime = false;
        this.coreStatus = 'disconnected';
        this.core.setVpnTunnelActive(false);
        this.core.setRuntimeProxyPort(0);
        this.lastOperationError = err instanceof Error ? err.message : String(err);
        this.appendLog('error', 'VPN', 'Start', this.lastOperationError);
        this.notify(false);
        return false;
      } finally {
        this.isVpnTransitioning = false;
        this.notify(false);
      }
    } else {
      this.isVpnTransitioning = true;
      this.notify(false);
      try {
        await this.vpnManager.stopVpn();
      } catch (err) {
        this.lastOperationError = err instanceof Error ? err.message : String(err);
        this.appendLog('error', 'VPN', 'Stop', this.lastOperationError);
      } finally {
        this.invalidateLiveConfig();
        this.isVpnTransitioning = false;
        this.isRunning = false;
        this.vpnEnabled = false;
        this.managedRuntime = false;
        this.coreStatus = 'disconnected';
        this.core.setVpnTunnelActive(false);
        this.core.setRuntimeProxyPort(0);
        this.runTimeSeconds = 0;
        this.interruptTraffic();
        this.resetLiveConnections();
        this.chainConnected = false;
        this.connectedChainNames = [];
        this.appendLog('info', 'VPN', 'LexiVpnExtension', 'VPN stopped');
        this.notify();
      }
      return true;
    }
  }

  toggleRunning(): boolean {
    this.lastOperationError = '';
    if (!this.isRunning && this.profiles.length === 0) {
      this.lastOperationError = '请先添加配置';
      return false;
    }
    if (!this.isRunning && !this.core.isReady()) {
      this.lastOperationError = this.core.getUnavailableReason();
      this.appendLog('error', 'Core', 'Start', this.lastOperationError);
      this.notify(false);
      return false;
    }
    if (!this.isRunning) {
      const profile: ProfileSubscriptionModel | null = this.getCurrentProfile();
      if (profile === null) { return false; }
      const setupError: string = this.setupRuntimeYaml(profile.yamlContent);
      if (setupError.length > 0) { this.lastOperationError = setupError; return false; }
    }
    const error: string = this.core.execute(this.isRunning ? CoreMethodNames.LISTENER_STOP : CoreMethodNames.LISTENER_START);
    if (error.length > 0) { this.lastOperationError = error; return false; }
    this.isRunning = !this.isRunning;
    if (this.isRunning) {
      this.coreStatus = 'connected';
      this.runTimeSeconds = 0;
      this.memorySnapshot = this.core.queryMemoryStats(true);
      this.appendLog('info', 'Core', 'mihomo', 'Listener started on 127.0.0.1:' + this.mixedPort);
      this.refreshOutboundAndServices();
    } else {
      this.coreStatus = 'disconnected';
      this.runTimeSeconds = 0;
      this.currentUploadSpeed = 0;
      this.currentDownloadSpeed = 0;
      this.memorySnapshot = this.core.queryMemoryStats(false);
      this.chainConnected = false;
      this.connectedChainNames = [];
      this.appendLog('info', 'Core', 'mihomo', 'Listener stopped');
    }
    this.notify();
    return true;
  }

  restartCore(): void {
    const wasRunning: boolean = this.isRunning;
    if (wasRunning && !this.toggleRunning()) { return; }
    this.core.initCore(this.coreHomeDir);
    this.lastOperationError = this.core.getUnavailableReason();
    if (wasRunning && this.core.isReady()) { this.toggleRunning(); }
    this.notify(false);
  }

  async setOutboundMode(mode: OutboundModeType): Promise<string> {
    if (this.routeBusy) {
      return this.localeLang === 'en_US' ? 'Connection update in progress.' : '正在更新连接，请稍后再试。';
    }
    this.lastOperationError = '';
    if (this.outboundMode === mode) { return ''; }
    if (this.isRunning && this.hasManagedRuntime()) {
      const profile: ProfileSubscriptionModel | null = this.getCurrentProfile();
      if (!profile) {
        this.lastOperationError = this.localeLang === 'en_US' ? 'Profile unavailable.' : '当前配置不存在';
        return this.lastOperationError;
      }
      const change: ManagedRouteChange = this.chainConnected ? this.leavingRoute(mode) :
        { kind: 'mode', mode: mode, group: '', pick: '' };
      return this.applyManagedRoute(profile, change);
    }
    if (this.chainConnected) {
      const error: string = this.disconnectProxyChain();
      if (error.length > 0) { this.lastOperationError = error; return error; }
    }
    if (this.isRunning) {
      const error: string = this.core.execute(CoreMethodNames.CONFIG_UPDATE, JSON.stringify({ mode: mode }));
      if (error.length > 0) { this.lastOperationError = error; return error; }
    }
    this.outboundMode = mode;
    if (this.isRunning) {
      this.appendLog('info', 'Config', 'Mode', 'Outbound mode set to ' + mode);
    }
    this.notify();
    return '';
  }

  private refreshOutboundAndServices(): void {
    this.refreshOutboundIp()
      .catch((_err: Error): void => {})
      .finally((): void => {
        if (this.isRunning) {
          this.recheckAllServices();
        }
      });
  }

  async refreshOutboundIp(): Promise<void> {
    const seq: number = ++this.outboundProbeSeq;
    this.isProbingIp = true;
    this.outboundProbeFailed = false;
    this.notify();

    if (this.isRunning && this.hasManagedRuntime()) {
      await this.syncLiveRuntimeProxyPortAsync();
    }
    const info: OutboundIpModel | null = this.isRunning ? await this.core.probeOutboundIpInfo() : null;
    if (seq !== this.outboundProbeSeq) {
      return;
    }
    if (info !== null) {
      this.outboundIpInfo = info;
      this.outboundProbeFailed = false;
    } else {
      this.outboundProbeFailed = true;
    }
    this.isProbingIp = false;
    this.notify();

    if (info !== null && info.ipType.length === 0 && this.isRunning) {
      const probedIp: string = info.ip;
      const orgText: string = info.organization;
      const asnText: string = info.asn;
      this.core.enrichOutboundIpIntel(probedIp, orgText, asnText)
        .then((classified: LexiIpClassification | null): void => {
          if (classified === null || classified.ipType.length === 0) {
            return;
          }
          if (seq !== this.outboundProbeSeq || !this.isRunning || this.outboundIpInfo.ip !== probedIp) {
            return;
          }
          this.outboundIpInfo = {
            ip: this.outboundIpInfo.ip,
            countryCode: this.outboundIpInfo.countryCode,
            countryName: this.outboundIpInfo.countryName,
            ipType: classified.ipType,
            qualityLevel: classified.qualityLevel,
            qualityScore: this.outboundIpInfo.qualityScore,
            organization: this.outboundIpInfo.organization,
            asn: this.outboundIpInfo.asn,
            timezone: this.outboundIpInfo.timezone
          };
          this.notify(false);
        })
        .catch((_err: Error): void => {});
    }
  }

  getActiveExitNodeLabel(): string {
    if (this.chainConnected && this.connectedChainNames.length > 0) {
      return this.connectedChainNames.join(' → ');
    }
    const activeNode: ProxyNodeItem | null = this.getActiveSelectedProxyNode();
    return activeNode !== null ? activeNode.name : '';
  }

  getConnectedChainNames(): string[] {
    return this.chainConnected ? this.connectedChainNames.slice() : [];
  }

  getKeepAliveStatus(): string {
    return this.vpnManager.getKeepAliveStatus();
  }

  inspectSpecialScenarioKeepAliveAsync(): Promise<LexiSpecialScenarioState> {
    return this.vpnManager.inspectSpecialScenarioKeepAliveAsync();
  }

  async activateSpecialScenarioKeepAliveAsync(): Promise<LexiSpecialScenarioActivationResult> {
    const res: LexiSpecialScenarioActivationResult =
      await this.vpnManager.activateSpecialScenarioKeepAliveAsync(this.isRunning && this.hasManagedRuntime());
    this.appendLog(
      res.ok ? 'info' : 'warning',
      'VPN',
      'KeepAlive',
      this.localeLang === 'en_US' ? res.messageEn : res.messageZh
    );
    this.notify(false);
    return res;
  }

  openKeepAliveSystemSettingsAsync(): Promise<boolean> {
    return this.vpnManager.openKeepAliveSystemSettingsAsync();
  }

  isSelfCoveredByVpn(): boolean {
    if (!this.isRunning || !this.hasManagedRuntime()) {
      return false;
    }
    const applied: LexiAppAccessPolicy = this.vpnManager.getRuntimeStatus().accessControl ?? this.getAppAccessPolicy();
    if (!applied.enabled) {
      return true;
    }
    const selfBundle: string = 'com.lovexjy.lexiclash';
    if (applied.mode === 'whitelist') {
      return applied.bundleNames.includes(selfBundle);
    }
    return !applied.bundleNames.includes(selfBundle);
  }

  private async syncLiveRuntimeProxyPortAsync(): Promise<number> {
    if (!this.isRunning || !this.hasManagedRuntime()) {
      this.core.setSystemTunFallbackAllowed(false);
      return this.mixedPort;
    }
    this.core.setSystemTunFallbackAllowed(this.isSelfCoveredByVpn());
    const livePort: number = await this.vpnManager.getLiveProxyPort();
    if (livePort >= 1024 && livePort <= 65535) {
      this.mixedPort = livePort;
    }
    this.core.setRuntimeProxyPort(this.mixedPort);
    return this.mixedPort;
  }

  async runIpPurityCheckAsync(
    channel: LexiIpPurityChannel = 'auto',
    customIp: string = ''
  ): Promise<LexiIpPurityReport> {
    const activePort: number = (this.isRunning && this.hasManagedRuntime())
      ? await this.syncLiveRuntimeProxyPortAsync()
      : this.mixedPort;
    const report: LexiIpPurityReport = await IpPurityService.getInstance().runFullCheckAsync({
      channel: channel,
      customIp: customIp,
      isVpnRunning: this.isRunning,
      mixedPort: activePort,
      activeNodeName: this.getActiveExitNodeLabel(),
      canFallbackToSystemTun: this.isSelfCoveredByVpn()
    });
    if (report.phase === 'completed' && report.usedProxy && this.isRunning && report.targetIp.length > 0) {
      const mappedQuality: 'good' | 'normal' | 'risky' =
        (report.purityGrade === 'excellent' || report.purityGrade === 'clean')
          ? 'good'
          : (report.purityGrade === 'high_risk' ? 'risky' : 'normal');
      this.outboundIpInfo = {
        ip: report.targetIp,
        countryCode: report.countryCode || this.outboundIpInfo.countryCode,
        countryName: report.countryName || this.outboundIpInfo.countryName,
        ipType: report.lineType || this.outboundIpInfo.ipType,
        qualityLevel: mappedQuality,
        qualityScore: report.purityScore,
        organization: report.organization || report.isp || this.outboundIpInfo.organization,
        asn: report.asn || this.outboundIpInfo.asn,
        timezone: report.timezone || this.outboundIpInfo.timezone
      };
      this.outboundProbeFailed = false;
      this.notify(false);
    }
    return report;
  }

  async recheckAllServices(): Promise<void> {
    const requested: string[] = [];
    for (let i: number = 0; i < this.serviceProbes.length; i++) {
      const item: ServiceProbeItem = this.serviceProbes[i];
      if (item.enabled) { item.status = 'checking'; requested.push(item.id.substring(4)); }
    }
    this.notify(false);
    if (this.isRunning && this.hasManagedRuntime()) {
      await this.syncLiveRuntimeProxyPortAsync();
    }
    const results: LexiServiceCheckResult[] = this.isRunning
      ? await this.core.probeServiceAvailability(requested) : [];
    for (let i: number = 0; i < this.serviceProbes.length; i++) {
      const item: ServiceProbeItem = this.serviceProbes[i];
      if (!item.enabled) { continue; }
      const result: LexiServiceCheckResult | undefined = results.find((entry: LexiServiceCheckResult): boolean => entry.name === item.id.substring(4));
      item.status = result?.status === 'available' ? 'available'
        : (result && ['restricted', 'blocked', 'unsupported-region', 'disallowed-isp', 'originals-only'].includes(result.status) ? 'restricted' : 'unavailable');
      item.delayMs = result?.delay ?? -1;
      item.regionCode = result?.region ?? '';
    }
    this.notify(false);
  }

  releaseMemoryGC(): number {
    this.lastOperationError = this.core.forceGC();
    if (this.lastOperationError.length > 0) { return 0; }
    const beforeBytes: number = this.memorySnapshot.appBytes + this.memorySnapshot.coreRssBytes;
    this.memorySnapshot = this.core.queryMemoryStats(this.isRunning);
    const afterBytes: number = this.memorySnapshot.appBytes + this.memorySnapshot.coreRssBytes;
    this.notify();
    return Math.max(0, beforeBytes - afterBytes);
  }

  getGroupById(groupId: string): ProxyGroupItem | null {
    for (let i = 0; i < this.proxyGroups.length; i++) {
      if (this.proxyGroups[i].id === groupId) {
        return this.proxyGroups[i];
      }
    }
    return groupId.length === 0 && this.proxyGroups.length > 0 ? this.proxyGroups[0] : null;
  }

  selectCurrentGroup(groupId: string): void {
    const grp: ProxyGroupItem | null = this.getGroupById(groupId);
    if (grp === null || this.currentGroupId === grp.id) {
      return;
    }
    this.currentGroupId = grp.id;
    this.notify(false);
  }

  private groupHasDirectProxyNodes(group: ProxyGroupItem): boolean {
    for (let i: number = 0; i < group.nodeNames.length; i++) {
      const node: ProxyNodeItem | null = this.getNodeByName(group.nodeNames[i]);
      if (node !== null && node.port > 0 && node.providerName !== 'Group') {
        return true;
      }
    }
    return false;
  }

  private resolveLeafSelectedNodeName(groupName: string, depth: number = 0): string {
    if (depth > 8 || groupName.length === 0) {
      return '';
    }
    const grp: ProxyGroupItem | undefined = this.proxyGroups.find(
      (candidate: ProxyGroupItem): boolean => candidate.name === groupName
    );
    if (grp === undefined) {
      return '';
    }
    const picked: string = grp.selectedName;
    if (picked.length === 0) {
      return '';
    }
    const subGroup: ProxyGroupItem | undefined = this.proxyGroups.find(
      (candidate: ProxyGroupItem): boolean => candidate.name === picked
    );
    if (subGroup !== undefined) {
      return this.resolveLeafSelectedNodeName(subGroup.name, depth + 1);
    }
    return picked;
  }

  getImportedProfileNodes(): ProxyNodeItem[] {
    return this.proxyNodes.filter((node: ProxyNodeItem): boolean =>
      node.port > 0 && node.providerName !== 'Group' && node.name !== 'DIRECT' && node.name !== 'REJECT'
    );
  }

  getActiveSelectedProxyNode(): ProxyNodeItem | null {
    if (!this.proxyNodes.length && !this.proxyGroups.length) { return null; }
    const draft: LexiProxyChainDraft = this.getProxyChainDraft();
    let candidateName: string = '';
    if (this.outboundMode === 'global') {
      const globalPick: LexiSavedProxySelection | undefined = this.selections.find(
        (s: LexiSavedProxySelection): boolean => s.profileId === this.currentProfileId && s.groupName === 'GLOBAL'
      );
      if (globalPick !== undefined && globalPick.nodeName.length > 0) {
        candidateName = globalPick.nodeName;
      }
    }
    if (candidateName.length === 0 && draft.targetGroup.length > 0) {
      candidateName = this.resolveLeafSelectedNodeName(draft.targetGroup);
    }
    if (candidateName.length === 0) {
      const viewedGroup: ProxyGroupItem | null = this.getGroupById(this.currentGroupId);
      if (viewedGroup !== null) {
        candidateName = this.resolveLeafSelectedNodeName(viewedGroup.name);
      }
    }
    if (candidateName.length > 0) {
      const exact: ProxyNodeItem | null = this.getNodeByName(candidateName);
      if (exact !== null && exact.port > 0 && exact.providerName !== 'Group') {
        return exact;
      }
    }
    return this.proxyNodes.find((node: ProxyNodeItem): boolean =>
      node.port > 0 && node.providerName !== 'Group' && node.name !== 'DIRECT' && node.name !== 'REJECT') ?? null;
  }

  getProxyChainDraft(): LexiProxyChainDraft {
    for (let i: number = 0; i < this.chains.length; i++) {
      if (this.chains[i].profileId === this.currentProfileId) { return this.chains[i]; }
    }
    const viewedGroup: ProxyGroupItem | null = this.getGroupById(this.currentGroupId);
    let defaultGroup: string = '';
    if (viewedGroup !== null && viewedGroup.groupType === 'Selector' && this.groupHasDirectProxyNodes(viewedGroup)) {
      defaultGroup = viewedGroup.name;
    } else {
      const firstDirectSelector: ProxyGroupItem | undefined = this.proxyGroups.find(
        (group: ProxyGroupItem): boolean => group.groupType === 'Selector' && this.groupHasDirectProxyNodes(group)
      );
      if (firstDirectSelector !== undefined) {
        defaultGroup = firstDirectSelector.name;
      } else {
        const first: ProxyGroupItem | undefined = this.proxyGroups.find(
          (group: ProxyGroupItem): boolean => group.groupType === 'Selector'
        );
        defaultGroup = first?.name ?? '';
      }
    }
    const draft: LexiProxyChainDraft = { profileId: this.currentProfileId, targetGroup: defaultGroup, nodeNames: [] };
    if (this.currentProfileId.length > 0 && !this.startupTask) { this.chains.push(draft); }
    return draft;
  }

  private liveChainPlan(): ProxyChainPlan | undefined {
    if (!this.chainConnected) { return undefined; }
    const global: boolean = this.connectedChainGroup === 'GLOBAL' || this.connectedChainMode === 'global';
    return {
      label: '', mode: global ? 'global' : 'rule', targetGroup: global ? '' : this.connectedChainGroup,
      nodeNames: this.connectedChainNames.slice()
    };
  }

  private chainDraftPlan(): ProxyChainPlan {
    const draft: LexiProxyChainDraft = this.getProxyChainDraft();
    const global: boolean = this.outboundMode === 'global';
    return {
      label: '', mode: global ? 'global' : 'rule', targetGroup: global ? '' : draft.targetGroup,
      nodeNames: draft.nodeNames.slice()
    };
  }

  openChainLibrary(): ChainLibrary | null {
    const profile: ProfileSubscriptionModel | null = this.getCurrentProfile();
    if (!profile) { return null; }
    const en: boolean = this.localeLang === 'en_US';
    const stale: string = en ? 'Profile or chain changed. Reopen saved plans.' : '配置或代理链已变更，请重新打开方案。';
    const yaml: string = profile.yamlContent;
    const mode: OutboundModeType = this.outboundMode;
    const catalog: ChainCatalog = new ChainCatalog(this.proxyNodes, this.proxyGroups);
    const draft: ProxyChainPlan = this.chainDraftPlan();
    const live: ProxyChainPlan | undefined = this.liveChainPlan();
    const before: string = JSON.stringify(draft);
    const running: string = JSON.stringify(live ?? null);
    const saved: string = JSON.stringify(profile.savedChains ?? []);
    let consumed: boolean = false;
    const current = (): boolean => !consumed && this.getCurrentProfile() === profile && this.outboundMode === mode &&
      profile.yamlContent === yaml && JSON.stringify(profile.savedChains ?? []) === saved &&
      JSON.stringify(this.chainDraftPlan()) === before && JSON.stringify(this.liveChainPlan() ?? null) === running;
    const guard = (): string => {
      if (!current()) { return stale; }
      if (profile.isUpdating || this.restoring || this.routeBusy) {
        return en ? 'Wait for the current update to finish.' : '请等待当前更新完成后重试。';
      }
      return '';
    };
    const validate = (plan: ProxyChainPlan): string => {
      const check: string = guard();
      if (check) { return check; }
      if (!ChainPlans.shape(plan)) {
        return en ? 'Choose a mode, a group and at least two different nodes.' : '请选择模式、策略组和至少两个不同的节点。';
      }
      const status: ChainStatus = catalog.inspect(plan);
      if (!status.ready) { return ChainPlans.summary(status, en); }
      const issue: string = ProxyChainConfig.validate(yaml, plan.nodeNames);
      if (issue) {
        return en ? 'Check the YAML for duplicate nodes or unsupported references.' : issue;
      }
      return '';
    };
    const finish = (): string => {
      consumed = true;
      this.notify();
      return '';
    };
    return {
      profile: profile.label, mode: mode, draft: draft, live: live, catalog: catalog, current: current,
      saved: (profile.savedChains ?? []).map((plan: ProxyChainPlan): ProxyChainPlan => ChainPlans.copy(plan)),
      save: (plan: ProxyChainPlan, replace: string): string => {
        const plans: ProxyChainPlan[] = profile.savedChains ?? [];
        const problem: string = guard() || ChainPlans.saveError(plans, plan.label, replace, en) || validate(plan);
        if (problem) { return problem; }
        const next: ProxyChainPlan[] = plans.filter((entry: ProxyChainPlan): boolean => entry.label !== replace);
        profile.savedChains = [ChainPlans.copy(plan)].concat(next);
        return finish();
      },
      remove: (label: string): string => {
        const problem: string = guard();
        if (problem) { return problem; }
        const plans: ProxyChainPlan[] = profile.savedChains ?? [];
        const next: ProxyChainPlan[] = plans.filter((entry: ProxyChainPlan): boolean => entry.label !== label);
        if (next.length === plans.length) { return stale; }
        profile.savedChains = next.length ? next : undefined;
        return finish();
      },
      use: (plan: ProxyChainPlan): string => {
        const problem: string = validate(plan);
        if (problem) { return problem; }
        if (mode !== plan.mode) {
          if (plan.mode === 'global') { return en ? 'Switch to Global mode first.' : '请先切换到全局模式。'; }
          return en ? 'Switch to Rule mode first.' : '请先切换到规则模式。';
        }
        const target: LexiProxyChainDraft = this.getProxyChainDraft();
        if (plan.mode === 'rule') { target.targetGroup = plan.targetGroup; }
        target.nodeNames = plan.nodeNames.slice();
        return finish();
      }
    };
  }

  getChainCandidates(): ProxyNodeItem[] {
    const draft: LexiProxyChainDraft = this.getProxyChainDraft();
    if (this.outboundMode === 'global') { return this.getImportedProfileNodes(); }
    const group: ProxyGroupItem | undefined = this.proxyGroups.find((candidate: ProxyGroupItem): boolean =>
      candidate.name === draft.targetGroup && candidate.groupType === 'Selector');
    if (!group) { return []; }
    const members: Set<string> = new Set<string>(group.nodeNames);
    return this.proxyNodes.filter((node: ProxyNodeItem): boolean =>
      node.port > 0 && node.providerName !== 'Group' && members.has(node.name));
  }

  addProxyChainNode(nodeName: string): string {
    if (this.routeBusy) { return this.localeLang === 'en_US' ? 'Wait for the current connection update.' : '正在应用代理链，请稍后修改'; }
    const draft: LexiProxyChainDraft = this.getProxyChainDraft();
    if (draft.nodeNames.includes(nodeName)) { return this.localeLang === 'en_US' ? 'This node is already in the chain.' : '不能重复添加同一个节点'; }
    if (!this.getChainCandidates().some((node: ProxyNodeItem): boolean => node.name === nodeName)) {
      return this.localeLang === 'en_US' ? 'Choose a single node in the selected group.' : '只能添加当前代理组中的独立代理节点';
    }
    draft.nodeNames = draft.nodeNames.concat([nodeName]);
    this.notify();
    return '';
  }

  moveProxyChainNode(fromIndex: number, toIndex: number): void {
    if (this.routeBusy) { return; }
    const draft: LexiProxyChainDraft = this.getProxyChainDraft();
    if (fromIndex < 0 || fromIndex >= draft.nodeNames.length || toIndex < 0 || toIndex >= draft.nodeNames.length) { return; }
    const next: string[] = draft.nodeNames.slice();
    const moved: string = next.splice(fromIndex, 1)[0];
    next.splice(toIndex, 0, moved);
    draft.nodeNames = next;
    this.notify();
  }

  removeProxyChainNode(nodeName: string): void {
    if (this.routeBusy) { return; }
    const draft: LexiProxyChainDraft = this.getProxyChainDraft();
    draft.nodeNames = draft.nodeNames.filter((candidate: string): boolean => candidate !== nodeName);
    this.notify();
  }

  setProxyChainGroup(groupName: string): string {
    if (this.routeBusy) { return this.localeLang === 'en_US' ? 'Wait for the current connection update.' : '正在应用代理链，请稍后修改'; }
    if (this.getProxyChainDraft().targetGroup === groupName) { return ''; }
    if (this.chainConnected) {
      if (this.hasManagedRuntime()) {
        this.disconnectProxyChainAsync();
      } else {
        const error: string = this.disconnectProxyChain();
        if (error.length > 0) { return error; }
      }
    }
    const draft: LexiProxyChainDraft = this.getProxyChainDraft();
    draft.targetGroup = groupName;
    draft.nodeNames = [];
    this.notify();
    return '';
  }

  clearProxyChain(): string {
    if (this.routeBusy) { return this.localeLang === 'en_US' ? 'Wait for the current connection update.' : '正在应用代理链，请稍后修改'; }
    if (this.chainConnected) {
      if (this.hasManagedRuntime()) {
        this.disconnectProxyChainAsync();
      } else {
        const error: string = this.disconnectProxyChain();
        if (error.length > 0) { return error; }
      }
    }
    this.getProxyChainDraft().nodeNames = [];
    this.notify();
    return '';
  }

  private chainPreviewError(): LexiChainBuildResult {
    return { yamlContent: '', errorMessage: this.localeLang === 'en_US' ?
      'Cannot build the chain. Check the YAML, node names and references.' : '无法生成代理链，请检查 YAML、节点名称和引用。' };
  }

  // The confirmation dialog, the workers and the copy action must agree on
  // one configuration. Latency samples and traffic updates do not invalidate it.
  openChainPreview(): ChainPreview | null {
    const profile: ProfileSubscriptionModel | null = this.getCurrentProfile();
    if (!profile) { return null; }
    const original: string = profile.yamlContent;
    const nodes: ProxyNodeItem[] = this.proxyNodes;
    const draft: ProxyChainPlan = this.chainDraftPlan();
    const exit: string = draft.nodeNames[draft.nodeNames.length - 1] ?? '';
    const group: string = draft.mode === 'global' ? 'GLOBAL' : draft.targetGroup;
    const stamp = (): string => {
      const state: ChainPreviewState = {
        policy: this.networkPolicy(''), live: this.liveChainPlan(),
        selections: this.selections.filter((s: LexiSavedProxySelection): boolean => s.profileId === profile.id),
        groups: this.proxyGroups.map((g: ProxyGroupItem): string[] => [g.name, g.selectedName])
      };
      return JSON.stringify(state);
    };
    const originalStamp: string = stamp();
    const current = (): boolean => this.getCurrentProfile() === profile && profile.yamlContent === original &&
      this.proxyNodes === nodes && ChainPlans.sameRoute(draft, this.chainDraftPlan()) && stamp() === originalStamp;
    const stale: LexiChainBuildResult = { yamlContent: '', errorMessage: this.localeLang === 'en_US' ?
      'Profile, draft or settings changed. Open a new preview.' : '配置、草稿或设置已变更，请重新预览。' };
    return {
      current: current,
      build: async (): Promise<LexiChainBuildResult> => {
        if (!current()) { return stale; }
        try {
          const source: RuntimeProfile = await ProfileAnalysis.source(original);
          if (!current()) { return stale; }
          const policy: LexiRuntimePolicy = this.runtimePolicy(source.parsed, profile.id, exit, group);
          const result: LexiChainBuildResult = await ProfileAnalysis.renderChain(source.yaml, policy, draft.nodeNames);
          if (!current()) { return stale; }
          return result.errorMessage && this.localeLang === 'en_US' ? this.chainPreviewError() : result;
        } catch (_error) { return this.chainPreviewError(); }
      }
    };
  }

  buildProxyChainPreview(): LexiChainBuildResult {
    const profile: ProfileSubscriptionModel | null = this.getCurrentProfile();
    if (profile === null) { return { yamlContent: '', errorMessage: this.localeLang === 'en_US' ? 'Add a profile first.' : '请先添加配置' }; }
    const names: string[] = this.getProxyChainDraft().nodeNames;
    const exit: string = names.length > 0 ? names[names.length - 1] : '';
    try {
      const result: LexiChainBuildResult = ProxyChainConfig.build(this.runtimeYaml(profile.yamlContent, exit), names);
      if (!result.errorMessage || this.localeLang !== 'en_US') { return result; }
    } catch (_error) {
      // A malformed profile must not throw from an ArkUI render or expose its contents.
    }
    return this.chainPreviewError();
  }

  getProxyChainValidationError(): string {
    return this.proxyChainSelectionError() || this.buildProxyChainPreview().errorMessage;
  }

  async checkChainDraftAsync(): Promise<string> {
    const selection: string = this.proxyChainSelectionError();
    if (selection) { return selection; }
    const profile: ProfileSubscriptionModel | null = this.getCurrentProfile();
    const en: boolean = this.localeLang === 'en_US';
    if (!profile) { return en ? 'Add a profile first.' : '请先添加配置'; }
    const text: string = profile.yamlContent;
    const draft: ProxyChainPlan = this.chainDraftPlan();
    const error: string = await ProfileAnalysis.chainError(text, draft.nodeNames);
    if (this.getCurrentProfile() !== profile || profile.yamlContent !== text ||
      this.outboundMode !== draft.mode || !ChainPlans.sameRoute(draft, this.chainDraftPlan())) {
      return en ? 'The chain draft changed.' : '代理链草稿已变更。';
    }
    return en && error ? 'Check the YAML for duplicate nodes or unsupported references.' : error;
  }

  private proxyChainSelectionError(): string {
    if (this.outboundMode === 'direct') { return this.localeLang === 'en_US' ? 'Switch from Direct to Rule or Global to use a chain.' : '直连模式无法使用链式代理，请切换为规则或全局模式'; }
    const draft: LexiProxyChainDraft = this.getProxyChainDraft();
    if (draft.nodeNames.length < 2) { return this.localeLang === 'en_US' ? 'Select at least two nodes.' : '至少添加两个节点'; }
    if (this.outboundMode === 'rule') {
      const group: ProxyGroupItem | undefined = this.proxyGroups.find((candidate: ProxyGroupItem): boolean => candidate.name === draft.targetGroup);
      if (group === undefined || group.groupType !== 'Selector') { return this.localeLang === 'en_US' ? 'Choose a manual group or repair your draft under Plans.' : '请选择一个手动选择代理组'; }
    }
    const candidates: Set<string> = new Set<string>(this.getChainCandidates().map((node: ProxyNodeItem): string => node.name));
    if (draft.nodeNames.some((name: string): boolean => !candidates.has(name))) { return this.localeLang === 'en_US' ? 'Nodes are unavailable or outside the group. Repair the draft under Plans.' : '链中包含已失效或不属于当前代理组的节点，请移除后重选'; }
    return '';
  }

  getProxyChainUdpWarning(): string {
    const names: string[] = this.getProxyChainDraft().nodeNames;
    const limited: string[] = names.filter((name: string): boolean => {
      const node: ProxyNodeItem | null = this.getNodeByName(name);
      return node !== null && (!node.udp || node.protocol.toLowerCase() === 'http');
    });
    if (!limited.length) { return ''; }
    return this.localeLang === 'en_US' ?
      'UDP is unavailable on ' + limited.join(', ') + '. Unsupported UDP traffic is blocked without a direct fallback.' :
      '链中存在仅支持 TCP 或关闭 UDP 的节点：' + limited.join('、') + '。不支持的 UDP 将被拒绝，不会回落直连。';
  }

  isProxyChainDraftApplied(): boolean {
    const draft: LexiProxyChainDraft = this.getProxyChainDraft();
    return this.chainConnected && this.connectedChainMode === this.outboundMode &&
      this.connectedChainGroup === (this.outboundMode === 'global' ? 'GLOBAL' : draft.targetGroup) &&
      JSON.stringify(this.connectedChainNames) === JSON.stringify(draft.nodeNames);
  }

  setChainWarningAcknowledged(accepted: boolean): void {
    this.chainWarningAcknowledged = accepted;
    this.notify();
  }

  private async restartVpnAfterConfigChangeAsync(closeConnections: boolean = true): Promise<void> {
    if (!this.isRunning || !this.hasManagedRuntime()) {
      return;
    }
    const profile: ProfileSubscriptionModel | null = this.getCurrentProfile();
    if (profile !== null) {
      try {
        if (await this.vpnManager.isSessionHealthy()) {
          if (!this.isRunning || this.getCurrentProfile() !== profile || this.isChainConnecting || this.pendingProfileId) { return; }
          const tunnel: TunnelPlan = this.prepareTunnel(profile, false);
          await this.vpnManager.reloadRuntimeConfig(
            tunnel.yaml,
            tunnel.selected,
            this.outboundMode,
            tunnel.group,
            tunnel.exit,
            closeConnections
          );
          if (closeConnections) {
            this.resetLiveConnections();
          }
          this.refreshOutboundIp();
          return;
        }
      } catch (reloadError) {
        // Keep the established tunnel and last valid policy on rejected reloads.
        this.lastOperationError = '配置未应用，已保留当前 VPN：' + String(reloadError);
        this.notify(false);
        return;
      }
    }
    // A control-plane outage must not tear down an otherwise capturing VPN.
    // Keep its routes installed until the user explicitly reconnects.
    this.lastOperationError = '控制器暂不可用，已保留当前 VPN；请恢复连接后重试';
    this.notify(false);
  }

  // Stage the group choice, DNS path and (in global mode) actual exit in the
  // same controller reload. Never publish an optimistic pick as a saved one.
  private async applyManagedRoute(profile: ProfileSubscriptionModel, change: ManagedRouteChange): Promise<string> {
    const en: boolean = this.localeLang === 'en_US';
    if (this.routeBusy || this.restoring || this.updatingOverrides || profile.isUpdating) {
      return en ? 'Connection update in progress.' : '正在更新连接，请稍后再试。';
    }
    const chained: boolean = this.chainConnected;
    const original: string = profile.yamlContent;
    const selecting: boolean = change.kind === 'proxy';
    const switchingMode: boolean = change.kind === 'mode';
    const group: string = change.group;
    const pick: string = change.pick;
    const previous: OutboundModeType = this.outboundMode;
    const mode: OutboundModeType = change.mode;
    const running: boolean = this.isRunning;
    const session: string = this.vpnManager.getRuntimeStatus().sessionId;
    const current = (): boolean => this.getCurrentProfile() === profile && profile.yamlContent === original &&
      this.outboundMode === previous && this.chainConnected === chained && this.isRunning === running &&
      !this.isVpnTransitioning && this.vpnManager.getRuntimeStatus().sessionId === session;
    const stale: string = en ? 'Profile or session changed. Please retry.' : '配置或连接状态已变更，请重试。';
    if (chained) { this.isChainConnecting = true; }
    if (switchingMode) { this.pendingOutboundMode = mode; }
    if (selecting) {
      this.pendingProxyGroup = group;
      this.pendingProxyName = pick;
    }
    this.notify(false);
    try {
      const source: RuntimeProfile = await ProfileAnalysis.source(original);
      if (!current()) { return stale; }
      const selected: Record<string, string> = this.selectFromSummary(source.parsed, profile.id, false);
      if (group) { selected[group] = pick; }
      const leaf: string = switchingMode && mode === 'global' ?
        this.resolvePreferredGlobalTarget(undefined, selected, true) :
        this.resolveGroupLeafFromList(pick, this.proxyGroups, selected);
      const syncGlobal: boolean = (selecting || switchingMode) && mode === 'global' && leaf.length > 0;
      if (syncGlobal) { selected['GLOBAL'] = leaf; }
      const preferred: string = this.resolvePreferredGlobalTarget(source.parsed, selected, true, mode);
      const dns: string = syncGlobal && leaf !== 'DIRECT' && leaf !== 'REJECT' ? leaf : preferred;
      const policy: LexiRuntimePolicy = this.networkPolicy(dns, profile.id);
      policy.mode = mode;
      policy.selections = selected;
      const close: boolean = chained || this.autoCloseConnections;
      let yaml: string = '';
      if (chained) {
        const cleared: LexiChainBuildResult = await ProfileAnalysis.renderChain(source.yaml, policy, []);
        if (cleared.errorMessage || !cleared.yamlContent) { throw new Error(cleared.errorMessage); }
        yaml = cleared.yamlContent;
      } else {
        // Preserve any dialer-proxy present in the subscription itself.
        yaml = await ProfileAnalysis.attach(source.yaml, policy);
      }
      if (!current()) { return stale; }
      if (running) {
        if (switchingMode) {
          const target: string = group || (syncGlobal ? 'GLOBAL' : '');
          const value: string = group ? pick : (syncGlobal ? leaf : '');
          await this.vpnManager.reloadRuntimeConfig(yaml, selected, mode, target, value, close, true);
        } else if (close) {
          await this.vpnManager.reloadRuntimeConfig(yaml, selected, mode, group, pick);
        } else {
          await this.vpnManager.reloadRuntimeConfig(yaml, selected, mode, group, pick, false);
        }
        if (!current()) { return stale; }
      }
      const target: ProxyGroupItem | undefined = this.proxyGroups.find((g: ProxyGroupItem): boolean => g.name === group);
      if (selecting && target) { this.quickNodes.record(profile.id, group, target.selectedName, pick); }
      if (group) { this.rememberProxySelection(group, pick); }
      if (switchingMode) {
        this.outboundMode = mode;
        this.appendLog('info', 'Config', 'Mode', 'Outbound mode set to ' + mode);
      }
      if (syncGlobal) { this.rememberProxySelection('GLOBAL', leaf); }
      if (selecting && target && (target.groupType === 'URLTest' || target.groupType === 'Fallback')) {
        target.fixedName = pick;
      }
      this.lastOperationError = '';
      if (chained) {
        this.chainConnected = false;
        this.connectedChainNames = [];
        this.connectedChainGroup = '';
        this.appendLog('info', 'ProxyChain', group, selecting ? '已断开链式代理并切换为 ' + pick : '已断开链式代理');
      } else if (selecting) {
        this.appendLog('info', 'Proxy', group, (en ? 'Selected ' : '已选择 ') + pick);
      }
      if (close) { this.resetLiveConnections(); }
      this.notify();
      if (this.isRunning) {
        if (chained) { this.refreshOutboundIp(); }
        else { this.refreshOutboundAndServices(); }
      }
      return '';
    } catch (error) {
      if (!current()) { return stale; }
      const message: string = switchingMode ?
        (en ? 'Mode change was not confirmed. Check the connection and retry.' : '内核未确认模式切换，请检查连接后重试。') :
        chained ? (error instanceof Error ? error.message : String(error)) :
        (en ? 'Proxy change was not confirmed. Check the connection and retry.' : '内核未确认节点切换，请检查连接后重试。');
      this.lastOperationError = message;
      this.appendLog('error', chained ? 'ProxyChain' : 'Proxy', group, message);
      return message;
    } finally {
      if (chained) { this.isChainConnecting = false; }
      this.pendingOutboundMode = '';
      this.pendingProxyGroup = '';
      this.pendingProxyName = '';
      this.notify(false);
    }
  }

  async connectProxyChainAsync(): Promise<string> {
    if (this.routeBusy) { return this.localeLang === 'en_US' ? 'Connection update in progress.' : '连接正在更新，请稍后重试'; }
    const invalid: string = this.proxyChainSelectionError();
    if (invalid.length > 0) { return invalid; }
    if (!this.core.isReady()) { return this.core.getUnavailableReason(); }
    const profile: ProfileSubscriptionModel | null = this.getCurrentProfile();
    if (profile === null) { return this.localeLang === 'en_US' ? 'Add a profile first.' : '请先添加配置'; }
    const draft: LexiProxyChainDraft = this.getProxyChainDraft();
    const chainNames: string[] = draft.nodeNames.slice();
    const compiled: LexiChainBuildResult = this.buildProxyChainPreview();
    if (compiled.errorMessage.length > 0) { return compiled.errorMessage; }
    const targetGroup: string = this.outboundMode === 'global' ? 'GLOBAL' : draft.targetGroup;
    const exit: string = chainNames[chainNames.length - 1];

    if (this.isRunning && !this.hasManagedRuntime()) {
      return this.connectProxyChain();
    }

    const prevChainConnected: boolean = this.chainConnected;
    const prevChainNames: string[] = this.connectedChainNames.slice();
    const prevChainGroup: string = this.connectedChainGroup;
    const prevChainMode: OutboundModeType = this.connectedChainMode;
    const prevSelectionObj: LexiSavedProxySelection | undefined = this.selections.find(
      (s: LexiSavedProxySelection): boolean => s.profileId === this.currentProfileId && s.groupName === targetGroup
    );
    const prevSelectionName: string = prevSelectionObj?.nodeName ?? '';

    this.isChainConnecting = true;
    this.notify(false);
    try {
      if (!this.isRunning) {
        const started: boolean = await this.toggleRunningAsync();
        if (!started) {
          this.chainConnected = prevChainConnected;
          this.connectedChainNames = prevChainNames;
          this.connectedChainGroup = prevChainGroup;
          this.connectedChainMode = prevChainMode;
          if (prevSelectionName.length > 0) { this.rememberProxySelection(targetGroup, prevSelectionName); }
          this.notify(false);
          return this.lastOperationError.length > 0 ? this.lastOperationError : '启动系统 VPN 与代理链失败';
        }
        this.chainConnected = true;
        this.connectedChainNames = chainNames.slice();
        this.connectedChainGroup = targetGroup;
        this.connectedChainMode = this.outboundMode;
        this.rememberProxySelection(targetGroup, exit);
        this.appendLog('info', 'ProxyChain', targetGroup, '已连接：' + chainNames.join(' → '));
        this.notify();
        return '';
      }

      const selectedMap: Record<string, string> = this.buildSelectedMap(compiled.yamlContent, profile.id);
      selectedMap[targetGroup] = exit;
      await this.vpnManager.reloadRuntimeConfig(compiled.yamlContent, selectedMap, this.outboundMode, targetGroup, exit);
      this.chainConnected = true;
      this.connectedChainNames = chainNames.slice();
      this.connectedChainGroup = targetGroup;
      this.connectedChainMode = this.outboundMode;
      this.rememberProxySelection(targetGroup, exit);
      this.resetLiveConnections();
      this.appendLog('info', 'ProxyChain', targetGroup, '已连接：' + chainNames.join(' → '));
      this.notify();
      this.refreshOutboundIp();
      return '';
    } catch (err) {
      const msg: string = err instanceof Error ? err.message : String(err);
      this.chainConnected = prevChainConnected;
      this.connectedChainNames = prevChainNames;
      this.connectedChainGroup = prevChainGroup;
      this.connectedChainMode = prevChainMode;
      if (prevSelectionName.length > 0) { this.rememberProxySelection(targetGroup, prevSelectionName); }
      this.lastOperationError = msg;
      this.appendLog('error', 'ProxyChain', targetGroup, msg);
      this.notify(false);
      return msg;
    } finally {
      this.isChainConnecting = false;
      this.notify(false);
    }
  }

  async disconnectProxyChainAsync(): Promise<string> {
    if (!this.chainConnected) { return ''; }
    if (!this.hasManagedRuntime()) {
      return this.disconnectProxyChain();
    }
    const profile: ProfileSubscriptionModel | null = this.getCurrentProfile();
    if (profile === null) { return this.localeLang === 'en_US' ? 'Profile unavailable.' : '当前配置不存在'; }
    return this.applyManagedRoute(profile, this.leavingRoute(this.outboundMode));
  }

  private leavingRoute(mode: OutboundModeType): ManagedRouteChange {
    const groupName: string = this.connectedChainGroup.length > 0
      ? this.connectedChainGroup
      : (this.outboundMode === 'global' ? 'GLOBAL' : this.getProxyChainDraft().targetGroup);
    const group: ProxyGroupItem | undefined = this.proxyGroups.find((candidate: ProxyGroupItem): boolean => candidate.name === groupName);
    const fallback: string = group === undefined || group.nodeNames.includes('DIRECT')
      ? 'DIRECT'
      : (this.connectedChainNames.length > 0 ? this.connectedChainNames[0] : 'DIRECT');

    return { kind: mode === this.outboundMode ? 'leave' : 'mode', mode: mode, group: groupName, pick: fallback };
  }

  connectProxyChain(): string {
    const invalid: string = this.proxyChainSelectionError();
    if (invalid.length > 0) { return invalid; }
    if (!this.core.isReady()) { return this.core.getUnavailableReason(); }
    if (!this.isRunning) { return this.localeLang === 'en_US' ? 'Start the VPN from the dashboard first.' : '请先在仪表盘启动 VPN 连接，再连接代理链'; }
    const profile: ProfileSubscriptionModel | null = this.getCurrentProfile();
    if (profile === null) { return this.localeLang === 'en_US' ? 'Add a profile first.' : '请先添加配置'; }
    const draft: LexiProxyChainDraft = this.getProxyChainDraft();
    const compiled: LexiChainBuildResult = this.buildProxyChainPreview();
    if (compiled.errorMessage || !compiled.yamlContent) { return compiled.errorMessage || '无法生成代理链'; }
    const targetGroup: string = this.outboundMode === 'global' ? 'GLOBAL' : draft.targetGroup;
    const exit: string = draft.nodeNames[draft.nodeNames.length - 1];
    if (this.hasManagedRuntime()) {
      this.chainConnected = true;
      this.connectedChainNames = draft.nodeNames.slice();
      this.connectedChainGroup = targetGroup;
      this.connectedChainMode = this.outboundMode;
      this.rememberProxySelection(targetGroup, exit);
      this.appendLog('info', 'ProxyChain', targetGroup, '已连接：' + draft.nodeNames.join(' → '));
      this.notify();
      this.restartVpnAfterConfigChangeAsync();
      return '';
    }
    let error: string = this.core.execute(CoreMethodNames.CONFIG_VALIDATE, JSON.stringify({ yaml: compiled.yamlContent }));
    if (error.length > 0) { return error; }
    error = this.setupRuntimeYaml(compiled.yamlContent);
    if (error.length > 0) { return error; }
    error = this.core.execute(CoreMethodNames.PROXY_SELECT, JSON.stringify({ 'group-name': targetGroup, 'proxy-name': exit }));
    if (error.length > 0) {
      const previous: LexiChainBuildResult = this.chainConnected
        ? ProxyChainConfig.build(this.runtimeYaml(profile.yamlContent), this.connectedChainNames)
        : { yamlContent: this.runtimeYaml(profile.yamlContent), errorMessage: '' };
      const rollback: string = this.setupRuntimeYaml(previous.yamlContent);
      if (rollback.length > 0) { this.chainConnected = false; this.notify(false); return error + '；回滚失败：' + rollback; }
      return error;
    }
    this.chainConnected = true;
    this.connectedChainNames = draft.nodeNames.slice();
    this.connectedChainGroup = targetGroup;
    this.connectedChainMode = this.outboundMode;
    this.rememberProxySelection(targetGroup, exit);
    this.appendLog('info', 'ProxyChain', targetGroup, '已连接：' + draft.nodeNames.join(' → '));
    this.notify();
    return '';
  }

  disconnectProxyChain(): string {
    if (!this.chainConnected) { return ''; }
    const profile: ProfileSubscriptionModel | null = this.getCurrentProfile();
    if (profile === null) { return this.localeLang === 'en_US' ? 'Profile unavailable.' : '当前配置不存在'; }
    const cleared: LexiChainBuildResult = ProxyChainConfig.build(this.runtimeYaml(profile.yamlContent), []);
    if (cleared.errorMessage.length > 0) { return cleared.errorMessage; }
    const group: ProxyGroupItem | undefined = this.proxyGroups.find((candidate: ProxyGroupItem): boolean => candidate.name === this.connectedChainGroup);
    const fallback: string = group === undefined || group.nodeNames.includes('DIRECT') ? 'DIRECT' : this.connectedChainNames[0];
    if (this.hasManagedRuntime()) {
      this.rememberProxySelection(this.connectedChainGroup, fallback);
      this.chainConnected = false;
      this.connectedChainNames = [];
      this.appendLog('info', 'ProxyChain', this.connectedChainGroup, '已断开链式代理');
      this.notify();
      this.restartVpnAfterConfigChangeAsync();
      return '';
    }
    const error: string = this.setupRuntimeYaml(cleared.yamlContent);
    if (error.length > 0) { return error; }
    const selectError: string = this.core.execute(CoreMethodNames.PROXY_SELECT,
      JSON.stringify({ 'group-name': this.connectedChainGroup, 'proxy-name': fallback }));
    if (selectError.length > 0) {
      const previous: LexiChainBuildResult = ProxyChainConfig.build(this.runtimeYaml(profile.yamlContent), this.connectedChainNames);
      const rollback: string = this.setupRuntimeYaml(previous.yamlContent);
      if (rollback.length > 0) { this.chainConnected = false; this.notify(false); }
      return selectError + (rollback.length > 0 ? '；回滚失败：' + rollback : '');
    }
    this.rememberProxySelection(this.connectedChainGroup, fallback);
    this.chainConnected = false;
    this.connectedChainNames = [];
    const closeError: string = this.core.execute(CoreMethodNames.CONNECTION_CLOSE_ALL);
    if (closeError.length === 0) { this.resetLiveConnections(); }
    this.appendLog('info', 'ProxyChain', this.connectedChainGroup, '已断开链式代理');
    this.notify();
    return closeError.length > 0 ? '链式代理已断开，但关闭旧连接失败：' + closeError : '';
  }

  private rememberProxySelection(groupName: string, nodeName: string): void {
    this.selections = this.selections.filter((saved: LexiSavedProxySelection): boolean =>
      saved.profileId !== this.currentProfileId || saved.groupName !== groupName);
    this.selections.push({ profileId: this.currentProfileId, groupName: groupName, nodeName: nodeName });
    const group: ProxyGroupItem | undefined = this.proxyGroups.find((candidate: ProxyGroupItem): boolean => candidate.name === groupName);
    if (group !== undefined) { group.selectedName = nodeName; }
  }

  private indexedNodes: ProxyNodeItem[] | null = null;
  private nodeIndex: Map<string, ProxyNodeItem> = new Map<string, ProxyNodeItem>();
  private indexedLength: number = 0;

  getNodeByName(name: string): ProxyNodeItem | null {
    // Profiles replace the array; synthesized group nodes only append. Preserve first-match
    // semantics without rescanning thousands of entries for every cell and every progress tick.
    if (this.indexedNodes !== this.proxyNodes || this.indexedLength > this.proxyNodes.length) {
      this.nodeIndex.clear();
      this.indexedNodes = this.proxyNodes;
      this.indexedLength = 0;
    }
    while (this.indexedLength < this.proxyNodes.length) {
      const node: ProxyNodeItem = this.proxyNodes[this.indexedLength++];
      if (!this.nodeIndex.has(node.name)) { this.nodeIndex.set(node.name, node); }
    }
    return this.nodeIndex.get(name) ?? null;
  }

  quickGroup(): ProxyGroupItem | undefined {
    if (!this.currentProfileId || this.chainConnected) { return undefined; }
    return QuickNodes.preferred(this.proxyGroups, this.currentGroupId);
  }

  quickChoices(group: ProxyGroupItem, filter: QuickFilter, query: string): string[] {
    return this.quickNodes.names(this.currentProfileId, group, this.favoriteNodeNames, filter, query);
  }

  isNodeFavorite(nodeName: string): boolean {
    return this.favoriteNodeNames.includes(nodeName);
  }

  toggleFavoriteNode(nodeName: string): boolean {
    const clean: string = nodeName.trim();
    if (clean.length === 0) {
      return false;
    }
    const idx: number = this.favoriteNodeNames.indexOf(clean);
    let isFav: boolean = false;
    if (idx >= 0) {
      this.favoriteNodeNames = this.favoriteNodeNames.filter((item: string): boolean => item !== clean);
      isFav = false;
    } else {
      this.favoriteNodeNames = [clean].concat(this.favoriteNodeNames).slice(0, 128);
      isFav = true;
    }
    this.notify();
    return isFav;
  }

  selectFastestNodeInGroup(groupId: string): LexiFastestNodeResult {
    const best: LexiFastestNodeResult = this.fastestNode(groupId);
    if (!best.ok) { return best; }
    this.selectProxyInGroup(groupId, best.nodeName);
    if (this.lastOperationError) { best.ok = false; best.message = this.lastOperationError; }
    return best;
  }

  async selectFastestNodeInGroupAsync(groupId: string, allowed?: Set<string>): Promise<LexiFastestNodeResult> {
    const best: LexiFastestNodeResult = this.fastestNode(groupId, allowed);
    if (!best.ok) { return best; }
    const error: string = await this.selectProxyInGroup(groupId, best.nodeName);
    if (error) { best.ok = false; best.message = error; }
    return best;
  }

  private fastestNode(groupId: string, allowed?: Set<string>): LexiFastestNodeResult {
    const grp: ProxyGroupItem | null = this.getGroupById(groupId);
    if (grp === null) {
      return {
        ok: false,
        nodeName: '',
        delayMs: 0,
        message: this.localeLang === 'en_US' ? 'Proxy group not found' : '未找到目标代理分组'
      };
    }
    let bestName: string = '';
    let bestDelay: number = 999999;
    for (let i: number = 0; i < grp.nodeNames.length; i++) {
      const memberName: string = grp.nodeNames[i];
      if (allowed && !allowed.has(memberName)) { continue; }
      if (memberName === 'DIRECT' || memberName === 'REJECT') {
        continue;
      }
      const node: ProxyNodeItem | null = this.getNodeByName(memberName);
      if (node !== null && node.delayMs > 0 && node.delayMs < bestDelay) {
        bestDelay = node.delayMs;
        bestName = node.name;
      }
    }
    if (bestName.length === 0) {
      return {
        ok: false,
        nodeName: '',
        delayMs: 0,
        message: this.localeLang === 'en_US'
          ? 'Run delay test first to find the fastest node'
          : '请先测速后再一键选择最低延迟节点'
      };
    }
    return {
      ok: true,
      nodeName: bestName,
      delayMs: bestDelay,
      message: this.localeLang === 'en_US'
        ? `Selected fastest: ${bestName} (${bestDelay} ms)`
        : `已切换至最快节点：${bestName}（${bestDelay} ms）`
    };
  }

  getOverrideTargets(profileId: string): string[] {
    const targets: string[] = ['DIRECT', 'REJECT', 'REJECT-DROP'];
    const profile: ProfileSubscriptionModel | undefined = this.profiles.find(
      (item: ProfileSubscriptionModel): boolean => item.id === profileId);
    if (profile) {
      try {
        // Only actual YAML groups can be used in a core rule. The display parser may
        // synthesize a group called Proxy for a profile containing only standalone nodes.
        for (const group of ClashUriParser.listProfileGroupBlocks(profile.yamlContent)) {
          if (OverrideRules.validTarget(group.name) && !targets.includes(group.name)) { targets.push(group.name); }
        }
      } catch (_err) {
        // The native parser can accept group syntax that cannot be inspected locally.
      }
    }
    return targets;
  }

  private updatingOverrides: boolean = false;

  async changeOverrideAsync(profileId: string, change: OverrideChange): Promise<string> {
    const en: boolean = this.localeLang === 'en_US';
    const stale: string = en ? 'The profile or rules changed. Please retry.' : '配置或规则已变更，请重试。';
    const profile: ProfileSubscriptionModel | undefined = this.profiles.find(
      (item: ProfileSubscriptionModel): boolean => item.id === profileId);
    const active: ProfileSubscriptionModel | null = this.getCurrentProfile();
    if (!profile || !active) { return stale; }
    if (this.updatingOverrides || this.routeBusy || profile.isUpdating || active.isUpdating) {
      return en ? 'Wait for the current update to finish.' : '正在更新，请稍后重试。';
    }
    let plan: OverridePlan;
    try {
      const needsTargets: boolean = change.kind === 'save' || change.kind === 'toggle';
      const targets: string[] = needsTargets ? this.getOverrideTargets(profileId) : ['DIRECT', 'REJECT'];
      plan = OverrideRules.plan(this.overrideRules, this.blockStun, profileId, targets, change, en);
      for (const rule of plan.items) {
        if (!rule.enabled || rule.profileId || ['DIRECT', 'REJECT', 'REJECT-DROP'].includes(rule.targetGroup) ||
          this.overrideRules.includes(rule)) { continue; }
        for (const other of this.profiles) {
          if (other.id !== profileId && !this.getOverrideTargets(other.id).includes(rule.targetGroup)) {
            return en ? 'That group is missing in another profile. Choose this profile only.' :
              '其他配置中没有此策略组，请选择“仅此配置”。';
          }
        }
      }
    } catch (err) {
      return (err as Error).message;
    }
    const previous: string = JSON.stringify(this.overrideRules);
    const blocked: boolean = this.blockStun;
    const activeYaml: string = active.yamlContent;
    const viewedYaml: string = profile.yamlContent;
    const current = (): boolean => this.profiles.includes(profile) && this.getCurrentProfile() === active &&
      active.yamlContent === activeYaml && profile.yamlContent === viewedYaml && this.blockStun === blocked &&
      JSON.stringify(this.overrideRules) === previous;
    const changed: boolean = blocked !== plan.blockStun ||
      JSON.stringify(OverrideRules.lines(this.overrideRules, active.id)) !== JSON.stringify(OverrideRules.lines(plan.items, active.id));
    this.updatingOverrides = true;
    try {
      if (changed && this.isRunning && this.hasManagedRuntime()) {
        const error: string = await this.loadCandidateAsync(active, activeYaml, current, undefined, plan);
        if (error) { return error; }
      } else if (changed && this.isRunning) {
        const yaml: string = this.runtimeYaml(activeYaml, '', undefined, active.id, plan);
        const rejected: string = this.core.execute(CoreMethodNames.CONFIG_VALIDATE, JSON.stringify({ yaml: yaml }));
        if (rejected || this.setupRuntimeYaml(activeYaml, active.id, plan)) {
          return en ? 'The local core rejected the change.' : '本地内核未接受修改，原规则已保留。';
        }
      }
      if (!current()) { return stale; }
      this.overrideRules = plan.items;
      this.blockStun = plan.blockStun;
      if (changed) { this.invalidateLiveConfig(); }
      this.notify();
      return '';
    } catch (_error) {
      return en ? 'Could not apply the change. Saved rules are unchanged.' : '修改未能生效，已保留原规则。';
    } finally {
      this.updatingOverrides = false;
    }
  }

  // Stage changes on the existing tunnel. Both the subscription preview and the rule editor
  // wait for a successful controller response before committing user-visible state.
  private async loadCandidateAsync(profile: ProfileSubscriptionModel, yaml: string, current: () => boolean,
    candidate?: ParsedYamlSummary, overrides?: OverridePlan): Promise<string> {
    const en: boolean = this.localeLang === 'en_US';
    const stale: string = en ? 'Profile or session changed. Please retry.' : '配置或连接状态已变更，请重试。';
    const sessionId: string = this.vpnManager.getRuntimeStatus().sessionId;
    const mode: OutboundModeType = this.outboundMode;
    const chained: boolean = this.chainConnected;
    const names: string[] = chained ? this.connectedChainNames.slice() : [];
    const chainGroup: string = chained ? this.connectedChainGroup : '';
    const chainExit: string = names[names.length - 1] ?? '';
    const sameSession = (): boolean => this.isRunning && !this.isVpnTransitioning && this.hasManagedRuntime() &&
      this.currentProfileId === profile.id && this.vpnManager.getRuntimeStatus().sessionId === sessionId;
    const valid = (): boolean => current() && sameSession() && this.outboundMode === mode &&
      this.chainConnected === chained && (!chained || (this.connectedChainGroup === chainGroup &&
        names.length === this.connectedChainNames.length &&
        names.every((name: string, i: number): boolean => name === this.connectedChainNames[i])));
    if (!await this.vpnManager.isSessionHealthy()) {
      return en ? 'VPN controller unavailable. No changes saved.' : 'VPN 控制器不可用，未保存修改。';
    }
    if (!valid()) { return stale; }
    // Reuse the exact parsed candidate reviewed by the user. Legacy URI lists
    // still go through conversion before applying the policy.
    let source: RuntimeProfile;
    if (candidate && !RuntimeConfig.needsConversion(yaml)) { source = { yaml: yaml, parsed: candidate }; }
    else { source = await ProfileAnalysis.source(yaml); }
    if (!valid()) { return stale; }
    const policy: LexiRuntimePolicy = this.runtimePolicy(source.parsed, profile.id, chainExit, chainGroup,
      candidate?.mixedPort, overrides);
    let runtime: string = '';
    if (chained) {
      const selectable: boolean = chainGroup === 'GLOBAL' || source.parsed.parsedGroups.some(
        (group: ProxyGroupItem): boolean => group.name === chainGroup && group.groupType === 'Selector' &&
          group.nodeNames.includes(chainExit));
      const chain: LexiChainBuildResult = await ProfileAnalysis.renderChain(source.yaml, policy, names);
      if (!selectable || !chainExit || chain.errorMessage || !chain.yamlContent) {
        return en ? 'The active chain requires a missing node or group. No changes saved.' :
          '当前代理链依赖的节点或策略组不可用，未保存修改。';
      }
      runtime = chain.yamlContent;
    } else {
      runtime = await ProfileAnalysis.attach(source.yaml, policy);
    }
    if (!valid()) { return stale; }
    await this.vpnManager.reloadRuntimeConfig(runtime, policy.selections, mode, chainGroup, chainExit);
    if (!valid()) {
      if (sameSession()) { await this.restartVpnAfterConfigChangeAsync(); }
      return stale;
    }
    this.resetLiveConnections();
    return '';
  }

  getEffectiveRules(): LexiRuleEntry[] {
    const prof: ProfileSubscriptionModel | null = this.getCurrentProfile();
    const yaml: string = prof !== null ? prof.yamlContent : '';
    const live: LexiRuleEntry[] | undefined = this.isRunning && this.liveRules.length > 0 ? this.liveRules : undefined;
    return RuleMatcher.combineRules(OverrideRules.effective(this.overrideRules, this.currentProfileId), yaml, live);
  }

  private invalidateLiveConfig(): void {
    this.resources.invalidate();
    this.ruleRequestId++;
    this.liveRules = [];
  }

  async refreshRulesAsync(): Promise<LexiRuleEntry[]> {
    if (!this.isRunning || !this.hasManagedRuntime()) {
      this.invalidateLiveConfig();
      return this.getEffectiveRules();
    }
    const requestId: number = ++this.ruleRequestId;
    const session: string = this.vpnManager.getRuntimeStatus().sessionId;
    const profile: string = this.currentProfileId;
    let rules: LexiRuleEntry[] = [];
    try {
      rules = await this.vpnManager.getRules();
    } catch (_err) {
      // Discard stale live data on failure and show the current local configuration.
    }
    if (requestId === this.ruleRequestId) {
      this.liveRules = this.isRunning && this.currentProfileId === profile &&
        this.vpnManager.getRuntimeStatus().sessionId === session ? rules : [];
      this.notify(false);
    }
    return this.getEffectiveRules();
  }

  testRuleMatch(input: string, context: LexiRuleContext = {}): LexiRuleMatchResult {
    return RuleMatcher.testMatch(input, this.getEffectiveRules(), this.localeLang === 'en_US', context);
  }

  async selectProxyInGroup(groupId: string, nodeName: string): Promise<string> {
    const en: boolean = this.localeLang === 'en_US';
    if (this.routeBusy) {
      this.lastOperationError = en ? 'Connection update in progress.' : '正在更新连接，请稍后再试。';
      return this.lastOperationError;
    }
    this.lastOperationError = '';
    const targetGrp: ProxyGroupItem | null = this.getGroupById(groupId);
    if (!targetGrp) {
      this.lastOperationError = en ? 'Proxy group not found.' : '代理组不存在';
      return this.lastOperationError;
    }
    if (!targetGrp.nodeNames.includes(nodeName) || targetGrp.groupType === 'LoadBalance') {
      this.lastOperationError = en ? 'This proxy cannot be selected in that group.' : '此代理组不支持选择该节点';
      return this.lastOperationError;
    }
    if ((this.chainConnected || this.isRunning) && this.hasManagedRuntime()) {
      const profile: ProfileSubscriptionModel | null = this.getCurrentProfile();
      if (!profile) {
        this.lastOperationError = en ? 'Profile unavailable.' : '当前配置不存在';
        return this.lastOperationError;
      }
      return this.applyManagedRoute(profile, { kind: 'proxy', mode: this.outboundMode, group: targetGrp.name, pick: nodeName });
    }
    if (this.chainConnected) {
      const error: string = this.disconnectProxyChain();
      if (error.length > 0) { this.lastOperationError = error; return error; }
    }
    if (this.isRunning) {
      const error: string = this.core.execute(CoreMethodNames.PROXY_SELECT,
        JSON.stringify({ 'group-name': targetGrp.name, 'proxy-name': nodeName }));
      if (error.length > 0) { this.lastOperationError = error; return error; }
    }
    const targetId: string = targetGrp.id;
    const nextGroups: ProxyGroupItem[] = [];
    for (let i = 0; i < this.proxyGroups.length; i++) {
      const g: ProxyGroupItem = this.proxyGroups[i];
      if (g.id === targetId) {
        nextGroups.push({
          id: g.id,
          name: g.name,
          groupType: g.groupType,
          iconText: g.iconText,
          selectedName: nodeName,
          fixedName: (g.groupType === 'URLTest' || g.groupType === 'Fallback') ? nodeName : g.fixedName,
          testUrl: g.testUrl,
          isTestingGroup: g.isTestingGroup,
          nodeNames: g.nodeNames.slice(),
          hidden: g.hidden
        });
      } else {
        nextGroups.push(g);
      }
    }
    this.proxyGroups = nextGroups;
    this.quickNodes.record(this.currentProfileId, targetGrp.name, targetGrp.selectedName, nodeName);
    this.rememberProxySelection(targetGrp.name, nodeName);
    if (this.outboundMode === 'global' && targetGrp.name !== 'GLOBAL') {
      const leaf: string = this.resolveGroupLeafFromList(nodeName, this.proxyGroups);
      if (leaf) { this.rememberProxySelection('GLOBAL', leaf); }
    }
    if (this.isRunning) {
      this.appendLog('info', 'Proxy', targetGrp.name, `Selected ${nodeName}`);
    }
    this.notify();
    return '';
  }

  private delayContext(url: string): DelayContext {
    const profileId: string = this.currentProfileId;
    const nodes: ProxyNodeItem[] = this.proxyNodes;
    const tunnel: boolean = this.vpnEnabled;
    const online: boolean = this.isRunning && this.hasManagedRuntime();
    const offline: boolean = !online && this.core.hasOfflineNativeProbes();
    const configuredUrl: string = this.testUrl;
    return {
      profileId: profileId, source: online ? 'online' : offline ? 'offline' : 'core',
      url: url.trim() || AppStateStore.DEFAULT_TEST_URL,
      yaml: offline ? (this.getCurrentProfile()?.yamlContent ?? '') : '',
      valid: (): boolean => this.currentProfileId === profileId && this.proxyNodes === nodes &&
        this.vpnEnabled === tunnel && (this.isRunning && this.hasManagedRuntime()) === online &&
        this.testUrl === configuredUrl
    };
  }

  getNodeDelayHistory(name: string): DelaySummary {
    return this.delayTests.history(this.currentProfileId, name);
  }

  clearNodeDelayHistory(name: string): void {
    this.delayTests.forget(this.currentProfileId, name);
    this.notify(false);
  }

  getGroupDelayProgress(groupId: string): DelayProgress | null {
    return this.delayTests.progress(groupId);
  }

  cancelGroupDelays(groupId: string): void {
    this.delayTests.cancel(groupId);
  }

  dismissGroupDelayProgress(groupId: string): void {
    this.delayTests.dismiss(groupId);
    this.notify(false);
  }

  async retryFailedDelays(groupId: string): Promise<void> {
    const failed: string[] = this.delayTests.failedNames(groupId);
    if (failed.length > 0) { await this.testGroupDelays(groupId, failed); }
  }

  async testSingleNodeDelay(nodeName: string): Promise<void> {
    const node: ProxyNodeItem = this.storeNodeOrEnsure(nodeName);
    await this.delayTests.single(this.delayContext(this.testUrl), node);
  }

  async testGroupDelays(groupId: string, subset?: string[]): Promise<void> {
    const group: ProxyGroupItem | null = this.getGroupById(groupId);
    if (!group || group.isTestingGroup) { return; }
    const names: Set<string> = new Set<string>();
    const included: Set<string> | null = subset === undefined ? null : new Set<string>(subset);
    const nodes: ProxyNodeItem[] = [];
    for (const name of group.nodeNames) {
      if (names.has(name) || (included && !included.has(name)) || name === 'REJECT') { continue; }
      names.add(name);
      nodes.push(this.storeNodeOrEnsure(name));
    }
    await this.delayTests.group(this.delayContext(this.resolveGroupTestUrl(group)), group, nodes);
  }

  private storeNodeOrEnsure(name: string): ProxyNodeItem {
    const existing: ProxyNodeItem | null = this.getNodeByName(name);
    if (existing !== null) {
      return existing;
    }
    const created: ProxyNodeItem = {
      id: `node_${Date.now()}_${name}`,
      name: name,
      protocol: name === 'DIRECT' || name === 'REJECT' ? name : 'Proxy',
      regionCode: YamlProfileParser.inferRegionFromName(name),
      server: 'local',
      port: 0,
      udp: true,
      delayMs: 0,
      isTesting: false,
      providerName: 'Profile'
    };
    this.proxyNodes.push(created);
    return created;
  }

  getCurrentProfile(): ProfileSubscriptionModel | null {
    if (this.profiles.length === 0) {
      return null;
    }
    for (let i = 0; i < this.profiles.length; i++) {
      if (this.profiles[i].id === this.currentProfileId) {
        return this.profiles[i];
      }
    }
    return this.profiles[0];
  }

  private applyParsedProfileToRuntime(summary: ParsedYamlSummary): void {
    this.delayTests.reset();
    this.invalidateLiveConfig();
    this.mixedPort = summary.mixedPort;
    this.allowLan = summary.allowLan;
    this.proxyNodes = summary.parsedNodes.slice();
    this.proxyGroups = summary.parsedGroups.slice();

    // Ensure every group name and group member is backed by a ProxyNodeItem in this.proxyNodes
    for (let gIdx = 0; gIdx < this.proxyGroups.length; gIdx++) {
      const g: ProxyGroupItem = this.proxyGroups[gIdx];
      if (!this.getNodeByName(g.name)) {
        this.proxyNodes.push({
          id: `node_grp_${g.id}`,
          name: g.name,
          protocol: g.groupType,
          regionCode: YamlProfileParser.inferRegionFromName(g.name),
          server: 'group',
          port: 0,
          udp: true,
          delayMs: 0,
          isTesting: false,
          providerName: 'Group'
        });
      }
    }
    for (let gIdx = 0; gIdx < this.proxyGroups.length; gIdx++) {
      const g: ProxyGroupItem = this.proxyGroups[gIdx];
      for (let mIdx = 0; mIdx < g.nodeNames.length; mIdx++) {
        this.storeNodeOrEnsure(g.nodeNames[mIdx]);
      }
      for (let sIdx = 0; sIdx < this.selections.length; sIdx++) {
        const saved: LexiSavedProxySelection = this.selections[sIdx];
        if (saved.profileId === this.currentProfileId && saved.groupName === g.name && g.nodeNames.includes(saved.nodeName)) {
          g.selectedName = saved.nodeName;
          break;
        }
      }
    }

    this.currentGroupId = this.proxyGroups.length > 0 ? this.proxyGroups[0].id : '';
  }

  private profileBusyMessage(): string {
    return this.localeLang === 'en_US' ? 'Wait for the current update to finish.' : '正在更新连接或配置，请稍候。';
  }

  private profileError(reason: string): string {
    this.lastOperationError = reason;
    return reason;
  }

  async selectProfile(profileId: string): Promise<string> {
    this.lastOperationError = '';
    if (this.currentProfileId === profileId) { return ''; }
    const target: ProfileSubscriptionModel | undefined = this.profiles.find(
      (item: ProfileSubscriptionModel): boolean => item.id === profileId);
    if (!target) { return this.profileError(this.localeLang === 'en_US' ? 'Profile not found.' : '配置不存在'); }
    return this.activateProfile(target);
  }

  // Stage the new configuration without changing the current profile, live chain,
  // selections or list. A rejected import or replacement must leave all four intact.
  private async activateProfile(target: ProfileSubscriptionModel, imported?: ParsedYamlSummary,
    removing?: ProfileSubscriptionModel): Promise<string> {
    const en: boolean = this.localeLang === 'en_US';
    const before: ProfileSubscriptionModel | null = this.getCurrentProfile();
    if (this.routeBusy || this.restoring || this.updatingOverrides || target.isUpdating || before?.isUpdating) {
      return this.profileError(this.profileBusyMessage());
    }
    const text: string = target.yamlContent;
    const original: string = before?.yamlContent ?? '';
    const managed: boolean = this.hasManagedRuntime();
    const running: boolean = this.isRunning;
    const live: boolean = managed && running;
    const mode: OutboundModeType = this.outboundMode;
    const session: string = live ? this.vpnManager.getRuntimeStatus().sessionId : '';
    const stale: string = en ? 'Profile or connection changed. Please retry.' : '配置或连接状态已变更，请重试。';
    const current = (): boolean => this.getCurrentProfile() === before && (before?.yamlContent ?? '') === original &&
      (imported !== undefined || this.profiles.includes(target)) && target.yamlContent === text &&
      this.isRunning === running && !this.isVpnTransitioning && this.outboundMode === mode &&
      this.hasManagedRuntime() === managed && (!live || this.vpnManager.getRuntimeStatus().sessionId === session);
    this.pendingProfileId = target.id;
    let committed: boolean = false;
    let deferred: boolean = live || (!imported && ProfileAnalysis.isLarge(text));
    if (deferred) { this.notify(false); }
    try {
      let source: RuntimeProfile;
      if (imported) { source = { yaml: text, parsed: imported }; }
      else if (ProfileAnalysis.isLarge(text)) { source = await ProfileAnalysis.source(text); }
      else { source = RuntimeConfig.source(text); }
      let summary: ParsedYamlSummary = source.parsed;
      if (!summary.valid && this.core.hasOfflineNativeProbes()) {
        if (!deferred) { deferred = true; this.notify(false); }
        const native: ParsedYamlSummary | null = await this.parseWithNativeFallback(source.yaml, summary);
        if (native) { summary = native; }
      }
      if (!current()) { return this.profileError(stale); }
      if (!summary.valid) {
        return this.profileError(summary.errorMessage || (en ? 'Check the profile before switching.' : '请检查配置后再切换。'));
      }
      if (live) {
        if (!await this.vpnManager.isSessionHealthy()) {
          return this.profileError(en ? 'VPN controller unavailable. No changes saved.' : 'VPN 控制器不可用，未保存修改。');
        }
        if (!current()) { return this.profileError(stale); }
        const policy: LexiRuntimePolicy = this.runtimePolicy(summary, target.id, '', '', summary.mixedPort);
        const yaml: string = await ProfileAnalysis.attach(source.yaml, policy);
        if (!current()) { return this.profileError(stale); }
        const exit: string = mode === 'global' ? (policy.selections['GLOBAL'] ?? '') : '';
        await this.vpnManager.reloadRuntimeConfig(yaml, policy.selections, mode, exit ? 'GLOBAL' : '', exit, true, true);
        if (!current()) { return this.profileError(stale); }
      } else if (!managed) {
        // Keep the legacy local-core stop semantics when deleting a running profile.
        if (removing && running && !this.toggleRunning()) { return this.profileError(this.lastOperationError); }
        const error: string = this.prepareProfileChange(source.yaml, target.id);
        if (error) { return this.profileError(error); }
      }
      if (imported) { this.profiles.push(target); }
      if (removing) { this.removeProfileData(removing.id); }
      this.currentProfileId = target.id;
      this.chainConnected = false;
      this.connectedChainGroup = '';
      this.connectedChainNames = [];
      this.applyParsedProfileToRuntime(summary);
      if (live) {
        this.resetLiveConnections();
        this.refreshOutboundIp();
      }
      this.lastOperationError = '';
      committed = true;
      return '';
    } catch (_error) {
      if (!current()) { return this.profileError(stale); }
      return this.profileError(live ?
        (en ? 'Profile switch was not confirmed. Check the connection and retry.' : '内核未确认配置切换，请检查连接后重试。') :
        (en ? 'Could not open the profile. Check the configuration.' : '无法打开配置，请检查配置内容。'));
    } finally {
      this.pendingProfileId = '';
      if (removing && committed) { this.persistState(); }
      if (committed || deferred) { this.notify(committed && !removing); }
    }
  }

  private prepareProfileChange(yaml: string, profileId: string = this.currentProfileId): string {
    if (!this.isRunning) { this.chainConnected = false; return ''; }
    if (this.hasManagedRuntime()) {
      this.chainConnected = false;
      return '';
    }
    if (this.chainConnected) {
      const error: string = this.disconnectProxyChain();
      if (error.length > 0) { return error; }
    }
    const error: string = this.core.execute(CoreMethodNames.CONFIG_VALIDATE, JSON.stringify({ yaml: this.runtimeYaml(yaml, '', undefined, profileId) }));
    if (error.length > 0) { return error; }
    return this.setupRuntimeYaml(yaml, profileId);
  }

  private async normalizeAndConvertProfileContent(rawInput: string): Promise<LexiProfileParseOutcome> {
    const input: ProfileInput = await ProfileAnalysis.input(rawInput);
    const yamlContent: string = input.yaml;
    let summary: ParsedYamlSummary = input.summary;
    if (input.conversionError) {
      return { ok: false, yamlContent: yamlContent, summary: summary, errorMessage: input.conversionError };
    }
    if (!summary.valid) {
      const nativeSummary: ParsedYamlSummary | null = await this.parseWithNativeFallback(yamlContent, summary);
      if (nativeSummary !== null && nativeSummary.valid) {
        summary = nativeSummary;
      }
    }
    if (!summary.valid) {
      return {
        ok: false,
        yamlContent: yamlContent,
        summary: summary,
        errorMessage: summary.errorMessage.length > 0 ? summary.errorMessage : '配置内容无效，请输入完整的 Clash YAML 或支持的节点链接'
      };
    }
    return {
      ok: true,
      yamlContent: yamlContent,
      summary: summary,
      errorMessage: ''
    };
  }

  private validateProfileHints(p: ProfileSubscriptionModel): void {
    if (p.savedChains !== undefined) {
      p.savedChains = ChainPlans.valid(p.savedChains) ?
        p.savedChains.map((plan: ProxyChainPlan): ProxyChainPlan => ChainPlans.copy(plan)) : undefined;
    }
    if (p.suggestedLabel !== undefined) {
      p.suggestedLabel = SubscriptionHeaders.safeLabel(p.suggestedLabel) || undefined;
    }
    if (!SubscriptionHeaders.validInterval(p.suggestedIntervalMinutes ?? 0)) {
      p.suggestedIntervalMinutes = undefined;
    }
    if (typeof p.usageReported !== 'boolean') { p.usageReported = undefined; }
  }

  useSuggestedInterval(profileId: string, expected: number): boolean {
    const profile: ProfileSubscriptionModel | undefined = this.profiles.find(
      (item: ProfileSubscriptionModel): boolean => item.id === profileId);
    if (!profile || profile.isUpdating || profile.sourceType !== 'url' ||
      profile.suggestedIntervalMinutes !== expected || !SubscriptionHeaders.validInterval(expected)) { return false; }
    this.updateProfileSyncPolicy(profileId, profile.updateChannel ?? 'auto', true, expected);
    return true;
  }

  updateProfileSyncPolicy(
    profileId: string,
    channel: SubscriptionUpdateChannel,
    autoUpdate: boolean,
    intervalMinutes: number
  ): void {
    for (let i: number = 0; i < this.profiles.length; i++) {
      if (this.profiles[i].id === profileId) {
        const p: ProfileSubscriptionModel = this.profiles[i];
        p.updateChannel = channel;
        p.autoUpdate = autoUpdate && intervalMinutes > 0;
        p.autoUpdateIntervalMinutes = intervalMinutes > 0 ? intervalMinutes : 1440;
        if (p.autoUpdate && (p.lastUpdatedTimestamp === undefined || p.lastUpdatedTimestamp <= 0)) {
          p.lastUpdatedTimestamp = Date.now();
        }
        this.notify();
        return;
      }
    }
  }

  async updateAllSubscriptionsAsync(retry: boolean = false): Promise<void> {
    await this.subscriptionUpdates.run(this.profiles, retry,
      (p: ProfileSubscriptionModel): boolean => this.profiles.includes(p),
      (p: ProfileSubscriptionModel): Promise<string> => this.syncProfileById(p.id),
      (): void => { this.notify(false); });
  }

  async checkAndRunAutoUpdateProfilesAsync(nowMs: number = Date.now()): Promise<number> {
    if (this.startupTask) { await this.startupTask; }
    if (this.autoUpdateInFlight || this.subscriptionUpdates.progress?.running) { return 0; }
    const due: ProfileSubscriptionModel[] = this.profiles.filter(
      (p: ProfileSubscriptionModel): boolean => SubscriptionUpdates.due(p, nowMs));
    if (due.length === 0) { return 0; }
    this.autoUpdateInFlight = true;
    let updatedCount: number = 0;
    let failedCount: number = 0;
    try {
      for (const p of due) {
        // A pending profile may have been disabled, edited, refreshed or replaced by a backup.
        if (!this.profiles.includes(p) || !SubscriptionUpdates.due(p, nowMs)) { continue; }
        const error: string = await this.syncProfileById(p.id, true);
        if (!this.profiles.includes(p)) { continue; }
        if (!error) { updatedCount++; }
        else { failedCount++; }
      }
      if (updatedCount > 0) {
        this.appendLog('info', 'Profile', 'AutoSync', '已静默自动更新 ' + updatedCount + ' 份订阅配置');
      }
      if (failedCount > 0) {
        this.appendLog('warning', 'Profile', 'AutoSync', failedCount + ' 份订阅未能自动更新，请在配置页查看原因');
      }
    } finally {
      this.autoUpdateInFlight = false;
    }
    return updatedCount;
  }

  countSavedChoices(profileId: string): number {
    return this.selections.filter((pick: LexiSavedProxySelection): boolean => pick.profileId === profileId).length;
  }

  async reviewSavedChoices(profileId: string): Promise<ChoiceReview | null> {
    const profile: ProfileSubscriptionModel | undefined = this.profiles.find(
      (item: ProfileSubscriptionModel): boolean => item.id === profileId);
    if (!profile) { return null; }
    const text: string = profile.yamlContent;
    const original: LexiSavedProxySelection[] = this.selections;
    const saved: LexiSavedProxySelection[] = original.filter(
      (choice: LexiSavedProxySelection): boolean => choice.profileId === profileId);
    const report: ChoiceReport = await ProfileAnalysis.choices(text, saved);
    const sameProfile = (): boolean => this.profiles.includes(profile) && profile.yamlContent === text;
    if (!sameProfile() || this.selections !== original) { return null; }

    // Retain exact identities inside the review. Display names can be masked or
    // truncated, and must never determine which preference gets removed.
    const obsolete: Set<LexiSavedProxySelection> = new Set<LexiSavedProxySelection>();
    for (const item of report.unavailable) { obsolete.add(saved[item.index]); }
    const next: LexiSavedProxySelection[] = original.filter(
      (choice: LexiSavedProxySelection): boolean => !obsolete.has(choice));
    const stale: string = this.localeLang === 'en_US' ? 'Profile or choices changed. Run the check again.' :
      '配置或选择已变化，请重新检查。';
    let used: boolean = false;
    const change = (undo: boolean): string => {
      if (!obsolete.size || !sameProfile() || used !== undo || this.selections !== (undo ? next : original)) {
        return stale;
      }
      if (this.routeBusy || profile.isUpdating || this.restoring) { return this.profileBusyMessage(); }
      used = true;
      this.selections = undo ? original : next;
      this.notify();
      return '';
    };
    return { report: report, forget: (): string => change(false), undo: (): string => change(true) };
  }

  private subscriptionTargets(profileId: string): string[] {
    return OverrideRules.effective(this.overrideRules, profileId)
      .map((rule: OverrideRuleItem): string => rule.targetGroup);
  }

  private subscriptionGuard(target: ProfileSubscriptionModel): () => boolean {
    const yaml: string = target.yamlContent;
    const url: string = target.url;
    const stamp: number = target.lastUpdatedTimestamp ?? 0;
    const edit: number = target.lastEditedTimestamp ?? 0;
    const channel: SubscriptionUpdateChannel = target.updateChannel ?? 'auto';
    const local: string = JSON.stringify(target.localProxyNames ?? null);
    const rules: string = JSON.stringify(OverrideRules.lines(this.overrideRules, target.id));
    return (): boolean => this.profiles.includes(target) && target.url === url && target.yamlContent === yaml &&
      (target.lastUpdatedTimestamp ?? 0) === stamp && (target.lastEditedTimestamp ?? 0) === edit &&
      (target.updateChannel ?? 'auto') === channel &&
      JSON.stringify(target.localProxyNames ?? null) === local &&
      JSON.stringify(OverrideRules.lines(this.overrideRules, target.id)) === rules;
  }

  getProfileVersions(profileId: string): ProfileVersionInfo[] {
    return this.profileVersions.list(profileId);
  }

  clearProfileVersions(profileId: string): void {
    this.profileVersions.clear(profileId);
    this.notify(false);
  }

  async previewProfileVersionAsync(profileId: string, versionId: number): Promise<SubscriptionReview> {
    const en: boolean = this.localeLang === 'en_US';
    const stale: string = en ? 'Version unavailable or profile changed. Reopen the history.' :
      '历史版本已失效或配置已变更，请重新查看历史。';
    const target: ProfileSubscriptionModel | undefined = this.profiles.find(
      (item: ProfileSubscriptionModel): boolean => item.id === profileId);
    const entry: ProfileVersion | undefined = this.profileVersions.find(profileId, versionId);
    if (!target || !entry || target.yamlContent === entry.yaml) { throw new Error(stale); }
    if (target.isUpdating) { throw new Error(en ? 'Wait for the update to finish.' : '请等更新完成后再试。'); }
    const unchanged = this.subscriptionGuard(target);
    const current = (): boolean => unchanged() && this.profileVersions.find(profileId, versionId) === entry;
    let summary: ParsedYamlSummary;
    let report: SubscriptionReport;
    try {
      // Restore the original bytes and pin order. A subscription download or another local merge
      // would change the reviewed version and could silently remove locally deleted nodes.
      summary = await ProfileAnalysis.parse(entry.yaml);
      if (!summary.valid) {
        const native: ParsedYamlSummary | null = await this.parseWithNativeFallback(entry.yaml);
        if (!native || !native.valid) { throw new Error('invalid'); }
        summary = native;
      }
      report = await ProfileAnalysis.compare(target, entry.yaml, summary, null, 0, this.selections,
        this.favoriteNodeNames, this.subscriptionTargets(profileId));
      report.restore = {
        version: ProfileVersions.summary(entry), currentLocal: ProfileVersions.localCount(target.localProxyNames),
        canUndo: ProfileVersions.canSave(target), remote: target.sourceType === 'url'
      };
    } catch (_error) {
      throw new Error(en ? 'Unable to compare this version. The profile was kept.' : '无法比较此版本，原配置未修改。');
    }
    if (!current() || target.isUpdating) { throw new Error(stale); }
    let consumed: boolean = false;
    return {
      report: report,
      apply: async (): Promise<string> => {
        if (consumed || !current() || target.isUpdating) { return stale; }
        consumed = true;
        target.isUpdating = true;
        this.notify(false);
        try {
          return await this.applyProfileCandidate(target, null, entry.yaml, summary, ProfileVersions.copyNames(entry.local), current);
        } finally {
          target.isUpdating = false;
          this.notify();
        }
      }
    };
  }

  /**
   * Fetch once and review the exact candidate, including the same local-node merge as normal sync.
   * No profile state, timestamps, selections or VPN settings change until apply() is called.
   */
  async previewSubscriptionAsync(profileId: string): Promise<SubscriptionReview> {
    const target: ProfileSubscriptionModel | undefined = this.profiles.find(
      (item: ProfileSubscriptionModel): boolean => item.id === profileId);
    const english: boolean = this.localeLang === 'en_US';
    const stale: string = english ? 'Profile changed. Preview the update again.' : '配置已变更，请重新预览。';
    if (!target || target.sourceType !== 'url' || !target.url.trim()) {
      throw new Error(english ? 'A remote subscription is required.' : '仅远程订阅支持预览。');
    }
    if (target.isUpdating) {
      throw new Error(english ? 'An update is already in progress.' : '订阅正在更新，请稍后重试。');
    }
    const url: string = target.url;
    const channel: SubscriptionUpdateChannel = target.updateChannel ?? 'auto';
    const isCurrent = this.subscriptionGuard(target);
    const downloadFailure: string = english ? 'Download failed. Check your connection and update channel.' :
      '订阅下载失败，请检查网络连接与更新通道。';
    let response: SubscriptionFetchResult;
    try {
      response = await this.core.fetchSubscriptionFromUrl(url, channel, this.isRunning ? this.mixedPort : 0);
    } catch (_error) {
      throw new Error(downloadFailure);
    }
    if (!response.ok) { throw new Error(downloadFailure); }
    const invalid: string = english ? 'Cannot compare this subscription. The profile was not changed.' :
      '无法解析或合并此订阅，原配置未修改。';
    let converted: LexiProfileParseOutcome;
    try {
      converted = await this.normalizeAndConvertProfileContent(response.yamlContent);
    } catch (_error) {
      throw new Error(invalid);
    }
    if (!isCurrent() || target.isUpdating) { throw new Error(stale); }
    if (!converted.ok) { throw new Error(invalid); }
    return this.reviewDownloaded({
      target: target, response: response, converted: converted, isCurrent: isCurrent,
      english: english, invalid: invalid, stale: stale
    }, []);
  }

  private async reviewDownloaded(download: DownloadedSubscription, choices: number[]): Promise<SubscriptionReview> {
    const target: ProfileSubscriptionModel = download.target;
    const converted: LexiProfileParseOutcome = download.converted;
    const response: SubscriptionFetchResult = download.response;
    const english: boolean = download.english;
    const stale: string = download.stale;
    const isCurrent = download.isCurrent;
    if (!isCurrent() || target.isUpdating) { throw new Error(stale); }
    let prepared: LexiPreparedSubscription;
    let report: SubscriptionReport;
    let resolved: ResolvedLocalGroups;
    try { resolved = this.resolveLocalGroups(target, converted, choices); }
    catch (_error) { throw new Error(download.invalid); }
    if (resolved.change && !resolved.change.destination) {
      throw new Error(english ? 'No manual group is available for your local nodes. The profile was kept.' :
        '新订阅中没有可供本地节点使用的手动策略组，已保留原配置。');
    }
    try {
      prepared = await this.prepareSubscriptionUpdate(target, converted, resolved.names);
      report = await ProfileAnalysis.compare(target, prepared.yaml, prepared.summary, response,
        prepared.local.prepend.length + prepared.local.append.length, this.selections, this.favoriteNodeNames,
        this.subscriptionTargets(target.id));
      if (resolved.change) { report.reassigned = SubscriptionDiff.displayMoves(resolved.change); }
    } catch (_err) {
      // YAML parser errors can include raw subscription content.
      throw new Error(download.invalid);
    }
    if (!isCurrent() || target.isUpdating) { throw new Error(stale); }
    let consumed: boolean = false;
    let replacing: boolean = false;
    const usable = (): boolean => !consumed && !replacing && isCurrent() && !target.isUpdating;
    const review: SubscriptionReview = {
      report: report,
      apply: async (confirmReassignment: boolean = false): Promise<string> => {
        if (!usable()) { return stale; }
        if (resolved.change && !confirmReassignment) { return SubscriptionUpdates.describe('localGroup', english); }
        consumed = true;
        target.isUpdating = true;
        this.notify(false);
        try {
          return await this.applyProfileCandidate(target, response, prepared.yaml, prepared.summary, prepared.local, isCurrent);
        } finally {
          target.isUpdating = false;
          this.notify();
        }
      }
    };
    if (resolved.change && resolved.change.groups.length > 1) {
      const options: number = resolved.change.groups.length;
      const selected: number[] = resolved.change.moves.map((move: LocalGroupMove): number => move.target);
      review.reassign = async (sourceIndex: number, targetIndex: number): Promise<SubscriptionReview> => {
        if (!usable() || !Number.isInteger(sourceIndex) || !Number.isInteger(targetIndex) ||
          sourceIndex < 0 || sourceIndex >= selected.length || targetIndex < 0 || targetIndex >= options) {
          throw new Error(stale);
        }
        if (selected[sourceIndex] === targetIndex) { return review; }
        replacing = true;
        try {
          const next: number[] = selected.slice();
          next[sourceIndex] = targetIndex;
          // Recompute the whole diff from the same download. An older confirmation
          // can neither race this operation nor install the previous destination.
          const replacement: SubscriptionReview = await this.reviewDownloaded(download, next);
          consumed = true;
          return replacement;
        } finally {
          replacing = false;
        }
      };
    }
    return review;
  }

  async syncProfileById(profileId: string, scheduled: boolean = false): Promise<string> {
    const target: ProfileSubscriptionModel | undefined = this.profiles.find(
      (profile: ProfileSubscriptionModel): boolean => profile.id === profileId);
    const en: boolean = this.localeLang === 'en_US';
    if (!target || target.sourceType !== 'url' || !target.url.trim()) {
      return en ? 'A remote subscription is required.' : '仅远程订阅支持更新。';
    }
    if (target.isUpdating) { return en ? 'Update in progress.' : '订阅正在更新。'; }
    const channel: SubscriptionUpdateChannel = target.updateChannel ?? 'auto';
    const url: string = target.url;
    const schedule: number = ProfileSummary.nextSync(target);
    const current = (): boolean => this.profiles.includes(target) && target.url === url &&
      (target.updateChannel ?? 'auto') === channel && (!scheduled || ProfileSummary.nextSync(target) === schedule);
    const fail = (issue: SubscriptionIssue, message: string = '', status: number = 0): string => {
      if (this.profiles.includes(target)) { this.subscriptionUpdates.record(profileId, issue, scheduled, status); }
      return message || SubscriptionUpdates.describe(issue, en);
    };
    target.isUpdating = true;
    this.notify(false);
    let phase: SubscriptionIssue = 'network';
    try {
      const proxyPort: number = this.isRunning ? this.mixedPort : 0;
      const response: SubscriptionFetchResult = await this.core.fetchSubscriptionFromUrl(url, channel, proxyPort);
      if (!current()) { return fail('changed'); }
      if (!response.ok) {
        if (channel === 'proxy' && proxyPort <= 0) { return fail('proxy'); }
        const code: RegExpMatchArray | null = response.errorMessage.match(/HTTP [0-9]{3}/);
        return fail('network', code ? code[0] + ' · ' + SubscriptionUpdates.describe('network', en) : '',
          code ? Number(code[0].slice(5)) : 0);
      }
      phase = 'format';
      const converted: LexiProfileParseOutcome = await this.normalizeAndConvertProfileContent(response.yamlContent);
      if (!current()) { return fail('changed'); }
      if (!converted.ok) { return fail('format'); }
      // Local proxy imports made during the download are included in the merge.
      const resolved: ResolvedLocalGroups = this.resolveLocalGroups(target, converted);
      if (resolved.change) { return fail('localGroup'); }
      const unchanged = this.subscriptionGuard(target);
      const prepared: LexiPreparedSubscription = await this.prepareSubscriptionUpdate(target, converted, resolved.names);
      if (!unchanged() || !current()) { return fail('changed'); }
      phase = 'apply';
      const error: string = await this.applyProfileCandidate(target, response, prepared.yaml, prepared.summary, prepared.local,
        (): boolean => unchanged() && current());
      if (!error) { return ''; }
      if (!current() || !unchanged()) { return fail('changed', error); }
      const missing: string[] = SubscriptionDiff.removedTargets(target.yamlContent, prepared.yaml, prepared.summary,
        this.subscriptionTargets(profileId));
      return fail(missing.length ? 'overrides' : 'apply', error);
    } catch (_error) {
      return fail(phase);
    } finally {
      target.isUpdating = false;
      this.notify();
    }
  }

  private resolveLocalGroups(
    target: ProfileSubscriptionModel, converted: LexiProfileParseOutcome, choices: number[] = []
  ): ResolvedLocalGroups {
    // Read the latest edits after the download, including changes made while it was in flight.
    const local: LocalProxyNames = target.localProxyNames ??
      YamlProfileParser.inferLegacyLocalProxyNames(target.yamlContent, converted.summary.parsedNodes);
    return LocalProxyGroups.forUpdate(local, converted.summary.parsedGroups, choices);
  }

  private async prepareSubscriptionUpdate(
    target: ProfileSubscriptionModel, converted: LexiProfileParseOutcome, local: LocalProxyNames
  ): Promise<LexiPreparedSubscription> {
    if (!local.prepend.length && !local.append.length) {
      return { yaml: converted.yamlContent, local: local, summary: converted.summary };
    }
    const merged: MergedProfile | null = await ProfileAnalysis.merge(target.yamlContent, converted.yamlContent,
      converted.summary.proxiesCount, local);
    if (!merged) { throw new Error('无法合并本地节点'); }
    return { yaml: merged.yaml, local: local, summary: merged.summary };
  }

  // Local restores, preview confirmation, one-tap updates and scheduled updates share this transaction.
  private async applyProfileCandidate(target: ProfileSubscriptionModel, response: SubscriptionFetchResult | null,
    finalYaml: string, parsed: ParsedYamlSummary, local: LocalProxyNames | undefined,
    isCurrent: () => boolean, localEdit: ProfileEditKind = 'restore'): Promise<string> {
    const en: boolean = this.localeLang === 'en_US';
    const stale: string = en ? 'Profile or rules changed. Please retry.' : '配置或覆写规则已变更，请重试。';
    if (!isCurrent()) { return stale; }
    if (target.yamlContent === finalYaml) {
      if (!response) { return stale; }
      // Subscription details can change without touching the running tunnel or measurements.
      target.localProxyNames = local;
      this.updateSubscriptionInfo(target, response);
      return '';
    }
    const missing: string[] = SubscriptionDiff.removedTargets(target.yamlContent, finalYaml, parsed,
      this.subscriptionTargets(target.id));
    if (missing.length) {
      return en ? 'Update removes an override target. Edit the override first.' :
        '更新会移除覆写规则使用的出站策略，请先调整覆写。';
    }
    const active: boolean = this.currentProfileId === target.id;
    if (this.updatingOverrides || (active && this.routeBusy) || this.pendingProfileId === target.id) {
      return en ? 'Wait for the connection to settle and retry.' : '连接或规则正在切换，请稍后重试。';
    }
    const live: boolean = active && this.isRunning && this.hasManagedRuntime();
    try {
      if (live) {
        const reason: string = await this.loadCandidateAsync(target, finalYaml, isCurrent, parsed);
        if (reason) { return reason; }
        if (!isCurrent() || this.currentProfileId !== target.id) { return stale; }
      } else if (active && !this.hasManagedRuntime()) {
        const error: string = this.prepareProfileChange(finalYaml);
        if (error) { return en ? 'The core rejected the update. The profile was kept.' : '内核未接受更新，原配置未修改。'; }
      }
    } catch (_error) {
      return en ? 'Could not apply the update. The profile was kept.' : '更新未能生效，原配置未修改。';
    }
    this.profileVersions.save(target, finalYaml, response ? 'update' : localEdit);
    this.delayTests.forget(target.id);
    target.localProxyNames = local;
    target.yamlContent = finalYaml;
    target.groupsCount = parsed.groupsCount;
    target.proxiesCount = parsed.proxiesCount;
    target.rulesCount = parsed.rulesCount;
    if (response) { this.updateSubscriptionInfo(target, response); }
    else { this.markProfileEdited(target); }
    if (active) {
      this.applyParsedProfileToRuntime(parsed);
      if (live) { this.refreshOutboundIp(); }
    }
    return '';
  }

  private updateSubscriptionInfo(target: ProfileSubscriptionModel, response: SubscriptionFetchResult): void {
    this.subscriptionUpdates.forget(target.id);
    target.usedUploadBytes = response.uploadBytes;
    target.usedDownloadBytes = response.downloadBytes;
    target.totalBytes = response.totalBytes;
    target.expireTimestamp = response.expireTimestamp;
    target.usageReported = response.usageReported;
    target.suggestedLabel = response.suggestedLabel;
    target.suggestedIntervalMinutes = response.suggestedIntervalMinutes;
    target.lastUpdatedTimestamp = Date.now();
    target.lastEditedTimestamp = undefined;
    target.lastUpdatedText = response.usedChannel === 'proxy' ? '刚刚（代理）' : '刚刚';
  }

  async addNewProfile(label: string, url: string, sourceType: ProfileSourceKind, customYaml: string): Promise<string> {
    let yamlContent: string = customYaml;
    let response: SubscriptionFetchResult | null = null;

    if (sourceType === 'url') {
      const proxyPort: number = this.isRunning ? this.mixedPort : 0;
      const fetchRes: SubscriptionFetchResult = await this.core.fetchSubscriptionFromUrl(url, 'auto', proxyPort);
      if (!fetchRes.ok) {
        return fetchRes.errorMessage;
      }
      yamlContent = fetchRes.yamlContent;
      response = fetchRes;
    } else if (sourceType === 'file') {
      if (yamlContent.trim().length === 0) {
        return '请粘贴或输入有效的 YAML 配置或节点链接';
      }
    } else {
      if (yamlContent.trim().length === 0) {
        yamlContent = YamlProfileParser.getBlankCustomYaml();
      }
    }

    const converted: LexiProfileParseOutcome = await this.normalizeAndConvertProfileContent(yamlContent);
    if (!converted.ok) {
      return converted.errorMessage;
    }
    const newProf: ProfileSubscriptionModel = this.profileFromInput(label, url, sourceType, converted, response);
    return this.activateProfile(newProf, converted.summary);
  }

  private profileSerial: number = 0;

  private profileFromInput(label: string, url: string, sourceType: ProfileSourceKind, converted: LexiProfileParseOutcome,
    response: SubscriptionFetchResult | null): ProfileSubscriptionModel {
    const id: string = 'prof_' + Date.now() + '_' + Math.floor(Math.random() * 1000000) + '_' + (++this.profileSerial);
    const yamlContent: string = converted.yamlContent;
    const summary: ParsedYamlSummary = converted.summary;

    const finalLabel: string = label.trim().length > 0
      ? label.trim()
      : (sourceType === 'custom' ? '自定义配置' : `配置 ${this.profiles.length + 1}`);

    const newProf: ProfileSubscriptionModel = {
      id: id,
      label: finalLabel,
      sourceType: sourceType,
      url: sourceType === 'url' ? url.trim() : '',
      usedUploadBytes: 0,
      usedDownloadBytes: 0,
      totalBytes: 0,
      expireTimestamp: 0,
      lastUpdatedText: '刚刚',
      lastUpdatedTimestamp: Date.now(),
      updateChannel: 'auto',
      autoUpdate: sourceType === 'url',
      autoUpdateIntervalMinutes: 1440,
      isUpdating: false,
      groupsCount: summary.groupsCount,
      proxiesCount: summary.proxiesCount,
      rulesCount: summary.rulesCount,
      yamlContent: yamlContent
    };

    if (response) {
      this.updateSubscriptionInfo(newProf, response);
      newProf.localProxyNames = { prepend: [], append: [] };
    }
    return newProf;
  }

  openSubscriptionImports(input: string): SubscriptionImportReview {
    return SubscriptionImports.open(input, (): ProfileSubscriptionModel[] => this.profiles,
      (address: string, name: string, channel: SubscriptionUpdateChannel): Promise<ProfileFetch> =>
        this.downloadImport(address, name, channel),
      (chosen: StagedProfile[]): string => this.commitImports(chosen), this.localeLang === 'en_US');
  }

  private async downloadImport(address: string, name: string, channel: SubscriptionUpdateChannel): Promise<ProfileFetch> {
    const port: number = this.isRunning ? this.mixedPort : 0;
    if (channel === 'proxy' && port <= 0) { return { error: 'proxy' }; }
    const response: SubscriptionFetchResult = await this.core.fetchSubscriptionFromUrl(address, channel, port);
    if (!response.ok) { return { error: 'network' }; }
    try {
      const converted: LexiProfileParseOutcome = await this.normalizeAndConvertProfileContent(response.yamlContent);
      const summary: ParsedYamlSummary = converted.summary;
      if (!converted.ok || !(summary.proxiesCount || summary.groupsCount || summary.rulesCount)) {
        return { error: 'format' };
      }
      const profile: ProfileSubscriptionModel = this.profileFromInput(name, address, 'url', converted, response);
      profile.autoUpdate = false;
      profile.updateChannel = channel;
      return { item: { profile: profile, summary: summary } };
    } catch (_error) { return { error: 'format' }; }
  }

  private commitImports(chosen: StagedProfile[]): string {
    const en: boolean = this.localeLang === 'en_US';
    const first: boolean = this.profiles.length === 0;
    if (!chosen.length || this.routeBusy || this.updatingOverrides || this.restoring || this.startupTask ||
      (first && this.isRunning)) { return this.profileBusyMessage(); }
    const next: LexiPersistedState = this.snapshot();
    next.profiles = this.profiles.concat(chosen.map((entry: StagedProfile): ProfileSubscriptionModel => entry.profile));
    const ids: Set<string> = new Set<string>(next.profiles.map((item: ProfileSubscriptionModel): string => item.id));
    if (ids.size !== next.profiles.length) {
      return en ? 'Profile list changed. Recheck the links.' : '配置列表已变化，请重新检查链接。';
    }
    if (first) {
      next.currentProfileId = chosen[0].profile.id;
      if (next.networkSettings) { next.networkSettings.mixedPort = chosen[0].summary.mixedPort; }
    }
    // Commit all staged profiles together, keeping the current tunnel untouched.
    // A storage failure leaves the preview open and can be retried without a download.
    try {
      const staged: StagedState = this.repository.stageRestore(JSON.stringify(next));
      staged.commit();
    } catch (_error) {
      return en ? 'Could not save the profiles. Free up space and retry.' : '无法写入配置，请检查存储空间后重试。';
    }
    this.profiles = next.profiles;
    if (first) {
      this.currentProfileId = next.currentProfileId;
      this.applyParsedProfileToRuntime(chosen[0].summary);
    }
    this.notify(false);
    return '';
  }

  private localProxyNamesAfterEdit(
    profile: ProfileSubscriptionModel, nodes: ProxyNodeItem[], added?: LocalProxyNames, group: string = ''
  ): LocalProxyNames {
    const local: LocalProxyNames = profile.localProxyNames ?? YamlProfileParser.inferLegacyLocalProxyNames(profile.yamlContent);
    const prepend: Set<string> = new Set<string>(local.prepend.concat(added?.prepend ?? []));
    const append: Set<string> = new Set<string>(local.append.concat(added?.append ?? []));
    // Direct YAML edits have no sequence operation. Only names added by this edit are new local nodes.
    const previous: Set<string> = new Set<string>();
    if (added === undefined) {
      for (const node of YamlProfileParser.parseYaml(profile.yamlContent).parsedNodes) {
        previous.add(node.name);
      }
    }
    const next: LocalProxyNames = { prepend: [], append: [] };
    let beforeSubscription: boolean = true;
    for (const node of nodes) {
      if (prepend.has(node.name)) {
        next.prepend.push(node.name);
      } else if (append.has(node.name)) {
        next.append.push(node.name);
      } else if (added === undefined && !previous.has(node.name)) {
        (beforeSubscription ? next.prepend : next.append).push(node.name);
      } else {
        beforeSubscription = false;
      }
    }
    LocalProxyGroups.inherit(local, next, added, group);
    return next;
  }

  private async nativeYamlStatus(text: string): Promise<NativeYamlStatus> {
    // inspectProfile reads locally, without starting or reconfiguring the core.
    if (!this.core.isReady()) { return 'unavailable'; }
    try {
      const raw: string = await this.core.inspectProfileNative(text);
      if (!raw) { return 'unavailable'; }
      const result: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
      const error: Object = result['error'];
      if (typeof error === 'string' && error.length > 0) { return 'unreadable'; }
      if (Array.isArray(result['entries']) && Array.isArray(result['groups'])) { return 'readable'; }
    } catch (_error) { /* Older core builds may not implement offline inspection. */ }
    return 'unavailable';
  }

  openYamlSession(profileId: string): YamlSession | null {
    const target: ProfileSubscriptionModel | undefined = this.profiles.find(
      (p: ProfileSubscriptionModel): boolean => p.id === profileId);
    if (!target) { return null; }
    const original: string = target.yamlContent;
    const pins: string = JSON.stringify(target.localProxyNames ?? null);
    const unchanged = (): boolean => this.profiles.includes(target) && original === target.yamlContent &&
      JSON.stringify(target.localProxyNames ?? null) === pins;
    return {
      original: original,
      inspect: async (draft: string): Promise<YamlReview> => {
        const text: string = YamlProfileParser.normalizeInput(draft);
        const scan: YamlScan = await ProfileAnalysis.inspect(text);
        const parsed: ParsedYamlSummary = scan.summary;
        const nativeStatus: NativeYamlStatus = parsed.valid ? await this.nativeYamlStatus(text) : 'unavailable';
        const missing: string[] = SubscriptionDiff.removedTargets(original, text, parsed, this.subscriptionTargets(profileId));
        if (missing.length) {
          scan.issues.unshift({ kind: 'missingOverride', line: 0, relatedLine: 0, count: missing.length });
          scan.issueCount += missing.length;
        }
        const valid: boolean = parsed.valid && nativeStatus !== 'unreadable' && !missing.length;
        let consumed: boolean = false;
        return {
          valid: valid, nativeStatus: nativeStatus, nodes: parsed.proxiesCount, groups: parsed.groupsCount,
          rules: scan.ruleCount, issues: scan.issues, issueCount: scan.issueCount,
          save: async (): Promise<string> => {
            const en: boolean = this.localeLang === 'en_US';
            if (!valid) { return en ? 'Check the configuration before saving.' : '配置未通过检查，请修改后再保存。'; }
            if (consumed || !unchanged()) {
              return en ? 'The saved profile changed. Reopen the editor to avoid overwriting it.' :
                '原配置已变化，请重新打开编辑器，避免覆盖其他修改。';
            }
            if (target.isUpdating) { return en ? 'Wait for the update to finish.' : '请等更新完成后再保存。'; }
            if (target.yamlContent === text) { return ''; }
            consumed = true;
            target.isUpdating = true;
            this.notify(false);
            try {
              const local: LocalProxyNames | undefined = target.sourceType === 'url' ?
                this.localProxyNamesAfterEdit(target, parsed.parsedNodes) : undefined;
              return await this.applyProfileCandidate(target, null, text, parsed, local, this.subscriptionGuard(target), 'yaml');
            } catch (_error) {
              return en ? 'Could not save the profile. Review your local nodes.' : '保存失败，请检查本地节点配置。';
            } finally {
              target.isUpdating = false;
              this.notify();
            }
          }
        };
      }
    };
  }

  private markProfileEdited(profile: ProfileSubscriptionModel): void {
    profile.lastEditedTimestamp = Date.now();
    if (profile.sourceType !== 'url') {
      profile.lastUpdatedText = '刚刚';
      profile.lastUpdatedTimestamp = profile.lastEditedTimestamp;
    }
  }

  saveProfileYaml(profileId: string, newYaml: string, added?: LocalProxyNames): ParsedYamlSummary {
    newYaml = YamlProfileParser.normalizeInput(newYaml);
    const summary: ParsedYamlSummary = YamlProfileParser.parseYaml(newYaml);
    if (!summary.valid) {
      return summary;
    }
    const prof: ProfileSubscriptionModel | undefined = this.profiles.find(
      (profile: ProfileSubscriptionModel): boolean => profile.id === profileId);
    if (!prof) {
      summary.valid = false; summary.errorMessage = '配置不存在'; return summary;
    }
    if (this.pendingProfileId && (profileId === this.pendingProfileId || profileId === this.currentProfileId)) {
      summary.valid = false; summary.errorMessage = this.profileBusyMessage(); return summary;
    }
    let local: LocalProxyNames | undefined = undefined;
    if (prof.sourceType === 'url') {
      try {
        local = this.localProxyNamesAfterEdit(prof, summary.parsedNodes, added);
      } catch (error) {
        summary.valid = false;
        summary.errorMessage = (error as Error).message;
        return summary;
      }
    }
    if (this.currentProfileId === profileId && !this.hasManagedRuntime()) {
      const error: string = this.prepareProfileChange(newYaml);
      if (error.length > 0) { summary.valid = false; summary.errorMessage = error; return summary; }
    }
    if (prof.yamlContent !== newYaml) {
      this.profileVersions.save(prof, newYaml, added ? 'nodes' : 'yaml');
      this.delayTests.forget(profileId);
    }
    prof.localProxyNames = local;
    prof.yamlContent = newYaml;
    this.markProfileEdited(prof);
    prof.proxiesCount = summary.proxiesCount;
    prof.groupsCount = summary.groupsCount;
    prof.rulesCount = summary.rulesCount;
    if (this.currentProfileId === profileId) {
      this.applyParsedProfileToRuntime(summary);
      if (this.hasManagedRuntime()) {
        this.restartVpnAfterConfigChangeAsync();
      }
    }
    this.notify();
    return summary;
  }

  currentNodeDestination(chain: boolean): NodeDestination | null {
    const target: ProfileSubscriptionModel | null = this.getCurrentProfile();
    if (!target) { return null; }
    const yaml: string = target.yamlContent;
    const mode: OutboundModeType = this.outboundMode;
    const group: string = chain ? this.getProxyChainDraft().targetGroup : '';
    const reserved: string[] = this.proxyNodes.map((item: ProxyNodeItem): string => item.name);
    for (const item of this.proxyGroups) { reserved.push(item.name); }
    return {
      label: target.label + (chain ? ' · ' + (mode === 'global' ? 'GLOBAL' : group) : ''),
      reserved: reserved, groups: chain ? [] : this.proxyGroups
        .filter((g: ProxyGroupItem): boolean => g.groupType === 'Selector' && !g.hidden)
        .map((g: ProxyGroupItem): string => g.name),
      current: (): boolean => this.getCurrentProfile() === target && target.yamlContent === yaml &&
        (!chain || (this.outboundMode === mode && this.getProxyChainDraft().targetGroup === group))
    };
  }

  openNodeSession(profileId: string): NodeEditSession | null {
    const target: ProfileSubscriptionModel | undefined = this.profiles.find(
      (p: ProfileSubscriptionModel): boolean => p.id === profileId);
    if (!target) { return null; }
    const original: string = target.yamlContent;
    const pins: string = JSON.stringify(target.localProxyNames ?? null);
    const current = (): boolean => this.profiles.includes(target) && target.yamlContent === original &&
      JSON.stringify(target.localProxyNames ?? null) === pins;
    return {
      current: current,
      save: async (prepend: ClashProxyEntry[], append: ClashProxyEntry[], deleted: string[],
        destinations?: string[]): Promise<NodeEditReceipt> => {
        if (!current()) {
          return NodeEdits.failure(NodeEdits.describe('missing', this.localeLang === 'en_US'));
        }
        return this.editNodesAsync(profileId, prepend, append, deleted, undefined, destinations);
      }
    };
  }

  async importUriTextToProfileAsync(profileId: string, position: NodeInsertPosition, text: string): Promise<string> {
    const batch: ClashUriBatchResult = ClashUriParser.parseBatchUris(text);
    const result: NodeEditReceipt = await this.importNodesToProfileAsync(profileId, position, batch.entries);
    return result.error;
  }

  async importNodesToProfileAsync(profileId: string, position: NodeInsertPosition,
    entries: ClashProxyEntry[], intoChain: boolean = false, destination: string = ''): Promise<NodeEditReceipt> {
    if (!entries.length) {
      return NodeEdits.failure(this.localeLang === 'en_US' ? 'No valid nodes to import.' : '没有可导入的有效节点。');
    }
    if (intoChain && destination) { return NodeEdits.failure(NodeEdits.describe('group', this.localeLang === 'en_US')); }
    const groups: string[] = destination ? entries.map((_entry: ClashProxyEntry): string => destination) : [];
    return this.editNodesAsync(profileId, position === 'prepend' ? entries : [], position === 'append' ? entries : [],
      [], intoChain ? position : undefined, groups);
  }

  // Keep the node list and the chain draft aligned even when the input label
  // collides with an existing proxy, a group or a built-in outbound.
  private async editNodesAsync(profileId: string, prepend: ClashProxyEntry[], append: ClashProxyEntry[],
    deleted: string[], chainPosition?: NodeInsertPosition, destinations: string[] = []): Promise<NodeEditReceipt> {
    const en: boolean = this.localeLang === 'en_US';
    const stale: string = en ? 'Profile or chain changed. Please retry.' : '配置或代理链已变更，请重新尝试。';
    const target: ProfileSubscriptionModel | undefined = this.profiles.find(
      (p: ProfileSubscriptionModel): boolean => p.id === profileId);
    if (!target || (chainPosition && profileId !== this.currentProfileId)) { return NodeEdits.failure(stale); }
    if (!prepend.length && !append.length && !deleted.length) { return NodeEdits.failure(''); }
    if (target.isUpdating || this.restoring) {
      return NodeEdits.failure(en ? 'Wait for this profile to finish updating.' : '此配置正在更新，请稍后再试。');
    }
    const active: boolean = profileId === this.currentProfileId;
    const draft: LexiProxyChainDraft | undefined = chainPosition ? this.getProxyChainDraft() :
      this.chains.find((chain: LexiProxyChainDraft): boolean => chain.profileId === profileId);
    const before: string = JSON.stringify(draft ?? null);
    const mode: OutboundModeType = this.outboundMode;
    const group: string = chainPosition && mode !== 'global' ? (draft?.targetGroup ?? '') : '';
    if (chainPosition && (mode === 'direct' || (mode === 'rule' && !group))) {
      return NodeEdits.failure(en ? 'Select a manual group or global mode first.' : '请先选择手动策略组或切换为全局模式。');
    }
    const unchanged = this.subscriptionGuard(target);
    const current = (): boolean => unchanged() && !this.restoring && (this.currentProfileId === profileId) === active &&
      (!chainPosition || (mode === this.outboundMode && !this.routeBusy)) &&
      JSON.stringify(this.chains.find((chain: LexiProxyChainDraft): boolean => chain.profileId === profileId) ?? null) === before;
    target.isUpdating = true;
    this.notify(false);
    try {
      const plan: NodeProposal = await ProfileAnalysis.editNodes({
        original: target.yamlContent, prepend: prepend.slice(), append: append.slice(), deleted: deleted.slice(),
        targetGroup: group, destinations: destinations.slice()
      });
      if (!plan.summary || plan.problem !== 'none') { return NodeEdits.failure(NodeEdits.describe(plan.problem, en)); }
      if (!current()) { return NodeEdits.failure(stale); }
      const names: string[] = plan.local.prepend.concat(plan.local.append);
      const removed: Set<string> = new Set<string>(deleted);
      for (const name of names) { removed.delete(name); }
      if (draft?.nodeNames.some((name: string): boolean => removed.has(name))) {
        return NodeEdits.failure(en ? 'Remove this node from the chain draft first.' : '待删除的节点仍在代理链中，请先从代理链移除。');
      }
      if (chainPosition && draft) {
        const selected: ProxyGroupItem | undefined = plan.summary.parsedGroups.find(
          (g: ProxyGroupItem): boolean => g.name === group && g.groupType === 'Selector');
        const candidates: Set<string> = new Set<string>(selected?.nodeNames ?? []);
        const existing: Set<string> = new Set<string>(draft.nodeNames);
        const independent: Set<string> = new Set<string>();
        for (const node of plan.summary.parsedNodes) { if (node.port > 0) { independent.add(node.name); } }
        if (names.some((name: string): boolean => existing.has(name) || !independent.has(name) ||
          (mode !== 'global' && !candidates.has(name)))) {
          return NodeEdits.failure(NodeEdits.describe('group', en));
        }
      }
      if (plan.yaml === target.yamlContent) { return NodeEdits.failure(''); }
      if (await this.nativeYamlStatus(plan.yaml) === 'unreadable') {
        return NodeEdits.failure(NodeEdits.describe('format', en));
      }
      if (!current()) { return NodeEdits.failure(stale); }
      const local: LocalProxyNames | undefined = target.sourceType === 'url' ?
        this.localProxyNamesAfterEdit(target, plan.summary.parsedNodes, plan.local, group) : undefined;
      const error: string = await this.applyProfileCandidate(target, null, plan.yaml, plan.summary, local, current, 'nodes');
      if (error) { return NodeEdits.failure(error); }
      if (chainPosition && draft) {
        draft.nodeNames = chainPosition === 'prepend' ? names.concat(draft.nodeNames) : draft.nodeNames.concat(names);
      }
      this.appendLog('info', 'Profile', 'Nodes', 'Added ' + names.length + ', removed ' + plan.removed);
      return { error: '', added: names, renamed: plan.renamed, removed: plan.removed };
    } catch (_error) {
      return NodeEdits.failure(NodeEdits.describe('sequence', en));
    } finally {
      target.isUpdating = false;
      this.notify();
    }
  }

  applyProfileProxiesEdit(
    profileId: string,
    prepend: ClashProxyEntry[],
    append: ClashProxyEntry[],
    deleteNames: string[]
  ): string {
    const target: ProfileSubscriptionModel | undefined = this.profiles.find(
      (p: ProfileSubscriptionModel): boolean => p.id === profileId
    );
    if (target === undefined) {
      return '配置不存在';
    }
    const seqResult: ClashSeqEditResult = ClashUriParser.applyProxiesSequenceEdit(
      target.yamlContent, prepend, append, deleteNames
    );
    if (seqResult.errorMessage.length > 0) {
      return seqResult.errorMessage;
    }
    const saved: ParsedYamlSummary = this.saveProfileYaml(profileId, seqResult.yamlContent, seqResult.addedNames);
    if (!saved.valid) {
      return saved.errorMessage.length > 0 ? saved.errorMessage : '更新节点序列后 YAML 无效';
    }
    this.appendLog('info', 'Profile', target.label, `已更新节点（新增 ${seqResult.addedCount}，移除 ${seqResult.removedCount}）`);
    return '';
  }

  importNodesToProfile(
    profileId: string,
    position: 'prepend' | 'append',
    entries: ClashProxyEntry[]
  ): string {
    if (entries.length === 0) {
      return '没有可导入的有效节点';
    }
    return this.applyProfileProxiesEdit(
      profileId,
      position === 'prepend' ? entries : [],
      position === 'append' ? entries : [],
      []
    );
  }

  importUriTextToProfile(
    profileId: string,
    position: 'prepend' | 'append',
    rawInput: string
  ): string {
    const trimmed: string = rawInput.trim();
    if (trimmed.length === 0) {
      return '请输入或粘贴节点 URI 链接（支持 Base64 / 多行）';
    }
    const batch: ClashUriBatchResult = ClashUriParser.parseBatchUris(trimmed);
    if (batch.entries.length === 0) {
      return batch.errors.length > 0 ? batch.errors[0] : '未识别到有效节点链接';
    }
    return this.importNodesToProfile(profileId, position, batch.entries);
  }

  updateProfileDetails(profileId: string, name: string, position: number): string {
    const en: boolean = this.localeLang === 'en_US';
    const index: number = this.profiles.findIndex((p: ProfileSubscriptionModel): boolean => p.id === profileId);
    if (index < 0 || !Number.isInteger(position) || position < 0 || position >= this.profiles.length) {
      return en ? 'Profile list changed. Please reopen details.' : '配置列表已变更，请重新打开详情。';
    }
    const label: string = name.trim();
    if (label !== this.profiles[index].label && (!label || label.length > 80 || /[\x00-\x1f\x7f]/.test(label))) {
      return en ? 'Enter a name of 1–80 characters on one line.' : '请输入 1 至 80 个字符的单行名称。';
    }
    if (position === index && label === this.profiles[index].label) { return ''; }
    // Preserve the profile object. An in-flight subscription preview checks its identity.
    const next: ProfileSubscriptionModel[] = this.profiles.slice();
    const item: ProfileSubscriptionModel = next.splice(index, 1)[0];
    item.label = label;
    next.splice(position, 0, item);
    this.profiles = next;
    this.notify();
    return '';
  }

  async deleteProfile(profileId: string): Promise<string> {
    this.lastOperationError = '';
    const target: ProfileSubscriptionModel | undefined = this.profiles.find(
      (p: ProfileSubscriptionModel): boolean => p.id === profileId);
    if (!target) { return ''; }
    const active: boolean = this.currentProfileId === profileId;
    if ((active && this.routeBusy) || this.pendingProfileId === profileId || this.restoring || this.updatingOverrides) {
      return this.profileError(this.profileBusyMessage());
    }
    if (active) {
      const next: ProfileSubscriptionModel | undefined = this.profiles.find(
        (p: ProfileSubscriptionModel): boolean => p !== target);
      if (next) { return this.activateProfile(next, undefined, target); }
      if (this.isRunning) {
        if (this.hasManagedRuntime()) {
          await this.toggleRunningAsync();
          if (this.lastOperationError) { return this.lastOperationError; }
          if (this.isRunning || this.getCurrentProfile() !== target || this.profiles.length !== 1) {
            return this.profileError(this.profileBusyMessage());
          }
        } else if (!this.toggleRunning()) {
          return this.profileError(this.lastOperationError);
        }
      }
    }
    this.removeProfileData(profileId);
    if (this.profiles.length === 0) {
      this.currentProfileId = '';
      this.invalidateLiveConfig();
      this.delayTests.reset();
      this.nodeIndex.clear();
      this.indexedNodes = null;
      this.proxyNodes = [];
      this.proxyGroups = [];
      this.currentGroupId = '';
      this.chainConnected = false;
      this.connectedChainGroup = '';
      this.connectedChainNames = [];
    }
    this.persistState();
    this.notify(false);
    return '';
  }

  private removeProfileData(profileId: string): void {
    this.quickNodes.forget(profileId);
    this.profiles = this.profiles.filter((p: ProfileSubscriptionModel): boolean => p.id !== profileId);
    this.delayTests.forget(profileId);
    this.subscriptionUpdates.forget(profileId);
    this.profileVersions.clear(profileId);
    this.overrideRules = this.overrideRules.filter((rule: OverrideRuleItem): boolean => rule.profileId !== profileId);
    this.chains = this.chains.filter((draft: LexiProxyChainDraft): boolean => draft.profileId !== profileId);
    this.selections = this.selections.filter((saved: LexiSavedProxySelection): boolean => saved.profileId !== profileId);
  }

  closeConnectionById(connId: string): void {
    if (this.isRunning && this.hasManagedRuntime()) {
      this.vpnManager.closeConnection(connId).catch((err: Object): void => {
        this.lastOperationError = err instanceof Error ? err.message : String(err);
      });
    } else {
      this.lastOperationError = this.core.execute(CoreMethodNames.CONNECTION_CLOSE, JSON.stringify({ id: connId }));
      if (this.lastOperationError.length > 0) { return; }
    }
    const next: TrackerRecordItem[] = [];
    for (let i = 0; i < this.liveConnections.length; i++) {
      if (this.liveConnections[i].id !== connId) {
        next.push(this.liveConnections[i]);
      }
    }
    this.liveConnections = next;
    this.recentRequests = ConnectionMonitor.markClosed(this.recentRequests, connId);
    this.notify();
  }

  closeAllConnections(): void {
    if (this.isRunning && this.hasManagedRuntime()) {
      this.vpnManager.closeAllConnections().catch((err: Object): void => {
        this.lastOperationError = err instanceof Error ? err.message : String(err);
      });
    } else {
      this.lastOperationError = this.core.execute(CoreMethodNames.CONNECTION_CLOSE_ALL);
      if (this.lastOperationError.length > 0) { return; }
    }
    this.resetLiveConnections();
    this.notify();
  }

  private dnsHistoryEpoch: number = 0;
  private dnsRouteKey: string = '';
  private dnsRouteVersion: number = 0;
  private flushingDns: boolean = false;

  clearDnsHistory(): void {
    this.dnsHistoryEpoch++;
    this.dnsRouteKey = '';
    this.dnsQueries = [];
    this.dnsQueriesCount = 0;
    this.notify(false);
  }

  removeDnsRecord(id: string): void {
    this.dnsQueries = this.dnsQueries.filter((record: DnsQueryRecordItem): boolean => record.id !== id);
    this.dnsQueriesCount = this.dnsQueries.length;
    this.notify(false);
  }

  async flushDnsCacheAsync(): Promise<string> {
    const en: boolean = this.localeLang === 'en_US';
    if (!this.isRunning || this.isVpnTransitioning) {
      return en ? 'The core is not ready.' : '内核尚未就绪。';
    }
    if (this.flushingDns) { return en ? 'Already clearing cache.' : '正在清理缓存。'; }
    this.flushingDns = true;
    try {
      if (this.hasManagedRuntime()) {
        await this.vpnManager.flushDnsCache();
      } else if (this.core.execute(CoreMethodNames.DNS_CLEAR_CACHE)) {
        return en ? 'Could not clear DNS cache.' : '未能清理 DNS 缓存。';
      }
      return '';
    } catch (_err) {
      return en ? 'Could not clear DNS cache.' : '未能清理 DNS 缓存。';
    } finally {
      this.flushingDns = false;
    }
  }

  // Keep the existing combined action available. The diagnostics page also
  // provides individual controls for its in-memory history and the core cache.
  clearDnsCache(): void {
    if (!this.isRunning) { this.clearDnsHistory(); return; }
    this.flushDnsCacheAsync().then((error: string): void => {
      this.lastOperationError = error;
      if (!error) { this.clearDnsHistory(); } else { this.notify(false); }
    });
  }

  canQuerySystemDns(): boolean {
    return !this.isRunning && !this.hasManagedRuntime() && !this.isVpnTransitioning;
  }

  private async queryDnsOnce(domain: string, type: DnsQueryType, system: boolean, scope: string,
    en: boolean): Promise<DnsLookupResult> {
    const start: number = Date.now();
    const sample: DnsObservation = {
      domain: domain, qtype: type, scope: scope, durationMs: 0, answers: [], status: 0,
      initiator: system ? 'app' : (this.outboundMode === 'direct' ? 'direct' : 'proxy'),
      fakeMode: this.dnsEnhancedMode === 'fake-ip'
    };
    try {
      if (system) {
        const addresses: connection.NetAddress[] = await connection.getAddressesByNameWithOptions(domain, {
          family: type === 'A' ? connection.FamilyType.FAMILY_TYPE_IPV4 : connection.FamilyType.FAMILY_TYPE_IPV6
        });
        sample.durationMs = Date.now() - start;
        for (const item of addresses) {
          if (!item.address || sample.answers.some((entry: DnsAnswerItem): boolean => entry.data === item.address)) { continue; }
          sample.answers.push({ name: domain, type: type === 'A' ? 1 : 28, data: item.address, ttl: -1 });
        }
      } else {
        const resp: LexiDnsQueryResponse = await this.vpnManager.queryDns(domain, type);
        sample.answers = resp.answers;
        sample.durationMs = resp.durationMs;
        sample.status = resp.status;
        sample.truncated = resp.truncated;
      }
      return { record: DnsDiagnostics.record(sample, this.dnsQueries, en) };
    } catch (error) {
      sample.durationMs = Date.now() - start;
      sample.status = -1;
      const record: DnsQueryRecordItem = DnsDiagnostics.record(sample, this.dnsQueries, en);
      // The legacy single-query API forwards controller errors to its caller.
      // UI history and the batch API expose only the sanitized record.
      return { record: record, error: system || !error ? new Error(record.answerText) : error as Error };
    }
  }

  private dnsScope(system: boolean, capture: boolean = false): string {
    if (system) { return this.canQuerySystemDns() ? 'system' : ''; }
    if (!this.isRunning || !this.hasManagedRuntime() || this.isVpnTransitioning) { return ''; }
    // The query history only needs equality. Keep session and node identifiers out of its rows.
    const key: string = JSON.stringify([this.currentProfileId, this.vpnManager.getRuntimeStatus().sessionId,
      this.outboundMode, this.dnsEnhancedMode, this.getActiveExitNodeLabel()]);
    if (this.dnsRouteKey !== key) {
      if (!capture) { return ''; }
      this.dnsRouteKey = key;
      this.dnsRouteVersion++;
    }
    return 'core_' + this.dnsRouteVersion;
  }

  canRepeatDns(record: DnsQueryRecordItem): boolean {
    return !!record.scope && record.scope === this.dnsScope(record.initiator === 'app');
  }

  private async runDnsChecks(raw: string, selection: DnsQuerySelection, system: boolean): Promise<DnsLookupResult[]> {
    const en: boolean = this.localeLang === 'en_US';
    const domain: string = DnsDiagnostics.domain(raw);
    if (!domain) { throw new Error(en ? 'Enter a valid domain name.' : '请输入有效的域名。'); }
    const types: DnsQueryType[] = selection === 'A+AAAA' ? ['A', 'AAAA'] : [selection];
    const scope: string = this.dnsScope(system, true);
    if (!scope || (system && selection !== 'A' && selection !== 'AAAA' && selection !== 'A+AAAA')) {
      throw new Error(en ? 'Resolver unavailable. Start VPN for core DNS, then retry.' :
        '当前解析服务不可用，使用内核 DNS 请先启动 VPN 后重试。');
    }
    const epoch: number = this.dnsHistoryEpoch;
    // Pin both requests to the same resolver. A transport error in one family
    // must not discard the other response or trigger a system DNS fallback.
    const results: DnsLookupResult[] = await Promise.all(types.map((type: DnsQueryType): Promise<DnsLookupResult> =>
      this.queryDnsOnce(domain, type, system, scope, en)));
    if (scope !== this.dnsScope(system) || epoch !== this.dnsHistoryEpoch) {
      throw new Error(en ? 'Resolver changed or history was cleared. Results discarded.' :
        '解析服务已变更或记录已清空，本次结果已丢弃。');
    }
    const records: DnsQueryRecordItem[] = results.map((result: DnsLookupResult): DnsQueryRecordItem => result.record);
    this.dnsQueries = records.concat(this.dnsQueries).slice(0, DnsDiagnostics.CAPACITY);
    this.dnsQueriesCount = this.dnsQueries.length;
    for (const record of records) {
      // Avoid duplicating a user's query or answer in the diagnostic log.
      this.appendLog(record.outcome === 'failed' ? 'warning' : 'info', 'DNS', record.qtype,
        (record.responseCode || record.outcome) + ' · ' + record.answers.length + ' · ' + record.durationMs + ' ms');
    }
    this.notify(false);
    return results;
  }

  async runDnsBatchAsync(raw: string, selection: DnsQuerySelection, system: boolean): Promise<DnsQueryRecordItem[]> {
    const results: DnsLookupResult[] = await this.runDnsChecks(raw, selection, system);
    return results.map((item: DnsLookupResult): DnsQueryRecordItem => item.record);
  }

  async runDnsDiagnosticQueryAsync(rawDomain: string, qtype: DnsQueryType = 'A',
    useSystem: boolean = false): Promise<DnsQueryRecordItem> {
    const results: DnsLookupResult[] = await this.runDnsChecks(rawDomain, qtype, useSystem && this.canQuerySystemDns());
    if (results[0].error) { throw results[0].error; }
    return results[0].record;
  }

  static suggestRuleDomainSuffix(rawHost: string): string {
    const clean: string = rawHost.trim().toLowerCase().replace(/^\[|\]$/g, '').split(':')[0];
    if (clean.length === 0) {
      return '';
    }
    const parts: string[] = clean.split('.').filter((part: string): boolean => part.length > 0);
    if (parts.length <= 2) {
      return clean;
    }
    const lastTwo: string = `${parts[parts.length - 2]}.${parts[parts.length - 1]}`;
    const commonMultiPartTlds: string[] = ['co.uk', 'com.cn', 'org.cn', 'net.cn', 'gov.cn', 'com.hk', 'com.tw', 'co.jp', 'com.au'];
    if (commonMultiPartTlds.includes(lastTwo) && parts.length >= 3) {
      return `${parts[parts.length - 3]}.${lastTwo}`;
    }
    return lastTwo;
  }

  static isIpLiteral(rawHost: string): boolean {
    return RuleAddress.bytes(rawHost.trim().replace(/^\[|\]$/g, '')).length > 0;
  }

  testConnectionRule(item: TrackerRecordItem): LexiRuleMatchResult {
    const input: string = ConnectionMonitor.endpoint(item.targetHost || item.destinationIp, item.destinationPort);
    const source: string = AppStateStore.isIpLiteral(item.sourceIp) ?
      ConnectionMonitor.endpoint(item.sourceIp, item.sourcePort) : '';
    const process: string = item.sourceProcess === item.sourceIp || item.sourceProcess === 'System' ? '' : item.sourceProcess;
    return this.testRuleMatch(input, {
      source: source, network: item.network, processName: process, inboundType: item.inboundType,
      resolvedIp: AppStateStore.isIpLiteral(item.destinationIp) ? item.destinationIp : ''
    });
  }

  private quickRule(raw: string, target: string, mode: 'domain' | 'suffix' | 'ip', localOnly: boolean): OverrideRuleItem | null {
    const endpoint: RuleEndpoint | null = RuleAddress.endpoint(raw);
    if (!endpoint || endpoint.host === 'unknown' || !OverrideRules.validTarget(target.trim()) ||
      (mode === 'ip' && !endpoint.address.length)) { return null; }
    const isIp: boolean = endpoint.address.length > 0;
    const type: string = isIp ? (endpoint.address.length === 16 ? 'IP-CIDR6' : 'IP-CIDR') :
      (mode === 'domain' ? 'DOMAIN' : 'DOMAIN-SUFFIX');
    let payload: string = isIp ? endpoint.host + '/' + endpoint.address.length * 8 :
      (mode === 'domain' ? endpoint.host : AppStateStore.suggestRuleDomainSuffix(endpoint.host));
    if (isIp && mode === 'ip' && raw.includes('/') && !/^https?:\/\//i.test(raw.trim())) {
      // Explicit CIDR input should keep its prefix. A malformed prefix must never silently become a host rule.
      payload = raw.trim().toLowerCase();
      if (!RuleAddress.inRange(endpoint.address, payload)) { return null; }
    }
    const scope: string = localOnly ? this.currentProfileId : '';
    const existing: OverrideRuleItem | undefined = this.overrideRules.find((item: OverrideRuleItem): boolean =>
      (item.profileId ?? '') === scope && item.ruleType === type && item.payload.toLowerCase() === payload.toLowerCase());
    const rule: OverrideRuleItem = {
      id: existing?.id ?? '', profileId: scope, ruleType: type, payload: payload,
      targetGroup: target.trim(), enabled: true, noResolve: isIp
    };
    try {
      return OverrideRules.normalized(rule, [target.trim()], this.localeLang === 'en_US');
    } catch (_error) { return null; }
  }

  private quickResult(rule: OverrideRuleItem | null, error: string, accepted: boolean): LexiQuickRuleResult {
    const en: boolean = this.localeLang === 'en_US';
    if (!rule || error) {
      return { ok: false, ruleText: '', appliedImmediately: false,
        message: error || (en ? 'Invalid host or target group' : '无效的目标地址或出站策略') };
    }
    const text: string = OverrideRules.lines([rule], rule.profileId ?? '')[0];
    return {
      ok: true, ruleText: text, appliedImmediately: accepted,
      message: (en ? (accepted ? 'Applied ' : 'Saved ') : (accepted ? '已应用规则 ' : '已保存规则 ')) + text
    };
  }

  async applyQuickRuleAsync(raw: string, target: string, mode: 'domain' | 'suffix' | 'ip',
    localOnly: boolean): Promise<LexiQuickRuleResult> {
    const rule: OverrideRuleItem | null = this.quickRule(raw, target, mode, localOnly);
    if (!rule) { return this.quickResult(null, '', false); }
    const message: string = await this.changeOverrideAsync(this.currentProfileId,
      { kind: 'save', profileOnly: localOnly, id: rule.id, rule: rule });
    return this.quickResult(rule, message, this.isRunning && this.outboundMode === 'rule');
  }

  // Existing synchronous API for callers that only need to enqueue an update.
  addQuickOverrideRule(rawHostOrIp: string, targetGroup: string,
    ruleMode: 'domain' | 'suffix' | 'ip' = 'suffix'): LexiQuickRuleResult {
    const rule: OverrideRuleItem | null = this.quickRule(rawHostOrIp, targetGroup, ruleMode, false);
    if (!rule || this.updatingOverrides) { return this.quickResult(null, '', false); }
    if (rule.id) {
      this.overrideRules = this.overrideRules.map((item: OverrideRuleItem): OverrideRuleItem =>
        item.id === rule.id ? rule : item);
    } else {
      rule.id = 'or_' + Date.now() + '_' + Math.floor(Math.random() * 1000000);
      this.overrideRules.unshift(rule);
    }
    const result: LexiQuickRuleResult = this.quickResult(rule, '', this.isRunning && this.hasManagedRuntime());
    this.appendLog('info', 'Rule', 'Override', 'Added quick override: ' + result.ruleText);
    this.applyNetworkSettings();
    return result;
  }

  buildDiagnosticReportText(): string {
    return RuntimeDiagnostics.buildDiagnosticBundle(this.diagnosticSummary(), this.vpnManager.getFilesDir());
  }

  async buildDiagnosticReportAsync(): Promise<string> {
    return RuntimeDiagnostics.buildDiagnosticBundleAsync(this.diagnosticSummary(), this.vpnManager.getFilesDir());
  }

  private diagnosticSummary(): LexiDiagnosticSummary {
    const vpnStatus: LexiVpnRuntimeStatus = this.vpnManager.getRuntimeStatus();
    const prof: ProfileSubscriptionModel | null = this.getCurrentProfile();
    const activeNode: ProxyNodeItem | null = this.getActiveSelectedProxyNode();
    const accessPolicy: LexiAppAccessPolicy = this.getAppAccessPolicy();
    const accessSummary: string = accessPolicy.enabled
      ? `${accessPolicy.mode} (${accessPolicy.bundleNames.length} selected / ${this.appAccessList.length} total)`
      : `disabled (${this.appAccessList.length} saved)`;
    const recentLogs: string[] = this.coreLogs.slice(0, 60).map((item: CoreLogRecordItem): string =>
      `[${item.timeText}] [${item.level.toUpperCase()}] [${item.tag}/${item.sourceText}] ${item.payloadText}`
    );
    const heartbeatAge: number = vpnStatus.updatedAt > 0 ? Math.max(0, Date.now() - vpnStatus.updatedAt) : -1;
    const summary: LexiDiagnosticSummary = {
      generatedAt: new Date().toISOString(),
      appVersion: VERSION_NAME,
      running: this.isRunning,
      vpnEnabled: this.vpnEnabled,
      outboundMode: this.outboundMode,
      activeProfileLabel: prof !== null ? prof.label : 'none',
      profilesCount: this.profiles.length,
      activeNodeName: activeNode !== null ? activeNode.name : 'none',
      proxyChainActive: this.chainConnected,
      tunStack: this.tunStack,
      tunMtu: this.tunMtu,
      ipv6Enabled: this.ipv6Enabled,
      blockStun: this.blockStun,
      dnsEnhancedMode: this.dnsEnhancedMode,
      appAccessSummary: accessSummary,
      keepAliveStatus: this.vpnManager.getKeepAliveStatus(),
      keepAliveError: this.vpnManager.getBackgroundError(),
      vpnRuntimeStatus: vpnStatus.status,
      vpnRuntimeStage: vpnStatus.stage ?? '',
      vpnRuntimeError: vpnStatus.error,
      vpnHeartbeatAgeMs: heartbeatAge,
      overrideRulesCount: OverrideRules.effective(this.overrideRules, this.currentProfileId).length,
      recentLogs: recentLogs
    };
    return summary;
  }

  get externalResources(): ExternalResourceItem[] {
    return this.resources.items;
  }

  async refreshExternalResourcesAsync(): Promise<ExternalResourceItem[]> {
    return this.resources.refresh();
  }

  async checkProxyProviderAsync(resId: string): Promise<string> {
    return this.resourceOperation(resId, true);
  }

  async updateExternalResourceAsync(resId: string): Promise<string> {
    return this.resourceOperation(resId, false);
  }

  private async resourceOperation(id: string, check: boolean): Promise<string> {
    const target: ExternalResourceItem | undefined = this.externalResources.find(
      (entry: ExternalResourceItem): boolean => entry.id === id
    );
    const category: string = target?.category ?? 'Resource';
    const action: string = check ? 'Health check' : 'Update';
    const error: string = await this.resources.perform(id, check, this.isRunning ? this.mixedPort : 0,
      this.localeLang === 'en_US');
    if (error.length > 0) { this.lastOperationError = error; }
    this.appendLog(error ? 'error' : 'info', category, action, error || (action + ' completed'));
    return error;
  }

  updateExternalResource(resId: string): void {
    this.updateExternalResourceAsync(resId).catch((): void => {});
  }

  moveDashboardWidget(index: number, delta: number): void {
    const targetIdx: number = index + delta;
    if (targetIdx < 0 || targetIdx >= this.dashboardWidgets.length) {
      return;
    }
    const temp: DashboardWidgetConfigItem = this.dashboardWidgets[index];
    this.dashboardWidgets[index] = this.dashboardWidgets[targetIdx];
    this.dashboardWidgets[targetIdx] = temp;
    this.notify();
  }

  toggleDashboardWidget(id: string): void {
    for (let i = 0; i < this.dashboardWidgets.length; i++) {
      if (this.dashboardWidgets[i].id === id && this.dashboardWidgets[i].removable) {
        this.dashboardWidgets[i].enabled = !this.dashboardWidgets[i].enabled;
        break;
      }
    }
    this.notify();
  }

  clearAppLogs(): void {
    this.coreLogs = [];
    this.notify(false);
  }

  appendLog(level: LogLevelKind, tag: string, sourceText: string, payloadText: string): void {
    if (!this.logcatEnabled) {
      return;
    }
    const now: Date = new Date();
    const h: string = now.getHours() < 10 ? `0${now.getHours()}` : `${now.getHours()}`;
    const m: string = now.getMinutes() < 10 ? `0${now.getMinutes()}` : `${now.getMinutes()}`;
    const s: string = now.getSeconds() < 10 ? `0${now.getSeconds()}` : `${now.getSeconds()}`;
    const entry: CoreLogRecordItem = {
      id: 'log_' + now.getTime() + '_' + this.logSequence++,
      timestamp: now.getTime(),
      timeText: `${h}:${m}:${s}`,
      level: level,
      tag: RuntimeDiagnostics.sanitizeText(tag),
      sourceText: RuntimeDiagnostics.sanitizeText(sourceText),
      payloadText: RuntimeDiagnostics.sanitizeText(payloadText)
    };
    const next: CoreLogRecordItem[] = [entry];
    for (let i = 0; i < Math.min(this.coreLogs.length, 99); i++) {
      next.push(this.coreLogs[i]);
    }
    this.coreLogs = next;
  }
}
