import { abilityAccessCtrl, bundleManager, common, wantAgent, WantAgent } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { RuntimeDiagnostics } from './RuntimeDiagnostics';

// This task exists only while a real media export is executing. Each export
// stops its own task ID and leaves other application tasks alone.
export class VideoExportBackground {
  private taskId: number = -1;
  private listening: boolean = false;
  private cancelExport: () => void = (): void => {};
  private onCancelled: (info: backgroundTaskManager.ContinuousTaskCancelInfo) => void =
    (info: backgroundTaskManager.ContinuousTaskCancelInfo): void => {
      if (info.id !== this.taskId) { return; }
      this.taskId = -1;
      RuntimeDiagnostics.record(`Video export background task cancelled reason=${info.reason} detail=${info.detailedReason}`);
      this.cancelExport();
    };

  static async hasPermission(): Promise<boolean> {
    try {
      const info: bundleManager.BundleInfo = await bundleManager.getBundleInfoForSelf(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION);
      const state: abilityAccessCtrl.GrantStatus = await abilityAccessCtrl.createAtManager().checkAccessToken(
        info.appInfo.accessTokenId, 'ohos.permission.KEEP_BACKGROUND_RUNNING_SPECIAL_SCENARIO');
      return state === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
    } catch (_error) { return false; }
  }

  private static async checkAuthState(
    context: common.UIAbilityContext,
    request: backgroundTaskManager.ContinuousTaskRequest
  ): Promise<backgroundTaskManager.UserAuthResult> {
    if (typeof request.checkSpecialScenarioAuthResult === 'function') {
      try {
        return await request.checkSpecialScenarioAuthResult(context);
      } catch (_err) {
        // Fall through to API 22 auth check on runtimes without API 26 auth result API.
      }
    }
    if (typeof request.checkSpecialScenarioAuth === 'function') {
      try {
        return await request.checkSpecialScenarioAuth(context);
      } catch (_err) {
        return backgroundTaskManager.UserAuthResult.NOT_DETERMINED;
      }
    }
    return backgroundTaskManager.UserAuthResult.NOT_DETERMINED;
  }

  private static async requestConsent(
    context: common.UIAbilityContext,
    request: backgroundTaskManager.ContinuousTaskRequest
  ): Promise<backgroundTaskManager.UserAuthResult> {
    const notDetermined: backgroundTaskManager.UserAuthResult = backgroundTaskManager.UserAuthResult.NOT_DETERMINED;
    const invokeAuth = (useDialog: boolean, timeoutMs: number): Promise<backgroundTaskManager.UserAuthResult> => {
      return new Promise<backgroundTaskManager.UserAuthResult>(
        (resolve: (result: backgroundTaskManager.UserAuthResult) => void, reject: (error: Error) => void): void => {
          let settled: boolean = false;
          const timerId: number = setTimeout((): void => {
            if (!settled) {
              settled = true;
              resolve(notDetermined);
            }
          }, timeoutMs);
          const finish = (res: backgroundTaskManager.UserAuthResult): void => {
            if (settled) { return; }
            settled = true;
            clearTimeout(timerId);
            resolve(res);
          };
          try {
            if (useDialog && typeof request.requestAuthFromUserByDialog === 'function') {
              request.requestAuthFromUserByDialog(context, (result: backgroundTaskManager.UserAuthResult): void => {
                finish(result);
              });
            } else if (typeof request.requestAuthFromUser === 'function') {
              request.requestAuthFromUser(context, (result: backgroundTaskManager.UserAuthResult): void => {
                finish(result);
              });
            } else {
              finish(notDetermined);
            }
          } catch (error) {
            clearTimeout(timerId);
            if (!settled) {
              settled = true;
              reject(error instanceof Error ? error : new Error(String(error)));
            }
          }
        }
      );
    };

    if (typeof request.requestAuthFromUserByDialog === 'function') {
      let dialogRes: backgroundTaskManager.UserAuthResult = notDetermined;
      try {
        dialogRes = await invokeAuth(true, 12000);
      } catch (_dialogErr) {
        dialogRes = notDetermined;
      }
      if (
        dialogRes === backgroundTaskManager.UserAuthResult.GRANTED_ALWAYS ||
        dialogRes === backgroundTaskManager.UserAuthResult.GRANTED_ONCE ||
        dialogRes === backgroundTaskManager.UserAuthResult.DENIED
      ) {
        return dialogRes;
      }
      if (typeof request.requestAuthFromUser === 'function') {
        try {
          return await invokeAuth(false, 35000);
        } catch (_bannerErr) {
          return notDetermined;
        }
      }
      return dialogRes;
    }
    return invokeAuth(false, 35000);
  }

  async start(context: common.UIAbilityContext, cancelExport: () => void): Promise<void> {
    if (!await VideoExportBackground.hasPermission()) {
      throw new Error('后台导出尚未授权，请先使用前台导出');
    }
    const request: backgroundTaskManager.ContinuousTaskRequest = new backgroundTaskManager.ContinuousTaskRequest();
    request.backgroundTaskModes = [backgroundTaskManager.BackgroundTaskMode.MODE_SPECIAL_SCENARIO_PROCESSING];
    request.backgroundTaskSubmodes = [backgroundTaskManager.BackgroundTaskSubmode.SUBMODE_MEDIA_PROCESS_NORMAL_NOTIFICATION];
    request.combinedTaskNotification = false;
    request.continuousTaskId = -1;
    let auth: backgroundTaskManager.UserAuthResult = await VideoExportBackground.checkAuthState(context, request);
    if (auth !== backgroundTaskManager.UserAuthResult.GRANTED_ALWAYS && auth !== backgroundTaskManager.UserAuthResult.GRANTED_ONCE) {
      auth = await VideoExportBackground.requestConsent(context, request);
    }
    if (auth !== backgroundTaskManager.UserAuthResult.GRANTED_ALWAYS && auth !== backgroundTaskManager.UserAuthResult.GRANTED_ONCE) {
      throw new Error('未允许后台导出，请保持应用在前台后重试');
    }
    const launchInfo: wantAgent.WantAgentInfo = {
      wants: [{ bundleName: context.abilityInfo.bundleName, abilityName: context.abilityInfo.name }],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: 7301,
      actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
    };
    try {
      const agent: WantAgent = await wantAgent.getWantAgent(launchInfo);
      request.wantAgent = agent;
      this.cancelExport = cancelExport;
      backgroundTaskManager.on('continuousTaskCancel', this.onCancelled);
      this.listening = true;
      const task: backgroundTaskManager.ContinuousTaskNotification = await backgroundTaskManager.startBackgroundRunning(context, request);
      this.taskId = task.continuousTaskId ?? -1;
      if (this.taskId < 0) { throw new Error('系统未返回有效的后台导出任务'); }
      RuntimeDiagnostics.record(`Video export background task started id=${this.taskId}`);
    } catch (error) {
      await this.stop(context);
      throw new Error((error as BusinessError).message || String(error));
    }
  }

  async stop(context: common.UIAbilityContext): Promise<void> {
    const taskId: number = this.taskId;
    this.taskId = -1;
    this.cancelExport = (): void => {};
    if (this.listening) {
      try { backgroundTaskManager.off('continuousTaskCancel', this.onCancelled); } catch (_offError) {}
      this.listening = false;
    }
    if (taskId >= 0) {
      try {
        const stopTask: Promise<void> = backgroundTaskManager.stopBackgroundRunning(context, taskId);
        await stopTask;
        RuntimeDiagnostics.record(`Video export background task stopped id=${taskId}`);
      } catch (error) {
        throw new Error('停止后台导出任务失败：' + ((error as BusinessError).message || String(error)));
      }
    }
  }
}
