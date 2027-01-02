import { LexiMotion } from '../common/LexiMotion';
import { SheetHeading } from './DetailChrome';
import { PresentationStyle } from '../common/PresentationStyle';
import { deviceInfo } from '@kit.BasicServicesKit';
import { LengthMetrics } from '@kit.ArkUI';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { Radius, TypeScale } from '../common/DesignTokens';
import { LexiLazyDataSource } from '../common/LazyDataSource';
import { localDateTime } from '../common/LocalTime';
import { ResponsiveLayout } from '../common/ResponsiveLayout';
import { PAGE_DECOR_HEIGHT, WorkspaceLayout } from '../common/WorkspaceLayout';
import type { ExternalResourceItem } from '../core/CoreProtocol';
import { ProviderCatalog, ProviderInfo, ProviderMember, ProviderState, ProviderUsage } from '../core/ProviderCatalog';
import { AppStateStore } from '../store/AppStateStore';
import { MonitorChoice, MonitorSearchRow } from './MonitorControls';

type Kind = 'all' | 'GeoData' | 'ProxyProvider' | 'RuleProvider';
type Health = ProviderState | 'all';

function healthLabel(kind: Health, en: boolean): string {
  if (kind === 'passed') { return en ? 'Passed' : '通过'; }
  if (kind === 'failed') { return en ? 'Failed' : '失败'; }
  if (kind === 'unknown') { return en ? 'Untested' : '未测'; }
  return en ? 'All' : '全部';
}

function categoryLabel(kind: Kind, en: boolean): string {
  if (kind === 'GeoData') { return en ? 'GeoData' : '地理库'; }
  if (kind === 'ProxyProvider') { return en ? 'Proxy providers' : '代理提供方'; }
  if (kind === 'RuleProvider') { return en ? 'Rule providers' : '规则提供方'; }
  return en ? 'All' : '全部';
}

function healthSummary(info: ProviderInfo, en: boolean): string {
  const median: string = info.passed > 0 ? (en ? '   ·   Median ' : '   ·   中位 ') + info.median + ' ms' : '';
  return healthLabel('passed', en) + ' ' + info.passed + '    ' + healthLabel('failed', en) + ' ' + info.failed +
    '    ' + healthLabel('unknown', en) + ' ' + info.unknown + median;
}

function geoText(text: string, en: boolean): string {
  if (!en) { return text; }
  if (text === '已校验') { return 'Validated'; }
  if (text === '校验异常') { return 'Invalid file'; }
  if (text === '离线内置' || text === '内置离线库') { return 'Bundled'; }
  if (text === '未初始化') { return 'Not initialized'; }
  if (text === '首次连接自动释放') { return 'Installed on first connection'; }
  return text;
}

interface ProviderLine {
  number: number;
  title: string;
  member?: ProviderMember;
}

@Component
struct ProviderDetails {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop english: boolean = false;
  @Prop resourceId: string = '';
  @StorageProp('lexiKeyboardVisible') keyboardVisible: boolean = false;
  onClose: () => void = (): void => {};
  @State heading: string = '';
  @State subheading: string = '';
  @State warning: string = '';
  @State nodes: boolean = false;
  @State query: string = '';
  @State status: Health = 'all';
  @State sortDelay: boolean = false;
  @State visibleCount: number = 0;
  private store: AppStateStore = AppStateStore.getInstance();
  private data: LexiLazyDataSource<ProviderLine> = new LexiLazyDataSource<ProviderLine>();
  private scroller: Scroller = new Scroller();
  private revision: number = -1;
  private info: ProviderInfo | undefined = undefined;
  private listener: () => void = (): void => {
    if (this.store.resources.revision === this.revision) { return; }
    this.revision = this.store.resources.revision;
    const item: ExternalResourceItem | undefined = this.store.externalResources.find(
      (row: ExternalResourceItem): boolean => row.id === this.resourceId);
    if (!item || !item.provider) { this.onClose(); return; }
    this.info = item.provider;
    this.nodes = item.category === 'ProxyProvider';
    this.heading = ProviderCatalog.display(item.name);
    this.subheading = this.nodes ? healthSummary(item.provider, this.english) :
      item.behaviorText + '   ·   ' + item.entriesCount + (this.english ? ' rules' : ' 条规则');
    const shown: number = this.nodes ? item.provider.members.length : item.provider.rules.length;
    this.warning = shown < item.entriesCount ?
      (this.english ? 'Filtering the first ' + shown + ' entries only' : '只展示和筛选前 ' + shown + ' 项') : '';
    if (item.stale) { this.warning = (this.english ? 'Last known data  ' : '上次读取的数据  ') + this.warning; }
    this.refresh(false);
  };

  aboutToAppear(): void {
    this.store.subscribe(this.listener);
    this.listener();
  }

  aboutToDisappear(): void { this.store.unsubscribe(this.listener); }

  private refresh(reset: boolean = true): void {
    if (!this.info) { return; }
    const rows: ProviderLine[] = [];
    if (this.nodes) {
      const members: ProviderMember[] = ProviderCatalog.filter(this.info.members, this.query, this.status, this.sortDelay);
      for (const member of members) {
        rows.push({ number: member.index + 1, title: member.name, member: member });
      }
    } else {
      const keyword: string = this.query.trim().toLowerCase();
      this.info.rules.forEach((line: string, index: number): void => {
        if (!keyword || line.toLowerCase().includes(keyword)) {
          rows.push({ number: index + 1, title: line });
        }
      });
    }
    this.visibleCount = rows.length;
    this.data.replaceAll(rows);
    if (reset && rows.length) { this.scroller.scrollToIndex(0); }
  }

  @Builder
  choice(value: Health) {
    MonitorChoice({
      palette: this.palette, inset: true, picked: this.status === value,
      labelText: healthLabel(value, this.english),
      onPick: (): void => { this.status = value; this.refresh(); }
    })
  }

  @Builder
  line(item: ProviderLine) {
    Row({ space: 10 }) {
      Text(String(item.number)).fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
        .fontFeature('"tnum" on').width(32)
      Column({ space: 4 }) {
        Text(item.title).fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium)
          .fontColor(this.palette.onSurface).wordBreak(WordBreak.BREAK_ALL)
        if (item.member) {
          Text(item.member.protocol + (item.member.udp ? '   ·   UDP' : '') +
            (item.member.lastTest ? '   ·   ' + localDateTime(item.member.lastTest, true) : ''))
            .fontSize(TypeScale.MICRO).fontColor(this.palette.onSurfaceVariant)
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (item.member) {
        Text(item.member.state === 'passed' ? item.member.delay + ' ms' : healthLabel(item.member.state, this.english))
          .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium).fontFeature('"tnum" on')
          .fontColor(item.member.state === 'failed' ? this.palette.error :
            (item.member.state === 'passed' ? this.palette.primaryText : this.palette.onSurfaceVariant))
      }
    }.width('100%').padding({ top: 12, bottom: 12 })
  }

  build() {
    Column({ space: 12 }) {
      SheetHeading({
        palette: this.palette, english: this.english, titleText: this.heading,
        subtitle: this.keyboardVisible ? '' : this.subheading,
        onClose: (): void => { this.onClose(); }
      })
      MonitorSearchRow({
        palette: this.palette, keyword: this.query, fullWidth: true, inset: true,
        placeholderText: this.nodes ? (this.english ? 'Name or protocol' : '搜索节点名或协议') :
          (this.english ? 'Search inline rules' : '搜索内联规则'),
        onKeywordChange: (value: string): void => { this.query = value; this.refresh(); }
      })
      if (this.nodes && !this.keyboardVisible) {
        List({ space: 7 }) {
          ListItem() { this.choice('all') }
          ListItem() { this.choice('failed') }
          ListItem() { this.choice('unknown') }
          ListItem() { this.choice('passed') }
        }
        .listDirection(Axis.Horizontal).alignListItem(ListItemAlign.Center).scrollBar(BarState.Off)
        .width('100%').height(44)
      }
      if (this.warning) {
        Text(this.warning).fontSize(TypeScale.CAPTION).fontColor(this.palette.warn).width('100%')
      }
      Row() {
        Text(this.visibleCount + (this.english ? ' results' : ' 项结果')).fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.onSurfaceVariant).layoutWeight(1)
        if (this.nodes && !this.keyboardVisible) {
          Button(this.sortDelay ? (this.english ? 'Delay ↑' : '延迟升序 ↑') : (this.english ? 'Original order' : '原始顺序'))
            .fontSize(TypeScale.CAPTION).fontColor(this.palette.primaryText).height(44).borderRadius(Radius.M)
            .backgroundColor(this.palette.primarySoft)
            .animation(LexiMotion.selection(this.reduceMotion))
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => { this.sortDelay = !this.sortDelay; this.refresh(); })
        }
      }.width('100%')
      List({ scroller: this.scroller }) {
        LazyForEach(this.data, (row: ProviderLine) => {
          ListItem() { this.line(row) }
        }, (row: ProviderLine): string => this.revision + '_' + row.number)
      }.width('100%').layoutWeight(1).divider({ strokeWidth: 0.5, color: this.palette.divider })
        .scrollBar(BarState.Auto)
    }.padding({ top: 12, left: 20, right: 20, bottom: 20 }).width('100%').height('100%')
  }
}

@Component
export struct ResourceBrowser {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop english: boolean = false;
  @Prop @Watch('clearFeedback') refreshing: boolean = false;
  @StorageProp('lexiTopInset') titleTopInset: number = 0;
  @StorageProp('lexiTitleButtonWidth') titleButtonWidth: number = 0;
  @StorageProp('lexiDecorIntegrated') decorIntegrated: boolean = false;
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;

  private sidePad(): number {
    return ResponsiveLayout.horizontalPadding(this.windowWidthVp);
  }

  private startOffset(): number {
    return PAGE_DECOR_HEIGHT + WorkspaceLayout.effectiveTopInset(
      this.titleTopInset, this.decorIntegrated, this.titleButtonWidth, deviceInfo.deviceType
    ) + 4;
  }
  @State selection: Kind = 'all';
  @State keyword: string = '';
  @State selectedId: string = '';
  @State sheetOpen: boolean = false;
  @State visible: number = 0;
  @State revision: number = -1;
  @State feedback: string = '';
  @State failure: boolean = false;
  @State online: boolean = false;
  @State warning: string = '';
  private data: LexiLazyDataSource<ExternalResourceItem> = new LexiLazyDataSource<ExternalResourceItem>();
  private scroller: Scroller = new Scroller();
  private store: AppStateStore = AppStateStore.getInstance();
  private keys: Map<string, number> = new Map<string, number>();
  private mounted: boolean = false;
  private listener: () => void = (): void => {
    const live: boolean = this.store.isRunning && this.store.hasManagedRuntime() && !this.store.isVpnTransitioning;
    if (this.online === live && this.revision === this.store.resources.revision) { return; }
    this.online = live;
    this.revision = this.store.resources.revision;
    this.keys.clear();
    for (const item of this.store.externalResources) { this.keys.set(item.id, this.keys.size); }
    this.applyFilter(false);
  };

  aboutToAppear(): void {
    this.mounted = true;
    this.store.subscribe(this.listener);
    this.listener();
  }

  aboutToDisappear(): void {
    this.mounted = false;
    this.store.unsubscribe(this.listener);
  }

  private clearFeedback(): void {
    this.feedback = '';
    this.failure = false;
  }

  private applyFilter(reset: boolean = true): void {
    this.clearFeedback();
    const failed: string = this.store.resources.unavailable.filter((kind: Kind): boolean =>
      this.selection === 'all' || this.selection === kind).map((kind: Kind): string =>
      categoryLabel(kind, this.english)).join(' / ');
    this.warning = failed ? failed + (this.english ? ' unavailable. Refresh to retry.' : '读取失败，请刷新重试。') : '';
    const keyword: string = this.keyword.trim().toLowerCase();
    const rows: ExternalResourceItem[] = this.store.externalResources.filter((item: ExternalResourceItem): boolean => {
      if (this.selection !== 'all' && item.category !== this.selection) { return false; }
      if (!keyword) { return true; }
      const search: string = [ProviderCatalog.display(item.name), item.vehicleType,
        geoText(item.behaviorText, this.english), item.provider?.format ?? ''].join(' ');
      return search.toLowerCase().includes(keyword);
    });
    this.visible = rows.length;
    this.data.replaceAll(rows);
    if (reset && rows.length) { this.scroller.scrollToIndex(0); }
  }

  private count(kind: Kind): string {
    const entries: ExternalResourceItem[] = this.revision >= 0 ? this.store.externalResources : [];
    const count: number = kind === 'all' ? entries.length :
      entries.filter((item: ExternalResourceItem): boolean => item.category === kind).length;
    return categoryLabel(kind, this.english) + ' ' + count;
  }

  private runCheck(item: ExternalResourceItem): void {
    const name: string = ProviderCatalog.display(item.name);
    this.getUIContext().showAlertDialog(PresentationStyle.choice(this.palette, 'normal', {
      title: this.english ? 'Run health check?' : '开始健康检查？',
      message: this.english ?
        'The core will test ' + item.entriesCount + ' nodes in ' + name + ' using configured check URLs. This uses data.' :
        '内核会按配置的检测地址检查「' + name + '」中的 ' + item.entriesCount + ' 个节点，会产生网络流量。',
      primaryButton: { value: this.english ? 'Cancel' : '取消', action: (): void => {} },
      secondaryButton: { value: this.english ? 'Run check' : '开始检测', action: (): void => {
        this.perform(item, true);
      } }
    }));
  }

  private async perform(item: ExternalResourceItem, check: boolean): Promise<void> {
    if (!this.mounted) { return; }
    if (!this.store.externalResources.includes(item)) {
      this.failure = true;
      this.feedback = this.english ? 'The list changed. Select the resource again.' : '列表已变更，请重新选择资源。';
      return;
    }
    this.clearFeedback();
    const error: string = check ? await this.store.checkProxyProviderAsync(item.id) :
      await this.store.updateExternalResourceAsync(item.id);
    if (!this.mounted) { return; }
    const success: string = check ? (this.english ? 'Check completed' : '检测完成') :
      (this.english ? 'Update completed' : '更新完成');
    const unreadable: boolean = item.category !== 'GeoData' && this.store.resources.unavailable.includes(item.category);
    this.failure = Boolean(error) || unreadable;
    this.feedback = error || (unreadable ?
      (this.english ? 'Request accepted. Refresh to see results.' : '内核已响应，请稍后刷新查看结果。') :
      ProviderCatalog.display(item.name) + '  ·  ' + success);
    try {
      this.getUIContext().getPromptAction().showToast({ message: this.feedback, duration: 2000 });
    } catch (_error) { /* Feedback remains visible in the page. */ }
  }

  private caption(item: ExternalResourceItem): string {
    if (item.category === 'GeoData') {
      return geoText(item.sizeText, this.english) + '  ·  ' + geoText(item.updatedAtText, this.english);
    }
    const nodes: boolean = item.category === 'ProxyProvider';
    const unit: string = nodes ? (this.english ? ' nodes' : ' 个节点') : (this.english ? ' rules' : ' 条规则');
    const format: string = item.provider?.format ?? '';
    const source: string = this.english || item.vehicleType === 'HTTP' ? item.vehicleType :
      (item.vehicleType === 'File' ? '文件' : '内联');
    const type: string = nodes ? source :
      source + '  ·  ' + item.behaviorText + (format && format !== '—' ? '  ·  ' + format : '');
    return item.entriesCount + unit + '  ·  ' + type;
  }

  private usageText(usage: ProviderUsage): string {
    const used: number = usage.upload + usage.download;
    const quota: string = usage.total > 0 ? ' / ' + ThemeManager.formatBytes(usage.total) : '';
    return (this.english ? 'Used ' : '已用 ') + ThemeManager.formatBytes(used) + quota;
  }

  @Builder
  quota(usage: ProviderUsage) {
    if (usage.upload || usage.download || usage.total) {
      Text(this.usageText(usage)).fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
        .fontFeature('"tnum" on')
      if (usage.total > 0) {
        Progress({ value: Math.min(100, (usage.upload + usage.download) / usage.total * 100), total: 100, type: ProgressType.Linear })
          .width('100%').backgroundColor(this.palette.block)
          .color(usage.upload + usage.download >= usage.total ? this.palette.warn : this.palette.primary)
      }
    }
    if (usage.expires > 0) {
      Text((usage.expires * 1000 < Date.now() ? (this.english ? 'Expired ' : '已到期 ') :
        (this.english ? 'Expires ' : '到期 ')) + localDateTime(usage.expires * 1000))
        .fontSize(TypeScale.CAPTION)
        .fontColor(usage.expires * 1000 < Date.now() ? this.palette.error : this.palette.onSurfaceVariant)
    }
  }

  @Builder
  category(kind: Kind) {
    MonitorChoice({
      palette: this.palette, compact: true, labelText: this.count(kind), picked: this.selection === kind,
      onPick: (): void => { this.selection = kind; this.applyFilter(); }
    })
  }

  @Builder
  actions(item: ExternalResourceItem) {
    Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(6) } }) {
      if (item.category === 'GeoData' || item.vehicleType !== 'Inline') {
        Button(item.isUpdating ? (this.english ? 'Updating…' : '更新中…') : (this.english ? 'Update' : '更新'))
          .height(44).fontSize(TypeScale.SUB).padding({ left: 14, right: 14 }).borderRadius(Radius.M)
          .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
          .enabled(!item.isUpdating && !item.checking && !item.stale)
          .accessibilityText((this.english ? 'Update ' : '更新 ') + ProviderCatalog.display(item.name))
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => { this.perform(item, false); })
      }
      if (item.provider?.testable) {
        Button(item.checking ? (this.english ? 'Checking…' : '检测中…') : (this.english ? 'Health check' : '健康检查'))
          .height(44).fontSize(TypeScale.SUB).padding({ left: 14, right: 14 }).borderRadius(Radius.M)
          .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
          .enabled(!item.isUpdating && !item.checking && !item.stale)
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => { this.runCheck(item); })
      }
      if (item.provider && (item.provider.members.length || item.provider.rules.length)) {
        Button(item.category === 'ProxyProvider' ? (this.english ? 'Nodes' : '查看节点') : (this.english ? 'Rules' : '查看规则'))
          .height(44).fontSize(TypeScale.SUB).padding({ left: 14, right: 14 }).borderRadius(Radius.M)
          .fontColor(this.palette.onSurface).backgroundColor(this.palette.block)
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => { this.selectedId = item.id; this.sheetOpen = true; })
      }
    }.width('100%')
  }

  @Builder
  card(item: ExternalResourceItem) {
    Column({ space: 9 }) {
      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center, justifyContent: FlexAlign.SpaceBetween,
        space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(5) } }) {
        Text(ProviderCatalog.display(item.name)).fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface).wordBreak(WordBreak.BREAK_WORD).constraintSize({ maxWidth: '100%' })
        Text(item.category === 'GeoData' ? geoText(item.behaviorText, this.english) :
          categoryLabel(item.category, this.english)).fontSize(TypeScale.MICRO).fontWeight(FontWeight.Medium)
          .fontColor(item.behaviorText === '校验异常' ? this.palette.error : this.palette.primaryText)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 }).backgroundColor(this.palette.primarySoft).borderRadius(Radius.S)
      }.width('100%')
      Text(this.caption(item)).fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
      if (item.provider) {
        if (item.stale) {
          Text(this.english ? 'Last known data' : '上次读取的数据').fontSize(TypeScale.CAPTION)
            .fontColor(this.palette.onWarnContainer).backgroundColor(this.palette.warnContainer)
            .padding({ top: 3, left: 8, right: 8, bottom: 3 }).borderRadius(Radius.XS)
        }
        if (item.category === 'ProxyProvider') {
          Text() {
            Span(healthLabel('passed', this.english) + ' ' + item.provider.passed + '    ')
            Span(healthLabel('failed', this.english) + ' ' + item.provider.failed)
              .fontColor(item.provider.failed ? this.palette.error : this.palette.onSurface)
            Span('    ' + healthLabel('unknown', this.english) + ' ' + item.provider.unknown)
            if (item.provider.passed) {
              Span((this.english ? '   ·   Median ' : '   ·   中位 ') + item.provider.median + ' ms')
            }
          }.fontSize(TypeScale.SUB).fontColor(this.palette.onSurface).fontFeature('"tnum" on')
          if (item.provider.lastTest) {
            Text((this.english ? 'Last test ' : '最近检测 ') + localDateTime(item.provider.lastTest, true))
              .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
          }
        }
        if (item.provider.usage) { this.quota(item.provider.usage) }
        if (item.provider.updated) {
          Text((this.english ? 'Updated ' : '更新于 ') + item.updatedAtText)
            .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
        }
      }
      this.actions(item)
    }.alignItems(HorizontalAlign.Start).width('100%')
      .padding(ResponsiveLayout.cardPadding(this.windowWidthVp))
      .backgroundColor(this.palette.card)
      .border({ width: 0.5, color: this.palette.cardBorder })
      .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
  }

  @Builder
  details() {
    ProviderDetails({
      palette: this.palette, english: this.english, resourceId: this.selectedId,
      onClose: (): void => { this.sheetOpen = false; }
    })
  }

  @Builder
  resourceToolbar() {
    Column({ space: 10 }) {
      Column() {
        MonitorSearchRow({
          palette: this.palette, keyword: this.keyword, fullWidth: true,
          placeholderText: this.english ? 'Resource name, type or format' : '搜索资源名称、类型或格式',
          shortPlaceholder: this.english ? 'Search resources' : '搜索资源',
          onKeywordChange: (value: string): void => { this.keyword = value; this.applyFilter(); }
        })
      }
      .width('100%')
      .padding({ left: this.sidePad(), right: this.sidePad() })
      List({ space: 8 }) {
        ListItem() { this.category('all') }
        ListItem() { this.category('GeoData') }
        ListItem() { this.category('ProxyProvider') }
        ListItem() { this.category('RuleProvider') }
      }
      .listDirection(Axis.Horizontal).alignListItem(ListItemAlign.Center).scrollBar(BarState.Off)
      .contentStartOffset(this.sidePad()).contentEndOffset(this.sidePad())
      .width('100%').height(44)
      if (this.warning || !this.online) {
        Text(this.warning || (this.english ? 'Connect the VPN to see providers from the running profile.' :
          '连接 VPN 后可查看运行中配置的代理和规则提供方。'))
          .fontSize(TypeScale.CAPTION).fontColor(this.warning ? this.palette.error : this.palette.onSurfaceVariant)
          .width('100%').padding({ left: this.sidePad() + 4, right: this.sidePad() + 4 })
      }
      if (this.feedback) {
        Text(this.feedback).fontSize(TypeScale.CAPTION)
          .fontColor(this.failure ? this.palette.error : this.palette.primaryText)
          .width('100%').padding({ left: this.sidePad() + 4, right: this.sidePad() + 4 })
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .width('100%')
  }

  build() {
    List({ space: 10, scroller: this.scroller }) {
      ListItem() { this.resourceToolbar() }
        .padding({ top: this.startOffset() })
      if (this.visible === 0) {
        ListItem() {
          Text(this.refreshing ? (this.english ? 'Scanning…' : '正在读取…') :
            (this.english ? 'No matching resources' : '没有匹配的资源'))
            .width('100%').padding({ top: 50 }).textAlign(TextAlign.Center)
            .fontSize(TypeScale.BODY).fontColor(this.palette.onSurfaceVariant)
        }
        .padding({ left: this.sidePad(), right: this.sidePad() })
      }
      LazyForEach(this.data, (item: ExternalResourceItem) => {
        ListItem() { this.card(item) }
          .padding({ left: this.sidePad(), right: this.sidePad() })
      }, (item: ExternalResourceItem): string => this.revision + '_' + this.keys.get(item.id))
    }
    .width('100%').height('100%')
    .constraintSize({ maxWidth: ResponsiveLayout.contentMaxWidth(this.windowWidthVp) })
    .scrollBar(BarState.Off)
    .contentEndOffset(ResponsiveLayout.secondaryBottomPadding(this.bottomInset))
    .bindSheet($$this.sheetOpen, this.details, PresentationStyle.windowSheet(this.getUIContext(), this.palette, this.windowWidthVp, 'large'))
  }
}
