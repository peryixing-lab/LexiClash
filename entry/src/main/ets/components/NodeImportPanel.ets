import { ImmersiveTitleStyle } from '../common/ImmersiveTitleStyle';
import { LexiMotion } from '../common/LexiMotion';
import { LengthMetrics } from '@kit.ArkUI';
import { DetailSegment, SheetAction } from './DetailChrome';
import { PresentationStyle } from '../common/PresentationStyle';
// NodeImportPanel.ets — Shared URI batch & manual single-node importer (aligned with clash-verge-rev ProxiesEditorViewer)

import { NodeDestination, NodeImportPlan, NodeImports } from '../core/NodeImports';
import { NodeInsertPosition } from '../core/NodeEdits';
import { NodeImportReview } from './NodeImportReview';
import { NodeGroupPicker } from './NodeGroupPicker';
import { readPastedText } from '../common/ClipboardPaste';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { Radius, TypeScale } from '../common/DesignTokens';
import {
  ClashProxyEntry,
  ClashUriParser,
  ManualProxyNodeForm
} from '../core/ClashUriParser';

@Component
export struct NodeImportPanel {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = true;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop singleButtonMode: boolean = false;
  @Prop primaryActionLabel: string = '导入并创建配置';
  @Prop english: boolean = false;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  @StorageProp('lexiFontScale') fontScale: number = 1;
  @State private fieldWidth: number = 0;
  destination: () => NodeDestination | null = (): NodeDestination | null => null;
  onImportEntries: (entries: ClashProxyEntry[], position: NodeInsertPosition, group: string) => Promise<string> =
    async (_entries: ClashProxyEntry[], _position: NodeInsertPosition): Promise<string> => 'No destination';

  @State private showReview: boolean = false;
  @State private targetGroup: string = '';
  @State private targetOptions: string[] = [];
  private openedDestination: NodeDestination | null = null;
  @State private busy: boolean = false;
  private generation: number = 0;
  private review: NodeImportPlan | null = null;
  private insertPosition: NodeInsertPosition = 'append';

  @State inputMode: 'uri' | 'manual' = 'uri';
  @State uriBatchText: string = '';
  @State manualProto: string = 'socks5';
  @State manualName: string = '';
  @State manualServer: string = '';
  @State manualPort: string = '1080';
  @State manualUsername: string = '';
  @State manualPassword: string = '';
  @State manualUuid: string = '';
  @State manualCipher: string = 'aes-256-gcm';
  @State manualSni: string = '';
  @State manualNetwork: string = 'tcp';
  @State manualWsHost: string = '';
  @State manualWsPath: string = '';
  @State manualFlow: string = '';
  @State manualPublicKey: string = '';
  @State manualShortId: string = '';
  @State manualTls: boolean = false;
  @State manualSkipCertVerify: boolean = false;
  @State manualUdp: boolean = true;
  @State feedbackText: string = '';
  @State feedbackIsError: boolean = false;

  private readonly protocolScroller: Scroller = new Scroller();
  private readonly protocols: string[] = [
    'socks5', 'http', 'ss', 'trojan', 'vmess', 'vless', 'hysteria2', 'tuic', 'anytls'
  ];

  aboutToAppear(): void {
    if (!this.singleButtonMode) {
      this.openedDestination = this.destination();
      this.targetOptions = this.openedDestination?.groups ?? [];
    }
  }

  private selectProtocol(proto: string): void {
    this.manualProto = proto;
    this.feedbackText = '';
    if (proto === 'socks5') {
      this.manualPort = '1080';
      this.manualTls = false;
    } else if (proto === 'http') {
      this.manualPort = '8080';
      this.manualTls = false;
    } else {
      this.manualPort = '443';
      this.manualTls = proto === 'vless' || proto === 'trojan' || proto === 'hysteria2' || proto === 'tuic' || proto === 'anytls';
    }
  }

  private async pasteFromClipboard(result: PasteButtonOnClickResult): Promise<void> {
    try {
      const text: string = await readPastedText(result);
      if (text.length > 0) {
        this.uriBatchText = text;
        this.feedbackText = '';
      } else {
        this.feedbackIsError = true;
        this.feedbackText = this.english ? 'No text in clipboard.' : '剪贴板中没有文本内容';
      }
    } catch (_err) {
      this.feedbackIsError = true;
      this.feedbackText = this.english ? 'Unable to read clipboard. Paste into the input.' : '读取剪贴板失败，请直接粘贴输入';
    }
  }

  private async handleImport(position: NodeInsertPosition): Promise<void> {
    if (this.busy || this.showReview) { return; }
    this.feedbackText = '';
    this.feedbackIsError = false;
    const stamp: number = ++this.generation;
    this.busy = true;
    try {
      const target: NodeDestination | null = this.openedDestination ?? this.destination();
      if (!target) { throw new Error(this.english ? 'Open the profile again.' : '请重新打开配置。'); }
      if (!target.current()) { throw new Error(this.stale()); }
      let plan: NodeImportPlan;
      if (this.inputMode === 'uri') {
        if (!this.uriBatchText.trim()) {
          throw new Error(this.english ? 'Paste one or more node links.' : '请先输入节点 URI 或 Base64 编码的配置内容。');
        }
        plan = await NodeImports.review(this.uriBatchText, target, this.targetGroup);
      } else {
        plan = NodeImports.manual(this.manualEntry(), target, this.targetGroup);
      }
      if (stamp !== this.generation) { return; }
      if (!plan.current()) { throw new Error(this.stale()); }
      if (!plan.rows.length) {
        throw new Error(this.english ? 'No valid node links found.' : '未解析出有效节点，请检查链接格式。');
      }
      this.review = plan;
      this.insertPosition = position;
      if (plan.rows.length > 1 || plan.renamed || plan.rejected.length) {
        this.showReview = true;
      } else {
        const error: string = await this.submit(plan, [0]);
        this.review = null;
        if (error) { throw new Error(error); }
      }
    } catch (error) {
      if (stamp === this.generation) {
        this.feedbackIsError = true;
        this.feedbackText = (error as Error).message || this.failed();
      }
    } finally {
      if (stamp === this.generation) { this.busy = false; }
    }
  }

  private stale(): string {
    return this.english ? 'Destination changed. Close this preview and try again.' : '导入目标已变更，请关闭预览后重试。';
  }

  private failed(): string {
    return this.english ? 'Import failed. Check the input and try again.' : '导入失败，请检查输入后重试。';
  }

  private async submit(plan: NodeImportPlan, indices: number[]): Promise<string> {
    const entries: ClashProxyEntry[] = plan.selected(indices);
    if (!entries.length) { return this.stale(); }
    const stamp: number = this.generation;
    this.busy = true;
    try {
      const error: string = await this.onImportEntries(entries, this.insertPosition, plan.group);
      if (error || stamp !== this.generation) { return error; }
      this.showReview = false;
      this.uriBatchText = '';
      this.manualName = '';
      this.manualServer = '';
      this.manualUsername = '';
      this.manualPassword = '';
      this.manualUuid = '';
      this.manualPublicKey = '';
      this.manualShortId = '';
      return '';
    } catch (_error) {
      return this.failed();
    } finally {
      if (stamp === this.generation) { this.busy = false; }
    }
  }

  aboutToDisappear(): void {
    this.generation++;
    this.review = null;
    this.openedDestination = null;
    this.showReview = false;
    this.busy = false;
  }

  @Builder
  reviewPanel() {
    NodeImportReview({
      palette: this.palette, english: this.english, plan: this.review,
      actionLabel: this.singleButtonMode ? (this.english ? 'Create profile' : '创建配置') :
        (this.insertPosition === 'prepend' ? (this.english ? 'Prepend' : '前置导入') : (this.english ? 'Append' : '后置导入')),
      onCancel: (): void => { this.showReview = false; },
      onApply: async (indices: number[]): Promise<string> => {
        if (!this.review || this.busy) { return this.stale(); }
        return this.submit(this.review, indices);
      }
    })
  }

  private manualEntry(): ClashProxyEntry {
    const text: string = this.manualPort.trim();
    const parsedPort: number = Number(text);
    if (!/^[0-9]{1,5}$/.test(text) || !Number.isInteger(parsedPort) || parsedPort < 1 || parsedPort > 65535) {
      throw new Error(this.english ? 'Enter a port between 1 and 65535.' : '请输入 1 到 65535 之间的有效端口号。');
    }
    const form: ManualProxyNodeForm = {
      protocol: this.manualProto,
      name: this.manualName,
      server: this.manualServer,
      port: parsedPort,
      username: this.manualUsername,
      password: this.manualPassword,
      uuid: this.manualUuid,
      cipher: this.manualCipher,
      sni: this.manualSni,
      tls: this.manualTls,
      skipCertVerify: this.manualSkipCertVerify,
      udp: this.manualUdp,
      network: this.manualNetwork,
      wsHost: this.manualWsHost,
      wsPath: this.manualWsPath,
      flow: this.manualFlow,
      clientFingerprint: '',
      publicKey: this.manualPublicKey,
      shortId: this.manualShortId,
      obfs: '',
      obfsPassword: '',
      privateKey: '',
      peerPublicKey: '',
      localIp: ''
    };
    return ClashUriParser.buildEntryFromManualForm(form);
  }

  private usesUsernameField(): boolean {
    return this.manualProto === 'socks5' || this.manualProto === 'http';
  }

  private usesUuidField(): boolean {
    return this.manualProto === 'vmess' || this.manualProto === 'vless' || this.manualProto === 'tuic';
  }

  private usesPasswordField(): boolean {
    return this.manualProto === 'socks5' || this.manualProto === 'http' || this.manualProto === 'ss' ||
      this.manualProto === 'trojan' || this.manualProto === 'hysteria2' || this.manualProto === 'tuic' ||
      this.manualProto === 'anytls';
  }

  @Builder
  field(key: string, label: string, value: () => string, type: InputType, change: (text: string) => void) {
    Column({ space: 5 }) {
      Text(label).fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
      // The protocol can update the default port while this field stays mounted.
      TextInput({ text: value() })
        .id('node-import-' + key).height(46).width('100%').type(type)
        .fontSize(TypeScale.BODY).fontColor(this.palette.onSurface).accessibilityText(label)
        .backgroundColor(this.palette.block).borderRadius(Radius.M)
        .onChange((text: string): void => { change(text); })
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  private twoColumns(): boolean {
    return this.fieldWidth >= 450 * Math.max(1, this.fontScale);
  }

  @Builder
  option(label: string, value: () => boolean, change: (on: boolean) => void) {
    Row({ space: 8 }) {
      Text(label).fontSize(TypeScale.BODY).fontColor(this.palette.onSurface).layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: value() }).selectedColor(this.palette.primary)
        .systemMaterial(ImmersiveTitleStyle.controlMaterial(this.liquidGlassEnabled))
        .accessibilityText(label).onChange((on: boolean): void => { change(on); })
    }.width('100%').constraintSize({ minHeight: 44 })
  }

  @Builder
  manualFields() {
    Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween,
      space: { cross: LengthMetrics.vp(12) } }) {
      Column() {
        this.field('name', this.english ? 'Name (optional)' : '节点名称（选填）', (): string => this.manualName, InputType.Normal,
          (v: string): void => { this.manualName = v; })
      }.width(this.twoColumns() ? '48.5%' : '100%')
      Column() {
        this.field('port', this.english ? 'Port' : '端口', (): string => this.manualPort, InputType.Number,
          (v: string): void => { this.manualPort = v; })
      }.width(this.twoColumns() ? '48.5%' : '100%')
      Column() {
        this.field('server', this.english ? 'Server name or IP (required)' : '服务器域名或 IP（必填）',
          (): string => this.manualServer, InputType.Normal, (v: string): void => { this.manualServer = v; })
      }.width('100%')
      if (this.usesUsernameField() || this.usesUuidField() || this.manualProto === 'ss') {
        Column() {
          if (this.usesUsernameField()) {
            this.field('username', this.english ? 'Username (optional)' : '用户名（选填）', (): string => this.manualUsername,
              InputType.Normal, (v: string): void => { this.manualUsername = v; })
          } else if (this.usesUuidField()) {
            this.field('uuid', this.english ? 'UUID (required)' : 'UUID（必填）', (): string => this.manualUuid, InputType.Normal,
              (v: string): void => { this.manualUuid = v; })
          } else {
            this.field('cipher', this.english ? 'Cipher' : '加密方式', (): string => this.manualCipher, InputType.Normal,
              (v: string): void => { this.manualCipher = v; })
          }
        }.width(this.twoColumns() && this.usesPasswordField() ? '48.5%' : '100%')
      }
      if (this.usesPasswordField()) {
        Column() {
          this.field('password', this.english ? 'Password' : '密码', (): string => this.manualPassword, InputType.Password,
            (v: string): void => { this.manualPassword = v; })
        }.width(this.twoColumns() && (this.usesUsernameField() || this.usesUuidField() ||
          this.manualProto === 'ss') ? '48.5%' : '100%')
      }
      if (this.manualProto === 'vless') {
        Column() {
          this.field('public-key', this.english ? 'Reality public key (optional)' : 'Reality 公钥（选填）',
            (): string => this.manualPublicKey, InputType.Normal, (v: string): void => { this.manualPublicKey = v; })
        }.width(this.twoColumns() ? '62%' : '100%')
        Column() {
          this.field('short-id', 'ShortId', (): string => this.manualShortId, InputType.Normal,
            (v: string): void => { this.manualShortId = v; })
        }.width(this.twoColumns() ? '35%' : '100%')
      }
      if (this.manualProto === 'trojan' || this.manualProto === 'vmess' || this.manualProto === 'vless' ||
        this.manualProto === 'hysteria2' || this.manualProto === 'tuic' || this.manualProto === 'anytls') {
        Column() {
          this.field('sni', this.english ? 'SNI / Server name (optional)' : 'SNI / 服务器名称（选填）', (): string => this.manualSni,
            InputType.Normal, (v: string): void => { this.manualSni = v; })
        }.width('100%')
      }
    }.width('100%').onAreaChange((_old: Area, area: Area): void => { this.fieldWidth = Number(area.width); })
    Column() {
      this.option('TLS', (): boolean => this.manualTls, (value: boolean): void => { this.manualTls = value; })
      this.option(this.english ? 'Skip certificate check' : '跳过证书验证', (): boolean => this.manualSkipCertVerify,
        (value: boolean): void => { this.manualSkipCertVerify = value; })
      this.option('UDP', (): boolean => this.manualUdp, (value: boolean): void => { this.manualUdp = value; })
    }.width('100%')
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 4 }) {
        DetailSegment({
          palette: this.palette, textLabel: 'URI / Base64', selected: this.inputMode === 'uri',
          onSelect: (): void => { this.inputMode = 'uri'; this.feedbackText = ''; }
        }).layoutWeight(1)
        DetailSegment({
          palette: this.palette, textLabel: this.english ? 'Manual' : '手动填写', selected: this.inputMode === 'manual',
          onSelect: (): void => { this.inputMode = 'manual'; this.feedbackText = ''; }
        }).layoutWeight(1)
      }.width('100%').padding(4).backgroundColor(this.palette.block).borderRadius(Radius.M)

      if (this.inputMode === 'uri') {
        Row({ space: 8 }) {
          Text(this.english ? 'One node link per line' : '每行一条节点链接')
            .fontSize(TypeScale.CAPTION)
            .fontColor(this.palette.onSurfaceVariant)
            .layoutWeight(1)

          PasteButton({
            icon: PasteIconStyle.LINES,
            text: PasteDescription.PASTE,
            buttonType: ButtonType.Capsule
          })
            .fontSize(TypeScale.SUB).height(44)
            .fontColor(this.palette.onPrimary)
            .iconColor(this.palette.onPrimary)
            .backgroundColor(this.palette.primary)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .onClick((_event: ClickEvent, result: PasteButtonOnClickResult): void => {
              if (result === PasteButtonOnClickResult.SUCCESS) {
                this.pasteFromClipboard(result);
              } else {
                this.feedbackIsError = true;
                this.feedbackText = this.english ? 'Press and hold the input to paste.' : '剪贴板临时授权未通过，请直接长按输入框粘贴';
              }
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        TextArea({
          placeholder: this.english ? 'Paste links or a Base64 list' : '输入 URI 或 Base64 列表',
          text: this.uriBatchText
        })
          .id('node-import-links').height(122).accessibilityText(this.english ? 'Node links' : '节点链接')
          .width('100%')
          .fontSize(TypeScale.SUB)
          .fontFamily('monospace')
          .fontColor(this.palette.onSurface)
          .placeholderColor(this.palette.onSurfaceVariant)
          .backgroundColor(this.palette.block)
          .borderRadius(Radius.M)
          .onChange((val: string): void => {
            this.uriBatchText = val;
          })
      } else {
        List({ space: 6, scroller: this.protocolScroller, initialIndex: this.protocols.indexOf(this.manualProto) }) {
          ForEach(this.protocols, (proto: string, index: number) => {
            ListItem() {
              Button(proto.toUpperCase())
                .height(44).accessibilitySelected(this.manualProto === proto)
                .fontSize(TypeScale.SUB).maxFontScale(1.35)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.manualProto === proto ? this.palette.onPrimary : this.palette.onSurface)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .backgroundColor(this.manualProto === proto ? this.palette.primary : this.palette.block)
                .borderRadius(Radius.S)
                .animation(LexiMotion.selection(this.reduceMotion))
                .clickEffect(LexiMotion.press(this.reduceMotion))
                .onClick((): void => {
                  this.selectProtocol(proto);
                  this.protocolScroller.scrollToIndex(index, !this.reduceMotion, ScrollAlign.AUTO);
                })
            }
          }, (proto: string): string => proto)
        }
        .listDirection(Axis.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%').height(44)

        this.manualFields()
      }

      if (this.targetOptions.length > 0) {
        NodeGroupPicker({ palette: this.palette, english: this.english, groups: this.targetOptions, selection: $targetGroup })
      }
      if (this.busy && !this.showReview) {
        Row({ space: 8 }) {
          LoadingProgress().width(18).height(18).color(this.palette.primary)
          Text(this.english ? 'Processing nodes…' : '正在处理节点…')
            .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
        }.width('100%')
      }
      if (this.feedbackText.length > 0) {
        Text(this.feedbackText)
          .fontSize(TypeScale.CAPTION)
          .fontColor(this.feedbackIsError ? this.palette.error : this.palette.primaryText)
          .width('100%')
      }

      if (this.singleButtonMode) {
        SheetAction({
          palette: this.palette, role: 'primary', labelText: this.primaryActionLabel,
          onPress: (): void => { this.handleImport('append'); }
        })
      } else {
        Row({ space: 8 }) {
          SheetAction({
            palette: this.palette, role: 'tinted', labelText: this.english ? 'Prepend' : '插到开头',
            onPress: (): void => { this.handleImport('prepend'); }
          }).layoutWeight(1)
          SheetAction({
            palette: this.palette, role: 'primary', labelText: this.english ? 'Append' : '加到末尾',
            onPress: (): void => { this.handleImport('append'); }
          }).layoutWeight(1)
        }.width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .enabled(!this.busy)
    .bindSheet($$this.showReview, this.reviewPanel, PresentationStyle.windowSheet(this.getUIContext(), this.palette, this.windowWidthVp, 'large', {
      canDismiss: (): boolean => !this.busy,
      onDisappear: (): void => { this.review = null; }
    }))
  }
}
