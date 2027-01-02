import { LexiMotion } from '../common/LexiMotion';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';
import { Radius, TypeScale } from '../common/DesignTokens';

// A subscription becomes a profile, then a set of routes. Keep the same visual cue on both tabs.
@Component
export struct ProfileEmptyView {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop english: boolean = false;
  @Prop forProxies: boolean = false;
  @Prop hasProfile: boolean = false;
  @Prop showImports: boolean = false;
  @Prop topSpace: number = 0;
  @Prop bottomSpace: number = 0;
  @StorageProp('lexiFontScale') fontScale: number = 1;
  onPrimary: () => void = (): void => {};
  onScan: () => void = (): void => {};
  onPickFile: () => void = (): void => {};

  private heading(): string {
    if (!this.forProxies) { return this.english ? 'Add Your First Profile' : '添加第一个配置'; }
    return this.english ? 'No Proxy Groups' : '暂无代理组';
  }

  private hint(): string {
    if (!this.forProxies) {
      return this.english ? 'Use a subscription link, paste a configuration or create one from scratch.' :
        '导入订阅、粘贴配置，或手动创建。';
    }
    if (this.hasProfile) {
      return this.english ? 'The current profile has no proxy groups. Choose a different profile to see its nodes.' :
        '当前配置没有代理组。切换到包含代理组的配置后，即可查看节点。';
    }
    return this.english ? 'Add a profile to choose nodes and compare their response times.' :
      '添加配置后即可切换节点、比较延迟。';
  }

  @Builder
  routeEnd(icon: Resource) {
    Stack() {
      SymbolGlyph(icon).fontSize(21).maxFontScale(1.2).fontColor([this.palette.onSurfaceVariant])
    }.width(46).height(46).borderRadius(23).backgroundColor(this.palette.card)
  }

  @Builder
  routeLine() {
    Row({ space: 4 }) {
      ForEach([0, 1, 2], (dot: number) => {
        Circle({ width: 4, height: 4 }).fill(this.palette.primaryText)
      }, (dot: number): string => String(dot))
    }.margin({ left: 8, right: 8 })
  }

  @Builder
  importButton(scan: boolean) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 6 }) {
        SymbolGlyph(scan ? $r('sys.symbol.line_viewfinder') : $r('sys.symbol.folder'))
          .fontSize(17).fontColor([this.palette.primaryText])
        Text(scan ? (this.english ? 'Scan QR' : '扫码导入') : (this.english ? 'Local File' : '本地文件'))
          .fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium).fontColor(this.palette.onSurface)
      }
    }
    .layoutWeight(1).constraintSize({ minHeight: 48 })
    .padding({ left: 4, right: 4, top: 10, bottom: 10 })
    .borderRadius(Radius.M).backgroundColor(this.palette.card)
    .clickEffect(LexiMotion.press(this.reduceMotion))
    .onClick((): void => {
      if (scan) { this.onScan(); } else { this.onPickFile(); }
    })
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        Row() {
          this.routeEnd(this.forProxies ? $r('sys.symbol.doc_text') : $r('sys.symbol.link'))
          this.routeLine()
          Stack() {
            Circle({ width: 82, height: 82 }).fill(this.palette.primarySoft)
            Circle({ width: 64, height: 64 }).fill(this.palette.primary)
            SymbolGlyph(this.forProxies ? $r('sys.symbol.globe_badge_heart') : $r('sys.symbol.doc_text'))
              .fontSize(31).maxFontScale(1.25).fontColor([this.palette.onPrimary])
          }
          this.routeLine()
          this.routeEnd(this.forProxies ? $r('sys.symbol.checkmark_shield') : $r('sys.symbol.globe_badge_heart'))
        }.accessibilityLevel('no-hide-descendants').margin({ bottom: 8 })
        Text(this.heading()).fontSize(TypeScale.TITLE_L).fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface).textAlign(TextAlign.Center)
        Text(this.hint()).fontSize(TypeScale.BODY).fontColor(this.palette.onSurfaceVariant)
          .textAlign(TextAlign.Center).margin({ bottom: 12 })
        Button() {
          Row({ space: 7 }) {
            if (!this.hasProfile) {
              SymbolGlyph($r('sys.symbol.plus')).fontSize(16).fontColor([this.palette.onPrimary])
            }
            Text(this.hasProfile ? (this.english ? 'View Profiles' : '查看配置') :
              (this.english ? 'Add Profile' : '添加配置'))
              .fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold).fontColor(this.palette.onPrimary)
          }
        }
        .width('100%').constraintSize({ minHeight: 50 }).padding({ top: 12, bottom: 12 })
        .backgroundColor(this.palette.primary).borderRadius(Radius.M)
        .clickEffect(LexiMotion.press(this.reduceMotion))
        .onClick((): void => { this.onPrimary(); })
        if (this.showImports) {
          if (this.fontScale > 1.3) {
            Row() { this.importButton(true) }.width('100%')
            Row() { this.importButton(false) }.width('100%')
          } else {
            Row({ space: 12 }) {
              this.importButton(true)
              this.importButton(false)
            }.width('100%')
          }
        }
      }
      .width('100%').constraintSize({ maxWidth: 392 })
      .padding({ top: this.topSpace + 20, bottom: this.bottomSpace + 20, left: 28, right: 28 })
    }
    .width('100%').height('100%').align(Alignment.Center).scrollBar(BarState.Off)
  }
}
