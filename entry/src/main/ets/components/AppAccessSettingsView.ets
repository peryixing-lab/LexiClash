import { pasteboard } from '@kit.BasicServicesKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { Radius, TypeScale } from '../common/DesignTokens';
import { AppAccessControl, LexiAppAccessMode } from '../core/AppAccessControl';
import {
  AppAccessPresets,
  LexiAppPresetCategoryId,
  LexiAppPresetItem,
  LexiBundleExtractResult
} from '../core/AppAccessPresets';
import { AppAccessItem } from '../core/CoreProtocol';
import { AppStateStore } from '../store/AppStateStore';

@Component
export struct AppAccessSettingsView {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop @Watch('syncSettings') revisionTick: number = 0;
  @State accessEnabled: boolean = false;
  @State accessMode: LexiAppAccessMode = 'blacklist';
  @State appItems: AppAccessItem[] = [];
  @State bundleInput: string = '';
  @State nameInput: string = '';
  @State searchInput: string = '';
  @State showPresets: boolean = true;
  @State presetCategory: LexiAppPresetCategoryId = 'all';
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
    this.store.setAppAccessMode(mode);
    this.feedback = '';
    this.syncSettings();
  }

  private addApp(): void {
    this.formError = this.store.addAppAccessEntry(this.bundleInput, this.nameInput);
    if (this.formError.length === 0) {
      this.bundleInput = '';
      this.nameInput = '';
      this.feedback = '';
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

  private addPopularDomesticPresets(): void {
    if (this.busy) {
      return;
    }
    const domestic: LexiAppPresetItem[] = AppAccessPresets.PRESETS.filter(
      (item: LexiAppPresetItem): boolean => item.category !== 'system'
    );
    const changed: number = this.store.importAppAccessBatch(domestic);
    this.syncSettings();
    const msg: string = changed > 0
      ? this.text(`已勾选 ${changed} 个常用国内应用预设`, `Added/checked ${changed} common presets`)
      : this.text('常用国内应用预设均已在列表中并勾选', 'All common presets are already checked');
    this.feedback = msg;
    this.showToast(msg);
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
        return;
      }
      this.bundleInput = extracted.bundleName;
      if (extracted.suggestedLabel.length > 0 && this.nameInput.trim().length === 0) {
        this.nameInput = extracted.suggestedLabel;
      }
      const notice: string = this.text(
        `已从截图提取包名：${extracted.bundleName}`,
        `Extracted from screenshot: ${extracted.bundleName}`
      );
      this.feedback = notice;
      this.showToast(notice);
    } catch (err) {
      this.formError = this.text('无法读取所选截图：', 'Could not read screenshot: ') +
        (err instanceof Error ? err.message : String(err));
    }
  }

  private async recognizeFromClipboard(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.formError = '';
    try {
      const data: pasteboard.PasteData = await pasteboard.getSystemPasteboard().getData();
      const raw: string = (data.getPrimaryText() ?? '').trim();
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

  private visibleApps(): AppAccessItem[] {
    const keyword: string = this.searchInput.trim().toLowerCase();
    return this.appItems.filter((app: AppAccessItem): boolean =>
      app.appName.toLowerCase().includes(keyword) || app.bundleName.toLowerCase().includes(keyword));
  }

  private selectedCount(): number {
    return this.appItems.filter((app: AppAccessItem): boolean => app.isSelected).length;
  }

  private async applySettings(): Promise<void> {
    const wasRunning: boolean = this.running;
    this.feedback = '';
    const operation: Promise<boolean> = this.store.applyAppAccessChangesAsync();
    this.syncSettings();
    const ok: boolean = await operation;
    this.feedback = ok
      ? (wasRunning ? this.text('分应用设置已应用', 'App routing applied')
        : this.text('设置已保存，下次连接时生效', 'Saved. Applies on the next connection.'))
      : this.store.lastOperationError;
    this.syncSettings();
  }

  @Builder
  presetCategoryChip(catId: LexiAppPresetCategoryId, zh: string, en: string) {
    Text(this.text(zh, en))
      .fontSize(TypeScale.CAPTION)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.presetCategory === catId ? this.palette.onPrimary : this.palette.onSurface)
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .backgroundColor(this.presetCategory === catId ? this.palette.primary : this.palette.block)
      .borderRadius(Radius.M)
      .onClick((): void => {
        this.presetCategory = catId;
      })
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 12 }) {
        Column({ space: 4 }) {
          Text(this.text('启用分应用代理', 'Enable app routing'))
            .fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface)
          Text(this.text('关闭后，所有应用按 VPN 路由接管', 'When off, VPN routes apply to all apps.'))
            .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.accessEnabled })
          .selectedColor(this.palette.primary)
          .enabled(!this.busy)
          .onChange((nextEnabled: boolean): void => {
            this.store.setAppAccessEnabled(nextEnabled);
            this.feedback = '';
            this.syncSettings();
          })
      }.width('100%').padding(16).backgroundColor(this.palette.card).borderRadius(Radius.XL)

      Row({ space: 8 }) {
        Button(this.text('白名单模式', 'Allowlist'))
          .fontSize(TypeScale.SUB).height(42).layoutWeight(1)
          .fontColor(this.accessMode === 'whitelist' ? this.palette.onPrimary : this.palette.onSurface)
          .backgroundColor(this.accessMode === 'whitelist' ? this.palette.primary : this.palette.card)
          .enabled(!this.busy)
          .onClick((): void => { this.changeMode('whitelist'); })
        Button(this.text('黑名单模式', 'Bypass list'))
          .fontSize(TypeScale.SUB).height(42).layoutWeight(1)
          .fontColor(this.accessMode === 'blacklist' ? this.palette.onPrimary : this.palette.onSurface)
          .backgroundColor(this.accessMode === 'blacklist' ? this.palette.primary : this.palette.card)
          .enabled(!this.busy)
          .onClick((): void => { this.changeMode('blacklist'); })
      }.width('100%')

      Column({ space: 8 }) {
        Text(this.text('白名单：只有勾选的应用进入 VPN，其他应用直连。',
          'Allowlist: only checked apps enter the VPN; other apps connect directly.'))
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
        Text(this.text('黑名单：勾选的应用直连，其余应用进入 VPN。',
          'Bypass list: checked apps connect directly; other apps enter the VPN.'))
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
        Text(this.text('进入 VPN 后仍按规则、全局或直连模式处理。黑名单留空表示不排除任何应用；白名单至少勾选一个应用。',
          'VPN traffic follows the current rule, global or direct mode. An empty bypass list excludes no apps. An allowlist needs at least one checked app.'))
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
      }.alignItems(HorizontalAlign.Start).width('100%').padding(16)
      .backgroundColor(this.palette.card).borderRadius(Radius.XL)

      // Curated HarmonyOS App Presets Card
      Column({ space: 10 }) {
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text(this.text('常用鸿蒙应用预设库', 'HarmonyOS App Presets'))
              .fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface)
            Text(this.text('免手动查包名，轻触即可勾选加入分应用名单',
              'Tap to add & check common HarmonyOS apps without manual lookup'))
              .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)

          Text(this.showPresets ? this.text('收起', 'Hide') : this.text('展开', 'Show'))
            .fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium).fontColor(this.palette.primaryText)
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .backgroundColor(this.palette.primarySoft).borderRadius(Radius.M)
            .onClick((): void => { this.showPresets = !this.showPresets; })
        }.width('100%').alignItems(VerticalAlign.Center)

        if (this.showPresets) {
          Scroll() {
            Row({ space: 6 }) {
              this.presetCategoryChip('all', '全部', 'All')
              this.presetCategoryChip('social', '社交通讯', 'Social')
              this.presetCategoryChip('finance', '支付银行', 'Finance')
              this.presetCategoryChip('media', '影音购物', 'Media')
              this.presetCategoryChip('system', '系统应用', 'System')
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')

          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(
              AppAccessPresets.listByCategory(this.presetCategory),
              (preset: LexiAppPresetItem) => {
                Row({ space: 4 }) {
                  if (this.isBundleSelected(preset.bundleName)) {
                    SymbolGlyph($r('sys.symbol.checkmark'))
                      .fontSize(11)
                      .fontColor([this.palette.onPrimary])
                  }
                  Text(AppAccessPresets.displayName(preset, this.english))
                    .fontSize(TypeScale.CAPTION)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.isBundleSelected(preset.bundleName)
                      ? this.palette.onPrimary : this.palette.onSurface)
                }
                .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                .margin({ right: 6, bottom: 6 })
                .borderRadius(Radius.M)
                .backgroundColor(this.isBundleSelected(preset.bundleName)
                  ? this.palette.primary : this.palette.block)
                .onClick((): void => { this.togglePreset(preset); })
              },
              (preset: LexiAppPresetItem): string => `preset_${preset.bundleName}_${this.isBundleSelected(preset.bundleName)}`
            )
          }.width('100%')

          Button(this.text('一键勾选全部常用国内应用', 'Check all popular domestic apps'))
            .width('100%').height(38).fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
            .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
            .enabled(!this.busy)
            .onClick((): void => { this.addPopularDomesticPresets(); })

          Text(this.text('预设包名仅供参考，若个别应用未命中可通过下方「从截图识别包名」核准。',
            'Presets are convenience references. Use screenshot extraction below to verify an exact bundle name.'))
            .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).width('100%')
        }
      }.alignItems(HorizontalAlign.Start).width('100%').padding(16)
      .backgroundColor(this.palette.card).borderRadius(Radius.XL)

      // Manual + Screenshot + Clipboard Add Card
      Column({ space: 10 }) {
        Text(this.text('按应用包名添加', 'Add an app by bundle name'))
          .fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface)
        Text(this.text('支持直接选取目标应用内截图自动提取包名，或从剪贴板识别单条/批量名单。',
          'Pick an in-app screenshot to auto-extract its bundle name, or import single/batch entries from clipboard.'))
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)

        Row({ space: 8 }) {
          Button(this.text('从截图识别包名', 'From Screenshot'))
            .layoutWeight(1).height(38).fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
            .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
            .enabled(!this.busy)
            .onClick((): void => { this.pickScreenshotForBundle(); })
          Button(this.text('剪贴板识别/导入', 'From Clipboard'))
            .layoutWeight(1).height(38).fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
            .fontColor(this.palette.onSurface).backgroundColor(this.palette.block)
            .enabled(!this.busy)
            .onClick((): void => { this.recognizeFromClipboard(); })
        }.width('100%')

        TextInput({ placeholder: this.text('应用包名，如 com.example.app', 'Bundle name, e.g. com.example.app'),
          text: this.bundleInput })
          .maxLength(128).fontColor(this.palette.onSurface).enabled(!this.busy)
          .onChange((input: string): void => { this.bundleInput = input; })
        TextInput({ placeholder: this.text('应用名称（可选）', 'App label (optional)'), text: this.nameInput })
          .maxLength(64).fontColor(this.palette.onSurface).enabled(!this.busy)
          .onChange((input: string): void => { this.nameInput = input; })
        Button(this.text('添加并勾选', 'Add and check'))
          .width('100%').height(42).backgroundColor(this.palette.primary).fontColor(this.palette.onPrimary)
          .enabled(!this.busy && this.bundleInput.trim().length > 0)
          .onClick((): void => { this.addApp(); })
        if (this.formError.length > 0) {
          Text(this.formError).fontSize(TypeScale.CAPTION).fontColor(this.palette.error)
        }
      }.alignItems(HorizontalAlign.Start).width('100%').padding(16)
      .backgroundColor(this.palette.card).borderRadius(Radius.XL)

      Row({ space: 8 }) {
        Text(this.text(`已勾选 ${this.selectedCount()} 个应用（最多 256 个）`,
          `${this.selectedCount()} apps checked (up to 256)`))
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).layoutWeight(1)

        if (this.appItems.length > 0) {
          Text(this.text('复制名单', 'Export'))
            .fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium).fontColor(this.palette.primaryText)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .backgroundColor(this.palette.primarySoft).borderRadius(Radius.M)
            .onClick((): void => { this.exportListToClipboard(); })
        }
      }.width('100%').alignItems(VerticalAlign.Center)

      Search({ value: this.searchInput, placeholder: this.text('搜索名称或包名', 'Search labels or bundle names') })
        .fontColor(this.palette.onSurface)
        .onChange((input: string): void => { this.searchInput = input; })
      if (this.appItems.length === 0) {
        Text(this.text('尚未添加应用', 'No apps added yet'))
          .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant).padding(16)
      } else if (this.visibleApps().length === 0) {
        Text(this.text('没有匹配的应用', 'No matching apps'))
          .fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant).padding(16)
      }
      ForEach(this.visibleApps(), (app: AppAccessItem) => {
        Column({ space: 8 }) {
          Row({ space: 12 }) {
            Column({ space: 4 }) {
              Text(app.appName).fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold).fontColor(this.palette.onSurface)
              Text(app.bundleName).fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
                .copyOption(CopyOptions.LocalDevice)
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            Toggle({ type: ToggleType.Checkbox, isOn: app.isSelected })
              .selectedColor(this.palette.primary).enabled(!this.busy)
              .accessibilityText(app.appName)
              .onChange((nextSelected: boolean): void => {
                this.store.setAppAccessSelected(app.bundleName, nextSelected);
                this.feedback = '';
                this.syncSettings();
              })
          }.width('100%')
          Button(this.text('移除', 'Remove'))
            .fontSize(TypeScale.CAPTION).height(36).fontColor(this.palette.onSurfaceVariant)
            .backgroundColor(this.palette.block).enabled(!this.busy)
            .onClick((): void => {
              this.store.removeAppAccessEntry(app.bundleName);
              this.feedback = '';
              this.syncSettings();
            })
        }.alignItems(HorizontalAlign.Start).width('100%').padding(16)
        .backgroundColor(this.palette.card).borderRadius(Radius.XL)
      }, (app: AppAccessItem): string => `${app.bundleName}_${app.isSelected}`)

      if (this.validationMessage.length > 0) {
        Text(this.validationMessage).fontSize(TypeScale.SUB).fontColor(this.palette.error).width('100%')
      }
      Text(this.running
        ? (this.pendingChanges ? this.text('有未应用的修改，点击下方按钮将短暂断开并重连 VPN。',
          'Changes are pending. Applying briefly disconnects and reconnects the VPN.')
          : this.text('当前连接已使用这些分应用设置', 'The current connection uses these app-routing settings.'))
        : this.text('设置自动保存，下次连接时生效', 'Settings are saved automatically and apply on the next connection.'))
        .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).width('100%')
      Button(this.busy ? this.text('正在连接…', 'Connecting…')
        : (this.running ? this.text('应用并重连', 'Apply and reconnect') : this.text('保存设置', 'Save settings')))
        .width('100%').height(46).fontColor(this.palette.onPrimary).backgroundColor(this.palette.primary)
        .enabled(!this.busy && this.validationMessage.length === 0 && (!this.running || this.pendingChanges))
        .onClick((): void => { this.applySettings(); })
      if (this.feedback.length > 0) {
        Text(this.feedback).fontSize(TypeScale.SUB).fontColor(this.palette.onSurface).width('100%')
      }
    }.width('100%')
  }
}
