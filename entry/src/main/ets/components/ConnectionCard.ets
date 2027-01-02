import { ImmersiveTitleStyle } from '../common/ImmersiveTitleStyle';
import { LexiMotion } from '../common/LexiMotion';
import { PresentationStyle } from '../common/PresentationStyle';
import { Radius, TypeScale } from '../common/DesignTokens';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { ConnectionMonitor } from '../core/ConnectionMonitor';
import type { LexiRuleMatchResult } from '../core/RuleMatcher';
import { TrackerRecordItem } from '../core/CoreProtocol';
import { AppStateStore, LexiQuickRuleResult } from '../store/AppStateStore';

// Keep LazyForEach keys stable while counters change. Only mounted rows observe updates.
@Observed
export class ConnectionRowModel {
  record: TrackerRecordItem;

  constructor(record: TrackerRecordItem) {
    this.record = record;
  }
}

interface ConnectionDetailLine {
  label: string;
  content: string;
}

@Component
export struct ConnectionCard {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @ObjectLink row: ConnectionRowModel;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop english: boolean = false;
  @Prop historyMode: boolean = false;
  @Prop paused: boolean = false;
  @State private showDetails: boolean = false;
  @State private showRule: boolean = false;
  @State private exactDomain: boolean = false;
  private store: AppStateStore = AppStateStore.getInstance();

  @State private target: string = '';
  @State private localOnly: boolean = false;
  @State private applying: boolean = false;

  private toggleRule(): void {
    const opening: boolean = !this.showRule;
    if (opening) {
      const targets: string[] = this.store.getOverrideTargets(this.store.currentProfileId);
      const selected: string = this.store.getGroupById(this.store.currentGroupId)?.name ?? '';
      this.target = targets.slice(3).includes(selected) ? selected : (targets[3] ?? '');
    }
    LexiMotion.disclose(this.getUIContext(), this.reduceMotion, (): void => {
      this.showRule = opening;
    });
  }

  private async applyRule(target: string): Promise<void> {
    if (this.applying) { return; }
    this.applying = true;
    const host: string = this.row.record.targetHost;
    const scope: 'domain' | 'suffix' | 'ip' = AppStateStore.isIpLiteral(host) ? 'ip' :
      (this.exactDomain ? 'domain' : 'suffix');
    try {
      const result: LexiQuickRuleResult = await this.store.applyQuickRuleAsync(host, target, scope, this.localOnly);
      if (result.ok) { this.showRule = false; }
      this.getUIContext().getPromptAction().showToast({ message: result.message, duration: 2400 });
    } catch (_err) {
      // The row can be removed when applying a rule closes the current connection.
    } finally {
      this.applying = false;
    }
  }

  private toggleDetails(): void {
    LexiMotion.disclose(this.getUIContext(), this.reduceMotion, (): void => { this.showDetails = !this.showDetails; });
  }

  private simulate(): void {
    const record: TrackerRecordItem = this.row.record;
    const result: LexiRuleMatchResult = this.store.testConnectionRule(record);
    const target: string = ConnectionMonitor.endpoint(record.targetHost || record.destinationIp, record.destinationPort);
    let message: string = record.network + '  ' + target + '\n\n' + (this.english ? 'Recorded' : '当时命中') +
      '\n' + ConnectionMonitor.ruleLabel(record) + ' → ' + record.exitNodeName;
    if (result.rule) {
      message += '\n\n' + (this.english ? 'Current rule estimate' : '当前规则推测') + '\n#' +
        (result.rule.index + 1) + ' ' + result.rule.ruleType + (result.rule.payload ? ',' + result.rule.payload : '') +
        ' → ' + result.rule.targetProxy;
    }
    if (result.note) { message += '\n\n' + result.note; }
    message += '\n\n' + (this.english ? 'Local simulation only. No network request was made.' :
      '按当前规则在本地模拟，不会重新发送请求。');
    this.getUIContext().showAlertDialog(PresentationStyle.notice(this.palette, {
      title: this.english ? 'Rule simulation' : '规则模拟',
      message: message,
      confirm: { value: this.english ? 'Close' : '知道了', action: (): void => {} }
    }));
  }

  @Builder
  rulePanel() {
    Column({ space: 8 }) {
      if (!AppStateStore.isIpLiteral(this.row.record.targetHost)) {
        Row({ space: 6 }) {
          Button((this.english ? 'Suffix · ' : '主域名 · ') +
            AppStateStore.suggestRuleDomainSuffix(this.row.record.targetHost))
            .layoutWeight(1)
            .height(34)
            .fontSize(TypeScale.CAPTION)
            .fontColor(!this.exactDomain ? this.palette.onPrimary : this.palette.onSurface)
            .backgroundColor(!this.exactDomain ? this.palette.primary : this.palette.block)
            .animation(LexiMotion.selection(this.reduceMotion))
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => { this.exactDomain = false; })
          Button(this.english ? 'Exact domain' : '精确域名')
            .height(34)
            .fontSize(TypeScale.CAPTION)
            .fontColor(this.exactDomain ? this.palette.onPrimary : this.palette.onSurface)
            .backgroundColor(this.exactDomain ? this.palette.primary : this.palette.block)
            .animation(LexiMotion.selection(this.reduceMotion))
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => { this.exactDomain = true; })
        }
        .width('100%')
      }
      Row({ space: 6 }) {
        Text(this.english ? 'This profile only' : '仅此配置')
          .fontSize(TypeScale.SUB).fontColor(this.palette.onSurface).layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.localOnly })
          .selectedColor(this.palette.primary)
          .systemMaterial(ImmersiveTitleStyle.controlMaterial(this.liquidGlassEnabled))
          .onChange((value: boolean): void => { this.localOnly = value; })
      }.width('100%')
      Row({ space: 6 }) {
        Button(this.english ? 'DIRECT' : '直连')
          .layoutWeight(1).height(36).fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.onOkContainer).backgroundColor(this.palette.okContainer)
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => { this.applyRule('DIRECT'); })
        if (this.target) {
          Button((this.english ? 'Proxy · ' : '代理 · ') + this.target)
            .layoutWeight(1.6).height(36).fontSize(TypeScale.CAPTION)
            .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => { this.applyRule(this.target); })
        }
        Button(this.english ? 'REJECT' : '拒绝')
          .layoutWeight(1).height(36).fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.onErrorContainer).backgroundColor(this.palette.errorContainer)
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => { this.applyRule('REJECT'); })
      }
      .width('100%')
    }
    .width('100%')
    .enabled(!this.applying)
    .transition(LexiMotion.panel(this.reduceMotion))
  }

  @Builder
  detailLine($$: ConnectionDetailLine) {
    if ($$.content.length > 0) {
      Row({ space: 10 }) {
        Text($$.label)
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
          .width(this.english ? 68 : 48)
        Text($$.content)
          .fontSize(TypeScale.SUB).fontColor(this.palette.onSurface)
          .layoutWeight(1)
          .copyOption(CopyOptions.LocalDevice)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
    }
  }

  @Builder
  details() {
    Column({ space: 7 }) {
      this.detailLine({ label: this.english ? 'Target' : '目标', content: this.row.record.targetHost })
      this.detailLine({ label: this.english ? 'IP' : '地址', content: ConnectionMonitor.endpoint(this.row.record.destinationIp, this.row.record.destinationPort) })
      this.detailLine({ label: this.english ? 'Process' : '进程', content: this.row.record.sourceProcess })
      this.detailLine({ label: this.english ? 'Source' : '来源', content: ConnectionMonitor.endpoint(this.row.record.sourceIp, this.row.record.sourcePort) })
      this.detailLine({ label: this.english ? 'Inbound' : '入站', content: this.row.record.inboundType })
      this.detailLine({ label: this.english ? 'Rule' : '命中', content: ConnectionMonitor.ruleLabel(this.row.record) })
      this.detailLine({ label: this.english ? 'Route' : '路径', content: this.row.record.proxyChain.slice().reverse().join(' → ') })
      this.detailLine({ label: 'ASN', content: this.row.record.asnInfo })
      this.detailLine({ label: this.english ? 'Started' : '开始', content: this.row.record.startTimeText })
      if (this.row.record.startedAt > 0) {
        this.detailLine({ label: this.english ? 'Observed' : '已观测', content: ThemeManager.formatDurationHMS(this.row.record.durationSeconds) })
      }
      if (this.row.record.targetHost || this.row.record.destinationIp) {
        Button(this.english ? 'Simulate this request' : '模拟这条请求')
          .width('100%').height(36).fontSize(TypeScale.SUB)
          .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => { this.simulate(); })
      }
    }
    .padding(12)
    .borderRadius(Radius.M)
    .backgroundColor(this.palette.block)
    .width('100%')
    .transition(LexiMotion.panel(this.reduceMotion))
  }

  @Builder
  transfer(download: boolean) {
    Column({ space: 2 }) {
      Text((download ? '↓ ' : '↑ ') + ThemeManager.formatBytes(
        download ? this.row.record.downloadBytes : this.row.record.uploadBytes))
        .fontSize(TypeScale.SUB)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette.onSurface)
      if (this.row.record.isActive) {
        Text(ThemeManager.formatBytes(download ? this.row.record.downloadSpeed : this.row.record.uploadSpeed) + '/s')
          .fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.onSurfaceVariant)
      }
    }
    .alignItems(HorizontalAlign.Start)
    .layoutWeight(1)
  }

  build() {
    Column({ space: 9 }) {
      Row({ space: 7 }) {
        Text(this.row.record.network)
          .fontSize(TypeScale.MICRO)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.primaryText)
          .padding({ left: 7, right: 7, top: 3, bottom: 3 })
          .backgroundColor(this.palette.primarySoft)
          .borderRadius(Radius.XS)
        Text(ConnectionMonitor.endpoint(this.row.record.targetHost, this.row.record.destinationPort) || '—')
          .fontSize(TypeScale.BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.onSurface)
          .layoutWeight(1)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .clickEffect(LexiMotion.press(this.reduceMotion, 'row'))
          .onClick((): void => { this.toggleDetails(); })
        if (this.historyMode) {
          Text(this.row.record.isActive ? (this.english ? 'Live' : '活跃') : (this.english ? 'Closed' : '已结束'))
            .fontSize(TypeScale.CAPTION)
            .fontColor(this.row.record.isActive ? this.palette.ok : this.palette.onSurfaceVariant)
        } else if (!this.paused) {
          Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
            SymbolGlyph($r('sys.symbol.xmark')).fontSize(12).fontColor([this.palette.error])
          }
          .width(32).height(32).padding(0)
          .backgroundColor(this.palette.errorContainer)
          .accessibilityText((this.english ? 'Close ' : '断开连接 ') + this.row.record.targetHost)
          .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
          .onClick((): void => { this.store.closeConnectionById(this.row.record.id); })
        }
      }
      .width('100%')

      Row({ space: 8 }) {
        Text(this.row.record.sourceProcess)
          .fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.onSurfaceVariant)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        Text(this.row.record.startTimeText)
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
      }
      .width('100%')

      Row({ space: 8 }) {
        Text(ConnectionMonitor.ruleLabel(this.row.record))
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        Text('→ ' + this.row.record.exitNodeName)
          .fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium).fontColor(this.palette.primaryText)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
      }
      .width('100%')

      Row({ space: 6 }) {
        this.transfer(true)
        this.transfer(false)
        Button(this.showDetails ? (this.english ? 'Less' : '收起') : (this.english ? 'Details' : '详情'))
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurface)
          .height(34).padding({ left: 10, right: 10 }).backgroundColor(this.palette.block)
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => { this.toggleDetails(); })
        if (this.row.record.targetHost.length > 0) {
          Button(this.showRule ? (this.english ? 'Cancel' : '取消') : (this.english ? '+ Rule' : '+ 规则'))
            .fontSize(TypeScale.CAPTION).fontColor(this.palette.primaryText)
            .height(34).padding({ left: 10, right: 10 }).backgroundColor(this.palette.primarySoft)
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => { this.toggleRule(); })
        }
      }
      .width('100%')

      if (this.showDetails) { this.details() }
      if (this.showRule) { this.rulePanel() }
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(Radius.XL)
  }
}
