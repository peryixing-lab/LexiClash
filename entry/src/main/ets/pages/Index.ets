import { DashboardDetailSheet } from '../components/DashboardDetailSheet';
import { PresentationStyle } from '../common/PresentationStyle';
import { ImmersiveTitleStyle } from '../common/ImmersiveTitleStyle';
// Index.ets — Yueying application shell for HarmonyOS (Phone, Tablet & 2in1 Workspace).

import { accessibility } from '@kit.AccessibilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { LengthMetrics, UIUtils } from '@kit.ArkUI';
import { LexiMotion, SectionAnimator, SectionEntry } from '../common/LexiMotion';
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
import { TypeScale } from '../common/DesignTokens';
import { WORKSPACE_MAX_WIDTH, WorkspaceLayout } from '../common/WorkspaceLayout';
import { FlClashColorPalette, I18n, ThemeManager } from '../common/ThemeManager';
import {
  DashboardFeedKind,
  DashboardWidgetConfigItem,
  LexiMonitorTab,
  NavBarStyleKind
} from '../core/CoreProtocol';
import { AppStateStore } from '../store/AppStateStore';
import { ProfileSummary } from '../core/ProfileSummary';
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
  @State private sheetCoverage: number = 0;
  private stopObservingSheets: () => void = (): void => {};
  private readonly sectionAnimator: SectionAnimator = new SectionAnimator();
  @State private entry: SectionEntry = LexiMotion.section(0, 0, false, true);
  @StorageProp('lexiWindowWidthVp') storedWindowWidthVp: number = 0;
  @StorageProp('lexiWindowHeightVp') storedWindowHeightVp: number = 0;
  @StorageProp('lexiTopInset') titleTopInset: number = 0;
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  @StorageProp('lexiTitleButtonWidth') titleButtonWidth: number = 0;
  @StorageProp('lexiDecorIntegrated') decorIntegrated: boolean = false;
  @StorageProp('lexiKeyboardVisible') keyboardVisible: boolean = false;
  @StorageProp('lexiFloatingWindow') floatingWindow: boolean = false;
  @StorageProp('lexiProfilesSecondary') profilesSecondaryOpen: boolean = false;
  @StorageProp('lexiToolsSecondary') toolsSecondaryOpen: boolean = false;
  @StorageProp('lexiPendingAction') @Watch('consumePendingAction') pendingActionToken: string = '';
  @StorageProp('lexiPendingImport') @Watch('consumePendingImport') pendingImportPayload: string = '';
  @StorageProp('lexiOpenWorkspaceShortcut') @Watch('consumeWorkspaceShortcut') pendingWorkspaceShortcut: string = '';
  @State isEditingDashboard: boolean = false;
  @State addProfileRequested: boolean = false;
  @StorageProp('lexiFontScale') fontScale: number = 1;
  @State dashboardSheetOpen: boolean = false;
  @State sheetKind: 'ipDetail' | 'serviceDetail' = 'serviceDetail';
  @State launchReady: boolean = false;
  @State startupError: string = '';
  private launchGeneration: number = 0;
  private lastHandledActionToken: string = '';
  private lastHandledImportPayload: string = '';
  private lastHandledShortcutToken: string = '';

  @StorageProp('lexiSystemDark') @Watch('updateWindowChrome') systemDarkMode: boolean = false;
  @StorageProp('lexiWindowReady') @Watch('updateWindowChrome') immersiveWindowReady: boolean = false;
  private mobileTabsController: TabsController = new TabsController();
  private dashboardNavStack: NavPathStack = new NavPathStack();
  private dashboardScroller: Scroller = new Scroller();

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
      this.sectionAnimator.cancel();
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
    this.uiLocaleLang = this.store.localeLang;
    this.syncAppearanceStorage();
    this.store.subscribe(this.storeListener);
    this.store.subscribeLiveStats(this.liveStatsListener);
    this.stopObservingSheets = PresentationStyle.observeSheets(this.getUIContext(), (covered: boolean): void => {
      const target: number = covered ? 1 : 0;
      if (this.reduceMotion) { this.sheetCoverage = target; return; }
      this.getUIContext().animateTo(LexiMotion.backdropTiming(), (): void => { this.sheetCoverage = target; });
    }, (fraction: number): void => {
      // The sheet supplies interpolated samples, including its native snap-back.
      // Applying another spring here would make the page lag the finger.
      if (!this.reduceMotion) { this.sheetCoverage = fraction; }
    });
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

  private async runLaunchSequenceAsync(): Promise<void> {
    const generation: number = ++this.launchGeneration;
    this.startupError = '';
    try {
      // Profile hydration is mandatory. Only the optional session probe has a timeout.
      await this.store.awaitStartupReadyAsync(320);
      if (generation !== this.launchGeneration) { return; }
      this.launchReady = true;
      this.syncWorkspaceChrome();
      this.consumePendingAction();
      this.consumePendingImport();
      this.consumeWorkspaceShortcut();
      this.store.checkAndRunAutoUpdateProfilesAsync();
    } catch (err) {
      if (generation !== this.launchGeneration) { return; }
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
        const text: string = await ImportCoordinator.readProfileText(intent.fileUri);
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
          const err: string = await this.store.importUriTextToProfileAsync(active.id, 'prepend', intent.content);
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
    this.launchGeneration++;
    this.sectionAnimator.cancel();
    this.enteringSection = -1;
    this.store.unsubscribe(this.storeListener);
    this.store.unsubscribeLiveStats(this.liveStatsListener);
    this.stopObservingSheets();
    this.sheetCoverage = 0;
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
    if (this.dashboardSheetOpen) {
      this.dashboardSheetOpen = false;
      return true;
    }
    if (this.activeShortcut.length > 0) {
      this.closeShortcut();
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

  private playSectionEntry(from: number, to: number): void {
    if (!this.launchReady || this.reduceMotion || from === to) { return; }
    this.entry = LexiMotion.section(from, to, this.hasLeftRail(), this.reduceMotion);
    this.enteringSection = to;
    this.sectionAnimator.settle(this.getUIContext(), this.entry, (): void => {
      this.enteringSection = -1;
    });
  }

  private closeShortcut(): void {
    if (!this.activeShortcut) { return; }
    const from: number = this.currentSectionIndex();
    this.activeShortcut = '';
    this.playSectionEntry(from, this.currentSectionIndex());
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
    if (leavingShortcut || this.currentTab !== tab) {
      try { this.getUIContext().getFocusController().clearFocus(); } catch (_err) {}
    }
    if (leavingShortcut) { this.activeShortcut = ''; }
    const returningToDashboard: boolean = this.dashboardDetailOpen;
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
      if (leavingShortcut && this.hasLeftRail()) {
        this.playSectionEntry(from, index);
      } else if (tab === 'dashboard' && !returningToDashboard) {
        this.dashboardScroller.scrollEdge(Edge.Top);
      }
    }
    // Tabs switches directly to its destination. Only that content moves, not intermediate tabs.
    this.mobileTabsController.changeIndex(index);
  }

  private goToProfiles(): void {
    // Let a lazily mounted Profiles tab build its destination on the first frame.
    if (!this.store.hasProfiles() && !this.profilesSecondaryOpen) {
      this.addProfileRequested = true;
    }
    this.selectTab('profiles');
  }

  private activateTab(index: number): void {
    const from: number = this.getMobileTabIndex(this.currentTab);
    this.currentTab = index === 0 && this.dashboardDetailOpen ? 'connections' : this.getTabForIndex(index);
    this.selectedDockTab = this.getTabForIndex(index);
    this.playSectionEntry(from, index);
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

  private dashboardSubtitle(): string {
    const _rev: number = this.revisionTick;
    if (_rev < 0) {
      return '';
    }
    const isEn: boolean = this.uiLocaleLang === 'en_US';
    if (this.isEditingDashboard) {
      return isEn ? 'Toggle cards or adjust dashboard order' : '勾选需要显示的卡片并调整顺序';
    }
    return ProfileSummary.dashboardCounts(this.store.getCurrentProfile(), isEn);
  }

  @Builder
  mobileDockItem(tab: MainTabKey, iconRes: Resource, labelKey: string) {
    Column({ space: 4 }) {
      SymbolGlyph(iconRes)
        .fontSize(20).maxFontScale(1.2)
        .scale(LexiMotion.tabIcon(this.selectedDockTab === tab, this.reduceMotion))
        .animation(LexiMotion.tabSelection(this.reduceMotion))
        .fontColor([this.selectedDockTab === tab ? this.getPalette().primaryText : this.getPalette().onSurfaceVariant])
      Text(I18n.t(labelKey, this.uiLocaleLang))
        .fontSize(TypeScale.CAPTION).maxLines(1)
        .maxFontScale(tab === 'dashboard' && this.uiLocaleLang === 'en_US' ? 1 : 1.2)
        .minFontSize(TypeScale.MICRO).maxFontSize(TypeScale.CAPTION)
        .fontWeight(this.selectedDockTab === tab ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.selectedDockTab === tab ? this.getPalette().primaryText : this.getPalette().onSurfaceVariant)
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .accessibilityGroup(true)
    .accessibilityText(I18n.t(labelKey, this.uiLocaleLang))
    .accessibilitySelected(this.selectedDockTab === tab)
    .height(this.useDockedBottomBar() ? 58 + this.bottomInset : 52)
    .padding({ bottom: this.useDockedBottomBar() ? this.bottomInset : 0 })
    .clickEffect(LexiMotion.press(this.reduceMotion))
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
            .fontSize(TypeScale.PAGE)
            .fontWeight(FontWeight.Bold)
            .letterSpacing(TypeScale.TRACKING_DISPLAY)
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

        if (this.revisionTick >= 0 && this.store.hasProfiles() && !this.isEditingDashboard) {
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
            .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
            .onClick((): void => {
              this.submitDashboardSearch();
            })

            TextInput({
              text: this.dashboardSearchQuery,
              placeholder: this.uiLocaleLang === 'en_US' ? 'Search proxies…' : '搜索代理节点…'
            })
              .id('workspace-search-dashboard')
              .enableKeyboardOnFocus(false)
              .layoutWeight(1)
              .height(40)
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
          .height(40)
          .borderRadius(20)
          .backgroundColor(ImmersiveTitleStyle.background(this.getPalette(), this.uiLiquidGlass, false))
          .systemMaterial(ImmersiveTitleStyle.searchMaterial(this.getPalette(), this.uiLiquidGlass))
        }

        Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
          Row({ space: 6 }) {
            SymbolGlyph(this.isEditingDashboard ? $r('sys.symbol.checkmark') : $r('sys.symbol.square_and_pencil'))
              .fontSize(15)
              .fontColor([ImmersiveTitleStyle.iconForeground(
                this.getPalette(), this.uiLiquidGlass, this.isEditingDashboard
              )])
            if (this.bodyWidth() >= 820) {
              Text(this.isEditingDashboard
                ? (this.uiLocaleLang === 'en_US' ? 'Done' : '完成')
                : (this.uiLocaleLang === 'en_US' ? 'Customize' : '编辑布局'))
                .fontSize(TypeScale.SUB)
                .fontWeight(FontWeight.Medium)
                .fontColor(ImmersiveTitleStyle.foreground(
                  this.getPalette(), this.uiLiquidGlass, this.isEditingDashboard
                ))
            }
          }
          .padding({ left: 14, right: 14 })
        }
        .height(40)
        .borderRadius(20)
        .backgroundColor(ImmersiveTitleStyle.background(
          this.getPalette(), this.uiLiquidGlass, this.isEditingDashboard
        ))
        .systemMaterial(ImmersiveTitleStyle.material(
          this.getPalette(), this.uiLiquidGlass, this.isEditingDashboard, this.reduceMotion
        ))
        .accessibilityText(this.isEditingDashboard
          ? (this.uiLocaleLang === 'en_US' ? 'Done' : '完成') : I18n.t('editDashboard', this.uiLocaleLang))
        .hoverEffect(HoverEffect.Highlight)
        .animation(LexiMotion.selection(this.reduceMotion))
        .clickEffect(ImmersiveTitleStyle.pressEffect(this.uiLiquidGlass, this.reduceMotion))
        .onClick((): void => {
          this.isEditingDashboard = !this.isEditingDashboard;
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
            .fontSize(TypeScale.PAGE).maxFontScale(1.35).maxLines(1)
            .minFontSize(TypeScale.TITLE).maxFontSize(TypeScale.PAGE)
            .fontWeight(FontWeight.Bold)
            .letterSpacing(TypeScale.TRACKING_DISPLAY)
            .fontColor(this.getPalette().onSurface)
            .layoutWeight(1)

          // Edit Dashboard Button (Pencil / Check — aligned with Bento grid right edge)
          Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
            SymbolGlyph(this.isEditingDashboard ? $r('sys.symbol.checkmark') : $r('sys.symbol.square_and_pencil'))
              .fontSize(16)
              .fontColor([ImmersiveTitleStyle.iconForeground(
                this.getPalette(), this.uiLiquidGlass, this.isEditingDashboard
              )])
          }
          .width(40).height(40).padding(0)
          .responseRegion({ x: -2, y: -2, width: 44, height: 44 })
          .backgroundColor(ImmersiveTitleStyle.background(this.getPalette(), this.uiLiquidGlass, this.isEditingDashboard))
          .systemMaterial(ImmersiveTitleStyle.material(
            this.getPalette(), this.uiLiquidGlass, this.isEditingDashboard, this.reduceMotion
          ))
          .accessibilityText(this.isEditingDashboard
            ? (this.uiLocaleLang === 'en_US' ? 'Done' : '完成')
            : I18n.t('editDashboard', this.uiLocaleLang))
          .clickEffect(ImmersiveTitleStyle.pressEffect(this.uiLiquidGlass, this.reduceMotion, 'icon'))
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
    return this.hasLeftRail() || this.isSecondaryPageActive() || this.keyboardVisible;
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

  private effectiveDockBottomMargin(): number {
    if (this.bottomInset > 0) {
      return this.bottomInset;
    }
    return this.floatingWindow ? 10 : 14;
  }

  private buildBarFloatingStyle(): FloatingTabBarStyle | undefined {
    if (!this.useNativeFloatingGlassDock()) {
      return undefined;
    }
    const dockMat = ImmersiveTitleStyle.dockMaterial(this.getPalette(), this.reduceMotion);
    if (dockMat === undefined) {
      return undefined;
    }
    const bottomMargin: number = this.effectiveDockBottomMargin();
    const floatingWidth: number = ResponsiveLayout.floatingBarWidth(this.effectiveWidthVp(), 'floating');
    return {
      barWidth: {
        smallBarWidth: floatingWidth,
        mediumBarWidth: floatingWidth,
        largeBarWidth: floatingWidth
      },
      barSideMargin: 16,
      barBottomMargin: bottomMargin,
      adaptToHandedness: this.effectiveWidthVp() >= ResponsiveLayout.COMPACT_MAX_VP,
      maskColor: ImmersiveTitleStyle.dockMaskColor(this.getPalette()),
      maskHeight: 80 + bottomMargin,
      systemMaterial: dockMat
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
    if (this.useDockedBottomBar()) {
      return this.uiLiquidGlass
        ? ImmersiveTitleStyle.dockedGlassColor(this.getPalette())
        : this.getPalette().floating;
    }
    return Color.Transparent;
  }

  private resolvedTabsBarBlurStyle(): BlurStyle {
    if (this.useDockedBottomBar() && this.uiLiquidGlass) {
      return BlurStyle.COMPONENT_THICK;
    }
    return BlurStyle.NONE;
  }

  private enabledDashboardWidgets(): DashboardWidgetConfigItem[] {
    const _rev: number = this.revisionTick;
    if (_rev < 0) { return []; }
    // Keep the user's order and visibility choices. Omit duplicate setup prompts until a profile exists.
    const ready: boolean = this.store.hasProfiles();
    return this.store.dashboardWidgets.filter((item: DashboardWidgetConfigItem): boolean =>
      item.enabled && (ready || (item.id !== 'vpnButton' && item.id !== 'profiles' && item.id !== 'proxyGroups')));
  }

  private shouldUseWorkspaceHeroRow(): boolean {
    if (!this.useWorkspace() || this.bodyWidth() < 800 * this.fontScale) {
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
      return WorkspaceLayout.dashboardColumns(this.bodyWidth() / Math.max(1, this.fontScale));
    }
    return ResponsiveLayout.dashboardColumns(this.effectiveWidthVp() / Math.max(1, this.fontScale));
  }

  @Builder
  renderDashboardWidget(wItem: DashboardWidgetConfigItem, framed: boolean = true) {
    if (wItem.id === 'currentOutbound') {
      CurrentOutboundCardView({
        palette: this.getPalette(),
        revisionTick: this.revisionTick,
        liveStatsTick: this.liveStatsTick,
        framed: framed,
        onOpenIpSheet: (): void => {
          this.sheetKind = 'ipDetail';
          this.dashboardSheetOpen = true;
        },
        onOpenIpPurity: (): void => {
          this.openIpPurityWorkbench(true);
        },
        onRequireProfile: (): void => {
          this.goToProfiles();
        }
      })
    } else if (wItem.id === 'networkSpeed') {
      MobileNetworkSpeedCardView({
        palette: this.getPalette(),
        revisionTick: this.revisionTick,
        liveStatsTick: this.liveStatsTick,
        framed: framed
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
          this.goToProfiles();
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
          this.sheetKind = 'serviceDetail';
          this.dashboardSheetOpen = true;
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
          if (this.isEditingDashboard) {
            Column() {
              DashboardEditorView({ palette: this.getPalette(), revisionTick: this.revisionTick })
            }
            .width('100%')
            .constraintSize({ maxWidth: ResponsiveLayout.readingMaxWidth(this.effectiveWidthVp()) })
          } else {
            if (this.shouldUseWorkspaceHeroRow()) {
              Flex({ alignItems: ItemAlign.Stretch, space: { main: LengthMetrics.vp(18) } }) {
                Column() {
                  this.renderDashboardWidget(this.heroWidgetById('currentOutbound')!, false)
                }
                .layoutWeight(1.15).justifyContent(FlexAlign.Center)
                .backgroundColor(this.getPalette().card)
                .border({ width: 0.5, color: this.getPalette().cardBorder })
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .clip(true)
                Column() {
                  this.renderDashboardWidget(this.heroWidgetById('networkSpeed')!, false)
                }
                .layoutWeight(1).justifyContent(FlexAlign.Center)
                .backgroundColor(this.getPalette().card)
                .border({ width: 0.5, color: this.getPalette().cardBorder })
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .clip(true)
              }.width('100%')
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
          top: this.workspaceHeaderHeight() + this.effectiveTopInset() + (this.useWorkspace() ? 8 : 4),
          bottom: 16
        })
      }
      .contentEndOffset(this.hasLeftRail()
        ? 16 + this.bottomInset
        : (this.useDockedBottomBar()
          ? 70 + this.bottomInset
          : 88 + this.effectiveDockBottomMargin()))
      .scrollBar(this.useWorkspace() ? BarState.Auto : BarState.Off)
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  dashboardSheet() {
    DashboardDetailSheet({
      palette: this.getPalette(), english: this.uiLocaleLang === 'en_US',
      services: this.sheetKind === 'serviceDetail',
      onClose: (): void => { this.dashboardSheetOpen = false; },
      onOpenCheck: (): void => {
        this.dashboardSheetOpen = false;
        this.openIpPurityWorkbench(true);
      }
    })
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
      this.goToProfiles();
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
  sectionContent(index: number) {
    Stack() {
      if (index === 0) {
        this.dashboardPage()
      } else if (index === 1) {
        ProxiesMainView({
          palette: this.getPalette(),
          pageVisible: this.currentTab === 'proxies' && !this.activeShortcut,
          revisionTick: this.revisionTick,
          onGoAddProfile: (): void => { this.goToProfiles(); }
        })
      } else if (index === 2) {
        ProfilesMainView({
          palette: this.getPalette(), revisionTick: this.revisionTick, addRequested: $addProfileRequested
        })
      } else {
        ToolsMainView({
          palette: this.getPalette(),
          revisionTick: this.revisionTick
        })
      }
    }
    .width('100%')
    .height('100%')
    .opacity(this.enteringSection === index ? this.entry.opacity : 1)
    .scale({
      x: this.enteringSection === index ? this.entry.scale : 1,
      y: this.enteringSection === index ? this.entry.scale : 1
    })
    .translate({
      x: this.enteringSection === index ? this.entry.x : 0,
      y: this.enteringSection === index ? this.entry.y : 0
    })
  }

  @Builder
  mobileTabs() {
    Tabs({ index: this.getMobileTabIndex(this.currentTab), controller: this.mobileTabsController }) {
      TabContent() {
        this.sectionContent(0)
      }
      .tabBar(this.mobileDockItem('dashboard', $r('sys.symbol.square_grid_2x2'), 'dashboard'))
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      TabContent() {
        this.sectionContent(1)
      }
      .tabBar(this.mobileDockItem('proxies', $r('sys.symbol.globe_badge_heart'), 'proxies'))
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      TabContent() {
        this.sectionContent(2)
      }
      .tabBar(this.mobileDockItem('profiles', $r('sys.symbol.doc_text'), 'profiles'))
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])

      TabContent() {
        this.sectionContent(3)
      }
      .tabBar(this.mobileDockItem('tools', $r('sys.symbol.gearshape'), 'tools'))
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    }
    .width('100%')
    .height('100%')
    .scrollable(false)
    .animationMode(AnimationMode.NO_ANIMATION)
    .animationDuration(0)
    .barOverlap(this.useNativeFloatingGlassDock() || (this.useDockedBottomBar() && this.uiLiquidGlass))
    .vertical(false)
    .barPosition(BarPosition.End)
    .barHeight(this.resolvedTabsBarHeight())
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .barBackgroundColor(this.resolvedTabsBarBackground())
    .barBackgroundBlurStyle(this.resolvedTabsBarBlurStyle())
    .divider(this.useDockedBottomBar() ? { strokeWidth: 0.5, color: this.getPalette().divider } : null)
    .barFloatingStyle(this.buildBarFloatingStyle())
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
              offsetY: this.entry.y,
              entryOpacity: this.entry.opacity,
              entryScale: this.entry.scale,
              revisionTick: this.revisionTick,
              liveStatsTick: this.liveStatsTick,
              onSelectShortcut: (nextId: string): void => {
                this.openShortcut(nextId);
              },
              onBack: (): void => { this.closeShortcut(); }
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
      .scale({
        x: LexiMotion.backdropScale(this.sheetCoverage, this.reduceMotion, this.hasLeftRail()),
        y: LexiMotion.backdropScale(this.sheetCoverage, this.reduceMotion, this.hasLeftRail()),
        centerY: '30%'
      })
      .opacity(this.launchReady ? 1 : 0)
      .animation(LexiMotion.timing(155, this.reduceMotion))
      .enabled(this.launchReady)

      if (this.launchReady && this.useSolidFloatingDock()) {
        LexiSolidFloatingDock({
          selectedIndex: this.getMobileTabIndex(this.selectedDockTab),
          localeLang: this.uiLocaleLang,
          dockWidth: ResponsiveLayout.floatingBarWidth(this.effectiveWidthVp(), 'floating'),
          bottomInset: this.effectiveDockBottomMargin(),
          reduceMotion: this.reduceMotion,
          palette: this.getPalette(),
          onSelectTab: (tab: string): void => {
            this.selectTab(tab as MainTabKey);
          }
        }).transition(LexiMotion.dock(this.reduceMotion || this.keyboardVisible))
      }

      if (!this.launchReady) {
        Column() {
          LexiLaunchScreen({
            palette: this.getPalette(),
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
        .transition(LexiMotion.launch(this.reduceMotion))
      }
    }
    .width('100%')
    .height(LayoutPolicy.matchParent)
    .background(this.getPalette().page)
    .bindSheet($$this.dashboardSheetOpen, this.dashboardSheet,
      PresentationStyle.windowSheet(this.getUIContext(), this.getPalette(), this.effectiveWidthVp()))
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
