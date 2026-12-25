// LexiAppearancePicker.ets — Visual Theme Mode Picker Cards (modeled on LumiAppearancePicker)

import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { Radius } from '../common/DesignTokens';
import { TypeScale } from '../common/DesignTokens';
import { ThemeModeKind } from '../core/CoreProtocol';

@Component
export struct LexiAppearancePicker {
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
      .padding({ top: this.compact ? 8 : 8, left: this.compact ? 4 : 4, right: this.compact ? 4 : 4 })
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
    .padding(this.compact ? 8 : 8)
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
          this.preview(mode)
        }
        Text(this.localeLang === 'en_US' ? labelEn : labelZh)
          .fontSize(this.compact ? TypeScale.CAPTION : TypeScale.SUB)
          .fontWeight(this.themeMode === mode ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.themeMode === mode ? this.palette.primaryText : this.palette.onSurfaceVariant)
          .textAlign(TextAlign.Center)
          .maxLines(1)
          .width('100%')
      }
      .width('100%')
    }
    .id(`lexi-theme-${mode}`)
    .layoutWeight(1)
    .constraintSize({ minHeight: 42 })
    .padding({
      left: this.expanded ? (this.compact ? 6 : 8) : 4,
      right: this.expanded ? (this.compact ? 6 : 8) : 4,
      top: this.compact ? 8 : 8,
      bottom: this.compact ? 8 : 8
    })
    .borderRadius(Radius.M)
    .backgroundColor(this.themeMode === mode ? this.palette.primarySoft : (this.expanded ? this.palette.block : Color.Transparent))
    .border({
      radius: 14,
      width: this.expanded && this.themeMode === mode ? 2 : 0,
      color: this.palette.primary
    })
    .hoverEffect(HoverEffect.Highlight)
    .accessibilityText(this.localeLang === 'en_US' ? `Theme: ${labelEn}` : `外观：${labelZh}`)
    .accessibilitySelected(this.themeMode === mode)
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
