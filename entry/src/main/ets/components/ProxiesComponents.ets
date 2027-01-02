import { LexiMotion } from '../common/LexiMotion';
import { PresentationStyle } from '../common/PresentationStyle';
import { ProfileEmptyView } from './ProfileEmptyView';
import { deviceInfo } from '@kit.BasicServicesKit';
import { LengthMetrics } from '@kit.ArkUI';
import { ImmersiveTitleStyle } from '../common/ImmersiveTitleStyle';
// ProxiesComponents.ets — FlClash Proxies View with Phone & Tablet/2in1 Workspace Support

import { ImmersiveTitlePage } from './ImmersiveTitlePage';
import { BackNavigationCoordinator } from './ImmersiveBackButton';
import { LexiLazyDataSource } from '../common/LazyDataSource';
import { ResponsiveLayout } from '../common/ResponsiveLayout';
import { WORKSPACE_MAX_WIDTH, WorkspaceLayout } from '../common/WorkspaceLayout';
import { FlClashColorPalette, I18n, ThemeManager } from '../common/ThemeManager';
import { Radius, TypeScale } from '../common/DesignTokens';
import {
  ProxiesSortKind,
  ProxiesViewStyle,
  ProxyGroupItem,
  ProxyNodeItem
} from '../core/CoreProtocol';
import { ProxyCatalog, ProxyFilter, ProxyListLayout, ProxyListRow, ProxyRowCache, ProxyRows } from '../core/ProxyCatalog';
import { ClashProxyEntry } from '../core/ClashUriParser';
import { AppStateStore, LexiFastestNodeResult } from '../store/AppStateStore';
import type { NodeDestination } from '../core/NodeImports';
import type { NodeEditReceipt } from '../core/NodeEdits';
import { NodeImportPanel } from './NodeImportPanel';
import { ProxyGroupDirectory } from './ProxyGroupDirectory';
import { ProxyChainPanel } from './ProxyChainPanel';
import { DelayBatchPanel, ProxyNodeDetails } from './ProxyDelayComponents';
import type { DelayProgress } from '../core/ProxyDelayTests';

@Component
export struct ProxyNodeCardItem {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop nodeName: string = '';
  @Prop english: boolean = false;
  @Prop nodeProtocol: string = 'Proxy';
  @Prop nodeRegion: string = 'GL';
  @Prop nodeDelayMs: number = 0;
  @Prop nodeIsTesting: boolean = false;
  @Prop isSelected: boolean = false;
  @Prop isFavorite: boolean = false;
  @Prop isCompactCard: boolean = false;
  @Prop chainEditing: boolean = false;
  @Prop chainRole: string = '';
  @Prop chainRoleTone: 'none' | 'entry' | 'hop' | 'exit' = 'none';
  @Prop chainEligible: boolean = true;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  onSelectNode: (nodeName: string) => void = (_nodeName: string): void => {};
  onTestNodeDelay: (nodeName: string) => void = (_nodeName: string): void => {};
  onToggleFavorite: (nodeName: string) => void = (_nodeName: string): void => {};
  onInspectNode: (nodeName: string) => void = (_nodeName: string): void => {};

  private getRegionFlag(code: string): string {
    if (code === 'US') return '🇺🇸';
    if (code === 'HK') return '🇭🇰';
    if (code === 'SG') return '🇸🇬';
    if (code === 'JP') return '🇯🇵';
    if (code === 'TW') return '🇹🇼';
    if (code === 'DE') return '🇩🇪';
    if (code === 'UK') return '🇬🇧';
    if (code === 'KR') return '🇰🇷';
    if (code === 'CN') return '🇨🇳';
    return '🌐';
  }

  private hasFlagEmoji(name: string): boolean {
    return /(?:\uD83C[\uDDE6-\uDDFF]){2}/.test(name);
  }

  private getDelayText(): string {
    if (this.nodeIsTesting) { return this.english ? 'Testing' : '测速中'; }
    if (this.nodeDelayMs < 0) { return this.english ? 'Failed' : '失败'; }
    if (this.nodeDelayMs === 0) { return this.english ? 'Test' : '测速'; }
    return String(this.nodeDelayMs) + ' ms';
  }

  private favoriteLabel(): string {
    if (this.english) { return this.isFavorite ? 'Remove favorite' : 'Add favorite'; }
    return this.isFavorite ? '取消收藏' : '收藏节点';
  }

  private chainBadgeBg(): string {
    if (this.chainRoleTone === 'entry') { return this.palette.okContainer; }
    if (this.chainRoleTone === 'exit') { return this.palette.warnContainer; }
    return this.palette.primary;
  }

  private chainBadgeInk(): string {
    if (this.chainRoleTone === 'entry') { return this.palette.onOkContainer; }
    if (this.chainRoleTone === 'exit') { return this.palette.onWarnContainer; }
    return this.palette.onPrimary;
  }

  private isCardHighlighted(): boolean {
    if (this.chainEditing) { return this.chainRole.length > 0; }
    return this.isSelected;
  }

  build() {
    Column({ space: this.isCompactCard ? 2 : 6 }) {
      Row({ space: 6 }) {
        if (!this.hasFlagEmoji(this.nodeName)) {
          Text(this.getRegionFlag(this.nodeRegion)).fontSize(TypeScale.BODY)
        }
        Text(this.nodeName)
          .fontSize(TypeScale.BODY)
          .fontWeight(this.isCardHighlighted() ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.palette.onSurface)
          .maxLines(this.isCompactCard ? 1 : 2).textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        if (this.chainRole.length > 0) {
          Text(this.chainRole)
            .fontSize(TypeScale.MICRO).fontWeight(FontWeight.Bold)
            .fontColor(this.chainBadgeInk())
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .backgroundColor(this.chainBadgeBg())
            .borderRadius(7)
        } else if (this.chainEditing && this.chainEligible) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.plus')).fontSize(11)
              .fontWeight(FontWeight.Bold).fontColor([this.palette.primaryText])
          }
          .width(20).height(20).borderRadius(10)
          .backgroundColor(this.palette.primarySoft)
          .accessibilityLevel('no')
        } else if (!this.chainEditing && this.isSelected) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.checkmark')).fontSize(11)
              .fontWeight(FontWeight.Bold).fontColor([this.palette.onPrimary])
          }
          .width(20).height(20).borderRadius(10)
          .backgroundColor(this.palette.primary)
          .accessibilityLevel('no')
        }
      }
      .width('100%').alignItems(VerticalAlign.Center)
      Text(this.nodeProtocol)
        .width('100%').maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)

      Row({ space: 2 }) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph(this.isFavorite ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'))
            .fontSize(15).maxFontScale(1.35)
            .fontColor([this.isFavorite ? this.palette.primaryText : this.palette.onSurfaceVariant])
        }
        .width(40).height(44).padding(0).backgroundColor(Color.Transparent)
        .responseRegion({ x: -2, y: 0, width: 44, height: 44 })
        .accessibilityText(this.favoriteLabel() + ' ' + this.nodeName)
        .accessibilitySelected(this.isFavorite)
        .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
        .onClick((): void => { this.onToggleFavorite(this.nodeName); })

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.info_circle'))
            .fontSize(16).maxFontScale(1.35).fontColor([this.palette.onSurfaceVariant])
        }
        .width(40).height(44).padding(0).backgroundColor(Color.Transparent)
        .responseRegion({ x: -2, y: 0, width: 44, height: 44 })
        .accessibilityText((this.english ? 'Node details ' : '节点详情 ') + this.nodeName)
        .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
        .onClick((): void => { this.onInspectNode(this.nodeName); })

        Row() {
          Button({ type: ButtonType.Normal }) {
            if (this.nodeIsTesting) {
              LoadingProgress().width(15).height(15).color(this.palette.primaryText)
            } else {
              Text(this.getDelayText()).fontSize(TypeScale.CAPTION)
                .fontWeight(this.nodeDelayMs !== 0 ? FontWeight.Medium : FontWeight.Normal)
                .fontFeature('"tnum" on')
                .fontColor(ThemeManager.delayColor(this.nodeDelayMs, this.palette))
            }
          }
          .constraintSize({ minWidth: 44, minHeight: 32, maxWidth: '100%' })
          .responseRegion({ x: 0, y: -6, width: '100%', height: 44 })
          .padding({ left: 8, right: 8, top: 5, bottom: 5 })
          .borderRadius(16)
          .backgroundColor(this.nodeDelayMs === 0 && !this.nodeIsTesting ? Color.Transparent :
            (this.isCardHighlighted() ? this.palette.card : this.palette.block))
          .accessibilityText((this.english ? 'Test latency ' : '测试延迟 ') + this.nodeName + ' ' + this.getDelayText())
          .enabled(!this.nodeIsTesting)
          .clickEffect(LexiMotion.press(this.reduceMotion || this.nodeIsTesting))
          .onClick((): void => { this.onTestNodeDelay(this.nodeName); })
        }.layoutWeight(1).justifyContent(FlexAlign.End)
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: this.isCompactCard ? 10 : 12, bottom: 6 })
    .backgroundColor(this.isCardHighlighted() ? this.palette.primarySoft : this.palette.card)
    .borderRadius(Radius.L)
    .border({
      width: this.isCardHighlighted() ? 1.5 : 0.5,
      color: this.isCardHighlighted() ? this.palette.primary : this.palette.cardBorder
    })
    .opacity(this.chainEditing && !this.chainEligible ? 0.55 : 1)
    .accessibilitySelected(this.isCardHighlighted())
    .accessibilityText(this.nodeName + ' ' + this.nodeProtocol + (this.chainRole ? ' ' + this.chainRole : ''))
    .focusable(true)
    .hoverEffect(HoverEffect.Highlight)
    .onClick((): void => { this.onSelectNode(this.nodeName); })
  }
}

@Component
export struct ProxyGroupChipItem {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop groupId: string = '';
  @Prop groupName: string = '';
  @Prop groupType: string = '';
  @Prop isSelected: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  onSelectGroup: (groupId: string) => void = (_groupId: string): void => {};

  build() {
    Row() {
      Text(this.groupName)
        .fontSize(TypeScale.SUB)
        .fontWeight(this.isSelected ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.isSelected ? this.palette.card : this.palette.onSurface)
    }
    .padding({ left: 14, right: 14, top: 6, bottom: 6 })
    .constraintSize({ minHeight: 38 })
    .responseRegion({ x: 0, y: -3, width: '100%', height: 44 })
    .accessibilityGroup(true).accessibilitySelected(this.isSelected).focusable(true)
    .accessibilityText(this.groupName + ' · ' + this.groupType)
    .stateStyles({
      normal: { .backgroundColor(this.isSelected ? this.palette.onSurface : this.palette.card) },
      pressed: { .backgroundColor(this.isSelected ? this.palette.onSurface : this.palette.block) }
    })
    .border({ width: 0.5, color: this.isSelected ? Color.Transparent : this.palette.cardBorder })
    .borderRadius(19)
    .hoverEffect(HoverEffect.Highlight)
    .animation(LexiMotion.selection(this.reduceMotion))
    .clickEffect(LexiMotion.press(this.reduceMotion))
    .onClick((): void => {
      this.onSelectGroup(this.groupId);
    })
  }
}

@Component
struct ProxyGroupListHeader {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop groupId: string = '';
  @Prop groupName: string = '';
  @Prop groupType: string = '';
  @Prop iconText: string = 'P';
  @Prop selectedNodeName: string = '';
  @Prop isExpanded: boolean = false;
  @Prop count: number = 0;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  onToggleExpand: (groupId: string) => void = (_groupId: string): void => {};

  build() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        Stack({ alignContent: Alignment.Center }) {
          Text(this.iconText)
            .fontSize(TypeScale.BODY)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.onSurfaceVariant)
        }
        .width(36)
        .height(36)
        .borderRadius(Radius.S)
        .backgroundColor(this.palette.block)

        Column({ space: 4 }) {
          Text(this.groupName)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            .fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold)
            .letterSpacing(TypeScale.TRACKING_HEADING).fontColor(this.palette.onSurface)
          Text(this.groupType + (this.isExpanded ? ' · ' + this.count : '') +
            (this.selectedNodeName.length > 0 ? ' · ' + this.selectedNodeName : ''))
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium).fontColor(this.palette.primaryText)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        SymbolGlyph($r('sys.symbol.chevron_down'))
          .rotate({ angle: this.isExpanded ? 180 : 0 })
          .animation(LexiMotion.timing(LexiMotion.DISCLOSURE, this.reduceMotion))
          .fontSize(15)
          .fontColor([this.palette.tertiaryInk])
      }
      .width('100%')
      .padding(ResponsiveLayout.cardPadding(this.windowWidthVp))
      .border({ width: 0.5, color: this.palette.cardBorder })
      .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
      .alignItems(VerticalAlign.Center)
      .focusable(true).accessibilityGroup(true).accessibilitySelected(this.isExpanded)
      .hoverEffect(HoverEffect.Highlight)
      .clickEffect(LexiMotion.press(this.reduceMotion, 'row'))
      .stateStyles({
        normal: { .backgroundColor(this.palette.card) },
        pressed: { .backgroundColor(this.palette.block) }
      })
      .onClick((): void => {
        this.onToggleExpand(this.groupId);
      })

    }
    .width('100%')
  }
}

@Component
export struct ProxiesMainView {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop @Watch('onExternalRevision') pageVisible: boolean = true;
  @Prop @Watch('onExternalRevision') revisionTick: number = 0;
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  @StorageProp('lexiFontScale') @Watch('refreshProxyRows') fontScale: number = 1;
  @StorageProp('lexiWindowWidthVp') @Watch('refreshProxyRows') windowWidthVp: number = 390;
  @StorageProp('lexiTitleButtonWidth') titleButtonWidth: number = 0;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @StorageProp('lexiProxySearchTrigger') @Watch('onSearchHotkeyTriggered') proxySearchTrigger: number = 0;
  @StorageProp('lexiProxyQuickSearch') @Watch('onQuickSearchApplied') quickSearchToken: string = '';
  onGoAddProfile: () => void = (): void => {};
  private lastHandledQuickSearch: string = '';

  @State localTick: number = 0;
  @State selectedGroupIdState: string = '';
  @State selectedNodeNameState: string = '';
  @State @Watch('refreshProxyRows') searchKeyword: string = '';
  @State showSearchBar: boolean = false;
  @State showStylePanel: boolean = false;
  @State showAddNodePanel: boolean = false;
  @State @Watch('refreshProxyRows') onlyFavorites: boolean = false;
  @State @Watch('refreshProxyRows') protocolFilter: string = 'ALL';
  @State @Watch('refreshProxyRows') regionFilter: string = 'ALL';
  @State inspectedNodeName: string = '';
  @State private hiddenChoice: boolean = false;
  @State detailsOpen: boolean = false;
  @State private directoryOpen: boolean = false;
  private targetAfterSearch: string = '';
  private profileAtSync: string = '';
  private keepCollapsed: boolean = false;
  private groupScroller: ListScroller = new ListScroller();
  private chipGroups: ProxyGroupItem[] | null = null;
  private chipLanguage: string = '';
  private groupSource: LexiLazyDataSource<ProxyGroupItem> = new LexiLazyDataSource<ProxyGroupItem>();
  private inspectedGroupId: string = '';
  @State expandedGroupIds: string[] = [];
  @State @Watch('onChainPanelStateChange') showChainPanel: boolean = false;
  @State chainNotice: string = '';
  @State chainNoticeIsWarning: boolean = false;
  @State tabNodesCount: number = 0;

  private chainListSignature: string = '';
  private listSource: LexiLazyDataSource<ProxyListRow> = new LexiLazyDataSource<ProxyListRow>();
  private listLayout: ProxyListLayout = new ProxyListLayout(2);
  private rowCache: ProxyRowCache = new ProxyRowCache();
  private listScroller: ListScroller = new ListScroller();
  private proxiesNavStack: NavPathStack = new NavPathStack();
  private lastStoreGroupId: string = '';
  private store: AppStateStore = AppStateStore.getInstance();

  aboutToAppear(): void {
    this.syncStateFromStore();
    BackNavigationCoordinator.register('proxies', (): boolean => {
      if (this.directoryOpen) {
        this.directoryOpen = false;
        return true;
      }
      if (this.detailsOpen) {
        this.detailsOpen = false;
        return true;
      }
      if (this.showChainPanel) {
        if (BackNavigationCoordinator.dispatch('chainModal')) {
          return true;
        }
        LexiMotion.disclose(this.getUIContext(), this.reduceMotion, (): void => {
          this.showChainPanel = false;
        });
        return true;
      }
      if (this.showAddNodePanel) {
        LexiMotion.disclose(this.getUIContext(), this.reduceMotion, (): void => {
          this.showAddNodePanel = false;
        });
        return true;
      }
      if (this.showStylePanel) {
        this.showStylePanel = false;
        return true;
      }
      if (this.showSearchBar) {
        LexiMotion.disclose(this.getUIContext(), this.reduceMotion, (): void => {
          this.showSearchBar = false;
          this.searchKeyword = '';
        });
        return true;
      }
      return false;
    });
  }

  aboutToDisappear(): void {
    this.rowCache.clear();
    BackNavigationCoordinator.unregister('proxies');
  }

  onExternalRevision(): void {
    if (!this.pageVisible && this.showStylePanel) {
      this.showStylePanel = false;
    }
    this.syncStateFromStore();
  }

  onSearchHotkeyTriggered(): void {
    if (this.proxySearchTrigger > 0) {
      if (this.useWorkspace()) {
        try {
          this.getUIContext().getFocusController().requestFocus('workspace-search-proxies');
        } catch (_err) {}
      } else {
        this.showSearchBar = true;
      }
    }
  }

  onQuickSearchApplied(): void {
    const token: string = this.quickSearchToken;
    if (token.length === 0 || token === this.lastHandledQuickSearch) {
      return;
    }
    this.lastHandledQuickSearch = token;
    const sep: number = token.lastIndexOf('@');
    const query: string = sep >= 0 ? token.substring(0, sep) : token;
    this.searchKeyword = query;
    if (!this.useWorkspace() && query.length > 0) {
      this.showSearchBar = true;
    }
  }

  private useWorkspace(): boolean {
    return WorkspaceLayout.useWorkspace(this.windowWidthVp, deviceInfo.deviceType);
  }

  private railWidth(): number {
    const wsWidth: number = WorkspaceLayout.railWidth(this.windowWidthVp, deviceInfo.deviceType);
    if (wsWidth > 0) {
      return wsWidth;
    }
    return ResponsiveLayout.isExpanded(this.windowWidthVp) ? 80 : 0;
  }

  private bodyWidth(): number {
    return WorkspaceLayout.bodyWidth(this.windowWidthVp, this.railWidth());
  }

  private workspaceHeaderHeight(): number {
    return WorkspaceLayout.headerHeight(this.useWorkspace(), this.titleButtonWidth);
  }

  private workspaceSidePadding(): number {
    return WorkspaceLayout.sidePadding(this.windowWidthVp, this.railWidth());
  }

  private workspaceHeaderRightPadding(): number {
    if (this.titleButtonWidth > 0) {
      return Math.max(16, this.workspaceSidePadding() - this.titleButtonWidth);
    }
    return this.workspaceSidePadding();
  }

  private nodeSearchPlaceholder(): string {
    const en: boolean = this.store.localeLang === 'en_US';
    const available: number = (this.bodyWidth() - this.titleButtonWidth) / Math.max(1, this.fontScale);
    if (available < 720) { return en ? 'Search…' : '搜索…'; }
    if (available < 920) { return en ? 'Search nodes…' : '搜索节点…'; }
    return en ? 'Search nodes or protocol…' : '搜索节点或协议…';
  }

  private proxiesSubtitle(): string {
    const _tick: number = this.localTick + this.revisionTick;
    if (_tick < 0) {
      return '';
    }
    const isEn: boolean = this.store.localeLang === 'en_US';
    const grp: ProxyGroupItem | null = this.getCurrentGroup();
    if (grp === null) {
      if (this.store.hasProfiles()) { return isEn ? 'No groups in this profile' : '当前配置没有代理组'; }
      return isEn ? 'Add a profile to manage proxy groups and nodes' : '添加配置后即可管理策略组与节点';
    }
    const groupCount: number = this.store.proxyGroups.length;
    const nodeCount: number = grp.nodeNames.length;
    const activeNode: string = this.selectedNodeNameState || grp.selectedName;
    return isEn
      ? `${groupCount} groups · ${nodeCount} nodes · ${activeNode}`
      : `${groupCount} 个策略组 · ${nodeCount} 个节点 · 当前：${activeNode}`;
  }

  private async pickFastestInCurrentGroup(): Promise<void> {
    const grp: ProxyGroupItem | null = this.getCurrentGroup();
    if (!grp || this.store.routeBusy) { return; }
    let allowed: Set<string> | undefined = undefined;
    if (this.hasNodeFilter()) {
      const en: boolean = this.store.localeLang === 'en_US';
      const filtered: string[] = this.getFilteredNodesForGroup(grp).map((node: ProxyNodeItem): string => node.name);
      const choice: number = await PresentationStyle.pickAction(
        this.getUIContext(), this.palette,
        en ? 'Choose fastest node' : '选择最快节点',
        en ? 'Choose the lowest measured delay' : '选择已测速节点中延迟最低的一项',
        [
          (en ? 'Filtered results · ' : '筛选结果 · ') + filtered.length,
          (en ? 'Whole group · ' : '整个策略组 · ') + grp.nodeNames.length
        ],
        en, this.windowWidthVp
      );
      if (choice === 0) { allowed = new Set<string>(filtered); }
      else if (choice !== 1) { return; }
      if (this.getCurrentGroup() !== grp) { return; }
    }
    const res: LexiFastestNodeResult = await this.store.selectFastestNodeInGroupAsync(grp.id, allowed);
    try {
      this.getUIContext().getPromptAction().showToast({ message: res.message, duration: 1800 });
    } catch (_err) {}
  }

  private availableProtocols(group: ProxyGroupItem | null): string[] {
    if (group === null) { return []; }
    const set: Set<string> = new Set<string>();
    for (let i: number = 0; i < group.nodeNames.length; i++) {
      const node: ProxyNodeItem | null = this.store.getNodeByName(group.nodeNames[i]);
      if (node !== null && node.protocol.length > 0) {
        set.add(node.protocol);
      }
    }
    return ['ALL'].concat(Array.from(set).sort());
  }

  private availableRegions(group: ProxyGroupItem | null): string[] {
    if (group === null) { return []; }
    const set: Set<string> = new Set<string>();
    for (let i: number = 0; i < group.nodeNames.length; i++) {
      const node: ProxyNodeItem | null = this.store.getNodeByName(group.nodeNames[i]);
      if (node !== null && node.regionCode.length > 0 && node.regionCode !== 'GL') {
        set.add(node.regionCode);
      }
    }
    return ['ALL'].concat(Array.from(set).sort());
  }

  onChainPanelStateChange(): void {
    if (this.showChainPanel) {
      this.showStylePanel = false;
      this.showAddNodePanel = false;
      this.chainNotice = '';
      this.chainNoticeIsWarning = false;
      const grp: ProxyGroupItem | null = this.getCurrentGroup();
      if (grp && grp.groupType === 'Selector' && !grp.hidden &&
        this.store.outboundMode === 'rule' && this.store.getProxyChainDraft().nodeNames.length === 0 &&
        this.store.getProxyChainDraft().targetGroup !== grp.name) {
        this.store.setProxyChainGroup(grp.name);
      }
    }
    this.refreshProxyRows();
  }

  private displayedChainNames(): string[] {
    if (this.localTick + this.revisionTick < 0) { return []; }
    if (this.showChainPanel) {
      return this.store.getProxyChainDraft().nodeNames;
    }
    return this.store.getConnectedChainNames();
  }

  private currentChainSignature(): string {
    return (this.showChainPanel ? '1|' : '0|') + (this.store.chainConnected ? '1|' : '0|') +
      this.displayedChainNames().join('\n');
  }

  private chainRoleOf(nodeName: string): string {
    const names: string[] = this.displayedChainNames();
    const idx: number = names.indexOf(nodeName);
    if (idx < 0) { return ''; }
    const en: boolean = this.store.localeLang === 'en_US';
    if (idx === 0) { return en ? 'Entry' : '入口'; }
    if (names.length > 1 && idx === names.length - 1) { return en ? 'Exit' : '出口'; }
    return en ? `Hop ${idx + 1}` : `第${idx + 1}跳`;
  }

  private chainRoleToneOf(nodeName: string): 'none' | 'entry' | 'hop' | 'exit' {
    const names: string[] = this.displayedChainNames();
    const idx: number = names.indexOf(nodeName);
    if (idx < 0) { return 'none'; }
    if (idx === 0) { return 'entry'; }
    if (names.length > 1 && idx === names.length - 1) { return 'exit'; }
    return 'hop';
  }

  private isChainEligibleNode(nodeName: string): boolean {
    if (nodeName === 'DIRECT' || nodeName === 'REJECT') { return false; }
    return this.store.getNodeByName(nodeName) !== null;
  }

  private refreshGroupChips(): void {
    // A selection only updates the two visible chips. Replacing the list would
    // interrupt their feedback and lose the horizontal scroll position.
    if (this.chipGroups === this.store.proxyGroups && this.chipLanguage === this.store.localeLang) { return; }
    this.chipGroups = this.store.proxyGroups;
    this.chipLanguage = this.store.localeLang;
    this.groupSource.replaceAll(this.store.proxyGroups);
  }

  private refreshProxyRows(): void {
    if (this.directoryOpen || !this.pageVisible) { return; }
    const grp: ProxyGroupItem | null = this.getCurrentGroup();
    if (grp === null) {
      this.rowCache.clear();
      this.tabNodesCount = 0;
      this.listSource.replaceAll([], 'empty');
      this.listLayout = new ProxyListLayout(2);
      return;
    }
    const nextChainSig: string = this.currentChainSignature();
    const chainChanged: boolean = nextChainSig !== this.chainListSignature;
    if (chainChanged) {
      this.chainListSignature = nextChainSig;
    }
    // Use virtual rows for both styles. An unconstrained Grid can measure
    // thousands of individual cards to jump from the first to the last node.
    const rows: ProxyRows | null = this.rowCache.update({
      current: grp, groups: this.store.proxyGroups, nodes: this.store.proxyNodes, favorites: this.store.favoriteNodeNames,
      filter: this.currentFilter(), sort: this.store.proxiesSortKind, columns: this.listColumns(), tab: this.isTabViewStyle(),
      expanded: this.expandedGroupIds, delays: this.store.nodeDelayRevision, size: this.store.proxyCardSize,
      language: this.store.localeLang
    }, (name: string): ProxyNodeItem | null => this.store.getNodeByName(name));
    if (!rows) {
      if (chainChanged) {
        this.listSource.replaceVirtual(this.listLayout.length, (index: number): ProxyListRow => this.listLayout.row(index));
      }
      return;
    }
    this.tabNodesCount = rows.tabCount;
    this.listLayout = rows.layout;
    this.listSource.replaceVirtual(rows.layout.length, (index: number): ProxyListRow => rows.layout.row(index));
  }

  private syncStateFromStore(): void {
    if (!this.pageVisible) { return; }
    const newProfile: boolean = this.profileAtSync !== this.store.currentProfileId;
    if (newProfile) {
      this.profileAtSync = this.store.currentProfileId;
      this.keepCollapsed = false;
      this.expandedGroupIds = [];
    }
    const validIds: Set<string> = new Set<string>(this.store.proxyGroups.map((g: ProxyGroupItem): string => g.id));
    const prunedExpanded: string[] = this.expandedGroupIds.filter((id: string): boolean => validIds.has(id));

    const storeChangedGroup: boolean = this.store.currentGroupId !== this.lastStoreGroupId;
    this.lastStoreGroupId = this.store.currentGroupId;

    let targetId: string = storeChangedGroup ? this.store.currentGroupId : this.selectedGroupIdState;
    if (targetId.length === 0 || !validIds.has(targetId)) {
      targetId = this.store.currentGroupId;
    }
    let grp: ProxyGroupItem | null = targetId.length > 0 ? this.store.getGroupById(targetId) : null;
    if (grp === null && this.store.proxyGroups.length > 0) {
      grp = this.store.proxyGroups[0];
    }

    if (grp !== null) {
      this.selectedGroupIdState = grp.id;
      this.selectedNodeNameState = grp.selectedName;
      if (this.store.currentGroupId !== grp.id) {
        this.store.currentGroupId = grp.id;
        this.lastStoreGroupId = grp.id;
      }
      if (prunedExpanded.length === 0 && !this.keepCollapsed) {
        this.expandedGroupIds = [grp.id];
      } else if (storeChangedGroup && !prunedExpanded.includes(grp.id)) {
        const nextExpanded: string[] = prunedExpanded.slice();
        nextExpanded.push(grp.id);
        this.expandedGroupIds = nextExpanded;
      } else {
        this.expandedGroupIds = prunedExpanded;
      }
    } else {
      this.detailsOpen = false;
      this.inspectedNodeName = '';
      this.selectedGroupIdState = '';
      this.selectedNodeNameState = '';
      this.expandedGroupIds = [];
    }
    this.localTick += 1;
    this.refreshGroupChips();
    this.refreshProxyRows();
  }

  private hasActiveGroups(): boolean {
    const _tick: number = this.localTick + this.revisionTick + this.selectedGroupIdState.length + this.selectedNodeNameState.length;
    return _tick >= 0 && this.store.proxyGroups.length > 0 && this.getCurrentGroup() !== null;
  }

  private getCurrentGroup(): ProxyGroupItem | null {
    const _tick: number = this.localTick + this.revisionTick + this.selectedNodeNameState.length;
    if (_tick < 0) {
      return null;
    }
    const targetId: string = this.selectedGroupIdState.length > 0 ? this.selectedGroupIdState : this.store.currentGroupId;
    const found: ProxyGroupItem | null = targetId.length > 0 ? this.store.getGroupById(targetId) : null;
    if (found !== null) {
      return found;
    }
    return this.store.proxyGroups.length > 0 ? this.store.proxyGroups[0] : null;
  }

  private groupKind(type: string): string {
    const english: boolean = this.store.localeLang === 'en_US';
    if (type === 'Selector') { return english ? 'Manual' : '手动'; }
    if (type === 'URLTest') { return english ? 'Auto' : '自动测速'; }
    if (type === 'Fallback') { return english ? 'Fallback' : '故障转移'; }
    if (type === 'LoadBalance') { return english ? 'Load balance' : '负载均衡'; }
    return type;
  }

  private currentGroupLabel(): string {
    const group: ProxyGroupItem | null = this.getCurrentGroup();
    return group === null ? '' : `${group.name} (${this.groupKind(group.groupType)})`;
  }

  private activeProgress(): DelayProgress | null {
    const group: ProxyGroupItem | null = this.getCurrentGroup();
    return group ? this.store.getGroupDelayProgress(group.id) : null;
  }

  private hasNodeFilter(): boolean {
    const tick: number = this.localTick;
    return tick >= 0 && ProxyCatalog.filtered(this.currentFilter());
  }

  private testFiltered(): void {
    const group: ProxyGroupItem | null = this.getCurrentGroup();
    if (!group || group.isTestingGroup) { return; }
    const names: string[] = this.getFilteredNodesForGroup(group).map((node: ProxyNodeItem): string => node.name);
    this.store.testGroupDelays(group.id, names);
  }

  private isTabViewStyle(): boolean {
    const _tick: number = this.localTick + this.revisionTick;
    return _tick >= 0 && this.store.proxiesViewStyle === 'tab';
  }

  private getNodeDelay(node: ProxyNodeItem): number {
    const _tick: number = this.localTick + this.revisionTick;
    const fresh: ProxyNodeItem | null = this.store.getNodeByName(node.name);
    return _tick >= 0 && fresh !== null ? fresh.delayMs : node.delayMs;
  }

  private getNodeIsTesting(node: ProxyNodeItem): boolean {
    const _tick: number = this.localTick + this.revisionTick;
    const fresh: ProxyNodeItem | null = this.store.getNodeByName(node.name);
    return _tick >= 0 && fresh !== null ? fresh.isTesting : node.isTesting;
  }

  private async handleSelectNode(group: ProxyGroupItem, nodeName: string): Promise<void> {
    const viewed: string = this.selectedGroupIdState;
    const error: string = await this.store.selectProxyInGroup(group.id, nodeName);
    if (error) {
      try {
        this.getUIContext().getPromptAction().showToast({ message: error, duration: 2500 });
      } catch (e) {
        // ignore
      }
      return;
    }
    if (viewed === this.selectedGroupIdState && this.store.getGroupById(group.id)?.selectedName === nodeName) {
      this.store.selectCurrentGroup(group.id);
    }
    try {
      this.getUIContext().getPromptAction().showToast({
        message: `${group.name} → ${nodeName}`,
        duration: 1200
      });
    } catch (e) {
      // ignore
    }
  }

  private async handleImportQuickNodes(entries: ClashProxyEntry[], insertPosition: 'prepend' | 'append',
    group: string): Promise<string> {
    const en: boolean = this.store.localeLang === 'en_US';
    const result: NodeEditReceipt = await this.store.importNodesToProfileAsync(
      this.store.currentProfileId, insertPosition, entries, false, group);
    if (result.error) { return result.error; }
    this.showAddNodePanel = false;
    this.syncStateFromStore();
    try {
      const label: string = insertPosition === 'prepend' ? (en ? 'Prepended ' : '已前置添加 ') :
        (en ? 'Appended ' : '已后置添加 ');
      this.getUIContext().getPromptAction().showToast({
        message: label + result.added.length + (en ? ' nodes' : ' 个节点') + (group ? ' · ' + group : ''), duration: 1800
      });
    } catch (_toastErr) { /* Import has completed. */ }
    return '';
  }

  private toggleChainComposer(): void {
    if (!this.showChainPanel && !this.store.chainWarningAcknowledged) {
      this.store.setChainWarningAcknowledged(true);
    }
    LexiMotion.disclose(this.getUIContext(), this.reduceMotion, (): void => {
      this.showChainPanel = !this.showChainPanel;
    });
  }

  private async handleToggleChainNode(group: ProxyGroupItem | null, nodeName: string): Promise<void> {
    const en: boolean = this.store.localeLang === 'en_US';
    const currentNames: string[] = this.store.getProxyChainDraft().nodeNames;
    if (currentNames.includes(nodeName)) {
      this.store.removeProxyChainNode(nodeName);
      this.chainNotice = '';
      this.chainNoticeIsWarning = false;
      this.localTick += 1;
      this.refreshProxyRows();
      return;
    }
    if (!this.isChainEligibleNode(nodeName)) {
      this.chainNotice = en ? 'DIRECT, REJECT or nested groups cannot be added to a chain.' :
        'DIRECT、REJECT 或嵌套策略组不能加入代理链。';
      this.chainNoticeIsWarning = true;
      return;
    }
    if (this.store.outboundMode === 'direct') {
      const targetMode: 'rule' | 'global' = group && group.groupType === 'Selector' && !group.hidden ? 'rule' : 'global';
      const switched: string = await this.store.setOutboundMode(targetMode);
      if (switched) {
        this.chainNotice = switched;
        this.chainNoticeIsWarning = true;
        return;
      }
    }
    if (this.store.outboundMode === 'rule') {
      if (currentNames.length === 0 && group && group.groupType === 'Selector' && !group.hidden &&
        this.store.getProxyChainDraft().targetGroup !== group.name) {
        const groupErr: string = this.store.setProxyChainGroup(group.name);
        if (groupErr) {
          this.chainNotice = groupErr;
          this.chainNoticeIsWarning = true;
          return;
        }
      }
      const inTargetGroup: boolean = this.store.getChainCandidates().some(
        (candidate: ProxyNodeItem): boolean => candidate.name === nodeName
      );
      if (!inTargetGroup) {
        const targetGroup: string = this.store.getProxyChainDraft().targetGroup;
        this.getUIContext().showAlertDialog(PresentationStyle.choice(this.palette, 'normal', {
          title: en ? 'Switch to Global?' : '切换至全局模式？',
          message: nodeName + '\n' + (en
            ? `This node is outside "${targetGroup}". Global mode allows chaining nodes across groups and disconnects any active chain.`
            : `此节点不在策略组「${targetGroup}」内。切换至全局模式即可跨组串联节点，并断开已连接的代理链。`),
          primaryButton: { value: en ? 'Cancel' : '取消', action: (): void => {} },
          secondaryButton: {
            value: en ? 'Switch and add' : '切换并添加',
            action: async (): Promise<void> => {
              const modeErr: string = await this.store.setOutboundMode('global');
              const addErr: string = modeErr || this.store.addProxyChainNode(nodeName);
              this.chainNotice = addErr || (en ? 'Switched to Global and added · ' : '已切至全局并添加 · ') + nodeName;
              this.chainNoticeIsWarning = addErr.length > 0;
              this.localTick += 1;
              this.refreshProxyRows();
            }
          }
        }));
        return;
      }
    }
    const err: string = this.store.addProxyChainNode(nodeName);
    this.chainNotice = err;
    this.chainNoticeIsWarning = err.length > 0;
    this.localTick += 1;
    this.refreshProxyRows();
  }

  private async disconnectActiveChainFromBanner(): Promise<void> {
    if (this.store.isChainConnecting || !this.store.chainConnected) { return; }
    const err: string = await this.store.disconnectProxyChainAsync();
    if (err.length > 0) {
      try {
        this.getUIContext().getPromptAction().showToast({ message: err, duration: 2200 });
      } catch (_toastErr) {}
    }
    this.localTick += 1;
    this.refreshProxyRows();
  }

  private currentFilter(): ProxyFilter {
    return {
      keyword: this.searchKeyword, onlyFavorites: this.onlyFavorites, protocol: this.protocolFilter,
      region: this.regionFilter, hideTimeout: this.store.hideTimeoutProxies
    };
  }

  private catalog(): ProxyCatalog {
    return new ProxyCatalog(this.currentFilter(), this.store.favoriteNodeNames,
      (name: string): ProxyNodeItem | null => this.store.getNodeByName(name));
  }

  private getFilteredNodesForGroup(group: ProxyGroupItem): ProxyNodeItem[] {
    return this.catalog().members(this.store.getGroupById(group.id) ?? group, this.store.proxiesSortKind);
  }

  private listColumns(): number {
    const factor: number = Math.max(1, this.fontScale);
    if (this.useWorkspace()) {
      return WorkspaceLayout.proxyColumns(this.bodyWidth() / factor, this.store.proxyCardSize === 'min');
    }
    return ResponsiveLayout.proxyColumnsTemplate(this.windowWidthVp / factor).split(' ').length;
  }

  private toggleGroupExpand(groupId: string): void {
    const idx: number = this.expandedGroupIds.indexOf(groupId);
    if (idx >= 0) {
      const next: string[] = [];
      for (let i = 0; i < this.expandedGroupIds.length; i++) {
        if (this.expandedGroupIds[i] !== groupId) {
          next.push(this.expandedGroupIds[i]);
        }
      }
      this.expandedGroupIds = next;
    } else {
      const nextAdd: string[] = this.expandedGroupIds.slice();
      nextAdd.push(groupId);
      this.expandedGroupIds = nextAdd;
    }
    this.keepCollapsed = this.expandedGroupIds.length === 0;
    this.refreshProxyRows();
  }

  private goToGroup(id: string, filter: ProxyFilter): void {
    if (!this.store.getGroupById(id)) { this.directoryOpen = false; return; }
    this.searchKeyword = filter.keyword;
    this.onlyFavorites = filter.onlyFavorites;
    this.protocolFilter = filter.protocol;
    this.regionFilter = filter.region;
    if (filter.keyword && !this.useWorkspace()) { this.showSearchBar = true; }
    this.keepCollapsed = false;
    if (!this.expandedGroupIds.includes(id)) { this.expandedGroupIds = this.expandedGroupIds.concat([id]); }
    this.store.selectCurrentGroup(id);
    this.targetAfterSearch = id;
    this.directoryOpen = false;
  }

  private finishDirectory(): void {
    const id: string = this.targetAfterSearch;
    this.targetAfterSearch = '';
    this.syncStateFromStore();
    if (!id || !this.pageVisible || this.store.currentGroupId !== id) { return; }
    try {
      if (this.isTabViewStyle()) {
        const index: number = this.store.proxyGroups.findIndex((group: ProxyGroupItem): boolean => group.id === id);
        if (index >= 0) { this.groupScroller.scrollToIndex(index, false, ScrollAlign.CENTER); }
        if (this.tabNodesCount) { this.listScroller.scrollEdge(Edge.Top); }
      } else {
        const header: number = this.listLayout.indexOf(id);
        if (header >= 0) { this.listScroller.scrollToIndex(header, false, ScrollAlign.START); }
      }
    } catch (_unmounted) { /* The target tab may have been closed with the sheet. */ }
  }

  @Builder
  directorySheet() {
    ProxyGroupDirectory({
      palette: this.palette, english: this.store.localeLang === 'en_US', initialFilter: this.currentFilter(),
      onOpen: (id: string, filter: ProxyFilter): void => { this.goToGroup(id, filter); },
      onClose: (): void => { this.directoryOpen = false; }
    })
  }

  @Builder
  directoryButton() {
    Button() {
      Row({ space: 5 }) {
        SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(14).fontColor([this.palette.onSurfaceVariant])
        if (this.windowWidthVp >= 286 * this.fontScale || !this.isTabViewStyle()) {
          Text(this.store.localeLang === 'en_US' ? 'Groups' : '查找组').fontSize(TypeScale.CAPTION)
            .fontWeight(FontWeight.Medium).fontColor(this.palette.onSurface)
        }
      }
    }.height(38).padding({ left: 12, right: 12 }).backgroundColor(this.palette.card)
      .border({ width: 0.5, color: this.palette.cardBorder })
      .borderRadius(19)
      .responseRegion({ x: 0, y: -3, width: '100%', height: 44 })
      .accessibilityText(this.store.localeLang === 'en_US' ? 'Find a group' : '查找组')
      .accessibilityDescription(this.store.localeLang === 'en_US' ? 'Search across groups' : '跨组查找节点与策略组')
      .clickEffect(LexiMotion.press(this.reduceMotion, 'row'))
      .onClick((): void => {
        try { this.getUIContext().getFocusController().clearFocus(); } catch (_error) {}
        this.directoryOpen = true;
      })
  }

  private locateChoice(): void {
    const group: ProxyGroupItem | null = this.getCurrentGroup();
    if (!group || !group.selectedName || !group.nodeNames.includes(group.selectedName)) { return; }
    const name: string = group.selectedName;
    try { this.getUIContext().getFocusController().clearFocus(); } catch (_error) {}
    try {
      if (!this.isTabViewStyle() && !this.expandedGroupIds.includes(group.id)) {
        this.keepCollapsed = false;
        this.expandedGroupIds = this.expandedGroupIds.concat([group.id]);
        this.refreshProxyRows();
      }
      const index: number = this.listLayout.memberRow(group.id, name);
      if (index >= 0) {
        this.listScroller.scrollToIndex(index, false, ScrollAlign.CENTER);
        return;
      }
    } catch (_unmounted) { return; }
    // Keep the user's filters and the global timeout preference unchanged.
    this.inspectNode(name, group.id, true);
  }

  @Builder
  locateButton() {
    Button({ type: ButtonType.Circle }) {
      SymbolGlyph($r('sys.symbol.scope')).fontSize(17).fontColor([this.palette.onSurfaceVariant])
    }.width(38).height(38).padding(0).backgroundColor(this.palette.card)
      .border({ width: 0.5, color: this.palette.cardBorder })
      .responseRegion({ x: -3, y: -3, width: 44, height: 44 })
      .enabled(this.selectedNodeNameState.length > 0)
      .accessibilityText(this.store.localeLang === 'en_US' ? 'Locate selected node' : '定位当前组的选中节点')
      .accessibilityDescription(this.currentGroupLabel() + ' · ' + this.selectedNodeNameState)
      .clickEffect(LexiMotion.press(this.reduceMotion || this.selectedNodeNameState.length === 0))
      .onClick((): void => { this.locateChoice(); })
  }

  @Builder
  groupBar() {
    Row({ space: 8 }) {
      if (this.localTick >= 0 && this.store.proxyGroups.length > 1) {
        this.directoryButton()
      }
      if (this.isTabViewStyle()) {
        List({ space: 8, scroller: this.groupScroller }) {
          LazyForEach(this.groupSource, (grp: ProxyGroupItem, index: number) => {
            ListItem() {
              ProxyGroupChipItem({
                groupId: grp.id, groupName: grp.name, groupType: this.groupKind(grp.groupType),
                isSelected: this.selectedGroupIdState === grp.id, palette: this.palette,
                onSelectGroup: (id: string): void => {
                  this.store.selectCurrentGroup(id);
                  this.groupScroller.scrollToIndex(index, !this.reduceMotion, ScrollAlign.AUTO);
                }
              })
            }
          }, (grp: ProxyGroupItem): string => JSON.stringify([grp.id, grp.name, grp.groupType, this.store.localeLang]))
        }.height(Math.max(44, 18 * this.fontScale + 16)).layoutWeight(1)
          .listDirection(Axis.Horizontal).alignListItem(ListItemAlign.Center).scrollBar(BarState.Off)
          .cachedCount(3)
      } else {
        if (this.windowWidthVp >= 380 * this.fontScale) {
          Text(this.currentGroupLabel()).fontColor(this.palette.onSurfaceVariant)
            .fontSize(TypeScale.CAPTION).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        } else {
          Blank()
        }
        Button(this.expandedGroupIds.length ? (this.store.localeLang === 'en_US' ? 'Collapse all' : '全部收起') :
          (this.store.localeLang === 'en_US' ? 'Expand current' : '展开当前组'))
          .constraintSize({ minHeight: 36 }).fontSize(TypeScale.CAPTION).padding({ left: 10, right: 10 })
          .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => {
            this.keepCollapsed = this.expandedGroupIds.length > 0;
            this.expandedGroupIds = this.keepCollapsed ? [] : [this.selectedGroupIdState];
            this.refreshProxyRows();
            const index: number = this.listLayout.indexOf(this.selectedGroupIdState);
            if (index >= 0) {
              try { this.listScroller.scrollToIndex(index, false, ScrollAlign.START); } catch (_unmounted) {}
            }
          })
      }
      this.locateButton()
    }.width('100%')
      .constraintSize({ minHeight: 44, maxWidth: this.useWorkspace() ? WORKSPACE_MAX_WIDTH : '100%' })
      .padding({
        left: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : 18,
        right: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : 18
      })
  }

  private listKey(row: ProxyListRow): string {
    const keys: string[] = [row.groupId, row.groupName, row.groupType, row.icon, row.selected,
      String(row.offset), String(row.expanded), String(row.count), this.store.proxyCardSize,
      this.store.localeLang, String(this.listColumns()), String(this.showChainPanel), String(this.store.chainConnected)];
    for (const node of row.nodes) {
      keys.push(node.id, node.name, node.protocol, node.regionCode, String(node.delayMs),
        String(node.isTesting), String(this.store.isNodeFavorite(node.name)), this.chainRoleOf(node.name));
    }
    return JSON.stringify(keys);
  }

  @Builder
  nodeCard(node: ProxyNodeItem, groupId: string, selected: string) {
    ProxyNodeCardItem({
      nodeName: node.name,
      english: this.store.localeLang === 'en_US',
      nodeProtocol: node.protocol,
      nodeRegion: node.regionCode,
      nodeDelayMs: this.getNodeDelay(node),
      nodeIsTesting: this.getNodeIsTesting(node),
      isSelected: selected === node.name,
      isFavorite: this.store.isNodeFavorite(node.name),
      isCompactCard: this.store.proxyCardSize === 'min',
      chainEditing: this.showChainPanel,
      chainRole: this.chainRoleOf(node.name),
      chainRoleTone: this.chainRoleToneOf(node.name),
      chainEligible: this.isChainEligibleNode(node.name),
      palette: this.palette,
      onSelectNode: (target: string): void => {
        const group: ProxyGroupItem | null = this.store.getGroupById(groupId);
        if (this.showChainPanel) {
          this.handleToggleChainNode(group, target);
        } else if (group && group.nodeNames.includes(target)) {
          this.handleSelectNode(group, target);
        }
      },
      onTestNodeDelay: (target: string): void => { this.store.testSingleNodeDelay(target); },
      onToggleFavorite: (target: string): void => { this.store.toggleFavoriteNode(target); },
      onInspectNode: (target: string): void => { this.inspectNode(target, groupId); }
    })
  }

  @Builder
  groupStrip(row: ProxyListRow) {
    if (row.offset < 0) {
      ProxyGroupListHeader({
        groupId: row.groupId, groupName: row.groupName, groupType: this.groupKind(row.groupType), iconText: row.icon,
        selectedNodeName: row.selected, isExpanded: row.expanded, count: row.count, palette: this.palette,
        onToggleExpand: (id: string): void => { this.toggleGroupExpand(id); }
      })
    } else if (!row.nodes.length) {
      Text(this.store.localeLang === 'en_US' ? 'No matching nodes' : '没有匹配的节点')
        .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
        .width('100%').textAlign(TextAlign.Center).padding({ top: 14, bottom: 14 })
    } else {
      Row({ space: this.useWorkspace() ? 12 : 10 }) {
        ForEach([0, 1, 2, 3].slice(0, this.listColumns()), (index: number) => {
          Column() {
            if (index < row.nodes.length) {
              this.nodeCard(row.nodes[index], row.groupId, row.selected)
            }
          }.layoutWeight(1)
        }, (index: number): string => String(index))
      }.width('100%').alignItems(VerticalAlign.Top)
    }
  }

  @Builder
  proxyRows() {
    List({ scroller: this.listScroller, space: this.useWorkspace() ? 12 : 10 }) {
      LazyForEach(this.listSource, (row: ProxyListRow) => {
        ListItem() {
          this.groupStrip(row)
        }
      }, (row: ProxyListRow): string => this.listKey(row))
    }
    .cachedCount(5)
    .width('100%')
    .constraintSize({ maxWidth: this.useWorkspace() ? WORKSPACE_MAX_WIDTH : '100%' })
    .layoutWeight(1)
    .scrollBar(this.useWorkspace() ? BarState.Auto : BarState.Off)
    .padding({
      left: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : ResponsiveLayout.horizontalPadding(this.windowWidthVp),
      right: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : ResponsiveLayout.horizontalPadding(this.windowWidthVp)
    })
    .contentEndOffset(this.railWidth() > 0 ? 32 + this.bottomInset :
      ResponsiveLayout.bottomContentPadding(this.windowWidthVp, this.bottomInset))
  }

  @Builder
  mainHeader() {
    if (this.useWorkspace()) {
      Row({ space: 10 }) {
        Column({ space: 4 }) {
          Text(I18n.t('proxies', this.store.localeLang))
            .fontSize(TypeScale.PAGE)
            .fontWeight(FontWeight.Bold)
            .letterSpacing(TypeScale.TRACKING_DISPLAY)
            .fontColor(this.palette.onSurface)
            .maxLines(1)
          Text(this.proxiesSubtitle())
            .fontSize(TypeScale.SUB)
            .fontColor(this.palette.onSurfaceVariant)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.hasActiveGroups() || this.store.profiles.length > 0) {
          Row() {
            SymbolGlyph($r('sys.symbol.magnifyingglass'))
              .fontSize(16)
              .fontColor([this.palette.onSurfaceVariant])
              .margin({ left: 14, right: 8 })
            TextInput({
              placeholder: this.nodeSearchPlaceholder(),
              text: this.searchKeyword
            })
              .id('workspace-search-proxies')
              .enableKeyboardOnFocus(false)
              .layoutWeight(1)
              .height(40)
              .fontSize(TypeScale.SUB)
              .padding({ left: 0, right: 8 })
              .fontColor(this.palette.onSurface)
              .placeholderColor(this.palette.onSurfaceVariant)
              .backgroundColor(Color.Transparent)
              .cancelButton({ style: CancelButtonStyle.INPUT })
              .onChange((val: string): void => {
                this.searchKeyword = val;
              })
          }
          .width(Math.min(260, Math.max(140, Math.floor((this.bodyWidth() - this.titleButtonWidth) * 0.27))))
          .height(40)
          .borderRadius(20)
          .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, false))
          .systemMaterial(ImmersiveTitleStyle.searchMaterial(this.palette, this.liquidGlassEnabled))

          Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
            Row({ space: 6 }) {
              Stack({ alignContent: Alignment.TopEnd }) {
                SymbolGlyph($r('sys.symbol.link'))
                  .fontSize(15)
                  .fontColor([this.localTick >= 0 && this.store.chainConnected
                    ? this.palette.ok
                    : (this.showChainPanel ? this.palette.primaryText : ImmersiveTitleStyle.iconForeground(this.palette, this.liquidGlassEnabled, false))])
                if (this.localTick >= 0 && this.store.chainConnected) {
                  Column()
                    .width(6).height(6).borderRadius(3)
                    .backgroundColor(this.palette.ok)
                    .offset({ x: 3, y: -2 })
                }
              }
              Text(this.store.localeLang === 'en_US' ? 'Chain' : '链式')
                .fontSize(TypeScale.SUB)
                .fontWeight(this.showChainPanel || (this.localTick >= 0 && this.store.chainConnected) ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.localTick >= 0 && this.store.chainConnected
                  ? this.palette.ok
                  : (this.showChainPanel ? this.palette.primaryText : ImmersiveTitleStyle.foreground(this.palette, this.liquidGlassEnabled, false)))
            }
            .padding({ left: 13, right: 14 })
          }
            .id('open-proxy-chain-workspace')
            .height(40)
            .borderRadius(20)
            .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, false))
            .systemMaterial(ImmersiveTitleStyle.material(this.palette, this.liquidGlassEnabled, false, this.reduceMotion))
            .accessibilitySelected(this.showChainPanel)
            .hoverEffect(HoverEffect.Highlight)
            .clickEffect(ImmersiveTitleStyle.pressEffect(this.liquidGlassEnabled, this.reduceMotion))
            .onClick((): void => { this.toggleChainComposer(); })

          Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(16)
              .fontColor([ImmersiveTitleStyle.iconForeground(
                this.palette, this.liquidGlassEnabled, this.showAddNodePanel
              )])
          }
          .width(40)
          .height(40)
          .padding(0)
          .backgroundColor(ImmersiveTitleStyle.background(
            this.palette, this.liquidGlassEnabled, this.showAddNodePanel
          ))
          .systemMaterial(ImmersiveTitleStyle.material(
            this.palette, this.liquidGlassEnabled, this.showAddNodePanel, this.reduceMotion
          ))
          .hoverEffect(HoverEffect.Highlight)
          .accessibilityText(this.store.localeLang === 'en_US' ? 'Import nodes' : '导入节点')
          .clickEffect(ImmersiveTitleStyle.pressEffect(this.liquidGlassEnabled, this.reduceMotion, 'icon'))
          .onClick((): void => {
            LexiMotion.disclose(this.getUIContext(), this.reduceMotion, (): void => {
              this.showAddNodePanel = !this.showAddNodePanel;
              this.showStylePanel = false;
            });
          })

          Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
            SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
              .fontSize(16)
              .fontColor([ImmersiveTitleStyle.iconForeground(
                this.palette, this.liquidGlassEnabled, this.showStylePanel
              )])
          }
          .width(40)
          .height(40)
          .padding(0)
          .backgroundColor(ImmersiveTitleStyle.background(
            this.palette, this.liquidGlassEnabled, this.showStylePanel
          ))
          .systemMaterial(ImmersiveTitleStyle.material(
            this.palette, this.liquidGlassEnabled, this.showStylePanel, this.reduceMotion
          ))
          .hoverEffect(HoverEffect.Highlight)
          .accessibilitySelected(this.showStylePanel)
          .accessibilityText(this.store.localeLang === 'en_US' ? 'Filter and view options' : '筛选与视图选项')
          .clickEffect(ImmersiveTitleStyle.pressEffect(this.liquidGlassEnabled, this.reduceMotion, 'icon'))
          .bindPopup(this.showStylePanel, this.stylePopoverOptions())
          .onClick((): void => {
            this.showStylePanel = !this.showStylePanel;
            if (this.showStylePanel && this.showAddNodePanel) {
              LexiMotion.disclose(this.getUIContext(), this.reduceMotion, (): void => {
                this.showAddNodePanel = false;
              });
            }
          })

          if (this.getCurrentGroup() !== null) {
            Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
              Row({ space: 6 }) {
                SymbolGlyph(this.getCurrentGroup()?.isTestingGroup ? $r('sys.symbol.xmark') : $r('sys.symbol.bolt_fill'))
                  .fontSize(15)
                  .fontColor([ImmersiveTitleStyle.iconForeground(this.palette, this.liquidGlassEnabled, true)])
                Text(this.getCurrentGroup()?.isTestingGroup
                  ? (this.store.localeLang === 'en_US' ? 'Cancel' : '取消')
                  : (this.store.localeLang === 'en_US' ? 'Test Delay' : '测速'))
                  .fontSize(TypeScale.SUB)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(ImmersiveTitleStyle.foreground(this.palette, this.liquidGlassEnabled, true))
              }
              .padding({ left: 15, right: 15 })
            }
            .height(40)
            .borderRadius(20)
            .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, true))
            .systemMaterial(ImmersiveTitleStyle.material(
              this.palette, this.liquidGlassEnabled, true, this.reduceMotion
            ))
            .hoverEffect(HoverEffect.Highlight)
            .clickEffect(ImmersiveTitleStyle.pressEffect(this.liquidGlassEnabled, this.reduceMotion))
            .onClick((): void => {
              const grp: ProxyGroupItem | null = this.getCurrentGroup();
              if (grp !== null) {
                if (grp.isTestingGroup) { this.store.cancelGroupDelays(grp.id); }
                else { this.store.testGroupDelays(grp.id); }
              }
            })
          }
        }
      }
      .width('100%')
      .height('100%')
      .padding({
        left: this.workspaceSidePadding(),
        right: this.workspaceHeaderRightPadding()
      })
      .alignItems(VerticalAlign.Center)
    } else {
      Row({ space: this.windowWidthVp < 360 ? 6 : 8 }) {
        Text(I18n.t('proxies', this.store.localeLang))
          .fontSize(TypeScale.PAGE).maxFontScale(this.windowWidthVp < 360 ? 1 : 1.3)
          .minFontSize(TypeScale.HEADLINE).maxFontSize(TypeScale.PAGE).maxLines(1)
          .fontWeight(FontWeight.Bold)
          .letterSpacing(TypeScale.TRACKING_DISPLAY)
          .fontColor(this.palette.onSurface)
          .layoutWeight(1)

        if (this.hasActiveGroups() || this.store.profiles.length > 0) {
          Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
            Stack({ alignContent: Alignment.TopEnd }) {
              SymbolGlyph($r('sys.symbol.link'))
                .fontSize(17).maxFontScale(1.25)
                .fontColor([this.localTick >= 0 && this.store.chainConnected
                  ? this.palette.ok
                  : (this.showChainPanel ? this.palette.primaryText : ImmersiveTitleStyle.iconForeground(this.palette, this.liquidGlassEnabled, false))])
              if (this.localTick >= 0 && this.store.chainConnected) {
                Column()
                  .width(6).height(6).borderRadius(3)
                  .backgroundColor(this.palette.ok)
                  .offset({ x: 3, y: -2 })
              }
            }
          }
            .id('open-proxy-chain')
            .width(38).height(38).padding(0)
            .responseRegion({ x: -3, y: -3, width: 44, height: 44 })
            .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, false))
            .systemMaterial(ImmersiveTitleStyle.material(this.palette, this.liquidGlassEnabled, false, this.reduceMotion))
            .accessibilitySelected(this.showChainPanel)
            .accessibilityText(this.store.localeLang === 'en_US' ? 'Proxy chain' : '链式代理')
            .clickEffect(ImmersiveTitleStyle.pressEffect(this.liquidGlassEnabled, this.reduceMotion, 'icon'))
            .onClick((): void => { this.toggleChainComposer(); })
          if (this.getCurrentGroup() !== null) {
            Row({ space: 4 }) {
              SymbolGlyph(this.getCurrentGroup()?.isTestingGroup ? $r('sys.symbol.xmark') : $r('sys.symbol.bolt_fill'))
                .fontSize(15)
                .fontColor([ImmersiveTitleStyle.iconForeground(this.palette, this.liquidGlassEnabled, true)])
                .maxFontScale(1.3)
              if (this.windowWidthVp >= 360 && this.fontScale <= 1.15) {
                Text(this.getCurrentGroup()?.isTestingGroup
                  ? (this.store.localeLang === 'en_US' ? 'Cancel' : '取消')
                  : (this.store.localeLang === 'en_US' ? 'Test' : '测速'))
                  .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
                  .fontColor(ImmersiveTitleStyle.foreground(this.palette, this.liquidGlassEnabled, true))
              }
            }
            .height(38)
            .padding({ left: 9, right: 9 })
            .constraintSize({ minWidth: 38 })
            .borderRadius(19)
            .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, true))
            .systemMaterial(ImmersiveTitleStyle.material(
              this.palette, this.liquidGlassEnabled, true, this.reduceMotion
            ))
            .focusable(true).accessibilityGroup(true)
            .accessibilityText(this.getCurrentGroup()?.isTestingGroup
              ? (this.store.localeLang === 'en_US' ? 'Cancel test' : '取消测速')
              : (this.store.localeLang === 'en_US' ? 'Test group latency' : '分组测速'))
            .clickEffect(ImmersiveTitleStyle.pressEffect(this.liquidGlassEnabled, this.reduceMotion))
            .onClick((): void => {
              const grp: ProxyGroupItem | null = this.getCurrentGroup();
              if (grp !== null) {
                if (grp.isTestingGroup) { this.store.cancelGroupDelays(grp.id); }
                else { this.store.testGroupDelays(grp.id); }
              }
            })
          }

          Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(16)
              .fontColor([ImmersiveTitleStyle.iconForeground(
                this.palette, this.liquidGlassEnabled, this.showAddNodePanel
              )])
          }
          .width(38).height(38).padding(0)
          .responseRegion({ x: -3, y: -3, width: 44, height: 44 })
          .backgroundColor(ImmersiveTitleStyle.background(
            this.palette, this.liquidGlassEnabled, this.showAddNodePanel
          ))
          .systemMaterial(ImmersiveTitleStyle.material(
            this.palette, this.liquidGlassEnabled, this.showAddNodePanel, this.reduceMotion
          ))
          .accessibilitySelected(this.showAddNodePanel)
          .accessibilityText(this.store.localeLang === 'en_US' ? 'Import nodes' : '导入节点')
          .clickEffect(ImmersiveTitleStyle.pressEffect(this.liquidGlassEnabled, this.reduceMotion, 'icon'))
          .onClick((): void => {
            LexiMotion.disclose(this.getUIContext(), this.reduceMotion, (): void => {
              this.showAddNodePanel = !this.showAddNodePanel;
              this.showStylePanel = false;
            });
          })

          if (this.hasActiveGroups()) {
            Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
              SymbolGlyph($r('sys.symbol.magnifyingglass'))
                .fontSize(16)
                .fontColor([ImmersiveTitleStyle.iconForeground(
                  this.palette, this.liquidGlassEnabled, this.showSearchBar
                )])
            }
            .width(38).height(38).padding(0)
            .responseRegion({ x: -3, y: -3, width: 44, height: 44 })
            .backgroundColor(ImmersiveTitleStyle.background(
              this.palette, this.liquidGlassEnabled, this.showSearchBar
            ))
            .systemMaterial(ImmersiveTitleStyle.material(
              this.palette, this.liquidGlassEnabled, this.showSearchBar, this.reduceMotion
            ))
            .accessibilitySelected(this.showSearchBar)
            .accessibilityText(this.store.localeLang === 'en_US' ? 'Search nodes' : '搜索节点')
            .clickEffect(ImmersiveTitleStyle.pressEffect(this.liquidGlassEnabled, this.reduceMotion, 'icon'))
            .onClick((): void => {
              LexiMotion.disclose(this.getUIContext(), this.reduceMotion, (): void => {
                this.showSearchBar = !this.showSearchBar;
                if (!this.showSearchBar) {
                  this.searchKeyword = '';
                }
              });
            })

            Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
              SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
                .fontSize(16)
                .fontColor([ImmersiveTitleStyle.iconForeground(
                  this.palette, this.liquidGlassEnabled, this.showStylePanel
                )])
            }
            .width(38).height(38).padding(0)
            .responseRegion({ x: -3, y: -3, width: 44, height: 44 })
            .backgroundColor(ImmersiveTitleStyle.background(
              this.palette, this.liquidGlassEnabled, this.showStylePanel
            ))
            .systemMaterial(ImmersiveTitleStyle.material(
              this.palette, this.liquidGlassEnabled, this.showStylePanel, this.reduceMotion
            ))
            .accessibilitySelected(this.showStylePanel)
            .accessibilityText(this.store.localeLang === 'en_US' ? 'Filter and view options' : '筛选与视图选项')
            .clickEffect(ImmersiveTitleStyle.pressEffect(this.liquidGlassEnabled, this.reduceMotion, 'icon'))
            .bindPopup(this.showStylePanel, this.stylePopoverOptions())
            .onClick((): void => {
              this.showStylePanel = !this.showStylePanel;
              if (this.showStylePanel && this.showAddNodePanel) {
                LexiMotion.disclose(this.getUIContext(), this.reduceMotion, (): void => {
                  this.showAddNodePanel = false;
                });
              }
            })
          }
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16 })
      .alignItems(VerticalAlign.Center)
    }
  }

  @Builder
  activeChainBanner() {
    Row({ space: 8 }) {
      Column()
        .width(8).height(8).borderRadius(4)
        .backgroundColor(this.palette.ok)
      Text((this.store.localeLang === 'en_US' ? 'Chain active · ' : '链式已连接 · ') +
        this.store.getActiveExitNodeLabel())
        .fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
        .fontColor(this.palette.onOkContainer)
        .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      Button(this.store.localeLang === 'en_US' ? 'Edit' : '管理',
        { type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL })
        .height(30).padding({ left: 10, right: 10 }).borderRadius(15)
        .responseRegion({ x: 0, y: -7, width: '100%', height: 44 })
        .fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
        .fontColor(this.palette.onOkContainer)
        .backgroundColor(this.palette.isDark ? '#24FFFFFF' : '#18000000')
        .clickEffect(LexiMotion.press(this.reduceMotion))
        .onClick((): void => { this.toggleChainComposer(); })
      Button(this.store.isChainConnecting
        ? (this.store.localeLang === 'en_US' ? '…' : '…')
        : (this.store.localeLang === 'en_US' ? 'Stop' : '断开'),
        { type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL })
        .height(30).padding({ left: 10, right: 10 }).borderRadius(15)
        .responseRegion({ x: 0, y: -7, width: '100%', height: 44 })
        .fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
        .fontColor(this.palette.onErrorContainer).backgroundColor(this.palette.errorContainer)
        .enabled(!this.store.isChainConnecting)
        .clickEffect(LexiMotion.press(this.reduceMotion || this.store.isChainConnecting))
        .onClick((): void => { this.disconnectActiveChainFromBanner(); })
    }
    .width('100%')
    .padding({ left: 12, right: 10, top: 8, bottom: 8 })
    .backgroundColor(this.palette.okContainer)
    .borderRadius(Radius.L)
    .alignItems(VerticalAlign.Center)
    .clickEffect(LexiMotion.press(this.reduceMotion, 'row'))
    .onClick((): void => { this.toggleChainComposer(); })
  }

  @Builder
  inlineChainComposer() {
    Column() {
      ProxyChainPanel({
        palette: this.palette,
        revisionTick: this.localTick + this.revisionTick,
        externalMessage: this.chainNotice,
        externalMessageIsWarning: this.chainNoticeIsWarning,
        onCloseComposer: (): void => {
          LexiMotion.disclose(this.getUIContext(), this.reduceMotion, (): void => {
            this.showChainPanel = false;
          });
        },
        onChainChanged: (): void => {
          this.chainNotice = '';
          this.chainNoticeIsWarning = false;
          this.localTick += 1;
          this.refreshProxyRows();
        }
      })
    }
    .width('100%')
    .constraintSize({ maxWidth: this.useWorkspace() ? WORKSPACE_MAX_WIDTH : '100%' })
    .padding({
      left: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : ResponsiveLayout.horizontalPadding(this.windowWidthVp),
      right: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : ResponsiveLayout.horizontalPadding(this.windowWidthVp)
    })
    .transition(LexiMotion.panel(this.reduceMotion))
  }

  @Builder
  quickImport() {
    Scroll() {
      Column({ space: 10 }) {
        Text(this.store.localeLang === 'en_US' ? 'Import nodes into this profile' : '导入节点至当前配置')
          .fontSize(TypeScale.BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.onSurface)
        NodeImportPanel({
          palette: this.palette, singleButtonMode: false, english: this.store.localeLang === 'en_US',
          destination: (): NodeDestination | null => this.store.currentNodeDestination(false),
          onImportEntries: (entries: ClashProxyEntry[], position: 'prepend' | 'append', group: string): Promise<string> =>
            this.handleImportQuickNodes(entries, position, group)
        })
      }.width('100%').padding(16).alignItems(HorizontalAlign.Start)
    }
    .width(this.useWorkspace() ? '100%' : '92%')
    .constraintSize({ maxHeight: '62%', maxWidth: this.useWorkspace() ? WORKSPACE_MAX_WIDTH : '100%' })
    .backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(Radius.XL).scrollBar(BarState.Auto)
    .transition(LexiMotion.panel(this.reduceMotion))
  }

  private isSortSelected(kind: string): boolean {
    return this.localTick >= 0 && this.store.proxiesSortKind === kind;
  }

  @Builder
  viewOption(label: string, selected: () => boolean, choose: () => void) {
    Button({ type: ButtonType.Normal }) {
      Text(label).fontSize(TypeScale.CAPTION).fontWeight(selected() ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(selected() ? this.palette.onPrimary : this.palette.onSurface)
    }
    .constraintSize({ minHeight: 36, minWidth: 44 }).borderRadius(Radius.M)
    .backgroundColor(selected() ? this.palette.primary : this.palette.block)
    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
    .accessibilitySelected(selected())
    .animation(LexiMotion.selection(this.reduceMotion))
    .clickEffect(LexiMotion.press(this.reduceMotion))
    .onClick(choose)
  }

  @Builder
  viewOptionLabel(label: string) {
    Text(label).fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
      .fontColor(this.palette.onSurfaceVariant).constraintSize({ minWidth: 48 })
  }

  private stylePopoverOptions(): CustomPopupOptions {
    const mat = ImmersiveTitleStyle.menuMaterial(this.palette, this.liquidGlassEnabled);
    const glass: boolean = ImmersiveTitleStyle.isEnabled(this.liquidGlassEnabled) && mat !== undefined;
    const popupWidth: number = Math.min(316, Math.max(256, this.windowWidthVp - 28));
    const options: CustomPopupOptions = {
      builder: (): void => { this.viewOptions(); },
      placement: Placement.BottomRight,
      enableArrow: false,
      targetSpace: 8,
      width: popupWidth,
      radius: Radius.XL,
      autoCancel: true,
      mask: { color: Color.Transparent },
      backgroundBlurStyle: BlurStyle.NONE,
      transition: LexiMotion.popover(this.reduceMotion),
      onStateChange: (event): void => {
        if (!event.isVisible && this.showStylePanel) {
          this.showStylePanel = false;
        }
      },
      onWillDismiss: (action: DismissPopupAction): void => {
        this.showStylePanel = false;
        action.dismiss();
      }
    };
    if (glass) {
      options.systemMaterial = mat;
    } else {
      options.popupColor = this.palette.card;
      options.shadow = {
        radius: 26,
        color: this.palette.isDark ? '#66000000' : '#24000000',
        offsetX: 0,
        offsetY: 10
      };
      if (mat !== undefined) {
        options.systemMaterial = mat;
      }
    }
    return options;
  }

  @Builder
  viewOptions() {
    Scroll() {
      Column({ space: 12 }) {
        Row({ space: 8 }) {
          Text(this.store.localeLang === 'en_US' ? 'View & Filter' : '视图与筛选')
            .fontSize(TypeScale.BODY).fontWeight(FontWeight.Bold)
            .letterSpacing(TypeScale.TRACKING_HEADING)
            .fontColor(this.palette.onSurface).layoutWeight(1)
          if (this.protocolFilter !== 'ALL' || this.regionFilter !== 'ALL' || this.onlyFavorites) {
            Button(this.store.localeLang === 'en_US' ? 'Reset' : '重置', { buttonStyle: ButtonStyleMode.TEXTUAL })
              .fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium).fontColor(this.palette.primaryText)
              .constraintSize({ minHeight: 32 }).padding({ left: 8, right: 8 })
              .responseRegion({ x: 0, y: -6, width: '100%', height: 44 })
              .backgroundColor(Color.Transparent)
              .clickEffect(LexiMotion.press(this.reduceMotion))
              .onClick((): void => {
                this.onlyFavorites = false;
                this.protocolFilter = 'ALL';
                this.regionFilter = 'ALL';
              })
          }
        }.width('100%').padding({ left: 16, right: 16 }).alignItems(VerticalAlign.Center)

        Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center,
          space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) } }) {
          this.viewOptionLabel(this.store.localeLang === 'en_US' ? 'Style' : '风格')
          ForEach(['tab', 'list'], (st: string) => {
            this.viewOption(this.store.localeLang === 'en_US' ? (st === 'tab' ? 'Tabs' : 'List') :
              (st === 'tab' ? '标签页' : '列表'), (): boolean => this.isTabViewStyle() === (st === 'tab'), (): void => {
              this.store.proxiesViewStyle = st as ProxiesViewStyle;
              this.store.notify();
            })
          }, (st: string): string => st + this.store.localeLang)
        }.width('100%').padding({ left: 16, right: 16 })

        Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center,
          space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) } }) {
          this.viewOptionLabel(this.store.localeLang === 'en_US' ? 'Sort' : '排序')
          ForEach(['none', 'delay', 'name'], (sk: string) => {
            this.viewOption(this.store.localeLang === 'en_US' ?
              (sk === 'none' ? 'Default' : sk === 'delay' ? 'Delay' : 'Name') :
              (sk === 'none' ? '默认' : sk === 'delay' ? '延迟' : '名称'),
              (): boolean => this.isSortSelected(sk), (): void => {
                this.store.proxiesSortKind = sk as ProxiesSortKind;
                this.store.notify();
              })
          }, (sk: string): string => sk + this.store.localeLang)
        }.width('100%').padding({ left: 16, right: 16 })

        Row({ space: 10 }) {
          Text(this.store.localeLang === 'en_US' ? 'Hide timeouts' : '隐藏超时')
            .fontSize(TypeScale.SUB).fontColor(this.palette.onSurface).layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.localTick >= 0 && this.store.hideTimeoutProxies })
            .selectedColor(this.palette.primary)
            .systemMaterial(ImmersiveTitleStyle.controlMaterial(this.liquidGlassEnabled))
            .accessibilityText(this.store.localeLang === 'en_US' ? 'Hide timeouts' : '隐藏超时')
            .onChange((val: boolean): void => {
              this.store.hideTimeoutProxies = val;
              this.store.notify();
            })
        }.width('100%').padding({ left: 16, right: 16 }).alignItems(VerticalAlign.Center)

        if (this.getCurrentGroup() !== null) {
          Row() {
            Divider().strokeWidth(0.5).color(this.palette.divider)
          }.width('100%').padding({ left: 16, right: 16 })
          Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center,
            space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) } }) {
            this.viewOptionLabel(this.store.localeLang === 'en_US' ? 'Filter' : '筛选')
            this.viewOption(this.store.localeLang === 'en_US' ? '★ Favorites' : '★ 仅收藏',
              (): boolean => this.onlyFavorites, (): void => { this.onlyFavorites = !this.onlyFavorites; })
          }.width('100%').padding({ left: 16, right: 16 })
          if (this.availableProtocols(this.getCurrentGroup()).length > 2) {
            List({ space: 6 }) {
              ForEach(this.availableProtocols(this.getCurrentGroup()), (proto: string) => {
                ListItem() {
                  this.viewOption(proto === 'ALL' ? (this.store.localeLang === 'en_US' ? 'All Protocols' : '全部协议') :
                    proto, (): boolean => this.protocolFilter === proto, (): void => { this.protocolFilter = proto; })
                }
              }, (proto: string): string => proto + this.store.localeLang)
            }
            .listDirection(Axis.Horizontal).alignListItem(ListItemAlign.Center).scrollBar(BarState.Off)
            .contentStartOffset(16).contentEndOffset(16)
            .width('100%').height(Math.max(40, Math.ceil(28 * this.fontScale + 12)))
          }
          if (this.availableRegions(this.getCurrentGroup()).length > 2) {
            List({ space: 6 }) {
              ForEach(this.availableRegions(this.getCurrentGroup()), (region: string) => {
                ListItem() {
                  this.viewOption(region === 'ALL' ? (this.store.localeLang === 'en_US' ? 'All Regions' : '全部地区') :
                    region, (): boolean => this.regionFilter === region, (): void => { this.regionFilter = region; })
                }
              }, (region: string): string => region + this.store.localeLang)
            }
            .listDirection(Axis.Horizontal).alignListItem(ListItemAlign.Center).scrollBar(BarState.Off)
            .contentStartOffset(16).contentEndOffset(16)
            .width('100%').height(Math.max(40, Math.ceil(28 * this.fontScale + 12)))
          }
        }
      }.width('100%').padding({ top: 16, bottom: 16 })
    }
    .width('100%')
    .constraintSize({ maxHeight: 420 })
    .scrollBar(BarState.Auto)
    .border({
      width: ImmersiveTitleStyle.isEnabled(this.liquidGlassEnabled) ? 0 : 0.5,
      color: this.palette.cardBorder
    })
    .borderRadius(Radius.XL)
  }

  @Builder
  pageBody() {
    Column({ space: 12 }) {
      if (!this.hasActiveGroups()) {
        if (this.showChainPanel && this.store.hasProfiles()) {
          this.inlineChainComposer()
        }
        if (this.showAddNodePanel && this.store.hasProfiles()) {
          this.quickImport()
        } else {
          ProfileEmptyView({
            palette: this.palette, english: this.store.localeLang === 'en_US',
            forProxies: true, hasProfile: this.revisionTick >= 0 && this.store.hasProfiles(),
            bottomSpace: this.railWidth() > 0 ? this.bottomInset :
              ResponsiveLayout.bottomContentPadding(this.windowWidthVp, this.bottomInset),
            onPrimary: (): void => { this.onGoAddProfile(); }
          })
        }
      } else {
        if (this.showAddNodePanel) {
          this.quickImport()
        }

        if (this.showChainPanel) {
          this.inlineChainComposer()
        } else if (this.localTick >= 0 && this.store.chainConnected && this.store.getConnectedChainNames().length > 0) {
          Column() {
            this.activeChainBanner()
          }
          .width('100%')
          .constraintSize({ maxWidth: this.useWorkspace() ? WORKSPACE_MAX_WIDTH : '100%' })
          .padding({
            left: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : ResponsiveLayout.horizontalPadding(this.windowWidthVp),
            right: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : ResponsiveLayout.horizontalPadding(this.windowWidthVp)
          })
          .transition(LexiMotion.panel(this.reduceMotion))
        }

        if (this.showSearchBar && !this.useWorkspace()) {
          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.magnifyingglass'))
              .fontSize(16)
              .fontColor([this.palette.onSurfaceVariant])
            TextInput({
              placeholder: this.store.localeLang === 'en_US' ? 'Search proxies...' : '搜索代理节点...',
              text: this.searchKeyword
            })
              .layoutWeight(1)
              .height(38)
              .fontSize(TypeScale.SUB)
              .fontColor(this.palette.onSurface)
              .placeholderColor(this.palette.onSurfaceVariant)
              .backgroundColor(Color.Transparent)
              .onChange((val: string): void => {
                this.searchKeyword = val;
              })
          }
          .width('92%')
          .padding({ left: 14, right: 14 })
          .backgroundColor(this.palette.card)
          .border({ width: 0.5, color: this.palette.cardBorder })
          .borderRadius(Radius.XL)
          .transition(LexiMotion.panel(this.reduceMotion))
        }

        if (this.localTick >= 0 && this.store.pendingProxyGroup.length > 0) {
          Row({ space: 10 }) {
            LoadingProgress().width(18).height(18).color(this.palette.primary)
            Text((this.store.localeLang === 'en_US' ? 'Switching · ' : '正在切换 · ') +
              this.store.pendingProxyGroup + ' → ' + this.store.pendingProxyName)
              .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              .fontColor(this.palette.primaryText).fontSize(TypeScale.SUB)
          }.width(this.useWorkspace() ? '100%' : '92%')
            .constraintSize({ maxWidth: this.useWorkspace() ? WORKSPACE_MAX_WIDTH : '100%' })
            .padding(10).borderRadius(Radius.M).backgroundColor(this.palette.primarySoft)
            .transition(LexiMotion.panel(this.reduceMotion))
        }
        if (this.activeProgress() !== null) {
          DelayBatchPanel({
            palette: this.palette, progress: this.activeProgress()!, english: this.store.localeLang === 'en_US'
          })
            .width(this.useWorkspace() ? '100%' : '92%')
            .transition(LexiMotion.panel(this.reduceMotion))
        }

        this.groupBar()
        if (this.isTabViewStyle()) {
          Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center,
            space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(6) } }) {
            Row({ space: 6 }) {
              Text(this.groupKind(this.getCurrentGroup()?.groupType ?? ''))
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).constraintSize({ maxWidth: '38%' })
                .fontSize(TypeScale.CAPTION)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.onSurfaceVariant)
              Text('·')
                .fontSize(TypeScale.CAPTION)
                .fontColor(this.palette.onSurfaceVariant)
              Text(this.selectedNodeNameState)
                .fontSize(TypeScale.CAPTION)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.primaryText)
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }.width(this.hasNodeFilter() && !this.useWorkspace() ? '100%' : 154).flexGrow(1)

            if (this.useWorkspace() && this.bodyWidth() >= 680 * Math.max(1, this.fontScale)) {
              ForEach(
                ['none', 'delay', 'name'],
                (sk: string) => {
                  Text(sk === 'none'
                    ? (this.store.localeLang === 'en_US' ? 'Default' : '默认')
                    : sk === 'delay'
                      ? (this.store.localeLang === 'en_US' ? 'Delay' : '按延迟')
                      : (this.store.localeLang === 'en_US' ? 'Name' : '按名称'))
                    .fontSize(TypeScale.CAPTION)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.isSortSelected(sk) ? this.palette.onPrimary : this.palette.onSurfaceVariant)
                    .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                    .backgroundColor(this.isSortSelected(sk) ? this.palette.primary : this.palette.card)
                    .borderRadius(Radius.M)
                    .hoverEffect(HoverEffect.Highlight)
                    .animation(LexiMotion.selection(this.reduceMotion))
                    .clickEffect(LexiMotion.press(this.reduceMotion))
                    .onClick((): void => {
                      this.store.proxiesSortKind = sk as ProxiesSortKind;
                      this.store.notify();
                    })
                },
                (sk: string): string => sk
              )

              Text(this.store.localeLang === 'en_US' ? '★ Fav' : '★ 收藏')
                .fontSize(TypeScale.CAPTION)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.onlyFavorites ? this.palette.onPrimary : this.palette.onSurfaceVariant)
                .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                .backgroundColor(this.onlyFavorites ? this.palette.primary : this.palette.card)
                .borderRadius(Radius.M)
                .hoverEffect(HoverEffect.Highlight)
                .animation(LexiMotion.selection(this.reduceMotion))
                .clickEffect(LexiMotion.press(this.reduceMotion))
                .onClick((): void => {
                  this.onlyFavorites = !this.onlyFavorites;
                })
            }

            if (this.hasNodeFilter() && this.tabNodesCount > 0 && !this.getCurrentGroup()?.isTestingGroup) {
              Button(this.store.localeLang === 'en_US' ? 'Test filtered' : '仅测筛选项')
                .fontSize(TypeScale.CAPTION).fontColor(this.palette.primaryText)
                .padding({ left: 10, right: 10 }).constraintSize({ minHeight: 36 })
                .backgroundColor(this.palette.primarySoft).borderRadius(Radius.M)
                .clickEffect(LexiMotion.press(this.reduceMotion))
                .onClick((): void => { this.testFiltered(); })
            }

            Button(this.store.localeLang === 'en_US' ? 'Fastest' : '选最快')
              .constraintSize({ minHeight: 36 })
              .fontSize(TypeScale.CAPTION)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.primaryText)
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .backgroundColor(this.palette.primarySoft)
              .borderRadius(Radius.M)
              .hoverEffect(HoverEffect.Highlight)
              .clickEffect(LexiMotion.press(this.reduceMotion))
              .onClick((): void => {
                this.pickFastestInCurrentGroup();
              })
          }
          .width('100%')
          .constraintSize({ maxWidth: this.useWorkspace() ? WORKSPACE_MAX_WIDTH : '100%' })
          .padding({
            left: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : 20,
            right: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : 20
          })
        }

        if (this.isTabViewStyle() && this.tabNodesCount === 0) {
          Column({ space: 8 }) {
            Text(this.store.localeLang === 'en_US' ? 'No matching nodes' : '没有匹配的节点')
              .fontSize(TypeScale.SUB)
              .fontColor(this.palette.onSurfaceVariant)
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .padding({ bottom: 108 + this.bottomInset })
        } else {
          this.proxyRows()
        }
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  proxiesNavDestination(_name: string) {}

  private inspectNode(name: string, groupId: string, hidden: boolean = false): void {
    this.hiddenChoice = hidden;
    this.inspectedGroupId = groupId;
    this.inspectedNodeName = name;
    this.detailsOpen = true;
  }

  @Builder
  nodeDetailContent() {
    ProxyNodeDetails({
      palette: this.palette, english: this.store.localeLang === 'en_US', nodeName: this.inspectedNodeName,
      hiddenChoice: this.hiddenChoice,
      onClose: (): void => { this.detailsOpen = false; },
      onSelect: (): void => {
        const group: ProxyGroupItem | null = this.store.getGroupById(this.inspectedGroupId);
        if (this.showChainPanel) {
          this.handleToggleChainNode(group, this.inspectedNodeName);
        } else if (group && group.nodeNames.includes(this.inspectedNodeName)) {
          this.handleSelectNode(group, this.inspectedNodeName);
        }
        this.detailsOpen = false;
      }
    })
  }

  build() {
    Stack() {
      ImmersiveTitlePage({
        palette: this.palette,
        immersiveEnabled: this.liquidGlassEnabled,
        headerHeight: this.workspaceHeaderHeight(),
        revisionTick: this.localTick,
        navPathStack: this.proxiesNavStack,
        header: (): void => { this.mainHeader(); },
        bodyContent: (): void => { this.pageBody(); },
        navDestinationBuilder: (name: string): void => {
          this.proxiesNavDestination(name);
        }
      })
        .bindSheet($$this.directoryOpen, this.directorySheet, PresentationStyle.windowSheet(this.getUIContext(), this.palette, this.windowWidthVp, 'large', {
          onDisappear: (): void => { this.finishDirectory(); }
        }))
    }
    .width('100%')
    .height('100%')
    .bindSheet($$this.detailsOpen, this.nodeDetailContent, PresentationStyle.windowSheet(this.getUIContext(), this.palette, this.windowWidthVp))
  }
}
