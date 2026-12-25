import { deviceInfo } from '@kit.BasicServicesKit';
import { ImmersiveTitleStyle } from '../common/ImmersiveTitleStyle';
// ProxiesComponents.ets — FlClash Proxies View with Phone & Tablet/2in1 Workspace Support

import { ImmersiveNavDestination, ImmersiveTitlePage } from './ImmersiveTitlePage';
import { BackNavigationCoordinator, ImmersiveBackButton, ImmersivePageTransition } from './ImmersiveBackButton';
import { LexiLazyDataSource } from '../common/LazyDataSource';
import { ResponsiveLayout } from '../common/ResponsiveLayout';
import { WORKSPACE_MAX_WIDTH, WORKSPACE_TOOL_MAX_WIDTH, WorkspaceLayout } from '../common/WorkspaceLayout';
import { FlClashColorPalette, I18n, ThemeManager } from '../common/ThemeManager';
import { Radius, TypeScale } from '../common/DesignTokens';
import {
  ProxiesSortKind,
  ProxiesViewStyle,
  ProxyGroupItem,
  ProxyNodeItem
} from '../core/CoreProtocol';
import { YamlProfileParser } from '../core/YamlProfileParser';
import { ClashProxyEntry } from '../core/ClashUriParser';
import { AppStateStore, LexiFastestNodeResult } from '../store/AppStateStore';
import { NodeImportPanel } from './NodeImportPanel';
import { ProxyChainPanel } from './ProxyChainPanel';

@Component
export struct ProxyNodeCardItem {
  @Prop nodeName: string = '';
  @Prop nodeProtocol: string = 'Proxy';
  @Prop nodeRegion: string = 'GL';
  @Prop nodeDelayMs: number = 0;
  @Prop nodeIsTesting: boolean = false;
  @Prop isSelected: boolean = false;
  @Prop isFavorite: boolean = false;
  @Prop isCompactCard: boolean = false;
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
    return name.includes('🇺🇸') || name.includes('🇭🇰') || name.includes('🇸🇬') ||
      name.includes('🇯🇵') || name.includes('🇹🇼') || name.includes('🇩🇪') ||
      name.includes('🇬🇧') || name.includes('🇰🇷') || name.includes('🇨🇳');
  }

  private getDelayText(): string {
    if (this.nodeIsTesting) {
      return '...';
    }
    if (this.nodeDelayMs < 0) {
      return 'Timeout';
    }
    if (this.nodeDelayMs === 0) {
      return '测速';
    }
    return `${this.nodeDelayMs} ms`;
  }

  build() {
    Column({ space: this.isCompactCard ? 6 : 10 }) {
      Row({ space: 8 }) {
        if (!this.hasFlagEmoji(this.nodeName)) {
          Text(this.getRegionFlag(this.nodeRegion))
            .fontSize(TypeScale.BODY)
        }

        Text(this.nodeName)
          .fontSize(TypeScale.BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.isSelected ? this.palette.primaryText : this.palette.onSurface)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        if (this.isSelected) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(12)
              .fontColor([this.palette.onPrimary])
          }
          .width(22)
          .height(22)
          .borderRadius(11)
          .backgroundColor(this.palette.primary)
        } else {
          Column()
            .width(22)
            .height(22)
            .borderRadius(11)
            .border({ width: 1.5, color: this.palette.inset })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: 4 }) {
        Text(this.nodeProtocol)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontSize(TypeScale.CAPTION)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.onSurfaceVariant)
          .textAlign(TextAlign.Start)

        Text(this.isFavorite ? '★' : '☆')
          .fontSize(TypeScale.SUB)
          .fontColor(this.isFavorite ? this.palette.warn : this.palette.onSurfaceVariant)
          .padding({ left: 4, right: 4, top: 2, bottom: 2 })
          .onClick((): void => {
            this.onToggleFavorite(this.nodeName);
          })

        Text('ⓘ')
          .fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.onSurfaceVariant)
          .padding({ left: 4, right: 4, top: 2, bottom: 2 })
          .onClick((): void => {
            this.onInspectNode(this.nodeName);
          })

        Row() {
          Text(this.getDelayText())
            .fontSize(TypeScale.CAPTION)
            .fontFeature('"tnum" on')
            .maxLines(1)
            .fontWeight(FontWeight.Medium)
            .fontColor(ThemeManager.delayColor(this.nodeDelayMs, this.palette))
        }
        .padding({ left: 4, right: 4, top: 4, bottom: 4 })
        .backgroundColor(this.palette.block)
        .borderRadius(Radius.S)
        .onClick((): void => {
          this.onTestNodeDelay(this.nodeName);
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.palette.card)
    .borderRadius(Radius.XL)
    .border({
      width: this.isSelected ? 1.5 : 0,
      color: this.isSelected ? this.palette.primary : Color.Transparent
    })
    .hoverEffect(HoverEffect.Highlight)
    .onClick((): void => {
      this.onSelectNode(this.nodeName);
    })
  }
}

@Component
export struct ProxyGroupChipItem {
  @Prop groupId: string = '';
  @Prop groupName: string = '';
  @Prop groupType: string = '';
  @Prop isSelected: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  onSelectGroup: (groupId: string) => void = (_groupId: string): void => {};

  build() {
    Row({ space: 6 }) {
      Text(this.groupName)
        .fontSize(TypeScale.SUB)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.isSelected ? this.palette.onPrimary : this.palette.onSurface)
      Text(this.groupType)
        .fontSize(TypeScale.MICRO)
        .fontColor(this.isSelected ? this.palette.onPrimary : this.palette.onSurfaceVariant)
        .opacity(0.85)
    }
    .padding({ left: 14, right: 14, top: 8, bottom: 8 })
    .backgroundColor(this.isSelected ? this.palette.primary : this.palette.card)
    .borderRadius(Radius.L)
    .hoverEffect(HoverEffect.Highlight)
    .onClick((): void => {
      this.onSelectGroup(this.groupId);
    })
  }
}

@Component
export struct ProxyGroupListCard {
  @Prop groupId: string = '';
  @Prop groupName: string = '';
  @Prop groupType: string = '';
  @Prop iconText: string = 'P';
  @Prop selectedNodeName: string = '';
  @Prop isExpanded: boolean = false;
  @Prop searchKeyword: string = '';
  @Prop proxiesSortKind: ProxiesSortKind = 'none';
  @Prop hideTimeoutProxies: boolean = false;
  @Prop isCompactCard: boolean = false;
  @Prop revisionTick: number = 0;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  onToggleExpand: (groupId: string) => void = (_groupId: string): void => {};
  onSelectNode: (groupId: string, nodeName: string) => void = (_groupId: string, _nodeName: string): void => {};
  onTestNodeDelay: (nodeName: string) => void = (_nodeName: string): void => {};
  onToggleFavorite: (nodeName: string) => void = (_nodeName: string): void => {};
  onInspectNode: (nodeName: string) => void = (_nodeName: string): void => {};

  private store: AppStateStore = AppStateStore.getInstance();

  private getFilteredNodes(): ProxyNodeItem[] {
    const _tick: number = this.revisionTick;
    const grp: ProxyGroupItem | null = _tick >= 0 ? this.store.getGroupById(this.groupId) : null;
    if (grp === null) {
      return [];
    }
    const result: ProxyNodeItem[] = [];
    const kw: string = this.searchKeyword.trim().toLowerCase();
    for (let i = 0; i < grp.nodeNames.length; i++) {
      const memberName: string = grp.nodeNames[i];
      let node: ProxyNodeItem | null = this.store.getNodeByName(memberName);
      if (node === null) {
        node = {
          id: `node_${grp.id}_${i}_${memberName}`,
          name: memberName,
          protocol: memberName === 'DIRECT' || memberName === 'REJECT' ? memberName : 'Group',
          regionCode: YamlProfileParser.inferRegionFromName(memberName),
          server: '',
          port: 0,
          udp: true,
          delayMs: 0,
          isTesting: false,
          providerName: 'Profile'
        };
      }
      if (this.hideTimeoutProxies && node.delayMs < 0) {
        continue;
      }
      if (kw.length > 0 && !node.name.toLowerCase().includes(kw) && !node.protocol.toLowerCase().includes(kw)) {
        continue;
      }
      result.push(node);
    }
    if (this.proxiesSortKind === 'delay') {
      result.sort((a: ProxyNodeItem, b: ProxyNodeItem): number => {
        const fa: number = this.store.isNodeFavorite(a.name) ? 0 : 1;
        const fb: number = this.store.isNodeFavorite(b.name) ? 0 : 1;
        if (fa !== fb) { return fa - fb; }
        const da: number = a.delayMs <= 0 ? 999999 : a.delayMs;
        const db: number = b.delayMs <= 0 ? 999999 : b.delayMs;
        return da - db;
      });
    } else if (this.proxiesSortKind === 'name') {
      result.sort((a: ProxyNodeItem, b: ProxyNodeItem): number => {
        const fa: number = this.store.isNodeFavorite(a.name) ? 0 : 1;
        const fb: number = this.store.isNodeFavorite(b.name) ? 0 : 1;
        if (fa !== fb) { return fa - fb; }
        return a.name.localeCompare(b.name);
      });
    } else {
      result.sort((a: ProxyNodeItem, b: ProxyNodeItem): number => {
        const fa: number = this.store.isNodeFavorite(a.name) ? 0 : 1;
        const fb: number = this.store.isNodeFavorite(b.name) ? 0 : 1;
        return fa - fb;
      });
    }
    return result;
  }

  private getActiveSelectedName(): string {
    const _tick: number = this.revisionTick;
    const grp: ProxyGroupItem | null = _tick >= 0 ? this.store.getGroupById(this.groupId) : null;
    return grp !== null ? grp.selectedName : this.selectedNodeName;
  }

  private getNodeDelay(node: ProxyNodeItem): number {
    const _tick: number = this.revisionTick;
    const fresh: ProxyNodeItem | null = _tick >= 0 ? this.store.getNodeByName(node.name) : null;
    return fresh !== null ? fresh.delayMs : node.delayMs;
  }

  private getNodeIsTesting(node: ProxyNodeItem): boolean {
    const _tick: number = this.revisionTick;
    const fresh: ProxyNodeItem | null = _tick >= 0 ? this.store.getNodeByName(node.name) : null;
    return fresh !== null ? fresh.isTesting : node.isTesting;
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        Stack({ alignContent: Alignment.Center }) {
          Text(this.iconText)
            .fontSize(TypeScale.BODY)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.primaryText)
        }
        .width(36)
        .height(36)
        .borderRadius(Radius.M)
        .backgroundColor(this.palette.primarySoft)

        Column({ space: 2 }) {
          Row({ space: 6 }) {
            Text(this.groupName)
              .fontSize(TypeScale.HEADLINE)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.onSurface)
            Text(this.groupType)
              .fontSize(TypeScale.CAPTION)
              .fontColor(this.palette.onSurfaceVariant)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .backgroundColor(this.palette.block)
              .borderRadius(Radius.S)
          }
          Text(this.getActiveSelectedName())
            .fontSize(TypeScale.CAPTION)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.primaryText)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        SymbolGlyph(this.isExpanded
          ? $r('sys.symbol.chevron_up')
          : $r('sys.symbol.chevron_down'))
          .fontSize(16)
          .fontColor([this.palette.onSurfaceVariant])
      }
      .width('100%')
      .padding(ResponsiveLayout.cardPadding(this.windowWidthVp))
      .backgroundColor(this.palette.card)
      .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
      .alignItems(VerticalAlign.Center)
      .hoverEffect(HoverEffect.Highlight)
      .onClick((): void => {
        this.onToggleExpand(this.groupId);
      })

      if (this.isExpanded) {
        if (this.getFilteredNodes().length === 0) {
          Text(this.store.localeLang === 'en_US' ? 'No matching nodes' : '没有匹配的节点')
            .fontSize(TypeScale.CAPTION)
            .fontColor(this.palette.onSurfaceVariant)
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: 14, bottom: 14 })
        } else {
          Grid() {
            ForEach(
              this.getFilteredNodes(),
              (node: ProxyNodeItem) => {
                GridItem() {
                  ProxyNodeCardItem({
                    nodeName: node.name,
                    nodeProtocol: node.protocol,
                    nodeRegion: node.regionCode,
                    nodeDelayMs: this.getNodeDelay(node),
                    nodeIsTesting: this.getNodeIsTesting(node),
                    isSelected: this.getActiveSelectedName() === node.name,
                    isFavorite: this.store.isNodeFavorite(node.name),
                    isCompactCard: this.isCompactCard,
                    palette: this.palette,
                    onSelectNode: (targetName: string): void => {
                      this.onSelectNode(this.groupId, targetName);
                    },
                    onTestNodeDelay: (targetName: string): void => {
                      this.onTestNodeDelay(targetName);
                    },
                    onToggleFavorite: (targetName: string): void => {
                      this.onToggleFavorite(targetName);
                    },
                    onInspectNode: (targetName: string): void => {
                      this.onInspectNode(targetName);
                    }
                  })
                }
              },
              (node: ProxyNodeItem): string => `${this.groupId}_${node.id}`
            )
          }
          .columnsTemplate(WorkspaceLayout.useWorkspace(this.windowWidthVp, deviceInfo.deviceType)
            ? WorkspaceLayout.proxyColumnsTemplate(
              WorkspaceLayout.bodyWidth(this.windowWidthVp, WorkspaceLayout.railWidth(this.windowWidthVp, deviceInfo.deviceType)),
              this.isCompactCard
            )
            : ResponsiveLayout.proxyColumnsTemplate(this.windowWidthVp))
          .columnsGap(WorkspaceLayout.useWorkspace(this.windowWidthVp, deviceInfo.deviceType) ? 12 : 10)
          .rowsGap(WorkspaceLayout.useWorkspace(this.windowWidthVp, deviceInfo.deviceType) ? 12 : 10)
          .width('100%')
        }
      }
    }
    .width('100%')
  }
}

@Component
export struct ProxiesMainView {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop @Watch('onExternalRevision') revisionTick: number = 0;
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  @StorageProp('lexiTitleButtonWidth') titleButtonWidth: number = 0;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @StorageProp('lexiProxySearchTrigger') @Watch('onSearchHotkeyTriggered') proxySearchTrigger: number = 0;
  @StorageProp('lexiProxyQuickSearch') @Watch('onQuickSearchApplied') quickSearchToken: string = '';
  onGoAddProfile: () => void = (): void => {};
  private lastHandledQuickSearch: string = '';

  @State @Watch('refreshTabNodesSource') localTick: number = 0;
  @State @Watch('refreshTabNodesSource') selectedGroupIdState: string = '';
  @State @Watch('refreshTabNodesSource') selectedNodeNameState: string = '';
  @State @Watch('refreshTabNodesSource') searchKeyword: string = '';
  @State showSearchBar: boolean = false;
  @State showStylePanel: boolean = false;
  @State showAddNodePanel: boolean = false;
  @State @Watch('refreshTabNodesSource') onlyFavorites: boolean = false;
  @State @Watch('refreshTabNodesSource') protocolFilter: string = 'ALL';
  @State @Watch('refreshTabNodesSource') regionFilter: string = 'ALL';
  @State inspectedNodeName: string = '';
  @State expandedGroupIds: string[] = [];
  @State @Watch('onChainPanelStateChange') showChainPanel: boolean = false;
  @State tabNodesCount: number = 0;

  private tabNodesSource: LexiLazyDataSource<ProxyNodeItem> = new LexiLazyDataSource<ProxyNodeItem>();
  private proxiesNavStack: NavPathStack = new NavPathStack();
  private lastStoreGroupId: string = '';
  private store: AppStateStore = AppStateStore.getInstance();
  private storeListener: () => void = (): void => {
    this.syncStateFromStore();
  };

  aboutToAppear(): void {
    this.store.subscribe(this.storeListener);
    this.syncStateFromStore();
    BackNavigationCoordinator.register('proxies', (): boolean => {
      if (this.showChainPanel) {
        if (BackNavigationCoordinator.dispatch('chainModal')) {
          return true;
        }
        this.exitChainMode();
        return true;
      }
      if (this.showAddNodePanel) {
        this.showAddNodePanel = false;
        return true;
      }
      if (this.showStylePanel) {
        this.showStylePanel = false;
        return true;
      }
      if (this.showSearchBar) {
        this.showSearchBar = false;
        this.searchKeyword = '';
        return true;
      }
      return false;
    });
  }

  aboutToDisappear(): void {
    this.store.unsubscribe(this.storeListener);
    BackNavigationCoordinator.unregister('proxies');
  }

  onExternalRevision(): void {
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

  private proxiesSubtitle(): string {
    const _tick: number = this.localTick + this.revisionTick;
    if (_tick < 0) {
      return '';
    }
    const isEn: boolean = this.store.localeLang === 'en_US';
    const grp: ProxyGroupItem | null = this.getCurrentGroup();
    if (grp === null) {
      return isEn ? 'Add a profile to manage proxy groups and nodes' : '添加配置后即可管理策略组与节点';
    }
    const groupCount: number = this.store.proxyGroups.length;
    const nodeCount: number = grp.nodeNames.length;
    const activeNode: string = this.selectedNodeNameState || grp.selectedName;
    return isEn
      ? `${groupCount} groups · ${nodeCount} nodes · ${activeNode}`
      : `${groupCount} 个策略组 · ${nodeCount} 个节点 · 当前：${activeNode}`;
  }

  private pickFastestInCurrentGroup(): void {
    const grp: ProxyGroupItem | null = this.getCurrentGroup();
    if (grp === null) {
      return;
    }
    const res: LexiFastestNodeResult = this.store.selectFastestNodeInGroup(grp.id);
    if (res.ok) {
      this.selectedGroupIdState = grp.id;
      this.selectedNodeNameState = res.nodeName;
      this.localTick += 1;
    }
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
      ImmersivePageTransition.push(this.proxiesNavStack, 'chain');
    } else {
      ImmersivePageTransition.clear(this.proxiesNavStack);
    }
  }

  private refreshTabNodesSource(): void {
    const grp: ProxyGroupItem | null = this.getCurrentGroup();
    if (grp === null) {
      this.tabNodesCount = 0;
      this.tabNodesSource.replaceAll([], 'empty');
      return;
    }
    const items: ProxyNodeItem[] = this.getFilteredNodesForGroup(grp);
    this.tabNodesCount = items.length;
    const sig: string = `${grp.id}|${this.selectedNodeNameState}|${items.length}|${this.localTick}|${this.revisionTick}|${this.searchKeyword}|${this.onlyFavorites}|${this.protocolFilter}|${this.regionFilter}|${this.store.proxiesSortKind}|${this.store.hideTimeoutProxies}|${this.store.proxyCardSize}`;
    this.tabNodesSource.replaceAll(items, sig);
  }

  private syncStateFromStore(): void {
    const validIds: string[] = this.store.proxyGroups.map((g: ProxyGroupItem): string => g.id);
    const prunedExpanded: string[] = this.expandedGroupIds.filter((id: string): boolean => validIds.includes(id));

    const storeChangedGroup: boolean = this.store.currentGroupId !== this.lastStoreGroupId;
    this.lastStoreGroupId = this.store.currentGroupId;

    let targetId: string = storeChangedGroup ? this.store.currentGroupId : this.selectedGroupIdState;
    if (targetId.length === 0 || !validIds.includes(targetId)) {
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
      if (prunedExpanded.length === 0) {
        this.expandedGroupIds = [grp.id];
      } else if (storeChangedGroup && !prunedExpanded.includes(grp.id)) {
        const nextExpanded: string[] = prunedExpanded.slice();
        nextExpanded.push(grp.id);
        this.expandedGroupIds = nextExpanded;
      } else {
        this.expandedGroupIds = prunedExpanded;
      }
    } else {
      this.inspectedNodeName = '';
      this.selectedGroupIdState = '';
      this.selectedNodeNameState = '';
      this.expandedGroupIds = [];
    }
    this.localTick += 1;
    this.refreshTabNodesSource();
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

  private currentGroupLabel(): string {
    const group: ProxyGroupItem | null = this.getCurrentGroup();
    return group === null ? '' : `${group.name} (${group.groupType})`;
  }

  private getProxyGroupsReactive(): ProxyGroupItem[] {
    const _tick: number = this.localTick + this.revisionTick + this.selectedGroupIdState.length + this.selectedNodeNameState.length;
    return _tick >= 0 ? this.store.proxyGroups : [];
  }

  private isTabViewStyle(): boolean {
    const _tick: number = this.localTick + this.revisionTick;
    return _tick >= 0 && this.store.proxiesViewStyle === 'tab';
  }

  private getGroupSelectedName(grp: ProxyGroupItem): string {
    const _tick: number = this.localTick + this.revisionTick + this.selectedNodeNameState.length;
    const freshGrp: ProxyGroupItem | null = this.store.getGroupById(grp.id);
    return _tick >= 0 && freshGrp !== null ? freshGrp.selectedName : grp.selectedName;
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

  private handleSelectNode(group: ProxyGroupItem, nodeName: string): void {
    this.store.selectProxyInGroup(group.id, nodeName);
    if (this.store.lastOperationError.length > 0) {
      try {
        this.getUIContext().getPromptAction().showToast({ message: this.store.lastOperationError, duration: 2500 });
      } catch (e) {
        // ignore
      }
      return;
    }
    this.selectedGroupIdState = group.id;
    this.selectedNodeNameState = nodeName;
    this.localTick += 1;
    try {
      this.getUIContext().getPromptAction().showToast({
        message: `${group.name} → ${nodeName}`,
        duration: 1200
      });
    } catch (e) {
      // ignore
    }
  }

  private handleImportQuickNodes(entries: ClashProxyEntry[], insertPosition: 'prepend' | 'append'): void {
    const profileId: string = this.store.currentProfileId;
    if (profileId.length === 0) {
      try {
        this.getUIContext().getPromptAction().showToast({ message: '请先添加配置', duration: 2000 });
      } catch (_toastErr) {
        // ignore
      }
      return;
    }
    const err: string = this.store.importNodesToProfile(profileId, insertPosition, entries);
    if (err.length > 0) {
      try {
        this.getUIContext().getPromptAction().showToast({ message: err, duration: 2800 });
      } catch (_toastErr) {
        // ignore
      }
      return;
    }
    this.showAddNodePanel = false;
    this.syncStateFromStore();
    try {
      const posLabel: string = insertPosition === 'prepend' ? '前置' : '后置';
      this.getUIContext().getPromptAction().showToast({
        message: `已添加 ${entries.length} 个${posLabel}节点`,
        duration: 1800
      });
    } catch (_toastErr) {
      // ignore
    }
  }

  private openChainModeWithConfirm(): void {
    if (this.store.chainWarningAcknowledged) {
      this.showChainPanel = true;
      return;
    }
    try {
      this.getUIContext().showAlertDialog({
        title: '链式代理',
        message: '链式代理会显著降低网速。如果您没有明确的业务需求，或不了解此项配置，请保持关闭。',
        primaryButton: {
          value: '保持关闭',
          action: (): void => {}
        },
        secondaryButton: {
          value: '我明白，开启',
          action: (): void => {
            this.store.setChainWarningAcknowledged(true);
            this.showChainPanel = true;
          }
        }
      });
    } catch (_dialogErr) {
      this.store.setChainWarningAcknowledged(true);
      this.showChainPanel = true;
    }
  }

  private async exitChainMode(): Promise<void> {
    if (this.store.chainConnected) {
      if (this.store.vpnEnabled) {
        await this.store.disconnectProxyChainAsync();
      } else {
        this.store.disconnectProxyChain();
      }
    }
    this.showChainPanel = false;
  }

  private getFilteredNodesForGroup(group: ProxyGroupItem): ProxyNodeItem[] {
    const _tick: number = this.localTick + this.revisionTick + this.selectedGroupIdState.length + this.selectedNodeNameState.length;
    const freshGroup: ProxyGroupItem = (_tick >= 0 ? this.store.getGroupById(group.id) : null) ?? group;
    const result: ProxyNodeItem[] = [];
    const kw: string = this.searchKeyword.trim().toLowerCase();
    for (let i = 0; i < freshGroup.nodeNames.length; i++) {
      const memberName: string = freshGroup.nodeNames[i];
      let node: ProxyNodeItem | null = this.store.getNodeByName(memberName);
      if (node === null) {
        // Might be another group referenced inside this group (e.g. Auto / Fallback / DIRECT)
        node = {
          id: `node_${freshGroup.id}_${i}_${memberName}`,
          name: memberName,
          protocol: memberName === 'DIRECT' || memberName === 'REJECT' ? memberName : 'Group',
          regionCode: YamlProfileParser.inferRegionFromName(memberName),
          server: '',
          port: 0,
          udp: true,
          delayMs: 0,
          isTesting: false,
          providerName: 'Profile'
        };
      }
      if (this.store.hideTimeoutProxies && node.delayMs < 0) {
        continue;
      }
      if (this.onlyFavorites && !this.store.isNodeFavorite(node.name)) {
        continue;
      }
      if (this.protocolFilter !== 'ALL' && node.protocol !== this.protocolFilter) {
        continue;
      }
      if (this.regionFilter !== 'ALL' && node.regionCode !== this.regionFilter) {
        continue;
      }
      if (kw.length > 0 && !node.name.toLowerCase().includes(kw) && !node.protocol.toLowerCase().includes(kw)) {
        continue;
      }
      result.push(node);
    }

    if (this.store.proxiesSortKind === 'delay') {
      result.sort((a: ProxyNodeItem, b: ProxyNodeItem): number => {
        const fa: number = this.store.isNodeFavorite(a.name) ? 0 : 1;
        const fb: number = this.store.isNodeFavorite(b.name) ? 0 : 1;
        if (fa !== fb) { return fa - fb; }
        const da: number = a.delayMs <= 0 ? 999999 : a.delayMs;
        const db: number = b.delayMs <= 0 ? 999999 : b.delayMs;
        return da - db;
      });
    } else if (this.store.proxiesSortKind === 'name') {
      result.sort((a: ProxyNodeItem, b: ProxyNodeItem): number => {
        const fa: number = this.store.isNodeFavorite(a.name) ? 0 : 1;
        const fb: number = this.store.isNodeFavorite(b.name) ? 0 : 1;
        if (fa !== fb) { return fa - fb; }
        return a.name.localeCompare(b.name);
      });
    } else {
      result.sort((a: ProxyNodeItem, b: ProxyNodeItem): number => {
        const fa: number = this.store.isNodeFavorite(a.name) ? 0 : 1;
        const fb: number = this.store.isNodeFavorite(b.name) ? 0 : 1;
        return fa - fb;
      });
    }

    return result;
  }

  private isGroupExpanded(groupId: string): boolean {
    return this.expandedGroupIds.includes(groupId);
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
  }

  @Builder
  mainHeader() {
    if (this.useWorkspace()) {
      Row({ space: 10 }) {
        Column({ space: 4 }) {
          Text(I18n.t('proxies', this.store.localeLang))
            .fontSize(TypeScale.NUMBER)
            .fontWeight(FontWeight.Bold)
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
              placeholder: this.store.localeLang === 'en_US' ? 'Search nodes or protocol…' : '搜索代理节点或协议…',
              text: this.searchKeyword
            })
              .id('workspace-search-proxies')
              .layoutWeight(1)
              .height(42)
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
          .height(42)
          .backgroundColor(this.palette.card)
          .borderRadius(21)

          Button(this.store.localeLang === 'en_US' ? 'Chain' : '链式')
            .id('open-proxy-chain-workspace')
            .fontSize(TypeScale.SUB)
            .height(40)
            .padding({ left: 14, right: 14 })
            .borderRadius(20)
            .fontColor(this.palette.primaryText)
            .backgroundColor(this.palette.primarySoft)
            .hoverEffect(HoverEffect.Highlight)
            .onClick((): void => { this.openChainModeWithConfirm(); })

          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(16)
              .fontColor([this.showAddNodePanel ? this.palette.primary : this.palette.onSurface])
          }
          .width(40)
          .height(40)
          .padding(0)
          .backgroundColor(this.showAddNodePanel ? this.palette.primarySoft : this.palette.card)
          .hoverEffect(HoverEffect.Highlight)
          .accessibilityText(this.store.localeLang === 'en_US' ? 'Import nodes' : '导入节点')
          .onClick((): void => {
            this.showAddNodePanel = !this.showAddNodePanel;
          })

          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
              .fontSize(16)
              .fontColor([this.showStylePanel ? this.palette.primary : this.palette.onSurface])
          }
          .width(40)
          .height(40)
          .padding(0)
          .backgroundColor(this.showStylePanel ? this.palette.primarySoft : this.palette.card)
          .hoverEffect(HoverEffect.Highlight)
          .accessibilityText(this.store.localeLang === 'en_US' ? 'Filter and view options' : '筛选与视图选项')
          .onClick((): void => {
            this.showStylePanel = !this.showStylePanel;
          })

          if (this.getCurrentGroup() !== null) {
            Button({ type: ButtonType.Normal }) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.bolt_fill'))
                  .fontSize(15)
                  .fontColor([this.palette.onPrimary])
                  .rotate({ angle: this.getCurrentGroup()?.isTestingGroup ? 360 : 0 })
                  .animation({ duration: 500, curve: Curve.EaseInOut })
                Text(this.getCurrentGroup()?.isTestingGroup
                  ? (this.store.localeLang === 'en_US' ? 'Testing…' : '测速中')
                  : (this.store.localeLang === 'en_US' ? 'Test Delay' : '测速'))
                  .fontSize(TypeScale.SUB)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.onPrimary)
              }
              .padding({ left: 16, right: 16 })
            }
            .height(42)
            .borderRadius(21)
            .backgroundColor(this.palette.primary)
            .hoverEffect(HoverEffect.Highlight)
            .onClick((): void => {
              const grp: ProxyGroupItem | null = this.getCurrentGroup();
              if (grp !== null) {
                this.store.testGroupDelays(grp.id);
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
      Row({ space: 10 }) {
        Text(I18n.t('proxies', this.store.localeLang))
          .fontSize(TypeScale.NUMBER)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
          .layoutWeight(1)

        if (this.hasActiveGroups() || this.store.profiles.length > 0) {
          Button(this.store.localeLang === 'en_US' ? 'Chain' : '链式', {
            type: ButtonType.Normal,
            buttonStyle: ButtonStyleMode.TEXTUAL
          })
            .id('open-proxy-chain')
            .fontSize(TypeScale.CAPTION)
            .fontWeight(FontWeight.Medium)
            .height(34)
            .padding({ left: 12, right: 12 })
            .borderRadius(17)
            .fontColor(ImmersiveTitleStyle.foreground(this.palette, this.liquidGlassEnabled, false))
            .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, false))
            .systemMaterial(ImmersiveTitleStyle.material(this.palette, this.liquidGlassEnabled, false))
            .onClick((): void => { this.openChainModeWithConfirm(); })
          if (this.getCurrentGroup() !== null) {
            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.bolt_fill'))
                .fontSize(15)
                .fontColor([ImmersiveTitleStyle.foreground(this.palette, this.liquidGlassEnabled, true)])
                .rotate({ angle: this.getCurrentGroup()?.isTestingGroup ? 360 : 0 })
                .animation({ duration: 500, curve: Curve.EaseInOut })
              Text(this.getCurrentGroup()?.isTestingGroup
                ? (this.store.localeLang === 'en_US' ? 'Testing...' : '测速中')
                : (this.store.localeLang === 'en_US' ? 'Test' : '测速'))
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
              const grp: ProxyGroupItem | null = this.getCurrentGroup();
              if (grp !== null) {
                this.store.testGroupDelays(grp.id);
              }
            })
          }

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(16)
              .fontColor([this.showAddNodePanel ? this.palette.primary : this.palette.onSurface])
          }
          .width(34)
          .height(34)
          .borderRadius(17)
          .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, false))
          .systemMaterial(ImmersiveTitleStyle.material(this.palette, this.liquidGlassEnabled, false))
          .onClick((): void => {
            this.showAddNodePanel = !this.showAddNodePanel;
          })

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.magnifyingglass'))
              .fontSize(16)
              .fontColor([this.showSearchBar ? this.palette.primary : this.palette.onSurface])
          }
          .width(34)
          .height(34)
          .borderRadius(17)
          .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, false))
          .systemMaterial(ImmersiveTitleStyle.material(this.palette, this.liquidGlassEnabled, false))
          .onClick((): void => {
            this.showSearchBar = !this.showSearchBar;
            if (!this.showSearchBar) {
              this.searchKeyword = '';
            }
          })

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
              .fontSize(16)
              .fontColor([this.showStylePanel ? this.palette.primary : this.palette.onSurface])
          }
          .width(34)
          .height(34)
          .borderRadius(17)
          .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, false))
          .systemMaterial(ImmersiveTitleStyle.material(this.palette, this.liquidGlassEnabled, false))
          .onClick((): void => {
            this.showStylePanel = !this.showStylePanel;
          })
        }
      }
      .width('100%')
      .padding({ left: 18, right: 18 })
      .alignItems(VerticalAlign.Center)
    }
  }

  @Builder
  chainHeader() {
    Row({ space: 10 }) {
      ImmersiveBackButton({
        palette: this.palette,
        immersiveEnabled: this.liquidGlassEnabled,
        onBack: (): void => {
          this.exitChainMode();
        }
      })

      Text('链式代理模式')
        .fontSize(TypeScale.NUMBER)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette.onSurface)
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 18, right: 18 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  chainBody() {
    Column() {
      Column() {
        ProxyChainPanel({
          palette: this.palette,
          revisionTick: this.localTick + this.revisionTick,
          onExitChainMode: (): void => {
            this.exitChainMode();
          }
        })
          .layoutWeight(1)
          .width('100%')
      }
      .width('100%')
      .constraintSize({ maxWidth: this.useWorkspace() ? WORKSPACE_TOOL_MAX_WIDTH : '100%' })
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  pageBody() {
    Column({ space: 12 }) {
      if (!this.hasActiveGroups()) {
        Column({ space: 12 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.globe_badge_heart'))
              .fontSize(34)
              .fontColor([this.palette.onSurfaceVariant])
          }
          .width(76)
          .height(76)
          .borderRadius(Radius.SHEET)
          .backgroundColor(this.palette.card)

          Text(this.store.localeLang === 'en_US' ? 'No Proxies' : '暂无代理')
            .fontSize(TypeScale.TITLE)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.onSurface)

          Text(this.store.localeLang === 'en_US'
            ? 'Add a profile to get started'
            : '添加一个配置文件后即可开始使用')
            .fontSize(TypeScale.SUB)
            .fontColor(this.palette.onSurfaceVariant)

          Button() {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.plus'))
                .fontSize(15)
                .fontColor([this.palette.onPrimary])
              Text(this.store.localeLang === 'en_US' ? 'Add Profile' : '添加配置')
                .fontSize(TypeScale.BODY)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.onPrimary)
            }
          }
          .height(42)
          .padding({ left: 20, right: 20 })
          .backgroundColor(this.palette.primary)
          .borderRadius(21)
          .margin({ top: 6 })
          .onClick((): void => {
            this.onGoAddProfile();
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .padding({ bottom: 80 })
      } else {
        // Optional Add Node / Import Share Link panel (matches clash-verge-rev URI & SOCKS5 importer)
        if (this.showAddNodePanel) {
          Column({ space: 10 }) {
            Text('导入节点至当前配置（前置 / 后置）')
              .fontSize(TypeScale.BODY)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.onSurface)

            NodeImportPanel({
              palette: this.palette,
              singleButtonMode: false,
              onImportEntries: (entries: ClashProxyEntry[], insertPosition: 'prepend' | 'append'): void => {
                this.handleImportQuickNodes(entries, insertPosition);
              }
            })
          }
          .width(this.useWorkspace() ? '100%' : '92%')
          .constraintSize({ maxWidth: this.useWorkspace() ? WORKSPACE_MAX_WIDTH : '100%' })
          .padding(16)
          .backgroundColor(this.palette.card)
          .borderRadius(Radius.XL)
          .alignItems(HorizontalAlign.Start)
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
          .borderRadius(Radius.XL)
        }

        if (this.showStylePanel) {
          Column({ space: 10 }) {
            Row({ space: 8 }) {
              Text(this.store.localeLang === 'en_US' ? 'Style' : '风格')
                .fontSize(TypeScale.SUB)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.onSurfaceVariant)
                .width(64)

              ForEach(
                ['tab', 'list'],
                (st: string) => {
                  Text(st === 'tab' ? '标签页' : '列表')
                    .fontSize(TypeScale.CAPTION)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.store.proxiesViewStyle === st ? this.palette.onPrimary : this.palette.onSurface)
                    .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                    .backgroundColor(this.store.proxiesViewStyle === st ? this.palette.primary : this.palette.block)
                    .borderRadius(Radius.M)
                    .onClick((): void => {
                      this.store.proxiesViewStyle = st as ProxiesViewStyle;
                      this.store.notify();
                    })
                },
                (st: string): string => `${st}_${this.store.proxiesViewStyle}`
              )
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Row({ space: 8 }) {
              Text(this.store.localeLang === 'en_US' ? 'Sort' : '排序')
                .fontSize(TypeScale.SUB)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.onSurfaceVariant)
                .width(64)

              ForEach(
                ['none', 'delay', 'name'],
                (sk: string) => {
                  Text(sk === 'none' ? '默认' : sk === 'delay' ? '延迟' : '名称')
                    .fontSize(TypeScale.CAPTION)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.store.proxiesSortKind === sk ? this.palette.onPrimary : this.palette.onSurface)
                    .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                    .backgroundColor(this.store.proxiesSortKind === sk ? this.palette.primary : this.palette.block)
                    .borderRadius(Radius.M)
                    .onClick((): void => {
                      this.store.proxiesSortKind = sk as ProxiesSortKind;
                      this.store.notify();
                    })
                },
                (sk: string): string => `${sk}_${this.store.proxiesSortKind}`
              )

              Blank()

              Row({ space: 6 }) {
                Text('隐藏超时')
                  .fontSize(TypeScale.CAPTION)
                  .fontColor(this.palette.onSurfaceVariant)
                Toggle({ type: ToggleType.Switch, isOn: this.store.hideTimeoutProxies })
                  .selectedColor(this.palette.primary)
                  .onChange((val: boolean): void => {
                    this.store.hideTimeoutProxies = val;
                    this.store.notify();
                  })
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (this.getCurrentGroup() !== null) {
              Row({ space: 8 }) {
                Text(this.store.localeLang === 'en_US' ? 'Filter' : '筛选')
                  .fontSize(TypeScale.SUB)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.onSurfaceVariant)
                  .width(64)

                Text(this.store.localeLang === 'en_US' ? '★ Favorites' : '★ 仅收藏')
                  .fontSize(TypeScale.CAPTION)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.onlyFavorites ? this.palette.onPrimary : this.palette.onSurface)
                  .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                  .backgroundColor(this.onlyFavorites ? this.palette.primary : this.palette.block)
                  .borderRadius(Radius.M)
                  .onClick((): void => {
                    this.onlyFavorites = !this.onlyFavorites;
                  })

                if (this.protocolFilter !== 'ALL' || this.regionFilter !== 'ALL' || this.onlyFavorites) {
                  Text(this.store.localeLang === 'en_US' ? 'Reset' : '重置')
                    .fontSize(TypeScale.CAPTION)
                    .fontColor(this.palette.primaryText)
                    .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                    .onClick((): void => {
                      this.onlyFavorites = false;
                      this.protocolFilter = 'ALL';
                      this.regionFilter = 'ALL';
                    })
                }
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              if (this.availableProtocols(this.getCurrentGroup()).length > 2) {
                Scroll() {
                  Row({ space: 6 }) {
                    ForEach(
                      this.availableProtocols(this.getCurrentGroup()),
                      (proto: string) => {
                        Text(proto === 'ALL' ? (this.store.localeLang === 'en_US' ? 'All Protocols' : '全部协议') : proto)
                          .fontSize(TypeScale.CAPTION)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.protocolFilter === proto ? this.palette.onPrimary : this.palette.onSurface)
                          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                          .backgroundColor(this.protocolFilter === proto ? this.palette.primary : this.palette.block)
                          .borderRadius(Radius.M)
                          .onClick((): void => {
                            this.protocolFilter = proto;
                          })
                      },
                      (proto: string): string => `proto_${proto}_${this.protocolFilter === proto}`
                    )
                  }
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .align(Alignment.Start)
                .width('100%')
              }

              if (this.availableRegions(this.getCurrentGroup()).length > 2) {
                Scroll() {
                  Row({ space: 6 }) {
                    ForEach(
                      this.availableRegions(this.getCurrentGroup()),
                      (region: string) => {
                        Text(region === 'ALL' ? (this.store.localeLang === 'en_US' ? 'All Regions' : '全部地区') : region)
                          .fontSize(TypeScale.CAPTION)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.regionFilter === region ? this.palette.onPrimary : this.palette.onSurface)
                          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                          .backgroundColor(this.regionFilter === region ? this.palette.primary : this.palette.block)
                          .borderRadius(Radius.M)
                          .onClick((): void => {
                            this.regionFilter = region;
                          })
                      },
                      (region: string): string => `reg_${region}_${this.regionFilter === region}`
                    )
                  }
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .align(Alignment.Start)
                .width('100%')
              }
            }
          }
          .width(this.useWorkspace() ? '100%' : '92%')
          .constraintSize({ maxWidth: this.useWorkspace() ? WORKSPACE_MAX_WIDTH : '100%' })
          .padding(ResponsiveLayout.cardPadding(this.windowWidthVp))
          .backgroundColor(this.palette.card)
          .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
        }

        if (this.isTabViewStyle()) {
          // Group Choice Chips Row
          Scroll() {
            Row({ space: 8 }) {
              ForEach(
                this.getProxyGroupsReactive(),
                (grp: ProxyGroupItem) => {
                  ProxyGroupChipItem({
                    groupId: grp.id,
                    groupName: grp.name,
                    groupType: grp.groupType,
                    isSelected: this.selectedGroupIdState === grp.id,
                    palette: this.palette,
                    onSelectGroup: (groupId: string): void => {
                      const nextGrp: ProxyGroupItem | null = this.store.getGroupById(groupId);
                      this.store.selectCurrentGroup(groupId);
                      if (nextGrp !== null) {
                        this.selectedGroupIdState = nextGrp.id;
                        this.selectedNodeNameState = nextGrp.selectedName;
                        this.lastStoreGroupId = nextGrp.id;
                        this.localTick += 1;
                      }
                    }
                  })
                },
                (grp: ProxyGroupItem): string => grp.id
              )
            }
            .padding({
              left: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : 18,
              right: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : 18
            })
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .align(Alignment.Start)
          .width('100%')
          .constraintSize({ maxWidth: this.useWorkspace() ? WORKSPACE_MAX_WIDTH : '100%' })

          // Active Group Selected Node Indicator Bar + Inline Workspace Sort/Favorite + Fastest Pick
          Row({ space: 8 }) {
            Text(this.currentGroupLabel())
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

            if (this.useWorkspace() && this.bodyWidth() >= 680) {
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
                    .fontColor(this.store.proxiesSortKind === sk ? this.palette.onPrimary : this.palette.onSurfaceVariant)
                    .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                    .backgroundColor(this.store.proxiesSortKind === sk ? this.palette.primary : this.palette.card)
                    .borderRadius(Radius.M)
                    .hoverEffect(HoverEffect.Highlight)
                    .onClick((): void => {
                      this.store.proxiesSortKind = sk as ProxiesSortKind;
                      this.store.notify();
                    })
                },
                (sk: string): string => `ws_sort_${sk}_${this.store.proxiesSortKind}`
              )

              Text(this.store.localeLang === 'en_US' ? '★ Fav' : '★ 收藏')
                .fontSize(TypeScale.CAPTION)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.onlyFavorites ? this.palette.onPrimary : this.palette.onSurfaceVariant)
                .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                .backgroundColor(this.onlyFavorites ? this.palette.primary : this.palette.card)
                .borderRadius(Radius.M)
                .hoverEffect(HoverEffect.Highlight)
                .onClick((): void => {
                  this.onlyFavorites = !this.onlyFavorites;
                })
            }

            Text(this.store.localeLang === 'en_US' ? 'Fastest' : '选最快')
              .fontSize(TypeScale.CAPTION)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.primaryText)
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .backgroundColor(this.palette.primarySoft)
              .borderRadius(Radius.M)
              .hoverEffect(HoverEffect.Highlight)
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
          .alignItems(VerticalAlign.Center)

          // Virtualized Nodes Grid (LazyForEach + cachedCount)
          if (this.tabNodesCount === 0) {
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
            Grid() {
              LazyForEach(
                this.tabNodesSource,
                (node: ProxyNodeItem) => {
                  GridItem() {
                    ProxyNodeCardItem({
                      nodeName: node.name,
                      nodeProtocol: node.protocol,
                      nodeRegion: node.regionCode,
                      nodeDelayMs: this.getNodeDelay(node),
                      nodeIsTesting: this.getNodeIsTesting(node),
                      isSelected: this.selectedNodeNameState === node.name,
                      isFavorite: this.store.isNodeFavorite(node.name),
                      isCompactCard: this.store.proxyCardSize === 'min',
                      palette: this.palette,
                      onSelectNode: (targetName: string): void => {
                        const grp: ProxyGroupItem | null = this.getCurrentGroup();
                        if (grp !== null) {
                          this.handleSelectNode(grp, targetName);
                        }
                      },
                      onTestNodeDelay: (targetName: string): void => {
                        this.store.testSingleNodeDelay(targetName);
                      },
                      onToggleFavorite: (targetName: string): void => {
                        this.store.toggleFavoriteNode(targetName);
                        this.localTick += 1;
                      },
                      onInspectNode: (targetName: string): void => {
                        this.inspectedNodeName = targetName;
                      }
                    })
                  }
                },
                (node: ProxyNodeItem): string =>
                  `${this.selectedGroupIdState}_${node.id}_${node.delayMs}_${node.isTesting}_${this.selectedNodeNameState === node.name}_${this.store.isNodeFavorite(node.name)}_${this.store.proxyCardSize}`
              )
            }
            .cachedCount(6)
            .columnsTemplate(this.useWorkspace()
              ? WorkspaceLayout.proxyColumnsTemplate(this.bodyWidth(), this.store.proxyCardSize === 'min')
              : ResponsiveLayout.proxyColumnsTemplate(this.windowWidthVp))
            .columnsGap(this.useWorkspace() ? 12 : 10)
            .rowsGap(this.useWorkspace() ? 12 : 10)
            .scrollBar(this.useWorkspace() ? BarState.Auto : BarState.Off)
            .layoutWeight(1)
            .width('100%')
            .constraintSize({ maxWidth: this.useWorkspace() ? WORKSPACE_MAX_WIDTH : '100%' })
            .padding({
              left: this.useWorkspace()
                ? WorkspaceLayout.padding(this.windowWidthVp)
                : ResponsiveLayout.horizontalPadding(this.windowWidthVp),
              right: this.useWorkspace()
                ? WorkspaceLayout.padding(this.windowWidthVp)
                : ResponsiveLayout.horizontalPadding(this.windowWidthVp),
              bottom: this.railWidth() > 0
                ? 32 + this.bottomInset
                : ResponsiveLayout.bottomContentPadding(this.windowWidthVp, this.bottomInset)
            })
          }
        } else {
          // Grouped List View
          Scroll() {
            Column({ space: 12 }) {
              ForEach(
                this.getProxyGroupsReactive(),
                (grp: ProxyGroupItem) => {
                  ProxyGroupListCard({
                    groupId: grp.id,
                    groupName: grp.name,
                    groupType: grp.groupType,
                    iconText: grp.iconText,
                    selectedNodeName: this.getGroupSelectedName(grp),
                    isExpanded: this.isGroupExpanded(grp.id),
                    searchKeyword: this.searchKeyword,
                    proxiesSortKind: this.store.proxiesSortKind,
                    hideTimeoutProxies: this.store.hideTimeoutProxies,
                    isCompactCard: this.store.proxyCardSize === 'min',
                    revisionTick: this.localTick + this.revisionTick,
                    palette: this.palette,
                    onToggleExpand: (groupId: string): void => {
                      this.toggleGroupExpand(groupId);
                    },
                    onSelectNode: (groupId: string, targetName: string): void => {
                      const freshGrp: ProxyGroupItem | null = this.store.getGroupById(groupId);
                      if (freshGrp !== null) {
                        this.handleSelectNode(freshGrp, targetName);
                      }
                    },
                    onTestNodeDelay: (targetName: string): void => {
                      this.store.testSingleNodeDelay(targetName);
                    },
                    onToggleFavorite: (targetName: string): void => {
                      this.store.toggleFavoriteNode(targetName);
                      this.localTick += 1;
                    },
                    onInspectNode: (targetName: string): void => {
                      this.inspectedNodeName = targetName;
                    }
                  })
                },
                (grp: ProxyGroupItem): string => grp.id
              )
            }
            .width('100%')
            .constraintSize({ maxWidth: this.useWorkspace() ? WORKSPACE_MAX_WIDTH : '100%' })
            .padding({
              left: this.useWorkspace()
                ? WorkspaceLayout.padding(this.windowWidthVp)
                : ResponsiveLayout.horizontalPadding(this.windowWidthVp),
              right: this.useWorkspace()
                ? WorkspaceLayout.padding(this.windowWidthVp)
                : ResponsiveLayout.horizontalPadding(this.windowWidthVp),
              bottom: this.railWidth() > 0
                ? 32 + this.bottomInset
                : ResponsiveLayout.bottomContentPadding(this.windowWidthVp, this.bottomInset)
            })
          }
          .scrollBar(this.useWorkspace() ? BarState.Auto : BarState.Off)
          .layoutWeight(1)
          .width('100%')
          .align(Alignment.Top)
        }
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  proxiesNavDestination(name: string) {
    if (name === 'chain') {
      ImmersiveNavDestination({
        palette: this.palette,
        immersiveEnabled: this.liquidGlassEnabled,
        scrollUnderTitle: false,
        revisionTick: this.localTick,
        header: (): void => { this.chainHeader(); },
        bodyContent: (): void => { this.chainBody(); },
        onBackRequest: (): boolean => {
          if (BackNavigationCoordinator.dispatch('chainModal')) {
            return true;
          }
          this.exitChainMode();
          return true;
        }
      })
    }
  }

  @Builder
  nodeDetailOverlay(node: ProxyNodeItem | null) {
    if (node !== null) {
      Stack({ alignContent: ResponsiveLayout.isCompact(this.windowWidthVp) ? Alignment.Bottom : Alignment.Center }) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(this.palette.scrim)
          .onClick((): void => { this.inspectedNodeName = ''; })

        Column({ space: 12 }) {
          Row({ space: 10 }) {
            Text(this.inspectedNodeName)
              .fontSize(TypeScale.TITLE)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.onSurface)
              .layoutWeight(1)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.xmark'))
                .fontSize(14)
                .fontColor([this.palette.onSurfaceVariant])
            }
            .width(30).height(30).borderRadius(15).backgroundColor(this.palette.block)
            .onClick((): void => { this.inspectedNodeName = ''; })
          }
          .width('100%')

          Column({ space: 8 }) {
            Row() {
              Text(this.store.localeLang === 'en_US' ? 'Protocol' : '协议')
                .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
              Blank()
              Text(node.protocol)
                .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium).fontColor(this.palette.onSurface)
            }.width('100%')
            Row() {
              Text(this.store.localeLang === 'en_US' ? 'Server' : '服务器地址')
                .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
              Blank()
              Text(node.server.length > 0
                ? `${node.server}:${node.port}`
                : '—')
                .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium).fontColor(this.palette.onSurface)
                .copyOption(CopyOptions.LocalDevice)
            }.width('100%')
            Row() {
              Text(this.store.localeLang === 'en_US' ? 'Region / UDP' : '地区 / UDP')
                .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
              Blank()
              Text(`${node.regionCode} · ${node.udp ? 'UDP' : 'TCP-only'}`)
                .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium).fontColor(this.palette.onSurface)
            }.width('100%')
            Row() {
              Text(this.store.localeLang === 'en_US' ? 'Delay' : '最近延迟')
                .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
              Blank()
              Text(node.delayMs > 0
                ? `${node.delayMs} ms`
                : (node.delayMs < 0 ? 'Timeout' : '未测速'))
                .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
                .fontColor(ThemeManager.delayColor(node.delayMs, this.palette))
                .fontFeature('"tnum" on')
            }.width('100%')
          }
          .width('100%').padding(14).backgroundColor(this.palette.block).borderRadius(ResponsiveLayout.innerBlockRadius(this.windowWidthVp))

          Row({ space: 8 }) {
            Button(this.store.isNodeFavorite(this.inspectedNodeName)
              ? (this.store.localeLang === 'en_US' ? 'Unstar' : '取消收藏')
              : (this.store.localeLang === 'en_US' ? '★ Favorite' : '★ 收藏'))
              .layoutWeight(1).height(40).fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
              .fontColor(this.palette.onSurface).backgroundColor(this.palette.block)
              .onClick((): void => {
                this.store.toggleFavoriteNode(this.inspectedNodeName);
                this.localTick += 1;
              })
            Button(this.store.localeLang === 'en_US' ? 'Test Delay' : '立即测速')
              .layoutWeight(1).height(40).fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
              .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
              .onClick((): void => {
                this.store.testSingleNodeDelay(this.inspectedNodeName);
              })
            Button(this.store.localeLang === 'en_US' ? 'Select' : '选用节点')
              .layoutWeight(1).height(40).fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
              .fontColor(this.palette.onPrimary).backgroundColor(this.palette.primary)
              .onClick((): void => {
                const grp: ProxyGroupItem | null = this.getCurrentGroup();
                if (grp !== null) {
                  this.handleSelectNode(grp, this.inspectedNodeName);
                }
                this.inspectedNodeName = '';
              })
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxWidth: ResponsiveLayout.sheetMaxWidth(this.windowWidthVp) })
        .padding({
          left: 20,
          right: 20,
          top: 18,
          bottom: ResponsiveLayout.isCompact(this.windowWidthVp) ? 26 + this.bottomInset : 22
        })
        .margin(ResponsiveLayout.isCompact(this.windowWidthVp) ? 0 : 20)
        .backgroundColor(this.palette.card)
        .borderRadius(ResponsiveLayout.isCompact(this.windowWidthVp)
          ? { topLeft: 28, topRight: 28 }
          : 26)
      }
      .width('100%')
      .height('100%')
      .zIndex(30)
    }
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
        },
        onNavBarVisibilityChange: (isVisible: boolean): void => {
          if (isVisible && this.proxiesNavStack.size() === 0 && this.showChainPanel) {
            this.exitChainMode();
          }
        }
      })
      this.nodeDetailOverlay(this.inspectedNodeName.length > 0 ? this.store.getNodeByName(this.inspectedNodeName) : null)
    }
    .width('100%')
    .height('100%')
  }
}
