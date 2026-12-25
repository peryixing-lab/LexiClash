import { fileIo as fs } from '@kit.CoreFileKit';
import { formBindingData, formProvider } from '@kit.FormKit';
import { OutboundModeType } from './CoreProtocol';

export interface LexiWidgetSnapshot {
  running: boolean;
  transitioning: boolean;
  mode: OutboundModeType;
  modeLabel: string;
  statusLabel: string;
  nodeName: string;
  profileName: string;
  trafficText: string;
  localeLang: string;
  accentHex: string;
  onAccentHex: string;
  updatedAt: number;
}

interface LexiWidgetVpnStatusLite {
  status?: string;
  cleanupComplete?: boolean;
  updatedAt?: number;
}

interface LexiWidgetPendingMode {
  mode: OutboundModeType;
  updatedAt: number;
}

export class WidgetStateBridge {
  private static readonly STATE_FILE: string = 'widget-state.json';
  private static readonly FORMS_FILE: string = 'widget-form-ids.json';
  private static readonly PENDING_MODE_FILE: string = 'widget-pending-mode.json';
  private static readonly MAX_FORMS: number = 32;

  static normalizeMode(raw: string): OutboundModeType {
    if (raw === 'global' || raw === 'direct' || raw === 'rule') {
      return raw;
    }
    return 'rule';
  }

  static modeLabel(mode: OutboundModeType, localeLang: string): string {
    const isEn: boolean = localeLang === 'en_US';
    if (mode === 'global') {
      return isEn ? 'Global' : '全局';
    }
    if (mode === 'direct') {
      return isEn ? 'Direct' : '直连';
    }
    return isEn ? 'Rule' : '规则';
  }

  static statusLabel(running: boolean, transitioning: boolean, localeLang: string): string {
    const isEn: boolean = localeLang === 'en_US';
    if (transitioning) {
      return isEn ? 'Connecting' : '切换中';
    }
    if (running) {
      return isEn ? 'Connected' : '已连接';
    }
    return isEn ? 'Disconnected' : '未连接';
  }

  static formatCompactBytes(bytes: number): string {
    if (!Number.isFinite(bytes) || bytes <= 0) {
      return '0 B';
    }
    const units: string[] = ['B', 'KB', 'MB', 'GB', 'TB'];
    let val: number = bytes;
    let idx: number = 0;
    while (val >= 1024 && idx < units.length - 1) {
      val = val / 1024;
      idx++;
    }
    if (idx === 0) {
      return `${Math.round(val)} B`;
    }
    return `${val.toFixed(1)} ${units[idx]}`;
  }

  static defaultSnapshot(localeLang: string = 'zh_CN'): LexiWidgetSnapshot {
    const isEn: boolean = localeLang === 'en_US';
    return {
      running: false,
      transitioning: false,
      mode: 'rule',
      modeLabel: WidgetStateBridge.modeLabel('rule', localeLang),
      statusLabel: WidgetStateBridge.statusLabel(false, false, localeLang),
      nodeName: isEn ? 'No active node' : '未选择节点',
      profileName: isEn ? 'No profile' : '未添加配置',
      trafficText: '0 B',
      localeLang: localeLang,
      accentHex: '',
      onAccentHex: '',
      updatedAt: 0
    };
  }

  private static writeJsonAtomic(filesDir: string, fileName: string, content: string): void {
    if (filesDir.length === 0) {
      return;
    }
    const targetPath: string = `${filesDir}/${fileName}`;
    const tmpPath: string = `${targetPath}.tmp`;
    const file: fs.File = fs.openSync(tmpPath, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
    try {
      fs.writeSync(file.fd, content);
    } finally {
      fs.closeSync(file);
    }
    fs.renameSync(tmpPath, targetPath);
  }

  static writeSnapshot(filesDir: string, snapshot: LexiWidgetSnapshot): void {
    try {
      WidgetStateBridge.writeJsonAtomic(filesDir, WidgetStateBridge.STATE_FILE, JSON.stringify(snapshot));
    } catch (_err) {
      // Widget persistence must never break core VPN or UI flows.
    }
  }

  static readSnapshot(filesDir: string): LexiWidgetSnapshot {
    let base: LexiWidgetSnapshot = WidgetStateBridge.defaultSnapshot('zh_CN');
    if (filesDir.length === 0) {
      return base;
    }
    try {
      const raw: string = fs.readTextSync(`${filesDir}/${WidgetStateBridge.STATE_FILE}`);
      const parsed: Partial<LexiWidgetSnapshot> = JSON.parse(raw) as Partial<LexiWidgetSnapshot>;
      const locale: string = parsed.localeLang === 'en_US' ? 'en_US' : 'zh_CN';
      const mode: OutboundModeType = WidgetStateBridge.normalizeMode(String(parsed.mode ?? 'rule'));
      const running: boolean = parsed.running === true;
      const transitioning: boolean = parsed.transitioning === true;
      base = {
        running: running,
        transitioning: transitioning,
        mode: mode,
        modeLabel: WidgetStateBridge.modeLabel(mode, locale),
        statusLabel: WidgetStateBridge.statusLabel(running, transitioning, locale),
        nodeName: typeof parsed.nodeName === 'string' && parsed.nodeName.length > 0
          ? parsed.nodeName : (locale === 'en_US' ? 'No active node' : '未选择节点'),
        profileName: typeof parsed.profileName === 'string' && parsed.profileName.length > 0
          ? parsed.profileName : (locale === 'en_US' ? 'No profile' : '未添加配置'),
        trafficText: typeof parsed.trafficText === 'string' && parsed.trafficText.length > 0
          ? parsed.trafficText : '0 B',
        localeLang: locale,
        accentHex: typeof parsed.accentHex === 'string' && parsed.accentHex.length === 7 ? parsed.accentHex : '',
        onAccentHex: typeof parsed.onAccentHex === 'string' && parsed.onAccentHex.length === 7 ? parsed.onAccentHex : '',
        updatedAt: typeof parsed.updatedAt === 'number' && Number.isFinite(parsed.updatedAt) ? parsed.updatedAt : 0
      };
    } catch (_missing) {
      // Fall back to default snapshot.
    }
    // Cross-check the VPN extension status file so a stopped extension never displays as connected.
    try {
      const vpnRaw: string = fs.readTextSync(`${filesDir}/vpn-status.json`);
      const vpnStatus: LexiWidgetVpnStatusLite = JSON.parse(vpnRaw) as LexiWidgetVpnStatusLite;
      const statusText: string = String(vpnStatus.status ?? '');
      const cleaned: boolean = vpnStatus.cleanupComplete === true;
      if (cleaned || statusText === 'stopped' || statusText === 'error') {
        base.running = false;
        base.transitioning = false;
        base.statusLabel = WidgetStateBridge.statusLabel(false, false, base.localeLang);
      } else if (statusText === 'running') {
        const updatedAt: number = Number(vpnStatus.updatedAt ?? 0);
        if (updatedAt > 0 && Date.now() - updatedAt < 30000) {
          base.running = true;
          base.transitioning = false;
          base.statusLabel = WidgetStateBridge.statusLabel(true, false, base.localeLang);
        }
      }
    } catch (_noVpnStatus) {
      // No VPN status file yet.
    }
    return base;
  }

  static writePendingMode(filesDir: string, mode: OutboundModeType): void {
    try {
      const payload: LexiWidgetPendingMode = { mode: mode, updatedAt: Date.now() };
      WidgetStateBridge.writeJsonAtomic(filesDir, WidgetStateBridge.PENDING_MODE_FILE, JSON.stringify(payload));
    } catch (_err) {
      // Ignore write failures.
    }
  }

  static consumePendingMode(filesDir: string): OutboundModeType | null {
    if (filesDir.length === 0) {
      return null;
    }
    const targetPath: string = `${filesDir}/${WidgetStateBridge.PENDING_MODE_FILE}`;
    try {
      if (!fs.accessSync(targetPath)) {
        return null;
      }
      const raw: string = fs.readTextSync(targetPath);
      try { fs.unlinkSync(targetPath); } catch (_unlinkErr) {}
      const parsed: Partial<LexiWidgetPendingMode> = JSON.parse(raw) as Partial<LexiWidgetPendingMode>;
      if (parsed.mode === 'rule' || parsed.mode === 'global' || parsed.mode === 'direct') {
        return parsed.mode;
      }
    } catch (_err) {
      // Ignore parse/read errors.
    }
    return null;
  }

  static listFormIds(filesDir: string): string[] {
    if (filesDir.length === 0) {
      return [];
    }
    try {
      const raw: string = fs.readTextSync(`${filesDir}/${WidgetStateBridge.FORMS_FILE}`);
      const parsed: Object = JSON.parse(raw) as Object;
      if (!Array.isArray(parsed)) {
        return [];
      }
      const ids: string[] = [];
      const seen: Set<string> = new Set<string>();
      for (let i: number = 0; i < parsed.length && ids.length < WidgetStateBridge.MAX_FORMS; i++) {
        const id: string = String(parsed[i] ?? '').trim();
        if (id.length > 0 && !seen.has(id)) {
          seen.add(id);
          ids.push(id);
        }
      }
      return ids;
    } catch (_err) {
      return [];
    }
  }

  private static saveFormIds(filesDir: string, ids: string[]): void {
    try {
      WidgetStateBridge.writeJsonAtomic(filesDir, WidgetStateBridge.FORMS_FILE, JSON.stringify(ids));
    } catch (_err) {
      // Ignore write errors.
    }
  }

  static registerFormId(filesDir: string, formId: string): void {
    const cleanId: string = formId.trim();
    if (filesDir.length === 0 || cleanId.length === 0) {
      return;
    }
    const current: string[] = WidgetStateBridge.listFormIds(filesDir);
    if (current.includes(cleanId)) {
      return;
    }
    const next: string[] = current.concat([cleanId]).slice(-WidgetStateBridge.MAX_FORMS);
    WidgetStateBridge.saveFormIds(filesDir, next);
  }

  static unregisterFormId(filesDir: string, formId: string): void {
    const cleanId: string = formId.trim();
    if (filesDir.length === 0 || cleanId.length === 0) {
      return;
    }
    const current: string[] = WidgetStateBridge.listFormIds(filesDir);
    const next: string[] = current.filter((item: string): boolean => item !== cleanId);
    if (next.length !== current.length) {
      WidgetStateBridge.saveFormIds(filesDir, next);
    }
  }

  static async pushAllForms(filesDir: string, explicitSnapshot?: LexiWidgetSnapshot): Promise<void> {
    if (filesDir.length === 0) {
      return;
    }
    const snapshot: LexiWidgetSnapshot = explicitSnapshot ?? WidgetStateBridge.readSnapshot(filesDir);
    if (explicitSnapshot !== undefined) {
      WidgetStateBridge.writeSnapshot(filesDir, snapshot);
    }
    const ids: string[] = WidgetStateBridge.listFormIds(filesDir);
    if (ids.length === 0) {
      return;
    }
    if (typeof formBindingData?.createFormBindingData !== 'function' ||
      typeof formProvider?.updateForm !== 'function') {
      return;
    }
    const binding: formBindingData.FormBindingData = formBindingData.createFormBindingData(snapshot);
    const staleIds: string[] = [];
    for (let i: number = 0; i < ids.length; i++) {
      const formId: string = ids[i];
      try {
        await formProvider.updateForm(formId, binding);
      } catch (err) {
        const errObj: Record<string, Object> = err as Record<string, Object>;
        const code: number = Number(errObj?.['code'] ?? 0);
        // 16501001 indicates the form ID no longer exists on the host launcher.
        if (code === 16501001) {
          staleIds.push(formId);
        }
      }
    }
    if (staleIds.length > 0) {
      const remaining: string[] = ids.filter((id: string): boolean => !staleIds.includes(id));
      WidgetStateBridge.saveFormIds(filesDir, remaining);
    }
  }
}
