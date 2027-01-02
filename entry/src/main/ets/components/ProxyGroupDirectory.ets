import { LexiMotion } from '../common/LexiMotion';
import { SheetHeading } from './DetailChrome';
import { PresentationStyle } from '../common/PresentationStyle';
import { Radius, TypeScale } from '../common/DesignTokens';
import { LexiLazyDataSource } from '../common/LazyDataSource';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import type { ProfileSubscriptionModel, ProxyGroupItem, ProxyNodeItem } from '../core/CoreProtocol';
import { GroupKindFilter, ProxyCatalog, ProxyFilter, ProxyGroupMatch, ProxyGroupSearch } from '../core/ProxyCatalog';
import { AppStateStore } from '../store/AppStateStore';

@Component
export struct ProxyGroupDirectory {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop english: boolean = false;
  @StorageProp('lexiKeyboardVisible') keyboardVisible: boolean = false;
  @Prop initialFilter: ProxyFilter;
  onOpen: (id: string, filter: ProxyFilter) => void = (_id: string, _filter: ProxyFilter): void => {};
  onClose: () => void = (): void => {};
  private store: AppStateStore = AppStateStore.getInstance();
  private profile: ProfileSubscriptionModel | null = null;
  private original: string = '';
  private alive: boolean = false;
  private generation: number = 0;
  private queryRevision: number = 0;
  private groups: ProxyGroupItem[] = [];
  private savedFavorites: string[] = [];
  private savedPicks: string[] = [];
  private delayRevision: number = -1;
  private timer: number = -1;
  private scroller: ListScroller = new ListScroller();
  private source: LexiLazyDataSource<ProxyGroupMatch> = new LexiLazyDataSource<ProxyGroupMatch>();
  private readonly kinds: GroupKindFilter[] = ['all', 'manual', 'automatic', 'balance'];
  @State private nodeQuery: string = '';
  @State private nameQuery: string = '';
  @State private favorites: boolean = false;
  @State private protocol: string = 'ALL';
  @State private region: string = 'ALL';
  @State private kind: GroupKindFilter = 'all';
  @State private busy: boolean = false;
  @State private switching: boolean = false;
  @State private count: number = 0;
  @State private matches: number = 0;
  @State private message: string = '';

  private listener: () => void = (): void => {
    if (!this.alive) { return; }
    if (!this.current()) { this.onClose(); return; }
    if (!this.switching && this.timer === -1 && this.needsRefresh()) { this.schedule(false); }
  };

  aboutToAppear(): void {
    this.alive = true;
    this.profile = this.store.getCurrentProfile();
    this.original = this.profile?.yamlContent ?? '';
    this.nodeQuery = this.initialFilter.keyword;
    this.protocol = this.initialFilter.protocol;
    this.region = this.initialFilter.region;
    this.favorites = this.initialFilter.onlyFavorites;
    this.store.subscribe(this.listener);
    this.schedule(true, 0);
  }

  aboutToDisappear(): void {
    this.alive = false;
    this.generation++;
    this.store.unsubscribe(this.listener);
    if (this.timer !== -1) { clearTimeout(this.timer); this.timer = -1; }
    this.profile = null;
    this.original = '';
    this.groups = [];
    this.savedFavorites = [];
    this.savedPicks = [];
  }

  private current(): boolean {
    return this.alive && this.profile !== null && this.store.getCurrentProfile() === this.profile &&
      this.profile.yamlContent === this.original;
  }

  private query(): ProxyFilter {
    return {
      keyword: this.nodeQuery, onlyFavorites: this.favorites, protocol: this.protocol, region: this.region,
      hideTimeout: this.store.hideTimeoutProxies
    };
  }

  private needsRefresh(): boolean {
    return this.groups !== this.store.proxyGroups || this.savedFavorites !== this.store.favoriteNodeNames ||
      this.delayRevision !== (this.store.hideTimeoutProxies ? this.store.nodeDelayRevision : -1) ||
      this.groups.some((group: ProxyGroupItem, index: number): boolean => group.selectedName !== this.savedPicks[index]);
  }

  private catalog(): ProxyCatalog {
    return new ProxyCatalog(this.query(), this.store.favoriteNodeNames,
      (name: string): ProxyNodeItem | null => this.store.getNodeByName(name));
  }

  private schedule(top: boolean, wait: number = 110): void {
    const id: number = ++this.generation;
    if (this.timer !== -1) { clearTimeout(this.timer); }
    if (top) { this.queryRevision++; this.message = ''; this.busy = true; }
    this.timer = setTimeout((): void => {
      this.timer = -1;
      this.update(id, top);
    }, wait);
  }

  private async update(id: number, top: boolean): Promise<void> {
    const current = (): boolean => this.current() && id === this.generation;
    try {
      this.groups = this.store.proxyGroups;
      this.savedFavorites = this.store.favoriteNodeNames;
      this.savedPicks = this.groups.map((group: ProxyGroupItem): string => group.selectedName);
      this.delayRevision = this.store.hideTimeoutProxies ? this.store.nodeDelayRevision : -1;
      const data: ProxyGroupSearch | null = await this.catalog().search(this.groups, this.nameQuery, this.kind, current);
      if (!data || !current()) { return; }
      this.source.replaceAll(data.groups);
      this.count = data.groups.length;
      this.matches = data.matches;
      if (top && this.count) {
        try { this.scroller.scrollToIndex(0, false, ScrollAlign.START); } catch (_firstLayout) {}
      }
    } catch (_error) {
      if (current()) {
        this.source.replaceAll([]);
        this.count = 0;
        this.matches = 0;
        this.message = this.english ? 'Unable to search this profile. Try again.' : '查找失败，请重试。';
      }
    } finally {
      if (current()) { this.busy = false; }
    }
  }

  private reset(): void {
    this.nodeQuery = '';
    this.nameQuery = '';
    this.kind = 'all';
    this.protocol = 'ALL';
    this.region = 'ALL';
    this.favorites = false;
    this.schedule(true, 0);
  }

  private label(kind: GroupKindFilter): string {
    if (kind === 'manual') { return this.english ? 'Manual' : '手动选择'; }
    if (kind === 'automatic') { return this.english ? 'Automatic' : '自动选择'; }
    if (kind === 'balance') { return this.english ? 'Balance' : '负载均衡'; }
    return this.english ? 'All' : '全部';
  }

  private filters(): string {
    const labels: string[] = [];
    if (this.protocol !== 'ALL') { labels.push(this.protocol); }
    if (this.region !== 'ALL') { labels.push(this.region); }
    if (this.store.hideTimeoutProxies) { labels.push(this.english ? 'Timeouts hidden' : '已隐藏超时节点'); }
    return labels.join(' · ');
  }

  private countText(): string {
    if (!this.english) { return this.count + ' 个策略组 · ' + this.matches + ' 个不同成员'; }
    return this.count + (this.count === 1 ? ' group · ' : ' groups · ') + this.matches +
      (this.matches === 1 ? ' distinct member' : ' distinct members');
  }

  private open(item: ProxyGroupMatch): void {
    if (!this.current() || this.busy || this.switching) { return; }
    const group: ProxyGroupItem | null = this.store.getGroupById(item.id);
    if (group && group.name === item.name) { this.onOpen(item.id, this.query()); }
  }

  private confirm(item: ProxyGroupMatch): void {
    if (!item.canSelect || this.busy || this.switching || !this.current()) { return; }
    const id: number = this.queryRevision;
    const chain: boolean = this.store.chainConnected;
    const exit: string = item.examples[0];
    const warning: string = this.store.chainConnected ? (this.english ?
      '\nThis will disconnect the active chain.' : '\n切换后将断开当前代理链。') : '';
    this.getUIContext().showAlertDialog(PresentationStyle.choice(this.palette, 'normal', {
      title: this.english ? 'Select this proxy?' : '切换至此节点？',
      message: item.name + ' → ' + exit + warning,
      primaryButton: { value: this.english ? 'Cancel' : '取消', action: (): void => {} },
      secondaryButton: { value: this.english ? 'Select' : '切换', action: (): void => {
        this.choose(id, item, exit, chain);
      } }
    }));
  }

  private async choose(id: number, item: ProxyGroupMatch, exit: string, chain: boolean): Promise<void> {
    if (!this.current() || this.switching) { return; }
    const group: ProxyGroupItem | null = this.store.getGroupById(item.id);
    this.switching = true;
    this.message = '';
    try {
      const valid = (): boolean => this.current() && this.queryRevision === id &&
        this.store.chainConnected === chain && this.store.getGroupById(item.id) === group;
      if (!group || !valid() || !await this.catalog().stillMatches(item, group, this.nameQuery, this.kind, valid) || !valid()) {
        if (this.current()) {
          this.message = this.english ? 'Results changed. Select a current result.' : '结果已变化，请重新选择。';
          this.schedule(false, 0);
        }
        return;
      }
      const error: string = await this.store.selectProxyInGroup(item.id, exit);
      if (!this.current()) { return; }
      if (error) { this.message = error; this.schedule(false, 0); }
      else { this.onOpen(item.id, this.query()); }
    } finally {
      if (this.alive) { this.switching = false; }
    }
  }

  @Builder
  fields() {
    Row({ space: 6 }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(16).fontColor([this.palette.onSurfaceVariant])
      TextInput({ text: this.nameQuery, placeholder: this.english ? 'Group name' : '策略组名称' })
        .id('find-proxy-group').accessibilityText(this.english ? 'Group name' : '策略组名称')
        .layoutWeight(1).height(46).backgroundColor(Color.Transparent)
        .fontColor(this.palette.onSurface).fontSize(TypeScale.SUB).placeholderColor(this.palette.onSurfaceVariant)
        .padding({ left: 2, right: 4 }).cancelButton({ style: CancelButtonStyle.INPUT })
        .onChange((value: string): void => {
          if (value !== this.nameQuery) { this.nameQuery = value; this.schedule(true); }
        })
    }.width('100%').padding({ left: 13, right: 6 }).backgroundColor(this.palette.block).borderRadius(Radius.M)

    Row({ space: 6 }) {
      SymbolGlyph($r('sys.symbol.globe_badge_heart')).fontSize(16).fontColor([this.palette.onSurfaceVariant])
      TextInput({ text: this.nodeQuery, placeholder: this.english ? 'Name or protocol' : '节点名或协议' })
        .id('find-proxy-member').accessibilityText(this.english ? 'Node name or protocol' : '节点名称或协议')
        .layoutWeight(1).height(46).backgroundColor(Color.Transparent)
        .fontColor(this.palette.onSurface).fontSize(TypeScale.SUB).placeholderColor(this.palette.onSurfaceVariant)
        .padding({ left: 2, right: 4 }).cancelButton({ style: CancelButtonStyle.INPUT })
        .onChange((value: string): void => {
          if (value !== this.nodeQuery) { this.nodeQuery = value; this.schedule(true); }
        })
      Button(this.favorites ? '★' : '☆').height(44).width(44).padding(0).fontSize(19)
        .fontColor(this.favorites ? this.palette.onPrimary : this.palette.primaryText)
        .backgroundColor(this.favorites ? this.palette.primary : this.palette.primarySoft).borderRadius(Radius.M)
        .accessibilityText(this.english ? 'Favorites only' : '仅显示收藏的节点').accessibilitySelected(this.favorites)
        .accessibilityDescription(this.favorites ? (this.english ? 'On' : '开启') : (this.english ? 'Off' : '关闭'))
        .animation(LexiMotion.selection(this.reduceMotion))
        .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
        .onClick((): void => { this.favorites = !this.favorites; this.schedule(true, 0); })
    }.width('100%').padding({ left: 13, right: 6 }).backgroundColor(this.palette.block).borderRadius(Radius.M)

    if (!this.keyboardVisible) {
      List({ space: 6 }) {
        ForEach(this.kinds, (value: GroupKindFilter) => {
          ListItem() {
            Button(this.label(value)).height(44).borderRadius(Radius.M).fontSize(TypeScale.SUB)
              .fontWeight(this.kind === value ? FontWeight.Bold : FontWeight.Medium)
              .accessibilitySelected(this.kind === value)
              .backgroundColor(this.kind === value ? this.palette.primary : this.palette.block)
              .fontColor(this.kind === value ? this.palette.onPrimary : this.palette.onSurface)
              .padding({ left: 12, right: 12 })
              .animation(LexiMotion.selection(this.reduceMotion))
              .clickEffect(LexiMotion.press(this.reduceMotion))
              .onClick((): void => {
                if (value !== this.kind) { this.kind = value; this.schedule(true, 0); }
              })
          }
        }, (value: GroupKindFilter): string => value)
      }
      .listDirection(Axis.Horizontal).alignListItem(ListItemAlign.Center).scrollBar(BarState.Off)
      .width('100%').height(46)
      if (this.filters()) {
        Text(this.filters()).fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
  }

  @Builder
  result(item: ProxyGroupMatch) {
    Column({ space: 8 }) {
      Row({ space: 10 }) {
        Column({ space: 4 }) {
          Text(item.name).fontSize(TypeScale.BODY).fontWeight(FontWeight.Bold)
            .fontColor(item.id === this.store.currentGroupId ? this.palette.primaryText : this.palette.onSurface)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(item.type + ' · ' + item.count + ' / ' + item.total)
            .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
          if (item.selected) {
            Text((this.english ? 'Current · ' : '当前 · ') + item.selected).fontSize(TypeScale.CAPTION)
              .fontColor(this.palette.primaryText).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(15).fontColor([this.palette.onSurfaceVariant])
      }.width('100%').alignItems(VerticalAlign.Center)
        .accessibilityDescription(this.english ? 'Open this group without changing its proxy' : '查看策略组，保持原节点选择')
        .clickEffect(LexiMotion.press(this.reduceMotion, 'row'))
        .onClick((): void => { this.open(item); })
      if (item.examples.length > 0) {
        Row({ space: 6 }) {
          Text(item.examples.join(' · ') + (item.count > item.examples.length ? ' …' : ''))
            .fontSize(TypeScale.SUB).fontColor(this.palette.onSurface).layoutWeight(1)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            .onClick((): void => { this.open(item); })
          if (item.canSelect) {
            Button(this.english ? 'Select' : '切换').height(44).borderRadius(Radius.M).fontSize(TypeScale.SUB)
              .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
              .accessibilityDescription(item.name + ' → ' + item.examples[0])
              .clickEffect(LexiMotion.press(this.reduceMotion))
              .onClick((): void => { this.confirm(item); })
          }
        }.width('100%')
      }
    }.width('100%').padding(14).backgroundColor(this.palette.block).borderRadius(Radius.L)
      .border({ width: item.id === this.store.currentGroupId ? 1 : 0, color: this.palette.primary })
  }

  build() {
    Column({ space: this.keyboardVisible ? 7 : 10 }) {
      SheetHeading({
        palette: this.palette, english: this.english,
        titleText: (this.english ? 'Find a group' : '查找策略组') + (this.keyboardVisible && !this.busy ? ' · ' + this.count : ''),
        onClose: (): void => { this.onClose(); }
      })
      Column({ space: 8 }) {
        this.fields()
      }.width('100%').alignItems(HorizontalAlign.Start).enabled(!this.switching)
      if (!this.keyboardVisible) {
        Row({ space: 8 }) {
          if (this.busy || this.switching) {
            LoadingProgress().width(18).height(18).color(this.palette.primary)
          }
          Text(this.switching ? (this.english ? 'Waiting for the switch' : '正在等待切换结果') :
            this.busy ? (this.english ? 'Searching…' : '正在查找…') : this.countText())
            .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant).layoutWeight(1)
          Button(this.english ? 'Reset' : '重置').height(44).fontSize(TypeScale.SUB)
            .backgroundColor(this.palette.primarySoft).fontColor(this.palette.primaryText)
            .enabled(!this.switching)
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => { this.reset(); })
        }.width('100%')
      } else if (this.busy || this.switching) {
        LoadingProgress().width(18).height(18).color(this.palette.primary)
      }
      if (this.message) {
        Text(this.message).fontSize(TypeScale.SUB).fontColor(this.palette.error).width('100%')
      }
      if (!this.busy && this.count === 0) {
        Column({ space: 8 }) {
          Text(this.english ? 'No matching groups' : '没有匹配的策略组')
            .fontColor(this.palette.onSurface).fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium)
          Text(this.english ? 'Try a shorter name or reset the filters.' : '试试更短的名称，或重置筛选条件。')
            .fontColor(this.palette.onSurfaceVariant).fontSize(TypeScale.SUB).textAlign(TextAlign.Center)
        }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      } else {
        List({ scroller: this.scroller, space: 10 }) {
          LazyForEach(this.source, (item: ProxyGroupMatch) => {
            ListItem() { this.result(item) }
          }, (item: ProxyGroupMatch): string => JSON.stringify(item))
        }.width('100%').layoutWeight(1).cachedCount(4).scrollBar(BarState.Auto)
          .enabled(!this.busy && !this.switching).opacity(this.busy ? 0.55 : 1)
      }
    }.width('100%').height('100%').padding({ left: 18, right: 18, top: 12, bottom: this.keyboardVisible ? 8 : 20 })
      .alignItems(HorizontalAlign.Start)
  }
}
