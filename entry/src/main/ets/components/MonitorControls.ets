import { LexiMotion } from '../common/LexiMotion';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { TypeScale } from '../common/DesignTokens';

@Component
export struct MonitorSearchRow {
  @Prop inset: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop keyword: string = '';
  @Prop placeholderText: string = '搜索...';
  @Prop shortPlaceholder: string = '';
  @StorageProp('lexiFontScale') fontScale: number = 1;
  @StorageProp('lexiWindowWidthVp') windowWidth: number = 390;
  @Prop fullWidth: boolean = false;
  onKeywordChange: (val: string) => void = (_val: string): void => {};

  private visibleHint(): string {
    return this.shortPlaceholder && (this.windowWidth < 350 || this.fontScale > 1.18) ?
      this.shortPlaceholder : this.placeholderText;
  }

  build() {
    Search({ value: this.keyword, placeholder: this.visibleHint() })
      .enableKeyboardOnFocus(false)
      .width(this.fullWidth ? '100%' : '92%').height(42).margin(0).borderRadius(21)
      .textFont({ size: TypeScale.BODY }).placeholderFont({ size: TypeScale.BODY })
      .fontColor(this.palette.onSurface).placeholderColor(this.palette.onSurfaceVariant)
      .searchIcon({ color: this.palette.onSurfaceVariant })
      .backgroundColor(this.inset ? this.palette.block : this.palette.card)
      .border({ width: this.inset ? 0 : 0.5, color: this.inset ? Color.Transparent : this.palette.cardBorder })
      .accessibilityText(this.placeholderText)
      .onChange((val: string): void => { this.onKeywordChange(val); })
  }
}

@Component
export struct MonitorChoice {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop inset: boolean = false;
  @Prop compact: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop labelText: string = '';
  @Prop picked: boolean = false;
  onPick: () => void = (): void => {};

  build() {
    Button(this.labelText)
      .fontSize(TypeScale.SUB).maxFontScale(1.35)
      .fontWeight(this.picked ? FontWeight.Bold : FontWeight.Medium)
      .accessibilitySelected(this.picked)
      .fontColor(this.picked ? this.palette.onPrimary : this.palette.onSurface)
      .height(38).constraintSize({ minWidth: 44 })
      .responseRegion({ x: 0, y: -3, width: '100%', height: 44 })
      .padding({ left: this.compact ? 10 : 14, right: this.compact ? 10 : 14 })
      .backgroundColor(this.picked ? this.palette.primary : (this.inset ? this.palette.block : this.palette.card))
      .border({
        width: this.picked || this.inset ? 0 : 0.5,
        color: this.picked || this.inset ? Color.Transparent : this.palette.cardBorder
      })
      .borderRadius(19)
      .animation(LexiMotion.selection(this.reduceMotion))
      .clickEffect(LexiMotion.press(this.reduceMotion))
      .onClick((): void => { this.onPick(); })
  }
}
