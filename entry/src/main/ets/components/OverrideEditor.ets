import { ImmersiveTitleStyle } from '../common/ImmersiveTitleStyle';
import { LexiMotion } from '../common/LexiMotion';
import { LengthMetrics } from '@kit.ArkUI';
import { ResponsiveLayout } from '../common/ResponsiveLayout';
import { DetailSegment, SheetAction, SheetHeading } from './DetailChrome';
import { PresentationStyle } from '../common/PresentationStyle';
import { Radius, TypeScale } from '../common/DesignTokens';
import { LexiLazyDataSource } from '../common/LazyDataSource';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { WORKSPACE_TOOL_MAX_WIDTH } from '../common/WorkspaceLayout';
import type { OverrideRuleItem, ProfileSubscriptionModel } from '../core/CoreProtocol';
import { OverrideAction, OverrideChange, OverrideRules } from '../core/OverrideRules';
import { AppStateStore } from '../store/AppStateStore';

interface OverrideRow {
  rule: OverrideRuleItem;
  index: number;
  count: number;
  movable: boolean;
  available: boolean;
}

@Component
struct OverrideScope {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop english: boolean = false;
  @Link localOnly: boolean;

  @Builder
  option(local: boolean) {
    DetailSegment({
      palette: this.palette,
      textLabel: local ? (this.english ? 'This profile' : '仅此配置') : (this.english ? 'All profiles' : '所有配置'),
      selected: this.localOnly === local, onSelect: (): void => { this.localOnly = local; }
    }).layoutWeight(1)
  }

  build() {
    Row({ space: 4 }) {
      this.option(false)
      this.option(true)
    }.width('100%').padding(4).backgroundColor(this.palette.block).borderRadius(Radius.L)
  }
}

@Component
struct OverrideForm {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @StorageProp('lexiWindowWidthVp') editorWidth: number = 390;
  @StorageProp('lexiWindowHeightVp') editorHeight: number = 800;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop english: boolean = false;
  @Prop original: OverrideRuleItem | null = null;
  @Prop targets: string[] = [];
  @Prop initialLocal: boolean = false;
  onClose: () => void = (): void => {};
  onSave: (change: OverrideChange) => Promise<string> = async (): Promise<string> => '';
  @State localOnly: boolean = false;
  @State type: string = 'DOMAIN-SUFFIX';
  @State value: string = '';
  @State target: string = '';
  @State noResolve: boolean = false;
  @State saving: boolean = false;
  @State error: string = '';
  onRegister: (request: () => void) => void = (_request: () => void): void => {};
  private initialFields: string = '';
  private types: string[] = OverrideRules.TYPES.slice();
  private visible: boolean = false;

  aboutToAppear(): void {
    this.visible = true;
    this.localOnly = this.original ? !!this.original.profileId : this.initialLocal;
    this.target = this.targets.includes('Proxy') ? 'Proxy' : (this.targets[3] ?? 'DIRECT');
    if (this.original) {
      this.type = this.original.ruleType;
      this.value = this.original.payload;
      this.target = this.original.targetGroup;
      this.noResolve = this.original.noResolve;
      if (!this.types.includes(this.type)) { this.types.push(this.type); }
    }
    this.initialFields = this.fields();
    this.onRegister((): void => { this.requestClose(); });
  }

  private fields(): string {
    return JSON.stringify([this.type, this.value, this.target, this.localOnly, this.noResolve]);
  }

  private requestClose(): void {
    if (this.saving || !this.visible) { return; }
    if (this.fields() === this.initialFields) { this.onClose(); return; }
    this.getUIContext().showAlertDialog(PresentationStyle.discard(this.palette, this.english,
      this.english ? 'Your changes to this rule will be lost.' : '本次对规则的修改将不会保存。',
      (): void => { this.onClose(); }));
  }

  aboutToDisappear(): void { this.visible = false; }

  private options(values: string[]): SelectOption[] {
    return values.map((value: string): SelectOption => { return { value: value }; });
  }

  private example(): string {
    if (this.type === 'DOMAIN-KEYWORD') { return 'example'; }
    if (this.type === 'DOMAIN-WILDCARD') { return '*.example.org'; }
    if (this.type === 'IP-CIDR6') { return '2001:db8::/32'; }
    if (this.type.endsWith('IP-CIDR')) { return '192.0.2.0/24'; }
    if (this.type.endsWith('-PORT')) { return '80/443/8000-8100'; }
    if (this.type === 'PROCESS-NAME') { return 'com.example.app'; }
    if (this.type === 'GEOIP') { return 'LAN'; }
    if (this.type === 'GEOSITE') { return 'apple,microsoft'; }
    return 'example.org';
  }

  private async submit(): Promise<void> {
    if (this.saving) { return; }
    this.saving = true;
    this.error = '';
    const rule: OverrideRuleItem = {
      id: this.original?.id ?? '', ruleType: this.type, payload: this.value, targetGroup: this.target,
      noResolve: this.noResolve, enabled: this.original?.enabled ?? true
    };
    try {
      const message: string = await this.onSave({ kind: 'save', id: rule.id, rule: rule, profileOnly: this.localOnly });
      if (!this.visible) { return; }
      if (message) { this.error = message; }
      else { this.onClose(); }
    } finally {
      if (this.visible) { this.saving = false; }
    }
  }

  @Builder
  caption(label: string) {
    Text(label).fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium).fontColor(this.palette.onSurfaceVariant)
  }

  build() {
    Flex({ direction: FlexDirection.Column, space: { main: LengthMetrics.vp(12) } }) {
      SheetHeading({
        palette: this.palette, english: this.english,
        titleText: this.original ? (this.english ? 'Edit rule' : '编辑规则') : (this.english ? 'Add rule' : '添加规则'),
        canClose: !this.saving, onClose: (): void => { this.requestClose(); }
      }).flexShrink(0)
      Scroll() {
        Column({ space: 12 }) {
          OverrideScope({ palette: this.palette, english: this.english, localOnly: $localOnly })
          this.caption(this.english ? 'Match type' : '匹配类型')
          Select(this.options(this.types))
            .selected(this.types.indexOf(this.type)).value(this.type)
            .font({ size: TypeScale.SUB, weight: FontWeight.Medium }).fontColor(this.palette.onSurface)
            .height(46).width('100%').borderRadius(Radius.M)
            .backgroundColor(ImmersiveTitleStyle.selectBackground(this.palette, this.liquidGlassEnabled))
            .menuSystemMaterial(ImmersiveTitleStyle.menuMaterial(this.palette, this.liquidGlassEnabled))
            .systemMaterial(ImmersiveTitleStyle.selectMaterial(
              this.palette, this.liquidGlassEnabled, this.reduceMotion
            ))
            .onSelect((_index: number, value: string): void => {
              if (value === this.type) { return; }
              this.type = value;
              this.value = value === 'NETWORK' ? 'TCP' : value === 'AND' ? (this.original?.payload ?? '') : '';
              this.noResolve = OverrideRules.canSkipResolve(value);
              this.error = '';
            })
          this.caption(this.english ? 'Condition' : '匹配内容')
          if (this.type === 'NETWORK') {
            Select(this.options(['TCP', 'UDP']))
              .selected(this.value === 'UDP' ? 1 : 0).value(this.value)
              .font({ size: TypeScale.SUB }).fontColor(this.palette.onSurface)
              .height(46).width('100%').borderRadius(Radius.M)
              .backgroundColor(ImmersiveTitleStyle.selectBackground(this.palette, this.liquidGlassEnabled))
              .menuSystemMaterial(ImmersiveTitleStyle.menuMaterial(this.palette, this.liquidGlassEnabled))
              .systemMaterial(ImmersiveTitleStyle.selectMaterial(
                this.palette, this.liquidGlassEnabled, this.reduceMotion
              ))
              .onSelect((_index: number, value: string): void => { this.value = value; })
          } else if (this.type === 'AND') {
            Text(this.value).fontFamily('monospace').fontSize(TypeScale.SUB).fontColor(this.palette.onSurface)
              .padding(12).width('100%').backgroundColor(this.palette.block).borderRadius(Radius.M)
          } else {
            TextInput({ text: this.value, placeholder: this.example() })
              .id('override-condition').accessibilityText(this.english ? 'Condition' : '匹配内容')
              .fontSize(TypeScale.SUB).fontColor(this.palette.onSurface).placeholderColor(this.palette.onSurfaceVariant)
              .height(46).width('100%').backgroundColor(this.palette.block).borderRadius(Radius.M)
              .cancelButton({ style: CancelButtonStyle.INPUT }).maxLength(1024)
              .onChange((value: string): void => { this.value = value; this.error = ''; })
          }
          if (OverrideRules.canSkipResolve(this.type)) {
            Row({ space: 10 }) {
              Text(this.english ? 'Skip DNS resolution' : '不主动解析域名').fontSize(TypeScale.SUB)
                .fontColor(this.palette.onSurface).layoutWeight(1)
              Text('no-resolve').fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
              Toggle({ type: ToggleType.Switch, isOn: this.noResolve }).selectedColor(this.palette.primary)
                .systemMaterial(ImmersiveTitleStyle.controlMaterial(this.liquidGlassEnabled))
                .onChange((value: boolean): void => { this.noResolve = value; })
            }.width('100%')
          }
          this.caption(this.english ? 'Outbound target' : '出站策略')
          Select(this.options(this.targets))
            .selected(this.targets.indexOf(this.target)).value(this.target)
            .font({ size: TypeScale.SUB, weight: FontWeight.Medium }).fontColor(this.palette.onSurface)
            .height(46).width('100%').borderRadius(Radius.M)
            .backgroundColor(ImmersiveTitleStyle.selectBackground(this.palette, this.liquidGlassEnabled))
            .menuSystemMaterial(ImmersiveTitleStyle.menuMaterial(this.palette, this.liquidGlassEnabled))
            .systemMaterial(ImmersiveTitleStyle.selectMaterial(
              this.palette, this.liquidGlassEnabled, this.reduceMotion
            ))
            .onSelect((_index: number, value: string): void => { this.target = value; this.error = ''; })
          if (this.error.length > 0 || !this.targets.includes(this.target)) {
            Text(this.error || (this.english ? 'Choose an available outbound target.' : '原出站策略不可用，请重新选择。'))
              .fontSize(TypeScale.SUB).fontColor(this.palette.onErrorContainer)
              .padding(10).width('100%').backgroundColor(this.palette.errorContainer).borderRadius(Radius.S)
          }
        }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 4, bottom: 4 })
      }.layoutWeight(ResponsiveLayout.isCompact(this.editorWidth) ? 1 : 0)
      .flexShrink(ResponsiveLayout.isCompact(this.editorWidth) ? 0 : 1)
      .width('100%').align(Alignment.Top).scrollBar(BarState.Auto)
      Row({ space: 10 }) {
        SheetAction({
          palette: this.palette, labelText: this.english ? 'Cancel' : '取消',
          onPress: (): void => { this.requestClose(); }
        }).layoutWeight(1)
        SheetAction({
          palette: this.palette, role: 'primary',
          labelText: this.saving ? (this.english ? 'Saving…' : '保存中…') : (this.english ? 'Save' : '保存规则'),
          onPress: (): void => { this.submit(); }
        }).layoutWeight(1.4)
      }.width('100%').flexShrink(0)
    }.width('100%').height(ResponsiveLayout.isCompact(this.editorWidth) ? '100%' : 'auto')
    .constraintSize({ maxHeight: PresentationStyle.editorMaxHeight(this.editorWidth, this.editorHeight) })
    .padding({ left: 18, right: 18, top: 14, bottom: 24 }).enabled(!this.saving)
  }
}

@Component
export struct OverrideEditor {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop english: boolean = false;
  @Prop profileId: string = '';
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  @StorageProp('lexiWindowHeightVp') windowHeightVp: number = 800;
  @StorageProp('lexiFontScale') fontScale: number = 1;
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  onBusy: (busy: boolean) => void = (): void => {};
  @State localOnly: boolean = false;
  @State formOpen: boolean = false;
  private requestFormClose: (() => void) | null = null;
  @State busy: boolean = false;
  @State label: string = '';
  @State count: number = 0;
  @State found: number = 0;
  @State query: string = '';
  @State mode: string = 'rule';
  @State error: string = '';
  private editing: OverrideRuleItem | null = null;
  private store: AppStateStore = AppStateStore.getInstance();
  private targets: string[] = [];
  private previousYaml: string = '';
  private mounted: boolean = false;
  private source: LexiLazyDataSource<OverrideRow> = new LexiLazyDataSource<OverrideRow>();
  private revision: string = '';
  private listener: () => void = (): void => { this.refresh(); };

  aboutToAppear(): void {
    this.mounted = true;
    this.store.subscribe(this.listener);
    this.refresh();
  }

  aboutToDisappear(): void {
    this.mounted = false;
    this.store.unsubscribe(this.listener);
  }

  private refresh(): void {
    const profile: ProfileSubscriptionModel | undefined = this.store.profiles.find(
      (p: ProfileSubscriptionModel): boolean => p.id === this.profileId);
    if (!profile) { this.formOpen = false; return; }
    this.mode = this.store.outboundMode;
    this.label = profile.label;
    const changed: boolean = profile.yamlContent !== this.previousYaml;
    if (changed || !this.targets.length) {
      this.targets = this.store.getOverrideTargets(this.profileId);
      this.previousYaml = profile.yamlContent;
    }
    const signature: string = JSON.stringify(this.store.overrideRules) + ' ' + this.query;
    if (!changed && signature === this.revision) { return; }
    this.revision = signature;
    const visible: OverrideRuleItem[] = this.store.overrideRules.filter((rule: OverrideRuleItem): boolean =>
      OverrideRules.applies(rule, this.profileId));
    this.count = visible.length;
    const match: string = this.query.trim().toLowerCase();
    const rows: OverrideRow[] = [];
    for (let i: number = 0; i < visible.length; i++) {
      const item: OverrideRuleItem = visible[i];
      if (!match || [item.ruleType, item.payload, item.targetGroup].join(' ').toLowerCase().includes(match)) {
        rows.push({
          rule: item, index: i, count: visible.length, movable: !match,
          available: this.targets.includes(item.targetGroup)
        });
      }
    }
    this.found = rows.length;
    this.source.replaceAll(rows);
  }

  private async commit(change: OverrideChange): Promise<string> {
    if (this.busy) { return this.english ? 'Applying changes…' : '正在应用修改…'; }
    this.busy = true;
    this.onBusy(true);
    this.error = '';
    try {
      const message: string = await this.store.changeOverrideAsync(this.profileId, change);
      if (this.mounted && change.kind !== 'save') { this.error = message; }
      if (this.mounted && !message) {
        if (change.kind === 'save' || !change.id) { this.query = ''; }
        this.refresh();
      }
      return message;
    } finally {
      if (this.mounted) { this.busy = false; this.onBusy(false); }
    }
  }

  private openForm(item: OverrideRuleItem | null): void {
    this.editing = item;
    this.error = '';
    this.formOpen = true;
  }

  private confirmRemove(item: OverrideRuleItem): void {
    this.getUIContext().showAlertDialog(PresentationStyle.choice(this.palette, 'destructive', {
      title: this.english ? 'Remove this override?' : '删除这条覆写规则？',
      message: (item.profileId ? (this.english ? 'This profile only' : '仅此配置') :
        (this.english ? 'All profiles' : '所有配置')) + '\n' + item.ruleType + ' · ' + item.payload + ' → ' + item.targetGroup,
      primaryButton: { value: this.english ? 'Cancel' : '取消', action: (): void => {} },
      secondaryButton: { value: this.english ? 'Delete' : '确认删除', action: (): void => {
        this.commit({ kind: 'remove', id: item.id });
      } }
    }));
  }

  @Builder
  form() {
    OverrideForm({
      palette: this.palette, english: this.english, original: this.editing, targets: this.targets, initialLocal: this.localOnly,
      onSave: (change: OverrideChange): Promise<string> => this.commit(change),
      onRegister: (request: () => void): void => { this.requestFormClose = request; },
      onClose: (): void => { this.formOpen = false; }
    })
  }

  @Builder
  preset(kind: OverrideAction, label: string) {
    Button(label).height(44).fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
      .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
      .padding({ left: 12, right: 12 }).margin({ right: 8, top: 8 }).borderRadius(Radius.M)
      .clickEffect(LexiMotion.press(this.reduceMotion))
      .onClick((): void => { this.commit({ kind: kind, profileOnly: this.localOnly }); })
  }

  @Builder
  header() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Column({ space: 4 }) {
          Text(this.label).fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold)
            .fontColor(this.palette.onSurface).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.english ? 'Scope for new rules' : '新增规则的作用范围')
            .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Button(this.english ? '+ Add rule' : '+ 添加规则')
          .height(44).fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
          .backgroundColor(this.palette.primary).fontColor(this.palette.onPrimary)
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => { this.openForm(null); })
      }.width('100%')
      OverrideScope({ palette: this.palette, english: this.english, localOnly: $localOnly })
      Column({ space: 2 }) {
        Text(this.english ? 'Quick actions' : '快捷操作').fontSize(TypeScale.SUB)
          .fontWeight(FontWeight.Medium).fontColor(this.palette.onSurface)
        Flex({ wrap: FlexWrap.Wrap }) {
          this.preset('quic', this.english ? 'Block QUIC' : '屏蔽 QUIC')
          this.preset('stun', this.english ? 'Block STUN' : '屏蔽 STUN')
          this.preset('lan', this.english ? 'Direct LAN' : '局域网直连')
          this.preset('services', this.english ? 'Direct Apple & Microsoft' : 'Apple 与 Microsoft 直连')
        }.width('100%')
      }.alignItems(HorizontalAlign.Start).width('100%')
      Text(this.english ? 'Overrides run in order before subscription rules. The first match wins.' :
        '覆写规则优先于订阅规则，按下方顺序从上到下匹配，首条命中后停止。')
        .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).width('100%')
      if (this.mode !== 'rule') {
        Text(this.english ? 'Switch to Rule mode to route by these rules.' : '当前未使用规则模式，切换到规则模式后按此分流。')
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onWarnContainer)
          .padding(10).width('100%').backgroundColor(this.palette.warnContainer).borderRadius(Radius.S)
      }
    }.padding(16).width('100%').backgroundColor(this.palette.card).borderRadius(Radius.L)
  }

  @Builder
  move(row: OverrideRow, up: boolean) {
    Button({ type: ButtonType.Circle }) {
      SymbolGlyph(up ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
        .fontSize(14).fontColor([this.palette.onSurface])
    }.width(44).height(44).padding(0).backgroundColor(this.palette.block)
    .enabled(row.movable && (up ? row.index > 0 : row.index + 1 < row.count))
    .accessibilityText((up ? (this.english ? 'Move up ' : '上移 ') :
      (this.english ? 'Move down ' : '下移 ')) + row.rule.payload)
    .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
    .onClick((): void => { this.commit({ kind: up ? 'up' : 'down', id: row.rule.id }); })
  }

  @Builder
  ruleCard(row: OverrideRow) {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text('#' + (row.index + 1)).fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
        Text(row.rule.ruleType).fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
          .fontColor(this.palette.primaryText).padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .backgroundColor(this.palette.primarySoft).borderRadius(Radius.XS)
        Text(row.rule.profileId ? (this.english ? 'Profile' : '仅此配置') : (this.english ? 'Global' : '全局'))
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).layoutWeight(1)
        Button(row.rule.enabled ? (this.english ? 'On' : '已启用') : (this.english ? 'Off' : '已停用'))
          .height(44).fontSize(TypeScale.CAPTION).padding({ left: 12, right: 12 })
          .fontColor(row.rule.enabled ? this.palette.onOkContainer : this.palette.onSurfaceVariant)
          .backgroundColor(row.rule.enabled ? this.palette.okContainer : this.palette.block)
          .animation(LexiMotion.selection(this.reduceMotion))
          .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
          .onClick((): void => { this.commit({ kind: 'toggle', id: row.rule.id }); })
      }.width('100%')
      Text(row.rule.payload).fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium)
        .fontColor(row.rule.enabled ? this.palette.onSurface : this.palette.onSurfaceVariant)
        .width('100%').copyOption(CopyOptions.LocalDevice)
      Text('→ ' + row.rule.targetGroup + (row.rule.noResolve ? '  ·  no-resolve' : '') +
        (row.available ? '' : (this.english ? '  ·  Target unavailable' : '  ·  目标不可用')))
        .fontSize(TypeScale.SUB).fontColor(row.available ? this.palette.onSurfaceVariant : this.palette.error)
        .width('100%')
      Row({ space: 8 }) {
        this.move(row, true)
        this.move(row, false)
        Blank()
        Button(this.english ? 'Edit' : '编辑').fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft).height(44)
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => { this.openForm(row.rule); })
        Button(this.english ? 'Delete' : '删除').fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.onErrorContainer).backgroundColor(this.palette.errorContainer).height(44)
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => { this.confirmRemove(row.rule); })
      }.width('100%')
    }.width('100%').padding(14).backgroundColor(this.palette.card).borderRadius(Radius.L)
  }

  build() {
    Column({ space: 8 }) {
      if (this.error || this.busy) {
        Text(this.error || (this.english ? 'Applying changes…' : '正在应用修改…'))
          .fontSize(TypeScale.SUB).fontColor(this.error ? this.palette.onErrorContainer : this.palette.primaryText)
          .width('100%').padding(12).backgroundColor(this.error ? this.palette.errorContainer : this.palette.primarySoft)
          .borderRadius(Radius.M)
      }
      List({ space: 10 }) {
        ListItem() { this.header() }
        ListItem() {
          Column({ space: 8 }) {
            Text((this.english ? 'Priority' : '匹配顺序') + '  ·  ' + this.found + ' / ' + this.count)
              .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium).fontColor(this.palette.onSurfaceVariant)
            if (this.count >= 5 || this.query.length > 0) {
              TextInput({ text: this.query, placeholder: this.english ? 'Find a rule or target' : '搜索规则或策略组' })
                .width('100%').height(46).fontSize(TypeScale.SUB).fontColor(this.palette.onSurface)
                .placeholderColor(this.palette.onSurfaceVariant).backgroundColor(this.palette.card).borderRadius(Radius.M)
                .cancelButton({ style: CancelButtonStyle.INPUT })
                .onChange((text: string): void => { this.query = text; this.refresh(); })
              if (this.query.trim()) {
                Text(this.english ? 'Clear the search to change priority.' : '清空搜索后可调整顺序。')
                  .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
              }
            }
          }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 8, left: 2, right: 2 })
        }
        if (this.found === 0) {
          ListItem() {
            Text(this.count === 0 ? (this.english ? 'No overrides yet' : '暂无覆写规则') :
              (this.english ? 'No matching rules' : '未找到匹配的规则'))
              .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
              .width('100%').textAlign(TextAlign.Center).padding(28)
          }
        }
        LazyForEach(this.source, (row: OverrideRow) => {
          ListItem() { this.ruleCard(row) }
        }, (row: OverrideRow): string => JSON.stringify(row))
      }.width('100%').layoutWeight(1).enabled(!this.busy)
      .scrollBar(BarState.Auto).contentEndOffset(this.bottomInset + 20)
    }.width('100%').height('100%').constraintSize({ maxWidth: WORKSPACE_TOOL_MAX_WIDTH })
    .padding({ left: 18, right: 18, top: 8 })
    .bindSheet($$this.formOpen, this.form, PresentationStyle.windowSheet(this.getUIContext(), this.palette, this.windowWidthVp,
      this.fontScale > 1.2 || this.windowHeightVp < 720 ? 'largeForm' : 'form', {
      onWillDismiss: (action: DismissSheetAction): void => {
        if (this.requestFormClose) { this.requestFormClose(); }
        else { action.dismiss(); }
      },
      onDisappear: (): void => { this.requestFormClose = null; }
    }))
  }
}
