import { LengthMetrics } from '@kit.ArkUI';
import { LexiMotion } from '../common/LexiMotion';
import { PresentationStyle } from '../common/PresentationStyle';
import { Radius, TypeScale } from '../common/DesignTokens';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { LocalUsage, UsageDay, UsageReport, UsageTotals } from '../core/LocalUsage';
import { AppStateStore } from '../store/AppStateStore';
import { SheetAction, SheetHeading } from './DetailChrome';

@Component
export struct DashboardUsage {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @StorageProp('lexiWindowWidthVp') widthVp: number = 390;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop english: boolean = false;
  private store: AppStateStore = AppStateStore.getInstance();
  private lastRevision: number = -1;
  @State private report: UsageReport = this.store.usageReport();
  @State private open: boolean = false;
  @State private editing: boolean = false;
  @State private limitText: string = '';
  @State private selectedDate: string = '';
  @State private error: string = '';

  private listener: () => void = (): void => {
    if (this.lastRevision === this.store.usageRevision) { return; }
    this.lastRevision = this.store.usageRevision;
    this.report = this.store.usageReport();
  };

  aboutToAppear(): void {
    this.store.subscribeLiveStats(this.listener);
    this.listener();
  }

  aboutToDisappear(): void {
    this.store.unsubscribeLiveStats(this.listener);
  }

  private amount(day: UsageDay): string {
    return day.recorded ? ThemeManager.formatBytes(day.upload + day.download) :
      (this.english ? 'No data' : '暂无记录');
  }

  private weekTotal(): string {
    if (!this.report.week.some((day: UsageDay): boolean => day.recorded === true)) {
      return this.english ? 'No data' : '暂无记录';
    }
    const totals: UsageTotals = LocalUsage.sum(this.report.week);
    return ThemeManager.formatBytes(totals.upload + totals.download);
  }

  private selected(): UsageDay {
    return this.report.week.find((day: UsageDay): boolean => day.date === this.selectedDate) ?? this.report.today;
  }

  private dateLabel(day: UsageDay): string {
    if (day.date === this.report.today.date) { return this.english ? 'Today' : '今天'; }
    return Number(day.date.slice(5, 7)) + '/' + Number(day.date.slice(8));
  }

  private barHeight(day: UsageDay): number {
    let peak: number = 1;
    for (const sample of this.report.week) { peak = Math.max(peak, sample.upload + sample.download); }
    const value: number = day.upload + day.download;
    return value > 0 ? Math.max(4, 82 * value / peak) : 2;
  }

  private limitStatus(): string {
    const percent: number = LocalUsage.percent(this.report);
    if (percent >= 100) { return this.english ? 'Monthly limit reached' : '本月用量已达提醒值'; }
    return this.english ? percent + '% of monthly limit' : '本月用量已达 ' + percent + '%';
  }

  private limitInk(): string {
    const percent: number = LocalUsage.percent(this.report);
    return percent >= 100 ? this.palette.error : (percent >= 80 ? this.palette.warn : this.palette.primaryText);
  }

  private editLimit(active: boolean): void {
    this.error = '';
    this.limitText = this.report.limitGB ? String(this.report.limitGB) : '';
    this.editing = active;
  }

  private saveLimit(gb: number): void {
    if (gb < 0) { return; }
    if (!this.store.setMonthlyUsageLimit(gb)) {
      this.error = this.english ? 'Could not save the reminder.' : '未能保存提醒设置。';
      return;
    }
    this.editLimit(false);
  }

  private confirmClear(): void {
    this.getUIContext().showAlertDialog(PresentationStyle.choice(this.palette, 'destructive', {
      title: this.english ? 'Clear local usage?' : '清空本机用量记录？',
      message: this.english ? 'This removes daily totals. Your reminder, connection and live chart stay unchanged.' :
        '所有按日统计的用量将被删除，保留月度提醒设置、当前连接和实时曲线。',
      primaryButton: { value: this.english ? 'Cancel' : '取消', action: (): void => {} },
      secondaryButton: { value: this.english ? 'Clear' : '清空', action: (): void => {
        this.error = this.store.clearLocalUsage() ? '' :
          (this.english ? 'Could not clear the records.' : '清空失败，原记录已保留。');
        this.selectedDate = '';
      } }
    }));
  }

  @Builder
  usageDirection(up: boolean) {
    Column({ space: 3 }) {
      Text(up ? (this.english ? '↑ Upload' : '↑ 上传') : (this.english ? '↓ Download' : '↓ 下载'))
        .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
      Text(ThemeManager.formatBytes(up ? this.selected().upload : this.selected().download))
        .fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium)
        .fontColor(this.palette.onSurface).fontFeature('"tnum" on')
    }.layoutWeight(1).alignItems(HorizontalAlign.Start).accessibilityGroup(true)
  }

  @Builder
  dayBar(index: number) {
    Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
      Column({ space: 6 }) {
        Column() {
          Column().width('48%').height(this.barHeight(this.report.week[index])).borderRadius(5)
            .backgroundColor(this.selected().date === this.report.week[index].date ?
              this.palette.primaryText : this.palette.onSurfaceVariant)
            .opacity(this.report.week[index].recorded ? 1 : 0.32)
        }.height(86).width('100%').justifyContent(FlexAlign.End)
        Text(this.dateLabel(this.report.week[index])).fontSize(TypeScale.MICRO).maxFontScale(1.12)
          .maxLines(1).minFontSize(9).maxFontSize(TypeScale.MICRO)
          .fontColor(this.selected().date === this.report.week[index].date ?
            this.palette.primaryText : this.palette.onSurfaceVariant)
          .fontWeight(this.selected().date === this.report.week[index].date ? FontWeight.Bold : FontWeight.Regular)
      }.width('100%').padding({ top: 4, bottom: 6 }).borderRadius(Radius.S)
      .backgroundColor(this.selected().date === this.report.week[index].date ?
        this.palette.primarySoft : Color.Transparent)
    }
    .id('usage-day-' + index).layoutWeight(1).padding(0).borderRadius(Radius.S).backgroundColor(Color.Transparent)
    .accessibilityText(this.dateLabel(this.report.week[index]) + ', ' + this.amount(this.report.week[index]))
    .accessibilitySelected(this.selected().date === this.report.week[index].date)
    .clickEffect(LexiMotion.press(this.reduceMotion))
    .onClick((): void => { this.selectedDate = this.report.week[index].date; })
  }

  @Builder
  weeklyChart() {
    Column({ space: 12 }) {
      Row({ space: 6 }) {
        Text(this.english ? 'Last 7 days' : '近 7 天').fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface).layoutWeight(1)
        Text(this.weekTotal()).fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface).fontFeature('"tnum" on')
      }.width('100%')
      Row() {
        ForEach([0, 1, 2, 3, 4, 5, 6], (index: number) => {
          this.dayBar(index)
        }, (index: number): string => String(index))
      }.width('100%')
      Divider().color(this.palette.divider).strokeWidth(0.5)
      Row({ space: 10 }) {
        Text(this.dateLabel(this.selected())).fontSize(TypeScale.BODY).fontColor(this.palette.onSurfaceVariant)
        Text(this.amount(this.selected())).fontSize(TypeScale.TITLE_L).fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface).fontFeature('"tnum" on').layoutWeight(1)
      }.width('100%')
      if (this.selected().recorded) {
        Row({ space: 10 }) {
          this.usageDirection(false)
          this.usageDirection(true)
        }.width('100%')
      } else {
        Text(this.english ? 'Usage appears after a VPN traffic sample.' : '连接 VPN 并取得流量采样后，这里会显示用量。')
          .width('100%').fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
      }
    }.width('100%').padding(14).backgroundColor(this.palette.block).borderRadius(Radius.L)
  }

  @Builder
  monthlySummary() {
    Column({ space: 10 }) {
      Row({ space: 6 }) {
        Text(this.english ? 'This month' : '本月用量').fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface).layoutWeight(1)
        Text(this.report.month.length ? ThemeManager.formatBytes(this.report.monthTotal) :
          (this.english ? 'No data' : '暂无记录')).fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold)
          .fontFeature('"tnum" on').fontColor(this.palette.onSurface)
      }.width('100%')
      if (this.report.limitGB) {
        Progress({ value: Math.min(100, LocalUsage.percent(this.report)), total: 100, type: ProgressType.Linear })
          .width('100%').style({ strokeWidth: 6 }).color(this.limitInk()).backgroundColor(this.palette.inset)
          .accessibilityLevel('no')
        Row({ space: 8 }) {
          Text(this.limitStatus()).layoutWeight(1).fontSize(TypeScale.SUB).fontColor(this.limitInk())
          Text(this.report.limitGB + ' GB').fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
        }.width('100%')
      }
      Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
        Row() {
          Text(this.report.limitGB ? (this.english ? 'Edit monthly reminder' : '修改月度提醒') :
            (this.english ? 'Set monthly reminder' : '设置月度提醒'))
            .fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium).fontColor(this.palette.primaryText).layoutWeight(1)
          SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(12).fontColor([this.palette.onSurfaceVariant])
        }.width('100%')
      }
      .id('usage-limit').width('100%').constraintSize({ minHeight: 44 }).padding(0)
      .backgroundColor(Color.Transparent).clickEffect(LexiMotion.press(this.reduceMotion, 'row'))
      .onClick((): void => { this.editLimit(true); })
    }.width('100%').padding({ top: 14, left: 14, right: 14, bottom: 6 })
    .backgroundColor(this.palette.block).borderRadius(Radius.L)
  }

  @Builder
  preset(gb: number) {
    Button(gb + ' GB', { type: ButtonType.Normal })
      .layoutWeight(1).height(44).padding(0).borderRadius(Radius.M).fontSize(TypeScale.SUB)
      .backgroundColor(LocalUsage.parseLimit(this.limitText) === gb ? this.palette.primarySoft : this.palette.block)
      .fontColor(LocalUsage.parseLimit(this.limitText) === gb ? this.palette.primaryText : this.palette.onSurface)
      .accessibilitySelected(LocalUsage.parseLimit(this.limitText) === gb)
      .clickEffect(LexiMotion.press(this.reduceMotion))
      .onClick((): void => { this.limitText = String(gb); this.error = ''; })
  }

  @Builder
  limitEditor() {
    Scroll() {
      Column({ space: 14 }) {
        Text(this.english ? 'Choose an amount or enter your own.' : '选择常用额度，或输入自定义用量。')
          .width('100%').fontSize(TypeScale.BODY).fontColor(this.palette.onSurface)
        Row({ space: 8 }) {
          this.preset(10)
          this.preset(30)
          this.preset(50)
        }.width('100%')
        Row({ space: 8 }) {
          this.preset(100)
          this.preset(200)
          this.preset(500)
        }.width('100%')
        Row({ space: 8 }) {
          TextInput({ text: this.limitText, placeholder: '0.1 – 10000' })
            .id('monthly-usage-gb').layoutWeight(1).height(50).type(InputType.NUMBER_DECIMAL)
            .enableKeyboardOnFocus(false).fontSize(TypeScale.TITLE).fontColor(this.palette.onSurface)
            .backgroundColor(this.palette.block).placeholderColor(this.palette.onSurfaceVariant).borderRadius(Radius.M)
            .accessibilityText(this.english ? 'Monthly amount in GB' : '月度提醒值，单位 GB')
            .onChange((value: string): void => { this.limitText = value; this.error = ''; })
          Text('GB').fontSize(TypeScale.BODY).fontColor(this.palette.onSurfaceVariant)
        }.width('100%')
        if (this.limitText && LocalUsage.parseLimit(this.limitText) < 0) {
          Text(this.english ? 'Enter 0.1–10000 GB with at most one decimal place.' : '请输入 0.1 至 10000 GB，最多一位小数。')
            .width('100%').fontSize(TypeScale.SUB).fontColor(this.palette.error)
        }
        Text(this.english ? 'At 80% and 100% the dashboard shows a reminder. Resets on the first of the month. No notifications or automatic disconnection.' :
          '每月 1 日重新计数。达到 80% 和 100% 时会在仪表盘提醒，不发送系统通知，也不会自动断开连接。')
          .width('100%').fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
        SheetAction({ palette: this.palette, labelText: this.english ? 'Save reminder' : '保存提醒', role: 'primary',
          available: LocalUsage.parseLimit(this.limitText) > 0,
          onPress: (): void => { this.saveLimit(LocalUsage.parseLimit(this.limitText)); } })
        if (this.report.limitGB) {
          SheetAction({ palette: this.palette, labelText: this.english ? 'Turn off reminder' : '关闭提醒',
            onPress: (): void => { this.saveLimit(0); } })
        }
      }.width('100%').padding({ bottom: 12 })
    }.width('100%').layoutWeight(1).align(Alignment.Top).transition(LexiMotion.step(this.reduceMotion, false))
  }

  @Builder
  details() {
    Scroll() {
      Column({ space: 14 }) {
        this.weeklyChart()
        this.monthlySummary()
        if (this.report.storageIssue) {
          Text(this.english ? 'Some records could not be read or saved. Totals may be incomplete.' :
            '本机用量记录读写失败，统计可能不完整。')
            .width('100%').padding(10).borderRadius(Radius.S).fontSize(TypeScale.SUB)
            .fontColor(this.palette.onWarnContainer).backgroundColor(this.palette.warnContainer)
        }
        Text(this.english ?
          'Estimates from VPN counter changes across profiles on this device. Daily totals are kept for 31 days. Interruptions and gaps across midnight may miss traffic. Your provider’s figures may differ.' :
          '汇总本机所有配置的 VPN 用量，按日保留 31 天。应用中断或跨夜采样空档可能漏记，实际用量以服务商账单为准。')
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).width('100%')
        Button(this.english ? 'Clear local usage' : '清空本机用量记录', { type: ButtonType.Normal })
          .id('clear-usage').width('100%').height(44).fontSize(TypeScale.SUB)
          .backgroundColor(Color.Transparent).fontColor(this.palette.error).borderRadius(Radius.M)
          .clickEffect(LexiMotion.press(this.reduceMotion)).onClick((): void => { this.confirmClear(); })
      }.width('100%').padding({ bottom: 12 })
    }.width('100%').layoutWeight(1).align(Alignment.Top).transition(LexiMotion.step(this.reduceMotion, true))
  }

  @Builder
  usageSheet() {
    Column({ space: 14 }) {
      SheetHeading({ palette: this.palette, english: this.english, goBack: this.editing,
        titleText: this.editing ? (this.english ? 'Monthly reminder' : '月度提醒') :
          (this.english ? 'Data usage' : '用量统计'),
        onClose: (): void => {
          if (this.editing) { this.editLimit(false); }
          else { this.open = false; }
        }
      })
      if (this.error) {
        Text(this.error).fontSize(TypeScale.SUB).fontColor(this.palette.error).width('100%')
      }
      if (this.editing) { this.limitEditor() }
      else { this.details() }
    }
    .width('100%').height('100%').padding({ top: 12, left: 18, right: 18, bottom: 16 })
  }

  build() {
    Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
      Column({ space: 3 }) {
        Row({ space: 6 }) {
          Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center, space: { main: LengthMetrics.vp(6) } }) {
            Text(this.english ? 'Today' : '今日用量').fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
            Text(this.amount(this.report.today)).fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
              .fontFeature('"tnum" on').fontColor(this.palette.onSurface)
          }.layoutWeight(1)
          Text(this.english ? 'Data usage' : '用量统计').fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
            .fontColor(this.palette.primaryText)
          SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(12).fontColor([this.palette.onSurfaceVariant])
        }.width('100%')
        if (LocalUsage.percent(this.report) >= 80) {
          Text(this.limitStatus() + ' · ' + this.report.limitGB + ' GB')
            .width('100%').fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium).fontColor(this.limitInk())
        }
      }.width('100%')
    }
    .id('dashboard-usage').width('100%').constraintSize({ minHeight: 44 }).padding({ top: 5, bottom: 5 })
    .backgroundColor(Color.Transparent).clickEffect(LexiMotion.press(this.reduceMotion, 'row'))
    .onClick((): void => {
      this.selectedDate = '';
      this.editLimit(false);
      this.open = true;
    })
    .bindSheet($$this.open, this.usageSheet, PresentationStyle.windowSheet(this.getUIContext(), this.palette, this.widthVp, 'large', {
      canDismiss: (): boolean => !this.editing,
      onWillDismiss: (): void => { this.editLimit(false); }
    }))
  }
}
