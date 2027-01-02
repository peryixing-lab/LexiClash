import { LexiMotion } from '../common/LexiMotion';
import { readPastedText } from '../common/ClipboardPaste';
import { Radius, TypeScale } from '../common/DesignTokens';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { WORKSPACE_TOOL_MAX_WIDTH } from '../common/WorkspaceLayout';
import type { SubscriptionUpdateChannel } from '../core/CoreProtocol';
import { ImportList, ImportRow, ImportStatus, SubscriptionImports, SubscriptionImportReview } from '../core/SubscriptionImports';
import { AppStateStore } from '../store/AppStateStore';
import { MonitorChoice } from './MonitorControls';
import { ReviewChoice, ReviewChoiceRow } from './ReviewChoiceRow';

@Component
export struct SubscriptionImportPanel {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop initialText: string = '';
  @Prop english: boolean = false;
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  onBusy: (busy: boolean) => void = (): void => {};
  onSaved: (count: number) => void = (): void => {};
  @State private raw: string = '';
  @State private error: string = '';
  @State private channel: SubscriptionUpdateChannel = 'auto';
  @State private editing: boolean = true;
  @State private choices: ReviewChoice[] = [];
  @State private list: ImportList = {
    rows: [], step: 'choose', selected: 0, available: 0, retry: 0, active: 0, queued: 0, cancelling: false, plain: false
  };
  private review: SubscriptionImportReview | null = null;
  private refreshTimer: number = -1;
  private alive: boolean = false;

  aboutToAppear(): void {
    this.alive = true;
    this.raw = this.initialText;
  }

  aboutToDisappear(): void {
    this.alive = false;
    this.discard();
  }

  private discard(): void {
    this.review?.close();
    this.review = null;
    if (this.refreshTimer !== -1) {
      clearTimeout(this.refreshTimer);
      this.refreshTimer = -1;
    }
  }

  private async paste(result: PasteButtonOnClickResult): Promise<void> {
    try {
      const text: string = await readPastedText(result);
      if (!this.alive || !this.editing) { return; }
      if (!text.trim()) {
        this.error = this.english ? 'The clipboard contains no text.' : '剪贴板中没有文字。';
        return;
      }
      const input: string = this.raw.trimEnd() ? this.raw.trimEnd() + '\n' + text : text;
      if (input.length > SubscriptionImports.MAX_INPUT) {
        this.error = this.english ? 'Paste fewer links at once.' : '内容过长，请分批粘贴。';
        return;
      }
      this.raw = input;
      this.error = '';
    } catch (_error) {
      if (!this.alive || !this.editing) { return; }
      this.error = this.english ? 'Press and hold the input to paste.' : '请长按输入框粘贴。';
    }
  }

  private checkLinks(): void {
    if (this.review) { return; }
    this.error = '';
    try { this.getUIContext().getFocusController().clearFocus(); } catch (_error) {}
    try {
      this.review = AppStateStore.getInstance().openSubscriptionImports(this.raw);
      this.refresh();
      this.editing = false;
    } catch (error) {
      this.error = (error as Error).message;
    }
  }

  private refresh(): void {
    if (!this.review) { return; }
    this.list = this.review.snapshot();
    this.choices = this.list.rows.map((item: ImportRow): ReviewChoice => this.describe(item));
  }

  private toggle(line: number, selected: boolean): void {
    this.error = '';
    this.review?.select(line, selected);
    this.refresh();
  }

  private async download(): Promise<void> {
    const current: SubscriptionImportReview | null = this.review;
    if (!current || this.list.step === 'fetch') { return; }
    this.error = '';
    this.onBusy(true);
    try {
      const downloading: Promise<void> = current.download(this.channel, (): void => {
        if (current !== this.review || this.refreshTimer !== -1) { return; }
        this.refreshTimer = setTimeout((): void => {
          this.refreshTimer = -1;
          this.refresh();
        }, 100);
      });
      this.refresh();
      await downloading;
    } finally {
      if (current === this.review) {
        this.refresh();
        this.onBusy(false);
      }
    }
  }

  private save(): void {
    if (!this.review || this.list.step !== 'review' || !this.list.selected) { return; }
    const count: number = this.list.selected;
    this.error = this.review.apply();
    if (this.error) { this.refresh(); return; }
    this.discard();
    this.raw = '';
    this.onSaved(count);
  }

  private statusText(status: ImportStatus): string {
    switch (status) {
      case 'new': return this.list.step === 'choose' ? (this.english ? 'New' : '新增') :
        (this.english ? 'Not selected' : '未选择');
      case 'invalid': return this.english ? 'Invalid link' : '地址无效';
      case 'exists': return this.english ? 'Already added' : '已添加';
      case 'duplicate': return this.english ? 'Duplicate' : '本批重复';
      case 'network': return this.english ? 'Download failed' : '下载失败';
      case 'format': return this.english ? 'Invalid profile' : '配置无效';
      case 'proxy': return this.english ? 'Proxy offline' : '代理未运行';
      case 'limit': return this.english ? 'Too large' : '容量超限';
      case 'queued': return this.english ? 'Waiting' : '等待中';
      case 'loading': return this.english ? 'Downloading' : '下载中';
      case 'skipped': return this.english ? 'Stopped' : '已停止';
      case 'ready': return this.english ? 'Ready' : '可添加';
    }
  }

  private canChoose(row: ImportRow): boolean {
    return (this.list.step === 'choose' && row.status === 'new') ||
      (this.list.step === 'review' && row.status === 'ready');
  }

  private describe(item: ImportRow): ReviewChoice {
    const line: string = this.english ? 'Line ' + item.line : '第 ' + item.line + ' 行';
    let detail: string = item.name ? line + (item.origin ? ' · ' + item.origin : '') : item.origin;
    if (item.status === 'ready') {
      detail += '\n' + (this.english ?
        item.nodes + (item.nodes === 1 ? ' node · ' : ' nodes · ') +
          item.groups + (item.groups === 1 ? ' group · ' : ' groups · ') +
          item.rules + (item.rules === 1 ? ' rule' : ' rules') :
        item.nodes + ' 节点 · ' + item.groups + ' 组 · ' + item.rules + ' 规则');
    }
    const row: ReviewChoice = new ReviewChoice(item.line, item.name || line, detail, this.statusText(item.status));
    row.chosen = item.selected;
    row.conflict = SubscriptionImports.canRetry(item.status) || item.status === 'invalid' || item.status === 'limit';
    return row;
  }

  @Builder
  inputForm() {
    Scroll() {
      Column({ space: 14 }) {
        Row({ space: 8 }) {
          Text(this.english ? 'One URL per line · Up to 30' : '每行一个订阅地址，最多 30 条')
            .fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium).fontColor(this.palette.onSurface).layoutWeight(1)
          PasteButton({ icon: PasteIconStyle.LINES, text: PasteDescription.PASTE, buttonType: ButtonType.Capsule })
            .fontSize(12).fontColor(this.palette.onPrimary).iconColor(this.palette.onPrimary)
            .backgroundColor(this.palette.primary).padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .onClick((_event: ClickEvent, result: PasteButtonOnClickResult): void => { this.paste(result); })
        }.width('100%')
        TextArea({ text: this.raw, placeholder: this.english ?
          'https://example.com/feed\nWork | https://example.org/sub' :
          'https://example.com/feed\n工作 | https://example.org/sub' })
          .width('100%').height(210).fontSize(TypeScale.SUB).fontColor(this.palette.onSurface)
          .placeholderColor(this.palette.onSurfaceVariant).backgroundColor(this.palette.block)
          .borderRadius(Radius.M).onChange((value: string): void => { this.raw = value; this.error = ''; })
        Text(this.english ? 'Add a name before | or paste an install-config link. Empty lines and lines starting with # are skipped.' :
          '可用「名称 | 订阅地址」指定名称，也支持 install-config 链接。忽略空行和以 # 开头的行。')
          .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
        Text(this.english ? 'Links are checked on this device. Only the links you select will be downloaded.' :
          '先在本机检查格式和重复项。确认后才会下载选中的订阅。')
          .fontSize(TypeScale.SUB).fontColor(this.palette.primaryText)
      }.alignItems(HorizontalAlign.Start).width('100%').padding(16).backgroundColor(this.palette.card).borderRadius(Radius.L)
    }.width('100%').layoutWeight(1).align(Alignment.Top)
  }

  @Builder
  channelOptions() {
    Row({ space: 8 }) {
      MonitorChoice({ palette: this.palette, labelText: this.english ? 'Auto' : '自动',
        picked: this.channel === 'auto', onPick: (): void => { this.channel = 'auto'; } })
      MonitorChoice({ palette: this.palette, labelText: this.english ? 'Direct' : '直连',
        picked: this.channel === 'direct', onPick: (): void => { this.channel = 'direct'; } })
      MonitorChoice({ palette: this.palette, labelText: this.english ? 'Proxy' : '代理',
        picked: this.channel === 'proxy', onPick: (): void => { this.channel = 'proxy'; } })
    }.width('100%')
    if (this.list.plain) {
      Text(this.english ? 'HTTP links send data without encryption.' : '包含 HTTP 地址，传输内容未经加密。')
        .fontSize(TypeScale.CAPTION).fontColor(this.palette.onWarnContainer)
        .padding(8).backgroundColor(this.palette.warnContainer).borderRadius(Radius.S)
    }
  }

  @Builder
  reviewForm() {
    Row({ space: 8 }) {
      if (this.list.step === 'fetch') {
        LoadingProgress().height(24).width(24).color(this.palette.primary)
        Text(this.english ? this.list.active + ' downloading · ' + this.list.queued + ' waiting' :
          this.list.active + ' 项下载中 · ' + this.list.queued + ' 项等待')
          .fontSize(TypeScale.SUB).fontColor(this.palette.onSurface)
      } else {
        Text(this.english ? this.list.selected + ' of ' + this.list.available + ' selected' :
          '已选 ' + this.list.selected + ' / ' + this.list.available + ' 项')
          .fontSize(TypeScale.BODY).fontColor(this.palette.onSurface).layoutWeight(1)
        if (this.list.available > 0) {
          Button(this.list.selected === this.list.available ? (this.english ? 'Deselect all' : '取消全选') :
            (this.english ? 'Select all' : '全选'))
            .height(36).fontSize(TypeScale.CAPTION).fontColor(this.palette.primaryText)
            .backgroundColor(this.palette.primarySoft)
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => { this.toggle(0, this.list.selected !== this.list.available); })
        }
      }
    }.height(38).width('100%')
    List({ space: 8 }) {
      ListItem() {
        Column({ space: 10 }) {
          if (this.list.step === 'review') {
            Text(this.english ? 'Auto-update is off by default. Your current profile stays selected. If there is none, the first import becomes active.' :
              '新订阅默认关闭自动更新。保留当前配置，首次导入时选用第一项。')
              .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
            if (this.list.rows.some((row: ImportRow): boolean => row.status === 'limit')) {
              Text(this.english ? 'Preview storage is full. Import the remaining links in smaller batches.' :
                '预览内容超出容量，请分批导入剩余链接。').fontSize(TypeScale.CAPTION).fontColor(this.palette.error)
            }
          }
          if (this.list.step === 'choose' && this.list.available > 0) {
            Text(this.english ? 'Download via' : '下载方式').fontColor(this.palette.onSurfaceVariant).fontSize(TypeScale.CAPTION)
            this.channelOptions()
          } else if (this.list.step === 'review' && this.list.retry > 0) {
            Text(this.english ? 'Retry failed or stopped downloads via' : '选择重试失败和已停止项目的下载方式')
              .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
            this.channelOptions()
            Button((this.english ? 'Retry · ' : '重试 · ') + this.list.retry)
              .height(38).fontSize(TypeScale.SUB).fontColor(this.palette.primaryText)
              .backgroundColor(this.palette.primarySoft)
              .clickEffect(LexiMotion.press(this.reduceMotion))
              .onClick((): void => { this.download(); })
          }
        }.alignItems(HorizontalAlign.Start).width('100%')
      }
      ForEach(this.choices, (row: ReviewChoice, index: number) => {
        ListItem() {
          ReviewChoiceRow({ row: row, english: this.english, palette: this.palette,
            selectable: this.canChoose(this.list.rows[index]), onToggle: (): void => { this.toggle(row.ordinal, !row.chosen); } })
        }.padding({ left: 12, right: 12 }).backgroundColor(this.palette.card).borderRadius(Radius.M)
      }, (row: ReviewChoice): string => this.list.step + '_' + row.ordinal + '_' + row.status + '_' + row.chosen)
    }.layoutWeight(1).width('100%').scrollBar(BarState.Auto)
  }

  @Builder
  actions() {
    if (this.editing) {
      Button(this.english ? 'Check links' : '检查链接').height(46).width('100%').fontSize(TypeScale.BODY)
        .fontColor(this.palette.onPrimary).backgroundColor(this.palette.primary)
        .enabled(this.raw.length > 0)
        .clickEffect(LexiMotion.press(this.reduceMotion))
        .onClick((): void => { this.checkLinks(); })
    } else if (this.list.step === 'fetch') {
      Button(this.list.cancelling || this.list.queued === 0 ? (this.english ? 'Finishing current downloads…' : '等待当前下载完成…') :
        (this.english ? 'Stop waiting downloads' : '停止排队项'))
        .height(46).width('100%').fontSize(TypeScale.BODY).fontColor(this.palette.primaryText)
        .backgroundColor(this.palette.primarySoft).enabled(!this.list.cancelling && this.list.queued > 0)
        .clickEffect(LexiMotion.press(this.reduceMotion))
        .onClick((): void => { this.review?.cancel(); this.refresh(); })
    } else {
      Row({ space: 10 }) {
        Button(this.english ? 'Edit links' : '修改链接')
          .height(46).fontColor(this.palette.onSurface).fontSize(TypeScale.SUB).backgroundColor(this.palette.card)
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => {
            this.discard();
            this.error = '';
            this.editing = true;
          })
        Button((this.list.step === 'choose' ? (this.english ? 'Download · ' : '下载 · ') :
          (this.english ? 'Save · ' : '确认添加 · ')) + this.list.selected)
          .height(46).layoutWeight(1).fontSize(TypeScale.BODY).fontColor(this.palette.onPrimary)
          .backgroundColor(this.palette.primary).enabled(this.list.selected > 0)
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => {
            if (this.list.step === 'choose') { this.download(); }
            else { this.save(); }
          })
      }.width('100%')
    }
  }

  build() {
    Column({ space: 12 }) {
      if (this.editing) { this.inputForm() }
      else { this.reviewForm() }
      if (this.error) {
        Text(this.error).fontSize(TypeScale.SUB).fontColor(this.palette.error)
      }
      this.actions()
    }.width('100%').height('100%').constraintSize({ maxWidth: WORKSPACE_TOOL_MAX_WIDTH })
      .padding({ left: 18, right: 18, top: 8, bottom: this.bottomInset + 12 })
  }
}
