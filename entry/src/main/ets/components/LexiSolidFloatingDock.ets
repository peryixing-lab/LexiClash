// LexiSolidFloatingDock.ets — Solid opaque floating tab capsule when Liquid Glass is disabled.

import { FlClashColorPalette, I18n, ThemeManager } from '../common/ThemeManager';
import { TypeScale } from '../common/DesignTokens';

@Component
export struct LexiSolidFloatingDock {
  @Prop selectedTab: string = 'dashboard';
  @Prop localeLang: string = 'zh_CN';
  @Prop dockWidth: number = 320;
  @Prop bottomInset: number = 0;
  @Prop reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  onSelectTab: (tab: string) => void = (_tab: string): void => {};

  @Builder
  dockButton(tab: string, iconRes: Resource, labelKey: string) {
    Column({ space: 4 }) {
      SymbolGlyph(iconRes)
        .fontSize(20)
        .fontColor([this.selectedTab === tab ? this.palette.primary : this.palette.onSurfaceVariant])
      Text(I18n.t(labelKey, this.localeLang))
        .fontSize(TypeScale.CAPTION)
        .fontWeight(this.selectedTab === tab ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.selectedTab === tab ? this.palette.primaryText : this.palette.onSurfaceVariant)
    }
    .layoutWeight(1)
    .height(52)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .borderRadius(26)
    .onClick((): void => {
      this.onSelectTab(tab);
    })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height(88 + this.bottomInset)
        .linearGradient({
          angle: 180,
          colors: [
            ['#00' + this.palette.page.substring(1), 0],
            [this.palette.page, 0.72],
            [this.palette.page, 1]
          ]
        })
        .hitTestBehavior(HitTestMode.None)
        .accessibilityLevel('no')

      Row() {
        this.dockButton('dashboard', $r('sys.symbol.square_grid_2x2'), 'dashboard')
        this.dockButton('proxies', $r('sys.symbol.globe_badge_heart'), 'proxies')
        this.dockButton('profiles', $r('sys.symbol.doc_text'), 'profiles')
        this.dockButton('tools', $r('sys.symbol.gearshape'), 'tools')
      }
      .id('lexi-solid-floating-dock')
      .width(this.dockWidth)
      .height(64)
      .padding({ left: 8, right: 8 })
      .borderRadius(32)
      .backgroundColor(this.palette.floating)
      .border({ width: 0.75, color: this.palette.divider })
      .shadow({
        radius: 18,
        color: this.palette.shadow,
        offsetX: 0,
        offsetY: 6
      })
      .margin({ bottom: this.bottomInset })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
