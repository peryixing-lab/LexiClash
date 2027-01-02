import { LexiMotion } from '../common/LexiMotion';
import { Radius, TypeScale } from '../common/DesignTokens';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { BackupExtension, BackupPage, backupPage } from '../core/BackupFile';
import { MonitorChoice, MonitorSearchRow } from './MonitorControls';

@Component
export struct WebdavBackupList {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop english: boolean = false;
  @Prop busy: boolean = false;
  @Prop @Watch('refresh') names: string[] = [];
  onReview: (filename: string) => void = (_filename: string): void => {};
  @State keyword: string = '';
  @State kind: BackupExtension = 'all';
  @State result: BackupPage = { names: [], page: 0, pages: 0, total: 0 };

  aboutToAppear(): void { this.refresh(); }

  private refresh(): void {
    this.result = backupPage(this.names, this.keyword, this.kind, this.result.page);
  }

  private select(kind: BackupExtension): void {
    this.kind = kind;
    this.result = backupPage(this.names, this.keyword, kind, 1);
  }

  @Builder
  filterButton(kind: BackupExtension, label: string) {
    MonitorChoice({
      palette: this.palette, picked: this.kind === kind, inset: true, labelText: label, compact: true,
      onPick: (): void => { this.select(kind); }
    })
  }

  @Builder
  pager() {
    Row({ space: 10 }) {
      Button(this.english ? 'Previous' : '上一页')
        .height(32).fontSize(TypeScale.CAPTION).fontColor(this.palette.primaryText)
        .backgroundColor(this.palette.primarySoft).enabled(this.result.page > 1 && !this.busy)
        .clickEffect(LexiMotion.press(this.reduceMotion))
        .onClick((): void => {
          this.result = backupPage(this.names, this.keyword, this.kind, this.result.page - 1);
        })
      Text(this.result.page + ' / ' + this.result.pages)
        .layoutWeight(1).textAlign(TextAlign.Center).fontSize(TypeScale.SUB)
        .fontFeature('"tnum" on').fontColor(this.palette.onSurfaceVariant)
      Button(this.english ? 'Next' : '下一页')
        .height(32).fontSize(TypeScale.CAPTION).fontColor(this.palette.primaryText)
        .backgroundColor(this.palette.primarySoft).enabled(this.result.page < this.result.pages && !this.busy)
        .clickEffect(LexiMotion.press(this.reduceMotion))
        .onClick((): void => {
          this.result = backupPage(this.names, this.keyword, this.kind, this.result.page + 1);
        })
    }.width('100%')
  }

  build() {
    Column({ space: 9 }) {
      Text((this.english ? 'Cloud backups' : '云端备份文件') + '  ' + this.result.total + ' / ' + this.names.length)
        .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium).fontColor(this.palette.onSurfaceVariant)
      if (this.names.length > 10 || this.keyword || this.kind !== 'all') {
        MonitorSearchRow({
          palette: this.palette, fullWidth: true, inset: true, keyword: this.keyword,
          placeholderText: this.english ? 'Search filenames or dates' : '搜索文件名或日期',
          onKeywordChange: (value: string): void => { this.keyword = value; this.select(this.kind); }
        })
        Row({ space: 7 }) {
          this.filterButton('all', this.english ? 'All' : '全部')
          this.filterButton('yybackup', '.yybackup')
          this.filterButton('json', '.json')
        }
      }
      if (this.result.pages > 1) { this.pager() }
      if (this.result.total === 0) {
        Text(this.english ? 'No matching files' : '没有匹配的备份文件')
          .width('100%').textAlign(TextAlign.Center).fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
          .padding({ top: 8, bottom: 8 })
      }
      ForEach(this.result.names, (fileName: string) => {
        Row({ space: 9 }) {
          SymbolGlyph($r('sys.symbol.icloud')).fontSize(15).fontColor([this.palette.primary])
          Text(fileName).fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurface)
            .wordBreak(WordBreak.BREAK_ALL).layoutWeight(1)
          Button(this.english ? 'Review' : '预览恢复')
            .fontSize(TypeScale.CAPTION).fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
            .padding({ left: 10, right: 10 }).height(34).enabled(!this.busy)
            .accessibilityText((this.english ? 'Review ' : '预览恢复 ') + fileName)
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => { this.onReview(fileName); })
        }.width('100%').padding({ left: 10, right: 10, top: 7, bottom: 7 })
          .backgroundColor(this.palette.block).borderRadius(Radius.M)
      }, (name: string): string => name)
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
