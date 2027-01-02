import { LexiMotion } from '../common/LexiMotion';
import { DetailTitleBar, SheetAction } from './DetailChrome';
import { AppearanceChoices } from './AppearanceChoices';
import { LengthMetrics } from '@kit.ArkUI';
import { PresentationStyle } from '../common/PresentationStyle';
import { writeDocumentText } from '../core/FileWrites';
import { common } from '@kit.AbilityKit';
import { BackupReview } from '../store/BackupPlan';
import { WebdavBackupList } from './WebdavBackupList';
import { BackupReviewSheet } from './BackupReviewSheet';
import { readBackupFile } from '../core/BackupFile';
import { deviceInfo } from '@kit.BasicServicesKit';
import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { VERSION_NAME } from 'BuildProfile';
import { ImmersiveTitleStyle } from '../common/ImmersiveTitleStyle';
import { BackupSyncService } from '../core/BackupSyncService';
// ToolsComponents.ets — FlClash Tools & Settings View with Phone & Tablet/2in1 Workspace Support

import { ImmersiveNavDestination, ImmersiveTitlePage } from './ImmersiveTitlePage';
import { AppAccessSettingsView } from './AppAccessSettingsView';
import { IpPurityCheckView } from './IpPurityCheckView';
import { LexiAppearancePicker } from './LexiAppearancePicker';
import { TunSettingsView } from './TunSettingsView';
import { VideoEditorView } from './VideoEditorView';
import { BackNavigationCoordinator, ImmersivePageTransition } from './ImmersiveBackButton';
import { ResponsiveLayout } from '../common/ResponsiveLayout';
import { Radius, TypeScale } from '../common/DesignTokens';
import {
  PAGE_DECOR_HEIGHT,
  WORKSPACE_MAX_WIDTH,
  WorkspaceLayout
} from '../common/WorkspaceLayout';
import {
  DnsQueriesMonitorPage,
  ExternalResourcesPage,
  LogsMonitorPage,
  RequestsMonitorPage,
  RulesMonitorPage
} from './MonitorComponents';
import { FlClashColorPalette, I18n, SeedPresetItem, ThemeManager } from '../common/ThemeManager';
import { CoreController } from '../core/CoreController';
import {
  ColorStyleKind,
  LexiMonitorTab,
  NavBarStyleKind,
  ThemeModeKind
} from '../core/CoreProtocol';
import { AppStateStore } from '../store/AppStateStore';

export type ToolsSubPageKind =
  'main'
    | 'ipPurity'
    | 'requests'
    | 'dns'
    | 'rules'
    | 'resources'
    | 'logs'
    | 'video'
    | 'language'
    | 'theme'
    | 'tun'
    | 'access'
    | 'backup'
    | 'advanced'
    | 'general'
    | 'disclaimer'
    | 'developer'
    | 'about';

interface ToolLink {
  target: ToolsSubPageKind | 'connections';
  icon: Resource;
  title: string;
  subtitle?: string;
  value?: string;
  valueAccent?: boolean;
  tone?: 'neutral' | 'accent' | 'ok';
  keywords: string;
}

interface ToolSection {
  title: string;
  links: ToolLink[];
}

@Component
struct LanguageOptionRowView {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop langCode: string = 'zh_CN';
  @Prop titleText: string = '';
  @Prop subtitleText: string = '';
  @Prop selected: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  onSelectLanguage: (langCode: string) => void = (_code: string): void => {};

  build() {
    Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
      Row({ space: 12 }) {
        Column({ space: 3 }) {
          Text(this.titleText).fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Medium)
            .fontColor(this.palette.onSurface)
          Text(this.subtitleText).fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        if (this.selected) {
          SymbolGlyph($r('sys.symbol.checkmark')).fontSize(19).fontWeight(FontWeight.Bold)
            .fontColor([this.palette.primaryText])
        }
      }.width('100%')
    }
    .width('100%').padding({ left: 16, right: 16, top: 14, bottom: 14 })
    .backgroundColor(Color.Transparent).hoverEffect(HoverEffect.Highlight)
    .accessibilityText(this.titleText + ' ' + this.subtitleText).accessibilitySelected(this.selected)
    .clickEffect(LexiMotion.press(this.reduceMotion, 'row'))
    .onClick((): void => { this.onSelectLanguage(this.langCode); })
  }
}

@Component
struct ToolsGroupedRowItem {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @StorageProp('lexiFontScale') fontScale: number = 1;
  @Prop iconRes: Resource = $r('sys.symbol.gearshape');
  @Prop iconTone: 'neutral' | 'accent' | 'ok' = 'neutral';
  @Prop titleText: string = '';
  @Prop subtitleText: string = '';
  @Prop valueText: string = '';
  @Prop valueAccent: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  onTapAction: () => void = (): void => {};

  private badgeBg(): string {
    if (this.iconTone === 'ok') { return this.palette.okContainer; }
    if (this.iconTone === 'accent') { return this.palette.primarySoft; }
    return this.palette.block;
  }

  private badgeInk(): string {
    if (this.iconTone === 'ok') { return this.palette.onOkContainer; }
    if (this.iconTone === 'accent') { return this.palette.primaryText; }
    return this.palette.onSurface;
  }

  build() {
    Row({ space: 12 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(this.iconRes)
          .fontSize(17)
          .fontColor([this.badgeInk()])
      }
      .width(34).height(34).borderRadius(Radius.S)
      .backgroundColor(this.badgeBg())

      Column({ space: 3 }) {
        Text(this.titleText)
          .fontSize(TypeScale.BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.onSurface)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.subtitleText.length > 0) {
          Text(this.subtitleText)
            .fontSize(TypeScale.CAPTION)
            .fontColor(this.palette.onSurfaceVariant)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        if (this.valueText.length > 0 && this.fontScale > 1.25) {
          Text(this.valueText)
            .fontSize(TypeScale.CAPTION)
            .fontWeight(this.valueAccent ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.valueAccent ? this.palette.ok : this.palette.onSurfaceVariant)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.valueText.length > 0 && this.fontScale <= 1.25) {
        Text(this.valueText)
          .fontSize(TypeScale.SUB)
          .fontWeight(this.valueAccent ? FontWeight.Medium : FontWeight.Normal)
          .fontFeature('"tnum" on')
          .fontColor(this.valueAccent ? this.palette.ok : this.palette.onSurfaceVariant)
          .constraintSize({ maxWidth: '38%' })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(13)
        .fontColor([this.palette.tertiaryInk])
    }
    .width('100%')
    .constraintSize({ minHeight: 54 })
    .padding({ left: 16, right: 16, top: 10, bottom: 10 })
    .alignItems(VerticalAlign.Center)
    .focusable(true).accessibilityGroup(true)
    .hoverEffect(HoverEffect.Highlight)
    .clickEffect(LexiMotion.press(this.reduceMotion, 'row'))
    .stateStyles({
      normal: { .backgroundColor(Color.Transparent) },
      pressed: { .backgroundColor(this.palette.block) }
    })
    .onClick((): void => {
      this.onTapAction();
    })
  }
}

@Component
struct ToolsSwitchSettingRow {
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @Prop titleText: string = '';
  @Prop descText: string = '';
  @Prop isOnVal: boolean = false;
  @Prop settingEnabled: boolean = true;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  onToggle: (val: boolean) => void = (_val: boolean): void => {};

  build() {
    Row({ space: 12 }) {
      Column({ space: 4 }) {
        Text(this.titleText)
          .fontSize(TypeScale.BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.onSurface)
        if (this.descText.length > 0) {
          Text(this.descText)
            .fontSize(TypeScale.SUB)
            .fontColor(this.palette.onSurfaceVariant)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Toggle({ type: ToggleType.Switch, isOn: this.isOnVal })
        .selectedColor(this.palette.primary)
        .systemMaterial(ImmersiveTitleStyle.controlMaterial(this.liquidGlassEnabled))
        .accessibilityText(this.titleText).accessibilityDescription(this.descText)
        .enabled(this.settingEnabled)
        .onChange((v: boolean): void => {
          if (v !== this.isOnVal) {
            this.onToggle(v);
          }
        })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
    .constraintSize({ minHeight: 56 })
    .alignItems(VerticalAlign.Center)
  }
}

@Component
export struct ToolsMainView {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop @Watch('onRevisionChange') revisionTick: number = 0;
  @StorageProp('lexiTopInset') titleTopInset: number = 0;
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  @StorageProp('lexiFontScale') fontScale: number = 1;
  @StorageProp('lexiTitleButtonWidth') titleButtonWidth: number = 0;
  @StorageProp('lexiDecorIntegrated') decorIntegrated: boolean = false;
  onOpenMonitorPage: (tab: LexiMonitorTab) => void = (_tab: LexiMonitorTab): void => {};

  @State @Watch('onSecondaryStateChange') subPage: ToolsSubPageKind = 'main';
  @State lastSettingsSubPage: ToolsSubPageKind = 'language';
  @State toolsSearchQuery: string = '';
  @State selectedLocaleLang: string = AppStateStore.getInstance().localeLang;
  @State selectedThemeMode: ThemeModeKind = AppStateStore.getInstance().themeMode;
  @State selectedSeedColorId: string = AppStateStore.getInstance().seedColorId;
  @State selectedColorStyle: ColorStyleKind = AppStateStore.getInstance().colorStyle;
  @State selectedPureBlack: boolean = AppStateStore.getInstance().pureBlack;
  @State selectedLiquidGlass: boolean = AppStateStore.getInstance().liquidGlass;
  @State selectedNavBarStyle: NavBarStyleKind = AppStateStore.getInstance().navBarStyle;
  @State portMixedInput: string = '7890';
  @State testUrlInput: string = AppStateStore.getInstance().testUrl;
  @State testUrlValid: boolean = true;
  @State webdavUrlInput: string = '';
  @State webdavUserInput: string = '';
  @State webdavPassInput: string = '';
  @State webdavDirInput: string = 'Yueying';
  @State webdavUseProxyToggle: boolean = false;
  @State backupPassphraseInput: string = '';
  @State backupBusy: boolean = false;
  @State backupStatusMsg: string = '';
  @State restoreOpen: boolean = false;
  private restoreReview: BackupReview | null = null;
  private backupRequest: number = 0;

  private toolsNavStack: NavPathStack = new NavPathStack();
  private store: AppStateStore = AppStateStore.getInstance();
  private core: CoreController = CoreController.getInstance();

  private showBackupFeedback(message: string): void {
    this.backupStatusMsg = message;
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 2400 });
    } catch (_err) {}
  }

  private reviewBackup(review: BackupReview, request: number): void {
    if (request !== this.backupRequest || this.subPage !== 'backup') {
      review.discard();
      return;
    }
    if (review.error || !review.report) {
      this.showBackupFeedback(review.error);
      return;
    }
    this.backupStatusMsg = '';
    this.restoreReview = review;
    this.restoreOpen = true;
  }

  private releaseReview(): void {
    this.restoreReview?.discard();
    this.restoreReview = null;
  }

  @Builder
  backupSheet() {
    BackupReviewSheet({
      palette: this.palette, english: this.selectedLocaleLang === 'en_US',
      review: this.restoreReview, connected: this.store.isRunning,
      onBusy: (busy: boolean): void => { this.backupBusy = busy; },
      onClose: (message: string): void => {
        this.restoreOpen = false;
        if (message) { this.showBackupFeedback(message); }
      }
    })
  }

  private commitWebdavInputs(): boolean {
    const saved: boolean = this.store.saveWebdavSettings(
      this.webdavUrlInput,
      this.webdavUserInput,
      this.webdavPassInput,
      this.webdavDirInput,
      this.webdavUseProxyToggle
    );
    if (!saved) { this.showBackupFeedback(this.store.lastOperationError); }
    return saved;
  }

  private async exportLocalBackupAsync(): Promise<void> {
    if (this.backupBusy) { return; }
    const isEn: boolean = this.selectedLocaleLang === 'en_US';
    this.backupBusy = true;
    try {
      const hostCtx: common.Context | undefined = this.getUIContext().getHostContext();
      if (hostCtx === undefined) {
        this.showBackupFeedback(isEn ? 'Unable to access file picker' : '无法获取文件选择器上下文');
        return;
      }
      const pass: string = this.backupPassphraseInput.trim();
      const content: string = await this.store.exportBackupContentAsync(pass);
      const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(hostCtx);
      const saveOpts: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      saveOpts.newFileNames = [BackupSyncService.buildBackupFileName(pass.length > 0)];
      saveOpts.fileSuffixChoices = pass.length > 0
        ? ['Yueying Encrypted Backup|.yybackup', 'JSON|.json']
        : ['Yueying Backup JSON|.json', 'Yueying Backup|.yybackup'];
      const uris: Array<string> = await docPicker.save(saveOpts);
      if (!uris || uris.length === 0) {
        return;
      }
      const outFile: fs.File = await fs.open(uris[0], fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try {
        await writeDocumentText(outFile.fd, content);
      } finally {
        await fs.close(outFile);
      }
      this.showBackupFeedback(isEn
        ? `Exported ${pass.length > 0 ? 'encrypted ' : ''}backup (${content.length} chars)`
        : `已导出${pass.length > 0 ? '加密' : '明文'}本地备份（${content.length} 字符）`);
    } catch (err) {
      const code: number = Number((err as Record<string, Object>)?.['code'] ?? 0);
      if (code === 13900001) { return; }
      this.showBackupFeedback(err instanceof Error ? err.message : String(err));
    } finally {
      this.backupBusy = false;
    }
  }

  private async importLocalBackupAsync(): Promise<void> {
    if (this.backupBusy) { return; }
    const isEn: boolean = this.selectedLocaleLang === 'en_US';
    const request: number = ++this.backupRequest;
    this.backupBusy = true;
    try {
      const hostCtx: common.Context | undefined = this.getUIContext().getHostContext();
      if (hostCtx === undefined) {
        this.showBackupFeedback(isEn ? 'Unable to access file picker' : '无法获取文件选择器上下文');
        return;
      }
      const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(hostCtx);
      const selectOpts: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
      selectOpts.maxSelectNumber = 1;
      selectOpts.fileSuffixFilters = ['Yueying Backup (.yybackup, .json)|.yybackup,.json'];
      const uris: Array<string> = await docPicker.select(selectOpts);
      if (!uris || uris.length === 0) {
        return;
      }
      const rawText: string = await readBackupFile(uris[0], isEn);
      this.reviewBackup(await this.store.previewBackupAsync(rawText, this.backupPassphraseInput), request);
    } catch (err) {
      const code: number = Number((err as Record<string, Object>)?.['code'] ?? 0);
      if (code === 13900001) { return; }
      this.showBackupFeedback(err instanceof Error ? err.message : String(err));
    } finally {
      this.backupBusy = false;
    }
  }

  private async testWebdavAsync(): Promise<void> {
    if (this.backupBusy) { return; }
    const isEn: boolean = this.selectedLocaleLang === 'en_US';
    if (!this.commitWebdavInputs()) { return; }
    this.backupBusy = true;
    try {
      const err: string = await this.store.testWebdavConnectionAsync();
      this.showBackupFeedback(err.length === 0
        ? (isEn ? `WebDAV connected (${this.store.webdavBackups.length} backups found)` : `WebDAV 连接成功（发现 ${this.store.webdavBackups.length} 份云端备份）`)
        : err);
    } finally {
      this.backupBusy = false;
    }
  }

  private async uploadWebdavAsync(): Promise<void> {
    if (this.backupBusy) { return; }
    const isEn: boolean = this.selectedLocaleLang === 'en_US';
    if (!this.commitWebdavInputs()) { return; }
    this.backupBusy = true;
    try {
      const err: string = await this.store.uploadBackupToWebdavAsync(this.backupPassphraseInput);
      this.showBackupFeedback(err.length === 0
        ? (isEn ? 'Uploaded backup to WebDAV' : '已上传最新配置备份至 WebDAV')
        : err);
    } finally {
      this.backupBusy = false;
    }
  }

  private async refreshWebdavListAsync(): Promise<void> {
    if (this.backupBusy) { return; }
    const isEn: boolean = this.selectedLocaleLang === 'en_US';
    if (!this.commitWebdavInputs()) { return; }
    this.backupBusy = true;
    try {
      const list: string[] = await this.store.listWebdavBackupsAsync();
      this.showBackupFeedback(isEn
        ? `Found ${list.length} cloud backup(s)`
        : `已刷新云端列表：共 ${list.length} 份备份`);
    } catch (err) {
      this.showBackupFeedback(err instanceof Error ? err.message : String(err));
    } finally {
      this.backupBusy = false;
    }
  }

  private async restoreWebdavFileAsync(fileName: string): Promise<void> {
    if (this.backupBusy) { return; }
    if (!this.commitWebdavInputs()) { return; }
    if (!this.store.webdavBackups.includes(fileName)) {
      this.showBackupFeedback(this.selectedLocaleLang === 'en_US' ? 'Refresh the list for this account.' :
        '账户或目录已变化，请重新获取云端列表。');
      return;
    }
    this.backupBusy = true;
    const request: number = ++this.backupRequest;
    try {
      this.reviewBackup(await this.store.previewBackupFromWebdavAsync(fileName, this.backupPassphraseInput), request);
    } finally {
      this.backupBusy = false;
    }
  }

  onRevisionChange(): void {
    this.selectedLocaleLang = this.store.localeLang;
    this.selectedThemeMode = this.store.themeMode;
    this.selectedSeedColorId = this.store.seedColorId;
    this.selectedColorStyle = this.store.colorStyle;
    this.selectedPureBlack = this.store.pureBlack;
    this.selectedLiquidGlass = this.store.liquidGlass;
    this.selectedNavBarStyle = this.store.navBarStyle;
  }

  private syncSecondaryDockState(): void {
    AppStorage.setOrCreate<boolean>('lexiToolsSecondary', this.subPage !== 'main');
  }

  onSecondaryStateChange(): void {
    this.syncSecondaryDockState();
    if (this.subPage !== 'main') {
      ImmersivePageTransition.push(this.toolsNavStack, this.subPage);
    } else {
      ImmersivePageTransition.clear(this.toolsNavStack);
    }
  }

  private navigateBackSubPage(): boolean {
    if (ImmersivePageTransition.pop(this.toolsNavStack)) {
      const remaining: string[] = this.toolsNavStack.getAllPathName();
      this.subPage = remaining.length > 0
        ? remaining[remaining.length - 1] as ToolsSubPageKind
        : 'main';
      return true;
    }
    if (this.subPage !== 'main') {
      this.subPage = 'main';
      return true;
    }
    return false;
  }

  aboutToAppear(): void {
    this.syncSecondaryDockState();
    BackNavigationCoordinator.register('tools', (): boolean => {
      return this.navigateBackSubPage();
    });
  }

  aboutToDisappear(): void {
    this.backupRequest++;
    this.releaseReview();
    BackNavigationCoordinator.unregister('tools');
    AppStorage.setOrCreate<boolean>('lexiToolsSecondary', false);
  }

  private openSubPage(target: ToolsSubPageKind): void {
    if (
      target !== 'main' &&
        target !== 'ipPurity' &&
        target !== 'requests' &&
        target !== 'dns' &&
        target !== 'rules' &&
        target !== 'resources' &&
        target !== 'logs' &&
        target !== 'video'
    ) {
      this.lastSettingsSubPage = target;
    }
    this.subPage = target;
  }

  private resolveSettingsKey(pageKey: ToolsSubPageKind): ToolsSubPageKind {
    if (
      pageKey === 'main' ||
        pageKey === 'ipPurity' ||
        pageKey === 'requests' ||
        pageKey === 'dns' ||
        pageKey === 'rules' ||
        pageKey === 'resources' ||
        pageKey === 'logs' ||
        pageKey === 'video'
    ) {
      return this.lastSettingsSubPage;
    }
    return pageKey;
  }

  private getSubPageTitle(pageKey: ToolsSubPageKind): string {
    const key: ToolsSubPageKind = this.resolveSettingsKey(pageKey);
    const lang: string = this.selectedLocaleLang;
    if (key === 'language') return I18n.t('language', lang);
    if (key === 'theme') return I18n.t('theme', lang);
    if (key === 'tun') return lang === 'en_US' ? 'TUN Settings' : 'TUN 设置';
    if (key === 'access') return I18n.t('accessControl', lang);
    if (key === 'backup') return I18n.t('backupRestore', lang);
    if (key === 'advanced') return I18n.t('advancedConfig', lang);
    if (key === 'general') return I18n.t('general', lang);
    if (key === 'disclaimer') return I18n.t('disclaimer', lang);
    if (key === 'developer') return I18n.t('developerMode', lang);
    if (key === 'about') return I18n.t('about', lang);
    return I18n.t('tools', lang);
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

  private subPageStartOffset(): number {
    return PAGE_DECOR_HEIGHT + this.effectiveTopInset();
  }

  private subPageMaxWidth(): number {
    return ResponsiveLayout.readingMaxWidth(this.windowWidthVp);
  }

  private openBackupSettings(): void {
    this.backupRequest++;
    this.webdavUrlInput = this.store.webdavUrl;
    this.webdavUserInput = this.store.webdavUser;
    this.webdavPassInput = this.store.webdavPassword;
    this.webdavDirInput = this.store.webdavRemoteDir;
    this.webdavUseProxyToggle = this.store.webdavUseProxy;
    this.backupStatusMsg = '';
    this.openSubPage('backup');
  }

  private openWorkspaceDiagnostic(target: 'ipPurity' | 'connections' | 'requests' | 'dns' | 'rules' | 'logs'): void {
    if (this.useWorkspace()) {
      AppStorage.setOrCreate<string>('lexiOpenWorkspaceShortcut', `${target}@${Date.now()}`);
      return;
    }
    if (target === 'connections') {
      this.onOpenMonitorPage('connections');
      return;
    }
    this.subPage = target;
  }

  private themeModeLabel(): string {
    const isEn: boolean = this.selectedLocaleLang === 'en_US';
    if (this.selectedThemeMode === 'dark') { return isEn ? 'Dark' : '深色'; }
    if (this.selectedThemeMode === 'light') { return isEn ? 'Light' : '浅色'; }
    return isEn ? 'System' : '跟随系统';
  }

  private toolIconTone(target: ToolsSubPageKind | 'connections'): 'neutral' | 'accent' | 'ok' {
    if (target === 'tun' && this.revisionTick >= 0 && this.store.vpnEnabled) {
      return 'ok';
    }
    if (target === 'ipPurity' || target === 'theme') {
      return 'accent';
    }
    return 'neutral';
  }

  private tileBadgeBg(tone: 'neutral' | 'accent' | 'ok'): string {
    if (tone === 'ok') { return this.palette.okContainer; }
    if (tone === 'accent') { return this.palette.primarySoft; }
    return this.palette.block;
  }

  private tileBadgeInk(tone: 'neutral' | 'accent' | 'ok'): string {
    if (tone === 'ok') { return this.palette.onOkContainer; }
    if (tone === 'accent') { return this.palette.primaryText; }
    return this.palette.onSurface;
  }

  @Builder
  insetDivider(leftInset: number = 62) {
    Row() {
      Divider().color(this.palette.divider).strokeWidth(0.5)
    }.width('100%').padding({ left: leftInset, right: 0 })
  }

  @Builder
  workspaceToolTile(
    iconRes: Resource,
    titleText: string,
    subtitleText: string,
    onTapAction: () => void,
    tone: 'neutral' | 'accent' | 'ok' = 'neutral'
  ) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 12 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph(iconRes)
            .fontSize(17)
            .fontColor([this.tileBadgeInk(tone)])
        }
        .width(34)
        .height(34)
        .borderRadius(Radius.S)
        .backgroundColor(this.tileBadgeBg(tone))

        Column({ space: 3 }) {
          Text(titleText)
            .fontSize(TypeScale.BODY)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.onSurface)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(subtitleText)
            .fontSize(TypeScale.CAPTION)
            .fontColor(this.palette.onSurfaceVariant)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(13)
          .fontColor([this.palette.tertiaryInk])
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 12, bottom: 12 })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding(0)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
    .backgroundColor(this.palette.card)
    .hoverEffect(HoverEffect.Highlight)
    .clickEffect(LexiMotion.press(this.reduceMotion, 'row'))
    .onClick((): void => {
      onTapAction();
    })
  }

  @Builder
  workspaceAppearanceCard() {
    Column({ space: 14 }) {
      Row({ space: 10 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.paintbrush'))
            .fontSize(16)
            .fontColor([this.tileBadgeInk('accent')])
        }
        .width(34)
        .height(34)
        .borderRadius(Radius.S)
        .backgroundColor(this.tileBadgeBg('accent'))

        Text(I18n.t('theme', this.selectedLocaleLang))
          .fontSize(TypeScale.HEADLINE)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
        Blank()
        Text(this.themeModeLabel())
          .fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.onSurfaceVariant)
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(13)
          .fontColor([this.palette.tertiaryInk])
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .clickEffect(LexiMotion.press(this.reduceMotion, 'row'))
      .onClick((): void => {
        this.openSubPage('theme');
      })

      LexiAppearancePicker({
        themeMode: this.selectedThemeMode,
        expanded: true,
        compact: !this.useWorkspace(),
        localeLang: this.selectedLocaleLang,
        palette: this.palette,
        onSelect: (mode: ThemeModeKind): void => {
          this.selectedThemeMode = mode;
          this.store.themeMode = mode;
          this.store.notify();
        }
      })

      Row({ space: this.useWorkspace() ? 10 : 8 }) {
        Text(this.selectedLocaleLang === 'en_US' ? 'Accent' : '主题色')
          .fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.onSurfaceVariant)
        ForEach(
          ThemeManager.SEED_PRESETS,
          (preset: SeedPresetItem) => {
            Stack({ alignContent: Alignment.Center }) {
              Circle({ width: this.useWorkspace() ? 24 : 22, height: this.useWorkspace() ? 24 : 22 })
                .fill(this.palette.isDark ? preset.darkHex : preset.lightHex)
              if (this.selectedSeedColorId === preset.id) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(11)
                  .fontColor(['#FFFFFF'])
              }
            }
            .width(this.useWorkspace() ? 30 : 28)
            .height(this.useWorkspace() ? 30 : 28)
            .borderRadius(this.useWorkspace() ? 15 : 14)
            .border({
              width: this.selectedSeedColorId === preset.id ? 2 : 0,
              color: this.palette.onSurface
            })
            .hoverEffect(HoverEffect.Scale)
            .accessibilityText(this.selectedLocaleLang === 'en_US' ? preset.nameEn : preset.nameZh)
            .animation(LexiMotion.selection(this.reduceMotion))
            .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
            .onClick((): void => {
              this.selectedSeedColorId = preset.id;
              this.store.seedColorId = preset.id;
              this.store.notify();
              this.store.syncWidgetSnapshot(true);
            })
          },
          (preset: SeedPresetItem): string => preset.id
        )
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding(this.useWorkspace() ? 22 : 18)
    .backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
  }

  @Builder
  workspaceBackupCard() {
    Column({ space: 14 }) {
      Row({ space: 10 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.icloud'))
            .fontSize(16)
            .fontColor([this.tileBadgeInk('accent')])
        }
        .width(34)
        .height(34)
        .borderRadius(Radius.S)
        .backgroundColor(this.tileBadgeBg('accent'))

        Text(I18n.t('backupRestore', this.selectedLocaleLang))
          .fontSize(TypeScale.HEADLINE)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
        Blank()
        Text(this.revisionTick >= 0 && this.store.webdavConnected
          ? (this.selectedLocaleLang === 'en_US' ? 'WebDAV Connected' : 'WebDAV 已连接')
          : (this.selectedLocaleLang === 'en_US' ? 'Local & WebDAV' : '本地与云端'))
          .fontSize(TypeScale.CAPTION)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.revisionTick >= 0 && this.store.webdavConnected
            ? this.palette.onOkContainer : this.palette.primaryText)
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(Radius.M)
          .backgroundColor(this.revisionTick >= 0 && this.store.webdavConnected
            ? this.palette.okContainer : this.palette.primarySoft)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(this.selectedLocaleLang === 'en_US'
        ? 'Back up profiles, override rules, app routing lists, TUN/DNS settings, and themes locally (plain JSON or AES-256-GCM) or sync via WebDAV.'
        : '完整备份订阅配置、覆写规则、分应用名单、TUN/DNS 策略与主题偏好，支持本地加密导出与 WebDAV 跨设备同步。')
        .fontSize(TypeScale.SUB)
        .lineHeight(20)
        .fontColor(this.palette.onSurfaceVariant)
        .width('100%')

      Row({ space: 10 }) {
        Button(this.selectedLocaleLang === 'en_US' ? 'Local Backup' : '本地备份与恢复')
          .layoutWeight(1)
          .height(42)
          .fontSize(TypeScale.SUB)
          .fontWeight(FontWeight.Medium)
          .backgroundColor(this.palette.primary)
          .fontColor(this.palette.onPrimary)
          .borderRadius(Radius.L)
          .hoverEffect(HoverEffect.Highlight)
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => {
            this.openBackupSettings();
          })

        Button(this.selectedLocaleLang === 'en_US' ? 'WebDAV Sync' : 'WebDAV 云同步')
          .layoutWeight(1)
          .height(42)
          .fontSize(TypeScale.SUB)
          .fontWeight(FontWeight.Medium)
          .backgroundColor(this.palette.block)
          .fontColor(this.palette.onSurface)
          .borderRadius(Radius.L)
          .hoverEffect(HoverEffect.Highlight)
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => {
            this.openBackupSettings();
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding(20)
    .backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
  }

  @Builder
  workspaceKeyboardHintsCard() {
    Column({ space: 14 }) {
      Text(this.selectedLocaleLang === 'en_US' ? 'Keyboard Shortcuts' : '键盘快捷键')
        .fontSize(TypeScale.HEADLINE)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette.onSurface)
        .width('100%')

      ForEach(
        [
          this.selectedLocaleLang === 'en_US' ? 'Switch Dashboard, Proxies, Profiles, Tools' : '切换仪表盘、代理、配置、工具',
          this.selectedLocaleLang === 'en_US' ? 'Focus search box' : '聚焦当前搜索框',
          this.selectedLocaleLang === 'en_US' ? 'Test active proxy group delay' : '当前策略组一键测速'
        ],
        (label: string, idx: number) => {
          Row({ space: 10 }) {
            Text(label)
              .fontSize(TypeScale.SUB)
              .layoutWeight(1)
              .fontColor(this.palette.onSurfaceVariant)
            Text(idx === 0 ? 'Ctrl + 1 – 4' : idx === 1 ? 'Ctrl + K' : 'Ctrl + T')
              .fontSize(TypeScale.CAPTION)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.onSurface)
              .backgroundColor(this.palette.block)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Radius.S)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        },
        (label: string): string => label
      )
    }
    .width('100%')
    .padding(22)
    .backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
  }

  @Builder
  mainToolsHeader() {
    if (this.useWorkspace()) {
      Row({ space: 10 }) {
        Column({ space: 4 }) {
          Text(this.selectedLocaleLang === 'en_US' ? 'Tools & Settings' : '工具与设置')
            .fontSize(TypeScale.PAGE)
            .fontWeight(FontWeight.Bold)
            .letterSpacing(TypeScale.TRACKING_DISPLAY)
            .fontColor(this.palette.onSurface)
            .maxLines(1)
          Text(this.selectedLocaleLang === 'en_US'
            ? 'Diagnostics, routing, TUN, backup and appearance'
            : '网络诊断、分流规则、TUN 与外观偏好')
            .fontSize(TypeScale.SUB)
            .fontColor(this.palette.onSurfaceVariant)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Row() {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(16)
            .fontColor([this.palette.onSurfaceVariant])
            .margin({ left: 14, right: 8 })
          TextInput({
            placeholder: this.selectedLocaleLang === 'en_US' ? 'Search tools & settings…' : '搜索工具与设置项…',
            text: this.toolsSearchQuery
          })
            .id('workspace-search-tools')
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
              this.toolsSearchQuery = val;
            })
        }
        .width(WorkspaceLayout.searchWidth(this.bodyWidth(), this.titleButtonWidth))
        .height(40)
        .borderRadius(20)
        .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.selectedLiquidGlass, false))
        .systemMaterial(ImmersiveTitleStyle.searchMaterial(this.palette, this.selectedLiquidGlass))

        Button(I18n.t('backupRestore', this.selectedLocaleLang), {
          type: ButtonType.Normal,
          buttonStyle: ButtonStyleMode.TEXTUAL
        })
          .id('workspace-primary-action-3')
          .height(40)
          .padding({ left: 16, right: 16 })
          .fontSize(TypeScale.SUB)
          .fontWeight(FontWeight.Medium)
          .borderRadius(20)
          .fontColor(ImmersiveTitleStyle.foreground(this.palette, this.selectedLiquidGlass, true))
          .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.selectedLiquidGlass, true))
          .systemMaterial(ImmersiveTitleStyle.material(
            this.palette, this.selectedLiquidGlass, true, this.reduceMotion
          ))
          .hoverEffect(HoverEffect.Highlight)
          .clickEffect(ImmersiveTitleStyle.pressEffect(this.selectedLiquidGlass, this.reduceMotion))
          .onClick((): void => {
            this.openBackupSettings();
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
      Row() {
        Row({ space: 10 }) {
          Text(I18n.t('tools', this.selectedLocaleLang))
            .fontSize(TypeScale.PAGE).maxFontScale(1.35).maxLines(1)
            .fontWeight(FontWeight.Bold)
            .letterSpacing(TypeScale.TRACKING_DISPLAY)
            .fontColor(this.palette.onSurface)
            .layoutWeight(1)
        }
        .width('100%')
        .constraintSize({ maxWidth: ResponsiveLayout.readingMaxWidth(this.windowWidthVp) })
        .padding({
          left: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
          right: ResponsiveLayout.horizontalPadding(this.windowWidthVp)
        })
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
    }
  }

  @Builder
  subPageHeader(pageKey: ToolsSubPageKind) {
    DetailTitleBar({
      palette: this.palette, immersive: this.selectedLiquidGlass,
      english: this.selectedLocaleLang === 'en_US',
      titleText: this.getSubPageTitle(pageKey),
      onBack: (): void => { this.navigateBackSubPage(); }
    })
  }

  private useToolColumns(): boolean {
    return this.useWorkspace() && this.bodyWidth() >= 760 * Math.max(1, this.fontScale) &&
      this.toolsSearchQuery.trim().length === 0;
  }

  private compactSections(): ToolSection[] {
    const en: boolean = this.selectedLocaleLang === 'en_US';
    const tunOn: boolean = this.revisionTick >= 0 && this.store.vpnEnabled;
    const sections: ToolSection[] = [
      { title: en ? 'Network Diagnostics' : '网络诊断', links: [
        { target: 'ipPurity', icon: $r('sys.symbol.shield_checkered'), title: en ? 'IP Purity Check' : 'IP 纯净度检测',
          subtitle: en ? 'Risk, streaming and DNS leaks' : '风险评分、流媒体与 DNS 泄漏',
          tone: 'accent',
          keywords: 'ip purity quality risk streaming ai fraud score native broadcast chatgpt netflix dns leak dnsbl 原生 广播 解锁 黑名单 邮局' },
        { target: 'requests', icon: $r('sys.symbol.arrow_left_arrow_right'), title: I18n.t('recentRequests', this.selectedLocaleLang),
          keywords: 'requests traffic 最近请求 流量' },
        { target: 'dns', icon: $r('sys.symbol.globe_badge_heart'), title: I18n.t('dnsQueries', this.selectedLocaleLang),
          keywords: 'dns queries resolve 域名解析 查询' },
        { target: 'rules', icon: $r('sys.symbol.doc_text'), title: en ? 'Rules & Matcher' : '规则与匹配测试',
          keywords: 'rules matcher routing 规则 分流 域名 匹配' },
        { target: 'logs', icon: $r('sys.symbol.doc_plaintext'), title: I18n.t('logs', this.selectedLocaleLang),
          keywords: 'logs diagnostics export 日志 导出诊断' }
      ] },
      { title: en ? 'Routing' : '网络与分流', links: [
        { target: 'tun', icon: $r('sys.symbol.shield_checkered'), title: this.getSubPageTitle('tun'),
          value: tunOn ? (en ? 'Active' : '已开启') : (en ? 'Off' : '未开启'),
          valueAccent: tunOn,
          tone: tunOn ? 'ok' : 'neutral',
          keywords: 'tun vpn stack mtu 虚拟网卡 协议栈' },
        { target: 'access', icon: $r('sys.symbol.checkmark_shield'), title: this.getSubPageTitle('access'),
          keywords: 'access control app routing allowlist bypass 分应用代理 黑白名单' },
        { target: 'resources', icon: $r('sys.symbol.folder'), title: I18n.t('resources', this.selectedLocaleLang),
          keywords: 'external resources geodata geoip geosite 外部资源' },
        { target: 'advanced', icon: $r('sys.symbol.slider_horizontal_2'), title: this.getSubPageTitle('advanced'),
          keywords: 'advanced config port ipv6 webrtc sniffer 进阶 网络配置 端口 嗅探' }
      ] },
      { title: I18n.t('settings', this.selectedLocaleLang), links: [
        { target: 'theme', icon: $r('sys.symbol.paintbrush'), title: this.getSubPageTitle('theme'),
          value: this.themeModeLabel(), tone: 'accent',
          keywords: 'theme appearance dark light color glass 主题与外观 深色 浅色 配色 导航栏 液态玻璃' },
        { target: 'language', icon: $r('sys.symbol.globe_badge_heart'), title: this.getSubPageTitle('language'),
          value: en ? 'English' : '简体中文', keywords: 'language 中文 英文' },
        { target: 'general', icon: $r('sys.symbol.gearshape'), title: this.getSubPageTitle('general'),
          keywords: 'general auto run test url tcp 常规设置 自动运行 测速链接' },
        { target: 'backup', icon: $r('sys.symbol.icloud'), title: this.getSubPageTitle('backup'),
          keywords: 'backup restore webdav sync 备份与恢复 加密 同步' }
      ] },
      { title: I18n.t('other', this.selectedLocaleLang), links: [
        { target: 'video', icon: $r('sys.symbol.play_circle'), title: en ? 'Video Trimmer' : '视频剪辑',
          keywords: 'video editor clip mp4 视频剪辑 裁剪 导出' },
        { target: 'disclaimer', icon: $r('sys.symbol.doc_text'), title: this.getSubPageTitle('disclaimer'),
          keywords: 'disclaimer privacy gpl 免责声明 隐私 开源' },
        { target: 'about', icon: $r('sys.symbol.info_circle'), title: this.getSubPageTitle('about'), value: VERSION_NAME,
          keywords: 'about yueying lexiclash version 关于 跃萤 版本' }
      ] }
    ];
    if (this.useWorkspace()) {
      const live: ToolLink = {
        target: 'connections', icon: $r('sys.symbol.link'), title: I18n.t('liveConnections', this.selectedLocaleLang),
        keywords: 'live connections sockets 实时连接 活动会话'
      };
      sections[0].links.splice(1, 0, live);
    }
    const q: string = this.toolsSearchQuery.trim().toLowerCase();
    if (!q) { return sections; }
    for (const section of sections) {
      section.links = section.links.filter((link: ToolLink): boolean =>
        [section.title, link.title, link.subtitle ?? '', link.value ?? '', link.keywords].join(' ').toLowerCase().includes(q));
    }
    return sections.filter((section: ToolSection): boolean => section.links.length > 0);
  }

  private openTool(target: ToolsSubPageKind | 'connections'): void {
    if (target === 'connections' || (this.useWorkspace() &&
      (target === 'ipPurity' || target === 'requests' || target === 'dns' || target === 'rules' || target === 'logs'))) {
      this.openWorkspaceDiagnostic(target);
      return;
    }
    if (target === 'backup') { this.openBackupSettings(); return; }
    if (target === 'advanced') { this.portMixedInput = String(this.store.mixedPort); }
    if (target === 'general') {
      this.testUrlInput = this.store.testUrl;
      this.testUrlValid = true;
    }
    this.openSubPage(target);
  }

  @Builder
  compactTools() {
    if (!this.useWorkspace()) {
      Search({ value: this.toolsSearchQuery,
        placeholder: this.selectedLocaleLang === 'en_US' ? 'Search tools and settings' : '搜索工具与设置' })
        .id('tools-search').enableKeyboardOnFocus(false)
        .height(42).width('100%').margin(0).borderRadius(21)
        .backgroundColor(this.palette.isDark ? this.palette.block : this.palette.inset)
        .fontColor(this.palette.onSurface)
        .textFont({ size: TypeScale.BODY }).placeholderFont({ size: TypeScale.BODY })
        .placeholderColor(this.palette.onSurfaceVariant)
        .searchIcon({ color: this.palette.onSurfaceVariant })
        .onChange((q: string): void => { this.toolsSearchQuery = q; })
    }
    ForEach(this.compactSections(), (section: ToolSection) => {
      Column({ space: 7 }) {
        Text(section.title).fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
          .fontColor(this.palette.onSurfaceVariant).padding({ left: 16 })
        Column() {
          ForEach(section.links, (link: ToolLink, index: number) => {
            if (index > 0) {
              this.insetDivider(62)
            }
            ToolsGroupedRowItem({
              iconRes: link.icon, iconTone: link.tone ?? 'neutral',
              titleText: link.title, subtitleText: link.subtitle ?? '',
              valueText: link.value ?? '', valueAccent: link.valueAccent ?? false,
              palette: this.palette,
              onTapAction: (): void => { this.openTool(link.target); }
            })
          }, (link: ToolLink, index: number): string =>
            link.target + index + link.title + (link.subtitle ?? '') + (link.value ?? '') + (link.tone ?? ''))
        }
        .width('100%').backgroundColor(this.palette.card)
        .border({ width: 0.5, color: this.palette.cardBorder })
        .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp)).clip(true)
      }
      .width('100%').alignItems(HorizontalAlign.Start)
    }, (section: ToolSection): string =>
      section.title + section.links.map((link: ToolLink): string =>
        link.target + (link.value ?? '') + (link.tone ?? '')).join(','))
    if (this.toolsSearchQuery.trim().length > 0 && this.compactSections().length === 0) {
      Column({ space: 12 }) {
        Text(this.selectedLocaleLang === 'en_US' ? 'No matching tools' : '未找到相关工具')
          .fontSize(TypeScale.HEADLINE).fontColor(this.palette.onSurface)
        Button(this.selectedLocaleLang === 'en_US' ? 'Clear Search' : '清除搜索')
          .constraintSize({ minHeight: 44 }).fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => { this.toolsSearchQuery = ''; })
      }.width('100%').padding(24)
    }
  }

  @Builder
  workspaceHeading(label: string) {
    Text(label).fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
      .fontColor(this.palette.onSurfaceVariant).width('100%').padding({ left: 16 })
  }

  @Builder
  mainToolsBody() {
    Column({ space: 12 }) {
      Scroll() {
        Column({ space: this.useToolColumns() ? 18 : 16 }) {
          if (this.useToolColumns()) {
            Row({ space: 20 }) {
              Column({ space: 16 }) {
                this.workspaceHeading(this.selectedLocaleLang === 'en_US' ? 'Appearance & Settings' : '外观与设置')
                this.workspaceAppearanceCard()

                Column() {
                  ToolsGroupedRowItem({
                    iconRes: $r('sys.symbol.shield_checkered'),
                    iconTone: this.toolIconTone('tun'),
                    titleText: this.selectedLocaleLang === 'en_US' ? 'TUN Settings' : 'TUN 设置',
                    valueText: (this.revisionTick >= 0 && this.store.vpnEnabled)
                      ? (this.selectedLocaleLang === 'en_US' ? 'Active' : '已开启')
                      : (this.selectedLocaleLang === 'en_US' ? 'Off' : '未开启'),
                    valueAccent: this.revisionTick >= 0 && this.store.vpnEnabled,
                    palette: this.palette,
                    onTapAction: (): void => { this.openSubPage('tun'); }
                  })
                  this.insetDivider(62)
                  ToolsGroupedRowItem({
                    iconRes: $r('sys.symbol.checkmark_shield'),
                    iconTone: 'neutral',
                    titleText: I18n.t('accessControl', this.selectedLocaleLang),
                    subtitleText: this.selectedLocaleLang === 'en_US' ? 'Per-app allowlist / bypass' : '按应用包名控制直连或代理',
                    palette: this.palette,
                    onTapAction: (): void => { this.openSubPage('access'); }
                  })
                  this.insetDivider(62)
                  ToolsGroupedRowItem({
                    iconRes: $r('sys.symbol.slider_horizontal_2'),
                    iconTone: 'neutral',
                    titleText: I18n.t('advancedConfig', this.selectedLocaleLang),
                    valueText: `${this.store.mixedPort}`,
                    palette: this.palette,
                    onTapAction: (): void => {
                      this.portMixedInput = `${this.store.mixedPort}`;
                      this.openSubPage('advanced');
                    }
                  })
                  this.insetDivider(62)
                  ToolsGroupedRowItem({
                    iconRes: $r('sys.symbol.gearshape'),
                    iconTone: 'neutral',
                    titleText: I18n.t('general', this.selectedLocaleLang),
                    subtitleText: this.selectedLocaleLang === 'en_US' ? 'Startup, delay URL and TCP options' : '启动行为、测速链接与并发',
                    palette: this.palette,
                    onTapAction: (): void => {
                      this.testUrlInput = this.store.testUrl;
                      this.testUrlValid = true;
                      this.openSubPage('general');
                    }
                  })
                  this.insetDivider(62)
                  ToolsGroupedRowItem({
                    iconRes: $r('sys.symbol.globe_badge_heart'),
                    iconTone: 'neutral',
                    titleText: I18n.t('language', this.selectedLocaleLang),
                    valueText: this.selectedLocaleLang === 'en_US' ? 'English' : '简体中文',
                    palette: this.palette,
                    onTapAction: (): void => { this.openSubPage('language'); }
                  })
                }
                .width('100%')
                .backgroundColor(this.palette.card)
                .border({ width: 0.5, color: this.palette.cardBorder })
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .clip(true)

                this.workspaceKeyboardHintsCard()
              }
              .layoutWeight(1)

              // Preserve full tool names in narrow workspaces and at larger text sizes.
              Column({ space: 16 }) {
                this.workspaceHeading(this.selectedLocaleLang === 'en_US' ? 'Diagnostics & Utilities' : '网络诊断与工具')
                Column({ space: 12 }) {
                  this.workspaceToolTile(
                    $r('sys.symbol.shield_checkered'),
                    this.selectedLocaleLang === 'en_US' ? 'IP Purity Check' : 'IP 纯净度检测',
                    this.selectedLocaleLang === 'en_US'
                      ? 'Fraud risk · Native IP · AI/Media unlocks · DNS leak & DNSBL'
                      : '欺诈风险 · 原生/广播鉴定 · 流媒体/AI 解锁 · DNS 泄漏与黑名单',
                    (): void => { this.openWorkspaceDiagnostic('ipPurity'); },
                    'accent'
                  )

                  Grid() {
                    GridItem() {
                      this.workspaceToolTile(
                        $r('sys.symbol.link'),
                        I18n.t('liveConnections', this.selectedLocaleLang),
                        `${this.store.liveConnections.length} ${this.selectedLocaleLang === 'en_US' ? 'active' : '条活动连接'}`,
                        (): void => { this.openWorkspaceDiagnostic('connections'); }
                      )
                    }
                    GridItem() {
                      this.workspaceToolTile(
                        $r('sys.symbol.arrow_left_arrow_right'),
                        this.selectedLocaleLang === 'en_US' ? 'Requests' : '最近请求',
                        this.selectedLocaleLang === 'en_US' ? 'Inspect recent routing' : '查看请求记录与出站路径',
                        (): void => { this.openWorkspaceDiagnostic('requests'); }
                      )
                    }
                    GridItem() {
                      this.workspaceToolTile(
                        $r('sys.symbol.globe_badge_heart'),
                        I18n.t('dnsQueries', this.selectedLocaleLang),
                        this.selectedLocaleLang === 'en_US' ? 'System & core lookup' : '系统与内核解析诊断',
                        (): void => { this.openWorkspaceDiagnostic('dns'); }
                      )
                    }
                    GridItem() {
                      this.workspaceToolTile(
                        $r('sys.symbol.doc_text'),
                        this.selectedLocaleLang === 'en_US' ? 'Rules' : '规则测试',
                        this.selectedLocaleLang === 'en_US' ? 'Test domain hits' : '规则总览与匹配',
                        (): void => { this.openWorkspaceDiagnostic('rules'); }
                      )
                    }
                    GridItem() {
                      this.workspaceToolTile(
                        $r('sys.symbol.folder'),
                        I18n.t('resources', this.selectedLocaleLang),
                        this.selectedLocaleLang === 'en_US' ? 'GeoData & providers' : 'GeoData 与规则集',
                        (): void => { this.subPage = 'resources'; }
                      )
                    }
                    GridItem() {
                      this.workspaceToolTile(
                        $r('sys.symbol.doc_plaintext'),
                        I18n.t('logs', this.selectedLocaleLang),
                        this.selectedLocaleLang === 'en_US' ? 'Core events & report' : '事件过滤与诊断包',
                        (): void => { this.openWorkspaceDiagnostic('logs'); }
                      )
                    }
                  }
                  .width('100%').columnsGap(12).rowsGap(12)
                  .columnsTemplate(this.bodyWidth() >= 1040 * Math.max(1, this.fontScale) ? '1fr 1fr' : '1fr')

                  this.workspaceToolTile(
                    $r('sys.symbol.play_circle'),
                    this.selectedLocaleLang === 'en_US' ? 'Video Trimmer' : '视频剪辑',
                    this.selectedLocaleLang === 'en_US' ? 'Trim clip · Export MP4' : '裁剪精彩片段 · MP4 导出',
                    (): void => { this.subPage = 'video'; }
                  )
                }
                .width('100%')

                this.workspaceBackupCard()

                Text(this.selectedLocaleLang === 'en_US' ? 'Privacy & About' : '隐私与关于')
                  .fontSize(TypeScale.TITLE)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.palette.onSurface)
                  .width('100%')
                  .padding({ left: 4, top: 4 })

                Column() {
                  ToolsGroupedRowItem({
                    iconRes: $r('sys.symbol.doc_text'),
                    iconTone: 'neutral',
                    titleText: I18n.t('disclaimer', this.selectedLocaleLang),
                    subtitleText: this.selectedLocaleLang === 'en_US' ? 'Local data & GPL-3.0 notice' : '本地数据存储与开源协议',
                    palette: this.palette,
                    onTapAction: (): void => { this.openSubPage('disclaimer'); }
                  })
                  this.insetDivider(62)
                  ToolsGroupedRowItem({
                    iconRes: $r('sys.symbol.info_circle'),
                    iconTone: 'neutral',
                    titleText: I18n.t('about', this.selectedLocaleLang),
                    valueText: `v${VERSION_NAME}`,
                    palette: this.palette,
                    onTapAction: (): void => { this.openSubPage('about'); }
                  })
                }
                .width('100%')
                .backgroundColor(this.palette.card)
                .border({ width: 0.5, color: this.palette.cardBorder })
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .clip(true)
              }
              .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          } else {
            this.compactTools()
          }
        }
        .width('100%')
        .constraintSize({
          maxWidth: this.useToolColumns() ? WORKSPACE_MAX_WIDTH : ResponsiveLayout.readingMaxWidth(this.windowWidthVp)
        })
        .padding({
          left: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : ResponsiveLayout.horizontalPadding(this.windowWidthVp),
          right: this.useWorkspace() ? WorkspaceLayout.padding(this.windowWidthVp) : ResponsiveLayout.horizontalPadding(this.windowWidthVp),
          top: this.workspaceHeaderHeight() + this.effectiveTopInset() + (this.useWorkspace() ? 8 : 4),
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
    .width('100%')
    .height('100%')
  }

  private applyLanguageSelection(langCode: string): void {
    this.selectedLocaleLang = langCode;
    if (this.store.localeLang !== langCode) {
      this.store.localeLang = langCode;
      this.store.notify();
    }
  }

  private wrapCloudActions(): boolean {
    return this.bodyWidth() < 350 || (this.fontScale > 1.16 && this.bodyWidth() < 490);
  }

  @Builder
  cloudActions() {
    Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween, space: { cross: LengthMetrics.vp(8) } }) {
      Column() {
        SheetAction({
          palette: this.palette, role: 'tinted', available: !this.backupBusy,
          labelText: this.selectedLocaleLang === 'en_US' ? 'Test' : '测试',
          onPress: (): void => { this.testWebdavAsync(); }
        })
      }.width(this.wrapCloudActions() ? '48.6%' : '31.6%')
      Column() {
        SheetAction({
          palette: this.palette, role: 'primary', available: !this.backupBusy,
          labelText: this.selectedLocaleLang === 'en_US' ? 'Upload' : '上传',
          onPress: (): void => { this.uploadWebdavAsync(); }
        })
      }.width(this.wrapCloudActions() ? '48.6%' : '31.6%')
      Column() {
        SheetAction({
          palette: this.palette, role: 'tinted', available: !this.backupBusy,
          labelText: this.selectedLocaleLang === 'en_US' ? 'Files' : '云端列表',
          onPress: (): void => { this.refreshWebdavListAsync(); }
        })
      }.width(this.wrapCloudActions() ? '100%' : '31.6%')
    }.width('100%')
  }

  @Builder
  backupInput(label: string, hint: string, current: string, kind: InputType, changed: (next: string) => void) {
    Column({ space: 6 }) {
      Text(label).fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium).fontColor(this.palette.onSurfaceVariant)
      TextInput({ text: current, placeholder: hint })
        .type(kind).height(46).width('100%').fontSize(TypeScale.BODY)
        .fontColor(this.palette.onSurface).placeholderColor(this.palette.onSurfaceVariant)
        .backgroundColor(this.palette.block).borderRadius(Radius.M).accessibilityText(label)
        .onChange((value: string): void => { changed(value); })
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  settingDivider() {
    Row() {
      Divider().color(this.palette.divider).strokeWidth(0.5)
    }.width('100%').padding({ left: 16, right: 0 })
  }

  @Builder
  appearanceSettings() {
    Column() {
      ToolsSwitchSettingRow({
        titleText: this.selectedLocaleLang === 'en_US' ? 'Pure Black' : '纯黑模式',
        descText: this.selectedLocaleLang === 'en_US'
          ? 'Use a black background in dark mode.'
          : '深色模式下使用纯黑背景。',
        isOnVal: this.selectedPureBlack,
        palette: this.palette,
        onToggle: (v: boolean): void => {
          this.selectedPureBlack = v;
          this.store.pureBlack = v;
          this.store.notify();
        }
      })

      this.settingDivider()
      ToolsSwitchSettingRow({
        titleText: this.selectedLocaleLang === 'en_US' ? 'Liquid Glass' : '液态玻璃',
        descText: this.selectedLocaleLang === 'en_US'
          ? 'Use translucent immersive light on bars, sheets and controls.'
          : '为顶栏、底栏、弹窗与系统控件启用沉浸光感效果。',
        isOnVal: this.selectedLiquidGlass,
        palette: this.palette,
        onToggle: (v: boolean): void => {
          this.selectedLiquidGlass = v;
          this.store.liquidGlass = v;
          this.store.notify();
        }
      })

      if (this.railWidth() === 0) {
        this.settingDivider()
        ToolsSwitchSettingRow({
          titleText: this.selectedLocaleLang === 'en_US' ? 'Floating tab bar' : '悬浮底栏',
          descText: this.selectedLocaleLang === 'en_US'
            ? 'Turn off to use a full-width docked bottom bar'
            : '关闭后，导航栏将贴合屏幕底部。',
          isOnVal: this.selectedNavBarStyle === 'floating',
          palette: this.palette,
          onToggle: (v: boolean): void => {
            const nextStyle: NavBarStyleKind = v ? 'floating' : 'docked';
            this.selectedNavBarStyle = nextStyle;
            this.store.navBarStyle = nextStyle;
            this.store.notify();
          }
        })
      }
    }
    .width('100%').backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp)).clip(true)
  }

  private backgroundLabel(_revision: number): string {
    const en: boolean = this.selectedLocaleLang === 'en_US';
    const state: string = this.store.getKeepAliveStatus();
    if (state === 'running:specialScenario') { return en ? 'Special scenario active' : '特殊场景保活中'; }
    if (state === 'running:taskKeeping') { return en ? 'Task active' : '计算任务保活中'; }
    if (state === 'running:dataTransfer') { return en ? 'Data transfer active' : '数据传输保活中'; }
    if (state.startsWith('suspended:')) { return en ? 'Suspended' : '已暂停'; }
    if (state.startsWith('canceled:') || state === 'stopped') { return en ? 'Stopped' : '已停止'; }
    if (state.startsWith('error:')) { return en ? 'Unavailable' : '当前不可用'; }
    return en ? 'Inactive' : '未运行';
  }

  @Builder
  networkSettings() {
    Column() {
      ToolsGroupedRowItem({
        iconRes: $r('sys.symbol.shield_checkered'),
        iconTone: this.toolIconTone('tun'),
        titleText: this.selectedLocaleLang === 'en_US' ? 'TUN and background activity' : 'TUN 与后台运行',
        subtitleText: this.selectedLocaleLang === 'en_US'
          ? 'Stack, MTU and keep-alive · ' + this.backgroundLabel(this.revisionTick)
          : '协议栈、MTU 与后台保活 · ' + this.backgroundLabel(this.revisionTick),
        palette: this.palette,
        onTapAction: (): void => { this.openSubPage('tun'); }
      })

      this.settingDivider()
      ToolsSwitchSettingRow({
        titleText: 'IPv6',
        descText: this.selectedLocaleLang === 'en_US'
          ? 'Route IPv6 through the VPN. Block IPv6 when off.' : '开启后由 VPN 处理 IPv6，关闭后拦截 IPv6。',
        isOnVal: this.revisionTick >= 0 ? this.store.ipv6Enabled : false,
        palette: this.palette,
        onToggle: (v: boolean): void => {
          this.store.ipv6Enabled = v;
          this.store.applyNetworkSettings();
        }
      })

      this.settingDivider()
      ToolsSwitchSettingRow({
        titleText: this.selectedLocaleLang === 'en_US' ? 'WebRTC leak protection' : 'WebRTC 防泄漏',
        descText: this.selectedLocaleLang === 'en_US'
          ? 'Blocking STUN can affect calls, video and peer-to-peer connections.'
          : '拦截 STUN 探测，可能影响语音、视频和 P2P 连接。',
        isOnVal: this.revisionTick >= 0 ? this.store.blockStun : false,
        palette: this.palette,
        onToggle: (v: boolean): void => {
          this.store.blockStun = v;
          this.store.applyNetworkSettings();
        }
      })

      this.settingDivider()
      ToolsSwitchSettingRow({
        titleText: this.selectedLocaleLang === 'en_US' ? 'Domain sniffing' : '域名嗅探',
        descText: '',
        isOnVal: this.revisionTick >= 0 ? this.store.snifferEnabled : false,
        palette: this.palette,
        onToggle: (v: boolean): void => {
          this.store.snifferEnabled = v;
          this.store.applyNetworkSettings();
        }
      })
    }
    .width('100%').backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp)).clip(true)
  }

  @Builder
  generalSettings() {
    Column() {
      ToolsSwitchSettingRow({
        titleText: this.selectedLocaleLang === 'en_US' ? 'Auto Run' : '自动运行',
        descText: this.selectedLocaleLang === 'en_US'
          ? 'Start the VPN when the app opens with a valid profile.'
          : '有可用配置时，打开应用即启动 VPN。',
        isOnVal: this.revisionTick >= 0 ? this.store.autoRun : false,
        palette: this.palette,
        onToggle: (v: boolean): void => {
          this.store.autoRun = v;
          this.store.notify();
        }
      })
      this.settingDivider()
      ToolsSwitchSettingRow({
        titleText: this.selectedLocaleLang === 'en_US' ? 'Unified Delay' : '统一延迟',
        descText: this.selectedLocaleLang === 'en_US'
          ? 'Exclude initial protocol handshake overhead for fairer latency comparisons.'
          : '测速时排除首次握手耗时，便于比较节点延迟。',
        isOnVal: this.revisionTick >= 0 ? this.store.unifiedDelay : true,
        palette: this.palette,
        onToggle: (v: boolean): void => {
          this.store.unifiedDelay = v;
          this.store.applyNetworkSettings();
        }
      })
      this.settingDivider()
      ToolsSwitchSettingRow({
        titleText: this.selectedLocaleLang === 'en_US' ? 'TCP Concurrent' : 'TCP 并发',
        descText: this.selectedLocaleLang === 'en_US'
          ? 'Race TCP handshakes across all resolved IPs and use the fastest connection.'
          : '同时连接多个解析地址，优先使用最快的连接。',
        isOnVal: this.revisionTick >= 0 ? this.store.tcpConcurrent : true,
        palette: this.palette,
        onToggle: (v: boolean): void => {
          this.store.tcpConcurrent = v;
          this.store.applyNetworkSettings();
        }
      })
      this.settingDivider()
      ToolsSwitchSettingRow({
        titleText: this.selectedLocaleLang === 'en_US' ? 'Auto Close Connections' : '自动关闭连接',
        descText: this.selectedLocaleLang === 'en_US'
          ? 'Close existing connections when switching proxies or outbound mode.'
          : '切换节点或出站模式时断开旧连接。',
        isOnVal: this.revisionTick >= 0 ? this.store.autoCloseConnections : true,
        palette: this.palette,
        onToggle: (v: boolean): void => {
          this.store.autoCloseConnections = v;
          this.store.notify();
        }
      })
    }
    .width('100%').backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp)).clip(true)
  }

  @Builder
  subPageBody(pageKey: ToolsSubPageKind) {
    Column({ space: 12 }) {
      if (this.resolveSettingsKey(pageKey) === 'language') {
        Scroll() {
          Column({ space: 14 }) {
            Column() {
              LanguageOptionRowView({
                langCode: 'zh_CN',
                titleText: '简体中文',
                subtitleText: this.selectedLocaleLang === 'en_US' ? 'Chinese (Simplified)' : '中国大陆',
                selected: this.selectedLocaleLang === 'zh_CN',
                palette: this.palette,
                onSelectLanguage: (code: string): void => {
                  this.applyLanguageSelection(code);
                }
              })
              this.insetDivider(16)
              LanguageOptionRowView({
                langCode: 'en_US',
                titleText: 'English',
                subtitleText: this.selectedLocaleLang === 'en_US' ? 'United States' : '英语（美国）',
                selected: this.selectedLocaleLang === 'en_US',
                palette: this.palette,
                onSelectLanguage: (code: string): void => {
                  this.applyLanguageSelection(code);
                }
              })
            }
            .width('100%')
            .backgroundColor(this.palette.card)
            .border({ width: 0.5, color: this.palette.cardBorder })
            .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
            .clip(true)
            Text(this.selectedLocaleLang === 'en_US'
              ? 'Profile and node names keep their original spelling.' : '切换界面语言后，配置和节点名称保持原文。')
              .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant).padding({ left: 6, right: 6 })
          }
          .width('100%')
          .constraintSize({ maxWidth: this.subPageMaxWidth() })
          .padding({
            left: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
            right: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
            top: this.subPageStartOffset(),
            bottom: 0
          })
          .alignItems(HorizontalAlign.Start)
        }
        .contentEndOffset(ResponsiveLayout.secondaryBottomPadding(this.bottomInset))
        .scrollBar(this.useWorkspace() ? BarState.Auto : BarState.Off)
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
      } else if (this.resolveSettingsKey(pageKey) === 'theme') {
            Scroll() {
              Column({ space: 14 }) {
                Column({ space: 10 }) {
                  Text(this.selectedLocaleLang === 'en_US' ? 'Appearance' : '显示模式')
                    .fontSize(TypeScale.HEADLINE)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.palette.onSurface)

                  LexiAppearancePicker({
                    themeMode: this.selectedThemeMode,
                    expanded: true,
                    compact: !this.useWorkspace(),
                    localeLang: this.selectedLocaleLang,
                    palette: this.palette,
                    onSelect: (mode: ThemeModeKind): void => {
                      this.selectedThemeMode = mode;
                      this.store.themeMode = mode;
                      this.store.notify();
                    }
                  })
                }
                .width('100%')
                .padding(ResponsiveLayout.cardPadding(this.windowWidthVp))
                .backgroundColor(this.palette.card)
                .border({ width: 0.5, color: this.palette.cardBorder })
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .alignItems(HorizontalAlign.Start)

                AppearanceChoices({
                  palette: this.palette, english: this.selectedLocaleLang === 'en_US',
                  seedId: this.selectedSeedColorId, selectedStyle: this.selectedColorStyle,
                  onSeed: (id: string): void => {
                    this.selectedSeedColorId = id;
                    this.store.seedColorId = id;
                    this.store.notify();
                    this.store.syncWidgetSnapshot(true);
                  },
                  onStyle: (style: ColorStyleKind): void => {
                    this.selectedColorStyle = style;
                    this.store.colorStyle = style;
                    this.store.notify();
                    this.store.syncWidgetSnapshot(true);
                  }
                })
                this.appearanceSettings()
              }
              .width('100%')
              .constraintSize({ maxWidth: this.subPageMaxWidth() })
              .padding({
                left: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                right: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                top: this.subPageStartOffset(),
                bottom: 0
              })
            }
            .contentEndOffset(ResponsiveLayout.secondaryBottomPadding(this.bottomInset))
            .scrollBar(this.useWorkspace() ? BarState.Auto : BarState.Off)
            .layoutWeight(1)
            .width('100%')
            .align(Alignment.Top)
          } else if (this.resolveSettingsKey(pageKey) === 'tun') {
            Scroll() {
              Column() {
                TunSettingsView({ palette: this.palette, revisionTick: this.revisionTick })
              }
              .width('100%')
              .constraintSize({ maxWidth: this.subPageMaxWidth() })
              .padding({
                left: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                right: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                top: this.subPageStartOffset(),
                bottom: 0
              })
            }
            .contentEndOffset(ResponsiveLayout.secondaryBottomPadding(this.bottomInset))
            .scrollBar(this.useWorkspace() ? BarState.Auto : BarState.Off)
            .layoutWeight(1)
            .width('100%')
            .align(Alignment.Top)
          } else if (this.resolveSettingsKey(pageKey) === 'access') {
            Scroll() {
              Column({ space: 12 }) {
                AppAccessSettingsView({ palette: this.palette, revisionTick: this.revisionTick })
              }
              .width('100%')
              .constraintSize({ maxWidth: this.subPageMaxWidth() })
              .padding({
                left: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                right: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                top: this.subPageStartOffset(),
                bottom: 0
              })
            }
            .contentEndOffset(ResponsiveLayout.secondaryBottomPadding(this.bottomInset))
            .scrollBar(this.useWorkspace() ? BarState.Auto : BarState.Off)
            .layoutWeight(1)
            .width('100%')
            .align(Alignment.Top)
          } else if (this.resolveSettingsKey(pageKey) === 'backup') {
            Scroll() {
              Column({ space: 14 }) {
                Column({ space: 10 }) {
                  Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center, justifyContent: FlexAlign.SpaceBetween,
                    space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(6) } }) {
                    Text(this.selectedLocaleLang === 'en_US' ? 'Backup passphrase' : '备份口令')
                      .fontSize(TypeScale.HEADLINE)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.palette.onSurface)
                    Text(this.backupPassphraseInput.trim().length > 0 ? 'AES-256-GCM' : (this.selectedLocaleLang === 'en_US' ? 'Plain JSON' : '明文 JSON'))
                      .fontSize(TypeScale.CAPTION)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.backupPassphraseInput.trim().length > 0 ? this.palette.primaryText : this.palette.onSurfaceVariant)
                      .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                      .backgroundColor(this.backupPassphraseInput.trim().length > 0 ? this.palette.primarySoft : this.palette.block)
                      .borderRadius(Radius.S)
                  }
                  .width('100%')

                  Text(this.selectedLocaleLang === 'en_US'
                    ? 'Leave blank to export readable JSON. Restore encrypted backups with the original passphrase. Exports omit WebDAV passwords.'
                    : '留空将导出明文 JSON。加密备份需用原口令恢复。导出文件不含 WebDAV 登录密码。')
                    .fontSize(TypeScale.SUB)
                    .fontColor(this.palette.onSurfaceVariant)
                    .lineSpacing(LengthMetrics.vp(3))

                  TextInput({
                    text: this.backupPassphraseInput,
                    placeholder: this.selectedLocaleLang === 'en_US' ? 'Optional passphrase' : '输入口令（可选）'
                  })
                    .type(InputType.Password).height(46).fontSize(TypeScale.BODY)
                    .accessibilityText(this.selectedLocaleLang === 'en_US' ? 'Backup passphrase' : '备份口令')
                    .fontColor(this.palette.onSurface).placeholderColor(this.palette.onSurfaceVariant)
                    .backgroundColor(this.palette.block).borderRadius(Radius.M)
                    .onChange((val: string): void => {
                      this.backupPassphraseInput = val;
                    })
                  if (this.backupPassphraseInput.trim().length > 0) {
                    Text('PBKDF2-SHA256 · AES-256-GCM').fontSize(TypeScale.CAPTION)
                      .fontColor(this.palette.onSurfaceVariant).width('100%')
                  }
                }
                .width('100%')
                .padding(ResponsiveLayout.cardPadding(this.windowWidthVp))
                .backgroundColor(this.palette.card)
                .border({ width: 0.5, color: this.palette.cardBorder })
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .alignItems(HorizontalAlign.Start)

                if (this.backupStatusMsg.length > 0) {
                  Text(this.backupStatusMsg)
                    .fontSize(TypeScale.CAPTION)
                    .fontColor(this.palette.primaryText)
                    .width('100%')
                    .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                    .backgroundColor(this.palette.primarySoft)
                    .borderRadius(Radius.M)
                }

                Column({ space: 10 }) {
                  Text(this.selectedLocaleLang === 'en_US' ? 'Local backup' : '本地备份')
                    .fontSize(TypeScale.HEADLINE)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.palette.onSurface)

                  Text(this.selectedLocaleLang === 'en_US'
                    ? 'Includes profiles, override rules, favorites, app routing list, TUN/DNS settings, and theme preferences.'
                    : '包含订阅配置、覆写规则、收藏节点、分应用名单、TUN/DNS 隐私策略与外观设置。')
                    .fontSize(TypeScale.CAPTION)
                    .fontColor(this.palette.onSurfaceVariant)

                  Row({ space: 10 }) {
                    SheetAction({
                      palette: this.palette, role: 'primary', available: !this.backupBusy,
                      labelText: this.selectedLocaleLang === 'en_US' ? 'Export' : '导出备份',
                      onPress: (): void => { this.exportLocalBackupAsync(); }
                    }).layoutWeight(1)
                    SheetAction({
                      palette: this.palette, role: 'tinted', available: !this.backupBusy,
                      labelText: this.selectedLocaleLang === 'en_US' ? 'Review file' : '选择备份',
                      onPress: (): void => { this.importLocalBackupAsync(); }
                    }).layoutWeight(1)
                  }.width('100%')
                }
                .width('100%')
                .padding(ResponsiveLayout.cardPadding(this.windowWidthVp))
                .backgroundColor(this.palette.card)
                .border({ width: 0.5, color: this.palette.cardBorder })
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .alignItems(HorizontalAlign.Start)

                Column({ space: 12 }) {
                  Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center, justifyContent: FlexAlign.SpaceBetween,
                    space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(6) } }) {
                    Text(this.selectedLocaleLang === 'en_US' ? 'WebDAV Cloud Sync' : 'WebDAV 云同步')
                      .fontSize(TypeScale.HEADLINE)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.palette.onSurface)
                    Text(this.store.webdavConnected
                      ? (this.selectedLocaleLang === 'en_US' ? 'Connected' : '已连接')
                      : (this.selectedLocaleLang === 'en_US' ? 'Not Tested' : '未验证'))
                      .fontSize(TypeScale.CAPTION)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.store.webdavConnected ? this.palette.onOkContainer : this.palette.onSurfaceVariant)
                      .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                      .backgroundColor(this.store.webdavConnected ? this.palette.okContainer : this.palette.block)
                      .borderRadius(Radius.S)
                  }
                  .width('100%')

                  this.backupInput(this.selectedLocaleLang === 'en_US' ? 'Server URL' : '服务器地址',
                    'https://dav.example/', this.webdavUrlInput, InputType.URL, (value: string): void => {
                      this.webdavUrlInput = value;
                      this.store.webdavConnected = false;
                    })
                  this.backupInput(this.selectedLocaleLang === 'en_US' ? 'Username' : '账号',
                    this.selectedLocaleLang === 'en_US' ? 'WebDAV username' : 'WebDAV 账号',
                    this.webdavUserInput, InputType.Normal, (value: string): void => { this.webdavUserInput = value; })
                  this.backupInput(this.selectedLocaleLang === 'en_US' ? 'App password' : '应用密码',
                    this.selectedLocaleLang === 'en_US' ? 'Enter password' : '输入应用密码',
                    this.webdavPassInput, InputType.Password, (value: string): void => { this.webdavPassInput = value; })
                  this.backupInput(this.selectedLocaleLang === 'en_US' ? 'Remote folder' : '远端目录',
                    this.selectedLocaleLang === 'en_US' ? 'Folder path' : '输入文件夹路径',
                    this.webdavDirInput, InputType.Normal, (value: string): void => { this.webdavDirInput = value; })

                  Row({ space: 10 }) {
                    Text(this.selectedLocaleLang === 'en_US' ? 'Route WebDAV via active proxy' : '通过当前代理同步 WebDAV')
                      .fontSize(TypeScale.BODY).fontColor(this.palette.onSurface).layoutWeight(1)
                    Toggle({ type: ToggleType.Switch, isOn: this.webdavUseProxyToggle })
                      .selectedColor(this.palette.primary)
                      .systemMaterial(ImmersiveTitleStyle.controlMaterial(this.selectedLiquidGlass))
                      .accessibilityText(this.selectedLocaleLang === 'en_US' ? 'Route WebDAV via active proxy' :
                        '通过当前代理同步 WebDAV')
                      .onChange((value: boolean): void => { this.webdavUseProxyToggle = value; })
                  }.width('100%').constraintSize({ minHeight: 44 })

                  this.cloudActions()

                  if (this.revisionTick >= 0 && this.store.webdavBackups.length > 0) {
                    WebdavBackupList({
                      palette: this.palette, english: this.selectedLocaleLang === 'en_US',
                      names: this.store.webdavBackups, busy: this.backupBusy,
                      onReview: (name: string): void => { this.restoreWebdavFileAsync(name); }
                    })
                  }
                }
                .width('100%')
                .padding(ResponsiveLayout.cardPadding(this.windowWidthVp))
                .backgroundColor(this.palette.card)
                .border({ width: 0.5, color: this.palette.cardBorder })
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .constraintSize({ maxWidth: this.subPageMaxWidth() })
              .padding({
                left: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                right: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                top: this.subPageStartOffset(),
                bottom: 0
              })
            }
            .contentEndOffset(ResponsiveLayout.secondaryBottomPadding(this.bottomInset))
            .layoutWeight(1)
            .width('100%')
            .align(Alignment.Top)
            .bindSheet($$this.restoreOpen, this.backupSheet, PresentationStyle.windowSheet(this.getUIContext(), this.palette, this.windowWidthVp, 'large', {
              canDismiss: (): boolean => !this.backupBusy,
              onDisappear: (): void => { this.releaseReview(); }
            }))
          } else if (this.resolveSettingsKey(pageKey) === 'advanced') {
            Scroll() {
              Column({ space: 12 }) {
                Column({ space: 10 }) {
                  Text(this.selectedLocaleLang === 'en_US' ? 'Local port' : '本地端口')
                    .fontSize(TypeScale.HEADLINE)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.palette.onSurface)

                  Row({ space: 10 }) {
                    Text(this.selectedLocaleLang === 'en_US' ? 'Mixed port' : '混合端口')
                      .fontSize(TypeScale.SUB)
                      .fontColor(this.palette.onSurfaceVariant)
                      .layoutWeight(1)
                    TextInput({ text: this.portMixedInput })
                      .id('mixed-port').width(118).height(46).type(InputType.Number)
                      .accessibilityText(this.selectedLocaleLang === 'en_US' ? 'Mixed port' : '混合端口')
                      .fontSize(TypeScale.BODY)
                      .fontColor(this.palette.onSurface)
                      .backgroundColor(this.palette.block)
                      .borderRadius(Radius.M)
                      .onChange((val: string): void => {
                        this.portMixedInput = val;
                        const p: number = parseInt(val, 10);
                        if (!isNaN(p) && p >= 1024 && p <= 65535) {
                          this.store.mixedPort = p;
                        }
                      })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                }
                .width('100%')
                .padding(ResponsiveLayout.cardPadding(this.windowWidthVp))
                .backgroundColor(this.palette.card)
                .border({ width: 0.5, color: this.palette.cardBorder })
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .alignItems(HorizontalAlign.Start)

                this.networkSettings()
              }
              .width('100%')
              .constraintSize({ maxWidth: this.subPageMaxWidth() })
              .padding({
                left: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                right: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                top: this.subPageStartOffset(),
                bottom: 0
              })
            }
            .contentEndOffset(ResponsiveLayout.secondaryBottomPadding(this.bottomInset))
            .layoutWeight(1)
            .width('100%')
            .align(Alignment.Top)
          } else if (this.resolveSettingsKey(pageKey) === 'general') {
            Scroll() {
              Column({ space: 12 }) {
                this.generalSettings()
                Column({ space: 10 }) {
                  Row({ space: 8 }) {
                    Column({ space: 2 }) {
                      Text(this.selectedLocaleLang === 'en_US' ? 'Latency Test URL' : '测速链接')
                        .fontSize(TypeScale.HEADLINE)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.palette.onSurface)
                      Text(this.selectedLocaleLang === 'en_US'
                        ? 'HTTP 204 endpoint used for proxy and group delay tests.'
                        : '节点与策略组延迟探测使用的 HTTP 204 检测地址。')
                        .fontSize(TypeScale.CAPTION)
                        .fontColor(this.palette.onSurfaceVariant)
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    Button(this.selectedLocaleLang === 'en_US' ? 'Reset' : '恢复默认', { buttonStyle: ButtonStyleMode.TEXTUAL })
                      .height(44)
                      .fontSize(TypeScale.CAPTION)
                      .fontColor(this.palette.primaryText)
                      .clickEffect(LexiMotion.press(this.reduceMotion))
                      .onClick((): void => {
                        this.testUrlInput = this.store.resetTestUrl();
                        this.testUrlValid = true;
                      })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  TextInput({
                    text: this.testUrlInput,
                    placeholder: AppStateStore.DEFAULT_TEST_URL
                  })
                    .height(46).type(InputType.URL)
                    .accessibilityText(this.selectedLocaleLang === 'en_US' ? 'Latency test URL' : '测速链接')
                    .fontSize(TypeScale.BODY)
                    .fontColor(this.palette.onSurface)
                    .placeholderColor(this.palette.onSurfaceVariant)
                    .backgroundColor(this.palette.block)
                    .borderRadius(Radius.M)
                    .padding({ left: 12, right: 12 })
                    .onChange((val: string): void => {
                      this.testUrlInput = val;
                      this.testUrlValid = this.store.setTestUrl(val);
                    })

                  if (!this.testUrlValid) {
                    Text(this.selectedLocaleLang === 'en_US'
                      ? 'Enter a valid http:// or https:// URL to save.'
                      : '请输入有效的 http:// 或 https:// 地址后自动保存。')
                      .fontSize(TypeScale.CAPTION)
                      .fontColor(this.palette.error)
                  }

                  Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(6) } }) {
                    ForEach(
                      [
                        ['gstatic', 'https://www.gstatic.com/generate_204'],
                        ['Cloudflare', 'https://cp.cloudflare.com/generate_204'],
                        ['Apple', 'http://captive.apple.com/hotspot-detect.html']
                      ],
                      (preset: string[]) => {
                        Button(preset[0])
                          .height(44).fontSize(TypeScale.SUB)
                          .accessibilitySelected(this.testUrlInput.trim() === preset[1])
                          .fontWeight(this.testUrlInput.trim() === preset[1] ? FontWeight.Bold : FontWeight.Medium)
                          .fontColor(this.testUrlInput.trim() === preset[1] ? this.palette.primaryText : this.palette.onSurfaceVariant)
                          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                          .borderRadius(Radius.M)
                          .backgroundColor(this.testUrlInput.trim() === preset[1] ? this.palette.primarySoft : this.palette.block)
                          .animation(LexiMotion.selection(this.reduceMotion))
                          .clickEffect(LexiMotion.press(this.reduceMotion))
                          .onClick((): void => {
                            this.testUrlInput = preset[1];
                            this.testUrlValid = this.store.setTestUrl(preset[1]);
                          })
                      },
                      (preset: string[]): string => preset[0]
                    )
                  }
                  .width('100%')
                }
                .width('100%')
                .padding(ResponsiveLayout.cardPadding(this.windowWidthVp))
                .backgroundColor(this.palette.card)
                .border({ width: 0.5, color: this.palette.cardBorder })
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .constraintSize({ maxWidth: this.subPageMaxWidth() })
              .padding({
                left: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                right: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                top: this.subPageStartOffset(),
                bottom: 0
              })
            }
            .contentEndOffset(ResponsiveLayout.secondaryBottomPadding(this.bottomInset))
            .layoutWeight(1)
            .width('100%')
            .align(Alignment.Top)
          } else if (this.resolveSettingsKey(pageKey) === 'disclaimer') {
            Scroll() {
              Column({ space: 14 }) {
                Column({ space: 8 }) {
                  Text('软件性质')
                    .fontSize(TypeScale.HEADLINE)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.palette.onSurface)
                  Text('本软件是基于 Clash.Meta（mihomo）内核的开源网络代理客户端，仅提供配置管理、规则分流与流量转发等本地工具功能。\n本软件不提供代理服务器、节点、订阅或网络接入服务，也不与此类服务的提供者存在合作、代理或担保关系。')
                    .fontSize(TypeScale.BODY).lineSpacing(LengthMetrics.vp(5))
                    .fontColor(this.palette.onSurface).copyOption(CopyOptions.LocalDevice)
                }
                .width('100%')
                .padding(ResponsiveLayout.cardPadding(this.windowWidthVp))
                .backgroundColor(this.palette.card)
                .border({ width: 0.5, color: this.palette.cardBorder })
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .alignItems(HorizontalAlign.Start)

                Column({ space: 8 }) {
                  Text('数据收集与隐私')
                    .fontSize(TypeScale.HEADLINE)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.palette.onSurface)
                  Text('本软件不会收集或上传你的订阅地址、节点信息、配置内容、访问的网站、连接记录、流量内容和日志，这些数据仅保存在你的设备本地，开发者无法获取。')
                    .fontSize(TypeScale.BODY).lineSpacing(LengthMetrics.vp(5))
                    .fontColor(this.palette.onSurface).copyOption(CopyOptions.LocalDevice)
                }
                .width('100%')
                .padding(ResponsiveLayout.cardPadding(this.windowWidthVp))
                .backgroundColor(this.palette.card)
                .border({ width: 0.5, color: this.palette.cardBorder })
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .alignItems(HorizontalAlign.Start)

                Column({ space: 8 }) {
                  Text('开源协议')
                    .fontSize(TypeScale.HEADLINE)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.palette.onSurface)
                  Text('本软件以 GPL-3.0 协议开源，你可以依该协议运行、研究、修改和分发本软件；分发本软件或其修改版本时，须同样以 GPL-3.0 协议提供源代码并保留原有的版权声明。')
                    .fontSize(TypeScale.BODY).lineSpacing(LengthMetrics.vp(5))
                    .fontColor(this.palette.onSurface).copyOption(CopyOptions.LocalDevice)
                }
                .width('100%')
                .padding(ResponsiveLayout.cardPadding(this.windowWidthVp))
                .backgroundColor(this.palette.card)
                .border({ width: 0.5, color: this.palette.cardBorder })
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .constraintSize({ maxWidth: this.subPageMaxWidth() })
              .padding({
                left: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                right: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                top: this.subPageStartOffset(),
                bottom: 0
              })
            }
            .contentEndOffset(ResponsiveLayout.secondaryBottomPadding(this.bottomInset))
            .layoutWeight(1)
            .width('100%')
            .align(Alignment.Top)
          } else if (this.resolveSettingsKey(pageKey) === 'about') {
            Scroll() {
              Column({ space: 16 }) {
                Column({ space: 10 }) {
                  Image($r('app.media.startIcon'))
                    .width(76)
                    .height(76)
                    .borderRadius(Radius.XL)

                  Text(I18n.t('appName', this.selectedLocaleLang))
                    .fontSize(TypeScale.TITLE_L)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.palette.onSurface)

                  Text(VERSION_NAME)
                    .fontSize(TypeScale.SUB)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.primaryText)

                  Text(I18n.t('aboutDescription', this.selectedLocaleLang))
                    .fontSize(TypeScale.SUB)
                    .fontColor(this.palette.onSurfaceVariant)
                    .textAlign(TextAlign.Center)
                }
                .width('100%')
                .padding(24)
                .backgroundColor(this.palette.card)
                .border({ width: 0.5, color: this.palette.cardBorder })
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .alignItems(HorizontalAlign.Center)

                Column({ space: 12 }) {
                  Text(this.selectedLocaleLang === 'en_US' ? 'Contributor' : '贡献者')
                    .fontSize(TypeScale.HEADLINE)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.palette.onSurface)

                  Row({ space: 14 }) {
                    Image($r('app.media.peryixing_lab'))
                      .width(48)
                      .height(48)
                      .borderRadius(24)
                    Column({ space: 2 }) {
                      Text('peryixing-lab')
                        .fontSize(TypeScale.HEADLINE)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.palette.onSurface)
                      Text('github.com/peryixing-lab')
                        .fontSize(TypeScale.CAPTION)
                        .fontColor(this.palette.onSurfaceVariant)
                    }
                    .alignItems(HorizontalAlign.Start)
                  }
                  .width('100%')
                }
                .width('100%')
                .padding(20)
                .backgroundColor(this.palette.card)
                .border({ width: 0.5, color: this.palette.cardBorder })
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .constraintSize({ maxWidth: this.subPageMaxWidth() })
              .padding({
                left: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                right: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                top: this.subPageStartOffset(),
                bottom: 0
              })
            }
            .contentEndOffset(ResponsiveLayout.secondaryBottomPadding(this.bottomInset))
            .layoutWeight(1)
            .width('100%')
            .align(Alignment.Top)
          }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  toolsNavDestination(name: string) {
    if (name === 'ipPurity') {
      IpPurityCheckView({
        palette: this.palette,
        revisionTick: this.revisionTick,
        showBackButton: true,
        autoStartOnAppear: true,
        onBack: (): void => {
          this.navigateBackSubPage();
        }
      })
    } else if (name === 'requests') {
      RequestsMonitorPage({
        palette: this.palette,
        revisionTick: this.revisionTick,
        showBackButton: true,
        onBack: (): void => {
          this.navigateBackSubPage();
        }
      })
    } else if (name === 'dns') {
      DnsQueriesMonitorPage({
        palette: this.palette,
        revisionTick: this.revisionTick,
        showBackButton: true,
        onBack: (): void => {
          this.navigateBackSubPage();
        }
      })
    } else if (name === 'rules') {
      RulesMonitorPage({
        palette: this.palette,
        revisionTick: this.revisionTick,
        showBackButton: true,
        onBack: (): void => {
          this.navigateBackSubPage();
        }
      })
    } else if (name === 'resources') {
      ExternalResourcesPage({
        palette: this.palette,
        revisionTick: this.revisionTick,
        showBackButton: true,
        onBack: (): void => {
          this.navigateBackSubPage();
        }
      })
    } else if (name === 'logs') {
      LogsMonitorPage({
        palette: this.palette,
        revisionTick: this.revisionTick,
        showBackButton: true,
        onBack: (): void => {
          this.navigateBackSubPage();
        }
      })
    } else if (name === 'video') {
      VideoEditorView({
        palette: this.palette,
        onBack: (): void => {
          this.navigateBackSubPage();
        }
      })
    } else {
      ImmersiveNavDestination({
        palette: this.palette,
        immersiveEnabled: this.selectedLiquidGlass,
        scrollUnderTitle: true,
        revisionTick: this.revisionTick,
        header: (): void => { this.subPageHeader(name as ToolsSubPageKind); },
        bodyContent: (): void => { this.subPageBody(name as ToolsSubPageKind); },
        onBackRequest: (): boolean => this.navigateBackSubPage()
      })
    }
  }

  build() {
    ImmersiveTitlePage({
      palette: this.palette,
      immersiveEnabled: this.selectedLiquidGlass,
      scrollUnderTitle: true,
      headerHeight: this.workspaceHeaderHeight(),
      revisionTick: this.revisionTick,
      navPathStack: this.toolsNavStack,
      header: (): void => { this.mainToolsHeader(); },
      bodyContent: (): void => { this.mainToolsBody(); },
      navDestinationBuilder: (name: string): void => {
        this.toolsNavDestination(name);
      },
      onNavBarVisibilityChange: (isVisible: boolean): void => {
        if (isVisible && this.toolsNavStack.size() === 0 && this.subPage !== 'main') {
          this.subPage = 'main';
        }
      }
    })
  }
}
