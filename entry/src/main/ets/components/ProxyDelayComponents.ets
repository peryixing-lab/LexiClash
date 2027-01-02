import { LexiMotion } from '../common/LexiMotion';
import { DetailValue, SheetAction, SheetHeading } from './DetailChrome';
import { Radius, TypeScale } from '../common/DesignTokens';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { WORKSPACE_MAX_WIDTH } from '../common/WorkspaceLayout';
import type { DelayProgress, DelaySample, DelaySummary } from '../core/ProxyDelayTests';
import type { ProxyNodeItem } from '../core/CoreProtocol';
import { AppStateStore } from '../store/AppStateStore';

@Component
export struct DelayBatchPanel {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop english: boolean = false;
  @Prop progress: DelayProgress = { groupId: '', total: 0, complete: 0, failed: 0, skipped: 0, status: 'finished' };
  private store: AppStateStore = AppStateStore.getInstance();

  private statusText(): string {
    if (this.progress.total === 0) { return this.english ? 'No available nodes' : '暂无可测速的节点'; }
    let label: string = this.english ? 'Testing' : '测速中';
    if (this.progress.status === 'cancelled') { label = this.english ? 'Cancelled' : '已取消'; }
    if (this.progress.status === 'finished') { label = this.english ? 'Complete' : '测速完成'; }
    if (this.progress.status === 'incomplete') { label = this.english ? 'Incomplete' : '测速未完成'; }
    return label + '  ' + this.progress.complete + ' / ' + this.progress.total;
  }

  private detailText(): string {
    const success: number = this.progress.complete - this.progress.failed;
    const busy: string = this.progress.skipped > 0 ?
      (this.english ? '  ·  Busy ' : '  ·  已跳过忙碌节点 ') + this.progress.skipped : '';
    return (this.english ? 'Passed ' : '成功 ') + success +
      (this.english ? '  ·  Failed ' : '  ·  失败 ') + this.progress.failed + busy;
  }

  build() {
    Column({ space: 9 }) {
      Row({ space: 8 }) {
        Column({ space: 4 }) {
          Text(this.statusText()).fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
            .fontColor(this.palette.onSurface).fontFeature('"tnum" on')
          Text(this.detailText()).fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        if (this.progress.status === 'running') {
          Text(Math.floor(100 * this.progress.complete / Math.max(1, this.progress.total)) + '%')
            .fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Medium)
            .fontColor(this.palette.primaryText).fontFeature('"tnum" on')
        } else {
          if (this.progress.failed > 0) {
            Button(this.english ? 'Retry failed' : '重测失败项')
              .height(44).borderRadius(Radius.M).fontSize(TypeScale.SUB).fontColor(this.palette.primaryText)
              .backgroundColor(this.palette.primarySoft)
              .clickEffect(LexiMotion.press(this.reduceMotion))
              .onClick((): void => { this.store.retryFailedDelays(this.progress.groupId); })
          }
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.xmark')).fontSize(13).fontColor([this.palette.onSurfaceVariant])
          }.width(44).height(44).padding(0).backgroundColor(this.palette.block)
          .accessibilityText(this.english ? 'Dismiss test results' : '关闭测速结果')
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => { this.store.dismissGroupDelayProgress(this.progress.groupId); })
        }
      }.width('100%')
      if (this.progress.status === 'running') {
        Progress({ value: this.progress.complete, total: Math.max(1, this.progress.total), type: ProgressType.Linear })
          .width('100%').color(this.palette.primary).backgroundColor(this.palette.block)
      }
    }.width('100%').constraintSize({ maxWidth: WORKSPACE_MAX_WIDTH })
    .padding({ left: 14, right: 12, top: 10, bottom: 10 }).backgroundColor(this.palette.card).borderRadius(Radius.L)
  }
}

@Component
export struct ProxyNodeDetails {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop english: boolean = false;
  @Prop nodeName: string = '';
  @Prop hiddenChoice: boolean = false;
  onSelect: () => void = (): void => {};
  onClose: () => void = (): void => {};
  @State summary: DelaySummary = { samples: [], source: 'core', successful: 0, median: 0, minimum: 0, maximum: 0 };
  @State selectedSample: number = -1;
  @State latest: number = 0;
  @State busy: boolean = false;
  @State favorite: boolean = false;
  private profileId: string = '';
  private store: AppStateStore = AppStateStore.getInstance();
  private listener: () => void = (): void => {
    const node: ProxyNodeItem | null = this.store.getNodeByName(this.nodeName);
    if (!node || this.store.currentProfileId !== this.profileId) { this.onClose(); return; }
    this.latest = node.delayMs;
    this.busy = node.isTesting;
    this.favorite = this.store.isNodeFavorite(this.nodeName);
    this.summary = this.store.getNodeDelayHistory(this.nodeName);
  };

  aboutToAppear(): void {
    this.profileId = this.store.currentProfileId;
    this.store.subscribe(this.listener);
    this.listener();
  }

  aboutToDisappear(): void {
    this.store.unsubscribe(this.listener);
  }

  private address(node: ProxyNodeItem): string {
    if (!node.server || node.port <= 0) { return '—'; }
    const host: string = node.server.includes(':') && !node.server.startsWith('[') ?
      '[' + node.server + ']' : node.server;
    return host + ':' + node.port;
  }

  private latestText(): string {
    if (this.busy) { return this.english ? 'Testing…' : '测速中…'; }
    if (this.latest > 0) { return this.latest + ' ms'; }
    if (this.latest < 0) { return this.english ? 'Failed or timed out' : '失败或超时'; }
    return this.english ? 'Not tested' : '未测速';
  }

  private sampleLabel(item: DelaySample): string {
    const d: Date = new Date(item.at);
    const time: string = [d.getHours(), d.getMinutes(), d.getSeconds()]
      .map((n: number): string => String(n).padStart(2, '0')).join(':');
    return time + '  ·  ' + (item.ms > 0 ? item.ms + ' ms' : (this.english ? 'Failed' : '失败'));
  }

  private sampleText(): string {
    const selected: DelaySample | undefined = this.summary.samples.find((point: DelaySample): boolean =>
      point.id === this.selectedSample);
    const item: DelaySample | undefined = selected ?? this.summary.samples[this.summary.samples.length - 1];
    return item ? this.sampleLabel(item) : '';
  }

  private sampleSource(): string {
    if (this.summary.source === 'online') { return this.english ? 'Live core' : '运行中内核'; }
    if (this.summary.source === 'offline') { return this.english ? 'Offline test' : '离线测速'; }
    return this.english ? 'Local core' : '本地内核';
  }

  private metricValue(kind: string): string {
    if (kind === 'success') { return this.summary.successful + ' / ' + this.summary.samples.length; }
    if (this.summary.successful === 0) { return '—'; }
    if (kind === 'median') { return this.summary.median + ' ms'; }
    return this.summary.minimum === this.summary.maximum ? this.summary.minimum + ' ms' :
      this.summary.minimum + '–' + this.summary.maximum + ' ms';
  }

  @Builder
  metric(kind: string) {
    Column({ space: 4 }) {
      Text(kind === 'success' ? (this.english ? 'Passed' : '成功次数') :
        kind === 'median' ? (this.english ? 'Median' : '中位延迟') : (this.english ? 'Range' : '范围'))
        .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
      Text(this.metricValue(kind)).fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
        .fontColor(this.palette.onSurface).fontFeature('"tnum" on')
    }.layoutWeight(1).alignItems(HorizontalAlign.Start)
  }

  @Builder
  chart() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text(this.english ? 'Delay history' : '延迟记录').fontSize(TypeScale.BODY)
          .fontWeight(FontWeight.Medium).fontColor(this.palette.onSurface)
        Text(this.sampleSource()).fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).layoutWeight(1)
        Button(this.english ? 'Clear' : '清空记录')
          .height(44).fontSize(TypeScale.SUB).fontColor(this.palette.error)
          .backgroundColor(this.palette.primarySoft).padding({ left: 10, right: 10 })
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => { this.store.clearNodeDelayHistory(this.nodeName); this.selectedSample = -1; })
      }.width('100%')
      Row({ space: 8 }) {
        this.metric('success')
        this.metric('median')
        this.metric('range')
      }.width('100%')
      Row({ space: 3 }) {
        ForEach(this.summary.samples, (point: DelaySample) => {
          Column() {
            Column().width('78%').constraintSize({ maxWidth: 26 }).borderRadius(Radius.XS)
              .height(point.ms <= 0 ? 7 : Math.max(9, Math.round(60 * point.ms / Math.max(1, this.summary.maximum))))
              .backgroundColor(point.ms <= 0 ? this.palette.error : this.palette.primary)
              .opacity(this.selectedSample > 0 && this.selectedSample !== point.id ? 0.52 : 1)
          }.height(this.summary.successful ? 64 : 44).layoutWeight(1).justifyContent(FlexAlign.End)
          .accessibilityText(this.sampleLabel(point))
          .animation(LexiMotion.selection(this.reduceMotion))
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => { this.selectedSample = point.id; })
        }, (point: DelaySample): string => point.id + '_' + this.summary.maximum)
      }.width('100%').alignItems(VerticalAlign.Bottom)
      Row({ space: 6 }) {
        Text(this.english ? 'Last ' + this.summary.samples.length + ' · Tap a bar' :
          '最近 ' + this.summary.samples.length + ' 次 · 点按查看')
          .layoutWeight(1).fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
        Text(this.sampleText()).fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurface)
          .fontFeature('"tnum" on')
      }.width('100%')
    }.padding(14).width('100%').backgroundColor(this.palette.block).borderRadius(Radius.L)
  }

  @Builder
  nodeSummary(node: ProxyNodeItem) {
    Column() {
      DetailValue({
        palette: this.palette, labelText: this.english ? 'Protocol' : '协议',
        valueText: node.protocol, copyable: true
      })
      Divider().color(this.palette.divider)
      DetailValue({
        palette: this.palette, labelText: this.english ? 'Server' : '服务器地址',
        valueText: this.address(node), copyable: true
      })
      Divider().color(this.palette.divider)
      DetailValue({
        palette: this.palette, labelText: this.english ? 'Region / UDP' : '地区 / UDP',
        valueText: (node.regionCode === 'GL' ? (this.english ? 'Unknown' : '未知') :
          ThemeManager.countryDisplayName(node.regionCode, '', this.store.localeLang)) +
          (node.udp ? ' · UDP' : (this.english ? ' · TCP only' : ' · 仅 TCP')), copyable: true
      })
      Divider().color(this.palette.divider)
      DetailValue({
        palette: this.palette, labelText: this.english ? 'Latest delay' : '最近延迟', valueText: this.latestText(),
        valueColor: this.busy ? this.palette.onSurfaceVariant : ThemeManager.delayColor(this.latest, this.palette)
      })
    }
    .width('100%').padding({ left: 16, right: 16, top: 6, bottom: 6 })
    .backgroundColor(this.palette.block).borderRadius(Radius.L)
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
        SheetHeading({
          palette: this.palette, english: this.english, titleText: this.nodeName,
          subtitle: this.english ? 'Node details' : '节点详情', onClose: (): void => { this.onClose(); }
        })
        if (this.hiddenChoice) {
          Text(this.english ? 'The current filters hide this selection. Your filters are unchanged.' :
            '当前筛选隐藏了选中节点，已为你保留原筛选。')
            .width('100%').fontSize(TypeScale.SUB).fontColor(this.palette.primaryText)
            .padding(12).backgroundColor(this.palette.primarySoft).borderRadius(Radius.M)
        }
        if (this.store.getNodeByName(this.nodeName)) {
          this.nodeSummary(this.store.getNodeByName(this.nodeName)!)
        }
        if (this.summary.samples.length > 0) {
          this.chart()
        } else {
          Text(this.english ? 'Up to 12 recent tests are kept in memory for each node.' :
            '测速后可在此查看最近 12 次记录，记录仅保存在内存中。')
            .width('100%').fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).padding(4)
        }
        Row({ space: 8 }) {
          SheetAction({
            palette: this.palette, role: this.favorite ? 'tinted' : 'secondary',
            labelText: this.favorite ? (this.english ? 'Unstar' : '取消收藏') : (this.english ? 'Favorite' : '收藏'),
            onPress: (): void => { this.store.toggleFavoriteNode(this.nodeName); }
          }).layoutWeight(1)
          SheetAction({
            palette: this.palette, role: 'tinted', available: !this.busy,
            labelText: this.busy ? (this.english ? 'Testing…' : '测速中…') : (this.english ? 'Test delay' : '立即测速'),
            onPress: (): void => { this.selectedSample = -1; this.store.testSingleNodeDelay(this.nodeName); }
          }).layoutWeight(1)
        }.width('100%')
        SheetAction({
          palette: this.palette, role: 'primary',
          labelText: this.hiddenChoice ? (this.english ? 'Done' : '完成') : (this.english ? 'Select node' : '选用节点'),
          onPress: (): void => {
            if (this.hiddenChoice) { this.onClose(); }
            else { this.onSelect(); }
          }
        })
      }.width('100%').padding({ left: 18, right: 18, top: 18, bottom: 24 })
    }.width('100%').scrollBar(BarState.Auto)
  }
}
