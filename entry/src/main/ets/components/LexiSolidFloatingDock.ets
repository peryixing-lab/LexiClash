import { LexiMotion } from '../common/LexiMotion';
// LexiSolidFloatingDock.ets — Solid opaque floating tab capsule when Liquid Glass is disabled.

import { FlClashColorPalette, I18n, ThemeManager } from '../common/ThemeManager';
import { TypeScale } from '../common/DesignTokens';

@Component
export struct LexiSolidFloatingDock {
  @Prop selectedIndex: number = 0;
  @Prop localeLang: string = 'zh_CN';
  @Prop dockWidth: number = 320;
  @Prop bottomInset: number = 0;
  @Prop reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  onSelectTab: (tab: string) => void = (_tab: string): void => {};

  @Builder
  dockButton(index: number, tab: string, iconRes: Resource, labelKey: string) {
    Column({ space: 4 }) {
      SymbolGlyph(iconRes)
        .fontSize(20).maxFontScale(1.2)
        .scale(LexiMotion.tabIcon(this.selectedIndex === index, this.reduceMotion))
        .animation(LexiMotion.tabSelection(this.reduceMotion))
        .fontColor([this.selectedIndex === index ? this.palette.primaryText : this.palette.onSurfaceVariant])
      Text(I18n.t(labelKey, this.localeLang))
        .fontSize(TypeScale.CAPTION).maxLines(1)
        .maxFontScale(tab === 'dashboard' && this.localeLang === 'en_US' ? 1 : 1.2)
        .minFontSize(TypeScale.MICRO).maxFontSize(TypeScale.CAPTION)
        .fontWeight(this.selectedIndex === index ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.selectedIndex === index ? this.palette.primaryText : this.palette.onSurfaceVariant)
    }
    .layoutWeight(1)
    .height(52)
    .clickEffect(LexiMotion.press(this.reduceMotion))
    .accessibilityGroup(true).accessibilityText(I18n.t(labelKey, this.localeLang))
    .accessibilitySelected(this.selectedIndex === index).focusable(true)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .borderRadius(26)
    .stateStyles({
      normal: { .backgroundColor(Color.Transparent) },
      pressed: { .backgroundColor(this.palette.block) }
    })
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
        this.dockButton(0, 'dashboard', $r('sys.symbol.square_grid_2x2'), 'dashboard')
        this.dockButton(1, 'proxies', $r('sys.symbol.globe_badge_heart'), 'proxies')
        this.dockButton(2, 'profiles', $r('sys.symbol.doc_text'), 'profiles')
        this.dockButton(3, 'tools', $r('sys.symbol.gearshape'), 'tools')
      }
      .id('lexi-solid-floating-dock')
      .width(this.dockWidth)
      .height(64)
      .padding({ left: 8, right: 8 })
      .borderRadius(32)
      .alignItems(VerticalAlign.Center)
      .backgroundColor(this.palette.floating)
      .border({ width: 0.75, color: this.palette.divider })
      .shadow({
        radius: 18,
        color: this.palette.shadow,
        offsetX: 0,
        offsetY: 6
      })
      .margin({ bottom: this.bottomInset })
    }
    .width('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
