import { LexiMotion } from '../common/LexiMotion';
import { LengthMetrics } from '@kit.ArkUI';
import { Radius, TypeScale } from '../common/DesignTokens';
import { ServicePresentation } from '../common/ServicePresentation';
import { FlClashColorPalette, I18n, ThemeManager } from '../common/ThemeManager';
import { OutboundIpModel, ServiceProbeItem } from '../core/CoreProtocol';
import { AppStateStore } from '../store/AppStateStore';
import { DetailValue, SheetAction, SheetHeading } from './DetailChrome';

@Component
export struct DashboardDetailSheet {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop english: boolean = false;
  @Prop services: boolean = false;
  @State private revision: number = 0;
  @State private revealed: boolean = false;
  @StorageProp('lexiFontScale') fontScale: number = 1;
  @StorageProp('lexiWindowWidthVp') windowWidth: number = 390;
  onClose: () => void = (): void => {};
  onOpenCheck: () => void = (): void => {};
  private store: AppStateStore = AppStateStore.getInstance();
  private refresh: () => void = (): void => { this.revision++; };

  aboutToAppear(): void {
    this.revealed = false;
    this.store.subscribe(this.refresh);
  }
  aboutToDisappear(): void { this.store.unsubscribe(this.refresh); }

  private currentIp(_revision: number): OutboundIpModel { return this.store.outboundIpInfo; }
  private probes(_revision: number): ServiceProbeItem[] { return this.store.serviceProbes; }
  private checking(): boolean {
    return this.store.serviceProbes.some((item: ServiceProbeItem): boolean => item.status === 'checking');
  }

  private probeHint(_revision: number): string {
    if (!this.store.isRunning) { return this.english ? 'Connect to check these services.' : '连接后可检测以下服务。'; }
    if (this.checking()) { return this.english ? 'Checking service availability…' : '正在检测各项服务…'; }
    return this.english ? 'Availability and response time' : '查看服务可用性与响应时间';
  }

  @Builder
  servicePanel() {
    SheetHeading({
      palette: this.palette, english: this.english, titleText: I18n.t('serviceStatus', this.store.localeLang),
      subtitle: this.probeHint(this.revision), onClose: (): void => { this.onClose(); }
    })
    Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween,
      space: { cross: LengthMetrics.vp(8) } }) {
      ForEach(this.probes(this.revision), (item: ServiceProbeItem) => {
        Row({ space: 9 }) {
          Stack() {
            Image(ServicePresentation.icon(item.iconName)).width(17).height(17)
              .fillColor(this.palette.onSurface).accessibilityLevel('no')
          }
          .width(32).height(32).borderRadius(Radius.S).backgroundColor(this.palette.card)
          Column({ space: 3 }) {
            Text(item.name).fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium)
              .fontColor(this.palette.onSurface)
            Text(ServicePresentation.label(item, this.english))
              .fontSize(TypeScale.SUB).fontColor(ServicePresentation.color(item, this.palette))
              .fontFeature('"tnum" on')
          }
          .alignItems(HorizontalAlign.Start).layoutWeight(1)
        }
        .width(this.windowWidth < 350 || this.fontScale > 1.16 ? '100%' : '48.6%')
        .padding(11).backgroundColor(this.palette.block).borderRadius(Radius.M).accessibilityGroup(true)
      }, (item: ServiceProbeItem): string => item.id + '_' + item.status + '_' + item.delayMs + '_' + item.enabled)
    }
    .width('100%')
    SheetAction({
      palette: this.palette, role: 'primary', available: this.canCheck(this.revision),
      labelText: this.checkLabel(this.revision),
      onPress: (): void => { this.store.recheckAllServices(); }
    })
  }

  private canCheck(_revision: number): boolean { return this.store.isRunning && !this.checking(); }

  private checkLabel(_revision: number): string {
    if (this.checking()) { return this.english ? 'Checking…' : '检测中…'; }
    return this.english ? 'Check all' : '全部检测';
  }

  @Builder
  field(label: string, value: string, color: string = '') {
    DetailValue({ palette: this.palette, labelText: label, valueText: value, valueColor: color })
  }

  @Builder
  ipPanel(ip: OutboundIpModel) {
    SheetHeading({
      palette: this.palette, english: this.english, titleText: this.english ? 'Outbound IP' : '出口 IP 详情',
      onClose: (): void => { this.onClose(); }
    })
    Column({ space: 6 }) {
      Text(this.store.hideIp && !this.revealed ? '••••••••' : ip.ip)
        .width('100%').fontSize(TypeScale.TITLE_L).fontWeight(FontWeight.Bold)
        .fontFeature('"tnum" on').fontColor(this.palette.onSurface).wordBreak(WordBreak.BREAK_ALL)
      Row({ space: 8 }) {
        if (ThemeManager.countryFlagEmoji(ip.countryCode, ip.countryName)) {
          Text(ThemeManager.countryFlagEmoji(ip.countryCode, ip.countryName)).fontSize(20).accessibilityLevel('no')
        }
        Text(ThemeManager.countryDisplayName(ip.countryCode, ip.countryName, this.store.localeLang))
          .fontSize(TypeScale.BODY).fontColor(this.palette.onSurfaceVariant).layoutWeight(1)
        if (this.store.hideIp) {
          Button(this.revealed ? (this.english ? 'Hide IP' : '隐藏 IP') : (this.english ? 'Show IP' : '显示 IP'))
            .fontSize(TypeScale.SUB).height(44).fontColor(this.palette.primaryText)
            .backgroundColor(this.palette.primarySoft)
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => { this.revealed = !this.revealed; })
        }
      }.width('100%')
    }.width('100%').padding(16).backgroundColor(this.palette.block).borderRadius(Radius.L)
    Column() {
      this.field(this.english ? 'Network type' : '网络类型', ThemeManager.formatIpTypeLabel(ip.ipType, this.store.localeLang))
      Divider().color(this.palette.divider)
      this.field(this.english ? 'Quality' : '线路评估',
        ThemeManager.formatIpQualityLabel(ip.qualityLevel, this.store.localeLang),
        ThemeManager.ipQualityTextColor(ip.qualityLevel, this.palette))
      Divider().color(this.palette.divider)
      this.field('ASN / ISP', (ip.asn + ' ' + ip.organization).trim() || '—')
      if (ip.qualityScore > 0) {
        Divider().color(this.palette.divider)
        this.field(this.english ? 'Purity score' : '综合纯净度', ip.qualityScore + ' / 100', this.palette.primaryText)
      }
      if (ip.timezone.length > 0) {
        Divider().color(this.palette.divider)
        this.field(this.english ? 'Time zone' : '所在时区', ip.timezone)
      }
    }
    .width('100%').padding({ left: 16, right: 16, top: 5, bottom: 5 })
    .backgroundColor(this.palette.block).borderRadius(Radius.L)
    SheetAction({
      palette: this.palette, role: 'primary', labelText: this.english ? 'Run full IP check' : '开始完整 IP 检测',
      onPress: (): void => { this.onOpenCheck(); }
    })
  }

  build() {
    Scroll() {
      Column({ space: 16 }) {
        if (this.services) { this.servicePanel() }
        else { this.ipPanel(this.currentIp(this.revision)) }
      }.width('100%').padding({ left: 18, right: 18, top: 18, bottom: 24 })
    }.width('100%').scrollBar(BarState.Auto)
  }
}
