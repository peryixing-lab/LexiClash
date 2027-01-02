import { accessibility } from '@kit.AccessibilityKit';
import { LexiMotion } from '../common/LexiMotion';
import { ResponsiveLayout } from '../common/ResponsiveLayout';
import { deviceInfo } from '@kit.BasicServicesKit';
import { LengthMetrics, uiMaterial } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { acceptPrivacyPolicy } from '../entryability/PrivacyGate';
import { POLICY_BLOCKS, POLICY_DATES, POLICY_SOURCES, POLICY_TITLE, PolicyBlock } from './PrivacyPolicyText';
import { Radius, TypeScale } from '../common/DesignTokens';

@Entry
@Component
struct PrivacyConsent {
  @State busy: boolean = false;
  @State reduceMotion: boolean = false;
  @State feedback: string = '';
  @State reading: boolean = false;
  @State dialogFailed: boolean = false;
  @State viewportWidth: number = 0;
  @StorageProp('lexiFontScale') fontScale: number = 1;

  private readonly stackedTitle: boolean = deviceInfo.apiAvailable('26.0.1');
  private readonly headerInset: number = this.stackedTitle ? 82 : 18;
  private readonly privacyMaterial: uiMaterial.ImmersiveMaterial | undefined =
    deviceInfo.apiAvailable('26.0.0') && uiMaterial.isImmersiveMaterialSupported()
      ? new uiMaterial.ImmersiveMaterial({
        style: uiMaterial.ImmersiveStyle.ULTRA_THICK,
        interactive: false,
        applyShadow: true,
        lightEffect: { color: Color.White }
      }) : undefined;

  aboutToAppear(): void {
    // The main window controller attaches only after consent.
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.fontScale = context.config.fontSizeScale ?? 1;
    try {
      this.reduceMotion = accessibility.isAnimationReduceEnabledSync();
    } catch (_error) {
      this.reduceMotion = false;
    }
  }

  private stackChoices(): boolean {
    return this.fontScale > 1.18 || (this.viewportWidth > 0 && this.viewportWidth < 340);
  }

  private async showConsent(): Promise<void> {
    try {
      await this.getUIContext().getPromptAction().openCustomDialog({
        builder: (): void => { this.consentCard(); },
        alignment: DialogAlignment.Center,
        autoCancel: false,
        transition: LexiMotion.dialog(this.reduceMotion),
        cornerRadius: Radius.XXL,
        maskColor: '#66000000',
        systemMaterial: this.privacyMaterial,
        onWillDismiss: (action: DismissDialogAction): void => {
          if (action.reason === DismissReason.PRESS_BACK) { this.onBackPress(); }
        }
      });
    } catch {
      this.dialogFailed = true;
    }
  }

  private async choose(agree: boolean): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    this.feedback = '';
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      if (agree) {
        await acceptPrivacyPolicy(context);
      } else {
        await context.terminateSelf();
      }
    } catch {
      this.busy = false;
      this.feedback = agree ? '未能保存选择，请重试。' : '退出失败，请重试。';
    }
  }

  onBackPress(): boolean {
    if (this.reading) {
      this.reading = false;
      return true;
    }
    this.choose(false);
    return true;
  }

  @Builder
  decision(agree: boolean) {
    Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
      Text(agree ? '同意并继续' : '不同意并退出')
        .fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium).textAlign(TextAlign.Center)
        .fontColor(agree ? $r('app.color.widget_on_primary') : $r('sys.color.font_primary'))
    }
    .constraintSize({ minHeight: 48 }).width('100%')
    .padding({ top: 10, bottom: 10, left: 8, right: 8 }).enabled(!this.busy)
    .backgroundColor(agree ? $r('app.color.widget_primary') : $r('app.color.widget_block'))
    .border({ width: agree ? 0 : 1, radius: Radius.M, color: '#52747B86' })
    .accessibilityText(agree ? '同意并继续' : '不同意并退出')
    .clickEffect(LexiMotion.press(this.reduceMotion || this.busy))
    .onClick((): void => { this.choose(agree); })
  }

  @Builder
  consentNotice() {
    Column({ space: this.stackChoices() ? 10 : 14 }) {
      Image($r('app.media.yueying_icon'))
        .width(this.stackChoices() ? 42 : 52).height(this.stackChoices() ? 42 : 52).borderRadius(Radius.M)
        .accessibilityLevel('no')
      Text('跃萤隐私保护提示').maxFontScale(1.28).textAlign(TextAlign.Center)
        .fontSize(TypeScale.TITLE_L).fontWeight(FontWeight.Bold).fontColor($r('sys.color.font_primary'))
      Column({ space: 10 }) {
        Text('跃萤在本机保存代理配置。开启 VPN 后，应用会处理所选网络流量，代理节点、DNS 服务和目标网站可能收到你的请求。')
          .fontSize(TypeScale.BODY).lineSpacing(LengthMetrics.vp(4)).fontColor($r('sys.color.font_primary'))
        Text('请阅读以下政策，了解我们如何使用和保护你的信息。')
          .fontSize(TypeScale.BODY).lineSpacing(LengthMetrics.vp(4)).fontColor($r('sys.color.font_secondary'))
      }.width('100%').alignItems(HorizontalAlign.Start)
      Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
        Row({ space: 8 }) {
          if (!this.stackChoices()) {
            SymbolGlyph($r('sys.symbol.doc_text')).fontSize(18).fontColor([$r('sys.color.font_primary')])
          }
          Text('查看《跃萤隐私政策》').layoutWeight(1).fontSize(TypeScale.BODY).maxFontScale(1.32)
            .fontColor($r('sys.color.font_primary')).fontWeight(FontWeight.Medium)
          SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(14).fontColor([$r('sys.color.font_secondary')])
        }.width('100%')
      }
      .width('100%').constraintSize({ minHeight: 48 }).borderRadius(Radius.M)
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .backgroundColor($r('app.color.widget_primary_soft')).enabled(!this.busy)
      .accessibilityText('查看《跃萤隐私政策》')
      .clickEffect(LexiMotion.press(this.reduceMotion))
      .onClick((): void => { this.reading = true; })
      if (this.feedback) {
        Text(this.feedback).fontSize(TypeScale.SUB).fontColor($r('sys.color.font_primary'))
          .copyOption(CopyOptions.LocalDevice)
      }
    }.width('100%')
  }

  @Builder
  consentCard() {
    Column({ space: 14 }) {
      Scroll() {
        this.consentNotice()
      }.width('100%').flexShrink(1).scrollBar(BarState.Auto)
      if (this.stackChoices()) {
        Column({ space: 10 }) {
          this.decision(false)
          this.decision(true)
        }.width('100%')
      } else {
        Row({ space: 10 }) {
          Column() { this.decision(false) }.layoutWeight(1)
          Column() { this.decision(true) }.layoutWeight(1)
        }.width('100%')
      }
    }.width('100%').padding(this.stackChoices() ? 16 : 22)
  }

  private policyOptions(): SheetOptions {
    const options: SheetOptions = {
      title: { title: POLICY_TITLE },
      preferType: ResponsiveLayout.isCompact(this.viewportWidth) ? SheetType.BOTTOM : SheetType.CENTER,
      height: '86%',
      dragBar: ResponsiveLayout.isCompact(this.viewportWidth),
      showClose: true,
      enableOutsideInteractive: false,
      systemMaterial: this.privacyMaterial
    };
    if (ResponsiveLayout.isCompact(this.viewportWidth)) { options.detents = ['86%', '95%']; }
    if (deviceInfo.apiAvailable('26.0.1')) {
      options.titleBarHoverMode = SheetTitleBarHoverMode.STACK;
    }
    return options;
  }

  @Builder
  policyReader() {
    Stack({ alignContent: Alignment.Top }) {
      Scroll() {
        this.policyText()
      }
      .width('100%').height('100%').scrollBar(BarState.Auto)
      .nestedScroll({ scrollForward: NestedScrollMode.PARENT_FIRST, scrollBackward: NestedScrollMode.SELF_FIRST })

      // Fade the scrolling text only. The native sheet title and its material stay visible.
      Column()
        .width('100%').height(this.headerInset)
        .linearGradient({ angle: 180, colors: [
          [Color.Black, 0], [Color.Black, this.stackedTitle ? 0.63 : 0], [Color.Transparent, 1]
        ] })
        .blendMode(BlendMode.DST_OUT, BlendApplyType.OFFSCREEN)
        .hitTestBehavior(HitTestMode.None)
    }
    .width('100%').height('100%')
    .blendMode(BlendMode.SRC_OVER, BlendApplyType.OFFSCREEN)
  }

  @Builder
  policyText() {
    Column({ space: 12 }) {
      Text(POLICY_DATES).fontSize(TypeScale.SUB).fontColor($r('sys.color.font_secondary'))
      ForEach(POLICY_BLOCKS, (block: PolicyBlock) => {
        if (block.kind === 'heading') {
          Text(block.text).fontSize(TypeScale.TITLE_L).fontWeight(FontWeight.Bold)
            .fontColor($r('sys.color.font_primary')).margin({ top: 12 })
        } else if (block.kind === 'subheading') {
          Text(block.text).fontSize(TypeScale.TITLE).fontWeight(FontWeight.Medium)
            .fontColor($r('sys.color.font_primary')).margin({ top: 4 })
        } else {
          Text(block.text).fontSize(TypeScale.BODY).lineSpacing(LengthMetrics.vp(5))
            .fontColor($r('sys.color.font_primary')).copyOption(CopyOptions.LocalDevice)
        }
      }, (block: PolicyBlock): string => block.text)
      Divider().margin({ top: 8 })
      Text(POLICY_SOURCES).fontSize(TypeScale.SUB).lineSpacing(LengthMetrics.vp(4))
        .fontColor($r('sys.color.font_secondary')).copyOption(CopyOptions.LocalDevice)
      Button('返回确认', { buttonStyle: ButtonStyleMode.NORMAL })
        .width('100%').margin({ top: 8 }).height(48).borderRadius(Radius.M)
        .fontColor($r('sys.color.font_primary')).backgroundColor($r('app.color.widget_block'))
        .clickEffect(LexiMotion.press(this.reduceMotion))
        .onClick((): void => { this.reading = false; })
    }
    .alignItems(HorizontalAlign.Start).width('100%').padding({ left: 22, right: 22, top: this.headerInset, bottom: 28 })
  }

  build() {
    Stack() {
      if (this.dialogFailed) {
        Button('重新打开隐私确认弹窗').clickEffect(LexiMotion.press(this.reduceMotion)).onClick((): void => {
          this.dialogFailed = false;
          this.showConsent();
        })
      }
    }
    .width('100%').height('100%')
    .background($r('sys.color.background_secondary'))
    .onAreaChange((_previous: Area, current: Area): void => { this.viewportWidth = Number(current.width); })
    .onAppear((): void => { this.showConsent(); })
    .bindSheet($$this.reading, this.policyReader, this.policyOptions())
  }
}
