import { LexiMotion } from '../common/LexiMotion';
import { PresentationStyle } from '../common/PresentationStyle';
import { Radius, TypeScale } from '../common/DesignTokens';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import type { ChoiceIssue, ChoiceReport, ChoiceReview, UnavailableChoice } from '../core/SavedChoices';
import { AppStateStore } from '../store/AppStateStore';

@Component
export struct SavedChoicePanel {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop profileId: string = '';
  @Prop english: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  private store: AppStateStore = AppStateStore.getInstance();
  private review: ChoiceReview | null = null;
  private generation: number = 0;
  private readonly pageSize: number = 4;
  @State private total: number = 0;
  @State private page: number = 0;
  @State private checking: boolean = false;
  @State private forgotten: boolean = false;
  @State private error: string = '';
  @State private report: ChoiceReport | null = null;

  aboutToAppear(): void {
    this.total = this.store.countSavedChoices(this.profileId);
  }

  aboutToDisappear(): void {
    this.generation++;
    this.review = null;
  }

  private async inspect(): Promise<void> {
    if (this.checking) { return; }
    const id: number = ++this.generation;
    this.checking = true;
    this.report = null;
    this.review = null;
    this.error = '';
    this.page = 0;
    this.forgotten = false;
    try {
      const result: ChoiceReview | null = await this.store.reviewSavedChoices(this.profileId);
      if (id !== this.generation) { return; }
      if (!result) {
        this.error = this.english ? 'Choices changed. Run the check again.' : '选择已变化，请重新检查。';
        return;
      }
      this.review = result;
      this.report = result.report;
      this.total = result.report.checked;
    } catch (_error) {
      if (id === this.generation) {
        this.error = this.english ? 'Unable to verify saved choices. Nothing was removed.' : '无法核对选择，记录已保留。';
      }
    } finally {
      if (id === this.generation) { this.checking = false; }
    }
  }

  private change(undo: boolean): void {
    if (this.review === null) { return; }
    this.error = undo ? this.review.undo() : this.review.forget();
    if (!this.error) {
      this.total = this.store.countSavedChoices(this.profileId);
      this.forgotten = !undo;
      if (undo) { this.inspect(); }
    }
  }

  private confirm(): void {
    const size: number = this.report?.unavailable.length ?? 0;
    if (!size || this.checking || this.forgotten) { return; }
    const id: number = this.generation;
    this.getUIContext().showAlertDialog(PresentationStyle.choice(this.palette, 'destructive', {
      title: this.english ? 'Forget unavailable choices?' : '清除失效选择？',
      message: this.english ? 'Remove ' + size + ' saved choices from this profile. Nodes, favorites and chains stay. ' +
        'A returning node will no longer be selected from this history. You can undo before closing profile details.' :
        '仅清除此配置中的 ' + size + ' 项失效选择。节点、收藏和代理链会保留。原节点恢复后不会再按这些记录选回。关闭详情前可撤销。',
      primaryButton: { value: this.english ? 'Cancel' : '取消', action: (): void => {} },
      secondaryButton: { value: this.english ? 'Forget' : '确认清除', action: (): void => {
        if (id === this.generation) { this.change(false); }
      } }
    }));
  }

  private reason(kind: ChoiceIssue): string {
    if (kind === 'group') { return this.english ? 'Group missing' : '策略组已移除'; }
    if (kind === 'member') { return this.english ? 'No longer in this group' : '已移出原策略组'; }
    return this.english ? 'Node missing' : '节点已移除';
  }

  private rows(): UnavailableChoice[] {
    const start: number = this.page * this.pageSize;
    return this.report?.unavailable.slice(start, start + this.pageSize) ?? [];
  }

  private summary(): string {
    if (!this.report) { return ''; }
    const missing: number = this.report.unavailable.length;
    const valid: number = this.report.checked - missing - this.report.unknown;
    return this.english ? 'Matched ' + valid + ' · Unavailable ' + missing + ' · Unverified ' + this.report.unknown :
      '已匹配 ' + valid + ' · 失效 ' + missing + ' · 未确认 ' + this.report.unknown;
  }

  build() {
    if (this.total > 0 || this.forgotten || this.error) {
      Column({ space: 10 }) {
        Row({ space: 8 }) {
          Text((this.english ? 'Saved choices · ' : '节点选择记录 · ') + this.total)
            .fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium)
            .fontColor(this.palette.onSurface).layoutWeight(1)
          if (this.forgotten) {
            Button(this.english ? 'Undo' : '撤销清除').fontSize(TypeScale.SUB).height(34)
              .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
              .clickEffect(LexiMotion.press(this.reduceMotion))
              .onClick((): void => { this.change(true); })
          } else if (this.checking) {
            LoadingProgress().width(22).height(22).color(this.palette.primary)
          } else {
            Button(this.english ? 'Check' : '本地检查').fontSize(TypeScale.SUB).height(34)
              .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
              .clickEffect(LexiMotion.press(this.reduceMotion))
              .onClick((): void => { this.inspect(); })
          }
        }.width('100%')
        if (this.forgotten) {
          Text(this.english ? 'Unavailable choices removed. Undo before closing details.' :
            '已清除失效记录，关闭详情前可以撤销。').fontSize(TypeScale.SUB).fontColor(this.palette.primaryText)
        } else if (this.report) {
          Text(this.summary()).fontSize(TypeScale.SUB).fontColor(this.palette.onSurface)
          if (this.report!.unknown > 0) {
            Text(this.english ? 'Unverified entries may use providers or advanced YAML. They will be kept.' :
              '动态提供者或复杂 YAML 可能无法在本地核对，未确认的记录会保留。')
              .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
          }
          ForEach(this.rows(), (item: UnavailableChoice) => {
            Column({ space: 5 }) {
              Text(item.group + ' → ' + item.node).fontSize(TypeScale.SUB).fontColor(this.palette.onSurface)
                .maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(this.reason(item.reason)).fontSize(TypeScale.CAPTION).fontColor(this.palette.error)
            }.width('100%').alignItems(HorizontalAlign.Start).padding(10)
              .backgroundColor(this.palette.inset).borderRadius(Radius.S)
          }, (item: UnavailableChoice): string => JSON.stringify(item))
          if (this.report!.unavailable.length > this.pageSize) {
            Row({ space: 10 }) {
              Button(this.english ? 'Previous' : '上一页').fontSize(TypeScale.SUB).height(32)
                .backgroundColor(this.palette.inset).fontColor(this.palette.onSurface)
                .enabled(this.page > 0)
                .clickEffect(LexiMotion.press(this.reduceMotion))
                .onClick((): void => { this.page--; })
              Text((this.page + 1) + ' / ' + Math.ceil(this.report!.unavailable.length / this.pageSize))
                .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
              Button(this.english ? 'Next' : '下一页').fontSize(TypeScale.SUB).height(32)
                .backgroundColor(this.palette.inset).fontColor(this.palette.onSurface)
                .enabled((this.page + 1) * this.pageSize < this.report!.unavailable.length)
                .clickEffect(LexiMotion.press(this.reduceMotion))
                .onClick((): void => { this.page++; })
            }.width('100%').justifyContent(FlexAlign.Center)
          }
          if (this.report!.unavailable.length > 0) {
            Button((this.english ? 'Forget unavailable · ' : '清除全部失效记录 · ') + this.report!.unavailable.length)
              .fontSize(TypeScale.SUB).height(38).width('100%').fontColor(this.palette.error)
              .backgroundColor(this.palette.errorContainer)
              .clickEffect(LexiMotion.press(this.reduceMotion))
              .onClick((): void => { this.confirm(); })
          }
        }
        if (this.error) {
          Text(this.error).fontSize(TypeScale.SUB).fontColor(this.palette.error)
        }
      }.width('100%').alignItems(HorizontalAlign.Start).padding(14)
        .backgroundColor(this.palette.block).borderRadius(Radius.M)
    }
  }
}
