import { Want } from '@kit.AbilityKit';
import { FormExtensionAbility, formBindingData, formInfo, formProvider } from '@kit.FormKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { OutboundModeType } from '../core/CoreProtocol';
import { VpnRuntimeManager } from '../core/VpnRuntimeManager';
import { LexiWidgetSnapshot, WidgetStateBridge } from '../core/WidgetStateBridge';

const DOMAIN: number = 0xF1C1;

interface LexiWidgetEventPayload {
  action?: string;
  mode?: string;
}

export default class EntryFormAbility extends FormExtensionAbility {
  private extractFormId(want: Want): string {
    const params: Record<string, Object> | undefined = want?.parameters;
    if (params === undefined) {
      return '';
    }
    const raw: Object | undefined = params[formInfo.FormParam.IDENTITY_KEY];
    return raw !== undefined && raw !== null ? String(raw) : '';
  }

  onAddForm(want: Want): formBindingData.FormBindingData {
    const formId: string = this.extractFormId(want);
    const filesDir: string = this.context.filesDir;
    if (formId.length > 0) {
      WidgetStateBridge.registerFormId(filesDir, formId);
    }
    const snapshot: LexiWidgetSnapshot = WidgetStateBridge.readSnapshot(filesDir);
    hilog.info(DOMAIN, 'YueyingForm', 'onAddForm id=%{public}s running=%{public}s', formId, String(snapshot.running));
    return formBindingData.createFormBindingData(snapshot);
  }

  onCastToNormalForm(formId: string): void {
    WidgetStateBridge.registerFormId(this.context.filesDir, formId);
  }

  onUpdateForm(formId: string): void {
    WidgetStateBridge.registerFormId(this.context.filesDir, formId);
    this.refreshFormSnapshotAsync(formId);
  }

  onFormEvent(formId: string, message: string): void {
    hilog.info(DOMAIN, 'YueyingForm', 'onFormEvent id=%{public}s msg=%{public}s', formId, message);
    let payload: LexiWidgetEventPayload = {};
    try {
      payload = JSON.parse(message) as LexiWidgetEventPayload;
    } catch (_err) {
      return;
    }
    if (payload.action === 'set_mode' && typeof payload.mode === 'string') {
      const nextMode: OutboundModeType = WidgetStateBridge.normalizeMode(payload.mode);
      this.handleSwitchModeAsync(formId, nextMode);
      return;
    }
    if (payload.action === 'refresh') {
      this.refreshFormSnapshotAsync(formId);
    }
  }

  onRemoveForm(formId: string): void {
    WidgetStateBridge.unregisterFormId(this.context.filesDir, formId);
    hilog.info(DOMAIN, 'YueyingForm', 'onRemoveForm id=%{public}s', formId);
  }

  onAcquireFormState(_want: Want): formInfo.FormState {
    return formInfo.FormState.READY;
  }

  private async refreshFormSnapshotAsync(formId: string): Promise<void> {
    const filesDir: string = this.context.filesDir;
    const snapshot: LexiWidgetSnapshot = WidgetStateBridge.readSnapshot(filesDir);
    if (snapshot.running) {
      const vpnManager: VpnRuntimeManager = new VpnRuntimeManager();
      vpnManager.setFilesDir(filesDir);
      try {
        const liveMode: OutboundModeType = WidgetStateBridge.normalizeMode(await vpnManager.getMode());
        snapshot.mode = liveMode;
        snapshot.modeLabel = WidgetStateBridge.modeLabel(liveMode, snapshot.localeLang);
        const totalBytes: number = await vpnManager.getTransferredBytes();
        snapshot.trafficText = WidgetStateBridge.formatCompactBytes(totalBytes);
        snapshot.updatedAt = Date.now();
        WidgetStateBridge.writeSnapshot(filesDir, snapshot);
      } catch (_err) {
        // Keep last persisted snapshot when controller is transiently unavailable.
      }
    }
    try {
      await formProvider.updateForm(formId, formBindingData.createFormBindingData(snapshot));
    } catch (err) {
      hilog.warn(DOMAIN, 'YueyingForm', 'updateForm failed: %{public}s', String(err));
    }
  }

  private async handleSwitchModeAsync(formId: string, nextMode: OutboundModeType): Promise<void> {
    const filesDir: string = this.context.filesDir;
    const snapshot: LexiWidgetSnapshot = WidgetStateBridge.readSnapshot(filesDir);
    if (snapshot.running) {
      const vpnManager: VpnRuntimeManager = new VpnRuntimeManager();
      vpnManager.setFilesDir(filesDir);
      try {
        await vpnManager.setMode(nextMode);
        try {
          await vpnManager.closeAllConnections();
        } catch (_closeErr) {
          // Non-fatal if no active connections exist.
        }
      } catch (err) {
        hilog.warn(DOMAIN, 'YueyingForm', 'Widget mode switch failed: %{public}s', String(err));
        await this.refreshFormSnapshotAsync(formId);
        return;
      }
    }
    snapshot.mode = nextMode;
    snapshot.modeLabel = WidgetStateBridge.modeLabel(nextMode, snapshot.localeLang);
    snapshot.updatedAt = Date.now();
    WidgetStateBridge.writePendingMode(filesDir, nextMode);
    await WidgetStateBridge.pushAllForms(filesDir, snapshot);
  }
}
