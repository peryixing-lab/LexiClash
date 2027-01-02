import { LexiMotion } from '../common/LexiMotion';
import { DetailSegment, SheetHeading } from './DetailChrome';
import { Radius, TypeScale } from '../common/DesignTokens';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { TrafficFrame, TrafficHistory, TrafficPoint, TrafficWindow } from '../core/TrafficHistory';
import { AppStateStore } from '../store/AppStateStore';

type TrafficMetric = 'selected' | 'volume' | 'average' | 'peak' | 'total';

@Component
export struct TrafficTrendSheet {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop english: boolean = false;
  onClose: () => void = (): void => {};
  private store: AppStateStore = AppStateStore.getInstance();
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private frame: TrafficFrame = new TrafficHistory().capture();
  private lastRevision: number = -1;
  @State @Watch('draw') private stats: TrafficWindow = TrafficHistory.window(this.frame, 1);
  @State private running: boolean = false;
  @State private frozen: boolean = false;
  @State private minutes: number = 1;
  @State @Watch('draw') private download: boolean = true;
  @State @Watch('draw') private upload: boolean = true;
  @State @Watch('draw') private selected: number = -1;
  @State private inGap: boolean = false;

  private listener: () => void = (): void => {
    if (this.frozen) { return; }
    this.running = this.store.isRunning;
    if (this.lastRevision === this.store.trafficRevision) { return; }
    this.lastRevision = this.store.trafficRevision;
    this.frame = this.store.captureTraffic();
    // Only the graph and readings depend on the live sample, never the range selector.
    this.stats = TrafficHistory.window(this.frame, this.minutes);
  };

  aboutToAppear(): void {
    this.store.subscribeLiveStats(this.listener);
    this.listener();
  }

  aboutToDisappear(): void {
    this.store.unsubscribeLiveStats(this.listener);
  }

  private selectRange(minutes: number): void {
    if (this.minutes === minutes) { return; }
    this.selected = -1;
    this.inGap = false;
    this.minutes = minutes;
    this.stats = TrafficHistory.window(this.frame, minutes);
  }

  private toggleFreeze(): void {
    this.frozen = !this.frozen;
    if (!this.frozen) {
      this.selected = -1;
      this.inGap = false;
      this.lastRevision = -1;
      this.listener();
    }
  }

  private inspect(x: number): void {
    if (!this.stats.points.length || this.ctx.width <= 0) { return; }
    this.frozen = true;
    const ratio: number = Math.max(0, Math.min(1, x / this.ctx.width));
    this.selected = TrafficHistory.indexAt(this.stats, ratio);
    this.inGap = this.selected < 0;
  }

  private pan(event: GestureEvent): void {
    if (event.fingerList.length) { this.inspect(event.fingerList[0].localX); }
  }

  private activeIndex(): number {
    if (this.inGap) { return -1; }
    if (this.selected >= 0) { return this.selected; }
    const size: number = this.stats.points.length;
    return size && this.stats.points[size - 1].endAt === this.stats.to ? size - 1 : -1;
  }

  private step(delta: number): void {
    const i: number = this.activeIndex();
    const target: number = i < 0 ? (delta < 0 ? this.stats.points.length - 1 : 0) : i + delta;
    if (target < 0 || target >= this.stats.points.length) { return; }
    this.frozen = true;
    this.inGap = false;
    this.selected = target;
  }

  private time(at: number): string {
    return at > 0 ? new Date(at).toTimeString().slice(0, 8) : '—';
  }

  private seconds(ms: number): string {
    return (ms / 1000).toFixed(ms % 1000 === 0 ? 0 : 1) + (this.english ? 's' : ' 秒');
  }

  private speed(bytes: number): string {
    return ThemeManager.formatBytes(bytes) + '/s';
  }

  private ceiling(): number {
    return Math.max(this.download ? this.stats.downloadPeak : 0, this.upload ? this.stats.uploadPeak : 0);
  }

  private toggleLine(isUp: boolean): void {
    if (isUp) {
      if (this.upload && !this.download) { this.download = true; }
      this.upload = !this.upload;
    } else {
      if (this.download && !this.upload) { this.upload = true; }
      this.download = !this.download;
    }
  }

  private lineColor(isUp: boolean): string {
    return isUp ? this.palette.onSurfaceVariant : this.palette.primaryText;
  }

  private drawSeries(isUp: boolean, scale: number, width: number, base: number): void {
    const span: number = this.stats.to - this.stats.from;
    const color: string = this.lineColor(isUp);
    const ctx: CanvasRenderingContext2D = this.ctx;
    ctx.strokeStyle = color;
    ctx.lineWidth = isUp ? 1.6 : 2;
    ctx.lineJoin = 'round';
    if (isUp) { ctx.setLineDash([5, 3]); }
    ctx.beginPath();
    let end: number = 0;
    for (const point of this.stats.points) {
      const startX: number = width * (point.startAt - this.stats.from) / span;
      const endX: number = width * (point.endAt - this.stats.from) / span;
      const y: number = base - (isUp ? point.uploadSpeed : point.downloadSpeed) * scale;
      if (end !== point.startAt) { ctx.moveTo(startX, y); } else { ctx.lineTo(startX, y); }
      ctx.lineTo(endX, y);
      end = point.endAt;
    }
    ctx.stroke();
    ctx.setLineDash([]);
    const point: TrafficPoint | undefined = this.stats.points[this.selected];
    if (point) {
      const x: number = width * ((point.startAt + point.endAt) / 2 - this.stats.from) / span;
      const y: number = base - (isUp ? point.uploadSpeed : point.downloadSpeed) * scale;
      ctx.beginPath();
      ctx.arc(x, y, 4, 0, 2 * Math.PI);
      ctx.fillStyle = color;
      ctx.fill();
      ctx.lineWidth = 1.5;
      ctx.strokeStyle = this.palette.block;
      ctx.stroke();
    }
  }

  private draw(): void {
    const ctx: CanvasRenderingContext2D = this.ctx;
    const w: number = ctx.width;
    const h: number = ctx.height;
    if (w <= 0 || h <= 0) { return; }
    ctx.clearRect(0, 0, w, h);
    if (!this.stats.points.length || this.stats.to <= this.stats.from) { return; }
    const base: number = h - 6;
    ctx.lineWidth = 1;
    ctx.strokeStyle = this.palette.divider;
    ctx.beginPath();
    for (let i: number = 0; i <= 4; i++) {
      const y: number = 6 + (h - 12) * i / 4;
      ctx.moveTo(0, y);
      ctx.lineTo(w, y);
    }
    ctx.stroke();
    const selected: TrafficPoint | undefined = this.stats.points[this.selected];
    if (selected) {
      const x: number = w * ((selected.startAt + selected.endAt) / 2 - this.stats.from) /
        (this.stats.to - this.stats.from);
      ctx.beginPath();
      ctx.moveTo(x, 0);
      ctx.lineTo(x, h);
      ctx.strokeStyle = this.palette.onSurfaceVariant;
      ctx.stroke();
    }
    const scale: number = (h - 12) / Math.max(1, this.ceiling());
    if (this.download) { this.drawSeries(false, scale, w, base); }
    if (this.upload) { this.drawSeries(true, scale, w, base); }
  }

  private pointLabel(): string {
    const point: TrafficPoint | undefined = this.stats.points[this.activeIndex()];
    if (!point) { return this.english ? 'No sample here' : '此处没有采样'; }
    return this.time(point.endAt) + ' · ' + point.connections + (this.english ? ' connections' : ' 个连接');
  }

  private metricTitle(kind: TrafficMetric): string {
    if (kind === 'selected') { return this.selected >= 0 ? (this.english ? 'Selected' : '选中速度') :
      (this.english ? 'Last sample' : '末次速度'); }
    if (kind === 'volume') { return this.english ? 'Sampled' : '时段流量'; }
    if (kind === 'average') { return this.english ? 'Average' : '平均速度'; }
    if (kind === 'peak') { return this.english ? 'Peak' : '峰值速度'; }
    return this.english ? 'Core totals' : '内核累计';
  }

  private value(kind: TrafficMetric, up: boolean): string {
    if (kind === 'total') {
      return this.stats.to > 0 ? ThemeManager.formatBytes(up ? this.frame.totalUpload : this.frame.totalDownload) : '—';
    }
    if (!this.stats.points.length) { return '—'; }
    if (kind === 'selected') {
      const point: TrafficPoint | undefined = this.stats.points[this.activeIndex()];
      return point ? this.speed(up ? point.uploadSpeed : point.downloadSpeed) : '—';
    }
    if (kind === 'average') { return this.speed(up ? this.stats.uploadAverage : this.stats.downloadAverage); }
    if (kind === 'peak') { return this.speed(up ? this.stats.uploadPeak : this.stats.downloadPeak); }
    return ThemeManager.formatBytes(up ? this.stats.upload : this.stats.download);
  }

  @Builder
  metricRow(kind: TrafficMetric) {
    Row({ space: 6 }) {
      Text(this.metricTitle(kind)).fontSize(TypeScale.SUB)
        .fontColor(this.palette.onSurfaceVariant).layoutWeight(1)
      Text(this.value(kind, false)).fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
        .fontColor(kind === 'selected' ? this.palette.primaryText : this.palette.onSurface)
        .fontFeature('"tnum" on').layoutWeight(1.12).textAlign(TextAlign.End)
      Text(this.value(kind, true)).fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
        .fontColor(kind === 'selected' ? this.palette.primaryText : this.palette.onSurface)
        .fontFeature('"tnum" on').layoutWeight(1.12).textAlign(TextAlign.End)
    }
    .width('100%')
  }

  @Builder
  rangeButton(value: number) {
    DetailSegment({
      palette: this.palette, textLabel: value + (this.english ? ' min' : ' 分钟'),
      selected: this.minutes === value, onSelect: (): void => { this.selectRange(value); }
    }).layoutWeight(1)
  }

  @Builder
  directionButton(up: boolean) {
    Button(up ? (this.english ? '↑ Upload' : '↑ 上传') : (this.english ? '↓ Download' : '↓ 下载'))
      .height(44).fontSize(TypeScale.CAPTION).padding({ left: 10, right: 10 })
      .fontColor((up ? this.upload : this.download) ? this.lineColor(up) : this.palette.onSurfaceVariant)
      .backgroundColor((up ? this.upload : this.download) ? this.palette.card : Color.Transparent)
      .accessibilityDescription((up ? this.upload : this.download)
        ? (this.english ? 'Visible' : '已显示') : (this.english ? 'Hidden' : '已隐藏'))
      .animation(LexiMotion.selection(this.reduceMotion))
      .clickEffect(LexiMotion.press(this.reduceMotion))
      .onClick((): void => { this.toggleLine(up); })
  }

  @Builder
  stepButton(delta: number) {
    Button({ type: ButtonType.Circle }) {
      SymbolGlyph(delta > 0 ? $r('sys.symbol.chevron_right') : $r('sys.symbol.chevron_left'))
        .fontSize(14).fontColor([this.palette.primaryText])
    }
    .accessibilityText(delta > 0 ? (this.english ? 'Next sample' : '下一条采样') :
      (this.english ? 'Previous sample' : '上一条采样'))
    .height(44).width(44).backgroundColor(this.palette.primarySoft)
    .enabled(this.activeIndex() < 0 || (delta > 0 ?
      this.activeIndex() < this.stats.points.length - 1 : this.activeIndex() > 0))
    .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
    .onClick((): void => { this.step(delta); })
  }

  @Builder
  chart() {
    Column({ space: 6 }) {
      Row({ space: 4 }) {
        Text(this.speed(this.ceiling())).fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.onSurfaceVariant).layoutWeight(1).fontFeature('"tnum" on')
        this.directionButton(false)
        this.directionButton(true)
      }
      .width('100%')
      Canvas(this.ctx)
        .width('100%').height(124)
        .onReady((): void => { this.draw(); })
        .onClick((event: ClickEvent): void => { this.inspect(event.x); })
        .gesture(
          PanGesture({ direction: PanDirection.Horizontal, distance: 5 })
            .onActionStart((event: GestureEvent): void => { this.pan(event); })
            .onActionUpdate((event: GestureEvent): void => { this.pan(event); })
        )
      Row() {
        Text(this.time(this.stats.from)).fontSize(TypeScale.MICRO)
          .fontFeature('"tnum" on').fontColor(this.palette.onSurfaceVariant)
        Blank()
        Text(this.time(this.stats.to)).fontSize(TypeScale.MICRO)
          .fontFeature('"tnum" on').fontColor(this.palette.onSurfaceVariant)
      }
      .width('100%')
    }
    .width('100%').padding(12).borderRadius(Radius.M).backgroundColor(this.palette.block)
  }

  @Builder
  emptyChart() {
    Column({ space: 8 }) {
      SymbolGlyph($r('sys.symbol.bolt_fill')).fontSize(24).fontColor([this.palette.primaryText])
      Text(this.running ? (this.english ? 'Waiting for two consecutive samples' : '等待两次连续采样') :
        (this.english ? 'No traffic samples' : '暂无流量采样'))
        .fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium).fontColor(this.palette.onSurface)
      Text(this.english ? 'Keep the app in the foreground while the VPN is running to see traffic trends.' :
        '连接 VPN 后，在应用前台即可查看流量趋势。')
        .textAlign(TextAlign.Center).fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
    }
    .width('100%').padding(24).constraintSize({ minHeight: 160 }).justifyContent(FlexAlign.Center)
    .borderRadius(Radius.M).backgroundColor(this.palette.block)
  }

  private sampleStatus(): string {
    if (this.stats.to <= 0) { return ''; }
    return (this.frozen ? (this.english ? 'Paused' : '已固定') :
      (this.running ? (this.english ? 'Live' : '实时') : (this.english ? 'Last session' : '上次会话'))) +
      ' · ' + this.time(this.stats.to);
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
        SheetHeading({
          palette: this.palette, english: this.english, titleText: this.english ? 'Traffic trends' : '流量趋势',
          onClose: (): void => { this.onClose(); }
        })
        Row({ space: 4 }) {
          this.rangeButton(1)
          this.rangeButton(5)
          this.rangeButton(15)
        }.width('100%').padding(4).backgroundColor(this.palette.block).borderRadius(Radius.M)
        if (this.stats.points.length || this.frozen) {
          Row({ space: 10 }) {
            Text(this.sampleStatus()).fontSize(TypeScale.SUB).fontFeature('"tnum" on')
              .fontColor(this.palette.onSurfaceVariant).layoutWeight(1)
            Button(this.frozen ? (this.english ? 'Latest' : '回到最新') : (this.english ? 'Pause' : '固定'))
              .height(44).fontSize(TypeScale.SUB).padding({ left: 14, right: 14 })
              .backgroundColor(this.frozen ? this.palette.primary : this.palette.primarySoft)
              .fontColor(this.frozen ? this.palette.onPrimary : this.palette.primaryText)
              .animation(LexiMotion.selection(this.reduceMotion))
              .clickEffect(LexiMotion.press(this.reduceMotion))
              .onClick((): void => { this.toggleFreeze(); })
          }.width('100%')
        }
        if (this.stats.points.length) {
          this.chart()
          Row({ space: 8 }) {
            this.stepButton(-1)
            Column({ space: 3 }) {
              Text(this.pointLabel()).fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
                .fontColor(this.palette.onSurface).fontFeature('"tnum" on')
              Text(this.english ? 'Tap or drag to inspect' : '点按或横向拖动查看采样')
                .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
            }
            .layoutWeight(1)
            this.stepButton(1)
          }
          .width('100%')
        } else {
          this.emptyChart()
        }
        if (this.stats.to > 0) {
          Column({ space: 9 }) {
            Row({ space: 6 }) {
              Blank().layoutWeight(1)
              Text(this.english ? '↓ Download' : '↓ 下载').fontSize(TypeScale.SUB)
                .fontColor(this.lineColor(false)).layoutWeight(1.12).textAlign(TextAlign.End)
              Text(this.english ? '↑ Upload' : '↑ 上传').fontSize(TypeScale.SUB)
                .fontColor(this.lineColor(true)).layoutWeight(1.12).textAlign(TextAlign.End)
            }
            .width('100%')
            if (this.stats.points.length) {
              this.metricRow('selected')
              this.metricRow('average')
              this.metricRow('peak')
              this.metricRow('volume')
              Divider().color(this.palette.divider)
            }
            this.metricRow('total')
          }
          .width('100%').backgroundColor(this.palette.block).padding(14).borderRadius(Radius.M)
        }
        if (this.stats.points.length) {
          Text((this.english ? 'Sampled ' : '已采样 ') + this.seconds(this.stats.coveredMs) +
            ' / ' + this.seconds(this.stats.to - this.stats.from) + (this.english ? ' · Peak connections ' : ' · 连接峰值 ') +
            this.stats.connectionPeak)
            .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurface).width('100%')
        }
        if (this.stats.to > 0) {
          Text(this.english ?
            'Totals come from the core. Averages and volumes use complete foreground samples only. Gaps are excluded. Chart samples stay in memory for up to 15 minutes.' :
            '累计值由内核提供。时段流量与均速只统计前台完整采样，跳过空档。曲线采样点仅在内存中保留最近 15 分钟。')
            .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).width('100%')
        }
      }
      .width('100%').padding({ left: 18, right: 18, top: 18, bottom: 24 })
    }
    .width('100%').scrollBar(BarState.Auto)
  }
}
