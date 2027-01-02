import { LexiMotion } from '../common/LexiMotion';
import { DetailSegment, SheetAction } from './DetailChrome';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { Radius, TypeScale } from '../common/DesignTokens';
import {
  LexiKeepAliveMode,
  LexiSpecialScenarioActivationResult,
  LexiSpecialScenarioState
} from '../core/BackgroundKeepAlive';
import { LexiTunStack } from '../core/TunConfig';
import { AppStateStore } from '../store/AppStateStore';

@Component
export struct TunSettingsView {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop @Watch('syncSettings') revisionTick: number = 0;
  @State active: boolean = false;
  @State busy: boolean = false;
  @State connecting: boolean = false;
  @State selectedStack: LexiTunStack = 'system';
  @State mtuInput: string = '1400';
  @State mtuError: string = '';
  @State pendingChanges: boolean = false;
  @State activeSummary: string = '';
  @State english: boolean = false;
  @State feedback: string = '';
  @State kaAclGranted: boolean = false;
  @State kaModeSupported: boolean = true;
  @State kaAuthResult: number = 1;
  @State kaActive: boolean = false;
  @State kaActiveMode: LexiKeepAliveMode = 'none';
  @State kaBusy: boolean = false;
  @State showPermissionId: boolean = false;
  @State kaFeedback: string = '';
  @State kaFeedbackOk: boolean = false;
  private store: AppStateStore = AppStateStore.getInstance();
  private stacks: LexiTunStack[] = ['system', 'gvisor', 'mixed'];

  aboutToAppear(): void {
    this.mtuInput = `${this.store.tunMtu}`;
    this.syncSettings();
    this.refreshKeepAliveState();
  }

  syncSettings(): void {
    this.active = this.store.vpnEnabled;
    this.busy = this.store.isVpnTransitioning;
    this.connecting = this.store.coreStatus === 'connecting';
    this.selectedStack = this.store.tunStack;
    this.pendingChanges = this.store.hasPendingTunChanges() || this.store.hasPendingAppAccessChanges();
    this.english = this.store.localeLang === 'en_US';
    const applied = this.store.getActiveTunSettings();
    this.activeSummary = `${applied.stack} · MTU ${applied.mtu}`;
    this.refreshKeepAliveState();
  }

  private refreshKeepAliveState(): void {
    this.store.inspectSpecialScenarioKeepAliveAsync().then((st: LexiSpecialScenarioState): void => {
      this.kaAclGranted = st.aclGranted;
      this.kaModeSupported = st.modeSupported;
      this.kaAuthResult = st.authResult;
      this.kaActive = st.active;
      this.kaActiveMode = st.activeMode;
    }).catch((): void => {});
  }

  private keepAliveBadgeLabel(): string {
    if (this.kaActive && this.kaActiveMode === 'specialScenario') {
      return this.text('已激活 · 特殊场景', 'Active · Special');
    }
    if (this.kaAclGranted && (this.kaAuthResult === 3 || this.kaAuthResult === 4)) {
      if (this.kaActive) {
        return this.text('已授权 · 可升级', 'Authorized · Ready to Upgrade');
      }
      return this.text('已授权就绪', 'Authorized & Ready');
    }
    if (!this.kaAclGranted) {
      return this.text('未检出 ACL', 'No ACL');
    }
    if (this.kaAuthResult === 2) {
      return this.text('已被拒绝', 'Denied');
    }
    return this.text('待激活授权', 'Pending Auth');
  }

  private keepAliveAuthorizedOrActive(): boolean {
    return (this.kaActive && this.kaActiveMode === 'specialScenario') ||
      (this.kaAclGranted && (this.kaAuthResult === 3 || this.kaAuthResult === 4));
  }

  private keepAliveDetailText(): string {
    const aclText: string = this.kaAclGranted
      ? this.text('ACL 签名：已授权', 'ACL: Granted')
      : this.text('ACL 签名：未授权', 'ACL: Missing');
    let authText: string = this.text('系统授权：待确认', 'User Auth: Not Determined');
    if (this.kaAuthResult === 4) {
      authText = this.text('系统授权：始终允许', 'User Auth: Always Allowed');
    } else if (this.kaAuthResult === 3) {
      authText = this.text('系统授权：本次允许', 'User Auth: Allowed Once');
    } else if (this.kaAuthResult === 2) {
      authText = this.text('系统授权：已拒绝（需在系统设置开启）', 'User Auth: Denied (Enable in Settings)');
    } else if (this.kaAuthResult === 0) {
      authText = this.text('系统授权：当前设备不支持', 'User Auth: Unsupported');
    }
    let modeText: string = this.text('当前任务：未运行', 'Current Task: Idle');
    if (this.kaActive) {
      if (this.kaActiveMode === 'specialScenario') {
        modeText = this.text('当前任务：特殊场景长时保活 (specialScenario)', 'Current Task: specialScenario');
      } else if (this.kaActiveMode === 'taskKeeping') {
        modeText = this.text('当前任务：计算任务保活 (taskKeeping)', 'Current Task: taskKeeping');
      } else if (this.kaActiveMode === 'dataTransfer') {
        modeText = this.text('当前任务：实况窗流量保活 (dataTransfer 降级)', 'Current Task: dataTransfer fallback');
      }
    }
    return `${aclText} · ${authText}\n${modeText}`;
  }

  private keepAliveButtonLabel(): string {
    if (this.kaBusy) {
      return this.text('正在申请激活…', 'Activating…');
    }
    if (this.kaActive && this.kaActiveMode === 'specialScenario') {
      return this.text('重新核验保活状态', 'Re-verify Keep-Alive');
    }
    if (this.kaActive && this.kaActiveMode !== 'specialScenario') {
      return this.text('授权并切换为特殊场景保活', 'Authorize & Upgrade to Special Keep-Alive');
    }
    return this.text('授权并激活特殊场景保活', 'Authorize & Activate Special Keep-Alive');
  }

  private async handleActivateSpecialScenario(): Promise<void> {
    if (this.kaBusy) {
      return;
    }
    this.kaBusy = true;
    this.kaFeedback = '';
    try {
      const res: LexiSpecialScenarioActivationResult = await this.store.activateSpecialScenarioKeepAliveAsync();
      this.kaFeedbackOk = res.ok;
      this.kaFeedback = this.english ? res.messageEn : res.messageZh;
    } catch (err) {
      this.kaFeedbackOk = false;
      this.kaFeedback = err instanceof Error ? err.message : String(err);
    } finally {
      this.kaBusy = false;
      this.refreshKeepAliveState();
    }
  }

  private async handleOpenSystemSettings(): Promise<void> {
    const opened: boolean = await this.store.openKeepAliveSystemSettingsAsync();
    if (!opened) {
      this.kaFeedbackOk = false;
      this.kaFeedback = this.text('无法自动拉起系统设置，请手动前往「设置 > 应用和元服务 > 跃萤」开启后台运行',
        'Could not open System Settings automatically. Go to Settings > Apps > Yueying to enable background running.');
    }
  }

  private text(zh: string, en: string): string {
    return this.english ? en : zh;
  }

  private statusText(): string {
    if (this.busy) {
      return this.connecting ? this.text('正在启动 TUN…', 'Starting TUN…') : this.text('正在关闭 TUN…', 'Stopping TUN…');
    }
    return this.active ? this.text('系统 VPN 已连接 · TUN 已启用', 'System VPN connected · TUN active')
      : this.text('系统 VPN 未连接', 'System VPN disconnected');
  }

  private changeMtu(input: string): void {
    this.mtuInput = input;
    if (!/^\d{4}$/.test(input.trim())) {
      this.mtuError = this.text('请输入 1280–9000 之间的整数', 'Enter an integer between 1280 and 9000');
      return;
    }
    this.mtuError = this.store.setTunSettings(this.store.tunStack, Number(input.trim()));
    this.feedback = '';
    this.syncSettings();
  }

  private async applySettings(): Promise<void> {
    this.feedback = '';
    const operation: Promise<boolean> = this.store.applyTunSettingsAsync();
    this.syncSettings();
    const ok: boolean = await operation;
    this.feedback = ok ? (this.active ? this.text('TUN 设置已应用', 'TUN settings applied')
      : this.text('设置已保存，下次连接 VPN 时生效', 'Saved. Changes apply the next time you connect.')) : this.store.lastOperationError;
    this.syncSettings();
  }

  build() {
    Column({ space: 12 }) {
      Column({ space: 8 }) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.shield_checkered')).fontSize(20)
            .fontColor([this.active ? this.palette.ok : this.palette.onSurfaceVariant])
          Text(this.statusText()).fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold)
            .fontColor(this.active ? this.palette.ok : this.palette.onSurface).layoutWeight(1)
        }.width('100%')
        if (this.active) {
          Text(this.activeSummary).fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
        }
        Text(this.text('从仪表盘连接 VPN 后，TUN 会自动处理 TCP、UDP 和 DNS 流量。可在「分应用代理」选择接入的应用。',
          'Connect from the dashboard to route TCP, UDP and DNS through TUN. Choose which apps use the VPN in App routing.'))
          .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
      }.alignItems(HorizontalAlign.Start).width('100%').padding(16)
      .backgroundColor(this.palette.card).borderRadius(Radius.XL)

      Column({ space: 12 }) {
        Text(this.text('TUN 协议栈', 'TUN stack'))
          .fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface)
        Row({ space: 2 }) {
          ForEach(this.stacks, (stack: LexiTunStack) => {
            DetailSegment({
              palette: this.palette, textLabel: stack === 'gvisor' ? 'gVisor' : (stack === 'system' ? 'System' : 'Mixed'),
              selected: this.selectedStack === stack, onSelect: (): void => {
                this.feedback = this.store.setTunSettings(stack, this.store.tunMtu);
                this.syncSettings();
              }
            }).layoutWeight(1).enabled(!this.busy)
          }, (stack: LexiTunStack): string => stack)
        }.width('100%').padding(4).backgroundColor(this.palette.block).borderRadius(Radius.M)
        Text(this.text('默认使用 System。修改协议栈后，需要重新创建 TUN 连接。',
          'System is the default. Changing the stack requires recreating the TUN connection.'))
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
        Row({ space: 12 }) {
          Text('MTU').fontSize(TypeScale.BODY).fontColor(this.palette.onSurface).layoutWeight(1)
          TextInput({ text: this.mtuInput, placeholder: '1400' })
            .id('tun-mtu-input').width(116).height(46).borderRadius(Radius.M)
            .accessibilityText('MTU').type(InputType.Number).maxLength(4)
            .fontColor(this.palette.onSurface).backgroundColor(this.palette.block).enabled(!this.busy)
            .onChange((input: string): void => { this.changeMtu(input); })
        }.width('100%')
        Text(this.text('范围 1280–9000，默认 1400。系统虚拟网卡与内核使用相同 MTU。',
          'The range is 1280–9000 with a default of 1400. The system interface and stack use the same MTU.'))
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
        if (this.mtuError.length > 0) {
          Text(this.mtuError).fontSize(TypeScale.CAPTION).fontColor(this.palette.error)
        }
        Button(this.text('恢复默认设置', 'Restore defaults'))
          .height(44).width('100%').borderRadius(Radius.M)
          .fontSize(TypeScale.SUB).fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
          .enabled(!this.busy)
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => {
            this.feedback = this.store.setTunSettings('system', 1400);
            this.mtuInput = '1400'; this.mtuError = '';
            this.syncSettings();
          })
      }.alignItems(HorizontalAlign.Start).width('100%').padding(16)
      .backgroundColor(this.palette.card).borderRadius(Radius.XL)

      Text(this.active ? (this.pendingChanges
        ? this.text('存在待应用的设置。应用时会短暂断开并重连，保留当前节点和代理链。',
          'Changes are pending. Applying briefly reconnects the VPN and preserves the selected proxies and chain.')
        : this.text('当前 TUN 正在使用这些设置', 'The active TUN uses these settings.'))
        : this.text('设置自动保存，下次连接 VPN 时生效', 'Changes are saved automatically and apply the next time you connect.'))
        .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).width('100%')
      Button(this.active ? this.text('应用并重连 TUN', 'Apply and reconnect TUN') : this.text('立即保存', 'Save now'))
        .id('tun-apply-button').height(46).width('100%').borderRadius(Radius.L)
        .fontColor(this.palette.onPrimary).backgroundColor(this.palette.primary)
        .enabled(!this.busy && this.mtuError.length === 0 && (!this.active || this.pendingChanges))
        .clickEffect(LexiMotion.press(this.reduceMotion))
        .onClick((): void => { this.applySettings(); })
      if (this.feedback.length > 0) {
        Text(this.feedback).fontSize(TypeScale.SUB).fontColor(this.palette.onSurface).width('100%')
      }

      Column({ space: 10 }) {
        Text(this.text('特殊场景后台保活', 'Special scenario keep-alive'))
          .fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface)
        Text(this.keepAliveBadgeLabel())
          .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
          .fontColor(this.keepAliveAuthorizedOrActive() ? this.palette.onOkContainer : this.palette.primaryText)
          .padding({ left: 9, right: 9, top: 5, bottom: 5 })
          .backgroundColor(this.keepAliveAuthorizedOrActive() ? this.palette.okContainer : this.palette.primarySoft)
          .borderRadius(Radius.S)
        Text(this.keepAliveDetailText()).width('100%')
          .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
        SheetAction({
          palette: this.palette, labelText: this.keepAliveButtonLabel(), role: 'tinted',
          available: !this.kaBusy && !this.busy, onPress: (): void => { this.handleActivateSpecialScenario(); }
        }).id('special-keepalive-activate-btn')
        SheetAction({
          palette: this.palette, labelText: this.text('系统应用设置', 'App settings'),
          onPress: (): void => { this.handleOpenSystemSettings(); }
        }).id('special-keepalive-settings-btn')
        if (this.kaFeedback.length > 0) {
          Text(this.kaFeedback).fontSize(TypeScale.SUB)
            .fontColor(this.kaFeedbackOk ? this.palette.onOkContainer : this.palette.primaryText)
            .width('100%').padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .backgroundColor(this.kaFeedbackOk ? this.palette.okContainer : this.palette.primarySoft)
            .borderRadius(Radius.M)
        }
        Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
          Row({ space: 6 }) {
            Text(this.text('权限标识', 'Permission ID')).fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
            SymbolGlyph($r('sys.symbol.chevron_down'))
              .rotate({ angle: this.showPermissionId ? 180 : 0 })
              .fontSize(13).fontColor([this.palette.onSurfaceVariant])
          }.width('100%')
        }.constraintSize({ minHeight: 44 }).width('100%').padding(0)
        .accessibilityText(this.showPermissionId ? this.text('收起权限标识', 'Hide permission ID')
          : this.text('查看权限标识', 'Show permission ID'))
        .clickEffect(LexiMotion.press(this.reduceMotion, 'row'))
        .accessibilitySelected(this.showPermissionId)
        .onClick((): void => {
          LexiMotion.disclose(this.getUIContext(), this.reduceMotion, (): void => {
            this.showPermissionId = !this.showPermissionId;
          });
        })
        if (this.showPermissionId) {
          Text('ohos.permission.KEEP_BACKGROUND_RUNNING_SPECIAL_SCENARIO')
            .fontSize(TypeScale.CAPTION).wordBreak(WordBreak.BREAK_ALL).copyOption(CopyOptions.LocalDevice)
            .fontColor(this.palette.onSurfaceVariant)
            .transition(LexiMotion.panel(this.reduceMotion))
        }
      }.alignItems(HorizontalAlign.Start).width('100%').padding(16)
      .backgroundColor(this.palette.card).borderRadius(Radius.XL)
    }.width('100%')
  }
}
