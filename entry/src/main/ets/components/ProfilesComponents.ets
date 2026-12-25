import { common } from '@kit.AbilityKit';
import { unifiedDataChannel, uniformTypeDescriptor } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { deviceInfo } from '@kit.BasicServicesKit';
import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import { ImmersiveTitleStyle } from '../common/ImmersiveTitleStyle';
import { ImportCoordinator, LexiIncomingImportIntent } from '../core/ImportCoordinator';
// ProfilesComponents.ets — FlClash Profiles View with Phone & Tablet/2in1 Workspace Support

import { ImmersiveNavDestination, ImmersiveTitlePage } from './ImmersiveTitlePage';
import { BackNavigationCoordinator, ImmersiveBackButton, ImmersivePageTransition } from './ImmersiveBackButton';
import { ResponsiveLayout } from '../common/ResponsiveLayout';
import { Radius, TypeScale } from '../common/DesignTokens';
import {
  PAGE_DECOR_HEIGHT,
  WORKSPACE_MAX_WIDTH,
  WORKSPACE_TOOL_MAX_WIDTH,
  WorkspaceLayout
} from '../common/WorkspaceLayout';
import { FlClashColorPalette, I18n, ThemeManager } from '../common/ThemeManager';
import {
  OverrideRuleItem,
  ProfileSourceKind,
  ProfileSubscriptionModel,
  SubscriptionUpdateChannel
} from '../core/CoreProtocol';
import { ParsedYamlSummary, YamlProfileParser } from '../core/YamlProfileParser';
import { ClashProfileProxyItem, ClashProxyEntry, ClashUriParser } from '../core/ClashUriParser';
import { AppStateStore } from '../store/AppStateStore';
import { WavyProgressView } from './DashboardComponents';
import { NodeImportPanel } from './NodeImportPanel';

@Component
export struct ProfilesMainView {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop revisionTick: number = 0;
  @StorageProp('lexiTopInset') titleTopInset: number = 0;
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  @StorageProp('lexiTitleButtonWidth') titleButtonWidth: number = 0;
  @StorageProp('lexiDecorIntegrated') decorIntegrated: boolean = false;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @StorageProp('lexiScanImportTrigger') @Watch('onScanTriggerChanged') scanImportTrigger: number = 0;
  private lastScanTriggerHandled: number = 0;
  @State profileSearchKeyword: string = '';

  @State @Watch('onSecondaryStateChange') activeModal: 'none' | 'add' | 'yamlEditor' | 'overrides' | 'proxiesEditor' = 'none';
  @State renderedModal: 'none' | 'add' | 'yamlEditor' | 'overrides' | 'proxiesEditor' = 'none';
  @State editingProfileId: string = '';
  @State yamlDraftText: string = '';
  @State yamlValidationMsg: string = '';
  @State yamlIsValid: boolean = true;

  @State newProfileName: string = '';
  @State newProfileUrl: string = '';
  @State newProfileFileYaml: string = '';
  @State newProfileSourceKind: ProfileSourceKind = 'url';
  @State addProfileTab: 'url' | 'file' | 'node' | 'custom' = 'url';
  @State isSubmittingProfile: boolean = false;
  @State submitErrorText: string = '';

  @State editorPrependNodes: ClashProxyEntry[] = [];
  @State editorAppendNodes: ClashProxyEntry[] = [];
  @State editorOriginalNodes: ClashProfileProxyItem[] = [];
  @State editorDeleteNames: string[] = [];
  @State editorSearchText: string = '';
  @State editorStatusMsg: string = '';

  @State newRuleType: string = 'DOMAIN-SUFFIX';
  @State newRulePayload: string = '';
  @State newRuleTarget: string = 'Proxy';
  @State expandedPolicyProfileId: string = '';
  @State localTick: number = 0;

  private profilesNavStack: NavPathStack = new NavPathStack();
  private store: AppStateStore = AppStateStore.getInstance();
  private storeListener: () => void = (): void => {
    this.localTick += 1;
  };

  private syncSecondaryDockState(): void {
    AppStorage.setOrCreate<boolean>('lexiProfilesSecondary', this.activeModal !== 'none');
  }

  onSecondaryStateChange(): void {
    this.syncSecondaryDockState();
    if (this.activeModal !== 'none') {
      this.renderedModal = this.activeModal;
      ImmersivePageTransition.push(this.profilesNavStack, this.activeModal);
    } else {
      ImmersivePageTransition.clear(this.profilesNavStack);
    }
  }

  aboutToAppear(): void {
    this.store.subscribe(this.storeListener);
    this.syncSecondaryDockState();
    BackNavigationCoordinator.register('profiles', (): boolean => {
      if (this.activeModal !== 'none') {
        this.activeModal = 'none';
        return true;
      }
      return false;
    });
  }

  aboutToDisappear(): void {
    this.store.unsubscribe(this.storeListener);
    BackNavigationCoordinator.unregister('profiles');
    AppStorage.setOrCreate<boolean>('lexiProfilesSecondary', false);
  }

  private showOperationError(message: string): void {
    if (message.length === 0) { return; }
    try { this.getUIContext().getPromptAction().showToast({ message: message, duration: 3000 }); }
    catch (error) { /* The page may already have closed. */ }
  }

  private onScanTriggerChanged(): void {
    if (this.scanImportTrigger > 0 && this.scanImportTrigger !== this.lastScanTriggerHandled) {
      this.lastScanTriggerHandled = this.scanImportTrigger;
      this.scanQrToImportAsync();
    }
  }

  private async readTextFromUri(uri: string): Promise<string> {
    const file: fs.File = await fs.open(uri, fs.OpenMode.READ_ONLY);
    try {
      const st: fs.Stat = fs.statSync(file.fd);
      const len: number = Math.min(Number(st.size ?? 0), 4 * 1024 * 1024);
      if (len <= 0) {
        return '';
      }
      const buf: ArrayBuffer = new ArrayBuffer(len);
      const readBytes: number = fs.readSync(file.fd, buf);
      const bytes: Uint8Array = new Uint8Array(buf, 0, readBytes);
      return util.TextDecoder.create('utf-8').decodeToString(bytes);
    } finally {
      await fs.close(file);
    }
  }

  private async pickLocalYamlFileAsync(fillDraftOnly: boolean = false): Promise<void> {
    const isEn: boolean = this.store.localeLang === 'en_US';
    try {
      const hostCtx: common.Context | undefined = this.getUIContext().getHostContext();
      if (hostCtx === undefined) {
        this.showOperationError(isEn ? 'Unable to access file picker context' : '无法获取文件选择器上下文');
        return;
      }
      const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(hostCtx);
      const opts: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
      opts.maxSelectNumber = 1;
      opts.fileSuffixFilters = ['Clash YAML (.yaml, .yml)|.yaml,.yml', 'Text (.txt, .conf)|.txt,.conf'];
      const uris: Array<string> = await docPicker.select(opts);
      if (!uris || uris.length === 0) {
        return;
      }
      const chosenUri: string = uris[0];
      const text: string = await this.readTextFromUri(chosenUri);
      if (text.trim().length === 0) {
        this.showOperationError(isEn ? 'Selected file is empty' : '所选文件内容为空');
        return;
      }
      const derivedName: string = ImportCoordinator.extractFileNameFromUri(chosenUri);
      if (fillDraftOnly) {
        this.newProfileFileYaml = text;
        if (this.newProfileName.trim().length === 0 && derivedName.length > 0) {
          this.newProfileName = derivedName;
        }
        this.submitErrorText = '';
        this.showOperationError(isEn ? `Loaded ${derivedName || 'file'}` : `已载入本地文件${derivedName ? '：' + derivedName : ''}`);
        return;
      }
      const err: string = await this.store.addNewProfile(
        derivedName || (isEn ? 'Local File' : '本地配置文件'),
        '',
        'file',
        text
      );
      this.showOperationError(err.length === 0 ? (isEn ? 'Imported local YAML file' : '已导入本地配置文件') : err);
    } catch (err) {
      const code: number = Number((err as Record<string, Object>)?.['code'] ?? 0);
      if (code === 13900001 || code === 1000500002) {
        return;
      }
      this.showOperationError(err instanceof Error ? err.message : String(err));
    }
  }

  private async scanQrToImportAsync(fillUrlInputOnly: boolean = false): Promise<void> {
    const isEn: boolean = this.store.localeLang === 'en_US';
    try {
      const hostCtx: common.Context | undefined = this.getUIContext().getHostContext();
      if (hostCtx === undefined) {
        this.showOperationError(isEn ? 'Unable to open scanner' : '无法启动系统扫码');
        return;
      }
      const options: scanBarcode.ScanOptions = {
        scanTypes: [scanCore.ScanType.ALL],
        enableMultiMode: false,
        enableAlbum: true
      };
      const result: scanBarcode.ScanResult = await scanBarcode.startScanForResult(hostCtx, options);
      const scannedText: string = String(result?.originalValue ?? '').trim();
      if (scannedText.length === 0) {
        return;
      }
      const intent: LexiIncomingImportIntent | null = ImportCoordinator.classifyScannedPayload(scannedText);
      if (intent === null) {
        this.showOperationError(isEn ? 'QR code is not a valid subscription or node link' : '未识别到有效的订阅链接或节点分享内容');
        return;
      }
      if (fillUrlInputOnly && intent.kind === 'subscription_url') {
        this.newProfileUrl = intent.url;
        if (this.newProfileName.trim().length === 0 && intent.name.length > 0) {
          this.newProfileName = intent.name;
        }
        this.submitErrorText = '';
        this.showOperationError(isEn ? 'Scanned subscription URL' : '已填入扫码识别的订阅链接');
        return;
      }
      if (intent.kind === 'subscription_url') {
        this.showOperationError(isEn ? 'Fetching scanned subscription…' : '正在拉取扫码订阅…');
        const err: string = await this.store.addNewProfile(intent.name, intent.url, 'url', '');
        this.showOperationError(err.length === 0 ? (isEn ? 'Subscription imported' : '已通过扫码导入订阅') : err);
        return;
      }
      if (intent.kind === 'share_uris') {
        const currentProf: ProfileSubscriptionModel | null = this.store.getCurrentProfile();
        if (currentProf !== null) {
          const err: string = this.store.importUriTextToProfile(currentProf.id, 'prepend', intent.content);
          this.showOperationError(err.length === 0
            ? (isEn ? 'Imported scanned node into active profile' : '已将扫码节点导入当前配置')
            : err);
        } else {
          const err: string = await this.store.addNewProfile(
            isEn ? 'Scanned Nodes' : '扫码导入节点', '', 'file', intent.content
          );
          this.showOperationError(err.length === 0 ? (isEn ? 'Created profile from QR node' : '已从扫码节点创建配置') : err);
        }
        return;
      }
      const err: string = await this.store.addNewProfile(
        isEn ? 'Scanned Config' : '扫码配置', '', 'file', intent.content
      );
      this.showOperationError(err.length === 0 ? (isEn ? 'Imported scanned config' : '已导入扫码配置') : err);
    } catch (err) {
      const code: number = Number((err as Record<string, Object>)?.['code'] ?? 0);
      if (code === 1000500002) {
        return; // User cancelled Scan Kit UI.
      }
      this.showOperationError(isEn ? 'Scan unavailable on this device' : '当前设备暂不支持系统扫码或扫码已取消');
    }
  }

  private updateChannelLabel(channel?: SubscriptionUpdateChannel): string {
    const isEn: boolean = this.store.localeLang === 'en_US';
    if (channel === 'direct') { return isEn ? 'Direct' : '仅直连'; }
    if (channel === 'proxy') { return isEn ? 'Proxy' : '仅代理'; }
    return isEn ? 'Auto Dual' : '自动双通道';
  }

  private autoUpdateBadgeLabel(prof: ProfileSubscriptionModel): string {
    const isEn: boolean = this.store.localeLang === 'en_US';
    if (!prof.autoUpdate || prof.autoUpdateIntervalMinutes <= 0) {
      return isEn ? 'Manual' : '手动更新';
    }
    const hrs: number = Math.max(1, Math.round(prof.autoUpdateIntervalMinutes / 60));
    return isEn ? `Auto ${hrs}h` : `自动 ${hrs}h`;
  }

  private updateProfile(profileId: string): void {
    this.store.syncProfileById(profileId).then((message: string): void => { this.showOperationError(message); });
  }

  private hasProfilesReactive(): boolean {
    const _tick: number = this.localTick + this.revisionTick;
    return _tick >= 0 && this.store.profiles.length > 0;
  }

  private getProfilesReactive(): ProfileSubscriptionModel[] {
    const _tick: number = this.localTick + this.revisionTick;
    if (_tick < 0) {
      return [];
    }
    const kw: string = this.profileSearchKeyword.trim().toLowerCase();
    if (kw.length === 0) {
      return this.store.profiles;
    }
    return this.store.profiles.filter((prof: ProfileSubscriptionModel): boolean =>
      prof.label.toLowerCase().includes(kw) || prof.url.toLowerCase().includes(kw)
    );
  }

  private useWorkspace(): boolean {
    return WorkspaceLayout.useWorkspace(this.windowWidthVp, deviceInfo.deviceType);
  }

  private railWidth(): number {
    const wsWidth: number = WorkspaceLayout.railWidth(this.windowWidthVp, deviceInfo.deviceType);
    if (wsWidth > 0) {
      return wsWidth;
    }
    return ResponsiveLayout.isExpanded(this.windowWidthVp) ? 80 : 0;
  }

  private bodyWidth(): number {
    return WorkspaceLayout.bodyWidth(this.windowWidthVp, this.railWidth());
  }

  private workspaceHeaderHeight(): number {
    return WorkspaceLayout.headerHeight(this.useWorkspace(), this.titleButtonWidth);
  }

  private effectiveTopInset(): number {
    return WorkspaceLayout.effectiveTopInset(
      this.titleTopInset,
      this.decorIntegrated,
      this.titleButtonWidth,
      deviceInfo.deviceType
    );
  }

  private workspaceSidePadding(): number {
    return WorkspaceLayout.sidePadding(this.windowWidthVp, this.railWidth());
  }

  private workspaceHeaderRightPadding(): number {
    if (this.titleButtonWidth > 0) {
      return Math.max(16, this.workspaceSidePadding() - this.titleButtonWidth);
    }
    return this.workspaceSidePadding();
  }

  private profilesSubtitle(): string {
    const _tick: number = this.localTick + this.revisionTick;
    if (_tick < 0) {
      return '';
    }
    const isEn: boolean = this.store.localeLang === 'en_US';
    if (this.store.profiles.length === 0) {
      return isEn
        ? 'Import URL subscriptions, local YAML files, or drop files here'
        : '支持 URL 订阅、本地 YAML 与拖拽文件导入';
    }
    const current: ProfileSubscriptionModel | null = this.store.getCurrentProfile();
    return isEn
      ? `${this.store.profiles.length} profiles · active: ${current !== null ? current.label : '-'}`
      : `${this.store.profiles.length} 份配置 · 当前：${current !== null ? current.label : '未选择'}`;
  }

  private openAddProfileModal(): void {
    this.newProfileName = '';
    this.newProfileUrl = '';
    this.newProfileFileYaml = '';
    this.submitErrorText = '';
    this.newProfileSourceKind = 'url';
    this.addProfileTab = 'url';
    this.openModal('add');
  }

  private isCurrentProfileReactive(id: string): boolean {
    const _tick: number = this.localTick + this.revisionTick;
    return _tick >= 0 && this.store.currentProfileId === id;
  }

  private openModal(modal: 'add' | 'yamlEditor' | 'overrides' | 'proxiesEditor'): void {
    this.renderedModal = modal;
    this.activeModal = modal;
  }

  private openYamlEditorFor(prof: ProfileSubscriptionModel): void {
    this.editingProfileId = prof.id;
    this.yamlDraftText = prof.yamlContent;
    const check: ParsedYamlSummary = YamlProfileParser.parseYaml(this.yamlDraftText);
    this.yamlIsValid = check.valid;
    this.yamlValidationMsg = check.valid
      ? `${check.proxiesCount} 代理 · ${check.groupsCount} 策略组 · ${check.rulesCount} 规则`
      : check.errorMessage;
    this.openModal('yamlEditor');
  }

  private openProxiesEditorFor(prof: ProfileSubscriptionModel): void {
    this.editingProfileId = prof.id;
    this.editorPrependNodes = [];
    this.editorAppendNodes = [];
    this.editorDeleteNames = [];
    this.editorSearchText = '';
    this.editorStatusMsg = '';
    this.editorOriginalNodes = ClashUriParser.listProfileProxyBlocks(prof.yamlContent);
    this.openModal('proxiesEditor');
  }

  private addNodesToProxiesEditor(entries: ClashProxyEntry[], insertPosition: 'prepend' | 'append'): void {
    const existingNames: Set<string> = new Set<string>();
    for (let i: number = 0; i < this.editorPrependNodes.length; i++) { existingNames.add(this.editorPrependNodes[i].name); }
    for (let i: number = 0; i < this.editorAppendNodes.length; i++) { existingNames.add(this.editorAppendNodes[i].name); }
    for (let i: number = 0; i < this.editorOriginalNodes.length; i++) { existingNames.add(this.editorOriginalNodes[i].name); }

    const deduped: ClashProxyEntry[] = [];
    for (let i: number = 0; i < entries.length; i++) {
      const e: ClashProxyEntry = entries[i];
      if (!existingNames.has(e.name)) {
        existingNames.add(e.name);
        deduped.push(e);
      }
    }
    if (deduped.length === 0) {
      this.editorStatusMsg = '节点名称与当前列表重复';
      return;
    }
    if (insertPosition === 'prepend') {
      this.editorPrependNodes = deduped.concat(this.editorPrependNodes);
      this.editorStatusMsg = `已前置添加 ${deduped.length} 个节点（点击右上角保存生效）`;
    } else {
      this.editorAppendNodes = this.editorAppendNodes.concat(deduped);
      this.editorStatusMsg = `已后置添加 ${deduped.length} 个节点（点击右上角保存生效）`;
    }
  }

  private moveEditorSequenceNode(isPrepend: boolean, idx: number, delta: number): void {
    const src: ClashProxyEntry[] = isPrepend ? this.editorPrependNodes.slice() : this.editorAppendNodes.slice();
    const nextIdx: number = idx + delta;
    if (idx < 0 || idx >= src.length || nextIdx < 0 || nextIdx >= src.length) {
      return;
    }
    const moved: ClashProxyEntry = src.splice(idx, 1)[0];
    src.splice(nextIdx, 0, moved);
    if (isPrepend) {
      this.editorPrependNodes = src;
    } else {
      this.editorAppendNodes = src;
    }
  }

  private removeEditorAddedNode(isPrepend: boolean, nodeName: string): void {
    if (isPrepend) {
      this.editorPrependNodes = this.editorPrependNodes.filter((item: ClashProxyEntry): boolean => item.name !== nodeName);
    } else {
      this.editorAppendNodes = this.editorAppendNodes.filter((item: ClashProxyEntry): boolean => item.name !== nodeName);
    }
  }

  private toggleDeleteOriginalNode(name: string): void {
    if (this.editorDeleteNames.includes(name)) {
      this.editorDeleteNames = this.editorDeleteNames.filter((n: string): boolean => n !== name);
    } else {
      this.editorDeleteNames = this.editorDeleteNames.concat([name]);
    }
  }

  private saveProxiesEditor(): void {
    const err: string = this.store.applyProfileProxiesEdit(
      this.editingProfileId,
      this.editorPrependNodes,
      this.editorAppendNodes,
      this.editorDeleteNames
    );
    if (err.length > 0) {
      this.editorStatusMsg = err;
      return;
    }
    this.activeModal = 'none';
    try {
      this.getUIContext().getPromptAction().showToast({ message: '节点列表已保存', duration: 1600 });
    } catch (_toastErr) {
      // ignore
    }
  }

  private filteredPrependNodes(): ClashProxyEntry[] {
    const kw: string = this.editorSearchText.trim().toLowerCase();
    return this.editorPrependNodes.filter((item: ClashProxyEntry): boolean =>
      kw.length === 0 || item.name.toLowerCase().includes(kw) || item.type.toLowerCase().includes(kw)
    );
  }

  private filteredOriginalNodes(): ClashProfileProxyItem[] {
    const kw: string = this.editorSearchText.trim().toLowerCase();
    return this.editorOriginalNodes.filter((item: ClashProfileProxyItem): boolean =>
      kw.length === 0 || item.name.toLowerCase().includes(kw) || item.protocol.toLowerCase().includes(kw)
    );
  }

  private filteredAppendNodes(): ClashProxyEntry[] {
    const kw: string = this.editorSearchText.trim().toLowerCase();
    return this.editorAppendNodes.filter((item: ClashProxyEntry): boolean =>
      kw.length === 0 || item.name.toLowerCase().includes(kw) || item.type.toLowerCase().includes(kw)
    );
  }

  private async submitSingleNodeProfile(entries: ClashProxyEntry[]): Promise<void> {
    if (this.isSubmittingProfile || entries.length === 0) {
      return;
    }
    this.isSubmittingProfile = true;
    this.submitErrorText = '';
    const generatedYaml: string = ClashUriParser.buildCompleteYamlFromEntries(entries);
    const autoLabel: string = this.newProfileName.trim().length > 0
      ? this.newProfileName.trim()
      : (entries.length === 1 ? entries[0].name : `节点配置 ${this.store.profiles.length + 1}`);
    const err: string = await this.store.addNewProfile(autoLabel, '', 'file', generatedYaml);
    this.isSubmittingProfile = false;
    if (err.length > 0) {
      this.submitErrorText = err;
      return;
    }
    this.activeModal = 'none';
  }

  private getUsageRatio(prof: ProfileSubscriptionModel): number {
    if (prof.totalBytes <= 0) {
      return 0;
    }
    return Math.min(1.0, Math.max(0.0, (prof.usedUploadBytes + prof.usedDownloadBytes) / prof.totalBytes));
  }

  private getExpireDaysText(prof: ProfileSubscriptionModel): string {
    if (prof.expireTimestamp <= 0) {
      return prof.sourceType === 'custom' ? '自定义' : prof.sourceType === 'url' ? '远程' : '本地';
    }
    const days: number = Math.max(0, Math.round((prof.expireTimestamp - Date.now() / 1000) / 86400));
    return `${days} ${I18n.t('daysLeft', this.store.localeLang)}`;
  }

  private addPresetRule(ruleType: string, payload: string, targetGroup: string): void {
    this.store.overrideRules.unshift({
      id: 'or_' + Date.now() + '_' + Math.floor(Math.random() * 100),
      ruleType: ruleType,
      payload: payload,
      targetGroup: targetGroup,
      noResolve: ruleType === 'IP-CIDR' || ruleType === 'GEOIP',
      enabled: true
    });
    this.store.applyNetworkSettings();
    try {
      this.getUIContext().getPromptAction().showToast({
        message: `已添加规则: ${ruleType},${payload},${targetGroup}`,
        duration: 1400
      });
    } catch (e) {
      // ignore
    }
  }

  private async submitAddProfile(): Promise<void> {
    if (this.isSubmittingProfile) {
      return;
    }
    this.submitErrorText = '';
    if (this.newProfileSourceKind === 'url' && this.newProfileUrl.trim().length === 0) {
      this.submitErrorText = '请输入配置 URL';
      return;
    }
    if (this.newProfileSourceKind === 'file' && this.newProfileFileYaml.trim().length === 0) {
      this.submitErrorText = '请输入或粘贴配置内容';
      return;
    }

    this.isSubmittingProfile = true;
    const err: string = await this.store.addNewProfile(
      this.newProfileName,
      this.newProfileUrl,
      this.newProfileSourceKind,
      this.newProfileFileYaml
    );
    this.isSubmittingProfile = false;

    if (err.length > 0) {
      this.submitErrorText = err;
      return;
    }

    this.activeModal = 'none';
  }

  private getActiveHeaderTitle(modalName: string): string {
    const modalKey: string = modalName.length > 0
      ? modalName
      : (this.activeModal === 'none' ? this.renderedModal : this.activeModal);
    if (modalKey === 'add') {
      return this.store.localeLang === 'en_US' ? 'Add Profile' : '添加配置';
    }
    if (modalKey === 'proxiesEditor') {
      return this.store.localeLang === 'en_US' ? 'Edit Nodes' : '编辑节点';
    }
    if (modalKey === 'yamlEditor') {
      return this.store.localeLang === 'en_US' ? 'Edit YAML' : '编辑 YAML';
    }
    if (modalKey === 'overrides') {
      return this.store.localeLang === 'en_US' ? 'Overrides' : '覆写规则';
    }
    return I18n.t('profiles', this.store.localeLang);
  }

  @Builder
  mainHeader() {
    if (this.useWorkspace()) {
      Row({ space: 10 }) {
        Column({ space: 4 }) {
          Text(I18n.t('profiles', this.store.localeLang))
            .fontSize(TypeScale.NUMBER)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.onSurface)
            .maxLines(1)
          Text(this.profilesSubtitle())
            .fontSize(TypeScale.SUB)
            .fontColor(this.palette.onSurfaceVariant)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.hasProfilesReactive()) {
          Row() {
            SymbolGlyph($r('sys.symbol.magnifyingglass'))
              .fontSize(16)
              .fontColor([this.palette.onSurfaceVariant])
              .margin({ left: 14, right: 8 })
            TextInput({
              placeholder: this.store.localeLang === 'en_US' ? 'Search profiles…' : '搜索配置名称或链接…',
              text: this.profileSearchKeyword
            })
              .id('workspace-search-profiles')
              .layoutWeight(1)
              .height(42)
              .fontSize(TypeScale.SUB)
              .padding({ left: 0, right: 8 })
              .fontColor(this.palette.onSurface)
              .placeholderColor(this.palette.onSurfaceVariant)
              .backgroundColor(Color.Transparent)
              .cancelButton({ style: CancelButtonStyle.INPUT })
              .onChange((val: string): void => {
                this.profileSearchKeyword = val;
              })
          }
          .width(WorkspaceLayout.searchWidth(this.bodyWidth(), this.titleButtonWidth))
          .height(42)
          .backgroundColor(this.palette.card)
          .borderRadius(21)
        }

        if (deviceInfo.deviceType !== '2in1') {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.line_viewfinder'))
              .fontSize(17)
              .fontColor([this.palette.onSurface])
          }
          .width(40)
          .height(40)
          .padding(0)
          .backgroundColor(this.palette.card)
          .hoverEffect(HoverEffect.Highlight)
          .accessibilityText(this.store.localeLang === 'en_US' ? 'Scan QR Code' : '扫码导入')
          .onClick((): void => {
            this.scanQrToImportAsync(false);
          })
        }

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.folder'))
            .fontSize(17)
            .fontColor([this.palette.onSurface])
        }
        .width(40)
        .height(40)
        .padding(0)
        .backgroundColor(this.palette.card)
        .hoverEffect(HoverEffect.Highlight)
        .accessibilityText(this.store.localeLang === 'en_US' ? 'Import Local File' : '选取本地文件')
        .onClick((): void => {
          this.pickLocalYamlFileAsync(false);
        })

        if (this.hasProfilesReactive()) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.arrow_clockwise'))
              .fontSize(17)
              .fontColor([this.palette.onSurface])
          }
          .width(40)
          .height(40)
          .padding(0)
          .backgroundColor(this.palette.card)
          .hoverEffect(HoverEffect.Highlight)
          .accessibilityText(this.store.localeLang === 'en_US' ? 'Update All' : '更新全部订阅')
          .onClick((): void => {
            for (let i = 0; i < this.store.profiles.length; i++) {
              if (this.store.profiles[i].sourceType === 'url') {
                this.updateProfile(this.store.profiles[i].id);
              }
            }
          })
        }

        Button({ type: ButtonType.Normal }) {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(15)
              .fontColor([this.palette.onPrimary])
            Text(this.store.localeLang === 'en_US' ? 'Add Profile' : '添加配置')
              .fontSize(TypeScale.SUB)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.onPrimary)
          }
          .padding({ left: 16, right: 16 })
        }
        .id('workspace-primary-action-2')
        .height(42)
        .borderRadius(21)
        .backgroundColor(this.palette.primary)
        .hoverEffect(HoverEffect.Highlight)
        .onClick((): void => {
          this.openAddProfileModal();
        })
      }
      .width('100%')
      .height('100%')
      .padding({
        left: this.workspaceSidePadding(),
        right: this.workspaceHeaderRightPadding()
      })
      .alignItems(VerticalAlign.Center)
    } else {
      Row({ space: 10 }) {
        Text(I18n.t('profiles', this.store.localeLang))
          .fontSize(TypeScale.NUMBER)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
          .layoutWeight(1)

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.line_viewfinder'))
            .fontSize(17)
            .fontColor([this.palette.onSurface])
        }
        .width(36)
        .height(36)
        .borderRadius(18)
        .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, false))
        .systemMaterial(ImmersiveTitleStyle.material(this.palette, this.liquidGlassEnabled, false))
        .accessibilityText(this.store.localeLang === 'en_US' ? 'Scan QR Code' : '扫码导入')
        .onClick((): void => {
          this.scanQrToImportAsync(false);
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.folder'))
            .fontSize(17)
            .fontColor([this.palette.onSurface])
        }
        .width(36)
        .height(36)
        .borderRadius(18)
        .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, false))
        .systemMaterial(ImmersiveTitleStyle.material(this.palette, this.liquidGlassEnabled, false))
        .accessibilityText(this.store.localeLang === 'en_US' ? 'Import Local File' : '选取本地文件')
        .onClick((): void => {
          this.pickLocalYamlFileAsync(false);
        })

        if (this.hasProfilesReactive()) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.arrow_clockwise'))
              .fontSize(17)
              .fontColor([this.palette.onSurface])
          }
          .width(36)
          .height(36)
          .borderRadius(18)
          .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, false))
          .systemMaterial(ImmersiveTitleStyle.material(this.palette, this.liquidGlassEnabled, false))
          .onClick((): void => {
            for (let i = 0; i < this.store.profiles.length; i++) {
              if (this.store.profiles[i].sourceType === 'url') {
                this.updateProfile(this.store.profiles[i].id);
              }
            }
          })

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(17)
              .fontColor([ImmersiveTitleStyle.foreground(this.palette, this.liquidGlassEnabled, true)])
          }
          .width(36)
          .height(36)
          .borderRadius(18)
          .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, true))
          .systemMaterial(ImmersiveTitleStyle.material(this.palette, this.liquidGlassEnabled, true))
          .onClick((): void => {
            this.openAddProfileModal();
          })
        }
      }
      .width('100%')
      .padding({ left: 18, right: 18 })
      .alignItems(VerticalAlign.Center)
    }
  }

  @Builder
  modalHeader(modalName: string) {
    Row({ space: 10 }) {
      ImmersiveBackButton({
        palette: this.palette,
        immersiveEnabled: this.liquidGlassEnabled,
        onBack: (): void => {
          this.activeModal = 'none';
        }
      })

      Text(this.getActiveHeaderTitle(modalName))
        .fontSize(TypeScale.NUMBER)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette.onSurface)
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 18, right: 18 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  profileCardItem(prof: ProfileSubscriptionModel) {
    Column({ space: 12 }) {
      Row({ space: 12 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph(prof.sourceType === 'url'
            ? $r('sys.symbol.link')
            : prof.sourceType === 'custom'
              ? $r('sys.symbol.doc_plaintext')
              : $r('sys.symbol.folder'))
            .fontSize(18)
            .fontColor([this.isCurrentProfileReactive(prof.id) ? this.palette.primary : this.palette.onSurfaceVariant])
        }
        .width(40)
        .height(40)
        .borderRadius(Radius.M)
        .backgroundColor(this.isCurrentProfileReactive(prof.id) ? this.palette.primarySoft : this.palette.block)

        Column({ space: 4 }) {
          Row({ space: 6 }) {
            Text(prof.label)
              .fontSize(TypeScale.HEADLINE)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.onSurface)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })

            Text(prof.sourceType === 'url' ? '远程' : prof.sourceType === 'custom' ? '自定义' : '本地')
              .fontSize(TypeScale.MICRO)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.onSurfaceVariant)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .backgroundColor(this.palette.block)
              .borderRadius(Radius.XS)
          }
          .alignItems(VerticalAlign.Center)

          Text(`${prof.lastUpdatedText} · ${this.getExpireDaysText(prof)}`)
            .fontSize(TypeScale.CAPTION)
            .fontColor(this.palette.onSurfaceVariant)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.isCurrentProfileReactive(prof.id)) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(13)
              .fontColor([this.palette.onPrimary])
          }
          .width(24)
          .height(24)
          .borderRadius(12)
          .backgroundColor(this.palette.primary)
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (prof.totalBytes > 0) {
        Column({ space: 6 }) {
          Row() {
            Text(`${Math.round(this.getUsageRatio(prof) * 100)}% ${I18n.t('used', this.store.localeLang)}`)
              .fontSize(TypeScale.SUB)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.onSurface)
            Blank()
            Text(`${ThemeManager.formatBytes(prof.usedUploadBytes + prof.usedDownloadBytes)} / ${ThemeManager.formatBytes(prof.totalBytes)}`)
              .fontSize(TypeScale.CAPTION)
              .fontFeature('"tnum" on')
              .fontColor(this.palette.onSurfaceVariant)
          }
          .width('100%')

          WavyProgressView({
            progressRatio: this.getUsageRatio(prof),
            activeColor: this.palette.primary,
            trackColor: this.palette.inset,
            revisionTick: this.revisionTick
          })
        }
        .width('100%')
        .padding({ top: 4, bottom: 2 })
      } else {
        Row({ space: 16 }) {
          Column({ space: 2 }) {
            Text(`${prof.groupsCount}`)
              .fontSize(TypeScale.HEADLINE)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.onSurface)
            Text(I18n.t('proxyGroup', this.store.localeLang))
              .fontSize(TypeScale.CAPTION)
              .fontColor(this.palette.onSurfaceVariant)
          }
          .alignItems(HorizontalAlign.Start)

          Column({ space: 2 }) {
            Text(`${prof.proxiesCount}`)
              .fontSize(TypeScale.HEADLINE)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.onSurface)
            Text(I18n.t('proxies', this.store.localeLang))
              .fontSize(TypeScale.CAPTION)
              .fontColor(this.palette.onSurfaceVariant)
          }
          .alignItems(HorizontalAlign.Start)

          Column({ space: 2 }) {
            Text(`${prof.rulesCount}`)
              .fontSize(TypeScale.HEADLINE)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.onSurface)
            Text(I18n.t('rule', this.store.localeLang))
              .fontSize(TypeScale.CAPTION)
              .fontColor(this.palette.onSurfaceVariant)
          }
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .backgroundColor(this.palette.block)
        .borderRadius(Radius.M)
      }

      if (prof.sourceType === 'url') {
        Row({ space: 6 }) {
          Text(`${this.updateChannelLabel(prof.updateChannel)} · ${this.autoUpdateBadgeLabel(prof)}`)
            .fontSize(TypeScale.CAPTION)
            .fontColor(this.palette.onSurfaceVariant)
            .layoutWeight(1)
          Text(this.expandedPolicyProfileId === prof.id
            ? (this.store.localeLang === 'en_US' ? 'Done' : '收起')
            : (this.store.localeLang === 'en_US' ? 'Sync Policy' : '更新策略'))
            .fontSize(TypeScale.CAPTION)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.primaryText)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .backgroundColor(this.palette.primarySoft)
            .borderRadius(Radius.S)
            .onClick((): void => {
              this.expandedPolicyProfileId = this.expandedPolicyProfileId === prof.id ? '' : prof.id;
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.expandedPolicyProfileId === prof.id) {
          Column({ space: 8 }) {
            Row({ space: 6 }) {
              Text(this.store.localeLang === 'en_US' ? 'Channel' : '更新通道')
                .fontSize(TypeScale.CAPTION)
                .fontColor(this.palette.onSurfaceVariant)
              ForEach(
                ['auto', 'direct', 'proxy'],
                (ch: string) => {
                  Text(this.updateChannelLabel(ch as SubscriptionUpdateChannel))
                    .fontSize(TypeScale.CAPTION)
                    .fontWeight(FontWeight.Medium)
                    .fontColor((prof.updateChannel ?? 'auto') === ch ? this.palette.onPrimary : this.palette.onSurface)
                    .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                    .backgroundColor((prof.updateChannel ?? 'auto') === ch ? this.palette.primary : this.palette.block)
                    .borderRadius(Radius.S)
                    .onClick((): void => {
                      this.store.updateProfileSyncPolicy(
                        prof.id,
                        ch as SubscriptionUpdateChannel,
                        prof.autoUpdate,
                        prof.autoUpdateIntervalMinutes
                      );
                    })
                },
                (ch: string): string => `ch_${prof.id}_${ch}_${prof.updateChannel ?? 'auto'}`
              )
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Row({ space: 6 }) {
              Text(this.store.localeLang === 'en_US' ? 'Auto' : '自动刷新')
                .fontSize(TypeScale.CAPTION)
                .fontColor(this.palette.onSurfaceVariant)
              ForEach(
                [0, 720, 1440, 4320],
                (mins: number) => {
                  Text(mins === 0 ? (this.store.localeLang === 'en_US' ? 'Off' : '关闭') : `${mins / 60}h`)
                    .fontSize(TypeScale.CAPTION)
                    .fontWeight(FontWeight.Medium)
                    .fontColor((mins === 0 ? !prof.autoUpdate : (prof.autoUpdate && prof.autoUpdateIntervalMinutes === mins))
                      ? this.palette.onPrimary : this.palette.onSurface)
                    .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                    .backgroundColor((mins === 0 ? !prof.autoUpdate : (prof.autoUpdate && prof.autoUpdateIntervalMinutes === mins))
                      ? this.palette.primary : this.palette.block)
                    .borderRadius(Radius.S)
                    .onClick((): void => {
                      this.store.updateProfileSyncPolicy(
                        prof.id,
                        prof.updateChannel ?? 'auto',
                        mins > 0,
                        mins > 0 ? mins : prof.autoUpdateIntervalMinutes
                      );
                    })
                },
                (mins: number): string => `int_${prof.id}_${mins}_${prof.autoUpdate}_${prof.autoUpdateIntervalMinutes}`
              )
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .padding(10)
          .backgroundColor(this.palette.inset)
          .borderRadius(Radius.M)
        }
      }

      Row({ space: 6 }) {
        if (prof.sourceType === 'url') {
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.arrow_clockwise'))
              .fontSize(12)
              .fontColor([this.palette.onSurface])
            Text(prof.isUpdating ? '...' : (this.store.localeLang === 'en_US' ? 'Sync' : '更新'))
              .fontSize(TypeScale.CAPTION)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.onSurface)
          }
          .padding({ left: 8, right: 8, top: 6, bottom: 6 })
          .backgroundColor(this.palette.block)
          .borderRadius(Radius.M)
          .onClick((): void => {
            this.updateProfile(prof.id);
          })
        }

        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.globe_badge_heart'))
            .fontSize(12)
            .fontColor([this.palette.primary])
          Text(this.store.localeLang === 'en_US' ? 'Nodes' : '编辑节点')
            .fontSize(TypeScale.CAPTION)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.primaryText)
        }
        .padding({ left: 8, right: 8, top: 6, bottom: 6 })
        .backgroundColor(this.palette.primarySoft)
        .borderRadius(Radius.M)
        .onClick((): void => {
          this.openProxiesEditorFor(prof);
        })

        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.doc_plaintext'))
            .fontSize(12)
            .fontColor([this.palette.onSurface])
          Text('YAML')
            .fontSize(TypeScale.CAPTION)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.onSurface)
        }
        .padding({ left: 8, right: 8, top: 6, bottom: 6 })
        .backgroundColor(this.palette.block)
        .borderRadius(Radius.M)
        .onClick((): void => {
          this.openYamlEditorFor(prof);
        })

        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
            .fontSize(12)
            .fontColor([this.palette.onSurface])
          Text(this.store.localeLang === 'en_US' ? 'Override' : '覆写')
            .fontSize(TypeScale.CAPTION)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.onSurface)
        }
        .padding({ left: 8, right: 8, top: 6, bottom: 6 })
        .backgroundColor(this.palette.block)
        .borderRadius(Radius.M)
        .onClick((): void => {
          this.editingProfileId = prof.id;
          this.openModal('overrides');
        })

        Blank()

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.trash'))
            .fontSize(14)
            .fontColor([this.palette.error])
        }
        .width(28)
        .height(28)
        .borderRadius(14)
        .backgroundColor(this.palette.errorContainer)
        .onClick((): void => {
          this.store.deleteProfile(prof.id);
          this.showOperationError(this.store.lastOperationError);
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding(18)
    .backgroundColor(this.palette.card)
    .borderRadius(this.useWorkspace() ? 24 : 28)
    .border({
      width: this.isCurrentProfileReactive(prof.id) ? 1.5 : 0,
      color: this.isCurrentProfileReactive(prof.id) ? this.palette.primary : Color.Transparent
    })
    .hoverEffect(HoverEffect.Highlight)
    .onClick((): void => {
      this.store.selectProfile(prof.id);
      this.showOperationError(this.store.lastOperationError);
    })
  }

  @Builder
  modalBody(modalName: string) {
    Column({ space: 12 }) {
      if (modalName === 'add') {
        Scroll() {
          Column({ space: 14 }) {
            Text(this.store.localeLang === 'en_US' ? 'Add Profile' : '添加配置')
              .fontSize(TypeScale.TITLE)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.onSurface)

            Scroll() {
              Row({ space: 6 }) {
                ForEach(
                  ['url', 'file', 'node', 'custom'],
                  (kind: string) => {
                    Text(kind === 'url'
                      ? (this.store.localeLang === 'en_US' ? 'Via URL' : 'URL 订阅')
                      : kind === 'file'
                        ? (this.store.localeLang === 'en_US' ? 'Paste Config' : '粘贴配置')
                        : kind === 'node'
                          ? '单节点/SOCKS5'
                          : (this.store.localeLang === 'en_US' ? 'From Scratch' : '从零开始'))
                      .fontSize(TypeScale.CAPTION)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.addProfileTab === kind ? this.palette.onPrimary : this.palette.onSurface)
                      .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                      .backgroundColor(this.addProfileTab === kind ? this.palette.primary : this.palette.block)
                      .borderRadius(Radius.M)
                      .onClick((): void => {
                        this.addProfileTab = kind as 'url' | 'file' | 'node' | 'custom';
                        this.newProfileSourceKind = kind === 'node' ? 'file' : (kind as ProfileSourceKind);
                        this.submitErrorText = '';
                      })
                  },
                  (kind: string): string => `${kind}_${this.addProfileTab === kind}`
                )
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%')

            Column({ space: 6 }) {
              Text(this.store.localeLang === 'en_US' ? 'Name (Optional)' : '名称（可选）')
                .fontSize(TypeScale.SUB)
                .fontColor(this.palette.onSurfaceVariant)
              TextInput({
                placeholder: this.store.localeLang === 'en_US' ? 'Enter profile name' : '请输入配置名称',
                text: this.newProfileName
              })
                .height(44)
                .fontSize(TypeScale.SUB)
                .fontColor(this.palette.onSurface)
                .placeholderColor(this.palette.onSurfaceVariant)
                .backgroundColor(this.palette.block)
                .borderRadius(Radius.M)
                .onChange((v: string): void => {
                  this.newProfileName = v;
                })
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')

            if (this.addProfileTab === 'url') {
              Column({ space: 6 }) {
                Row() {
                  Text('URL')
                    .fontSize(TypeScale.SUB)
                    .fontColor(this.palette.onSurfaceVariant)
                  Blank()
                  Row({ space: 4 }) {
                    SymbolGlyph($r('sys.symbol.line_viewfinder'))
                      .fontSize(12)
                      .fontColor([this.palette.primary])
                    Text(this.store.localeLang === 'en_US' ? 'Scan QR' : '扫码识别')
                      .fontSize(TypeScale.CAPTION)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.primaryText)
                  }
                  .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .borderRadius(Radius.S)
                  .backgroundColor(this.palette.primarySoft)
                  .onClick((): void => {
                    this.scanQrToImportAsync(true);
                  })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
                TextInput({
                  placeholder: 'https://...',
                  text: this.newProfileUrl
                })
                  .height(44)
                  .fontSize(TypeScale.SUB)
                  .fontColor(this.palette.onSurface)
                  .placeholderColor(this.palette.onSurfaceVariant)
                  .backgroundColor(this.palette.block)
                  .borderRadius(Radius.M)
                  .onChange((v: string): void => {
                    this.newProfileUrl = v;
                  })
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')
            } else if (this.addProfileTab === 'file') {
              Column({ space: 6 }) {
                Row() {
                  Text(this.store.localeLang === 'en_US' ? 'YAML / Base64 / Node URIs' : 'YAML 配置、Base64 或节点 URI')
                    .fontSize(TypeScale.SUB)
                    .fontColor(this.palette.onSurfaceVariant)
                    .layoutWeight(1)
                  Row({ space: 4 }) {
                    SymbolGlyph($r('sys.symbol.folder'))
                      .fontSize(12)
                      .fontColor([this.palette.primary])
                    Text(this.store.localeLang === 'en_US' ? 'Pick File' : '选取文件')
                      .fontSize(TypeScale.CAPTION)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.primaryText)
                  }
                  .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .borderRadius(Radius.S)
                  .backgroundColor(this.palette.primarySoft)
                  .onClick((): void => {
                    this.pickLocalYamlFileAsync(true);
                  })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
                TextArea({
                  placeholder: this.store.localeLang === 'en_US' ? 'Paste your configuration or enter one node URI per line' : '粘贴配置内容，或每行输入一条节点 URI',
                  text: this.newProfileFileYaml
                })
                  .height(160)
                  .fontSize(TypeScale.CAPTION)
                  .fontFamily('monospace')
                  .fontColor(this.palette.onSurface)
                  .placeholderColor(this.palette.onSurfaceVariant)
                  .backgroundColor(this.palette.block)
                  .borderRadius(Radius.M)
                  .onChange((v: string): void => {
                    this.newProfileFileYaml = v;
                  })
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')
            } else if (this.addProfileTab === 'node') {
              NodeImportPanel({
                palette: this.palette,
                singleButtonMode: true,
                primaryActionLabel: '导入并创建配置',
                onImportEntries: (entries: ClashProxyEntry[], _insertPosition: 'prepend' | 'append'): void => {
                  this.submitSingleNodeProfile(entries);
                }
              })
            }

            if (this.submitErrorText.length > 0) {
              Text(this.submitErrorText)
                .fontSize(TypeScale.CAPTION)
                .fontColor(this.palette.error)
                .width('100%')
            }

            if (this.addProfileTab !== 'node') {
              Row({ space: 10 }) {
                Button() {
                  Text(this.store.localeLang === 'en_US' ? 'Cancel' : '取消')
                    .fontSize(TypeScale.BODY)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.onSurface)
                }
                .layoutWeight(1)
                .height(44)
                .backgroundColor(this.palette.block)
                .borderRadius(ResponsiveLayout.innerBlockRadius(this.windowWidthVp))
                .onClick((): void => {
                  this.activeModal = 'none';
                })

                Button() {
                  Text(this.isSubmittingProfile
                    ? (this.store.localeLang === 'en_US' ? 'Loading…' : '加载中…')
                    : (this.store.localeLang === 'en_US' ? 'Submit' : '提交'))
                    .fontSize(TypeScale.BODY)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.onPrimary)
                }
                .layoutWeight(2)
                .height(44)
                .backgroundColor(this.palette.primary)
                .borderRadius(Radius.L)
                .onClick((): void => {
                  this.submitAddProfile();
                })
              }
              .width('100%')
              .margin({ top: 6 })
            }
          }
          .width('100%')
          .constraintSize({ maxWidth: this.useWorkspace() ? WORKSPACE_TOOL_MAX_WIDTH : '100%' })
          .padding(20)
          .backgroundColor(this.palette.card)
          .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
        }
        .contentStartOffset(PAGE_DECOR_HEIGHT + this.effectiveTopInset())
        .contentEndOffset(this.bottomInset)
        .scrollBar(this.useWorkspace() ? BarState.Auto : BarState.Off)
        .padding({
          left: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : 18,
          right: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : 18,
          bottom: ResponsiveLayout.secondaryBottomPadding(this.bottomInset)
        })
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
      } else if (modalName === 'proxiesEditor') {
        Scroll() {
          Column({ space: 12 }) {
            Row({ space: 8 }) {
              Text('编辑节点')
                .fontSize(TypeScale.TITLE)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.onSurface)
                .layoutWeight(1)

              Button('取消')
                .height(34)
                .fontSize(TypeScale.CAPTION)
                .fontColor(this.palette.onSurface)
                .backgroundColor(this.palette.block)
                .borderRadius(ResponsiveLayout.innerBlockRadius(this.windowWidthVp))
                .onClick((): void => {
                  this.activeModal = 'none';
                })

              Button('保存')
                .height(34)
                .fontSize(TypeScale.CAPTION)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.onPrimary)
                .backgroundColor(this.palette.primary)
                .borderRadius(Radius.L)
                .onClick((): void => {
                  this.saveProxiesEditor();
                })
            }
            .width('100%')

            Column({ space: 10 }) {
              NodeImportPanel({
                palette: this.palette,
                singleButtonMode: false,
                onImportEntries: (entries: ClashProxyEntry[], insertPosition: 'prepend' | 'append'): void => {
                  this.addNodesToProxiesEditor(entries, insertPosition);
                }
              })
            }
            .width('100%')
            .padding(16)
            .backgroundColor(this.palette.card)
            .borderRadius(Radius.XL)

            if (this.editorStatusMsg.length > 0) {
              Text(this.editorStatusMsg)
                .fontSize(TypeScale.CAPTION)
                .fontColor(this.palette.primaryText)
                .width('100%')
            }

            TextInput({ placeholder: '搜索节点名称 / 协议', text: this.editorSearchText })
              .height(38)
              .width('100%')
              .fontSize(TypeScale.CAPTION)
              .fontColor(this.palette.onSurface)
              .placeholderColor(this.palette.onSurfaceVariant)
              .backgroundColor(this.palette.card)
              .borderRadius(Radius.L)
              .onChange((val: string): void => {
                this.editorSearchText = val;
              })

            if (this.filteredPrependNodes().length > 0) {
              Column({ space: 6 }) {
                Text(`前置节点 (${this.filteredPrependNodes().length})`)
                  .fontSize(TypeScale.CAPTION)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.ok)
                ForEach(
                  this.filteredPrependNodes(),
                  (pNode: ClashProxyEntry, pIdx: number) => {
                    Row({ space: 8 }) {
                      Text('前置')
                        .fontSize(TypeScale.MICRO)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette.onOkContainer)
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .backgroundColor(this.palette.okContainer)
                        .borderRadius(Radius.XS)
                      Column({ space: 2 }) {
                        Text(pNode.name)
                          .fontSize(TypeScale.SUB)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.palette.onSurface)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        Text(`${pNode.type} · ${pNode.server}:${pNode.port}`)
                          .fontSize(TypeScale.CAPTION)
                          .fontColor(this.palette.onSurfaceVariant)
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)

                      Button({ type: ButtonType.Circle }) {
                        SymbolGlyph($r('sys.symbol.chevron_up'))
                          .fontSize(14)
                          .fontColor([this.palette.onSurface])
                      }
                        .height(28).width(28).padding(0)
                        .backgroundColor(this.palette.block)
                        .accessibilityText('上移 ' + pNode.name)
                        .onClick((): void => { this.moveEditorSequenceNode(true, this.editorPrependNodes.indexOf(pNode), -1); })
                      Button({ type: ButtonType.Circle }) {
                        SymbolGlyph($r('sys.symbol.chevron_down'))
                          .fontSize(14)
                          .fontColor([this.palette.onSurface])
                      }
                        .height(28).width(28).padding(0)
                        .backgroundColor(this.palette.block)
                        .accessibilityText('下移 ' + pNode.name)
                        .onClick((): void => { this.moveEditorSequenceNode(true, this.editorPrependNodes.indexOf(pNode), 1); })
                      Button({ type: ButtonType.Circle }) {
                        SymbolGlyph($r('sys.symbol.xmark'))
                          .fontSize(12)
                          .fontColor([this.palette.error])
                      }
                        .height(28).width(28).padding(0)
                        .backgroundColor(this.palette.errorContainer)
                        .accessibilityText('移除 ' + pNode.name)
                        .onClick((): void => { this.removeEditorAddedNode(true, pNode.name); })
                    }
                    .width('100%')
                    .padding(12)
                    .backgroundColor(this.palette.okContainer)
                    .borderRadius(Radius.L)
                  },
                  (pNode: ClashProxyEntry): string => `pre_${pNode.name}_${this.editorPrependNodes.indexOf(pNode)}`
                )
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }

            Column({ space: 6 }) {
              Text(`原配置节点 (${this.filteredOriginalNodes().length})`)
                .fontSize(TypeScale.CAPTION)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.onSurfaceVariant)
              ForEach(
                this.filteredOriginalNodes(),
                (oNode: ClashProfileProxyItem) => {
                  Row({ space: 8 }) {
                    Column({ space: 2 }) {
                      Text(oNode.name)
                        .fontSize(TypeScale.SUB)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.editorDeleteNames.includes(oNode.name) ? this.palette.error : this.palette.onSurface)
                        .decoration({
                          type: this.editorDeleteNames.includes(oNode.name) ? TextDecorationType.LineThrough : TextDecorationType.None
                        })
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      Text(oNode.protocol)
                        .fontSize(TypeScale.CAPTION)
                        .fontColor(this.palette.onSurfaceVariant)
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)

                    Button(this.editorDeleteNames.includes(oNode.name) ? '撤销' : '删除')
                      .height(30)
                      .fontSize(TypeScale.CAPTION)
                      .fontColor(this.editorDeleteNames.includes(oNode.name) ? this.palette.onSurface : this.palette.error)
                      .backgroundColor(this.editorDeleteNames.includes(oNode.name) ? this.palette.block : this.palette.errorContainer)
                      .borderRadius(Radius.S)
                      .onClick((): void => {
                        this.toggleDeleteOriginalNode(oNode.name);
                      })
                  }
                  .width('100%')
                  .padding(12)
                  .backgroundColor(this.editorDeleteNames.includes(oNode.name) ? this.palette.errorContainer : this.palette.card)
                  .borderRadius(Radius.L)
                },
                (oNode: ClashProfileProxyItem): string => `orig_${oNode.name}_${this.editorDeleteNames.includes(oNode.name)}`
              )
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)

            if (this.filteredAppendNodes().length > 0) {
              Column({ space: 6 }) {
                Text(`后置节点 (${this.filteredAppendNodes().length})`)
                  .fontSize(TypeScale.CAPTION)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.ok)
                ForEach(
                  this.filteredAppendNodes(),
                  (aNode: ClashProxyEntry, aIdx: number) => {
                    Row({ space: 8 }) {
                      Text('后置')
                        .fontSize(TypeScale.MICRO)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette.onOkContainer)
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .backgroundColor(this.palette.okContainer)
                        .borderRadius(Radius.XS)
                      Column({ space: 2 }) {
                        Text(aNode.name)
                          .fontSize(TypeScale.SUB)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.palette.onSurface)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        Text(`${aNode.type} · ${aNode.server}:${aNode.port}`)
                          .fontSize(TypeScale.CAPTION)
                          .fontColor(this.palette.onSurfaceVariant)
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)

                      Button({ type: ButtonType.Circle }) {
                        SymbolGlyph($r('sys.symbol.chevron_up'))
                          .fontSize(14)
                          .fontColor([this.palette.onSurface])
                      }
                        .height(28).width(28).padding(0)
                        .backgroundColor(this.palette.block)
                        .accessibilityText('上移 ' + aNode.name)
                        .onClick((): void => { this.moveEditorSequenceNode(false, this.editorAppendNodes.indexOf(aNode), -1); })
                      Button({ type: ButtonType.Circle }) {
                        SymbolGlyph($r('sys.symbol.chevron_down'))
                          .fontSize(14)
                          .fontColor([this.palette.onSurface])
                      }
                        .height(28).width(28).padding(0)
                        .backgroundColor(this.palette.block)
                        .accessibilityText('下移 ' + aNode.name)
                        .onClick((): void => { this.moveEditorSequenceNode(false, this.editorAppendNodes.indexOf(aNode), 1); })
                      Button({ type: ButtonType.Circle }) {
                        SymbolGlyph($r('sys.symbol.xmark'))
                          .fontSize(12)
                          .fontColor([this.palette.error])
                      }
                        .height(28).width(28).padding(0)
                        .backgroundColor(this.palette.errorContainer)
                        .accessibilityText('移除 ' + aNode.name)
                        .onClick((): void => { this.removeEditorAddedNode(false, aNode.name); })
                    }
                    .width('100%')
                    .padding(12)
                    .backgroundColor(this.palette.okContainer)
                    .borderRadius(Radius.L)
                  },
                  (aNode: ClashProxyEntry): string => `app_${aNode.name}_${this.editorAppendNodes.indexOf(aNode)}`
                )
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }
          }
          .width('100%')
          .constraintSize({ maxWidth: this.useWorkspace() ? WORKSPACE_TOOL_MAX_WIDTH : '100%' })
          .padding({
            left: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : 18,
            right: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : 18,
            bottom: ResponsiveLayout.secondaryBottomPadding(this.bottomInset)
          })
        }
        .contentStartOffset(PAGE_DECOR_HEIGHT + this.effectiveTopInset())
        .contentEndOffset(this.bottomInset)
        .scrollBar(this.useWorkspace() ? BarState.Auto : BarState.Off)
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
      } else if (modalName === 'yamlEditor') {
        Column({ space: 10 }) {
          Row({ space: 8 }) {
            Circle({ width: 8, height: 8 })
              .fill(this.yamlIsValid ? this.palette.ok : this.palette.error)
            Text(this.yamlValidationMsg)
              .fontSize(TypeScale.CAPTION)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.yamlIsValid ? this.palette.onSurfaceVariant : this.palette.error)
              .layoutWeight(1)

            Button() {
              Text(this.store.localeLang === 'en_US' ? 'Save' : '保存')
                .fontSize(TypeScale.CAPTION)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.onPrimary)
            }
            .height(32)
            .padding({ left: 14, right: 14 })
            .backgroundColor(this.palette.primary)
            .borderRadius(16)
            .onClick((): void => {
              const res: ParsedYamlSummary = this.store.saveProfileYaml(this.editingProfileId, this.yamlDraftText);
              this.yamlIsValid = res.valid;
              if (res.valid) {
                this.activeModal = 'none';
              } else {
                this.yamlValidationMsg = res.errorMessage;
              }
            })
          }
          .width('100%')
          .constraintSize({ maxWidth: this.useWorkspace() ? WORKSPACE_TOOL_MAX_WIDTH : '100%' })
          .padding({
            left: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : 18,
            right: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : 18
          })
          .alignItems(VerticalAlign.Center)

          TextArea({ text: this.yamlDraftText })
            .layoutWeight(1)
            .width(this.useWorkspace() ? '100%' : '92%')
            .constraintSize({ maxWidth: this.useWorkspace() ? WORKSPACE_TOOL_MAX_WIDTH : '100%' })
            .fontSize(TypeScale.CAPTION)
            .fontFamily('monospace')
            .fontColor(this.palette.onSurface)
            .backgroundColor(this.palette.card)
            .borderRadius(Radius.XL)
            .padding(14)
            .onChange((val: string): void => {
              this.yamlDraftText = val;
              const check: ParsedYamlSummary = YamlProfileParser.parseYaml(val);
              this.yamlIsValid = check.valid;
              this.yamlValidationMsg = check.valid
                ? `${check.proxiesCount} 代理 · ${check.groupsCount} 策略组 · ${check.rulesCount} 规则`
                : check.errorMessage;
            })
        }
        .layoutWeight(1)
        .width('100%')
        .padding({
          left: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : 0,
          right: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : 0,
          bottom: ResponsiveLayout.secondaryBottomPadding(this.bottomInset)
        })
      } else if (modalName === 'overrides') {
        Scroll() {
          Column({ space: 14 }) {
            Column({ space: 10 }) {
              Text(this.store.localeLang === 'en_US' ? 'Quick Actions' : '快捷操作')
                .fontSize(TypeScale.HEADLINE)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.onSurface)

              Flex({ wrap: FlexWrap.Wrap }) {
                Text('屏蔽 QUIC')
                  .fontSize(TypeScale.CAPTION)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.primaryText)
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .backgroundColor(this.palette.primarySoft)
                  .borderRadius(Radius.M)
                  .margin({ right: 8, bottom: 8 })
                  .onClick((): void => {
                    this.addPresetRule('AND', '((NETWORK,UDP),(DST-PORT,443))', 'REJECT');
                  })

                Text('屏蔽 STUN')
                  .fontSize(TypeScale.CAPTION)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.primaryText)
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .backgroundColor(this.palette.primarySoft)
                  .borderRadius(Radius.M)
                  .margin({ right: 8, bottom: 8 })
                  .onClick((): void => {
                    this.store.blockStun = true;
                    this.addPresetRule('DST-PORT', '3478', 'REJECT');
                  })

                Text('Apple 与 Microsoft 直连')
                  .fontSize(TypeScale.CAPTION)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.primaryText)
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .backgroundColor(this.palette.primarySoft)
                  .borderRadius(Radius.M)
                  .margin({ right: 8, bottom: 8 })
                  .onClick((): void => {
                    this.addPresetRule('GEOSITE', 'apple,microsoft', 'DIRECT');
                  })

                Text('局域网直连')
                  .fontSize(TypeScale.CAPTION)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.primaryText)
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .backgroundColor(this.palette.primarySoft)
                  .borderRadius(Radius.M)
                  .margin({ right: 8, bottom: 8 })
                  .onClick((): void => {
                    this.addPresetRule('GEOIP', 'PRIVATE', 'DIRECT');
                  })
              }
              .width('100%')
            }
            .width('100%')
            .padding(ResponsiveLayout.cardPadding(this.windowWidthVp))
            .backgroundColor(this.palette.card)
            .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
            .alignItems(HorizontalAlign.Start)

            Column({ space: 10 }) {
              Text(this.store.localeLang === 'en_US' ? 'Add Rule' : '添加规则')
                .fontSize(TypeScale.HEADLINE)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.onSurface)

              Row({ space: 6 }) {
                ForEach(
                  ['DOMAIN-SUFFIX', 'DOMAIN-KEYWORD', 'IP-CIDR', 'GEOIP'],
                  (rt: string) => {
                    Text(rt)
                      .fontSize(TypeScale.CAPTION)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.newRuleType === rt ? this.palette.onPrimary : this.palette.onSurface)
                      .padding({ left: 8, right: 8, top: 6, bottom: 6 })
                      .backgroundColor(this.newRuleType === rt ? this.palette.primary : this.palette.block)
                      .borderRadius(Radius.S)
                      .onClick((): void => {
                        this.newRuleType = rt;
                      })
                  },
                  (rt: string): string => rt
                )
              }
              .width('100%')

              Row({ space: 8 }) {
                TextInput({
                  placeholder: this.store.localeLang === 'en_US' ? 'Enter rule content' : '输入规则内容',
                  text: this.newRulePayload
                })
                  .layoutWeight(1)
                  .height(40)
                  .fontSize(TypeScale.SUB)
                  .fontColor(this.palette.onSurface)
                  .placeholderColor(this.palette.onSurfaceVariant)
                  .backgroundColor(this.palette.block)
                  .borderRadius(Radius.M)
                  .onChange((val: string): void => {
                    this.newRulePayload = val;
                  })

                Button() {
                  Text(this.store.localeLang === 'en_US' ? 'Add' : '添加')
                    .fontSize(TypeScale.SUB)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.onPrimary)
                }
                .height(40)
                .padding({ left: 16, right: 16 })
                .backgroundColor(this.palette.primary)
                .borderRadius(Radius.M)
                .onClick((): void => {
                  if (this.newRulePayload.trim().length > 0) {
                    this.addPresetRule(this.newRuleType, this.newRulePayload.trim(), this.newRuleTarget);
                    this.newRulePayload = '';
                  }
                })
              }
              .width('100%')
            }
            .width('100%')
            .padding(ResponsiveLayout.cardPadding(this.windowWidthVp))
            .backgroundColor(this.palette.card)
            .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
            .alignItems(HorizontalAlign.Start)

            if (this.store.overrideRules.length === 0) {
              Text('暂无附加规则')
                .fontSize(TypeScale.SUB)
                .fontColor(this.palette.onSurfaceVariant)
                .padding({ top: 16 })
            } else {
              Column({ space: 8 }) {
                ForEach(
                  this.store.overrideRules,
                  (rItem: OverrideRuleItem) => {
                    Row({ space: 10 }) {
                      Column({ space: 4 }) {
                        Row({ space: 6 }) {
                          Text(rItem.ruleType)
                            .fontSize(TypeScale.CAPTION)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.palette.primaryText)
                            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                            .backgroundColor(this.palette.primarySoft)
                            .borderRadius(Radius.XS)

                          Text(rItem.payload)
                            .fontSize(TypeScale.BODY)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.palette.onSurface)
                        }
                        Text(`→ ${rItem.targetGroup}`)
                          .fontSize(TypeScale.CAPTION)
                          .fontColor(this.palette.onSurfaceVariant)
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)

                      Toggle({ type: ToggleType.Switch, isOn: rItem.enabled })
                        .selectedColor(this.palette.primary)
                        .onChange((v: boolean): void => {
                          rItem.enabled = v;
                          this.store.applyNetworkSettings();
                        })
                    }
                    .width('100%')
                    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
                    .backgroundColor(this.palette.card)
                    .borderRadius(Radius.XL)
                    .alignItems(VerticalAlign.Center)
                  },
                  (rItem: OverrideRuleItem): string => `${rItem.id}_${rItem.enabled}`
                )
              }
              .width('100%')
            }
          }
          .width('100%')
          .constraintSize({ maxWidth: this.useWorkspace() ? WORKSPACE_TOOL_MAX_WIDTH : '100%' })
          .padding({
            left: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : 18,
            right: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : 18,
            bottom: ResponsiveLayout.secondaryBottomPadding(this.bottomInset)
          })
        }
        .contentStartOffset(PAGE_DECOR_HEIGHT + this.effectiveTopInset())
        .contentEndOffset(this.bottomInset)
        .scrollBar(this.useWorkspace() ? BarState.Auto : BarState.Off)
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  mainBody() {
    Column({ space: 12 }) {
      if (!this.hasProfilesReactive()) {
        Column({ space: 12 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.doc_text'))
              .fontSize(34)
              .fontColor([this.palette.onSurfaceVariant])
          }
          .width(76)
          .height(76)
          .borderRadius(Radius.SHEET)
          .backgroundColor(this.palette.card)

          Text(this.store.localeLang === 'en_US' ? 'No Profiles' : '暂无配置')
            .fontSize(TypeScale.TITLE)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.onSurface)

          Text(this.store.localeLang === 'en_US'
            ? 'Add a profile to get started'
            : '添加一个配置文件后即可开始使用')
            .fontSize(TypeScale.SUB)
            .fontColor(this.palette.onSurfaceVariant)

          Button() {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.plus'))
                .fontSize(15)
                .fontColor([this.palette.onPrimary])
              Text(this.store.localeLang === 'en_US' ? 'Add Profile' : '添加配置')
                .fontSize(TypeScale.BODY)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.onPrimary)
            }
          }
          .height(42)
          .padding({ left: 20, right: 20 })
          .backgroundColor(this.palette.primary)
          .borderRadius(21)
          .margin({ top: 6 })
          .onClick((): void => {
            this.newProfileName = '';
            this.newProfileUrl = '';
            this.newProfileFileYaml = '';
            this.submitErrorText = '';
            this.newProfileSourceKind = 'url';
            this.addProfileTab = 'url';
            this.openModal('add');
          })

          Row({ space: 10 }) {
            Button() {
              Row({ space: 4 }) {
                SymbolGlyph($r('sys.symbol.line_viewfinder'))
                  .fontSize(14)
                  .fontColor([this.palette.onSurface])
                Text(this.store.localeLang === 'en_US' ? 'Scan QR' : '扫码导入')
                  .fontSize(TypeScale.SUB)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.onSurface)
              }
            }
            .height(38)
            .padding({ left: 16, right: 16 })
            .backgroundColor(this.palette.card)
            .borderRadius(19)
            .onClick((): void => {
              this.scanQrToImportAsync(false);
            })

            Button() {
              Row({ space: 4 }) {
                SymbolGlyph($r('sys.symbol.folder'))
                  .fontSize(14)
                  .fontColor([this.palette.onSurface])
                Text(this.store.localeLang === 'en_US' ? 'Local File' : '本地文件')
                  .fontSize(TypeScale.SUB)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.onSurface)
              }
            }
            .height(38)
            .padding({ left: 16, right: 16 })
            .backgroundColor(this.palette.card)
            .borderRadius(19)
            .onClick((): void => {
              this.pickLocalYamlFileAsync(false);
            })
          }
          .margin({ top: 4 })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .padding({ bottom: 80 })
      } else {
        Scroll() {
          Column({ space: 16 }) {
            if (this.getProfilesReactive().length === 0 && this.profileSearchKeyword.trim().length > 0) {
              Column({ space: 10 }) {
                Text(this.store.localeLang === 'en_US' ? 'No matching profiles' : '没有匹配的配置')
                  .fontSize(TypeScale.BODY)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.onSurface)
                Text(this.store.localeLang === 'en_US' ? 'Try another keyword' : '换个关键词试试')
                  .fontSize(TypeScale.CAPTION)
                  .fontColor(this.palette.onSurfaceVariant)
              }
              .width('100%')
              .padding(32)
              .backgroundColor(this.palette.card)
              .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
            } else if (this.useWorkspace()) {
              Grid() {
                ForEach(
                  this.getProfilesReactive(),
                  (prof: ProfileSubscriptionModel) => {
                    GridItem() {
                      this.profileCardItem(prof)
                    }
                  },
                  (prof: ProfileSubscriptionModel): string => `${prof.id}_${this.isCurrentProfileReactive(prof.id)}_${prof.lastUpdatedText}_${prof.isUpdating}_${prof.proxiesCount}_${prof.groupsCount}_${prof.updateChannel ?? 'auto'}_${prof.autoUpdate}_${prof.autoUpdateIntervalMinutes}_${this.expandedPolicyProfileId === prof.id}`
                )
              }
              .columnsTemplate(WorkspaceLayout.profileColumnsTemplate(this.bodyWidth()))
              .columnsGap(16)
              .rowsGap(16)
              .width('100%')

              Row({ space: 8 }) {
                SymbolGlyph($r('sys.symbol.folder'))
                  .fontSize(14)
                  .fontColor([this.palette.onSurfaceVariant])
                Text(this.store.localeLang === 'en_US'
                  ? 'Tip: drag and drop a .yaml / .yml profile directly onto this window to import.'
                  : '提示：支持直接将 .yaml / .yml 配置文件拖入当前窗口快速导入')
                  .fontSize(TypeScale.CAPTION)
                  .fontColor(this.palette.onSurfaceVariant)
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: 6, bottom: 8 })
            } else if (this.windowWidthVp >= 720) {
              Grid() {
                ForEach(
                  this.getProfilesReactive(),
                  (prof: ProfileSubscriptionModel) => {
                    GridItem() {
                      this.profileCardItem(prof)
                    }
                  },
                  (prof: ProfileSubscriptionModel): string => `${prof.id}_${this.isCurrentProfileReactive(prof.id)}_${prof.lastUpdatedText}_${prof.isUpdating}_${prof.proxiesCount}_${prof.groupsCount}_${prof.updateChannel ?? 'auto'}_${prof.autoUpdate}_${prof.autoUpdateIntervalMinutes}_${this.expandedPolicyProfileId === prof.id}`
                )
              }
              .columnsTemplate('1fr 1fr')
              .columnsGap(12)
              .rowsGap(12)
              .width('100%')
            } else {
              Column({ space: 12 }) {
                ForEach(
                  this.getProfilesReactive(),
                  (prof: ProfileSubscriptionModel) => {
                    this.profileCardItem(prof)
                  },
                  (prof: ProfileSubscriptionModel): string => `${prof.id}_${this.isCurrentProfileReactive(prof.id)}_${prof.lastUpdatedText}_${prof.isUpdating}_${prof.proxiesCount}_${prof.groupsCount}_${prof.updateChannel ?? 'auto'}_${prof.autoUpdate}_${prof.autoUpdateIntervalMinutes}_${this.expandedPolicyProfileId === prof.id}`
                )
              }
              .width('100%')
            }
          }
          .width('100%')
          .constraintSize({
            maxWidth: this.useWorkspace()
              ? WORKSPACE_MAX_WIDTH
              : ResponsiveLayout.contentMaxWidth(this.windowWidthVp)
          })
          .padding({
            left: this.useWorkspace()
              ? WorkspaceLayout.padding(this.windowWidthVp)
              : ResponsiveLayout.horizontalPadding(this.windowWidthVp),
            right: this.useWorkspace()
              ? WorkspaceLayout.padding(this.windowWidthVp)
              : ResponsiveLayout.horizontalPadding(this.windowWidthVp),
            top: this.useWorkspace() ? 8 : 0,
            bottom: this.railWidth() > 0
              ? 32 + this.bottomInset
              : ResponsiveLayout.bottomContentPadding(this.windowWidthVp, this.bottomInset)
          })
        }
        .contentStartOffset(this.workspaceHeaderHeight() + this.effectiveTopInset())
        .contentEndOffset(this.bottomInset)
        .scrollBar(this.useWorkspace() ? BarState.Auto : BarState.Off)
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  profilesNavDestination(name: string) {
    ImmersiveNavDestination({
      palette: this.palette,
      immersiveEnabled: this.liquidGlassEnabled,
      scrollUnderTitle: name !== 'yamlEditor',
      revisionTick: this.revisionTick,
      header: (): void => { this.modalHeader(name); },
      bodyContent: (): void => { this.modalBody(name); },
      onBackRequest: (): boolean => {
        this.activeModal = 'none';
        return true;
      }
    })
  }

  private async handleDroppedProfile(event: DragEvent): Promise<void> {
    try {
      const data: unifiedDataChannel.UnifiedData | undefined = event.getData();
      if (data === undefined || data === null) {
        return;
      }
      const records: Array<unifiedDataChannel.UnifiedRecord> = data.getRecords();
      let droppedYaml: string = '';
      let droppedName: string = '';
      for (let i: number = 0; i < records.length; i++) {
        const record: unifiedDataChannel.UnifiedRecord = records[i];
        const fileRec: unifiedDataChannel.File = record as unifiedDataChannel.File;
        if (typeof fileRec.uri === 'string' && fileRec.uri.length > 0) {
          const uri: string = fileRec.uri;
          const file: fs.File = await fs.open(uri, fs.OpenMode.READ_ONLY);
          try {
            const st: fs.Stat = fs.statSync(file.fd);
            const len: number = Math.min(Number(st.size ?? 0), 2 * 1024 * 1024);
            if (len > 0) {
              const buf: ArrayBuffer = new ArrayBuffer(len);
              const readBytes: number = fs.readSync(file.fd, buf);
              const bytes: Uint8Array = new Uint8Array(buf, 0, readBytes);
              const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
              droppedYaml = decoder.decodeToString(bytes);
            }
          } finally {
            await fs.close(file);
          }
          const slashIdx: number = uri.lastIndexOf('/');
          droppedName = (slashIdx >= 0 ? uri.substring(slashIdx + 1) : uri).replace(/\.(ya?ml|txt)$/i, '');
          if (droppedYaml.trim().length > 0) {
            break;
          }
        }
        const plainRec: unifiedDataChannel.PlainText = record as unifiedDataChannel.PlainText;
        if (typeof plainRec.textContent === 'string' && plainRec.textContent.trim().length > 0) {
          droppedYaml = plainRec.textContent.trim();
          break;
        }
      }
      if (droppedYaml.trim().length === 0) {
        return;
      }
      const err: string = await this.store.addNewProfile(
        droppedName || (this.store.localeLang === 'en_US' ? 'Dropped Profile' : '拖入配置'),
        '',
        'file',
        droppedYaml
      );
      const msg: string = err.length === 0
        ? (this.store.localeLang === 'en_US' ? 'Imported dropped profile' : '已导入拖入的配置文件')
        : err;
      try {
        this.getUIContext().getPromptAction().showToast({ message: msg, duration: 2200 });
      } catch (_toastErr) {}
    } catch (dropErr) {
      try {
        this.getUIContext().getPromptAction().showToast({
          message: dropErr instanceof Error ? dropErr.message : String(dropErr),
          duration: 2200
        });
      } catch (_toastErr) {}
    }
  }

  build() {
    Column() {
      ImmersiveTitlePage({
        palette: this.palette,
        immersiveEnabled: this.liquidGlassEnabled,
        scrollUnderTitle: true,
        headerHeight: this.workspaceHeaderHeight(),
        revisionTick: this.revisionTick,
        navPathStack: this.profilesNavStack,
        header: (): void => { this.mainHeader(); },
        bodyContent: (): void => { this.mainBody(); },
        navDestinationBuilder: (name: string): void => {
          this.profilesNavDestination(name);
        },
        onNavBarVisibilityChange: (isVisible: boolean): void => {
          if (isVisible && this.profilesNavStack.size() === 0 && this.activeModal !== 'none') {
            this.activeModal = 'none';
          }
        }
      })
    }
    .width('100%')
    .height('100%')
    .allowDrop([uniformTypeDescriptor.UniformDataType.PLAIN_TEXT, uniformTypeDescriptor.UniformDataType.FILE])
    .onDrop((event: DragEvent): void => {
      this.handleDroppedProfile(event);
    })
  }
}
