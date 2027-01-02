import { LexiMotion } from '../common/LexiMotion';
// LexiWorkspaceRail.ets — Adaptive Left Navigation Rail for Tablet & 2in1 (aligned with LumiWorkspaceRail)

import { deviceInfo } from '@kit.BasicServicesKit';
import { FlClashColorPalette, I18n, ThemeManager } from '../common/ThemeManager';
import { WORKSPACE_HEADER_HEIGHT, WorkspaceLayout } from '../common/WorkspaceLayout';
import { Radius, TypeScale } from '../common/DesignTokens';
import { AppStateStore } from '../store/AppStateStore';

export const WORKSPACE_SHORTCUTS: string[] = ['ipPurity', 'connections', 'requests', 'dns', 'rules', 'logs'];

@Component
export struct LexiWorkspaceRail {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop railWidth: number = 80;
  @Prop titleHeight: number = WORKSPACE_HEADER_HEIGHT;
  @Prop activeSection: number = 0;
  @Prop reduceMotion: boolean = false;
  @Prop localeLang: string = 'zh_CN';
  @Prop revisionTick: number = 0;
  @Prop liveStatsTick: number = 0;
  @Prop viewportHeight: number = 800;
  @StorageProp('lexiTopInset') topInset: number = 0;
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  @StorageProp('lexiTitleButtonWidth') titleButtonWidth: number = 0;
  @StorageProp('lexiDecorIntegrated') decorIntegrated: boolean = false;
  onSelectTab: (index: number) => void = (_index: number): void => {};
  onOpenShortcut: (shortcutId: string) => void = (_shortcutId: string): void => {};
  onToggleVpn: () => void = (): void => {};
  onSearch: () => void = (): void => {};
  onTestDelay: () => void = (): void => {};

  private store: AppStateStore = AppStateStore.getInstance();

  private expanded(): boolean {
    return this.railWidth > 80;
  }

  private effectiveTopInset(): number {
    return WorkspaceLayout.effectiveTopInset(
      this.topInset,
      this.decorIntegrated,
      this.titleButtonWidth,
      deviceInfo.deviceType
    );
  }

  private isRunningReactive(): boolean {
    return (this.revisionTick + this.liveStatsTick) >= 0 && this.store.isRunning;
  }

  private isTransitioningReactive(): boolean {
    return this.revisionTick >= 0 && this.store.isVpnTransitioning;
  }

  private quickActionLabel(): string {
    if (this.revisionTick >= 0 && !this.store.hasProfiles()) {
      return this.localeLang === 'en_US' ? 'Add Profile' : '添加配置';
    }
    return this.isRunningReactive()
      ? (this.localeLang === 'en_US' ? 'Disconnect VPN' : '断开系统 VPN')
      : (this.localeLang === 'en_US' ? 'Connect VPN' : '连接系统 VPN');
  }

  private quickActionIcon(): Resource {
    if (this.revisionTick >= 0 && !this.store.hasProfiles()) { return $r('sys.symbol.plus'); }
    return this.isRunningReactive() ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill');
  }

  private formatSpeed(bytesPerSec: number): string {
    const parts: string[] = ThemeManager.formatSpeedValueAndUnit(bytesPerSec);
    return `${parts[0]} ${parts[1]}`;
  }

  private statusSubtitle(): string {
    const _tick: number = this.revisionTick + this.liveStatsTick;
    if (_tick < 0) {
      return '';
    }
    if (this.store.isRunning) {
      return `↓ ${this.formatSpeed(this.store.currentDownloadSpeed)}  ↑ ${this.formatSpeed(this.store.currentUploadSpeed)}`;
    }
    const prof = this.store.getCurrentProfile();
    if (prof !== null) {
      return `${prof.label} · ${I18n.t(this.store.outboundMode, this.localeLang)}`;
    }
    return this.localeLang === 'en_US' ? 'Tap to add profile' : '未配置 · 点击添加';
  }

  private shortcutLabel(id: string, shortText: boolean): string {
    const isEn: boolean = this.localeLang === 'en_US';
    if (id === 'ipPurity') {
      return shortText ? (isEn ? 'Purity' : '纯净度') : (isEn ? 'IP Purity' : 'IP 纯净度');
    }
    if (id === 'connections') {
      return shortText ? (isEn ? 'Conn' : '连接') : (isEn ? 'Connections' : '实时连接');
    }
    if (id === 'requests') {
      return shortText ? (isEn ? 'Req' : '请求') : (isEn ? 'Requests' : '最近请求');
    }
    if (id === 'dns') {
      return shortText ? 'DNS' : (isEn ? 'DNS Queries' : 'DNS 查询');
    }
    if (id === 'rules') {
      return shortText ? (isEn ? 'Rules' : '规则') : (isEn ? 'Rule Matcher' : '规则测试');
    }
    return shortText ? (isEn ? 'Logs' : '日志') : (isEn ? 'Logs' : '运行日志');
  }

  private itemLabel(index: number, shortcutId: string, short: boolean): string {
    if (shortcutId) { return this.shortcutLabel(shortcutId, short); }
    if (short && this.localeLang === 'en_US' && index === 0) { return 'Home'; }
    const keys: string[] = ['dashboard', 'proxies', 'profiles', 'tools'];
    return I18n.t(keys[index], this.localeLang);
  }

  @Builder
  railItem(
    iconRes: Resource,
    sectionIndex: number,
    shortcutId: string = ''
  ) {
    Button({ type: ButtonType.Normal, buttonStyle: ButtonStyleMode.TEXTUAL }) {
      Flex({
        direction: this.expanded() ? FlexDirection.Row : FlexDirection.Column,
        justifyContent: this.expanded() ? FlexAlign.Start : FlexAlign.Center,
        alignItems: ItemAlign.Center
      }) {
        SymbolGlyph(iconRes)
          .fontSize(this.expanded() ? 18 : 20)
          .scale(LexiMotion.tabIcon(this.activeSection === sectionIndex, this.reduceMotion))
          .animation(LexiMotion.tabSelection(this.reduceMotion))
          .fontColor([this.activeSection === sectionIndex ? this.palette.primaryText : this.palette.onSurfaceVariant])
        Text(this.itemLabel(sectionIndex, shortcutId, !this.expanded()))
          .fontSize(this.expanded() ? TypeScale.SUB : TypeScale.CAPTION)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ left: this.expanded() ? 11 : 0, top: this.expanded() ? 0 : 4 })
          .fontWeight(this.activeSection === sectionIndex ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.activeSection === sectionIndex ? this.palette.primaryText : this.palette.onSurface)
      }
      .width('100%')
      .height('100%')
    }
    .id(shortcutId.length > 0 ? `rail-${shortcutId}` : `rail-tab-${sectionIndex}`)
    .width('100%')
    .height(this.expanded() ? 42 : 54)
    .padding({ left: this.expanded() ? 12 : 4, right: this.expanded() ? 10 : 4 })
    .borderRadius(Radius.M)
    .backgroundColor(this.activeSection === sectionIndex ? this.palette.primarySoft : Color.Transparent)
    .border({
      width: 0.5,
      color: this.activeSection === sectionIndex ? this.palette.cardBorder : Color.Transparent
    })
    .animation(LexiMotion.selection(this.reduceMotion))
    .clickEffect(LexiMotion.press(this.reduceMotion, this.expanded() ? 'row' : 'button'))
    .hoverEffect(HoverEffect.Highlight)
    .accessibilityText(this.itemLabel(sectionIndex, shortcutId, false))
    .accessibilitySelected(this.activeSection === sectionIndex)
    .onClick((): void => {
      if (shortcutId.length > 0) {
        this.onOpenShortcut(shortcutId);
      } else {
        this.onSelectTab(sectionIndex);
      }
    })
  }

  build() {
    Column() {
      // Brand row aligned vertically with the main workspace title header (uses exact original app icon)
      Row({ space: 10 }) {
        Image($r('app.media.startIcon'))
          .width(32)
          .height(32)
          .borderRadius(8)
          .border({ width: 0.5, color: this.palette.cardBorder })
          .draggable(false)
        if (this.expanded()) {
          Text(I18n.t('appName', this.localeLang))
            .fontSize(TypeScale.TITLE)
            .fontWeight(FontWeight.Bold)
            .letterSpacing(TypeScale.TRACKING_HEADING)
            .fontColor(this.palette.onSurface)
            .maxLines(1)
        }
      }
      .height(this.titleHeight)
      .width('100%')
      .padding({ left: this.expanded() ? 10 : 0 })
      .margin({ top: this.effectiveTopInset() })
      .justifyContent(this.expanded() ? FlexAlign.Start : FlexAlign.Center)
      .alignItems(VerticalAlign.Center)

      Scroll() {
        Column({ space: 3 }) {
          Column() {
            this.railItem(
              $r('sys.symbol.square_grid_2x2'),
              0
            )
          }
          .keyboardShortcut('1', [ModifierKey.CTRL], (): void => { this.onSelectTab(0); })

          Column() {
            this.railItem(
              $r('sys.symbol.globe_badge_heart'),
              1
            )
          }
          .keyboardShortcut('2', [ModifierKey.CTRL], (): void => { this.onSelectTab(1); })

          Column() {
            this.railItem(
              $r('sys.symbol.doc_text'),
              2
            )
          }
          .keyboardShortcut('3', [ModifierKey.CTRL], (): void => { this.onSelectTab(2); })

          Column() {
            this.railItem(
              $r('sys.symbol.gearshape'),
              3
            )
          }
          .keyboardShortcut('4', [ModifierKey.CTRL], (): void => { this.onSelectTab(3); })

          Divider()
            .width('86%')
            .strokeWidth(0.5)
            .color(this.palette.divider)
            .margin({ top: 10, bottom: 10 })

          if (this.expanded()) {
            Text(this.localeLang === 'en_US' ? 'Quick Access' : '快捷入口')
              .fontSize(TypeScale.CAPTION)
              .fontWeight(FontWeight.Medium)
              .letterSpacing(0.3)
              .fontColor(this.palette.onSurfaceVariant)
              .width('100%')
              .padding({ left: 12, bottom: 4 })
          }

          this.railItem(
            $r('sys.symbol.shield_checkered'),
            4,
            'ipPurity'
          )
          this.railItem(
            $r('sys.symbol.link'),
            5,
            'connections'
          )
          this.railItem(
            $r('sys.symbol.arrow_left_arrow_right'),
            6,
            'requests'
          )
          this.railItem(
            $r('sys.symbol.magnifyingglass'),
            7,
            'dns'
          )
          this.railItem(
            $r('sys.symbol.slider_horizontal_2'),
            8,
            'rules'
          )
          this.railItem(
            $r('sys.symbol.doc_plaintext'),
            9,
            'logs'
          )
        }
        .width('100%')
        .padding({ top: 6, bottom: 14 })
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Auto)

      // The dashboard already has a labeled connection button.
      if (this.activeSection !== 0) {
        if (this.expanded()) {
          Button({ type: ButtonType.Normal }) {
            Column({ space: 6 }) {
              Row({ space: 8 }) {
                Circle({ width: 8, height: 8 })
                  .fill(this.isRunningReactive() ? this.palette.ok : this.palette.onSurfaceVariant)
                Text(this.isTransitioningReactive()
                  ? (this.localeLang === 'en_US' ? 'Working…' : '切换中…')
                  : (this.isRunningReactive()
                    ? I18n.t('running', this.localeLang)
                    : I18n.t('stopped', this.localeLang)))
                  .fontSize(TypeScale.SUB)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.isRunningReactive() ? this.palette.onOkContainer : this.palette.onSurface)
                  .layoutWeight(1)
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph(this.quickActionIcon())
                    .fontSize(12)
                    .fontColor([this.isRunningReactive() ? this.palette.onOkContainer : this.palette.onPrimary])
                }
                .width(26)
                .height(26)
                .borderRadius(13)
                .backgroundColor(this.isRunningReactive() ? this.palette.floating : this.palette.primary)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              if (this.viewportHeight >= 560) {
                Text(this.statusSubtitle())
                  .fontSize(TypeScale.CAPTION)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .fontColor(this.isRunningReactive() ? this.palette.onOkContainer : this.palette.onSurfaceVariant)
                  .fontFeature('"tnum" on')
                  .width('100%')
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }
          .clickEffect(LexiMotion.press(this.reduceMotion || this.isTransitioningReactive(), 'row'))
          .id('rail-vpn-toggle')
          .width('100%')
          .padding({ left: 12, right: 12, top: 11, bottom: 11 })
          .borderRadius(Radius.L)
          .backgroundColor(this.isRunningReactive() ? this.palette.okContainer : this.palette.card)
          .border({ width: 0.5, color: this.isRunningReactive() ? Color.Transparent : this.palette.cardBorder })
          .hoverEffect(HoverEffect.Highlight)
          .accessibilityText(this.quickActionLabel())
          .enabled(!this.isTransitioningReactive())
          .onClick((): void => {
            this.onToggleVpn();
          })
        } else {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph(this.quickActionIcon())
              .fontSize(16)
              .fontColor([this.isRunningReactive() ? this.palette.onOkContainer : this.palette.primaryText])
          }
          .clickEffect(LexiMotion.press(this.reduceMotion || this.isTransitioningReactive(), 'icon'))
          .id('rail-vpn-toggle-compact')
          .width(44)
          .height(44)
          .padding(0)
          .backgroundColor(this.isRunningReactive() ? this.palette.okContainer : this.palette.card)
          .border({ width: 0.5, color: this.isRunningReactive() ? Color.Transparent : this.palette.cardBorder })
          .hoverEffect(HoverEffect.Highlight)
          .accessibilityText(this.quickActionLabel())
          .enabled(!this.isTransitioningReactive())
          .onClick((): void => {
            this.onToggleVpn();
          })
        }
      }
    }
    .width(this.railWidth)
    .height('100%')
    .backgroundColor(this.palette.floating)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .padding({
      left: this.expanded() ? 14 : 8,
      right: this.expanded() ? 14 : 8,
      bottom: Math.max(16, this.bottomInset + 12)
    })
    .border({ width: { right: 0.5 }, color: this.palette.divider })
    .keyboardShortcut('K', [ModifierKey.CTRL], (): void => { this.onSearch(); })
    .keyboardShortcut('T', [ModifierKey.CTRL], (): void => { this.onTestDelay(); })
  }
}
