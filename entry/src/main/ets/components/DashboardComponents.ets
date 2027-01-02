import { ImmersiveTitleStyle } from '../common/ImmersiveTitleStyle';
import { LexiMotion } from '../common/LexiMotion';
import { ServicePresentation } from '../common/ServicePresentation';
import { PresentationStyle } from '../common/PresentationStyle';
// DashboardComponents.ets — Pure Mobile FlClash Dashboard Cards & Editor (No Desktop View, No Pre-installed Examples)

import { LengthMetrics } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { ResponsiveLayout } from '../common/ResponsiveLayout';
import { FlClashColorPalette, I18n, ThemeManager } from '../common/ThemeManager';
import { Radius, TypeScale } from '../common/DesignTokens';
import {
  DashboardFeedKind,
  DashboardWidgetConfigItem,
  OutboundModeType,
  ProfileSubscriptionModel,
  ProxyGroupItem,
  ServiceProbeItem
} from '../core/CoreProtocol';
import { ProfileSummary } from '../core/ProfileSummary';
import { AppStateStore } from '../store/AppStateStore';
import { DashboardUsage } from './DashboardUsage';
import { DashboardQuickPick } from './DashboardQuickPick';
import { TrafficTrendSheet } from './TrafficTrendSheet';
import { ProfileMetricsView } from './ProfileMetricsView';

@Component
export struct WaveLineChartView {
  @Prop waveValues: number[] = [];
  @Prop lineColor: string = '#007AFF';
  @Prop fillAlphaHex: string = '#26007AFF';
  @Prop chartHeight: number = 50;
  @Prop @Watch('onRevisionChange') revisionTick: number = 0;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);

  onRevisionChange(): void {
    this.drawWave();
  }

  private drawWave(): void {
    const w: number = this.ctx.width;
    const h: number = this.ctx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    this.ctx.clearRect(0, 0, w, h);
    const pts: number[] = this.waveValues;
    if (pts.length < 2) {
      return;
    }

    // In FlClash traffic.dart: idle traffic (all zero) leaves no line
    let hasNonZero: boolean = false;
    let maxVal: number = 100;
    for (let i = 0; i < pts.length; i++) {
      if (pts[i] > 0) {
        hasNonZero = true;
      }
      if (pts[i] > maxVal) {
        maxVal = pts[i];
      }
    }
    if (!hasNonZero) {
      return;
    }

    const stepX: number = w / (pts.length - 1);
    const topPad: number = 6;
    const usableH: number = h - topPad - 2;

    this.ctx.beginPath();
    for (let i = 0; i < pts.length; i++) {
      const x: number = i * stepX;
      const ratio: number = Math.min(1, Math.max(0, pts[i] / maxVal));
      const y: number = topPad + usableH * (1 - ratio);
      if (i === 0) {
        this.ctx.moveTo(x, y);
      } else {
        const prevX: number = (i - 1) * stepX;
        const prevRatio: number = Math.min(1, Math.max(0, pts[i - 1] / maxVal));
        const prevY: number = topPad + usableH * (1 - prevRatio);
        const midX: number = (prevX + x) / 2;
        this.ctx.bezierCurveTo(midX, prevY, midX, y, x, y);
      }
    }
    this.ctx.strokeStyle = this.lineColor;
    this.ctx.lineWidth = 2.0;
    this.ctx.lineCap = 'round';
    this.ctx.stroke();

    this.ctx.lineTo(w, h);
    this.ctx.lineTo(0, h);
    this.ctx.closePath();
    this.ctx.fillStyle = this.fillAlphaHex;
    this.ctx.fill();
  }

  build() {
    Canvas(this.ctx)
      .width('100%')
      .height(this.chartHeight)
      .onReady((): void => {
        this.drawWave();
      })
  }
}

@Component
export struct WavyProgressView {
  @Prop progressRatio: number = 0.0;
  @Prop activeColor: string = '#007AFF';
  @Prop trackColor: string = '#3C3C44';
  @Prop @Watch('onProgressChanged') revisionTick: number = 0;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);

  onProgressChanged(): void {
    this.drawWavyBar();
  }

  private drawWavyBar(): void {
    const w: number = this.ctx.width;
    const h: number = this.ctx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    this.ctx.clearRect(0, 0, w, h);

    const mid: number = h / 2;
    const stroke: number = 3.5;
    const amplitude: number = 2.8;
    const wavelength: number = 14.0;
    const gap: number = 6.0;
    const stopRadius: number = 2.2;
    const startX: number = stroke / 2;
    const endX: number = w - stroke / 2;
    const clamped: number = Math.min(1.0, Math.max(0.0, this.progressRatio));
    const splitX: number = startX + (endX - startX) * clamped;

    if (clamped > 0) {
      this.ctx.beginPath();
      this.ctx.moveTo(startX, mid);
      for (let x = startX; x <= splitX; x += 1) {
        const y: number = mid + amplitude * Math.sin(((x - startX) / wavelength) * 2 * Math.PI);
        this.ctx.lineTo(x, y);
      }
      this.ctx.strokeStyle = this.activeColor;
      this.ctx.lineWidth = stroke;
      this.ctx.lineCap = 'round';
      this.ctx.stroke();
    }

    const trackStart: number = clamped > 0 ? (splitX + gap + stroke) : startX;
    if (trackStart < endX - stopRadius * 2) {
      this.ctx.beginPath();
      this.ctx.moveTo(trackStart, mid);
      this.ctx.lineTo(endX - stopRadius * 2 - gap, mid);
      this.ctx.strokeStyle = this.trackColor;
      this.ctx.lineWidth = stroke;
      this.ctx.lineCap = 'round';
      this.ctx.stroke();
    }

    if (clamped < 1.0) {
      this.ctx.beginPath();
      this.ctx.arc(endX - stopRadius, mid, stopRadius, 0, 2 * Math.PI);
      this.ctx.fillStyle = this.activeColor;
      this.ctx.fill();
    }
  }

  build() {
    Canvas(this.ctx)
      .width('100%')
      .height(14)
      .onReady((): void => {
        this.drawWavyBar();
      })
  }
}

@Component
export struct CurrentOutboundCardView {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop revisionTick: number = 0;
  @Prop liveStatsTick: number = 0;
  @Prop framed: boolean = true;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  onOpenIpSheet: () => void = (): void => {};
  onOpenIpPurity: () => void = (): void => {};
  onRequireProfile: () => void = (): void => {};

  private store: AppStateStore = AppStateStore.getInstance();

  private isRunningReactive(): boolean {
    return this.revisionTick >= 0 && this.store.isRunning;
  }

  private isTransitioningReactive(): boolean {
    return this.revisionTick >= 0 && this.store.isVpnTransitioning;
  }

  private getConnectionState(): string {
    if (this.isTransitioningReactive()) {
      if (this.store.coreStatus !== 'connecting') {
        return this.store.localeLang === 'en_US' ? 'Stopping…' : '断开中…';
      }
      return this.store.localeLang === 'en_US' ? 'Connecting…' : '连接中…';
    }
    if (this.isRunningReactive()) {
      return this.store.localeLang === 'en_US' ? 'Connected' : '已连接';
    }
    return this.store.localeLang === 'en_US' ? 'Not connected' : '未连接';
  }

  private hasProfilesReactive(): boolean {
    return this.revisionTick >= 0 && this.store.hasProfiles();
  }

  private getCoreUnavailableNotice(): string {
    const _t: number = this.revisionTick;
    if (_t < 0) {
      return '';
    }
    const err: string = this.store.lastOperationError.length > 0
      ? this.store.lastOperationError
      : this.store.getRuntimeUnavailableReason();
    return err;
  }

  private showConnectUnavailableFeedback(): void {
    const reason: string = this.getCoreUnavailableNotice();
    const msg: string = reason.length > 0
      ? reason
      : (this.store.localeLang === 'en_US'
        ? 'Failed to start mihomo core or system VPN. Check your profile and VPN permission.'
        : '代理核心或系统 VPN 启动失败，请检查配置有效性及系统 VPN 授权状态后重试。');
    try {
      this.getUIContext().showAlertDialog(PresentationStyle.notice(this.palette, {
        title: this.store.localeLang === 'en_US' ? 'Cannot Connect' : '无法启动代理连接',
        message: msg,
        confirm: {
          value: this.store.localeLang === 'en_US' ? 'OK' : '知道了',
          action: (): void => {}
        }
      }));
    } catch (_dialogErr) {
      try {
        this.getUIContext().getPromptAction().showToast({ message: msg, duration: 3000 });
      } catch (_toastErr) {
        // ignore
      }
    }
  }

  private async handleToggleConnect(): Promise<void> {
    if (this.isTransitioningReactive()) { return; }
    if (!this.hasProfilesReactive()) {
      this.onRequireProfile();
      return;
    }
    if (!await this.store.toggleRunningAsync()) {
      this.showConnectUnavailableFeedback();
    }
  }

  private actionLabel(): string {
    const en: boolean = this.store.localeLang === 'en_US';
    if (this.isTransitioningReactive()) { return this.getConnectionState(); }
    if (!this.hasProfilesReactive()) { return en ? 'Add Profile' : '添加配置'; }
    if (this.isRunningReactive()) { return en ? 'Disconnect' : '断开'; }
    return en ? 'Connect' : '连接';
  }

  private hasAddress(): boolean {
    return this.revisionTick >= 0 && this.store.outboundIpInfo.ip.length > 0;
  }

  private getDisplayedIp(): string {
    const _t: number = this.revisionTick;
    if (_t >= 0 && this.store.isProbingIp) {
      return this.store.localeLang === 'en_US' ? 'Checking...' : '检测中…';
    }
    if (this.store.outboundIpInfo.ip.length === 0) {
      if (this.store.outboundProbeFailed) {
        return this.store.localeLang === 'en_US' ? 'Check failed' : '检测失败';
      }
      return this.store.localeLang === 'en_US' ? 'Check IP' : '检测出口 IP';
    }
    if (this.store.hideIp) {
      return '*****';
    }
    return this.store.outboundIpInfo.ip;
  }

  private getRunTimeText(): string {
    const _lt: number = this.liveStatsTick;
    if (_lt < 0 || !this.isRunningReactive()) {
      return '—';
    }
    return ThemeManager.formatDurationHMS(this.store.runTimeSeconds);
  }

  private getDisplayedFlag(): string {
    const _t: number = this.revisionTick;
    if (_t < 0) {
      return '';
    }
    return ThemeManager.countryFlagEmoji(
      this.store.outboundIpInfo.countryCode,
      this.store.outboundIpInfo.countryName
    );
  }

  private getDisplayedCountryName(): string {
    const _t: number = this.revisionTick;
    if (_t < 0) {
      return '';
    }
    return ThemeManager.countryDisplayName(
      this.store.outboundIpInfo.countryCode,
      this.store.outboundIpInfo.countryName,
      this.store.localeLang
    );
  }

  private locationLabel(): string {
    const country: string = this.getDisplayedCountryName();
    const org: string = this.store.outboundIpInfo.organization.trim();
    if (!country) { return org; }
    if (org.toLowerCase() === country.toLowerCase()) { return country; }
    return org ? country + ' · ' + org : country;
  }

  private qualityLabel(): string {
    if (!this.hasAddress()) { return this.store.localeLang === 'en_US' ? 'IP Purity' : 'IP 纯净度'; }
    const label: string = ThemeManager.formatIpQualityLabel(this.store.outboundIpInfo.qualityLevel, this.store.localeLang);
    const score: number = this.store.outboundIpInfo.qualityScore;
    return score > 0 ? label + ' · ' + score : label;
  }

  @Builder
  connectionSummary() {
    Column({ space: 5 }) {
      Row({ space: 6 }) {
        SymbolGlyph(this.isRunningReactive() ? $r('sys.symbol.checkmark_shield') : $r('sys.symbol.shield_checkered'))
          .fontSize(16).fontColor([this.isRunningReactive() ? this.palette.ok : this.palette.onSurfaceVariant])
        Text(this.store.localeLang === 'en_US' ? 'System VPN' : '系统 VPN')
          .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium).fontColor(this.palette.onSurfaceVariant)
      }
      Row({ space: 8 }) {
        Circle({ width: 8, height: 8 })
          .fill(this.isRunningReactive() ? this.palette.ok :
            (this.isTransitioningReactive() ? this.palette.warn : this.palette.tertiaryInk))
          .accessibilityLevel('no')
        Text(this.getConnectionState())
          .fontSize(TypeScale.NUMBER).fontWeight(FontWeight.Bold)
          .letterSpacing(TypeScale.TRACKING_DISPLAY)
          .fontColor(this.palette.onSurface)
      }
      .alignItems(VerticalAlign.Center)
      if (this.isRunningReactive()) {
        Text(this.getRunTimeText())
          .fontSize(TypeScale.BODY).fontFeature('"tnum" on').fontColor(this.palette.ok)
          .accessibilityText(I18n.t('runTime', this.store.localeLang) + ' ' + this.getRunTimeText())
      } else if (this.hasProfilesReactive()) {
        Text(this.store.getCurrentProfile()?.label ?? '')
          .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  connectionAction() {
    Button() {
      Row({ space: 7 }) {
        if (this.isTransitioningReactive()) {
          LoadingProgress().width(18).height(18).color(this.palette.onSurfaceVariant)
        } else {
          SymbolGlyph(!this.hasProfilesReactive() ? $r('sys.symbol.plus') :
            (this.isRunningReactive() ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill')))
            .fontSize(16).fontColor([this.isRunningReactive() ? this.palette.onSurface : this.palette.onPrimary])
        }
        if (!this.isTransitioningReactive()) {
          Text(this.actionLabel()).fontSize(TypeScale.BODY).fontWeight(FontWeight.Bold)
            .fontColor(this.isRunningReactive() ? this.palette.onSurface : this.palette.onPrimary)
        }
      }
    }
    .id('dashboard-connect-button')
    .accessibilityText(this.actionLabel())
    .constraintSize({ minHeight: 48, minWidth: 96 })
    .padding({ left: 18, right: 18, top: 10, bottom: 10 })
    .backgroundColor(this.isRunningReactive() || this.isTransitioningReactive() ? this.palette.block : this.palette.primary)
    .enabled(!this.isTransitioningReactive())
    .animation(LexiMotion.selection(this.reduceMotion))
    .clickEffect(LexiMotion.press(this.reduceMotion || this.isTransitioningReactive()))
    .onClick((): void => { this.handleToggleConnect(); })
  }

  @Builder
  addressRow() {
    Row({ space: 8 }) {
      Row({ space: 8 }) {
        if (!this.hasAddress()) {
          SymbolGlyph($r('sys.symbol.globe_badge_heart')).fontSize(17).fontColor([this.palette.onSurfaceVariant])
        }
        Column({ space: 3 }) {
          Text(this.getDisplayedIp())
            .fontSize(this.hasAddress() ? TypeScale.BODY : TypeScale.SUB)
            .fontWeight(FontWeight.Medium).fontFeature('"tnum" on')
            .fontColor(this.hasAddress() ? this.palette.onSurface : this.palette.primaryText)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.hasAddress() && this.locationLabel().length > 0) {
            Row({ space: 6 }) {
              if (this.getDisplayedFlag().length > 0) {
                Text(this.getDisplayedFlag()).fontSize(17).lineHeight('20fp').maxFontScale(1.35)
                  .maxLines(1).accessibilityLevel('no')
              }
              Text(this.locationLabel())
                .fontSize(TypeScale.SUB).lineHeight('20fp').fontColor(this.palette.onSurfaceVariant)
                .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
            }.width('100%').alignItems(VerticalAlign.Top)
          }
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      }
      .layoutWeight(1).constraintSize({ minHeight: 44 })
      .accessibilityGroup(true).focusable(true)
      .clickEffect(LexiMotion.press(this.reduceMotion || !this.hasAddress(), 'row'))
      .onClick((): void => {
        if (this.hasAddress()) { this.onOpenIpSheet(); }
        else { this.store.refreshOutboundIp(); }
      })
      if (this.hasAddress()) {
        Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
          SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(18).fontColor([this.palette.primaryText])
        }
        .id('dashboard-refresh-ip').width(44).height(44).padding(0).backgroundColor(Color.Transparent)
        .borderRadius(Radius.S).enabled(this.revisionTick >= 0 && !this.store.isProbingIp)
        .accessibilityText(this.store.localeLang === 'en_US' ? 'Refresh IP' : '刷新出口 IP')
        .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
        .onClick((): void => { this.store.refreshOutboundIp(); })
      } else {
        this.qualityAction()
      }
    }
    .width('100%').padding({ top: this.hasAddress() ? 10 : 4 })
  }

  @Builder
  qualityAction() {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 4 }) {
        Text(this.qualityLabel())
          .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
          .fontColor(this.hasAddress()
            ? ThemeManager.ipQualityTextColor(this.store.outboundIpInfo.qualityLevel, this.palette)
            : this.palette.primaryText)
        SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(12).fontColor([this.palette.tertiaryInk])
      }
    }
    .constraintSize({ minHeight: 44 })
    .padding(0).backgroundColor(Color.Transparent)
    .accessibilityText(this.hasAddress() ? (this.store.localeLang === 'en_US' ? 'IP Purity, ' : 'IP 纯净度，') +
      this.qualityLabel() : this.qualityLabel())
    .clickEffect(LexiMotion.press(this.reduceMotion))
    .onClick((): void => { this.onOpenIpPurity(); })
  }

  build() {
    Column() {
      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center, justifyContent: FlexAlign.SpaceBetween,
        space: { main: LengthMetrics.vp(10), cross: LengthMetrics.vp(12) } }) {
        this.connectionSummary()
        this.connectionAction()
      }
      .width('100%')
      .margin({ bottom: 15 })

      Divider().color(this.palette.divider).strokeWidth(0.5)
      this.addressRow()
      if (this.hasAddress()) {
        Row() {
          Text(ThemeManager.formatIpTypeLabel(this.store.outboundIpInfo.ipType, this.store.localeLang))
            .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant).layoutWeight(1)
          this.qualityAction()
        }.width('100%')
      }
      DashboardQuickPick({
        palette: this.palette, english: this.store.localeLang === 'en_US', revisionTick: this.revisionTick
      })
      if (!this.isRunningReactive() && this.hasProfilesReactive() && this.getCoreUnavailableNotice().length > 0) {
        Text(this.getCoreUnavailableNotice())
          .fontSize(TypeScale.SUB).fontColor(this.palette.onErrorContainer)
          .padding(10).width('100%').backgroundColor(this.palette.errorContainer).borderRadius(Radius.S)
      }
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 18, bottom: 10 })
    .backgroundColor(this.palette.card)
    .border({ width: this.framed ? 0.5 : 0, color: this.framed ? this.palette.cardBorder : Color.Transparent })
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
  }
}

@Component
export struct MobileNetworkSpeedCardView {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop revisionTick: number = 0;
  @Prop liveStatsTick: number = 0;
  @Prop framed: boolean = true;
  @State private trendsOpen: boolean = false;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;

  private store: AppStateStore = AppStateStore.getInstance();

  @Builder
  trends() {
    TrafficTrendSheet({
      palette: this.palette,
      english: this.store.localeLang === 'en_US',
      onClose: (): void => { this.trendsOpen = false; }
    })
  }

  private wave(isUp: boolean, tick: number): number[] {
    if (tick < 0) { return []; }
    return isUp ? this.store.uploadWaveHistory : this.store.downloadWaveHistory;
  }

  private getSpeedNum(isUp: boolean): string {
    const _t: number = this.revisionTick + this.liveStatsTick;
    const val: number = _t >= 0 ? (isUp ? this.store.currentUploadSpeed : this.store.currentDownloadSpeed) : 0;
    if (val <= 0) {
      return '0';
    }
    return ThemeManager.formatSpeedValueAndUnit(val)[0];
  }

  private getSpeedUnit(isUp: boolean): string {
    const _t: number = this.revisionTick + this.liveStatsTick;
    const val: number = _t >= 0 ? (isUp ? this.store.currentUploadSpeed : this.store.currentDownloadSpeed) : 0;
    if (val <= 0) {
      return 'B/s';
    }
    return ThemeManager.formatSpeedValueAndUnit(val)[1];
  }

  private getTotalStr(isUp: boolean): string {
    const _t: number = this.revisionTick + this.liveStatsTick;
    const val: number = _t >= 0 ? (isUp ? this.store.totalUploadBytes : this.store.totalDownloadBytes) : 0;
    return `${I18n.t('total', this.store.localeLang)} ${ThemeManager.formatBytes(val)}`;
  }

  private showHistory(): boolean {
    const tick: number = this.revisionTick + this.liveStatsTick;
    return this.wave(true, tick).some((v: number): boolean => v > 0) ||
      this.wave(false, tick).some((v: number): boolean => v > 0);
  }

  @Builder
  speedReading(upload: boolean) {
    Column({ space: 5 }) {
      Row({ space: 5 }) {
        SymbolGlyph(upload ? $r('sys.symbol.arrow_up') : $r('sys.symbol.arrow_down'))
          .fontSize(15).fontWeight(FontWeight.Bold)
          .fontColor([upload ? this.palette.onSurfaceVariant : this.palette.primaryText])
        Text(I18n.t(upload ? 'upload' : 'download', this.store.localeLang))
          .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium).fontColor(this.palette.onSurfaceVariant)
      }
      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Baseline, space: { main: LengthMetrics.vp(5) } }) {
        Text(this.getSpeedNum(upload))
          .fontSize(TypeScale.NUMBER).fontWeight(FontWeight.Bold)
          .letterSpacing(TypeScale.TRACKING_DISPLAY)
          .fontFeature('"tnum" on').fontColor(this.palette.onSurface)
        Text(this.getSpeedUnit(upload))
          .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium).fontColor(this.palette.onSurfaceVariant)
      }.width('100%')
      Text(this.getTotalStr(upload))
        .fontSize(TypeScale.SUB).fontFeature('"tnum" on').fontColor(this.palette.onSurfaceVariant)
      if (this.showHistory()) {
        WaveLineChartView({
          waveValues: this.wave(upload, this.revisionTick + this.liveStatsTick),
          lineColor: upload ? this.palette.onSurfaceVariant : this.palette.primaryText,
          fillAlphaHex: '#20' + (upload ? this.palette.onSurfaceVariant : this.palette.primary).substring(1),
          chartHeight: 36,
          revisionTick: this.revisionTick + this.liveStatsTick
        })
      }
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
    .accessibilityGroup(true)
  }

  build() {
    Column({ space: 6 }) {
      Row({ space: 10 }) {
        Text(I18n.t('networkSpeed', this.store.localeLang))
          .fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold)
          .letterSpacing(TypeScale.TRACKING_HEADING)
          .fontColor(this.palette.onSurface).layoutWeight(1)
        Button({ type: ButtonType.Normal }) {
          Row({ space: 4 }) {
            Text(this.store.localeLang === 'en_US' ? 'Trends' : '流量趋势')
              .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium).fontColor(this.palette.primaryText)
            SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(12).fontColor([this.palette.tertiaryInk])
          }
        }
        .constraintSize({ minHeight: 44 }).padding(0).backgroundColor(Color.Transparent)
        .clickEffect(LexiMotion.press(this.reduceMotion))
        .onClick((): void => { this.trendsOpen = true; })
      }
      .width('100%')
      Row({ space: 18 }) {
        this.speedReading(true)
        Divider().vertical(true).height(50).strokeWidth(0.5).color(this.palette.divider)
        this.speedReading(false)
      }.width('100%').alignItems(VerticalAlign.Center)
      Divider().color(this.palette.divider).strokeWidth(0.5).margin({ top: 6 })
      DashboardUsage({ palette: this.palette, english: this.store.localeLang === 'en_US' })
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 10, bottom: 10 })
    .backgroundColor(this.palette.card)
    .border({ width: this.framed ? 0.5 : 0, color: this.framed ? this.palette.cardBorder : Color.Transparent })
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
    .bindSheet($$this.trendsOpen, this.trends, PresentationStyle.windowSheet(this.getUIContext(), this.palette, this.windowWidthVp))
  }
}

@Component
export struct OutboundModeCardView {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop @Watch('syncMode') revisionTick: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  @State private visualMode: OutboundModeType = 'rule';

  private store: AppStateStore = AppStateStore.getInstance();

  aboutToAppear(): void {
    this.syncMode();
  }

  private syncMode(): void {
    if (!this.store.routeBusy) {
      this.visualMode = this.store.outboundMode;
    }
  }

  private modeIndex(): number {
    if (this.visualMode === 'global') { return 1; }
    if (this.visualMode === 'direct') { return 2; }
    return 0;
  }

  private isModeSelected(mode: OutboundModeType): boolean {
    return this.revisionTick >= 0 && this.visualMode === mode;
  }

  @Builder
  modeSegmentButton(mode: OutboundModeType) {
    Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
      Row({ space: 5 }) {
        if (this.revisionTick >= 0 && this.store.pendingOutboundMode === mode) {
          LoadingProgress().width(15).height(15).color(this.palette.primaryText)
        }
        Text(I18n.t(mode, this.store.localeLang))
          .fontSize(TypeScale.BODY).maxFontScale(this.windowWidthVp < 360 ? 1.2 : 1.4)
          .maxLines(1).minFontSize(TypeScale.CAPTION).maxFontSize(TypeScale.BODY)
          .fontWeight(this.isModeSelected(mode) ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.isModeSelected(mode) ? this.palette.onSurface : this.palette.onSurfaceVariant)
          .animation(LexiMotion.selection(this.reduceMotion))
      }
    }
    .accessibilityText(I18n.t(mode, this.store.localeLang))
    .accessibilitySelected(this.isModeSelected(mode))
    .layoutWeight(1).height(44).padding({ top: 6, bottom: 6 })
    .backgroundColor(Color.Transparent)
    .borderRadius(Radius.S)
    .enabled(this.revisionTick >= 0 && !this.store.routeBusy)
    .clickEffect(LexiMotion.press(this.reduceMotion || this.store.routeBusy, 'icon'))
    .onClick(async (): Promise<void> => {
      if (this.store.routeBusy || this.store.outboundMode === mode) { return; }
      this.visualMode = mode;
      const error: string = await this.store.setOutboundMode(mode);
      this.visualMode = this.store.outboundMode;
      if (error) {
        try { this.getUIContext().getPromptAction().showToast({ message: error }); } catch (_closed) {}
      }
    })
  }

  build() {
    Column({ space: 12 }) {
      Text(I18n.t('outboundMode', this.store.localeLang))
        .fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold)
        .letterSpacing(TypeScale.TRACKING_HEADING)
        .fontColor(this.palette.onSurface).width('100%')
      Stack({ alignContent: Alignment.Start }) {
        Row()
          .width('33.333%')
          .height(44)
          .borderRadius(Radius.S)
          .backgroundColor(this.palette.isDark ? this.palette.inset : this.palette.card)
          .border({ width: 0.5, color: this.palette.cardBorder })
          .shadow({
            radius: 6,
            color: this.palette.isDark ? '#38000000' : '#14000000',
            offsetX: 0,
            offsetY: 1.5
          })
          .translate({ x: LexiMotion.indicatorOffset(this.modeIndex()) })
          .animation(LexiMotion.tabSelection(this.reduceMotion))
          .hitTestBehavior(HitTestMode.None)
          .accessibilityLevel('no')
        Row({ space: 0 }) {
          this.modeSegmentButton('rule')
          this.modeSegmentButton('global')
          this.modeSegmentButton('direct')
        }
        .width('100%')
        .height(44)
      }
      .width('100%').padding(3)
      .backgroundColor(this.palette.block).borderRadius(Radius.M)
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 16, bottom: 16 })
    .backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
  }
}

@Component
export struct VpnCardView {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop revisionTick: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  onRequireProfile: () => void = (): void => {};

  private store: AppStateStore = AppStateStore.getInstance();

  private isVpnEnabledReactive(): boolean {
    return this.revisionTick >= 0 && this.store.vpnEnabled;
  }

  private isTransitioningReactive(): boolean {
    return this.revisionTick >= 0 && this.store.isVpnTransitioning;
  }

  private hasProfilesReactive(): boolean {
    return this.revisionTick >= 0 && this.store.hasProfiles();
  }

  private getVpnSubtitle(): string {
    if (this.isTransitioningReactive()) {
      return this.isVpnEnabledReactive()
        ? (this.store.localeLang === 'en_US' ? 'Stopping VPN…' : '正在断开系统 VPN…')
        : (this.store.localeLang === 'en_US' ? 'Starting VPN…' : '正在拉起系统 VPN…');
    }
    if (this.isVpnEnabledReactive()) {
      return I18n.t('enabled', this.store.localeLang);
    }
    if (!this.hasProfilesReactive()) {
      return this.store.localeLang === 'en_US' ? 'Add a profile first' : '请先添加配置';
    }
    return this.store.localeLang === 'en_US' ? 'Tap to start system VPN' : '点击开启系统 VPN';
  }

  private showVpnFailureDialog(): void {
    const err: string = this.store.lastOperationError.length > 0
      ? this.store.lastOperationError
      : this.store.getRuntimeUnavailableReason();
    const message: string = err.length > 0
      ? err
      : (this.store.localeLang === 'en_US'
        ? 'Failed to start system VPN extension. Please confirm VPN authorization and profile settings.'
        : '系统 VPN 启动失败，请检查配置有效性及系统 VPN 授权状态后重试。');
    try {
      this.getUIContext().showAlertDialog(PresentationStyle.notice(this.palette, {
        title: this.store.localeLang === 'en_US' ? 'VPN Start Failed' : 'VPN 启动失败',
        message: message,
        confirm: {
          value: this.store.localeLang === 'en_US' ? 'OK' : '知道了',
          action: (): void => {}
        }
      }));
    } catch (_dialogErr) {
      try {
        this.getUIContext().getPromptAction().showToast({ message: message, duration: 3000 });
      } catch (_toastErr) {
        // ignore
      }
    }
  }

  private async handleToggleVpn(): Promise<void> {
    if (!this.store.hasProfiles()) {
      try {
        this.getUIContext().getPromptAction().showToast({
          message: this.store.localeLang === 'en_US'
            ? 'Add a profile to get started'
            : '添加一个配置文件后即可开始使用',
          duration: 1600
        });
      } catch (_toastErr) {
        // ignore
      }
      this.onRequireProfile();
      return;
    }
    if (this.store.isVpnTransitioning) {
      return;
    }
    const ok: boolean = await this.store.toggleRunningAsync();
    if (!ok) {
      this.showVpnFailureDialog();
    }
  }

  build() {
    Row({ space: 14 }) {
      Stack({ alignContent: Alignment.Center }) {
        Column()
          .width(48)
          .height(48)
          .borderRadius(this.isVpnEnabledReactive() ? 16 : 24)
          .backgroundColor(this.isVpnEnabledReactive() ? this.palette.primary : this.palette.block)
        SymbolGlyph($r('sys.symbol.shield_checkered'))
          .fontSize(22)
          .fontColor([this.isVpnEnabledReactive() ? this.palette.onPrimary : this.palette.onSurfaceVariant])
      }

      Column({ space: 2 }) {
        Text('VPN')
          .fontSize(TypeScale.HEADLINE)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
        Text(this.getVpnSubtitle())
          .fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.onSurfaceVariant)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Toggle({ type: ToggleType.Switch, isOn: this.isVpnEnabledReactive() })
        .selectedColor(this.palette.primary)
        .systemMaterial(ImmersiveTitleStyle.controlMaterial(this.liquidGlassEnabled))
        .opacity(this.hasProfilesReactive() ? (this.isTransitioningReactive() ? 0.65 : 1) : 0.55)
        .hitTestBehavior(HitTestMode.None)
    }
    .id('dashboard-vpn-card')
    .accessibilityGroup(true).focusable(true)
    .accessibilityText('VPN, ' + this.getVpnSubtitle())
    .width('100%')
    .padding({ left: 18, right: 18, top: 16, bottom: 16 })
    .backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
    .alignItems(VerticalAlign.Center)
    .hoverEffect(HoverEffect.Highlight)
    .clickEffect(LexiMotion.press(this.reduceMotion, 'row'))
    .onClick((): void => {
      this.handleToggleVpn();
    })
  }
}

@Component
export struct IntranetIpCardView {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop revisionTick: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  @State showLanQr: boolean = false;

  private store: AppStateStore = AppStateStore.getInstance();

  private hasValidLanIp(): boolean {
    const ip: string = this.getIntranetIpText();
    return ip.length > 0 && ip !== '—' && ip !== '127.0.0.1';
  }

  private lanProxyShareUri(): string {
    return `http://${this.getIntranetIpText()}:${this.store.mixedPort}`;
  }

  private copyIpAddress(): void {
    const text: string = this.store.allowLan
      ? `${this.store.intranetIp}:${this.store.mixedPort}`
      : this.store.intranetIp;
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setData(data);
      this.getUIContext().getPromptAction().showToast({
        message: `${this.store.localeLang === 'en_US' ? 'Copied' : '已复制'}: ${text}`,
        duration: 1500
      });
    } catch (e) {
      // ignore sandbox clipboard errors
    }
  }

  private getIntranetIpText(): string {
    return this.revisionTick >= 0 ? this.store.intranetIp : '—';
  }

  private isAllowLanReactive(): boolean {
    return this.revisionTick >= 0 && this.store.allowLan;
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.globe_badge_heart'))
          .fontSize(16)
          .fontColor([this.palette.onSurfaceVariant])
        Text(I18n.t('intranetIp', this.store.localeLang))
          .fontSize(TypeScale.HEADLINE)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
        Blank()
        if (this.hasValidLanIp()) {
          Text(this.showLanQr
            ? (this.store.localeLang === 'en_US' ? 'Hide QR' : '收起码')
            : (this.store.localeLang === 'en_US' ? 'QR' : '二维码'))
            .fontSize(TypeScale.CAPTION)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.showLanQr ? this.palette.onPrimary : this.palette.primaryText)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(Radius.M)
            .backgroundColor(this.showLanQr ? this.palette.primary : this.palette.primarySoft)
            .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
            .onClick((): void => {
              LexiMotion.disclose(this.getUIContext(), this.reduceMotion, (): void => {
                this.showLanQr = !this.showLanQr;
              });
            })
        }
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.plus_square_on_square'))
            .fontSize(15)
            .fontColor([this.palette.onSurfaceVariant])
        }
        .width(28)
        .height(28)
        .borderRadius(14)
        .backgroundColor(this.palette.block)
        .clickEffect(LexiMotion.press(this.reduceMotion))
        .onClick((): void => {
          this.copyIpAddress();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(this.getIntranetIpText())
        .fontSize(TypeScale.TITLE_L)
        .fontWeight(FontWeight.Bold)
        .fontFeature('"tnum" on')
        .fontColor(this.palette.onSurface)
        .margin({ top: 12, bottom: 14 })

      Row({ space: 10 }) {
        Column({ space: 2 }) {
          Text(I18n.t('allowLan', this.store.localeLang))
            .fontSize(TypeScale.SUB)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.onSurface)
          Text(this.isAllowLanReactive()
            ? `端口 ${this.store.mixedPort}`
            : I18n.t('disabled', this.store.localeLang))
            .fontSize(TypeScale.CAPTION)
            .fontColor(this.palette.onSurfaceVariant)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Toggle({ type: ToggleType.Switch, isOn: this.isAllowLanReactive() })
          .selectedColor(this.palette.primary)
          .systemMaterial(ImmersiveTitleStyle.controlMaterial(this.liquidGlassEnabled))
          .onChange((isOn: boolean): void => {
            this.store.allowLan = isOn;
            this.store.notify();
          })
      }
      .width('100%')
      .padding({ left: 14, right: 12, top: 10, bottom: 10 })
      .backgroundColor(this.palette.block)
      .borderRadius(Radius.XL)
      .alignItems(VerticalAlign.Center)

      if (this.showLanQr && this.hasValidLanIp()) {
        Column({ space: 8 }) {
          Stack({ alignContent: Alignment.Center }) {
            QRCode(this.lanProxyShareUri())
              .width(132)
              .height(132)
              .color('#1C1C1E')
              .backgroundColor('#FFFFFF')
          }
          .padding(10)
          .backgroundColor('#FFFFFF')
          .borderRadius(Radius.L)

          Text(`HTTP / SOCKS5 · ${this.getIntranetIpText()}:${this.store.mixedPort}`)
            .fontSize(TypeScale.CAPTION)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.onSurface)
            .copyOption(CopyOptions.LocalDevice)

          Text(this.isAllowLanReactive()
            ? (this.store.localeLang === 'en_US'
              ? 'Other devices on the same Wi-Fi can configure this proxy address.'
              : '同局域网设备扫码或填入此地址与端口即可共享代理。')
            : (this.store.localeLang === 'en_US'
              ? 'Enable Allow LAN above to accept connections from other devices.'
              : '请先开启上方「允许局域网连接」后再由其他设备接入。'))
            .fontSize(TypeScale.CAPTION)
            .fontColor(this.palette.onSurfaceVariant)
            .textAlign(TextAlign.Center)
        }
        .width('100%')
        .padding(14)
        .margin({ top: 12 })
        .backgroundColor(this.palette.block)
        .borderRadius(Radius.XL)
        .alignItems(HorizontalAlign.Center)
        .transition(LexiMotion.panel(this.reduceMotion))
      }
    }
    .width('100%')
    .padding(18)
    .backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
    .alignItems(HorizontalAlign.Start)
  }
}

@Component
export struct ProfileSummaryCardView {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop revisionTick: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  onNavigateProfiles: () => void = (): void => {};

  private store: AppStateStore = AppStateStore.getInstance();

  // A cached tab can refresh a child before the enclosing conditional has been removed.
  private currentProfile(): ProfileSubscriptionModel | null {
    return this.revisionTick >= 0 ? this.store.getCurrentProfile() : null;
  }

  private getUsageRatio(p: ProfileSubscriptionModel | null): number {
    if (p === null) { return 0; }
    if (p.totalBytes <= 0) {
      return 0;
    }
    const used: number = p.usedUploadBytes + p.usedDownloadBytes;
    return Math.min(1.0, Math.max(0.0, used / p.totalBytes));
  }

  private getDaysLeftStr(p: ProfileSubscriptionModel | null): string {
    if (p === null) { return ''; }
    return ProfileSummary.expiry(p, this.store.localeLang === 'en_US');
  }

  private getSubscriptionReminderText(p: ProfileSubscriptionModel | null): string {
    if (p === null) { return ''; }
    const isEn: boolean = this.store.localeLang === 'en_US';
    if (p.expireTimestamp > 0) {
      const diffDays: number = Math.ceil((p.expireTimestamp - Date.now() / 1000) / 86400);
      if (diffDays <= 0) {
        return isEn ? 'Expired' : '订阅已过期';
      }
      if (diffDays <= 7) {
        return isEn ? `Expiring in ${diffDays}d` : `${diffDays} 天内到期`;
      }
    }
    if (p.totalBytes > 0) {
      const ratio: number = this.getUsageRatio(p);
      if (ratio >= 0.85) {
        const remainPct: number = Math.max(0, Math.round((1 - ratio) * 100));
        return isEn ? `${remainPct}% left` : `余量不足（剩 ${remainPct}%）`;
      }
    }
    return '';
  }

  private isReminderUrgent(p: ProfileSubscriptionModel | null): boolean {
    if (p === null) { return false; }
    if (p.expireTimestamp > 0 && p.expireTimestamp * 1000 <= Date.now()) {
      return true;
    }
    if (p.totalBytes > 0 && this.getUsageRatio(p) >= 0.95) {
      return true;
    }
    return false;
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.doc_text'))
          .fontSize(16)
          .fontColor([this.palette.onSurfaceVariant])
        Text(I18n.t('profile', this.store.localeLang))
          .fontSize(TypeScale.HEADLINE)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
        Blank()

        if (this.currentProfile()?.sourceType === 'url') {
          Button({ type: ButtonType.Circle }) {
            if (this.currentProfile()?.isUpdating) {
              LoadingProgress().width(18).height(18).color(this.palette.primaryText)
            } else {
              SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                .fontSize(16).maxFontScale(1.35).fontColor([this.palette.onSurfaceVariant])
            }
          }
          .width(36).height(36).padding(0)
          .responseRegion({ x: -4, y: -4, width: 44, height: 44 })
          .enabled(!this.currentProfile()?.isUpdating)
          .accessibilityText(this.store.localeLang === 'en_US' ? 'Update current profile' : '更新当前配置')
          .backgroundColor(this.palette.block)
          .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
          .onClick((): void => {
            const p: ProfileSubscriptionModel | null = this.store.getCurrentProfile();
            if (p !== null) {
              this.store.syncProfileById(p.id).then((message: string): void => {
                if (message.length > 0) {
                  try {
                    this.getUIContext().getPromptAction().showToast({ message: message, duration: 3000 });
                  } catch (_toastErr) {}
                }
              });
            }
          })
        }

        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(14)
          .fontColor([this.palette.tertiaryInk])
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.currentProfile() === null) {
        Text(this.store.localeLang === 'en_US' ? 'Add Profile' : '添加配置')
          .fontSize(TypeScale.TITLE)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
          .margin({ top: 12 })
      } else {
        Row({ space: 8 }) {
          Text(this.currentProfile()?.label ?? '')
            .fontSize(TypeScale.TITLE)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.onSurface)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          if (this.getSubscriptionReminderText(this.currentProfile()).length > 0) {
            Text(this.getSubscriptionReminderText(this.currentProfile()))
              .fontSize(TypeScale.MICRO)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.isReminderUrgent(this.currentProfile())
                ? this.palette.onErrorContainer : this.palette.primaryText)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .backgroundColor(this.isReminderUrgent(this.currentProfile())
                ? this.palette.errorContainer : this.palette.primarySoft)
              .borderRadius(Radius.S)
          } else {
            Text(this.getDaysLeftStr(this.currentProfile()))
              .fontSize(TypeScale.CAPTION)
              .fontColor(this.palette.onSurfaceVariant)
          }
        }
        .width('100%')
        .margin({ top: 12, bottom: 14 })
        .alignItems(VerticalAlign.Center)

        ProfileMetricsView({
          palette: this.palette, english: this.store.localeLang === 'en_US',
          totalBytes: this.currentProfile()?.totalBytes ?? 0,
          usedBytes: (this.currentProfile()?.usedUploadBytes ?? 0) + (this.currentProfile()?.usedDownloadBytes ?? 0),
          hasUsage: ProfileSummary.hasUsage(this.currentProfile()),
          groups: this.currentProfile()?.groupsCount ?? 0,
          proxies: this.currentProfile()?.proxiesCount ?? 0,
          rules: this.currentProfile()?.rulesCount ?? 0
        })
      }
    }
    .width('100%')
    .padding(18)
    .backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
    .alignItems(HorizontalAlign.Start)
    .hoverEffect(HoverEffect.Highlight)
    .clickEffect(LexiMotion.press(this.reduceMotion, 'row'))
    .onClick((): void => {
      this.onNavigateProfiles();
    })
  }
}

@Component
export struct ServiceStatusCardView {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop revisionTick: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  onOpenServicesSheet: () => void = (): void => {};

  private store: AppStateStore = AppStateStore.getInstance();

  private probes(_revision: number): ServiceProbeItem[] { return this.store.serviceProbes.slice(0, 2); }

  build() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.checkmark_shield'))
          .fontSize(16)
          .fontColor([this.palette.onSurfaceVariant])
        Text(I18n.t('serviceStatus', this.store.localeLang))
          .fontSize(TypeScale.HEADLINE)
          .fontWeight(FontWeight.Bold)
          .letterSpacing(TypeScale.TRACKING_HEADING)
          .fontColor(this.palette.onSurface)
        Blank()
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(14)
          .fontColor([this.palette.tertiaryInk])
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // Pair each measurement with its service instead of relying on the icon alone.
      Row({ space: 8 }) {
        ForEach(
          this.probes(this.revisionTick),
          (srv: ServiceProbeItem) => {
            Row({ space: 8 }) {
              Stack({ alignContent: Alignment.Center }) {
                Image(ServicePresentation.icon(srv.iconName))
                  .width(16)
                  .height(16)
                  .fillColor(this.palette.onSurface)
              }
              .width(28)
              .height(28)
              .borderRadius(Radius.S)
              .backgroundColor(this.palette.inset)

              Column({ space: 2 }) {
                Text(srv.name).fontSize(TypeScale.SUB).fontColor(this.palette.onSurface)
                  .fontWeight(FontWeight.Medium).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(ServicePresentation.label(srv, this.store.localeLang === 'en_US'))
                  .fontSize(TypeScale.CAPTION).fontFeature('"tnum" on')
                  .fontColor(ServicePresentation.color(srv, this.palette))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .layoutWeight(1)
            .constraintSize({ minHeight: 44 })
            .accessibilityGroup(true)
            .alignItems(VerticalAlign.Center)
          },
          (srv: ServiceProbeItem): string => `${srv.id}_${srv.delayMs}_${srv.status}_${srv.enabled}_${this.store.localeLang}`
        )
      }
      .width('100%')
    }
    .width('100%')
    .padding(18)
    .backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
    .hoverEffect(HoverEffect.Highlight)
    .clickEffect(LexiMotion.press(this.reduceMotion, 'row'))
    .onClick((): void => {
      this.onOpenServicesSheet();
    })
  }
}

@Component
export struct ProxyGroupsCardView {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop revisionTick: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  onSelectGroupToSwitch: (groupId: string) => void = (_groupId: string): void => {};

  private store: AppStateStore = AppStateStore.getInstance();

  build() {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.square_grid_2x2'))
          .fontSize(16)
          .fontColor([this.palette.onSurfaceVariant])
        Text(I18n.t('proxyGroup', this.store.localeLang))
          .fontSize(TypeScale.HEADLINE)
          .fontWeight(FontWeight.Bold)
          .letterSpacing(TypeScale.TRACKING_HEADING)
          .fontColor(this.palette.onSurface)

        if (this.revisionTick >= 0 && this.store.proxyGroups.length > 0) {
          Text(`${this.store.proxyGroups.length}`)
            .fontSize(TypeScale.CAPTION)
            .fontWeight(FontWeight.Medium)
            .fontFeature('"tnum" on')
            .fontColor(this.palette.onSurfaceVariant)
            .padding({ left: 8, right: 8, top: 2, bottom: 2 })
            .backgroundColor(this.palette.block)
            .borderRadius(Radius.S)
        }

        Blank()
        if (this.revisionTick >= 0 && this.store.proxyGroups.length > 0) {
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(14)
            .fontColor([this.palette.tertiaryInk])
        }
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 18, bottom: 4 })
      .alignItems(VerticalAlign.Center)
      .clickEffect(LexiMotion.press(this.reduceMotion || this.store.proxyGroups.length === 0, 'row'))
      .onClick((): void => {
        if (this.store.proxyGroups.length > 0) {
          this.onSelectGroupToSwitch(this.store.proxyGroups[0].id);
        }
      })

      if (this.revisionTick >= 0 && this.store.proxyGroups.length === 0) {
        Column({ space: 6 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.square_grid_2x2'))
              .fontSize(24)
              .fontColor([this.palette.onSurfaceVariant])
          }
          .width(56)
          .height(56)
          .borderRadius(Radius.XL)
          .backgroundColor(this.palette.block)
          .margin({ bottom: 4 })

          Text(this.store.localeLang === 'en_US' ? 'No proxy groups' : '暂无策略组')
            .fontSize(TypeScale.HEADLINE)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.onSurface)

          Text(this.store.localeLang === 'en_US'
            ? 'Add a profile to select proxy nodes'
            : '添加配置后即可在此切换策略组与节点')
            .fontSize(TypeScale.CAPTION)
            .fontColor(this.palette.onSurfaceVariant)
        }
        .width('100%')
        .padding({ left: 18, right: 18, top: 10, bottom: 20 })
        .alignItems(HorizontalAlign.Center)
      } else {
        Column() {
          ForEach(
            this.revisionTick >= 0 ? this.store.proxyGroups.slice(0, 4) : [],
            (grp: ProxyGroupItem, index: number) => {
              if (index > 0) {
                Row() {
                  Divider().strokeWidth(0.5).color(this.palette.divider)
                }.width('100%').padding({ left: 64, right: 0 })
              }
              Row({ space: 12 }) {
                Stack({ alignContent: Alignment.Center }) {
                  Text(grp.iconText)
                    .fontSize(TypeScale.SUB)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.onSurfaceVariant)
                }
                .width(34)
                .height(34)
                .borderRadius(Radius.S)
                .backgroundColor(this.palette.block)

                Column({ space: 2 }) {
                  Text(grp.name)
                    .fontSize(TypeScale.BODY)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.onSurface)
                  Text(grp.selectedName)
                    .fontSize(TypeScale.CAPTION)
                    .fontColor(this.palette.primaryText)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(13)
                  .fontColor([this.palette.tertiaryInk])
              }
              .width('100%')
              .constraintSize({ minHeight: 54 })
              .padding({ left: 18, right: 18, top: 9, bottom: 9 })
              .alignItems(VerticalAlign.Center)
              .stateStyles({
                normal: { .backgroundColor(Color.Transparent) },
                pressed: { .backgroundColor(this.palette.block) }
              })
              .hoverEffect(HoverEffect.Highlight)
              .clickEffect(LexiMotion.press(this.reduceMotion, 'row'))
              .onClick((): void => {
                this.onSelectGroupToSwitch(grp.id);
              })
            },
            (grp: ProxyGroupItem, index: number): string => `${index}_${grp.id}_${grp.selectedName}`
          )
        }
        .width('100%')
        .padding({ bottom: 8 })
      }
    }
    .width('100%')
    .backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
    .clip(true)
  }
}

@Component
export struct ConnectionStatsCardView {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop revisionTick: number = 0;
  @Prop liveStatsTick: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  @StorageProp('lexiFontScale') fontScale: number = 1;
  @State private cardWidth: number = 330;
  onOpenFeed: (feed: DashboardFeedKind) => void = (_feed: DashboardFeedKind): void => {};

  private store: AppStateStore = AppStateStore.getInstance();

  private getConnectionsCountText(): string {
    return `${(this.revisionTick + this.liveStatsTick) >= 0 ? this.store.liveConnections.length : 0}`;
  }

  private getRequestsCountText(): string {
    return `${(this.revisionTick + this.liveStatsTick) >= 0 ? this.store.recentRequestsCount : 0}`;
  }

  private getDnsCountText(): string {
    return `${(this.revisionTick + this.liveStatsTick) >= 0 ? this.store.dnsQueriesCount : 0}`;
  }

  private stacked(): boolean {
    return (this.cardWidth - 16) / Math.max(1, this.fontScale) < (this.store.localeLang === 'en_US' ? 270 : 182);
  }

  @Builder
  feedButton(kind: DashboardFeedKind, labelKey: string) {
    Button({ type: ButtonType.Normal }) {
      Flex({ direction: this.stacked() ? FlexDirection.RowReverse : FlexDirection.Column,
        alignItems: ItemAlign.Center, justifyContent: this.stacked() ? FlexAlign.SpaceBetween : FlexAlign.Center,
        space: { main: LengthMetrics.vp(4) } }) {
        Text(kind === 'connections' ? this.getConnectionsCountText() :
          (kind === 'requests' ? this.getRequestsCountText() : this.getDnsCountText()))
          .fontSize(this.stacked() ? TypeScale.HEADLINE : TypeScale.TITLE_L)
          .fontWeight(FontWeight.Bold).fontFeature('"tnum" on').fontColor(this.palette.onSurface)
        Text(I18n.t(labelKey, this.store.localeLang))
          .fontSize(this.stacked() ? TypeScale.BODY : TypeScale.CAPTION)
          .textAlign(this.stacked() ? TextAlign.Start : TextAlign.Center)
          .fontColor(this.palette.onSurfaceVariant)
      }.width('100%')
    }
    .width(this.stacked() ? '100%' : '33.33%')
    .constraintSize({ minHeight: 44 }).padding(this.stacked() ? 10 : { top: 10, bottom: 10 })
    .backgroundColor(Color.Transparent).borderRadius(Radius.M)
    .clickEffect(LexiMotion.press(this.reduceMotion))
    .onClick((): void => { this.onOpenFeed(kind); })
  }

  build() {
    Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Start }) {
      this.feedButton('connections', 'liveConnections')
      this.feedButton('requests', 'recentRequests')
      this.feedButton('dns', 'dnsQueries')
    }
    .width('100%').padding(8)
    .backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
    .onAreaChange((_old: Area, current: Area): void => {
      const width: number = Number(current.width);
      if (width > 0 && this.cardWidth !== width) { this.cardWidth = width; }
    })
  }
}

@Component
export struct MemoryInfoCardView {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop revisionTick: number = 0;
  @Prop liveStatsTick: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;

  private store: AppStateStore = AppStateStore.getInstance();

  private coreBytes(): number {
    return this.revisionTick + this.liveStatsTick >= 0 && this.store.isRunning
      ? this.store.memorySnapshot.coreRssBytes : 0;
  }

  private memoryStatus(): string {
    const en: boolean = this.store.localeLang === 'en_US';
    if (this.revisionTick >= 0 && !this.store.isRunning) {
      return en ? 'Core not running' : '内核未运行';
    }
    return en ? 'Waiting for memory data' : '等待内存数据';
  }

  private memoryLabel(): string {
    const en: boolean = this.store.localeLang === 'en_US';
    const heap: number = this.revisionTick + this.liveStatsTick >= 0 ? this.store.memorySnapshot.heapInuseBytes : 0;
    const label: string = en ? 'Core RSS' : '内核驻留内存';
    return heap > 0 ? label + (en ? ' · Heap ' : ' · 堆内存 ') + ThemeManager.formatBytes(heap) : label;
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.memory_module'))
          .fontSize(16)
          .fontColor([this.palette.onSurfaceVariant])
        Text(I18n.t('memoryInfo', this.store.localeLang))
          .fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface).layoutWeight(1)

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.paintbrush'))
            .fontSize(16).maxFontScale(1.35).fontColor([this.palette.onSurfaceVariant])
        }
        .width(36).height(36).padding(0).responseRegion({ x: -4, y: -4, width: 44, height: 44 })
        .accessibilityText(this.store.localeLang === 'en_US' ? 'Release memory' : '释放内存')
        .backgroundColor(this.palette.block)
        .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
        .onClick((): void => {
          const freedBytes: number = this.store.releaseMemoryGC();
          try {
            this.getUIContext().getPromptAction().showToast({
              message: this.store.lastOperationError.length > 0 ? this.store.lastOperationError
                : `${this.store.localeLang === 'en_US' ? 'Memory released' : '已释放'}: ${(freedBytes / 1048576).toFixed(1)} MB`,
              duration: 1600
            });
          } catch (e) {
            // ignore
          }
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.coreBytes() > 0) {
        Column({ space: 6 }) {
          Text(ThemeManager.formatBytes(this.coreBytes()))
            .fontSize(TypeScale.NUMBER).fontWeight(FontWeight.Bold)
            .letterSpacing(TypeScale.TRACKING_DISPLAY)
            .fontFeature('"tnum" on').fontColor(this.palette.onSurface)
          Text(this.memoryLabel())
            .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
        }
        .width('100%').margin({ top: 10 }).alignItems(HorizontalAlign.Start)
      } else {
        Text(this.memoryStatus()).fontSize(TypeScale.BODY)
          .fontColor(this.palette.onSurfaceVariant).margin({ top: 10 })
      }
    }
    .width('100%')
    .padding(18)
    .backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
    .alignItems(HorizontalAlign.Start)
  }
}

@Component
export struct DashboardEditorView {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop revisionTick: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  private store: AppStateStore = AppStateStore.getInstance();

  private items(): DashboardWidgetConfigItem[] {
    return this.revisionTick >= 0 ? this.store.dashboardWidgets : [];
  }

  private description(item: DashboardWidgetConfigItem): string {
    const en: boolean = this.store.localeLang === 'en_US';
    if (!this.store.hasProfiles() && (item.id === 'vpnButton' || item.id === 'profiles' || item.id === 'proxyGroups')) {
      return en ? 'Available after adding a profile' : '添加配置后可显示';
    }
    if (item.id === 'vpnButton') { return en ? 'Extra shortcut to the VPN switch' : '额外显示 VPN 快捷开关'; }
    if (item.id === 'memoryInfo') { return en ? 'Core memory and heap usage' : '内核驻留内存与堆内存用量'; }
    if (!en) { return item.descKey; }
    switch (item.id) {
      case 'currentOutbound': return 'IP address, uptime and connection controls';
      case 'networkSpeed': return 'Live upload and download rates';
      case 'outboundMode': return 'Rule, global or direct routing';
      case 'profiles': return 'Active profile and data usage';
      case 'serviceStatus': return 'Service availability';
      case 'proxyGroups': return 'Selected node in each group';
      case 'connectionStats': return 'Connections, requests and DNS queries';
      case 'intranetIp': return 'Local IP address and LAN sharing';
      default: return item.descKey;
    }
  }

  @Builder
  moveButton(item: DashboardWidgetConfigItem, index: number, delta: number) {
    Button({ type: ButtonType.Circle }) {
      SymbolGlyph(delta < 0 ? $r('sys.symbol.arrow_up') : $r('sys.symbol.arrow_down'))
        .fontSize(16).maxFontScale(1.35).fontColor([this.palette.onSurface])
    }
    .width(36).height(36).padding(0)
    .responseRegion({ x: -4, y: -4, width: 44, height: 44 })
    .backgroundColor(this.palette.block)
    .enabled(index + delta >= 0 && index + delta < this.items().length)
    .accessibilityText((this.store.localeLang === 'en_US' ? (delta < 0 ? 'Move up ' : 'Move down ') :
      (delta < 0 ? '上移' : '下移')) + I18n.t(item.titleKey, this.store.localeLang))
    .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
    .onClick((): void => { this.store.moveDashboardWidget(index, delta); })
  }

  build() {
    Column() {
      ForEach(this.items(), (item: DashboardWidgetConfigItem, index: number) => {
        if (index > 0) {
          Row() {
            Divider().strokeWidth(0.5).color(this.palette.divider)
          }.width('100%').padding({ left: 52, right: 0 })
        }
        Row({ space: 10 }) {
          Checkbox({ name: item.id })
            .select(item.enabled).selectedColor(this.palette.primary).mark({ strokeColor: this.palette.onPrimary })
            .width(24).height(24).margin(0).responseRegion({ x: -10, y: -10, width: 44, height: 44 })
            .enabled(item.removable).accessibilityText(I18n.t(item.titleKey, this.store.localeLang))
            .onChange((checked: boolean): void => {
              if (checked !== item.enabled) { this.store.toggleDashboardWidget(item.id); }
            })
          Column({ space: 4 }) {
            Text(I18n.t(item.titleKey, this.store.localeLang))
              .fontSize(TypeScale.BODY).fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface)
            Text(this.description(item)).fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          this.moveButton(item, index, -1)
          this.moveButton(item, index, 1)
        }
        .width('100%').padding({ left: 18, right: 12, top: 14, bottom: 14 }).alignItems(VerticalAlign.Center)
      }, (item: DashboardWidgetConfigItem, index: number): string =>
        [item.id, item.enabled, index, this.store.localeLang, this.store.hasProfiles()].join('_'))
    }
    .width('100%').backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
    .clip(true)
  }
}
