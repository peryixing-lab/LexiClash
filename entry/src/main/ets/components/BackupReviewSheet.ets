import { LexiMotion } from '../common/LexiMotion';
import { LengthMetrics } from '@kit.ArkUI';
import { SheetAction, SheetHeading } from './DetailChrome';
import { PresentationStyle } from '../common/PresentationStyle';
import { ReviewChoice, ReviewChoiceRow } from './ReviewChoiceRow';
import { localDateTime } from '../common/LocalTime';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { Radius, TypeScale } from '../common/DesignTokens';
import { LexiLazyDataSource } from '../common/LazyDataSource';
import { BackupProfileRow, BackupReport, BackupReview, RestoreMode } from '../store/BackupPlan';
import { MonitorChoice, MonitorSearchRow } from './MonitorControls';

@Component
export struct BackupReviewSheet {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop english: boolean = false;
  @Prop connected: boolean = false;
  review: BackupReview | null = null;
  onClose: (message: string) => void = (_message: string): void => {};
  onBusy: (busy: boolean) => void = (_busy: boolean): void => {};
  @State mode: RestoreMode = 'copy';
  @State removed: boolean = false;
  @State query: string = '';
  @State selectedCount: number = 0;
  @State visibleCount: number = 0;
  @State allShownSelected: boolean = false;
  @State applying: boolean = false;
  private rows: ReviewChoice[] = [];
  private missing: ReviewChoice[] = [];
  private shown: ReviewChoice[] = [];
  private source: LexiLazyDataSource<ReviewChoice> = new LexiLazyDataSource<ReviewChoice>();
  private scroller: Scroller = new Scroller();
  private active: boolean = false;

  private createRow(record: BackupProfileRow): ReviewChoice {
    let description: string = record.remote ? (this.english ? 'Subscription' : '订阅') :
      (this.english ? 'Local' : '本地');
    description += ' · ' + record.nodes + (this.english ? ' nodes' : ' 个节点');
    if (record.localNodes) {
      description += ' · ' + record.localNodes + (this.english ? ' pinned' : ' 个本地节点');
    }
    if (record.savedChains) {
      description += ' · ' + record.savedChains + (this.english ? ' chain plans' : ' 个链式方案');
    }
    if (record.scopedRules) {
      description += ' · ' + record.scopedRules + (this.english ? ' overrides' : ' 条专属覆写');
    }
    if (record.active) { description += this.english ? ' · Active in backup' : ' · 备份中在用'; }
    let status: string = this.english ? 'New' : '新增';
    if (record.match === 'name') { status = this.english ? 'Same name' : '同名'; }
    if (record.match === 'changed') { status = this.english ? 'Changed' : '有变化'; }
    if (record.match === 'same') { status = this.english ? 'Same content' : '内容相同'; }
    const row: ReviewChoice = new ReviewChoice(record.ordinal, record.label, description, status);
    row.conflict = record.match === 'changed' || record.match === 'name';
    return row;
  }

  aboutToAppear(): void {
    this.active = true;
    const report: BackupReport | undefined = this.review?.report;
    if (!report) { return; }
    this.rows = report.rows.map((item: BackupProfileRow): ReviewChoice => this.createRow(item));
    this.missing = report.removedLabels.map((name: string, index: number): ReviewChoice => {
      const removed: ReviewChoice = new ReviewChoice(-index - 1, name, '', this.english ? 'Removed' : '将移除');
      removed.conflict = true;
      return removed;
    });
    this.filter(false);
  }

  aboutToDisappear(): void { this.active = false; }

  private updateCount(): void {
    this.selectedCount = this.rows.filter((row: ReviewChoice): boolean => row.chosen).length;
    this.allShownSelected = this.shown.length > 0 && this.shown.every((row: ReviewChoice): boolean => row.chosen);
  }

  private filter(reset: boolean = true): void {
    const needle: string = this.query.trim().toLowerCase();
    this.shown = (this.removed ? this.missing : this.rows).filter(
      (row: ReviewChoice): boolean => !needle || row.title.toLowerCase().includes(needle));
    this.visibleCount = this.shown.length;
    this.source.replaceAll(this.shown);
    this.updateCount();
    if (reset && this.shown.length) { this.scroller.scrollToIndex(0); }
  }

  private chooseMode(mode: RestoreMode, removed: boolean = false): void {
    this.mode = mode;
    this.removed = removed;
    this.query = '';
    this.filter();
  }

  private async apply(): Promise<void> {
    if (!this.active || this.applying || !this.review || (this.mode === 'copy' && !this.selectedCount)) { return; }
    this.applying = true;
    this.onBusy(true);
    const selected: number[] = this.rows.filter((row: ReviewChoice): boolean => row.chosen)
      .map((row: ReviewChoice): number => row.ordinal);
    let message: string = this.english ? 'Restore failed.' : '恢复失败。';
    try {
      const error: string = await this.review.apply(this.mode, selected);
      const success: string = this.mode === 'copy' ?
        (this.english ? 'Imported ' + selected.length + ' copies' : '已导入 ' + selected.length + ' 份配置副本') :
        (this.english ? 'Backup restored' : '已恢复整份备份');
      message = error || success;
    } finally {
      this.applying = false;
      this.onBusy(false);
      this.onClose(message);
    }
  }

  private replaceMessage(report: BackupReport): string {
    return this.english ?
      'Replace ' + report.current + ' local profiles with ' + report.rows.length + ' from this backup. ' +
        report.replaced + ' have changed and ' + report.removed + ' will be removed.' :
      '用备份中的 ' + report.rows.length + ' 份配置替换本机 ' + report.current + ' 份，其中 ' +
        report.replaced + ' 份内容有变化，' + report.removed + ' 份将移除。';
  }

  private confirm(report: BackupReport): void {
    if (this.applying) { return; }
    if (this.mode === 'copy') { this.apply(); return; }
    const warning: string = this.english ?
      'This also replaces favorites, routing rules and app settings. Unsaved local version history will be cleared.' :
      '收藏、覆写和应用设置也会替换，本次运行保留的历史版本会清空。';
    this.getUIContext().showAlertDialog(PresentationStyle.choice(this.palette, 'destructive', {
      title: this.english ? 'Replace local data?' : '替换本机数据？',
      message: this.replaceMessage(report) + '\n' + warning,
      primaryButton: { value: this.english ? 'Cancel' : '取消', action: (): void => {} },
      secondaryButton: {
        value: this.english ? 'Replace data' : '确认替换',
        action: (): void => { if (this.mode === 'replace') { this.apply(); } }
      }
    }));
  }

  private metadata(report: BackupReport): string {
    let label: string = report.encrypted ? (this.english ? 'Encrypted' : '加密备份') : (this.english ? 'Plain JSON' : '明文备份');
    if (report.appVersion && report.appVersion !== 'legacy') { label += ' · ' + report.appVersion; }
    if (report.exported) { label += ' · ' + localDateTime(report.exported); }
    return label;
  }

  private counts(report: BackupReport): string {
    return this.english ?
      report.rules + ' overrides · ' + report.favorites + ' favorites · ' + report.chains + ' chains · ' +
        (report.savedChains ? report.savedChains + ' chain plans · ' : '') + report.scheduled + ' auto-updates' :
      report.rules + ' 条覆写 · ' + report.favorites + ' 个收藏 · ' + report.chains + ' 条代理链 · ' +
        (report.savedChains ? report.savedChains + ' 个链式方案 · ' : '') + report.scheduled + ' 个自动更新';
  }

  @Builder
  explanation(report: BackupReport) {
    Column({ space: 5 }) {
      if (this.mode === 'copy') {
        Text(this.english ? 'Keep local profiles and settings. Copies include their own rules, chains and selections. Auto-update is off.' :
          '保留本机配置和设置。副本带入专属覆写、代理链和节点选择，自动更新默认关闭。')
          .fontSize(TypeScale.SUB).fontColor(this.palette.onSurface)
      } else {
        Text(this.replaceMessage(report)).fontSize(TypeScale.SUB).fontColor(this.palette.onSurface)
        Text(this.counts(report)).fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
        Text(this.english ? 'Settings are replaced. Your WebDAV account stays on this device.' :
          '将恢复备份中的设置，保留本机 WebDAV 账户。')
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
        if (this.connected) {
          Text(this.english ? 'The core will reload. Reconnect for new TUN or app routing settings.' :
            '将重载内核配置。TUN 或分应用设置变更需重新连接后生效。')
            .fontSize(TypeScale.CAPTION).fontColor(this.palette.error)
        }
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding(12)
      .backgroundColor(this.palette.block).borderRadius(Radius.M)
  }

  @Builder
  content(report: BackupReport) {
    SheetHeading({
      palette: this.palette, english: this.english, titleText: this.english ? 'Review backup' : '检查备份',
      subtitle: this.metadata(report), canClose: !this.applying, onClose: (): void => { this.onClose(''); }
    })
    Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center,
      space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(6) } }) {
      MonitorChoice({
        palette: this.palette, inset: true, labelText: this.english ? 'Import copies' : '按需导入副本',
        picked: this.mode === 'copy', onPick: (): void => { this.chooseMode('copy'); }
      })
      MonitorChoice({
        palette: this.palette, inset: true, labelText: this.english ? 'Restore all' : '整份恢复',
        picked: this.mode === 'replace', onPick: (): void => { this.chooseMode('replace'); }
      })
    }.width('100%').enabled(!this.applying)
    List({ scroller: this.scroller }) {
      ListItem() {
        Column({ space: 10 }) {
          this.explanation(report)
          if (report.rows.length || this.removed) {
            MonitorSearchRow({
              palette: this.palette, fullWidth: true, inset: true, keyword: this.query,
              placeholderText: this.english ? 'Search profile names' : '搜索配置名称',
              onKeywordChange: (value: string): void => { this.query = value; this.filter(false); }
            })
          }
          Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center, justifyContent: FlexAlign.SpaceBetween,
            space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(5) } }) {
            Text((this.removed ? (this.english ? 'To be removed' : '将移除') : (this.english ? 'In backup' : '备份内')) +
              '  ' + this.visibleCount).fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
              .fontColor(this.palette.onSurface)
            if (this.mode === 'copy' && this.visibleCount) {
              Button(this.allShownSelected ? (this.english ? 'Deselect shown' : '取消选择当前结果') :
                (this.english ? 'Select shown' : '全选当前结果'))
                .height(44).borderRadius(Radius.M).fontSize(TypeScale.SUB).fontColor(this.palette.primaryText)
                .backgroundColor(this.palette.primarySoft)
                .clickEffect(LexiMotion.press(this.reduceMotion))
                .onClick((): void => {
                  const select: boolean = !this.allShownSelected;
                  for (const row of this.shown) { row.chosen = select; }
                  this.updateCount();
                })
            } else if (this.mode === 'replace' && report.removed) {
              Button(this.removed ? (this.english ? 'Show backup' : '查看备份内配置') :
                (this.english ? 'Show removals' : '查看将移除的配置'))
                .height(44).borderRadius(Radius.M).fontSize(TypeScale.SUB).fontColor(this.palette.primaryText)
                .backgroundColor(this.palette.primarySoft)
                .clickEffect(LexiMotion.press(this.reduceMotion))
                .onClick((): void => { this.chooseMode('replace', !this.removed); })
            }
          }.width('100%')
          if (!this.visibleCount) {
            Text(!report.rows.length && !this.removed ?
              (this.english ? 'This backup contains no profiles.' : '这份备份中没有配置。') :
              (this.english ? 'No matching profiles' : '没有匹配的配置'))
              .fontColor(this.palette.onSurfaceVariant).fontSize(TypeScale.BODY).padding(12)
          }
        }.width('100%').padding({ bottom: 8 })
      }
      LazyForEach(this.source, (row: ReviewChoice) => {
        ListItem() {
          ReviewChoiceRow({
            row: row, palette: this.palette, english: this.english, selectable: this.mode === 'copy',
            onToggle: (): void => { row.chosen = !row.chosen; this.updateCount(); }
          })
        }
      }, (row: ReviewChoice): string => this.mode + '_' + row.ordinal)
    }.width('100%').layoutWeight(1).enabled(!this.applying).divider({ strokeWidth: 0.5, color: this.palette.divider })
    SheetAction({
      palette: this.palette, role: this.mode === 'copy' ? 'primary' : 'destructive',
      labelText: this.applying ? (this.english ? 'Applying…' : '正在恢复…') :
        (this.mode === 'copy' ? (this.english ? 'Import copies · ' : '导入副本 · ') + this.selectedCount :
          (this.english ? 'Review replacement' : '确认整份恢复')),
      available: !this.applying && (this.mode === 'replace' || this.selectedCount > 0),
      onPress: (): void => { this.confirm(report); }
    })
  }

  build() {
    Column({ space: 12 }) {
      if (this.review?.report) {
        this.content(this.review.report)
      }
    }.width('100%').height('100%').padding({ left: 18, right: 18, top: 14, bottom: 24 })
  }
}
