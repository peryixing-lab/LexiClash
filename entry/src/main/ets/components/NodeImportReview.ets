import { LexiMotion } from '../common/LexiMotion';
import { LengthMetrics } from '@kit.ArkUI';
import { SheetAction, SheetHeading } from './DetailChrome';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { Radius, TypeScale } from '../common/DesignTokens';
import { LexiLazyDataSource } from '../common/LazyDataSource';
import { NodeImportPlan, NodeImportRow } from '../core/NodeImports';
import { MonitorChoice, MonitorSearchRow } from './MonitorControls';
import { ReviewChoice, ReviewChoiceRow } from './ReviewChoiceRow';

@Component
export struct NodeImportReview {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop english: boolean = false;
  @Prop actionLabel: string = '';
  plan: NodeImportPlan | null = null;
  onCancel: () => void = (): void => {};
  onApply: (indices: number[]) => Promise<string> = async (_indices: number[]): Promise<string> => '';
  @State private applying: boolean = false;
  @State private error: string = '';
  @State private query: string = '';
  @State private renamedOnly: boolean = false;
  @State private selectedCount: number = 0;
  @State private visibleCount: number = 0;
  @State private allVisible: boolean = false;
  private rows: ReviewChoice[] = [];
  private visibleRows: ReviewChoice[] = [];
  private source: LexiLazyDataSource<ReviewChoice> = new LexiLazyDataSource<ReviewChoice>();
  private scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    if (!this.plan) { return; }
    this.rows = this.plan.rows.map((item: NodeImportRow): ReviewChoice => {
      let description: string = item.protocol.toUpperCase();
      if (item.line) {
        description += ' · ' + (this.english ? 'Line ' + item.line : '第 ' + item.line + ' 行');
      }
      const row: ReviewChoice = new ReviewChoice(item.index, item.label, description,
        item.renamed ? (this.english ? 'Renamed' : '已重命名') : (this.english ? 'New' : '新增'));
      row.chosen = true;
      row.conflict = item.renamed;
      return row;
    });
    this.applyFilter(false);
  }

  private updateCount(): void {
    this.selectedCount = this.rows.filter((row: ReviewChoice): boolean => row.chosen).length;
    this.allVisible = !!this.visibleRows.length && this.visibleRows.every((row: ReviewChoice): boolean => row.chosen);
  }

  private applyFilter(scroll: boolean = true): void {
    const query: string = this.query.trim().toLowerCase();
    this.visibleRows = this.rows.filter((row: ReviewChoice): boolean =>
      (!this.renamedOnly || row.conflict) &&
      (!query || row.title.toLowerCase().includes(query) || row.detail.toLowerCase().includes(query)));
    this.visibleCount = this.visibleRows.length;
    this.source.replaceAll(this.visibleRows);
    this.updateCount();
    if (scroll && this.visibleRows.length) { this.scroller.scrollToIndex(0); }
  }

  private async apply(): Promise<void> {
    if (this.applying || !this.plan || this.selectedCount === 0) { return; }
    this.applying = true;
    this.error = '';
    try {
      const indices: number[] = this.rows.filter((row: ReviewChoice): boolean => row.chosen)
        .map((row: ReviewChoice): number => row.ordinal);
      this.error = await this.onApply(indices);
    } catch (_error) {
      this.error = this.english ? 'Import failed. Review the input and try again.' : '导入失败，请检查输入后重试。';
    } finally {
      this.applying = false;
    }
  }

  private invalidLines(plan: NodeImportPlan): string {
    const list: string = plan.rejected.slice(0, 10).join(this.english ? ', ' : '、') +
      (plan.rejected.length > 10 ? '…' : '');
    return this.english ? (plan.rejected.length === 1 ? 'Skipping invalid line ' + list + '.' :
      'Skipping ' + plan.rejected.length + ' invalid lines (' + list + ').') :
      '将跳过 ' + plan.rejected.length + ' 行无效内容（第 ' + list + ' 行）。';
  }

  @Builder
  summaryPanel(plan: NodeImportPlan) {
    Column({ space: 6 }) {
      Text(plan.destination).fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium).maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor(this.palette.onSurface)
      Text(this.english ? (plan.rows.length === 1 ? 'Review one node.' :
        'Review ' + plan.rows.length + ' nodes. Original order will be kept.') :
        '共 ' + plan.rows.length + ' 个有效节点，按输入顺序导入。')
        .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
      if (plan.renamed) {
        Text(this.english ? 'Numbered names keep existing nodes and groups intact.' :
          '重名节点已加编号，原有节点和策略组保持不变。')
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
      }
      if (plan.rejected.length) {
        Text(this.invalidLines(plan)).fontColor(this.palette.error).fontSize(TypeScale.CAPTION)
      }
    }.width('100%').alignItems(HorizontalAlign.Start).backgroundColor(this.palette.block).padding(12).borderRadius(Radius.M)
  }

  @Builder
  controls(plan: NodeImportPlan) {
    Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center,
      space: { main: LengthMetrics.vp(7), cross: LengthMetrics.vp(6) } }) {
      if (plan.renamed) {
        MonitorChoice({
          palette: this.palette, inset: true, compact: true, labelText: this.english ? 'All' : '全部',
          picked: !this.renamedOnly, onPick: (): void => { this.renamedOnly = false; this.applyFilter(); }
        })
        MonitorChoice({
          palette: this.palette, inset: true, compact: true,
          labelText: (this.english ? 'Renamed ' : '重名 ') + plan.renamed,
          picked: this.renamedOnly, onPick: (): void => { this.renamedOnly = true; this.applyFilter(); }
        })
      } else {
        Text(this.visibleCount + (this.english ? (this.visibleCount === 1 ? ' match' : ' matches') : ' 项结果'))
          .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
      }
      if (this.visibleCount) {
        Button(this.allVisible ? (this.english ? 'Deselect shown' : '取消选择当前结果') :
          (this.english ? 'Select shown' : '全选当前结果'))
          .height(44).borderRadius(Radius.M).fontSize(TypeScale.SUB).fontColor(this.palette.primaryText)
          .backgroundColor(this.palette.primarySoft)
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => {
            const value: boolean = !this.allVisible;
            for (const row of this.visibleRows) { row.chosen = value; }
            this.updateCount();
          })
      }
    }.width('100%')
  }

  build() {
    Column({ space: 12 }) {
      SheetHeading({
        palette: this.palette, english: this.english, titleText: this.english ? 'Review nodes' : '检查导入节点',
        canClose: !this.applying, onClose: (): void => { this.onCancel(); }
      })
      List({ scroller: this.scroller }) {
        ListItem() {
          Column({ space: 10 }) {
            if (this.plan) { this.summaryPanel(this.plan) }
            MonitorSearchRow({
              palette: this.palette, inset: true, fullWidth: true, keyword: this.query,
              placeholderText: this.english ? 'Search names or protocols' : '搜索节点名或协议',
              shortPlaceholder: this.english ? 'Search nodes' : '搜索节点',
              onKeywordChange: (value: string): void => { this.query = value; this.applyFilter(false); }
            })
            if (this.plan) { this.controls(this.plan) }
            if (!this.visibleCount) {
              Text(this.english ? 'No matching nodes' : '没有符合条件的节点')
                .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant).padding(14)
            }
          }.width('100%').padding({ bottom: 10 })
        }
        LazyForEach(this.source, (row: ReviewChoice) => {
          ListItem() {
            ReviewChoiceRow({ row: row, palette: this.palette, english: this.english,
              onToggle: (): void => { row.chosen = !row.chosen; this.updateCount(); }
            })
          }
        }, (row: ReviewChoice): string => String(row.ordinal))
      }.width('100%').layoutWeight(1).divider({ strokeWidth: 0.5, color: this.palette.divider }).enabled(!this.applying)
      if (this.error) {
        Text(this.error).fontSize(TypeScale.CAPTION).fontColor(this.palette.error).width('100%').maxLines(3)
      }
      SheetAction({
        palette: this.palette, role: 'primary', available: !this.applying && this.selectedCount > 0,
        labelText: this.applying ? (this.english ? 'Importing…' : '正在导入…') : this.actionLabel + ' · ' + this.selectedCount,
        onPress: (): void => { this.apply(); }
      })
    }.width('100%').height('100%')
      .padding({ top: 14, left: 18, right: 18, bottom: 24 })
  }
}
