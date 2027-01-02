import { deviceInfo } from '@kit.BasicServicesKit';
import { LexiMotion } from '../common/LexiMotion';
import { ResponsiveLayout } from '../common/ResponsiveLayout';
import { WORKSPACE_HEADER_HEIGHT, WORKSPACE_MAX_WIDTH, WorkspaceLayout } from '../common/WorkspaceLayout';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { Radius, TypeScale } from '../common/DesignTokens';

/**
 * Apple HIG Launch Screen (launching.md › Launch screens + loading.md › Best practices):
 * - No splash logos, no advertising, no unlocalized launch copy.
 * - Mirrors the exact geometry, surface hierarchy, and safe areas of the first screen
 *   so launching feels instantaneous and transitions without a visual flash.
 */
@Component
export struct LexiLaunchScreen {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop errorMessage: string = '';
  @Prop reduceMotion: boolean = false;
  @Prop localeLang: string = 'zh_CN';
  @Prop topInset: number = 0;
  @Prop bottomInset: number = 0;
  onRetry: () => void = (): void => {};

  @State launchWidth: number = 390;
  @State launchHeight: number = 760;
  @State pulseDim: boolean = false;
  private pulseTimer: number = -1;

  aboutToAppear(): void {
    if (!this.reduceMotion) {
      this.pulseTimer = setInterval((): void => {
        this.pulseDim = !this.pulseDim;
      }, 950);
    }
  }

  aboutToDisappear(): void {
    if (this.pulseTimer !== -1) {
      clearInterval(this.pulseTimer);
      this.pulseTimer = -1;
    }
  }

  private railWidth(): number {
    return WorkspaceLayout.railWidth(this.launchWidth, deviceInfo.deviceType);
  }

  private useWorkspace(): boolean {
    return this.railWidth() > 0;
  }

  private bodyWidth(): number {
    return this.useWorkspace()
      ? WorkspaceLayout.bodyWidth(this.launchWidth, this.railWidth())
      : Math.min(this.launchWidth, ResponsiveLayout.contentMaxWidth(this.launchWidth));
  }

  private horizontalPad(): number {
    return this.useWorkspace()
      ? WorkspaceLayout.padding(this.launchWidth)
      : ResponsiveLayout.horizontalPadding(this.launchWidth);
  }

  private cardRadius(): number {
    return ResponsiveLayout.cardRadius(this.launchWidth);
  }

  private cardGap(): number {
    return this.useWorkspace() ? 18 : ResponsiveLayout.dashboardGap(this.launchWidth);
  }

  private skeletonOpacity(): number {
    return this.reduceMotion ? 1 : (this.pulseDim ? 0.56 : 1);
  }

  @Builder
  pillBar(w: Length, h: number, radius?: number) {
    Row()
      .width(w)
      .height(h)
      .borderRadius(radius ?? h / 2)
      .backgroundColor(this.palette.block)
      .opacity(this.skeletonOpacity())
      .animation(this.reduceMotion ? undefined : { duration: 900, curve: Curve.EaseInOut })
      .accessibilityLevel('no')
  }

  @Builder
  heroCardPlaceholder() {
    Column({ space: 14 }) {
      Row({ space: 12 }) {
        Column({ space: 8 }) {
          this.pillBar(72, 12, 6)
          this.pillBar('68%', 22, 11)
          this.pillBar('44%', 12, 6)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Row()
          .width(52)
          .height(52)
          .borderRadius(26)
          .backgroundColor(this.palette.block)
          .opacity(this.skeletonOpacity())
          .animation(this.reduceMotion ? undefined : { duration: 900, curve: Curve.EaseInOut })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Divider().strokeWidth(0.5).color(this.palette.divider)

      Row({ space: 10 }) {
        this.pillBar('34%', 12, 6)
        Blank()
        this.pillBar('28%', 12, 6)
      }
      .width('100%')
    }
    .width('100%')
    .padding(18)
    .backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(this.cardRadius())
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  speedCardPlaceholder() {
    Column({ space: 14 }) {
      Row() {
        this.pillBar(84, 14, 7)
        Blank()
        this.pillBar(48, 12, 6)
      }.width('100%')

      Row({ space: 12 }) {
        Column({ space: 6 }) {
          this.pillBar(42, 10, 5)
          this.pillBar('78%', 20, 10)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)

        Column({ space: 6 }) {
          this.pillBar(42, 10, 5)
          this.pillBar('72%', 20, 10)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      }.width('100%')

      this.pillBar('100%', 34, 12)
    }
    .width('100%')
    .padding(18)
    .backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(this.cardRadius())
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  modeCardPlaceholder() {
    Column({ space: 12 }) {
      this.pillBar(76, 14, 7)
      this.pillBar('100%', 38, 19)
    }
    .width('100%')
    .padding(18)
    .backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(this.cardRadius())
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  summaryCardPlaceholder() {
    Column({ space: 12 }) {
      Row() {
        this.pillBar(92, 14, 7)
        Blank()
        this.pillBar(52, 12, 6)
      }.width('100%')
      this.pillBar('100%', 10, 5)
      Row({ space: 10 }) {
        this.pillBar('30%', 12, 6)
        this.pillBar('26%', 12, 6)
        this.pillBar('24%', 12, 6)
      }.width('100%')
    }
    .width('100%')
    .padding(18)
    .backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(this.cardRadius())
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  workspaceRailPlaceholder() {
    Column({ space: 8 }) {
      // Brand slot aligned with sidebar header
      Row({ space: 10 }) {
        this.pillBar(32, 32, 8)
        if (this.railWidth() > 80) {
          this.pillBar(72, 18, 9)
        }
      }
      .height(WORKSPACE_HEADER_HEIGHT)
      .width('100%')
      .padding({ left: this.railWidth() > 80 ? 10 : 0 })
      .margin({ top: this.topInset })
      .justifyContent(this.railWidth() > 80 ? FlexAlign.Start : FlexAlign.Center)
      .alignItems(VerticalAlign.Center)

      ForEach([0, 1, 2, 3], (item: number) => {
        Row({ space: 10 }) {
          this.pillBar(20, 20, 6)
          if (this.railWidth() > 80) {
            this.pillBar(item === 0 ? '58%' : '48%', 13, 6)
          }
        }
        .width('100%')
        .height(this.railWidth() > 80 ? 40 : 50)
        .padding({ left: this.railWidth() > 80 ? 12 : 0, right: this.railWidth() > 80 ? 12 : 0 })
        .justifyContent(this.railWidth() > 80 ? FlexAlign.Start : FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(Radius.M)
        .backgroundColor(item === 0 ? this.palette.block : Color.Transparent)
      }, (item: number): string => `rail_sk_${item}`)
    }
    .width(this.railWidth())
    .height('100%')
    .padding({ left: this.railWidth() > 80 ? 12 : 8, right: this.railWidth() > 80 ? 12 : 8 })
    .backgroundColor(this.palette.floating)
    .border({ width: { right: 0.5 }, color: this.palette.divider })
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }

  @Builder
  floatingDockPlaceholder() {
    Row() {
      ForEach([0, 1, 2, 3], (slot: number) => {
        Column({ space: 5 }) {
          this.pillBar(20, 20, 10)
          this.pillBar(26, 8, 4)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Center)
        .justifyContent(FlexAlign.Center)
      }, (slot: number): string => `dock_sk_${slot}`)
    }
    .width(ResponsiveLayout.floatingBarWidth(this.launchWidth, 'floating'))
    .height(64)
    .padding({ left: 8, right: 8 })
    .borderRadius(32)
    .alignItems(VerticalAlign.Center)
    .backgroundColor(this.palette.floating)
    .border({ width: 0.5, color: this.palette.divider })
    .margin({ bottom: this.bottomInset > 0 ? this.bottomInset : 14 })
    .accessibilityLevel('no')
  }

  @Builder
  errorRecoveryCard() {
    Column({ space: 14 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.exclamationmark_triangle_fill'))
          .fontSize(24)
          .fontColor([this.palette.error])
      }
      .width(48)
      .height(48)
      .borderRadius(24)
      .backgroundColor(this.palette.errorContainer)

      Text(this.localeLang === 'en_US' ? 'Unable to load workspace' : '暂时未能载入配置')
        .fontSize(TypeScale.TITLE)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette.onSurface)
        .textAlign(TextAlign.Center)

      Text(this.errorMessage)
        .fontSize(TypeScale.SUB)
        .lineHeight(20)
        .fontColor(this.palette.onSurfaceVariant)
        .textAlign(TextAlign.Center)
        .constraintSize({ maxWidth: 296 })

      Button(this.localeLang === 'en_US' ? 'Retry' : '重新加载', { type: ButtonType.Capsule })
        .height(44)
        .padding({ left: 28, right: 28 })
        .margin({ top: 4 })
        .fontSize(TypeScale.BODY)
        .fontWeight(FontWeight.Medium)
        .backgroundColor(this.palette.primary)
        .fontColor(this.palette.onPrimary)
        .clickEffect(LexiMotion.press(this.reduceMotion))
        .onClick((): void => {
          this.onRetry();
        })
    }
    .padding({ left: 24, right: 24, top: 24, bottom: 24 })
    .constraintSize({ maxWidth: 360 })
    .backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(Radius.XXL)
    .alignItems(HorizontalAlign.Center)
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.errorMessage.length > 0) {
        Column() {
          this.errorRecoveryCard()
        }
        .width('100%')
        .height('100%')
        .padding({ left: 24, right: 24, top: this.topInset, bottom: this.bottomInset })
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        Row() {
          if (this.useWorkspace()) {
            this.workspaceRailPlaceholder()
          }

          Column() {
            // Top bar silhouette aligned with Dashboard header
            Row({ space: 12 }) {
              this.pillBar(this.useWorkspace() ? 112 : 84, 24, 12)
              Blank()
              if (this.useWorkspace()) {
                this.pillBar(180, 40, 20)
                this.pillBar(92, 40, 20)
              } else {
                this.pillBar(40, 40, 20)
              }
            }
            .width('100%')
            .height(this.useWorkspace() ? WORKSPACE_HEADER_HEIGHT : 64)
            .constraintSize({
              maxWidth: this.useWorkspace()
                ? WORKSPACE_MAX_WIDTH
                : ResponsiveLayout.contentMaxWidth(this.launchWidth)
            })
            .padding({ left: this.horizontalPad(), right: this.horizontalPad() })
            .margin({ top: this.topInset })
            .alignItems(VerticalAlign.Center)

            // Dashboard card skeleton matching actual column count
            Column({ space: this.cardGap() }) {
              if (WorkspaceLayout.dashboardColumns(this.bodyWidth()) >= 2 && this.useWorkspace()) {
                Row({ space: this.cardGap() }) {
                  Column({ space: this.cardGap() }) {
                    this.heroCardPlaceholder()
                    this.modeCardPlaceholder()
                  }.layoutWeight(1)

                  Column({ space: this.cardGap() }) {
                    this.speedCardPlaceholder()
                    this.summaryCardPlaceholder()
                  }.layoutWeight(1)
                }
                .width('100%')
                .alignItems(VerticalAlign.Top)
              } else {
                this.heroCardPlaceholder()
                this.speedCardPlaceholder()
                this.modeCardPlaceholder()
                this.summaryCardPlaceholder()
              }
            }
            .width('100%')
            .layoutWeight(1)
            .constraintSize({
              maxWidth: this.useWorkspace()
                ? WORKSPACE_MAX_WIDTH
                : ResponsiveLayout.contentMaxWidth(this.launchWidth)
            })
            .padding({
              left: this.horizontalPad(),
              right: this.horizontalPad(),
              top: 4
            })
            .clip(true)
          }
          .layoutWeight(1)
          .height('100%')
          .alignItems(HorizontalAlign.Center)
        }
        .width('100%')
        .height('100%')

        if (!this.useWorkspace()) {
          this.floatingDockPlaceholder()
        }
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.page)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .onAreaChange((_old: Area, current: Area): void => {
      const w: number = Number(current.width);
      const h: number = Number(current.height);
      if (w > 0) { this.launchWidth = w; }
      if (h > 0) { this.launchHeight = h; }
    })
  }
}
