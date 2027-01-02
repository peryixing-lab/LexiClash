import { LexiMotion } from '../common/LexiMotion';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { Radius, TypeScale } from '../common/DesignTokens';

@Observed
export class ReviewChoice {
  ordinal: number;
  title: string;
  detail: string;
  status: string;
  chosen: boolean = false;
  conflict: boolean = false;

  constructor(ordinal: number, title: string, detail: string, status: string) {
    this.ordinal = ordinal;
    this.title = title;
    this.detail = detail;
    this.status = status;
  }
}

@Component
export struct ReviewChoiceRow {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @ObjectLink row: ReviewChoice;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop selectable: boolean = true;
  @Prop english: boolean = false;
  onToggle: () => void = (): void => {};

  build() {
    Row({ space: 12 }) {
      if (this.selectable) {
        Stack() {
          if (this.row.chosen) {
            SymbolGlyph($r('sys.symbol.checkmark')).fontSize(14).fontColor([this.palette.onPrimary])
          }
        }.width(23).height(23).borderRadius(12)
          .backgroundColor(this.row.chosen ? this.palette.primary : this.palette.card)
          .border({ color: this.row.chosen ? this.palette.primary : this.palette.onSurfaceVariant, width: 1 })
      }
      Column({ space: 4 }) {
        Text(this.row.title).fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium)
          .fontColor(this.palette.onSurface).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.row.detail) {
          Text(this.row.detail).fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
        }
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      Text(this.row.status).fontSize(TypeScale.MICRO).fontWeight(FontWeight.Medium)
        .fontColor(this.row.conflict ? this.palette.onWarnContainer : this.palette.primaryText)
        .backgroundColor(this.row.conflict ? this.palette.warnContainer : this.palette.primarySoft)
        .padding({ top: 4, bottom: 4, left: 8, right: 8 }).borderRadius(Radius.S)
    }.width('100%').padding({ top: 13, bottom: 13, left: 2, right: 2 })
      .accessibilityGroup(true).accessibilitySelected(this.selectable && this.row.chosen)
      .accessibilityDescription(!this.selectable ? '' : (this.row.chosen ?
        (this.english ? 'Selected' : '已选中') : (this.english ? 'Not selected' : '未选中')))
      .clickEffect(LexiMotion.press(this.reduceMotion || !this.selectable, 'row'))
      .onClick((): void => { if (this.selectable) { this.onToggle(); } })
  }
}
