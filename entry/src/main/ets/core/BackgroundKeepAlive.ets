import { abilityAccessCtrl, bundleManager, common, wantAgent, WantAgent } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { notificationManager } from '@kit.NotificationKit';
import { BusinessError, deviceInfo, runningLock } from '@kit.BasicServicesKit';
import { I18n } from '../common/ThemeManager';
import { RuntimeDiagnostics } from './RuntimeDiagnostics';

export type LexiKeepAliveMode = 'none' | 'specialScenario' | 'taskKeeping' | 'dataTransfer';

export interface LexiSpecialScenarioState {
  aclGranted: boolean;
  modeSupported: boolean;
  authResult: number;
  active: boolean;
  activeMode: LexiKeepAliveMode;
  lastStatus: string;
  lastError: string;
}

export interface LexiSpecialScenarioActivationResult {
  ok: boolean;
  authDenied: boolean;
  activeMode: LexiKeepAliveMode;
  authResult: number;
  messageZh: string;
  messageEn: string;
}

interface LexiTransferProgress {
  title: string;
  fileName: string;
  progressValue: number;
  isMute: boolean;
}

export class BackgroundKeepAlive {
  private static readonly DIALOG_AUTH_TIMEOUT_MS: number = 12000;
  private static readonly AUTH_TIMEOUT_MS: number = 35000;
  private static readonly RUNNING_LOCK_WINDOW_MS: number = 5 * 60 * 1000;
  private static readonly RELAY_SUSPEND_TIMEOUT_MS: number = 10 * 1000;

  private static abilityContext: common.UIAbilityContext | null = null;
  private static readLocale: (() => string) | undefined;
  private static active: boolean = false;
  private static activeMode: LexiKeepAliveMode = 'none';
  private static activeSlotType: notificationManager.SlotType = notificationManager.SlotType.LIVE_VIEW;
  private static activeContentType: notificationManager.ContentType = notificationManager.ContentType.NOTIFICATION_CONTENT_SYSTEM_LIVE_VIEW;
  private static pending: Promise<void> = Promise.resolve();
  private static generation: number = 0;
  private static continuousTaskId: number = -1;
  private static notificationId: number = -1;
  private static refreshTimerId: number = -1;
  private static cancelListening: boolean = false;
  private static suspendListening: boolean = false;
  private static activeListening: boolean = false;
  private static lastStatus: string = 'idle';
  private static lastError: string = '';
  private static userCancelled: boolean = false;
  private static specialScenarioUnauthorized: boolean = false;
  private static specialScenarioAclCache: boolean | null = null;
  private static lastPublishedBytes: number = 0;
  private static progressTick: number = 0;
  private static idleLock: runningLock.RunningLock | null = null;
  private static relaySuspendRequestId: number = -1;
  private static relaySuspendTimerId: number = -1;
  private static onSystemCancel: (() => void) | null = null;
  private static abortPendingConsent: (() => void) | null = null;

  static setSystemCancelHandler(handler: (() => void) | null): void {
    BackgroundKeepAlive.onSystemCancel = handler;
  }

  private static suspendListener: (info: backgroundTaskManager.ContinuousTaskSuspendInfo) => void =
    (info: backgroundTaskManager.ContinuousTaskSuspendInfo): void => {
      if (info.continuousTaskId !== BackgroundKeepAlive.continuousTaskId || !info.suspendState) { return; }
      const suspendedTaskId: number = BackgroundKeepAlive.continuousTaskId;
      const ctx: common.UIAbilityContext | null = BackgroundKeepAlive.abilityContext;
      const unauthorizedReason: number = Number(
        backgroundTaskManager.ContinuousTaskSuspendReason?.SYSTEM_SUSPEND_USER_UNAUTHORIZED ?? 19
      );
      if (Number(info.suspendReason) === unauthorizedReason) {
        BackgroundKeepAlive.specialScenarioUnauthorized = true;
      }
      BackgroundKeepAlive.clearRefreshTimer();
      BackgroundKeepAlive.active = false;
      BackgroundKeepAlive.activeMode = 'none';
      BackgroundKeepAlive.continuousTaskId = -1;
      BackgroundKeepAlive.notificationId = -1;
      BackgroundKeepAlive.progressTick = 0;
      BackgroundKeepAlive.releaseRunningLock();
      BackgroundKeepAlive.acquireRelaySuspendDelay('keepalive-suspend-relay');
      BackgroundKeepAlive.lastStatus = `suspended:${info.suspendReason}`;
      BackgroundKeepAlive.lastError = `后台运行已被系统挂起，正在尝试恢复（${info.suspendReason}）`;
      RuntimeDiagnostics.record(
        `Continuous task suspended by OS id=${suspendedTaskId} state=${info.suspendState} reason=${info.suspendReason}`
      );
      if (ctx !== null && suspendedTaskId >= 0) {
        BackgroundKeepAlive.pending = BackgroundKeepAlive.pending.then(async (): Promise<void> => {
          try {
            const stopTask: Promise<void> = backgroundTaskManager.stopBackgroundRunning(ctx, suspendedTaskId);
            await stopTask;
          } catch (_stopErr) {
            // Ignore if the system already reclaimed the suspended task.
          }
        });
      }
      if (BackgroundKeepAlive.onSystemCancel !== null) {
        try { BackgroundKeepAlive.onSystemCancel(); } catch (_err) {}
      }
    };

  private static activeListener: (info: backgroundTaskManager.ContinuousTaskActiveInfo) => void =
    (info: backgroundTaskManager.ContinuousTaskActiveInfo): void => {
      if (info.id !== BackgroundKeepAlive.continuousTaskId) { return; }
      RuntimeDiagnostics.record(`Continuous task activated by OS id=${info.id}`);
    };

  private static cancelListener: (info: backgroundTaskManager.ContinuousTaskCancelInfo) => void =
    (info: backgroundTaskManager.ContinuousTaskCancelInfo): void => {
      if (info.id !== BackgroundKeepAlive.continuousTaskId) { return; }
      const unauthorizedDetailed: number = Number(
        backgroundTaskManager.ContinuousTaskDetailedCancelReason?.SYSTEM_CANCEL_USER_UNAUTHORIZED ?? 14
      );
      if (Number(info.detailedReason) === unauthorizedDetailed) {
        BackgroundKeepAlive.specialScenarioUnauthorized = true;
      }
      BackgroundKeepAlive.clearRefreshTimer();
      BackgroundKeepAlive.active = false;
      BackgroundKeepAlive.activeMode = 'none';
      BackgroundKeepAlive.continuousTaskId = -1;
      BackgroundKeepAlive.notificationId = -1;
      BackgroundKeepAlive.progressTick = 0;
      BackgroundKeepAlive.releaseRunningLock();
      BackgroundKeepAlive.releaseRelaySuspendDelay();
      BackgroundKeepAlive.lastStatus = `canceled:${info.reason}`;
      BackgroundKeepAlive.userCancelled = info.reason === backgroundTaskManager.ContinuousTaskCancelReason.USER_CANCEL ||
        info.detailedReason === backgroundTaskManager.ContinuousTaskDetailedCancelReason.USER_CANCEL_REMOVE_NOTIFICATION;
      BackgroundKeepAlive.lastError = BackgroundKeepAlive.userCancelled
        ? '后台连接通知已被关闭，请重新连接以恢复后台运行'
        : `后台运行已被系统停止，请回到应用重新连接（${info.detailedReason ?? info.reason}）`;
      RuntimeDiagnostics.record(`Continuous task canceled by OS reason=${info.reason} detailedReason=${info.detailedReason} id=${info.id}`);
      if (!BackgroundKeepAlive.userCancelled && BackgroundKeepAlive.onSystemCancel !== null) {
        try { BackgroundKeepAlive.onSystemCancel(); } catch (_err) {}
      }
    };

  static setAbilityContext(context: common.UIAbilityContext | null, readLocale?: () => string): void {
    if (context === BackgroundKeepAlive.abilityContext) { return; }
    BackgroundKeepAlive.clearRefreshTimer();
    BackgroundKeepAlive.abilityContext = context;
    BackgroundKeepAlive.readLocale = readLocale;
    BackgroundKeepAlive.active = false;
    BackgroundKeepAlive.activeMode = 'none';
    BackgroundKeepAlive.continuousTaskId = -1;
    BackgroundKeepAlive.notificationId = -1;
    BackgroundKeepAlive.lastPublishedBytes = 0;
    BackgroundKeepAlive.progressTick = 0;
    BackgroundKeepAlive.specialScenarioUnauthorized = false;
    BackgroundKeepAlive.specialScenarioAclCache = null;
    BackgroundKeepAlive.releaseRunningLock();
    BackgroundKeepAlive.releaseRelaySuspendDelay();
  }

  static isActive(): boolean {
    return BackgroundKeepAlive.active;
  }

  static getActiveMode(): LexiKeepAliveMode {
    return BackgroundKeepAlive.activeMode;
  }

  static getLastStatus(): string {
    return BackgroundKeepAlive.lastStatus;
  }

  static getLastError(): string {
    return BackgroundKeepAlive.lastError;
  }

  static async runWithSuspendDelay<T>(reason: string, action: () => Promise<T>): Promise<T> {
    let requestId: number = -1;
    if (typeof backgroundTaskManager?.requestSuspendDelay === 'function') {
      try {
        const info: backgroundTaskManager.DelaySuspendInfo = backgroundTaskManager.requestSuspendDelay(
          reason,
          (): void => {
            RuntimeDiagnostics.record(`Transient suspend delay expiring: ${reason}`);
          }
        );
        requestId = Number(info?.requestId ?? -1);
      } catch (_delayErr) {
        requestId = -1;
      }
    }
    try {
      return await action();
    } finally {
      if (requestId >= 0 && typeof backgroundTaskManager?.cancelSuspendDelay === 'function') {
        try {
          backgroundTaskManager.cancelSuspendDelay(requestId);
        } catch (_cancelErr) {
          // Ignore if already expired or cancelled.
        }
      }
    }
  }

  private static acquireRelaySuspendDelay(reason: string): void {
    BackgroundKeepAlive.releaseRelaySuspendDelay();
    if (typeof backgroundTaskManager?.requestSuspendDelay !== 'function') { return; }
    try {
      const info: backgroundTaskManager.DelaySuspendInfo = backgroundTaskManager.requestSuspendDelay(
        reason,
        (): void => {
          BackgroundKeepAlive.releaseRelaySuspendDelay();
        }
      );
      BackgroundKeepAlive.relaySuspendRequestId = Number(info?.requestId ?? -1);
      if (BackgroundKeepAlive.relaySuspendRequestId >= 0) {
        BackgroundKeepAlive.relaySuspendTimerId = setTimeout((): void => {
          BackgroundKeepAlive.releaseRelaySuspendDelay();
        }, BackgroundKeepAlive.RELAY_SUSPEND_TIMEOUT_MS);
      }
    } catch (_delayErr) {
      BackgroundKeepAlive.relaySuspendRequestId = -1;
    }
  }

  private static releaseRelaySuspendDelay(): void {
    if (BackgroundKeepAlive.relaySuspendTimerId !== -1) {
      clearTimeout(BackgroundKeepAlive.relaySuspendTimerId);
      BackgroundKeepAlive.relaySuspendTimerId = -1;
    }
    const requestId: number = BackgroundKeepAlive.relaySuspendRequestId;
    BackgroundKeepAlive.relaySuspendRequestId = -1;
    if (requestId >= 0 && typeof backgroundTaskManager?.cancelSuspendDelay === 'function') {
      try {
        backgroundTaskManager.cancelSuspendDelay(requestId);
      } catch (_cancelErr) {
        // Ignore if already expired or cancelled.
      }
    }
  }

  private static async acquireOrRenewRunningLock(): Promise<void> {
    if (typeof runningLock?.create !== 'function') { return; }
    try {
      if (!canIUse('SystemCapability.PowerManager.PowerManager.Core')) { return; }
      const lockType: runningLock.RunningLockType = runningLock.RunningLockType.BACKGROUND_USER_IDLE;
      if (!runningLock.isSupported(lockType)) { return; }
      if (BackgroundKeepAlive.idleLock === null) {
        BackgroundKeepAlive.idleLock = await runningLock.create('YueyingVpnKeepAlive', lockType);
      }
      BackgroundKeepAlive.idleLock.hold(BackgroundKeepAlive.RUNNING_LOCK_WINDOW_MS);
    } catch (lockErr) {
      RuntimeDiagnostics.record(
        `RunningLock hold skipped: ${BackgroundKeepAlive.describeError(lockErr as BusinessError)}`
      );
    }
  }

  private static releaseRunningLock(): void {
    const lock: runningLock.RunningLock | null = BackgroundKeepAlive.idleLock;
    BackgroundKeepAlive.idleLock = null;
    if (lock === null) { return; }
    try {
      if (typeof lock.isHolding !== 'function' || lock.isHolding()) {
        lock.unhold();
      }
    } catch (_lockErr) {
      // Ignore if lock is already released.
    }
  }

  static async hasSpecialScenarioPermission(): Promise<boolean> {
    if (BackgroundKeepAlive.specialScenarioAclCache !== null) {
      return BackgroundKeepAlive.specialScenarioAclCache;
    }
    try {
      if (typeof bundleManager?.getBundleInfoForSelf !== 'function' ||
        typeof abilityAccessCtrl?.createAtManager !== 'function') {
        return false;
      }
      const info: bundleManager.BundleInfo = await bundleManager.getBundleInfoForSelf(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION
      );
      const tokenId: number | undefined = info?.appInfo?.accessTokenId;
      if (typeof tokenId !== 'number' || !Number.isFinite(tokenId)) {
        return false;
      }
      const atMgr: abilityAccessCtrl.AtManager = abilityAccessCtrl.createAtManager();
      const status: abilityAccessCtrl.GrantStatus = await atMgr.checkAccessToken(
        tokenId,
        'ohos.permission.KEEP_BACKGROUND_RUNNING_SPECIAL_SCENARIO'
      );
      if (status === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) {
        BackgroundKeepAlive.specialScenarioAclCache = true;
        return true;
      }
      const legacySystemStatus: abilityAccessCtrl.GrantStatus = await atMgr.checkAccessToken(
        tokenId,
        'ohos.permission.KEEP_BACKGROUND_RUNNING_SYSTEM'
      );
      const granted: boolean = legacySystemStatus === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
      BackgroundKeepAlive.specialScenarioAclCache = granted;
      return granted;
    } catch (_error) {
      return false;
    }
  }

  private static async ensureNotificationEnabled(ctx: common.UIAbilityContext): Promise<void> {
    try {
      if (typeof notificationManager?.isNotificationEnabled === 'function') {
        const enabled: boolean = await notificationManager.isNotificationEnabled();
        if (enabled) {
          return;
        }
      }
      if (typeof notificationManager?.requestEnableNotification === 'function') {
        await notificationManager.requestEnableNotification(ctx);
      }
    } catch (notifErr) {
      RuntimeDiagnostics.record(
        `Notification enable prompt skipped: ${BackgroundKeepAlive.describeError(notifErr as BusinessError)}`
      );
    }
  }

  private static buildSpecialScenarioRequest(agent?: WantAgent): backgroundTaskManager.ContinuousTaskRequest | null {
    const specialMode: backgroundTaskManager.BackgroundTaskMode | undefined =
      backgroundTaskManager.BackgroundTaskMode?.MODE_SPECIAL_SCENARIO_PROCESSING;
    const specialSubmode: backgroundTaskManager.BackgroundTaskSubmode | undefined =
      backgroundTaskManager.BackgroundTaskSubmode?.SUBMODE_MEDIA_PROCESS_NORMAL_NOTIFICATION;
    if (specialMode === undefined || specialSubmode === undefined) {
      return null;
    }
    const request: backgroundTaskManager.ContinuousTaskRequest = new backgroundTaskManager.ContinuousTaskRequest();
    request.backgroundTaskModes = [specialMode];
    request.backgroundTaskSubmodes = [specialSubmode];
    request.combinedTaskNotification = false;
    request.continuousTaskId = -1;
    if (agent !== undefined) {
      request.wantAgent = agent;
    }
    return request;
  }

  private static isSpecialModeSupported(request: backgroundTaskManager.ContinuousTaskRequest): boolean {
    if (typeof request.isModeSupported !== 'function') {
      return true;
    }
    try {
      const probe: backgroundTaskManager.ContinuousTaskRequest = new backgroundTaskManager.ContinuousTaskRequest();
      probe.backgroundTaskModes = request.backgroundTaskModes;
      return probe.isModeSupported();
    } catch (supErr) {
      RuntimeDiagnostics.record(
        `Special scenario isModeSupported warning (continuing): ${BackgroundKeepAlive.describeError(supErr as BusinessError)}`
      );
      return true;
    }
  }

  private static describeError(error: BusinessError): string {
    return `${error.code ?? ''} ${error.message || String(error)}`.trim();
  }

  private static clearRefreshTimer(): void {
    BackgroundKeepAlive.generation++;
    if (BackgroundKeepAlive.abortPendingConsent !== null) {
      const abort: () => void = BackgroundKeepAlive.abortPendingConsent;
      BackgroundKeepAlive.abortPendingConsent = null;
      try { abort(); } catch (_err) {}
    }
    if (BackgroundKeepAlive.refreshTimerId !== -1) {
      clearInterval(BackgroundKeepAlive.refreshTimerId);
      BackgroundKeepAlive.refreshTimerId = -1;
    }
  }

  private static buildTransferProgress(bytes: number): LexiTransferProgress {
    const locale: string = BackgroundKeepAlive.readLocale?.() ?? 'zh_CN';
    const isEn: boolean = locale === 'en_US';
    const title: string = `${I18n.t('appName', locale)} VPN`;
    const transferred: string = `${isEn ? 'Transferred' : '已传输'} ${(bytes / 1048576).toFixed(2)} MiB`;
    BackgroundKeepAlive.progressTick = (BackgroundKeepAlive.progressTick + 1) % 99;
    const rollingProgress: number = ((Math.floor(bytes / 65536) + BackgroundKeepAlive.progressTick) % 99) + 1;
    return { title: title, fileName: transferred, progressValue: rollingProgress, isMute: true };
  }

  private static async publishProgress(notificationId: number, readBytes: () => Promise<number>,
    generation: number, initial: boolean = true): Promise<void> {
    let bytes: number = BackgroundKeepAlive.lastPublishedBytes;
    if (initial) {
      bytes = await readBytes();
      if (generation !== BackgroundKeepAlive.generation || !BackgroundKeepAlive.active) { return; }
      if (!Number.isFinite(bytes) || bytes < 0) { throw new Error('VPN 流量统计无效'); }
      BackgroundKeepAlive.lastPublishedBytes = bytes;
    } else {
      try {
        const latest: number = await readBytes();
        if (generation !== BackgroundKeepAlive.generation || !BackgroundKeepAlive.active) { return; }
        if (!Number.isFinite(latest) || latest < 0) { throw new Error('VPN 流量统计无效'); }
        bytes = latest;
        BackgroundKeepAlive.lastPublishedBytes = latest;
      } catch (readErr) {
        if (generation !== BackgroundKeepAlive.generation || !BackgroundKeepAlive.active) { return; }
        const detail: string = BackgroundKeepAlive.describeError(readErr as BusinessError);
        RuntimeDiagnostics.record(`VPN traffic read fallback bytes=${Math.floor(bytes)}: ${detail}`);
      }
    }
    const publishedNotification: boolean = BackgroundKeepAlive.activeMode === 'dataTransfer';
    if (publishedNotification) {
      const progress: LexiTransferProgress = BackgroundKeepAlive.buildTransferProgress(bytes);
      try {
        await notificationManager.publish({
          id: notificationId,
          notificationSlotType: notificationManager.SlotType.LIVE_VIEW,
          isAlertOnce: true,
          content: {
            notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_SYSTEM_LIVE_VIEW,
            systemLiveView: {
              typeCode: 8, title: progress.title, text: progress.fileName,
              progress: { currentValue: Math.floor(bytes / 1024), isPercentage: false }
            }
          },
          // Advance progressValue dynamically (1..99, never reaching 100) so HarmonyOS
          // TASK_DETECTION observes active DATA_TRANSFER updates past the 10-minute mark.
          template: {
            name: 'downloadTemplate',
            data: {
              title: progress.title, fileName: progress.fileName, progressValue: progress.progressValue
            }
          }
        });
      } catch (error) {
        throw new Error('发布后台通知失败：' + BackgroundKeepAlive.describeError(error as BusinessError));
      }
    }
    if (!initial && (BackgroundKeepAlive.activeMode === 'dataTransfer' || BackgroundKeepAlive.activeMode === 'taskKeeping')) {
      await BackgroundKeepAlive.acquireOrRenewRunningLock();
    }
    if (generation !== BackgroundKeepAlive.generation) { return; }
    BackgroundKeepAlive.lastError = '';
    if (publishedNotification) {
      RuntimeDiagnostics.record(`VPN transfer progress published id=${notificationId} bytes=${Math.floor(bytes)}`);
    } else {
      RuntimeDiagnostics.record(`VPN keepalive heartbeat ok mode=${BackgroundKeepAlive.activeMode} bytes=${Math.floor(bytes)}`);
    }
  }

  private static scheduleProgress(notificationId: number, readBytes: () => Promise<number>, generation: number): void {
    let updating: boolean = false;
    const publish = async (): Promise<void> => {
      if (updating || generation !== BackgroundKeepAlive.generation) { return; }
      updating = true;
      try {
        await BackgroundKeepAlive.publishProgress(notificationId, readBytes, generation, false);
      } catch (err) {
        if (generation !== BackgroundKeepAlive.generation) { return; }
        const detail: string = BackgroundKeepAlive.describeError(err as BusinessError);
        BackgroundKeepAlive.lastError = `后台连接状态更新失败：${detail}`;
        RuntimeDiagnostics.record(`VPN transfer notification update failed: ${detail}`);
      } finally {
        updating = false;
      }
    };
    BackgroundKeepAlive.refreshTimerId = setInterval((): void => { publish(); }, 30 * 1000);
  }

  private static async buildLaunchAgent(bundleName: string, abilityName: string): Promise<WantAgent> {
    const info: wantAgent.WantAgentInfo = {
      wants: [{ bundleName: bundleName, abilityName: abilityName }],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: 0,
      actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
    };
    try {
      return await wantAgent.getWantAgent(info);
    } catch (error) {
      throw new Error('创建后台通知启动操作失败：' + BackgroundKeepAlive.describeError(error as BusinessError));
    }
  }

  static start(bundleName: string, abilityName: string, readBytes: () => Promise<number>,
    userInitiated: boolean = true): Promise<void> {
    const generation: number = BackgroundKeepAlive.generation;
    const operation: Promise<void> = BackgroundKeepAlive.pending.then(() => {
      if (generation !== BackgroundKeepAlive.generation) { throw new Error('后台运行申请已取消'); }
      if (userInitiated) {
        BackgroundKeepAlive.userCancelled = false;
        BackgroundKeepAlive.specialScenarioUnauthorized = false;
      }
      if (BackgroundKeepAlive.userCancelled) { throw new Error(BackgroundKeepAlive.lastError); }
      return BackgroundKeepAlive.startTask(bundleName, abilityName, readBytes, userInitiated);
    });
    // Keep the caller's rejection without poisoning subsequent stop/start operations.
    BackgroundKeepAlive.pending = operation.catch((): void => {});
    return operation;
  }

  private static isSpecialScenarioAuthGranted(auth: backgroundTaskManager.UserAuthResult): boolean {
    const grantedOnce: backgroundTaskManager.UserAuthResult =
      backgroundTaskManager.UserAuthResult?.GRANTED_ONCE ?? (3 as backgroundTaskManager.UserAuthResult);
    const grantedAlways: backgroundTaskManager.UserAuthResult =
      backgroundTaskManager.UserAuthResult?.GRANTED_ALWAYS ?? (4 as backgroundTaskManager.UserAuthResult);
    return auth === grantedAlways || auth === grantedOnce;
  }

  private static async checkSpecialScenarioAuthState(ctx: common.UIAbilityContext,
    request: backgroundTaskManager.ContinuousTaskRequest): Promise<backgroundTaskManager.UserAuthResult> {
    const notDetermined: backgroundTaskManager.UserAuthResult =
      backgroundTaskManager.UserAuthResult?.NOT_DETERMINED ?? (1 as backgroundTaskManager.UserAuthResult);
    if (typeof request.checkSpecialScenarioAuthResult === 'function') {
      try {
        return await request.checkSpecialScenarioAuthResult(ctx);
      } catch (_err) {
        // Fall through to legacy checkSpecialScenarioAuth if unavailable on this runtime.
      }
    }
    if (typeof request.checkSpecialScenarioAuth === 'function') {
      try {
        return await request.checkSpecialScenarioAuth(ctx);
      } catch (_err) {
        return notDetermined;
      }
    }
    return notDetermined;
  }

  private static async requestSpecialScenarioConsent(ctx: common.UIAbilityContext,
    request: backgroundTaskManager.ContinuousTaskRequest): Promise<backgroundTaskManager.UserAuthResult> {
    const notDetermined: backgroundTaskManager.UserAuthResult =
      backgroundTaskManager.UserAuthResult?.NOT_DETERMINED ?? (1 as backgroundTaskManager.UserAuthResult);
    const deniedResult: backgroundTaskManager.UserAuthResult =
      backgroundTaskManager.UserAuthResult?.DENIED ?? (2 as backgroundTaskManager.UserAuthResult);
    const invokePrompt = (useDialog: boolean, timeoutMs: number): Promise<backgroundTaskManager.UserAuthResult> => {
      return new Promise<backgroundTaskManager.UserAuthResult>(
        (resolve: (result: backgroundTaskManager.UserAuthResult) => void,
          reject: (reason: Error) => void): void => {
          let settled: boolean = false;
          const finish = (res: backgroundTaskManager.UserAuthResult): void => {
            if (settled) { return; }
            settled = true;
            if (BackgroundKeepAlive.abortPendingConsent === cancelWait) {
              BackgroundKeepAlive.abortPendingConsent = null;
            }
            clearTimeout(timerId);
            resolve(res);
          };
          const cancelWait = (): void => { finish(notDetermined); };
          BackgroundKeepAlive.abortPendingConsent = cancelWait;
          const timerId: number = setTimeout((): void => {
            finish(notDetermined);
          }, timeoutMs);
          try {
            if (useDialog && typeof request.requestAuthFromUserByDialog === 'function') {
              request.requestAuthFromUserByDialog(ctx, (result: backgroundTaskManager.UserAuthResult): void => {
                finish(result);
              });
            } else if (typeof request.requestAuthFromUser === 'function') {
              request.requestAuthFromUser(ctx, (result: backgroundTaskManager.UserAuthResult): void => {
                finish(result);
              });
            } else {
              finish(notDetermined);
            }
          } catch (err) {
            clearTimeout(timerId);
            if (BackgroundKeepAlive.abortPendingConsent === cancelWait) {
              BackgroundKeepAlive.abortPendingConsent = null;
            }
            if (!settled) {
              settled = true;
              reject(err instanceof Error ? err : new Error(BackgroundKeepAlive.describeError(err as BusinessError)));
            }
          }
        }
      );
    };

    if (typeof request.requestAuthFromUserByDialog === 'function') {
      let dialogRes: backgroundTaskManager.UserAuthResult = notDetermined;
      try {
        dialogRes = await invokePrompt(true, BackgroundKeepAlive.DIALOG_AUTH_TIMEOUT_MS);
      } catch (dialogErr) {
        RuntimeDiagnostics.record(`Special scenario dialog prompt threw, falling back to banner: ${String(dialogErr)}`);
        dialogRes = notDetermined;
      }
      if (BackgroundKeepAlive.isSpecialScenarioAuthGranted(dialogRes) || dialogRes === deniedResult) {
        return dialogRes;
      }
      if (typeof request.requestAuthFromUser === 'function') {
        RuntimeDiagnostics.record(
          `Special scenario dialog returned ${dialogRes}; falling back to banner requestAuthFromUser`
        );
        try {
          return await invokePrompt(false, BackgroundKeepAlive.AUTH_TIMEOUT_MS);
        } catch (bannerErr) {
          RuntimeDiagnostics.record(`Special scenario banner prompt failed: ${String(bannerErr)}`);
          return notDetermined;
        }
      }
      return dialogRes;
    }
    return invokePrompt(false, BackgroundKeepAlive.AUTH_TIMEOUT_MS);
  }

  private static async tryStartSpecialScenario(ctx: common.UIAbilityContext, agent: WantAgent,
    generation: number, userInitiated: boolean): Promise<backgroundTaskManager.ContinuousTaskNotification | null> {
    if (BackgroundKeepAlive.specialScenarioUnauthorized) {
      RuntimeDiagnostics.record('Special scenario skipped: previously marked unauthorized in session');
      return null;
    }
    const request: backgroundTaskManager.ContinuousTaskRequest | null =
      BackgroundKeepAlive.buildSpecialScenarioRequest(agent);
    if (request === null) {
      RuntimeDiagnostics.record('Special scenario skipped: BackgroundTaskMode API unavailable on runtime');
      return null;
    }
    if (!await BackgroundKeepAlive.hasSpecialScenarioPermission()) {
      RuntimeDiagnostics.record('Special scenario skipped: KEEP_BACKGROUND_RUNNING_SPECIAL_SCENARIO ACL not granted');
      return null;
    }
    if (ctx !== BackgroundKeepAlive.abilityContext || generation !== BackgroundKeepAlive.generation) {
      throw new Error('后台运行申请已取消');
    }
    if (!BackgroundKeepAlive.isSpecialModeSupported(request)) {
      RuntimeDiagnostics.record('MODE_SPECIAL_SCENARIO_PROCESSING unsupported on current device; falling back to dataTransfer');
      return null;
    }
    let auth: backgroundTaskManager.UserAuthResult =
      await BackgroundKeepAlive.checkSpecialScenarioAuthState(ctx, request);
    if (!BackgroundKeepAlive.isSpecialScenarioAuthGranted(auth)) {
      if (!userInitiated) {
        RuntimeDiagnostics.record(`Special scenario auth unavailable in background (${auth}); falling back to dataTransfer`);
        return null;
      }
      await BackgroundKeepAlive.ensureNotificationEnabled(ctx);
      if (ctx !== BackgroundKeepAlive.abilityContext || generation !== BackgroundKeepAlive.generation) {
        throw new Error('后台运行申请已取消');
      }
      try {
        auth = await BackgroundKeepAlive.requestSpecialScenarioConsent(ctx, request);
      } catch (authErr) {
        RuntimeDiagnostics.record(`Special scenario consent failed, falling back to dataTransfer: ${String(authErr)}`);
        return null;
      }
      if (ctx !== BackgroundKeepAlive.abilityContext || generation !== BackgroundKeepAlive.generation) {
        throw new Error('后台运行申请已取消');
      }
      const deniedResult: backgroundTaskManager.UserAuthResult =
        backgroundTaskManager.UserAuthResult?.DENIED ?? (2 as backgroundTaskManager.UserAuthResult);
      if (!BackgroundKeepAlive.isSpecialScenarioAuthGranted(auth)) {
        if (auth === deniedResult) {
          BackgroundKeepAlive.specialScenarioUnauthorized = true;
        }
        RuntimeDiagnostics.record(`Special scenario user auth result=${auth}; falling back to dataTransfer`);
        return null;
      }
    }
    try {
      return await backgroundTaskManager.startBackgroundRunning(ctx, request);
    } catch (startErr) {
      RuntimeDiagnostics.record(
        `Special scenario startBackgroundRunning failed, falling back: ${BackgroundKeepAlive.describeError(startErr as BusinessError)}`
      );
      return null;
    }
  }

  private static async tryStartTaskKeeping(ctx: common.UIAbilityContext, agent: WantAgent,
    generation: number): Promise<backgroundTaskManager.ContinuousTaskNotification | null> {
    const devType: string = String(deviceInfo?.deviceType ?? '').toLowerCase();
    if (devType !== '2in1' && devType !== 'pc') {
      return null;
    }
    const keepMode: backgroundTaskManager.BackgroundTaskMode | undefined =
      backgroundTaskManager.BackgroundTaskMode?.MODE_TASK_KEEPING;
    const normalSubmode: backgroundTaskManager.BackgroundTaskSubmode | undefined =
      backgroundTaskManager.BackgroundTaskSubmode?.SUBMODE_NORMAL_NOTIFICATION;
    if (keepMode === undefined || normalSubmode === undefined) {
      return null;
    }
    if (ctx !== BackgroundKeepAlive.abilityContext || generation !== BackgroundKeepAlive.generation) {
      throw new Error('后台运行申请已取消');
    }
    const request: backgroundTaskManager.ContinuousTaskRequest = new backgroundTaskManager.ContinuousTaskRequest();
    request.backgroundTaskModes = [keepMode];
    request.backgroundTaskSubmodes = [normalSubmode];
    request.wantAgent = agent;
    if (typeof request.isModeSupported === 'function') {
      let supported: boolean = false;
      try {
        supported = request.isModeSupported();
      } catch (_supErr) {
        supported = false;
      }
      if (!supported) {
        return null;
      }
    }
    try {
      return await backgroundTaskManager.startBackgroundRunning(ctx, request);
    } catch (startErr) {
      RuntimeDiagnostics.record(
        `TaskKeeping startBackgroundRunning failed, falling back to dataTransfer: ${BackgroundKeepAlive.describeError(startErr as BusinessError)}`
      );
      return null;
    }
  }

  private static ensureListeners(): void {
    if (!BackgroundKeepAlive.cancelListening) {
      try {
        backgroundTaskManager.on('continuousTaskCancel', BackgroundKeepAlive.cancelListener);
        BackgroundKeepAlive.cancelListening = true;
      } catch (error) {
        throw new Error('注册后台任务取消监听失败：' + BackgroundKeepAlive.describeError(error as BusinessError));
      }
    }
    if (!BackgroundKeepAlive.suspendListening) {
      try {
        backgroundTaskManager.on('continuousTaskSuspend', BackgroundKeepAlive.suspendListener);
        BackgroundKeepAlive.suspendListening = true;
      } catch (_suspendErr) {
        // Optional on older runtimes or test harnesses.
      }
    }
    if (!BackgroundKeepAlive.activeListening) {
      try {
        backgroundTaskManager.on('continuousTaskActive', BackgroundKeepAlive.activeListener);
        BackgroundKeepAlive.activeListening = true;
      } catch (_activeErr) {
        // Optional on older runtimes or test harnesses.
      }
    }
  }

  private static async startTask(bundleName: string, abilityName: string,
    readBytes: () => Promise<number>, userInitiated: boolean): Promise<void> {
    const ctx: common.UIAbilityContext | null = BackgroundKeepAlive.abilityContext;
    if (BackgroundKeepAlive.active) { return; }
    if (ctx === null) {
      BackgroundKeepAlive.lastError = '无法启用后台连接：应用窗口尚未就绪';
      throw new Error(BackgroundKeepAlive.lastError);
    }
    const generation: number = BackgroundKeepAlive.generation;
    let taskId: number = -1;
    try {
      BackgroundKeepAlive.progressTick = 0;
      BackgroundKeepAlive.ensureListeners();
      const agent: WantAgent = await BackgroundKeepAlive.buildLaunchAgent(bundleName, abilityName);
      if (ctx !== BackgroundKeepAlive.abilityContext || generation !== BackgroundKeepAlive.generation) {
        throw new Error('后台运行申请已取消');
      }
      let chosenMode: LexiKeepAliveMode = 'specialScenario';
      let task: backgroundTaskManager.ContinuousTaskNotification | null =
        await BackgroundKeepAlive.tryStartSpecialScenario(ctx, agent, generation, userInitiated);
      if (task !== null) {
        BackgroundKeepAlive.releaseRunningLock();
      } else {
        task = await BackgroundKeepAlive.tryStartTaskKeeping(ctx, agent, generation);
        if (task !== null) {
          chosenMode = 'taskKeeping';
        } else {
          chosenMode = 'dataTransfer';
          const request: backgroundTaskManager.ContinuousTaskRequest = new backgroundTaskManager.ContinuousTaskRequest();
          request.backgroundTaskModes = [backgroundTaskManager.BackgroundTaskMode.MODE_DATA_TRANSFER];
          request.backgroundTaskSubmodes = [backgroundTaskManager.BackgroundTaskSubmode.SUBMODE_LIVE_VIEW_NOTIFICATION];
          request.wantAgent = agent;
          task = await backgroundTaskManager.startBackgroundRunning(ctx, request);
        }
      }
      taskId = task.continuousTaskId ?? -1;
      if (!Number.isFinite(taskId) || taskId < 0 || !Number.isFinite(task.notificationId)) {
        throw new Error('系统未返回有效的后台任务或通知标识');
      }
      if (ctx !== BackgroundKeepAlive.abilityContext || generation !== BackgroundKeepAlive.generation) {
        throw new Error('后台运行申请已取消');
      }
      BackgroundKeepAlive.continuousTaskId = taskId;
      BackgroundKeepAlive.notificationId = task.notificationId;
      BackgroundKeepAlive.activeMode = chosenMode;
      BackgroundKeepAlive.activeSlotType = task.slotType ?? (
        chosenMode === 'specialScenario' || chosenMode === 'taskKeeping'
          ? (notificationManager.SlotType.SERVICE_INFORMATION ?? notificationManager.SlotType.LIVE_VIEW)
          : notificationManager.SlotType.LIVE_VIEW
      );
      BackgroundKeepAlive.activeContentType = task.contentType ?? (
        chosenMode === 'specialScenario' || chosenMode === 'taskKeeping'
          ? (notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT ?? notificationManager.ContentType.NOTIFICATION_CONTENT_SYSTEM_LIVE_VIEW)
          : notificationManager.ContentType.NOTIFICATION_CONTENT_SYSTEM_LIVE_VIEW
      );
      BackgroundKeepAlive.active = true;
      await BackgroundKeepAlive.publishProgress(task.notificationId, readBytes, generation, true);
      if (generation !== BackgroundKeepAlive.generation || !BackgroundKeepAlive.active) {
        throw new Error('后台运行申请已取消');
      }
      if (chosenMode === 'taskKeeping' || chosenMode === 'dataTransfer') {
        await BackgroundKeepAlive.acquireOrRenewRunningLock();
      }
      BackgroundKeepAlive.scheduleProgress(task.notificationId, readBytes, generation);
      BackgroundKeepAlive.lastStatus = chosenMode === 'specialScenario'
        ? 'running:specialScenario'
        : chosenMode === 'taskKeeping'
          ? 'running:taskKeeping'
          : 'running:dataTransfer';
      RuntimeDiagnostics.record(
        `KeepAlive started (${BackgroundKeepAlive.lastStatus}) id=${taskId} notificationId=${task.notificationId}`
      );
    } catch (err) {
      if (BackgroundKeepAlive.continuousTaskId === taskId) {
        BackgroundKeepAlive.active = false;
        BackgroundKeepAlive.activeMode = 'none';
        BackgroundKeepAlive.continuousTaskId = -1;
        BackgroundKeepAlive.notificationId = -1;
      }
      BackgroundKeepAlive.releaseRunningLock();
      if (taskId >= 0) {
        try {
          const stopTask: Promise<void> = backgroundTaskManager.stopBackgroundRunning(ctx, taskId);
          await stopTask;
        } catch (_stopErr) {}
      }
      const detail: string = BackgroundKeepAlive.describeError(err as BusinessError);
      if (generation === BackgroundKeepAlive.generation) {
        BackgroundKeepAlive.lastStatus = `error:${detail}`;
        BackgroundKeepAlive.lastError = `无法启用后台连接：${detail}`;
      }
      RuntimeDiagnostics.record(`KeepAlive start failed: ${detail}`);
      throw new Error(`无法启用后台连接：${detail}`);
    } finally {
      BackgroundKeepAlive.releaseRelaySuspendDelay();
    }
  }

  static async inspectSpecialScenarioStateAsync(): Promise<LexiSpecialScenarioState> {
    const aclGranted: boolean = await BackgroundKeepAlive.hasSpecialScenarioPermission();
    const request: backgroundTaskManager.ContinuousTaskRequest | null =
      BackgroundKeepAlive.buildSpecialScenarioRequest();
    const modeSupported: boolean = request !== null && BackgroundKeepAlive.isSpecialModeSupported(request);
    const ctx: common.UIAbilityContext | null = BackgroundKeepAlive.abilityContext;
    let authNum: number = Number(backgroundTaskManager.UserAuthResult?.NOT_DETERMINED ?? 1);
    if (request === null || !modeSupported) {
      authNum = Number(backgroundTaskManager.UserAuthResult?.NOT_SUPPORTED ?? 0);
    } else if (aclGranted && ctx !== null) {
      const auth: backgroundTaskManager.UserAuthResult =
        await BackgroundKeepAlive.checkSpecialScenarioAuthState(ctx, request);
      authNum = Number(auth);
      if (BackgroundKeepAlive.isSpecialScenarioAuthGranted(auth)) {
        BackgroundKeepAlive.specialScenarioUnauthorized = false;
      }
    }
    return {
      aclGranted: aclGranted,
      modeSupported: modeSupported,
      authResult: authNum,
      active: BackgroundKeepAlive.active,
      activeMode: BackgroundKeepAlive.activeMode,
      lastStatus: BackgroundKeepAlive.lastStatus,
      lastError: BackgroundKeepAlive.lastError
    };
  }

  static activateSpecialScenarioAsync(
    bundleName: string,
    abilityName: string,
    readBytes?: () => Promise<number>,
    keepRunningAfterAuth: boolean = false
  ): Promise<LexiSpecialScenarioActivationResult> {
    const operation: Promise<LexiSpecialScenarioActivationResult> =
      BackgroundKeepAlive.pending.then((): Promise<LexiSpecialScenarioActivationResult> =>
        BackgroundKeepAlive.doActivateSpecialScenarioAsync(bundleName, abilityName, readBytes, keepRunningAfterAuth)
      );
    BackgroundKeepAlive.pending = operation.then((): void => {}, (): void => {});
    return operation;
  }

  private static async doActivateSpecialScenarioAsync(
    bundleName: string,
    abilityName: string,
    readBytes?: () => Promise<number>,
    keepRunningAfterAuth: boolean = false
  ): Promise<LexiSpecialScenarioActivationResult> {
    const ctx: common.UIAbilityContext | null = BackgroundKeepAlive.abilityContext;
    if (ctx === null) {
      return {
        ok: false,
        authDenied: false,
        activeMode: BackgroundKeepAlive.activeMode,
        authResult: 1,
        messageZh: '应用窗口尚未就绪，请返回主界面后重试',
        messageEn: 'Application window context is not ready yet'
      };
    }
    const request: backgroundTaskManager.ContinuousTaskRequest | null =
      BackgroundKeepAlive.buildSpecialScenarioRequest();
    if (request === null || !BackgroundKeepAlive.isSpecialModeSupported(request)) {
      return {
        ok: false,
        authDenied: false,
        activeMode: BackgroundKeepAlive.activeMode,
        authResult: 0,
        messageZh: '当前设备或系统版本不支持特殊场景长时任务（MODE_SPECIAL_SCENARIO_PROCESSING）',
        messageEn: 'MODE_SPECIAL_SCENARIO_PROCESSING is not supported on this device'
      };
    }
    const aclGranted: boolean = await BackgroundKeepAlive.hasSpecialScenarioPermission();
    if (!aclGranted) {
      return {
        ok: false,
        authDenied: false,
        activeMode: BackgroundKeepAlive.activeMode,
        authResult: 0,
        messageZh: '当前安装包未获得 ohos.permission.KEEP_BACKGROUND_RUNNING_SPECIAL_SCENARIO 签名 ACL 授权',
        messageEn: 'ACL permission ohos.permission.KEEP_BACKGROUND_RUNNING_SPECIAL_SCENARIO is not granted in signing profile'
      };
    }

    BackgroundKeepAlive.specialScenarioUnauthorized = false;
    BackgroundKeepAlive.userCancelled = false;
    await BackgroundKeepAlive.ensureNotificationEnabled(ctx);
    const agent: WantAgent = await BackgroundKeepAlive.buildLaunchAgent(bundleName, abilityName);
    request.wantAgent = agent;

    let auth: backgroundTaskManager.UserAuthResult =
      await BackgroundKeepAlive.checkSpecialScenarioAuthState(ctx, request);
    if (!BackgroundKeepAlive.isSpecialScenarioAuthGranted(auth)) {
      try {
        auth = await BackgroundKeepAlive.requestSpecialScenarioConsent(ctx, request);
      } catch (err) {
        const errDetail: string = BackgroundKeepAlive.describeError(err as BusinessError);
        RuntimeDiagnostics.record(`Manual special scenario consent error: ${errDetail}`);
        return {
          ok: false,
          authDenied: false,
          activeMode: BackgroundKeepAlive.activeMode,
          authResult: Number(auth),
          messageZh: `请求特殊场景后台授权失败：${errDetail}`,
          messageEn: `Failed to request special scenario authorization: ${errDetail}`
        };
      }
    }

    const deniedResult: backgroundTaskManager.UserAuthResult =
      backgroundTaskManager.UserAuthResult?.DENIED ?? (2 as backgroundTaskManager.UserAuthResult);
    if (!BackgroundKeepAlive.isSpecialScenarioAuthGranted(auth)) {
      if (auth === deniedResult) {
        BackgroundKeepAlive.specialScenarioUnauthorized = true;
        return {
          ok: false,
          authDenied: true,
          activeMode: BackgroundKeepAlive.activeMode,
          authResult: Number(auth),
          messageZh: '系统已记录为「不允许」后台运行，不再重复弹窗；请点击「打开系统应用设置」手动开启后台运行权限',
          messageEn: 'Background running was denied by user. Open System App Settings to allow background running.'
        };
      }
      return {
        ok: false,
        authDenied: false,
        activeMode: BackgroundKeepAlive.activeMode,
        authResult: Number(auth),
        messageZh: '未收到系统授权确认，请查看系统弹窗或顶部通知栏授权横幅后重试',
        messageEn: 'Authorization not confirmed yet. Check the system dialog or notification banner and retry.'
      };
    }

    if (keepRunningAfterAuth) {
      if (BackgroundKeepAlive.active && BackgroundKeepAlive.activeMode === 'specialScenario') {
        return {
          ok: true,
          authDenied: false,
          activeMode: 'specialScenario',
          authResult: Number(auth),
          messageZh: '特殊场景长时保活已激活（running:specialScenario）',
          messageEn: 'Special scenario background keep-alive is active (running:specialScenario)'
        };
      }
      const prevNotifId: number = BackgroundKeepAlive.notificationId;
      const wasDataTransfer: boolean = BackgroundKeepAlive.active && BackgroundKeepAlive.activeMode === 'dataTransfer';
      if (BackgroundKeepAlive.active) {
        BackgroundKeepAlive.clearRefreshTimer();
        await BackgroundKeepAlive.stopTask();
        if (wasDataTransfer && prevNotifId >= 0 && typeof notificationManager?.cancel === 'function') {
          try { await notificationManager.cancel(prevNotifId); } catch (_cancelErr) {}
        }
      }
      const reader: () => Promise<number> = readBytes ??
        (async (): Promise<number> => BackgroundKeepAlive.lastPublishedBytes);
      try {
        await BackgroundKeepAlive.startTask(bundleName, abilityName, reader, true);
      } catch (startErr) {
        const startDetail: string = BackgroundKeepAlive.describeError(startErr as BusinessError);
        return {
          ok: false,
          authDenied: false,
          activeMode: BackgroundKeepAlive.activeMode,
          authResult: Number(auth),
          messageZh: `后台保活切换失败：${startDetail}`,
          messageEn: `Failed to switch background keep-alive: ${startDetail}`
        };
      }
      if (BackgroundKeepAlive.activeMode === 'specialScenario') {
        return {
          ok: true,
          authDenied: false,
          activeMode: 'specialScenario',
          authResult: Number(auth),
          messageZh: '已成功激活并切换为特殊场景长时保活（running:specialScenario）',
          messageEn: 'Activated and switched to special scenario keep-alive (running:specialScenario)'
        };
      }
      return {
        ok: false,
        authDenied: false,
        activeMode: BackgroundKeepAlive.activeMode,
        authResult: Number(auth),
        messageZh: `授权已通过，但特殊场景长时任务启动受限，当前运行于 ${BackgroundKeepAlive.lastStatus}`,
        messageEn: `Authorized, but special scenario task fell back to ${BackgroundKeepAlive.lastStatus}`
      };
    }

    // VPN is currently idle: run a real start/stop preflight to confirm OS accepts MODE_SPECIAL_SCENARIO_PROCESSING.
    try {
      const preflight: backgroundTaskManager.ContinuousTaskNotification =
        await backgroundTaskManager.startBackgroundRunning(ctx, request);
      const preflightTaskId: number = preflight.continuousTaskId ?? -1;
      if (preflightTaskId >= 0) {
        await backgroundTaskManager.stopBackgroundRunning(ctx, preflightTaskId);
      }
      RuntimeDiagnostics.record(`Special scenario preflight verified id=${preflightTaskId} auth=${auth}`);
      return {
        ok: true,
        authDenied: false,
        activeMode: BackgroundKeepAlive.activeMode,
        authResult: Number(auth),
        messageZh: '特殊场景后台保活已授权并通过系统校验！连接 VPN 时将自动以 specialScenario 模式激活',
        messageEn: 'Special scenario keep-alive authorized and verified! It will activate automatically when VPN connects.'
      };
    } catch (preErr) {
      const preDetail: string = BackgroundKeepAlive.describeError(preErr as BusinessError);
      RuntimeDiagnostics.record(`Special scenario preflight failed: ${preDetail}`);
      return {
        ok: false,
        authDenied: false,
        activeMode: BackgroundKeepAlive.activeMode,
        authResult: Number(auth),
        messageZh: `系统长时任务校验未通过：${preDetail}`,
        messageEn: `System continuous task verification failed: ${preDetail}`
      };
    }
  }

  static async upgradeToSpecialScenarioIfAuthorizedAsync(
    bundleName: string,
    abilityName: string,
    readBytes: () => Promise<number>
  ): Promise<boolean> {
    if (!BackgroundKeepAlive.active || BackgroundKeepAlive.activeMode === 'specialScenario' ||
      BackgroundKeepAlive.userCancelled) {
      return BackgroundKeepAlive.activeMode === 'specialScenario';
    }
    const ctx: common.UIAbilityContext | null = BackgroundKeepAlive.abilityContext;
    const request: backgroundTaskManager.ContinuousTaskRequest | null =
      BackgroundKeepAlive.buildSpecialScenarioRequest();
    if (ctx === null || request === null || !BackgroundKeepAlive.isSpecialModeSupported(request)) {
      return false;
    }
    if (!await BackgroundKeepAlive.hasSpecialScenarioPermission()) {
      return false;
    }
    const auth: backgroundTaskManager.UserAuthResult =
      await BackgroundKeepAlive.checkSpecialScenarioAuthState(ctx, request);
    if (!BackgroundKeepAlive.isSpecialScenarioAuthGranted(auth)) {
      return false;
    }
    BackgroundKeepAlive.specialScenarioUnauthorized = false;
    const res: LexiSpecialScenarioActivationResult =
      await BackgroundKeepAlive.activateSpecialScenarioAsync(bundleName, abilityName, readBytes, true);
    return res.ok && res.activeMode === 'specialScenario';
  }

  static async openAppBackgroundSettingsAsync(bundleName: string): Promise<boolean> {
    const ctx: common.UIAbilityContext | null = BackgroundKeepAlive.abilityContext;
    if (ctx === null || typeof ctx.startAbility !== 'function') {
      return false;
    }
    try {
      await ctx.startAbility({
        bundleName: 'com.huawei.hmos.settings',
        abilityName: 'com.huawei.hmos.settings.MainAbility',
        uri: 'application_info_entry',
        parameters: {
          pushParams: bundleName
        }
      });
      return true;
    } catch (_firstErr) {
      try {
        await ctx.startAbility({
          bundleName: 'com.huawei.hmos.settings',
          abilityName: 'com.huawei.hmos.settings.MainAbility'
        });
        return true;
      } catch (_secondErr) {
        return false;
      }
    }
  }

  static stop(): Promise<void> {
    // Invalidate queued starts and in-flight progress reads immediately.
    BackgroundKeepAlive.clearRefreshTimer();
    BackgroundKeepAlive.pending = BackgroundKeepAlive.pending.then(() => BackgroundKeepAlive.stopTask());
    return BackgroundKeepAlive.pending;
  }

  private static async stopTask(): Promise<void> {
    const ctx: common.UIAbilityContext | null = BackgroundKeepAlive.abilityContext;
    const taskId: number = BackgroundKeepAlive.continuousTaskId;
    BackgroundKeepAlive.active = false;
    BackgroundKeepAlive.activeMode = 'none';
    BackgroundKeepAlive.continuousTaskId = -1;
    BackgroundKeepAlive.notificationId = -1;
    BackgroundKeepAlive.lastPublishedBytes = 0;
    BackgroundKeepAlive.progressTick = 0;
    BackgroundKeepAlive.lastStatus = 'stopped';
    BackgroundKeepAlive.lastError = '';
    BackgroundKeepAlive.userCancelled = false;
    BackgroundKeepAlive.releaseRunningLock();
    BackgroundKeepAlive.releaseRelaySuspendDelay();
    if (ctx === null || taskId < 0) { return; }
    try {
      const stopTask: Promise<void> = backgroundTaskManager.stopBackgroundRunning(ctx, taskId);
      await stopTask;
      RuntimeDiagnostics.record(`KeepAlive stopped id=${taskId}`);
    } catch (err) {
      RuntimeDiagnostics.record(`Stop continuous task warning: ${BackgroundKeepAlive.describeError(err as BusinessError)}`);
    }
  }
}
