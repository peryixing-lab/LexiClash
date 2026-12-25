import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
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
import { BackNavigationCoordinator, ImmersiveBackButton, ImmersivePageTransition } from './ImmersiveBackButton';
import { ResponsiveLayout } from '../common/ResponsiveLayout';
import { Radius, TypeScale } from '../common/DesignTokens';
import {
  PAGE_DECOR_HEIGHT,
  WORKSPACE_MAX_WIDTH,
  WORKSPACE_TOOL_MAX_WIDTH,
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

@Component
struct LanguageOptionRowView {
  @Prop langCode: string = 'zh_CN';
  @Prop titleText: string = '';
  @Prop subtitleText: string = '';
  @Prop selected: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  onSelectLanguage: (langCode: string) => void = (_code: string): void => {};

  build() {
    Row({ space: 14 }) {
      Column({ space: 4 }) {
        Text(this.titleText)
          .fontSize(TypeScale.HEADLINE)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
        Text(this.subtitleText)
          .fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.onSurfaceVariant)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.selected) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.checkmark'))
            .fontSize(13)
            .fontColor([this.palette.onPrimary])
        }
        .width(24)
        .height(24)
        .borderRadius(12)
        .backgroundColor(this.palette.primary)
      } else {
        Stack()
          .width(24)
          .height(24)
          .borderRadius(12)
          .border({ width: 1.5, color: this.palette.divider })
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 16, bottom: 16 })
    .alignItems(VerticalAlign.Center)
    .hoverEffect(HoverEffect.Highlight)
    .onClick((): void => {
      this.onSelectLanguage(this.langCode);
    })
  }
}

@Component
struct ToolsGroupedRowItem {
  @Prop iconRes: Resource = $r('sys.symbol.gearshape');
  @Prop titleText: string = '';
  @Prop subtitleText: string = '';
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  onTapAction: () => void = (): void => {};

  build() {
    Row({ space: 14 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(this.iconRes)
          .fontSize(18)
          .fontColor([this.palette.primary])
      }
      .width(38)
      .height(38)
      .borderRadius(Radius.M)
      .backgroundColor(this.palette.primarySoft)

      Column({ space: 2 }) {
        Text(this.titleText)
          .fontSize(TypeScale.HEADLINE)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
        if (this.subtitleText.length > 0) {
          Text(this.subtitleText)
            .fontSize(TypeScale.CAPTION)
            .fontColor(this.palette.onSurfaceVariant)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(15)
        .fontColor([this.palette.onSurfaceVariant])
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
    .alignItems(VerticalAlign.Center)
    .hoverEffect(HoverEffect.Highlight)
    .onClick((): void => {
      this.onTapAction();
    })
  }
}

@Component
struct ToolsSwitchSettingRow {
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
          .fontSize(TypeScale.HEADLINE)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
        if (this.descText.length > 0) {
          Text(this.descText)
            .fontSize(TypeScale.CAPTION)
            .fontColor(this.palette.onSurfaceVariant)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Toggle({ type: ToggleType.Switch, isOn: this.isOnVal })
        .selectedColor(this.palette.primary)
        .enabled(this.settingEnabled)
        .onChange((v: boolean): void => {
          if (v !== this.isOnVal) {
            this.onToggle(v);
          }
        })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
    .backgroundColor(this.palette.card)
    .borderRadius(Radius.XL)
    .alignItems(VerticalAlign.Center)
  }
}

@Component
export struct ToolsMainView {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop @Watch('onRevisionChange') revisionTick: number = 0;
  @StorageProp('lexiTopInset') titleTopInset: number = 0;
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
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
  @State selectedWebdavFile: string = '';

  private toolsNavStack: NavPathStack = new NavPathStack();
  private store: AppStateStore = AppStateStore.getInstance();
  private core: CoreController = CoreController.getInstance();

  private showBackupFeedback(message: string): void {
    this.backupStatusMsg = message;
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 2400 });
    } catch (_err) {}
  }

  private commitWebdavInputs(): void {
    this.store.saveWebdavSettings(
      this.webdavUrlInput,
      this.webdavUserInput,
      this.webdavPassInput,
      this.webdavDirInput,
      this.webdavUseProxyToggle
    );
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
        fs.writeSync(outFile.fd, content);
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
      const file: fs.File = await fs.open(uris[0], fs.OpenMode.READ_ONLY);
      let rawText: string = '';
      try {
        const st: fs.Stat = fs.statSync(file.fd);
        const len: number = Math.min(Number(st.size ?? 0), 8 * 1024 * 1024);
        if (len > 0) {
          const buf: ArrayBuffer = new ArrayBuffer(len);
          const readBytes: number = fs.readSync(file.fd, buf);
          rawText = util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(buf, 0, readBytes));
        }
      } finally {
        await fs.close(file);
      }
      const err: string = await this.store.restoreBackupContentAsync(rawText, this.backupPassphraseInput);
      if (err.length === 0) {
        this.showBackupFeedback(isEn ? 'Restored backup successfully' : '已成功从本地备份恢复全部配置');
      } else {
        this.showBackupFeedback(err);
      }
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
    this.commitWebdavInputs();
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
    this.commitWebdavInputs();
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
    this.commitWebdavInputs();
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
    const isEn: boolean = this.selectedLocaleLang === 'en_US';
    this.commitWebdavInputs();
    this.backupBusy = true;
    this.selectedWebdavFile = fileName;
    try {
      const err: string = await this.store.restoreBackupFromWebdavAsync(fileName, this.backupPassphraseInput);
      this.showBackupFeedback(err.length === 0
        ? (isEn ? `Restored ${fileName}` : `已从云端备份 ${fileName} 恢复配置`)
        : err);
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
    return this.useWorkspace()
      ? WORKSPACE_TOOL_MAX_WIDTH
      : ResponsiveLayout.readingMaxWidth(this.windowWidthVp);
  }

  private openBackupSettings(): void {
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

  private matchesToolsSearch(zh: string, en: string, keywords: string = ''): boolean {
    const q: string = this.toolsSearchQuery.trim().toLowerCase();
    if (q.length === 0) {
      return true;
    }
    return `${zh} ${en} ${keywords}`.toLowerCase().includes(q);
  }

  private themeModeLabel(): string {
    const isEn: boolean = this.selectedLocaleLang === 'en_US';
    if (this.selectedThemeMode === 'dark') { return isEn ? 'Dark' : '深色'; }
    if (this.selectedThemeMode === 'light') { return isEn ? 'Light' : '浅色'; }
    return isEn ? 'System' : '跟随系统';
  }

  @Builder
  workspaceToolTile(
    iconRes: Resource,
    titleText: string,
    subtitleText: string,
    onTapAction: () => void
  ) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 10 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph(iconRes)
            .fontSize(18)
            .fontColor([this.palette.primary])
        }
        .width(38)
        .height(38)
        .borderRadius(Radius.M)
        .backgroundColor(this.palette.primarySoft)

        Column({ space: 4 }) {
          Text(titleText)
            .fontSize(TypeScale.BODY)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.onSurface)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(subtitleText)
            .fontSize(TypeScale.CAPTION)
            .fontColor(this.palette.onSurfaceVariant)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(13)
          .fontColor([this.palette.onSurfaceVariant])
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 12, bottom: 12 })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding(0)
    .borderRadius(Radius.XL)
    .backgroundColor(this.palette.card)
    .hoverEffect(HoverEffect.Highlight)
    .onClick((): void => {
      onTapAction();
    })
  }

  @Builder
  workspaceBrandCard() {
    Row({ space: this.useWorkspace() ? 16 : 14 }) {
      Image($r('app.media.startIcon'))
        .width(this.useWorkspace() ? 56 : 52)
        .height(this.useWorkspace() ? 56 : 52)
        .borderRadius(this.useWorkspace() ? 16 : 15)
        .draggable(false)
      Column({ space: 4 }) {
        Text(this.selectedLocaleLang === 'en_US' ? 'LexiClash' : '跃萤')
          .fontSize(TypeScale.TITLE_L)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
        Text(this.selectedLocaleLang === 'en_US'
          ? 'Open-source HarmonyOS proxy workbench.'
          : '简洁、开源、无广告的鸿蒙原生代理工作台。')
          .fontSize(this.useWorkspace() ? TypeScale.SUB : TypeScale.CAPTION)
          .minFontSize(this.useWorkspace() ? TypeScale.SUB : TypeScale.MICRO)
          .maxFontSize(this.useWorkspace() ? TypeScale.SUB : TypeScale.CAPTION)
          .maxLines(this.useWorkspace() ? 2 : 1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontColor(this.palette.onSurfaceVariant)
        Text(`Clash.Meta · v${VERSION_NAME}`)
          .fontSize(TypeScale.CAPTION)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.primaryText)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding(this.useWorkspace() ? 24 : 18)
    .backgroundColor(this.palette.primarySoft)
    .borderRadius(Radius.XXL)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  workspaceAppearanceCard() {
    Column({ space: 14 }) {
      Row({ space: 10 }) {
        SymbolGlyph($r('sys.symbol.paintbrush'))
          .fontSize(18)
          .fontColor([this.palette.primary])
        Text(I18n.t('theme', this.selectedLocaleLang))
          .fontSize(TypeScale.TITLE)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
        Blank()
        Text(this.themeModeLabel())
          .fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.onSurfaceVariant)
        Button(this.selectedLocaleLang === 'en_US' ? 'More ›' : '更多 ›', { buttonStyle: ButtonStyleMode.TEXTUAL })
          .height(30)
          .fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.primaryText)
          .onClick((): void => {
            this.openSubPage('theme');
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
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
            .onClick((): void => {
              this.selectedSeedColorId = preset.id;
              this.store.seedColorId = preset.id;
              this.store.notify();
              this.store.syncWidgetSnapshot(true);
            })
          },
          (preset: SeedPresetItem): string => `ws_seed_${preset.id}_${this.selectedSeedColorId === preset.id}`
        )
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding(this.useWorkspace() ? 22 : 18)
    .backgroundColor(this.palette.card)
    .borderRadius(this.useWorkspace() ? 24 : 26)
  }

  @Builder
  workspaceBackupCard() {
    Column({ space: 16 }) {
      Row({ space: 10 }) {
        SymbolGlyph($r('sys.symbol.icloud'))
          .fontSize(20)
          .fontColor([this.palette.primary])
        Text(I18n.t('backupRestore', this.selectedLocaleLang))
          .fontSize(TypeScale.TITLE)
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
        .lineHeight(21)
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
          .borderRadius(ResponsiveLayout.innerBlockRadius(this.windowWidthVp))
          .hoverEffect(HoverEffect.Highlight)
          .onClick((): void => {
            this.openBackupSettings();
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding(22)
    .backgroundColor(this.palette.card)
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
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
  }

  @Builder
  mainToolsHeader() {
    if (this.useWorkspace()) {
      Row({ space: 12 }) {
        Column({ space: 4 }) {
          Text(this.selectedLocaleLang === 'en_US' ? 'Tools & Settings' : '工具与设置')
            .fontSize(TypeScale.NUMBER)
            .fontWeight(FontWeight.Bold)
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
            .layoutWeight(1)
            .height(42)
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
        .height(42)
        .backgroundColor(this.palette.card)
        .borderRadius(21)

        Button(I18n.t('backupRestore', this.selectedLocaleLang))
          .id('workspace-primary-action-3')
          .height(42)
          .padding({ left: 18, right: 18 })
          .fontSize(TypeScale.SUB)
          .fontWeight(FontWeight.Medium)
          .borderRadius(21)
          .backgroundColor(this.palette.primary)
          .fontColor(this.palette.onPrimary)
          .hoverEffect(HoverEffect.Highlight)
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
      Row({ space: 10 }) {
        Text(I18n.t('tools', this.selectedLocaleLang))
          .fontSize(TypeScale.NUMBER)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
          .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 18, right: 18 })
      .alignItems(VerticalAlign.Center)
    }
  }

  @Builder
  subPageHeader(pageKey: ToolsSubPageKind) {
    Row({ space: 10 }) {
      ImmersiveBackButton({
        palette: this.palette,
        immersiveEnabled: this.selectedLiquidGlass,
        onBack: (): void => {
          this.navigateBackSubPage();
        }
      })

      Text(this.getSubPageTitle(pageKey))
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
  mainToolsBody() {
    Column({ space: 12 }) {
      Scroll() {
        Column({ space: 18 }) {
          if (this.useWorkspace() && this.bodyWidth() >= 760) {
            // LumiKit-style 2-Column Balanced Settings & Tools Workspace
            Row({ space: 20 }) {
              // Left Column: Brand Hero, Visual Appearance Picker, Core Settings, Keyboard Shortcuts
              Column({ space: 16 }) {
                if (this.toolsSearchQuery.trim().length === 0) {
                  this.workspaceBrandCard()
                }
                if (this.matchesToolsSearch('主题与外观 深色 浅色 配色 液态玻璃', 'theme appearance dark light color glass')) {
                  this.workspaceAppearanceCard()
                }

                Column() {
                  if (this.matchesToolsSearch('TUN 设置 虚拟网卡 MTU', 'tun settings stack mtu')) {
                    ToolsGroupedRowItem({
                      iconRes: $r('sys.symbol.shield_checkered'),
                      titleText: this.selectedLocaleLang === 'en_US' ? 'TUN Settings' : 'TUN 设置',
                      subtitleText: (this.revisionTick >= 0 && this.store.vpnEnabled)
                        ? (this.selectedLocaleLang === 'en_US' ? 'Active' : '已开启')
                        : (this.selectedLocaleLang === 'en_US' ? 'Off' : '未开启'),
                      palette: this.palette,
                      onTapAction: (): void => { this.openSubPage('tun'); }
                    })
                    Divider().color(this.palette.divider).strokeWidth(0.5).margin({ left: 68, right: 16 })
                  }
                  if (this.matchesToolsSearch('分应用代理 黑白名单', 'access control app routing allowlist bypass')) {
                    ToolsGroupedRowItem({
                      iconRes: $r('sys.symbol.checkmark_shield'),
                      titleText: I18n.t('accessControl', this.selectedLocaleLang),
                      subtitleText: this.selectedLocaleLang === 'en_US' ? 'Per-app allowlist / bypass' : '按应用包名控制直连或代理',
                      palette: this.palette,
                      onTapAction: (): void => { this.openSubPage('access'); }
                    })
                    Divider().color(this.palette.divider).strokeWidth(0.5).margin({ left: 68, right: 16 })
                  }
                  if (this.matchesToolsSearch('进阶与网络配置 端口 IPv6 WebRTC 嗅探', 'advanced config port ipv6 webrtc sniffer')) {
                    ToolsGroupedRowItem({
                      iconRes: $r('sys.symbol.slider_horizontal_2'),
                      titleText: I18n.t('advancedConfig', this.selectedLocaleLang),
                      subtitleText: `${this.selectedLocaleLang === 'en_US' ? 'Mixed port' : '混合端口'} ${this.store.mixedPort}`,
                      palette: this.palette,
                      onTapAction: (): void => {
                        this.portMixedInput = `${this.store.mixedPort}`;
                        this.openSubPage('advanced');
                      }
                    })
                    Divider().color(this.palette.divider).strokeWidth(0.5).margin({ left: 68, right: 16 })
                  }
                  if (this.matchesToolsSearch('常规设置 自动运行 测速链接 TCP', 'general auto run test url tcp')) {
                    ToolsGroupedRowItem({
                      iconRes: $r('sys.symbol.gearshape'),
                      titleText: I18n.t('general', this.selectedLocaleLang),
                      subtitleText: this.selectedLocaleLang === 'en_US' ? 'Startup, delay URL and TCP options' : '启动行为、测速链接与并发',
                      palette: this.palette,
                      onTapAction: (): void => {
                        this.testUrlInput = this.store.testUrl;
                        this.testUrlValid = true;
                        this.openSubPage('general');
                      }
                    })
                    Divider().color(this.palette.divider).strokeWidth(0.5).margin({ left: 68, right: 16 })
                  }
                  if (this.matchesToolsSearch('语言 中文 英文', 'language english chinese')) {
                    ToolsGroupedRowItem({
                      iconRes: $r('sys.symbol.globe_badge_heart'),
                      titleText: I18n.t('language', this.selectedLocaleLang),
                      subtitleText: this.selectedLocaleLang === 'en_US' ? 'English' : '中文简体',
                      palette: this.palette,
                      onTapAction: (): void => { this.openSubPage('language'); }
                    })
                  }
                }
                .width('100%')
                .backgroundColor(this.palette.card)
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))

                if (this.toolsSearchQuery.trim().length === 0) {
                  this.workspaceKeyboardHintsCard()
                }
              }
              .layoutWeight(1)

              // Right Column: Diagnostics & Tools 2-Col Grid, Backup & Cloud Sync Card, Privacy & About
              Column({ space: 16 }) {
                Text(this.selectedLocaleLang === 'en_US' ? 'Diagnostics & Utilities' : '网络诊断与工具')
                  .fontSize(TypeScale.TITLE)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.palette.onSurface)
                  .width('100%')
                  .padding({ left: 4 })

                Column({ space: 12 }) {
                  if (this.matchesToolsSearch(
                    'IP 纯净度检测 风险评分 原生 广播 流媒体 AI 解锁 DNS 泄漏 黑名单 邮局',
                    'ip purity quality risk fraud score native broadcast streaming chatgpt netflix dns leak dnsbl'
                  )) {
                    this.workspaceToolTile(
                      $r('sys.symbol.shield_checkered'),
                      this.selectedLocaleLang === 'en_US' ? 'IP Purity Check' : 'IP 纯净度检测',
                      this.selectedLocaleLang === 'en_US'
                        ? 'Fraud risk · Native IP · AI/Media unlocks · DNS leak & DNSBL'
                        : '欺诈风险 · 原生/广播鉴定 · 流媒体/AI 解锁 · DNS 泄漏与黑名单',
                      (): void => { this.openWorkspaceDiagnostic('ipPurity'); }
                    )
                  }

                  Row({ space: 12 }) {
                    if (this.matchesToolsSearch('实时连接 活动会话', 'live connections sockets')) {
                      Column() {
                        this.workspaceToolTile(
                          $r('sys.symbol.link'),
                          I18n.t('liveConnections', this.selectedLocaleLang),
                          `${this.store.liveConnections.length} ${this.selectedLocaleLang === 'en_US' ? 'active' : '条活动连接'}`,
                          (): void => { this.openWorkspaceDiagnostic('connections'); }
                        )
                      }.layoutWeight(1)
                    }
                    if (this.matchesToolsSearch('最近请求 流量', 'recent requests traffic')) {
                      Column() {
                        this.workspaceToolTile(
                          $r('sys.symbol.arrow_left_arrow_right'),
                          this.selectedLocaleLang === 'en_US' ? 'Requests' : '最近请求',
                          this.selectedLocaleLang === 'en_US' ? 'Inspect recent routing' : '查看请求记录与出站路径',
                          (): void => { this.openWorkspaceDiagnostic('requests'); }
                        )
                      }.layoutWeight(1)
                    }
                  }.width('100%')

                  Row({ space: 12 }) {
                    if (this.matchesToolsSearch('DNS 查询 域名解析', 'dns queries resolve')) {
                      Column() {
                        this.workspaceToolTile(
                          $r('sys.symbol.globe_badge_heart'),
                          I18n.t('dnsQueries', this.selectedLocaleLang),
                          this.selectedLocaleLang === 'en_US' ? 'System & core lookup' : '系统与内核解析诊断',
                          (): void => { this.openWorkspaceDiagnostic('dns'); }
                        )
                      }.layoutWeight(1)
                    }
                    if (this.matchesToolsSearch('规则与匹配测试 分流', 'rules matcher routing')) {
                      Column() {
                        this.workspaceToolTile(
                          $r('sys.symbol.doc_text'),
                          this.selectedLocaleLang === 'en_US' ? 'Rules' : '规则测试',
                          this.selectedLocaleLang === 'en_US' ? 'Test domain hits' : '规则总览与匹配',
                          (): void => { this.openWorkspaceDiagnostic('rules'); }
                        )
                      }.layoutWeight(1)
                    }
                  }.width('100%')

                  Row({ space: 12 }) {
                    if (this.matchesToolsSearch('外部资源 GeoIP GeoSite', 'external resources geodata')) {
                      Column() {
                        this.workspaceToolTile(
                          $r('sys.symbol.folder'),
                          I18n.t('resources', this.selectedLocaleLang),
                          this.selectedLocaleLang === 'en_US' ? 'GeoData & providers' : 'GeoData 与规则集',
                          (): void => { this.subPage = 'resources'; }
                        )
                      }.layoutWeight(1)
                    }
                    if (this.matchesToolsSearch('日志 运行日志 导出诊断', 'logs diagnostics export')) {
                      Column() {
                        this.workspaceToolTile(
                          $r('sys.symbol.doc_plaintext'),
                          I18n.t('logs', this.selectedLocaleLang),
                          this.selectedLocaleLang === 'en_US' ? 'Core events & report' : '事件过滤与诊断包',
                          (): void => { this.openWorkspaceDiagnostic('logs'); }
                        )
                      }.layoutWeight(1)
                    }
                  }.width('100%')

                  if (this.matchesToolsSearch('视频剪辑 裁剪 MP4 导出', 'video editor clip mp4')) {
                    this.workspaceToolTile(
                      $r('sys.symbol.play_circle'),
                      this.selectedLocaleLang === 'en_US' ? 'Video Trimmer' : '视频剪辑',
                      this.selectedLocaleLang === 'en_US' ? 'Trim clip · Export MP4' : '裁剪精彩片段 · MP4 导出',
                      (): void => { this.subPage = 'video'; }
                    )
                  }
                }
                .width('100%')

                if (this.matchesToolsSearch('备份与恢复 WebDAV 加密 同步', 'backup restore webdav sync')) {
                  this.workspaceBackupCard()
                }

                Text(this.selectedLocaleLang === 'en_US' ? 'Privacy & About' : '隐私与关于')
                  .fontSize(TypeScale.TITLE)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.palette.onSurface)
                  .width('100%')
                  .padding({ left: 4, top: 4 })

                Column() {
                  if (this.matchesToolsSearch('免责声明 隐私 开源', 'disclaimer privacy gpl')) {
                    ToolsGroupedRowItem({
                      iconRes: $r('sys.symbol.doc_text'),
                      titleText: I18n.t('disclaimer', this.selectedLocaleLang),
                      subtitleText: this.selectedLocaleLang === 'en_US' ? 'Local data & GPL-3.0 notice' : '本地数据存储与开源协议',
                      palette: this.palette,
                      onTapAction: (): void => { this.openSubPage('disclaimer'); }
                    })
                    Divider().color(this.palette.divider).strokeWidth(0.5).margin({ left: 68, right: 16 })
                  }
                  if (this.matchesToolsSearch('关于跃萤 版本', 'about yueying version')) {
                    ToolsGroupedRowItem({
                      iconRes: $r('sys.symbol.info_circle'),
                      titleText: I18n.t('about', this.selectedLocaleLang),
                      subtitleText: `v${VERSION_NAME}`,
                      palette: this.palette,
                      onTapAction: (): void => { this.openSubPage('about'); }
                    })
                  }
                }
                .width('100%')
                .backgroundColor(this.palette.card)
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
              }
              .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)

            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.checkmark_shield'))
                .fontSize(13)
                .fontColor([this.palette.onSurfaceVariant])
              Text(this.selectedLocaleLang === 'en_US'
                ? 'Local processing · Open source · No ads'
                : '数据保存在本机 · 开源透明 · 无广告')
                .fontSize(TypeScale.CAPTION)
                .fontColor(this.palette.onSurfaceVariant)
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding({ top: 6, bottom: 8 })
          } else {
          // Brand card & Visual Theme/Appearance picker (shared design with Tablet/2in1)
          this.workspaceBrandCard()
          this.workspaceAppearanceCard()

          // Section 1: More Tools (IP Purity, Requests, DNS, Resources, Logs — each opens its own standalone page)
          Column() {
            ToolsGroupedRowItem({
              iconRes: $r('sys.symbol.shield_checkered'),
              titleText: this.selectedLocaleLang === 'en_US' ? 'IP Purity Check' : 'IP 纯净度检测',
              subtitleText: this.selectedLocaleLang === 'en_US'
                ? 'Risk score · AI/Streaming unlocks · DNS leak & DNSBL'
                : '风险画像 · 流媒体/AI 解锁 · DNS 泄漏与黑名单',
              palette: this.palette,
              onTapAction: (): void => {
                this.subPage = 'ipPurity';
              }
            })
            Divider().color(this.palette.divider).strokeWidth(0.5).margin({ left: 68, right: 16 })
            ToolsGroupedRowItem({
              iconRes: $r('sys.symbol.arrow_left_arrow_right'),
              titleText: this.selectedLocaleLang === 'en_US' ? 'Requests' : '请求',
              subtitleText: '',
              palette: this.palette,
              onTapAction: (): void => {
                this.subPage = 'requests';
              }
            })
            Divider().color(this.palette.divider).strokeWidth(0.5).margin({ left: 68, right: 16 })
            ToolsGroupedRowItem({
              iconRes: $r('sys.symbol.globe_badge_heart'),
              titleText: I18n.t('dnsQueries', this.selectedLocaleLang),
              subtitleText: '',
              palette: this.palette,
              onTapAction: (): void => {
                this.subPage = 'dns';
              }
            })
            Divider().color(this.palette.divider).strokeWidth(0.5).margin({ left: 68, right: 16 })
            ToolsGroupedRowItem({
              iconRes: $r('sys.symbol.doc_text'),
              titleText: this.selectedLocaleLang === 'en_US' ? 'Rules & Matcher' : '规则与匹配测试',
              subtitleText: this.selectedLocaleLang === 'en_US' ? 'Inspect active rules & test domains' : '查看生效分流规则并测试域名命中',
              palette: this.palette,
              onTapAction: (): void => {
                this.subPage = 'rules';
              }
            })
            Divider().color(this.palette.divider).strokeWidth(0.5).margin({ left: 68, right: 16 })
            ToolsGroupedRowItem({
              iconRes: $r('sys.symbol.folder'),
              titleText: I18n.t('resources', this.selectedLocaleLang),
              subtitleText: '',
              palette: this.palette,
              onTapAction: (): void => {
                this.subPage = 'resources';
              }
            })
            Divider().color(this.palette.divider).strokeWidth(0.5).margin({ left: 68, right: 16 })
            ToolsGroupedRowItem({
              iconRes: $r('sys.symbol.doc_plaintext'),
              titleText: I18n.t('logs', this.selectedLocaleLang),
              subtitleText: '',
              palette: this.palette,
              onTapAction: (): void => {
                this.subPage = 'logs';
              }
            })
            Divider().color(this.palette.divider).strokeWidth(0.5).margin({ left: 68, right: 16 })
            ToolsGroupedRowItem({
              iconRes: $r('sys.symbol.play_circle'),
              titleText: '视频剪辑',
              subtitleText: '裁剪片段 · MP4 导出',
              palette: this.palette,
              onTapAction: (): void => { this.subPage = 'video'; }
            })
          }
                .width('100%')
                .backgroundColor(this.palette.card)
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))

                // Section 2: Settings (matching FlClash tools.dart _getSettingList)
                Column({ space: 8 }) {
                  Text(I18n.t('settings', this.selectedLocaleLang))
                    .fontSize(TypeScale.SUB)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.onSurfaceVariant)
                    .padding({ left: 6 })

                  Column() {
                    ToolsGroupedRowItem({
                      iconRes: $r('sys.symbol.globe_badge_heart'),
                      titleText: I18n.t('language', this.selectedLocaleLang),
                      subtitleText: this.selectedLocaleLang === 'en_US' ? 'English' : '中文简体',
                      palette: this.palette,
                      onTapAction: (): void => {
                        this.openSubPage('language');
                      }
                    })
                    Divider().color(this.palette.divider).strokeWidth(0.5).margin({ left: 68, right: 16 })
                    ToolsGroupedRowItem({
                      iconRes: $r('sys.symbol.shield_checkered'),
                      titleText: this.selectedLocaleLang === 'en_US' ? 'TUN Settings' : 'TUN 设置',
                      subtitleText: (this.revisionTick >= 0 && this.store.vpnEnabled)
                        ? (this.selectedLocaleLang === 'en_US' ? 'Active' : '已开启')
                        : (this.selectedLocaleLang === 'en_US' ? 'Off' : '未开启'),
                      palette: this.palette,
                      onTapAction: (): void => { this.openSubPage('tun'); }
                    })
                    Divider().color(this.palette.divider).strokeWidth(0.5).margin({ left: 68, right: 16 })
                    ToolsGroupedRowItem({
                      iconRes: $r('sys.symbol.checkmark_shield'),
                      titleText: I18n.t('accessControl', this.selectedLocaleLang),
                      subtitleText: '',
                      palette: this.palette,
                      onTapAction: (): void => {
                        this.openSubPage('access');
                      }
                    })
                    Divider().color(this.palette.divider).strokeWidth(0.5).margin({ left: 68, right: 16 })
                    ToolsGroupedRowItem({
                      iconRes: $r('sys.symbol.arrow_clockwise'),
                      titleText: I18n.t('backupRestore', this.selectedLocaleLang),
                      subtitleText: '',
                      palette: this.palette,
                      onTapAction: (): void => {
                        this.openBackupSettings();
                      }
                    })
                    Divider().color(this.palette.divider).strokeWidth(0.5).margin({ left: 68, right: 16 })
                    ToolsGroupedRowItem({
                      iconRes: $r('sys.symbol.slider_horizontal_2'),
                      titleText: I18n.t('advancedConfig', this.selectedLocaleLang),
                      subtitleText: '',
                      palette: this.palette,
                      onTapAction: (): void => {
                        this.portMixedInput = `${this.store.mixedPort}`;
                        this.openSubPage('advanced');
                      }
                    })
                    Divider().color(this.palette.divider).strokeWidth(0.5).margin({ left: 68, right: 16 })
                    ToolsGroupedRowItem({
                      iconRes: $r('sys.symbol.gearshape'),
                      titleText: I18n.t('general', this.selectedLocaleLang),
                      subtitleText: '',
                      palette: this.palette,
                      onTapAction: (): void => {
                        this.testUrlInput = this.store.testUrl;
                        this.testUrlValid = true;
                        this.openSubPage('general');
                      }
                    })
                  }
                  .width('100%')
                  .backgroundColor(this.palette.card)
                  .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)

                // Section 3: Other (matching FlClash tools.dart _getOtherList)
                Column({ space: 8 }) {
                  Text(I18n.t('other', this.selectedLocaleLang))
                    .fontSize(TypeScale.SUB)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette.onSurfaceVariant)
                    .padding({ left: 6 })

                  Column() {
                    ToolsGroupedRowItem({
                      iconRes: $r('sys.symbol.doc_text'),
                      titleText: I18n.t('disclaimer', this.selectedLocaleLang),
                      subtitleText: '',
                      palette: this.palette,
                      onTapAction: (): void => {
                        this.openSubPage('disclaimer');
                      }
                    })
                    Divider().color(this.palette.divider).strokeWidth(0.5).margin({ left: 68, right: 16 })
                    ToolsGroupedRowItem({
                      iconRes: $r('sys.symbol.info_circle'),
                      titleText: I18n.t('about', this.selectedLocaleLang),
                      subtitleText: VERSION_NAME,
                      palette: this.palette,
                      onTapAction: (): void => {
                        this.openSubPage('about');
                      }
                    })
                  }
                  .width('100%')
                  .backgroundColor(this.palette.card)
                  .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
          }
              }
              .width('100%')
              .constraintSize({
                maxWidth: this.useWorkspace()
                  ? WORKSPACE_MAX_WIDTH
                  : ResponsiveLayout.readingMaxWidth(this.windowWidthVp)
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

  @Builder
  subPageBody(pageKey: ToolsSubPageKind) {
    Column({ space: 12 }) {
      if (this.resolveSettingsKey(pageKey) === 'language') {
        Scroll() {
          Column({ space: 14 }) {
            Text(this.selectedLocaleLang === 'en_US'
              ? 'Choose interface display language'
              : '请选择应用界面显示语言')
              .fontSize(TypeScale.SUB)
              .fontColor(this.palette.onSurfaceVariant)
              .padding({ left: 4 })

            Column() {
              LanguageOptionRowView({
                langCode: 'zh_CN',
                titleText: '中文简体',
                subtitleText: '简体中文 (中国大陆)',
                selected: this.selectedLocaleLang === 'zh_CN',
                palette: this.palette,
                onSelectLanguage: (code: string): void => {
                  this.applyLanguageSelection(code);
                }
              })
              Divider().color(this.palette.divider).strokeWidth(0.5).margin({ left: 16, right: 16 })
              LanguageOptionRowView({
                langCode: 'en_US',
                titleText: 'English',
                subtitleText: 'English (United States)',
                selected: this.selectedLocaleLang === 'en_US',
                palette: this.palette,
                onSelectLanguage: (code: string): void => {
                  this.applyLanguageSelection(code);
                }
              })
            }
            .width('100%')
            .backgroundColor(this.palette.card)
            .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
          }
          .width('100%')
          .constraintSize({ maxWidth: this.subPageMaxWidth() })
          .padding({
            left: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
            right: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
            bottom: ResponsiveLayout.secondaryBottomPadding(this.bottomInset)
          })
          .alignItems(HorizontalAlign.Start)
        }
        .contentStartOffset(this.subPageStartOffset())
        .contentEndOffset(this.bottomInset)
        .scrollBar(this.useWorkspace() ? BarState.Auto : BarState.Off)
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
      } else if (this.resolveSettingsKey(pageKey) === 'theme') {
            Scroll() {
              Column({ space: 14 }) {
                Column({ space: 10 }) {
                  Text(this.selectedLocaleLang === 'en_US' ? 'Theme Mode' : '主题模式')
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
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .alignItems(HorizontalAlign.Start)

                Column({ space: 10 }) {
                  Text(this.selectedLocaleLang === 'en_US' ? 'Theme Color' : '主题色彩')
                    .fontSize(TypeScale.HEADLINE)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.palette.onSurface)

                  Grid() {
                    ForEach(
                      ThemeManager.SEED_PRESETS,
                      (preset: SeedPresetItem) => {
                        GridItem() {
                          Row({ space: 10 }) {
                            Circle({ width: 22, height: 22 })
                              .fill(this.palette.isDark ? preset.darkHex : preset.lightHex)
                            Text(this.selectedLocaleLang === 'en_US' ? preset.nameEn : preset.nameZh)
                              .fontSize(TypeScale.CAPTION)
                              .fontWeight(FontWeight.Medium)
                              .fontColor(this.selectedSeedColorId === preset.id ? this.palette.onPrimary : this.palette.onSurface)
                              .layoutWeight(1)
                              .maxLines(1)
                          }
                          .width('100%')
                          .padding({ left: 12, right: 12, top: 10, bottom: 10 })
                          .backgroundColor(this.selectedSeedColorId === preset.id ? this.palette.primary : this.palette.block)
                          .borderRadius(Radius.L)
                          .onClick((): void => {
                            this.selectedSeedColorId = preset.id;
                            this.store.seedColorId = preset.id;
                            this.store.notify();
                            this.store.syncWidgetSnapshot(true);
                          })
                        }
                      },
                      (preset: SeedPresetItem): string => `${preset.id}_${this.selectedSeedColorId === preset.id}_${this.selectedLocaleLang}`
                    )
                  }
                  .columnsTemplate(ResponsiveLayout.seedGridColumnsTemplate(this.windowWidthVp))
                  .columnsGap(8)
                  .rowsGap(8)
                  .height(ResponsiveLayout.isCompact(this.windowWidthVp) ? 148 : 100)
                  .width('100%')
                }
                .width('100%')
                .padding(ResponsiveLayout.cardPadding(this.windowWidthVp))
                .backgroundColor(this.palette.card)
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .alignItems(HorizontalAlign.Start)

                Column({ space: 10 }) {
                  Text(this.selectedLocaleLang === 'en_US' ? 'Color Style' : '配色风格')
                    .fontSize(TypeScale.HEADLINE)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.palette.onSurface)

                  Row({ space: 6 }) {
                    ForEach(
                      ['vivid', 'tinted', 'soft', 'monochrome'],
                      (cs: string) => {
                        Text(cs === 'vivid' ? '鲜明' : cs === 'tinted' ? '氛围' : cs === 'soft' ? '柔和' : '单色')
                          .fontSize(TypeScale.CAPTION)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.selectedColorStyle === cs ? this.palette.onPrimary : this.palette.onSurface)
                          .padding({ top: 8, bottom: 8 })
                          .backgroundColor(this.selectedColorStyle === cs ? this.palette.primary : this.palette.block)
                          .borderRadius(Radius.M)
                          .layoutWeight(1)
                          .textAlign(TextAlign.Center)
                          .onClick((): void => {
                            this.selectedColorStyle = cs as ColorStyleKind;
                            this.store.colorStyle = cs as ColorStyleKind;
                            this.store.notify();
                            this.store.syncWidgetSnapshot(true);
                          })
                      },
                      (cs: string): string => `${cs}_${this.selectedColorStyle === cs}`
                    )
                  }
                  .width('100%')
                }
                .width('100%')
                .padding(ResponsiveLayout.cardPadding(this.windowWidthVp))
                .backgroundColor(this.palette.card)
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .alignItems(HorizontalAlign.Start)

                ToolsSwitchSettingRow({
                  titleText: this.selectedLocaleLang === 'en_US' ? 'Pure Black' : '纯黑模式',
                  descText: this.selectedLocaleLang === 'en_US'
                    ? 'Use pure #000000 OLED background in dark mode'
                    : '深色模式下使用 OLED 纯黑背景',
                  isOnVal: this.selectedPureBlack,
                  palette: this.palette,
                  onToggle: (v: boolean): void => {
                    this.selectedPureBlack = v;
                    this.store.pureBlack = v;
                    this.store.notify();
                  }
                })

                ToolsSwitchSettingRow({
                  titleText: this.selectedLocaleLang === 'en_US' ? 'Liquid Glass' : '液态玻璃',
                  descText: this.selectedLocaleLang === 'en_US'
                    ? 'Immersive glass material on bars and floating controls'
                    : '顶栏按钮、滚动模糊与底栏启用沉浸光感材质',
                  isOnVal: this.selectedLiquidGlass,
                  palette: this.palette,
                  onToggle: (v: boolean): void => {
                    this.selectedLiquidGlass = v;
                    this.store.liquidGlass = v;
                    this.store.notify();
                  }
                })

                if (this.railWidth() === 0) {
                  ToolsSwitchSettingRow({
                    titleText: this.selectedLocaleLang === 'en_US' ? 'Floating Navigation Bar' : '悬浮底栏',
                    descText: this.selectedLocaleLang === 'en_US'
                      ? 'Turn off to use a full-width docked bottom bar'
                      : '关闭后切换为经典底部贴边导航栏',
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
              .width('100%')
              .constraintSize({ maxWidth: this.subPageMaxWidth() })
              .padding({
                left: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                right: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                bottom: ResponsiveLayout.secondaryBottomPadding(this.bottomInset)
              })
            }
            .contentStartOffset(this.subPageStartOffset())
            .contentEndOffset(this.bottomInset)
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
                bottom: ResponsiveLayout.secondaryBottomPadding(this.bottomInset)
              })
            }
            .contentStartOffset(this.subPageStartOffset())
            .contentEndOffset(this.bottomInset)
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
                bottom: ResponsiveLayout.secondaryBottomPadding(this.bottomInset)
              })
            }
            .contentStartOffset(this.subPageStartOffset())
            .contentEndOffset(this.bottomInset)
            .layoutWeight(1)
            .width('100%')
            .align(Alignment.Top)
          } else if (this.resolveSettingsKey(pageKey) === 'backup') {
            Scroll() {
              Column({ space: 14 }) {
                Column({ space: 10 }) {
                  Row({ space: 8 }) {
                    Text(this.selectedLocaleLang === 'en_US' ? 'Encryption Passphrase (Optional)' : '备份加密口令（可选）')
                      .fontSize(TypeScale.HEADLINE)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.palette.onSurface)
                      .layoutWeight(1)
                    Text(this.backupPassphraseInput.trim().length > 0 ? 'AES-256-GCM' : (this.selectedLocaleLang === 'en_US' ? 'Plain JSON' : '明文 JSON'))
                      .fontSize(TypeScale.MICRO)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.backupPassphraseInput.trim().length > 0 ? this.palette.primaryText : this.palette.onSurfaceVariant)
                      .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                      .backgroundColor(this.backupPassphraseInput.trim().length > 0 ? this.palette.primarySoft : this.palette.block)
                      .borderRadius(Radius.S)
                  }
                  .width('100%')

                  Text(this.selectedLocaleLang === 'en_US'
                    ? 'Leave empty for readable JSON; enter a passphrase to encrypt/decrypt backups with PBKDF2-SHA256 + AES-256-GCM. WebDAV passwords are never included in exports.'
                    : '留空导出明文 JSON；填写口令则使用 PBKDF2-SHA256 + AES-256-GCM 加密导出与解密恢复。导出的快照不包含 WebDAV 登录密码。')
                    .fontSize(TypeScale.CAPTION)
                    .fontColor(this.palette.onSurfaceVariant)
                    .lineHeight(18)

                  TextInput({
                    text: this.backupPassphraseInput,
                    placeholder: this.selectedLocaleLang === 'en_US' ? 'Optional encryption/decryption passphrase' : '可选：输入加密/解密口令'
                  })
                    .type(InputType.Password)
                    .height(42)
                    .fontSize(TypeScale.SUB)
                    .fontColor(this.palette.onSurface)
                    .placeholderColor(this.palette.onSurfaceVariant)
                    .backgroundColor(this.palette.block)
                    .borderRadius(Radius.M)
                    .onChange((val: string): void => {
                      this.backupPassphraseInput = val;
                    })
                }
                .width('100%')
                .padding(ResponsiveLayout.cardPadding(this.windowWidthVp))
                .backgroundColor(this.palette.card)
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
                  Text(this.selectedLocaleLang === 'en_US' ? 'Local File Backup' : '本地文件备份与恢复')
                    .fontSize(TypeScale.HEADLINE)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.palette.onSurface)

                  Text(this.selectedLocaleLang === 'en_US'
                    ? 'Includes profiles, override rules, favorites, app routing list, TUN/DNS settings, and theme preferences.'
                    : '包含订阅配置、覆写规则、收藏节点、分应用名单、TUN/DNS 隐私策略与外观设置。')
                    .fontSize(TypeScale.CAPTION)
                    .fontColor(this.palette.onSurfaceVariant)

                  Row({ space: 10 }) {
                    Button() {
                      Text(this.backupBusy ? '…' : (this.selectedLocaleLang === 'en_US' ? 'Export Backup' : '导出到本地'))
                        .fontSize(TypeScale.SUB)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette.onPrimary)
                    }
                    .layoutWeight(1)
                    .height(42)
                    .backgroundColor(this.palette.primary)
                    .borderRadius(Radius.L)
                    .enabled(!this.backupBusy)
                    .onClick((): void => {
                      this.exportLocalBackupAsync();
                    })

                    Button() {
                      Text(this.backupBusy ? '…' : (this.selectedLocaleLang === 'en_US' ? 'Import Backup' : '从本地恢复'))
                        .fontSize(TypeScale.SUB)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette.onSurface)
                    }
                    .layoutWeight(1)
                    .height(42)
                    .backgroundColor(this.palette.block)
                    .borderRadius(ResponsiveLayout.innerBlockRadius(this.windowWidthVp))
                    .enabled(!this.backupBusy)
                    .onClick((): void => {
                      this.importLocalBackupAsync();
                    })
                  }
                  .width('100%')
                }
                .width('100%')
                .padding(ResponsiveLayout.cardPadding(this.windowWidthVp))
                .backgroundColor(this.palette.card)
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .alignItems(HorizontalAlign.Start)

                Column({ space: 12 }) {
                  Row({ space: 8 }) {
                    Text(this.selectedLocaleLang === 'en_US' ? 'WebDAV Cloud Sync' : 'WebDAV 云同步')
                      .fontSize(TypeScale.HEADLINE)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.palette.onSurface)
                      .layoutWeight(1)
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

                  TextInput({ text: this.webdavUrlInput, placeholder: 'https://dav.jianguoyun.com/dav/' })
                    .height(42)
                    .fontSize(TypeScale.SUB)
                    .fontColor(this.palette.onSurface)
                    .placeholderColor(this.palette.onSurfaceVariant)
                    .backgroundColor(this.palette.block)
                    .borderRadius(Radius.M)
                    .onChange((val: string): void => {
                      this.webdavUrlInput = val;
                      this.store.webdavConnected = false;
                    })

                  Row({ space: 8 }) {
                    TextInput({ text: this.webdavUserInput, placeholder: this.selectedLocaleLang === 'en_US' ? 'Username' : '账号' })
                      .layoutWeight(1)
                      .height(42)
                      .fontSize(TypeScale.SUB)
                      .fontColor(this.palette.onSurface)
                      .placeholderColor(this.palette.onSurfaceVariant)
                      .backgroundColor(this.palette.block)
                      .borderRadius(Radius.M)
                      .onChange((val: string): void => {
                        this.webdavUserInput = val;
                      })

                    TextInput({ text: this.webdavDirInput, placeholder: this.selectedLocaleLang === 'en_US' ? 'Remote folder' : '远端目录' })
                      .width(120)
                      .height(42)
                      .fontSize(TypeScale.SUB)
                      .fontColor(this.palette.onSurface)
                      .placeholderColor(this.palette.onSurfaceVariant)
                      .backgroundColor(this.palette.block)
                      .borderRadius(Radius.M)
                      .onChange((val: string): void => {
                        this.webdavDirInput = val;
                      })
                  }
                  .width('100%')

                  TextInput({ text: this.webdavPassInput, placeholder: this.selectedLocaleLang === 'en_US' ? 'App Password' : '应用密码' })
                    .type(InputType.Password)
                    .height(42)
                    .fontSize(TypeScale.SUB)
                    .fontColor(this.palette.onSurface)
                    .placeholderColor(this.palette.onSurfaceVariant)
                    .backgroundColor(this.palette.block)
                    .borderRadius(Radius.M)
                    .onChange((val: string): void => {
                      this.webdavPassInput = val;
                    })

                  Row() {
                    Text(this.selectedLocaleLang === 'en_US' ? 'Route WebDAV via active proxy' : '通过当前代理同步 WebDAV')
                      .fontSize(TypeScale.SUB)
                      .fontColor(this.palette.onSurfaceVariant)
                      .layoutWeight(1)
                    Toggle({ type: ToggleType.Switch, isOn: this.webdavUseProxyToggle })
                      .selectedColor(this.palette.primary)
                      .onChange((v: boolean): void => {
                        this.webdavUseProxyToggle = v;
                      })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Row({ space: 8 }) {
                    Button() {
                      Text(this.selectedLocaleLang === 'en_US' ? 'Test' : '测试连接')
                        .fontSize(TypeScale.CAPTION)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette.onSurface)
                    }
                    .layoutWeight(1)
                    .height(40)
                    .backgroundColor(this.palette.block)
                    .borderRadius(Radius.M)
                    .enabled(!this.backupBusy)
                    .onClick((): void => {
                      this.testWebdavAsync();
                    })

                    Button() {
                      Text(this.selectedLocaleLang === 'en_US' ? 'Upload' : '上传备份')
                        .fontSize(TypeScale.CAPTION)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette.onPrimary)
                    }
                    .layoutWeight(1)
                    .height(40)
                    .backgroundColor(this.palette.primary)
                    .borderRadius(Radius.M)
                    .enabled(!this.backupBusy)
                    .onClick((): void => {
                      this.uploadWebdavAsync();
                    })

                    Button() {
                      Text(this.selectedLocaleLang === 'en_US' ? 'List' : '云端列表')
                        .fontSize(TypeScale.CAPTION)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette.primaryText)
                    }
                    .layoutWeight(1)
                    .height(40)
                    .backgroundColor(this.palette.primarySoft)
                    .borderRadius(Radius.M)
                    .enabled(!this.backupBusy)
                    .onClick((): void => {
                      this.refreshWebdavListAsync();
                    })
                  }
                  .width('100%')

                  if (this.revisionTick >= 0 && this.store.webdavBackups.length > 0) {
                    Column({ space: 6 }) {
                      Text(this.selectedLocaleLang === 'en_US'
                        ? `Cloud Backups (${this.store.webdavBackups.length})`
                        : `云端备份文件（${this.store.webdavBackups.length}）`)
                        .fontSize(TypeScale.CAPTION)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette.onSurfaceVariant)

                      ForEach(
                        this.store.webdavBackups.slice(0, 10),
                        (fileName: string) => {
                          Row({ space: 8 }) {
                            SymbolGlyph($r('sys.symbol.icloud'))
                              .fontSize(14)
                              .fontColor([this.palette.primary])
                            Text(fileName)
                              .fontSize(TypeScale.CAPTION)
                              .fontColor(this.palette.onSurface)
                              .maxLines(1)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                              .layoutWeight(1)
                            Text(this.selectedLocaleLang === 'en_US' ? 'Restore' : '恢复')
                              .fontSize(TypeScale.CAPTION)
                              .fontWeight(FontWeight.Medium)
                              .fontColor(this.palette.primaryText)
                              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                              .backgroundColor(this.palette.primarySoft)
                              .borderRadius(Radius.S)
                              .onClick((): void => {
                                this.restoreWebdavFileAsync(fileName);
                              })
                          }
                          .width('100%')
                          .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                          .backgroundColor(this.palette.block)
                          .borderRadius(Radius.M)
                          .alignItems(VerticalAlign.Center)
                        },
                        (fileName: string): string => fileName
                      )
                    }
                    .width('100%')
                    .alignItems(HorizontalAlign.Start)
                  }
                }
                .width('100%')
                .padding(ResponsiveLayout.cardPadding(this.windowWidthVp))
                .backgroundColor(this.palette.card)
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .constraintSize({ maxWidth: this.subPageMaxWidth() })
              .padding({
                left: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                right: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                bottom: ResponsiveLayout.secondaryBottomPadding(this.bottomInset)
              })
            }
            .contentStartOffset(this.subPageStartOffset())
            .contentEndOffset(this.bottomInset)
            .layoutWeight(1)
            .width('100%')
            .align(Alignment.Top)
          } else if (this.resolveSettingsKey(pageKey) === 'advanced') {
            Scroll() {
              Column({ space: 12 }) {
                Column({ space: 10 }) {
                  Text('端口')
                    .fontSize(TypeScale.HEADLINE)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.palette.onSurface)

                  Row({ space: 10 }) {
                    Text('混合端口')
                      .fontSize(TypeScale.SUB)
                      .fontColor(this.palette.onSurfaceVariant)
                      .layoutWeight(1)
                    TextInput({ text: this.portMixedInput })
                      .width(100)
                      .height(36)
                      .fontSize(TypeScale.SUB)
                      .fontColor(this.palette.onSurface)
                      .backgroundColor(this.palette.block)
                      .borderRadius(Radius.S)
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
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .alignItems(HorizontalAlign.Start)

                ToolsGroupedRowItem({
                  iconRes: $r('sys.symbol.shield_checkered'),
                  titleText: this.selectedLocaleLang === 'en_US' ? 'TUN & Special Keep-Alive' : 'TUN 与特殊场景后台保活',
                  subtitleText: this.selectedLocaleLang === 'en_US'
                    ? `Stack, MTU & KEEP_BACKGROUND_RUNNING_SPECIAL_SCENARIO (${this.revisionTick >= 0 ? this.store.getKeepAliveStatus() : 'idle'})`
                    : `协议栈、MTU 与特殊场景长时保活激活（${this.revisionTick >= 0 ? this.store.getKeepAliveStatus() : 'idle'}）`,
                  palette: this.palette,
                  onTapAction: (): void => { this.openSubPage('tun'); }
                })

                ToolsSwitchSettingRow({
                  titleText: 'IPv6',
                  descText: '关闭时拦截 IPv6；开启后通过 VPN 处理。',
                  isOnVal: this.revisionTick >= 0 ? this.store.ipv6Enabled : false,
                  palette: this.palette,
                  onToggle: (v: boolean): void => {
                    this.store.ipv6Enabled = v;
                    this.store.applyNetworkSettings();
                  }
                })

                ToolsSwitchSettingRow({
                  titleText: 'WebRTC 防泄露',
                  descText: '拦截 STUN 探测，可能影响语音、视频和 P2P 连接。',
                  isOnVal: this.revisionTick >= 0 ? this.store.blockStun : false,
                  palette: this.palette,
                  onToggle: (v: boolean): void => {
                    this.store.blockStun = v;
                    this.store.applyNetworkSettings();
                  }
                })

                ToolsSwitchSettingRow({
                  titleText: '域名嗅探',
                  descText: '',
                  isOnVal: this.revisionTick >= 0 ? this.store.snifferEnabled : false,
                  palette: this.palette,
                  onToggle: (v: boolean): void => {
                    this.store.snifferEnabled = v;
                    this.store.applyNetworkSettings();
                  }
                })
              }
              .width('100%')
              .constraintSize({ maxWidth: this.subPageMaxWidth() })
              .padding({
                left: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                right: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                bottom: ResponsiveLayout.secondaryBottomPadding(this.bottomInset)
              })
            }
            .contentStartOffset(this.subPageStartOffset())
            .contentEndOffset(this.bottomInset)
            .layoutWeight(1)
            .width('100%')
            .align(Alignment.Top)
          } else if (this.resolveSettingsKey(pageKey) === 'general') {
            Scroll() {
              Column({ space: 12 }) {
                ToolsSwitchSettingRow({
                  titleText: this.selectedLocaleLang === 'en_US' ? 'Auto Run' : '自动运行',
                  descText: this.selectedLocaleLang === 'en_US'
                    ? 'Automatically start the VPN proxy when launching the app.'
                    : '打开应用且存在有效配置时自动启动系统 VPN 代理。',
                  isOnVal: this.revisionTick >= 0 ? this.store.autoRun : false,
                  palette: this.palette,
                  onToggle: (v: boolean): void => {
                    this.store.autoRun = v;
                    this.store.notify();
                  }
                })
                ToolsSwitchSettingRow({
                  titleText: this.selectedLocaleLang === 'en_US' ? 'Unified Delay' : '统一延迟',
                  descText: this.selectedLocaleLang === 'en_US'
                    ? 'Exclude initial protocol handshake overhead for fairer latency comparisons.'
                    : '测速时排除不同协议的首次握手差异，更客观对比节点响应延迟。',
                  isOnVal: this.revisionTick >= 0 ? this.store.unifiedDelay : true,
                  palette: this.palette,
                  onToggle: (v: boolean): void => {
                    this.store.unifiedDelay = v;
                    this.store.applyNetworkSettings();
                  }
                })
                ToolsSwitchSettingRow({
                  titleText: this.selectedLocaleLang === 'en_US' ? 'TCP Concurrent' : 'TCP 并发',
                  descText: this.selectedLocaleLang === 'en_US'
                    ? 'Race TCP handshakes across all resolved IPs and use the fastest connection.'
                    : '域名解析出多个 IP 时并发发起 TCP 握手并优先使用最快通道。',
                  isOnVal: this.revisionTick >= 0 ? this.store.tcpConcurrent : true,
                  palette: this.palette,
                  onToggle: (v: boolean): void => {
                    this.store.tcpConcurrent = v;
                    this.store.applyNetworkSettings();
                  }
                })
                ToolsSwitchSettingRow({
                  titleText: this.selectedLocaleLang === 'en_US' ? 'Auto Close Connections' : '自动关闭连接',
                  descText: this.selectedLocaleLang === 'en_US'
                    ? 'Close existing connections when switching proxies or outbound mode.'
                    : '切换代理节点或出站模式时自动断开旧连接，使新策略立即生效。',
                  isOnVal: this.revisionTick >= 0 ? this.store.autoCloseConnections : true,
                  palette: this.palette,
                  onToggle: (v: boolean): void => {
                    this.store.autoCloseConnections = v;
                    this.store.notify();
                  }
                })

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
                      .height(30)
                      .fontSize(TypeScale.CAPTION)
                      .fontColor(this.palette.primaryText)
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
                    .height(42)
                    .fontSize(TypeScale.SUB)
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

                  Row({ space: 8 }) {
                    ForEach(
                      [
                        ['gstatic', 'https://www.gstatic.com/generate_204'],
                        ['Cloudflare', 'https://cp.cloudflare.com/generate_204'],
                        ['Apple', 'http://captive.apple.com/hotspot-detect.html']
                      ],
                      (preset: string[]) => {
                        Text(preset[0])
                          .fontSize(TypeScale.CAPTION)
                          .fontWeight(this.testUrlInput.trim() === preset[1] ? FontWeight.Bold : FontWeight.Medium)
                          .fontColor(this.testUrlInput.trim() === preset[1] ? this.palette.primaryText : this.palette.onSurfaceVariant)
                          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                          .borderRadius(Radius.M)
                          .backgroundColor(this.testUrlInput.trim() === preset[1] ? this.palette.primarySoft : this.palette.block)
                          .onClick((): void => {
                            this.testUrlInput = preset[1];
                            this.testUrlValid = this.store.setTestUrl(preset[1]);
                          })
                      },
                      (preset: string[]): string => `${preset[0]}_${this.testUrlInput.trim() === preset[1]}`
                    )
                  }
                  .width('100%')
                }
                .width('100%')
                .padding(ResponsiveLayout.cardPadding(this.windowWidthVp))
                .backgroundColor(this.palette.card)
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .constraintSize({ maxWidth: this.subPageMaxWidth() })
              .padding({
                left: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                right: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                bottom: ResponsiveLayout.secondaryBottomPadding(this.bottomInset)
              })
            }
            .contentStartOffset(this.subPageStartOffset())
            .contentEndOffset(this.bottomInset)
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
                    .fontSize(TypeScale.SUB)
                    .lineHeight(20)
                    .fontColor(this.palette.onSurfaceVariant)
                }
                .width('100%')
                .padding(ResponsiveLayout.cardPadding(this.windowWidthVp))
                .backgroundColor(this.palette.card)
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .alignItems(HorizontalAlign.Start)

                Column({ space: 8 }) {
                  Text('数据收集与隐私')
                    .fontSize(TypeScale.HEADLINE)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.palette.onSurface)
                  Text('本软件不会收集或上传你的订阅地址、节点信息、配置内容、访问的网站、连接记录、流量内容和日志，这些数据仅保存在你的设备本地，开发者无法获取。')
                    .fontSize(TypeScale.SUB)
                    .lineHeight(20)
                    .fontColor(this.palette.onSurfaceVariant)
                }
                .width('100%')
                .padding(ResponsiveLayout.cardPadding(this.windowWidthVp))
                .backgroundColor(this.palette.card)
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .alignItems(HorizontalAlign.Start)

                Column({ space: 8 }) {
                  Text('开源协议')
                    .fontSize(TypeScale.HEADLINE)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.palette.onSurface)
                  Text('本软件以 GPL-3.0 协议开源，你可以依该协议运行、研究、修改和分发本软件；分发本软件或其修改版本时，须同样以 GPL-3.0 协议提供源代码并保留原有的版权声明。')
                    .fontSize(TypeScale.SUB)
                    .lineHeight(20)
                    .fontColor(this.palette.onSurfaceVariant)
                }
                .width('100%')
                .padding(ResponsiveLayout.cardPadding(this.windowWidthVp))
                .backgroundColor(this.palette.card)
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .constraintSize({ maxWidth: this.subPageMaxWidth() })
              .padding({
                left: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                right: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                bottom: ResponsiveLayout.secondaryBottomPadding(this.bottomInset)
              })
            }
            .contentStartOffset(this.subPageStartOffset())
            .contentEndOffset(this.bottomInset)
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
                .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .constraintSize({ maxWidth: this.subPageMaxWidth() })
              .padding({
                left: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                right: ResponsiveLayout.horizontalPadding(this.windowWidthVp),
                bottom: ResponsiveLayout.secondaryBottomPadding(this.bottomInset)
              })
            }
            .contentStartOffset(this.subPageStartOffset())
            .contentEndOffset(this.bottomInset)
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
