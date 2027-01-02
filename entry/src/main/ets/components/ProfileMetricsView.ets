import { LengthMetrics } from '@kit.ArkUI';
import { TypeScale } from '../common/DesignTokens';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';

// Pass only the values used for display. A full profile also contains its YAML.
@Component
export struct ProfileMetricsView {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('light', 'amber', 'vivid', false);
  @Prop english: boolean = false;
  @Prop totalBytes: number = 0;
  @Prop usedBytes: number = 0;
  @Prop hasUsage: boolean = false;
  @Prop groups: number = 0;
  @Prop proxies: number = 0;
  @Prop rules: number = 0;

  private percent(): number {
    return this.totalBytes > 0 ? Math.max(0, Math.min(100, 100 * this.usedBytes / this.totalBytes)) : 0;
  }

  private usageLabel(): string {
    if (!this.hasUsage) { return this.english ? 'Usage not reported' : '未返回已用流量'; }
    const percent: string = Math.round(this.percent()) + '%';
    return this.english ? percent + ' used' : '已用 ' + percent;
  }

  @Builder
  count(value: number, label: string) {
    Column({ space: 3 }) {
      Text(String(value)).fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold)
        .fontFeature('"tnum" on').fontColor(this.palette.onSurface)
      Text(label).fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
        .textAlign(TextAlign.Center)
    }
    .layoutWeight(1).accessibilityGroup(true)
    .accessibilityText(label + ' ' + value)
  }

  build() {
    Column({ space: 8 }) {
      if (this.totalBytes > 0) {
        Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center, justifyContent: FlexAlign.SpaceBetween,
          space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(4) } }) {
          Text(this.usageLabel()).fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
            .fontColor(this.palette.onSurface).fontFeature('"tnum" on')
          Text((this.hasUsage ? ThemeManager.formatBytes(this.usedBytes) + ' / ' :
            (this.english ? 'Total ' : '总计 ')) + ThemeManager.formatBytes(this.totalBytes))
            .fontSize(TypeScale.SUB).fontFeature('"tnum" on').fontColor(this.palette.onSurfaceVariant)
        }
        .width('100%')
        if (this.hasUsage) {
          Progress({ value: this.percent(), total: 100, type: ProgressType.Linear })
            .width('100%').style({ strokeWidth: 6 })
            .color(this.palette.primary).backgroundColor(this.palette.inset)
            .accessibilityLevel('no')
        }
      } else {
        Row({ space: 6 }) {
          this.count(this.groups, this.english ? 'Groups' : '策略组')
          this.count(this.proxies, this.english ? 'Proxies' : '代理')
          this.count(this.rules, this.english ? 'Rules' : '规则')
        }
        .width('100%')
      }
    }
    .width('100%')
  }
}
