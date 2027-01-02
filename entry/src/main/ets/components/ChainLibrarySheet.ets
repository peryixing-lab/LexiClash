import { LexiMotion } from '../common/LexiMotion';
import { LengthMetrics } from '@kit.ArkUI';
import { SheetAction, SheetHeading } from './DetailChrome';
import { PresentationStyle } from '../common/PresentationStyle';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { Radius, TypeScale } from '../common/DesignTokens';
import { LexiLazyDataSource } from '../common/LazyDataSource';
import type { ProxyChainPlan } from '../core/CoreProtocol';
import { ChainLibrary, ChainOption, ChainPlans, ChainStatus } from '../core/ChainPlans';
import { AppStateStore } from '../store/AppStateStore';
import { MonitorSearchRow } from './MonitorControls';

type Panel = 'list' | 'edit' | 'group' | 'node';
type EditMode = 'create' | 'replace' | 'repair';

interface PlanRow {
  plan: ProxyChainPlan;
  status: ChainStatus;
  active: boolean;
  draft: boolean;
}

function emptyPlan(): ProxyChainPlan {
  return { label: '', mode: 'rule', targetGroup: '', nodeNames: [] };
}

function emptyStatus(): ChainStatus {
  return { missing: [], outside: [], missingGroup: false, ready: false };
}

@Component
export struct ChainLibrarySheet {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop english: boolean = false;
  onClose: (message: string) => void = (_message: string): void => {};
  onRegister: (handler: () => void) => void = (_handler: () => void): void => {};
  @State private panel: Panel = 'list';
  @State private previous: Panel = 'list';
  @State private editMode: EditMode = 'create';
  @State private profile: string = '';
  @State private rows: PlanRow[] = [];
  @State private draft: ProxyChainPlan = emptyPlan();
  @State private draftStatus: ChainStatus = emptyStatus();
  @State private activePath: string = '';
  @State private subject: ProxyChainPlan = emptyPlan();
  @State private status: ChainStatus = emptyStatus();
  @State private name: string = '';
  @State private query: string = '';
  @State private error: string = '';
  @State private notice: string = '';
  @State private hop: number = -1;
  @State private optionsCount: number = 0;
  @State private version: number = 0;
  private initial: string = '';
  private store: AppStateStore = AppStateStore.getInstance();
  private library: ChainLibrary | null = null;
  private source: LexiLazyDataSource<ChainOption> = new LexiLazyDataSource<ChainOption>();
  private scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.onRegister((): void => { this.back(); });
    this.reload();
  }

  private visit(next: Panel): void {
    if (this.panel === next) { return; }
    this.previous = this.panel;
    this.panel = next;
  }

  private reload(message: string = ''): void {
    this.library = this.store.openChainLibrary();
    this.visit('list');
    this.error = '';
    this.notice = message;
    const lib: ChainLibrary | null = this.library;
    if (!lib) { this.onClose(''); return; }
    this.profile = lib.profile;
    this.draft = lib.draft;
    this.draftStatus = lib.catalog.inspect(lib.draft);
    this.activePath = lib.live ? this.route(lib.live) + ' · ' + lib.live.nodeNames.join(' → ') : '';
    this.rows = lib.saved.map((plan: ProxyChainPlan): PlanRow => {
      return { plan: plan, status: lib.catalog.inspect(plan), active: ChainPlans.sameRoute(plan, lib.live),
        draft: lib.mode === plan.mode && ChainPlans.sameRoute(plan, lib.draft) };
    });
    this.version++;
  }

  private route(plan: ProxyChainPlan): string {
    return plan.mode === 'global' ? (this.english ? 'Global' : '全局') :
      (this.english ? 'Rule · ' : '规则 · ') + (plan.targetGroup || (this.english ? 'Choose group' : '选择策略组'));
  }

  private title(): string {
    if (this.panel === 'list') { return this.english ? 'Chain plans' : '链式方案'; }
    if (this.panel === 'group') { return this.english ? 'Choose a group' : '选择策略组'; }
    if (this.panel === 'node') { return this.english ? 'Replace hop ' + (this.hop + 1) : '替换第 ' + (this.hop + 1) + ' 跳'; }
    if (this.editMode === 'repair') { return this.english ? 'Repair draft' : '修复草稿'; }
    if (this.editMode === 'replace') { return this.english ? 'Edit plan' : '编辑方案'; }
    return this.english ? 'Save draft as plan' : '将草稿存为方案';
  }

  private leaveEditor(): void {
    this.visit('list');
    this.error = '';
    this.notice = '';
  }

  private fingerprint(): string {
    return this.name + '\n' + JSON.stringify(this.subject);
  }

  private back(): void {
    if (this.panel === 'list') { this.onClose(''); return; }
    if (this.panel !== 'edit') { this.visit('edit'); return; }
    if (this.initial === this.fingerprint()) { this.leaveEditor(); return; }
    this.getUIContext().showAlertDialog(PresentationStyle.discard(this.palette, this.english,
      this.english ? 'Saved plans and the original draft will stay as they were.' : '原草稿和已保存的方案都会保留。',
      (): void => { this.leaveEditor(); }));
  }

  private defaultLabel(): string {
    const names: Set<string> = new Set<string>(this.rows.map((row: PlanRow): string => row.plan.label.toLowerCase()));
    const prefix: string = this.english ? 'Plan ' : '方案 ';
    let index: number = 1;
    while (names.has((prefix + index).toLowerCase())) { index++; }
    return prefix + index;
  }

  private edit(plan: ProxyChainPlan, mode: EditMode): void {
    if (!this.library) { return; }
    this.subject = ChainPlans.copy(plan);
    this.status = this.library.catalog.inspect(this.subject);
    this.name = mode === 'create' ? this.defaultLabel() : plan.label;
    this.editMode = mode;
    this.error = '';
    this.notice = '';
    this.initial = this.fingerprint();
    this.visit('edit');
  }

  private filterOptions(scroll: boolean = true): void {
    const lib: ChainLibrary | null = this.library;
    if (!lib) { return; }
    let options: ChainOption[] = [];
    if (this.panel === 'group') {
      const text: string = this.query.trim().toLowerCase();
      for (const group of lib.catalog.groups) {
        if (text && !group.toLowerCase().includes(text)) { continue; }
        const check: ProxyChainPlan = ChainPlans.copy(this.subject);
        check.targetGroup = group;
        const status: ChainStatus = lib.catalog.inspect(check);
        options.push({ name: group, protocol: ChainPlans.summary(status, this.english) });
      }
    } else {
      options = lib.catalog.choices(this.subject, this.query);
    }
    this.source.replaceAll(options);
    this.optionsCount = options.length;
    if (scroll && options.length) { this.scroller.scrollToIndex(0); }
  }

  private picker(index: number): void {
    this.error = '';
    this.hop = index;
    this.query = '';
    this.visit(index < 0 ? 'group' : 'node');
    this.filterOptions(false);
  }

  private choose(name: string): void {
    if (!this.library) { return; }
    const next: ProxyChainPlan = ChainPlans.copy(this.subject);
    if (this.panel === 'group') { next.targetGroup = name; }
    else if (this.panel === 'node' && this.hop >= 0 && this.hop < next.nodeNames.length) { next.nodeNames[this.hop] = name; }
    else { return; }
    this.subject = next;
    this.status = this.library.catalog.inspect(next);
    this.visit('edit');
  }

  private load(plan: ProxyChainPlan): void {
    if (!this.library) { return; }
    this.error = this.library.use(plan);
    if (!this.error) {
      this.onClose(this.english ? 'Draft updated. The active connection is unchanged.' : '草稿已更新，当前连接保持不变。');
    }
  }

  private confirmLoad(plan: ProxyChainPlan): void {
    if (!this.draft.nodeNames.length || ChainPlans.sameRoute(this.draft, plan)) { this.load(plan); return; }
    this.getUIContext().showAlertDialog(PresentationStyle.choice(this.palette, 'destructive', {
      title: this.english ? 'Replace the current draft?' : '替换当前草稿？',
      message: this.route(plan) + '\n' + plan.nodeNames.join(' → ') + '\n' +
        (this.english ? 'Unsaved edits will be lost. Loading does not connect.' : '草稿中未保存的修改将丢失。载入后不会自动连接。'),
      primaryButton: { value: this.english ? 'Cancel' : '取消', action: (): void => {} },
      secondaryButton: {
        value: this.english ? 'Replace draft' : '替换草稿', action: (): void => { this.load(plan); }
      }
    }));
  }

  private commit(): void {
    if (!this.library) { return; }
    const plan: ProxyChainPlan = ChainPlans.copy(this.subject);
    if (this.editMode === 'repair') { this.load(plan); return; }
    const replace: string = this.editMode === 'replace' ? plan.label : '';
    plan.label = this.name.trim();
    this.error = this.library.save(plan, replace);
    if (!this.error) { this.reload((this.english ? 'Saved · ' : '已保存 · ') + plan.label); }
  }

  private confirmRemove(plan: ProxyChainPlan): void {
    this.getUIContext().showAlertDialog(PresentationStyle.choice(this.palette, 'destructive', {
      title: this.english ? 'Delete this plan?' : '删除此方案？',
      message: plan.label + '\n' + (this.english ? 'Your draft, nodes and connection will be kept.' :
        '草稿、配置节点和当前连接均会保留。'),
      primaryButton: { value: this.english ? 'Cancel' : '取消', action: (): void => {} },
      secondaryButton: {
        value: this.english ? 'Delete' : '删除',
        action: (): void => {
          if (!this.library) { return; }
          this.error = this.library.remove(plan.label);
          if (!this.error) { this.reload(this.english ? 'Plan deleted' : '方案已删除'); }
        }
      }
    }));
  }

  @Builder
  draftPanel() {
    Column({ space: 7 }) {
      Text(this.profile).fontSize(TypeScale.SUB).fontWeight(FontWeight.Bold).fontColor(this.palette.primaryText)
        .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      if (this.activePath) {
        Text((this.english ? 'Connected · ' : '正在使用 · ') + this.activePath)
          .fontSize(TypeScale.SUB).fontColor(this.palette.primaryText)
      }
      Text((this.english ? 'Draft · ' : '当前草稿 · ') + this.route(this.draft))
        .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium).fontColor(this.palette.onSurface)
      if (this.draft.nodeNames.length) {
        Text(this.draft.nodeNames.join(' → ')).fontSize(TypeScale.BODY).fontColor(this.palette.onSurface)
          .maxLines(4).textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      if (this.library?.mode === 'direct') {
        Text(this.english ? 'Switch to Rule or Global to use a chain.' : '请先切换到规则或全局模式。')
          .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
      } else if (this.draftStatus.ready) {
        SheetAction({
          palette: this.palette, role: 'primary', labelText: this.english ? 'Save as plan' : '存为新方案',
          onPress: (): void => { this.edit(this.draft, 'create'); }
        })
      } else {
        Text(ChainPlans.summary(this.draftStatus, this.english)).fontSize(TypeScale.SUB)
          .fontColor(this.draft.nodeNames.length > 1 ? this.palette.error : this.palette.onSurfaceVariant)
        if (this.draft.nodeNames.length >= 2) {
          SheetAction({
            palette: this.palette, role: 'tinted', labelText: this.english ? 'Repair draft' : '修复草稿',
            onPress: (): void => { this.edit(this.draft, 'repair'); }
          })
        }
      }
    }.alignItems(HorizontalAlign.Start).width('100%').padding(14).borderRadius(Radius.L)
    .backgroundColor(this.palette.block)
  }

  @Builder
  savedRow(row: PlanRow) {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text(row.plan.label).fontSize(TypeScale.BODY).fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface)
          .layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (row.active || row.draft) {
          Text(row.active ? (this.english ? 'Connected' : '正在使用') : (this.english ? 'Draft' : '当前草稿'))
            .fontSize(TypeScale.CAPTION).fontColor(this.palette.primaryText)
            .padding({ left: 9, right: 9, top: 4, bottom: 4 }).borderRadius(Radius.S).backgroundColor(this.palette.primarySoft)
        }
      }.width('100%')
      Text(this.route(row.plan)).fontColor(this.palette.onSurfaceVariant).fontSize(TypeScale.CAPTION)
      Text(row.plan.nodeNames.join(' → ')).fontColor(this.palette.onSurface).fontSize(TypeScale.SUB)
        .maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
      if (!row.status.ready) {
        Text(ChainPlans.summary(row.status, this.english)).fontSize(TypeScale.CAPTION).fontColor(this.palette.error)
      } else if (this.library?.mode !== row.plan.mode) {
        Text(row.plan.mode === 'global' ? (this.english ? 'Switch to Global first.' : '请先切换至全局模式。') :
          (this.english ? 'Switch to Rule first.' : '请先切换至规则模式。'))
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
      }
      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center, justifyContent: FlexAlign.SpaceBetween,
        space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) } }) {
        Button(this.english ? 'Delete' : '删除').fontSize(TypeScale.SUB).height(44).borderRadius(Radius.M)
          .backgroundColor(Color.Transparent).fontColor(this.palette.error)
          .accessibilityText((this.english ? 'Delete ' : '删除方案 ') + row.plan.label)
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => { this.confirmRemove(row.plan); })
        Button(row.status.ready ? (this.english ? 'Edit' : '编辑') : (this.english ? 'Repair' : '修复'))
          .fontSize(TypeScale.SUB).height(44).borderRadius(Radius.M).backgroundColor(this.palette.block).fontColor(this.palette.onSurface)
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => { this.edit(row.plan, 'replace'); })
        Button(this.english ? 'Load draft' : '载入草稿').height(44).borderRadius(Radius.M).fontSize(TypeScale.SUB)
          .backgroundColor(this.palette.primarySoft).fontColor(this.palette.primaryText)
          .enabled(!row.draft && row.status.ready && this.library?.mode === row.plan.mode)
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => { this.confirmLoad(row.plan); })
      }.width('100%')
    }.alignItems(HorizontalAlign.Start).width('100%').padding({ top: 12, bottom: 12 })
  }

  @Builder
  plansList() {
    List() {
      ListItem() {
        Column({ space: 10 }) {
          this.draftPanel()
          Text(this.english ? 'Plans stay with this profile and are included in backups. Loading changes the draft only.' :
            '方案随当前配置保存和备份。载入只更新草稿，不会切换模式或连接。')
            .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
          Text((this.english ? 'Saved plans · ' : '已保存方案 · ') + this.rows.length)
            .fontSize(TypeScale.SUB).fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface)
        }.alignItems(HorizontalAlign.Start).width('100%').padding({ bottom: 10 })
      }
      ForEach(this.rows, (row: PlanRow) => {
        ListItem() { this.savedRow(row) }
      }, (row: PlanRow): string => this.version + '/' + row.plan.label)
    }.width('100%').layoutWeight(1).divider({ strokeWidth: 0.5, color: this.palette.divider })
  }

  private hopIssue(name: string): string {
    if (this.status.missing.includes(name)) { return this.english ? 'Missing' : '已移除'; }
    if (this.status.outside.includes(name)) { return this.english ? 'Outside group' : '不在组内'; }
    return '';
  }

  @Builder
  editPanel() {
    List({ space: 8 }) {
      ListItem() {
        Column({ space: 9 }) {
          if (this.editMode !== 'repair') {
            Text(this.english ? 'Plan name' : '方案名称').fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
            TextInput({ text: this.name, placeholder: this.english ? 'Name' : '输入名称' })
              .fontSize(TypeScale.BODY).fontColor(this.palette.onSurface).placeholderColor(this.palette.onSurfaceVariant)
              .maxLength(ChainPlans.MAX_LABEL).enableKeyboardOnFocus(false)
              .backgroundColor(this.palette.block).borderRadius(Radius.M).height(46).cancelButton({ style: CancelButtonStyle.INPUT })
              .onChange((value: string): void => { this.name = value; this.error = ''; })
          }
          Row({ space: 8 }) {
            Text(this.route(this.subject)).fontColor(this.status.missingGroup ? this.palette.error : this.palette.onSurface)
              .fontSize(TypeScale.SUB).layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            if (this.subject.mode === 'rule') {
              Button(this.english ? 'Change group' : '更换策略组').fontSize(TypeScale.SUB).height(44).borderRadius(Radius.M)
                .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
                .clickEffect(LexiMotion.press(this.reduceMotion))
                .onClick((): void => { this.picker(-1); })
            }
          }.width('100%')
          Text(this.english ? 'Hop order' : '转发顺序').fontSize(TypeScale.SUB)
            .fontWeight(FontWeight.Medium).fontColor(this.palette.onSurface)
        }.width('100%').alignItems(HorizontalAlign.Start)
      }
      ForEach(this.subject.nodeNames, (name: string, index: number) => {
        ListItem() {
          Row({ space: 10 }) {
            Text(String(index + 1)).fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Bold)
              .fontColor(this.palette.primaryText).constraintSize({ minWidth: 26, minHeight: 26 })
              .textAlign(TextAlign.Center).backgroundColor(this.palette.primarySoft).borderRadius(Radius.M)
            Column({ space: 3 }) {
              Text(name).fontSize(TypeScale.SUB).fontColor(this.palette.onSurface)
                .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
              if (this.hopIssue(name)) {
                Text(this.hopIssue(name)).fontSize(TypeScale.CAPTION).fontColor(this.palette.error)
              }
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            Button(this.english ? 'Replace' : '替换').height(44).borderRadius(Radius.M).fontSize(TypeScale.CAPTION)
              .backgroundColor(this.palette.primarySoft).fontColor(this.palette.primaryText)
              .enabled(!this.status.missingGroup)
              .accessibilityText((this.english ? 'Replace ' : '替换 ') + name)
              .clickEffect(LexiMotion.press(this.reduceMotion))
              .onClick((): void => { this.picker(index); })
          }.width('100%').padding(10).backgroundColor(this.palette.block).borderRadius(Radius.M)
        }
      }, (name: string, index: number): string => index + '/' + this.subject.targetGroup + '/' + name)
      ListItem() {
        Text(!this.status.ready ? ChainPlans.summary(this.status, this.english) :
          this.editMode === 'repair' ? (this.english ? 'Only the draft will change.' : '只更新当前草稿，不会自动连接。') :
            (this.english ? 'Saving a plan leaves your draft and connection unchanged.' : '保存方案不会改变草稿或当前连接。'))
          .fontSize(TypeScale.CAPTION).fontColor(this.status.ready ? this.palette.onSurfaceVariant : this.palette.error)
          .width('100%')
      }
    }.width('100%').layoutWeight(1)
    SheetAction({
      palette: this.palette, role: 'primary', available: this.status.ready &&
        (this.editMode === 'repair' || this.name.trim().length > 0),
      labelText: this.editMode === 'repair' ? (this.english ? 'Update draft' : '更新草稿') :
        (this.english ? 'Save plan' : '保存方案'),
      onPress: (): void => { this.commit(); }
    })
  }

  @Builder
  optionsList() {
    Text(this.panel === 'group' ? (this.english ? 'The current nodes will be checked against the new group.' :
      '更换后会重新检查每个节点是否仍在组内。') :
      this.subject.nodeNames[this.hop] + ' · ' + (this.english ? 'Nodes already in the path are excluded.' : '已排除链中其他节点。'))
      .fontColor(this.palette.onSurfaceVariant).fontSize(TypeScale.CAPTION).width('100%').maxLines(3)
    MonitorSearchRow({
      palette: this.palette, inset: true, fullWidth: true, keyword: this.query,
      placeholderText: this.panel === 'group' ? (this.english ? 'Search groups' : '搜索策略组') :
        (this.english ? 'Search nodes or protocols' : '搜索节点或协议'),
      shortPlaceholder: this.english ? 'Search' : '搜索',
      onKeywordChange: (val: string): void => { this.query = val; this.filterOptions(); }
    })
    if (this.optionsCount === 0) {
      Text(this.english ? 'No available matches' : '没有符合条件的可选项')
        .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant).padding(12)
    }
    List({ scroller: this.scroller }) {
      LazyForEach(this.source, (item: ChainOption) => {
        ListItem() {
          Row({ space: 10 }) {
            Column({ space: 4 }) {
              Text(item.name).fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium).fontColor(this.palette.onSurface)
                .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(item.protocol).fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            Text(this.english ? 'Choose' : '选择').fontColor(this.palette.primaryText).fontSize(TypeScale.SUB)
          }.width('100%').padding({ top: 12, bottom: 12 }).accessibilityGroup(true)
          .clickEffect(LexiMotion.press(this.reduceMotion, 'row'))
          .onClick((): void => { this.choose(item.name); })
        }
      }, (item: ChainOption): string => item.name)
    }.width('100%').layoutWeight(1).divider({ strokeWidth: 0.5, color: this.palette.divider })
  }

  build() {
    Column({ space: 12 }) {
      SheetHeading({
        palette: this.palette, english: this.english, titleText: this.title(),
        goBack: this.panel !== 'list', onClose: (): void => { this.back(); }
      })
      if (this.notice || this.error) {
        Text(this.error || this.notice).fontColor(this.error ? this.palette.error : this.palette.primaryText)
          .fontSize(TypeScale.SUB).width('100%').maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      if (this.panel === 'list') {
        Column({ space: 12 }) { this.plansList() }
          .width('100%').layoutWeight(1)
          .transition(LexiMotion.step(this.reduceMotion || this.previous === 'list', true))
      } else if (this.panel === 'edit') {
        Column({ space: 12 }) { this.editPanel() }
          .width('100%').layoutWeight(1)
          .transition(LexiMotion.step(this.reduceMotion, this.previous !== 'list'))
      } else {
        Column({ space: 12 }) { this.optionsList() }
          .width('100%').layoutWeight(1)
          .transition(LexiMotion.step(this.reduceMotion, false))
      }
    }.height('100%').width('100%').padding({ top: 14, bottom: 24, left: 18, right: 18 })
  }
}
