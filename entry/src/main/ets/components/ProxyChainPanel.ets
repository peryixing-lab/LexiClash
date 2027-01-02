// ProxyChainPanel.ets — Compact In-Place Proxy Chain Composer for Proxies

import { LengthMetrics } from '@kit.ArkUI';
import { ImmersiveTitleStyle } from '../common/ImmersiveTitleStyle';
import { LexiMotion } from '../common/LexiMotion';
import { PresentationStyle } from '../common/PresentationStyle';
import { copyLocalText } from '../common/LocalClipboard';
import { ResponsiveLayout } from '../common/ResponsiveLayout';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { Radius, TypeScale } from '../common/DesignTokens';
import { OutboundModeType, ProfileSubscriptionModel, ProxyGroupItem, ProxyNodeItem } from '../core/CoreProtocol';
import { LexiChainBuildResult } from '../core/ProxyChainConfig';
import { AppStateStore, ChainPreview } from '../store/AppStateStore';
import { BackNavigationCoordinator } from './ImmersiveBackButton';
import { ChainLibrarySheet } from './ChainLibrarySheet';
import { SheetHeading } from './DetailChrome';
import { YamlEditor } from './YamlEditor';

@Component
export struct ProxyChainPanel {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  @StorageProp('lexiFontScale') fontScale: number = 1;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop @Watch('refreshDraft') revisionTick: number = 0;
  @Prop externalMessage: string = '';
  @Prop externalMessageIsWarning: boolean = false;
  onCloseComposer: () => void = (): void => {};
  onChainChanged: () => void = (): void => {};

  @State chainNames: string[] = [];
  @State selectedHopIndex: number = -1;
  @State private visualMode: OutboundModeType = 'rule';
  @State chainMessage: string = '';
  @State chainMessageIsWarning: boolean = false;
  @State private validationMessage: string = '';
  @State private exporting: boolean = false;
  @State private sheetOpen: boolean = false;
  @State private activeSheet: 'plans' | 'yaml' = 'plans';
  @State private showMoreMenu: boolean = false;
  @State private showGroupPicker: boolean = false;
  @State private previewYaml: string = '';
  private previewRequest: ChainPreview | null = null;
  private exportRevision: number = 0;
  private plansBack: (() => void) | null = null;
  private store: AppStateStore = AppStateStore.getInstance();
  private lastProfileId: string = '';
  private checkedProfile: string = '';
  private checkedChain: string = '';
  private checkRevision: number = 0;
  private checkTimer: number = -1;

  aboutToAppear(): void {
    this.refreshDraft();
    BackNavigationCoordinator.register('chainModal', (): boolean => {
      if (this.showMoreMenu) {
        this.showMoreMenu = false;
        return true;
      }
      if (this.showGroupPicker) {
        this.showGroupPicker = false;
        return true;
      }
      if (this.sheetOpen && this.activeSheet === 'plans') {
        if (this.plansBack) { this.plansBack(); } else { this.sheetOpen = false; }
        return true;
      }
      if ((this.sheetOpen && this.activeSheet === 'yaml') || this.exporting) {
        this.closePreview();
        return true;
      }
      return false;
    }, (): boolean => this.showMoreMenu || this.showGroupPicker || this.sheetOpen || this.exporting);
  }

  aboutToDisappear(): void {
    this.closePreview();
    this.checkRevision++;
    if (this.checkTimer !== -1) { clearTimeout(this.checkTimer); this.checkTimer = -1; }
    this.checkedChain = '';
    this.checkedProfile = '';
    BackNavigationCoordinator.unregister('chainModal');
  }

  refreshDraft(): void {
    if (this.lastProfileId !== this.store.currentProfileId) {
      this.lastProfileId = this.store.currentProfileId;
      this.chainMessage = '';
      this.chainMessageIsWarning = false;
      this.selectedHopIndex = -1;
      this.showMoreMenu = false;
      this.showGroupPicker = false;
      this.closePreview();
      this.sheetOpen = false;
    }
    if (!this.store.routeBusy) {
      this.visualMode = this.store.outboundMode;
    }
    const names: string[] = this.store.getProxyChainDraft().nodeNames;
    const content: string = this.currentProfile()?.yamlContent ?? '';
    const key: string = JSON.stringify([this.lastProfileId, this.currentMode(), this.targetGroupName(),
      this.store.localeLang, JSON.stringify(names)]);
    const changed: boolean = key !== this.checkedChain || content !== this.checkedProfile;
    if (changed) {
      this.checkedProfile = content;
      this.checkedChain = key;
      this.chainNames = names.slice();
      if (this.selectedHopIndex >= this.chainNames.length || this.chainNames.length < 2) {
        this.selectedHopIndex = -1;
      }
      this.queueValidation();
      this.closePreview();
    }
    if (this.previewRequest && !this.previewRequest.current()) {
      this.closePreview();
      this.chainMessage = this.tr('配置或设置已变更，请重新预览。', 'Profile or settings changed. Open a new preview.');
      this.chainMessageIsWarning = true;
    }
  }

  private queueValidation(): void {
    const revision: number = ++this.checkRevision;
    if (this.checkTimer !== -1) { clearTimeout(this.checkTimer); this.checkTimer = -1; }
    if (this.chainNames.length < 2) {
      this.validationMessage = '';
      return;
    }
    this.validationMessage = this.tr('正在校验代理链…', 'Checking chain…');
    if (this.checkedProfile.length < 32768) {
      this.checkDraft(revision);
      return;
    }
    this.checkTimer = setTimeout((): void => {
      this.checkTimer = -1;
      this.checkDraft(revision);
    }, 70);
  }

  private async checkDraft(revision: number): Promise<void> {
    let issue: string = '';
    try { issue = await this.store.checkChainDraftAsync(); }
    catch (_error) { issue = this.tr('无法校验代理链，请检查配置。', 'Check the chain and its profile.'); }
    if (revision === this.checkRevision) { this.validationMessage = issue; }
  }

  private tr(zh: string, en: string): string {
    return this.revisionTick >= 0 && this.store.localeLang === 'en_US' ? en : zh;
  }

  private english(): boolean {
    return this.revisionTick >= 0 && this.store.localeLang === 'en_US';
  }

  private currentMode(): OutboundModeType {
    return this.revisionTick >= 0 ? this.store.outboundMode : 'rule';
  }

  private currentProfile(): ProfileSubscriptionModel | null {
    return this.revisionTick >= 0 ? this.store.getCurrentProfile() : null;
  }

  private targetGroupName(): string {
    return this.revisionTick >= 0 ? this.store.getProxyChainDraft().targetGroup : '';
  }

  private isConnected(): boolean {
    return this.revisionTick >= 0 && this.store.chainConnected;
  }

  private isConnecting(): boolean {
    return this.revisionTick >= 0 && this.store.isChainConnecting;
  }

  private isDraftApplied(): boolean {
    return this.revisionTick >= 0 && this.store.isProxyChainDraftApplied();
  }

  private udpWarning(): string {
    return this.revisionTick >= 0 ? this.store.getProxyChainUdpWarning() : '';
  }

  private coreMissing(): boolean {
    return this.revisionTick >= 0 && this.store.getRuntimeUnavailableReason().length > 0;
  }

  private groups(): ProxyGroupItem[] {
    return this.revisionTick >= 0
      ? this.store.proxyGroups.filter((group: ProxyGroupItem): boolean => group.groupType === 'Selector' && !group.hidden)
      : [];
  }

  private activeSelectedNode(): ProxyNodeItem | null {
    return this.revisionTick >= 0 ? this.store.getActiveSelectedProxyNode() : null;
  }

  private nodeMeta(nodeName: string): string {
    const found: ProxyNodeItem | null = this.revisionTick >= 0 ? this.store.getNodeByName(nodeName) : null;
    if (!found) { return ''; }
    if (found.delayMs > 0) { return `${found.protocol} · ${found.delayMs} ms`; }
    if (found.delayMs < 0) { return `${found.protocol} · ${this.tr('超时', 'Timeout')}`; }
    return found.protocol;
  }

  private hopRoleText(index: number): string {
    if (index === 0) { return this.tr('入口', 'Entry'); }
    if (this.chainNames.length > 1 && index === this.chainNames.length - 1) { return this.tr('出口', 'Exit'); }
    return `${index + 1}`;
  }

  private hopRoleBg(index: number): string {
    if (index === 0) { return this.palette.okContainer; }
    if (this.chainNames.length > 1 && index === this.chainNames.length - 1) { return this.palette.warnContainer; }
    return this.palette.primarySoft;
  }

  private hopRoleInk(index: number): string {
    if (index === 0) { return this.palette.onOkContainer; }
    if (this.chainNames.length > 1 && index === this.chainNames.length - 1) { return this.palette.onWarnContainer; }
    return this.palette.primaryText;
  }

  private statusBadgeText(): string {
    if (this.isConnecting()) { return this.tr('更新中…', 'Updating…'); }
    if (this.isConnected() && this.isDraftApplied()) { return this.tr('已连接', 'Active'); }
    if (this.isConnected()) { return this.tr('待应用', 'Pending'); }
    if (this.chainNames.length > 0) {
      return this.chainNames.length + (this.english() ? (this.chainNames.length === 1 ? ' hop' : ' hops') : ' 跳');
    }
    return '';
  }

  private statusBadgeBg(): string {
    if (this.isConnected() && this.isDraftApplied()) { return this.palette.okContainer; }
    if (this.isConnected()) { return this.palette.warnContainer; }
    if (this.isConnecting()) { return this.palette.primarySoft; }
    return this.palette.block;
  }

  private statusBadgeInk(): string {
    if (this.isConnected() && this.isDraftApplied()) { return this.palette.onOkContainer; }
    if (this.isConnected()) { return this.palette.onWarnContainer; }
    if (this.isConnecting()) { return this.palette.primaryText; }
    return this.palette.onSurfaceVariant;
  }

  private activeFeedback(): string {
    if (this.chainMessage.length > 0) { return this.chainMessage; }
    if (this.externalMessage.length > 0) { return this.externalMessage; }
    if (this.validationMessage.length > 0) { return this.validationMessage; }
    if (this.coreMissing()) {
      return this.tr('尚未安装代理内核，可先编排、保存或导出配置。', 'Core unavailable. You can still edit, save and export chains.');
    }
    return this.udpWarning();
  }

  private activeFeedbackIsError(): boolean {
    if (this.chainMessage.length > 0) { return this.chainMessageIsWarning; }
    if (this.externalMessage.length > 0) { return this.externalMessageIsWarning; }
    return this.validationMessage.length > 0 && this.validationMessage !== this.tr('正在校验代理链…', 'Checking chain…');
  }

  private moveHop(index: number, delta: number): void {
    const next: number = index + delta;
    if (next < 0 || next >= this.chainNames.length) { return; }
    this.store.moveProxyChainNode(index, next);
    this.selectedHopIndex = next;
    this.chainMessage = '';
    this.chainMessageIsWarning = false;
    this.closePreview();
    this.refreshDraft();
    this.onChainChanged();
  }

  private reverseHops(): void {
    const count: number = this.chainNames.length;
    if (count < 2) { return; }
    for (let i: number = 0; i < Math.floor(count / 2); i++) {
      const mirror: number = count - 1 - i;
      this.store.moveProxyChainNode(i, mirror);
      if (mirror - 1 > i) {
        this.store.moveProxyChainNode(mirror - 1, i);
      }
    }
    if (this.selectedHopIndex >= 0) {
      this.selectedHopIndex = count - 1 - this.selectedHopIndex;
    }
    this.chainMessage = this.tr('已反转转发顺序', 'Reversed forwarding order');
    this.chainMessageIsWarning = false;
    this.closePreview();
    this.refreshDraft();
    this.onChainChanged();
  }

  private removeHop(nodeName: string): void {
    this.store.removeProxyChainNode(nodeName);
    this.chainMessage = '';
    this.chainMessageIsWarning = false;
    this.closePreview();
    this.refreshDraft();
    this.onChainChanged();
  }

  private addCurrentSelectedNode(): void {
    const node: ProxyNodeItem | null = this.activeSelectedNode();
    if (!node) { return; }
    this.chainMessage = this.store.addProxyChainNode(node.name);
    this.chainMessageIsWarning = this.chainMessage.length > 0;
    this.closePreview();
    this.refreshDraft();
    this.onChainChanged();
  }

  private async readyForChange(source: string, text: string, disconnect: boolean = true): Promise<boolean> {
    const stale: string = this.tr('配置或草稿已变更，请重试。', 'Profile or draft changed. Try again.');
    if (this.checkedChain !== source || this.checkedProfile !== text) { this.chainMessage = stale; }
    else if (this.store.routeBusy) {
      this.chainMessage = this.tr('正在更新连接，请稍后再试。', 'Connection update in progress.');
    } else {
      this.chainMessage = disconnect && this.isConnected() ? await this.store.disconnectProxyChainAsync() : '';
      if (!this.chainMessage && (this.checkedChain !== source || this.checkedProfile !== text)) { this.chainMessage = stale; }
    }
    this.chainMessageIsWarning = this.chainMessage.length > 0;
    return !this.chainMessageIsWarning;
  }

  private async changeGroup(group: string, source: string, text: string): Promise<void> {
    if (!await this.readyForChange(source, text)) { return; }
    this.chainMessage = group ? this.store.setProxyChainGroup(group) : this.store.clearProxyChain();
    this.chainMessageIsWarning = !!this.chainMessage;
    this.selectedHopIndex = -1;
    this.refreshDraft();
    this.onChainChanged();
  }

  private confirmGroupOrClear(group: string = ''): void {
    if (group && group === this.targetGroupName()) { return; }
    const source: string = this.checkedChain;
    const text: string = this.checkedProfile;
    if (!this.chainNames.length && !this.isConnected()) {
      this.changeGroup(group, source, text);
      return;
    }
    const detail: string = this.tr('将清空当前草稿，已保存的方案会保留。', 'The draft will be cleared. Saved plans will be kept.');
    const live: string = this.isConnected() ? this.tr('已连接的代理链将断开。', ' The active chain will disconnect.') : '';
    this.getUIContext().showAlertDialog(PresentationStyle.choice(this.palette, 'destructive', {
      title: group ? this.tr('切换目标策略组？', 'Change target group?') : this.tr('清空代理链？', 'Clear the draft?'),
      message: (group ? group + '\n' : '') + detail + live,
      primaryButton: { value: this.tr('取消', 'Cancel'), action: (): void => {} },
      secondaryButton: {
        value: group ? this.tr('切换并清空', 'Change and clear') : this.tr('清空', 'Clear'),
        action: (): void => { this.changeGroup(group, source, text); }
      }
    }));
  }

  private closePreview(): void {
    this.exportRevision++;
    if (this.exporting) { this.chainMessage = ''; }
    this.exporting = false;
    if (this.activeSheet === 'yaml') {
      this.sheetOpen = false;
    }
    this.previewYaml = '';
    this.previewRequest = null;
  }

  private confirmExport(copy: boolean): void {
    if (this.exporting) { return; }
    const request: ChainPreview | null = this.previewRequest ?? this.store.openChainPreview();
    if (!request) {
      this.chainMessage = this.tr('请先添加配置。', 'Add a profile first.');
      this.chainMessageIsWarning = true;
      return;
    }
    const revision: number = this.exportRevision;
    const risk: string = this.tr('完整配置可能包含所有节点的密码、私钥和订阅地址。',
      'The full configuration may include passwords, private keys and subscription URLs for every node.');
    this.getUIContext().showAlertDialog(PresentationStyle.choice(this.palette, 'normal', {
      title: copy ? this.tr('复制完整配置？', 'Copy full configuration?') : this.tr('查看完整配置？', 'View full configuration?'),
      message: risk + (copy ? this.tr('复制后，允许读取本机剪贴板的应用可能看到这些内容。',
        ' Apps with access to this device’s clipboard may read the copied text.') :
        this.tr('请在私密环境下查看，避免共享屏幕。', ' View it in private and avoid sharing your screen.')),
      primaryButton: { value: this.tr('取消', 'Cancel'), action: (): void => {} },
      secondaryButton: {
        value: copy ? this.tr('复制到本机', 'Copy locally') : this.tr('查看原文', 'View YAML'),
        action: (): void => {
          if (revision === this.exportRevision) { this.exportConfig(request, copy); }
        }
      }
    }));
  }

  private async exportConfig(request: ChainPreview, copy: boolean): Promise<void> {
    if (this.exporting) { return; }
    const revision: number = ++this.exportRevision;
    this.exporting = true;
    this.chainMessageIsWarning = false;
    this.chainMessage = this.tr('正在生成运行配置…', 'Preparing runtime YAML…');
    try {
      const result: LexiChainBuildResult = this.previewYaml && request === this.previewRequest ?
        { yamlContent: this.previewYaml, errorMessage: '' } : await request.build();
      if (revision !== this.exportRevision) { return; }
      if (!request.current() || !result.yamlContent || result.errorMessage) {
        this.previewYaml = '';
        this.previewRequest = null;
        this.chainMessage = result.errorMessage || this.tr('配置已变更，请重新预览。', 'Profile changed. Open a new preview.');
        this.chainMessageIsWarning = true;
        return;
      }
      if (!copy) {
        this.previewRequest = request;
        this.previewYaml = result.yamlContent;
        this.chainMessage = '';
        this.activeSheet = 'yaml';
        this.sheetOpen = true;
        return;
      }
      const copied: boolean = await copyLocalText(result.yamlContent);
      if (revision !== this.exportRevision) { return; }
      this.chainMessage = copied ? this.tr('运行配置已复制到本机。', 'Copied to this device.') :
        this.tr('未能复制，请检查剪贴板或配置大小。', 'Could not copy. Check the clipboard or file size.');
      this.chainMessageIsWarning = !copied;
    } catch (_error) {
      if (revision === this.exportRevision) {
        this.chainMessage = this.tr('无法导出当前配置。', 'Unable to export this configuration.');
        this.chainMessageIsWarning = true;
      }
    } finally {
      if (revision === this.exportRevision) { this.exporting = false; }
    }
  }

  private async handleConnectOrDisconnect(): Promise<void> {
    if (this.store.isChainConnecting) { return; }
    this.chainMessage = '';
    this.chainMessageIsWarning = false;
    const isDisconnecting: boolean = this.store.isProxyChainDraftApplied();
    const err: string = isDisconnecting
      ? await this.store.disconnectProxyChainAsync()
      : await this.store.connectProxyChainAsync();
    if (err.length > 0) {
      this.chainMessage = err;
      this.chainMessageIsWarning = true;
    } else {
      this.chainMessage = this.store.chainConnected
        ? this.tr('代理链已连接 · ', 'Chain connected · ') + this.store.getActiveExitNodeLabel()
        : this.tr('代理链已断开', 'Chain disconnected.');
      this.chainMessageIsWarning = false;
    }
    this.refreshDraft();
    this.onChainChanged();
  }

  private canSubmitPrimary(): boolean {
    if (this.isConnecting()) { return false; }
    if (this.isDraftApplied()) { return true; }
    return this.chainNames.length >= 2 && this.validationMessage.length === 0;
  }

  private primaryLabel(): string {
    if (this.isConnecting()) { return this.tr('更新中…', 'Working…'); }
    if (this.isDraftApplied()) { return this.tr('断开', 'Disconnect'); }
    if (this.isConnected()) { return this.tr('应用修改', 'Apply'); }
    return this.tr('连接', 'Connect');
  }

  private popoverOptions(
    content: () => void,
    placement: Placement,
    width: number,
    onDismiss: () => void
  ): CustomPopupOptions {
    const mat = ImmersiveTitleStyle.menuMaterial(this.palette, this.liquidGlassEnabled);
    const glass: boolean = ImmersiveTitleStyle.isEnabled(this.liquidGlassEnabled) && mat !== undefined;
    const options: CustomPopupOptions = {
      builder: content,
      placement: placement,
      enableArrow: false,
      targetSpace: 6,
      width: width,
      radius: Radius.XL,
      autoCancel: true,
      mask: { color: Color.Transparent },
      backgroundBlurStyle: BlurStyle.NONE,
      transition: LexiMotion.popover(this.reduceMotion),
      onStateChange: (event): void => {
        if (!event.isVisible) { onDismiss(); }
      },
      onWillDismiss: (action: DismissPopupAction): void => {
        onDismiss();
        action.dismiss();
      }
    };
    if (glass) {
      options.systemMaterial = mat;
    } else {
      options.popupColor = this.palette.card;
      options.shadow = {
        radius: 24,
        color: this.palette.isDark ? '#66000000' : '#24000000',
        offsetX: 0,
        offsetY: 8
      };
      if (mat !== undefined) {
        options.systemMaterial = mat;
      }
    }
    return options;
  }

  @Builder
  popoverRow(glyph: Resource, label: string, destructive: boolean, onTap: () => void) {
    Row({ space: 10 }) {
      SymbolGlyph(glyph)
        .fontSize(16)
        .fontColor([destructive ? this.palette.error : this.palette.onSurfaceVariant])
      Text(label)
        .fontSize(TypeScale.SUB)
        .fontWeight(FontWeight.Medium)
        .fontColor(destructive ? this.palette.error : this.palette.onSurface)
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .height(44)
    .padding({ left: 14, right: 14 })
    .alignItems(VerticalAlign.Center)
    .stateStyles({
      normal: { .backgroundColor(Color.Transparent) },
      pressed: { .backgroundColor(this.palette.block) }
    })
    .clickEffect(LexiMotion.press(this.reduceMotion, 'row'))
    .onClick(onTap)
  }

  @Builder
  popoverDivider() {
    Row() {
      Divider().strokeWidth(0.5).color(this.palette.divider)
    }.width('100%').padding({ left: 40, right: 0 })
  }

  @Builder
  moreMenuContent() {
    Column({ space: 0 }) {
      this.popoverRow($r('sys.symbol.doc_plaintext'), this.tr('查看运行配置', 'View runtime YAML'), false, (): void => {
        this.showMoreMenu = false;
        this.confirmExport(false);
      })
      this.popoverDivider()
      this.popoverRow($r('sys.symbol.plus_square_on_square'), this.tr('复制运行配置', 'Copy runtime YAML'), false, (): void => {
        this.showMoreMenu = false;
        this.confirmExport(true);
      })
      if (this.chainNames.length > 0) {
        this.popoverDivider()
        this.popoverRow($r('sys.symbol.trash'), this.tr('清空当前草稿', 'Clear draft'), true, (): void => {
          this.showMoreMenu = false;
          this.confirmGroupOrClear('');
        })
      }
    }
    .width('100%')
    .padding({ top: 6, bottom: 6 })
    .border({
      width: ImmersiveTitleStyle.isEnabled(this.liquidGlassEnabled) ? 0 : 0.5,
      color: this.palette.cardBorder
    })
    .borderRadius(Radius.XL)
  }

  @Builder
  groupPickerContent() {
    Scroll() {
      Column({ space: 0 }) {
        ForEach(this.groups(), (group: ProxyGroupItem, index: number) => {
          Column({ space: 0 }) {
            if (index > 0) {
              Row() {
                Divider().strokeWidth(0.5).color(this.palette.divider)
              }.width('100%').padding({ left: 14, right: 0 })
            }
            Row({ space: 8 }) {
              Text(group.name)
                .fontSize(TypeScale.SUB)
                .fontWeight(group.name === this.targetGroupName() ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(group.name === this.targetGroupName() ? this.palette.primaryText : this.palette.onSurface)
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              if (group.name === this.targetGroupName()) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(14).fontWeight(FontWeight.Bold)
                  .fontColor([this.palette.primaryText])
              }
            }
            .width('100%').height(44).padding({ left: 14, right: 14 })
            .alignItems(VerticalAlign.Center)
            .stateStyles({
              normal: { .backgroundColor(Color.Transparent) },
              pressed: { .backgroundColor(this.palette.block) }
            })
            .clickEffect(LexiMotion.press(this.reduceMotion, 'row'))
            .onClick((): void => {
              this.showGroupPicker = false;
              this.confirmGroupOrClear(group.name);
            })
          }.width('100%')
        }, (group: ProxyGroupItem): string => group.id + '_' + this.targetGroupName())
      }.width('100%').padding({ top: 6, bottom: 6 })
    }
    .width('100%')
    .constraintSize({ maxHeight: 280 })
    .scrollBar(BarState.Auto)
    .border({
      width: ImmersiveTitleStyle.isEnabled(this.liquidGlassEnabled) ? 0 : 0.5,
      color: this.palette.cardBorder
    })
    .borderRadius(Radius.XL)
  }

  @Builder
  plansPanel() {
    ChainLibrarySheet({
      palette: this.palette, english: this.english(),
      onRegister: (handler: () => void): void => { this.plansBack = handler; },
      onClose: (message: string): void => {
        this.sheetOpen = false;
        if (message) {
          this.chainMessage = message;
          this.chainMessageIsWarning = false;
          this.selectedHopIndex = -1;
          this.closePreview();
          this.refreshDraft();
          this.onChainChanged();
        }
      }
    })
  }

  @Builder
  yamlPreviewSheet() {
    Column({ space: 10 }) {
      SheetHeading({
        palette: this.palette, english: this.english(),
        titleText: this.tr('运行配置预览', 'Runtime YAML'),
        subtitle: this.chainNames.join(' → '),
        onClose: (): void => { this.closePreview(); }
      })
      Column() {
        YamlEditor({
          palette: this.palette, english: this.english(),
          previewText: this.previewYaml, previewNote: this.chainMessage,
          onPreviewClose: (): void => { this.closePreview(); },
          onPreviewCopy: (): void => { this.confirmExport(true); }
        })
      }.layoutWeight(1).width('100%')
    }
    .width('100%').height('100%').padding({ top: 14, left: 16, right: 16, bottom: 16 })
  }

  @Builder
  sheetContent() {
    if (this.activeSheet === 'yaml') {
      this.yamlPreviewSheet()
    } else {
      this.plansPanel()
    }
  }

  private modeSwitchWidth(): number {
    return Math.round((this.english() ? 132 : 118) * Math.max(1, Math.min(this.fontScale, 1.25)));
  }

  private async selectMode(mode: 'rule' | 'global'): Promise<void> {
    if (this.store.routeBusy || this.currentMode() === mode) { return; }
    this.visualMode = mode;
    this.chainMessage = await this.store.setOutboundMode(mode);
    this.chainMessageIsWarning = this.chainMessage.length > 0;
    this.visualMode = this.store.outboundMode;
    this.closePreview();
    this.refreshDraft();
    this.onChainChanged();
  }

  @Builder
  modeChip(mode: 'rule' | 'global', label: string) {
    Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
      Text(label)
        .fontSize(TypeScale.CAPTION).maxFontScale(1.25)
        .fontWeight(this.visualMode === mode ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.visualMode === mode ? this.palette.onSurface : this.palette.onSurfaceVariant)
        .animation(LexiMotion.selection(this.reduceMotion))
    }
    .layoutWeight(1).height(30).padding(0)
    .backgroundColor(Color.Transparent).borderRadius(15)
    .responseRegion({ x: 0, y: -7, width: '100%', height: 44 })
    .accessibilityText(label)
    .accessibilitySelected(this.visualMode === mode)
    .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
    .enabled(this.revisionTick >= 0 && !this.store.routeBusy)
    .onClick((): void => { this.selectMode(mode); })
  }

  @Builder
  modeSwitch() {
    Stack({ alignContent: Alignment.Start }) {
      Row()
        .width('50%')
        .height(30)
        .borderRadius(15)
        .backgroundColor(this.palette.isDark ? this.palette.inset : this.palette.card)
        .border({ width: 0.5, color: this.palette.cardBorder })
        .shadow({
          radius: 6,
          color: this.palette.isDark ? '#38000000' : '#14000000',
          offsetX: 0,
          offsetY: 1.5
        })
        .opacity(this.visualMode === 'direct' ? 0 : 1)
        .translate({ x: LexiMotion.indicatorOffset(this.visualMode === 'global' ? 1 : 0) })
        .animation(LexiMotion.tabSelection(this.reduceMotion))
        .hitTestBehavior(HitTestMode.None)
        .accessibilityLevel('no')
      Row({ space: 0 }) {
        this.modeChip('rule', this.tr('规则', 'Rule'))
        this.modeChip('global', this.tr('全局', 'Global'))
      }
      .width('100%')
      .height(30)
    }
    .width(this.modeSwitchWidth())
    .height(36)
    .padding(3)
    .backgroundColor(this.palette.block)
    .borderRadius(18)
  }

  @Builder
  hopChip(nodeName: string, index: number) {
    Row({ space: 5 }) {
      Text(this.hopRoleText(index))
        .fontSize(TypeScale.MICRO).fontWeight(FontWeight.Bold)
        .fontColor(this.hopRoleInk(index))
        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
        .backgroundColor(this.hopRoleBg(index))
        .borderRadius(8)
      Text(nodeName)
        .fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
        .fontColor(this.palette.onSurface)
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ maxWidth: this.windowWidthVp < 420 ? 116 : 156 })
      Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
        SymbolGlyph($r('sys.symbol.xmark'))
          .fontSize(9).fontWeight(FontWeight.Bold)
          .fontColor([this.palette.onSurfaceVariant])
      }
      .width(20).height(20).padding(0)
      .responseRegion({ x: -12, y: -12, width: 44, height: 44 })
      .backgroundColor(this.palette.isDark ? '#26FFFFFF' : '#14000000')
      .accessibilityText(this.tr('移除 ', 'Remove ') + nodeName)
      .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
      .onClick((): void => { this.removeHop(nodeName); })
    }
    .height(34).padding({ left: 6, right: 6 })
    .responseRegion({ x: 0, y: -5, width: '100%', height: 44 })
    .backgroundColor(this.selectedHopIndex === index ? this.palette.primarySoft : this.palette.block)
    .border({
      width: this.selectedHopIndex === index ? 1 : 0.5,
      color: this.selectedHopIndex === index ? this.palette.primary : this.palette.cardBorder
    })
    .borderRadius(17)
    .alignItems(VerticalAlign.Center)
    .accessibilitySelected(this.selectedHopIndex === index)
    .clickEffect(LexiMotion.press(this.reduceMotion))
    .onClick((): void => {
      if (this.chainNames.length < 2) { return; }
      LexiMotion.disclose(this.getUIContext(), this.reduceMotion, (): void => {
        this.selectedHopIndex = this.selectedHopIndex === index ? -1 : index;
      });
    })
  }

  @Builder
  routeStrip() {
    if (this.chainNames.length === 0) {
      Row({ space: 8 }) {
        Text(this.tr('轻点下方节点依次串联（入口 → 出口）', 'Tap nodes below in order (Entry → Exit)'))
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
          .layoutWeight(1).maxLines(2)
        if (this.activeSelectedNode() !== null) {
          Button(this.tr('+ 当前节点', '+ Current'), { type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL })
            .height(32).padding({ left: 10, right: 10 }).borderRadius(16)
            .responseRegion({ x: 0, y: -6, width: '100%', height: 44 })
            .fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
            .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => { this.addCurrentSelectedNode(); })
        }
      }
      .width('100%').padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .backgroundColor(this.palette.block).borderRadius(Radius.M)
      .alignItems(VerticalAlign.Center)
    } else {
      List({ space: 6 }) {
        ForEach(this.chainNames, (nodeName: string, index: number) => {
          ListItem() {
            Row({ space: 6 }) {
              this.hopChip(nodeName, index)
              if (index < this.chainNames.length - 1) {
                SymbolGlyph($r('sys.symbol.arrow_right'))
                  .fontSize(12).fontColor([this.palette.primary])
              }
            }.alignItems(VerticalAlign.Center)
          }
        }, (nodeName: string, index: number): string => `${index}_${nodeName}_${this.chainNames.length}_${this.selectedHopIndex}`)
        if (this.chainNames.length === 1) {
          ListItem() {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.arrow_right'))
                .fontSize(12).fontColor([this.palette.primary])
              Text(this.tr('+ 选出口', '+ Pick exit'))
                .fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
                .fontColor(this.palette.primaryText)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .backgroundColor(this.palette.primarySoft)
                .borderRadius(16)
            }.alignItems(VerticalAlign.Center)
          }
        }
      }
      .listDirection(Axis.Horizontal)
      .alignListItem(ListItemAlign.Center)
      .scrollBar(BarState.Off)
      .contentStartOffset(14)
      .contentEndOffset(14)
      .width('100%')
      .height(42)
    }
  }

  @Builder
  selectedHopBar() {
    if (this.selectedHopIndex >= 0 && this.selectedHopIndex < this.chainNames.length && this.chainNames.length >= 2) {
      Row({ space: 8 }) {
        Column({ space: 1 }) {
          Text(`${this.hopRoleText(this.selectedHopIndex)} · ${this.chainNames[this.selectedHopIndex]}`)
            .fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium).fontColor(this.palette.onSurface)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.nodeMeta(this.chainNames[this.selectedHopIndex]).length > 0) {
            Text(this.nodeMeta(this.chainNames[this.selectedHopIndex]))
              .fontSize(TypeScale.MICRO).fontColor(this.palette.onSurfaceVariant)
              .fontFeature('"tnum" on').maxLines(1)
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)

        Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
          SymbolGlyph($r('sys.symbol.chevron_left')).fontSize(14)
            .fontColor([this.selectedHopIndex > 0 ? this.palette.onSurface : this.palette.tertiaryInk])
        }
        .width(34).height(34).padding(0)
        .responseRegion({ x: -5, y: -5, width: 44, height: 44 })
        .backgroundColor(this.palette.card)
        .border({ width: 0.5, color: this.palette.cardBorder })
        .enabled(this.selectedHopIndex > 0)
        .accessibilityText(this.tr('前移一位', 'Move earlier'))
        .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
        .onClick((): void => { this.moveHop(this.selectedHopIndex, -1); })

        Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
          SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(14)
            .fontColor([this.selectedHopIndex < this.chainNames.length - 1 ? this.palette.onSurface : this.palette.tertiaryInk])
        }
        .width(34).height(34).padding(0)
        .responseRegion({ x: -5, y: -5, width: 44, height: 44 })
        .backgroundColor(this.palette.card)
        .border({ width: 0.5, color: this.palette.cardBorder })
        .enabled(this.selectedHopIndex < this.chainNames.length - 1)
        .accessibilityText(this.tr('后移一位', 'Move later'))
        .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
        .onClick((): void => { this.moveHop(this.selectedHopIndex, 1); })

        Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
          SymbolGlyph($r('sys.symbol.trash')).fontSize(14).fontColor([this.palette.onErrorContainer])
        }
        .width(34).height(34).padding(0)
        .responseRegion({ x: -5, y: -5, width: 44, height: 44 })
        .backgroundColor(this.palette.errorContainer)
        .accessibilityText(this.tr('移除节点', 'Remove hop'))
        .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
        .onClick((): void => { this.removeHop(this.chainNames[this.selectedHopIndex]); })
      }
      .width('100%').padding({ left: 12, right: 10, top: 8, bottom: 8 })
      .backgroundColor(this.palette.block).borderRadius(Radius.M)
      .alignItems(VerticalAlign.Center)
      .transition(LexiMotion.panel(this.reduceMotion))
    }
  }

  build() {
    Column({ space: 10 }) {
      // Header row
      Row({ space: 8 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.link')).fontSize(14)
            .fontColor([this.isConnected() ? this.palette.onOkContainer : this.palette.primaryText])
        }
        .width(28).height(28).borderRadius(9)
        .backgroundColor(this.isConnected() ? this.palette.okContainer : this.palette.primarySoft)
        .accessibilityLevel('no')

        Text(this.tr('链式代理', 'Proxy chain'))
          .fontSize(TypeScale.BODY).fontWeight(FontWeight.Bold)
          .letterSpacing(TypeScale.TRACKING_HEADING)
          .fontColor(this.palette.onSurface)

        if (this.statusBadgeText().length > 0) {
          Text(this.statusBadgeText())
            .fontSize(TypeScale.MICRO).fontWeight(FontWeight.Medium)
            .fontColor(this.statusBadgeInk())
            .padding({ left: 7, right: 7, top: 3, bottom: 3 })
            .backgroundColor(this.statusBadgeBg())
            .borderRadius(Radius.S)
            .fontFeature('"tnum" on')
        }

        Blank()

        if (this.chainNames.length >= 2) {
          Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
            SymbolGlyph($r('sys.symbol.arrow_left_arrow_right')).fontSize(14)
              .fontColor([this.palette.onSurfaceVariant])
          }
          .width(34).height(34).padding(0)
          .responseRegion({ x: -5, y: -5, width: 44, height: 44 })
          .backgroundColor(this.palette.block)
          .accessibilityText(this.tr('反转节点顺序', 'Reverse hop order'))
          .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
          .onClick((): void => { this.reverseHops(); })
        }

        Button(this.tr('方案', 'Plans'), { type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL })
          .height(34).padding({ left: 11, right: 11 }).borderRadius(17)
          .responseRegion({ x: 0, y: -5, width: '100%', height: 44 })
          .fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
          .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
          .enabled(this.currentProfile() !== null && !this.isConnecting())
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => {
            this.showMoreMenu = false;
            this.showGroupPicker = false;
            this.activeSheet = 'plans';
            this.sheetOpen = true;
          })

        Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
          SymbolGlyph($r('sys.symbol.dot_grid_2x2')).fontSize(14)
            .fontColor([this.showMoreMenu ? this.palette.primaryText : this.palette.onSurfaceVariant])
        }
        .width(34).height(34).padding(0)
        .responseRegion({ x: -5, y: -5, width: 44, height: 44 })
        .backgroundColor(this.showMoreMenu ? this.palette.primarySoft : this.palette.block)
        .accessibilitySelected(this.showMoreMenu)
        .accessibilityText(this.tr('更多选项', 'More options'))
        .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
        .bindPopup(this.showMoreMenu, this.popoverOptions(
          (): void => { this.moreMenuContent(); },
          Placement.BottomRight,
          196,
          (): void => { this.showMoreMenu = false; }
        ))
        .onClick((): void => {
          this.showGroupPicker = false;
          this.showMoreMenu = !this.showMoreMenu;
        })

        Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
          SymbolGlyph($r('sys.symbol.xmark')).fontSize(13)
            .fontColor([this.palette.onSurfaceVariant])
        }
        .width(34).height(34).padding(0)
        .responseRegion({ x: -5, y: -5, width: 44, height: 44 })
        .backgroundColor(this.palette.block)
        .accessibilityText(this.tr('收起链式编排', 'Close chain composer'))
        .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
        .onClick((): void => {
          this.showMoreMenu = false;
          this.showGroupPicker = false;
          this.onCloseComposer();
        })
      }
      .width('100%').padding({ left: 14, right: 14 }).alignItems(VerticalAlign.Center)

      // Signature visual route strip
      if (this.chainNames.length === 0) {
        Column() {
          this.routeStrip()
        }.width('100%').padding({ left: 14, right: 14 })
      } else {
        this.routeStrip()
      }

      // Optional selected-hop reorder bar
      if (this.selectedHopIndex >= 0 && this.selectedHopIndex < this.chainNames.length && this.chainNames.length >= 2) {
        Column() {
          this.selectedHopBar()
        }.width('100%').padding({ left: 14, right: 14 })
      }

      // Compact mode + connect footer
      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center, justifyContent: FlexAlign.SpaceBetween,
        space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
        Row({ space: 8 }) {
          this.modeSwitch()

          if (this.visualMode === 'rule' && this.groups().length > 1 && this.targetGroupName().length > 0) {
            Row({ space: 4 }) {
              Text(this.targetGroupName())
                .fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
                .fontColor(this.showGroupPicker ? this.palette.primaryText : this.palette.onSurfaceVariant)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: 112 })
              SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(10)
                .fontColor([this.showGroupPicker ? this.palette.primaryText : this.palette.tertiaryInk])
            }
            .height(34).padding({ left: 10, right: 9 }).borderRadius(17)
            .responseRegion({ x: 0, y: -5, width: '100%', height: 44 })
            .backgroundColor(this.showGroupPicker ? this.palette.primarySoft : this.palette.block)
            .enabled(!this.store.routeBusy)
            .accessibilitySelected(this.showGroupPicker)
            .transition(LexiMotion.panel(this.reduceMotion))
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .bindPopup(this.showGroupPicker, this.popoverOptions(
              (): void => { this.groupPickerContent(); },
              Placement.BottomLeft,
              204,
              (): void => { this.showGroupPicker = false; }
            ))
            .onClick((): void => {
              this.showMoreMenu = false;
              this.showGroupPicker = !this.showGroupPicker;
            })
          }
        }.alignItems(VerticalAlign.Center)

        Button(this.primaryLabel(), { type: ButtonType.Normal })
          .id('chain-connect')
          .height(36).constraintSize({ minWidth: 74 })
          .responseRegion({ x: 0, y: -4, width: '100%', height: 44 })
          .padding({ left: 16, right: 16 }).borderRadius(18)
          .fontSize(TypeScale.SUB).fontWeight(FontWeight.Bold)
          .fontColor(!this.canSubmitPrimary()
            ? this.palette.tertiaryInk
            : (this.isDraftApplied() ? this.palette.onErrorContainer : this.palette.onPrimary))
          .backgroundColor(!this.canSubmitPrimary()
            ? this.palette.block
            : (this.isDraftApplied() ? this.palette.errorContainer : this.palette.primary))
          .border({
            width: !this.canSubmitPrimary() ? 0.5 : 0,
            color: !this.canSubmitPrimary() ? this.palette.cardBorder : Color.Transparent
          })
          .enabled(this.canSubmitPrimary())
          .animation(LexiMotion.selection(this.reduceMotion))
          .clickEffect(LexiMotion.press(this.reduceMotion || !this.canSubmitPrimary()))
          .onClick((): void => { this.handleConnectOrDisconnect(); })
      }
      .width('100%').padding({ left: 14, right: 14 })

      // Inline feedback or warning (progressive disclosure)
      if (this.activeFeedback().length > 0) {
        Text(this.activeFeedback())
          .fontSize(TypeScale.CAPTION)
          .fontColor(this.activeFeedbackIsError() ? this.palette.error : this.palette.onSurfaceVariant)
          .width('100%').padding({ left: 14, right: 14 })
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .width('100%')
    .padding({ top: 12, bottom: 12 })
    .backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
    .clip(true)
    .bindSheet($$this.sheetOpen, this.sheetContent, PresentationStyle.windowSheet(
      this.getUIContext(), this.palette, this.windowWidthVp, 'large', {
        onWillDismiss: (action: DismissSheetAction): void => {
          if (this.activeSheet === 'plans' && this.plansBack) {
            this.plansBack();
          } else {
            action.dismiss();
          }
        },
        onDisappear: (): void => {
          if (this.activeSheet === 'plans') {
            this.plansBack = null;
          } else {
            this.closePreview();
          }
          this.sheetOpen = false;
        }
      }
    ))
  }
}
