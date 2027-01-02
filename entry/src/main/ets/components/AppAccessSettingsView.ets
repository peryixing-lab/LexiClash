import { ImmersiveTitleStyle } from '../common/ImmersiveTitleStyle';
import { LexiMotion } from '../common/LexiMotion';
import { PresentationStyle } from '../common/PresentationStyle';
import { pasteboard } from '@kit.BasicServicesKit';
import { readPastedText } from '../common/ClipboardPaste';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { Radius, TypeScale } from '../common/DesignTokens';
import { AppAccessControl, LexiAppAccessMode } from '../core/AppAccessControl';
import {
  AppAccessPresets,
  LexiAppPresetCategoryId,
  LexiAppPresetItem,
  LexiAppPresetItemCategory,
  LexiBundleExtractResult
} from '../core/AppAccessPresets';
import { AppAccessItem } from '../core/CoreProtocol';
import { AppStateStore } from '../store/AppStateStore';

type AppAccessListFilter = 'all' | 'selected' | 'unselected';

@Component
export struct AppAccessSettingsView {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop @Watch('syncSettings') revisionTick: number = 0;
  @State accessEnabled: boolean = false;
  @State accessMode: LexiAppAccessMode = 'blacklist';
  @State appItems: AppAccessItem[] = [];
  @State bundleInput: string = '';
  @State nameInput: string = '';
  @State presetSearch: string = '';
  @State searchInput: string = '';
  @State showPresets: boolean = true;
  @State showManualForm: boolean = false;
  @State showListMenu: boolean = false;
  @State presetCategory: LexiAppPresetCategoryId = 'all';
  @State listFilter: AppAccessListFilter = 'all';
  @State busy: boolean = false;
  @State running: boolean = false;
  @State pendingChanges: boolean = false;
  @State validationMessage: string = '';
  @State feedback: string = '';
  @State formError: string = '';
  @State english: boolean = false;
  private store: AppStateStore = AppStateStore.getInstance();

  aboutToAppear(): void {
    this.syncSettings();
  }

  syncSettings(): void {
    this.accessEnabled = this.store.accessControlEnabled;
    this.accessMode = this.store.accessControlMode;
    this.appItems = AppAccessControl.restoreEntries(this.store.appAccessList);
    this.busy = this.store.isVpnTransitioning;
    this.running = this.store.isRunning && this.store.vpnEnabled;
    this.pendingChanges = this.store.hasPendingAppAccessChanges();
    this.validationMessage = AppAccessControl.validationError(this.store.getAppAccessPolicy());
    this.english = this.store.localeLang === 'en_US';
  }

  private text(zh: string, en: string): string {
    return this.english ? en : zh;
  }

  private showToast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 1800 });
    } catch (_err) {
      // ignore
    }
  }

  private changeMode(mode: LexiAppAccessMode): void {
    if (this.busy || this.accessMode === mode) {
      return;
    }
    this.store.setAppAccessMode(mode);
    this.feedback = '';
    this.syncSettings();
  }

  private addApp(): void {
    this.formError = this.store.addAppAccessEntry(this.bundleInput, this.nameInput);
    if (this.formError.length === 0) {
      const addedName: string = this.nameInput.trim() || this.bundleInput.trim();
      this.bundleInput = '';
      this.nameInput = '';
      const msg: string = this.text(`已添加并勾选：${addedName}`, `Added and checked: ${addedName}`);
      this.feedback = msg;
      this.showToast(msg);
    }
    this.syncSettings();
  }

  private isBundleSelected(bundleName: string): boolean {
    for (let i: number = 0; i < this.appItems.length; i++) {
      if (this.appItems[i].bundleName === bundleName) {
        return this.appItems[i].isSelected;
      }
    }
    return false;
  }

  private togglePreset(item: LexiAppPresetItem): void {
    if (this.busy) {
      return;
    }
    const existing: AppAccessItem | undefined = this.appItems.find(
      (entry: AppAccessItem): boolean => entry.bundleName === item.bundleName
    );
    if (existing !== undefined) {
      this.store.setAppAccessSelected(item.bundleName, !existing.isSelected);
    } else {
      this.store.importAppAccessBatch([item]);
    }
    this.feedback = '';
    this.syncSettings();
  }

  private visiblePresets(): LexiAppPresetItem[] {
    return AppAccessPresets.listByCategory(this.presetCategory, this.presetSearch);
  }

  private categorySelectedCount(catId: LexiAppPresetCategoryId): number {
    const items: LexiAppPresetItem[] = AppAccessPresets.listByCategory(catId);
    let count: number = 0;
    for (let i: number = 0; i < items.length; i++) {
      if (this.isBundleSelected(items[i].bundleName)) {
        count++;
      }
    }
    return count;
  }

  private areAllPresetsSelected(presets: LexiAppPresetItem[]): boolean {
    if (presets.length === 0) {
      return false;
    }
    for (let i: number = 0; i < presets.length; i++) {
      if (!this.isBundleSelected(presets[i].bundleName)) {
        return false;
      }
    }
    return true;
  }

  private toggleVisiblePresets(): void {
    if (this.busy) {
      return;
    }
    const visible: LexiAppPresetItem[] = this.visiblePresets();
    if (visible.length === 0) {
      return;
    }
    if (this.areAllPresetsSelected(visible)) {
      const bundles: string[] = visible.map((item: LexiAppPresetItem): string => item.bundleName);
      const changed: number = this.store.setAppAccessBatchSelected(bundles, false);
      this.syncSettings();
      const msg: string = changed > 0
        ? this.text(`已取消勾选 ${changed} 个应用`, `Unchecked ${changed} apps`)
        : this.text('当前分类下没有已勾选应用', 'No checked apps in current view');
      this.feedback = msg;
      this.showToast(msg);
      return;
    }
    const changed: number = this.store.importAppAccessBatch(visible);
    this.syncSettings();
    const msg: string = changed > 0
      ? this.text(`已勾选 ${changed} 个应用`, `Checked ${changed} apps`)
      : this.text('当前分类应用均已勾选', 'All apps in current view are already checked');
    this.feedback = msg;
    this.showToast(msg);
  }

  private addFeaturedPresets(): void {
    if (this.busy) {
      return;
    }
    const featured: LexiAppPresetItem[] = AppAccessPresets.featuredPresets();
    const changed: number = this.store.importAppAccessBatch(featured);
    this.syncSettings();
    const msg: string = changed > 0
      ? this.text(`已勾选 ${changed} 个高频常用应用`, `Checked ${changed} essential daily apps`)
      : this.text('高频常用应用均已勾选', 'All essential daily apps are already checked');
    this.feedback = msg;
    this.showToast(msg);
  }

  private addPopularDomesticPresets(): void {
    if (this.busy) {
      return;
    }
    const domestic: LexiAppPresetItem[] = AppAccessPresets.domesticPresets();
    const changed: number = this.store.importAppAccessBatch(domestic);
    this.syncSettings();
    const msg: string = changed > 0
      ? this.text(`已勾选 ${changed} 个常用国内应用预设`, `Checked ${changed} domestic app presets`)
      : this.text('常用国内应用预设均已勾选', 'All domestic presets are already checked');
    this.feedback = msg;
    this.showToast(msg);
  }

  private unselectAllApps(): void {
    if (this.busy) {
      return;
    }
    const changed: number = this.store.setAllAppAccessSelected(false);
    this.syncSettings();
    if (changed > 0) {
      const msg: string = this.text(
        `已取消勾选 ${changed} 个应用（名单已保留）`,
        `Unchecked ${changed} apps (saved list kept)`
      );
      this.feedback = msg;
      this.showToast(msg);
    }
  }

  private selectAllSavedApps(): void {
    if (this.busy) {
      return;
    }
    const changed: number = this.store.setAllAppAccessSelected(true);
    this.syncSettings();
    const msg: string = changed > 0
      ? this.text(`已勾选名单中的 ${changed} 个应用`, `Checked ${changed} saved apps`)
      : this.text('名单中全部应用均已勾选', 'All saved apps are already checked');
    this.feedback = msg;
    this.showToast(msg);
  }

  private removeUnselectedApps(): void {
    if (this.busy) {
      return;
    }
    const removed: number = this.store.clearAppAccessList(true);
    this.syncSettings();
    const msg: string = removed > 0
      ? this.text(`已移除 ${removed} 个未勾选应用`, `Removed ${removed} unchecked apps`)
      : this.text('没有未勾选的应用', 'No unchecked apps to remove');
    this.feedback = msg;
    this.showToast(msg);
  }

  private confirmClearAllApps(): void {
    if (this.busy || this.appItems.length === 0) {
      return;
    }
    try {
      this.getUIContext().showAlertDialog(PresentationStyle.choice(this.palette, 'destructive', {
        title: this.text('清空分应用名单？', 'Clear app list?'),
        message: this.text(
          `将移除名单中的全部 ${this.appItems.length} 个应用，后续可随时重新点选或导入。`,
          `This removes all ${this.appItems.length} saved apps. You can re-add them anytime.`
        ),
        primaryButton: { value: this.text('取消', 'Cancel'), action: (): void => {} },
        secondaryButton: {
          value: this.text('清空名单', 'Clear all'),
          action: (): void => {
            const removed: number = this.store.clearAppAccessList(false);
            this.listFilter = 'all';
            this.searchInput = '';
            this.syncSettings();
            if (removed > 0) {
              const msg: string = this.text(`已清空 ${removed} 个应用`, `Cleared ${removed} apps`);
              this.feedback = msg;
              this.showToast(msg);
            }
          }
        }
      }));
    } catch (_err) {
      // ignore
    }
  }

  private async pickScreenshotForBundle(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.formError = '';
    try {
      const photoPicker: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
      const result: photoAccessHelper.PhotoSelectResult = await photoPicker.select({
        MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,
        maxSelectNumber: 1
      });
      if (result.photoUris.length === 0) {
        return;
      }
      const uri: string = result.photoUris[0];
      const extracted: LexiBundleExtractResult | null = AppAccessPresets.extractBundleFromText(uri, this.english);
      if (extracted === null) {
        this.formError = this.text(
          '未能从所选图片文件名中提取到包名，请选择应用内系统截图（文件名以 _包名.png 结尾）',
          'Could not extract a bundle name from this image filename. Pick an in-app HarmonyOS screenshot.'
        );
        this.showManualForm = true;
        return;
      }
      this.bundleInput = extracted.bundleName;
      if (extracted.suggestedLabel.length > 0 && this.nameInput.trim().length === 0) {
        this.nameInput = extracted.suggestedLabel;
      }
      this.showManualForm = true;
      const notice: string = this.text(
        `已从截图提取包名：${extracted.bundleName}`,
        `Extracted from screenshot: ${extracted.bundleName}`
      );
      this.feedback = notice;
      this.showToast(notice);
    } catch (err) {
      this.formError = this.text('无法读取所选截图：', 'Could not read screenshot: ') +
        (err instanceof Error ? err.message : String(err));
      this.showManualForm = true;
    }
  }

  private async recognizeFromClipboard(result: PasteButtonOnClickResult): Promise<void> {
    if (this.busy) {
      return;
    }
    this.formError = '';
    try {
      const raw: string = (await readPastedText(result)).trim();
      if (raw.length === 0) {
        this.formError = this.text('剪贴板为空', 'Clipboard is empty');
        return;
      }
      const batch: LexiAppPresetItem[] = AppAccessPresets.parseBatchText(raw, this.english);
      if (batch.length > 1) {
        const changed: number = this.store.importAppAccessBatch(batch);
        this.syncSettings();
        const msg: string = this.text(
          `已从剪贴板批量导入/勾选 ${changed} 个应用（识别到 ${batch.length} 个有效包名）`,
          `Imported/checked ${changed} apps from clipboard (${batch.length} valid bundle names)`
        );
        this.feedback = msg;
        this.showToast(msg);
        return;
      }
      const extracted: LexiBundleExtractResult | null = AppAccessPresets.extractBundleFromText(raw, this.english);
      if (extracted === null) {
        this.formError = this.text(
          '剪贴板中未识别到有效包名或截图文件名',
          'No valid bundle name or screenshot filename found in clipboard'
        );
        return;
      }
      this.bundleInput = extracted.bundleName;
      if (extracted.suggestedLabel.length > 0 && this.nameInput.trim().length === 0) {
        this.nameInput = extracted.suggestedLabel;
      }
      this.showManualForm = true;
      const msg: string = this.text(
        `已识别包名：${extracted.bundleName}`,
        `Detected bundle name: ${extracted.bundleName}`
      );
      this.feedback = msg;
      this.showToast(msg);
    } catch (err) {
      this.formError = this.text('读取剪贴板失败：', 'Clipboard read failed: ') +
        (err instanceof Error ? err.message : String(err));
    }
  }

  private async exportListToClipboard(): Promise<void> {
    if (this.appItems.length === 0) {
      this.showToast(this.text('当前名单为空', 'App list is empty'));
      return;
    }
    try {
      const exported: string = this.store.exportAppAccessListText();
      await pasteboard.getSystemPasteboard().setData(
        pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, exported)
      );
      const msg: string = this.text(
        `已复制 ${this.appItems.length} 个应用名单到剪贴板`,
        `Copied ${this.appItems.length} app entries to clipboard`
      );
      this.feedback = msg;
      this.showToast(msg);
    } catch (err) {
      this.feedback = this.text('复制名单失败：', 'Copy failed: ') +
        (err instanceof Error ? err.message : String(err));
    }
  }

  private categoryShortTag(category: LexiAppPresetItemCategory): string {
    if (category === 'social') { return this.text('社交', 'Social'); }
    if (category === 'finance') { return this.text('支付', 'Finance'); }
    if (category === 'media') { return this.text('影音', 'Media'); }
    if (category === 'shopping') { return this.text('生活', 'Life'); }
    if (category === 'tools') { return this.text('工具', 'Tools'); }
    return this.text('系统', 'System');
  }

  private appCategoryTag(bundleName: string): string {
    const preset: LexiAppPresetItem | null = AppAccessPresets.findPreset(bundleName);
    return preset !== null ? this.categoryShortTag(preset.category) : '';
  }

  private visibleApps(): AppAccessItem[] {
    const keyword: string = this.searchInput.trim().toLowerCase();
    return this.appItems.filter((app: AppAccessItem): boolean => {
      if (this.listFilter === 'selected' && !app.isSelected) {
        return false;
      }
      if (this.listFilter === 'unselected' && app.isSelected) {
        return false;
      }
      if (keyword.length === 0) {
        return true;
      }
      if (app.appName.toLowerCase().includes(keyword) || app.bundleName.toLowerCase().includes(keyword)) {
        return true;
      }
      const preset: LexiAppPresetItem | null = AppAccessPresets.findPreset(app.bundleName);
      return preset !== null && (
        preset.appNameZh.toLowerCase().includes(keyword) ||
        preset.appNameEn.toLowerCase().includes(keyword) ||
        (preset.keywords !== undefined && preset.keywords.toLowerCase().includes(keyword))
      );
    });
  }

  private selectedCount(): number {
    let count: number = 0;
    for (let i: number = 0; i < this.appItems.length; i++) {
      if (this.appItems[i].isSelected) {
        count++;
      }
    }
    return count;
  }

  private unselectedCount(): number {
    return this.appItems.length - this.selectedCount();
  }

  private statusSummary(): string {
    if (!this.accessEnabled) {
      return this.text('关闭后，所有应用按当前 VPN 路由接管', 'When off, VPN routes apply to all apps.');
    }
    const count: number = this.selectedCount();
    if (this.accessMode === 'whitelist') {
      return this.text(
        `白名单生效中 · 仅勾选的 ${count} 个应用进入 VPN`,
        `Allowlist · Only ${count} checked apps use VPN`
      );
    }
    return this.text(
      `黑名单生效中 · 勾选的 ${count} 个应用直连，其余走 VPN`,
      `Bypass list · ${count} checked apps connect directly`
    );
  }

  private async applySettings(): Promise<void> {
    const wasRunning: boolean = this.running;
    this.feedback = '';
    const operation: Promise<boolean> = this.store.applyAppAccessChangesAsync();
    this.syncSettings();
    const ok: boolean = await operation;
    this.feedback = ok
      ? (wasRunning ? this.text('分应用设置已应用', 'App routing applied')
        : this.text('设置已保存，下次连接 VPN 时生效', 'Saved. Changes apply the next time you connect.'))
      : this.store.lastOperationError;
    this.syncSettings();
  }

  private menuPopupOptions(content: CustomBuilder, onDismiss: () => void): CustomPopupOptions {
    const mat = ImmersiveTitleStyle.menuMaterial(this.palette, this.liquidGlassEnabled);
    const glass: boolean = ImmersiveTitleStyle.isEnabled(this.liquidGlassEnabled) && mat !== undefined;
    const options: CustomPopupOptions = {
      builder: content,
      placement: Placement.BottomRight,
      enableArrow: false,
      targetSpace: 6,
      width: 196,
      radius: Radius.XL,
      autoCancel: true,
      mask: { color: Color.Transparent },
      backgroundBlurStyle: BlurStyle.NONE,
      transition: LexiMotion.popover(this.reduceMotion),
      onStateChange: (event): void => {
        if (!event.isVisible) { onDismiss(); }
      },
      onWillDismiss: (action: DismissPopupAction): void => {
        onDismiss();
        action.dismiss();
      }
    };
    if (glass) {
      options.systemMaterial = mat;
    } else {
      options.popupColor = this.palette.card;
      options.shadow = {
        radius: 24,
        color: this.palette.isDark ? '#66000000' : '#24000000',
        offsetX: 0,
        offsetY: 8
      };
      if (mat !== undefined) {
        options.systemMaterial = mat;
      }
    }
    return options;
  }

  @Builder
  modeTab(mode: LexiAppAccessMode, label: string) {
    Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
      Text(label)
        .fontSize(TypeScale.SUB)
        .maxFontScale(1.3)
        .fontWeight(this.accessMode === mode ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.accessMode === mode ? this.palette.onSurface : this.palette.onSurfaceVariant)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .animation(LexiMotion.selection(this.reduceMotion))
    }
    .layoutWeight(1)
    .height(36)
    .responseRegion({ x: 0, y: -4, width: '100%', height: 44 })
    .padding({ left: 8, right: 8 })
    .backgroundColor(Color.Transparent)
    .borderRadius(15)
    .accessibilityText(label)
    .accessibilitySelected(this.accessMode === mode)
    .enabled(!this.busy)
    .clickEffect(LexiMotion.press(this.reduceMotion || this.busy, 'icon'))
    .onClick((): void => { this.changeMode(mode); })
  }

  @Builder
  presetCategoryChip(catId: LexiAppPresetCategoryId, zh: string, en: string) {
    Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
      Row({ space: 5 }) {
        Text(this.text(zh, en))
          .fontSize(TypeScale.SUB)
          .maxFontScale(1.3)
          .fontWeight(this.presetCategory === catId ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.presetCategory === catId ? this.palette.onPrimary : this.palette.onSurface)
        if (this.categorySelectedCount(catId) > 0) {
          Text(`${this.categorySelectedCount(catId)}`)
            .fontSize(TypeScale.MICRO)
            .fontWeight(FontWeight.Bold)
            .fontFeature('"tnum" on')
            .fontColor(this.presetCategory === catId ? this.palette.onPrimary : this.palette.primaryText)
            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
            .backgroundColor(this.presetCategory === catId
              ? '#2EFFFFFF'
              : this.palette.primarySoft)
            .borderRadius(8)
        }
      }
    }
    .height(36)
    .constraintSize({ minWidth: 44 })
    .responseRegion({ x: 0, y: -4, width: '100%', height: 44 })
    .padding({ left: 13, right: 13 })
    .backgroundColor(this.presetCategory === catId ? this.palette.primary : this.palette.block)
    .border({
      width: 0.5,
      color: this.presetCategory === catId ? Color.Transparent : this.palette.cardBorder
    })
    .borderRadius(18)
    .accessibilitySelected(this.presetCategory === catId)
    .animation(LexiMotion.selection(this.reduceMotion))
    .clickEffect(LexiMotion.press(this.reduceMotion))
    .onClick((): void => { this.presetCategory = catId; })
  }

  @Builder
  quickActionPill(label: string, tinted: boolean, destructive: boolean, onTap: () => void) {
    Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
      Text(label)
        .fontSize(TypeScale.CAPTION)
        .fontWeight(FontWeight.Medium)
        .fontFeature('"tnum" on')
        .fontColor(destructive
          ? this.palette.error
          : (tinted ? this.palette.primaryText : this.palette.onSurface))
        .maxLines(1)
    }
    .height(34)
    .constraintSize({ minWidth: 44 })
    .responseRegion({ x: 0, y: -5, width: '100%', height: 44 })
    .padding({ left: 12, right: 12 })
    .backgroundColor(destructive
      ? this.palette.errorContainer
      : (tinted ? this.palette.primarySoft : this.palette.block))
    .borderRadius(17)
    .enabled(!this.busy)
    .clickEffect(LexiMotion.press(this.reduceMotion || this.busy))
    .onClick(onTap)
  }

  @Builder
  listFilterChip(filter: AppAccessListFilter, label: string, count: number) {
    Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
      Text(`${label} ${count}`)
        .fontSize(TypeScale.CAPTION)
        .fontFeature('"tnum" on')
        .fontWeight(this.listFilter === filter ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.listFilter === filter ? this.palette.onPrimary : this.palette.onSurface)
        .maxLines(1)
    }
    .height(34)
    .constraintSize({ minWidth: 44 })
    .responseRegion({ x: 0, y: -5, width: '100%', height: 44 })
    .padding({ left: 12, right: 12 })
    .backgroundColor(this.listFilter === filter ? this.palette.primary : this.palette.block)
    .borderRadius(17)
    .accessibilitySelected(this.listFilter === filter)
    .animation(LexiMotion.selection(this.reduceMotion))
    .clickEffect(LexiMotion.press(this.reduceMotion))
    .onClick((): void => { this.listFilter = filter; })
  }

  @Builder
  popoverRow(glyph: Resource, label: string, destructive: boolean, enabled: boolean, onTap: () => void) {
    Row({ space: 10 }) {
      SymbolGlyph(glyph)
        .fontSize(15)
        .fontColor([destructive ? this.palette.error : this.palette.onSurfaceVariant])
      Text(label)
        .fontSize(TypeScale.SUB)
        .fontWeight(FontWeight.Medium)
        .fontColor(destructive ? this.palette.error : this.palette.onSurface)
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .height(44)
    .padding({ left: 14, right: 14 })
    .alignItems(VerticalAlign.Center)
    .opacity(enabled ? 1 : 0.42)
    .enabled(enabled)
    .stateStyles({
      normal: { .backgroundColor(Color.Transparent) },
      pressed: { .backgroundColor(this.palette.block) }
    })
    .clickEffect(LexiMotion.press(this.reduceMotion || !enabled, 'row'))
    .onClick(onTap)
  }

  @Builder
  listMenuContent() {
    Column({ space: 0 }) {
      this.popoverRow(
        $r('sys.symbol.checkmark'),
        this.text('全部勾选', 'Check all'),
        false,
        !this.busy && this.unselectedCount() > 0,
        (): void => {
          this.showListMenu = false;
          this.selectAllSavedApps();
        }
      )
      Row() { Divider().strokeWidth(0.5).color(this.palette.divider) }
        .width('100%').padding({ left: 40, right: 0 })
      this.popoverRow(
        $r('sys.symbol.xmark'),
        this.text('全部取消勾选', 'Uncheck all'),
        false,
        !this.busy && this.selectedCount() > 0,
        (): void => {
          this.showListMenu = false;
          this.unselectAllApps();
        }
      )
      Row() { Divider().strokeWidth(0.5).color(this.palette.divider) }
        .width('100%').padding({ left: 40, right: 0 })
      this.popoverRow(
        $r('sys.symbol.trash'),
        this.text('移除未勾选应用', 'Remove unchecked'),
        false,
        !this.busy && this.unselectedCount() > 0,
        (): void => {
          this.showListMenu = false;
          this.removeUnselectedApps();
        }
      )
      Row() { Divider().strokeWidth(0.5).color(this.palette.divider) }
        .width('100%').padding({ left: 40, right: 0 })
      this.popoverRow(
        $r('sys.symbol.trash'),
        this.text('清空整个名单', 'Clear all'),
        true,
        !this.busy && this.appItems.length > 0,
        (): void => {
          this.showListMenu = false;
          this.confirmClearAllApps();
        }
      )
    }
    .width('100%')
    .padding({ top: 6, bottom: 6 })
  }

  build() {
    Column({ space: 12 }) {
      // Card 1: Master Switch + Sliding Mode Selector + Quick Apply Banner
      Column({ space: 12 }) {
        Row({ space: 12 }) {
          Column({ space: 4 }) {
            Text(this.text('启用分应用代理', 'Enable app routing'))
              .fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface)
            Text(this.statusSummary())
              .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.accessEnabled })
            .selectedColor(this.palette.primary)
            .systemMaterial(ImmersiveTitleStyle.controlMaterial(this.liquidGlassEnabled))
            .accessibilityText(this.text('启用分应用代理', 'Enable app routing')).enabled(!this.busy)
            .onChange((nextEnabled: boolean): void => {
              this.store.setAppAccessEnabled(nextEnabled);
              this.feedback = '';
              this.syncSettings();
            })
        }.width('100%').alignItems(VerticalAlign.Center)

        Divider().strokeWidth(0.5).color(this.palette.divider)

        Stack({ alignContent: Alignment.Start }) {
          Row()
            .width('50%')
            .height(36)
            .borderRadius(15)
            .backgroundColor(this.palette.isDark ? this.palette.inset : this.palette.card)
            .border({ width: 0.5, color: this.palette.cardBorder })
            .shadow({
              radius: 6,
              color: this.palette.isDark ? '#38000000' : '#14000000',
              offsetX: 0,
              offsetY: 1.5
            })
            .translate({ x: LexiMotion.indicatorOffset(this.accessMode === 'blacklist' ? 1 : 0) })
            .animation(LexiMotion.tabSelection(this.reduceMotion))
            .hitTestBehavior(HitTestMode.None)
            .accessibilityLevel('no')
          Row({ space: 0 }) {
            this.modeTab('whitelist', this.text('白名单模式', 'Allowlist'))
            this.modeTab('blacklist', this.text('黑名单模式', 'Bypass list'))
          }
          .width('100%')
          .height(36)
        }
        .width('100%')
        .height(42)
        .padding(3)
        .backgroundColor(this.palette.block)
        .borderRadius(18)

        Text(this.accessMode === 'whitelist'
          ? this.text('只有勾选的应用进入 VPN，其他应用直连（至少勾选 1 个应用）。',
            'Only checked apps use the VPN. All others connect directly (check at least 1 app).')
          : this.text('勾选的应用直连，其余应用进入 VPN。留空时，所有应用都进入 VPN。',
            'Checked apps connect directly. All others use the VPN. Leave empty to route all apps.'))
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)

        if (this.validationMessage.length > 0) {
          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.exclamationmark_triangle_fill'))
              .fontSize(14).fontColor([this.palette.onErrorContainer])
            Text(this.validationMessage)
              .fontSize(TypeScale.CAPTION).fontColor(this.palette.onErrorContainer).layoutWeight(1)
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 9, bottom: 9 })
          .backgroundColor(this.palette.errorContainer)
          .borderRadius(Radius.M)
          .transition(LexiMotion.panel(this.reduceMotion))
        } else if (this.running && this.pendingChanges) {
          Row({ space: 10 }) {
            Text(this.text('有未应用的分应用修改', 'Pending app-routing changes'))
              .fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
              .fontColor(this.palette.primaryText).layoutWeight(1)
            Button(this.busy ? this.text('应用中…', 'Applying…') : this.text('立即应用', 'Apply'))
              .height(32)
              .responseRegion({ x: -4, y: -6, width: '100%', height: 44 })
              .padding({ left: 13, right: 13 })
              .fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Bold)
              .fontColor(this.palette.onPrimary)
              .backgroundColor(this.palette.primary)
              .borderRadius(16)
              .enabled(!this.busy)
              .clickEffect(LexiMotion.press(this.reduceMotion || this.busy))
              .onClick((): void => { this.applySettings(); })
          }
          .width('100%')
          .padding({ left: 12, right: 10, top: 8, bottom: 8 })
          .backgroundColor(this.palette.primarySoft)
          .borderRadius(Radius.M)
          .alignItems(VerticalAlign.Center)
          .transition(LexiMotion.panel(this.reduceMotion))
        }
      }
      .alignItems(HorizontalAlign.Start).width('100%').padding(16)
      .backgroundColor(this.palette.card)
      .border({ width: 0.5, color: this.palette.cardBorder }).borderRadius(Radius.XL)

      // Card 2: Curated HarmonyOS App Presets Picker
      Column({ space: 10 }) {
        Row({ space: 8 }) {
          Column({ space: 3 }) {
            Row({ space: 6 }) {
              Text(this.text('常用应用', 'Common HarmonyOS apps'))
                .fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface)
              Text(`${this.categorySelectedCount('all')}/${AppAccessPresets.PRESETS.length}`)
                .fontSize(TypeScale.MICRO).fontWeight(FontWeight.Bold).fontFeature('"tnum" on')
                .fontColor(this.categorySelectedCount('all') > 0 ? this.palette.primaryText : this.palette.onSurfaceVariant)
                .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                .backgroundColor(this.categorySelectedCount('all') > 0 ? this.palette.primarySoft : this.palette.block)
                .borderRadius(9)
            }.alignItems(VerticalAlign.Center)
            Text(this.text('点选即加入名单并勾选，支持按分类或拼音缩写快速筛选。',
              'Tap to add & select. Filter by category, name, shorthand, or bundle ID.'))
              .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)

          Button(this.showPresets ? this.text('收起', 'Hide') : this.text('展开', 'Show'))
            .fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium).fontColor(this.palette.primaryText)
            .height(34).padding({ left: 12, right: 12 })
            .responseRegion({ x: 0, y: -5, width: '100%', height: 44 })
            .backgroundColor(this.palette.primarySoft).borderRadius(17)
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .accessibilitySelected(this.showPresets)
            .onClick((): void => {
              LexiMotion.disclose(this.getUIContext(), this.reduceMotion, (): void => {
                this.showPresets = !this.showPresets;
              });
            })
        }.width('100%').padding({ left: 16, right: 16 }).alignItems(VerticalAlign.Center)

        if (this.showPresets) {
          Column({ space: 10 }) {
            Row() {
              Search({
                value: this.presetSearch,
                placeholder: this.text('搜常见应用、缩写或包名（如 微信 / pdd / 银行）', 'Search presets (e.g. WeChat / bank / wps)')
              })
                .enableKeyboardOnFocus(false)
                .height(38).margin(0).borderRadius(19)
                .backgroundColor(this.palette.block)
                .fontColor(this.palette.onSurface)
                .placeholderColor(this.palette.onSurfaceVariant)
                .searchIcon({ color: this.palette.onSurfaceVariant })
                .onChange((input: string): void => { this.presetSearch = input; })
            }.width('100%').padding({ left: 16, right: 16 })

            List({ space: 8 }) {
              ListItem() { this.presetCategoryChip('all', '全部', 'All') }
              ListItem() { this.presetCategoryChip('social', '社交通讯', 'Social') }
              ListItem() { this.presetCategoryChip('finance', '支付银行', 'Finance') }
              ListItem() { this.presetCategoryChip('media', '影音阅读', 'Media') }
              ListItem() { this.presetCategoryChip('shopping', '购物出行', 'Life & Travel') }
              ListItem() { this.presetCategoryChip('tools', '办公工具', 'Tools') }
              ListItem() { this.presetCategoryChip('system', '系统应用', 'System') }
            }
            .listDirection(Axis.Horizontal)
            .alignListItem(ListItemAlign.Center)
            .scrollBar(BarState.Off)
            .contentStartOffset(16)
            .contentEndOffset(16)
            .width('100%')
            .height(42)

            List({ space: 8 }) {
              if (this.visiblePresets().length > 0) {
                ListItem() {
                  this.quickActionPill(
                    this.areAllPresetsSelected(this.visiblePresets())
                      ? this.text(
                        (this.presetSearch.trim().length > 0 ? '取消当前' : '取消本类') +
                          ` (${this.visiblePresets().length})`,
                        `Uncheck (${this.visiblePresets().length})`
                      )
                      : this.text(
                        (this.presetSearch.trim().length > 0 ? '全选当前' : '全选本类') +
                          ` (${this.visiblePresets().length})`,
                        `Select all (${this.visiblePresets().length})`
                      ),
                    true,
                    false,
                    (): void => { this.toggleVisiblePresets(); }
                  )
                }
              }
              ListItem() {
                this.quickActionPill(
                  this.text(
                    `高频精选 (${AppAccessPresets.featuredPresets().length})`,
                    `Essentials (${AppAccessPresets.featuredPresets().length})`
                  ),
                  false,
                  false,
                  (): void => { this.addFeaturedPresets(); }
                )
              }
              ListItem() {
                this.quickActionPill(
                  this.text(
                    `全部国内 (${AppAccessPresets.domesticPresets().length})`,
                    `All domestic (${AppAccessPresets.domesticPresets().length})`
                  ),
                  false,
                  false,
                  (): void => { this.addPopularDomesticPresets(); }
                )
              }
              if (this.selectedCount() > 0) {
                ListItem() {
                  this.quickActionPill(
                    this.text('全不选', 'Uncheck all'),
                    false,
                    true,
                    (): void => { this.unselectAllApps(); }
                  )
                }
              }
            }
            .listDirection(Axis.Horizontal)
            .alignListItem(ListItemAlign.Center)
            .scrollBar(BarState.Off)
            .contentStartOffset(16)
            .contentEndOffset(16)
            .width('100%')
            .height(40)

            if (this.visiblePresets().length === 0) {
              Row({ space: 10 }) {
                Text(this.text('没有匹配的常用应用', 'No matching presets'))
                  .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant).layoutWeight(1)
                Button(this.text('清空搜索', 'Clear'))
                  .height(34)
                  .responseRegion({ x: 0, y: -5, width: '100%', height: 44 })
                  .padding({ left: 12, right: 12 })
                  .fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.primaryText)
                  .backgroundColor(this.palette.primarySoft)
                  .borderRadius(17)
                  .onClick((): void => {
                    this.presetSearch = '';
                    this.presetCategory = 'all';
                  })
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 6, bottom: 6 })
              .alignItems(VerticalAlign.Center)
            } else {
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(
                  this.visiblePresets(),
                  (preset: LexiAppPresetItem) => {
                    Row({ space: 5 }) {
                      if (this.isBundleSelected(preset.bundleName)) {
                        SymbolGlyph($r('sys.symbol.checkmark'))
                          .fontSize(11)
                          .fontWeight(FontWeight.Bold)
                          .fontColor([this.palette.onPrimary])
                      }
                      Text(AppAccessPresets.displayName(preset, this.english))
                        .fontSize(TypeScale.CAPTION)
                        .fontWeight(this.isBundleSelected(preset.bundleName) ? FontWeight.Bold : FontWeight.Medium)
                        .fontColor(this.isBundleSelected(preset.bundleName)
                          ? this.palette.onPrimary : this.palette.onSurface)
                        .maxLines(1)
                    }
                    .height(36)
                    .responseRegion({ x: 0, y: -4, width: '100%', height: 44 })
                    .padding({ left: 11, right: 12 })
                    .margin({ right: 7, bottom: 8 })
                    .borderRadius(18)
                    .backgroundColor(this.isBundleSelected(preset.bundleName)
                      ? this.palette.primary : this.palette.block)
                    .border({
                      width: 0.5,
                      color: this.isBundleSelected(preset.bundleName) ? Color.Transparent : this.palette.cardBorder
                    })
                    .accessibilityGroup(true)
                    .accessibilitySelected(this.isBundleSelected(preset.bundleName))
                    .accessibilityText(AppAccessPresets.displayName(preset, this.english))
                    .clickEffect(LexiMotion.press(this.reduceMotion || this.busy, 'row'))
                    .onClick((): void => { this.togglePreset(preset); })
                  },
                  (preset: LexiAppPresetItem): string =>
                    `preset_${preset.bundleName}_${this.isBundleSelected(preset.bundleName)}_${this.english}`
                )
              }.width('100%').padding({ left: 16, right: 16 })
            }

            Text(this.text('预设包名按 HarmonyOS NEXT 常见版本整理，若个别应用未命中可通过下方「从截图识别」核准。',
              'Presets use common HarmonyOS NEXT bundle IDs. Use Screenshot below to verify an exact bundle ID.'))
              .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
              .width('100%').padding({ left: 16, right: 16 })
          }
          .width('100%')
          .transition(LexiMotion.panel(this.reduceMotion))
        }
      }
      .alignItems(HorizontalAlign.Start).width('100%').padding({ top: 16, bottom: 16 })
      .backgroundColor(this.palette.card)
      .border({ width: 0.5, color: this.palette.cardBorder }).borderRadius(Radius.XL).clip(true)

      // Card 3: Quick Import (Screenshot / Clipboard) + Collapsible Manual Add Form
      Column({ space: 10 }) {
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text(this.text('添加其他应用', 'Add other apps'))
              .fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface)
            Text(this.text('选取应用内截图自动提取包名，或从剪贴板批量导入名单。',
              'Auto-extract from an in-app screenshot, or batch import from clipboard.'))
              .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)

          Button(this.showManualForm ? this.text('收起输入', 'Hide form') : this.text('手动输入', 'Manual'))
            .fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium).fontColor(this.palette.onSurface)
            .height(34).padding({ left: 12, right: 12 })
            .responseRegion({ x: 0, y: -5, width: '100%', height: 44 })
            .backgroundColor(this.palette.block).borderRadius(17)
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .accessibilitySelected(this.showManualForm)
            .onClick((): void => {
              LexiMotion.disclose(this.getUIContext(), this.reduceMotion, (): void => {
                this.showManualForm = !this.showManualForm;
              });
            })
        }.width('100%').alignItems(VerticalAlign.Center)

        Row({ space: 8 }) {
          Button({ type: ButtonType.Capsule, buttonStyle: ButtonStyleMode.TEXTUAL }) {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.line_viewfinder'))
                .fontSize(15).fontColor([this.palette.primaryText])
              Text(this.text('从截图识别', 'Screenshot'))
                .fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
                .fontColor(this.palette.primaryText).maxLines(1)
            }
          }
          .layoutWeight(1).height(44)
          .backgroundColor(this.palette.primarySoft)
          .enabled(!this.busy)
          .clickEffect(LexiMotion.press(this.reduceMotion || this.busy))
          .onClick((): void => { this.pickScreenshotForBundle(); })

          Row() {
            PasteButton({ icon: PasteIconStyle.LINES, text: PasteDescription.PASTE, buttonType: ButtonType.Capsule })
              .width('100%').height(44).fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
              .fontColor(this.palette.onSurface).iconColor(this.palette.onSurface).backgroundColor(this.palette.block)
              .enabled(!this.busy)
              .onClick((_event: ClickEvent, result: PasteButtonOnClickResult): void => {
                if (result === PasteButtonOnClickResult.SUCCESS) {
                  this.recognizeFromClipboard(result);
                } else {
                  this.formError = this.text('剪贴板临时授权未通过，请展开手动输入粘贴包名',
                    'Paste access denied. Expand Manual to paste the bundle name.');
                  this.showManualForm = true;
                }
              })
          }.layoutWeight(1)
        }.width('100%')

        if (this.showManualForm || this.bundleInput.length > 0 || this.formError.length > 0) {
          Column({ space: 8 }) {
            Divider().strokeWidth(0.5).color(this.palette.divider).margin({ top: 2, bottom: 2 })
            Text(this.text('应用包名', 'Bundle name'))
              .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
            TextInput({ placeholder: 'com.example.app', text: this.bundleInput })
              .height(44).borderRadius(Radius.M).backgroundColor(this.palette.block)
              .accessibilityText(this.text('应用包名', 'Bundle name'))
              .maxLength(128).fontColor(this.palette.onSurface).enabled(!this.busy)
              .onChange((input: string): void => { this.bundleInput = input; })
            Text(this.text('应用名称（可选）', 'App label (optional)'))
              .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
            TextInput({ placeholder: this.text('输入名称', 'Enter a label'), text: this.nameInput })
              .height(44).borderRadius(Radius.M).backgroundColor(this.palette.block)
              .accessibilityText(this.text('应用名称（可选）', 'App label (optional)'))
              .maxLength(64).fontColor(this.palette.onSurface).enabled(!this.busy)
              .onChange((input: string): void => { this.nameInput = input; })
            Button(this.text('添加并勾选', 'Add and check'))
              .width('100%').height(44).borderRadius(Radius.L)
              .backgroundColor(this.palette.primary).fontColor(this.palette.onPrimary)
              .enabled(!this.busy && this.bundleInput.trim().length > 0)
              .clickEffect(LexiMotion.press(this.reduceMotion || this.busy))
              .onClick((): void => { this.addApp(); })
            if (this.formError.length > 0) {
              Text(this.formError).fontSize(TypeScale.CAPTION).fontColor(this.palette.error)
            }
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .transition(LexiMotion.panel(this.reduceMotion))
        }
      }
      .alignItems(HorizontalAlign.Start).width('100%').padding(16)
      .backgroundColor(this.palette.card)
      .border({ width: 0.5, color: this.palette.cardBorder }).borderRadius(Radius.XL)

      // Card 4: Managed Saved List (Apple-HIG Inset Grouped List)
      Column({ space: 10 }) {
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Row({ space: 6 }) {
              Text(this.text('已添加名单', 'Saved list'))
                .fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface)
              Text(`${this.selectedCount()}/${this.appItems.length}`)
                .fontSize(TypeScale.MICRO).fontWeight(FontWeight.Bold).fontFeature('"tnum" on')
                .fontColor(this.selectedCount() > 0 ? this.palette.primaryText : this.palette.onSurfaceVariant)
                .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                .backgroundColor(this.selectedCount() > 0 ? this.palette.primarySoft : this.palette.block)
                .borderRadius(9)
            }.alignItems(VerticalAlign.Center)
            Text(this.text(`已勾选 ${this.selectedCount()} 个，上限 256 个`,
              `${this.selectedCount()} checked, up to 256`))
              .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)

          if (this.appItems.length > 0) {
            Button(this.text('复制', 'Copy'))
              .fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium).fontColor(this.palette.primaryText)
              .height(34).padding({ left: 12, right: 12 })
              .responseRegion({ x: 0, y: -5, width: '100%', height: 44 })
              .backgroundColor(this.palette.primarySoft).borderRadius(17)
              .clickEffect(LexiMotion.press(this.reduceMotion))
              .onClick((): void => { this.exportListToClipboard(); })

            Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
              SymbolGlyph($r('sys.symbol.dot_grid_2x2'))
                .fontSize(15).fontColor([this.palette.onSurface])
            }
            .width(34).height(34).padding(0)
            .responseRegion({ x: -5, y: -5, width: 44, height: 44 })
            .backgroundColor(this.showListMenu ? this.palette.primarySoft : this.palette.block)
            .accessibilityText(this.text('批量管理名单', 'Manage list'))
            .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
            .onClick((): void => { this.showListMenu = !this.showListMenu; })
            .bindPopup(this.showListMenu, this.menuPopupOptions(
              (): void => { this.listMenuContent(); },
              (): void => { this.showListMenu = false; }
            ))
          }
        }.width('100%').padding({ left: 16, right: 16 }).alignItems(VerticalAlign.Center)

        if (this.appItems.length === 0) {
          Text(this.text('尚未添加应用。轻点上方「常用应用」或一键选择「高频精选」即可开始。',
            'No apps added yet. Tap any preset above or use Essentials to get started.'))
            .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
            .padding({ left: 16, right: 16, top: 4, bottom: 8 })
            .width('100%')
        } else {
          List({ space: 8 }) {
            ListItem() { this.listFilterChip('all', this.text('全部', 'All'), this.appItems.length) }
            ListItem() { this.listFilterChip('selected', this.text('已勾选', 'Checked'), this.selectedCount()) }
            ListItem() { this.listFilterChip('unselected', this.text('未勾选', 'Unchecked'), this.unselectedCount()) }
          }
          .listDirection(Axis.Horizontal)
          .alignListItem(ListItemAlign.Center)
          .scrollBar(BarState.Off)
          .contentStartOffset(16)
          .contentEndOffset(16)
          .width('100%')
          .height(40)

          if (this.appItems.length > 5 || this.searchInput.length > 0) {
            Row() {
              Search({
                value: this.searchInput,
                placeholder: this.text('在名单中搜索名称或包名', 'Filter saved list by name or bundle')
              })
                .enableKeyboardOnFocus(false)
                .height(38).margin(0).borderRadius(19)
                .backgroundColor(this.palette.block).fontColor(this.palette.onSurface)
                .placeholderColor(this.palette.onSurfaceVariant)
                .searchIcon({ color: this.palette.onSurfaceVariant })
                .onChange((input: string): void => { this.searchInput = input; })
            }.width('100%').padding({ left: 16, right: 16 })
          }

          if (this.visibleApps().length === 0) {
            Text(this.text('当前筛选下没有匹配的应用', 'No matching apps in this filter'))
              .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
              .padding({ left: 16, right: 16, top: 8, bottom: 8 })
              .width('100%')
          } else {
            Column({ space: 0 }) {
              ForEach(
                this.visibleApps(),
                (app: AppAccessItem, index: number) => {
                  Column({ space: 0 }) {
                    if (index > 0) {
                      Row() {
                        Divider().strokeWidth(0.5).color(this.palette.divider)
                      }.width('100%').padding({ left: 50, right: 16 })
                    }
                    Row({ space: 10 }) {
                      Row({ space: 12 }) {
                        Stack({ alignContent: Alignment.Center }) {
                          if (app.isSelected) {
                            SymbolGlyph($r('sys.symbol.checkmark'))
                              .fontSize(12).fontWeight(FontWeight.Bold)
                              .fontColor([this.palette.onPrimary])
                          }
                        }
                        .width(22).height(22).borderRadius(11)
                        .backgroundColor(app.isSelected ? this.palette.primary : Color.Transparent)
                        .border({
                          width: app.isSelected ? 0 : 1.5,
                          color: app.isSelected ? Color.Transparent : this.palette.tertiaryInk
                        })

                        Column({ space: 2 }) {
                          Row({ space: 6 }) {
                            Text(app.appName)
                              .fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium)
                              .fontColor(app.isSelected ? this.palette.onSurface : this.palette.onSurfaceVariant)
                              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                              .constraintSize({ maxWidth: '75%' })
                            if (this.appCategoryTag(app.bundleName).length > 0) {
                              Text(this.appCategoryTag(app.bundleName))
                                .fontSize(TypeScale.MICRO).fontWeight(FontWeight.Medium)
                                .fontColor(this.palette.onSurfaceVariant)
                                .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                                .backgroundColor(this.palette.block)
                                .borderRadius(6)
                            }
                          }.alignItems(VerticalAlign.Center)
                          Text(app.bundleName)
                            .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
                            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                            .copyOption(CopyOptions.LocalDevice)
                        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                      }
                      .layoutWeight(1)
                      .constraintSize({ minHeight: 54 })
                      .padding({ left: 16, top: 9, bottom: 9 })
                      .alignItems(VerticalAlign.Center)
                      .accessibilityGroup(true)
                      .accessibilitySelected(app.isSelected)
                      .accessibilityText(app.appName)
                      .enabled(!this.busy)
                      .clickEffect(LexiMotion.press(this.reduceMotion || this.busy, 'row'))
                      .onClick((): void => {
                        this.store.setAppAccessSelected(app.bundleName, !app.isSelected);
                        this.feedback = '';
                        this.syncSettings();
                      })

                      Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
                        SymbolGlyph($r('sys.symbol.trash'))
                          .fontSize(15).fontColor([this.palette.onSurfaceVariant])
                      }
                      .width(34).height(34).padding(0)
                      .margin({ right: 10 })
                      .responseRegion({ x: -5, y: -5, width: 44, height: 44 })
                      .backgroundColor(Color.Transparent)
                      .accessibilityText(this.text('移除 ', 'Remove ') + app.appName)
                      .enabled(!this.busy)
                      .clickEffect(LexiMotion.press(this.reduceMotion || this.busy, 'icon'))
                      .onClick((): void => {
                        this.store.removeAppAccessEntry(app.bundleName);
                        this.feedback = '';
                        this.syncSettings();
                      })
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)
                  }.width('100%')
                },
                (app: AppAccessItem, index: number): string =>
                  `${app.bundleName}_${app.isSelected}_${index === 0 ? 0 : 1}_${this.english}`
              )
            }.width('100%')
          }
        }
      }
      .alignItems(HorizontalAlign.Start).width('100%').padding({ top: 16, bottom: 10 })
      .backgroundColor(this.palette.card)
      .border({ width: 0.5, color: this.palette.cardBorder }).borderRadius(Radius.XL).clip(true)

      // Footer Apply Status & Action
      Text(this.running
        ? (this.pendingChanges ? this.text('有未应用的修改，点击下方按钮将短暂断开并重连 VPN。',
          'Changes are pending. Applying briefly disconnects and reconnects the VPN.')
          : this.text('当前连接已使用这些分应用设置', 'The current connection uses these app-routing settings.'))
        : this.text('设置自动保存，下次连接 VPN 时生效', 'Changes are saved automatically and apply the next time you connect.'))
        .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).width('100%')
        .padding({ left: 4, right: 4 })

      Button(this.busy ? this.text('正在连接…', 'Connecting…')
        : (this.running ? this.text('应用并重连', 'Apply and reconnect') : this.text('立即保存', 'Save now')))
        .width('100%').height(46).borderRadius(Radius.L).fontColor(this.palette.onPrimary).backgroundColor(this.palette.primary)
        .enabled(!this.busy && this.validationMessage.length === 0 && (!this.running || this.pendingChanges))
        .clickEffect(LexiMotion.press(this.reduceMotion || this.busy))
        .onClick((): void => { this.applySettings(); })

      if (this.feedback.length > 0) {
        Text(this.feedback).fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
          .width('100%').padding({ left: 4, right: 4 })
      }
    }.width('100%')
  }
}
