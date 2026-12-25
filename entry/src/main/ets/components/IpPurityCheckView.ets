// IpPurityCheckView.ets — Multi-dimensional IP Purity, Risk Matrix, Streaming/AI Unlock,
// DNS Leak, Live DNSBL & Mail Connectivity Workbench (inspired by IPQuality & MyIP).

import { common } from '@kit.AbilityKit';
import { deviceInfo, pasteboard } from '@kit.BasicServicesKit';
import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { ImmersiveTitleStyle } from '../common/ImmersiveTitleStyle';
import { ResponsiveLayout } from '../common/ResponsiveLayout';
import { PAGE_DECOR_HEIGHT, WORKSPACE_MAX_WIDTH, WorkspaceLayout } from '../common/WorkspaceLayout';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { Radius, TypeScale } from '../common/DesignTokens';
import { ImmersiveTitleHeader } from './ImmersiveTitlePage';
import { ImmersiveBackButton } from './ImmersiveBackButton';
import { WavyProgressView } from './DashboardComponents';
import {
  IpPurityService,
  LexiIpDnsblHit,
  LexiIpDnsLeakStatus,
  LexiIpDnsResolverHit,
  LexiIpExitEndpointSummary,
  LexiIpFactorTriState,
  LexiIpMailCheckItem,
  LexiIpMediaUnlockItem,
  LexiIpPurityChannel,
  LexiIpPurityGrade,
  LexiIpPurityPhase,
  LexiIpPurityReport,
  LexiIpPuritySourceRecord
} from '../core/IpPurityService';
import { AppStateStore } from '../store/AppStateStore';

@Component
struct IpPurityScoreRingView {
  @Prop @Watch('onRingRedraw') scoreVal: number = 0;
  @Prop @Watch('onRingRedraw') gradeCode: string = 'clean';
  @Prop ringDiameter: number = 108;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop @Watch('onRingRedraw') redrawTick: number = 0;

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);

  onRingRedraw(): void {
    this.drawGauge();
  }

  private resolveArcColor(): string {
    if (this.gradeCode === 'excellent' || this.gradeCode === 'clean') {
      return this.palette.ok;
    }
    if (this.gradeCode === 'moderate') {
      return this.palette.warn;
    }
    return this.palette.error;
  }

  private drawGauge(): void {
    const w: number = this.ctx.width;
    const h: number = this.ctx.height;
    if (w <= 0 || h <= 0) {
      return;
    }
    this.ctx.clearRect(0, 0, w, h);
    const cx: number = w / 2;
    const cy: number = h / 2;
    const strokeW: number = 9;
    const radius: number = Math.max(12, Math.min(w, h) / 2 - strokeW);
    const startAngle: number = Math.PI * 0.78;
    const sweepTotal: number = Math.PI * 1.44;

    // Background track
    this.ctx.beginPath();
    this.ctx.arc(cx, cy, radius, startAngle, startAngle + sweepTotal, false);
    this.ctx.strokeStyle = this.palette.inset;
    this.ctx.lineWidth = strokeW;
    this.ctx.lineCap = 'round';
    this.ctx.stroke();

    // Active progress arc
    const ratio: number = Math.max(0, Math.min(1, this.scoreVal / 100));
    if (ratio > 0) {
      this.ctx.beginPath();
      this.ctx.arc(cx, cy, radius, startAngle, startAngle + sweepTotal * ratio, false);
      this.ctx.strokeStyle = this.resolveArcColor();
      this.ctx.lineWidth = strokeW;
      this.ctx.lineCap = 'round';
      this.ctx.stroke();
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Canvas(this.ctx)
        .width(this.ringDiameter)
        .height(this.ringDiameter)
        .onReady((): void => {
          this.drawGauge();
        })

      Column({ space: 2 }) {
        Text(`${this.scoreVal}`)
          .fontSize(TypeScale.NUMBER)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
          .fontFeature('"tnum" on')
        Text('/ 100')
          .fontSize(TypeScale.MICRO)
          .fontColor(this.palette.onSurfaceVariant)
          .fontFeature('"tnum" on')
      }
      .alignItems(HorizontalAlign.Center)
    }
    .width(this.ringDiameter)
    .height(this.ringDiameter)
  }
}

@Component
struct IpPurityFactorChip {
  @Prop labelText: string = '';
  @Prop hitRisk: boolean = false;
  @Prop hasData: boolean = true;
  @Prop localeLang: string = 'zh_CN';
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);

  private statusWord(): string {
    const isEn: boolean = this.localeLang === 'en_US';
    if (!this.hasData) {
      return isEn ? 'N/A' : '未获取';
    }
    if (this.hitRisk) {
      return isEn ? 'Detected' : '命中';
    }
    return isEn ? 'Clean' : '正常';
  }

  build() {
    Row({ space: 6 }) {
      Circle({ width: 7, height: 7 })
        .fill(!this.hasData ? this.palette.onSurfaceVariant : (this.hitRisk ? this.palette.warn : this.palette.ok))
      Text(this.labelText)
        .fontSize(TypeScale.CAPTION)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette.onSurface)
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(this.statusWord())
        .fontSize(TypeScale.MICRO)
        .fontWeight(FontWeight.Bold)
        .fontColor(!this.hasData ? this.palette.onSurfaceVariant : (this.hitRisk ? this.palette.onWarnContainer : this.palette.onOkContainer))
        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
        .backgroundColor(!this.hasData ? this.palette.inset : (this.hitRisk ? this.palette.warnContainer : this.palette.okContainer))
        .borderRadius(Radius.XS)
    }
    .width('100%')
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .backgroundColor(this.palette.block)
    .borderRadius(Radius.M)
    .alignItems(VerticalAlign.Center)
  }
}

@Component
struct IpPurityTriBadge {
  @Prop triState: LexiIpFactorTriState = 'na';
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);

  private symbolText(): string {
    if (this.triState === 'yes') {
      return '!';
    }
    if (this.triState === 'no') {
      return '✓';
    }
    return '·';
  }

  private fgColor(): string {
    if (this.triState === 'yes') {
      return this.palette.onWarnContainer;
    }
    if (this.triState === 'no') {
      return this.palette.onOkContainer;
    }
    return this.palette.onSurfaceVariant;
  }

  private bgColor(): string {
    if (this.triState === 'yes') {
      return this.palette.warnContainer;
    }
    if (this.triState === 'no') {
      return this.palette.okContainer;
    }
    return this.palette.inset;
  }

  build() {
    Text(this.symbolText())
      .fontSize(TypeScale.MICRO)
      .fontWeight(FontWeight.Bold)
      .fontColor(this.fgColor())
      .width(22)
      .height(20)
      .textAlign(TextAlign.Center)
      .backgroundColor(this.bgColor())
      .borderRadius(Radius.XS)
  }
}

@Component
export struct IpPurityCheckView {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop revisionTick: number = 0;
  @Prop showBackButton: boolean = true;
  @Prop embeddedWorkspace: boolean = false;
  @Prop autoStartOnAppear: boolean = false;
  onBack: () => void = (): void => {};

  @StorageProp('lexiTopInset') titleTopInset: number = 0;
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  @StorageProp('lexiTitleButtonWidth') titleButtonWidth: number = 0;
  @StorageProp('lexiDecorIntegrated') decorIntegrated: boolean = false;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @StorageProp('lexiAutoRunIpPurity') @Watch('onExternalRunTrigger') externalRunToken: number = 0;

  @State selectedChannel: LexiIpPurityChannel = 'auto';
  @State customIpInput: string = '';
  @State privacyMasked: boolean = AppStateStore.getInstance().hideIp;
  @State reportTick: number = 0;
  @State phaseState: LexiIpPurityPhase = 'idle';
  @State progressPct: number = 0;
  @State progressTextZh: string = '';
  @State progressTextEn: string = '';
  @State errorText: string = '';
  @State mediaFilterTab: 'all' | 'ai' | 'streaming' = 'all';
  @State mediaItems: LexiIpMediaUnlockItem[] = [];
  @State sourceRows: LexiIpPuritySourceRecord[] = [];
  @State resolverItems: LexiIpDnsResolverHit[] = [];
  @State dnsblHits: LexiIpDnsblHit[] = [];
  @State mailItems: LexiIpMailCheckItem[] = [];
  @State exportingBusy: boolean = false;

  private scroller: Scroller = new Scroller();
  private store: AppStateStore = AppStateStore.getInstance();
  private purityService: IpPurityService = IpPurityService.getInstance();
  private lastExternalToken: number = 0;

  private readonly reportListener: (rep: LexiIpPurityReport) => void = (rep: LexiIpPurityReport): void => {
    this.syncFromServiceReport(rep);
  };

  aboutToAppear(): void {
    this.privacyMasked = this.store.hideIp;
    const existing: LexiIpPurityReport = this.purityService.getReport();
    this.syncFromServiceReport(existing);
    this.purityService.subscribe(this.reportListener);
    if (this.externalRunToken > 0 && this.externalRunToken !== this.lastExternalToken) {
      this.lastExternalToken = this.externalRunToken;
      this.startPurityCheck();
    } else if (this.autoStartOnAppear && existing.phase === 'idle' && existing.targetIp.length === 0) {
      this.startPurityCheck();
    }
  }

  aboutToDisappear(): void {
    this.purityService.unsubscribe(this.reportListener);
  }

  onExternalRunTrigger(): void {
    if (this.externalRunToken > 0 && this.externalRunToken !== this.lastExternalToken) {
      this.lastExternalToken = this.externalRunToken;
      if (this.phaseState !== 'running') {
        this.startPurityCheck();
      }
    }
  }

  private syncFromServiceReport(rep: LexiIpPurityReport): void {
    this.phaseState = rep.phase;
    this.progressPct = rep.progressPercent;
    this.progressTextZh = rep.progressZh;
    this.progressTextEn = rep.progressEn;
    this.errorText = rep.errorMessage;
    this.mediaItems = rep.mediaUnlocks.slice();
    this.sourceRows = rep.sourceMatrix.slice();
    this.resolverItems = rep.dnsLeak.resolvers.slice();
    this.dnsblHits = rep.reputation.listedZones.slice();
    this.mailItems = rep.reputation.mailProviders.slice();
    this.reportTick += 1;
  }

  private isEn(): boolean {
    const _rev: number = this.revisionTick;
    return _rev >= 0 && this.store.localeLang === 'en_US';
  }

  private tr(zh: string, en: string): string {
    return this.isEn() ? en : zh;
  }

  private useWorkspace(): boolean {
    return WorkspaceLayout.useWorkspace(this.windowWidthVp, deviceInfo.deviceType);
  }

  private resolvedTitleHeight(): number {
    return PAGE_DECOR_HEIGHT + WorkspaceLayout.effectiveTopInset(
      this.titleTopInset,
      this.decorIntegrated,
      this.titleButtonWidth,
      deviceInfo.deviceType
    );
  }

  private effectiveContentWidth(): number {
    if (this.embeddedWorkspace) {
      const rail: number = WorkspaceLayout.railWidth(this.windowWidthVp, deviceInfo.deviceType);
      return WorkspaceLayout.bodyWidth(this.windowWidthVp, rail);
    }
    return this.windowWidthVp;
  }

  private isWideLayout(): boolean {
    return this.effectiveContentWidth() >= 720;
  }

  private mediaGridColumns(): string {
    if (this.effectiveContentWidth() >= 960) {
      return '1fr 1fr 1fr';
    }
    return '1fr 1fr';
  }

  private currentReport(): LexiIpPurityReport {
    const _t: number = this.reportTick;
    return _t >= 0 ? this.purityService.getReport() : IpPurityService.createEmptyReport();
  }

  private hasReportData(): boolean {
    const rep: LexiIpPurityReport = this.currentReport();
    return rep.targetIp.length > 0;
  }

  private startPurityCheck(): void {
    if (this.phaseState === 'running') {
      this.purityService.cancelActiveCheck();
      return;
    }
    this.store.runIpPurityCheckAsync(this.selectedChannel, this.customIpInput)
      .catch((_err: Error): void => {});
  }

  private showToast(msg: string): void {
    if (msg.length === 0) {
      return;
    }
    try {
      this.getUIContext().getPromptAction().showToast({ message: msg, duration: 2200 });
    } catch (_err) {}
  }

  private copyPlainText(text: string, labelZh: string, labelEn: string): void {
    if (text.length === 0) {
      return;
    }
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setData(data);
      this.showToast(this.tr(`已复制${labelZh}`, `Copied ${labelEn}`));
    } catch (_err) {
      this.showToast(this.tr('剪贴板不可用', 'Clipboard unavailable'));
    }
  }

  private copyReportMarkdown(): void {
    const rep: LexiIpPurityReport = this.currentReport();
    if (rep.targetIp.length === 0) {
      return;
    }
    const text: string = IpPurityService.buildShareReportText(rep, this.store.localeLang, this.privacyMasked);
    this.copyPlainText(text, '体检报告', 'purity report');
  }

  private async saveReportToFileAsync(): Promise<void> {
    if (this.exportingBusy) {
      return;
    }
    const rep: LexiIpPurityReport = this.currentReport();
    if (rep.targetIp.length === 0) {
      return;
    }
    this.exportingBusy = true;
    try {
      const hostCtx: common.Context | undefined = this.getUIContext().getHostContext();
      if (hostCtx === undefined) {
        this.copyReportMarkdown();
        return;
      }
      const content: string = IpPurityService.buildShareReportText(rep, this.store.localeLang, this.privacyMasked);
      const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(hostCtx);
      const saveOpts: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      saveOpts.newFileNames = [`lexiclash-ip-purity-${Date.now()}.md`];
      saveOpts.fileSuffixChoices = ['Markdown (.md)|.md', 'Text (.txt)|.txt'];
      const uris: Array<string> = await docPicker.save(saveOpts);
      if (!uris || uris.length === 0) {
        return;
      }
      const outFile: fs.File = await fs.open(uris[0], fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(outFile.fd, content);
      } finally {
        await fs.close(outFile);
      }
      this.showToast(this.tr('已导出 IP 纯净度体检报告', 'Exported IP purity report'));
    } catch (err) {
      const code: number = Number((err as Record<string, Object>)?.['code'] ?? 0);
      if (code !== 13900001) {
        this.showToast(err instanceof Error ? err.message : String(err));
      }
    } finally {
      this.exportingBusy = false;
    }
  }

  private maskedIp(rawIp: string): string {
    return IpPurityService.maskIpAddress(rawIp, this.privacyMasked);
  }

  private purityGradeLabel(grade: LexiIpPurityGrade): string {
    if (grade === 'excellent') { return this.tr('极佳纯净', 'Excellent'); }
    if (grade === 'clean') { return this.tr('纯净良好', 'Clean'); }
    if (grade === 'moderate') { return this.tr('一般风险', 'Moderate'); }
    return this.tr('高危污染', 'High Risk');
  }

  private purityGradeFg(grade: LexiIpPurityGrade): string {
    if (grade === 'excellent' || grade === 'clean') { return this.palette.onOkContainer; }
    if (grade === 'moderate') { return this.palette.onWarnContainer; }
    return this.palette.onErrorContainer;
  }

  private purityGradeBg(grade: LexiIpPurityGrade): string {
    if (grade === 'excellent' || grade === 'clean') { return this.palette.okContainer; }
    if (grade === 'moderate') { return this.palette.warnContainer; }
    return this.palette.errorContainer;
  }

  private fraudRiskLabel(): string {
    const rep: LexiIpPurityReport = this.currentReport();
    if (rep.fraudScore < 0) { return this.tr('未获取', 'N/A'); }
    if (rep.fraudRiskLevel === 'low') { return this.tr(`低风险 (${rep.fraudScore})`, `Low Risk (${rep.fraudScore})`); }
    if (rep.fraudRiskLevel === 'medium') { return this.tr(`中风险 (${rep.fraudScore})`, `Medium (${rep.fraudScore})`); }
    if (rep.fraudRiskLevel === 'high') { return this.tr(`高风险 (${rep.fraudScore})`, `High (${rep.fraudScore})`); }
    return this.tr(`极高危 (${rep.fraudScore})`, `Very High (${rep.fraudScore})`);
  }

  private fraudScoreColor(): string {
    const rep: LexiIpPurityReport = this.currentReport();
    if (rep.fraudScore < 0) { return this.palette.onSurfaceVariant; }
    if (rep.fraudScore < 25) { return this.palette.ok; }
    if (rep.fraudScore < 65) { return this.palette.warn; }
    return this.palette.error;
  }

  private hasFactorEvidence(field: 'proxy' | 'vpn' | 'tor' | 'server' | 'abuser' | 'bot'): boolean {
    for (let i: number = 0; i < this.sourceRows.length; i++) {
      const row: LexiIpPuritySourceRecord = this.sourceRows[i];
      if (field === 'proxy' && row.proxy !== 'na') { return true; }
      if (field === 'vpn' && row.vpn !== 'na') { return true; }
      if (field === 'tor' && row.tor !== 'na') { return true; }
      if (field === 'server' && row.server !== 'na') { return true; }
      if (field === 'abuser' && row.abuser !== 'na') { return true; }
      if (field === 'bot' && row.bot !== 'na') { return true; }
    }
    return false;
  }

  private nativeBadgeText(): string {
    const rep: LexiIpPurityReport = this.currentReport();
    if (rep.nativeKind === 'native') {
      return this.tr('原生 IP', 'Native IP');
    }
    if (rep.nativeKind === 'broadcast') {
      if (rep.registeredCountryCode.length === 2 && rep.countryCode.length === 2 &&
        rep.registeredCountryCode !== rep.countryCode) {
        return this.tr(
          `广播 IP (${rep.registeredCountryCode}→${rep.countryCode})`,
          `Broadcast (${rep.registeredCountryCode}→${rep.countryCode})`
        );
      }
      return this.tr('广播 / 跨区 IP', 'Broadcast IP');
    }
    return this.tr('归属待确认', 'Origin Unknown');
  }

  private nativeBadgeFg(): string {
    const rep: LexiIpPurityReport = this.currentReport();
    if (rep.nativeKind === 'native') { return this.palette.onOkContainer; }
    if (rep.nativeKind === 'broadcast') { return this.palette.onWarnContainer; }
    return this.palette.onSurfaceVariant;
  }

  private nativeBadgeBg(): string {
    const rep: LexiIpPurityReport = this.currentReport();
    if (rep.nativeKind === 'native') { return this.palette.okContainer; }
    if (rep.nativeKind === 'broadcast') { return this.palette.warnContainer; }
    return this.palette.inset;
  }

  private locationDisplay(): string {
    const rep: LexiIpPurityReport = this.currentReport();
    const countryStr: string = ThemeManager.countryDisplayName(rep.countryCode, rep.countryName, this.store.localeLang);
    const rawParts: string[] = [];
    const pushSplit = (value: string): void => {
      const segs: string[] = value.split('·');
      for (let i: number = 0; i < segs.length; i++) {
        const cleaned: string = segs[i].trim();
        if (cleaned.length > 0) {
          const exists: boolean = rawParts.some((p: string): boolean => p.toLowerCase() === cleaned.toLowerCase());
          if (!exists) {
            rawParts.push(cleaned);
          }
        }
      }
    };
    pushSplit(countryStr);
    pushSplit(rep.region);
    pushSplit(rep.city);
    return rawParts.length > 0 ? rawParts.join(' · ') : '—';
  }

  private domesticMatchesProxyExit(): boolean {
    const rep: LexiIpPurityReport = this.currentReport();
    return rep.usedProxy &&
      rep.domesticDirectExit.available &&
      rep.globalIpv4Exit.available &&
      rep.domesticDirectExit.ip === rep.globalIpv4Exit.ip;
  }

  private allMailProvidersBlocked(): boolean {
    if (this.mailItems.length === 0) {
      return false;
    }
    for (let i: number = 0; i < this.mailItems.length; i++) {
      if (this.mailItems[i].status !== 'blocked') {
        return false;
      }
    }
    return true;
  }

  private activeChannelHint(): string {
    const _rev: number = this.revisionTick;
    if (this.selectedChannel === 'custom') {
      return this.tr(
        '查询任意公网 IP 的多数据库欺诈风险、原生/广播属性与实时 DNSBL 黑名单',
        'Inspect multi-DB fraud risk, native/broadcast origin & live DNSBL for any public IP'
      );
    }
    if (this.selectedChannel === 'direct') {
      return this.tr(
        '绕过本地代理，直接检测当前宽带/蜂窝网络的物理出口纯净度与邮局端口',
        'Bypass local proxy tunnel to inspect your physical ISP exit & mail ports'
      );
    }
    if (_rev >= 0 && this.store.isRunning) {
      const node: string = this.store.getActiveExitNodeLabel();
      return node.length > 0
        ? this.tr(`已连接 VPN · 将通过当前出站节点「${node}」执行全套体检`, `VPN active · probing via exit node "${node}"`)
        : this.tr('已连接 VPN · 将通过当前代理隧道执行全套体检', 'VPN active · probing via current proxy tunnel');
    }
    return this.tr(
      '当前未开启 VPN，将自动检测本地直连网络出口（开启 VPN 后可检测代理节点）',
      'VPN is off · automatically probing local direct network exit'
    );
  }

  private filteredMediaItems(): LexiIpMediaUnlockItem[] {
    if (this.mediaFilterTab === 'all') {
      return this.mediaItems;
    }
    return this.mediaItems.filter((item: LexiIpMediaUnlockItem): boolean => item.category === this.mediaFilterTab);
  }

  private unlockedMediaCount(): number {
    let count: number = 0;
    for (let i: number = 0; i < this.mediaItems.length; i++) {
      if (this.mediaItems[i].status === 'unlocked') {
        count += 1;
      }
    }
    return count;
  }

  private hasBrandSvg(iconName: string): boolean {
    return iconName === 'openai' || iconName === 'claude' || iconName === 'gemini' ||
      iconName === 'google' || iconName === 'netflix' || iconName === 'youtube' ||
      iconName === 'tiktok' || iconName === 'disneyplus' || iconName === 'primevideo' ||
      iconName === 'spotify';
  }

  private resolveBrandSvg(iconName: string): Resource {
    if (iconName === 'openai') { return $r('app.media.openai'); }
    if (iconName === 'claude') { return $r('app.media.claude'); }
    if (iconName === 'gemini') { return $r('app.media.gemini'); }
    if (iconName === 'google') { return $r('app.media.google'); }
    if (iconName === 'netflix') { return $r('app.media.netflix'); }
    if (iconName === 'youtube') { return $r('app.media.youtube'); }
    if (iconName === 'disneyplus') { return $r('app.media.disneyplus'); }
    if (iconName === 'primevideo') { return $r('app.media.primevideo'); }
    if (iconName === 'spotify') { return $r('app.media.spotify'); }
    return $r('app.media.tiktok');
  }

  private unlockStatusLabel(item: LexiIpMediaUnlockItem): string {
    if (item.status === 'checking') { return this.tr('检测中…', 'Checking…'); }
    if (item.status === 'skipped') { return this.tr('待检测', 'Pending'); }
    if (item.status === 'unreachable') { return this.tr('连接超时', 'Unreachable'); }
    if (item.detailCode === 'originals_only') { return this.tr('仅自制剧', 'Originals Only'); }
    if (item.detailCode === 'web_only') { return this.tr('仅网页端', 'Web Only'); }
    if (item.detailCode === 'app_only') { return this.tr('仅客户端', 'App Only'); }
    if (item.detailCode === 'captcha') { return this.tr('触发验证码', 'CAPTCHA Risk'); }
    if (item.detailCode === 'clean_search') { return this.tr('免验证直通', 'Clean Search'); }
    if (item.detailCode === 'no_premium') { return this.tr('无会员服务', 'No Premium'); }
    if (item.detailCode === 'idc_limited') { return this.tr('机房受限', 'IDC Limited'); }
    if (item.detailCode === 'idc_blocked') { return this.tr('机房封禁', 'IDC Blocked'); }
    if (item.detailCode === 'cf_challenge') { return this.tr('盾验证拦截', 'CF Challenge'); }
    if (item.detailCode === 'cn_redirect') { return this.tr('送中跳转', 'CN Redirect'); }
    if (item.status === 'unlocked') { return this.tr('原生解锁', 'Unlocked'); }
    if (item.status === 'partial') { return this.tr('部分可用', 'Partial'); }
    return this.tr('未解锁', 'Blocked');
  }

  private unlockStatusFg(item: LexiIpMediaUnlockItem): string {
    if (item.status === 'unlocked') { return this.palette.onOkContainer; }
    if (item.status === 'partial') { return this.palette.onWarnContainer; }
    if (item.status === 'blocked') { return this.palette.onErrorContainer; }
    return this.palette.onSurfaceVariant;
  }

  private unlockStatusBg(item: LexiIpMediaUnlockItem): string {
    if (item.status === 'unlocked') { return this.palette.okContainer; }
    if (item.status === 'partial') { return this.palette.warnContainer; }
    if (item.status === 'blocked') { return this.palette.errorContainer; }
    return this.palette.inset;
  }

  private dnsLeakBadgeText(st: LexiIpDnsLeakStatus): string {
    if (st === 'checking') { return this.tr('探测中…', 'Probing…'); }
    if (st === 'safe') { return this.tr('无 DNS 泄漏', 'No Leak'); }
    if (st === 'cross_region') { return this.tr('跨区海外解析', 'Cross-Region Safe'); }
    if (st === 'leaked') { return this.tr('疑似国内泄漏', 'DNS Leak Risk'); }
    if (st === 'direct_baseline') { return this.tr('直连基线', 'Direct Baseline'); }
    if (st === 'unavailable') { return this.tr('未能探测', 'Unavailable'); }
    return this.tr('待检测', 'Pending');
  }

  private dnsLeakBadgeFg(st: LexiIpDnsLeakStatus): string {
    if (st === 'safe') { return this.palette.onOkContainer; }
    if (st === 'cross_region') { return this.palette.primaryText; }
    if (st === 'leaked') { return this.palette.onErrorContainer; }
    return this.palette.onSurfaceVariant;
  }

  private dnsLeakBadgeBg(st: LexiIpDnsLeakStatus): string {
    if (st === 'safe') { return this.palette.okContainer; }
    if (st === 'cross_region') { return this.palette.primarySoft; }
    if (st === 'leaked') { return this.palette.errorContainer; }
    return this.palette.block;
  }

  private mailStatusLabel(item: LexiIpMailCheckItem): string {
    if (item.status === 'checking') { return this.tr('握手中…', 'Probing…'); }
    if (item.status === 'reachable') { return this.tr('25 / 587 畅通', '25 & 587 Open'); }
    if (item.status === 'submission_only') { return this.tr('587 发信可用', 'Port 587 Open'); }
    if (item.status === 'blocked') { return this.tr('连接受阻', 'Blocked'); }
    return '—';
  }

  private mailStatusFg(item: LexiIpMailCheckItem): string {
    if (item.status === 'reachable') { return this.palette.onOkContainer; }
    if (item.status === 'submission_only') { return this.palette.primaryText; }
    if (item.status === 'blocked') { return this.palette.onWarnContainer; }
    return this.palette.onSurfaceVariant;
  }

  private mailStatusBg(item: LexiIpMailCheckItem): string {
    if (item.status === 'reachable') { return this.palette.okContainer; }
    if (item.status === 'submission_only') { return this.palette.primarySoft; }
    if (item.status === 'blocked') { return this.palette.warnContainer; }
    return this.palette.inset;
  }

  private exitSummaryTitle(kind: 'v4' | 'v6' | 'cn'): string {
    if (kind === 'v4') { return this.tr('海外 / 代理 IPv4 出口', 'Global / Proxy IPv4 Exit'); }
    if (kind === 'v6') { return this.tr('IPv6 双栈出口检测', 'IPv6 Dual-Stack Exit'); }
    return this.tr('国内直连分流对照', 'Domestic Direct Exit');
  }

  private exitSummaryItem(kind: 'v4' | 'v6' | 'cn'): LexiIpExitEndpointSummary {
    const rep: LexiIpPurityReport = this.currentReport();
    if (kind === 'v4') { return rep.globalIpv4Exit; }
    if (kind === 'v6') { return rep.globalIpv6Exit; }
    return rep.domesticDirectExit;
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

      Text(this.tr('IP 纯净度检测', 'IP Purity Check'))
        .fontSize(TypeScale.NUMBER)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette.onSurface)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
        Text(this.privacyMasked ? this.tr('已打码', 'Masked') : this.tr('隐藏 IP', 'Mask IP'))
          .fontSize(TypeScale.CAPTION)
          .fontWeight(FontWeight.Medium)
          .fontColor(ImmersiveTitleStyle.foreground(this.palette, this.liquidGlassEnabled, this.privacyMasked))
      }
      .height(34)
      .padding({ left: 12, right: 12 })
      .borderRadius(17)
      .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, this.privacyMasked))
      .systemMaterial(ImmersiveTitleStyle.material(this.palette, this.liquidGlassEnabled, this.privacyMasked))
      .onClick((): void => {
        this.privacyMasked = !this.privacyMasked;
      })

      if (this.hasReportData()) {
        Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
          SymbolGlyph($r('sys.symbol.plus_square_on_square'))
            .fontSize(17)
            .fontColor([this.palette.onSurface])
        }
        .width(36)
        .height(36)
        .padding(0)
        .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, false))
        .systemMaterial(ImmersiveTitleStyle.material(this.palette, this.liquidGlassEnabled, false))
        .accessibilityText(this.tr('复制报告', 'Copy report'))
        .onClick((): void => {
          this.copyReportMarkdown();
        })
      }
    }
    .width('100%')
    .padding({ left: 18, right: 18 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  controlPanelCard() {
    Column({ space: 14 }) {
      // Channel segment selector + embedded actions
      Row({ space: 6 }) {
        ForEach(
          ['auto', 'direct', 'custom'],
          (ch: string) => {
            Text(
              ch === 'auto'
                ? this.tr('当前出口', 'Active Exit')
                : (ch === 'direct' ? this.tr('直连对照', 'Direct ISP') : this.tr('指定 IP', 'Custom IP'))
            )
              .fontSize(TypeScale.CAPTION)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.selectedChannel === ch ? this.palette.onPrimary : this.palette.onSurface)
              .padding({ top: 9, bottom: 9, left: 10, right: 10 })
              .backgroundColor(this.selectedChannel === ch ? this.palette.primary : this.palette.block)
              .borderRadius(Radius.M)
              .layoutWeight(1)
              .textAlign(TextAlign.Center)
              .onClick((): void => {
                if (this.phaseState !== 'running') {
                  this.selectedChannel = ch as LexiIpPurityChannel;
                }
              })
          },
          (ch: string): string => `ch_${ch}_${this.selectedChannel === ch}_${this.store.localeLang}`
        )
      }
      .width('100%')

      if (this.selectedChannel === 'custom') {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(15)
            .fontColor([this.palette.onSurfaceVariant])
            .margin({ left: 12 })
          TextInput({
            placeholder: this.tr('输入公网 IPv4 或 IPv6，例如 1.1.1.1 / 8.8.8.8', 'Enter public IPv4 or IPv6, e.g. 1.1.1.1'),
            text: this.customIpInput
          })
            .layoutWeight(1)
            .height(40)
            .fontSize(TypeScale.SUB)
            .fontColor(this.palette.onSurface)
            .placeholderColor(this.palette.onSurfaceVariant)
            .backgroundColor(Color.Transparent)
            .cancelButton({ style: CancelButtonStyle.INPUT })
            .enterKeyType(EnterKeyType.Search)
            .onChange((val: string): void => {
              this.customIpInput = val;
            })
            .onSubmit((): void => {
              this.startPurityCheck();
            })
        }
        .width('100%')
        .backgroundColor(this.palette.block)
        .borderRadius(Radius.L)
        .alignItems(VerticalAlign.Center)
      }

      Row({ space: 10 }) {
        Text(this.activeChannelHint())
          .fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.onSurfaceVariant)
          .lineHeight(18)
          .layoutWeight(1)

        if (this.embeddedWorkspace) {
          Button() {
            Text(this.privacyMasked ? this.tr('已打码', 'Masked') : this.tr('隐藏 IP', 'Mask IP'))
              .fontSize(TypeScale.CAPTION)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.privacyMasked ? this.palette.onPrimary : this.palette.onSurface)
          }
          .height(38)
          .padding({ left: 12, right: 12 })
          .backgroundColor(this.privacyMasked ? this.palette.primary : this.palette.block)
          .borderRadius(Radius.M)
          .onClick((): void => {
            this.privacyMasked = !this.privacyMasked;
          })
        }

        Button() {
          Row({ space: 6 }) {
            SymbolGlyph(this.phaseState === 'running' ? $r('sys.symbol.xmark') : $r('sys.symbol.bolt_fill'))
              .fontSize(14)
              .fontColor([this.phaseState === 'running' ? this.palette.onSurface : this.palette.onPrimary])
            Text(
              this.phaseState === 'running'
                ? this.tr('停止', 'Stop')
                : (this.hasReportData() ? this.tr('重新体检', 'Re-check') : this.tr('开始体检', 'Start Check'))
            )
              .fontSize(TypeScale.SUB)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.phaseState === 'running' ? this.palette.onSurface : this.palette.onPrimary)
          }
        }
        .height(40)
        .padding({ left: 16, right: 16 })
        .backgroundColor(this.phaseState === 'running' ? this.palette.block : this.palette.primary)
        .borderRadius(20)
        .hoverEffect(HoverEffect.Highlight)
        .onClick((): void => {
          this.startPurityCheck();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.phaseState === 'running') {
        Column({ space: 8 }) {
          Row() {
            Text(this.isEn() ? this.progressTextEn : this.progressTextZh)
              .fontSize(TypeScale.CAPTION)
              .fontColor(this.palette.primaryText)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            Text(`${this.progressPct}%`)
              .fontSize(TypeScale.CAPTION)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.primaryText)
              .fontFeature('"tnum" on')
          }
          .width('100%')

          WavyProgressView({
            progressRatio: this.progressPct / 100,
            activeColor: this.palette.primary,
            trackColor: this.palette.inset,
            revisionTick: this.reportTick
          })
        }
        .width('100%')
        .padding({ top: 2 })
      }

      if (this.phaseState === 'failed' && this.errorText.length > 0) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.exclamationmark_triangle_fill'))
            .fontSize(15)
            .fontColor([this.palette.error])
          Text(this.errorText)
            .fontSize(TypeScale.CAPTION)
            .fontColor(this.palette.onErrorContainer)
            .layoutWeight(1)
        }
        .width('100%')
        .padding(12)
        .backgroundColor(this.palette.errorContainer)
        .borderRadius(Radius.M)
      }
    }
    .width('100%')
    .padding(18)
    .backgroundColor(this.palette.card)
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
  }

  @Builder
  emptyOnboardingCard() {
    Column({ space: 12 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.shield_checkered'))
          .fontSize(32)
          .fontColor([this.palette.primary])
      }
      .width(68)
      .height(68)
      .borderRadius(Radius.XXL)
      .backgroundColor(this.palette.primarySoft)

      Text(this.tr('免 Key 零配置 · 六维 IP 纯净度深度体检', 'Keyless 6-Module IP Purity & Unlock Workbench'))
        .fontSize(TypeScale.TITLE)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette.onSurface)
        .textAlign(TextAlign.Center)

      Text(this.tr(
        '融合 IPQuality 与 MyIP 核心能力：自动聚合 Scamalytics 欺诈评分、多数据库风险因子（Proxy / VPN / Tor / IDC / Abuse / Bot）、IANA RDAP 原生/广播 IP 鉴定、11 项流媒体与 AI 解锁、多源 DNS 泄漏探测以及 18+ 实时 DNSBL 黑名单与邮局连通性。',
        'Combines IPQuality & MyIP: Scamalytics fraud score, multi-DB risk matrix (Proxy / VPN / Tor / IDC / Abuse / Bot), IANA RDAP native vs broadcast check, 11 AI & streaming unlock tests, multi-upstream DNS leak check, and 18+ live DNSBL & SMTP mail checks.'
      ))
        .fontSize(TypeScale.CAPTION)
        .lineHeight(19)
        .fontColor(this.palette.onSurfaceVariant)
        .textAlign(TextAlign.Center)

      Row({ space: 8 }) {
        Text(this.tr('零第三方追踪上报', 'Zero Tracking'))
          .fontSize(TypeScale.MICRO)
          .fontColor(this.palette.onSurfaceVariant)
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .backgroundColor(this.palette.block)
          .borderRadius(Radius.S)
        Text(this.tr('本机直连公开源', 'Direct Public Sources'))
          .fontSize(TypeScale.MICRO)
          .fontColor(this.palette.onSurfaceVariant)
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .backgroundColor(this.palette.block)
          .borderRadius(Radius.S)
        Text(this.tr('一键打码分享', '1-Tap IP Masking'))
          .fontSize(TypeScale.MICRO)
          .fontColor(this.palette.onSurfaceVariant)
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .backgroundColor(this.palette.block)
          .borderRadius(Radius.S)
      }
      .margin({ top: 4 })
    }
    .width('100%')
    .padding(24)
    .backgroundColor(this.palette.card)
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  heroOverviewCard() {
    Column({ space: 16 }) {
      // Top header: Target IP + Country Flag + Purity Score Ring
      Row({ space: 14 }) {
        Column({ space: 8 }) {
          Row({ space: 8 }) {
            if (ThemeManager.countryFlagEmoji(this.currentReport().countryCode, this.currentReport().countryName).length > 0) {
              Text(ThemeManager.countryFlagEmoji(this.currentReport().countryCode, this.currentReport().countryName))
                .fontSize(TypeScale.TITLE_L)
            }
            Text(this.maskedIp(this.currentReport().targetIp))
              .fontSize(TypeScale.TITLE_L)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.onSurface)
              .fontFeature('"tnum" on')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
              .onClick((): void => {
                this.copyPlainText(
                  this.maskedIp(this.currentReport().targetIp),
                  ' IP 地址',
                  'IP address'
                );
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          // Core Classification Badges: Purity Grade, Native/Broadcast, Line Type, IPv4/v6
          Flex({ wrap: FlexWrap.Wrap }) {
            Text(this.purityGradeLabel(this.currentReport().purityGrade))
              .fontSize(TypeScale.MICRO)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.purityGradeFg(this.currentReport().purityGrade))
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .backgroundColor(this.purityGradeBg(this.currentReport().purityGrade))
              .borderRadius(Radius.S)
              .margin({ right: 6, bottom: 6 })

            Text(this.nativeBadgeText())
              .fontSize(TypeScale.MICRO)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.nativeBadgeFg())
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .backgroundColor(this.nativeBadgeBg())
              .borderRadius(Radius.S)
              .margin({ right: 6, bottom: 6 })

            Text(ThemeManager.formatIpTypeLabel(this.currentReport().lineType, this.store.localeLang))
              .fontSize(TypeScale.MICRO)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.primaryText)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .backgroundColor(this.palette.primarySoft)
              .borderRadius(Radius.S)
              .margin({ right: 6, bottom: 6 })

            if (this.currentReport().usedProxy && this.currentReport().activeNodeName.length > 0) {
              Text(this.currentReport().activeNodeName)
                .fontSize(TypeScale.MICRO)
                .fontColor(this.palette.onSurfaceVariant)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: 150 })
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .backgroundColor(this.palette.block)
                .borderRadius(Radius.S)
                .margin({ right: 6, bottom: 6 })
            }
          }
          .width('100%')

          // Fraud Risk Score Bar (Scamalytics primary, IPPure/proxycheck/ipquery fallback)
          Column({ space: 5 }) {
            Row({ space: 8 }) {
              Text(
                `${this.currentReport().fraudScoreSource || 'Scamalytics'} ${this.tr('风险分', 'Risk')}`
              )
                .fontSize(TypeScale.CAPTION)
                .fontColor(this.palette.onSurfaceVariant)
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(this.fraudRiskLabel())
                .fontSize(TypeScale.CAPTION)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.fraudScoreColor())
                .fontFeature('"tnum" on')
                .maxLines(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Stack({ alignContent: Alignment.Start }) {
              Row()
                .width('100%')
                .height(7)
                .borderRadius(4)
                .backgroundColor(this.palette.inset)

              if (this.currentReport().fraudScore >= 0) {
                Row()
                  .width(`${Math.max(4, Math.min(100, this.currentReport().fraudScore))}%`)
                  .height(7)
                  .borderRadius(4)
                  .backgroundColor(this.fraudScoreColor())
              }
            }
            .width('100%')
          }
          .width('100%')
          .padding(10)
          .backgroundColor(this.palette.block)
          .borderRadius(Radius.M)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Column({ space: 4 }) {
          IpPurityScoreRingView({
            scoreVal: this.currentReport().purityScore,
            gradeCode: this.currentReport().purityGrade,
            ringDiameter: 102,
            palette: this.palette,
            redrawTick: this.reportTick
          })
          Text(this.tr('综合纯净度', 'Purity Score'))
            .fontSize(TypeScale.MICRO)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.onSurfaceVariant)
        }
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // Metadata Key-Value Grid
      Column({ space: 10 }) {
        Row({ space: 12 }) {
          Column({ space: 2 }) {
            Text(this.tr('地理位置', 'Location'))
              .fontSize(TypeScale.MICRO)
              .fontColor(this.palette.onSurfaceVariant)
            Text(this.locationDisplay())
              .fontSize(TypeScale.SUB)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.onSurface)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Column({ space: 2 }) {
            Text('ASN / RIR')
              .fontSize(TypeScale.MICRO)
              .fontColor(this.palette.onSurfaceVariant)
            Text(
              [
                this.currentReport().asn,
                this.currentReport().registeredCountryCode.length === 2
                  ? `WHOIS:${this.currentReport().registeredCountryCode}`
                  : '',
                this.currentReport().netblockName
              ].filter((s: string): boolean => s.length > 0).join(' · ') || '—'
            )
              .fontSize(TypeScale.SUB)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.onSurface)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')

        Row({ space: 12 }) {
          Column({ space: 2 }) {
            Text(this.tr('运营机构 / ISP', 'Organization / ISP'))
              .fontSize(TypeScale.MICRO)
              .fontColor(this.palette.onSurfaceVariant)
            Text(this.currentReport().organization || this.currentReport().isp || '—')
              .fontSize(TypeScale.SUB)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.onSurface)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Column({ space: 2 }) {
            Text(this.tr('时区 / 反向解析 PTR', 'Timezone / Reverse PTR'))
              .fontSize(TypeScale.MICRO)
              .fontColor(this.palette.onSurfaceVariant)
            Text(
              [this.currentReport().timezone, this.currentReport().reverseDns]
                .filter((s: string): boolean => s.length > 0).join(' · ') || '—'
            )
              .fontSize(TypeScale.SUB)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.onSurface)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
      }
      .width('100%')
      .padding(14)
      .backgroundColor(this.palette.block)
      .borderRadius(Radius.L)

      // Share & Export Action Row
      if (this.phaseState === 'completed') {
        Row({ space: 10 }) {
          Button() {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.plus_square_on_square'))
                .fontSize(14)
                .fontColor([this.palette.primaryText])
              Text(this.tr('复制 Markdown 报告', 'Copy Report'))
                .fontSize(TypeScale.CAPTION)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.primaryText)
            }
          }
          .layoutWeight(1)
          .height(36)
          .backgroundColor(this.palette.primarySoft)
          .borderRadius(Radius.M)
          .onClick((): void => {
            this.copyReportMarkdown();
          })

          Button() {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.doc_plaintext'))
                .fontSize(14)
                .fontColor([this.palette.onSurface])
              Text(this.tr('导出报告文件', 'Save File'))
                .fontSize(TypeScale.CAPTION)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.onSurface)
            }
          }
          .layoutWeight(1)
          .height(36)
          .backgroundColor(this.palette.block)
          .borderRadius(Radius.M)
          .onClick((): void => {
            this.saveReportToFileAsync();
          })
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding(18)
    .backgroundColor(this.palette.card)
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
  }

  @Builder
  multiExitComparisonCard() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.globe_badge_heart'))
          .fontSize(17)
          .fontColor([this.palette.primary])
        Text(this.tr('多栈分流出口对照', 'Multi-Exit & Dual-Stack Matrix'))
          .fontSize(TypeScale.HEADLINE)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      ForEach(
        ['v4', 'v6', 'cn'],
        (exitKind: string) => {
          Row({ space: 10 }) {
            Column({ space: 3 }) {
              Row({ space: 6 }) {
                Text(this.exitSummaryTitle(exitKind as 'v4' | 'v6' | 'cn'))
                  .fontSize(TypeScale.CAPTION)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.onSurfaceVariant)
                if (this.exitSummaryItem(exitKind as 'v4' | 'v6' | 'cn').sourceName.length > 0) {
                  Text(this.exitSummaryItem(exitKind as 'v4' | 'v6' | 'cn').sourceName)
                    .fontSize(TypeScale.MICRO)
                    .fontColor(this.palette.primaryText)
                    .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                    .backgroundColor(this.palette.primarySoft)
                    .borderRadius(Radius.XS)
                }
              }

              if (this.exitSummaryItem(exitKind as 'v4' | 'v6' | 'cn').available) {
                Text(this.maskedIp(this.exitSummaryItem(exitKind as 'v4' | 'v6' | 'cn').ip))
                  .fontSize(TypeScale.BODY)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.palette.onSurface)
                  .fontFeature('"tnum" on')
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(
                  [
                    ThemeManager.countryDisplayName(
                      this.exitSummaryItem(exitKind as 'v4' | 'v6' | 'cn').countryCode,
                      this.exitSummaryItem(exitKind as 'v4' | 'v6' | 'cn').countryName,
                      this.store.localeLang
                    ),
                    this.exitSummaryItem(exitKind as 'v4' | 'v6' | 'cn').regionText,
                    this.exitSummaryItem(exitKind as 'v4' | 'v6' | 'cn').asn,
                    this.exitSummaryItem(exitKind as 'v4' | 'v6' | 'cn').isp
                  ].filter((s: string): boolean => s.length > 0).join(' · ')
                )
                  .fontSize(TypeScale.CAPTION)
                  .fontColor(this.palette.onSurfaceVariant)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                if (exitKind === 'cn' && this.domesticMatchesProxyExit()) {
                  Text(this.tr('与代理出口相同（全局模式或未命中直连分流规则）', 'Matches proxy exit (global mode or no direct rule)'))
                    .fontSize(TypeScale.MICRO)
                    .fontColor(this.palette.onWarnContainer)
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .backgroundColor(this.palette.warnContainer)
                    .borderRadius(Radius.XS)
                    .margin({ top: 2 })
                }
              } else {
                Text(
                  exitKind === 'v6'
                    ? this.tr('未启用 IPv6 出口（无 IPv6 旁路泄漏风险）', 'IPv6 disabled / unreachable (no IPv6 leak)')
                    : this.tr('未探测到可用出口', 'Not detected')
                )
                  .fontSize(TypeScale.CAPTION)
                  .fontColor(this.palette.onSurfaceVariant)
              }
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .padding(12)
          .backgroundColor(this.palette.block)
          .borderRadius(Radius.L)
        },
        (exitKind: string): string =>
          `exit_${exitKind}_${this.exitSummaryItem(exitKind as 'v4' | 'v6' | 'cn').ip}_${this.privacyMasked}_${this.reportTick}`
      )
    }
    .width('100%')
    .padding(18)
    .backgroundColor(this.palette.card)
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
  }

  @Builder
  riskFactorMatrixCard() {
    Column({ space: 14 }) {
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.shield_checkered'))
          .fontSize(17)
          .fontColor([this.palette.primary])
        Text(this.tr('风险因子与多数据库交叉核验', 'Risk Factors & Multi-DB Matrix'))
          .fontSize(TypeScale.HEADLINE)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
          .layoutWeight(1)
        Text(`${this.sourceRows.length} DBs`)
          .fontSize(TypeScale.MICRO)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.primaryText)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .backgroundColor(this.palette.primarySoft)
          .borderRadius(Radius.S)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // 6 Risk Factor Summary Grid (2x3)
      Row({ space: 8 }) {
        Column({ space: 8 }) {
          IpPurityFactorChip({
            labelText: this.tr('代理 Proxy', 'Proxy'),
            hitRisk: this.currentReport().factorProxy,
            hasData: this.hasFactorEvidence('proxy'),
            localeLang: this.store.localeLang,
            palette: this.palette
          })
          IpPurityFactorChip({
            labelText: 'Tor',
            hitRisk: this.currentReport().factorTor,
            hasData: this.hasFactorEvidence('tor'),
            localeLang: this.store.localeLang,
            palette: this.palette
          })
          IpPurityFactorChip({
            labelText: this.tr('滥用 Abuse', 'Abuse'),
            hitRisk: this.currentReport().factorAbuser,
            hasData: this.hasFactorEvidence('abuser'),
            localeLang: this.store.localeLang,
            palette: this.palette
          })
        }
        .layoutWeight(1)

        Column({ space: 8 }) {
          IpPurityFactorChip({
            labelText: 'VPN',
            hitRisk: this.currentReport().factorVpn,
            hasData: this.hasFactorEvidence('vpn'),
            localeLang: this.store.localeLang,
            palette: this.palette
          })
          IpPurityFactorChip({
            labelText: this.tr('机房 IDC', 'Hosting / IDC'),
            hitRisk: this.currentReport().factorServer,
            hasData: this.hasFactorEvidence('server') || this.currentReport().lineType.length > 0,
            localeLang: this.store.localeLang,
            palette: this.palette
          })
          IpPurityFactorChip({
            labelText: this.tr('机器人 Bot', 'Crawler / Bot'),
            hitRisk: this.currentReport().factorBot,
            hasData: this.hasFactorEvidence('bot'),
            localeLang: this.store.localeLang,
            palette: this.palette
          })
        }
        .layoutWeight(1)
      }
      .width('100%')

      // Multi-DB Comparison Table
      if (this.sourceRows.length > 0) {
        Column({ space: 6 }) {
          Row({ space: 4 }) {
            Text(this.tr('数据源', 'Database'))
              .fontSize(TypeScale.MICRO)
              .fontColor(this.palette.onSurfaceVariant)
              .layoutWeight(1)
            Text(this.tr('地区', 'CC'))
              .fontSize(TypeScale.MICRO)
              .fontColor(this.palette.onSurfaceVariant)
              .width(30)
              .textAlign(TextAlign.Center)
            Text('Prx')
              .fontSize(TypeScale.MICRO)
              .fontColor(this.palette.onSurfaceVariant)
              .width(24)
              .textAlign(TextAlign.Center)
            Text('VPN')
              .fontSize(TypeScale.MICRO)
              .fontColor(this.palette.onSurfaceVariant)
              .width(24)
              .textAlign(TextAlign.Center)
            Text('Tor')
              .fontSize(TypeScale.MICRO)
              .fontColor(this.palette.onSurfaceVariant)
              .width(24)
              .textAlign(TextAlign.Center)
            Text('IDC')
              .fontSize(TypeScale.MICRO)
              .fontColor(this.palette.onSurfaceVariant)
              .width(24)
              .textAlign(TextAlign.Center)
            Text('Abs')
              .fontSize(TypeScale.MICRO)
              .fontColor(this.palette.onSurfaceVariant)
              .width(24)
              .textAlign(TextAlign.Center)
            Text('Bot')
              .fontSize(TypeScale.MICRO)
              .fontColor(this.palette.onSurfaceVariant)
              .width(24)
              .textAlign(TextAlign.Center)
          }
          .width('100%')
          .padding({ left: 10, right: 10, top: 4, bottom: 2 })

          ForEach(
            this.sourceRows,
            (srcRow: LexiIpPuritySourceRecord) => {
              Row({ space: 4 }) {
                Column({ space: 1 }) {
                  Text(srcRow.sourceName)
                    .fontSize(TypeScale.CAPTION)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.onSurface)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (srcRow.scoreText.length > 0 && srcRow.scoreText !== '—') {
                    Text(srcRow.scoreText)
                      .fontSize(TypeScale.MICRO)
                      .fontColor(this.palette.onSurfaceVariant)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Text(srcRow.countryCode || '—')
                  .fontSize(TypeScale.MICRO)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.palette.primaryText)
                  .width(30)
                  .textAlign(TextAlign.Center)

                Row() { IpPurityTriBadge({ triState: srcRow.proxy, palette: this.palette }) }
                  .width(24).justifyContent(FlexAlign.Center)
                Row() { IpPurityTriBadge({ triState: srcRow.vpn, palette: this.palette }) }
                  .width(24).justifyContent(FlexAlign.Center)
                Row() { IpPurityTriBadge({ triState: srcRow.tor, palette: this.palette }) }
                  .width(24).justifyContent(FlexAlign.Center)
                Row() { IpPurityTriBadge({ triState: srcRow.server, palette: this.palette }) }
                  .width(24).justifyContent(FlexAlign.Center)
                Row() { IpPurityTriBadge({ triState: srcRow.abuser, palette: this.palette }) }
                  .width(24).justifyContent(FlexAlign.Center)
                Row() { IpPurityTriBadge({ triState: srcRow.bot, palette: this.palette }) }
                  .width(24).justifyContent(FlexAlign.Center)
              }
              .width('100%')
              .padding({ left: 10, right: 10, top: 8, bottom: 8 })
              .backgroundColor(this.palette.block)
              .borderRadius(Radius.M)
              .alignItems(VerticalAlign.Center)
            },
            (srcRow: LexiIpPuritySourceRecord): string =>
              `${srcRow.id}_${srcRow.scoreText}_${srcRow.proxy}_${srcRow.server}_${this.reportTick}`
          )
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding(18)
    .backgroundColor(this.palette.card)
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
  }

  @Builder
  mediaUnlocksCard() {
    Column({ space: 14 }) {
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.checkmark_shield'))
          .fontSize(17)
          .fontColor([this.palette.primary])
        Text(this.tr('流媒体与 AI 平台深度解锁', 'Streaming & AI Deep Unlocks'))
          .fontSize(TypeScale.HEADLINE)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
          .layoutWeight(1)
        Text(`${this.unlockedMediaCount()} / ${this.mediaItems.length}`)
          .fontSize(TypeScale.CAPTION)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onOkContainer)
          .fontFeature('"tnum" on')
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .backgroundColor(this.palette.okContainer)
          .borderRadius(Radius.S)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // Category Filter Pills: All / AI & Search / Streaming
      Row({ space: 6 }) {
        ForEach(
          ['all', 'ai', 'streaming'],
          (cat: string) => {
            Text(
              cat === 'all'
                ? this.tr('全部服务', 'All')
                : (cat === 'ai' ? this.tr('AI 与搜索风控', 'AI & CAPTCHA') : this.tr('流媒体与社交', 'Streaming'))
            )
              .fontSize(TypeScale.CAPTION)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.mediaFilterTab === cat ? this.palette.onPrimary : this.palette.onSurface)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .backgroundColor(this.mediaFilterTab === cat ? this.palette.primary : this.palette.block)
              .borderRadius(Radius.M)
              .onClick((): void => {
                this.mediaFilterTab = cat as 'all' | 'ai' | 'streaming';
              })
          },
          (cat: string): string => `mcat_${cat}_${this.mediaFilterTab === cat}_${this.store.localeLang}`
        )
      }
      .width('100%')

      Grid() {
        ForEach(
          this.filteredMediaItems(),
          (mItem: LexiIpMediaUnlockItem) => {
            GridItem() {
              Column({ space: 8 }) {
                Row({ space: 8 }) {
                  Stack({ alignContent: Alignment.Center }) {
                    if (this.hasBrandSvg(mItem.iconName)) {
                      Image(this.resolveBrandSvg(mItem.iconName))
                        .width(17)
                        .height(17)
                        .fillColor(this.palette.onSurface)
                    } else {
                      Text('R')
                        .fontSize(TypeScale.SUB)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.palette.onSurface)
                    }
                  }
                  .width(30)
                  .height(30)
                  .borderRadius(Radius.S)
                  .backgroundColor(this.palette.inset)

                  Column({ space: 1 }) {
                    Text(mItem.name)
                      .fontSize(TypeScale.CAPTION)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.palette.onSurface)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    if (mItem.delayMs > 0) {
                      Text(`${mItem.delayMs} ms`)
                        .fontSize(TypeScale.MICRO)
                        .fontColor(ThemeManager.delayColor(mItem.delayMs, this.palette))
                        .fontFeature('"tnum" on')
                    }
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Row({ space: 6 }) {
                  Text(this.unlockStatusLabel(mItem))
                    .fontSize(TypeScale.MICRO)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.unlockStatusFg(mItem))
                    .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                    .backgroundColor(this.unlockStatusBg(mItem))
                    .borderRadius(Radius.XS)

                  if (mItem.regionCode.length > 0) {
                    Text(`[${mItem.regionCode}]`)
                      .fontSize(TypeScale.MICRO)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.palette.primaryText)
                  }

                  Blank()

                  if (mItem.unlockMode.length > 0) {
                    Text(mItem.unlockMode === 'native' ? this.tr('原生', 'Native') : 'DNS')
                      .fontSize(TypeScale.MICRO)
                      .fontColor(this.palette.onSurfaceVariant)
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
              }
              .width('100%')
              .padding(12)
              .backgroundColor(this.palette.block)
              .borderRadius(Radius.L)
            }
          },
          (mItem: LexiIpMediaUnlockItem): string =>
            `${mItem.id}_${mItem.status}_${mItem.detailCode}_${mItem.regionCode}_${mItem.delayMs}_${this.store.localeLang}`
        )
      }
      .columnsTemplate(this.mediaGridColumns())
      .columnsGap(8)
      .rowsGap(8)
      .width('100%')
    }
    .width('100%')
    .padding(18)
    .backgroundColor(this.palette.card)
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
  }

  @Builder
  dnsLeakCard() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.link'))
          .fontSize(17)
          .fontColor([this.palette.primary])
        Text(this.tr('DNS 泄漏检测', 'DNS Leak Detection'))
          .fontSize(TypeScale.HEADLINE)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
          .layoutWeight(1)

        Text(this.dnsLeakBadgeText(this.currentReport().dnsLeak.status))
          .fontSize(TypeScale.MICRO)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.dnsLeakBadgeFg(this.currentReport().dnsLeak.status))
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .backgroundColor(this.dnsLeakBadgeBg(this.currentReport().dnsLeak.status))
          .borderRadius(Radius.S)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if ((this.isEn() ? this.currentReport().dnsLeak.summaryEn : this.currentReport().dnsLeak.summaryZh).length > 0) {
        Text(this.isEn() ? this.currentReport().dnsLeak.summaryEn : this.currentReport().dnsLeak.summaryZh)
          .fontSize(TypeScale.CAPTION)
          .lineHeight(18)
          .fontColor(
            this.currentReport().dnsLeak.status === 'leaked'
              ? this.palette.onErrorContainer
              : this.palette.onSurfaceVariant
          )
          .width('100%')
          .padding(12)
          .backgroundColor(
            this.currentReport().dnsLeak.status === 'leaked'
              ? this.palette.errorContainer
              : this.palette.block
          )
          .borderRadius(Radius.M)
      }

      if (this.resolverItems.length > 0) {
        Column({ space: 8 }) {
          ForEach(
            this.resolverItems,
            (resHit: LexiIpDnsResolverHit) => {
              Row({ space: 10 }) {
                Text(ThemeManager.countryFlagEmoji(resHit.countryCode, resHit.countryName) || '🌐')
                  .fontSize(TypeScale.TITLE)

                Column({ space: 2 }) {
                  Row({ space: 6 }) {
                    Text(this.maskedIp(resHit.ip))
                      .fontSize(TypeScale.SUB)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.palette.onSurface)
                      .fontFeature('"tnum" on')
                    Text(resHit.providerName)
                      .fontSize(TypeScale.MICRO)
                      .fontColor(this.palette.onSurfaceVariant)
                      .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                      .backgroundColor(this.palette.inset)
                      .borderRadius(Radius.XS)
                  }
                  Text(
                    [
                      ThemeManager.countryDisplayName(resHit.countryCode, resHit.countryName, this.store.localeLang),
                      resHit.asn,
                      resHit.isp
                    ].filter((s: string): boolean => s.length > 0).join(' · ')
                  )
                    .fontSize(TypeScale.CAPTION)
                    .fontColor(this.palette.onSurfaceVariant)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                if (resHit.isDomestic && this.currentReport().usedProxy && this.currentReport().countryCode !== 'CN') {
                  Text(this.tr('国内解析', 'CN DNS'))
                    .fontSize(TypeScale.MICRO)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.palette.onErrorContainer)
                    .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                    .backgroundColor(this.palette.errorContainer)
                    .borderRadius(Radius.XS)
                }
              }
              .width('100%')
              .padding(11)
              .backgroundColor(this.palette.block)
              .borderRadius(Radius.M)
              .alignItems(VerticalAlign.Center)
            },
            (resHit: LexiIpDnsResolverHit): string =>
              `dns_${resHit.ip}_${resHit.countryCode}_${this.privacyMasked}_${this.reportTick}`
          )
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding(18)
    .backgroundColor(this.palette.card)
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
  }

  @Builder
  dnsblAndMailCard() {
    Column({ space: 14 }) {
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.paperplane'))
          .fontSize(17)
          .fontColor([this.palette.primary])
        Text(this.tr('DNSBL 黑名单与邮局连通性', 'DNSBL Blacklists & Mail Ports'))
          .fontSize(TypeScale.HEADLINE)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // DNSBL Blocklist Statistics Block
      if (this.currentReport().reputation.dnsblStatus === 'skipped') {
        Text(this.tr('当前为 IPv6 地址，传统 IPv4 反向 DNSBL 列表已跳过', 'IPv4 DNSBL skipped for IPv6 target'))
          .fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.onSurfaceVariant)
          .width('100%')
          .padding(12)
          .backgroundColor(this.palette.block)
          .borderRadius(Radius.M)
      } else {
        Column({ space: 10 }) {
          Row() {
            Text(
              this.currentReport().reputation.dnsblStatus === 'checking'
                ? this.tr('正在并发扫描 18+ 实时 DNSBL 黑名单…', 'Scanning 18+ live DNSBL zones…')
                : this.tr('实时 DNSBL 与威胁情报黑名单', 'Live DNSBL & Threat Blocklists')
            )
              .fontSize(TypeScale.SUB)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.onSurface)
              .layoutWeight(1)

            if (this.currentReport().reputation.dnsblStatus === 'done') {
              Text(
                this.currentReport().reputation.dnsblListed === 0
                  ? this.tr('0 命中 · 全部干净', '0 Listed · Clean')
                  : this.tr(`命中 ${this.currentReport().reputation.dnsblListed} 项`, `${this.currentReport().reputation.dnsblListed} Listed`)
              )
                .fontSize(TypeScale.MICRO)
                .fontWeight(FontWeight.Bold)
                .fontColor(
                  this.currentReport().reputation.dnsblListed === 0
                    ? this.palette.onOkContainer
                    : this.palette.onErrorContainer
                )
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                .backgroundColor(
                  this.currentReport().reputation.dnsblListed === 0
                    ? this.palette.okContainer
                    : this.palette.errorContainer
                )
                .borderRadius(Radius.XS)
            }
          }
          .width('100%')

          if (this.currentReport().reputation.dnsblTotal > 0) {
            Row({ space: 12 }) {
              Text(`${this.tr('已查询', 'Checked')} ${this.currentReport().reputation.dnsblTotal}`)
                .fontSize(TypeScale.CAPTION)
                .fontColor(this.palette.onSurfaceVariant)
                .fontFeature('"tnum" on')
              Text(`${this.tr('未上榜', 'Clean')} ${this.currentReport().reputation.dnsblClean}`)
                .fontSize(TypeScale.CAPTION)
                .fontColor(this.palette.ok)
                .fontFeature('"tnum" on')
              Text(`${this.tr('黑名单', 'Listed')} ${this.currentReport().reputation.dnsblListed}`)
                .fontSize(TypeScale.CAPTION)
                .fontColor(this.currentReport().reputation.dnsblListed > 0 ? this.palette.error : this.palette.onSurfaceVariant)
                .fontFeature('"tnum" on')
            }
            .width('100%')
          }

          if (this.dnsblHits.length > 0) {
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(
                this.dnsblHits,
                (hit: LexiIpDnsblHit) => {
                  Text(`${hit.label} (${hit.returnCode})`)
                    .fontSize(TypeScale.MICRO)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.onErrorContainer)
                    .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                    .backgroundColor(this.palette.errorContainer)
                    .borderRadius(Radius.XS)
                    .margin({ right: 6, bottom: 6 })
                },
                (hit: LexiIpDnsblHit): string => `rbl_${hit.zone}_${hit.returnCode}`
              )
            }
            .width('100%')
          }
        }
        .width('100%')
        .padding(14)
        .backgroundColor(this.palette.block)
        .borderRadius(Radius.L)
      }

      // SMTP Mail Providers Connectivity Block
      if (this.currentReport().channel !== 'custom') {
        Column({ space: 10 }) {
          Row() {
            Text(this.tr('主流邮局连通性 (SMTP 25 / 587)', 'Mail Server Connectivity (SMTP 25 / 587)'))
              .fontSize(TypeScale.SUB)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.onSurface)
              .layoutWeight(1)

            Text(
              this.currentReport().reputation.port25Status === 'open'
                ? this.tr('25 端口开放', 'Port 25 Open')
                : (this.currentReport().reputation.port25Status === 'blocked'
                  ? this.tr('25 端口封禁', 'Port 25 Blocked')
                  : this.tr('探测中…', 'Checking…'))
            )
              .fontSize(TypeScale.MICRO)
              .fontWeight(FontWeight.Medium)
              .fontColor(
                this.currentReport().reputation.port25Status === 'open'
                  ? this.palette.onOkContainer
                  : this.palette.onSurfaceVariant
              )
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .backgroundColor(
                this.currentReport().reputation.port25Status === 'open'
                  ? this.palette.okContainer
                  : this.palette.inset
              )
              .borderRadius(Radius.XS)
          }
          .width('100%')

          Grid() {
            ForEach(
              this.mailItems,
              (mailRow: LexiIpMailCheckItem) => {
                GridItem() {
                  Row({ space: 6 }) {
                    Text(mailRow.providerName)
                      .fontSize(TypeScale.CAPTION)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.palette.onSurface)
                      .layoutWeight(1)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })

                    Text(this.mailStatusLabel(mailRow))
                      .fontSize(TypeScale.MICRO)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.mailStatusFg(mailRow))
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .backgroundColor(this.mailStatusBg(mailRow))
                      .borderRadius(Radius.XS)
                  }
                  .width('100%')
                  .padding({ left: 10, right: 8, top: 8, bottom: 8 })
                  .backgroundColor(this.palette.card)
                  .borderRadius(Radius.M)
                  .alignItems(VerticalAlign.Center)
                }
              },
              (mailRow: LexiIpMailCheckItem): string =>
                `mail_${mailRow.id}_${mailRow.status}_${this.store.localeLang}`
            )
          }
          .columnsTemplate('1fr 1fr')
          .columnsGap(8)
          .rowsGap(8)
          .width('100%')

          if (this.currentReport().reputation.mailStatus === 'done' && this.allMailProvidersBlocked() && this.currentReport().usedProxy) {
            Text(
              this.tr(
                '当前代理节点已拦截 SMTP 25 / 587 出站连接（防垃圾邮件策略），可切换「直连对照」验证本地网络。',
                'Current proxy node blocks outbound SMTP 25/587 (anti-spam policy). Switch to Direct mode to test your local ISP.'
              )
            )
              .fontSize(TypeScale.MICRO)
              .lineHeight(16)
              .fontColor(this.palette.onSurfaceVariant)
              .width('100%')
          }
        }
        .width('100%')
        .padding(14)
        .backgroundColor(this.palette.block)
        .borderRadius(Radius.L)
      }
    }
    .width('100%')
    .padding(18)
    .backgroundColor(this.palette.card)
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
  }

  @Builder
  pageBody() {
    Scroll(this.scroller) {
      Column({ space: 14 }) {
        this.controlPanelCard()

        if (!this.hasReportData() && this.phaseState !== 'running') {
          this.emptyOnboardingCard()
        } else if (this.hasReportData()) {
          this.heroOverviewCard()

          if (this.isWideLayout() && this.currentReport().channel !== 'custom') {
            Row({ space: 14 }) {
              Column({ space: 14 }) {
                this.multiExitComparisonCard()
                this.dnsLeakCard()
              }
              .layoutWeight(1)

              Column({ space: 14 }) {
                this.riskFactorMatrixCard()
                this.dnsblAndMailCard()
              }
              .layoutWeight(1.1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)

            this.mediaUnlocksCard()
          } else {
            if (this.currentReport().channel !== 'custom') {
              this.multiExitComparisonCard()
            }
            this.riskFactorMatrixCard()
            if (this.currentReport().channel !== 'custom') {
              this.mediaUnlocksCard()
              this.dnsLeakCard()
            }
            this.dnsblAndMailCard()
          }
        }

        // Disclaimer footer (always visible)
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.info_circle'))
            .fontSize(14)
            .fontColor([this.palette.onSurfaceVariant])
          Text(
            this.tr(
              '声明：IP 纯净度、归属、风险评分及解锁结果均来自公开第三方数据源与当前网络环境，仅供参考，不构成绝对准确性保证。',
              'Disclaimer: IP purity, origin, risk scores, and unlock results are gathered from public third-party sources and current network conditions. For reference only.'
            )
          )
            .fontSize(TypeScale.MICRO)
            .lineHeight(16)
            .fontColor(this.palette.onSurfaceVariant)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .backgroundColor(this.palette.block)
        .borderRadius(Radius.M)
        .alignItems(VerticalAlign.Top)
      }
      .width('100%')
      .constraintSize({
        maxWidth: this.embeddedWorkspace
          ? WORKSPACE_MAX_WIDTH
          : (this.useWorkspace() ? WORKSPACE_MAX_WIDTH : ResponsiveLayout.contentMaxWidth(this.windowWidthVp))
      })
      .padding({
        left: this.embeddedWorkspace ? 0 : ResponsiveLayout.horizontalPadding(this.windowWidthVp),
        right: this.embeddedWorkspace ? 0 : ResponsiveLayout.horizontalPadding(this.windowWidthVp),
        top: this.embeddedWorkspace ? 6 : 6,
        bottom: ResponsiveLayout.secondaryBottomPadding(this.bottomInset)
      })
    }
    .contentStartOffset(this.embeddedWorkspace ? 0 : this.resolvedTitleHeight())
    .contentEndOffset(this.bottomInset)
    .scrollBar(this.useWorkspace() || this.embeddedWorkspace ? BarState.Auto : BarState.Off)
    .layoutWeight(1)
    .width('100%')
    .align(Alignment.Top)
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
      Column() {
        this.pageBody()
      }
      .width('100%')
      .height('100%')
    } else {
      NavDestination() {
        WithTheme({ theme: ImmersiveTitleStyle.titleTheme(this.palette) }) {
          Column() {
            this.pageBody()
          }
          .width('100%')
          .height('100%')
        }
      }
      .mode(NavDestinationMode.STANDARD)
      .hideBackButton(true)
      .hideToolBar(true)
      .systemTransition(this.reduceMotion ? NavigationSystemTransitionType.NONE : NavigationSystemTransitionType.DEFAULT)
      .title(
        { builder: (): void => { this.materialTitle(); }, height: this.resolvedTitleHeight() },
        ImmersiveTitleStyle.titleBarOptions(this.liquidGlassEnabled, true)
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
