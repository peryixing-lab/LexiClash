import { LexiMotion } from '../common/LexiMotion';
import { PresentationStyle } from '../common/PresentationStyle';
import { UIContext } from '@kit.ArkUI';
import { Radius, TypeScale } from '../common/DesignTokens';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import type { DnsAnswerItem, DnsQueryRecordItem } from '../core/CoreProtocol';
import { DnsDiagnostics } from '../core/DnsDiagnostics';
import { AppStateStore } from '../store/AppStateStore';

export class DnsActions {
  static async clear(context: UIContext, palette: FlClashColorPalette): Promise<void> {
    const store: AppStateStore = AppStateStore.getInstance();
    const en: boolean = store.localeLang === 'en_US';
    const actions: string[] = [en ? 'Clear query history' : '清空查询记录'];
    if (store.isRunning) {
      actions.push(en ? 'Clear core DNS cache' : '清空内核 DNS 缓存');
      actions.push(en ? 'Clear both' : '清空记录和缓存');
    }
    const index: number = await PresentationStyle.pickAction(
      context, palette,
      en ? 'DNS diagnostics' : 'DNS 诊断',
      en ? 'Choose what to clear' : '选择要清空的内容',
      actions, en
    );
    if (index < 0 || index >= actions.length) { return; }
    if (index > 0) {
      const error: string = await store.flushDnsCacheAsync();
      if (error) {
        try { context.getPromptAction().showToast({ message: error }); } catch (_err) {}
        return;
      }
    }
    if (index !== 1) { store.clearDnsHistory(); }
    try {
      context.getPromptAction().showToast({
        message: index === 0 ? (en ? 'Query history cleared' : '已清空查询记录') :
          (index === 1 ? (en ? 'DNS cache cleared' : '已清空 DNS 缓存') :
            (en ? 'History and DNS cache cleared' : '已清空记录和 DNS 缓存'))
      });
    } catch (_err) {}
  }
}

@Component
export struct DnsQueryCard {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Require @Prop record: DnsQueryRecordItem;
  @Prop english: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop busy: boolean = false;
  @State expanded: boolean = false;
  onReuse: (run: boolean) => void = (_run: boolean): void => {};
  onRemove: () => void = (): void => {};

  private feedbackColor(): string {
    if (this.record.outcome === 'error' || this.record.outcome === 'failed') { return this.palette.error; }
    if (this.record.outcome === 'empty' || this.record.truncated) { return this.palette.warn; }
    return this.palette.onSurface;
  }

  @Builder
  answerRow(item: DnsAnswerItem) {
    Column({ space: 4 }) {
      Row({ space: 6 }) {
        Text(DnsDiagnostics.typeName(item.type))
          .fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Bold).fontColor(this.palette.primaryText)
        Text(item.name)
          .layoutWeight(1).fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          .copyOption(CopyOptions.LocalDevice)
        if (item.ttl >= 0) {
          Text('TTL ' + item.ttl + 's').fontSize(TypeScale.CAPTION)
            .fontColor(this.palette.onSurfaceVariant).fontFeature('"tnum" on')
        }
      }
      .width('100%')
      Text(item.data).fontSize(TypeScale.SUB).fontColor(this.palette.onSurface)
        .width('100%').copyOption(CopyOptions.LocalDevice)
    }
    .width('100%').padding(10).borderRadius(Radius.M).backgroundColor(this.palette.block)
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text(this.record.qtype).fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
          .fontColor(this.palette.primaryText).padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .backgroundColor(this.palette.primarySoft).borderRadius(Radius.XS)
        Text(this.record.domain).fontSize(TypeScale.BODY).fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface).layoutWeight(1).maxLines(this.expanded ? 6 : 1)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).copyOption(CopyOptions.LocalDevice)
        Text(this.record.durationMs + ' ms').fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
          .fontColor(this.record.outcome === 'answer' ? ThemeManager.delayColor(this.record.durationMs, this.palette) :
            this.feedbackColor()).fontFeature('"tnum" on')
      }
      .width('100%')
      if (this.expanded && this.record.answers.length > 0) {
        Column({ space: 6 }) {
          ForEach(this.record.answers, (item: DnsAnswerItem) => {
            this.answerRow(item)
          }, (_item: DnsAnswerItem, i: number): string => this.record.id + '_' + i)
        }
        .width('100%')
        .transition(LexiMotion.panel(this.reduceMotion))
      } else {
        Text(this.record.answerText).fontSize(TypeScale.SUB).fontColor(this.feedbackColor())
          .width('100%').maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
          .copyOption(CopyOptions.LocalDevice)
      }
      if (this.record.truncated) {
        Text(this.english ? 'Partial response. Comparison skipped.' : '仅显示部分响应，未与上次结果比较。')
          .width('100%').fontSize(TypeScale.CAPTION).fontColor(this.palette.warn)
      } else if (this.record.comparison) {
        Text(this.record.comparison === 'changed' ?
          (this.english ? 'Answers changed since the previous lookup' : '与上次相比，解析结果有变化') :
          (this.english ? 'Same answers as last time' : '与上次解析结果相同'))
          .fontSize(TypeScale.CAPTION).width('100%')
          .fontColor(this.record.comparison === 'changed' ? this.palette.primaryText : this.palette.onSurfaceVariant)
      }
      Row({ space: 8 }) {
        Text(this.record.upstreamServer).fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.onSurfaceVariant).layoutWeight(1)
        Text(this.record.timeText).fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.onSurfaceVariant).fontFeature('"tnum" on')
        Button(this.expanded ? (this.english ? 'Less' : '收起') : (this.english ? 'Details' : '详情'))
          .height(34).fontSize(TypeScale.CAPTION).padding({ left: 12, right: 12 })
          .backgroundColor(this.palette.block).fontColor(this.palette.onSurface)
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .accessibilitySelected(this.expanded)
          .onClick((): void => {
            LexiMotion.disclose(this.getUIContext(), this.reduceMotion, (): void => {
              this.expanded = !this.expanded;
            });
          })
      }
      .width('100%')
      if (this.expanded) {
        Row({ space: 8 }) {
          Button(this.english ? 'Remove' : '移除')
            .height(36).fontSize(TypeScale.CAPTION).fontColor(this.palette.error)
            .backgroundColor(this.palette.errorContainer)
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => { this.onRemove(); })
          Blank()
          Button(this.english ? 'Fill in' : '填入')
            .height(36).fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurface)
            .backgroundColor(this.palette.block).enabled(!this.busy)
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => { this.onReuse(false); })
          Button(this.english ? 'Retry' : '重新查询')
            .height(36).fontSize(TypeScale.CAPTION).fontColor(this.palette.primaryText)
            .backgroundColor(this.palette.primarySoft).enabled(!this.busy)
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => { this.onReuse(true); })
        }
        .width('100%')
        .transition(LexiMotion.panel(this.reduceMotion))
      }
    }
    .width('100%').padding(14).backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(Radius.L)
  }
}
