import { LexiMotion } from '../common/LexiMotion';
import { Radius, TypeScale } from '../common/DesignTokens';
import { ImmersiveTitleStyle } from '../common/ImmersiveTitleStyle';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { ImmersiveBackButton } from './ImmersiveBackButton';

// The Navigation title slot already accounts for system bars and window controls.
@Component
export struct DetailTitleBar {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop titleText: string = '';
  @Prop english: boolean = false;
  @Prop showBack: boolean = true;
  @Prop immersive: boolean = true;
  @Prop countText: string = '';
  onBack: () => void = (): void => {};
  @BuilderParam actions: () => void = this.noActions;

  @Builder
  noActions() {}

  build() {
    Row({ space: 10 }) {
      if (this.showBack) {
        ImmersiveBackButton({
          palette: this.palette, immersiveEnabled: this.immersive, english: this.english,
          onBack: (): void => { this.onBack(); }
        })
      }
      Text(this.titleText)
        .fontSize(TypeScale.TITLE_L).fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface)
        .letterSpacing(TypeScale.TRACKING_HEADING)
        .minFontSize(TypeScale.HEADLINE).maxFontSize(TypeScale.TITLE_L)
        .maxFontScale(1.24).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        .heightAdaptivePolicy(TextHeightAdaptivePolicy.MIN_FONT_SIZE_FIRST)
        .layoutWeight(1).accessibilityText(this.titleText)
      if (this.countText.length > 0) {
        Text(this.countText).fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
          .fontWeight(FontWeight.Medium).fontFeature('"tnum" on').maxFontScale(1.25)
          .padding({ left: 9, right: 9, top: 4, bottom: 4 })
          .backgroundColor(this.palette.block).borderRadius(Radius.M)
      }
      this.actions()
    }
    .width('100%').padding({ left: 16, right: 16 }).alignItems(VerticalAlign.Center)
  }
}

@Component
export struct DetailBarButton {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop immersive: boolean = true;
  @Prop glyph: Resource = $r('sys.symbol.arrow_clockwise');
  @Prop labelText: string = '';
  @Prop active: boolean = false;
  @Prop destructive: boolean = false;
  @Prop busy: boolean = false;
  @Prop caption: string = '';
  onPress: () => void = (): void => {};

  private iconInk(): ResourceColor {
    if (this.destructive) { return this.palette.error; }
    return ImmersiveTitleStyle.iconForeground(this.palette, this.immersive, this.active);
  }

  private textInk(): ResourceColor {
    if (this.destructive) { return this.palette.error; }
    return ImmersiveTitleStyle.foreground(this.palette, this.immersive, this.active);
  }

  build() {
    Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
      Row({ space: 5 }) {
        if (this.busy) {
          LoadingProgress().width(19).height(19).color(this.iconInk())
        } else {
          SymbolGlyph(this.glyph).fontSize(18).fontColor([this.iconInk()])
        }
        if (this.caption.length > 0) {
          Text(this.caption).fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
            .fontColor(this.textInk()).maxFontScale(1.2).maxLines(1)
        }
      }
    }
    .height(44).constraintSize({ minWidth: 44 }).borderRadius(Radius.XL)
    .padding({ left: this.caption ? 14 : 0, right: this.caption ? 14 : 0 })
    .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.immersive, this.active))
    .systemMaterial(ImmersiveTitleStyle.material(
      this.palette, this.immersive, this.active, this.reduceMotion
    ))
    .accessibilityText(this.labelText).enabled(!this.busy)
    .clickEffect(ImmersiveTitleStyle.pressEffect(
      this.immersive, this.reduceMotion || this.busy, this.caption ? 'button' : 'icon'
    ))
    .onClick((): void => { this.onPress(); })
  }
}

@Component
export struct SheetHeading {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop titleText: string = '';
  @Prop subtitle: string = '';
  @Prop english: boolean = false;
  @Prop canClose: boolean = true;
  @Prop goBack: boolean = false;
  onClose: () => void = (): void => {};

  @Builder
  navigationButton() {
    Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
      SymbolGlyph(this.goBack ? $r('sys.symbol.chevron_left') : $r('sys.symbol.xmark'))
        .fontSize(16).fontWeight(FontWeight.Medium).fontColor([this.palette.onSurface])
    }
    .id('sheet-close').width(44).height(44).padding(0).backgroundColor(this.palette.block)
    .enabled(this.canClose).accessibilityText(this.goBack ? (this.english ? 'Back' : '返回') :
      (this.english ? 'Close' : '关闭'))
    .clickEffect(LexiMotion.press(this.reduceMotion || !this.canClose, 'icon'))
    .onClick((): void => { this.onClose(); })
  }

  build() {
    Row({ space: 12 }) {
      if (this.goBack) { this.navigationButton() }
      Column({ space: 4 }) {
        Text(this.titleText)
          .fontSize(TypeScale.TITLE_L).fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface)
          .letterSpacing(TypeScale.TRACKING_HEADING)
          .width('100%').maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
          .wordBreak(WordBreak.BREAK_WORD).accessibilityText(this.titleText)
        if (this.subtitle.length > 0) {
          Text(this.subtitle).fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
            .width('100%').wordBreak(WordBreak.BREAK_WORD)
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (!this.goBack) { this.navigationButton() }
    }
    .width('100%').alignItems(VerticalAlign.Center)
  }
}

@Component
export struct SheetAction {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop labelText: string = '';
  @Prop role: 'primary' | 'secondary' | 'destructive' | 'tinted' = 'secondary';
  @Prop available: boolean = true;
  @Prop onPage: boolean = false;
  onPress: () => void = (): void => {};

  private fill(): string {
    if (this.available && this.role === 'primary') { return this.palette.primary; }
    if (this.available && this.role === 'destructive') { return this.palette.errorContainer; }
    if (this.available && this.role === 'tinted') { return this.palette.primarySoft; }
    return this.onPage ? this.palette.card : this.palette.block;
  }

  private ink(): string {
    if (!this.available) { return this.palette.onSurface; }
    if (this.role === 'primary') { return this.palette.onPrimary; }
    if (this.role === 'destructive') { return this.palette.onErrorContainer; }
    if (this.role === 'tinted') { return this.palette.primaryText; }
    return this.palette.onSurface;
  }

  build() {
    Button({ type: ButtonType.Normal }) {
      Text(this.labelText).fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium)
        .fontColor(this.ink()).textAlign(TextAlign.Center).wordBreak(WordBreak.BREAK_WORD)
    }
    .width('100%').constraintSize({ minHeight: 46 })
    .padding({ left: 10, right: 10, top: 10, bottom: 10 }).borderRadius(Radius.L)
    .backgroundColor(this.fill()).enabled(this.available).accessibilityText(this.labelText)
    .clickEffect(LexiMotion.press(this.reduceMotion || !this.available, 'row'))
    .onClick((): void => { this.onPress(); })
  }
}

@Component
export struct DetailValue {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop labelText: string = '';
  @Prop valueText: string = '';
  @Prop valueColor: string = '';
  @Prop copyable: boolean = false;
  @StorageProp('lexiFontScale') fontScale: number = 1;
  @StorageProp('lexiWindowWidthVp') windowWidth: number = 390;

  private stacked(): boolean {
    return this.windowWidth < 350 || this.fontScale > 1.18 || this.valueText.length > 27;
  }

  @Builder
  value() {
    Text(this.valueText)
      .fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium)
      .fontColor(this.valueColor || this.palette.onSurface).fontFeature('"tnum" on')
      .textAlign(this.stacked() ? TextAlign.Start : TextAlign.End)
      .width('100%').wordBreak(WordBreak.BREAK_WORD)
      .copyOption(this.copyable ? CopyOptions.LocalDevice : CopyOptions.None)
  }

  build() {
    if (this.stacked()) {
      Column({ space: 4 }) {
        Text(this.labelText).fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
        this.value()
      }
      .width('100%').alignItems(HorizontalAlign.Start).padding({ top: 8, bottom: 8 })
    } else {
      Row({ space: 10 }) {
        Text(this.labelText).fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
          .constraintSize({ maxWidth: '43%' })
        Column() { this.value() }.layoutWeight(1)
      }
      .width('100%').constraintSize({ minHeight: 38 }).padding({ top: 7, bottom: 7 })
    }
  }
}

@Component
export struct DetailSegment {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop textLabel: string = '';
  @Prop selected: boolean = false;
  @StorageProp('lexiWindowWidthVp') windowWidth: number = 390;
  onSelect: () => void = (): void => {};

  build() {
    Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
      // ArkUI can reapply the native button's theme fill on a parent update. Keep the
      // button transparent and animate only the elevated selection surface inside it.
      Stack() {
        Text(this.textLabel).fontSize(TypeScale.SUB).maxFontScale(this.windowWidth < 350 ? 1.22 : 1.35)
          .fontWeight(this.selected ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.selected ? this.palette.onSurface : this.palette.onSurfaceVariant)
          .textAlign(TextAlign.Center).width('100%')
      }
      .width('100%').constraintSize({ minHeight: 44 }).borderRadius(Radius.S)
      .padding({ left: this.windowWidth < 350 ? 4 : 6, right: this.windowWidth < 350 ? 4 : 6, top: 7, bottom: 7 })
      .backgroundColor(this.selected ? (this.palette.isDark ? this.palette.inset : this.palette.card) : Color.Transparent)
      .border({ width: 0.5, color: this.selected ? this.palette.cardBorder : Color.Transparent })
      .shadow(this.selected ? {
        radius: 6,
        color: this.palette.isDark ? '#38000000' : '#14000000',
        offsetX: 0,
        offsetY: 1.5
      } : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 })
      .animation(LexiMotion.selection(this.reduceMotion))
    }
    .width('100%').padding(0).borderRadius(Radius.S).backgroundColor(Color.Transparent)
    .accessibilityText(this.textLabel)
    .accessibilitySelected(this.selected)
    .clickEffect(LexiMotion.press(this.reduceMotion))
    .onClick((): void => { this.onSelect(); })
  }
}
