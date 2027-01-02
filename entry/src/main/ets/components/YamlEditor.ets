import { LexiMotion } from '../common/LexiMotion';
import { LengthMetrics } from '@kit.ArkUI';
import { PresentationStyle } from '../common/PresentationStyle';
import { KeyCode } from '@kit.InputKit';
import { Radius, TypeScale } from '../common/DesignTokens';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { ResponsiveLayout } from '../common/ResponsiveLayout';
import { WORKSPACE_TOOL_MAX_WIDTH } from '../common/WorkspaceLayout';
import { YamlDocument, YamlMatches, YamlRange, YamlSection } from '../core/YamlDocument';
import { YamlInspection, YamlIssue, YamlReview, YamlSession } from '../core/YamlInspection';
import { AppStateStore } from '../store/AppStateStore';

type EditorPanel = 'none' | 'find' | 'jump' | 'issues';

interface YamlLine {
  number: number;
  start: number;
  text: string;
}

class YamlLineSource implements IDataSource {
  private listeners: DataChangeListener[] = [];
  private document: YamlDocument = new YamlDocument('');

  use(document: YamlDocument): void {
    if (this.document === document) { return; }
    this.document = document;
    for (const listener of this.listeners) { listener.onDataReloaded(); }
  }

  totalCount(): number { return this.document.lineCount; }

  getData(index: number): YamlLine {
    const range: YamlRange | null = this.document.lineRange(index + 1);
    return {
      number: index + 1, start: range?.start ?? 0,
      text: range ? this.document.text.substring(range.start, range.end) : ''
    };
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (!this.listeners.includes(listener)) { this.listeners.push(listener); }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const i: number = this.listeners.indexOf(listener);
    if (i >= 0) { this.listeners.splice(i, 1); }
  }
}

@Component
export struct YamlEditor {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop profileId: string = '';
  @Prop english: boolean = false;
  @Prop previewText: string = '';
  @Prop previewNote: string = '';
  onPreviewClose: () => void = (): void => {};
  onPreviewCopy: () => void = (): void => {};
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  onBusy: (busy: boolean) => void = (): void => {};
  onDirty: (dirty: boolean) => void = (): void => {};
  onSaved: () => void = (): void => {};
  @State private draft: string = '';
  @State private changed: boolean = false;
  @State private checking: boolean = false;
  @State private saving: boolean = false;
  @State private valid: boolean = false;
  @State private message: string = '';
  @State private error: string = '';
  @State private panel: EditorPanel = 'none';
  @State private row: number = 1;
  @State private rows: number = 1;
  @State private goLine: string = '';
  @State private keyword: string = '';
  @State private exactCase: boolean = false;
  @State private matchIndex: number = -1;
  @State private matchCount: number = 0;
  @State private limited: boolean = false;
  @State private sections: YamlSection[] = [];
  @State private issues: YamlIssue[] = [];
  @State private issueCount: number = 0;
  @State private selectedStart: number = 0;
  @State private selectedEnd: number = 0;
  private controller?: TextAreaController;
  private reader: YamlLineSource = new YamlLineSource();
  private scroller: Scroller = new Scroller();
  private focused: boolean = false;
  private document: YamlDocument = new YamlDocument('');
  private found: YamlMatches = { items: [], truncated: false };
  private session: YamlSession | null = null;
  private review: YamlReview | null = null;
  private revision: number = 0;
  private cursor: number = 0;
  private timer: number = -1;
  private selectTimer: number = -1;
  private searchTimer: number = -1;
  private active: boolean = false;
  private inspecting: boolean = false;
  private queued: boolean = false;

  aboutToAppear(): void {
    this.active = true;
    if (this.previewText) {
      this.draft = this.previewText;
      this.indexDraft();
      return;
    }
    if (canIUse('SystemCapability.ArkUI.ArkUI.Full')) {
      try {
        this.controller = new TextAreaController();
      } catch (_error) {
        // Text editing and the indexed reader also work without caret restoration.
        this.controller = undefined;
      }
    }
    this.session = AppStateStore.getInstance().openYamlSession(this.profileId);
    if (!this.session) {
      this.error = this.english ? 'Profile unavailable.' : '配置已不存在。';
      return;
    }
    this.setDraft(this.session.original, true);
  }

  aboutToDisappear(): void {
    this.active = false;
    this.revision++;
    clearTimeout(this.timer);
    clearTimeout(this.selectTimer);
    clearTimeout(this.searchTimer);
    this.review = null;
    this.session = null;
    this.onDirty(false);
  }

  private setDraft(value: string, opening: boolean = false): void {
    if (!this.session || this.saving || (!opening && this.draft === value)) { return; }
    this.draft = value;
    this.changed = value !== this.session.original;
    this.onDirty(this.changed);
    this.review = null;
    this.revision++;
    this.error = '';
    this.checking = true;
    this.valid = false;
    this.issues = [];
    this.issueCount = 0;
    this.matchIndex = -1;
    this.matchCount = 0;
    this.queued = false;
    clearTimeout(this.timer);
    clearTimeout(this.selectTimer);
    this.timer = setTimeout((): void => { this.inspect(); }, opening ? 30 : 380);
  }

  private indexDraft(): void {
    if (this.document.text === this.draft) { return; }
    this.document = new YamlDocument(this.draft);
    this.reader.use(this.document);
    this.sections = this.document.sections;
    this.rows = this.document.lineCount;
    this.row = this.document.lineAt(this.cursor);
  }

  private async inspect(): Promise<void> {
    if (!this.active || !this.session) { return; }
    if (this.inspecting) { this.queued = true; return; }
    this.inspecting = true;
    this.queued = false;
    this.indexDraft();
    this.updateSearch();
    const id: number = this.revision;
    try {
      const result: YamlReview = await this.session.inspect(this.draft);
      if (!this.active || id !== this.revision) { return; }
      this.review = result;
      this.valid = result.valid;
      this.message = this.overview(result);
      this.issues = result.issues;
      this.issueCount = result.issueCount;
      if (!this.issues.length && this.panel === 'issues') { this.panel = 'none'; }
    } catch (_error) {
      if (this.active && id === this.revision) {
        this.valid = false;
        this.message = this.english ? 'Could not read this configuration.' : '无法读取配置，请检查格式。';
      }
    } finally {
      this.inspecting = false;
      if (this.active && id === this.revision) { this.checking = false; }
      if (this.active && this.queued) { this.inspect(); }
    }
  }

  private overview(result: YamlReview): string {
    if (!result.valid) {
      if (result.nativeStatus === 'unreadable') {
        return this.english ? 'Core could not read this YAML' : '本地内核无法解析此 YAML';
      }
      if (result.issues.some((i: YamlIssue): boolean => i.kind === 'missingOverride')) {
        return YamlInspection.message('missingOverride', this.english);
      }
      return this.english ? 'Check the YAML structure' : '请检查 YAML 结构和内容';
    }
    const status: string = result.nativeStatus === 'readable' ?
      (this.english ? 'Core can read' : '内核可解析') : (this.english ? 'Local outline' : '本地概览');
    return status + ' · ' + result.nodes + (this.english ? ' nodes · ' : ' 节点 · ') + result.groups +
      (this.english ? ' groups · ' : ' 组 · ') + result.rules + (this.english ? ' rules' : ' 规则');
  }

  private confirmSave(): void {
    if (!this.valid || this.checking || this.saving || !this.review) { return; }
    if (!this.changed) { this.onSaved(); return; }
    const review: YamlReview = this.review;
    if (!review.issues.length) { this.save(review); return; }
    this.getUIContext().showAlertDialog(PresentationStyle.choice(this.palette, 'normal', {
      title: this.english ? 'Save with warnings?' : '仍要保存吗？',
      message: this.english ? 'The local check found potential issues. Inspect the highlighted lines before continuing.' :
        '本地检查发现可能的问题，建议先查看对应行再继续。',
      primaryButton: { value: this.english ? 'Review' : '查看提示', action: (): void => { this.showPanel('issues'); } },
      secondaryButton: { value: this.english ? 'Save anyway' : '仍然保存', action: (): void => { this.save(review); } }
    }));
  }

  private async save(review: YamlReview): Promise<void> {
    if (this.saving || !this.active || review !== this.review) { return; }
    this.saving = true;
    this.onBusy(true);
    let message: string = '';
    try { message = await review.save(); }
    catch (_error) { message = this.english ? 'Could not save this profile.' : '保存配置失败。'; }
    if (!this.active) { return; }
    this.saving = false;
    this.onBusy(false);
    if (!message) {
      this.onDirty(false);
      this.onSaved();
      return;
    }
    this.error = message;
    this.checking = true;
    this.inspect();
  }

  private resetDraft(): void {
    if (!this.changed || this.saving) { return; }
    this.getUIContext().showAlertDialog(PresentationStyle.choice(this.palette, 'destructive', {
      title: this.english ? 'Revert unsaved changes?' : '还原未保存的修改？',
      message: this.english ? 'This returns the editor to the text you opened.' : '将还原为打开编辑器时的内容。',
      primaryButton: { value: this.english ? 'Cancel' : '取消', action: (): void => {} },
      secondaryButton: { value: this.english ? 'Revert' : '确认还原', action: (): void => {
        if (this.session) {
          this.cursor = 0;
          this.setDraft(this.session.original);
          this.panel = 'none';
        }
      } }
    }));
  }

  private showPanel(panel: EditorPanel): void {
    this.indexDraft();
    if (this.panel === 'none' && panel !== 'none') {
      this.controller?.stopEditing();
      this.focused = false;
      this.selectedStart = this.cursor;
      this.selectedEnd = this.cursor;
    }
    LexiMotion.disclose(this.getUIContext(), this.reduceMotion, (): void => {
      this.panel = panel;
    });
    if (panel === 'jump') { this.goLine = ''; }
    if (panel === 'find') { this.updateSearch(); }
    if (panel !== 'none') { this.scrollReader(); }
  }

  private updateSearch(): void {
    clearTimeout(this.searchTimer);
    this.indexDraft();
    this.found = this.document.find(this.keyword, this.exactCase);
    this.matchCount = this.found.items.length;
    this.limited = this.found.truncated;
    this.matchIndex = -1;
  }

  private search(value: string): void {
    // ArkUI can echo a programmatic text update when the find bar mounts.
    // Keep the match already selected by the dialer shortcut.
    if (value === this.keyword) { return; }
    this.keyword = value;
    this.matchIndex = -1;
    this.matchCount = 0;
    this.limited = false;
    clearTimeout(this.searchTimer);
    this.searchTimer = setTimeout((): void => { this.updateSearch(); }, 120);
  }

  private move(step: number): void {
    if (!this.matchCount) { this.updateSearch(); }
    if (!this.matchCount) { return; }
    if (this.matchIndex < 0) { this.matchIndex = step > 0 ? 0 : this.matchCount - 1; }
    else { this.matchIndex = (this.matchIndex + this.matchCount + step) % this.matchCount; }
    this.highlight(this.found.items[this.matchIndex]);
  }

  private go(line: number): void {
    this.indexDraft();
    const range: YamlRange | null = this.document.lineRange(line);
    if (range) { this.highlight(range); }
  }

  private focusField(id: string): void {
    try { this.getUIContext().getFocusController().requestFocus(id); }
    catch (_error) { /* A soft keyboard can be dismissing as the panel changes. */ }
  }

  private highlight(range: YamlRange): void {
    this.cursor = range.start;
    this.row = this.document.lineAt(range.start);
    this.selectedStart = range.start;
    this.selectedEnd = range.end;
    this.scrollReader();
  }

  private scrollReader(): void {
    clearTimeout(this.selectTimer);
    this.selectTimer = setTimeout((): void => {
      if (this.active && (this.panel !== 'none' || this.previewText.length > 0)) {
        this.scroller.scrollToIndex(this.row - 1, false, ScrollAlign.CENTER);
      }
    }, 40);
  }

  private restorePosition(): void {
    clearTimeout(this.selectTimer);
    this.selectTimer = setTimeout((): void => {
      if (!this.active || this.panel !== 'none' || !this.controller || this.focused) { return; }
      this.controller.caretPosition(this.cursor);
      this.controller.scrollToVisible({ start: this.cursor, end: this.cursor });
    }, 50);
  }

  private handleKey(event: KeyEvent): void {
    if (this.saving || event.type !== KeyType.Down) { return; }
    if (event.keyCode === KeyCode.KEYCODE_ESCAPE && this.panel !== 'none') {
      this.showPanel('none');
      event.stopPropagation();
      return;
    }
    try {
      if (!event.getModifierKeyState ||
        (!event.getModifierKeyState(['Ctrl']) && !event.getModifierKeyState(['Meta']))) { return; }
    } catch (_error) { return; }
    if (event.keyCode === KeyCode.KEYCODE_S && !this.previewText) { this.confirmSave(); }
    else if (event.keyCode === KeyCode.KEYCODE_F) {
      this.showPanel('find');
      setTimeout((): void => {
        if (this.active && this.panel === 'find') { this.focusField('profile-yaml-search'); }
      }, 50);
    } else if (event.keyCode === KeyCode.KEYCODE_G) {
      this.showPanel('jump');
      setTimeout((): void => {
        if (this.active && this.panel === 'jump') { this.focusField('profile-yaml-line'); }
      }, 50);
    } else { return; }
    event.stopPropagation();
  }

  private issueText(item: YamlIssue): string {
    const location: string = item.line ? (this.english ? 'Line ' + item.line : '第 ' + item.line + ' 行') + ' · ' : '';
    const related: string = item.relatedLine ?
      (this.english ? ' (first on line ' + item.relatedLine + ')' : '（首次出现在第 ' + item.relatedLine + ' 行）') : '';
    return location + YamlInspection.message(item.kind, this.english) + related +
      (item.count > 1 ? ' × ' + item.count : '');
  }

  private resultText(): string {
    if (!this.keyword.length) { return ''; }
    if (!this.matchCount) { return this.english ? 'No matches' : '无匹配'; }
    const count: string = String(this.matchCount) + (this.limited ? '+' : '');
    if (this.matchIndex < 0) { return count + (this.english ? ' results' : ' 处'); }
    return (this.matchIndex + 1) + ' / ' + count;
  }

  @Builder
  panelButton(key: EditorPanel, title: string) {
    Button(title).height(44).accessibilitySelected(this.panel === key).fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
      .fontColor(this.panel === key ? this.palette.onPrimary : this.palette.primaryText)
      .backgroundColor(this.panel === key ? this.palette.primary : this.palette.primarySoft)
      .padding({ left: 12, right: 12 }).borderRadius(Radius.S)
      .animation(LexiMotion.selection(this.reduceMotion))
      .clickEffect(LexiMotion.press(this.reduceMotion))
      .onClick((): void => { this.showPanel(this.panel === key ? 'none' : key); })
  }

  @Builder
  findBar() {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        TextInput({ text: this.keyword, placeholder: this.english ? 'Find text in YAML' : '在 YAML 中查找' })
          .id('profile-yaml-search').layoutWeight(1).height(44).fontSize(TypeScale.SUB).maxLength(256)
          .fontColor(this.palette.onSurface).placeholderColor(this.palette.onSurfaceVariant)
          .backgroundColor(this.palette.inset).borderRadius(Radius.S)
          .cancelButton({ style: CancelButtonStyle.INPUT })
          .onChange((value: string): void => { this.search(value); })
          .onSubmit((): void => { this.move(1); })
        Button('Aa').accessibilitySelected(this.exactCase).height(44).width(44).padding(0).fontSize(TypeScale.SUB)
          .accessibilityText(this.english ? 'Match case' : '区分大小写')
          .fontColor(this.exactCase ? this.palette.onPrimary : this.palette.onSurface)
          .backgroundColor(this.exactCase ? this.palette.primary : this.palette.block)
          .borderRadius(Radius.S)
          .animation(LexiMotion.selection(this.reduceMotion))
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => { this.exactCase = !this.exactCase; this.updateSearch(); })
      }.width('100%')
      Row({ space: 8 }) {
        Text(this.resultText()).fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).layoutWeight(1)
        Button(this.english ? 'Previous' : '上一个').height(44).fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.onSurface).backgroundColor(this.palette.block)
          .enabled(this.matchCount > 0)
          .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
          .onClick((): void => { this.move(-1); })
        Button(this.english ? 'Next' : '下一个').height(44).fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.onPrimary).backgroundColor(this.palette.primary)
          .enabled(this.matchCount > 0)
          .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
          .onClick((): void => { this.move(1); })
      }.width('100%')
    }.width('100%').padding(10).backgroundColor(this.palette.card).borderRadius(Radius.M)
      .transition(LexiMotion.panel(this.reduceMotion))
  }

  @Builder
  jumpBar() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        TextInput({ text: this.goLine, placeholder: (this.english ? 'Line 1–' : '行号 1–') + this.rows })
          .id('profile-yaml-line').type(InputType.Number).maxLength(8).layoutWeight(1).height(44)
          .fontSize(TypeScale.SUB).fontColor(this.palette.onSurface).placeholderColor(this.palette.onSurfaceVariant)
          .backgroundColor(this.palette.inset).borderRadius(Radius.S)
          .cancelButton({ style: CancelButtonStyle.INPUT })
          .onChange((value: string): void => { this.goLine = value; })
          .onSubmit((): void => { this.go(Number(this.goLine)); })
        Button(this.english ? 'Go to line' : '跳转').height(44).fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.onPrimary).backgroundColor(this.palette.primary)
          .enabled(Number(this.goLine) >= 1 && Number(this.goLine) <= this.rows)
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => { this.go(Number(this.goLine)); })
      }.width('100%').padding({ left: 10, right: 10 })
      if (this.sections.length) {
        List({ space: 6 }) {
          ForEach(this.sections, (section: YamlSection) => {
            ListItem() {
              Button(section.name).height(44).fontSize(TypeScale.CAPTION).fontFamily('monospace')
                .fontColor(this.palette.onSurface).backgroundColor(this.palette.block)
                .padding({ left: 10, right: 10 })
                .clickEffect(LexiMotion.press(this.reduceMotion))
                .onClick((): void => { this.go(section.line); })
            }
          }, (section: YamlSection): string => section.name + '_' + section.line)
        }
        .listDirection(Axis.Horizontal).alignListItem(ListItemAlign.Center).scrollBar(BarState.Off)
        .contentStartOffset(10).contentEndOffset(10).width('100%').height(46)
      }
    }.width('100%').padding({ top: 10, bottom: 10 }).backgroundColor(this.palette.card)
      .border({ width: 0.5, color: this.palette.cardBorder }).borderRadius(Radius.M).clip(true)
      .transition(LexiMotion.panel(this.reduceMotion))
  }

  @Builder
  issuePanel() {
    Scroll() {
      Column({ space: 6 }) {
        ForEach(this.issues, (item: YamlIssue, index: number) => {
          Button({ type: ButtonType.Normal }) {
            Row({ space: 8 }) {
              Text(this.issueText(item)).layoutWeight(1).fontSize(TypeScale.SUB).fontColor(this.palette.onWarnContainer)
              if (item.line > 0) {
                SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(13).fontColor([this.palette.onWarnContainer])
              }
            }.width('100%').padding(10)
          }
          .width('100%').padding(0).constraintSize({ minHeight: 38 })
          .backgroundColor(this.palette.warnContainer).borderRadius(Radius.S)
          .clickEffect(LexiMotion.press(this.reduceMotion || !item.line, 'row'))
          .onClick((): void => { if (item.line) { this.go(item.line); } })
        }, (item: YamlIssue, index: number): string => item.kind + '_' + item.line + '_' + index + '_' + item.count)
        Text(this.english ? 'Local hints are limited to the first 48 groups. Tap a line to locate it.' :
          '仅显示前 48 组提示，点击带行号的提示可定位原文。')
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).width('100%')
      }.width('100%')
    }.width('100%').constraintSize({ maxHeight: 150 }).scrollBar(BarState.Auto)
      .transition(LexiMotion.panel(this.reduceMotion))
  }

  @Builder
  sourceLine(item: YamlLine) {
    Row({ space: 8 }) {
      Text(String(item.number)).width(44).textAlign(TextAlign.End).fontFamily('monospace')
        .fontSize(TypeScale.MICRO).fontColor(item.number === this.row ? this.palette.primaryText : this.palette.onSurfaceVariant)
      if (item.number === this.row && this.selectedEnd > this.selectedStart && this.panel === 'find') {
        Text() {
          Span(item.text.substring(0, this.selectedStart - item.start))
          Span(item.text.substring(this.selectedStart - item.start, this.selectedEnd - item.start))
            .fontColor(this.palette.onPrimary).textBackgroundStyle({ color: this.palette.primary, radius: 3 })
          Span(item.text.substring(this.selectedEnd - item.start))
        }
        .fontFamily('monospace').fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurface)
        .layoutWeight(1).wordBreak(WordBreak.BREAK_ALL).copyOption(this.previewText ? CopyOptions.LocalDevice : CopyOptions.None)
      } else {
        Text(item.text || ' ').fontFamily('monospace').fontSize(TypeScale.CAPTION)
          .fontColor(item.number === this.row ? this.palette.primaryText : this.palette.onSurface)
          .layoutWeight(1).wordBreak(WordBreak.BREAK_ALL).copyOption(this.previewText ? CopyOptions.LocalDevice : CopyOptions.None)
      }
    }
    .width('100%').alignItems(VerticalAlign.Top).padding({ top: 4, bottom: 4, right: 8 })
    .backgroundColor(item.number === this.row ? this.palette.primarySoft : Color.Transparent)
    .onClick((): void => { this.go(item.number); })
  }

  @Builder
  readOnlyLines() {
    List({ scroller: this.scroller }) {
      LazyForEach(this.reader, (item: YamlLine) => {
        ListItem() { this.sourceLine(item) }
      }, (item: YamlLine): string => 'line_' + item.number)
    }
    .layoutWeight(1).width('100%').cachedCount(6).padding({ top: 8, bottom: 8, left: 4, right: 4 })
    .backgroundColor(this.palette.card).borderRadius(Radius.L).scrollBar(BarState.Auto)
    .onAppear((): void => { this.scrollReader(); })
  }

  @Builder
  previewActions() {
    Row({ space: 8 }) {
      Text(this.english ? 'Runtime YAML · Read only' : '运行配置 · 只读')
        .fontColor(this.palette.onSurface).fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium).layoutWeight(1)
      Button(this.english ? 'Copy' : '复制').height(44).fontSize(TypeScale.SUB).padding({ left: 14, right: 14 })
        .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
        .clickEffect(LexiMotion.press(this.reduceMotion))
        .onClick((): void => { this.onPreviewCopy(); })
      Button(this.english ? 'Close' : '收起').height(44).fontSize(TypeScale.SUB).padding({ left: 14, right: 14 })
        .fontColor(this.palette.onPrimary).backgroundColor(this.palette.primary)
        .clickEffect(LexiMotion.press(this.reduceMotion))
        .onClick((): void => { this.onPreviewClose(); })
    }.width('100%')
    Text(this.previewNote || (this.english ? 'This file may contain credentials. Keep it private.' : '配置可能包含凭据，请勿公开分享。'))
      .width('100%').fontSize(TypeScale.CAPTION).fontColor(this.palette.onWarnContainer)
      .backgroundColor(this.palette.warnContainer).padding(9).borderRadius(Radius.S)
  }

  @Builder
  editActions() {
    Row({ space: 8 }) {
      if (this.checking) {
        LoadingProgress().width(16).height(16).color(this.palette.primary)
      } else {
        Circle({ width: 8, height: 8 })
          .fill(!this.valid ? this.palette.error : (this.issueCount ? this.palette.warn : this.palette.ok))
      }
      Text(this.checking ? (this.english ? 'Checking locally…' : '正在本地检查…') : this.message)
        .layoutWeight(1).fontSize(TypeScale.CAPTION)
        .fontColor(this.checking || this.valid ? this.palette.onSurfaceVariant : this.palette.error)
      Button(this.saving ? (this.english ? 'Saving…' : '保存中…') : (this.english ? 'Save' : '保存'))
        .fontColor(this.palette.onPrimary).fontWeight(FontWeight.Medium).fontSize(TypeScale.SUB)
        .backgroundColor(this.palette.primary).height(44).padding({ left: 15, right: 15 })
        .enabled(this.valid && !this.saving && !this.checking)
        .clickEffect(LexiMotion.press(this.reduceMotion || this.saving || this.checking))
        .onClick((): void => { this.confirmSave(); })
    }.width('100%')
  }

  build() {
    Column({ space: 8 }) {
      if (this.previewText) {
        this.previewActions()
      } else {
        this.editActions()
      }
      if (this.error) {
        Text(this.error).width('100%').fontSize(TypeScale.SUB).fontColor(this.palette.onErrorContainer)
          .padding(10).backgroundColor(this.palette.errorContainer).borderRadius(Radius.S)
      }
      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center,
        space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(4) } }) {
        this.panelButton('find', this.english ? 'Find' : '查找')
        this.panelButton('jump', this.english ? 'Go to' : '定位')
        if (this.previewText) {
          Button(this.english ? 'Dialer' : '跳转到链路').height(44).fontSize(TypeScale.CAPTION)
            .padding({ left: 12, right: 12 }).borderRadius(Radius.S)
            .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => {
              if (this.keyword !== 'dialer-proxy:' || this.panel !== 'find') {
                this.keyword = 'dialer-proxy:';
                this.showPanel('find');
              }
              this.move(1);
            })
        }
        if (this.issues.length) {
          Button((this.english ? 'Hints ' : '提示 ') + this.issueCount).height(44).fontSize(TypeScale.CAPTION)
            .padding({ left: 10, right: 10 }).borderRadius(Radius.S)
            .fontColor(this.palette.onWarnContainer).backgroundColor(this.palette.warnContainer)
            .animation(LexiMotion.selection(this.reduceMotion))
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => { this.showPanel(this.panel === 'issues' ? 'none' : 'issues'); })
        }
        if (this.changed) {
          Button(this.english ? 'Revert' : '还原').height(44).fontSize(TypeScale.CAPTION)
            .fontColor(this.palette.onSurface).backgroundColor(this.palette.block).borderRadius(Radius.S)
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => { this.resetDraft(); })
        }
      }.width('100%').enabled(!this.saving)
      if (this.panel === 'find') {
        this.findBar()
      } else if (this.panel === 'jump') {
        this.jumpBar()
      } else if (this.panel === 'issues' && this.issues.length) {
        this.issuePanel()
      }
      if (this.panel === 'none' && !this.previewText) {
        TextArea({ text: this.draft, controller: this.controller })
          .id('profile-yaml-content').layoutWeight(1).width('100%').fontSize(TypeScale.CAPTION)
          .fontFamily('monospace').fontColor(this.palette.onSurface).backgroundColor(this.palette.card)
          .borderRadius(Radius.L).padding(14).barState(BarState.Auto)
          .enabled(!this.saving).onChange((text: string): void => { this.setDraft(text); })
          .onAppear((): void => { this.restorePosition(); })
          .onFocus((): void => { this.focused = true; })
          .onBlur((): void => { this.focused = false; })
          .onTextSelectionChange((start: number, end: number): void => {
            if (!this.focused) { return; }
            this.cursor = start;
            if (this.document.text === this.draft) { this.row = this.document.lineAt(start); }
          })
      } else {
        this.readOnlyLines()
      }
      Row({ space: 8 }) {
        Text((this.english ? 'Line ' : '行 ') + this.row + ' / ' + this.rows)
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).fontFeature('"tnum" on')
        if (this.changed) {
          Text(this.english ? 'Unsaved' : '未保存').fontSize(TypeScale.CAPTION).fontColor(this.palette.primaryText)
        }
        Blank()
        if (this.panel !== 'none') {
          Button(this.previewText ? (this.english ? 'Hide controls' : '收起工具') :
            (this.english ? 'Back to edit' : '返回编辑')).fontSize(TypeScale.CAPTION).height(44)
            .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => { this.showPanel('none'); })
        }
      }.width('100%').constraintSize({ minHeight: 32 })
    }
    .width('100%').height('100%').constraintSize({ maxWidth: WORKSPACE_TOOL_MAX_WIDTH })
    .padding({ left: 18, right: 18, top: 4, bottom: ResponsiveLayout.secondaryBottomPadding(this.bottomInset) })
    .onKeyEvent((event: KeyEvent): void => { this.handleKey(event); })
  }
}
