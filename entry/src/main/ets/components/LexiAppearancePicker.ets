import { LexiMotion } from '../common/LexiMotion';
// LexiAppearancePicker.ets — Visual Theme Mode Picker Cards (modeled on LumiAppearancePicker)

import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { Radius, TypeScale } from '../common/DesignTokens';
import { ThemeModeKind } from '../core/CoreProtocol';

@Component
export struct LexiAppearancePicker {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop themeMode: ThemeModeKind = 'auto';
  @Prop expanded: boolean = false;
  @Prop compact: boolean = false;
  @Prop localeLang: string = 'zh_CN';
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  onSelect: (mode: ThemeModeKind) => void = (_mode: ThemeModeKind): void => {};

  @Builder
  preview(mode: ThemeModeKind) {
    Row({ space: this.compact ? 4 : 6 }) {
      Column({ space: this.compact ? 4 : 5 }) {
        ForEach([0, 1, 2], (idx: number) => {
          Row()
            .width('100%')
            .height(this.compact ? 5 : 6)
            .borderRadius(3)
            .backgroundColor(idx === 0
              ? this.palette.primary
              : (mode === 'dark' ? '#3C3C46' : '#DCDCE4'))
        }, (idx: number): string => String(idx))
      }
      .width('25%')
      .height('100%')
      .padding({ top: 8, left: 4, right: 4 })
      .borderRadius(Radius.XS)
      .backgroundColor(mode === 'dark' ? '#24242B' : '#FFFFFF')

      Column({ space: this.compact ? 5 : 6 }) {
        Row()
          .width('56%')
          .height(this.compact ? 5 : 6)
          .borderRadius(3)
          .backgroundColor(mode === 'dark' ? '#666674' : '#B2B2BE')
        Row()
          .width('100%')
          .height(this.compact ? 17 : 22)
          .borderRadius(this.compact ? 5 : 6)
          .backgroundColor(this.palette.primary)
          .opacity(mode === 'dark' ? 0.38 : 0.24)
        Row({ space: this.compact ? 4 : 5 }) {
          Row()
            .layoutWeight(1)
            .height(this.compact ? 13 : 16)
            .borderRadius(Radius.XS)
            .backgroundColor(mode === 'dark' ? '#2E2E36' : '#FFFFFF')
          Row()
            .layoutWeight(1)
            .height(this.compact ? 13 : 16)
            .borderRadius(Radius.XS)
            .backgroundColor(mode === 'dark' ? '#2E2E36' : '#FFFFFF')
        }
        .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height(this.compact ? 66 : 82)
    .padding(8)
    .borderRadius(this.compact ? 10 : 11)
    .linearGradient({
      angle: 90,
      colors: [
        [mode === 'dark' ? '#141418' : '#ECECF2', 0.5],
        [mode === 'light' ? '#ECECF2' : '#141418', 0.5]
      ]
    })
  }

  @Builder
  option(mode: ThemeModeKind, labelZh: string, labelEn: string) {
    Button({ type: ButtonType.Normal }) {
      Column({ space: this.compact ? 7 : 9 }) {
        if (this.expanded) {
          Stack({ alignContent: Alignment.TopEnd }) {
            this.preview(mode)
            if (this.themeMode === mode) {
              Stack() {
                SymbolGlyph($r('sys.symbol.checkmark')).fontColor([this.palette.onPrimary])
                  .fontSize(12).fontWeight(FontWeight.Bold)
              }.width(20).height(20).backgroundColor(this.palette.primary).borderRadius(10)
              .margin({ top: 3, right: 3 }).accessibilityLevel('no')
            }
          }.width('100%')
        }
        Text(this.localeLang === 'en_US' ? labelEn : labelZh)
          .fontSize(this.compact ? TypeScale.CAPTION : TypeScale.SUB)
          .fontWeight(this.themeMode === mode ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.themeMode === mode ? this.palette.primaryText : this.palette.onSurfaceVariant)
          .width('100%').textAlign(TextAlign.Center).maxFontScale(1.3).maxLines(2)
      }
      .width('100%')
    }
    .id(`lexi-theme-${mode}`)
    .layoutWeight(1)
    .constraintSize({ minHeight: 44 })
    .padding({
      left: this.expanded ? (this.compact ? 6 : 8) : 4,
      right: this.expanded ? (this.compact ? 6 : 8) : 4,
      top: 8,
      bottom: 8
    })
    .borderRadius(Radius.M)
    .backgroundColor(this.themeMode === mode ? this.palette.primarySoft : (this.expanded ? this.palette.block : Color.Transparent))
    .border({
      radius: Radius.M,
      width: this.expanded ? 2 : 0,
      color: this.themeMode === mode ? this.palette.primary : Color.Transparent
    })
    .hoverEffect(HoverEffect.Highlight)
    .accessibilityText(this.localeLang === 'en_US' ? `Theme: ${labelEn}` : `外观：${labelZh}`)
    .accessibilitySelected(this.themeMode === mode)
    .animation(LexiMotion.selection(this.reduceMotion))
    .clickEffect(LexiMotion.press(this.reduceMotion))
    .onClick((): void => {
      this.onSelect(mode);
    })
  }

  build() {
    Row({ space: this.expanded ? (this.compact ? 8 : 10) : 4 }) {
      this.option('auto', '跟随系统', 'Auto')
      this.option('light', '浅色', 'Light')
      this.option('dark', '深色', 'Dark')
    }
    .width('100%')
    .padding(this.expanded ? 0 : 4)
    .backgroundColor(this.expanded ? Color.Transparent : this.palette.block)
    .borderRadius(Radius.L)
  }
}
