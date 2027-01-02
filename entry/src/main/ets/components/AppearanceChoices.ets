import { LexiMotion } from '../common/LexiMotion';
import { LengthMetrics } from '@kit.ArkUI';
import { Radius, TypeScale } from '../common/DesignTokens';
import { ResponsiveLayout } from '../common/ResponsiveLayout';
import { FlClashColorPalette, SeedPresetItem, ThemeManager } from '../common/ThemeManager';
import { ColorStyleKind } from '../core/CoreProtocol';
import { DetailSegment } from './DetailChrome';

@Component
export struct AppearanceChoices {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop english: boolean = false;
  @Prop seedId: string = 'amber';
  @Prop selectedStyle: ColorStyleKind = 'vivid';
  @StorageProp('lexiFontScale') fontScale: number = 1;
  @StorageProp('lexiWindowWidthVp') windowWidth: number = 390;
  @State private availableWidth: number = 0;
  onSeed: (seed: string) => void = (_seed: string): void => {};
  onStyle: (style: ColorStyleKind) => void = (_style: ColorStyleKind): void => {};

  private contentWidth(): number {
    return this.availableWidth > 0 ? this.availableWidth : this.windowWidth - 68;
  }

  private swatchWidth(): string {
    const columns: number = ResponsiveLayout.appearanceColumns(this.contentWidth(), this.fontScale, this.english);
    return columns === 3 ? '32.2%' : (columns === 2 ? '48.6%' : '100%');
  }

  private styleName(style: ColorStyleKind): string {
    if (style === 'vivid') { return this.english ? 'Vivid' : '鲜明'; }
    if (style === 'tinted') { return this.english ? 'Tinted' : '氛围'; }
    if (style === 'soft') { return this.english ? 'Soft' : '柔和'; }
    return this.english ? 'Mono' : '单色';
  }

  private color(preset: SeedPresetItem): string {
    return this.palette.isDark ? preset.darkHex : preset.lightHex;
  }

  @Builder
  swatch(preset: SeedPresetItem) {
    Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
      Row({ space: 9 }) {
        Stack() {
          Circle({ width: 24, height: 24 }).fill(this.color(preset))
          if (this.seedId === preset.id) {
            SymbolGlyph($r('sys.symbol.checkmark')).fontSize(14).fontWeight(FontWeight.Bold)
              .fontColor([ThemeManager.contrast(this.color(preset), '#FFFFFF') >= 4.5 ? '#FFFFFF' : '#151211'])
          }
        }.width(24).height(24)
        Text(this.english ? preset.nameEn : preset.nameZh)
          .fontSize(TypeScale.SUB).fontWeight(this.seedId === preset.id ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.seedId === preset.id ? this.palette.primaryText : this.palette.onSurface)
          .layoutWeight(1)
      }.width('100%')
    }
    .id('accent-' + preset.id).constraintSize({ minHeight: 48 }).width(this.swatchWidth())
    .padding({ left: 11, right: 9, top: 9, bottom: 9 })
    .border({ width: 1, radius: Radius.M, color: this.seedId === preset.id ? this.palette.primaryText : Color.Transparent })
    .backgroundColor(this.seedId === preset.id ? this.palette.primarySoft : this.palette.block)
    .accessibilityText(this.english ? preset.nameEn : preset.nameZh).accessibilitySelected(this.seedId === preset.id)
    .animation(LexiMotion.selection(this.reduceMotion))
    .clickEffect(LexiMotion.press(this.reduceMotion))
    .onClick((): void => { this.onSeed(preset.id); })
  }

  @Builder
  styleButton(style: ColorStyleKind) {
    DetailSegment({
      palette: this.palette, textLabel: this.styleName(style),
      selected: this.selectedStyle === style, onSelect: (): void => { this.onStyle(style); }
    }).layoutWeight(1)
  }

  build() {
    Column({ space: 12 }) {
      Text(this.english ? 'Accent color' : '主题色')
        .fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface)
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween, alignItems: ItemAlign.Stretch,
        space: { cross: LengthMetrics.vp(8) } }) {
        ForEach(ThemeManager.SEED_PRESETS, (preset: SeedPresetItem) => {
          this.swatch(preset)
        }, (preset: SeedPresetItem): string => preset.id)
      }
      .width('100%')
      .onAreaChange((_old: Area, area: Area): void => {
        const width: number = Number(area.width);
        if (width > 0 && Math.abs(width - this.availableWidth) > 1) { this.availableWidth = width; }
      })
      Text(this.english ? 'Color style' : '配色风格')
        .fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface)
        .margin({ top: 6 })
      Column({ space: 4 }) {
        if (this.contentWidth() < (this.english ? 310 : 242) * Math.min(1.35, this.fontScale)) {
          Row({ space: 4 }) {
            this.styleButton('vivid')
            this.styleButton('tinted')
          }.width('100%')
          Row({ space: 4 }) {
            this.styleButton('soft')
            this.styleButton('monochrome')
          }.width('100%')
        } else {
          Row({ space: 4 }) {
            this.styleButton('vivid')
            this.styleButton('tinted')
            this.styleButton('soft')
            this.styleButton('monochrome')
          }.width('100%')
        }
      }.width('100%').padding(4).backgroundColor(this.palette.block).borderRadius(Radius.M)
    }
    .width('100%').padding(ResponsiveLayout.cardPadding(this.windowWidth)).alignItems(HorizontalAlign.Start)
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidth)).backgroundColor(this.palette.card)
  }
}
