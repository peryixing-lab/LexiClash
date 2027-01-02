import { ImmersiveTitleStyle } from '../common/ImmersiveTitleStyle';
import { LexiMotion } from '../common/LexiMotion';
import { Radius, TypeScale } from '../common/DesignTokens';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import type { LocalGroupMove, ReassignedNodes } from '../core/LocalProxyGroups';
import { AppStateStore } from '../store/AppStateStore';

@Component
export struct LocalGroupMoves {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @Prop english: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop data: ReassignedNodes;
  @Prop busy: boolean = false;
  onChoose: (source: number, target: number) => void = (_source: number, _target: number): void => {};
  @State private first: number = 0;
  private readonly pageSize: number = 4;

  private label(index: number): string {
    return String(index + 1) + ' · ' + this.data.groups[index];
  }

  private options(): SelectOption[] {
    return this.data.groups.map((_group: string, index: number): SelectOption => {
      return { value: this.label(index) };
    });
  }

  private description(move: LocalGroupMove): string {
    const heading: string = this.english ? (move.count === 1 ? '1 node' : move.count + ' nodes') :
      move.count + ' 个节点';
    return heading + ' · ' + move.examples.join('、') + (move.examples.length < move.count ? ' …' : '');
  }

  @Builder
  moveRow(move: LocalGroupMove, source: number) {
    Column({ space: 6 }) {
      Text((this.english ? 'From ' : '原组 · ') + move.previous)
        .fontColor(this.palette.onSurface).fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
        .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(this.description(move)).fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
        .maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
      Row({ space: 8 }) {
        Text(this.english ? 'Move to' : '移至').fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
        if (this.data.groups.length > 1) {
          Select(this.options()).id('local-group-move-' + source)
            .selected(move.target).value(this.label(move.target))
            .layoutWeight(1).height(40).borderRadius(Radius.M)
            .backgroundColor(ImmersiveTitleStyle.selectBackground(this.palette, this.liquidGlassEnabled))
            .font({ size: TypeScale.SUB, weight: FontWeight.Medium }).fontColor(this.palette.onSurface)
            .optionFont({ size: TypeScale.SUB }).selectedOptionFont({ size: TypeScale.SUB })
            .menuSystemMaterial(ImmersiveTitleStyle.menuMaterial(this.palette, this.liquidGlassEnabled))
            .systemMaterial(ImmersiveTitleStyle.selectMaterial(
              this.palette, this.liquidGlassEnabled, this.reduceMotion
            ))
            .accessibilityDescription((this.english ? 'Move nodes from ' : '选择替代组 · ') + move.previous)
            .onSelect((target: number): void => {
              if (!this.busy && move.target !== target) { this.onChoose(source, target); }
            })
        } else {
          Text(this.data.destination).layoutWeight(1).fontSize(TypeScale.SUB)
            .fontColor(this.palette.primaryText).fontWeight(FontWeight.Medium)
        }
      }.width('100%')
    }.width('100%').alignItems(HorizontalAlign.Start)
      .padding(12).borderRadius(Radius.M).backgroundColor(this.palette.inset)
  }

  build() {
    Column({ space: 8 }) {
      ForEach(this.data.moves.slice(this.first, this.first + this.pageSize),
        (move: LocalGroupMove, index: number) => {
          this.moveRow(move, this.first + index)
        }, (move: LocalGroupMove, index: number): string =>
          String(this.first + index) + ':' + String(move.target) + ':' + move.previous)
      if (this.data.moves.length > this.pageSize) {
        Row({ space: 8 }) {
          Button(this.english ? 'Previous' : '上一页').fontSize(TypeScale.CAPTION).height(34)
            .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
            .enabled(this.first > 0)
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => { this.first -= this.pageSize; })
          Text((this.first + 1) + '–' + Math.min(this.first + this.pageSize, this.data.moves.length) +
            ' / ' + this.data.moves.length).fontSize(TypeScale.CAPTION)
            .fontColor(this.palette.onSurfaceVariant).textAlign(TextAlign.Center).layoutWeight(1)
          Button(this.english ? 'Next' : '下一页').fontSize(TypeScale.CAPTION).height(34)
            .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
            .enabled(this.first + this.pageSize < this.data.moves.length)
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => { this.first += this.pageSize; })
        }.width('100%')
      }
    }.width('100%').enabled(!this.busy)
  }
}
