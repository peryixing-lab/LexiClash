import { ImmersiveTitleStyle } from '../common/ImmersiveTitleStyle';
// Index.ets — Yueying application shell for HarmonyOS (Phone, Tablet & 2in1 Workspace).

import { accessibility } from '@kit.AccessibilityKit';
import { util } from '@kit.ArkTS';
import { deviceInfo } from '@kit.BasicServicesKit';
import { curves, uiMaterial, UIUtils } from '@kit.ArkUI';
import { fileIo as fs } from '@kit.CoreFileKit';
import { KeyCode } from '@kit.InputKit';
import { ImportCoordinator, LexiIncomingImportIntent } from '../core/ImportCoordinator';
import { ImmersiveTitlePage } from '../components/ImmersiveTitlePage';
import { LexiLaunchScreen } from '../components/LexiLaunchScreen';
import { LexiSolidFloatingDock } from '../components/LexiSolidFloatingDock';
import { LexiWorkspacePanel } from '../components/LexiWorkspacePanel';
import { LexiWorkspaceRail, WORKSPACE_SHORTCUTS } from '../components/LexiWorkspaceRail';
import { BackNavigationCoordinator, ImmersivePageTransition } from '../components/ImmersiveBackButton';
import { ImmersiveWindowController } from '../common/ImmersiveWindowController';
import { ResponsiveLayout } from '../common/ResponsiveLayout';
import { Radius, TypeScale } from '../common/DesignTokens';
import {
  WORKSPACE_MAX_WIDTH,
  WorkspaceLayout,
  WorkspacePageEntry
} from '../common/WorkspaceLayout';
import { FlClashColorPalette, I18n, ThemeManager } from '../common/ThemeManager';
import {
  DashboardFeedKind,
  DashboardWidgetConfigItem,
  LexiMonitorTab,
  NavBarStyleKind,
  ServiceProbeItem
} from '../core/CoreProtocol';
import { AppStateStore } from '../store/AppStateStore';
import {
  ConnectionStatsCardView,
  CurrentOutboundCardView,
  DashboardEditorView,
  IntranetIpCardView,
  MemoryInfoCardView,
  MobileNetworkSpeedCardView,
  OutboundModeCardView,
  ProfileSummaryCardView,
  ProxyGroupsCardView,
  ServiceStatusCardView,
  VpnCardView
} from '../components/DashboardComponents';
import {
  DnsQueriesMonitorPage,
  LiveConnectionsPage,
  LogsMonitorPage,
  RequestsMonitorPage,
  RulesMonitorPage
} from '../components/MonitorComponents';
import { IpPurityCheckView } from '../components/IpPurityCheckView';
import { ProfilesMainView } from '../components/ProfilesComponents';
import { ProxiesMainView } from '../components/ProxiesComponents';
import { ToolsMainView } from '../components/ToolsComponents';

type MainTabKey = 'dashboard' | 'proxies' | 'profiles' | 'connections' | 'tools';

@Entry
@Component
struct Index {
  @State currentTab: MainTabKey = 'dashboard';
  @State selectedDockTab: MainTabKey = 'dashboard';
  @State activeShortcut: string = '';
  @State mountedShortcuts: string[] = [];
  @State dashboardDetailOpen: boolean = false;
  @State monitorInitialTab: LexiMonitorTab = 'connections';
  @State reduceMotion: boolean = false;
  @State revisionTick: number = 0;
  @State liveStatsTick: number = 0;
  @State uiLocaleLang: string = AppStateStore.getInstance().localeLang;
  @State uiLiquidGlass: boolean = AppStateStore.getInstance().liquidGlass;
  @State uiNavBarStyle: NavBarStyleKind = AppStateStore.getInstance().navBarStyle;
  @State windowWidthVp: number = 390;
  @State windowHeightVp: number = 800;
  @State dashboardSearchQuery: string = '';
  @State enteringSection: number = -1;
  @State entryX: number = 0;
  @State entryY: number = 0;
  @StorageProp('lexiWindowWidthVp') storedWindowWidthVp: number = 0;
  @StorageProp('lexiWindowHeightVp') storedWindowHeightVp: number = 0;
  @StorageProp('lexiTopInset') titleTopInset: number = 0;
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  @StorageProp('lexiTitleButtonWidth') titleButtonWidth: number = 0;
  @StorageProp('lexiDecorIntegrated') decorIntegrated: boolean = false;
  @StorageProp('lexiFloatingWindow') floatingWindow: boolean = false;
  @StorageProp('lexiProfilesSecondary') profilesSecondaryOpen: boolean = false;
  @StorageProp('lexiToolsSecondary') toolsSecondaryOpen: boolean = false;
  @StorageProp('lexiPendingAction') @Watch('consumePendingAction') pendingActionToken: string = '';
  @StorageProp('lexiPendingImport') @Watch('consumePendingImport') pendingImportPayload: string = '';
  @StorageProp('lexiOpenWorkspaceShortcut') @Watch('consumeWorkspaceShortcut') pendingWorkspaceShortcut: string = '';
  @State isEditingDashboard: boolean = false;
  @State activeSheet: 'none' | 'ipDetail' | 'serviceDetail' = 'none';
  @State launchReady: boolean = false;
  @State startupStep: number = 0;
  @State startupError: string = '';
  private launchDestroyed: boolean = false;
  private launchTimerIds: number[] = [];
  private lastHandledActionToken: string = '';
  private lastHandledImportPayload: string = '';
  private lastHandledShortcutToken: string = '';

  @StorageProp('lexiSystemDark') @Watch('updateWindowChrome') systemDarkMode: boolean = false;
  @StorageProp('lexiWindowReady') @Watch('updateWindowChrome') immersiveWindowReady: boolean = false;
  private mobileTabsController: TabsController = new TabsController();
  private dashboardNavStack: NavPathStack = new NavPathStack();
  private dashboardScroller: Scroller = new Scroller();
  // Match LexiNote-Harmony's native tab spring and 220ms base transition.
  private readonly tabSpring: curves.ICurve = curves.springMotion(0.35, 0.86);
  private readonly selectionCurve: curves.ICurve = curves.cubicBezierCurve(0.23, 1, 0.32, 1);
  private dockMaterialCache: uiMaterial.ImmersiveMaterial | null = null;

  private getDockMaterial(): uiMaterial.ImmersiveMaterial {
    if (this.dockMaterialCache === null) {
      this.dockMaterialCache = new uiMaterial.ImmersiveMaterial({
        style: uiMaterial.ImmersiveStyle.THIN,
        interactive: false,
        applyShadow: true,
        lightEffect: null
      });
    }
    return this.dockMaterialCache;
  }

  private syncAppearanceStorage(): void {
    this.uiLiquidGlass = this.store.liquidGlass;
    this.uiNavBarStyle = this.store.navBarStyle;
    AppStorage.setOrCreate<boolean>('lexiLiquidGlass', this.store.liquidGlass);
    AppStorage.setOrCreate<NavBarStyleKind>('lexiNavBarStyle', this.store.navBarStyle);
  }

  private motionListening: boolean = false;
  private readonly motionListener: (enabled: boolean) => void = (enabled: boolean): void => {
    this.reduceMotion = enabled;
    if (enabled) {
      this.enteringSection = -1;
    }
    AppStorage.setOrCreate('lexiReduceMotion', enabled);
  };
  private store: AppStateStore = AppStateStore.getInstance();
  private storeListener: () => void = (): void => {
    this.revisionTick += 1;
    this.uiLocaleLang = this.store.localeLang;
    this.syncAppearanceStorage();
    this.updateWindowChrome();
  };
  private liveStatsListener: () => void = (): void => {
    this.liveStatsTick += 1;
  };

  aboutToAppear(): void {
    this.launchDestroyed = false;
    this.uiLocaleLang = this.store.localeLang;
    this.syncAppearanceStorage();
    this.store.subscribe(this.storeListener);
    this.store.subscribeLiveStats(this.liveStatsListener);
    this.updateWindowChrome();
    this.syncWorkspaceChrome();
    try {
      this.reduceMotion = accessibility.isAnimationReduceEnabledSync();
    } catch (_error) {
      this.reduceMotion = false;
    }
    AppStorage.setOrCreate('lexiReduceMotion', this.reduceMotion);
    if (!this.motionListening) {
      try {
        accessibility.onAnimationReduceStateChange(this.motionListener);
        this.motionListening = true;
      } catch (_error) {
        this.motionListening = false;
      }
    }
    this.runLaunchSequenceAsync();
  }

  private pauseLaunchMs(ms: number): Promise<void> {
    if (ms <= 0 || this.launchDestroyed) {
      return Promise.resolve();
    }
    return new Promise<void>((resolve: () => void): void => {
      const id: number = setTimeout((): void => {
        const idx: number = this.launchTimerIds.indexOf(id);
        if (idx >= 0) {
          this.launchTimerIds.splice(idx, 1);
        }
        resolve();
      }, ms);
      this.launchTimerIds.push(id);
    });
  }

  private async runLaunchSequenceAsync(): Promise<void> {
    this.startupError = '';
    this.startupStep = 0;
    try {
      await this.pauseLaunchMs(this.reduceMotion ? 0 : 280);
      if (this.launchDestroyed) { return; }
      this.startupStep = 1;

      await Promise.all([
        this.store.awaitStartupReadyAsync(320),
        this.pauseLaunchMs(this.reduceMotion ? 0 : 260)
      ]);
      if (this.launchDestroyed) { return; }
      this.startupStep = 2;

      await this.pauseLaunchMs(this.reduceMotion ? 40 : 240);
      if (!this.launchDestroyed) {
        this.launchReady = true;
        this.syncWorkspaceChrome();
        this.consumePendingAction();
        this.consumePendingImport();
        this.consumeWorkspaceShortcut();
        this.store.checkAndRunAutoUpdateProfilesAsync();
      }
    } catch (err) {
      this.startupError = err instanceof Error ? err.message : String(err);
    }
  }

  private consumeWorkspaceShortcut(): void {
    if (!this.launchReady) {
      return;
    }
    const token: string = this.pendingWorkspaceShortcut;
    if (token.length === 0 || token === this.lastHandledShortcutToken) {
      return;
    }
    this.lastHandledShortcutToken = token;
    AppStorage.setOrCreate<string>('lexiOpenWorkspaceShortcut', '');
    const sep: number = token.indexOf('@');
    const shortcutId: string = sep >= 0 ? token.substring(0, sep) : token;
    if (WORKSPACE_SHORTCUTS.includes(shortcutId)) {
      this.openShortcut(shortcutId);
    }
  }

  private consumePendingAction(): void {
    if (!this.launchReady) {
      return;
    }
    const token: string = this.pendingActionToken;
    if (token.length === 0 || token === this.lastHandledActionToken) {
      return;
    }
    this.lastHandledActionToken = token;
    AppStorage.setOrCreate<string>('lexiPendingAction', '');
    const sep: number = token.indexOf('@');
    const action: string = sep >= 0 ? token.substring(0, sep) : token;
    if (action === 'toggle_vpn') {
      this.selectTab('dashboard');
      if (!this.store.hasProfiles()) {
        this.selectTab('profiles');
        try {
          this.getUIContext().getPromptAction().showToast({
            message: this.uiLocaleLang === 'en_US' ? 'Add a profile first to connect' : '请先添加配置后再连接 VPN',
            duration: 2000
          });
        } catch (_toastErr) {}
        return;
      }
      if (!this.store.isVpnTransitioning) {
        this.store.toggleRunningAsync();
      }
    } else if (action === 'test_delay') {
      this.selectTab('proxies');
      const targetGroupId: string = this.store.currentGroupId ||
        (this.store.proxyGroups.length > 0 ? this.store.proxyGroups[0].id : '');
      if (targetGroupId.length > 0) {
        this.store.testGroupDelays(targetGroupId);
      }
    } else if (action === 'open_dns') {
      if (this.hasLeftRail()) {
        this.openShortcut('dns');
      } else {
        this.monitorInitialTab = 'dns';
        this.selectTab('connections');
      }
    } else if (action === 'open_ip_purity') {
      this.openIpPurityWorkbench(true);
    } else if (action === 'open_dashboard') {
      this.selectTab('dashboard');
    } else if (action === 'scan_import') {
      this.selectTab('profiles');
      AppStorage.setOrCreate<number>('lexiScanImportTrigger', Date.now());
    }
  }

  private consumePendingImport(): void {
    if (!this.launchReady) {
      return;
    }
    const raw: string = this.pendingImportPayload;
    if (raw.length === 0 || raw === this.lastHandledImportPayload) {
      return;
    }
    this.lastHandledImportPayload = raw;
    AppStorage.setOrCreate<string>('lexiPendingImport', '');
    this.executePendingImportAsync(raw);
  }

  private showShellToast(message: string): void {
    if (message.length === 0) {
      return;
    }
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 2600 });
    } catch (_err) {}
  }

  private async readTextFromIncomingFile(fileUri: string): Promise<string> {
    const file: fs.File = await fs.open(fileUri, fs.OpenMode.READ_ONLY);
    try {
      const st: fs.Stat = fs.statSync(file.fd);
      const len: number = Math.min(Number(st.size ?? 0), 4 * 1024 * 1024);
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
  }

  private async executePendingImportAsync(rawPayload: string): Promise<void> {
    let intent: LexiIncomingImportIntent | null = null;
    try {
      const parsed: Record<string, Object> = JSON.parse(rawPayload) as Record<string, Object>;
      const kindStr: string = String(parsed['kind'] ?? '');
      if (kindStr === 'subscription_url' || kindStr === 'share_uris' ||
        kindStr === 'yaml_content' || kindStr === 'file_uri') {
        intent = {
          kind: kindStr,
          url: String(parsed['url'] ?? ''),
          name: String(parsed['name'] ?? ''),
          content: String(parsed['content'] ?? ''),
          fileUri: String(parsed['fileUri'] ?? '')
        };
      }
    } catch (_parseErr) {
      intent = ImportCoordinator.parseDeepLink(rawPayload);
    }
    if (intent === null) {
      return;
    }
    this.selectTab('profiles');
    const isEn: boolean = this.uiLocaleLang === 'en_US';
    try {
      if (intent.kind === 'subscription_url') {
        this.showShellToast(isEn ? 'Importing subscription…' : '正在导入外部订阅…');
        const err: string = await this.store.addNewProfile(intent.name, intent.url, 'url', '');
        this.showShellToast(err.length === 0 ? (isEn ? 'Subscription imported' : '外部订阅已导入') : err);
        return;
      }
      if (intent.kind === 'file_uri') {
        const text: string = await this.readTextFromIncomingFile(intent.fileUri);
        if (text.trim().length === 0) {
          this.showShellToast(isEn ? 'Selected file is empty' : '所选配置文件内容为空');
          return;
        }
        const label: string = intent.name || ImportCoordinator.extractFileNameFromUri(intent.fileUri) ||
          (isEn ? 'Imported File' : '外部配置文件');
        const err: string = await this.store.addNewProfile(label, '', 'file', text);
        this.showShellToast(err.length === 0 ? (isEn ? 'Imported file profile' : '已导入外部配置文件') : err);
        return;
      }
      if (intent.kind === 'share_uris') {
        const active = this.store.getCurrentProfile();
        if (active !== null) {
          const err: string = this.store.importUriTextToProfile(active.id, 'prepend', intent.content);
          this.showShellToast(err.length === 0
            ? (isEn ? 'Imported node into active profile' : '已将节点导入当前配置')
            : err);
        } else {
          const err: string = await this.store.addNewProfile(
            intent.name || (isEn ? 'Imported Nodes' : '导入节点'), '', 'file', intent.content
          );
          this.showShellToast(err.length === 0 ? (isEn ? 'Created profile from node URI' : '已从节点链接创建配置') : err);
        }
        return;
      }
      const err: string = await this.store.addNewProfile(
        intent.name || (isEn ? 'Imported Config' : '导入配置'), '', 'file', intent.content
      );
      this.showShellToast(err.length === 0 ? (isEn ? 'Profile imported' : '配置已导入') : err);
    } catch (err) {
      this.showShellToast(err instanceof Error ? err.message : String(err));
    }
  }

  aboutToDisappear(): void {
    this.launchDestroyed = true;
    for (let i: number = 0; i < this.launchTimerIds.length; i++) {
      clearTimeout(this.launchTimerIds[i]);
    }
    this.launchTimerIds = [];
    this.store.unsubscribe(this.storeListener);
    this.store.unsubscribeLiveStats(this.liveStatsListener);
    if (this.motionListening) {
      try {
        accessibility.offAnimationReduceStateChange(this.motionListener);
      } catch (_error) {
        // The accessibility service may have disconnected during window teardown.
      }
      this.motionListening = false;
    }
  }

  onBackPress(): boolean {
    if (!this.launchReady) {
      return true;
    }
    if (this.activeSheet !== 'none') {
      this.activeSheet = 'none';
      return true;
    }
    if (this.activeShortcut.length > 0) {
      this.activeShortcut = '';
      return true;
    }
    const activeTab: MainTabKey = this.currentTab;
    if (activeTab === 'dashboard' || activeTab === 'connections') {
      if (this.dashboardDetailOpen) {
        this.selectTab('dashboard');
        return true;
      }
      if (this.isEditingDashboard) {
        this.isEditingDashboard = false;
        return true;
      }
      return false;
    }
    if (BackNavigationCoordinator.dispatch(activeTab)) {
      return true;
    }
    this.selectTab('dashboard');
    return true;
  }

  private getPalette(): FlClashColorPalette {
    return ThemeManager.resolvePalette(
      this.store.themeMode === 'auto' ? (this.systemDarkMode ? 'dark' : 'light') : this.store.themeMode,
      this.store.seedColorId,
      this.store.colorStyle,
      this.store.pureBlack
    );
  }

  private updateWindowChrome(): void {
    const palette: FlClashColorPalette = this.getPalette();
    ImmersiveWindowController.applyTheme(this.store.themeMode, palette.isDark, palette.page);
    this.syncWorkspaceChrome();
  }

  private syncWorkspaceChrome(): void {
    ImmersiveWindowController.setWorkspaceVisible(this.launchReady && this.useWorkspace());
  }

  private effectiveWidthVp(): number {
    return this.storedWindowWidthVp > 0 ? this.storedWindowWidthVp : this.windowWidthVp;
  }

  private effectiveHeightVp(): number {
    return this.storedWindowHeightVp > 0 ? this.storedWindowHeightVp : this.windowHeightVp;
  }

  private useWorkspace(): boolean {
    return WorkspaceLayout.useWorkspace(this.effectiveWidthVp(), deviceInfo.deviceType);
  }

  private railWidth(): number {
    const wsWidth: number = WorkspaceLayout.railWidth(this.effectiveWidthVp(), deviceInfo.deviceType);
    if (wsWidth > 0) {
      return wsWidth;
    }
    return ResponsiveLayout.isExpanded(this.effectiveWidthVp()) ? 80 : 0;
  }

  private hasLeftRail(): boolean {
    return this.railWidth() > 0;
  }

  private bodyWidth(): number {
    return WorkspaceLayout.bodyWidth(this.effectiveWidthVp(), this.railWidth());
  }

  private workspaceHeaderHeight(): number {
    return WorkspaceLayout.headerHeight(this.useWorkspace(), this.titleButtonWidth);
  }

  private effectiveTopInset(): number {
    return WorkspaceLayout.effectiveTopInset(
      this.titleTopInset,
      this.decorIntegrated,
      this.titleButtonWidth,
      deviceInfo.deviceType
    );
  }

  private workspaceSidePadding(): number {
    return WorkspaceLayout.sidePadding(this.effectiveWidthVp(), this.railWidth());
  }

  private workspaceHeaderRightPadding(): number {
    if (this.titleButtonWidth > 0) {
      return Math.max(16, this.workspaceSidePadding() - this.titleButtonWidth);
    }
    return this.workspaceSidePadding();
  }

  private currentSectionIndex(): number {
    if (this.activeShortcut.length > 0) {
      return 4 + WORKSPACE_SHORTCUTS.indexOf(this.activeShortcut);
    }
    return this.getMobileTabIndex(this.selectedDockTab);
  }

  private prepareSectionEntry(from: number, to: number): void {
    const spec: WorkspacePageEntry = WorkspaceLayout.pageEntry(
      this.effectiveWidthVp(),
      deviceInfo.deviceType,
      from,
      to,
      this.reduceMotion
    );
    this.entryX = spec.x;
    this.entryY = spec.y;
    this.enteringSection = spec.duration > 0 ? to : -1;
    try { UIUtils.flushUIUpdates(); } catch (_err) {}
  }

  private playSectionEntry(from: number, to: number): void {
    const spec: WorkspacePageEntry = WorkspaceLayout.pageEntry(
      this.effectiveWidthVp(),
      deviceInfo.deviceType,
      from,
      to,
      this.reduceMotion
    );
    if (spec.duration <= 0) {
      this.enteringSection = -1;
      return;
    }
    if (this.enteringSection !== to) {
      this.prepareSectionEntry(from, to);
    }
    try {
      UIUtils.flushUIUpdates();
      this.getUIContext().animateTo({ duration: spec.duration, curve: Curve.Friction }, (): void => {
        this.enteringSection = -1;
      });
    } catch (_err) {
      this.enteringSection = -1;
    }
  }

  private getMobileTabIndex(tab: MainTabKey): number {
    if (tab === 'proxies') return 1;
    if (tab === 'profiles') return 2;
    if (tab === 'tools') return 3;
    return 0;
  }

  private getTabForIndex(index: number): MainTabKey {
    if (index === 1) return 'proxies';
    if (index === 2) return 'profiles';
    if (index === 3) return 'tools';
    return 'dashboard';
  }

  private openIpPurityWorkbench(autoRun: boolean = true): void {
    if (autoRun) {
      AppStorage.setOrCreate<number>('lexiAutoRunIpPurity', Date.now());
    }
    if (this.hasLeftRail()) {
      this.openShortcut('ipPurity');
    } else {
      this.monitorInitialTab = 'ipPurity';
      this.selectTab('connections');
    }
  }

  private openShortcut(shortcutId: string): void {
    if (!this.hasLeftRail()) {
      if (shortcutId === 'ipPurity' || shortcutId === 'connections' || shortcutId === 'requests' || shortcutId === 'dns') {
        this.monitorInitialTab = shortcutId as LexiMonitorTab;
        this.selectTab('connections');
      } else {
        this.selectTab('tools');
      }
      return;
    }
    if (!WORKSPACE_SHORTCUTS.includes(shortcutId) || this.activeShortcut === shortcutId) {
      return;
    }
    const from: number = this.currentSectionIndex();
    try { this.getUIContext().getFocusController().clearFocus(); } catch (_err) {}
    if (!this.mountedShortcuts.includes(shortcutId)) {
      this.mountedShortcuts = this.mountedShortcuts.concat([shortcutId]);
    }
    this.activeShortcut = shortcutId;
    this.playSectionEntry(from, this.currentSectionIndex());
  }

  private selectTab(tab: MainTabKey): void {
    if (tab === 'connections' && this.hasLeftRail()) {
      this.openShortcut(this.monitorInitialTab);
      return;
    }
    const from: number = this.currentSectionIndex();
    const leavingShortcut: boolean = this.activeShortcut.length > 0;
    if (leavingShortcut) {
      try { this.getUIContext().getFocusController().clearFocus(); } catch (_err) {}
      this.activeShortcut = '';
    }
    if (tab === 'connections') {
      this.dashboardDetailOpen = true;
      ImmersivePageTransition.push(this.dashboardNavStack, this.monitorInitialTab);
    } else if (tab === 'dashboard') {
      this.dashboardDetailOpen = false;
      ImmersivePageTransition.clear(this.dashboardNavStack);
    }
    this.selectedDockTab = tab === 'connections' ? 'dashboard' : tab;
    const index: number = this.getMobileTabIndex(tab);
    if (index === this.getMobileTabIndex(this.currentTab)) {
      this.currentTab = tab;
      if (leavingShortcut && this.useWorkspace()) {
        this.playSectionEntry(from, index);
      } else if (tab === 'dashboard') {
        this.dashboardScroller.scrollEdge(Edge.Top);
      }
    } else if (this.useWorkspace()) {
      this.prepareSectionEntry(from, index);
    }
    // Let the controller animate first; updating its bound index beforehand skips the transition.
    this.mobileTabsController.changeIndex(index);
  }

  private activateTab(index: number): void {
    const from: number = this.getMobileTabIndex(this.currentTab);
    this.currentTab = index === 0 && this.dashboardDetailOpen ? 'connections' : this.getTabForIndex(index);
    this.selectedDockTab = this.getTabForIndex(index);
    if (this.useWorkspace()) {
      this.playSectionEntry(from, index);
    }
  }

  private submitDashboardSearch(): void {
    const q: string = this.dashboardSearchQuery.trim();
    this.selectTab('proxies');
    if (q.length > 0) {
      AppStorage.setOrCreate<string>('lexiProxyQuickSearch', `${q}@${Date.now()}`);
    } else {
      AppStorage.setOrCreate<number>('lexiProxySearchTrigger', Date.now());
    }
  }

  private focusWorkspaceSearch(): void {
    if (!this.useWorkspace()) {
      this.selectTab('proxies');
      AppStorage.setOrCreate<number>('lexiProxySearchTrigger', Date.now());
      return;
    }
    if (this.activeShortcut.length > 0) {
      this.selectTab('proxies');
      try { UIUtils.flushUIUpdates(); } catch (_err) {}
      try { this.getUIContext().getFocusController().requestFocus('workspace-search-proxies'); } catch (_err) {}
      return;
    }
    const targetId: string = this.selectedDockTab === 'proxies'
      ? 'workspace-search-proxies'
      : this.selectedDockTab === 'profiles'
        ? 'workspace-search-profiles'
        : this.selectedDockTab === 'tools'
          ? 'workspace-search-tools'
          : 'workspace-search-dashboard';
    try {
      this.getUIContext().getFocusController().requestFocus(targetId);
    } catch (_err) {
      this.selectTab('proxies');
      AppStorage.setOrCreate<number>('lexiProxySearchTrigger', Date.now());
    }
  }

  private triggerDelayTest(): void {
    this.selectTab('proxies');
    const targetGroupId: string = this.store.currentGroupId ||
      (this.store.proxyGroups.length > 0 ? this.store.proxyGroups[0].id : '');
    if (targetGroupId.length > 0) {
      this.store.testGroupDelays(targetGroupId);
    }
  }

  private getMediaIcon(iconName: string): Resource {
    if (iconName === 'google') return $r('app.media.google');
    if (iconName === 'github') return $r('app.media.github');
    if (iconName === 'openai') return $r('app.media.openai');
    if (iconName === 'claude') return $r('app.media.claude');
    if (iconName === 'youtube') return $r('app.media.youtube');
    if (iconName === 'netflix') return $r('app.media.netflix');
    if (iconName === 'spotify') return $r('app.media.spotify');
    if (iconName === 'disneyplus') return $r('app.media.disneyplus');
    if (iconName === 'gemini') return $r('app.media.gemini');
    if (iconName === 'discord') return $r('app.media.discord');
    if (iconName === 'bilibili') return $r('app.media.bilibili');
    return $r('app.media.tiktok');
  }

  private getServiceDetailLabel(srv: ServiceProbeItem): string {
    if (srv.status === 'checking') {
      return this.uiLocaleLang === 'en_US' ? 'Loading…' : '加载中…';
    }
    if (srv.delayMs > 0) {
      return `${srv.delayMs} ms`;
    }
    if (srv.delayMs < 0) {
      return this.uiLocaleLang === 'en_US' ? 'Failed' : '检测失败';
    }
    return this.uiLocaleLang === 'en_US' ? 'Pending' : '待检测';
  }

  private dashboardSubtitle(): string {
    const _rev: number = this.revisionTick;
    if (_rev < 0) {
      return '';
    }
    const isEn: boolean = this.uiLocaleLang === 'en_US';
    if (this.isEditingDashboard) {
      return isEn ? 'Toggle cards or adjust dashboard order' : '勾选需要显示的卡片并调整顺序';
    }
    const prof = this.store.getCurrentProfile();
    const modeLabel: string = I18n.t(this.store.outboundMode, this.uiLocaleLang);
    if (prof === null) {
      return isEn ? 'Local Clash.Meta workbench · add a profile to start' : '本地代理工作台 · 添加配置或载入示例即可开始';
    }
    const stateLabel: string = this.store.isRunning
      ? I18n.t('running', this.uiLocaleLang)
      : I18n.t('stopped', this.uiLocaleLang);
    return `${stateLabel} · ${modeLabel} · ${prof.label}`;
  }

  @Builder
  mobileDockItem(tab: MainTabKey, iconRes: Resource, labelKey: string) {
    Column({ space: 4 }) {
      SymbolGlyph(iconRes)
        .fontSize(20)
        .fontColor([this.selectedDockTab === tab ? this.getPalette().primary : this.getPalette().onSurfaceVariant])
      Text(I18n.t(labelKey, this.uiLocaleLang))
        .fontSize(TypeScale.CAPTION)
        .fontWeight(this.selectedDockTab === tab ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.selectedDockTab === tab ? this.getPalette().primary : this.getPalette().onSurfaceVariant)
    }
    .width('100%')
    .height(this.useDockedBottomBar() ? 58 + this.bottomInset : 52)
    .padding({ bottom: this.useDockedBottomBar() ? this.bottomInset : 0 })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(Color.Transparent)
    .borderRadius(this.useDockedBottomBar() ? 0 : 24)
    .animation({ duration: this.reduceMotion ? 0 : 160, curve: this.selectionCurve })
    .onClick((): void => {
      this.selectTab(tab);
    })
  }

  @Builder
  dashboardTopBar() {
    if (this.useWorkspace()) {
      Row({ space: 12 }) {
        Column({ space: 4 }) {
          Text(this.isEditingDashboard
            ? I18n.t('editDashboard', this.uiLocaleLang)
            : I18n.t('dashboard', this.uiLocaleLang))
            .fontSize(TypeScale.NUMBER)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.getPalette().onSurface)
            .maxLines(1)
          Text(this.dashboardSubtitle())
            .fontSize(TypeScale.SUB)
            .fontColor(this.getPalette().onSurfaceVariant)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        // Inline search pill matching LumiKit workspaceTitle
        Row() {
          Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
            SymbolGlyph($r('sys.symbol.magnifyingglass'))
              .fontSize(17)
              .fontColor([this.getPalette().onSurfaceVariant])
          }
          .width(40)
          .height(40)
          .padding(0)
          .accessibilityText(this.uiLocaleLang === 'en_US' ? 'Search' : '搜索')
          .onClick((): void => {
            this.submitDashboardSearch();
          })

          TextInput({
            text: this.dashboardSearchQuery,
            placeholder: this.uiLocaleLang === 'en_US' ? 'Search proxies…' : '搜索代理节点…'
          })
            .id('workspace-search-dashboard')
            .layoutWeight(1)
            .height(42)
            .fontSize(TypeScale.SUB)
            .backgroundColor(Color.Transparent)
            .padding({ left: 0, right: 10 })
            .fontColor(this.getPalette().onSurface)
            .placeholderColor(this.getPalette().onSurfaceVariant)
            .enterKeyType(EnterKeyType.Search)
            .cancelButton({ style: CancelButtonStyle.INPUT })
            .onChange((val: string): void => {
              this.dashboardSearchQuery = val;
            })
            .onSubmit((): void => {
              this.submitDashboardSearch();
            })
        }
        .width(WorkspaceLayout.searchWidth(this.bodyWidth(), this.titleButtonWidth))
        .height(42)
        .backgroundColor(this.getPalette().card)
        .borderRadius(21)

        Button({ type: ButtonType.Normal }) {
          Row({ space: 6 }) {
            SymbolGlyph(this.isEditingDashboard ? $r('sys.symbol.checkmark') : $r('sys.symbol.square_and_pencil'))
              .fontSize(15)
              .fontColor([this.isEditingDashboard ? this.getPalette().primary : this.getPalette().onSurface])
            if (this.bodyWidth() >= 820) {
              Text(this.isEditingDashboard
                ? (this.uiLocaleLang === 'en_US' ? 'Done' : '完成')
                : (this.uiLocaleLang === 'en_US' ? 'Customize' : '编辑布局'))
                .fontSize(TypeScale.SUB)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.isEditingDashboard ? this.getPalette().primary : this.getPalette().onSurface)
            }
          }
          .padding({ left: 14, right: 14 })
        }
        .height(42)
        .borderRadius(21)
        .backgroundColor(this.isEditingDashboard ? this.getPalette().primarySoft : this.getPalette().card)
        .hoverEffect(HoverEffect.Highlight)
        .onClick((): void => {
          this.isEditingDashboard = !this.isEditingDashboard;
        })

        Button(this.revisionTick >= 0 && !this.store.hasProfiles()
          ? (this.uiLocaleLang === 'en_US' ? 'Add Profile' : '添加配置')
          : (this.revisionTick >= 0 && this.store.isRunning
            ? (this.uiLocaleLang === 'en_US' ? 'Disconnect' : '断开 VPN')
            : (this.uiLocaleLang === 'en_US' ? 'Connect' : '连接 VPN')))
          .id('workspace-primary-action-0')
          .height(42)
          .padding({ left: 18, right: 18 })
          .fontSize(TypeScale.SUB)
          .fontWeight(FontWeight.Medium)
          .borderRadius(21)
          .backgroundColor(this.revisionTick >= 0 && this.store.isRunning
            ? this.getPalette().okContainer : this.getPalette().primary)
          .fontColor(this.revisionTick >= 0 && this.store.isRunning
            ? this.getPalette().onOkContainer : this.getPalette().onPrimary)
          .hoverEffect(HoverEffect.Highlight)
          .onClick((): void => {
            this.handleRailToggleVpn();
          })
      }
      .width('100%')
      .height('100%')
      .padding({
        left: this.workspaceSidePadding(),
        right: this.workspaceHeaderRightPadding()
      })
      .alignItems(VerticalAlign.Center)
    } else {
      Row() {
        Row({ space: 10 }) {
          Text(this.isEditingDashboard
            ? I18n.t('editDashboard', this.uiLocaleLang)
            : I18n.t('dashboard', this.uiLocaleLang))
            .fontSize(TypeScale.NUMBER)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.getPalette().onSurface)
            .layoutWeight(1)

          // Edit Dashboard Button (Pencil / Check — aligned with Bento grid right edge)
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph(this.isEditingDashboard ? $r('sys.symbol.checkmark') : $r('sys.symbol.square_and_pencil'))
              .fontSize(16)
              .fontColor([ImmersiveTitleStyle.foreground(
                this.getPalette(), this.uiLiquidGlass, this.isEditingDashboard
              )])
          }
          .width(34)
          .height(34)
          .borderRadius(17)
          .backgroundColor(ImmersiveTitleStyle.background(this.getPalette(), this.uiLiquidGlass, this.isEditingDashboard))
          .systemMaterial(ImmersiveTitleStyle.material(this.getPalette(), this.uiLiquidGlass, this.isEditingDashboard))
          .onClick((): void => {
            this.isEditingDashboard = !this.isEditingDashboard;
          })
        }
        .width('100%')
        .constraintSize({ maxWidth: ResponsiveLayout.contentMaxWidth(this.effectiveWidthVp()) })
        .padding({
          left: ResponsiveLayout.horizontalPadding(this.effectiveWidthVp()),
          right: ResponsiveLayout.horizontalPadding(this.effectiveWidthVp())
        })
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
    }
  }

  private isSecondaryPageActive(): boolean {
    if (this.activeShortcut.length > 0) {
      return true;
    }
    if (this.currentTab === 'connections' || (this.currentTab === 'dashboard' && this.dashboardDetailOpen)) {
      return true;
    }
    // Proxy chain mode shares the Proxies workspace and keeps the dock accessible.
    if (this.currentTab === 'profiles' && this.profilesSecondaryOpen) {
      return true;
    }
    if (this.currentTab === 'tools' && this.toolsSecondaryOpen) {
      return true;
    }
    return false;
  }

  private shouldHideBottomDock(): boolean {
    return this.hasLeftRail() || this.isSecondaryPageActive();
  }

  private useNativeFloatingGlassDock(): boolean {
    return !this.shouldHideBottomDock() &&
      this.uiNavBarStyle === 'floating' &&
      this.uiLiquidGlass &&
      ImmersiveTitleStyle.isSupported();
  }

  private useSolidFloatingDock(): boolean {
    return !this.shouldHideBottomDock() &&
      this.uiNavBarStyle === 'floating' &&
      (!this.uiLiquidGlass || !ImmersiveTitleStyle.isSupported());
  }

  private useDockedBottomBar(): boolean {
    return !this.shouldHideBottomDock() && this.uiNavBarStyle === 'docked';
  }

  private buildBarFloatingStyle(): FloatingTabBarStyle | undefined {
    if (!this.useNativeFloatingGlassDock()) {
      return undefined;
    }
    return {
      barWidth: {
        smallBarWidth: ResponsiveLayout.floatingBarWidth(this.effectiveWidthVp(), 'floating'),
        mediumBarWidth: ResponsiveLayout.floatingBarWidth(this.effectiveWidthVp(), 'floating'),
        largeBarWidth: ResponsiveLayout.floatingBarWidth(this.effectiveWidthVp(), 'floating')
      },
      barSideMargin: 16,
      barBottomMargin: this.bottomInset,
      maskColor: this.getPalette().page,
      maskHeight: 100 + this.bottomInset,
      systemMaterial: this.getDockMaterial()
    };
  }

  private resolvedTabsBarHeight(): number {
    if (this.useNativeFloatingGlassDock()) {
      return 64;
    }
    if (this.useDockedBottomBar()) {
      return 58 + this.bottomInset;
    }
    return 0;
  }

  private resolvedTabsBarBackground(): ResourceColor {
    if (this.useDockedBottomBar() && !this.uiLiquidGlass) {
      return this.getPalette().floating;
    }
    return Color.Transparent;
  }

  private enabledDashboardWidgets(): DashboardWidgetConfigItem[] {
    const _rev: number = this.revisionTick;
    return _rev >= 0
      ? this.store.dashboardWidgets.filter((item: DashboardWidgetConfigItem): boolean => item.enabled)
      : [];
  }

  private shouldUseWorkspaceHeroRow(): boolean {
    if (!this.useWorkspace() || this.bodyWidth() < 800) {
      return false;
    }
    const enabled: DashboardWidgetConfigItem[] = this.enabledDashboardWidgets();
    const hasOutbound: boolean = enabled.some((item: DashboardWidgetConfigItem): boolean => item.id === 'currentOutbound');
    const hasSpeed: boolean = enabled.some((item: DashboardWidgetConfigItem): boolean => item.id === 'networkSpeed');
    return hasOutbound && hasSpeed;
  }

  private heroWidgetById(id: string): DashboardWidgetConfigItem | null {
    const enabled: DashboardWidgetConfigItem[] = this.enabledDashboardWidgets();
    for (let i: number = 0; i < enabled.length; i++) {
      if (enabled[i].id === id) {
        return enabled[i];
      }
    }
    return null;
  }

  private enabledWidgetsForColumn(colIdx: number, totalCols: number, excludeHeroPair: boolean = false): DashboardWidgetConfigItem[] {
    const base: DashboardWidgetConfigItem[] = this.enabledDashboardWidgets();
    const filtered: DashboardWidgetConfigItem[] = excludeHeroPair
      ? base.filter((item: DashboardWidgetConfigItem): boolean =>
        item.id !== 'currentOutbound' && item.id !== 'networkSpeed')
      : base;
    const packed: DashboardWidgetConfigItem[][] = ResponsiveLayout.packDashboardColumns(
      filtered,
      totalCols,
      this.store.hasProfiles(),
      this.store.proxyGroups.length
    );
    return colIdx >= 0 && colIdx < packed.length ? packed[colIdx] : [];
  }

  private dashboardColumnCount(): number {
    if (this.useWorkspace()) {
      return WorkspaceLayout.dashboardColumns(this.bodyWidth());
    }
    return ResponsiveLayout.dashboardColumns(this.effectiveWidthVp());
  }

  @Builder
  renderDashboardWidget(wItem: DashboardWidgetConfigItem) {
    if (wItem.id === 'currentOutbound') {
      CurrentOutboundCardView({
        palette: this.getPalette(),
        revisionTick: this.revisionTick,
        liveStatsTick: this.liveStatsTick,
        onOpenIpSheet: (): void => {
          this.activeSheet = 'ipDetail';
        },
        onOpenIpPurity: (): void => {
          this.openIpPurityWorkbench(true);
        },
        onRequireProfile: (): void => {
          this.selectTab('profiles');
        }
      })
    } else if (wItem.id === 'networkSpeed') {
      MobileNetworkSpeedCardView({
        palette: this.getPalette(),
        revisionTick: this.revisionTick,
        liveStatsTick: this.liveStatsTick
      })
    } else if (wItem.id === 'outboundMode') {
      OutboundModeCardView({
        palette: this.getPalette(),
        revisionTick: this.revisionTick
      })
    } else if (wItem.id === 'vpnButton') {
      VpnCardView({
        palette: this.getPalette(),
        revisionTick: this.revisionTick,
        onRequireProfile: (): void => {
          this.selectTab('profiles');
        }
      })
    } else if (wItem.id === 'profiles') {
      ProfileSummaryCardView({
        palette: this.getPalette(),
        revisionTick: this.revisionTick,
        onNavigateProfiles: (): void => {
          this.selectTab('profiles');
        }
      })
    } else if (wItem.id === 'serviceStatus') {
      ServiceStatusCardView({
        palette: this.getPalette(),
        revisionTick: this.revisionTick,
        onOpenServicesSheet: (): void => {
          this.activeSheet = 'serviceDetail';
        }
      })
    } else if (wItem.id === 'proxyGroups') {
      ProxyGroupsCardView({
        palette: this.getPalette(),
        revisionTick: this.revisionTick,
        onSelectGroupToSwitch: (groupId: string): void => {
          this.store.selectCurrentGroup(groupId);
          this.selectTab('proxies');
        }
      })
    } else if (wItem.id === 'connectionStats') {
      ConnectionStatsCardView({
        palette: this.getPalette(),
        revisionTick: this.revisionTick,
        liveStatsTick: this.liveStatsTick,
        onOpenFeed: (feed: DashboardFeedKind): void => {
          if (this.hasLeftRail()) {
            this.openShortcut(feed);
          } else {
            this.monitorInitialTab = feed;
            this.selectTab('connections');
          }
        }
      })
    } else if (wItem.id === 'intranetIp') {
      IntranetIpCardView({
        palette: this.getPalette(),
        revisionTick: this.revisionTick
      })
    } else if (wItem.id === 'memoryInfo') {
      MemoryInfoCardView({
        palette: this.getPalette(),
        revisionTick: this.revisionTick,
        liveStatsTick: this.liveStatsTick
      })
    }
  }

  @Builder
  mobileDashboardList() {
    Column({ space: 10 }) {
      Scroll(this.dashboardScroller) {
        Column({ space: this.useWorkspace() ? 18 : ResponsiveLayout.dashboardGap(this.effectiveWidthVp()) }) {
          if (this.revisionTick >= 0 && !this.store.hasProfiles() && !this.isEditingDashboard && this.useWorkspace()) {
            Row({ space: 16 }) {
              Column({ space: 6 }) {
                Text(this.uiLocaleLang === 'en_US' ? 'Add a profile to get started' : '添加配置即可开始使用')
                  .fontSize(TypeScale.TITLE_L)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.getPalette().onSurface)
                Text(this.uiLocaleLang === 'en_US'
                  ? 'Import a subscription URL, select a local YAML file, or drop a configuration file directly onto this window.'
                  : '支持导入 URL 订阅、本地 YAML 配置文件或单节点链接，也支持将配置文件直接拖入窗口。')
                  .fontSize(TypeScale.SUB)
                  .lineHeight(20)
                  .fontColor(this.getPalette().onSurfaceVariant)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Button(this.uiLocaleLang === 'en_US' ? 'Add Profile' : '前往添加配置')
                .height(42)
                .padding({ left: 20, right: 20 })
                .fontSize(TypeScale.SUB)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.getPalette().onPrimary)
                .backgroundColor(this.getPalette().primary)
                .borderRadius(21)
                .hoverEffect(HoverEffect.Highlight)
                .onClick((): void => {
                  this.selectTab('profiles');
                })
            }
            .width('100%')
            .padding(22)
            .backgroundColor(this.getPalette().primarySoft)
            .borderRadius(Radius.XXL)
            .alignItems(VerticalAlign.Center)
          }

          if (this.isEditingDashboard) {
            Column() {
              DashboardEditorView({
                palette: this.getPalette(),
                revisionTick: this.revisionTick,
                onFinishEdit: (): void => {
                  this.isEditingDashboard = false;
                }
              })
            }
            .width('100%')
            .constraintSize({ maxWidth: ResponsiveLayout.readingMaxWidth(this.effectiveWidthVp()) })
          } else {
            // Spacious 2-column Hero Row on Tablet & 2in1 workspace so VPN & Speed cards never feel cramped
            if (this.shouldUseWorkspaceHeroRow()) {
              Row({ space: 18 }) {
                if (this.heroWidgetById('currentOutbound') !== null) {
                  Column() {
                    this.renderDashboardWidget(this.heroWidgetById('currentOutbound')!)
                  }
                  .layoutWeight(1.15)
                }
                if (this.heroWidgetById('networkSpeed') !== null) {
                  Column() {
                    this.renderDashboardWidget(this.heroWidgetById('networkSpeed')!)
                  }
                  .layoutWeight(1)
                }
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)
            }

            if (this.dashboardColumnCount() === 1) {
              ForEach(
                this.enabledWidgetsForColumn(0, 1, this.shouldUseWorkspaceHeroRow()),
                (wItem: DashboardWidgetConfigItem) => {
                  this.renderDashboardWidget(wItem)
                },
                (wItem: DashboardWidgetConfigItem): string => wItem.id
              )
            } else if (this.dashboardColumnCount() === 2) {
              Row({ space: this.useWorkspace() ? 18 : ResponsiveLayout.dashboardGap(this.effectiveWidthVp()) }) {
                Column({ space: this.useWorkspace() ? 18 : ResponsiveLayout.dashboardGap(this.effectiveWidthVp()) }) {
                  ForEach(
                    this.enabledWidgetsForColumn(0, 2, this.shouldUseWorkspaceHeroRow()),
                    (wItem: DashboardWidgetConfigItem) => {
                      this.renderDashboardWidget(wItem)
                    },
                    (wItem: DashboardWidgetConfigItem): string => `c0_${wItem.id}`
                  )
                }
                .layoutWeight(1)

                Column({ space: this.useWorkspace() ? 18 : ResponsiveLayout.dashboardGap(this.effectiveWidthVp()) }) {
                  ForEach(
                    this.enabledWidgetsForColumn(1, 2, this.shouldUseWorkspaceHeroRow()),
                    (wItem: DashboardWidgetConfigItem) => {
                      this.renderDashboardWidget(wItem)
                    },
                    (wItem: DashboardWidgetConfigItem): string => `c1_${wItem.id}`
                  )
                }
                .layoutWeight(1)
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)
            } else {
              Row({ space: this.useWorkspace() ? 18 : ResponsiveLayout.dashboardGap(this.effectiveWidthVp()) }) {
                Column({ space: this.useWorkspace() ? 18 : ResponsiveLayout.dashboardGap(this.effectiveWidthVp()) }) {
                  ForEach(
                    this.enabledWidgetsForColumn(0, 3, this.shouldUseWorkspaceHeroRow()),
                    (wItem: DashboardWidgetConfigItem) => {
                      this.renderDashboardWidget(wItem)
                    },
                    (wItem: DashboardWidgetConfigItem): string => `w0_${wItem.id}`
                  )
                }
                .layoutWeight(1)

                Column({ space: this.useWorkspace() ? 18 : ResponsiveLayout.dashboardGap(this.effectiveWidthVp()) }) {
                  ForEach(
                    this.enabledWidgetsForColumn(1, 3, this.shouldUseWorkspaceHeroRow()),
                    (wItem: DashboardWidgetConfigItem) => {
                      this.renderDashboardWidget(wItem)
                    },
                    (wItem: DashboardWidgetConfigItem): string => `w1_${wItem.id}`
                  )
                }
                .layoutWeight(1)

                Column({ space: this.useWorkspace() ? 18 : ResponsiveLayout.dashboardGap(this.effectiveWidthVp()) }) {
                  ForEach(
                    this.enabledWidgetsForColumn(2, 3, this.shouldUseWorkspaceHeroRow()),
                    (wItem: DashboardWidgetConfigItem) => {
                      this.renderDashboardWidget(wItem)
                    },
                    (wItem: DashboardWidgetConfigItem): string => `w2_${wItem.id}`
                  )
                }
                .layoutWeight(1)
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)
            }
          }
        }
        .width('100%')
        .constraintSize({
          maxWidth: this.useWorkspace()
            ? WORKSPACE_MAX_WIDTH
            : ResponsiveLayout.contentMaxWidth(this.effectiveWidthVp())
        })
        .padding({
          left: this.useWorkspace()
            ? WorkspaceLayout.padding(this.effectiveWidthVp())
            : ResponsiveLayout.horizontalPadding(this.effectiveWidthVp()),
          right: this.useWorkspace()
            ? WorkspaceLayout.padding(this.effectiveWidthVp())
            : ResponsiveLayout.horizontalPadding(this.effectiveWidthVp()),
          top: this.useWorkspace() ? 8 : 4,
          bottom: this.hasLeftRail()
            ? 32 + this.bottomInset
            : ResponsiveLayout.bottomContentPadding(this.effectiveWidthVp(), this.bottomInset)
        })
        .opacity(this.enteringSection === 0 ? 0 : 1)
        .translate({
          x: this.enteringSection === 0 ? this.entryX : 0,
          y: this.enteringSection === 0 ? this.entryY : 0
        })
      }
      .contentStartOffset(this.workspaceHeaderHeight() + this.effectiveTopInset())
      .contentEndOffset(this.bottomInset)
      .scrollBar(this.useWorkspace() ? BarState.Auto : BarState.Off)
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  ipQualityDetailSheetOverlay() {
    Stack({ alignContent: ResponsiveLayout.isCompact(this.effectiveWidthVp()) ? Alignment.Bottom : Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.getPalette().scrim)
        .onClick((): void => {
          this.activeSheet = 'none';
        })

      Column({ space: 14 }) {
        Row() {
          Text(this.uiLocaleLang === 'en_US' ? 'Outbound IP Details' : '出口 IP 详情')
            .fontSize(TypeScale.TITLE)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.getPalette().onSurface)
            .layoutWeight(1)

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(14)
              .fontColor([this.getPalette().onSurfaceVariant])
          }
          .width(30)
          .height(30)
          .borderRadius(15)
          .backgroundColor(this.getPalette().block)
          .onClick((): void => {
            this.activeSheet = 'none';
          })
        }
        .width('100%')

        Row({ space: 12 }) {
          Stack({ alignContent: Alignment.Center }) {
            Text(
              ThemeManager.countryFlagEmoji(
                this.store.outboundIpInfo.countryCode,
                this.store.outboundIpInfo.countryName
              ) || this.store.outboundIpInfo.countryCode
            )
              .fontSize(
                ThemeManager.countryFlagEmoji(
                  this.store.outboundIpInfo.countryCode,
                  this.store.outboundIpInfo.countryName
                ).length > 0 ? TypeScale.NUMBER : TypeScale.HEADLINE
              )
              .fontWeight(FontWeight.Bold)
              .fontColor(this.getPalette().primary)
          }
          .width(48)
          .height(48)
          .borderRadius(Radius.L)
          .backgroundColor(this.getPalette().primarySoft)

          Column({ space: 4 }) {
            Text(this.store.outboundIpInfo.ip)
              .fontSize(TypeScale.TITLE_L)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.getPalette().onSurface)
            Text(
              ThemeManager.countryDisplayName(
                this.store.outboundIpInfo.countryCode,
                this.store.outboundIpInfo.countryName,
                this.uiLocaleLang
              )
            )
              .fontSize(TypeScale.SUB)
              .fontColor(this.getPalette().onSurfaceVariant)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .width('100%')
        .padding(14)
        .backgroundColor(this.getPalette().block)
        .borderRadius(Radius.XL)

        Column({ space: 10 }) {
          Row() {
            Text(this.uiLocaleLang === 'en_US' ? 'Network Type' : '网络类型')
              .fontSize(TypeScale.SUB)
              .fontColor(this.getPalette().onSurfaceVariant)
            Blank()
            Text(ThemeManager.formatIpTypeLabel(this.store.outboundIpInfo.ipType, this.uiLocaleLang))
              .fontSize(TypeScale.CAPTION)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.getPalette().onSurface)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .backgroundColor(this.getPalette().inset)
              .borderRadius(Radius.S)
          }
          .width('100%')

          Row() {
            Text(this.uiLocaleLang === 'en_US' ? 'Line Quality' : '线路评估')
              .fontSize(TypeScale.SUB)
              .fontColor(this.getPalette().onSurfaceVariant)
            Blank()
            Text(ThemeManager.formatIpQualityLabel(this.store.outboundIpInfo.qualityLevel, this.uiLocaleLang))
              .fontSize(TypeScale.CAPTION)
              .fontWeight(FontWeight.Medium)
              .fontColor(ThemeManager.ipQualityTextColor(this.store.outboundIpInfo.qualityLevel, this.getPalette()))
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .backgroundColor(ThemeManager.ipQualityBgColor(this.store.outboundIpInfo.qualityLevel, this.getPalette()))
              .borderRadius(Radius.S)
          }
          .width('100%')

          Row() {
            Text('ASN / ISP')
              .fontSize(TypeScale.SUB)
              .fontColor(this.getPalette().onSurfaceVariant)
            Blank()
            Text(`${this.store.outboundIpInfo.asn} ${this.store.outboundIpInfo.organization}`.trim() || '-')
              .fontSize(TypeScale.SUB)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.getPalette().onSurface)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .textAlign(TextAlign.End)
              .constraintSize({ maxWidth: 260 })
          }
          .width('100%')

          if (this.store.outboundIpInfo.qualityScore > 0) {
            Row() {
              Text(this.uiLocaleLang === 'en_US' ? 'Purity Score' : '综合纯净度')
                .fontSize(TypeScale.SUB)
                .fontColor(this.getPalette().onSurfaceVariant)
              Blank()
              Text(`${this.store.outboundIpInfo.qualityScore} / 100`)
                .fontSize(TypeScale.SUB)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.getPalette().primaryText)
                .fontFeature('"tnum" on')
            }
            .width('100%')
          }

          if (this.store.outboundIpInfo.timezone.length > 0) {
            Row() {
              Text(this.uiLocaleLang === 'en_US' ? 'Timezone' : '所在时区')
                .fontSize(TypeScale.SUB)
                .fontColor(this.getPalette().onSurfaceVariant)
              Blank()
              Text(this.store.outboundIpInfo.timezone)
                .fontSize(TypeScale.SUB)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.getPalette().onSurface)
            }
            .width('100%')
          }
        }
        .width('100%')
        .padding(16)
        .backgroundColor(this.getPalette().block)
        .borderRadius(Radius.XL)

        Button() {
          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.shield_checkered'))
              .fontSize(16)
              .fontColor([this.getPalette().onPrimary])
            Text(this.uiLocaleLang === 'en_US'
              ? 'Run Full IP Purity & Unlock Check'
              : '深度 IP 纯净度与解锁体检')
              .fontSize(TypeScale.BODY)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.getPalette().onPrimary)
          }
        }
        .width('100%')
        .height(44)
        .backgroundColor(this.getPalette().primary)
        .borderRadius(22)
        .hoverEffect(HoverEffect.Highlight)
        .onClick((): void => {
          this.activeSheet = 'none';
          this.openIpPurityWorkbench(true);
        })
      }
      .width('100%')
      .constraintSize({ maxWidth: ResponsiveLayout.sheetMaxWidth(this.effectiveWidthVp()) })
      .padding({ left: 22, right: 22, top: 20, bottom: 28 })
      .margin(ResponsiveLayout.isCompact(this.effectiveWidthVp()) ? 0 : 20)
      .backgroundColor(this.getPalette().card)
      .borderRadius(ResponsiveLayout.isCompact(this.effectiveWidthVp())
        ? { topLeft: 32, topRight: 32 }
        : 28)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  serviceStatusDetailSheetOverlay() {
    Stack({ alignContent: ResponsiveLayout.isCompact(this.effectiveWidthVp()) ? Alignment.Bottom : Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.getPalette().scrim)
        .onClick((): void => {
          this.activeSheet = 'none';
        })

      Column({ space: 12 }) {
        Row({ space: 10 }) {
          Text(I18n.t('serviceStatus', this.uiLocaleLang))
            .fontSize(TypeScale.TITLE)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.getPalette().onSurface)
            .layoutWeight(1)

          Button() {
            Text(this.uiLocaleLang === 'en_US' ? 'Check All' : '全部检测')
              .fontSize(TypeScale.CAPTION)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.getPalette().onPrimary)
          }
          .height(30)
          .padding({ left: 12, right: 12 })
          .backgroundColor(this.getPalette().primary)
          .borderRadius(15)
          .onClick((): void => {
            this.store.recheckAllServices();
          })

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(14)
              .fontColor([this.getPalette().onSurfaceVariant])
          }
          .width(30)
          .height(30)
          .borderRadius(15)
          .backgroundColor(this.getPalette().block)
          .onClick((): void => {
            this.activeSheet = 'none';
          })
        }
        .width('100%')

        Grid() {
          ForEach(
            this.store.serviceProbes,
            (srv: ServiceProbeItem) => {
              GridItem() {
                Row({ space: 10 }) {
                  Stack({ alignContent: Alignment.Center }) {
                    Image(this.getMediaIcon(srv.iconName))
                      .width(18)
                      .height(18)
                      .fillColor(this.getPalette().onSurface)
                  }
                  .width(32)
                  .height(32)
                  .borderRadius(Radius.S)
                  .backgroundColor(this.getPalette().inset)

                  Column({ space: 2 }) {
                    Text(srv.name)
                      .fontSize(TypeScale.SUB)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.getPalette().onSurface)
                    Text(this.getServiceDetailLabel(srv))
                      .fontSize(TypeScale.CAPTION)
                      .fontColor(ThemeManager.delayColor(srv.delayMs, this.getPalette()))
                      .fontFeature('"tnum" on')
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                }
                .width('100%')
                .padding(12)
                .backgroundColor(this.getPalette().block)
                .borderRadius(Radius.L)
              }
            },
            (srv: ServiceProbeItem): string => `${srv.id}_${srv.delayMs}_${srv.status}`
          )
        }
        .columnsTemplate('1fr 1fr')
        .columnsGap(8)
        .rowsGap(8)
        .height(380)
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxWidth: ResponsiveLayout.sheetMaxWidth(this.effectiveWidthVp()) })
      .padding({ left: 20, right: 20, top: 20, bottom: 26 })
      .margin(ResponsiveLayout.isCompact(this.effectiveWidthVp()) ? 0 : 20)
      .backgroundColor(this.getPalette().card)
      .borderRadius(ResponsiveLayout.isCompact(this.effectiveWidthVp())
        ? { topLeft: 32, topRight: 32 }
        : 28)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  dashboardNavDestination(name: string) {
    if (name === 'ipPurity') {
      IpPurityCheckView({
        palette: this.getPalette(),
        revisionTick: this.revisionTick,
        showBackButton: true,
        autoStartOnAppear: true,
        onBack: (): void => {
          this.selectTab('dashboard');
        }
      })
    } else if (name === 'requests') {
      RequestsMonitorPage({
        palette: this.getPalette(),
        revisionTick: this.revisionTick,
        showBackButton: true,
        onBack: (): void => {
          this.selectTab('dashboard');
        }
      })
    } else if (name === 'dns') {
      DnsQueriesMonitorPage({
        palette: this.getPalette(),
        revisionTick: this.revisionTick,
        showBackButton: true,
        onBack: (): void => {
          this.selectTab('dashboard');
        }
      })
    } else {
      LiveConnectionsPage({
        palette: this.getPalette(),
        revisionTick: this.revisionTick,
        showBackButton: true,
        onBack: (): void => {
          this.selectTab('dashboard');
        }
      })
    }
  }

  @Builder
  dashboardPage() {
    ImmersiveTitlePage({
      palette: this.getPalette(),
      immersiveEnabled: this.uiLiquidGlass,
      scrollUnderTitle: true,
      headerHeight: this.workspaceHeaderHeight(),
      revisionTick: this.revisionTick,
      navPathStack: this.dashboardNavStack,
      header: (): void => { this.dashboardTopBar(); },
      bodyContent: (): void => {
        this.mobileDashboardList()
      },
      navDestinationBuilder: (name: string): void => {
        this.dashboardNavDestination(name);
      },
      onNavBarVisibilityChange: (isVisible: boolean): void => {
        if (isVisible && this.dashboardNavStack.size() === 0 && this.dashboardDetailOpen) {
          this.dashboardDetailOpen = false;
          if (this.currentTab === 'connections') {
            this.currentTab = 'dashboard';
          }
        }
      }
    })
  }

  @Builder
  workspaceShortcutBody(shortcutId: string) {
    if (shortcutId === 'ipPurity') {
      IpPurityCheckView({
        palette: this.getPalette(),
        revisionTick: this.revisionTick,
        showBackButton: false,
        embeddedWorkspace: true,
        autoStartOnAppear: true
      })
    } else if (shortcutId === 'connections') {
      LiveConnectionsPage({
        palette: this.getPalette(),
        revisionTick: this.revisionTick,
        showBackButton: false,
        embeddedWorkspace: true
      })
    } else if (shortcutId === 'requests') {
      RequestsMonitorPage({
        palette: this.getPalette(),
        revisionTick: this.revisionTick,
        showBackButton: false,
        embeddedWorkspace: true
      })
    } else if (shortcutId === 'dns') {
      DnsQueriesMonitorPage({
        palette: this.getPalette(),
        revisionTick: this.revisionTick,
        showBackButton: false,
        embeddedWorkspace: true
      })
    } else if (shortcutId === 'rules') {
      RulesMonitorPage({
        palette: this.getPalette(),
        revisionTick: this.revisionTick,
        showBackButton: false,
        embeddedWorkspace: true
      })
    } else {
      LogsMonitorPage({
        palette: this.getPalette(),
        revisionTick: this.revisionTick,
        showBackButton: false,
        embeddedWorkspace: true
      })
    }
  }

  private handleRailToggleVpn(): void {
    if (this.store.isVpnTransitioning) {
      return;
    }
    if (!this.store.hasProfiles()) {
      this.selectTab('profiles');
      try {
        this.getUIContext().getPromptAction().showToast({
          message: this.uiLocaleLang === 'en_US' ? 'Add a profile first to connect' : '请先添加配置后再连接 VPN',
          duration: 1800
        });
      } catch (_err) {}
      return;
    }
    this.store.toggleRunningAsync();
  }

  private handleGlobalKeyEvent(event: KeyEvent): void {
    if (!this.launchReady || event.type !== KeyType.Down) {
      return;
    }
    let hasCtrlOrMeta: boolean = false;
    try {
      const ctrlPressed: boolean = event.getModifierKeyState ? event.getModifierKeyState(['Ctrl']) : false;
      const metaPressed: boolean = event.getModifierKeyState ? event.getModifierKeyState(['Meta']) : false;
      hasCtrlOrMeta = ctrlPressed || metaPressed;
    } catch (_modErr) {
      hasCtrlOrMeta = false;
    }
    if (!hasCtrlOrMeta) {
      return;
    }
    if (event.keyCode === KeyCode.KEYCODE_K) {
      this.focusWorkspaceSearch();
    } else if (event.keyCode === KeyCode.KEYCODE_T) {
      this.triggerDelayTest();
    } else if (event.keyCode === KeyCode.KEYCODE_1) {
      this.selectTab('dashboard');
    } else if (event.keyCode === KeyCode.KEYCODE_2) {
      this.selectTab('proxies');
    } else if (event.keyCode === KeyCode.KEYCODE_3) {
      this.selectTab('profiles');
    } else if (event.keyCode === KeyCode.KEYCODE_4) {
      this.selectTab('tools');
    }
  }

  @Builder
  mobileTabs() {
    Tabs({ index: this.getMobileTabIndex(this.currentTab), controller: this.mobileTabsController }) {
      TabContent() {
        this.dashboardPage()
      }
      .tabBar(this.mobileDockItem('dashboard', $r('sys.symbol.square_grid_2x2'), 'dashboard'))
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      TabContent() {
        ProxiesMainView({
          palette: this.getPalette(),
          revisionTick: this.revisionTick,
          onGoAddProfile: (): void => { this.selectTab('profiles'); }
        })
      }
      .tabBar(this.mobileDockItem('proxies', $r('sys.symbol.globe_badge_heart'), 'proxies'))
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      TabContent() {
        ProfilesMainView({ palette: this.getPalette(), revisionTick: this.revisionTick })
      }
      .tabBar(this.mobileDockItem('profiles', $r('sys.symbol.doc_text'), 'profiles'))
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      TabContent() {
        ToolsMainView({
          palette: this.getPalette(),
          revisionTick: this.revisionTick
        })
      }
      .tabBar(this.mobileDockItem('tools', $r('sys.symbol.gearshape'), 'tools'))
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    }
    .width('100%')
    .height('100%')
    .scrollable(false)
    .animationMode(this.useWorkspace() ? AnimationMode.NO_ANIMATION : AnimationMode.CONTENT_FIRST)
    .animationCurve(this.reduceMotion ? Curve.Linear : this.tabSpring)
    .animationDuration(this.useWorkspace() || this.reduceMotion ? 0 : 220)
    .barOverlap(this.useNativeFloatingGlassDock() || (this.useDockedBottomBar() && this.uiLiquidGlass))
    .vertical(false)
    .barPosition(BarPosition.End)
    .barHeight(this.resolvedTabsBarHeight())
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .barBackgroundColor(this.resolvedTabsBarBackground())
    .divider(this.useDockedBottomBar() ? { strokeWidth: 0.5, color: this.getPalette().divider } : null)
    .barFloatingStyle(this.buildBarFloatingStyle())
    .onAnimationStart((_index: number, targetIndex: number, _extraInfo: TabsAnimationEvent): void => {
      this.selectedDockTab = this.getTabForIndex(targetIndex);
    })
    .onChange((index: number): void => {
      this.activateTab(index);
    })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Row() {
        if (this.hasLeftRail()) {
          LexiWorkspaceRail({
            palette: this.getPalette(),
            railWidth: this.railWidth(),
            titleHeight: this.workspaceHeaderHeight(),
            activeSection: this.currentSectionIndex(),
            reduceMotion: this.reduceMotion,
            localeLang: this.uiLocaleLang,
            revisionTick: this.revisionTick,
            liveStatsTick: this.liveStatsTick,
            viewportHeight: this.effectiveHeightVp(),
            onSelectTab: (idx: number): void => {
              this.selectTab(this.getTabForIndex(idx));
            },
            onOpenShortcut: (shortcutId: string): void => {
              this.openShortcut(shortcutId);
            },
            onToggleVpn: (): void => {
              this.handleRailToggleVpn();
            },
            onSearch: (): void => {
              this.focusWorkspaceSearch();
            },
            onTestDelay: (): void => {
              this.triggerDelayTest();
            }
          })
        }

        Column() {
          this.mobileTabs()
        }
        .layoutWeight(1)
        .height('100%')
        .visibility(this.activeShortcut.length > 0 ? Visibility.None : Visibility.Visible)

        ForEach(this.mountedShortcuts, (shortcutId: string) => {
          Column() {
            LexiWorkspacePanel({
              shortcutId: shortcutId,
              palette: this.getPalette(),
              availableWidth: this.bodyWidth(),
              headerHeight: this.workspaceHeaderHeight(),
              sidePadding: this.workspaceSidePadding(),
              buttonInset: this.titleButtonWidth,
              entering: this.enteringSection === 4 + WORKSPACE_SHORTCUTS.indexOf(shortcutId),
              offsetY: this.entryY,
              revisionTick: this.revisionTick,
              liveStatsTick: this.liveStatsTick,
              onSelectShortcut: (nextId: string): void => {
                this.openShortcut(nextId);
              },
              onBack: (): void => {
                this.activeShortcut = '';
              }
            }) {
              this.workspaceShortcutBody(shortcutId)
            }
          }
          .layoutWeight(1)
          .height('100%')
          .alignItems(HorizontalAlign.Center)
          .visibility(this.activeShortcut === shortcutId ? Visibility.Visible : Visibility.None)
        }, (shortcutId: string): string => shortcutId)
      }
      .width('100%')
      .height('100%')
      .opacity(this.launchReady ? 1 : 0)
      .animation({ duration: this.reduceMotion ? 0 : 220, curve: this.selectionCurve })

      if (this.launchReady && this.useSolidFloatingDock()) {
        LexiSolidFloatingDock({
          selectedTab: this.selectedDockTab,
          localeLang: this.uiLocaleLang,
          dockWidth: ResponsiveLayout.floatingBarWidth(this.effectiveWidthVp(), 'floating'),
          bottomInset: this.bottomInset,
          reduceMotion: this.reduceMotion,
          palette: this.getPalette(),
          onSelectTab: (tab: string): void => {
            this.selectTab(tab as MainTabKey);
          }
        })
      }

      if (this.activeSheet === 'ipDetail') {
        this.ipQualityDetailSheetOverlay()
      } else if (this.activeSheet === 'serviceDetail') {
        this.serviceStatusDetailSheetOverlay()
      }

      if (!this.launchReady) {
        Column() {
          LexiLaunchScreen({
            palette: this.getPalette(),
            startupStep: this.startupStep,
            errorMessage: this.startupError,
            reduceMotion: this.reduceMotion,
            localeLang: this.uiLocaleLang,
            topInset: this.effectiveTopInset(),
            bottomInset: this.bottomInset,
            onRetry: (): void => {
              this.runLaunchSequenceAsync();
            }
          })
        }
        .width('100%')
        .height('100%')
        .zIndex(20)
        .transition(ImmersivePageTransition.launchOverlay())
      }
    }
    .width('100%')
    .height(LayoutPolicy.matchParent)
    .background(this.getPalette().page)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .onKeyEvent((event: KeyEvent): void => {
      this.handleGlobalKeyEvent(event);
    })
    .onAreaChange((_oldVal: Area, newVal: Area): void => {
      const w: number = Number(newVal.width);
      const h: number = Number(newVal.height);
      let changed: boolean = false;
      if (w > 0 && Math.abs(w - this.windowWidthVp) > 2) {
        this.windowWidthVp = w;
        AppStorage.setOrCreate<number>('lexiWindowWidthVp', w);
        changed = true;
      }
      if (h > 0 && Math.abs(h - this.windowHeightVp) > 2) {
        this.windowHeightVp = h;
        AppStorage.setOrCreate<number>('lexiWindowHeightVp', h);
        changed = true;
      }
      if (changed) {
        this.syncWorkspaceChrome();
        if (!this.hasLeftRail() && this.activeShortcut.length > 0) {
          this.activeShortcut = '';
        }
      }
    })
  }
}
