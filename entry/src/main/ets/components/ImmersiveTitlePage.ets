import { LexiMotion } from '../common/LexiMotion';
import { PageLayer, PageMotion } from '../common/PageMotion';
import { deviceInfo } from '@kit.BasicServicesKit';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { ImmersiveTitleStyle } from '../common/ImmersiveTitleStyle';
import { PAGE_DECOR_HEIGHT, WorkspaceLayout } from '../common/WorkspaceLayout';

@Component
export struct ImmersiveTitleHeader {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop immersiveEnabled: boolean = true;
  @Prop scrollUnderTitle: boolean = false;
  @Prop baseHeaderHeight: number = PAGE_DECOR_HEIGHT;
  @StorageProp('lexiTopInset') titleTopInset: number = 0;
  @StorageProp('lexiLeftInset') leftInset: number = 0;
  @StorageProp('lexiRightInset') rightInset: number = 0;
  @StorageProp('lexiTitleButtonWidth') titleButtonWidth: number = 0;
  @StorageProp('lexiDecorIntegrated') decorIntegrated: boolean = false;
  @BuilderParam header: () => void = this.defaultHeader;

  @Builder
  defaultHeader() {}

  private effectiveTopInset(): number {
    return WorkspaceLayout.effectiveTopInset(
      this.titleTopInset,
      this.decorIntegrated,
      this.titleButtonWidth,
      deviceInfo.deviceType
    );
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.immersiveEnabled && this.scrollUnderTitle) {
        Column()
          .width('100%')
          .height('100%')
          .linearGradient({
            angle: 180,
            colors: [
              [ImmersiveTitleStyle.scrim(this.palette), 0],
              [ImmersiveTitleStyle.scrimMid(this.palette),
                Math.min(0.72, (Math.max(24, this.baseHeaderHeight * 0.52) + this.effectiveTopInset()) /
                  Math.max(1, this.baseHeaderHeight + this.effectiveTopInset()))],
              [ImmersiveTitleStyle.scrimTransparent(this.palette), 1]
            ]
          })
          .hitTestBehavior(HitTestMode.None)
          .accessibilityLevel('no')
      }
      Row() {
        this.header()
      }
      .width('100%')
      .height('100%')
      .padding({
        top: this.effectiveTopInset(),
        left: this.leftInset,
        right: Math.max(this.titleButtonWidth, this.rightInset)
      })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.immersiveEnabled && this.scrollUnderTitle ? Color.Transparent : this.palette.page)
    .clip(false)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
  }
}

@Component
export struct ImmersiveTitlePage {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop immersiveEnabled: boolean = true;
  @Prop revisionTick: number = 0;
  @Prop scrollUnderTitle: boolean = false;
  @Prop headerHeight: number = PAGE_DECOR_HEIGHT;
  @StorageProp('lexiTopInset') titleTopInset: number = 0;
  @StorageProp('lexiTitleButtonWidth') titleButtonWidth: number = 0;
  @StorageProp('lexiDecorIntegrated') decorIntegrated: boolean = false;
  navPathStack: NavPathStack = new NavPathStack();
  @StorageProp('lexiReduceMotion') @Watch('motionChanged') reduceMotion: boolean = false;
  @StorageProp('lexiKeyboardVisible') @Watch('motionChanged') keyboardVisible: boolean = false;
  @State private rootCovered: boolean = false;
  @State private rootX: number = 0;
  @State private rootAlpha: number = 1;
  private readonly motion: PageMotion = new PageMotion();
  private paneWidth: number = 0;
  @BuilderParam header: () => void = this.defaultSlot;
  @BuilderParam bodyContent: () => void = this.defaultSlot;
  @BuilderParam navDestinationBuilder: (name: string) => void = this.defaultNavDestination;
  onNavBarVisibilityChange: (isVisible: boolean) => void = (_isVisible: boolean): void => {};

  aboutToAppear(): void {
    this.navPathStack.setInterception({
      willShow: (from: NavDestinationContext | NavBar, to: NavDestinationContext | NavBar): void => {
        this.motion.willShow(from, to);
      }
    });
    this.motion.root.cover = (covered: boolean): void => { this.rootCovered = covered; };
    this.motion.root.move = (x: number, alpha: number): void => {
      this.rootX = x;
      this.rootAlpha = alpha;
    };
  }

  aboutToDisappear(): void {
    this.motion.cancel();
    this.navPathStack.setInterception({});
    this.motion.root.detach();
  }

  private motionChanged(): void {
    if (this.reduceMotion || this.keyboardVisible) { this.motion.cancel(); }
  }

  private judgeReturn(info: GestureInfo, event: BaseGestureEvent): GestureJudgeResult {
    if (info.tag !== 'lexi-return') { return GestureJudgeResult.CONTINUE; }
    const pan: PanGestureEvent = event as PanGestureEvent;
    if (this.keyboardVisible || !this.motion.ready(this.navPathStack) ||
      !PageMotion.canStart(pan.offsetX, pan.offsetY)) { return GestureJudgeResult.REJECT; }
    return GestureJudgeResult.CONTINUE;
  }

  @Builder
  defaultSlot() {}

  @Builder
  defaultNavDestination(_name: string) {}

  @Builder
  renderNavDestination(name: string) {
    this.navDestinationBuilder(name);
  }

  private resolvedTitleHeight(): number {
    return this.headerHeight + WorkspaceLayout.effectiveTopInset(
      this.titleTopInset,
      this.decorIntegrated,
      this.titleButtonWidth,
      deviceInfo.deviceType
    );
  }

  @Builder
  materialTitle() {
    ImmersiveTitleHeader({
      palette: this.palette,
      immersiveEnabled: this.immersiveEnabled,
      scrollUnderTitle: this.scrollUnderTitle,
      baseHeaderHeight: this.headerHeight,
      header: (): void => { this.header(); }
    })
    .translate({ x: this.rootX + '%' }).opacity(this.rootAlpha)
    .hitTestBehavior(this.rootCovered ? HitTestMode.None : HitTestMode.Default)
    .accessibilityLevel(this.rootCovered ? 'no-hide-descendants' : 'auto')
  }

  build() {
    WithTheme({ theme: ImmersiveTitleStyle.titleTheme(this.palette) }) {
      Navigation(this.navPathStack) {
        Column() {
          this.bodyContent()
        }
        .width('100%')
        .height('100%')
        // Main scrolls reserve this space inside the Scroll so it can scroll away.
        .padding({ top: this.scrollUnderTitle ? 0 : this.resolvedTitleHeight() })
        .translate({ x: this.rootX + '%' }).opacity(this.rootAlpha)
        .hitTestBehavior(this.rootCovered ? HitTestMode.None : HitTestMode.Default)
        .accessibilityLevel(this.rootCovered ? 'no-hide-descendants' : 'auto')
      }
      .mode(NavigationMode.Stack)
      .titleMode(NavigationTitleMode.Mini)
      .hideBackButton(true)
      .hideToolBar(true)
      .navDestination(this.renderNavDestination)
      .customNavContentTransition((from: NavContentInfo, to: NavContentInfo,
        operation: NavigationOperation): NavigationAnimatedTransition | undefined => {
        return this.motion.transition(this.getUIContext(), from, to, operation,
          this.reduceMotion, this.paneWidth);
      })
      .onNavBarStateChange((isVisible: boolean): void => {
        this.onNavBarVisibilityChange(isVisible);
      })
      .title(
        { builder: (): void => { this.materialTitle(); }, height: this.resolvedTitleHeight() },
        ImmersiveTitleStyle.titleBarOptions(this.immersiveEnabled, this.scrollUnderTitle)
      )
      .width('100%')
      .height('100%')
      .background(Color.Transparent)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .onSizeChange((_old: SizeOptions, size: SizeOptions): void => {
        const width: number = Number(size.width);
        if (width !== this.paneWidth) { this.motion.cancel(); this.paneWidth = width; }
      })
      .gesture(PanGesture({ direction: PanDirection.Right, fingers: 1, distance: 14 })
        .tag('lexi-return')
        .allowedTypes([SourceTool.Finger])
        .onActionStart((event: GestureEvent): void => {
          this.motion.start(this.navPathStack, this.paneWidth, this.reduceMotion, event.offsetX);
        })
        .onActionUpdate((event: GestureEvent): void => { this.motion.update(event.offsetX); })
        .onActionEnd((event: GestureEvent): void => { this.motion.end(this.getUIContext(), this.navPathStack, event.offsetX, event.velocityX); })
        .onActionCancel((): void => { this.motion.cancel(this.getUIContext()); }))
      .onGestureJudgeBegin((info: GestureInfo, event: BaseGestureEvent): GestureJudgeResult =>
        this.judgeReturn(info, event))
    }
  }
}

@Component
export struct ImmersiveNavDestination {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop immersiveEnabled: boolean = true;
  @Prop revisionTick: number = 0;
  @Prop scrollUnderTitle: boolean = false;
  @Prop headerHeight: number = PAGE_DECOR_HEIGHT;
  @StorageProp('lexiTopInset') titleTopInset: number = 0;
  @StorageProp('lexiTitleButtonWidth') titleButtonWidth: number = 0;
  @StorageProp('lexiDecorIntegrated') decorIntegrated: boolean = false;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @BuilderParam header: () => void = this.defaultSlot;
  @BuilderParam bodyContent: () => void = this.defaultSlot;
  onBackRequest: () => boolean = (): boolean => false;
  onDestinationDisappear: () => void = (): void => {};
  canSlideBack: () => boolean = (): boolean => true;
  @State private pageCovered: boolean = false;
  @State private pageX: number = 0;
  @State private pageAlpha: number = 1;
  private layer?: PageLayer;

  private bindLayer(context: NavDestinationContext): void {
    const layer: PageLayer | undefined = context.pathInfo.param as PageLayer | undefined;
    if (!(layer instanceof PageLayer)) { return; }
    this.layer = layer;
    layer.move = (x: number, alpha: number): void => {
      this.pageX = x;
      this.pageAlpha = alpha;
    };
    layer.cover = (covered: boolean): void => { this.pageCovered = covered; };
    layer.canPop = this.canSlideBack;
    layer.requestBack = this.onBackRequest;
  }

  aboutToDisappear(): void {
    this.layer?.detach();
  }

  @Builder
  defaultSlot() {}

  private resolvedTitleHeight(): number {
    return this.headerHeight + WorkspaceLayout.effectiveTopInset(
      this.titleTopInset,
      this.decorIntegrated,
      this.titleButtonWidth,
      deviceInfo.deviceType
    );
  }

  @Builder
  materialTitle() {
    ImmersiveTitleHeader({
      palette: this.palette,
      immersiveEnabled: this.immersiveEnabled,
      scrollUnderTitle: this.scrollUnderTitle,
      baseHeaderHeight: this.headerHeight,
      header: (): void => { this.header(); }
    })
  }

  build() {
    NavDestination() {
      WithTheme({ theme: ImmersiveTitleStyle.titleTheme(this.palette) }) {
        Column() {
          this.bodyContent()
        }
        .width('100%')
        .height('100%')
        .padding({ top: this.scrollUnderTitle ? 0 : this.resolvedTitleHeight() })
      }
    }
    // Keep the preceding surface mounted for a cancellable drag. The full-size,
    // opaque destination retains native focus and back-button handling.
    .mode(NavDestinationMode.DIALOG)
    .hideBackButton(true)
    .hideToolBar(true)
    .systemTransition(LexiMotion.navigation(this.reduceMotion, this.windowWidthVp))
    .title(
      { builder: (): void => { this.materialTitle(); }, height: this.resolvedTitleHeight() },
      ImmersiveTitleStyle.titleBarOptions(this.immersiveEnabled, this.scrollUnderTitle)
    )
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.page)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .shadow({ radius: 14, color: this.palette.shadow, offsetX: -2, offsetY: 0 })
    .translate({ x: this.pageX + '%' }).opacity(this.pageAlpha)
    .hitTestBehavior(this.pageCovered ? HitTestMode.None : HitTestMode.Default)
    .accessibilityLevel(this.pageCovered ? 'no-hide-descendants' : 'auto')
    .onReady((context: NavDestinationContext): void => { this.bindLayer(context); })
    .onBackPressed((): boolean => this.onBackRequest())
    .onWillDisappear((): void => {
      this.onDestinationDisappear();
    })
  }
}
