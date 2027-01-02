import { LexiMotion } from '../common/LexiMotion';
import { PresentationStyle } from '../common/PresentationStyle';
import { Radius, TypeScale } from '../common/DesignTokens';
import { LexiLazyDataSource } from '../common/LazyDataSource';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { WORKSPACE_TOOL_MAX_WIDTH } from '../common/WorkspaceLayout';
import { ProfileSummary } from '../core/ProfileSummary';
import { ProfileVersions } from '../core/ProfileVersions';
import { localDateTime } from '../common/LocalTime';
import type {
  SubscriptionChange, SubscriptionChangeKind, SubscriptionCounts, SubscriptionReport, SubscriptionReview
} from '../core/SubscriptionDiff';
import { AppStateStore } from '../store/AppStateStore';
import type { LocalGroupMove } from '../core/LocalProxyGroups';
import { LocalGroupMoves } from './LocalGroupMoves';

type PreviewFilter = 'all' | SubscriptionChangeKind;

@Component
export struct SubscriptionPreview {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop profileId: string = '';
  @Prop english: boolean = false;
  @Prop versionId: number = 0;
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  onBusy: (busy: boolean) => void = (): void => {};
  onReviewOverrides: () => void = (): void => {};
  onClose: (applied: boolean) => void = (): void => {};
  @State loading: boolean = true;
  @State applying: boolean = false;
  @State private assigning: boolean = false;
  @State private comparison: number = 0;
  @State failure: string = '';
  @State report: SubscriptionReport | null = null;
  @State keyword: string = '';
  @State kind: PreviewFilter = 'all';
  @State resultCount: number = 0;
  private source: LexiLazyDataSource<SubscriptionChange> = new LexiLazyDataSource<SubscriptionChange>();
  private pending: SubscriptionReview | null = null;
  private requestId: number = 0;

  aboutToAppear(): void {
    this.loadPreview();
  }

  aboutToDisappear(): void {
    this.requestId++;
    this.pending = null;
  }

  private async loadPreview(): Promise<void> {
    const request: number = ++this.requestId;
    this.loading = true;
    this.failure = '';
    this.pending = null;
    this.report = null;
    this.kind = 'all';
    this.keyword = '';
    try {
      const store: AppStateStore = AppStateStore.getInstance();
      const review: SubscriptionReview = this.versionId > 0 ?
        await store.previewProfileVersionAsync(this.profileId, this.versionId) : await store.previewSubscriptionAsync(this.profileId);
      if (request !== this.requestId) { return; }
      this.pending = review;
      this.report = review.report;
      this.filter();
    } catch (error) {
      if (request === this.requestId) {
        this.failure = (error as Error).message || (this.english ? 'Preview failed' : '预览失败');
      }
    } finally {
      if (request === this.requestId) { this.loading = false; }
    }
  }

  private confirm(): void {
    if (this.assigning || this.applying || !this.pending) { return; }
    if (this.report?.reassigned) {
      const confirmation: SubscriptionReview = this.pending;
      this.getUIContext().showAlertDialog(PresentationStyle.choice(this.palette, 'normal', {
        title: this.english ? 'Change the local node group?' : '更改本地节点的策略组？',
        message: this.groupChange(this.report),
        primaryButton: { value: this.english ? 'Cancel' : '取消', action: (): void => {} },
        secondaryButton: { value: this.english ? 'Move and update' : '调整并更新', action: (): void => {
          if (this.pending === confirmation) { this.accept(true); }
        } }
      }));
      return;
    }
    if (this.report?.restore && !this.report.restore.canUndo) {
      this.getUIContext().showAlertDialog(PresentationStyle.choice(this.palette, 'destructive', {
        title: this.english ? 'Restore without undo?' : '确认恢复且不保留当前版本？',
        message: this.english ? 'This profile is too large to keep in memory. The current configuration cannot be recovered from history.' :
          '当前配置超过历史容量上限，恢复后无法通过历史记录撤销。',
        primaryButton: { value: this.english ? 'Cancel' : '取消', action: (): void => {} },
        secondaryButton: { value: this.english ? 'Restore' : '确认恢复', action: (): void => { this.accept(); } }
      }));
      return;
    }
    this.accept();
  }

  private groupChange(report: SubscriptionReport): string {
    if (!report.reassigned) { return ''; }
    if (report.reassigned.moves.length > 1) {
      const targets: string[] = report.reassigned.groups;
      const lines: string[] = report.reassigned.moves.slice(0, 4).map((move: LocalGroupMove): string =>
        move.previous + ' → ' + targets[move.target] + ' · ' + move.count);
      if (report.reassigned.moves.length > lines.length) {
        lines.push((this.english ? 'Other groups · ' : '其他组 · ') + (report.reassigned.moves.length - lines.length));
      }
      return (this.english ? 'Move ' + report.reassigned.count + ' local nodes. Future updates will use the new groups.' :
        '原组已不可用，需为 ' + report.reassigned.count + ' 个本地节点调整分组，后续更新沿用新组。') +
        '\n' + lines.join('\n');
    }
    const count: string = report.reassigned.count === 1 ? '1 local node' : report.reassigned.count + ' local nodes';
    return this.english ? 'The previous group is unavailable. Move ' + count +
      ' to “' + report.reassigned.destination + '” for this and future updates.' :
      '原策略组已移除或不再支持手动选择。此次更新将把 ' + report.reassigned.count + ' 个本地节点移到「' +
      report.reassigned.destination + '」，后续更新沿用该组。';
  }

  private async chooseGroup(source: number, target: number): Promise<void> {
    if (this.applying || this.assigning || !this.pending?.reassign) { return; }
    const request: number = ++this.requestId;
    this.assigning = true;
    try {
      const next: SubscriptionReview = await this.pending.reassign(source, target);
      if (request !== this.requestId) { return; }
      this.pending = next;
      this.comparison++;
      this.report = next.report;
      this.filter();
    } catch (error) {
      if (request !== this.requestId) { return; }
      this.pending = null;
      this.failure = (error as Error).message || (this.english ? 'Could not update the preview.' : '无法重新比较配置。');
    } finally {
      if (request === this.requestId) { this.assigning = false; }
    }
  }

  private actionText(): string {
    if (this.assigning) { return this.english ? 'Comparing…' : '正在重新比较…'; }
    if (this.applying) { return this.english ? 'Applying…' : '应用中…'; }
    if (this.versionId > 0) { return this.english ? 'Restore version' : '恢复此版本'; }
    if (this.report?.contentChanged) { return this.english ? 'Apply update' : '应用更新'; }
    return this.english ? 'Refresh details' : '刷新订阅信息';
  }

  private async accept(confirmReassignment: boolean = false): Promise<void> {
    if (!this.pending || this.applying || this.assigning) { return; }
    const current: SubscriptionReview = this.pending;
    const request: number = this.requestId;
    this.pending = null;
    this.applying = true;
    this.onBusy(true);
    let message: string = '';
    try {
      message = await current.apply(confirmReassignment);
    } catch (_error) {
      message = this.english ? 'Update failed. Preview again.' : '更新失败，请重新预览。';
    } finally {
      if (request === this.requestId) {
        this.applying = false;
        this.onBusy(false);
      }
    }
    if (request !== this.requestId) { return; }
    if (message) { this.failure = message; }
    else { this.onClose(true); }
  }

  private filter(): void {
    if (!this.report) { return; }
    const query: string = this.keyword.trim().toLowerCase();
    const rows: SubscriptionChange[] = this.report.changes.filter((item: SubscriptionChange): boolean =>
      (this.kind === 'all' || this.kind === item.kind) && (!query || item.name.toLowerCase().includes(query)));
    this.source.replaceAll(rows);
    this.resultCount = rows.length;
  }

  private label(kind: PreviewFilter): string {
    if (kind === 'add') { return this.english ? 'Added' : '新增'; }
    if (kind === 'remove') { return this.english ? 'Removed' : '移除'; }
    if (kind === 'edit') { return this.english ? 'Changed' : '修改'; }
    return this.english ? 'All' : '全部';
  }

  private used(counts: SubscriptionCounts): string {
    if (!counts.hasUsage) { return '—'; }
    return ThemeManager.formatBytes(counts.usedBytes);
  }

  private date(seconds: number): string {
    if (!(seconds > 0)) { return '—'; }
    const d: Date = new Date(seconds * 1000);
    if (isNaN(d.getTime())) { return '—'; }
    return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' +
      String(d.getDate()).padStart(2, '0');
  }

  private summaryText(report: SubscriptionReport): string {
    if (report.missingTargets.length) {
      return this.english ? 'Resolve the conflict before applying. Your profile is unchanged.' : '请先处理冲突，当前配置保持不变。';
    }
    if (!report.contentChanged) {
      return this.english ? 'Same configuration. Only subscription details will refresh.' : '配置内容相同，仅刷新订阅信息。';
    }
    if (report.changedRules) {
      return this.english ? 'Routing rules changed. Review before applying.' : '分流规则有变化，请确认后再应用。';
    }
    if (report.changes.length === 0) {
      return this.english ? 'Other configuration text changed.' : '配置中有其他文本变化。';
    }
    return this.english ? 'Compared by name. Renames appear as a removal and an addition.' :
      '按名称比较，重命名会显示为移除和新增。';
  }

  @Builder
  compareRow(label: string, previous: string, next: string) {
    Row({ space: 6 }) {
      Text(label).fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant).layoutWeight(0.8)
      Text(previous).fontSize(TypeScale.SUB).fontColor(this.palette.onSurface)
        .layoutWeight(1.15).textAlign(TextAlign.End)
      Text(next).fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
        .fontColor(previous === next ? this.palette.onSurface : this.palette.primaryText)
        .layoutWeight(1.15).textAlign(TextAlign.End)
    }.width('100%')
  }

  @Builder
  summary(report: SubscriptionReport) {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Text(report.label).fontSize(TypeScale.TITLE).fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface).layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(report.restore ? ProfileVersions.action(report.restore.version.before, this.english) :
          (report.viaProxy ? (this.english ? 'Via proxy' : '代理下载') : (this.english ? 'Direct' : '直连下载')))
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
      }.width('100%')
      if (report.restore) {
        Text((this.english ? 'Saved ' : '保存于 ') + localDateTime(report.restore.version.savedAt, true))
          .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
        Text(report.restore.remote ? (this.english ?
          'Restores YAML and local nodes. Your name, quota, expiry and update schedule stay current. Future updates still run.' :
          '恢复当时的 YAML 和本地节点，保留当前名称、用量、到期时间和更新策略。后续订阅更新照常执行。') :
          (this.english ? 'Restores the earlier YAML. Your display name and overrides stay current.' :
            '恢复当时的 YAML，保留当前名称和覆写规则。'))
          .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
        if (!report.restore.canUndo) {
          Text(this.english ? 'Current version exceeds the history limit. You cannot undo this restore.' :
            '当前配置超过历史容量上限，本次恢复无法撤销。')
            .fontSize(TypeScale.SUB).fontColor(this.palette.onWarnContainer)
            .padding(10).backgroundColor(this.palette.warnContainer).borderRadius(Radius.S)
        }
      }
      if (this.report?.reassigned) {
        Text(this.groupChange(this.report!))
          .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium).fontColor(this.palette.onWarnContainer)
          .padding(12).width('100%').backgroundColor(this.palette.warnContainer).borderRadius(Radius.M)
        LocalGroupMoves({
          palette: this.palette, english: this.english, data: this.report!.reassigned!,
          busy: this.applying || this.assigning,
          onChoose: (source: number, target: number): void => { this.chooseGroup(source, target); }
        })
      }
      if (report.missingTargets.length) {
        Text((this.english ? 'Overrides still use these outgoing groups. Edit or disable the affected overrides, then preview again.' :
          '此版本缺少覆写规则正在使用的出站策略。请先修改或停用相关覆写，再重新预览。') +
          '\n' + report.missingTargets.join(' · '))
          .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium).fontColor(this.palette.onWarnContainer)
          .padding(12).width('100%').backgroundColor(this.palette.warnContainer).borderRadius(Radius.M)
      }
      this.compareRow('', this.english ? 'Current' : '当前', report.restore ? (this.english ? 'Restored' : '恢复后') : (this.english ? 'Incoming' : '更新后'))
      Divider().color(this.palette.divider)
      this.compareRow(this.english ? 'Nodes' : '节点', String(report.previous.nodes), String(report.next.nodes))
      this.compareRow(this.english ? 'Groups' : '策略组', String(report.previous.groups), String(report.next.groups))
      this.compareRow(this.english ? 'Rules' : '规则', String(report.previous.rules), String(report.next.rules))
      if (report.restore) {
        if (report.restore.remote) {
          this.compareRow(this.english ? 'Local nodes' : '本地节点',
            String(report.restore.currentLocal), String(report.restore.version.localNodes))
        }
      } else {
        if (report.previous.hasUsage || report.next.hasUsage) {
          this.compareRow(this.english ? 'Used' : '已用流量', this.used(report.previous), this.used(report.next))
        }
        if (report.previous.totalBytes || report.next.totalBytes) {
          this.compareRow(this.english ? 'Quota' : '流量总额',
            report.previous.totalBytes ? ThemeManager.formatBytes(report.previous.totalBytes) : '—',
            report.next.totalBytes ? ThemeManager.formatBytes(report.next.totalBytes) : '—')
        }
        if (report.previous.expires || report.next.expires) {
          this.compareRow(this.english ? 'Expires' : '到期日期', this.date(report.previous.expires), this.date(report.next.expires))
        }
        if (report.previous.suggestedLabel || report.next.suggestedLabel) {
          this.compareRow(this.english ? 'Suggested name' : '建议名称',
            report.previous.suggestedLabel || '—', report.next.suggestedLabel || '—')
        }
        if (report.previous.suggestedInterval || report.next.suggestedInterval) {
          this.compareRow(this.english ? 'Suggested interval' : '建议周期',
            ProfileSummary.interval(report.previous.suggestedInterval, this.english),
            ProfileSummary.interval(report.next.suggestedInterval, this.english))
        }
        if (report.next.suggestedLabel || report.next.suggestedInterval) {
          Text(this.english ? 'Your display name and update schedule will stay the same.' :
            '更新后保留当前显示名称和更新策略。')
            .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
        }
      }
      Divider().color(this.palette.divider)
      Text(this.summaryText(report)).fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
      if (report.keptLocal > 0) {
        Text(this.english ? 'Local nodes kept · ' + report.keptLocal : '已保留 ' + report.keptLocal + ' 个本地节点')
          .fontSize(TypeScale.SUB).fontColor(this.palette.primaryText)
      }
      if (report.affectedSelections > 0) {
        Text(this.english ? 'Saved node choices affected · ' + report.affectedSelections :
          '有 ' + report.affectedSelections + ' 个已选节点被修改或移除')
          .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium).fontColor(this.palette.onWarnContainer)
          .padding(10).backgroundColor(this.palette.warnContainer).borderRadius(Radius.S)
      }
      if (report.unavailableChoices > 0) {
        Text(this.english ? 'Saved choices unavailable in this version · ' + report.unavailableChoices +
          '. Review them in profile details after applying.' :
          '此版本有 ' + report.unavailableChoices + ' 项历史选择无法匹配。应用后可在配置详情中检查，记录会保留。')
          .fontSize(TypeScale.SUB).fontColor(this.palette.onWarnContainer)
          .padding(10).backgroundColor(this.palette.warnContainer).borderRadius(Radius.S)
      }
      if (report.partial) {
        Text(this.english ? 'Some entries could not be compared. This list is incomplete.' :
          '部分条目无法逐项比较，以下仅展示可识别的差异。')
          .fontSize(TypeScale.SUB).fontColor(this.palette.onWarnContainer)
          .padding(10).backgroundColor(this.palette.warnContainer).borderRadius(Radius.S)
      }
    }.width('100%').padding(16).backgroundColor(this.palette.card).borderRadius(Radius.L)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  filterChip(key: PreviewFilter, count: number) {
    Button(this.label(key) + ' ' + count)
      .fontSize(TypeScale.CAPTION).fontColor(this.kind === key ? this.palette.onPrimary : this.palette.onSurface)
      .backgroundColor(this.kind === key ? this.palette.primary : this.palette.card)
      .height(44).accessibilitySelected(this.kind === key).padding({ left: 12, right: 12 }).borderRadius(Radius.M)
      .animation(LexiMotion.selection(this.reduceMotion))
      .clickEffect(LexiMotion.press(this.reduceMotion))
      .onClick((): void => { this.kind = key; this.filter(); })
  }

  @Builder
  filters(report: SubscriptionReport) {
    Column({ space: 10 }) {
      List({ space: 6 }) {
        ListItem() { this.filterChip('all', report.changes.length) }
        ListItem() { this.filterChip('add', report.added) }
        ListItem() { this.filterChip('remove', report.removed) }
        ListItem() { this.filterChip('edit', report.edited) }
      }
      .listDirection(Axis.Horizontal).alignListItem(ListItemAlign.Center).scrollBar(BarState.Off)
      .width('100%').height(46)
      TextInput({ text: this.keyword, placeholder: this.english ? 'Find a node or group' : '搜索节点或策略组' })
        .width('100%').height(46).fontSize(TypeScale.SUB).fontColor(this.palette.onSurface)
        .placeholderColor(this.palette.onSurfaceVariant).backgroundColor(this.palette.card).borderRadius(Radius.M)
        .cancelButton({ style: CancelButtonStyle.INPUT })
        .onChange((value: string): void => { this.keyword = value; this.filter(); })
    }.width('100%').padding({ top: 6 })
  }

  @Builder
  change(item: SubscriptionChange) {
    Row({ space: 12 }) {
      Column({ space: 5 }) {
        Text(item.name).fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium)
          .fontColor(this.palette.onSurface).maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text((item.entity === 'node' ? (this.english ? 'Node' : '节点') : (this.english ? 'Group' : '策略组')) +
          (item.wasSelected ? (this.english ? ' · Selected' : ' · 已选') : '') +
          (item.favorite ? (this.english ? ' · Favorite' : ' · 收藏') : ''))
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Text(this.label(item.kind)).fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
        .fontColor(item.kind === 'remove' ? this.palette.onErrorContainer :
          (item.kind === 'add' ? this.palette.onOkContainer : this.palette.primaryText))
        .padding({ left: 10, right: 10, top: 5, bottom: 5 }).borderRadius(Radius.S)
        .backgroundColor(item.kind === 'remove' ? this.palette.errorContainer :
          (item.kind === 'add' ? this.palette.okContainer : this.palette.primarySoft))
    }.width('100%').padding(14).backgroundColor(this.palette.card).borderRadius(Radius.M)
  }

  build() {
    Column({ space: 10 }) {
      if (this.loading || this.failure) {
        Column({ space: 16 }) {
          if (this.loading) {
            LoadingProgress().width(36).height(36).color(this.palette.primary)
            Text(this.versionId > 0 ? (this.english ? 'Comparing versions…' : '正在比较历史版本…') :
              (this.english ? 'Downloading and comparing…' : '正在下载并比较配置…'))
              .fontSize(TypeScale.BODY).fontColor(this.palette.onSurfaceVariant)
          } else {
            Text(this.failure).fontSize(TypeScale.BODY).fontColor(this.palette.onSurface).textAlign(TextAlign.Center)
            Button(this.english ? 'Try again' : '重新预览').fontColor(this.palette.onPrimary)
              .backgroundColor(this.palette.primary)
              .clickEffect(LexiMotion.press(this.reduceMotion))
              .onClick((): void => { this.loadPreview(); })
          }
        }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      } else if (this.report) {
        List({ space: 8 }) {
          ListItem() { this.summary(this.report!) }
          if (this.report.changes.length > 0) {
            ListItem() { this.filters(this.report!) }
            if (this.resultCount === 0) {
              ListItem() {
                Text(this.english ? 'No matching changes' : '没有符合条件的变化')
                  .fontColor(this.palette.onSurfaceVariant).fontSize(TypeScale.SUB).padding(16)
              }
            }
            LazyForEach(this.source, (item: SubscriptionChange) => {
              ListItem() { this.change(item) }
            }, (item: SubscriptionChange): string => this.comparison + ':' + item.id)
          }
          ListItem() {
            Text(this.english ? 'Only node and group names are listed. This preview does not validate all settings.' :
              '列表仅展示节点与策略组的名称和变更类型，预览无法验证全部配置项。')
              .fontColor(this.palette.onSurfaceVariant).fontSize(TypeScale.CAPTION).padding(8)
          }
        }.width('100%').layoutWeight(1).scrollBar(BarState.Auto)
      }
      Row({ space: 10 }) {
        Button(this.english ? 'Cancel' : '取消').layoutWeight(1).height(44).fontSize(TypeScale.BODY)
          .fontColor(this.palette.onSurface).backgroundColor(this.palette.card)
          .enabled(!this.applying)
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => { this.onClose(false); })
        if (this.report && !this.failure && this.report.missingTargets.length) {
          Button(this.english ? 'Review overrides' : '检查覆写')
            .layoutWeight(1.6).height(44).fontSize(TypeScale.BODY)
            .fontColor(this.palette.onPrimary).backgroundColor(this.palette.primary)
            .enabled(!this.assigning)
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => { this.onReviewOverrides(); })
        } else if (this.report && !this.failure) {
          Button(this.actionText())
            .layoutWeight(1.6).height(44).fontSize(TypeScale.BODY)
            .fontColor(this.palette.onPrimary).backgroundColor(this.palette.primary)
            .enabled(!this.applying && !this.assigning)
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => { this.confirm(); })
        }
      }.width('100%')
    }.width('100%').height('100%').constraintSize({ maxWidth: WORKSPACE_TOOL_MAX_WIDTH })
    .padding({ left: 18, right: 18, top: 8, bottom: this.bottomInset + 12 })
  }
}
