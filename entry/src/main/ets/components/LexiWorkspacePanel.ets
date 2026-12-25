// LexiWorkspacePanel.ets — Split Workspace Container for Quick-Access Diagnostic Tools (modeled on LumiWorkspacePanel)

import { deviceInfo } from '@kit.BasicServicesKit';
import { FlClashColorPalette, I18n, ThemeManager } from '../common/ThemeManager';
import { WORKSPACE_HEADER_HEIGHT, WORKSPACE_MAX_WIDTH, WorkspaceLayout } from '../common/WorkspaceLayout';
import { Radius, TypeScale } from '../common/DesignTokens';
import { ResponsiveLayout } from '../common/ResponsiveLayout';
import { OutboundModeType } from '../core/CoreProtocol';
import { AppStateStore } from '../store/AppStateStore';

@Component
export struct LexiWorkspacePanel {
  @Prop shortcutId: string = 'connections';
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  @Prop availableWidth: number = 0;
  @Prop headerHeight: number = WORKSPACE_HEADER_HEIGHT;
  @Prop sidePadding: number = 24;
  @Prop buttonInset: number = 0;
  @Prop entering: boolean = false;
  @Prop offsetY: number = 0;
  @Prop revisionTick: number = 0;
  @Prop liveStatsTick: number = 0;
  @StorageProp('lexiTopInset') topInset: number = 0;
  @StorageProp('lexiDecorIntegrated') decorIntegrated: boolean = false;
  @State private inspectorCollapsed: boolean = false;
  @BuilderParam content: () => void = this.defaultContent;
  onSelectShortcut: (id: string) => void = (_id: string): void => {};
  onBack: () => void = (): void => {};

  private store: AppStateStore = AppStateStore.getInstance();
  private readonly inspectorScroll: Scroller = new Scroller();

  @Builder
  defaultContent() {}

  private isEn(): boolean {
    return this.store.localeLang === 'en_US';
  }

  private effectiveTopInset(): number {
    return WorkspaceLayout.effectiveTopInset(
      this.topInset,
      this.decorIntegrated,
      this.buttonInset,
      deviceInfo.deviceType
    );
  }

  private showInspector(): boolean {
    return this.availableWidth >= 780 && !this.inspectorCollapsed;
  }

  private panelTitle(): string {
    const lang: string = this.store.localeLang;
    if (this.shortcutId === 'ipPurity') { return this.isEn() ? 'IP Purity Check' : 'IP 纯净度检测'; }
    if (this.shortcutId === 'connections') { return I18n.t('liveConnections', lang); }
    if (this.shortcutId === 'requests') { return I18n.t('recentRequests', lang); }
    if (this.shortcutId === 'dns') { return I18n.t('dnsQueries', lang); }
    if (this.shortcutId === 'rules') { return this.isEn() ? 'Rules & Matcher' : '规则与匹配测试'; }
    return I18n.t('logs', lang);
  }

  private panelCaption(): string {
    const _tick: number = this.revisionTick + this.liveStatsTick;
    if (_tick < 0) {
      return '';
    }
    if (this.shortcutId === 'ipPurity') {
      return this.isEn()
        ? 'Keyless multi-DB fraud risk · native/broadcast check · AI/streaming unlocks · DNS leak & DNSBL'
        : '免 Key 多数据库风险评分 · 原生/广播鉴定 · 流媒体与 AI 解锁 · DNS 泄漏与黑名单扫描';
    }
    if (this.shortcutId === 'connections') {
      return this.isEn()
        ? `${this.store.liveConnections.length} active · inspect live flows or add quick override rules`
        : `${this.store.liveConnections.length} 条实时连接 · 查看当前会话并一键添加分流覆写`;
    }
    if (this.shortcutId === 'requests') {
      return this.isEn()
        ? `${this.store.recentRequestsCount} requests · trace recent routing and outbound nodes`
        : `${this.store.recentRequestsCount} 条请求记录 · 追踪最近请求的规则命中与出站路径`;
    }
    if (this.shortcutId === 'dns') {
      return this.isEn()
        ? `${this.store.dnsQueriesCount} queries · test A/AAAA/HTTPS/CNAME resolution`
        : `${this.store.dnsQueriesCount} 条解析记录 · 诊断系统或内核 DNS 查询结果`;
    }
    if (this.shortcutId === 'rules') {
      return this.isEn()
        ? `${this.store.getEffectiveRules().length} active rules · simulate domain or IP matches`
        : `${this.store.getEffectiveRules().length} 条生效规则 · 输入域名或 IP 实时验证分流命中`;
    }
    return this.isEn()
      ? `${this.store.coreLogs.length} entries · filter runtime logs or export sanitized diagnostics`
      : `${this.store.coreLogs.length} 条日志 · 按级别检索运行事件并导出脱敏诊断包`;
  }

  private formatSpeed(bytesPerSec: number): string {
    const parts: string[] = ThemeManager.formatSpeedValueAndUnit(bytesPerSec);
    return `${parts[0]} ${parts[1]}`;
  }

  private guideSteps(): string[] {
    if (this.shortcutId === 'ipPurity') {
      return this.isEn()
        ? [
          'Compare Active Proxy Exit, Direct ISP, or enter any Custom IPv4/IPv6 to audit purity.',
          'Cross-checks Scamalytics fraud score, IANA RDAP registered country, 11 AI/media services, and 24+ DNSBLs.',
          'Toggle "Mask IP" before copying or exporting Markdown reports for safe sharing.'
        ]
        : [
          '支持检测「当前出口」、「直连对照」或输入任意「指定公网 IP」交叉核验风险画像。',
          '一次完成 Scamalytics 欺诈分、RDAP 原生/广播鉴定、11 项流媒体/AI 解锁、DNS 泄漏与 24+ 黑名单检测。',
          '点击「隐藏 IP」可一键对全部出口与 DNS 地址打码，方便安全复制或导出报告分享。'
        ];
    }
    if (this.shortcutId === 'connections') {
      return this.isEn()
        ? [
          'Filter active sockets by TCP/UDP or search host, process, and matched rule.',
          'Tap "+ Rule" on any connection to pin DIRECT, Proxy, or REJECT immediately.',
          'Close individual sessions or disconnect all flows from the top bar.'
        ]
        : [
          '支持按 TCP / UDP 协议筛选，或按域名、进程和规则实时检索活动连接。',
          '点击任意连接右侧的「+ 规则」，可一键为主域名或精确域名添加直连/代理/拒绝覆写。',
          '可单独断开异常会话，或点击右上角「断开全部」重置当前连接。'
        ];
    }
    if (this.shortcutId === 'requests') {
      return this.isEn()
        ? [
          'Search captured traffic by target domain, rule, or outbound proxy node.',
          'Review which rule matched each destination host and which node carried it.',
          'Expand "+ Rule" on any request to override future traffic for that domain.'
        ]
        : [
          '支持按目标域名、规则名称或出站节点实时检索最近的请求记录。',
          '每条记录完整展示命中的分流规则与实际出站节点，方便排查误分流。',
          '点击任意请求的「+ 规则」即可快速生成覆写规则并即时生效。'
        ];
    }
    if (this.shortcutId === 'dns') {
      return this.isEn()
        ? [
          'Query A / AAAA records via system DNS, or HTTPS / CNAME via mihomo core when connected.',
          'Use preset quick domains or enter any custom host to inspect upstream latency.',
          'Clear DNS cache from the top bar after switching nodes or editing rules.'
        ]
        : [
          '未连接 VPN 时支持系统 DNS 的 A / AAAA 解析，连接后可直接调用内核查询 HTTPS / CNAME。',
          '点击常用域名快捷标签或输入自定义域名，查看解析 IP 与耗时。',
          '切换节点或更新分流策略后，可在顶部一键清空 DNS 缓存。'
        ];
    }
    if (this.shortcutId === 'rules') {
      return this.isEn()
        ? [
          'Enter a domain or IP to simulate top-to-bottom rule evaluation order.',
          'Custom override rules take precedence over profile rules and are clearly badged.',
          'Search by rule type, payload, or target group to audit large rulesets.'
        ]
        : [
          '在匹配测试框输入域名或 IP，按实际优先级顺序模拟分流命中结果。',
          '自定义覆写规则优先于订阅原规则，列表中会明确标注来源与命中次数。',
          '支持按规则类型、内容或出站策略快速过滤上千条规则。'
        ];
    }
    return this.isEn()
      ? [
        'Filter core and runtime logs by INFO, WARNING, ERROR, or DEBUG level.',
        'Use Export Diagnostics to copy or save a sanitized report with secrets redacted.',
        'All subscription URLs, passwords, and proxy share URIs are stripped automatically.'
      ]
      : [
        '按 INFO / WARNING / ERROR / DEBUG 级别过滤内核与客户端运行事件。',
        '展开诊断导出面板可一键复制或保存 .txt 诊断报告，便于定位连接问题。',
        '导出内容会自动脱敏订阅地址、密码、Token 与节点分享链接。'
      ];
  }

  private siblingShortcuts(): string[] {
    const all: string[] = ['ipPurity', 'connections', 'requests', 'dns', 'rules', 'logs'];
    return all.filter((id: string): boolean => id !== this.shortcutId);
  }

  private shortcutName(id: string): string {
    const lang: string = this.store.localeLang;
    if (id === 'ipPurity') { return this.isEn() ? 'IP Purity Check' : 'IP 纯净度检测'; }
    if (id === 'connections') { return I18n.t('liveConnections', lang); }
    if (id === 'requests') { return I18n.t('recentRequests', lang); }
    if (id === 'dns') { return I18n.t('dnsQueries', lang); }
    if (id === 'rules') { return this.isEn() ? 'Rules & Matcher' : '规则与匹配测试'; }
    return I18n.t('logs', lang);
  }

  @Builder
  contextInspector() {
    Scroll(this.inspectorScroll) {
      Column({ space: 16 }) {
        // Live Network & Mode Status Card
        Column({ space: 14 }) {
          Row({ space: 8 }) {
            Circle({ width: 8, height: 8 })
              .fill((this.revisionTick + this.liveStatsTick) >= 0 && this.store.isRunning
                ? this.palette.ok : this.palette.onSurfaceVariant)
            Text(this.isEn() ? 'Runtime Status' : '运行状态')
              .fontSize(TypeScale.HEADLINE)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.onSurface)
              .layoutWeight(1)
            Text((this.revisionTick + this.liveStatsTick) >= 0 && this.store.isRunning
              ? I18n.t('running', this.store.localeLang)
              : I18n.t('stopped', this.store.localeLang))
              .fontSize(TypeScale.CAPTION)
              .fontWeight(FontWeight.Medium)
              .fontColor((this.revisionTick + this.liveStatsTick) >= 0 && this.store.isRunning
                ? this.palette.onOkContainer : this.palette.onSurfaceVariant)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .backgroundColor((this.revisionTick + this.liveStatsTick) >= 0 && this.store.isRunning
                ? this.palette.okContainer : this.palette.block)
              .borderRadius(Radius.S)
          }
          .width('100%')

          Row({ space: 6 }) {
            ForEach(['rule', 'global', 'direct'], (mode: string) => {
              Text(I18n.t(mode, this.store.localeLang))
                .fontSize(TypeScale.CAPTION)
                .fontWeight(FontWeight.Medium)
                .fontColor((this.revisionTick >= 0 && this.store.outboundMode === mode)
                  ? this.palette.onPrimary : this.palette.onSurface)
                .layoutWeight(1)
                .textAlign(TextAlign.Center)
                .padding({ top: 8, bottom: 8 })
                .backgroundColor((this.revisionTick >= 0 && this.store.outboundMode === mode)
                  ? this.palette.primary : this.palette.block)
                .borderRadius(Radius.M)
                .hoverEffect(HoverEffect.Highlight)
                .onClick((): void => {
                  this.store.setOutboundMode(mode as OutboundModeType);
                })
            }, (mode: string): string => `ws_mode_${mode}_${this.store.outboundMode}_${this.revisionTick}`)
          }
          .width('100%')

          Row({ space: 8 }) {
            Column({ space: 4 }) {
              Text(I18n.t('download', this.store.localeLang))
                .fontSize(TypeScale.CAPTION)
                .fontColor(this.palette.onSurfaceVariant)
              Text(this.formatSpeed((this.revisionTick + this.liveStatsTick) >= 0 ? this.store.currentDownloadSpeed : 0))
                .fontSize(TypeScale.BODY)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.primaryText)
                .fontFeature('"tnum" on')
            }
            .layoutWeight(1)
            .padding(10)
            .backgroundColor(this.palette.block)
            .borderRadius(Radius.M)
            .alignItems(HorizontalAlign.Start)

            Column({ space: 4 }) {
              Text(I18n.t('upload', this.store.localeLang))
                .fontSize(TypeScale.CAPTION)
                .fontColor(this.palette.onSurfaceVariant)
              Text(this.formatSpeed((this.revisionTick + this.liveStatsTick) >= 0 ? this.store.currentUploadSpeed : 0))
                .fontSize(TypeScale.BODY)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.onSurface)
                .fontFeature('"tnum" on')
            }
            .layoutWeight(1)
            .padding(10)
            .backgroundColor(this.palette.block)
            .borderRadius(Radius.M)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')

          Row() {
            Column({ space: 2 }) {
              Text(`${(this.revisionTick + this.liveStatsTick) >= 0 ? this.store.liveConnections.length : 0}`)
                .fontSize(TypeScale.HEADLINE)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.onSurface)
              Text(this.isEn() ? 'Conn' : '连接')
                .fontSize(TypeScale.CAPTION)
                .fontColor(this.palette.onSurfaceVariant)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Center)

            Column({ space: 2 }) {
              Text(`${(this.revisionTick + this.liveStatsTick) >= 0 ? this.store.recentRequestsCount : 0}`)
                .fontSize(TypeScale.HEADLINE)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.onSurface)
              Text(this.isEn() ? 'Req' : '请求')
                .fontSize(TypeScale.CAPTION)
                .fontColor(this.palette.onSurfaceVariant)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Center)

            Column({ space: 2 }) {
              Text(`${(this.revisionTick + this.liveStatsTick) >= 0 ? this.store.dnsQueriesCount : 0}`)
                .fontSize(TypeScale.HEADLINE)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.onSurface)
              Text('DNS')
                .fontSize(TypeScale.CAPTION)
                .fontColor(this.palette.onSurfaceVariant)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Center)
          }
          .width('100%')
          .padding({ top: 4, bottom: 2 })
        }
        .width('100%')
        .padding(20)
        .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
        .backgroundColor(this.palette.card)

        // Contextual Guide Card (modeled on LumiWorkspacePanel's 操作指南)
        Column({ space: 14 }) {
          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.info_circle'))
              .fontSize(18)
              .fontColor([this.palette.primary])
            Text(this.isEn() ? 'Quick Guide' : '使用提示')
              .fontSize(TypeScale.HEADLINE)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette.primaryText)
          }
          .width('100%')

          ForEach(this.guideSteps(), (step: string, idx: number) => {
            Row({ space: 10 }) {
              Text(String(idx + 1))
                .width(24)
                .height(24)
                .borderRadius(12)
                .backgroundColor(this.palette.primarySoft)
                .fontSize(TypeScale.CAPTION)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette.primaryText)
                .textAlign(TextAlign.Center)
              Text(step)
                .layoutWeight(1)
                .fontSize(TypeScale.SUB)
                .lineHeight(21)
                .fontColor(this.palette.onSurface)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
          }, (step: string): string => step)
        }
        .width('100%')
        .padding(20)
        .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
        .backgroundColor(this.palette.card)

        // Other Diagnostics Switcher
        Text(this.isEn() ? 'More Diagnostics' : '更多诊断工具')
          .fontSize(TypeScale.HEADLINE)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.onSurface)
          .width('100%')
          .padding({ left: 4 })

        Column({ space: 8 }) {
          ForEach(this.siblingShortcuts(), (otherId: string) => {
            Button({ type: ButtonType.Normal }) {
              Row({ space: 8 }) {
                Text(this.shortcutName(otherId))
                  .layoutWeight(1)
                  .fontSize(TypeScale.BODY)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.onSurface)
                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(14)
                  .fontColor([this.palette.primary])
              }
              .padding({ left: 18, right: 16, top: 14, bottom: 14 })
              .width('100%')
            }
            .width('100%')
            .padding(0)
            .borderRadius(Radius.L)
            .backgroundColor(this.palette.card)
            .hoverEffect(HoverEffect.Highlight)
            .onClick((): void => {
              this.onSelectShortcut(otherId);
              this.inspectorScroll.scrollEdge(Edge.Top);
            })
          }, (otherId: string): string => otherId)
        }
        .width('100%')
      }
      .width('100%')
      .padding({ top: 4, bottom: 32, right: 4 })
    }
    .width('32%')
    .constraintSize({ minWidth: 236, maxWidth: 340 })
    .height('100%')
    .align(Alignment.Top)
    .scrollBar(BarState.Auto)
  }

  build() {
    Column() {
      // Unified Workspace Header aligned with LumiWorkspacePanel
      Row({ space: 12 }) {
        Column({ space: 4 }) {
          Text(this.panelTitle())
            .fontSize(TypeScale.NUMBER)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.onSurface)
            .maxLines(1)
          Text(this.panelCaption())
            .fontSize(TypeScale.SUB)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .fontColor(this.palette.onSurfaceVariant)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.shortcutId === 'connections' && this.revisionTick >= 0 && this.store.liveConnections.length > 0) {
          Button(this.isEn() ? 'Close All' : '断开全部')
            .fontSize(TypeScale.SUB)
            .height(40)
            .fontColor(this.palette.error)
            .backgroundColor(this.palette.errorContainer)
            .borderRadius(20)
            .hoverEffect(HoverEffect.Highlight)
            .onClick((): void => {
              this.store.closeAllConnections();
            })
        } else if (this.shortcutId === 'dns') {
          Button(this.isEn() ? 'Clear Cache' : '清空缓存')
            .fontSize(TypeScale.SUB)
            .height(40)
            .fontColor(this.palette.primaryText)
            .backgroundColor(this.palette.primarySoft)
            .borderRadius(20)
            .hoverEffect(HoverEffect.Highlight)
            .onClick((): void => {
              this.store.clearDnsCache();
            })
        }

        if (this.availableWidth >= 780) {
          Button(this.inspectorCollapsed
            ? (this.isEn() ? 'Show Panel' : '展开侧栏')
            : (this.isEn() ? 'Hide Panel' : '收起侧栏'))
            .fontSize(TypeScale.SUB)
            .height(40)
            .backgroundColor(this.palette.card)
            .fontColor(this.palette.primaryText)
            .borderRadius(20)
            .hoverEffect(HoverEffect.Highlight)
            .onClick((): void => {
              this.inspectorCollapsed = !this.inspectorCollapsed;
            })
        }
      }
      .width('100%')
      .height(this.headerHeight + this.effectiveTopInset())
      .padding({
        top: this.effectiveTopInset(),
        left: this.sidePadding,
        right: Math.max(this.sidePadding, this.sidePadding + this.buttonInset)
      })
      .alignItems(VerticalAlign.Center)

      // Split Content Area
      Row({ space: 20 }) {
        Column() {
          this.content()
        }
        .height('100%')
        .layoutWeight(1)

        if (this.showInspector()) {
          this.contextInspector()
        }
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: this.sidePadding, right: this.sidePadding })
      .opacity(this.entering ? 0 : 1)
      .translate({ y: this.entering ? this.offsetY : 0 })
    }
    .width('100%')
    .constraintSize({ maxWidth: WORKSPACE_MAX_WIDTH })
    .height('100%')
  }
}
