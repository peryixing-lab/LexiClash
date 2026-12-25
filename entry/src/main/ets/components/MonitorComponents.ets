// MonitorComponents.ets — Standalone Mobile Views for Live Connections, Requests, DNS Queries, External Resources & Logs

import { common } from '@kit.AbilityKit';
import { deviceInfo, pasteboard } from '@kit.BasicServicesKit';
import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { ImmersiveTitleStyle } from '../common/ImmersiveTitleStyle';
import { ImmersiveTitleHeader } from './ImmersiveTitlePage';
import { ImmersiveBackButton } from './ImmersiveBackButton';
import { LexiLazyDataSource } from '../common/LazyDataSource';
import { ResponsiveLayout } from '../common/ResponsiveLayout';
import { PAGE_DECOR_HEIGHT, WorkspaceLayout } from '../common/WorkspaceLayout';
import { FlClashColorPalette, I18n, ThemeManager } from '../common/ThemeManager';
import { Radius, TypeScale } from '../common/DesignTokens';
import {
  CoreLogRecordItem,
  DnsQueryRecordItem,
  ExternalResourceItem,
  ProxyGroupItem,
  TrackerRecordItem
} from '../core/CoreProtocol';
import { LexiRuleEntry, LexiRuleMatchResult } from '../core/RuleMatcher';
import { AppStateStore, LexiQuickRuleResult } from '../store/AppStateStore';

class MonitorDataHelper {
  static filterConnections(
    items: TrackerRecordItem[],
    keyword: string,
    networkFilter: string
  ): TrackerRecordItem[] {
    const result: TrackerRecordItem[] = [];
    const kw: string = keyword.trim().toLowerCase();
    for (let i = 0; i < items.length; i++) {
      const c: TrackerRecordItem = items[i];
      if (networkFilter === 'TCP' && c.network !== 'TCP') {
        continue;
      }
      if (networkFilter === 'UDP' && c.network !== 'UDP') {
        continue;
      }
      if (kw.length > 0) {
        const matchHost: boolean = c.targetHost.toLowerCase().includes(kw);
        const matchProc: boolean = c.sourceProcess.toLowerCase().includes(kw);
        const matchExit: boolean = c.exitNodeName.toLowerCase().includes(kw);
        const matchRule: boolean = c.ruleName.toLowerCase().includes(kw) || c.rulePayload.toLowerCase().includes(kw);
        if (!matchHost && !matchProc && !matchExit && !matchRule) {
          continue;
        }
      }
      result.push(c);
    }
    return result;
  }

  static filterDns(items: DnsQueryRecordItem[], keyword: string): DnsQueryRecordItem[] {
    const result: DnsQueryRecordItem[] = [];
    const kw: string = keyword.trim().toLowerCase();
    for (let i = 0; i < items.length; i++) {
      const d: DnsQueryRecordItem = items[i];
      if (kw.length > 0 && !d.domain.toLowerCase().includes(kw) && !d.answerText.toLowerCase().includes(kw)) {
        continue;
      }
      result.push(d);
    }
    return result;
  }

  static filterLogs(items: CoreLogRecordItem[], keyword: string, levelFilter: string): CoreLogRecordItem[] {
    const result: CoreLogRecordItem[] = [];
    const kw: string = keyword.trim().toLowerCase();
    const targetLevel: string = levelFilter.toLowerCase();
    for (let i = 0; i < items.length; i++) {
      const l: CoreLogRecordItem = items[i];
      if (targetLevel !== 'all' && l.level.toLowerCase() !== targetLevel) {
        continue;
      }
      if (kw.length > 0 && !l.payloadText.toLowerCase().includes(kw) && !l.sourceText.toLowerCase().includes(kw)) {
        continue;
      }
      result.push(l);
    }
    return result;
  }

  static logToneColor(level: string, palette: FlClashColorPalette): string {
    const low: string = level.toLowerCase();
    if (low === 'error') { return palette.error; }
    if (low === 'warning') { return palette.warn; }
    if (low === 'debug') { return palette.primary; }
    return palette.onSurfaceVariant;
  }

  static logToneBg(level: string, palette: FlClashColorPalette): string {
    const low: string = level.toLowerCase();
    if (low === 'error') { return palette.errorContainer; }
    if (low === 'warning') { return palette.warnContainer; }
    if (low === 'debug') { return palette.primarySoft; }
    return palette.block;
  }
}

@Component
struct MonitorEmptyView {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop labelText: string = '';

  build() {
    Column({ space: 10 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.doc_text'))
          .fontSize(30)
          .fontColor([this.palette.onSurfaceVariant])
      }
      .width(68)
      .height(68)
      .borderRadius(Radius.XXL)
      .backgroundColor(this.palette.card)

      Text(this.labelText)
        .fontSize(TypeScale.HEADLINE)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette.onSurfaceVariant)
    }
    .layoutWeight(1)
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .padding({ bottom: 80 })
  }
}

@Component
struct MonitorSearchRow {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop keyword: string = '';
  @Prop placeholderText: string = '搜索...';
  @Prop fullWidth: boolean = false;
  onKeywordChange: (val: string) => void = (_val: string): void => {};

  build() {
    Row({ space: 10 }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass'))
        .fontSize(15)
        .fontColor([this.palette.onSurfaceVariant])
      TextInput({
        placeholder: this.placeholderText,
        text: this.keyword
      })
        .layoutWeight(1)
        .height(40)
        .fontSize(TypeScale.SUB)
        .fontColor(this.palette.onSurface)
        .placeholderColor(this.palette.onSurfaceVariant)
        .backgroundColor(Color.Transparent)
        .cancelButton({ style: CancelButtonStyle.INPUT })
        .onChange((val: string): void => {
          this.onKeywordChange(val);
        })
    }
    .width(this.fullWidth ? '100%' : '92%')
    .padding({ left: 14, right: 12 })
    .backgroundColor(this.palette.card)
    .borderRadius(Radius.XL)
  }
}

@Component
export struct LiveConnectionsPage {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop @Watch('refreshConnectionsSource') revisionTick: number = 0;
  @Prop showBackButton: boolean = true;
  @Prop embeddedWorkspace: boolean = false;
  @StorageProp('lexiTopInset') titleTopInset: number = 0;
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  @StorageProp('lexiTitleButtonWidth') titleButtonWidth: number = 0;
  @StorageProp('lexiDecorIntegrated') decorIntegrated: boolean = false;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  onBack: () => void = (): void => {};

  private resolvedTitleHeight(): number {
    return PAGE_DECOR_HEIGHT + WorkspaceLayout.effectiveTopInset(
      this.titleTopInset,
      this.decorIntegrated,
      this.titleButtonWidth,
      deviceInfo.deviceType
    );
  }

  @State @Watch('refreshConnectionsSource') searchKeyword: string = '';
  @State @Watch('refreshConnectionsSource') activeNetworkFilter: string = 'ALL';
  @State @Watch('refreshConnectionsSource') expandedRuleCardId: string = '';
  @State @Watch('refreshConnectionsSource') quickRuleScope: 'suffix' | 'domain' = 'suffix';
  @State @Watch('refreshConnectionsSource') liveTick: number = 0;
  @State itemsCount: number = 0;
  private connectionsSource: LexiLazyDataSource<TrackerRecordItem> = new LexiLazyDataSource<TrackerRecordItem>();
  private store: AppStateStore = AppStateStore.getInstance();
  private liveStatsListener: () => void = (): void => {
    this.liveTick += 1;
  };

  aboutToAppear(): void {
    this.store.subscribeLiveStats(this.liveStatsListener);
    this.refreshConnectionsSource();
  }

  aboutToDisappear(): void {
    this.store.unsubscribeLiveStats(this.liveStatsListener);
  }

  private refreshConnectionsSource(): void {
    const items: TrackerRecordItem[] = this.getItems();
    this.itemsCount = items.length;
    const sig: string = `${this.revisionTick}|${this.liveTick}|${this.searchKeyword}|${this.activeNetworkFilter}|${this.expandedRuleCardId}|${this.quickRuleScope}|${items.length}`;
    this.connectionsSource.replaceAll(items, sig);
  }

  private resolveProxyTargetGroup(): string {
    const grp: ProxyGroupItem | null = this.store.getGroupById(this.store.currentGroupId);
    if (grp !== null && grp.name.length > 0 && grp.name !== 'DIRECT' && grp.name !== 'REJECT') {
      return grp.name;
    }
    for (let i: number = 0; i < this.store.proxyGroups.length; i++) {
      const candidate: string = this.store.proxyGroups[i].name;
      if (candidate.length > 0 && candidate !== 'GLOBAL' && candidate !== 'DIRECT' && candidate !== 'REJECT') {
        return candidate;
      }
    }
    return 'PROXY';
  }

  private applyQuickRule(host: string, targetGroup: string): void {
    const mode: 'domain' | 'suffix' | 'ip' = AppStateStore.isIpLiteral(host) ? 'ip' : this.quickRuleScope;
    const res: LexiQuickRuleResult = this.store.addQuickOverrideRule(host, targetGroup, mode);
    if (res.ok) {
      this.expandedRuleCardId = '';
    }
    try {
      this.getUIContext().getPromptAction().showToast({ message: res.message, duration: 2000 });
    } catch (_err) {}
  }

  private getItems(): TrackerRecordItem[] {
    const _tick: number = this.revisionTick;
    return _tick >= 0
      ? MonitorDataHelper.filterConnections(this.store.liveConnections, this.searchKeyword, this.activeNetworkFilter)
      : [];
  }

  @Builder
  pageHeader() {
    Row({ space: 10 }) {
      if (this.showBackButton) {
        ImmersiveBackButton({
          palette: this.palette,
          immersiveEnabled: this.liquidGlassEnabled,
          onBack: (): void => {
            this.onBack();
          }
        })
      }

      Text(I18n.t('liveConnections', this.store.localeLang))
        .fontSize(TypeScale.NUMBER)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette.onSurface)
        .layoutWeight(1)

      if (this.store.liveConnections.length > 0) {
        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(13)
            .fontColor([this.palette.error])
          Text(this.store.localeLang === 'en_US' ? 'Close All' : '断开全部')
            .fontSize(TypeScale.CAPTION)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.error)
        }
        .height(34)
        .padding({ left: 12, right: 12 })
        .borderRadius(17)
        .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, false))
        .systemMaterial(ImmersiveTitleStyle.material(this.palette, this.liquidGlassEnabled, false))
        .onClick((): void => {
          this.store.closeAllConnections();
        })
      }
    }
    .width('100%')
    .padding({ left: 18, right: 18 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  protocolFilterChip(tag: string, label: string) {
    Text(label)
      .fontSize(TypeScale.CAPTION)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.activeNetworkFilter === tag ? this.palette.onPrimary : this.palette.onSurface)
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .backgroundColor(this.activeNetworkFilter === tag ? this.palette.primary : this.palette.card)
      .borderRadius(Radius.M)
      .onClick((): void => {
        this.activeNetworkFilter = tag;
      })
  }

  @Builder
  pageBody() {
    Column({ space: 10 }) {
      MonitorSearchRow({
        palette: this.palette,
        keyword: this.searchKeyword,
        fullWidth: this.embeddedWorkspace,
        placeholderText: this.store.localeLang === 'en_US' ? 'Search host, process, rule...' : '搜索目标地址、进程、规则...',
        onKeywordChange: (val: string): void => {
          this.searchKeyword = val;
        }
      })

      Row({ space: 8 }) {
        this.protocolFilterChip('ALL', this.store.localeLang === 'en_US' ? 'All' : '全部')
        this.protocolFilterChip('TCP', 'TCP')
        this.protocolFilterChip('UDP', 'UDP')
        Blank()
        Text(`${this.itemsCount} ${this.store.localeLang === 'en_US' ? 'active' : '条连接'}`)
          .fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.onSurfaceVariant)
      }
      .width(this.embeddedWorkspace ? '100%' : '92%')
      .constraintSize({ maxWidth: this.embeddedWorkspace ? '100%' : ResponsiveLayout.contentMaxWidth(this.windowWidthVp) })
      .alignItems(VerticalAlign.Center)

      if (this.itemsCount === 0) {
        MonitorEmptyView({
          palette: this.palette,
          labelText: this.store.localeLang === 'en_US' ? 'No connections' : '暂无实时连接'
        })
      } else {
        List({ space: 8 }) {
          LazyForEach(
            this.connectionsSource,
            (conn: TrackerRecordItem) => {
              ListItem() {
                Column({ space: 8 }) {
                  Row({ space: 8 }) {
                    Text(conn.sourceProcess)
                      .fontSize(TypeScale.BODY)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.onSurface)
                    Text(conn.network)
                      .fontSize(TypeScale.MICRO)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.onSurfaceVariant)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .backgroundColor(this.palette.block)
                      .borderRadius(Radius.XS)
                    Blank()
                    Text(conn.startTimeText)
                      .fontSize(TypeScale.CAPTION)
                      .fontColor(this.palette.onSurfaceVariant)
                    Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
                      SymbolGlyph($r('sys.symbol.xmark'))
                        .fontSize(11)
                        .fontColor([this.palette.error])
                    }
                    .width(26)
                    .height(26)
                    .padding(0)
                    .backgroundColor(this.palette.errorContainer)
                    .onClick((): void => {
                      this.store.closeConnectionById(conn.id);
                    })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Text(conn.targetHost)
                    .fontSize(TypeScale.SUB)
                    .fontColor(this.palette.onSurface)
                    .width('100%')

                  Row({ space: 8 }) {
                    Text(`${conn.ruleName}(${conn.rulePayload})`)
                      .fontSize(TypeScale.CAPTION)
                      .fontColor(this.palette.onSurfaceVariant)
                      .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                      .backgroundColor(this.palette.block)
                      .borderRadius(Radius.S)
                    Text(`→ ${conn.exitNodeName}`)
                      .fontSize(TypeScale.CAPTION)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.primaryText)
                      .layoutWeight(1)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(this.expandedRuleCardId === conn.id
                      ? (this.store.localeLang === 'en_US' ? 'Cancel' : '收起')
                      : (this.store.localeLang === 'en_US' ? '+ Rule' : '+ 规则'))
                      .fontSize(TypeScale.CAPTION)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.primaryText)
                      .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                      .backgroundColor(this.palette.primarySoft)
                      .borderRadius(Radius.S)
                      .onClick((): void => {
                        this.expandedRuleCardId = this.expandedRuleCardId === conn.id ? '' : conn.id;
                      })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  if (this.expandedRuleCardId === conn.id) {
                    Column({ space: 8 }) {
                      if (!AppStateStore.isIpLiteral(conn.targetHost)) {
                        Row({ space: 6 }) {
                          Text(this.store.localeLang === 'en_US'
                            ? `Suffix (${AppStateStore.suggestRuleDomainSuffix(conn.targetHost)})`
                            : `主域名 (${AppStateStore.suggestRuleDomainSuffix(conn.targetHost)})`)
                            .fontSize(TypeScale.CAPTION)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.quickRuleScope === 'suffix' ? this.palette.onPrimary : this.palette.onSurface)
                            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                            .backgroundColor(this.quickRuleScope === 'suffix' ? this.palette.primary : this.palette.block)
                            .borderRadius(Radius.S)
                            .onClick((): void => { this.quickRuleScope = 'suffix'; })
                          Text(this.store.localeLang === 'en_US' ? 'Exact Domain' : '精确域名')
                            .fontSize(TypeScale.CAPTION)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.quickRuleScope === 'domain' ? this.palette.onPrimary : this.palette.onSurface)
                            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                            .backgroundColor(this.quickRuleScope === 'domain' ? this.palette.primary : this.palette.block)
                            .borderRadius(Radius.S)
                            .onClick((): void => { this.quickRuleScope = 'domain'; })
                        }
                        .width('100%')
                      }
                      Row({ space: 8 }) {
                        Button(this.store.localeLang === 'en_US' ? 'DIRECT' : '直连')
                          .layoutWeight(1).height(34).fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
                          .fontColor(this.palette.onOkContainer).backgroundColor(this.palette.okContainer)
                          .onClick((): void => { this.applyQuickRule(conn.targetHost, 'DIRECT'); })
                        Button(this.store.localeLang === 'en_US'
                          ? `Proxy (${this.resolveProxyTargetGroup()})`
                          : `代理 (${this.resolveProxyTargetGroup()})`)
                          .layoutWeight(1).height(34).fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
                          .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
                          .onClick((): void => { this.applyQuickRule(conn.targetHost, this.resolveProxyTargetGroup()); })
                        Button(this.store.localeLang === 'en_US' ? 'REJECT' : '拒绝')
                          .layoutWeight(1).height(34).fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
                          .fontColor(this.palette.onErrorContainer).backgroundColor(this.palette.errorContainer)
                          .onClick((): void => { this.applyQuickRule(conn.targetHost, 'REJECT'); })
                      }
                      .width('100%')
                    }
                    .width('100%')
                    .padding({ top: 6 })
                  }
                }
                .width('100%')
                .padding(16)
                .backgroundColor(this.palette.card)
                .borderRadius(Radius.XL)
              }
            },
            (conn: TrackerRecordItem): string => `conn_${conn.id}_${conn.downloadBytes}_${conn.uploadBytes}_${this.expandedRuleCardId === conn.id}_${this.quickRuleScope}`
          )
        }
        .cachedCount(6)
        .scrollBar(this.embeddedWorkspace ? BarState.Auto : BarState.Off)
        .layoutWeight(1)
        .width('100%')
        .constraintSize({ maxWidth: this.embeddedWorkspace ? '100%' : ResponsiveLayout.contentMaxWidth(this.windowWidthVp) })
        .padding({
          left: this.embeddedWorkspace ? 0 : ResponsiveLayout.horizontalPadding(this.windowWidthVp),
          right: this.embeddedWorkspace ? 0 : ResponsiveLayout.horizontalPadding(this.windowWidthVp),
          bottom: ResponsiveLayout.secondaryBottomPadding(this.bottomInset)
        })
      }
    }
    .width('100%')
    .height('100%')
    .padding({ top: 6 })
  }

  @Builder
  materialTitle() {
    ImmersiveTitleHeader({
      palette: this.palette,
      immersiveEnabled: this.liquidGlassEnabled,
      header: (): void => { this.pageHeader(); }
    })
  }

  build() {
    if (this.embeddedWorkspace) {
      this.pageBody()
    } else {
      NavDestination() {
        WithTheme({ theme: ImmersiveTitleStyle.titleTheme(this.palette) }) {
          Column() {
            this.pageBody()
          }
          .width('100%')
          .height('100%')
          .padding({ top: this.resolvedTitleHeight() })
        }
      }
      .mode(NavDestinationMode.STANDARD)
      .hideBackButton(true)
      .hideToolBar(true)
      .systemTransition(this.reduceMotion ? NavigationSystemTransitionType.NONE : NavigationSystemTransitionType.DEFAULT)
      .title(
        { builder: (): void => { this.materialTitle(); }, height: this.resolvedTitleHeight() },
        ImmersiveTitleStyle.titleBarOptions(this.liquidGlassEnabled, false)
      )
      .width('100%')
      .height('100%')
      .backgroundColor(this.palette.page)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .onBackPressed((): boolean => {
        this.onBack();
        return true;
      })
    }
  }
}

@Component
export struct RequestsMonitorPage {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop @Watch('refreshRequestsSource') revisionTick: number = 0;
  @Prop showBackButton: boolean = true;
  @Prop embeddedWorkspace: boolean = false;
  @StorageProp('lexiTopInset') titleTopInset: number = 0;
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  @StorageProp('lexiTitleButtonWidth') titleButtonWidth: number = 0;
  @StorageProp('lexiDecorIntegrated') decorIntegrated: boolean = false;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  onBack: () => void = (): void => {};

  private resolvedTitleHeight(): number {
    return PAGE_DECOR_HEIGHT + WorkspaceLayout.effectiveTopInset(
      this.titleTopInset,
      this.decorIntegrated,
      this.titleButtonWidth,
      deviceInfo.deviceType
    );
  }

  @State @Watch('refreshRequestsSource') searchKeyword: string = '';
  @State @Watch('refreshRequestsSource') expandedRuleCardId: string = '';
  @State @Watch('refreshRequestsSource') quickRuleScope: 'suffix' | 'domain' = 'suffix';
  @State @Watch('refreshRequestsSource') liveTick: number = 0;
  @State requestsCount: number = 0;
  private requestsSource: LexiLazyDataSource<TrackerRecordItem> = new LexiLazyDataSource<TrackerRecordItem>();
  private store: AppStateStore = AppStateStore.getInstance();
  private liveStatsListener: () => void = (): void => {
    this.liveTick += 1;
  };

  aboutToAppear(): void {
    this.store.subscribeLiveStats(this.liveStatsListener);
    this.refreshRequestsSource();
  }

  aboutToDisappear(): void {
    this.store.unsubscribeLiveStats(this.liveStatsListener);
  }

  private refreshRequestsSource(): void {
    const items: TrackerRecordItem[] = this.getRequests();
    this.requestsCount = items.length;
    const sig: string = `${this.revisionTick}|${this.liveTick}|${this.searchKeyword}|${this.expandedRuleCardId}|${this.quickRuleScope}|${items.length}`;
    this.requestsSource.replaceAll(items, sig);
  }

  private resolveProxyTargetGroup(): string {
    const grp: ProxyGroupItem | null = this.store.getGroupById(this.store.currentGroupId);
    if (grp !== null && grp.name.length > 0 && grp.name !== 'DIRECT' && grp.name !== 'REJECT') {
      return grp.name;
    }
    for (let i: number = 0; i < this.store.proxyGroups.length; i++) {
      const candidate: string = this.store.proxyGroups[i].name;
      if (candidate.length > 0 && candidate !== 'GLOBAL' && candidate !== 'DIRECT' && candidate !== 'REJECT') {
        return candidate;
      }
    }
    return 'PROXY';
  }

  private applyQuickRule(host: string, targetGroup: string): void {
    const mode: 'domain' | 'suffix' | 'ip' = AppStateStore.isIpLiteral(host) ? 'ip' : this.quickRuleScope;
    const res: LexiQuickRuleResult = this.store.addQuickOverrideRule(host, targetGroup, mode);
    if (res.ok) {
      this.expandedRuleCardId = '';
    }
    try {
      this.getUIContext().getPromptAction().showToast({ message: res.message, duration: 2000 });
    } catch (_err) {}
  }

  private getRequests(): TrackerRecordItem[] {
    const _tick: number = this.revisionTick;
    return _tick >= 0
      ? MonitorDataHelper.filterConnections(this.store.recentRequests, this.searchKeyword, 'ALL')
      : [];
  }

  @Builder
  pageHeader() {
    Row({ space: 10 }) {
      if (this.showBackButton) {
        ImmersiveBackButton({
          palette: this.palette,
          immersiveEnabled: this.liquidGlassEnabled,
          onBack: (): void => {
            this.onBack();
          }
        })
      }

      Text(I18n.t('recentRequests', this.store.localeLang))
        .fontSize(TypeScale.NUMBER)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette.onSurface)
        .layoutWeight(1)

      Text(`${this.getRequests().length}`)
        .fontSize(TypeScale.CAPTION)
        .fontWeight(FontWeight.Medium)
        .fontColor(ImmersiveTitleStyle.foreground(this.palette, this.liquidGlassEnabled, true))
        .padding({ left: 10, right: 10, top: 4, bottom: 4 })
        .borderRadius(Radius.M)
        .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, true))
        .systemMaterial(ImmersiveTitleStyle.material(this.palette, this.liquidGlassEnabled, true))
    }
    .width('100%')
    .padding({ left: 18, right: 18 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  pageBody() {
    Column({ space: 12 }) {
      MonitorSearchRow({
        palette: this.palette,
        keyword: this.searchKeyword,
        fullWidth: this.embeddedWorkspace,
        placeholderText: this.store.localeLang === 'en_US' ? 'Search requested host or rule...' : '搜索请求域名、规则或出站...',
        onKeywordChange: (val: string): void => {
          this.searchKeyword = val;
        }
      })

      if (this.requestsCount === 0) {
        MonitorEmptyView({
          palette: this.palette,
          labelText: this.store.localeLang === 'en_US' ? 'No requests' : '暂无请求记录'
        })
      } else {
        List({ space: 8 }) {
          LazyForEach(
            this.requestsSource,
            (req: TrackerRecordItem) => {
              ListItem() {
                Column({ space: 8 }) {
                  Row({ space: 8 }) {
                    Text(req.network)
                      .fontSize(TypeScale.MICRO)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.primaryText)
                      .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                      .backgroundColor(this.palette.primarySoft)
                      .borderRadius(Radius.XS)
                    Text(req.targetHost)
                      .fontSize(TypeScale.BODY)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.onSurface)
                      .layoutWeight(1)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(req.startTimeText)
                      .fontSize(TypeScale.CAPTION)
                      .fontColor(this.palette.onSurfaceVariant)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Row({ space: 8 }) {
                    Text(req.sourceProcess)
                      .fontSize(TypeScale.CAPTION)
                      .fontColor(this.palette.onSurfaceVariant)
                    Text(`${req.ruleName}(${req.rulePayload})`)
                      .fontSize(TypeScale.CAPTION)
                      .fontColor(this.palette.onSurfaceVariant)
                      .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                      .backgroundColor(this.palette.block)
                      .borderRadius(Radius.S)
                    Blank()
                    Text(`→ ${req.exitNodeName}`)
                      .fontSize(TypeScale.CAPTION)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.primaryText)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(this.expandedRuleCardId === req.id
                      ? (this.store.localeLang === 'en_US' ? 'Cancel' : '收起')
                      : (this.store.localeLang === 'en_US' ? '+ Rule' : '+ 规则'))
                      .fontSize(TypeScale.CAPTION)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.primaryText)
                      .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                      .backgroundColor(this.palette.primarySoft)
                      .borderRadius(Radius.S)
                      .onClick((): void => {
                        this.expandedRuleCardId = this.expandedRuleCardId === req.id ? '' : req.id;
                      })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  if (this.expandedRuleCardId === req.id) {
                    Column({ space: 8 }) {
                      if (!AppStateStore.isIpLiteral(req.targetHost)) {
                        Row({ space: 6 }) {
                          Text(this.store.localeLang === 'en_US'
                            ? `Suffix (${AppStateStore.suggestRuleDomainSuffix(req.targetHost)})`
                            : `主域名 (${AppStateStore.suggestRuleDomainSuffix(req.targetHost)})`)
                            .fontSize(TypeScale.CAPTION)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.quickRuleScope === 'suffix' ? this.palette.onPrimary : this.palette.onSurface)
                            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                            .backgroundColor(this.quickRuleScope === 'suffix' ? this.palette.primary : this.palette.block)
                            .borderRadius(Radius.S)
                            .onClick((): void => { this.quickRuleScope = 'suffix'; })
                          Text(this.store.localeLang === 'en_US' ? 'Exact Domain' : '精确域名')
                            .fontSize(TypeScale.CAPTION)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.quickRuleScope === 'domain' ? this.palette.onPrimary : this.palette.onSurface)
                            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                            .backgroundColor(this.quickRuleScope === 'domain' ? this.palette.primary : this.palette.block)
                            .borderRadius(Radius.S)
                            .onClick((): void => { this.quickRuleScope = 'domain'; })
                        }
                        .width('100%')
                      }
                      Row({ space: 8 }) {
                        Button(this.store.localeLang === 'en_US' ? 'DIRECT' : '直连')
                          .layoutWeight(1).height(34).fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
                          .fontColor(this.palette.onOkContainer).backgroundColor(this.palette.okContainer)
                          .onClick((): void => { this.applyQuickRule(req.targetHost, 'DIRECT'); })
                        Button(this.store.localeLang === 'en_US'
                          ? `Proxy (${this.resolveProxyTargetGroup()})`
                          : `代理 (${this.resolveProxyTargetGroup()})`)
                          .layoutWeight(1).height(34).fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
                          .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
                          .onClick((): void => { this.applyQuickRule(req.targetHost, this.resolveProxyTargetGroup()); })
                        Button(this.store.localeLang === 'en_US' ? 'REJECT' : '拒绝')
                          .layoutWeight(1).height(34).fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
                          .fontColor(this.palette.onErrorContainer).backgroundColor(this.palette.errorContainer)
                          .onClick((): void => { this.applyQuickRule(req.targetHost, 'REJECT'); })
                      }
                      .width('100%')
                    }
                    .width('100%')
                    .padding({ top: 6 })
                  }
                }
                .width('100%')
                .padding(16)
                .backgroundColor(this.palette.card)
                .borderRadius(Radius.XL)
              }
            },
            (req: TrackerRecordItem): string => `req_${req.id}_${this.expandedRuleCardId === req.id}_${this.quickRuleScope}`
          )
        }
        .cachedCount(8)
        .scrollBar(this.embeddedWorkspace ? BarState.Auto : BarState.Off)
        .layoutWeight(1)
        .width('100%')
        .constraintSize({ maxWidth: this.embeddedWorkspace ? '100%' : ResponsiveLayout.contentMaxWidth(this.windowWidthVp) })
        .padding({
          left: this.embeddedWorkspace ? 0 : ResponsiveLayout.horizontalPadding(this.windowWidthVp),
          right: this.embeddedWorkspace ? 0 : ResponsiveLayout.horizontalPadding(this.windowWidthVp),
          bottom: ResponsiveLayout.secondaryBottomPadding(this.bottomInset)
        })
      }
    }
    .width('100%')
    .height('100%')
    .padding({ top: 6 })
  }

  @Builder
  materialTitle() {
    ImmersiveTitleHeader({
      palette: this.palette,
      immersiveEnabled: this.liquidGlassEnabled,
      header: (): void => { this.pageHeader(); }
    })
  }

  build() {
    if (this.embeddedWorkspace) {
      this.pageBody()
    } else {
      NavDestination() {
        WithTheme({ theme: ImmersiveTitleStyle.titleTheme(this.palette) }) {
          Column() {
            this.pageBody()
          }
          .width('100%')
          .height('100%')
          .padding({ top: this.resolvedTitleHeight() })
        }
      }
      .mode(NavDestinationMode.STANDARD)
      .hideBackButton(true)
      .hideToolBar(true)
      .systemTransition(this.reduceMotion ? NavigationSystemTransitionType.NONE : NavigationSystemTransitionType.DEFAULT)
      .title(
        { builder: (): void => { this.materialTitle(); }, height: this.resolvedTitleHeight() },
        ImmersiveTitleStyle.titleBarOptions(this.liquidGlassEnabled, false)
      )
      .width('100%')
      .height('100%')
      .backgroundColor(this.palette.page)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .onBackPressed((): boolean => {
        this.onBack();
        return true;
      })
    }
  }
}

@Component
export struct DnsQueriesMonitorPage {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop revisionTick: number = 0;
  @Prop showBackButton: boolean = true;
  @Prop embeddedWorkspace: boolean = false;
  @StorageProp('lexiTopInset') titleTopInset: number = 0;
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  @StorageProp('lexiTitleButtonWidth') titleButtonWidth: number = 0;
  @StorageProp('lexiDecorIntegrated') decorIntegrated: boolean = false;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  onBack: () => void = (): void => {};

  private resolvedTitleHeight(): number {
    return PAGE_DECOR_HEIGHT + WorkspaceLayout.effectiveTopInset(
      this.titleTopInset,
      this.decorIntegrated,
      this.titleButtonWidth,
      deviceInfo.deviceType
    );
  }

  @State searchKeyword: string = '';
  @State probeDomainInput: string = 'github.com';
  @State probeRecordType: 'A' | 'AAAA' | 'HTTPS' | 'CNAME' = 'A';
  @State isQueryingDns: boolean = false;
  @State probeFeedback: string = '';
  private store: AppStateStore = AppStateStore.getInstance();

  private getDnsList(): DnsQueryRecordItem[] {
    const _tick: number = this.revisionTick;
    return _tick >= 0 ? MonitorDataHelper.filterDns(this.store.dnsQueries, this.searchKeyword) : [];
  }

  private async runDnsProbe(): Promise<void> {
    if (this.isQueryingDns) {
      return;
    }
    this.isQueryingDns = true;
    this.probeFeedback = '';
    try {
      await this.store.runDnsDiagnosticQueryAsync(this.probeDomainInput, this.activeRecordType(), this.systemDns());
      this.searchKeyword = '';
    } catch (err) {
      this.probeFeedback = err instanceof Error ? err.message : String(err);
    } finally {
      this.isQueryingDns = false;
    }
  }

  private systemDns(): boolean {
    return this.revisionTick >= 0 && this.store.canQuerySystemDns();
  }

  private activeRecordType(): 'A' | 'AAAA' | 'HTTPS' | 'CNAME' {
    return this.systemDns() && this.probeRecordType !== 'AAAA' ? 'A' : this.probeRecordType;
  }

  @Builder
  dnsTypeChip(typeKey: 'A' | 'AAAA' | 'HTTPS' | 'CNAME') {
    Text(typeKey)
      .fontSize(TypeScale.CAPTION)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.activeRecordType() === typeKey ? this.palette.onPrimary : this.palette.onSurface)
      .padding({ left: 10, right: 10, top: 4, bottom: 4 })
      .backgroundColor(this.activeRecordType() === typeKey ? this.palette.primary : this.palette.block)
      .borderRadius(Radius.M)
      .onClick((): void => {
        this.probeRecordType = typeKey;
      })
  }

  @Builder
  quickDomainChip(domain: string) {
    Text(domain)
      .fontSize(TypeScale.CAPTION)
      .fontColor(this.palette.onSurfaceVariant)
      .padding({ left: 8, right: 8, top: 4, bottom: 4 })
      .backgroundColor(this.palette.block)
      .borderRadius(Radius.S)
      .onClick((): void => {
        this.probeDomainInput = domain;
      })
  }

  @Builder
  pageHeader() {
    Row({ space: 10 }) {
      if (this.showBackButton) {
        ImmersiveBackButton({
          palette: this.palette,
          immersiveEnabled: this.liquidGlassEnabled,
          onBack: (): void => {
            this.onBack();
          }
        })
      }

      Text(I18n.t('dnsQueries', this.store.localeLang))
        .fontSize(TypeScale.NUMBER)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette.onSurface)
        .layoutWeight(1)

      Row({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.trash'))
          .fontSize(13)
          .fontColor([ImmersiveTitleStyle.foreground(this.palette, this.liquidGlassEnabled, true)])
        Text(this.store.localeLang === 'en_US' ? 'Clear Cache' : '清空缓存')
          .fontSize(TypeScale.CAPTION)
          .fontWeight(FontWeight.Medium)
          .fontColor(ImmersiveTitleStyle.foreground(this.palette, this.liquidGlassEnabled, true))
      }
      .height(34)
      .padding({ left: 12, right: 12 })
      .borderRadius(17)
      .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, true))
      .systemMaterial(ImmersiveTitleStyle.material(this.palette, this.liquidGlassEnabled, true))
      .onClick((): void => {
        this.store.clearDnsCache();
      })
    }
    .width('100%')
    .padding({ left: 18, right: 18 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  pageBody() {
    Column({ space: 12 }) {
      // Real mihomo /dns/query diagnostic tool card
      Column({ space: 10 }) {
        Row({ space: 8 }) {
          Text(this.systemDns()
            ? (this.store.localeLang === 'en_US' ? 'System DNS lookup' : '系统 DNS 查询')
            : (this.store.localeLang === 'en_US' ? 'DNS Resolver Diagnostic' : '内核 DNS 诊断查询'))
            .fontSize(TypeScale.BODY)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.onSurface)
            .layoutWeight(1)
          Text(this.systemDns() ? 'A / AAAA' : this.store.dnsEnhancedMode)
            .fontSize(TypeScale.CAPTION)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.primaryText)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .backgroundColor(this.palette.primarySoft)
            .borderRadius(Radius.S)
        }
        .width('100%')

        Row({ space: 8 }) {
          TextInput({
            placeholder: this.store.localeLang === 'en_US' ? 'Domain, e.g. github.com' : '输入域名，如 github.com',
            text: this.probeDomainInput
          })
            .layoutWeight(1)
            .height(40)
            .fontSize(TypeScale.SUB)
            .fontColor(this.palette.onSurface)
            .placeholderColor(this.palette.onSurfaceVariant)
            .backgroundColor(this.palette.block)
            .borderRadius(Radius.M)
            .onChange((val: string): void => {
              this.probeDomainInput = val;
            })
            .onSubmit((): void => {
              this.runDnsProbe();
            })

          Button(this.isQueryingDns
            ? (this.store.localeLang === 'en_US' ? 'Querying…' : '查询中…')
            : (this.store.localeLang === 'en_US' ? 'Query' : '查询'))
            .height(40)
            .fontSize(TypeScale.SUB)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.onPrimary)
            .backgroundColor(this.palette.primary)
            .borderRadius(Radius.M)
            .enabled(!this.isQueryingDns && this.probeDomainInput.trim().length > 0)
            .onClick((): void => {
              this.runDnsProbe();
            })
        }
        .width('100%')

        Row({ space: 6 }) {
          this.dnsTypeChip('A')
          this.dnsTypeChip('AAAA')
          if (!this.systemDns()) {
            this.dnsTypeChip('HTTPS')
            this.dnsTypeChip('CNAME')
          }
        }
        .width('100%')

        Scroll() {
          Row({ space: 6 }) {
            this.quickDomainChip('github.com')
            this.quickDomainChip('cloudflare.com')
            this.quickDomainChip('baidu.com')
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .align(Alignment.Start)
        .width('100%')

        if (this.probeFeedback.length > 0) {
          Text(this.probeFeedback)
            .fontSize(TypeScale.CAPTION)
            .fontColor(this.palette.error)
            .width('100%')
        }
      }
      .width(this.embeddedWorkspace ? '100%' : '92%')
      .constraintSize({ maxWidth: this.embeddedWorkspace ? '100%' : ResponsiveLayout.contentMaxWidth(this.windowWidthVp) })
      .padding(14)
      .backgroundColor(this.palette.card)
      .borderRadius(Radius.XL)

      MonitorSearchRow({
        palette: this.palette,
        keyword: this.searchKeyword,
        fullWidth: this.embeddedWorkspace,
        placeholderText: this.store.localeLang === 'en_US' ? 'Search domain or answer...' : '搜索查询域名或解析结果...',
        onKeywordChange: (val: string): void => {
          this.searchKeyword = val;
        }
      })

      if (this.getDnsList().length === 0) {
        MonitorEmptyView({
          palette: this.palette,
          labelText: this.store.localeLang === 'en_US' ? 'No DNS queries' : '暂无 DNS 查询记录'
        })
      } else {
        Scroll() {
          Column({ space: 8 }) {
            ForEach(
              this.getDnsList(),
              (q: DnsQueryRecordItem) => {
                Column({ space: 6 }) {
                  Row({ space: 8 }) {
                    Text(q.qtype)
                      .fontSize(TypeScale.CAPTION)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.primaryText)
                      .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                      .backgroundColor(this.palette.primarySoft)
                      .borderRadius(Radius.XS)
                    Text(q.domain)
                      .fontSize(TypeScale.HEADLINE)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.palette.onSurface)
                      .layoutWeight(1)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(`${q.durationMs} ms`)
                      .fontSize(TypeScale.CAPTION)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(ThemeManager.delayColor(q.durationMs, this.palette))
                  }
                  .width('100%')

                  Text(q.answerText)
                    .fontSize(TypeScale.CAPTION)
                    .fontColor(this.palette.onSurface)
                    .width('100%')
                    .copyOption(CopyOptions.LocalDevice)

                  Row({ space: 8 }) {
                    Text(q.upstreamServer)
                      .fontSize(TypeScale.CAPTION)
                      .fontColor(this.palette.onSurfaceVariant)
                      .layoutWeight(1)
                    if (q.timeText.length > 0) {
                      Text(q.timeText)
                        .fontSize(TypeScale.CAPTION)
                        .fontColor(this.palette.onSurfaceVariant)
                    }
                  }
                  .width('100%')
                }
                .width('100%')
                .padding(16)
                .backgroundColor(this.palette.card)
                .borderRadius(Radius.XL)
              },
              (q: DnsQueryRecordItem): string => `dns_${q.id}`
            )
          }
          .width('100%')
          .constraintSize({ maxWidth: this.embeddedWorkspace ? '100%' : ResponsiveLayout.contentMaxWidth(this.windowWidthVp) })
          .padding({
            left: this.embeddedWorkspace ? 0 : ResponsiveLayout.horizontalPadding(this.windowWidthVp),
            right: this.embeddedWorkspace ? 0 : ResponsiveLayout.horizontalPadding(this.windowWidthVp),
            bottom: ResponsiveLayout.secondaryBottomPadding(this.bottomInset)
          })
        }
        .scrollBar(this.embeddedWorkspace ? BarState.Auto : BarState.Off)
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
      }
    }
    .width('100%')
    .height('100%')
    .padding({ top: 6 })
  }

  @Builder
  materialTitle() {
    ImmersiveTitleHeader({
      palette: this.palette,
      immersiveEnabled: this.liquidGlassEnabled,
      header: (): void => { this.pageHeader(); }
    })
  }

  build() {
    if (this.embeddedWorkspace) {
      this.pageBody()
    } else {
      NavDestination() {
        WithTheme({ theme: ImmersiveTitleStyle.titleTheme(this.palette) }) {
          Column() {
            this.pageBody()
          }
          .width('100%')
          .height('100%')
          .padding({ top: this.resolvedTitleHeight() })
        }
      }
      .mode(NavDestinationMode.STANDARD)
      .hideBackButton(true)
      .hideToolBar(true)
      .systemTransition(this.reduceMotion ? NavigationSystemTransitionType.NONE : NavigationSystemTransitionType.DEFAULT)
      .title(
        { builder: (): void => { this.materialTitle(); }, height: this.resolvedTitleHeight() },
        ImmersiveTitleStyle.titleBarOptions(this.liquidGlassEnabled, false)
      )
      .width('100%')
      .height('100%')
      .backgroundColor(this.palette.page)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .onBackPressed((): boolean => {
        this.onBack();
        return true;
      })
    }
  }
}

@Component
export struct ExternalResourcesPage {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop revisionTick: number = 0;
  @Prop showBackButton: boolean = true;
  @StorageProp('lexiTopInset') titleTopInset: number = 0;
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  @StorageProp('lexiTitleButtonWidth') titleButtonWidth: number = 0;
  @StorageProp('lexiDecorIntegrated') decorIntegrated: boolean = false;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  onBack: () => void = (): void => {};

  private resolvedTitleHeight(): number {
    return PAGE_DECOR_HEIGHT + WorkspaceLayout.effectiveTopInset(
      this.titleTopInset,
      this.decorIntegrated,
      this.titleButtonWidth,
      deviceInfo.deviceType
    );
  }

  @State isRefreshingResources: boolean = false;
  @State resourceFeedback: string = '';
  private store: AppStateStore = AppStateStore.getInstance();

  aboutToAppear(): void {
    this.refreshResources();
  }

  private async refreshResources(): Promise<void> {
    if (this.isRefreshingResources) {
      return;
    }
    this.isRefreshingResources = true;
    try {
      await this.store.refreshExternalResourcesAsync();
    } finally {
      this.isRefreshingResources = false;
    }
  }

  private async updateResource(item: ExternalResourceItem): Promise<void> {
    this.resourceFeedback = '';
    const err: string = await this.store.updateExternalResourceAsync(item.id);
    const msg: string = err.length === 0
      ? (this.store.localeLang === 'en_US' ? `Updated ${item.name}` : `已更新 ${item.name}`)
      : err;
    this.resourceFeedback = msg;
    try {
      this.getUIContext().getPromptAction().showToast({ message: msg, duration: 2200 });
    } catch (_err) {}
  }

  private getResourcesList(): ExternalResourceItem[] {
    const _tick: number = this.revisionTick;
    return _tick >= 0 ? this.store.externalResources : [];
  }

  @Builder
  pageHeader() {
    Row({ space: 10 }) {
      if (this.showBackButton) {
        ImmersiveBackButton({
          palette: this.palette,
          immersiveEnabled: this.liquidGlassEnabled,
          onBack: (): void => {
            this.onBack();
          }
        })
      }

      Text(I18n.t('resources', this.store.localeLang))
        .fontSize(TypeScale.NUMBER)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette.onSurface)
        .layoutWeight(1)

      Row({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.arrow_clockwise'))
          .fontSize(13)
          .fontColor([ImmersiveTitleStyle.foreground(this.palette, this.liquidGlassEnabled, true)])
        Text(this.isRefreshingResources
          ? (this.store.localeLang === 'en_US' ? 'Scanning…' : '刷新中…')
          : (this.store.localeLang === 'en_US' ? 'Refresh' : '刷新'))
          .fontSize(TypeScale.CAPTION)
          .fontWeight(FontWeight.Medium)
          .fontColor(ImmersiveTitleStyle.foreground(this.palette, this.liquidGlassEnabled, true))
      }
      .height(34)
      .padding({ left: 12, right: 12 })
      .borderRadius(17)
      .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, true))
      .systemMaterial(ImmersiveTitleStyle.material(this.palette, this.liquidGlassEnabled, true))
      .onClick((): void => {
        this.refreshResources();
      })
    }
    .width('100%')
    .padding({ left: 18, right: 18 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  pageBody() {
    Column() {
      if (this.getResourcesList().length === 0) {
        MonitorEmptyView({
          palette: this.palette,
          labelText: this.store.localeLang === 'en_US' ? 'No external resources' : '暂无外部资源'
        })
      } else {
        Scroll() {
          Column({ space: 10 }) {
            ForEach(
              this.getResourcesList(),
              (resItem: ExternalResourceItem) => {
                Row({ space: 12 }) {
                  Column({ space: 4 }) {
                    Row({ space: 6 }) {
                      Text(resItem.name)
                        .fontSize(TypeScale.HEADLINE)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.palette.onSurface)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      Text(resItem.behaviorText || resItem.category)
                        .fontSize(TypeScale.MICRO)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette.primaryText)
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .backgroundColor(this.palette.primarySoft)
                        .borderRadius(Radius.XS)
                    }
                    Text(resItem.category === 'GeoData'
                      ? `${resItem.sizeText} · ${resItem.updatedAtText}`
                      : `${resItem.entriesCount} entries · ${resItem.sizeText} · ${resItem.updatedAtText}`)
                      .fontSize(TypeScale.CAPTION)
                      .fontColor(this.palette.onSurfaceVariant)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
                    SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                      .fontSize(14)
                      .fontColor([this.palette.primary])
                      .rotate({ angle: resItem.isUpdating ? 360 : 0 })
                      .animation({ duration: 600, curve: Curve.EaseInOut })
                  }
                  .width(34)
                  .height(34)
                  .padding(0)
                  .backgroundColor(this.palette.primarySoft)
                  .enabled(!resItem.isUpdating)
                  .onClick((): void => {
                    this.updateResource(resItem);
                  })
                }
                .width('100%')
                .padding(ResponsiveLayout.cardPadding(this.windowWidthVp))
                .backgroundColor(this.palette.card)
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .alignItems(VerticalAlign.Center)
              },
              (resItem: ExternalResourceItem): string => `res_${resItem.id}_${resItem.isUpdating}_${resItem.updatedAtText}`
            )
            if (this.resourceFeedback.length > 0) {
              Text(this.resourceFeedback)
                .fontSize(TypeScale.CAPTION)
                .fontColor(this.palette.onSurfaceVariant)
                .width('100%')
                .padding({ left: 6, right: 6, top: 4 })
            }
          }
          .width('100%')
          .constraintSize({ maxWidth: ResponsiveLayout.contentMaxWidth(this.windowWidthVp) })
          .padding({
            left: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
            right: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
            bottom: ResponsiveLayout.secondaryBottomPadding(this.bottomInset)
          })
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
      }
    }
    .width('100%')
    .height('100%')
    .padding({ top: 6 })
  }

  @Builder
  materialTitle() {
    ImmersiveTitleHeader({
      palette: this.palette,
      immersiveEnabled: this.liquidGlassEnabled,
      header: (): void => { this.pageHeader(); }
    })
  }

  build() {
    NavDestination() {
      WithTheme({ theme: ImmersiveTitleStyle.titleTheme(this.palette) }) {
        Column() {
          this.pageBody()
        }
        .width('100%')
        .height('100%')
        .padding({ top: this.resolvedTitleHeight() })
      }
    }
    .mode(NavDestinationMode.STANDARD)
    .hideBackButton(true)
    .hideToolBar(true)
    .systemTransition(this.reduceMotion ? NavigationSystemTransitionType.NONE : NavigationSystemTransitionType.DEFAULT)
    .title(
      { builder: (): void => { this.materialTitle(); }, height: this.resolvedTitleHeight() },
      ImmersiveTitleStyle.titleBarOptions(this.liquidGlassEnabled, false)
    )
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.page)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .onBackPressed((): boolean => {
      this.onBack();
      return true;
    })
  }
}

@Component
export struct LogsMonitorPage {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop @Watch('refreshLogsSource') revisionTick: number = 0;
  @Prop showBackButton: boolean = true;
  @Prop embeddedWorkspace: boolean = false;
  @StorageProp('lexiTopInset') titleTopInset: number = 0;
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  @StorageProp('lexiTitleButtonWidth') titleButtonWidth: number = 0;
  @StorageProp('lexiDecorIntegrated') decorIntegrated: boolean = false;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  onBack: () => void = (): void => {};

  private resolvedTitleHeight(): number {
    return PAGE_DECOR_HEIGHT + WorkspaceLayout.effectiveTopInset(
      this.titleTopInset,
      this.decorIntegrated,
      this.titleButtonWidth,
      deviceInfo.deviceType
    );
  }

  @State @Watch('refreshLogsSource') searchKeyword: string = '';
  @State @Watch('refreshLogsSource') selectedLogLevel: string = 'ALL';
  @State showExportPanel: boolean = false;
  @State isExportingDiag: boolean = false;
  @State diagFeedback: string = '';
  @State logsCount: number = 0;
  private logsSource: LexiLazyDataSource<CoreLogRecordItem> = new LexiLazyDataSource<CoreLogRecordItem>();
  private store: AppStateStore = AppStateStore.getInstance();

  aboutToAppear(): void {
    this.refreshLogsSource();
  }

  private refreshLogsSource(): void {
    const items: CoreLogRecordItem[] = this.getLogsList();
    this.logsCount = items.length;
    const sig: string = `${this.revisionTick}|${this.searchKeyword}|${this.selectedLogLevel}|${items.length}|${items.length > 0 ? items[0].id : ''}`;
    this.logsSource.replaceAll(items, sig);
  }

  private async copyDiagnosticBundle(): Promise<void> {
    if (this.isExportingDiag) {
      return;
    }
    this.isExportingDiag = true;
    this.diagFeedback = '';
    try {
      const report: string = this.store.buildDiagnosticReportText();
      await pasteboard.getSystemPasteboard().setData(
        pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, report)
      );
      const msg: string = this.store.localeLang === 'en_US'
        ? `Copied sanitized diagnostics (${report.length} chars)`
        : `已复制脱敏诊断报告（${report.length} 字符）`;
      this.diagFeedback = msg;
      try {
        this.getUIContext().getPromptAction().showToast({ message: msg, duration: 2000 });
      } catch (_toastErr) {}
    } catch (err) {
      this.diagFeedback = err instanceof Error ? err.message : String(err);
    } finally {
      this.isExportingDiag = false;
    }
  }

  private async saveDiagnosticFile(): Promise<void> {
    if (this.isExportingDiag) {
      return;
    }
    this.isExportingDiag = true;
    this.diagFeedback = '';
    try {
      const report: string = this.store.buildDiagnosticReportText();
      const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(ctx);
      const stamp: string = new Date().toISOString().replace(/[:.]/g, '-').slice(0, 19);
      const uris: string[] = await docPicker.save({
        newFileNames: [`yueying-diagnostics-${stamp}.txt`],
        fileSuffixChoices: ['文本文件|.txt']
      });
      if (uris.length === 0) {
        return;
      }
      const outFile: fs.File = await fs.open(uris[0], fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      try {
        await fs.write(outFile.fd, report);
      } finally {
        await fs.close(outFile);
      }
      const msg: string = this.store.localeLang === 'en_US'
        ? 'Sanitized diagnostic report saved'
        : '脱敏诊断报告已保存';
      this.diagFeedback = msg;
      try {
        this.getUIContext().getPromptAction().showToast({ message: msg, duration: 2000 });
      } catch (_toastErr) {}
    } catch (err) {
      this.diagFeedback = err instanceof Error ? err.message : String(err);
    } finally {
      this.isExportingDiag = false;
    }
  }

  private getLogsList(): CoreLogRecordItem[] {
    const _tick: number = this.revisionTick;
    return _tick >= 0
      ? MonitorDataHelper.filterLogs(this.store.coreLogs, this.searchKeyword, this.selectedLogLevel)
      : [];
  }

  @Builder
  pageHeader() {
    Row({ space: 10 }) {
      if (this.showBackButton) {
        ImmersiveBackButton({
          palette: this.palette,
          immersiveEnabled: this.liquidGlassEnabled,
          onBack: (): void => {
            this.onBack();
          }
        })
      }

      Text(I18n.t('logs', this.store.localeLang))
        .fontSize(TypeScale.NUMBER)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette.onSurface)
        .layoutWeight(1)

      Row({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.doc_plaintext'))
          .fontSize(13)
          .fontColor([ImmersiveTitleStyle.foreground(this.palette, this.liquidGlassEnabled, this.showExportPanel)])
        Text(this.store.localeLang === 'en_US' ? 'Diagnostics' : '导出诊断')
          .fontSize(TypeScale.CAPTION)
          .fontWeight(FontWeight.Medium)
          .fontColor(ImmersiveTitleStyle.foreground(this.palette, this.liquidGlassEnabled, this.showExportPanel))
      }
      .height(34)
      .padding({ left: 12, right: 12 })
      .borderRadius(17)
      .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, this.showExportPanel))
      .systemMaterial(ImmersiveTitleStyle.material(this.palette, this.liquidGlassEnabled, this.showExportPanel))
      .onClick((): void => {
        this.showExportPanel = !this.showExportPanel;
      })

      Text(`${this.getLogsList().length}`)
        .fontSize(TypeScale.CAPTION)
        .fontWeight(FontWeight.Medium)
        .fontColor(ImmersiveTitleStyle.foreground(this.palette, this.liquidGlassEnabled, true))
        .padding({ left: 10, right: 10, top: 4, bottom: 4 })
        .borderRadius(Radius.M)
        .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, true))
        .systemMaterial(ImmersiveTitleStyle.material(this.palette, this.liquidGlassEnabled, true))
    }
    .width('100%')
    .padding({ left: 18, right: 18 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  logLevelChip(levelKey: string) {
    Text(levelKey === 'ALL' ? (this.store.localeLang === 'en_US' ? 'ALL' : '全部') : levelKey)
      .fontSize(TypeScale.CAPTION)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.selectedLogLevel === levelKey ? this.palette.onPrimary : this.palette.onSurface)
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .backgroundColor(this.selectedLogLevel === levelKey ? this.palette.primary : this.palette.card)
      .borderRadius(Radius.M)
      .onClick((): void => {
        this.selectedLogLevel = levelKey;
      })
  }

  @Builder
  pageBody() {
    Column({ space: 10 }) {
      if (this.showExportPanel) {
        Column({ space: 10 }) {
          Text(this.store.localeLang === 'en_US'
            ? 'Export Sanitized Diagnostic Bundle'
            : '一键导出脱敏诊断包')
            .fontSize(TypeScale.BODY)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.onSurface)
          Text(this.store.localeLang === 'en_US'
            ? 'Includes UI/VPN runtime journals, TUN/DNS/KeepAlive summary, and recent logs. URLs, passwords, tokens, and proxy URIs are automatically redacted.'
            : '汇总 UI/VPN 进程日志、保活状态及 TUN/DNS 策略摘要；订阅地址、密码、Token、分享链接及 Bearer 凭据已自动脱敏。')
            .fontSize(TypeScale.CAPTION)
            .fontColor(this.palette.onSurfaceVariant)
          Row({ space: 8 }) {
            Button(this.store.localeLang === 'en_US' ? 'Copy Report' : '复制诊断报告')
              .layoutWeight(1).height(38).fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
              .fontColor(this.palette.onPrimary).backgroundColor(this.palette.primary)
              .enabled(!this.isExportingDiag)
              .onClick((): void => { this.copyDiagnosticBundle(); })
            Button(this.store.localeLang === 'en_US' ? 'Save .txt' : '保存 .txt 文件')
              .layoutWeight(1).height(38).fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
              .fontColor(this.palette.onSurface).backgroundColor(this.palette.block)
              .enabled(!this.isExportingDiag)
              .onClick((): void => { this.saveDiagnosticFile(); })
          }
          .width('100%')
          if (this.diagFeedback.length > 0) {
            Text(this.diagFeedback)
              .fontSize(TypeScale.CAPTION)
              .fontColor(this.palette.primaryText)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .width(this.embeddedWorkspace ? '100%' : '92%')
        .constraintSize({ maxWidth: this.embeddedWorkspace ? '100%' : ResponsiveLayout.contentMaxWidth(this.windowWidthVp) })
        .padding(14)
        .backgroundColor(this.palette.card)
        .borderRadius(Radius.XL)
      }

      MonitorSearchRow({
        palette: this.palette,
        keyword: this.searchKeyword,
        fullWidth: this.embeddedWorkspace,
        placeholderText: this.store.localeLang === 'en_US' ? 'Search log content or source...' : '搜索日志内容或来源...',
        onKeywordChange: (val: string): void => {
          this.searchKeyword = val;
        }
      })

      Row({ space: 8 }) {
        Scroll() {
          Row({ space: 6 }) {
            this.logLevelChip('ALL')
            this.logLevelChip('INFO')
            this.logLevelChip('WARNING')
            this.logLevelChip('ERROR')
            this.logLevelChip('DEBUG')
          }
          .padding({ left: this.embeddedWorkspace ? 0 : 18, right: this.embeddedWorkspace ? 0 : 18 })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .align(Alignment.Start)
        .layoutWeight(1)

        if (this.embeddedWorkspace) {
          Button(this.showExportPanel
            ? (this.store.localeLang === 'en_US' ? 'Hide Export' : '收起诊断')
            : (this.store.localeLang === 'en_US' ? 'Diagnostics' : '导出诊断'))
            .height(34)
            .fontSize(TypeScale.CAPTION)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.primaryText)
            .backgroundColor(this.palette.primarySoft)
            .borderRadius(17)
            .hoverEffect(HoverEffect.Highlight)
            .onClick((): void => {
              this.showExportPanel = !this.showExportPanel;
            })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.logsCount === 0) {
        MonitorEmptyView({
          palette: this.palette,
          labelText: this.store.localeLang === 'en_US' ? 'No logs' : '暂无日志'
        })
      } else {
        List({ space: 8 }) {
          LazyForEach(
            this.logsSource,
            (logItem: CoreLogRecordItem) => {
              ListItem() {
                Column({ space: 6 }) {
                  Row({ space: 8 }) {
                    Text(logItem.timeText)
                      .fontSize(TypeScale.CAPTION)
                      .fontColor(this.palette.onSurfaceVariant)
                    Text(logItem.level.toUpperCase())
                      .fontSize(TypeScale.MICRO)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(MonitorDataHelper.logToneColor(logItem.level, this.palette))
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .backgroundColor(MonitorDataHelper.logToneBg(logItem.level, this.palette))
                      .borderRadius(Radius.XS)
                    Text(`${logItem.tag} · ${logItem.sourceText}`)
                      .fontSize(TypeScale.CAPTION)
                      .fontColor(this.palette.onSurfaceVariant)
                      .layoutWeight(1)
                  }
                  .width('100%')

                  Text(logItem.payloadText)
                    .fontSize(TypeScale.SUB)
                    .fontColor(this.palette.onSurface)
                    .width('100%')
                }
                .width('100%')
                .padding(16)
                .backgroundColor(this.palette.card)
                .borderRadius(Radius.XL)
                .alignItems(HorizontalAlign.Start)
              }
            },
            (logItem: CoreLogRecordItem): string => `log_${logItem.id}`
          )
        }
        .cachedCount(8)
        .scrollBar(this.embeddedWorkspace ? BarState.Auto : BarState.Off)
        .layoutWeight(1)
        .width('100%')
        .constraintSize({ maxWidth: this.embeddedWorkspace ? '100%' : ResponsiveLayout.contentMaxWidth(this.windowWidthVp) })
        .padding({
          left: this.embeddedWorkspace ? 0 : ResponsiveLayout.horizontalPadding(this.windowWidthVp),
          right: this.embeddedWorkspace ? 0 : ResponsiveLayout.horizontalPadding(this.windowWidthVp),
          bottom: ResponsiveLayout.secondaryBottomPadding(this.bottomInset)
        })
      }
    }
    .width('100%')
    .height('100%')
    .padding({ top: 6 })
  }

  @Builder
  materialTitle() {
    ImmersiveTitleHeader({
      palette: this.palette,
      immersiveEnabled: this.liquidGlassEnabled,
      header: (): void => { this.pageHeader(); }
    })
  }

  build() {
    if (this.embeddedWorkspace) {
      this.pageBody()
    } else {
      NavDestination() {
        WithTheme({ theme: ImmersiveTitleStyle.titleTheme(this.palette) }) {
          Column() {
            this.pageBody()
          }
          .width('100%')
          .height('100%')
          .padding({ top: this.resolvedTitleHeight() })
        }
      }
      .mode(NavDestinationMode.STANDARD)
      .hideBackButton(true)
      .hideToolBar(true)
      .systemTransition(this.reduceMotion ? NavigationSystemTransitionType.NONE : NavigationSystemTransitionType.DEFAULT)
      .title(
        { builder: (): void => { this.materialTitle(); }, height: this.resolvedTitleHeight() },
        ImmersiveTitleStyle.titleBarOptions(this.liquidGlassEnabled, false)
      )
      .width('100%')
      .height('100%')
      .backgroundColor(this.palette.page)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .onBackPressed((): boolean => {
        this.onBack();
        return true;
      })
    }
  }
}

@Component
export struct RulesMonitorPage {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop @Watch('refreshRulesSource') revisionTick: number = 0;
  @Prop showBackButton: boolean = true;
  @Prop embeddedWorkspace: boolean = false;
  @StorageProp('lexiTopInset') titleTopInset: number = 0;
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  @StorageProp('lexiTitleButtonWidth') titleButtonWidth: number = 0;
  @StorageProp('lexiDecorIntegrated') decorIntegrated: boolean = false;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  onBack: () => void = (): void => {};

  private resolvedTitleHeight(): number {
    return PAGE_DECOR_HEIGHT + WorkspaceLayout.effectiveTopInset(
      this.titleTopInset,
      this.decorIntegrated,
      this.titleButtonWidth,
      deviceInfo.deviceType
    );
  }

  @State @Watch('refreshRulesSource') searchKeyword: string = '';
  @State testDomainInput: string = 'example.com';
  @State matchResult: LexiRuleMatchResult | null = null;
  @State isRefreshingRules: boolean = false;
  @State rulesCount: number = 0;
  private rulesSource: LexiLazyDataSource<LexiRuleEntry> = new LexiLazyDataSource<LexiRuleEntry>();
  private store: AppStateStore = AppStateStore.getInstance();

  aboutToAppear(): void {
    this.refreshRulesSource();
    this.refreshRules();
  }

  private refreshRulesSource(): void {
    const items: LexiRuleEntry[] = this.getFilteredRules();
    this.rulesCount = items.length;
    const sig: string = `${this.revisionTick}|${this.searchKeyword}|${items.length}`;
    this.rulesSource.replaceAll(items, sig);
  }

  private async refreshRules(): Promise<void> {
    if (this.isRefreshingRules) {
      return;
    }
    this.isRefreshingRules = true;
    try {
      await this.store.refreshRulesAsync();
      this.refreshRulesSource();
    } finally {
      this.isRefreshingRules = false;
    }
  }

  private getFilteredRules(): LexiRuleEntry[] {
    const _tick: number = this.revisionTick;
    const all: LexiRuleEntry[] = _tick >= 0 ? this.store.getEffectiveRules() : [];
    const kw: string = this.searchKeyword.trim().toLowerCase();
    if (kw.length === 0) {
      return all.slice(0, 2000);
    }
    const out: LexiRuleEntry[] = [];
    for (let i: number = 0; i < all.length && out.length < 2000; i++) {
      const r: LexiRuleEntry = all[i];
      if (r.ruleType.toLowerCase().includes(kw) ||
        r.payload.toLowerCase().includes(kw) ||
        r.targetProxy.toLowerCase().includes(kw)) {
        out.push(r);
      }
    }
    return out;
  }

  private runMatchTest(): void {
    this.matchResult = this.store.testRuleMatch(this.testDomainInput);
  }

  private sourceLabel(source: 'override' | 'profile' | 'live'): string {
    const isEn: boolean = this.store.localeLang === 'en_US';
    if (source === 'override') { return isEn ? 'Override' : '覆写'; }
    if (source === 'live') { return isEn ? 'Live' : '实时'; }
    return isEn ? 'Profile' : '配置';
  }

  @Builder
  pageHeader() {
    Row({ space: 10 }) {
      if (this.showBackButton) {
        ImmersiveBackButton({
          palette: this.palette,
          immersiveEnabled: this.liquidGlassEnabled,
          onBack: (): void => {
            this.onBack();
          }
        })
      }

      Text(this.store.localeLang === 'en_US' ? 'Rules' : '规则总览')
        .fontSize(TypeScale.NUMBER)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette.onSurface)
        .layoutWeight(1)

      Row({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.arrow_clockwise'))
          .fontSize(13)
          .fontColor([ImmersiveTitleStyle.foreground(this.palette, this.liquidGlassEnabled, true)])
        Text(`${this.store.getEffectiveRules().length}`)
          .fontSize(TypeScale.CAPTION)
          .fontWeight(FontWeight.Medium)
          .fontColor(ImmersiveTitleStyle.foreground(this.palette, this.liquidGlassEnabled, true))
      }
      .height(34)
      .padding({ left: 12, right: 12 })
      .borderRadius(17)
      .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, true))
      .systemMaterial(ImmersiveTitleStyle.material(this.palette, this.liquidGlassEnabled, true))
      .onClick((): void => {
        this.refreshRules();
      })
    }
    .width('100%')
    .padding({ left: 18, right: 18 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  sampleTestChip(sample: string) {
    Text(sample)
      .fontSize(TypeScale.CAPTION)
      .fontColor(this.palette.onSurfaceVariant)
      .padding({ left: 8, right: 8, top: 4, bottom: 4 })
      .backgroundColor(this.palette.block)
      .borderRadius(Radius.S)
      .onClick((): void => {
        this.testDomainInput = sample;
        this.runMatchTest();
      })
  }

  @Builder
  pageBody() {
    Column({ space: 10 }) {
      Column({ space: 10 }) {
        Text(this.store.localeLang === 'en_US' ? 'Rule Match Simulator' : '域名 / IP 规则匹配测试')
          .fontSize(TypeScale.BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.onSurface)
          .width('100%')

        Row({ space: 8 }) {
          TextInput({
            placeholder: this.store.localeLang === 'en_US' ? 'Domain or IP, e.g. google.com' : '输入域名或 IP，如 google.com',
            text: this.testDomainInput
          })
            .layoutWeight(1)
            .height(40)
            .fontSize(TypeScale.SUB)
            .fontColor(this.palette.onSurface)
            .placeholderColor(this.palette.onSurfaceVariant)
            .backgroundColor(this.palette.block)
            .borderRadius(Radius.M)
            .onChange((val: string): void => {
              this.testDomainInput = val;
            })
            .onSubmit((): void => {
              this.runMatchTest();
            })

          Button(this.store.localeLang === 'en_US' ? 'Test' : '匹配')
            .height(40)
            .fontSize(TypeScale.SUB)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.onPrimary)
            .backgroundColor(this.palette.primary)
            .borderRadius(Radius.M)
            .enabled(this.testDomainInput.trim().length > 0)
            .onClick((): void => {
              this.runMatchTest();
            })
        }
        .width('100%')

        Row({ space: 6 }) {
          this.sampleTestChip('example.com')
          this.sampleTestChip('example.invalid')
          this.sampleTestChip('192.168.1.1')
        }
        .width('100%')

        if (this.matchResult !== null) {
          Column({ space: 4 }) {
            if (this.matchResult.matched && this.matchResult.rule !== null) {
              Text(`#${this.matchResult.rule.index + 1} · ${this.matchResult.rule.ruleType}${this.matchResult.rule.payload.length > 0 ? ',' + this.matchResult.rule.payload : ''} → ${this.matchResult.rule.targetProxy}`)
                .fontSize(TypeScale.SUB)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.primaryText)
            }
            if (this.matchResult.note.length > 0) {
              Text(this.matchResult.note)
                .fontSize(TypeScale.CAPTION)
                .fontColor(this.palette.onSurfaceVariant)
            }
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .padding(10)
          .backgroundColor(this.palette.block)
          .borderRadius(Radius.M)
        }
      }
      .width(this.embeddedWorkspace ? '100%' : '92%')
      .constraintSize({ maxWidth: this.embeddedWorkspace ? '100%' : ResponsiveLayout.contentMaxWidth(this.windowWidthVp) })
      .padding(14)
      .backgroundColor(this.palette.card)
      .borderRadius(Radius.XL)

      MonitorSearchRow({
        palette: this.palette,
        keyword: this.searchKeyword,
        fullWidth: this.embeddedWorkspace,
        placeholderText: this.store.localeLang === 'en_US' ? 'Search rule type, payload, target...' : '搜索规则类型、内容或出站策略...',
        onKeywordChange: (val: string): void => {
          this.searchKeyword = val;
        }
      })

      if (this.rulesCount === 0) {
        MonitorEmptyView({
          palette: this.palette,
          labelText: this.store.localeLang === 'en_US' ? 'No rules in active profile' : '当前配置暂无分流规则'
        })
      } else {
        List({ space: 8 }) {
          LazyForEach(
            this.rulesSource,
            (rule: LexiRuleEntry) => {
              ListItem() {
                Column({ space: 6 }) {
                  Row({ space: 6 }) {
                    Text(`#${rule.index + 1}`)
                      .fontSize(TypeScale.CAPTION)
                      .fontColor(this.palette.onSurfaceVariant)
                    Text(rule.ruleType)
                      .fontSize(TypeScale.CAPTION)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.primaryText)
                      .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                      .backgroundColor(this.palette.primarySoft)
                      .borderRadius(Radius.XS)
                    Text(this.sourceLabel(rule.source))
                      .fontSize(TypeScale.MICRO)
                      .fontColor(this.palette.onSurfaceVariant)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .backgroundColor(this.palette.block)
                      .borderRadius(Radius.XS)
                    Blank()
                    if (rule.hitCount > 0) {
                      Text(`${rule.hitCount} hits`)
                        .fontSize(TypeScale.MICRO)
                        .fontColor(this.palette.onSurfaceVariant)
                    }
                    Text(`→ ${rule.targetProxy}`)
                      .fontSize(TypeScale.CAPTION)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(rule.targetProxy === 'DIRECT'
                        ? this.palette.ok
                        : (rule.targetProxy === 'REJECT' ? this.palette.error : this.palette.primaryText))
                  }
                  .width('100%')

                  if (rule.payload.length > 0) {
                    Text(rule.payload)
                      .fontSize(TypeScale.SUB)
                      .fontColor(this.palette.onSurface)
                      .width('100%')
                      .copyOption(CopyOptions.LocalDevice)
                  }
                }
                .width('100%')
                .padding(14)
                .backgroundColor(this.palette.card)
                .borderRadius(Radius.L)
                .opacity(rule.disabled ? 0.5 : 1)
              }
            },
            (rule: LexiRuleEntry): string => `rule_${rule.source}_${rule.index}_${rule.ruleType}_${rule.payload}_${rule.targetProxy}_${rule.hitCount}`
          )
        }
        .cachedCount(10)
        .scrollBar(this.embeddedWorkspace ? BarState.Auto : BarState.Off)
        .layoutWeight(1)
        .width('100%')
        .constraintSize({ maxWidth: this.embeddedWorkspace ? '100%' : ResponsiveLayout.contentMaxWidth(this.windowWidthVp) })
        .padding({
          left: this.embeddedWorkspace ? 0 : ResponsiveLayout.horizontalPadding(this.windowWidthVp),
          right: this.embeddedWorkspace ? 0 : ResponsiveLayout.horizontalPadding(this.windowWidthVp),
          bottom: ResponsiveLayout.secondaryBottomPadding(this.bottomInset)
        })
      }
    }
    .width('100%')
    .height('100%')
    .padding({ top: 6 })
  }

  @Builder
  materialTitle() {
    ImmersiveTitleHeader({
      palette: this.palette,
      immersiveEnabled: this.liquidGlassEnabled,
      header: (): void => { this.pageHeader(); }
    })
  }

  build() {
    if (this.embeddedWorkspace) {
      this.pageBody()
    } else {
      NavDestination() {
        WithTheme({ theme: ImmersiveTitleStyle.titleTheme(this.palette) }) {
          Column() {
            this.pageBody()
          }
          .width('100%')
          .height('100%')
          .padding({ top: this.resolvedTitleHeight() })
        }
      }
      .mode(NavDestinationMode.STANDARD)
      .hideBackButton(true)
      .hideToolBar(true)
      .systemTransition(this.reduceMotion ? NavigationSystemTransitionType.NONE : NavigationSystemTransitionType.DEFAULT)
      .title(
        { builder: (): void => { this.materialTitle(); }, height: this.resolvedTitleHeight() },
        ImmersiveTitleStyle.titleBarOptions(this.liquidGlassEnabled, false)
      )
      .width('100%')
      .height('100%')
      .backgroundColor(this.palette.page)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .onBackPressed((): boolean => {
        this.onBack();
        return true;
      })
    }
  }
}
