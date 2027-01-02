import { LexiMotion } from '../common/LexiMotion';
import { SheetAction } from './DetailChrome';
import { PresentationStyle } from '../common/PresentationStyle';
import { Radius, TypeScale } from '../common/DesignTokens';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { LexiLazyDataSource } from '../common/LazyDataSource';
import { ResponsiveLayout } from '../common/ResponsiveLayout';
import { WORKSPACE_TOOL_MAX_WIDTH } from '../common/WorkspaceLayout';
import type { ClashProxyEntry } from '../core/ClashUriParser';
import type { ProfileSubscriptionModel } from '../core/CoreProtocol';
import { DraftNodeRow, DraftRows, DraftView, NodeDraft } from '../core/NodeDraft';
import type { NodeEditReceipt, NodeEditSession, NodeInsertPosition } from '../core/NodeEdits';
import type { NodeDestination } from '../core/NodeImports';
import { AppStateStore } from '../store/AppStateStore';
import { MonitorChoice, MonitorSearchRow } from './MonitorControls';
import { NodeImportPanel } from './NodeImportPanel';

@Component
struct NodeEditRow {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop english: boolean = false;
  @Prop item: DraftNodeRow;
  @Prop allowMove: boolean = true;
  onMark: () => void = (): void => {};
  onChange: (delta: number) => void = (_delta: number): void => {};

  private detail(): string {
    const protocol: string = this.item.protocol.toUpperCase();
    if (this.item.section === 'original') {
      return protocol + (this.item.local ? (this.english ? ' · Local' : ' · 本地节点') : '');
    }
    const where: string = this.item.section === 'prepend' ? (this.english ? 'Prepend' : '前置') :
      (this.english ? 'Append' : '后置');
    return where + ' · ' + protocol + ' · ' + this.item.address;
  }

  @Builder
  action(delta: number, label: string, icon: Resource, enabled: boolean) {
    Button({ type: ButtonType.Circle }) {
      SymbolGlyph(icon).fontSize(14).fontColor([delta ? this.palette.onSurface : this.palette.onErrorContainer])
    }.width(44).height(44).padding(0).backgroundColor(delta ? this.palette.block : this.palette.errorContainer)
      .accessibilityText(label + ' ' + this.item.name).enabled(enabled).opacity(enabled ? 1 : 0.45)
      .clickEffect(LexiMotion.press(this.reduceMotion || !enabled, 'icon'))
      .onClick((): void => { this.onChange(delta); })
  }

  build() {
    Row({ space: 7 }) {
      Column({ space: 5 }) {
        Text(this.item.name).fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium)
          .fontColor(this.item.removed ? this.palette.error : this.palette.onSurface)
          .decoration({ type: this.item.removed ? TextDecorationType.LineThrough : TextDecorationType.None })
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.detail()).fontSize(TypeScale.CAPTION)
          .fontColor(this.item.section === 'original' ? this.palette.onSurfaceVariant : this.palette.primaryText)
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.item.group) {
          Text((this.english ? 'Group · ' : '目标组 · ') + this.item.group).fontSize(TypeScale.CAPTION)
            .fontColor(this.palette.primaryText).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (this.item.section === 'original') {
        Button(this.item.removed ? (this.english ? 'Undo' : '撤销') : (this.english ? 'Remove' : '删除'))
          .height(44).fontSize(TypeScale.SUB).fontColor(this.item.removed ? this.palette.primaryText : this.palette.error)
          .padding({ left: 14, right: 14 }).borderRadius(Radius.M)
          .backgroundColor(this.item.removed ? this.palette.primarySoft : this.palette.block)
          .accessibilityDescription(this.item.name)
          .animation(LexiMotion.selection(this.reduceMotion))
          .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
          .onClick((): void => { this.onMark(); })
      } else {
        if (this.allowMove) {
          this.action(-1, this.english ? 'Move up' : '上移', $r('sys.symbol.chevron_up'), this.item.index > 0)
          this.action(1, this.english ? 'Move down' : '下移', $r('sys.symbol.chevron_down'), !this.item.last)
        }
        this.action(0, this.english ? 'Remove' : '移除', $r('sys.symbol.xmark'), true)
      }
    }.width('100%').padding({ left: 14, right: 10, top: 9, bottom: 9 })
  }
}

@Component
export struct NodeEditor {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop english: boolean = false;
  @Prop profileId: string = '';
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  onDirty: (dirty: boolean) => void = (): void => {};
  onBusy: (busy: boolean) => void = (): void => {};
  onClose: () => void = (): void => {};
  onSaved: () => void = (): void => {};
  @State private loading: boolean = true;
  @State private saving: boolean = false;
  @State private query: string = '';
  @State private view: DraftView = 'all';
  @State private showImport: boolean = false;
  @State private remote: boolean = false;
  @State private hasLocal: boolean = false;
  @State private added: number = 0;
  @State private removed: number = 0;
  @State private remaining: number = 0;
  @State private matches: number = 0;
  @State private markCount: number = 0;
  @State private undo: boolean = false;
  @State private error: string = '';

  private draft: NodeDraft | null = null;
  private source: LexiLazyDataSource<DraftNodeRow> = new LexiLazyDataSource<DraftNodeRow>();
  private scroller: Scroller = new Scroller();
  private alive: boolean = false;
  private searchTimer: number = -1;
  private revision: number = 0;

  aboutToAppear(): void {
    this.alive = true;
    this.load();
  }

  aboutToDisappear(): void {
    this.alive = false;
    this.draft = null;
    clearTimeout(this.searchTimer);
    this.onDirty(false);
  }

  private async load(): Promise<void> {
    const store: AppStateStore = AppStateStore.getInstance();
    const session: NodeEditSession | null = store.openNodeSession(this.profileId);
    const profile: ProfileSubscriptionModel | undefined = store.profiles.find(
      (item: ProfileSubscriptionModel): boolean => item.id === this.profileId);
    try {
      if (!profile || !session) { throw new Error('Missing profile'); }
      const draft: NodeDraft = await NodeDraft.open(profile, session);
      if (!this.alive) { return; }
      if (!session.current()) { throw new Error('Profile changed'); }
      this.draft = draft;
      this.remote = profile.sourceType === 'url';
      this.hasLocal = draft.hasPinned;
      this.refresh(false);
    } catch (_error) {
      if (this.alive) {
        this.error = this.english ? 'Could not read this list. Reopen the profile or check the YAML.' :
          '无法完整读取节点列表，请重新打开配置或检查 YAML。';
      }
    } finally { if (this.alive) { this.loading = false; } }
  }

  private refresh(scroll: boolean): void {
    clearTimeout(this.searchTimer);
    if (!this.draft) { return; }
    const rows: DraftRows = this.draft.rows(this.query, this.view);
    this.added = this.draft.addedCount;
    this.removed = this.draft.removedCount;
    this.remaining = this.draft.remaining;
    this.onDirty(!!(this.added || this.removed));
    this.matches = rows.items.length;
    this.undo = rows.marked > 0 && rows.marked === rows.removable;
    this.markCount = this.undo ? rows.marked : rows.removable - rows.marked;
    this.revision++;
    this.source.replaceAll(rows.items);
    if (scroll) { this.scroller.scrollToIndex(0); }
  }

  private setView(value: DraftView): void {
    this.view = value;
    this.refresh(true);
  }

  private async add(entries: ClashProxyEntry[], position: NodeInsertPosition, group: string): Promise<string> {
    if (!this.draft || this.saving) { return this.english ? 'Try again later.' : '请稍后再试。'; }
    if (!this.draft.add(entries, position, group)) {
      return this.english ? 'The profile or group changed. Reopen the editor.' : '配置或目标组已变更，请重新打开编辑器。';
    }
    this.showImport = false;
    this.query = '';
    this.error = '';
    this.setView('added');
    return '';
  }

  private mark(rows: DraftNodeRow[], remove: boolean): void {
    this.draft?.mark(rows, remove);
    this.error = '';
    this.refresh(false);
  }

  private change(item: DraftNodeRow, delta: number): void {
    if (this.draft?.changeAdded(item, delta)) {
      this.error = '';
      this.refresh(false);
    }
  }

  private async apply(): Promise<void> {
    if (!this.draft || !this.alive || this.saving) { return; }
    this.saving = true;
    this.onBusy(true);
    this.error = '';
    try {
      const receipt: NodeEditReceipt = await this.draft.save();
      if (this.alive) { this.error = receipt.error; }
    } catch (_error) {
      this.error = this.english ? 'Could not save nodes.' : '节点保存失败。';
    } finally {
      this.saving = false;
      this.onBusy(false);
    }
    if (this.alive && !this.error) { this.onSaved(); }
  }

  private save(): void {
    if (!this.draft || this.saving) { return; }
    if (!this.removed) { this.apply(); return; }
    let message: string = this.english ? 'Remove ' + this.removed + ' nodes and add ' + this.added +
      '. The profile will have ' + this.remaining + ' nodes.' :
      '将移除 ' + this.removed + ' 个节点，新增 ' + this.added + ' 个，保留 ' + this.remaining + ' 个节点。';
    if (this.remote) {
      message += this.english ? '\nSubscription nodes can return on the next update.' :
        '\n订阅提供的节点在下次更新时可能重新出现。';
    }
    this.getUIContext().showAlertDialog(PresentationStyle.choice(this.palette, 'destructive', {
      title: this.english ? 'Save node changes?' : '保存节点修改？', message: message,
      primaryButton: { value: this.english ? 'Cancel' : '取消', action: (): void => {} },
      secondaryButton: { value: this.english ? 'Save & remove' : '保存并移除', action: (): void => { this.apply(); } }
    }));
  }

  @Builder
  filters() {
    List({ space: 6 }) {
      ListItem() {
        MonitorChoice({
          palette: this.palette, compact: true, picked: this.view === 'all', labelText: this.english ? 'All' : '全部',
          onPick: (): void => { this.setView('all'); }
        })
      }
      if (this.hasLocal) {
        ListItem() {
          MonitorChoice({
            palette: this.palette, compact: true, picked: this.view === 'local',
            labelText: this.english ? 'Local' : '本地节点', onPick: (): void => { this.setView('local'); }
          })
        }
      }
      ListItem() {
        MonitorChoice({
          palette: this.palette, compact: true, picked: this.view === 'added',
          labelText: (this.english ? 'Added ' : '新增 ') + this.added, onPick: (): void => { this.setView('added'); }
        })
      }
      ListItem() {
        MonitorChoice({
          palette: this.palette, compact: true, picked: this.view === 'removed',
          labelText: (this.english ? 'Removed ' : '待删除 ') + this.removed,
          onPick: (): void => { this.setView('removed'); }
        })
      }
    }
    .listDirection(Axis.Horizontal).alignListItem(ListItemAlign.Center).scrollBar(BarState.Off)
    .width('100%').height(44)
  }

  @Builder
  nodeActions() {
    Row({ space: 10 }) {
      Text((this.english ? 'After saving · ' : '保存后 · ') + this.remaining +
        (this.english ? (this.remaining === 1 ? ' node' : ' nodes') : ' 个节点'))
        .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
        .fontColor(this.palette.onSurface).layoutWeight(1)
      Button(this.showImport ? (this.english ? 'Hide' : '收起') : (this.english ? '+ Add nodes' : '+ 添加节点'))
        .height(44).fontSize(TypeScale.SUB).fontColor(this.palette.primaryText)
        .backgroundColor(this.palette.primarySoft)
        .animation(LexiMotion.selection(this.reduceMotion))
        .clickEffect(LexiMotion.press(this.reduceMotion))
        .onClick((): void => {
          LexiMotion.disclose(this.getUIContext(), this.reduceMotion, (): void => {
            this.showImport = !this.showImport;
          });
          this.scroller.scrollToIndex(0);
        })
    }.width('100%')
  }

  @Builder
  listHeading() {
    Column({ space: 10 }) {
      if (this.showImport) {
        Column() {
          NodeImportPanel({
            palette: this.palette, english: this.english,
            destination: (): NodeDestination | null => this.draft?.destination() ?? null,
            onImportEntries: (entries: ClashProxyEntry[], position: NodeInsertPosition, group: string): Promise<string> =>
              this.add(entries, position, group)
          })
        }.width('100%').padding(12).borderRadius(Radius.L).backgroundColor(this.palette.card)
          .transition(LexiMotion.panel(this.reduceMotion))
      }
      MonitorSearchRow({
        palette: this.palette, keyword: this.query, fullWidth: true,
        placeholderText: this.english ? 'Search names or protocols' : '搜索节点名称或协议',
        onKeywordChange: (text: string): void => {
          this.query = text;
          this.markCount = 0;
          clearTimeout(this.searchTimer);
          this.searchTimer = setTimeout((): void => { this.refresh(false); }, 120);
        }
      })
      this.filters()
      Row({ space: 8 }) {
        Text(this.matches + (this.english ? (this.matches === 1 ? ' match' : ' matches') : ' 项结果'))
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).layoutWeight(1)
        if (this.markCount > 0 && (this.query.trim().length || this.undo)) {
          Button((this.undo ? (this.english ? 'Undo · ' : '批量撤销 · ') :
            (this.english ? 'Mark for removal · ' : '标记删除 · ')) + this.markCount)
            .height(44).fontSize(TypeScale.CAPTION).fontColor(this.undo ? this.palette.primaryText : this.palette.onErrorContainer)
            .backgroundColor(this.undo ? this.palette.primarySoft : this.palette.errorContainer)
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => {
              if (this.draft) { this.mark(this.draft.rows(this.query, this.view).items, !this.undo); }
            })
        }
      }.width('100%').constraintSize({ minHeight: 32 })
      if (!this.matches) {
        Text(this.english ? 'No matching nodes' : '暂无符合条件的节点')
          .fontSize(TypeScale.BODY).fontColor(this.palette.onSurfaceVariant).padding(18)
      }
    }.width('100%').padding({ bottom: 6 })
  }

  build() {
    Column({ space: 10 }) {
      if (this.loading) {
        LoadingProgress().width(26).height(26).color(this.palette.primary)
      } else if (this.draft) {
        this.nodeActions()
        List({ scroller: this.scroller, space: 3 }) {
          ListItem() { this.listHeading() }
          LazyForEach(this.source, (row: DraftNodeRow) => {
            ListItem() {
              NodeEditRow({
                palette: this.palette, english: this.english, item: row,
                onChange: (delta: number): void => { this.change(row, delta); },
                onMark: (): void => { this.mark([row], !row.removed); }
              })
            }.backgroundColor(this.palette.card).borderRadius(Radius.M)
          }, (row: DraftNodeRow): string => String(this.revision) + ':' + row.section + ':' + row.index)
        }.layoutWeight(1).width('100%').cachedCount(4).enabled(!this.saving)
      }
      if (this.error) {
        Text(this.error).fontSize(TypeScale.SUB).fontColor(this.palette.onErrorContainer).width('100%')
          .padding(10).backgroundColor(this.palette.errorContainer).borderRadius(Radius.S)
      }
      Row({ space: 12 }) {
        SheetAction({
          palette: this.palette, onPage: true, labelText: this.english ? 'Cancel' : '取消', available: !this.saving,
          onPress: (): void => { this.onClose(); }
        }).layoutWeight(1)
        SheetAction({
          palette: this.palette, onPage: true, role: 'primary',
          labelText: this.saving ? (this.english ? 'Saving…' : '保存中…') : (this.english ? 'Save' : '保存'),
          available: !this.saving && (this.added > 0 || this.removed > 0), onPress: (): void => { this.save(); }
        }).layoutWeight(1.4)
      }.width('100%')
    }.width('100%').height('100%').constraintSize({ maxWidth: WORKSPACE_TOOL_MAX_WIDTH })
      .padding({ left: 18, right: 18, top: 4, bottom: ResponsiveLayout.secondaryBottomPadding(this.bottomInset) })
  }
}
