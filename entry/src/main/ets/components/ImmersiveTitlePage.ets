import { deviceInfo } from '@kit.BasicServicesKit';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { ImmersiveTitleStyle } from '../common/ImmersiveTitleStyle';
import { PAGE_DECOR_HEIGHT, WorkspaceLayout } from '../common/WorkspaceLayout';

@Component
export struct ImmersiveTitleHeader {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop immersiveEnabled: boolean = true;
  @Prop baseHeaderHeight: number = PAGE_DECOR_HEIGHT;
  @StorageProp('lexiTopInset') titleTopInset: number = 0;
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
      if (this.immersiveEnabled) {
        Column()
          .width('100%')
          .height('100%')
          .linearGradient({
            angle: 180,
            colors: [
              [ImmersiveTitleStyle.scrim(this.palette), 0],
              [ImmersiveTitleStyle.scrim(this.palette),
                Math.min(0.92, (Math.max(40, this.baseHeaderHeight - 16) + this.effectiveTopInset()) /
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
      .padding({ top: this.effectiveTopInset(), right: this.titleButtonWidth })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.immersiveEnabled ? Color.Transparent : this.palette.page)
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
  @BuilderParam header: () => void = this.defaultSlot;
  @BuilderParam bodyContent: () => void = this.defaultSlot;
  @BuilderParam navDestinationBuilder: (name: string) => void = this.defaultNavDestination;
  onNavBarVisibilityChange: (isVisible: boolean) => void = (_isVisible: boolean): void => {};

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
      baseHeaderHeight: this.headerHeight,
      header: (): void => { this.header(); }
    })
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
      }
      .mode(NavigationMode.Stack)
      .titleMode(NavigationTitleMode.Mini)
      .hideBackButton(true)
      .hideToolBar(true)
      .navDestination(this.renderNavDestination)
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
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @BuilderParam header: () => void = this.defaultSlot;
  @BuilderParam bodyContent: () => void = this.defaultSlot;
  onBackRequest: () => boolean = (): boolean => false;
  onDestinationDisappear: () => void = (): void => {};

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
    .mode(NavDestinationMode.STANDARD)
    .hideBackButton(true)
    .hideToolBar(true)
    .systemTransition(this.reduceMotion ? NavigationSystemTransitionType.NONE : NavigationSystemTransitionType.DEFAULT)
    .title(
      { builder: (): void => { this.materialTitle(); }, height: this.resolvedTitleHeight() },
      ImmersiveTitleStyle.titleBarOptions(this.immersiveEnabled, this.scrollUnderTitle)
    )
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.page)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .onBackPressed((): boolean => this.onBackRequest())
    .onWillDisappear((): void => {
      this.onDestinationDisappear();
    })
  }
}
