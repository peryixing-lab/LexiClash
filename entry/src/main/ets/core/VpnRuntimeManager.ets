import type { Want } from '@kit.AbilityKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { connection, http, vpnExtension } from '@kit.NetworkKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { writeTextAtomic } from './AtomicTextFile';
import {
  BackgroundKeepAlive,
  LexiSpecialScenarioActivationResult,
  LexiSpecialScenarioState
} from './BackgroundKeepAlive';
import { DnsAnswerItem, ExternalResourceItem } from './CoreProtocol';
import { DnsDiagnostics } from './DnsDiagnostics';
import { ProviderCategory, ProviderReport } from './ProviderCatalog';
import { readProviders } from './ProviderReader';
import { LexiRuleEntry, RuleMatcher } from './RuleMatcher';
import { RuntimeDiagnostics } from './RuntimeDiagnostics';
import { VpnAuthorization } from './VpnAuthorization';
import { AppAccessControl, LexiAppAccessPolicy } from './AppAccessControl';
import { LexiTunSettings, TunConfig } from './TunConfig';

export interface LexiVpnCommand {
  sessionId: string;
  action: string;
  requestedAt: number;
  secret: string;
  accessControl?: LexiAppAccessPolicy;
  tun?: LexiTunSettings;
}

export interface LexiVpnRuntimeStatus {
  sessionId: string;
  status: string;
  stage?: string;
  error: string;
  updatedAt: number;
  cleanupComplete: boolean;
  accessControl?: LexiAppAccessPolicy;
  tun?: LexiTunSettings;
}

export interface LexiControllerTraffic {
  uploadTotal: number;
  downloadTotal: number;
  connections: Array<Record<string, Object>>;
}

export type LexiDnsAnswerEntry = DnsAnswerItem;

export interface LexiDnsQueryResponse {
  status: number;
  answers: LexiDnsAnswerEntry[];
  durationMs: number;
  truncated?: boolean;
}

class ControllerHttpError extends Error {
  status: number;

  constructor(status: number, detail: string) {
    super(`控制器返回 HTTP ${status}${detail.length > 0 ? '：' + detail : ''}`);
    this.status = status;
  }
}

export class VpnRuntimeManager {
  static readonly BUNDLE_NAME: string = 'com.lovexjy.lexiclash';
  private static readonly EXTENSION_ABILITY_NAME: string = 'LexiVpnExtension';
  readonly controllerUrl: string = 'http://127.0.0.1:9090';

  private filesDir: string = '';
  private secretValue: string = '';
  private netConn: connection.NetConnection | null = null;
  private lastPhysicalNetId: number = 0;
  private netLostObserved: boolean = false;
  private configQueue: Promise<void> = Promise.resolve<void>(undefined);
  private recoveringPromise: Promise<boolean> | null = null;
  private transitioning: boolean = false;
  private consecutiveRecoveryFailures: number = 0;
  private lastRecoveryAttemptAt: number = 0;

  setFilesDir(filesDir: string): void {
    this.filesDir = filesDir;
    this.loadSecretFromDisk();
  }

  enableBackgroundWatchdog(): void {
    RuntimeDiagnostics.setVpnProcessDiedHandler((reason: string): void => {
      if (this.shouldKeepVpnRunning()) {
        this.recoverVpnIfInterrupted(`vpn-process-died:${reason}`);
      }
    });
    BackgroundKeepAlive.setSystemCancelHandler((): void => {
      if (this.shouldKeepVpnRunning()) {
        this.recoverVpnIfInterrupted('keepalive-system-event');
      }
    });
  }

  setSecret(secret: string): void {
    if (secret.length > 0) {
      this.secretValue = secret;
    }
  }

  getFilesDir(): string {
    return this.filesDir;
  }

  getSecret(): string {
    return this.secretValue;
  }

  private vpnWant(): Want {
    return {
      deviceId: '',
      bundleName: VpnRuntimeManager.BUNDLE_NAME,
      abilityName: VpnRuntimeManager.EXTENSION_ABILITY_NAME
    };
  }

  private static describeStartStage(stage: string): string {
    switch (stage) {
      case 'geodata':
        return '地理数据库初始化';
      case 'core':
        return '内核配置加载';
      case 'tun':
        return '系统 VPN 网卡创建';
      case 'native-tun':
        return '内核 TUN 接管';
      default:
        return '初始化';
    }
  }

  private generateRandomToken(): string {
    const chars: string = '0123456789abcdef';
    try {
      // SDK 26.0.1 includes "[since 12]" in its check. Use the actual Rand capability at runtime.
      if (canIUse('SystemCapability.Security.CryptoFramework.Rand')) {
        // @SuppressWarnings syscap
        const rand: cryptoFramework.Random = cryptoFramework.createRandom();
        // @SuppressWarnings syscap
        const blob: cryptoFramework.DataBlob = rand.generateRandomSync(16);
        if (blob && blob.data && blob.data.length >= 16) {
          let hex: string = '';
          for (let i: number = 0; i < blob.data.length; i++) {
            const byteVal: number = blob.data[i];
            hex += chars.charAt((byteVal >> 4) & 0x0f) + chars.charAt(byteVal & 0x0f);
          }
          return `${Date.now().toString(16)}_${hex}`;
        }
      }
    } catch (_cryptoErr) {
      // Fall back on mocked host runtimes without CryptoArchitectureKit.
    }
    let token: string = `${Date.now().toString(16)}_`;
    for (let i: number = 0; i < 32; i++) {
      token += chars.charAt(Math.floor(Math.random() * chars.length));
    }
    return token;
  }

  private writePrivateFile(name: string, content: string): void {
    if (this.filesDir.length === 0) {
      throw new Error('应用沙箱目录尚未就绪');
    }
    const targetPath: string = `${this.filesDir}/${name}`;
    writeTextAtomic(targetPath, content, fs.OpenMode.READ_WRITE);
  }

  private loadSecretFromDisk(): void {
    if (this.filesDir.length === 0) {
      return;
    }
    try {
      const raw: string = fs.readTextSync(`${this.filesDir}/vpn-command.json`);
      const cmd: LexiVpnCommand = JSON.parse(raw) as LexiVpnCommand;
      if (typeof cmd.secret === 'string' && cmd.secret.length > 0) {
        this.secretValue = cmd.secret;
      }
    } catch (_err) {
      // ignore missing command file
    }
  }

  getRuntimeStatus(): LexiVpnRuntimeStatus {
    if (this.filesDir.length === 0) {
      return { sessionId: '', status: 'stopped', error: '', updatedAt: 0, cleanupComplete: true };
    }
    try {
      const raw: string = fs.readTextSync(`${this.filesDir}/vpn-status.json`);
      return JSON.parse(raw) as LexiVpnRuntimeStatus;
    } catch (_err) {
      return { sessionId: '', status: 'stopped', error: '', updatedAt: 0, cleanupComplete: true };
    }
  }

  runtimeIsFresh(state: LexiVpnRuntimeStatus): boolean {
    return typeof state.sessionId === 'string' && state.sessionId.length > 0 && Date.now() - state.updatedAt < 15000;
  }

  getSessionStartedAt(): number {
    if (this.filesDir.length === 0) {
      return 0;
    }
    try {
      const raw: string = fs.readTextSync(`${this.filesDir}/vpn-session.json`);
      const data: Record<string, number> = JSON.parse(raw) as Record<string, number>;
      return Number(data['startedAt'] ?? 0);
    } catch (_err) {
      return 0;
    }
  }

  requestVpnStop(): string {
    if (this.filesDir.length === 0) {
      return '';
    }
    let cmd: LexiVpnCommand;
    try {
      cmd = JSON.parse(fs.readTextSync(`${this.filesDir}/vpn-command.json`)) as LexiVpnCommand;
    } catch (_err) {
      cmd = {
        sessionId: this.getRuntimeStatus().sessionId || '',
        action: 'stop',
        requestedAt: Date.now(),
        secret: this.secretValue
      };
    }
    cmd.action = 'stop';
    cmd.requestedAt = Date.now();
    try {
      this.writePrivateFile('vpn-command.json', JSON.stringify(cmd));
    } catch (_err) {
      // ignore write failure on cleanup
    }
    return cmd.sessionId;
  }

  private async pauseFor(ms: number): Promise<void> {
    await new Promise<void>((resolve: () => void): void => {
      setTimeout(resolve, ms);
    });
  }

  async releaseVpn(): Promise<void> {
    const initial: LexiVpnRuntimeStatus = this.getRuntimeStatus();
    // A clean or never-started session owns no TUN or controller. Probing a
    // closed loopback port on every connect adds a full HTTP timeout on device.
    if (initial.cleanupComplete && (initial.status === 'stopped' || initial.status === 'error')) { return; }
    const sessionId: string = this.requestVpnStop();
    let abilityStopped: boolean = false;
    if (!this.runtimeIsFresh(initial) || initial.cleanupComplete) {
      try {
        await vpnExtension.stopVpnExtensionAbility(this.vpnWant());
      } catch (_err) {
        // ignore if extension was never running
      }
      abilityStopped = true;
    }
    if (sessionId.length === 0 && abilityStopped) {
      return;
    }
    const startedReleaseAt: number = Date.now();
    const deadline: number = startedReleaseAt + 18000;
    let deadSessionChecked: boolean = false;
    while (Date.now() < deadline) {
      const state: LexiVpnRuntimeStatus = this.getRuntimeStatus();
      if (state.sessionId === sessionId && state.cleanupComplete &&
        (state.status === 'stopped' || state.status === 'error')) {
        if (!abilityStopped) {
          try {
            await vpnExtension.stopVpnExtensionAbility(this.vpnWant());
          } catch (_err) {
            // ignore
          }
        }
        return;
      }
      if (abilityStopped && !this.runtimeIsFresh(state)) {
        try {
          await this.request('/version', http.RequestMethod.GET, '', 400, 400);
        } catch (_err) {
          return;
        }
      }
      // If the prior extension process was killed by OS recently (<15s ago), it will never
      // observe vpn-command.json. Detect dead TUN + dead controller early instead of waiting 11s.
      if (!abilityStopped && !deadSessionChecked && Date.now() - startedReleaseAt >= 600 &&
        state.status !== 'stopping' && state.status !== 'stopped') {
        deadSessionChecked = true;
        const checks: boolean[] = await Promise.all<boolean>([
          this.systemVpnIsActive(),
          this.request('/version', http.RequestMethod.GET, '', 400, 400).then(
            (): boolean => true,
            (): boolean => false
          )
        ]);
        if (!checks[0] && !checks[1]) {
          try {
            await vpnExtension.stopVpnExtensionAbility(this.vpnWant());
          } catch (_err) {
            // ignore
          }
          return;
        }
      }
      if (!abilityStopped && Date.now() - startedReleaseAt >= 3500) {
        try {
          await vpnExtension.stopVpnExtensionAbility(this.vpnWant());
        } catch (_err) {
          // ignore
        }
        abilityStopped = true;
      }
      await this.pauseFor(80);
    }
    throw new Error('上次 VPN 尚未释放，请稍后重试');
  }

  prepareStartFiles(yamlContent: string, selectionsMap: Record<string, string>,
    accessControl: LexiAppAccessPolicy = AppAccessControl.unrestricted(),
    tun: LexiTunSettings = TunConfig.defaults()): string {
    const accessError: string = AppAccessControl.validationError(accessControl);
    if (accessError.length > 0) { throw new Error(accessError); }
    const tunError: string = TunConfig.validationError(tun);
    if (tunError.length > 0) { throw new Error(tunError); }
    if (this.secretValue.length === 0) {
      this.secretValue = this.generateRandomToken();
    }
    this.writePrivateFile('proxy-selections.json', JSON.stringify(selectionsMap));
    this.writePrivateFile('config.yaml', yamlContent);
    const sessionId: string = this.generateRandomToken();
    const cmd: LexiVpnCommand = {
      sessionId: sessionId,
      action: 'start',
      requestedAt: Date.now(),
      secret: this.secretValue,
      accessControl: accessControl,
      tun: tun
    };
    this.writePrivateFile('vpn-command.json', JSON.stringify(cmd));
    return sessionId;
  }

  async startVpn(yamlContent: string, selectionsMap: Record<string, string>,
    accessControl: LexiAppAccessPolicy = AppAccessControl.unrestricted(),
    tun: LexiTunSettings = TunConfig.defaults()): Promise<void> {
    const accessError: string = AppAccessControl.validationError(accessControl);
    if (accessError.length > 0) { throw new Error(accessError); }
    const tunError: string = TunConfig.validationError(tun);
    if (tunError.length > 0) { throw new Error(tunError); }
    this.transitioning = true;
    this.consecutiveRecoveryFailures = 0;
    this.lastRecoveryAttemptAt = 0;
    try {
      if (this.recoveringPromise !== null) {
        const recovering: Promise<boolean> = this.recoveringPromise;
        try { await recovering; } catch (_err) {}
      }
      await this.releaseVpn();
      if (BackgroundKeepAlive.isActive()) {
        await BackgroundKeepAlive.stop();
      }
      const sessionId: string = this.prepareStartFiles(yamlContent, selectionsMap, accessControl, tun);
      let denied: boolean = false;
      let rejectAuthorization: ((reason: Error) => void) | undefined = undefined;
      const authorizationDenied: Promise<void> = new Promise<void>(
        (_resolve: () => void, reject: (reason: Error) => void): void => {
          rejectAuthorization = reject;
        }
      );

      VpnAuthorization.subscribe((authorized: boolean): void => {
        denied = !authorized;
        if (denied && rejectAuthorization) {
          rejectAuthorization(new Error('未授权 VPN，请重新连接并允许系统授权'));
        }
      });

      let startTimeoutId: number = -1;
      try {
        try {
          await Promise.race<void>([
            vpnExtension.startVpnExtensionAbility(this.vpnWant()),
            authorizationDenied,
            new Promise<void>((_resolve: () => void, reject: (reason: Error) => void): void => {
              startTimeoutId = setTimeout((): void => {
                reject(new Error('系统 VPN 授权或扩展启动超时（模拟器若不支持系统 VPN 服务可连接真机使用）'));
              }, 60000);
            })
          ]);
        } finally {
          if (startTimeoutId !== -1) {
            clearTimeout(startTimeoutId);
          }
        }

        const deadline: number = Date.now() + 45000;
        let ready: boolean = false;
        let sawExtensionStarting: boolean = false;
        let lastStage: string = '';
        while (Date.now() < deadline) {
          if (denied) {
            throw new Error('未授权 VPN，请重新连接并允许系统授权');
          }
          const state: LexiVpnRuntimeStatus = this.getRuntimeStatus();
          if (state.sessionId === sessionId) {
            sawExtensionStarting = true;
            if (typeof state.stage === 'string' && state.stage.length > 0) {
              lastStage = state.stage;
            }
            if (state.status === 'error') {
              throw new Error(state.error || 'VPN 启动失败');
            }
            if (state.status === 'running') {
              ready = true;
              break;
            }
            if (state.status === 'stopped') {
              throw new Error('VPN 启动已取消');
            }
          }
          await this.pauseFor(60);
        }
        if (!ready) {
          RuntimeDiagnostics.record(
            `VPN start timeout session=${sessionId} sawStarting=${sawExtensionStarting} stage=${lastStage || 'none'}`
          );
          if (!sawExtensionStarting) {
            throw new Error('VPN 扩展进程未响应启动，请确认设备支持系统 VPN 扩展后重试');
          }
          const stageLabel: string = VpnRuntimeManager.describeStartStage(lastStage);
          throw new Error(`VPN 启动超时（停留在${stageLabel}阶段），请检查配置或网络后重试`);
        }
        // Verify the task and its first progress update before reporting a
        // connection that can survive backgrounding.
        await this.startKeepAlive(true);
      } catch (error) {
        // Authorization can fail before the extension writes any status. Cancel its pending start too.
        this.requestVpnStop();
        try {
          await this.releaseVpn();
        } catch (_releaseErr) {
          // ignore secondary cleanup error
        }
        await BackgroundKeepAlive.stop();
        if (error instanceof Error) {
          throw error;
        }
        throw new Error(String(error));
      } finally {
        VpnAuthorization.unsubscribe();
      }
    } finally {
      this.transitioning = false;
    }
  }

  shouldKeepVpnRunning(): boolean {
    if (this.filesDir.length === 0) {
      return false;
    }
    try {
      const raw: string = fs.readTextSync(`${this.filesDir}/vpn-command.json`);
      const cmd: LexiVpnCommand = JSON.parse(raw) as LexiVpnCommand;
      return cmd.action === 'start' && fs.accessSync(`${this.filesDir}/config.yaml`);
    } catch (_err) {
      return false;
    }
  }

  recoverVpnIfInterrupted(reason: string = 'watchdog'): Promise<boolean> {
    if (this.recoveringPromise !== null) {
      return this.recoveringPromise;
    }
    if (this.transitioning || !this.shouldKeepVpnRunning()) {
      return Promise.resolve(false);
    }
    if (this.consecutiveRecoveryFailures >= 3 && Date.now() - this.lastRecoveryAttemptAt < 15000) {
      RuntimeDiagnostics.record(`VPN recovery cooldown active reason=${reason} failures=${this.consecutiveRecoveryFailures}`);
      return Promise.resolve(false);
    }
    const task: Promise<boolean> = BackgroundKeepAlive.runWithSuspendDelay(
      `VPN recovery:${reason}`,
      (): Promise<boolean> => this.doRecoverVpnSession(reason)
    ).then(async (recovered: boolean): Promise<boolean> => {
      if (recovered && !this.transitioning && this.shouldKeepVpnRunning() && !BackgroundKeepAlive.isActive()) {
        try {
          await this.startKeepAlive(false);
        } catch (kaErr) {
          RuntimeDiagnostics.record(`Post-recovery keepalive re-arm unavailable: ${String(kaErr)}`);
        }
      }
      return recovered;
    }).finally((): void => {
      if (this.recoveringPromise === task) {
        this.recoveringPromise = null;
      }
    });
    this.recoveringPromise = task;
    return task;
  }

  private async waitForRecoveryTeardown(previousSessionId: string): Promise<void> {
    const teardownDeadline: number = Date.now() + 5000;
    while (Date.now() < teardownDeadline) {
      if (this.transitioning || !this.shouldKeepVpnRunning()) {
        return;
      }
      const state: LexiVpnRuntimeStatus = this.getRuntimeStatus();
      const statusCleared: boolean = previousSessionId.length > 0 && state.sessionId === previousSessionId &&
        state.cleanupComplete && (state.status === 'stopped' || state.status === 'error');
      const tunActive: boolean = await this.systemVpnIsActive();
      if (!tunActive) {
        if (statusCleared) {
          return;
        }
        try {
          await this.request('/version', http.RequestMethod.GET, '', 500);
        } catch (_err) {
          return;
        }
      }
      await this.pauseFor(150);
    }
  }

  private async doRecoverVpnSession(reason: string): Promise<boolean> {
    if (this.transitioning || !this.shouldKeepVpnRunning()) {
      return false;
    }
    try {
      const tunActive: boolean = await this.systemVpnIsActive();
      if (tunActive) {
        try {
          await this.checkController();
          this.consecutiveRecoveryFailures = 0;
          if (!BackgroundKeepAlive.isActive()) {
            try {
              await this.startKeepAlive(false);
            } catch (kaErr) {
              RuntimeDiagnostics.record(`KeepAlive recovery unavailable in background: ${String(kaErr)}`);
            }
          }
          return true;
        } catch (_ctrlErr) {
          // Controller unreachable despite TUN; proceed to restart extension.
        }
      }
    } catch (_checkErr) {}

    if (this.transitioning || !this.shouldKeepVpnRunning()) {
      return false;
    }
    let currentCmd: LexiVpnCommand;
    try {
      currentCmd = JSON.parse(fs.readTextSync(`${this.filesDir}/vpn-command.json`)) as LexiVpnCommand;
    } catch (_err) {
      return false;
    }
    if (currentCmd.action !== 'start') {
      return false;
    }
    if (typeof currentCmd.secret === 'string' && currentCmd.secret.length > 0) {
      this.secretValue = currentCmd.secret;
    } else if (this.secretValue.length === 0) {
      this.secretValue = this.generateRandomToken();
    }
    const nextSessionId: string = this.generateRandomToken();
    const nextCmd: LexiVpnCommand = {
      sessionId: nextSessionId,
      action: 'start',
      requestedAt: Date.now(),
      secret: this.secretValue,
      accessControl: currentCmd.accessControl ?? AppAccessControl.unrestricted(),
      tun: currentCmd.tun ?? TunConfig.defaults()
    };
    RuntimeDiagnostics.record(`Recovering interrupted VPN session reason=${reason} session=${nextSessionId}`);
    this.lastRecoveryAttemptAt = Date.now();
    this.consecutiveRecoveryFailures++;
    try {
      try {
        await vpnExtension.stopVpnExtensionAbility(this.vpnWant());
      } catch (_stopErr) {}
      await this.waitForRecoveryTeardown(currentCmd.sessionId);
      if (this.transitioning || !this.shouldKeepVpnRunning()) {
        this.consecutiveRecoveryFailures = 0;
        return false;
      }
      this.writePrivateFile('vpn-command.json', JSON.stringify(nextCmd));
      await vpnExtension.startVpnExtensionAbility(this.vpnWant());
      const deadline: number = Date.now() + 15000;
      while (Date.now() < deadline) {
        if (this.transitioning || !this.shouldKeepVpnRunning()) {
          this.consecutiveRecoveryFailures = 0;
          return false;
        }
        const state: LexiVpnRuntimeStatus = this.getRuntimeStatus();
        if (state.sessionId === nextSessionId) {
          if (state.status === 'running') {
            this.consecutiveRecoveryFailures = 0;
            if (!BackgroundKeepAlive.isActive()) {
              try {
                await this.startKeepAlive(false);
              } catch (kaErr) {
                RuntimeDiagnostics.record(`KeepAlive recovery unavailable after restart: ${String(kaErr)}`);
              }
            }
            RuntimeDiagnostics.record(`VPN session recovered in background session=${nextSessionId}`);
            return true;
          }
          if (state.status === 'error' || state.status === 'stopped') {
            RuntimeDiagnostics.record(`VPN recovery failed status=${state.status} error=${state.error}`);
            return false;
          }
        }
        await this.pauseFor(200);
      }
    } catch (err) {
      RuntimeDiagnostics.record(`VPN recovery exception: ${String(err)}`);
    }
    return false;
  }

  private buildKeepAliveBytesReader(): () => Promise<number> {
    let firstProbe: boolean = true;
    return async (): Promise<number> => {
      const checkTunnel: boolean = !firstProbe;
      firstProbe = false;
      try {
        if (checkTunnel && !this.transitioning && this.shouldKeepVpnRunning() && !await this.systemVpnIsActive()) {
          RuntimeDiagnostics.record('System TUN interface missing during background check; triggering recovery');
          await this.recoverVpnIfInterrupted('system-vpn-missing');
        }
        return await this.getTransferredBytes();
      } catch (err) {
        if (!this.transitioning && this.shouldKeepVpnRunning()) {
          const recovered: boolean = await this.recoverVpnIfInterrupted('keepalive-poll-error');
          if (recovered) {
            return await this.getTransferredBytes();
          }
        }
        throw err instanceof Error ? err : new Error(String(err));
      }
    };
  }

  private startKeepAlive(userInitiated: boolean = false): Promise<void> {
    return BackgroundKeepAlive.start(
      VpnRuntimeManager.BUNDLE_NAME,
      'EntryAbility',
      this.buildKeepAliveBytesReader(),
      userInitiated
    );
  }

  inspectSpecialScenarioKeepAliveAsync(): Promise<LexiSpecialScenarioState> {
    return BackgroundKeepAlive.inspectSpecialScenarioStateAsync();
  }

  activateSpecialScenarioKeepAliveAsync(keepRunning: boolean): Promise<LexiSpecialScenarioActivationResult> {
    return BackgroundKeepAlive.activateSpecialScenarioAsync(
      VpnRuntimeManager.BUNDLE_NAME,
      'EntryAbility',
      this.buildKeepAliveBytesReader(),
      keepRunning
    );
  }

  openKeepAliveSystemSettingsAsync(): Promise<boolean> {
    return BackgroundKeepAlive.openAppBackgroundSettingsAsync(VpnRuntimeManager.BUNDLE_NAME);
  }

  getKeepAliveStatus(): string {
    return BackgroundKeepAlive.getLastStatus();
  }

  getBackgroundError(): string {
    return BackgroundKeepAlive.getLastError();
  }

  async stopVpn(): Promise<void> {
    this.transitioning = true;
    this.consecutiveRecoveryFailures = 0;
    this.lastRecoveryAttemptAt = 0;
    try {
      this.requestVpnStop();
      if (this.recoveringPromise !== null) {
        const recovering: Promise<boolean> = this.recoveringPromise;
        try { await recovering; } catch (_err) {}
      }
      await this.releaseVpn();
    } finally {
      try {
        await BackgroundKeepAlive.stop();
      } finally {
        this.transitioning = false;
      }
    }
  }

  async isSessionHealthy(): Promise<boolean> {
    if (this.recoveringPromise !== null) {
      const recovering: Promise<boolean> = this.recoveringPromise;
      try { await recovering; } catch (_err) {}
    }
    const status: LexiVpnRuntimeStatus = this.getRuntimeStatus();
    if (status.status !== 'running' || status.cleanupComplete) {
      return false;
    }
    const probeResults: boolean[] = await Promise.all<boolean>([
      this.systemVpnIsActive(),
      this.checkController().then((): boolean => true, (): boolean => false)
    ]);
    if (!probeResults[0]) {
      RuntimeDiagnostics.record(`System VPN missing for session=${status.sessionId} heartbeatAge=${Date.now() - status.updatedAt}`);
      return false;
    }
    if (!probeResults[1]) {
      return this.runtimeIsFresh(status);
    }
    try {
      if (BackgroundKeepAlive.isActive() && BackgroundKeepAlive.getActiveMode() === 'specialScenario') {
        return true;
      }
      if (BackgroundKeepAlive.isActive() && BackgroundKeepAlive.getActiveMode() !== 'specialScenario') {
        await BackgroundKeepAlive.upgradeToSpecialScenarioIfAuthorizedAsync(
          VpnRuntimeManager.BUNDLE_NAME,
          'EntryAbility',
          this.buildKeepAliveBytesReader()
        );
      } else {
        await this.startKeepAlive();
      }
    } catch (error) {
      // A background-task failure does not mean an existing VPN is disconnected.
      RuntimeDiagnostics.record(`VPN background task unavailable on resume: ${String(error)}`);
    }
    return true;
  }

  async systemVpnIsActive(): Promise<boolean> {
    let networks: connection.NetHandle[];
    try {
      networks = await connection.getAllNets();
    } catch (_err) {
      return false;
    }
    if (networks.length === 0) {
      return false;
    }
    const checks: boolean[] = await Promise.all(
      networks.map(async (net: connection.NetHandle): Promise<boolean> => {
        try {
          const capabilities: connection.NetCapabilities = await connection.getNetCapabilities(net);
          if (capabilities.bearerTypes.indexOf(connection.NetBearType.BEARER_VPN) < 0) {
            return false;
          }
          const properties: connection.ConnectionProperties = await connection.getConnectionProperties(net);
          // Match our TUN address, rather than accepting another application's VPN.
          return properties.linkAddresses.some((link: connection.LinkAddress): boolean =>
            link.address.address === '172.19.0.1' || link.address.address === 'fdfe:dcba:9876::1');
        } catch (_netErr) {
          // Ignore transient stale network handle during physical handover.
          return false;
        }
      })
    );
    return checks.some((active: boolean): boolean => active);
  }

  startNetworkWatch(onNetworkRecover: (netIdChanged: boolean, netId: number) => void): void {
    this.stopNetworkWatch();
    this.lastPhysicalNetId = 0;
    try {
      if (typeof connection?.createNetConnection !== 'function') {
        return;
      }
      const conn: connection.NetConnection = connection.createNetConnection({
        netCapabilities: {
          bearerTypes: [],
          networkCap: [connection.NetCap.NET_CAPABILITY_INTERNET, connection.NetCap.NET_CAPABILITY_NOT_VPN]
        }
      });
      this.netConn = conn;
      conn.on('netLost', (handle: connection.NetHandle): void => {
        if (conn !== this.netConn || handle.netId !== this.lastPhysicalNetId) { return; }
        this.netLostObserved = true;
        RuntimeDiagnostics.record('Physical network lost while VPN active');
      });
      conn.on('netAvailable', (handle: connection.NetHandle): void => {
        if (conn !== this.netConn) { return; }
        const nextId: number = Number(handle?.netId ?? 0);
        if (nextId <= 0) {
          return;
        }
        const changed: boolean = this.lastPhysicalNetId > 0 && nextId !== this.lastPhysicalNetId;
        const recovered: boolean = this.netLostObserved;
        this.lastPhysicalNetId = nextId;
        this.netLostObserved = false;
        if (changed || recovered) {
          RuntimeDiagnostics.record(`Physical network available netId=${nextId} changed=${changed}`);
          onNetworkRecover(changed, nextId);
        }
      });
      conn.register((err): void => {
        if (err) {
          RuntimeDiagnostics.record(`NetConnection register warn: ${String(err.message ?? err.code)}`);
        }
      });
    } catch (err) {
      RuntimeDiagnostics.record(`Physical network watch unavailable: ${String(err)}`);
    }
  }

  stopNetworkWatch(): void {
    if (this.netConn !== null) {
      try {
        this.netConn.unregister((): void => {});
      } catch (_err) {
        // ignore unregister errors
      }
      this.netConn = null;
    }
    this.netLostObserved = false;
  }

  stopKeepAlive(): void {
    BackgroundKeepAlive.stop();
  }

  async request(
    path: string,
    method: http.RequestMethod = http.RequestMethod.GET,
    body: string = '',
    readTimeout: number = 8000,
    connectTimeout: number = 2500
  ): Promise<string> {
    if (this.secretValue.length === 0) {
      this.loadSecretFromDisk();
    }
    const endpoint: string = this.controllerUrl;
    const headers: Record<string, string> = {};
    if (body.length > 0) {
      headers['Content-Type'] = 'application/json';
    }
    if (this.secretValue.length > 0) {
      headers['Authorization'] = `Bearer ${this.secretValue}`;
    }
    const client: http.HttpRequest = http.createHttp();
    try {
      const options: http.HttpRequestOptions = {
        method: method,
        header: headers,
        connectTimeout: connectTimeout,
        readTimeout: readTimeout,
        usingCache: false,
        usingProxy: false,
        expectDataType: http.HttpDataType.STRING
      };
      if (body.length > 0) {
        options.extraData = body;
      }
      let result: http.HttpResponse;
      try {
        result = await client.request(endpoint + path, options);
      } catch (reqErr) {
        if (reqErr instanceof Error) {
          throw reqErr;
        }
        const errObj: Record<string, Object> = reqErr as Record<string, Object>;
        const codeText: string = errObj?.['code'] !== undefined ? String(errObj['code']) : '';
        const msgText: string = errObj?.['message'] !== undefined ? String(errObj['message']) : String(reqErr);
        throw new Error(`${codeText} ${msgText}`.trim());
      }
      if (result.responseCode < 200 || result.responseCode >= 300) {
        let detail: string = '';
        try {
          const reply: Record<string, Object> = JSON.parse(String(result.result ?? '')) as Record<string, Object>;
          detail = typeof reply['message'] === 'string' ? String(reply['message']).slice(0, 300) : '';
        } catch (_parseError) { /* Non-JSON error responses contain no useful API error. */ }
        throw new ControllerHttpError(result.responseCode, detail);
      }
      return result.result === undefined || result.result === null ? '' : String(result.result);
    } finally {
      client.destroy();
    }
  }

  async checkController(): Promise<string> {
    const data: Record<string, Object> = JSON.parse(
      await this.request('/version', http.RequestMethod.GET, '', 1500, 1000)
    ) as Record<string, Object>;
    return String(data['version'] ?? 'mihomo');
  }

  async getMode(): Promise<string> {
    const data: Record<string, Object> = JSON.parse(await this.request('/configs')) as Record<string, Object>;
    const value: string = String(data['mode'] ?? '').toLowerCase();
    if (value !== 'global' && value !== 'rule' && value !== 'direct') {
      throw new Error('内核未返回有效的出站模式');
    }
    return value;
  }

  async getLiveProxyPort(): Promise<number> {
    try {
      const raw: string = await this.request('/configs', http.RequestMethod.GET, '', 1200, 800);
      const data: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
      const mp: number = Number(data['mixed-port'] ?? 0);
      if (Number.isFinite(mp) && mp >= 1024 && mp <= 65535) {
        return mp;
      }
      const hp: number = Number(data['port'] ?? 0);
      if (Number.isFinite(hp) && hp >= 1024 && hp <= 65535) {
        return hp;
      }
    } catch (_err) {
      // Fall back to configured mixedPort when controller is unavailable.
    }
    return 0;
  }

  async setMode(mode: string): Promise<void> {
    await this.request('/configs', http.RequestMethod.PATCH, JSON.stringify({ mode: mode }));
    if (await this.getMode() !== mode) {
      throw new Error('内核未确认出站模式，请重试');
    }
  }

  async selectProxy(groupName: string, proxyName: string): Promise<void> {
    await this.request(
      `/proxies/${encodeURIComponent(groupName)}`,
      http.RequestMethod.PUT,
      JSON.stringify({ name: proxyName })
    );
    const data: Record<string, Object> = JSON.parse(
      await this.request(`/proxies/${encodeURIComponent(groupName)}`)
    ) as Record<string, Object>;
    if (String(data['now'] ?? '') !== proxyName) {
      throw new Error('内核未确认节点选择，请重试');
    }
  }

  /**
   * Reloads runtime YAML in-place via mihomo REST PUT /configs?force=true without
   * dropping the active VpnConnection TUN file descriptor, matching clash-verge-rev.
   */
  reloadRuntimeConfig(
    yamlContent: string,
    selectionsMap: Record<string, string>,
    mode: string,
    targetGroup: string = '',
    targetProxy: string = '',
    closeConnections: boolean = true,
    confirmMode: boolean = false
  ): Promise<void> {
    const session: string = this.getRuntimeStatus().sessionId;
    const operation: Promise<void> = this.configQueue.then((): Promise<void> =>
      this.applyRuntimeConfig(yamlContent, selectionsMap, mode, targetGroup, targetProxy, closeConnections, session, confirmMode));
    this.configQueue = operation.catch((_error: Error): void => {});
    return operation;
  }

  private async applyRuntimeConfig(
    yamlContent: string,
    selectionsMap: Record<string, string>,
    mode: string,
    targetGroup: string,
    targetProxy: string,
    closeConnections: boolean,
    session: string,
    confirmMode: boolean
  ): Promise<void> {
    if (this.filesDir.length === 0) {
      throw new Error('VPN 工作目录未初始化');
    }
    // A request can outlive its tunnel while waiting behind another reload.
    // Never apply it, restore an old policy or disconnect traffic in the next session.
    const sameSession = (): boolean => this.getRuntimeStatus().sessionId === session;
    const verifySession = (): void => {
      if (!sameSession()) { throw new Error('VPN 会话已切换，请重试'); }
    };
    verifySession();
    let previousYaml: string = '';
    let previousSelections: string = '{}';
    try { previousYaml = fs.readTextSync(`${this.filesDir}/config.yaml`) ?? ''; } catch (_missing) {}
    try { previousSelections = fs.readTextSync(`${this.filesDir}/proxy-selections.json`) ?? '{}'; } catch (_missing) {}
    let applied: boolean = false;
    try {
      await this.request(
        '/configs?force=true',
        http.RequestMethod.PUT,
        JSON.stringify({ payload: yamlContent }),
        30000
      );
      applied = true;
      verifySession();
      if (mode.length > 0) {
        try {
          await this.setMode(mode);
        } catch (_modeErr) {
          // Old controllers can reject PATCH after a successful YAML reload.
          // An explicit mode switch still needs an independent confirmation.
          if (confirmMode && await this.getMode() !== mode) { throw new Error('内核未确认出站模式'); }
        }
      }
      const groupKeys: string[] = Object.keys(selectionsMap);
      for (let i: number = 0; i < groupKeys.length; i++) {
        const grp: string = groupKeys[i];
        const pick: string = selectionsMap[grp];
        if (pick.length > 0 && grp !== targetGroup) {
          verifySession();
          try {
            await this.selectProxy(grp, pick);
          } catch (_selErr) {
            // A requested group switch in global mode requires both the
            // group's own selection and the actual GLOBAL exit to agree.
            if (mode === 'global' && targetGroup && grp === 'GLOBAL') {
              throw new Error('内核未确认全局出站节点，请重试');
            }
            // Non-Selector groups may ignore manual selection.
          }
        }
      }
      if (targetGroup.length > 0 && targetProxy.length > 0) {
        verifySession();
        await this.selectProxy(targetGroup, targetProxy);
      }
      // A rejected policy must not replace the configuration used on restart.
      verifySession();
      this.writePrivateFile('proxy-selections.json', JSON.stringify(selectionsMap));
      this.writePrivateFile('config.yaml', yamlContent);
      try { await this.flushDnsCache(); } catch (_flushError) { /* Cleanup must not turn an applied config into a failed update. */ }
      if (closeConnections && sameSession()) {
        try {
          await this.closeAllConnections();
        } catch (_closeErr) {
          // Connections may already be closed.
        }
      }
    } catch (error) {
      if (applied && previousYaml.length > 0 && sameSession()) {
        try {
          await this.request('/configs?force=true', http.RequestMethod.PUT,
            JSON.stringify({ payload: previousYaml }), 30000);
          verifySession();
          this.writePrivateFile('proxy-selections.json', previousSelections);
          this.writePrivateFile('config.yaml', previousYaml);
        } catch (rollbackError) {
          throw new Error(`${String(error)}；恢复原配置失败：${String(rollbackError)}`);
        }
      }
      if (error instanceof Error) { throw error; }
      throw new Error(String(error));
    }
  }

  async testProxyDelay(
    proxyName: string,
    testUrl: string = '',
    timeoutMs: number = 4000,
    maxRetries: number = 0,
    canRetry?: () => boolean
  ): Promise<number> {
    const rawUrl: string = testUrl ?? '';
    const encodedUrl: string = encodeURIComponent(rawUrl.length > 0 ? rawUrl : 'https://www.gstatic.com/generate_204');
    for (let attempt: number = 0; attempt <= maxRetries; attempt++) {
      if (attempt > 0 && canRetry && !canRetry()) { break; }
      // Give a slow handshake a fresh budget, keeping the first pass fast for healthy nodes.
      const budget: number = attempt === 0 ? timeoutMs : Math.max(timeoutMs, 8000);
      try {
        const raw: string = await this.request(
          `/proxies/${encodeURIComponent(proxyName)}/delay?url=${encodedUrl}&timeout=${budget}`,
          http.RequestMethod.GET,
          '',
          budget + 1200
        );
        const data: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
        const delay: number = Number(data['delay'] ?? 0);
        if (Number.isFinite(delay) && delay > 0) {
          return delay;
        }
      } catch (err) {
        if (err instanceof ControllerHttpError && ![408, 502, 503, 504].includes(err.status)) {
          break;
        }
      }
    }
    return -1;
  }

  async getTransferredBytes(): Promise<number> {
    const raw: string = await this.request('/connections', http.RequestMethod.GET, '', 2000, 1000);
    if (raw.length > 8192) {
      const upMatch: RegExpExecArray | null = /"uploadTotal"\s*:\s*(\d+)/.exec(raw);
      const downMatch: RegExpExecArray | null = /"downloadTotal"\s*:\s*(\d+)/.exec(raw);
      if (upMatch !== null && downMatch !== null) {
        const up: number = Number(upMatch[1]);
        const down: number = Number(downMatch[1]);
        if (Number.isFinite(up) && Number.isFinite(down)) {
          return up + down;
        }
      }
    }
    const data: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
    return Number(data['uploadTotal'] ?? 0) + Number(data['downloadTotal'] ?? 0);
  }

  async getConnectionsSnapshot(): Promise<LexiControllerTraffic> {
    const raw: string = await this.request('/connections', http.RequestMethod.GET, '', 3000);
    const data: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
    const entries: Array<Record<string, Object>> =
      Array.isArray(data['connections']) ? (data['connections'] as Array<Record<string, Object>>) : [];
    return {
      uploadTotal: Number(data['uploadTotal'] ?? 0),
      downloadTotal: Number(data['downloadTotal'] ?? 0),
      connections: entries
    };
  }

  async closeConnection(id: string): Promise<void> {
    await this.request(`/connections/${encodeURIComponent(id)}`, http.RequestMethod.DELETE);
  }

  async closeAllConnections(): Promise<void> {
    await this.request('/connections', http.RequestMethod.DELETE);
  }

  async flushDnsCache(): Promise<void> {
    // Preserve fake-IP mappings held by running applications during a network
    // change; only upstream resolver answers need to be refreshed.
    await this.request('/cache/dns/flush', http.RequestMethod.POST);
  }

  async queryDns(domain: string, qtype: string = 'A'): Promise<LexiDnsQueryResponse> {
    const cleanDomain: string = domain.trim();
    const cleanType: string = qtype.trim().toUpperCase() || 'A';
    const startedAt: number = Date.now();
    const raw: string = await this.request(
      `/dns/query?name=${encodeURIComponent(cleanDomain)}&type=${encodeURIComponent(cleanType)}`,
      http.RequestMethod.GET,
      '',
      6000
    );
    const elapsed: number = Math.max(1, Date.now() - startedAt);
    const parsed: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
    const status: number = parsed?.['Status'] as number;
    if (typeof status !== 'number' || !Number.isInteger(status) || status < 0 || status > 4095) {
      throw new Error('Invalid DNS response');
    }
    const answers: LexiDnsAnswerEntry[] = [];
    let truncated: boolean = parsed['TC'] === true;
    let chars: number = 0;
    const rawAnswers: Object | undefined = parsed['Answer'];
    if (rawAnswers !== undefined && !Array.isArray(rawAnswers)) { throw new Error('Invalid DNS answers'); }
    if (Array.isArray(rawAnswers)) {
      const list: Object[] = rawAnswers as Object[];
      for (let i: number = 0; i < list.length; i++) {
        const entry: Record<string, Object> = list[i] as Record<string, Object>;
        if (answers.length >= DnsDiagnostics.MAX_ANSWERS) { truncated = true; break; }
        const data: string = entry?.['data'] as string;
        const name: string = (entry?.['name'] ?? cleanDomain) as string;
        const type: number = entry?.['type'] as number;
        const ttl: number = (entry?.['TTL'] ?? 0) as number;
        if (typeof data !== 'string' || !data.trim() || typeof name !== 'string' ||
          !Number.isInteger(type) || type < 1 || type > 65535 ||
          !Number.isInteger(ttl) || ttl < 0 || ttl > 4294967295) {
          throw new Error('Invalid DNS record');
        }
        chars += name.length + data.length;
        if (chars > DnsDiagnostics.MAX_CHARS) { truncated = true; break; }
        answers.push({ name: name, type: type, ttl: ttl, data: data.trim() });
      }
    }
    return {
      status: status,
      answers: answers,
      truncated: truncated,
      durationMs: elapsed
    };
  }

  async getRules(): Promise<LexiRuleEntry[]> {
    const raw: string = await this.request('/rules', http.RequestMethod.GET, '', 6000);
    const parsed: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
    const rawRules: Object | undefined = parsed['rules'];
    if (!Array.isArray(rawRules)) {
      return [];
    }
    const list: Object[] = rawRules as Object[];
    const entries: LexiRuleEntry[] = [];
    for (let i: number = 0; i < list.length; i++) {
      const obj: Record<string, Object> = list[i] as Record<string, Object>;
      if (!obj || typeof obj['type'] !== 'string' || typeof obj['proxy'] !== 'string') { continue; }
      const extraRaw: Object | undefined = obj['extra'];
      const extra: Record<string, Object> | null = (extraRaw !== undefined && extraRaw !== null && typeof extraRaw === 'object')
        ? (extraRaw as Record<string, Object>) : null;
      entries.push({
        index: Number(obj['index'] ?? i),
        ruleType: RuleMatcher.canonicalType(String(obj['type'])),
        payload: String(obj['payload'] ?? ''),
        targetProxy: String(obj['proxy'] ?? 'DIRECT'),
        hitCount: extra !== null ? Number(extra['hitCount'] ?? 0) : 0,
        disabled: extra !== null && extra['disabled'] === true,
        source: 'live'
      });
    }
    return entries;
  }

  private async readProviderCategory(endpoint: string, category: ProviderCategory): Promise<ProviderReport> {
    try {
      const raw: string = await this.request(endpoint, http.RequestMethod.GET, '', 5000);
      return { items: await readProviders(raw, category), unavailable: [] };
    } catch (_error) {
      return { items: [], unavailable: [category] };
    }
  }

  async getProviderReport(): Promise<ProviderReport> {
    const results: ProviderReport[] = await Promise.all([
      this.readProviderCategory('/providers/proxies', 'ProxyProvider'),
      this.readProviderCategory('/providers/rules', 'RuleProvider')
    ]);
    return {
      items: results[0].items.concat(results[1].items),
      unavailable: results[0].unavailable.concat(results[1].unavailable)
    };
  }

  async getExternalProviders(): Promise<ExternalResourceItem[]> {
    return (await this.getProviderReport()).items;
  }

  async checkProxyProvider(name: string): Promise<void> {
    await this.request('/providers/proxies/' + encodeURIComponent(name) + '/healthcheck', http.RequestMethod.GET, '', 60000);
  }

  async updateProxyProvider(name: string): Promise<void> {
    await this.request(`/providers/proxies/${encodeURIComponent(name)}`, http.RequestMethod.PUT, '', 30000);
  }

  async updateRuleProvider(name: string): Promise<void> {
    await this.request(`/providers/rules/${encodeURIComponent(name)}`, http.RequestMethod.PUT, '', 30000);
  }

  async getLocalIntranetIp(): Promise<string> {
    try {
      const networks: connection.NetHandle[] = await connection.getAllNets();
      for (let i: number = 0; i < networks.length; i++) {
        const netHandle: connection.NetHandle = networks[i];
        const caps: connection.NetCapabilities = await connection.getNetCapabilities(netHandle);
        if (!caps.networkCap?.includes(connection.NetCap.NET_CAPABILITY_NOT_VPN)) {
          continue;
        }
        const properties: connection.ConnectionProperties = await connection.getConnectionProperties(netHandle);
        if (properties.interfaceName.startsWith('tun') || properties.interfaceName.startsWith('lo')) {
          continue;
        }
        for (let j: number = 0; j < properties.linkAddresses.length; j++) {
          const link: connection.LinkAddress = properties.linkAddresses[j];
          const address: string = link.address.address;
          if (link.address.family === 1 && !address.startsWith('127.') && !address.startsWith('169.254.')) {
            return address;
          }
        }
      }
    } catch (_err) {
      // ignore in sandbox or disconnected states
    }
    return '—';
  }
}
