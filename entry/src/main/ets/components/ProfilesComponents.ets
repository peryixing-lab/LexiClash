import { LexiMotion } from '../common/LexiMotion';
import { DetailTitleBar } from './DetailChrome';
import { PresentationStyle } from '../common/PresentationStyle';
import { ProfileEmptyView } from './ProfileEmptyView';
import { LengthMetrics } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { unifiedDataChannel, uniformTypeDescriptor } from '@kit.ArkData';
import { deviceInfo } from '@kit.BasicServicesKit';
import { picker } from '@kit.CoreFileKit';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import { ImmersiveTitleStyle } from '../common/ImmersiveTitleStyle';
import { ImportCoordinator, LexiIncomingImportIntent } from '../core/ImportCoordinator';
// ProfilesComponents.ets — FlClash Profiles View with Phone & Tablet/2in1 Workspace Support

import { ImmersiveNavDestination, ImmersiveTitlePage } from './ImmersiveTitlePage';
import { BackNavigationCoordinator, ImmersivePageTransition } from './ImmersiveBackButton';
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
  ProfileSourceKind,
  ProfileSubscriptionModel,
  SubscriptionUpdateChannel
} from '../core/CoreProtocol';
import { YamlEditor } from './YamlEditor';
import { NodeEditor } from './NodeEditor';
import type { NodeDestination } from '../core/NodeImports';
import { ClashProxyEntry, ClashUriParser } from '../core/ClashUriParser';
import { AppStateStore } from '../store/AppStateStore';
import { ProfileMetricsView } from './ProfileMetricsView';
import { NodeImportPanel } from './NodeImportPanel';
import { SubscriptionPreview } from './SubscriptionPreview';
import { SubscriptionImportPanel } from './SubscriptionImportPanel';
import { OverrideEditor } from './OverrideEditor';
import { ProfileSummary } from '../core/ProfileSummary';
import { ProfileDetails } from './ProfileDetails';
import { SubscriptionBatch, SubscriptionFailure, SubscriptionUpdates } from '../core/SubscriptionUpdates';

type ProfileDestination = 'add' | 'yamlEditor' | 'overrides' | 'proxiesEditor' | 'preview';

@Component
export struct ProfilesMainView {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Link @Watch('consumeAddRequest') addRequested: boolean;
  @StorageProp('lexiFontScale') fontScale: number = 1;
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
  @State detailsProfileId: string = '';
  @State detailsOpened: boolean = false;
  private requestDetailsClose: (() => void) | null = null;

  @State @Watch('onSecondaryStateChange') activeModal: 'none' | ProfileDestination = 'none';
  @State renderedModal: 'none' | ProfileDestination = 'none';
  @State editingProfileId: string = '';
  @State previewVersionId: number = 0;
  private editorDirty: boolean = false;

  @State newProfileName: string = '';
  @State newProfileUrl: string = '';
  @State newProfileFileYaml: string = '';
  @State newProfileSourceKind: ProfileSourceKind = 'url';
  @State addProfileTab: 'url' | 'file' | 'node' | 'custom' = 'url';
  @State private bulkImportOpen: boolean = false;
  @State isSubmittingProfile: boolean = false;
  @State submitErrorText: string = '';

  @State expandedPolicyProfileId: string = '';
  @State localTick: number = 0;

  private profilesScroller: Scroller = new Scroller();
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
      const names: string[] = this.profilesNavStack.getAllPathName();
      if (this.activeModal === 'overrides' && names[names.length - 1] === 'preview') {
        // A review becomes stale as soon as an override changes.
        ImmersivePageTransition.replace(this.profilesNavStack, this.activeModal);
      } else {
        // A cross-tab request already has a section transition. Avoid pushing
        // over an empty list that the user never asked to visit.
        const direct: boolean = this.activeModal === 'add' && this.addRequested;
        ImmersivePageTransition.push(this.profilesNavStack, this.activeModal, !direct);
      }
    } else {
      ImmersivePageTransition.clear(this.profilesNavStack);
    }
  }

  aboutToAppear(): void {
    this.store.subscribe(this.storeListener);
    if (this.addRequested) { this.openAddProfileModal(); }
    this.syncSecondaryDockState();
    BackNavigationCoordinator.register('profiles', (): boolean => {
      if (this.activeModal !== 'none') {
        this.closeModal();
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
      const text: string = await ImportCoordinator.readProfileText(chosenUri);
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
      let scannedText: string;
      if (canIUse('SystemCapability.Multimedia.Scan.ScanBarcode')) {
        const options: scanBarcode.ScanOptions = {
          scanTypes: [scanCore.ScanType.ALL],
          enableMultiMode: false,
          enableAlbum: true
        };
        const result: scanBarcode.ScanResult = await scanBarcode.startScanForResult(hostCtx, options);
        scannedText = String(result?.originalValue ?? '').trim();
      } else {
        this.showOperationError(isEn ? 'Scan unavailable on this device' : '当前设备暂不支持系统扫码');
        return;
      }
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
          const err: string = await this.store.importUriTextToProfileAsync(currentProf.id, 'prepend', intent.content);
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

  private intervalOptions(prof: ProfileSubscriptionModel): number[] {
    const options: number[] = [0, 720, 1440, 4320];
    const current: number = prof.autoUpdateIntervalMinutes;
    if (prof.autoUpdate && current > 0 && !options.includes(current)) {
      options.push(current);
      options.sort((a: number, b: number): number => a - b);
    }
    return options;
  }

  @Builder
  intervalHint(prof: ProfileSubscriptionModel, minutes: number) {
    Row({ space: 6 }) {
      Text((this.store.localeLang === 'en_US' ? 'Provider suggests ' : '服务端建议周期 · ') +
        ProfileSummary.interval(minutes, this.store.localeLang === 'en_US'))
        .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).layoutWeight(1)
      if (prof.autoUpdate && prof.autoUpdateIntervalMinutes === minutes) {
        Text(this.store.localeLang === 'en_US' ? 'In use' : '已采用')
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.primaryText)
      } else {
        Button(prof.autoUpdate ? (this.store.localeLang === 'en_US' ? 'Use interval' : '采用建议') :
          (this.store.localeLang === 'en_US' ? 'Enable and use' : '开启并采用'))
          .fontSize(TypeScale.CAPTION).height(34).padding({ left: 10, right: 10 })
          .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
          .enabled(!prof.isUpdating)
          .clickEffect(LexiMotion.press(this.reduceMotion || prof.isUpdating))
          .onClick((): void => {
            if (!this.store.useSuggestedInterval(prof.id, minutes)) {
              this.showOperationError(this.store.localeLang === 'en_US' ? 'Suggestion changed. Check again.' :
                '建议周期已变更，请重新查看。');
            }
          })
      }
    }.width('100%')
  }

  private updateAll(retry: boolean = false): void {
    this.profilesScroller.scrollEdge(Edge.Top);
    this.store.updateAllSubscriptionsAsync(retry);
  }

  private batch(): SubscriptionBatch | null {
    return this.localTick >= 0 ? this.store.subscriptionUpdates.progress : null;
  }

  private retryCount(): number {
    return this.localTick >= 0 ? this.store.subscriptionUpdates.failedCount : 0;
  }

  private updateIssue(id: string): string {
    const item: SubscriptionFailure | undefined = this.store.subscriptionUpdates.failure(id);
    if (!item) { return ''; }
    const en: boolean = this.store.localeLang === 'en_US';
    const prefix: string = item.scheduled ? (en ? 'Auto update failed' : '自动更新失败') :
      (en ? 'Update failed' : '更新失败');
    const status: string = item.httpStatus ? ' · HTTP ' + item.httpStatus : '';
    return ProfileSummary.dateTime(item.time).slice(11) + '  ' + prefix + status + ' · ' + SubscriptionUpdates.describe(item.issue, en);
  }

  private batchCount(): number {
    const b: SubscriptionBatch | null = this.batch();
    return b ? b.updated + b.failed + b.skipped : 0;
  }

  private batchTitle(): string {
    const b: SubscriptionBatch | null = this.batch();
    if (!b) { return ''; }
    const en: boolean = this.store.localeLang === 'en_US';
    if (!b.total) { return en ? 'No remote subscriptions to update' : '没有可更新的远程订阅'; }
    if (b.stopped && b.running) { return en ? 'Finishing current updates…' : '正在等待已开始的更新完成…'; }
    const label: string = b.running ? (en ? 'Updating' : '正在更新') :
      (b.stopped ? (en ? 'Stopped' : '已停止') : (en ? 'Update results' : '更新结果'));
    return label + '  ' + (b.running ? this.batchCount() : b.updated + b.failed) + ' / ' + b.total;
  }

  private batchSummary(): string {
    const b: SubscriptionBatch | null = this.batch();
    if (!b) { return ''; }
    const en: boolean = this.store.localeLang === 'en_US';
    const counts: string[] = [b.updated + (en ? ' updated' : ' 成功'), b.failed + (en ? ' failed' : ' 失败')];
    if (b.active > 0) { counts.push(b.active + (en ? ' active' : ' 进行中')); }
    if (b.skipped > 0) { counts.push(b.skipped + (en ? ' skipped' : ' 跳过')); }
    return counts.join('  ·  ');
  }

  @Builder
  updatePanel() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        Text(this.batchTitle()).fontSize(TypeScale.BODY).fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface).layoutWeight(1)
        if (this.batch()?.running) {
          Button(this.store.localeLang === 'en_US' ? 'Stop queue' : '停止排队')
            .fontSize(TypeScale.CAPTION).height(34).fontColor(this.palette.onSurface)
            .backgroundColor(this.palette.block).enabled(!this.batch()?.stopped)
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => { this.store.subscriptionUpdates.stop(); this.localTick++; })
        } else {
          Button(this.store.localeLang === 'en_US' ? 'Dismiss' : '收起结果')
            .fontSize(TypeScale.CAPTION).height(34).fontColor(this.palette.onSurface)
            .backgroundColor(this.palette.block)
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => { this.store.subscriptionUpdates.dismiss(); this.localTick++; })
        }
      }.width('100%')
      if (this.batch()?.running) {
        Progress({ value: this.batchCount(), total: this.batch()?.total ?? 1, type: ProgressType.Linear })
          .color(this.palette.primary).backgroundColor(this.palette.block).width('100%')
      }
      if (this.batch()?.total) {
        Row({ space: 10 }) {
          Text(this.batchSummary()).fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).layoutWeight(1)
          if (!this.batch()?.running && this.retryCount() > 0) {
            Button((this.store.localeLang === 'en_US' ? 'Retry failed' : '重试失败项') + ' (' + this.retryCount() + ')')
              .fontSize(TypeScale.CAPTION).height(34).fontColor(this.palette.primaryText)
              .backgroundColor(this.palette.primarySoft)
              .clickEffect(LexiMotion.press(this.reduceMotion))
              .onClick((): void => { this.updateAll(true); })
          }
        }.width('100%')
      }
    }.width('100%').backgroundColor(this.palette.card)
      .border({ width: 0.5, color: this.palette.cardBorder })
      .padding(16).borderRadius(Radius.L)
      .transition(LexiMotion.panel(this.reduceMotion))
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

  private consumeAddRequest(): void {
    if (!this.addRequested) { return; }
    if (this.activeModal === 'none' && !this.detailsOpened) { this.openAddProfileModal(); }
    this.addRequested = false;
  }

  private openAddProfileModal(): void {
    this.bulkImportOpen = false;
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

  private modalBusy: boolean = false;

  private closeModal(): void {
    if (this.isSubmittingProfile) { return; }
    if (this.activeModal === 'add' && this.bulkImportOpen) {
      if (this.modalBusy) {
        this.showOperationError(this.store.localeLang === 'en_US' ? 'Wait for the current downloads to finish.' :
          '请等待当前下载完成，可先停止排队项。');
      } else {
        this.bulkImportOpen = false;
      }
      return;
    }
    if (this.modalBusy) {
      this.showOperationError(this.store.localeLang === 'en_US' ? 'Applying the update…' : '正在应用更新…');
      return;
    }
    if ((this.activeModal === 'yamlEditor' || this.activeModal === 'proxiesEditor') && this.editorDirty) {
      const en: boolean = this.store.localeLang === 'en_US';
      this.getUIContext().showAlertDialog(PresentationStyle.discard(this.palette, en,
        en ? 'Your edits will be lost if you close this editor.' : '退出编辑器将丢失这次未保存的修改。',
        (): void => {
          this.editorDirty = false;
          this.activeModal = 'none';
        }));
      return;
    }
    this.activeModal = 'none';
  }

  private openModal(modal: ProfileDestination): void {
    this.modalBusy = false;
    this.renderedModal = modal;
    this.activeModal = modal;
  }

  private openYamlEditorFor(prof: ProfileSubscriptionModel): void {
    this.editingProfileId = prof.id;
    this.editorDirty = false;
    this.openModal('yamlEditor');
  }

  private openProxiesEditorFor(prof: ProfileSubscriptionModel): void {
    this.editingProfileId = prof.id;
    this.editorDirty = false;
    this.openModal('proxiesEditor');
  }

  private newNodeDestination(): NodeDestination {
    const name: string = this.newProfileName.trim();
    return {
      label: name || (this.store.localeLang === 'en_US' ? 'New profile' : '新建配置'),
      reserved: ['Proxy', 'Auto'],
      current: (): boolean => this.activeModal === 'add' && this.addProfileTab === 'node' &&
        name === this.newProfileName.trim() && !this.isSubmittingProfile
    };
  }

  private async submitSingleNodeProfile(entries: ClashProxyEntry[]): Promise<string> {
    const english: boolean = this.store.localeLang === 'en_US';
    const failed: string = english ? 'Could not create this profile.' : '无法创建配置。';
    if (this.isSubmittingProfile || !entries.length) { return failed; }
    this.isSubmittingProfile = true;
    this.submitErrorText = '';
    try {
      const generatedYaml: string = ClashUriParser.buildCompleteYamlFromEntries(entries);
      const autoLabel: string = this.newProfileName.trim() ||
        (entries.length === 1 ? entries[0].name : (english ? 'Nodes ' : '节点配置 ') + (this.store.profiles.length + 1));
      const err: string = await this.store.addNewProfile(autoLabel, '', 'file', generatedYaml);
      if (!err) { this.activeModal = 'none'; }
      return err;
    } catch (_error) {
      return failed;
    } finally {
      this.isSubmittingProfile = false;
    }
  }

  private cardKey(p: ProfileSubscriptionModel): string {
    return [p.id, p.label, this.store.localeLang, this.isCurrentProfileReactive(p.id), p.lastUpdatedText,
      p.lastUpdatedTimestamp, p.lastEditedTimestamp, ProfileSummary.subtitle(p, this.store.localeLang === 'en_US'),
      p.isUpdating, this.store.pendingProfileId === p.id, this.store.subscriptionUpdates.failure(p.id)?.time, p.proxiesCount, p.groupsCount, p.rulesCount,
      p.updateChannel, p.autoUpdate, p.autoUpdateIntervalMinutes, p.suggestedIntervalMinutes, p.usageReported,
      p.usedUploadBytes, p.usedDownloadBytes, p.totalBytes].join('_');
  }

  @Builder
  detailsSheet() {
    ProfileDetails({
      profileId: this.detailsProfileId, english: this.store.localeLang === 'en_US', palette: this.palette,
      onRegister: (request: () => void): void => { this.requestDetailsClose = request; },
      onClose: (): void => { this.detailsOpened = false; },
      onCompare: (versionId: number): void => {
        this.editingProfileId = this.detailsProfileId;
        this.previewVersionId = versionId;
        this.detailsOpened = false;
        this.openModal('preview');
      }
    })
  }

  private async submitAddProfile(): Promise<void> {
    if (this.isSubmittingProfile) {
      return;
    }
    this.submitErrorText = '';
    if (this.newProfileSourceKind === 'url' && this.newProfileUrl.trim().length === 0) {
      this.submitErrorText = this.store.localeLang === 'en_US' ? 'Enter a subscription URL.' : '请输入订阅链接';
      return;
    }
    if (this.newProfileSourceKind === 'file' && this.newProfileFileYaml.trim().length === 0) {
      this.submitErrorText = this.store.localeLang === 'en_US' ? 'Enter or paste your configuration.' : '请输入或粘贴配置内容';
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
      if (this.bulkImportOpen) { return this.store.localeLang === 'en_US' ? 'Add subscriptions' : '批量添加订阅'; }
      return this.store.localeLang === 'en_US' ? 'Add Profile' : '添加配置';
    }
    if (modalKey === 'proxiesEditor') {
      return this.store.localeLang === 'en_US' ? 'Edit Nodes' : '编辑节点';
    }
    if (modalKey === 'preview') {
      if (this.previewVersionId > 0) { return this.store.localeLang === 'en_US' ? 'Review restore' : '预览恢复'; }
      return this.store.localeLang === 'en_US' ? 'Preview Update' : '预览更新';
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
            .fontSize(TypeScale.PAGE)
            .fontWeight(FontWeight.Bold)
            .letterSpacing(TypeScale.TRACKING_DISPLAY)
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
              .enableKeyboardOnFocus(false)
              .layoutWeight(1)
              .height(40)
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
          .height(40)
          .borderRadius(20)
          .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, false))
          .systemMaterial(ImmersiveTitleStyle.searchMaterial(this.palette, this.liquidGlassEnabled))
        }

        if (deviceInfo.deviceType !== '2in1') {
          Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
            SymbolGlyph($r('sys.symbol.line_viewfinder'))
              .fontSize(17)
              .fontColor([ImmersiveTitleStyle.iconForeground(this.palette, this.liquidGlassEnabled, false)])
          }
          .width(40)
          .height(40)
          .padding(0)
          .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, false))
          .systemMaterial(ImmersiveTitleStyle.material(
            this.palette, this.liquidGlassEnabled, false, this.reduceMotion
          ))
          .hoverEffect(HoverEffect.Highlight)
          .accessibilityText(this.store.localeLang === 'en_US' ? 'Scan QR Code' : '扫码导入')
          .clickEffect(ImmersiveTitleStyle.pressEffect(this.liquidGlassEnabled, this.reduceMotion, 'icon'))
          .onClick((): void => {
            this.scanQrToImportAsync(false);
          })
        }

        Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
          SymbolGlyph($r('sys.symbol.folder'))
            .fontSize(17)
            .fontColor([ImmersiveTitleStyle.iconForeground(this.palette, this.liquidGlassEnabled, false)])
        }
        .width(40)
        .height(40)
        .padding(0)
        .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, false))
        .systemMaterial(ImmersiveTitleStyle.material(
          this.palette, this.liquidGlassEnabled, false, this.reduceMotion
        ))
        .hoverEffect(HoverEffect.Highlight)
        .accessibilityText(this.store.localeLang === 'en_US' ? 'Import Local File' : '选取本地文件')
        .clickEffect(ImmersiveTitleStyle.pressEffect(this.liquidGlassEnabled, this.reduceMotion, 'icon'))
        .onClick((): void => {
          this.pickLocalYamlFileAsync(false);
        })

        if (this.hasProfilesReactive()) {
          Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
            SymbolGlyph($r('sys.symbol.arrow_clockwise'))
              .fontSize(17)
              .fontColor([ImmersiveTitleStyle.iconForeground(this.palette, this.liquidGlassEnabled, false)])
          }
          .width(40)
          .height(40)
          .padding(0)
          .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, false))
          .systemMaterial(ImmersiveTitleStyle.material(
            this.palette, this.liquidGlassEnabled, false, this.reduceMotion
          ))
          .hoverEffect(HoverEffect.Highlight)
          .accessibilityText(this.store.localeLang === 'en_US' ? 'Update All' : '更新全部订阅')
          .clickEffect(ImmersiveTitleStyle.pressEffect(this.liquidGlassEnabled, this.reduceMotion, 'icon'))
          .onClick((): void => {
            this.updateAll();
          })

          Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.plus'))
                .fontSize(15)
                .fontColor([ImmersiveTitleStyle.iconForeground(this.palette, this.liquidGlassEnabled, true)])
              Text(this.store.localeLang === 'en_US' ? 'Add Profile' : '添加配置')
                .fontSize(TypeScale.SUB)
                .fontWeight(FontWeight.Medium)
                .fontColor(ImmersiveTitleStyle.foreground(this.palette, this.liquidGlassEnabled, true))
            }
            .padding({ left: 15, right: 15 })
          }
          .id('workspace-primary-action-2')
          .height(40)
          .borderRadius(20)
          .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, true))
          .systemMaterial(ImmersiveTitleStyle.material(
            this.palette, this.liquidGlassEnabled, true, this.reduceMotion
          ))
          .hoverEffect(HoverEffect.Highlight)
          .clickEffect(ImmersiveTitleStyle.pressEffect(this.liquidGlassEnabled, this.reduceMotion))
          .onClick((): void => {
            this.openAddProfileModal();
          })
        }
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
          .fontSize(TypeScale.PAGE).maxFontScale(1.35).maxLines(1)
          .minFontSize(TypeScale.HEADLINE).maxFontSize(TypeScale.PAGE)
          .fontWeight(FontWeight.Bold)
          .letterSpacing(TypeScale.TRACKING_DISPLAY)
          .fontColor(this.palette.onSurface)
          .layoutWeight(1)

        if (this.hasProfilesReactive()) {
          Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
            SymbolGlyph($r('sys.symbol.line_viewfinder'))
              .fontSize(17)
              .fontColor([ImmersiveTitleStyle.iconForeground(this.palette, this.liquidGlassEnabled, false)])
          }
          .width(38).height(38).padding(0)
          .responseRegion({ x: -3, y: -3, width: 44, height: 44 })
          .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, false))
          .systemMaterial(ImmersiveTitleStyle.material(
            this.palette, this.liquidGlassEnabled, false, this.reduceMotion
          ))
          .accessibilityText(this.store.localeLang === 'en_US' ? 'Scan QR Code' : '扫码导入')
          .clickEffect(ImmersiveTitleStyle.pressEffect(this.liquidGlassEnabled, this.reduceMotion, 'icon'))
          .onClick((): void => {
            this.scanQrToImportAsync(false);
          })

          Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
            SymbolGlyph($r('sys.symbol.folder'))
              .fontSize(17)
              .fontColor([ImmersiveTitleStyle.iconForeground(this.palette, this.liquidGlassEnabled, false)])
          }
          .width(38).height(38).padding(0)
          .responseRegion({ x: -3, y: -3, width: 44, height: 44 })
          .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, false))
          .systemMaterial(ImmersiveTitleStyle.material(
            this.palette, this.liquidGlassEnabled, false, this.reduceMotion
          ))
          .accessibilityText(this.store.localeLang === 'en_US' ? 'Import Local File' : '选取本地文件')
          .clickEffect(ImmersiveTitleStyle.pressEffect(this.liquidGlassEnabled, this.reduceMotion, 'icon'))
          .onClick((): void => {
            this.pickLocalYamlFileAsync(false);
          })

          Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
            SymbolGlyph($r('sys.symbol.arrow_clockwise'))
              .fontSize(17)
              .fontColor([ImmersiveTitleStyle.iconForeground(this.palette, this.liquidGlassEnabled, false)])
          }
          .width(38).height(38).padding(0)
          .responseRegion({ x: -3, y: -3, width: 44, height: 44 })
          .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, false))
          .systemMaterial(ImmersiveTitleStyle.material(
            this.palette, this.liquidGlassEnabled, false, this.reduceMotion
          ))
          .accessibilityText(this.store.localeLang === 'en_US' ? 'Update All' : '更新全部订阅')
          .clickEffect(ImmersiveTitleStyle.pressEffect(this.liquidGlassEnabled, this.reduceMotion, 'icon'))
          .onClick((): void => {
            this.updateAll();
          })

          Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(17)
              .fontColor([ImmersiveTitleStyle.iconForeground(this.palette, this.liquidGlassEnabled, true)])
          }
          .width(38).height(38).padding(0)
          .responseRegion({ x: -3, y: -3, width: 44, height: 44 })
          .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.liquidGlassEnabled, true))
          .systemMaterial(ImmersiveTitleStyle.material(
            this.palette, this.liquidGlassEnabled, true, this.reduceMotion
          ))
          .accessibilityText(this.store.localeLang === 'en_US' ? 'Add Profile' : '添加配置')
          .clickEffect(ImmersiveTitleStyle.pressEffect(this.liquidGlassEnabled, this.reduceMotion, 'icon'))
          .onClick((): void => {
            this.openAddProfileModal();
          })
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16 })
      .alignItems(VerticalAlign.Center)
    }
  }

  @Builder
  modalHeader(modalName: string) {
    DetailTitleBar({
      palette: this.palette, immersive: this.liquidGlassEnabled,
      english: this.store.localeLang === 'en_US',
      titleText: this.getActiveHeaderTitle(modalName),
      onBack: (): void => { this.closeModal(); }
    })
  }

  @Builder
  profileAction(label: string, enabled: boolean, action: () => void, paired: boolean = false) {
    Button({ type: ButtonType.Normal }) {
      Text(label).fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
        .textAlign(TextAlign.Center).fontColor(this.palette.primaryText)
    }
    .constraintSize({
      minWidth: paired && this.windowWidthVp < 246 * this.fontScale ? '48%' : 52,
      minHeight: 44
    }).flexGrow(1)
    .padding({ left: 8, right: 8, top: 8, bottom: 8 })
    .backgroundColor(Color.Transparent).borderRadius(Radius.S)
    .enabled(enabled)
    .clickEffect(LexiMotion.press(this.reduceMotion || !enabled))
    .onClick(action)
  }

  @Builder
  profileCardItem(prof: ProfileSubscriptionModel) {
    Column({ space: 12 }) {
      Row({ space: 10 }) {
        Stack({ alignContent: Alignment.Center }) {
          if (this.store.pendingProfileId === prof.id) {
            LoadingProgress().width(22).height(22).color(this.palette.primaryText)
              .accessibilityText(this.store.localeLang === 'en_US' ? 'Switching profile' : '正在切换配置')
          } else if (this.isCurrentProfileReactive(prof.id)) {
            SymbolGlyph($r('sys.symbol.checkmark')).fontSize(19).fontWeight(FontWeight.Bold)
              .fontColor([this.palette.onPrimary]).maxFontScale(1.35)
              .accessibilityText(this.store.localeLang === 'en_US' ? 'Current profile' : '当前配置')
          } else {
            SymbolGlyph(prof.sourceType === 'url' ? $r('sys.symbol.link') :
              (prof.sourceType === 'custom' ? $r('sys.symbol.doc_plaintext') : $r('sys.symbol.folder')))
              .fontSize(18).maxFontScale(1.35).fontColor([this.palette.onSurfaceVariant])
          }
        }
        .width(36).height(36).borderRadius(18)
        .backgroundColor(this.store.pendingProfileId === prof.id ? this.palette.primarySoft :
          (this.isCurrentProfileReactive(prof.id) ? this.palette.primary : this.palette.block))

        Column({ space: 4 }) {
          Text(prof.label)
            .fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold)
            .letterSpacing(TypeScale.TRACKING_HEADING).fontColor(this.palette.onSurface)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(ProfileSummary.kind(prof, this.store.localeLang === 'en_US') + ' · ' +
            ProfileSummary.subtitle(prof, this.store.localeLang === 'en_US'))
            .fontSize(TypeScale.CAPTION)
            .fontColor(ProfileSummary.expired(prof) ? this.palette.warn : this.palette.onSurfaceVariant)
        }
        .alignItems(HorizontalAlign.Start).layoutWeight(1)

        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.info_circle'))
            .fontSize(20).maxFontScale(1.35).fontColor([this.palette.onSurfaceVariant])
        }
        .width(36).height(36).padding(0).responseRegion({ x: -4, y: -4, width: 44, height: 44 })
        .backgroundColor(Color.Transparent)
        .accessibilityText((this.store.localeLang === 'en_US' ? 'Profile details ' : '配置详情 ') + prof.label)
        .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
        .onClick((): void => {
          this.detailsProfileId = prof.id;
          this.detailsOpened = true;
        })
      }
      .width('100%').alignItems(VerticalAlign.Center)

      ProfileMetricsView({
        palette: this.palette, english: this.store.localeLang === 'en_US',
        totalBytes: prof.totalBytes, usedBytes: prof.usedUploadBytes + prof.usedDownloadBytes,
        hasUsage: ProfileSummary.hasUsage(prof),
        groups: prof.groupsCount, proxies: prof.proxiesCount, rules: prof.rulesCount
      })

      if (prof.sourceType === 'url') {
        if (!prof.isUpdating && this.store.subscriptionUpdates.failure(prof.id)) {
          Text(this.updateIssue(prof.id))
            .fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium).fontColor(this.palette.onWarnContainer)
            .width('100%').padding(10).backgroundColor(this.palette.warnContainer).borderRadius(Radius.S)
        }
        Row({ space: 8 }) {
          Button({ type: ButtonType.Normal }) {
            Column({ space: 2 }) {
              Row({ space: 5 }) {
                Text(this.store.localeLang === 'en_US' ? 'Sync Policy' : '更新策略')
                  .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium).fontColor(this.palette.onSurface)
                SymbolGlyph($r('sys.symbol.chevron_down'))
                  .rotate({ angle: this.expandedPolicyProfileId === prof.id ? 180 : 0 })
                  .fontSize(11).maxFontScale(1.35).fontColor([this.palette.tertiaryInk])
              }
              Text(this.updateChannelLabel(prof.updateChannel) + ' · ' + this.autoUpdateBadgeLabel(prof))
                .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
            }
            .width('100%').alignItems(HorizontalAlign.Start)
          }
          .layoutWeight(1).constraintSize({ minHeight: 44 })
          .backgroundColor(Color.Transparent).borderRadius(Radius.S).padding(0)
          .accessibilityText((this.store.localeLang === 'en_US' ? 'Sync policy ' : '更新策略 ') +
            this.updateChannelLabel(prof.updateChannel) + ' ' + this.autoUpdateBadgeLabel(prof))
          .accessibilitySelected(this.expandedPolicyProfileId === prof.id)
          .clickEffect(LexiMotion.press(this.reduceMotion, 'row'))
          .onClick((): void => {
            LexiMotion.disclose(this.getUIContext(), this.reduceMotion, (): void => {
              this.expandedPolicyProfileId = this.expandedPolicyProfileId === prof.id ? '' : prof.id;
            });
          })

          Button({ type: ButtonType.Normal }) {
            Text(this.store.localeLang === 'en_US' ? 'Preview' : '预览更新')
              .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium).fontColor(this.palette.primaryText)
          }
          .constraintSize({ minHeight: 36 }).padding({ left: 14, right: 14, top: 6, bottom: 6 })
          .responseRegion({ x: 0, y: -4, width: '100%', height: 44 })
          .backgroundColor(this.palette.primarySoft).borderRadius(18)
          .enabled(!prof.isUpdating)
          .clickEffect(LexiMotion.press(this.reduceMotion || prof.isUpdating))
          .onClick((): void => {
            this.modalBusy = false;
            this.editingProfileId = prof.id;
            this.previewVersionId = 0;
            this.openModal('preview');
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.expandedPolicyProfileId === prof.id) {
          Column({ space: 8 }) {
            Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center,
              space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) } }) {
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
                    .animation(LexiMotion.selection(this.reduceMotion))
                    .clickEffect(LexiMotion.press(this.reduceMotion))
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

            Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center,
              space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) } }) {
              Text(this.store.localeLang === 'en_US' ? 'Auto' : '自动刷新')
                .fontSize(TypeScale.CAPTION)
                .fontColor(this.palette.onSurfaceVariant)
              ForEach(
                this.intervalOptions(prof),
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
                    .animation(LexiMotion.selection(this.reduceMotion))
                    .clickEffect(LexiMotion.press(this.reduceMotion))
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
            if (prof.suggestedIntervalMinutes) {
              this.intervalHint(prof, prof.suggestedIntervalMinutes)
            }
          }
          .width('100%')
          .padding(10)
          .backgroundColor(this.palette.inset)
          .borderRadius(Radius.M)
          .transition(LexiMotion.panel(this.reduceMotion))
        }
      }

      Column() {
        Divider().strokeWidth(0.5).color(this.palette.divider)
        Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
          if (prof.sourceType === 'url') {
            this.profileAction(prof.isUpdating ? (this.store.localeLang === 'en_US' ? 'Syncing…' : '更新中…') :
              (this.store.localeLang === 'en_US' ? 'Sync' : '更新'), !prof.isUpdating,
              (): void => { this.updateProfile(prof.id); }, true)
          }
          this.profileAction(this.store.localeLang === 'en_US' ? 'Nodes' : '编辑节点', true,
            (): void => { this.openProxiesEditorFor(prof); }, prof.sourceType === 'url')
          this.profileAction('YAML', true, (): void => { this.openYamlEditorFor(prof); }, prof.sourceType === 'url')
          this.profileAction(this.store.localeLang === 'en_US' ? 'Override' : '覆写', true, (): void => {
            this.editingProfileId = prof.id;
            this.openModal('overrides');
          }, prof.sourceType === 'url')
        }
        .width('100%')
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 16, bottom: 4 })
    .backgroundColor(this.palette.card)
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
    .border({
      width: this.isCurrentProfileReactive(prof.id) ? 1.5 : 0.5,
      color: this.isCurrentProfileReactive(prof.id) ? this.palette.primary : this.palette.cardBorder
    })
    .accessibilitySelected(this.isCurrentProfileReactive(prof.id)).focusable(true)
    .hoverEffect(HoverEffect.Highlight)
    .onClick(async (): Promise<void> => {
      const error: string = await this.store.selectProfile(prof.id);
      if (error) { this.showOperationError(error); }
    })
  }

  @Builder
  sourceOption(kind: 'url' | 'file' | 'node' | 'custom', label: string) {
    Button({ type: ButtonType.Normal }) {
      Text(label).fontSize(TypeScale.SUB)
        .fontWeight(this.addProfileTab === kind ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.addProfileTab === kind ? this.palette.onSurface : this.palette.onSurfaceVariant)
    }
    .layoutWeight(1).constraintSize({ minHeight: 44 })
    .padding({ left: 4, right: 4, top: 8, bottom: 8 })
    .backgroundColor(this.addProfileTab === kind ?
      (this.palette.isDark ? this.palette.inset : this.palette.card) : Color.Transparent)
    .border({ width: 0.5, color: this.addProfileTab === kind ? this.palette.cardBorder : Color.Transparent })
    .shadow(this.addProfileTab === kind ? {
      radius: 6,
      color: this.palette.isDark ? '#38000000' : '#14000000',
      offsetX: 0,
      offsetY: 1.5
    } : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 })
    .borderRadius(Radius.S)
    .accessibilityText(label)
    .accessibilitySelected(this.addProfileTab === kind)
    .enabled(!this.isSubmittingProfile)
    .animation(LexiMotion.selection(this.reduceMotion))
    .clickEffect(LexiMotion.press(this.reduceMotion || this.isSubmittingProfile))
    .onClick((): void => {
      this.addProfileTab = kind;
      this.newProfileSourceKind = kind === 'node' ? 'file' : kind;
      this.submitErrorText = '';
    })
  }

  @Builder
  sourcePicker() {
    Flex({ wrap: FlexWrap.Wrap, space: { cross: LengthMetrics.vp(4) } }) {
      Row() {
        this.sourceOption('url', this.store.localeLang === 'en_US' ? 'URL' : '订阅')
        this.sourceOption('file', this.store.localeLang === 'en_US' ? 'Paste' : '粘贴')
      }.width(this.fontScale > 1.3 ? '100%' : '50%')
      Row() {
        this.sourceOption('node', this.store.localeLang === 'en_US' ? 'Node' : '节点')
        this.sourceOption('custom', this.store.localeLang === 'en_US' ? 'New' : '新建')
      }.width(this.fontScale > 1.3 ? '100%' : '50%')
    }
    .width('100%').backgroundColor(this.palette.block).padding(3).borderRadius(Radius.M)
  }

  private addLabel(): string {
    const en: boolean = this.store.localeLang === 'en_US';
    if (this.isSubmittingProfile) { return en ? 'Adding…' : '正在添加…'; }
    if (this.addProfileTab === 'custom') { return en ? 'Create Profile' : '创建配置'; }
    if (this.addProfileTab === 'url') { return en ? 'Add Subscription' : '添加订阅'; }
    return en ? 'Import Profile' : '导入配置';
  }

  @Builder
  modalBody(modalName: string) {
    Column({ space: 12 }) {
      if (modalName === 'preview') {
        SubscriptionPreview({
          versionId: this.previewVersionId,
          palette: this.palette, profileId: this.editingProfileId, english: this.store.localeLang === 'en_US',
          onBusy: (busy: boolean): void => { this.modalBusy = busy; },
          onReviewOverrides: (): void => { this.openModal('overrides'); },
          onClose: (applied: boolean): void => {
            this.closeModal();
            if (applied) {
              const en: boolean = this.store.localeLang === 'en_US';
              this.showOperationError(this.previewVersionId > 0 ? (en ? 'Version restored' : '已恢复此版本') :
                (en ? 'Subscription updated' : '订阅已更新'));
            }
          }
        })
      } else if (modalName === 'add' && this.bulkImportOpen) {
        SubscriptionImportPanel({
          palette: this.palette, english: this.store.localeLang === 'en_US', initialText: this.newProfileUrl,
          onBusy: (busy: boolean): void => { this.modalBusy = busy; },
          onSaved: (count: number): void => {
            this.profileSearchKeyword = '';
            this.newProfileUrl = '';
            this.bulkImportOpen = false;
            this.activeModal = 'none';
            this.showOperationError(this.store.localeLang === 'en_US' ?
              (count === 1 ? '1 profile added' : count + ' profiles added') : '已添加 ' + count + ' 份配置');
          }
        })
      } else if (modalName === 'add') {
        Scroll() {
          Column() {
            Column({ space: 14 }) {
              this.sourcePicker()

            Column({ space: 6 }) {
              Text(this.store.localeLang === 'en_US' ? 'Name (Optional)' : '名称（可选）')
                .fontSize(TypeScale.SUB)
                .fontColor(this.palette.onSurfaceVariant)
              TextInput({
                placeholder: this.store.localeLang === 'en_US' ? 'Enter profile name' : '请输入配置名称',
                text: this.newProfileName
              })
                .height(48).maxFontScale(1.5)
                .fontSize(TypeScale.BODY)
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
                Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center,
                  space: { cross: LengthMetrics.vp(8) } }) {
                  Text(this.store.localeLang === 'en_US' ? 'URL' : '订阅链接')
                    .fontSize(TypeScale.SUB)
                    .fontColor(this.palette.onSurfaceVariant)
                    .width(this.windowWidthVp < 246 * this.fontScale ? '100%' : 'auto')
                    .flexGrow(1)
                  Button(this.store.localeLang === 'en_US' ? 'Add several' : '批量添加')
                    .constraintSize({ minHeight: 44 }).padding({ left: 8, right: 8 }).fontSize(TypeScale.SUB)
                    .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
                    .borderRadius(Radius.S).margin({ right: 8 }).enabled(!this.isSubmittingProfile)
                    .clickEffect(LexiMotion.press(this.reduceMotion))
                    .onClick((): void => {
                      try { this.getUIContext().getFocusController().clearFocus(); } catch (_error) {}
                      this.bulkImportOpen = true;
                    })
                  Row({ space: 4 }) {
                    SymbolGlyph($r('sys.symbol.line_viewfinder'))
                      .fontSize(12)
                      .fontColor([this.palette.primaryText])
                    Text(this.store.localeLang === 'en_US' ? 'Scan QR' : '扫码识别')
                      .fontSize(TypeScale.CAPTION)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.primaryText)
                  }
                  .padding({ left: 8, right: 8, top: 6, bottom: 6 })
                  .constraintSize({ minHeight: 44 }).focusable(true).accessibilityGroup(true)
                  .borderRadius(Radius.S)
                  .backgroundColor(this.palette.primarySoft)
                  .clickEffect(LexiMotion.press(this.reduceMotion))
                  .onClick((): void => {
                    this.scanQrToImportAsync(true);
                  })
                }
                .width('100%')
                TextInput({
                  placeholder: 'https://…',
                  text: this.newProfileUrl
                })
                  .type(InputType.URL).height(48).maxFontScale(1.5)
                  .fontSize(TypeScale.BODY)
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
              .transition(LexiMotion.step(this.reduceMotion))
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
                      .fontColor([this.palette.primaryText])
                    Text(this.store.localeLang === 'en_US' ? 'Pick File' : '选取文件')
                      .fontSize(TypeScale.CAPTION)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette.primaryText)
                  }
                  .padding({ left: 8, right: 8, top: 6, bottom: 6 })
                  .constraintSize({ minHeight: 44 }).focusable(true).accessibilityGroup(true)
                  .borderRadius(Radius.S)
                  .backgroundColor(this.palette.primarySoft)
                  .clickEffect(LexiMotion.press(this.reduceMotion))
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
              .transition(LexiMotion.step(this.reduceMotion))
            } else if (this.addProfileTab === 'node') {
              NodeImportPanel({
                palette: this.palette,
                singleButtonMode: true, english: this.store.localeLang === 'en_US',
                primaryActionLabel: this.store.localeLang === 'en_US' ? 'Import and create profile' : '导入并创建配置',
                destination: (): NodeDestination => this.newNodeDestination(),
                onImportEntries: (entries: ClashProxyEntry[], _insertPosition: 'prepend' | 'append'): Promise<string> =>
                  this.submitSingleNodeProfile(entries)
              }).transition(LexiMotion.step(this.reduceMotion))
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
                    .maxLines(1).minFontSize(TypeScale.CAPTION).maxFontSize(TypeScale.BODY)
                    .fontSize(TypeScale.BODY)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.onSurface)
                }
                .layoutWeight(1)
                .constraintSize({ minHeight: 48 }).padding({ top: 10, bottom: 10 })
                .backgroundColor(this.palette.block)
                .borderRadius(ResponsiveLayout.innerBlockRadius(this.windowWidthVp))
                .clickEffect(LexiMotion.press(this.reduceMotion))
                .onClick((): void => {
                  this.activeModal = 'none';
                })

                Button() {
                  Text(this.addLabel())
                    .textAlign(TextAlign.Center).maxLines(2)
                    .fontSize(TypeScale.BODY)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.onPrimary)
                }
                .layoutWeight(2)
                .constraintSize({ minHeight: 48 }).padding({ top: 10, bottom: 10 })
                .backgroundColor(this.palette.primary)
                .borderRadius(ResponsiveLayout.innerBlockRadius(this.windowWidthVp))
                .enabled(!this.isSubmittingProfile)
                .clickEffect(LexiMotion.press(this.reduceMotion || this.isSubmittingProfile))
                .onClick((): void => {
                  this.submitAddProfile();
                })
              }
              .width('100%')
              .margin({ top: 6 })
            }
          }
          .width('100%')
          .constraintSize({ maxWidth: 640 })
          .padding(16)
          .backgroundColor(this.palette.card)
          .border({ width: 0.5, color: this.palette.cardBorder })
          .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
          }
          .width('100%')
          .padding({
            top: PAGE_DECOR_HEIGHT + this.effectiveTopInset(),
            left: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : 18,
            right: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : 18,
            bottom: 0
          })
          .alignItems(HorizontalAlign.Center)
        }
        .contentEndOffset(ResponsiveLayout.secondaryBottomPadding(this.bottomInset))
        .scrollBar(this.useWorkspace() ? BarState.Auto : BarState.Off)
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
      } else if (modalName === 'proxiesEditor') {
        NodeEditor({
          palette: this.palette, english: this.store.localeLang === 'en_US', profileId: this.editingProfileId,
          onDirty: (dirty: boolean): void => { this.editorDirty = dirty; },
          onBusy: (busy: boolean): void => { this.modalBusy = busy; },
          onClose: (): void => { this.closeModal(); },
          onSaved: (): void => {
            this.editorDirty = false;
            this.closeModal();
            this.showOperationError(this.store.localeLang === 'en_US' ? 'Node list saved' : '节点列表已保存');
          }
        })
      } else if (modalName === 'yamlEditor') {
        YamlEditor({
          palette: this.palette, english: this.store.localeLang === 'en_US', profileId: this.editingProfileId,
          onDirty: (dirty: boolean): void => { this.editorDirty = dirty; },
          onBusy: (busy: boolean): void => { this.modalBusy = busy; },
          onSaved: (): void => {
            this.editorDirty = false;
            this.closeModal();
            this.showOperationError(this.store.localeLang === 'en_US' ? 'Profile saved' : '配置已保存');
          }
        })
      } else if (modalName === 'overrides') {
        OverrideEditor({
          palette: this.palette, english: this.store.localeLang === 'en_US', profileId: this.editingProfileId,
          onBusy: (busy: boolean): void => { this.modalBusy = busy; }
        })
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  mainBody() {
    Column({ space: 12 }) {
      if (!this.hasProfilesReactive()) {
        ProfileEmptyView({
          palette: this.palette, english: this.store.localeLang === 'en_US',
          topSpace: this.workspaceHeaderHeight() + this.effectiveTopInset(),
          bottomSpace: this.railWidth() > 0 ? this.bottomInset :
            ResponsiveLayout.bottomContentPadding(this.windowWidthVp, this.bottomInset),
          showImports: !this.useWorkspace(),
          onPrimary: (): void => { this.openAddProfileModal(); },
          onScan: (): void => { this.scanQrToImportAsync(false); },
          onPickFile: (): void => { this.pickLocalYamlFileAsync(false); }
        })
      } else {
        Scroll(this.profilesScroller) {
          Column({ space: 16 }) {
            if (this.batch()) {
              this.updatePanel()
            }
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
              .border({ width: 0.5, color: this.palette.cardBorder })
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
                  (prof: ProfileSubscriptionModel): string => this.cardKey(prof)
                )
              }
              .columnsTemplate(WorkspaceLayout.profileColumnsTemplate(this.bodyWidth() / Math.max(1, this.fontScale)))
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
            } else if (this.windowWidthVp >= 720 * Math.max(1, this.fontScale)) {
              Grid() {
                ForEach(
                  this.getProfilesReactive(),
                  (prof: ProfileSubscriptionModel) => {
                    GridItem() {
                      this.profileCardItem(prof)
                    }
                  },
                  (prof: ProfileSubscriptionModel): string => this.cardKey(prof)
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
                  (prof: ProfileSubscriptionModel): string => this.cardKey(prof)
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
            top: this.workspaceHeaderHeight() + this.effectiveTopInset() + (this.useWorkspace() ? 8 : 0),
            bottom: 16
          })
        }
        .contentEndOffset(this.railWidth() > 0
          ? 16 + this.bottomInset
          : ResponsiveLayout.bottomContentPadding(this.windowWidthVp, this.bottomInset) - 16)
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
      scrollUnderTitle: name !== 'proxiesEditor' && name !== 'yamlEditor' && name !== 'preview' && name !== 'overrides' &&
        !(name === 'add' && this.bulkImportOpen),
      revisionTick: this.revisionTick,
      header: (): void => { this.modalHeader(name); },
      bodyContent: (): void => { this.modalBody(name); },
      canSlideBack: (): boolean => !this.modalBusy && !this.isSubmittingProfile && !this.bulkImportOpen &&
        !this.editorDirty,
      onBackRequest: (): boolean => {
        this.closeModal();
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
          droppedYaml = await ImportCoordinator.readProfileText(uri, 2 * 1024 * 1024);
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
    .onAppear((): void => { this.consumeAddRequest(); })
    .bindSheet($$this.detailsOpened, this.detailsSheet, PresentationStyle.windowSheet(this.getUIContext(), this.palette, this.windowWidthVp, 'largeForm', {
      onWillDismiss: (action: DismissSheetAction): void => {
        if (this.requestDetailsClose) { this.requestDetailsClose(); }
        else { action.dismiss(); }
      },
      onDisappear: (): void => { this.requestDetailsClose = null; }
    }))
    .allowDrop([uniformTypeDescriptor.UniformDataType.PLAIN_TEXT, uniformTypeDescriptor.UniformDataType.FILE])
    .onDrop((event: DragEvent): void => {
      this.handleDroppedProfile(event);
    })
  }
}
