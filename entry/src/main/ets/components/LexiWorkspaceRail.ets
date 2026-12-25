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

  @Builder
  railItem(
    iconRes: Resource,
    label: string,
    shortLabel: string,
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
          .fontSize(20)
          .fontColor([this.activeSection === sectionIndex ? this.palette.primary : this.palette.onSurfaceVariant])
        Text(this.expanded() || shortLabel.length === 0 ? label : shortLabel)
          .fontSize(this.expanded() ? TypeScale.BODY : TypeScale.CAPTION)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ left: this.expanded() ? 12 : 0, top: this.expanded() ? 0 : 4 })
          .fontWeight(this.activeSection === sectionIndex ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.activeSection === sectionIndex ? this.palette.primaryText : this.palette.onSurface)
      }
      .width('100%')
      .height('100%')
    }
    .id(shortcutId.length > 0 ? `rail-${shortcutId}` : `rail-tab-${sectionIndex}`)
    .width('100%')
    .height(this.expanded() ? 46 : 58)
    .padding({ left: this.expanded() ? 14 : 4, right: this.expanded() ? 10 : 4 })
    .borderRadius(Radius.L)
    .backgroundColor(this.activeSection === sectionIndex ? this.palette.primarySoft : Color.Transparent)
    .animation(this.reduceMotion ? undefined : {
      duration: deviceInfo.deviceType === '2in1' ? 160 : 180,
      curve: Curve.Sharp
    })
    .hoverEffect(HoverEffect.Highlight)
    .accessibilityText(label)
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
      // Brand row aligned vertically with the main workspace title header
      Row({ space: 10 }) {
        Image($r('app.media.startIcon'))
          .width(34)
          .height(34)
          .borderRadius(Radius.S)
          .draggable(false)
        if (this.expanded()) {
          Text(I18n.t('appName', this.localeLang))
            .fontSize(TypeScale.TITLE_L)
            .fontWeight(FontWeight.Bold)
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
        Column({ space: 4 }) {
          Column() {
            this.railItem(
              $r('sys.symbol.square_grid_2x2'),
              I18n.t('dashboard', this.localeLang),
              I18n.t('dashboard', this.localeLang),
              0
            )
          }
          .keyboardShortcut('1', [ModifierKey.CTRL], (): void => { this.onSelectTab(0); })

          Column() {
            this.railItem(
              $r('sys.symbol.globe_badge_heart'),
              I18n.t('proxies', this.localeLang),
              I18n.t('proxies', this.localeLang),
              1
            )
          }
          .keyboardShortcut('2', [ModifierKey.CTRL], (): void => { this.onSelectTab(1); })

          Column() {
            this.railItem(
              $r('sys.symbol.doc_text'),
              I18n.t('profiles', this.localeLang),
              I18n.t('profiles', this.localeLang),
              2
            )
          }
          .keyboardShortcut('3', [ModifierKey.CTRL], (): void => { this.onSelectTab(2); })

          Column() {
            this.railItem(
              $r('sys.symbol.gearshape'),
              I18n.t('tools', this.localeLang),
              I18n.t('tools', this.localeLang),
              3
            )
          }
          .keyboardShortcut('4', [ModifierKey.CTRL], (): void => { this.onSelectTab(3); })

          Divider()
            .width('84%')
            .color(this.palette.divider)
            .margin({ top: 12, bottom: 12 })

          if (this.expanded()) {
            Text(this.localeLang === 'en_US' ? 'Quick Access' : '快捷入口')
              .fontSize(TypeScale.CAPTION)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.onSurfaceVariant)
              .width('100%')
              .padding({ left: 14, bottom: 4 })
          }

          this.railItem(
            $r('sys.symbol.shield_checkered'),
            this.shortcutLabel('ipPurity', false),
            this.shortcutLabel('ipPurity', true),
            4,
            'ipPurity'
          )
          this.railItem(
            $r('sys.symbol.link'),
            this.shortcutLabel('connections', false),
            this.shortcutLabel('connections', true),
            5,
            'connections'
          )
          this.railItem(
            $r('sys.symbol.arrow_left_arrow_right'),
            this.shortcutLabel('requests', false),
            this.shortcutLabel('requests', true),
            6,
            'requests'
          )
          this.railItem(
            $r('sys.symbol.magnifyingglass'),
            this.shortcutLabel('dns', false),
            this.shortcutLabel('dns', true),
            7,
            'dns'
          )
          this.railItem(
            $r('sys.symbol.slider_horizontal_2'),
            this.shortcutLabel('rules', false),
            this.shortcutLabel('rules', true),
            8,
            'rules'
          )
          this.railItem(
            $r('sys.symbol.doc_plaintext'),
            this.shortcutLabel('logs', false),
            this.shortcutLabel('logs', true),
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

      // Bottom pinned VPN control & live telemetry card (styled like LumiKit's bottom summary card)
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
                SymbolGlyph(this.isRunningReactive() ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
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
        .id('rail-vpn-toggle')
        .width('100%')
        .padding({ left: 14, right: 12, top: 12, bottom: 12 })
        .borderRadius(Radius.L)
        .backgroundColor(this.isRunningReactive() ? this.palette.okContainer : this.palette.block)
        .hoverEffect(HoverEffect.Highlight)
        .accessibilityText(this.isRunningReactive()
          ? (this.localeLang === 'en_US' ? 'Disconnect VPN' : '断开系统 VPN')
          : (this.localeLang === 'en_US' ? 'Connect VPN' : '连接系统 VPN'))
        .onClick((): void => {
          this.onToggleVpn();
        })
      } else {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph(this.isRunningReactive() ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
            .fontSize(16)
            .fontColor([this.isRunningReactive() ? this.palette.onOkContainer : this.palette.primary])
        }
        .id('rail-vpn-toggle-compact')
        .width(46)
        .height(46)
        .padding(0)
        .backgroundColor(this.isRunningReactive() ? this.palette.okContainer : this.palette.block)
        .hoverEffect(HoverEffect.Highlight)
        .accessibilityText(this.isRunningReactive()
          ? (this.localeLang === 'en_US' ? 'Disconnect VPN' : '断开系统 VPN')
          : (this.localeLang === 'en_US' ? 'Connect VPN' : '连接系统 VPN'))
        .onClick((): void => {
          this.onToggleVpn();
        })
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
    .border({ width: { right: 1 }, color: this.palette.divider })
    .keyboardShortcut('K', [ModifierKey.CTRL], (): void => { this.onSearch(); })
    .keyboardShortcut('T', [ModifierKey.CTRL], (): void => { this.onTestDelay(); })
  }
}
