import { ImmersiveTitleStyle } from '../common/ImmersiveTitleStyle';
import { PresentationStyle } from '../common/PresentationStyle';
import { LexiMotion } from '../common/LexiMotion';
import { DetailSegment, SheetAction, SheetHeading } from './DetailChrome';
import { common } from '@kit.AbilityKit';
import { LocalLogExport, LogSaveResult } from '../core/LocalLogExport';
import { Radius, TypeScale } from '../common/DesignTokens';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { LogGroup, LogMonitor } from '../core/LogMonitor';
import { LogPrivacy } from '../core/LogPrivacy';

@Component
export struct LogExportSheet {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = true;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop english: boolean = false;
  @StorageProp('lexiFontScale') fontScale: number = 1;
  @StorageProp('lexiWindowHeightVp') windowHeightVp: number = 800;
  @Prop filteredText: string = '';
  @Prop fullText: string = '';
  @Prop initialFiltered: boolean = false;
  @State private filtered: boolean = false;
  @State private hideAddresses: boolean = true;
  @State private content: string = '';
  @State private saving: boolean = false;
  @State private feedback: string = '';
  @State private failed: boolean = false;
  onClose: () => void = (): void => {};
  private preview: Scroller = new Scroller();

  aboutToAppear(): void {
    this.filtered = this.initialFiltered;
    this.prepare();
  }

  private prepare(): void {
    const text: string = this.filtered ? this.filteredText : this.fullText;
    this.content = this.hideAddresses ? LogPrivacy.hideAddresses(text) : text;
    this.feedback = '';
    this.failed = false;
  }

  private chooseScope(selected: boolean): void {
    if (this.saving) { return; }
    if (this.content.length > 0) { this.preview.scrollEdge(Edge.Top); }
    this.filtered = selected;
    this.prepare();
  }

  private async exportSnapshot(save: boolean): Promise<void> {
    if (this.saving || !this.content) { return; }
    this.saving = true;
    this.feedback = '';
    this.failed = false;
    try {
      if (save) {
        const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
        const result: LogSaveResult = await LocalLogExport.save(ctx, this.content, this.filtered, this.english);
        if (result === 'failed') { throw new Error('Save failed'); }
        if (result === 'saved') {
          this.feedback = this.english ? 'Text file saved' : '已保存文本文件';
        }
      } else {
        if (!await LocalLogExport.copy(this.content)) { throw new Error('Copy failed'); }
        this.feedback = this.english ? 'Copied on this device' : '已复制到本机剪贴板';
      }
    } catch (_error) {
      this.failed = true;
      this.feedback = this.english ? 'Export did not finish. Please retry.' : '导出未完成，请重试。';
    } finally {
      this.saving = false;
    }
  }

  @Builder
  scopeDescription(filtered: boolean) {
    Text(filtered ? (this.english ?
      'Only matching entries, including repeats. This snapshot stays fixed while you review it.' :
      '仅包含筛选命中的记录，保留每次重复内容。预览期间结果不会变化。') :
      (this.english ? 'Includes current runtime settings and recent app, UI and VPN logs, regardless of filters.' :
        '包含当前运行状态、策略摘要及近期应用、界面与 VPN 日志，不受列表筛选影响。'))
      .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant).width('100%')
      .visibility(this.filtered === filtered ? Visibility.Visible : Visibility.Hidden)
  }

  private previewHeight(): number {
    return PresentationStyle.logPreviewHeight(this.windowHeightVp, this.fontScale);
  }

  @Builder
  snapshotPreview() {
    Scroll(this.preview) {
      if (this.content.length > 0) {
        Text(this.content)
          .fontSize(TypeScale.CAPTION).fontFamily('monospace').wordBreak(WordBreak.BREAK_WORD)
          .width('100%').fontColor(this.palette.onSurface).copyOption(CopyOptions.LocalDevice)
      } else {
        Column({ space: 8 }) {
          if (this.previewHeight() >= 180) {
            SymbolGlyph($r('sys.symbol.doc_text')).fontSize(25).maxFontScale(1.2)
              .fontColor([this.palette.primaryText]).accessibilityLevel('no')
          }
          Text(this.english ? 'No matching entries' : '没有符合筛选条件的记录')
            .fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium).fontColor(this.palette.onSurface)
            .textAlign(TextAlign.Center)
          Text(this.english ? 'Choose Full report or change the filters in Logs.' :
            '可切换到「完整诊断」，或返回日志修改筛选条件。')
            .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant).textAlign(TextAlign.Center)
        }.width('100%').padding(this.previewHeight() >= 180 ? 10 : 0)
          .transition(LexiMotion.step(this.reduceMotion))
      }
    }
    .width('100%').height(this.previewHeight()).align(this.content.length > 0 ? Alignment.TopStart : Alignment.Center)
    .padding(12).borderRadius(Radius.M).backgroundColor(this.palette.block).scrollBar(BarState.Auto)
    .nestedScroll({ scrollForward: NestedScrollMode.SELF_FIRST, scrollBackward: NestedScrollMode.SELF_FIRST })
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        SheetHeading({
          palette: this.palette, english: this.english, titleText: this.english ? 'Export preview' : '导出预览',
          canClose: !this.saving, onClose: (): void => { this.onClose(); }
        })
        Row({ space: 4 }) {
          DetailSegment({
            palette: this.palette, textLabel: this.english ? 'Full report' : '完整诊断',
            selected: !this.filtered, onSelect: (): void => { this.chooseScope(false); }
          }).layoutWeight(1)
          DetailSegment({
            palette: this.palette, textLabel: this.english ? 'Filtered logs' : '当前筛选',
            selected: this.filtered, onSelect: (): void => { this.chooseScope(true); }
          }).layoutWeight(1)
        }
        .width('100%').padding(4).backgroundColor(this.palette.block).borderRadius(Radius.M).enabled(!this.saving)
        // Reserve the taller description at the current font scale. The FIT_CONTENT
        // sheet and its close button stay put when a filter has no matching entries.
        Stack({ alignContent: Alignment.TopStart }) {
          this.scopeDescription(false)
          this.scopeDescription(true)
        }.width('100%')
        Row({ space: 6 }) {
          Text(this.english ? 'Mask IPs and host names' : '隐藏 IP 和主机名')
            .fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium).fontColor(this.palette.onSurface).layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.hideAddresses }).selectedColor(this.palette.primary)
            .systemMaterial(ImmersiveTitleStyle.controlMaterial(this.liquidGlassEnabled))
            .accessibilityText(this.english ? 'Mask IPs and host names' : '隐藏 IP 和主机名')
            .enabled(!this.saving && this.content.length > 0)
            .onChange((checked: boolean): void => { this.hideAddresses = checked; this.prepare(); })
        }
        .width('100%')
        this.snapshotPreview()
        Text(this.english ? 'Common secrets are masked. Review names and addresses before sharing.' :
          '已遮盖常见凭据。分享前请核对配置名、节点名和地址等信息。')
          .width('100%').fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
        if (this.feedback) {
          Text(this.feedback).fontSize(TypeScale.SUB).width('100%')
            .fontColor(this.failed ? this.palette.error : this.palette.ok)
        }
        Row({ space: 8 }) {
          SheetAction({
            palette: this.palette, role: 'tinted', labelText: this.english ? 'Save .txt' : '保存为文本',
            available: !this.saving && this.content.length > 0,
            onPress: (): void => { this.exportSnapshot(true); }
          }).layoutWeight(1)
          SheetAction({
            palette: this.palette, role: 'primary',
            labelText: this.filtered ? (this.english ? 'Copy logs' : '复制日志') :
              (this.english ? 'Copy report' : '复制报告'),
            available: !this.saving && this.content.length > 0,
            onPress: (): void => { this.exportSnapshot(false); }
          }).layoutWeight(1)
        }
        .width('100%')
      }
      .width('100%').padding({ left: 18, right: 18, top: 18, bottom: 24 })
    }
    .width('100%').scrollBar(BarState.Auto)
  }
}

@Component
export struct LogEntryCard {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Require @Prop group: LogGroup;
  @Prop english: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @State private expanded: boolean = false;

  private tone(): string {
    const level: string = this.group.newest.level;
    if (level === 'error') { return this.palette.error; }
    if (level === 'warning') { return this.palette.warn; }
    if (level === 'debug') { return this.palette.primaryText; }
    return this.palette.onSurfaceVariant;
  }

  private toneBackground(): string {
    const level: string = this.group.newest.level;
    if (level === 'error') { return this.palette.errorContainer; }
    if (level === 'warning') { return this.palette.warnContainer; }
    if (level === 'debug') { return this.palette.primarySoft; }
    return this.palette.block;
  }

  private origin(): string {
    if (this.group.newest.channel === 'app') {
      return this.group.newest.tag + (this.group.newest.sourceText ? ' · ' + this.group.newest.sourceText : '');
    }
    return this.group.newest.channel === 'vpn' ? (this.english ? 'VPN process' : 'VPN 进程') :
      (this.english ? 'UI process' : '界面进程');
  }

  private async copyLatest(): Promise<void> {
    const copied: boolean = await LocalLogExport.copy(LogPrivacy.sanitize(LogMonitor.line(this.group.newest)));
    const message: string = copied ? (this.english ? 'Copied on this device' : '已复制到本机剪贴板') :
      (this.english ? 'Copy failed' : '复制失败');
    try { this.getUIContext().getPromptAction().showToast({ message: message }); } catch (_err) {}
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 7 }) {
        Text(this.group.newest.timeText)
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).fontFeature('"tnum" on')
        Text(this.group.newest.level === 'event' && !this.english ? '事件' : this.group.newest.level.toUpperCase())
          .fontSize(TypeScale.MICRO).fontWeight(FontWeight.Medium).fontColor(this.tone())
          .padding({ left: 6, right: 6, top: 3, bottom: 3 }).backgroundColor(this.toneBackground()).borderRadius(Radius.XS)
        Text(this.origin()).fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
          .layoutWeight(1).maxLines(this.expanded ? 6 : 1).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.group.count > 1) {
          Text('×' + this.group.count).fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Bold)
            .fontColor(this.palette.primaryText)
        }
        SymbolGlyph($r('sys.symbol.chevron_down'))
          .rotate({ angle: this.expanded ? 180 : 0 })
          .animation(LexiMotion.timing(LexiMotion.DISCLOSURE, this.reduceMotion))
          .fontSize(12).fontColor([this.palette.onSurfaceVariant])
      }
      .width('100%')
      Text(this.group.newest.payloadText)
        .fontSize(TypeScale.SUB).fontColor(this.palette.onSurface).wordBreak(WordBreak.BREAK_WORD).width('100%')
        .maxLines(this.expanded ? 1000 : 4).textOverflow({ overflow: TextOverflow.Ellipsis })
        .copyOption(CopyOptions.LocalDevice)
      if (this.expanded) {
        Row({ space: 8 }) {
          Text(LogMonitor.timestamp(this.group.oldest) +
            (this.group.count > 1 ? ' – ' + LogMonitor.timestamp(this.group.newest) : ''))
            .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).layoutWeight(1)
          Button(this.group.count > 1 ? (this.english ? 'Copy latest' : '复制最新一条') :
            (this.english ? 'Copy' : '复制'))
            .height(44).borderRadius(Radius.M).fontSize(TypeScale.SUB)
            .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => { this.copyLatest(); })
        }
        .width('100%')
        .transition(LexiMotion.panel(this.reduceMotion))
      }
    }
    .width('100%').padding(14).borderRadius(Radius.L)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .accessibilitySelected(this.expanded)
    .stateStyles({
      normal: { .backgroundColor(this.palette.card) },
      pressed: { .backgroundColor(this.palette.block) }
    })
    .onClick((): void => { this.expanded = !this.expanded; })
  }
}
