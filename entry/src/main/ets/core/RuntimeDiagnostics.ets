import { hiAppEvent, hilog } from '@kit.PerformanceAnalysisKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { LogPrivacy } from './LogPrivacy';

export interface LexiDiagnosticSummary {
  generatedAt: string;
  appVersion: string;
  running: boolean;
  vpnEnabled: boolean;
  outboundMode: string;
  activeProfileLabel: string;
  profilesCount: number;
  activeNodeName: string;
  proxyChainActive: boolean;
  tunStack: string;
  tunMtu: number;
  ipv6Enabled: boolean;
  blockStun: boolean;
  dnsEnhancedMode: string;
  appAccessSummary: string;
  keepAliveStatus: string;
  keepAliveError: string;
  vpnRuntimeStatus: string;
  vpnRuntimeStage: string;
  vpnRuntimeError: string;
  vpnHeartbeatAgeMs: number;
  overrideRulesCount: number;
  recentLogs: string[];
}

interface LexiExitDetailInfo {
  pid?: string | number;
  process_name?: string;
  kill_reason?: string;
  pss?: string | number;
  rss?: string | number;
}

interface LexiFaultParams {
  time?: number;
  pid?: number;
  process_name?: string;
  foreground?: boolean;
  reason?: string;
  external_log?: string[];
  last_exit_detail_info?: LexiExitDetailInfo;
}

// System-delivered reports cover both the UI and VPN processes. Keep the
// observer alive for the process lifetime, including while the UI is hidden.
export class RuntimeDiagnostics {
  private static watching: boolean = false;
  private static filesDir: string = '';
  private static journalPath: string = '';
  private static vpnProcessDiedHandler: ((reason: string) => void) | null = null;

  static setVpnProcessDiedHandler(handler: ((reason: string) => void) | null): void {
    RuntimeDiagnostics.vpnProcessDiedHandler = handler;
  }

  static sanitizeText(raw: string): string {
    return LogPrivacy.sanitize(raw);
  }

  static record(message: string): void {
    const safe: string = RuntimeDiagnostics.sanitizeText(message);
    const entry: string = safe.substring(0, 3500);
    hilog.info(0xF1C1, 'YueyingDiag', '%{public}s', entry);
    if (RuntimeDiagnostics.journalPath.length === 0) { return; }
    try {
      let truncate: boolean = false;
      try { truncate = fs.statSync(RuntimeDiagnostics.journalPath).size >= 65536; } catch (_statErr) {}
      const file: fs.File = fs.openSync(RuntimeDiagnostics.journalPath,
        fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | (truncate ? fs.OpenMode.TRUNC : fs.OpenMode.APPEND));
      try { fs.writeSync(file.fd, `${new Date().toISOString()} ${entry}\n`); } finally { fs.closeSync(file); }
    } catch (_writeErr) {
      // Diagnostics must never interrupt the VPN's lifecycle.
    }
  }

  private static journalLines(raw: string, maxLines: number): string[] {
    const lines: string[] = LogPrivacy.sanitize(raw).split('\n')
      .filter((line: string): boolean => line.trim().length > 0);
    return lines.slice(-Math.max(1, maxLines));
  }

  static async readJournalAsync(kind: 'ui' | 'vpn', maxLines: number = 80,
    filesDirOverride: string = ''): Promise<string[]> {
    const baseDir: string = filesDirOverride || RuntimeDiagnostics.filesDir;
    if (!baseDir) { return []; }
    try {
      const path: string = baseDir + '/runtime-' + kind + '.log';
      return RuntimeDiagnostics.journalLines(await fs.readText(path), maxLines);
    } catch (_err) { return []; }
  }

  static readRecentJournal(kind: 'ui' | 'vpn', maxLines: number = 80, filesDirOverride: string = ''): string[] {
    const baseDir: string = filesDirOverride.length > 0 ? filesDirOverride : RuntimeDiagnostics.filesDir;
    if (baseDir.length === 0) {
      return [];
    }
    try {
      const raw: string = fs.readTextSync(`${baseDir}/runtime-${kind}.log`);
      return RuntimeDiagnostics.journalLines(raw, maxLines);
    } catch (_readErr) {
      return [];
    }
  }

  static buildDiagnosticBundle(summary: LexiDiagnosticSummary, filesDirOverride: string = ''): string {
    const uiJournal: string[] = RuntimeDiagnostics.readRecentJournal('ui', 60, filesDirOverride);
    const vpnJournal: string[] = RuntimeDiagnostics.readRecentJournal('vpn', 60, filesDirOverride);
    return RuntimeDiagnostics.formatReport(summary, uiJournal, vpnJournal);
  }

  static async buildDiagnosticBundleAsync(summary: LexiDiagnosticSummary,
    filesDirOverride: string = ''): Promise<string> {
    const journals: string[][] = await Promise.all([
      RuntimeDiagnostics.readJournalAsync('ui', 60, filesDirOverride),
      RuntimeDiagnostics.readJournalAsync('vpn', 60, filesDirOverride)
    ]);
    return RuntimeDiagnostics.formatReport(summary, journals[0], journals[1]);
  }

  private static formatReport(summary: LexiDiagnosticSummary, uiJournal: string[], vpnJournal: string[]): string {
    const sections: string[] = [
      '# Yueying Sanitized Diagnostic Report',
      `Generated: ${summary.generatedAt}`,
      `Version: ${summary.appVersion || 'unknown'}`,
      '',
      '## Runtime Summary',
      `- Connected: ${summary.running} (vpnEnabled=${summary.vpnEnabled})`,
      `- Outbound Mode: ${summary.outboundMode}`,
      `- Profiles: ${summary.profilesCount} (active=${RuntimeDiagnostics.sanitizeText(summary.activeProfileLabel || 'none')})`,
      `- Active Exit Node: ${RuntimeDiagnostics.sanitizeText(summary.activeNodeName || 'none')}`,
      `- Proxy Chain Active: ${summary.proxyChainActive}`,
      `- TUN: stack=${summary.tunStack}, mtu=${summary.tunMtu}`,
      `- Privacy: ipv6=${summary.ipv6Enabled}, blockStun=${summary.blockStun}, dnsMode=${summary.dnsEnhancedMode}`,
      `- App Routing: ${summary.appAccessSummary}`,
      `- Override Rules: ${summary.overrideRulesCount}`,
      `- KeepAlive: status=${summary.keepAliveStatus || 'idle'}${summary.keepAliveError ? `, error=${RuntimeDiagnostics.sanitizeText(summary.keepAliveError)}` : ''}`,
      `- VPN Extension: status=${summary.vpnRuntimeStatus}, stage=${summary.vpnRuntimeStage || 'none'}, heartbeatAgeMs=${summary.vpnHeartbeatAgeMs}${summary.vpnRuntimeError ? `, error=${RuntimeDiagnostics.sanitizeText(summary.vpnRuntimeError)}` : ''}`,
      '',
      `## Recent App Logs (${summary.recentLogs.length})`,
      summary.recentLogs.length > 0
        ? summary.recentLogs.map((line: string): string => RuntimeDiagnostics.sanitizeText(line)).join('\n')
        : '(none)',
      '',
      `## UI Process Journal (${uiJournal.length} lines)`,
      uiJournal.length > 0 ? uiJournal.join('\n') : '(empty)',
      '',
      `## VPN Extension Journal (${vpnJournal.length} lines)`,
      vpnJournal.length > 0 ? vpnJournal.join('\n') : '(empty)'
    ];
    return RuntimeDiagnostics.sanitizeText(sections.join('\n'));
  }

  static replayRecent(): void {
    if (RuntimeDiagnostics.filesDir.length === 0) { return; }
    const sources: ('ui' | 'vpn')[] = ['ui', 'vpn'];
    sources.forEach((kind: 'ui' | 'vpn'): void => {
      try {
        RuntimeDiagnostics.readRecentJournal(kind, 16).forEach((line: string): void => {
          if (line.length > 0) { hilog.warn(0xF1C1, 'YueyingDiag', 'Saved %{public}s: %{public}s', kind, line); }
        });
      } catch (_readErr) {}
    });
  }

  static watch(filesDir: string = '', kind: string = 'ui'): void {
    if (filesDir.length > 0) {
      RuntimeDiagnostics.filesDir = filesDir;
      RuntimeDiagnostics.journalPath = `${filesDir}/runtime-${kind === 'vpn' ? 'vpn' : 'ui'}.log`;
    }
    if (RuntimeDiagnostics.watching) { return; }
    try {
      hiAppEvent.addWatcher({
        name: 'YueyingFaults',
        appEventFilters: [{
          domain: hiAppEvent.domain.OS,
          names: [hiAppEvent.event.APP_CRASH, hiAppEvent.event.APP_FREEZE, hiAppEvent.event.APP_KILLED,
            hiAppEvent.event.RESOURCE_OVERLIMIT]
        }],
        onReceive: (_domain: string, groups: hiAppEvent.AppEventGroup[]): void => {
          groups.forEach((group: hiAppEvent.AppEventGroup): void => {
            group.appEventInfos.forEach((event: hiAppEvent.AppEventInfo): void => {
              const params: LexiFaultParams = event.params as LexiFaultParams;
              const detail: LexiExitDetailInfo | undefined = params.last_exit_detail_info;
              const pid: string = String(params.pid ?? detail?.pid ?? 'unknown');
              const procName: string = String(params.process_name ?? detail?.process_name ?? 'unknown');
              const reason: string = String(params.reason ?? detail?.kill_reason ?? 'unknown');
              RuntimeDiagnostics.record(
                `${event.name} time=${params.time} pid=${pid} process=${procName} foreground=${params.foreground} reason=${reason}`
              );
              RuntimeDiagnostics.record(`System fault parameters: ${JSON.stringify(event.params)}`);
              if ((event.name === hiAppEvent.event.APP_KILLED || event.name === hiAppEvent.event.APP_CRASH ||
                event.name === hiAppEvent.event.APP_FREEZE) &&
                procName.endsWith(':vpn') && RuntimeDiagnostics.vpnProcessDiedHandler !== null) {
                try {
                  RuntimeDiagnostics.vpnProcessDiedHandler(reason);
                } catch (_handlerErr) {}
              }
              (params.external_log ?? []).slice(0, 2).forEach((path: string): void => {
                if (!path.startsWith('/data/storage/el2/log/hiappevent/')) { return; }
                fs.readText(path, { length: 24000 }).then((report: string): void => {
                  const lines: string[] = report.split('\n');
                  let frames: number = 0;
                  lines.forEach((line: string): void => {
                    if (/^(Reason:|Exception|Error name:|Error message:|Pid:|Uid:|Process name:|Timestamp:|Fault thread|Signal:|LastFatalMessage:|#\d{2}|\s+at )/.test(line) && frames++ < 70) {
                      RuntimeDiagnostics.record(line);
                    }
                  });
                }).catch((): void => { RuntimeDiagnostics.record('Fault report unavailable'); });
              });
            });
          });
        }
      });
      RuntimeDiagnostics.watching = true;
    } catch (error) {
      RuntimeDiagnostics.record(`Cannot register fault observer: ${String(error)}`);
    }
  }
}
