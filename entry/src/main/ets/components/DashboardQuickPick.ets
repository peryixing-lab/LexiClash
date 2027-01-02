import { ImmersiveTitleStyle } from '../common/ImmersiveTitleStyle';
import { LexiLazyDataSource } from '../common/LazyDataSource';
import { LexiMotion } from '../common/LexiMotion';
import { PresentationStyle } from '../common/PresentationStyle';
import { Radius, TypeScale } from '../common/DesignTokens';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { ProxyGroupItem, ProxyNodeItem } from '../core/CoreProtocol';
import { QuickFilter, QuickNodes } from '../core/QuickNodes';
import { AppStateStore } from '../store/AppStateStore';
import { DetailSegment, SheetHeading } from './DetailChrome';
import { MonitorSearchRow } from './MonitorControls';

@Component
export struct DashboardQuickPick {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @StorageProp('lexiWindowWidthVp') widthVp: number = 390;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop english: boolean = false;
  @Prop revisionTick: number = 0;
  @State private open: boolean = false;
  private store: AppStateStore = AppStateStore.getInstance();

  private groupLabel(): string {
    const group: ProxyGroupItem | undefined = this.revisionTick >= 0 ? this.store.quickGroup() : undefined;
    if (!group) { return ''; }
    return group.selectedName ? group.name + ' · ' + group.selectedName : group.name;
  }

  @Builder
  picker() {
    QuickNodeSheet({ palette: this.palette, english: this.english, onClose: (): void => { this.open = false; } })
  }

  build() {
    Column() {
      if (this.groupLabel()) {
        Divider().strokeWidth(0.5).color(this.palette.divider)
        Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
          Row({ space: 6 }) {
            Text(this.groupLabel()).layoutWeight(1).fontSize(TypeScale.SUB).fontColor(this.palette.onSurface)
              .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.english ? 'Quick switch' : '节点快切').fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
              .fontColor(this.palette.primaryText)
            SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(12).fontColor([this.palette.onSurfaceVariant])
          }.width('100%')
        }
        .id('dashboard-quick-switch').width('100%').constraintSize({ minHeight: 44 })
        .padding({ top: 5, bottom: 5 }).backgroundColor(Color.Transparent)
        .accessibilityText((this.english ? 'Quick switch, ' : '节点快切，') + this.groupLabel())
        .clickEffect(LexiMotion.press(this.reduceMotion, 'row'))
        .onClick((): void => { this.open = true; })
      }
    }
    .width('100%')
    .bindSheet($$this.open, this.picker, PresentationStyle.windowSheet(this.getUIContext(), this.palette, this.widthVp, 'large', {
      canDismiss: (): boolean => !this.store.pendingProxyGroup
    }))
  }
}

@Component
struct QuickNodeSheet {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop english: boolean = false;
  onClose: () => void = (): void => {};
  private store: AppStateStore = AppStateStore.getInstance();
  private profileId: string = '';
  private groups: ProxyGroupItem[] = [];
  private options: SelectOption[] = [];
  private source: LexiLazyDataSource<string> = new LexiLazyDataSource<string>();
  private scroller: Scroller = new Scroller();
  @State private groupIndex: number = 0;
  @State private query: string = '';
  @State private filter: QuickFilter = 'all';
  @State private favorites: string[] = [];
  @State private pending: string = '';
  @State private error: string = '';
  @State private count: number = 0;

  aboutToAppear(): void {
    this.profileId = this.store.currentProfileId;
    const preferred: ProxyGroupItem | undefined = this.store.quickGroup();
    this.groups = this.store.proxyGroups.filter((group: ProxyGroupItem): boolean => QuickNodes.eligible(group));
    this.options = this.groups.map((group: ProxyGroupItem): SelectOption => { return { value: group.name }; });
    this.groupIndex = preferred ? Math.max(0, this.groups.indexOf(preferred)) : 0;
    this.favorites = this.store.favoriteNodeNames.slice();
    this.refresh(false);
  }

  private refresh(reset: boolean = true): void {
    const group: ProxyGroupItem | undefined = this.groups[this.groupIndex];
    const names: string[] = group ? this.store.quickChoices(group, this.filter, this.query) : [];
    this.count = names.length;
    this.source.replaceAll(names);
    if (reset && names.length) { this.scroller.scrollEdge(Edge.Top); }
  }

  private canAct(name: string): boolean {
    const group: ProxyGroupItem | undefined = this.groups[this.groupIndex];
    if (this.pending) { return false; }
    if (this.store.routeBusy) {
      this.error = this.english ? 'Connection update in progress.' : '正在更新连接，请稍后再试。';
      this.scroller.scrollEdge(Edge.Top);
      return false;
    }
    if (!group || this.store.chainConnected || this.profileId !== this.store.currentProfileId ||
      group !== this.store.getGroupById(group.id) || !QuickNodes.eligible(group) || !group.nodeNames.includes(name)) {
      this.error = this.english ? 'The route changed. Reopen Quick switch.' : '线路已变更，请重新打开节点快切。';
      this.scroller.scrollEdge(Edge.Top);
      return false;
    }
    this.error = '';
    return true;
  }

  private toggle(name: string): void {
    if (!this.canAct(name)) { return; }
    this.store.toggleFavoriteNode(name);
    this.favorites = this.store.favoriteNodeNames.slice();
    this.refresh(false);
  }

  private async choose(name: string): Promise<void> {
    if (!this.canAct(name)) { return; }
    const group: ProxyGroupItem = this.groups[this.groupIndex];
    if (group.selectedName === name) { this.onClose(); return; }
    this.pending = name;
    try {
      this.error = await this.store.selectProxyInGroup(group.id, name);
      if (this.error) { return; }
      if (this.profileId !== this.store.currentProfileId || this.store.getGroupById(group.id)?.selectedName !== name) {
        this.error = this.english ? 'The route changed. Reopen Quick switch.' : '线路已变更，请重新打开节点快切。';
        return;
      }
      this.store.selectCurrentGroup(group.id);
      try {
        this.getUIContext().getPromptAction().showToast({ message: (this.english ? 'Selected ' : '已选择 ') + name });
      } catch (_closed) {}
      this.onClose();
    } catch (_failure) {
      this.error = this.english ? 'Could not switch. Please try again.' : '未能切换节点，请重试。';
    } finally {
      this.pending = '';
      if (this.error) { this.scroller.scrollEdge(Edge.Top); }
    }
  }

  private hint(): string {
    const group: ProxyGroupItem | undefined = this.groups[this.groupIndex];
    if (this.error) { return this.error; }
    if (this.store.chainConnected) {
      return this.english ? 'Manage the active chain in Proxies.' : '正在使用代理链，请前往代理页管理。';
    }
    if (this.store.outboundMode === 'direct') {
      return this.english ? 'Saves the choice. Direct mode stays on.' : '当前为直连模式，选择后仅保存节点。';
    }
    if (group && group.groupType !== 'Selector') {
      return this.english ? 'Selecting a node pins it in this automatic group.' : '手动选择会在此自动策略组中固定节点。';
    }
    return '';
  }

  private emptyLabel(): string {
    if (this.query.trim()) { return this.english ? 'No matches in this group' : '当前组没有匹配的节点'; }
    if (this.filter === 'favorites') {
      return this.english ? 'Tap the star next to a node to save it here.' : '点按节点旁的星标，即可在这里查看收藏。';
    }
    return this.english ? 'Recent choices in this group appear here until the app closes.' :
      '切换节点后，这里会显示本次打开应用以来该组用过的节点。';
  }

  private metadata(node: ProxyNodeItem | null): string {
    if (!node) { return ''; }
    const delay: string = node.delayMs > 0 ? node.delayMs + ' ms' :
      (node.delayMs < 0 ? (this.english ? 'Failed' : '失败') : '');
    return delay ? node.protocol + ' · ' + delay : node.protocol;
  }

  @Builder
  segment(key: QuickFilter, label: string) {
    DetailSegment({ palette: this.palette, textLabel: label, selected: this.filter === key,
      onSelect: (): void => {
        if (this.filter !== key) { this.filter = key; this.refresh(); }
      }
    }).layoutWeight(1)
  }

  @Builder
  node(name: string) {
    Row({ space: 6 }) {
      Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
        Row({ space: 8 }) {
          Column({ space: 3 }) {
            Text(name).fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium).fontColor(this.palette.onSurface)
              .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            if (this.metadata(this.store.getNodeByName(name))) {
              Text(this.metadata(this.store.getNodeByName(name))).fontSize(TypeScale.CAPTION)
                .fontFeature('"tnum" on').fontColor(this.palette.onSurfaceVariant)
            }
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          if (this.pending === name) {
            LoadingProgress().width(18).height(18).color(this.palette.primaryText)
          } else if (this.groups[this.groupIndex].selectedName === name) {
            SymbolGlyph($r('sys.symbol.checkmark')).fontSize(17).fontWeight(FontWeight.Bold)
              .fontColor([this.palette.primaryText])
          }
        }.width('100%')
      }
      .layoutWeight(1).constraintSize({ minHeight: 54 }).padding({ top: 8, bottom: 8, left: 4, right: 4 })
      .borderRadius(Radius.S).backgroundColor(Color.Transparent)
      .accessibilityText(name).accessibilitySelected(this.groups[this.groupIndex].selectedName === name)
      .clickEffect(LexiMotion.press(this.reduceMotion, 'row'))
      .onClick((): void => { this.choose(name); })

      Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
        SymbolGlyph(this.favorites.includes(name) ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'))
          .fontSize(18).fontColor([this.favorites.includes(name) ? this.palette.primaryText : this.palette.onSurfaceVariant])
      }
      .width(44).height(44).borderRadius(Radius.M).padding(0).backgroundColor(Color.Transparent)
      .accessibilityText((this.favorites.includes(name) ? (this.english ? 'Remove favorite ' : '取消收藏 ') :
        (this.english ? 'Favorite ' : '收藏节点 ')) + name)
      .accessibilitySelected(this.favorites.includes(name))
      .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
      .onClick((): void => { this.toggle(name); })
    }.width('100%')
  }

  @Builder
  filters() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        Text(this.english ? 'Group' : '策略组').fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
        Select(this.options).id('quick-switch-group')
          .selected(this.groupIndex).value(this.groups[this.groupIndex].name)
          .layoutWeight(1).height(44).borderRadius(Radius.M)
          .backgroundColor(ImmersiveTitleStyle.selectBackground(this.palette, this.liquidGlassEnabled))
          .font({ size: TypeScale.SUB, weight: FontWeight.Medium }).fontColor(this.palette.onSurface)
          .optionFont({ size: TypeScale.SUB }).selectedOptionFont({ size: TypeScale.SUB })
          .menuSystemMaterial(ImmersiveTitleStyle.menuMaterial(this.palette, this.liquidGlassEnabled))
          .systemMaterial(ImmersiveTitleStyle.selectMaterial(
            this.palette, this.liquidGlassEnabled, this.reduceMotion
          ))
          .onSelect((index: number): void => {
            if (index === this.groupIndex || index < 0 || index >= this.groups.length) { return; }
            this.groupIndex = index;
            this.error = '';
            this.refresh();
          })
      }.width('100%')
      MonitorSearchRow({ palette: this.palette, inset: true, fullWidth: true,
        placeholderText: this.english ? 'Search nodes' : '搜索节点', keyword: this.query,
        onKeywordChange: (text: string): void => { this.query = text; this.refresh(); } })
      Row({ space: 4 }) {
        this.segment('all', this.english ? 'All' : '全部')
        this.segment('favorites', this.english ? 'Favorites' : '收藏')
        this.segment('recent', this.english ? 'Recent' : '最近')
      }.width('100%').padding(4).backgroundColor(this.palette.block).borderRadius(Radius.M)
      if (this.hint()) {
        Text(this.hint()).fontSize(TypeScale.SUB).width('100%')
          .fontColor(this.error ? this.palette.onErrorContainer : this.palette.onSurfaceVariant)
          .padding(this.error ? 10 : 0).backgroundColor(this.error ? this.palette.errorContainer : Color.Transparent)
          .borderRadius(Radius.S)
      }
    }.width('100%').padding({ bottom: 10 })
  }

  build() {
    Column({ space: 12 }) {
      SheetHeading({ palette: this.palette, english: this.english, titleText: this.english ? 'Quick switch' : '节点快切',
        canClose: !this.pending, onClose: (): void => { this.onClose(); } })
      if (this.groups.length > 0) {
        List({ scroller: this.scroller }) {
          ListItem() { this.filters() }
          LazyForEach(this.source, (name: string) => {
            ListItem() { this.node(name) }
          }, (name: string): string => this.groupIndex.toString() + ':' + name)
          if (!this.count) {
            ListItem() {
              Text(this.emptyLabel()).width('100%').padding(22).textAlign(TextAlign.Center)
                .fontSize(TypeScale.BODY).fontColor(this.palette.onSurfaceVariant)
            }
          }
        }
        .width('100%').layoutWeight(1).scrollBar(BarState.Auto).enabled(!this.pending)
        .divider({ strokeWidth: 0.5, color: this.palette.divider })
      } else {
        Text(this.english ? 'No available groups' : '暂无可选策略组').fontColor(this.palette.onSurfaceVariant)
      }
    }.width('100%').height('100%').padding({ left: 18, right: 18, top: 12, bottom: 24 })
  }
}
