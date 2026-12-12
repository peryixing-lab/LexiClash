import { ImmersiveWindowController } from '../common/ImmersiveWindowController';
import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { KeyboardAvoidMode, window } from '@kit.ArkUI';
import { BackgroundKeepAlive } from '../core/BackgroundKeepAlive';
import { GeoDataAssets } from '../core/GeoDataAssets';
import { ImportCoordinator, LexiIncomingImportIntent } from '../core/ImportCoordinator';
import { RuntimeDiagnostics } from '../core/RuntimeDiagnostics';
import { AppStateStore } from '../store/AppStateStore';
import { VideoEditorService } from '../core/VideoEditorService';

const DOMAIN = 0xF1C1;
const TAG = 'YueyingUI';

export default class EntryAbility extends UIAbility {
  private extractActionFromWant(want?: Want): string {
    const params: Record<string, Object> | undefined = want?.parameters;
    if (params === undefined) {
      return '';
    }
    const direct: Object | undefined = params['lexiAction'];
    if (typeof direct === 'string' && direct.length > 0) {
      return direct;
    }
    const cardParams: Object | undefined = params['params'];
    if (typeof cardParams === 'string' && cardParams.length > 0) {
      try {
        const parsed: Record<string, Object> = JSON.parse(cardParams) as Record<string, Object>;
        const nested: Object | undefined = parsed['lexiAction'];
        if (typeof nested === 'string' && nested.length > 0) {
          return nested;
        }
      } catch (_err) {
        // Ignore malformed router params.
      }
    } else if (cardParams !== undefined && cardParams !== null && typeof cardParams === 'object') {
      const nestedObj: Record<string, Object> = cardParams as Record<string, Object>;
      const nestedVal: Object | undefined = nestedObj['lexiAction'];
      if (typeof nestedVal === 'string' && nestedVal.length > 0) {
        return nestedVal;
      }
    }
    return '';
  }

  private dispatchWantAction(want?: Want): void {
    const action: string = this.extractActionFromWant(want);
    if (action.length > 0) {
      AppStorage.setOrCreate<string>('lexiPendingAction', `${action}@${Date.now()}`);
    }
    const rawUri: string = typeof want?.uri === 'string' ? want.uri.trim() : '';
    if (rawUri.length > 0) {
      const parsed: LexiIncomingImportIntent | null = ImportCoordinator.parseDeepLink(rawUri);
      if (parsed !== null) {
        AppStorage.setOrCreate<string>('lexiPendingImport', JSON.stringify({
          kind: parsed.kind,
          url: parsed.url,
          name: parsed.name,
          content: parsed.content,
          fileUri: parsed.fileUri,
          ts: Date.now()
        }));
        hilog.info(DOMAIN, TAG, 'Queued incoming import intent kind=%{public}s', parsed.kind);
      }
    }
  }

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    RuntimeDiagnostics.watch(this.context.filesDir, 'ui');
    RuntimeDiagnostics.record(`UI created: lastExitReason=${launchParam.lastExitReason} lastExitMessage=${launchParam.lastExitMessage} detail=${JSON.stringify(launchParam.lastExitDetailInfo)}`);
    const store: AppStateStore = AppStateStore.getInstance();
    BackgroundKeepAlive.setAbilityContext(this.context, (): string => store.localeLang);
    store.initialize(this.context.filesDir);
    this.dispatchWantAction(want);
    GeoDataAssets.ensureSeeded(this.context.filesDir, this.context.resourceManager)
      .then((seeded: string[]): void => {
        if (seeded.length > 0) {
          RuntimeDiagnostics.record(`UI pre-seeded offline geodata: ${seeded.join(', ')}`);
        }
      })
      .catch((err: Error): void => {
        RuntimeDiagnostics.record(`UI geodata pre-seed warning: ${String(err)}`);
      });
    AppStorage.setOrCreate<boolean>('lexiSystemDark',
      this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onCreate');
  }

  onDestroy(): void {
    VideoEditorService.getInstance().cancel('应用已关闭，导出已取消');
    BackgroundKeepAlive.setAbilityContext(null);
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    // Main window is created, set main page for this ability
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onWindowStageCreate');

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      ImmersiveWindowController.attach(windowStage.getMainWindowSync(), this.context);
      windowStage.getMainWindowSync().getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
      hilog.info(DOMAIN, TAG, 'Succeeded in loading the content.');
    });

    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to set colorMode. Cause: %{public}s', JSON.stringify(err));
    }
  }

  onWindowStageDestroy(): void {
    ImmersiveWindowController.detach();
    // Main window is destroyed, release UI related resources
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onWindowStageDestroy');
  }

  onConfigurationUpdate(config: Configuration): void {
    AppStorage.setOrCreate<boolean>('lexiSystemDark',
      config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
  }

  onNewWant(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    this.dispatchWantAction(want);
  }

  onForeground(): void {
    RuntimeDiagnostics.replayRecent();
    RuntimeDiagnostics.record(`UI foreground: keepAlive=${BackgroundKeepAlive.getLastStatus()}`);
    AppStateStore.getInstance().setAppInForeground(true);
    // Ability has brought to foreground
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    VideoEditorService.getInstance().onAppBackground();
    RuntimeDiagnostics.record(`UI background: keepAlive=${BackgroundKeepAlive.getLastStatus()} active=${BackgroundKeepAlive.isActive()}`);
    AppStateStore.getInstance().setAppInForeground(false);
    // Ability has back to background
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onBackground');
  }
}
