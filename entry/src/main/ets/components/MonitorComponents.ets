import { LexiMotion } from '../common/LexiMotion';
import { DetailBarButton, DetailTitleBar } from './DetailChrome';
import { PresentationStyle } from '../common/PresentationStyle';
// MonitorComponents.ets — Standalone Mobile Views for Live Connections, Requests, DNS Queries, External Resources & Logs

import { deviceInfo } from '@kit.BasicServicesKit';
import { LengthMetrics } from '@kit.ArkUI';
import { LogEntry, LogGroup, LogLevelFilter, LogMonitor, LogSourceFilter, LogTimeline } from '../core/LogMonitor';
import { RuntimeDiagnostics } from '../core/RuntimeDiagnostics';
import { LogEntryCard, LogExportSheet } from './LogComponents';
import { ImmersiveNavDestination } from './ImmersiveTitlePage';
import { LexiLazyDataSource } from '../common/LazyDataSource';
import { ResponsiveLayout } from '../common/ResponsiveLayout';
import { PAGE_DECOR_HEIGHT, WorkspaceLayout } from '../common/WorkspaceLayout';
import { FlClashColorPalette, I18n, ThemeManager } from '../common/ThemeManager';
import { Radius, TypeScale } from '../common/DesignTokens';
import {
  DnsQueryRecordItem,
  DnsQuerySelection,
  TrackerRecordItem
} from '../core/CoreProtocol';
import { DnsDiagnostics, DnsFilter } from '../core/DnsDiagnostics';
import { DnsActions, DnsQueryCard } from './DnsQueryCard';
import { LexiRuleEntry, LexiRuleMatchResult, RuleFilter, RuleMatcher, RuleNetwork } from '../core/RuleMatcher';
import {
  ConnectionDimension, ConnectionMonitor, ConnectionOrder, ConnectionStatus, ConnectionTotals
} from '../core/ConnectionMonitor';
import { ResourceBrowser } from './ProviderComponents';
import { MonitorSearchRow, MonitorChoice } from './MonitorControls';
import { ConnectionCard, ConnectionRowModel } from './ConnectionCard';
import { AppStateStore } from '../store/AppStateStore';

@Component
struct MonitorEmptyView {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop labelText: string = '';
  @Prop caption: string = '';
  @Prop glyph: Resource = $r('sys.symbol.doc_text');

  build() {
    Column({ space: 9 }) {
      Stack() {
        SymbolGlyph(this.glyph).fontSize(24).fontColor([this.palette.primaryText])
      }.width(52).height(52).borderRadius(Radius.L).backgroundColor(this.palette.primarySoft)
        .accessibilityLevel('no')
      Text(this.labelText).fontSize(TypeScale.HEADLINE).fontWeight(FontWeight.Bold)
        .fontColor(this.palette.onSurface).textAlign(TextAlign.Center)
      if (this.caption) {
        Text(this.caption).fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
          .textAlign(TextAlign.Center).constraintSize({ maxWidth: 340 })
      }
    }
    .width('100%').padding({ top: 22, left: 16, right: 16, bottom: 24 })
    .alignItems(HorizontalAlign.Center)
  }
}

@Component
export struct LiveConnectionsPage {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop @Watch('refreshConnectionsSource') revisionTick: number = 0;
  @Prop showBackButton: boolean = true;
  @Prop embeddedWorkspace: boolean = false;
  @StorageProp('lexiTopInset') titleTopInset: number = 0;
  @StorageProp('lexiTitleButtonWidth') titleButtonWidth: number = 0;
  @StorageProp('lexiDecorIntegrated') decorIntegrated: boolean = false;
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  onBack: () => void = (): void => {};

  private sidePad(): number {
    return this.embeddedWorkspace ? 0 : ResponsiveLayout.horizontalPadding(this.windowWidthVp);
  }

  private startOffset(): number {
    if (this.embeddedWorkspace) { return 4; }
    return PAGE_DECOR_HEIGHT + WorkspaceLayout.effectiveTopInset(
      this.titleTopInset, this.decorIntegrated, this.titleButtonWidth, deviceInfo.deviceType
    ) + 4;
  }

  @Prop historyMode: boolean = false;
  @State @Watch('refreshConnectionsSource') searchKeyword: string = '';
  @State @Watch('refreshConnectionsSource') activeNetworkFilter: string = 'ALL';
  @State @Watch('refreshConnectionsSource') activeStatus: ConnectionStatus = 'all';
  @State @Watch('refreshConnectionsSource') sortOrder: ConnectionOrder = 'default';
  @State @Watch('refreshConnectionsSource') rankBy: ConnectionDimension = 'host';
  @State @Watch('refreshConnectionsSource') selectedRank: string = '';
  @State @Watch('refreshConnectionsSource') ranking: boolean = false;
  @State @Watch('refreshConnectionsSource') paused: boolean = false;
  @State matched: ConnectionTotals = ConnectionMonitor.totals([]);
  @State totalCount: number = 0;
  @State closedCount: number = 0;
  private frozen: TrackerRecordItem[] = [];
  private rows: Map<string, ConnectionRowModel> = new Map<string, ConnectionRowModel>();
  private connectionsSource: LexiLazyDataSource<ConnectionRowModel> = new LexiLazyDataSource<ConnectionRowModel>();
  private ranks: LexiLazyDataSource<ConnectionTotals> = new LexiLazyDataSource<ConnectionTotals>();
  private store: AppStateStore = AppStateStore.getInstance();
  private liveStatsListener: () => void = (): void => {
    if (!this.paused) { this.refreshConnectionsSource(); }
  };

  aboutToAppear(): void {
    this.store.subscribeLiveStats(this.liveStatsListener);
    this.refreshConnectionsSource();
  }

  aboutToDisappear(): void {
    this.store.unsubscribeLiveStats(this.liveStatsListener);
    this.frozen = [];
  }

  private isEnglish(): boolean {
    return this.store.localeLang === 'en_US';
  }

  private records(): TrackerRecordItem[] {
    return this.historyMode ? this.store.recentRequests : this.store.liveConnections;
  }

  private togglePaused(): void {
    this.frozen = this.paused ? [] : this.records().slice();
    this.paused = !this.paused;
  }

  private refreshConnectionsSource(): void {
    const source: TrackerRecordItem[] = this.paused ? this.frozen : this.records();
    this.totalCount = source.length;
    this.closedCount = this.historyMode ? source.filter((item: TrackerRecordItem): boolean => !item.isActive).length : 0;
    let items: TrackerRecordItem[] = ConnectionMonitor.select(source, this.searchKeyword, this.activeNetworkFilter,
      this.activeStatus, this.ranking ? 'default' : this.sortOrder);
    if (!this.ranking && this.selectedRank) {
      items = items.filter((item: TrackerRecordItem): boolean =>
        ConnectionMonitor.dimensionLabel(item, this.rankBy) === this.selectedRank);
    }
    this.matched = ConnectionMonitor.totals(items);
    if (this.ranking) {
      this.ranks.replaceAll(ConnectionMonitor.rank(items, this.rankBy));
      return;
    }
    const nextRows: Map<string, ConnectionRowModel> = new Map<string, ConnectionRowModel>();
    const ordered: ConnectionRowModel[] = [];
    let changed: boolean = items.length !== this.connectionsSource.totalCount();
    for (let i: number = 0; i < items.length; i++) {
      const item: TrackerRecordItem = items[i];
      let row: ConnectionRowModel | undefined = this.rows.get(item.id);
      if (row === undefined) {
        row = new ConnectionRowModel(item);
      } else if (row.record !== item) {
        row.record = item;
      }
      nextRows.set(item.id, row);
      ordered.push(row);
      if (!changed && this.connectionsSource.getData(i) !== row) { changed = true; }
    }
    this.rows = nextRows;
    if (changed) { this.connectionsSource.replaceAll(ordered); }
  }

  private showSearchHelp(): void {
    this.getUIContext().showAlertDialog(PresentationStyle.notice(this.palette, {
      title: this.isEnglish() ? 'Search connections' : '搜索连接',
      message: this.isEnglish()
        ? 'Search any text or combine filters with spaces.\n\nhost:example.com port:443 -via:DIRECT\napp:"My App" net:tcp\nip:192.0.2.1 rule:Domain\n\nPrefix a filter with - to exclude it. Ports match exactly. Pause freezes only this view.'
        : '可直接搜索文本，也可用空格组合条件。\n\nhost:example.com port:443 -via:DIRECT\napp:"My App" net:tcp\nip:192.0.2.1 rule:Domain\n\nhost 目标域名，ip 目标地址，port 目标端口，app 进程，net 协议，rule 规则，via 出站路径。前缀 - 表示排除，端口按完整值匹配。暂停只冻结本页显示。',
      confirm: { value: this.isEnglish() ? 'Got it' : '知道了', action: (): void => {} }
    }));
  }

  private clearClosed(): void {
    this.getUIContext().showAlertDialog(PresentationStyle.choice(this.palette, 'destructive', {
      title: this.isEnglish() ? 'Clear closed requests?' : '清除已结束的请求？',
      message: this.isEnglish() ? 'All closed records will be removed, including hidden ones. Active connections stay open.'
        : '包括被筛选隐藏的已结束记录。活跃连接不受影响。',
      primaryButton: { value: this.isEnglish() ? 'Cancel' : '取消', action: (): void => {} },
      secondaryButton: {
        value: this.isEnglish() ? 'Clear' : '清除',
        action: (): void => { this.store.clearClosedRequests(); }
      }
    }));
  }

  @Builder
  headerActions() {
    if (!this.historyMode && !this.paused && this.totalCount > 0) {
      DetailBarButton({
        palette: this.palette, immersive: this.liquidGlassEnabled, destructive: true,
        glyph: $r('sys.symbol.xmark'), labelText: this.isEnglish() ? 'Close all connections' : '断开全部连接',
        caption: this.isEnglish() ? 'Close all' : '断开全部',
        onPress: (): void => { this.store.closeAllConnections(); }
      })
    }
  }

  @Builder
  pageHeader() {
    DetailTitleBar({
      palette: this.palette, immersive: this.liquidGlassEnabled,
      english: this.store.localeLang === 'en_US', showBack: this.showBackButton,
      titleText: I18n.t(this.historyMode ? 'recentRequests' : 'liveConnections', this.store.localeLang),
      onBack: (): void => { this.onBack(); },
      actions: (): void => { this.headerActions(); }
    })
  }

  @Builder
  connectionToolbar() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Column() {
          MonitorSearchRow({
            palette: this.palette, keyword: this.searchKeyword, fullWidth: true,
            placeholderText: this.isEnglish() ? 'Search records' : '搜索连接记录',
            shortPlaceholder: this.isEnglish() ? 'Search' : '搜索',
            onKeywordChange: (val: string): void => { this.searchKeyword = val; }
          })
        }
        .layoutWeight(1)
        Button('?')
          .fontSize(TypeScale.BODY).fontWeight(FontWeight.Bold).height(42).width(42).padding(0)
          .borderRadius(21).responseRegion({ x: -1, y: -1, width: 44, height: 44 })
          .fontColor(this.palette.primaryText).backgroundColor(this.palette.card)
          .border({ width: 0.5, color: this.palette.cardBorder })
          .accessibilityText(this.isEnglish() ? 'Search help' : '搜索帮助')
          .clickEffect(LexiMotion.press(this.reduceMotion, 'icon'))
          .onClick((): void => { this.showSearchHelp(); })
        Button(this.paused ? (this.isEnglish() ? 'Resume' : '继续') : (this.isEnglish() ? 'Pause' : '暂停'))
          .fontSize(TypeScale.SUB).maxFontScale(1.35)
          .fontWeight(this.paused ? FontWeight.Bold : FontWeight.Medium)
          .accessibilitySelected(this.paused)
          .fontColor(this.paused ? this.palette.onPrimary : this.palette.onSurface)
          .height(42).constraintSize({ minWidth: 56 })
          .responseRegion({ x: 0, y: -1, width: '100%', height: 44 })
          .padding({ left: 14, right: 14 }).borderRadius(21)
          .backgroundColor(this.paused ? this.palette.primary : this.palette.card)
          .border({ width: this.paused ? 0 : 0.5, color: this.paused ? Color.Transparent : this.palette.cardBorder })
          .animation(LexiMotion.selection(this.reduceMotion))
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => { this.togglePaused(); })
      }
      .width('100%')
      .padding({ left: this.sidePad(), right: this.sidePad() })
      .alignItems(VerticalAlign.Center)

      List({ space: 8 }) {
        ListItem() {
          MonitorChoice({
            palette: this.palette, labelText: this.isEnglish() ? 'All' : '全部',
            picked: this.activeNetworkFilter === 'ALL' && this.activeStatus === 'all',
            onPick: (): void => { this.activeNetworkFilter = 'ALL'; this.activeStatus = 'all'; }
          })
        }
        ListItem() {
          MonitorChoice({
            palette: this.palette, labelText: 'TCP',
            picked: this.activeNetworkFilter === 'TCP', onPick: (): void => { this.activeNetworkFilter = 'TCP'; }
          })
        }
        ListItem() {
          MonitorChoice({
            palette: this.palette, labelText: 'UDP',
            picked: this.activeNetworkFilter === 'UDP', onPick: (): void => { this.activeNetworkFilter = 'UDP'; }
          })
        }
        if (this.historyMode) {
          ListItem() {
            MonitorChoice({
              palette: this.palette, labelText: this.isEnglish() ? 'Live' : '活跃',
              picked: this.activeStatus === 'active', onPick: (): void => { this.activeStatus = this.activeStatus === 'active' ? 'all' : 'active'; }
            })
          }
          ListItem() {
            MonitorChoice({
              palette: this.palette, labelText: this.isEnglish() ? 'Closed' : '已结束',
              picked: this.activeStatus === 'closed', onPick: (): void => { this.activeStatus = this.activeStatus === 'closed' ? 'all' : 'closed'; }
            })
          }
          if (!this.paused && this.closedCount > 0) {
            ListItem() {
              MonitorChoice({
                palette: this.palette, labelText: this.isEnglish() ? 'Clear closed' : '清除已结束',
                picked: false, onPick: (): void => { this.clearClosed(); }
              })
            }
          }
        }
      }
      .listDirection(Axis.Horizontal)
      .alignListItem(ListItemAlign.Center)
      .scrollBar(BarState.Off)
      .contentStartOffset(this.sidePad())
      .contentEndOffset(this.sidePad())
      .width('100%').height(44)

      List({ space: 8 }) {
        ListItem() {
          MonitorChoice({
            palette: this.palette, labelText: this.isEnglish() ? 'Traffic ranking' : '流量排行',
            picked: this.ranking, onPick: (): void => {
              this.selectedRank = '';
              this.ranking = !this.ranking;
            }
          })
        }
        if (this.ranking) {
          ListItem() {
            MonitorChoice({
              palette: this.palette, labelText: this.isEnglish() ? 'Host' : '目标',
              picked: this.rankBy === 'host', onPick: (): void => { this.rankBy = 'host'; }
            })
          }
          ListItem() {
            MonitorChoice({
              palette: this.palette, labelText: this.isEnglish() ? 'App' : '进程',
              picked: this.rankBy === 'process', onPick: (): void => { this.rankBy = 'process'; }
            })
          }
          ListItem() {
            MonitorChoice({
              palette: this.palette, labelText: this.isEnglish() ? 'Exit' : '出口',
              picked: this.rankBy === 'exit', onPick: (): void => { this.rankBy = 'exit'; }
            })
          }
          ListItem() {
            MonitorChoice({
              palette: this.palette, labelText: this.isEnglish() ? 'Rule' : '规则',
              picked: this.rankBy === 'rule', onPick: (): void => { this.rankBy = 'rule'; }
            })
          }
        } else {
          ListItem() {
            MonitorChoice({
              palette: this.palette, labelText: this.isEnglish() ? 'Default' : '默认',
              picked: this.sortOrder === 'default', onPick: (): void => { this.sortOrder = 'default'; }
            })
          }
          ListItem() {
            MonitorChoice({
              palette: this.palette, labelText: this.isEnglish() ? 'Speed ↓' : '速率 ↓',
              picked: this.sortOrder === 'speed', onPick: (): void => { this.sortOrder = 'speed'; }
            })
          }
          ListItem() {
            MonitorChoice({
              palette: this.palette, labelText: this.isEnglish() ? 'Download ↓' : '下载 ↓',
              picked: this.sortOrder === 'download', onPick: (): void => { this.sortOrder = 'download'; }
            })
          }
          ListItem() {
            MonitorChoice({
              palette: this.palette, labelText: this.isEnglish() ? 'Upload ↓' : '上传 ↓',
              picked: this.sortOrder === 'upload', onPick: (): void => { this.sortOrder = 'upload'; }
            })
          }
          ListItem() {
            MonitorChoice({
              palette: this.palette, labelText: this.isEnglish() ? 'Duration ↓' : '时长 ↓',
              picked: this.sortOrder === 'duration', onPick: (): void => { this.sortOrder = 'duration'; }
            })
          }
          ListItem() {
            MonitorChoice({
              palette: this.palette, labelText: this.isEnglish() ? 'Newest' : '最新',
              picked: this.sortOrder === 'newest', onPick: (): void => { this.sortOrder = 'newest'; }
            })
          }
        }
      }
      .listDirection(Axis.Horizontal)
      .alignListItem(ListItemAlign.Center)
      .scrollBar(BarState.Off)
      .contentStartOffset(this.sidePad())
      .contentEndOffset(this.sidePad())
      .width('100%').height(44)

      if (this.selectedRank && !this.ranking) {
        Row({ space: 6 }) {
          Text(this.selectedRank)
            .fontSize(TypeScale.SUB).fontColor(this.palette.primaryText)
            .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          MonitorChoice({
            palette: this.palette, labelText: this.isEnglish() ? 'Clear ×' : '清除 ×',
            picked: false, onPick: (): void => { this.selectedRank = ''; }
          })
        }
        .width('100%')
        .padding({ left: this.sidePad(), right: this.sidePad() })
      }

      Row({ space: 8 }) {
        Text((this.paused ? (this.isEnglish() ? 'Paused · ' : '已暂停 · ') : '') +
          this.matched.count + ' / ' + this.totalCount)
          .fontSize(TypeScale.CAPTION).fontColor(this.paused ? this.palette.warn : this.palette.onSurfaceVariant)
          .fontFeature('"tnum" on')
          .layoutWeight(1)
        Text('↓ ' + ThemeManager.formatBytes(this.matched.downloadBytes) +
          '   ↑ ' + ThemeManager.formatBytes(this.matched.uploadBytes))
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
          .fontFeature('"tnum" on')
      }
      .width('100%')
      .padding({ left: this.sidePad(), right: this.sidePad(), top: 2 })
    }
    .width('100%')
  }

  @Builder
  rankCard(group: ConnectionTotals) {
    Column({ space: 8 }) {
      Row({ space: 10 }) {
        Text(group.name)
          .layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium).fontColor(this.palette.onSurface)
        Text(ThemeManager.formatBytes(group.uploadBytes + group.downloadBytes))
          .fontSize(TypeScale.BODY).fontWeight(FontWeight.Bold).fontColor(this.palette.primaryText)
      }
      .width('100%')
      Progress({ value: group.uploadBytes + group.downloadBytes,
        total: Math.max(1, this.matched.uploadBytes + this.matched.downloadBytes), type: ProgressType.Linear })
        .color(this.palette.primary).backgroundColor(this.palette.block)
        .width('100%').height(5)
      Row({ space: 6 }) {
        Text('↓ ' + ThemeManager.formatBytes(group.downloadBytes) + '   ↑ ' + ThemeManager.formatBytes(group.uploadBytes))
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).layoutWeight(1)
        Text(group.count + (this.isEnglish() ? ' records  ›' : ' 条记录  ›'))
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.primaryText)
      }
      .width('100%')
    }
    .width('100%').padding(14).borderRadius(Radius.L).backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .clickEffect(LexiMotion.press(this.reduceMotion, 'row'))
    .onClick((): void => {
      this.selectedRank = group.name;
      this.ranking = false;
    })
  }

  @Builder
  pageBody() {
    List({ space: 10 }) {
      ListItem() { this.connectionToolbar() }
        .padding({ top: this.startOffset() })
      if (this.matched.count === 0) {
        ListItem() {
          MonitorEmptyView({
            palette: this.palette, glyph: this.totalCount > 0 ? $r('sys.symbol.magnifyingglass') :
              (this.historyMode ? $r('sys.symbol.arrow_left_arrow_right') : $r('sys.symbol.link')),
            labelText: this.totalCount > 0 ? (this.isEnglish() ? 'No matching records' : '没有符合条件的记录')
              : (this.historyMode ? (this.isEnglish() ? 'No requests' : '暂无请求记录')
                : (this.isEnglish() ? 'No connections' : '暂无实时连接')),
            caption: this.totalCount > 0 ? (this.isEnglish() ? 'Try another keyword or filter.' : '换个关键词或调整筛选条件。')
              : (this.isEnglish() ? 'Traffic through the VPN will appear here.' : '通过 VPN 的网络活动会显示在这里。')
          })
        }
        .padding({ left: this.sidePad(), right: this.sidePad() })
      } else if (this.ranking) {
        ListItem() {
          Text(this.isEnglish() ? 'Combined traffic of matching rows · Tap a group to filter'
            : '按当前筛选结果的上下行总量排名，点按分组查看明细')
            .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
        }
        .padding({ left: this.sidePad(), right: this.sidePad() })
        LazyForEach(this.ranks, (group: ConnectionTotals) => {
          ListItem() { this.rankCard(group) }
            .padding({ left: this.sidePad(), right: this.sidePad() })
        }, (group: ConnectionTotals): string =>
          group.name + '_' + group.count + '_' + group.downloadBytes + '_' + group.uploadBytes)
      } else {
        LazyForEach(this.connectionsSource, (item: ConnectionRowModel) => {
          ListItem() {
            ConnectionCard({
              row: item, palette: this.palette, english: this.isEnglish(),
              historyMode: this.historyMode, paused: this.paused
            })
          }
          .padding({ left: this.sidePad(), right: this.sidePad() })
        }, (item: ConnectionRowModel): string => item.record.id)
      }
    }
    .cachedCount(6)
    .scrollBar(this.embeddedWorkspace ? BarState.Auto : BarState.Off)
    .width('100%')
    .height('100%')
    .constraintSize({ maxWidth: this.embeddedWorkspace ? '100%' : ResponsiveLayout.contentMaxWidth(this.windowWidthVp) })
    .contentEndOffset(ResponsiveLayout.secondaryBottomPadding(this.bottomInset))
  }

  build() {
    if (this.embeddedWorkspace) {
      this.pageBody()
    } else {
      ImmersiveNavDestination({
        palette: this.palette,
        immersiveEnabled: this.liquidGlassEnabled,
        scrollUnderTitle: true,
        revisionTick: this.revisionTick,
        header: (): void => { this.pageHeader(); },
        bodyContent: (): void => { this.pageBody(); },
        onBackRequest: (): boolean => { this.onBack(); return true; }
      })
    }
  }
}

@Component
export struct RequestsMonitorPage {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop revisionTick: number = 0;
  @Prop showBackButton: boolean = true;
  @Prop embeddedWorkspace: boolean = false;
  onBack: () => void = (): void => {};

  build() {
    LiveConnectionsPage({
      palette: this.palette, revisionTick: this.revisionTick, historyMode: true,
      showBackButton: this.showBackButton, embeddedWorkspace: this.embeddedWorkspace, onBack: this.onBack
    })
  }
}

@Component
export struct DnsQueriesMonitorPage {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop @Watch('refreshDns') revisionTick: number = 0;
  @Prop showBackButton: boolean = true;
  @Prop embeddedWorkspace: boolean = false;
  @StorageProp('lexiTopInset') titleTopInset: number = 0;
  @StorageProp('lexiTitleButtonWidth') titleButtonWidth: number = 0;
  @StorageProp('lexiDecorIntegrated') decorIntegrated: boolean = false;
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  onBack: () => void = (): void => {};

  private sidePad(): number {
    return this.embeddedWorkspace ? 0 : ResponsiveLayout.horizontalPadding(this.windowWidthVp);
  }

  private startOffset(): number {
    if (this.embeddedWorkspace) { return 4; }
    return PAGE_DECOR_HEIGHT + WorkspaceLayout.effectiveTopInset(
      this.titleTopInset, this.decorIntegrated, this.titleButtonWidth, deviceInfo.deviceType
    ) + 4;
  }

  @State @Watch('refreshDns') searchKeyword: string = '';
  @State @Watch('refreshDns') historyFilter: DnsFilter = 'all';
  @State probeDomainInput: string = 'github.com';
  @State probeRecordType: DnsQuerySelection = 'A';
  @State isQueryingDns: boolean = false;
  @State probeFeedback: string = '';
  @State totalRecords: number = 0;
  @State visibleRecords: number = 0;
  private store: AppStateStore = AppStateStore.getInstance();
  private entries: LexiLazyDataSource<DnsQueryRecordItem> = new LexiLazyDataSource<DnsQueryRecordItem>();
  private listScroll: Scroller = new Scroller();

  aboutToAppear(): void {
    this.refreshDns();
  }

  private english(): boolean { return this.store.localeLang === 'en_US'; }

  private refreshDns(): void {
    const all: DnsQueryRecordItem[] = this.store.dnsQueries;
    const matches: DnsQueryRecordItem[] = DnsDiagnostics.visible(all, this.searchKeyword, this.historyFilter);
    this.totalRecords = all.length;
    this.visibleRecords = matches.length;
    this.entries.replaceAll(matches, 'dns:' + matches.map((item: DnsQueryRecordItem): string => item.id).join(','));
  }

  private async runDnsProbe(): Promise<void> {
    if (this.isQueryingDns) { return; }
    this.isQueryingDns = true;
    this.probeFeedback = '';
    try {
      await this.store.runDnsBatchAsync(this.probeDomainInput, this.activeRecordType(), this.systemDns());
      this.searchKeyword = '';
      this.historyFilter = 'all';
      this.refreshDns();
      this.listScroll.scrollToIndex(0);
    } catch (err) {
      this.probeFeedback = err instanceof Error ? err.message :
        (this.english() ? 'Query failed.' : '查询失败。');
    } finally {
      this.isQueryingDns = false;
    }
  }

  private systemDns(): boolean {
    return this.revisionTick >= 0 && this.store.canQuerySystemDns();
  }

  private activeRecordType(): DnsQuerySelection {
    if (this.systemDns() && (this.probeRecordType === 'HTTPS' || this.probeRecordType === 'CNAME')) { return 'A'; }
    return this.probeRecordType;
  }

  private reuseDnsQuery(record: DnsQueryRecordItem, run: boolean): void {
    if (this.isQueryingDns) { return; }
    this.probeDomainInput = record.domain;
    this.probeRecordType = record.qtype;
    this.listScroll.scrollToIndex(0);
    this.probeFeedback = '';
    if (!this.store.canRepeatDns(record)) {
      this.probeFeedback = this.english() ? 'The resolver or connection changed. Check the type and tap Query to continue.' :
        '解析服务或连接已变更，请检查记录类型后手动查询。';
      return;
    }
    if (run) { this.runDnsProbe(); }
  }

  @Builder
  dnsTypeChip(typeKey: DnsQuerySelection) {
    Button(typeKey)
      .fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium)
      .fontColor(this.activeRecordType() === typeKey ? this.palette.onPrimary : this.palette.onSurface)
      .padding({ left: 12, right: 12 }).height(44).constraintSize({ minWidth: 44 })
      .accessibilitySelected(this.activeRecordType() === typeKey)
      .backgroundColor(this.activeRecordType() === typeKey ? this.palette.primary : this.palette.block)
      .borderRadius(Radius.M)
      .animation(LexiMotion.selection(this.reduceMotion))
      .clickEffect(LexiMotion.press(this.reduceMotion))
      .onClick((): void => { this.probeRecordType = typeKey; this.probeFeedback = ''; })
  }

  @Builder
  historyChoice(filter: DnsFilter, title: string) {
    MonitorChoice({
      palette: this.palette, labelText: title, picked: this.historyFilter === filter,
      onPick: (): void => {
        if (filter === 'all') { this.searchKeyword = ''; }
        this.historyFilter = filter;
      }
    })
  }

  @Builder
  quickDomainChip(domain: string) {
    Button(domain)
      .height(44).fontSize(TypeScale.SUB)
      .fontColor(this.palette.onSurfaceVariant)
      .padding({ left: 8, right: 8, top: 4, bottom: 4 })
      .backgroundColor(this.palette.block)
      .borderRadius(Radius.S)
      .clickEffect(LexiMotion.press(this.reduceMotion))
      .onClick((): void => {
        this.probeDomainInput = domain;
      })
  }

  @Builder
  headerActions() {
    DetailBarButton({
      palette: this.palette, immersive: this.liquidGlassEnabled, glyph: $r('sys.symbol.trash'),
      labelText: this.store.localeLang === 'en_US' ? 'Clear DNS records' : '清理 DNS 记录',
      onPress: (): void => { DnsActions.clear(this.getUIContext(), this.palette); }
    })
  }

  @Builder
  pageHeader() {
    DetailTitleBar({
      palette: this.palette, immersive: this.liquidGlassEnabled,
      english: this.store.localeLang === 'en_US', showBack: this.showBackButton,
      titleText: I18n.t('dnsQueries', this.store.localeLang),
      onBack: (): void => { this.onBack(); },
      actions: (): void => { this.headerActions(); }
    })
  }

  @Builder
  queryPanel() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text(this.systemDns()
          ? (this.store.localeLang === 'en_US' ? 'System DNS lookup' : '系统 DNS 查询')
          : (this.store.localeLang === 'en_US' ? 'Core DNS lookup' : '内核 DNS 查询'))
          .fontSize(TypeScale.BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.onSurface)
          .layoutWeight(1)
        Text(this.systemDns() ? 'A / AAAA' : this.store.dnsEnhancedMode)
          .fontSize(TypeScale.CAPTION)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.primaryText)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .backgroundColor(this.palette.primarySoft)
          .borderRadius(Radius.S)
      }
      .width('100%')
      .padding({ left: 16, right: 16 })

      Row({ space: 8 }) {
        TextInput({
          placeholder: this.store.localeLang === 'en_US' ? 'Domain name' : '输入域名',
          text: this.probeDomainInput
        })
          .id('dns-domain').accessibilityText(this.english() ? 'Domain name' : '输入域名')
          .layoutWeight(1)
          .height(46)
          .fontSize(TypeScale.BODY)
          .fontColor(this.palette.onSurface)
          .placeholderColor(this.palette.onSurfaceVariant)
          .backgroundColor(this.palette.block)
          .borderRadius(Radius.M)
          .cancelButton({ style: CancelButtonStyle.INPUT })
          .onChange((val: string): void => {
            this.probeFeedback = '';
            this.probeDomainInput = val;
          })
          .onSubmit((): void => {
            this.runDnsProbe();
          })

        Button(this.isQueryingDns
          ? (this.store.localeLang === 'en_US' ? 'Querying…' : '查询中…')
          : (this.store.localeLang === 'en_US' ? 'Query' : '查询'))
          .height(46)
          .fontSize(TypeScale.BODY)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.onPrimary)
          .backgroundColor(this.palette.primary)
          .borderRadius(Radius.M)
          .enabled(!this.isQueryingDns && this.probeDomainInput.trim().length > 0)
          .clickEffect(LexiMotion.press(this.reduceMotion || this.isQueryingDns))
          .onClick((): void => {
            this.runDnsProbe();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16 })

      List({ space: 6 }) {
        ListItem() { this.dnsTypeChip('A') }
        ListItem() { this.dnsTypeChip('AAAA') }
        ListItem() { this.dnsTypeChip('A+AAAA') }
        if (!this.systemDns()) {
          ListItem() { this.dnsTypeChip('HTTPS') }
          ListItem() { this.dnsTypeChip('CNAME') }
        }
      }
      .listDirection(Axis.Horizontal).alignListItem(ListItemAlign.Center).scrollBar(BarState.Off)
      .contentStartOffset(16).contentEndOffset(16).width('100%').height(46)

      List({ space: 6 }) {
        ListItem() { this.quickDomainChip('github.com') }
        ListItem() { this.quickDomainChip('cloudflare.com') }
        ListItem() { this.quickDomainChip('baidu.com') }
      }
      .listDirection(Axis.Horizontal).alignListItem(ListItemAlign.Center).scrollBar(BarState.Off)
      .contentStartOffset(16).contentEndOffset(16).width('100%').height(46)

      if (this.probeFeedback.length > 0) {
        Text(this.probeFeedback)
          .fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.error)
          .width('100%')
          .padding({ left: 16, right: 16 })
      }
    }
    .width('100%')
    .constraintSize({ maxWidth: this.embeddedWorkspace ? '100%' : ResponsiveLayout.contentMaxWidth(this.windowWidthVp) })
    .padding({ top: 16, bottom: 16 })
    .backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(ResponsiveLayout.cardRadius(this.windowWidthVp))
    .clip(true)
    .enabled(!this.isQueryingDns)
  }

  @Builder
  dnsToolbar() {
    Column({ space: 10 }) {
      Column() {
        MonitorSearchRow({
          palette: this.palette, keyword: this.searchKeyword, fullWidth: true,
          placeholderText: this.english() ? 'Search DNS history' : '搜索 DNS 记录',
          onKeywordChange: (val: string): void => { this.searchKeyword = val; }
        })
      }
      .width('100%')
      .padding({ left: this.sidePad(), right: this.sidePad() })
      List({ space: 8 }) {
        ListItem() { this.historyChoice('all', this.english() ? 'All' : '全部') }
        ListItem() { this.historyChoice('issue', this.english() ? 'Empty / issues' : '无结果或异常') }
        ListItem() { this.historyChoice('changed', this.english() ? 'Changed' : '有变化') }
        ListItem() { this.historyChoice('A', 'A') }
        ListItem() { this.historyChoice('AAAA', 'AAAA') }
        ListItem() { this.historyChoice('CNAME', 'CNAME') }
        ListItem() { this.historyChoice('HTTPS', 'HTTPS') }
        ListItem() { this.historyChoice('system', this.english() ? 'System' : '系统') }
        ListItem() { this.historyChoice('core', 'mihomo') }
      }
      .listDirection(Axis.Horizontal).alignListItem(ListItemAlign.Center).scrollBar(BarState.Off)
      .contentStartOffset(this.sidePad()).contentEndOffset(this.sidePad())
      .width('100%').height(44)
      Row({ space: 8 }) {
        Text(this.english() ? 'Manual queries · latest 100 in memory' : '手动查询 · 仅在内存保留最近 100 条')
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant).layoutWeight(1)
        Text(this.visibleRecords + ' / ' + this.totalRecords).fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.onSurfaceVariant).fontFeature('"tnum" on')
      }
      .width('100%')
      .padding({ left: this.sidePad(), right: this.sidePad() })
    }
    .width('100%')
  }

  @Builder
  pageBody() {
    List({ space: 10, scroller: this.listScroll }) {
      ListItem() { this.queryPanel() }
        .padding({ top: this.startOffset(), left: this.sidePad(), right: this.sidePad() })
      ListItem() { this.dnsToolbar() }
      if (!this.visibleRecords) {
        ListItem() {
          MonitorEmptyView({
            palette: this.palette, glyph: $r('sys.symbol.globe_badge_heart'),
            labelText: this.totalRecords === 0 ? (this.english() ? 'No DNS queries yet' : '暂无 DNS 查询记录') :
              (this.english() ? 'No matching queries' : '没有符合条件的查询'),
            caption: this.totalRecords === 0 ? (this.english() ? 'Results appear here after a lookup.' : '查询结果会显示在这里。') :
              (this.english() ? 'Try another domain or filter.' : '换个域名或调整筛选条件。')
          })
        }
        .padding({ left: this.sidePad(), right: this.sidePad() })
      }
      LazyForEach(this.entries, (q: DnsQueryRecordItem) => {
        ListItem() {
          DnsQueryCard({
            palette: this.palette, english: this.english(), record: q, busy: this.isQueryingDns,
            onReuse: (run: boolean): void => { this.reuseDnsQuery(q, run); },
            onRemove: (): void => { this.store.removeDnsRecord(q.id); this.refreshDns(); }
          })
        }
        .padding({ left: this.sidePad(), right: this.sidePad() })
      }, (q: DnsQueryRecordItem): string => q.id)
    }
    .cachedCount(4)
    .scrollBar(this.embeddedWorkspace ? BarState.Auto : BarState.Off)
    .width('100%').height('100%')
    .constraintSize({ maxWidth: this.embeddedWorkspace ? '100%' : ResponsiveLayout.contentMaxWidth(this.windowWidthVp) })
    .contentEndOffset(ResponsiveLayout.secondaryBottomPadding(this.bottomInset))
  }

  build() {
    if (this.embeddedWorkspace) {
      this.pageBody()
    } else {
      ImmersiveNavDestination({
        palette: this.palette,
        immersiveEnabled: this.liquidGlassEnabled,
        scrollUnderTitle: true,
        revisionTick: this.revisionTick,
        header: (): void => { this.pageHeader(); },
        bodyContent: (): void => { this.pageBody(); },
        onBackRequest: (): boolean => { this.onBack(); return true; }
      })
    }
  }
}

@Component
export struct ExternalResourcesPage {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop revisionTick: number = 0;
  @Prop showBackButton: boolean = true;
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  onBack: () => void = (): void => {};

  @State isRefreshingResources: boolean = false;
  private store: AppStateStore = AppStateStore.getInstance();

  aboutToAppear(): void {
    this.refreshResources();
  }

  private async refreshResources(): Promise<void> {
    if (this.isRefreshingResources) {
      return;
    }
    this.isRefreshingResources = true;
    try {
      await this.store.refreshExternalResourcesAsync();
    } finally {
      this.isRefreshingResources = false;
    }
  }

  @Builder
  headerActions() {
    DetailBarButton({
      palette: this.palette, immersive: this.liquidGlassEnabled, busy: this.isRefreshingResources,
      labelText: this.store.localeLang === 'en_US' ? 'Refresh resources' : '刷新资源',
      onPress: (): void => { this.refreshResources(); }
    })
  }

  @Builder
  pageHeader() {
    DetailTitleBar({
      palette: this.palette, immersive: this.liquidGlassEnabled,
      english: this.store.localeLang === 'en_US', showBack: this.showBackButton,
      titleText: I18n.t('resources', this.store.localeLang),
      onBack: (): void => { this.onBack(); },
      actions: (): void => { this.headerActions(); }
    })
  }

  @Builder
  pageBody() {
    ResourceBrowser({
      palette: this.palette, english: this.store.localeLang === 'en_US',
      refreshing: this.isRefreshingResources
    })
  }

  build() {
    ImmersiveNavDestination({
      palette: this.palette,
      immersiveEnabled: this.liquidGlassEnabled,
      scrollUnderTitle: true,
      revisionTick: this.revisionTick,
      header: (): void => { this.pageHeader(); },
      bodyContent: (): void => { this.pageBody(); },
      onBackRequest: (): boolean => { this.onBack(); return true; }
    })
  }
}

@Component
export struct LogsMonitorPage {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop @Watch('refreshLogsSource') revisionTick: number = 0;
  @Prop showBackButton: boolean = true;
  @Prop embeddedWorkspace: boolean = false;
  @StorageProp('lexiTopInset') titleTopInset: number = 0;
  @StorageProp('lexiTitleButtonWidth') titleButtonWidth: number = 0;
  @StorageProp('lexiDecorIntegrated') decorIntegrated: boolean = false;
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  onBack: () => void = (): void => {};

  private sidePad(): number {
    return this.embeddedWorkspace ? 0 : ResponsiveLayout.horizontalPadding(this.windowWidthVp);
  }

  private startOffset(): number {
    if (this.embeddedWorkspace) { return 4; }
    return PAGE_DECOR_HEIGHT + WorkspaceLayout.effectiveTopInset(
      this.titleTopInset, this.decorIntegrated, this.titleButtonWidth, deviceInfo.deviceType
    ) + 4;
  }

  @State @Watch('refreshLogsSource') searchKeyword: string = '';
  @State @Watch('refreshLogsSource') selectedLogLevel: LogLevelFilter = 'all';
  @State @Watch('refreshLogsSource') channel: LogSourceFilter = 'app';
  @State @Watch('refreshLogsSource') minutes: number = 0;
  @State @Watch('refreshLogsSource') collapse: boolean = false;
  @State paused: boolean = false;
  @State pending: number = 0;
  @State loading: boolean = false;
  @State showExportPanel: boolean = false;
  @State logsCount: number = 0;
  @State rowCount: number = 0;
  @State appCount: number = 0;
  @State uiCount: number = 0;
  @State vpnCount: number = 0;
  @State readTime: string = '';
  private logsSource: LexiLazyDataSource<LogGroup> = new LexiLazyDataSource<LogGroup>();
  private timeline: LogTimeline = new LogTimeline();
  private visibleLogs: LogEntry[] = [];
  private store: AppStateStore = AppStateStore.getInstance();
  private generation: number = 0;
  private snapshotId: number = 0;
  private filteredText: string = '';
  private fullText: string = '';
  private selectedExport: boolean = false;
  private exportRequest: number = 0;
  private preparingExport: boolean = false;
  private logScroll: Scroller = new Scroller();

  aboutToAppear(): void {
    this.refreshLogsSource();
    this.readJournals();
  }

  aboutToDisappear(): void {
    this.generation++;
    this.loading = false;
    this.exportRequest++;
    this.preparingExport = false;
  }

  private english(): boolean { return this.store.localeLang === 'en_US'; }

  private async readJournals(): Promise<void> {
    if (this.loading || this.paused) { return; }
    const request: number = ++this.generation;
    this.loading = true;
    try {
      const lines: string[][] = await Promise.all([
        RuntimeDiagnostics.readJournalAsync('ui'), RuntimeDiagnostics.readJournalAsync('vpn')
      ]);
      if (request !== this.generation || this.paused) { return; }
      this.timeline.setJournals(lines[0], lines[1]);
      this.snapshotId++;
      this.readTime = new Date().toTimeString().slice(0, 8);
      this.refreshLogsSource();
    } finally {
      if (request === this.generation) { this.loading = false; }
    }
  }

  private refreshLogsSource(): void {
    this.timeline.syncApp(this.store.coreLogs);
    this.pending = this.timeline.pending();
    const all: LogEntry[] = this.timeline.records();
    this.appCount = all.filter((item: LogEntry): boolean => item.channel === 'app').length;
    this.uiCount = all.filter((item: LogEntry): boolean => item.channel === 'ui').length;
    this.vpnCount = all.length - this.appCount - this.uiCount;
    this.visibleLogs = LogMonitor.visible(all, {
      source: this.channel, level: this.selectedLogLevel, search: this.searchKeyword,
      minutes: this.minutes, now: this.timeline.now()
    });
    this.logsCount = this.visibleLogs.length;
    const groups: LogGroup[] = LogMonitor.group(this.visibleLogs, this.collapse);
    this.rowCount = groups.length;
    const sig: string = this.snapshotId + '|' + groups.map((g: LogGroup): string =>
      g.newest.id + '_' + g.oldest.id + '_' + g.count).join(',');
    this.logsSource.replaceAll(groups, sig);
  }

  private togglePause(): void {
    if (this.paused) {
      this.timeline.resume();
      this.paused = false;
      this.readJournals();
      this.logScroll.scrollEdge(Edge.Top);
    } else {
      this.timeline.syncApp(this.store.coreLogs);
      this.timeline.pause();
      this.paused = true;
    }
    this.refreshLogsSource();
  }

  private async openExport(): Promise<void> {
    if (this.preparingExport || this.showExportPanel) { return; }
    const request: number = ++this.exportRequest;
    this.preparingExport = true;
    this.filteredText = LogMonitor.exportText(this.visibleLogs);
    this.selectedExport = this.paused || this.channel !== 'app' || this.selectedLogLevel !== 'all' ||
      this.minutes > 0 || this.searchKeyword.trim().length > 0;
    try {
      const text: string = await this.store.buildDiagnosticReportAsync();
      if (request !== this.exportRequest) { return; }
      this.fullText = text;
      this.showExportPanel = true;
    } catch (_error) {
      if (request === this.exportRequest) {
        try {
          this.getUIContext().getPromptAction().showToast({
            message: this.english() ? 'Could not prepare the report' : '无法生成诊断报告'
          });
        } catch (_unavailable) {}
      }
    } finally {
      if (request === this.exportRequest) { this.preparingExport = false; }
    }
  }

  private confirmClear(): void {
    this.getUIContext().showAlertDialog(PresentationStyle.choice(this.palette, 'destructive', {
      title: this.english() ? 'Clear app logs?' : '清空应用日志？',
      message: this.english() ? 'Clears the in-memory app events. UI and VPN process journals are kept.' :
        '清空内存中的应用事件，保留界面和 VPN 进程日志。',
      primaryButton: { value: this.english() ? 'Cancel' : '取消', action: (): void => {} },
      secondaryButton: { value: this.english() ? 'Clear' : '确认清空', action: (): void => {
        this.timeline.resume();
        this.paused = false;
        this.store.clearAppLogs();
        this.refreshLogsSource();
      } }
    }));
  }

  @Builder
  exportPanel() {
    LogExportSheet({
      palette: this.palette, english: this.english(), filteredText: this.filteredText, fullText: this.fullText,
      initialFiltered: this.selectedExport, onClose: (): void => { this.showExportPanel = false; }
    })
  }

  @Builder
  headerActions() {
    DetailBarButton({
      palette: this.palette, immersive: this.liquidGlassEnabled, glyph: $r('sys.symbol.doc_plaintext'),
      labelText: this.english() ? 'Export diagnostics' : '导出诊断', active: this.showExportPanel,
      caption: this.english() ? 'Export' : '导出',
      onPress: (): void => { this.openExport(); }
    })
  }

  @Builder
  pageHeader() {
    DetailTitleBar({
      palette: this.palette, immersive: this.liquidGlassEnabled,
      english: this.store.localeLang === 'en_US', showBack: this.showBackButton,
      titleText: I18n.t('logs', this.store.localeLang),
      onBack: (): void => { this.onBack(); },
      actions: (): void => { this.headerActions(); }
    })
  }

  @Builder
  logLevelChip(level: LogLevelFilter) {
    MonitorChoice({
      palette: this.palette, picked: this.selectedLogLevel === level,
      labelText: level === 'all' ? (this.english() ? 'All levels' : '全部级别') :
        (level === 'event' && !this.english() ? '事件' : level.toUpperCase()),
      onPick: (): void => { this.selectedLogLevel = level; }
    })
  }

  private channelLabel(kind: LogSourceFilter): string {
    if (kind === 'app') { return (this.english() ? 'App ' : '应用 ') + this.appCount; }
    if (kind === 'ui') { return (this.english() ? 'UI ' : '界面 ') + this.uiCount; }
    if (kind === 'vpn') { return 'VPN ' + this.vpnCount; }
    return (this.english() ? 'All ' : '合并 ') + (this.appCount + this.uiCount + this.vpnCount);
  }

  @Builder
  sourceChip(kind: LogSourceFilter) {
    MonitorChoice({
      palette: this.palette, labelText: this.channelLabel(kind), picked: this.channel === kind,
      onPick: (): void => { this.selectedLogLevel = 'all'; this.channel = kind; }
    })
  }

  @Builder
  timeChip(minutes: number) {
    MonitorChoice({
      palette: this.palette, labelText: minutes === 5 ? (this.english() ? '5 min' : '近 5 分钟') :
        (this.english() ? '1 hour' : '近 1 小时'), picked: this.minutes === minutes,
      onPick: (): void => { this.minutes = this.minutes === minutes ? 0 : minutes; }
    })
  }

  @Builder
  logToolbar() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Column() {
          MonitorSearchRow({
            palette: this.palette, keyword: this.searchKeyword, fullWidth: true,
            placeholderText: this.english() ? 'Search logs' : '搜索日志',
            onKeywordChange: (value: string): void => { this.searchKeyword = value; }
          })
        }.layoutWeight(1)
        Button(this.paused ? (this.english() ? 'Resume' : '继续') : (this.english() ? 'Pause' : '暂停'))
          .fontSize(TypeScale.SUB).height(42).borderRadius(21).padding({ left: 14, right: 14 })
          .responseRegion({ x: 0, y: -1, width: '100%', height: 44 })
          .fontColor(this.paused ? this.palette.onPrimary : this.palette.primaryText)
          .backgroundColor(this.paused ? this.palette.primary : this.palette.primarySoft)
          .animation(LexiMotion.selection(this.reduceMotion))
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .onClick((): void => { this.togglePause(); })
        if (this.embeddedWorkspace) {
          Button(this.english() ? 'Export' : '导出诊断')
            .accessibilityText(this.english() ? 'Export diagnostics' : '导出诊断')
            .height(42).borderRadius(21).fontSize(TypeScale.SUB).fontColor(this.palette.primaryText)
            .responseRegion({ x: 0, y: -1, width: '100%', height: 44 })
            .backgroundColor(this.palette.primarySoft)
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => { this.openExport(); })
        }
      }
      .width('100%')
      .padding({ left: this.sidePad(), right: this.sidePad() })
      .alignItems(VerticalAlign.Center)
      List({ space: 8 }) {
        ListItem() { this.sourceChip('app') }
        ListItem() { this.sourceChip('ui') }
        ListItem() { this.sourceChip('vpn') }
        ListItem() { this.sourceChip('all') }
      }
      .listDirection(Axis.Horizontal).alignListItem(ListItemAlign.Center).scrollBar(BarState.Off)
      .contentStartOffset(this.sidePad()).contentEndOffset(this.sidePad())
      .width('100%').height(44)
      if (this.channel === 'app' || this.channel === 'all') {
        List({ space: 8 }) {
          ListItem() { this.logLevelChip('all') }
          ListItem() { this.logLevelChip('error') }
          ListItem() { this.logLevelChip('warning') }
          ListItem() { this.logLevelChip('info') }
          ListItem() { this.logLevelChip('debug') }
          if (this.channel === 'all') {
            ListItem() { this.logLevelChip('event') }
          }
        }
        .listDirection(Axis.Horizontal).alignListItem(ListItemAlign.Center).scrollBar(BarState.Off)
        .contentStartOffset(this.sidePad()).contentEndOffset(this.sidePad())
        .width('100%').height(44)
      }
      List({ space: 8 }) {
        ListItem() {
          MonitorChoice({
            palette: this.palette, labelText: this.english() ? 'Fold repeats' : '折叠重复', picked: this.collapse,
            onPick: (): void => { this.collapse = !this.collapse; }
          })
        }
        ListItem() { this.timeChip(5) }
        ListItem() { this.timeChip(60) }
        if (this.channel === 'app' && this.appCount > 0) {
          ListItem() {
            Button(this.english() ? 'Clear app logs' : '清空应用日志')
              .height(38).borderRadius(19).fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
              .responseRegion({ x: 0, y: -3, width: '100%', height: 44 })
              .padding({ left: 14, right: 14 })
              .fontColor(this.palette.error).backgroundColor(this.palette.errorContainer)
              .clickEffect(LexiMotion.press(this.reduceMotion))
              .onClick((): void => { this.confirmClear(); })
          }
        }
      }
      .listDirection(Axis.Horizontal).alignListItem(ListItemAlign.Center).scrollBar(BarState.Off)
      .contentStartOffset(this.sidePad()).contentEndOffset(this.sidePad())
      .width('100%').height(44)
      Row({ space: 8 }) {
        Text((this.paused ? (this.english() ? 'Paused' : '已暂停') + (this.pending ?
          ' · +' + this.pending + (this.pending === 100 ? '+' : '') : '') + '  ' : '') +
          this.logsCount + (this.english() ? ' entries' : ' 条记录') +
          (this.collapse && this.rowCount < this.logsCount ? ' · ' + this.rowCount + (this.english() ? ' groups' : ' 组') : ''))
          .fontSize(TypeScale.CAPTION).fontColor(this.paused ? this.palette.primaryText : this.palette.onSurfaceVariant)
          .fontFeature('"tnum" on')
          .layoutWeight(1)
        if (this.channel !== 'app') {
          Text(this.readTime).fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
            .fontFeature('"tnum" on')
        }
        Button(this.loading ? '…' : (this.english() ? 'Refresh' : '刷新'))
          .height(36).borderRadius(18).padding({ left: 12, right: 12 }).fontSize(TypeScale.CAPTION)
          .responseRegion({ x: 0, y: -4, width: '100%', height: 44 })
          .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
          .enabled(!this.paused && !this.loading)
          .clickEffect(LexiMotion.press(this.reduceMotion || this.paused || this.loading))
          .onClick((): void => { this.readJournals(); })
      }
      .width('100%')
      .padding({ left: this.sidePad(), right: this.sidePad() })
    }
    .width('100%')
  }

  @Builder
  pageBody() {
    List({ space: 10, scroller: this.logScroll }) {
      ListItem() { this.logToolbar() }
        .padding({ top: this.startOffset() })
      if (this.logsCount === 0) {
        ListItem() {
          MonitorEmptyView({
            palette: this.palette, glyph: $r('sys.symbol.doc_plaintext'),
            labelText: this.english() ? 'No matching entries' : '暂无符合条件的日志',
            caption: this.english() ? 'Try a different source or time range.' : '试试其他日志来源或时间范围。'
          })
        }
        .padding({ left: this.sidePad(), right: this.sidePad() })
      }
      LazyForEach(this.logsSource, (group: LogGroup) => {
        ListItem() {
          LogEntryCard({ palette: this.palette, english: this.english(), group: group })
        }
        .padding({ left: this.sidePad(), right: this.sidePad() })
      }, (group: LogGroup): string => group.newest.id + '_' + group.oldest.id + '_' + group.count +
        (group.newest.channel === 'app' ? '' : '_' + this.snapshotId))
    }
    .cachedCount(7)
    .scrollBar(this.embeddedWorkspace ? BarState.Auto : BarState.Off)
    .width('100%').height('100%')
    .constraintSize({ maxWidth: this.embeddedWorkspace ? '100%' : ResponsiveLayout.contentMaxWidth(this.windowWidthVp) })
    .contentEndOffset(ResponsiveLayout.secondaryBottomPadding(this.bottomInset))
    .bindSheet($$this.showExportPanel, this.exportPanel, PresentationStyle.windowSheet(this.getUIContext(), this.palette, this.windowWidthVp))
  }

  build() {
    if (this.embeddedWorkspace) {
      this.pageBody()
    } else {
      ImmersiveNavDestination({
        palette: this.palette,
        immersiveEnabled: this.liquidGlassEnabled,
        scrollUnderTitle: true,
        revisionTick: this.revisionTick,
        header: (): void => { this.pageHeader(); },
        bodyContent: (): void => { this.pageBody(); },
        onBackRequest: (): boolean => { this.onBack(); return true; }
      })
    }
  }
}

@Component
export struct RulesMonitorPage {
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop @Watch('reloadRules') revisionTick: number = 0;
  @Prop showBackButton: boolean = true;
  @Prop embeddedWorkspace: boolean = false;
  @StorageProp('lexiTopInset') titleTopInset: number = 0;
  @StorageProp('lexiTitleButtonWidth') titleButtonWidth: number = 0;
  @StorageProp('lexiDecorIntegrated') decorIntegrated: boolean = false;
  @StorageProp('lexiBottomInset') bottomInset: number = 0;
  @StorageProp('lexiWindowWidthVp') windowWidthVp: number = 390;
  @StorageProp('lexiLiquidGlass') liquidGlassEnabled: boolean = AppStateStore.getInstance().liquidGlass;
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  onBack: () => void = (): void => {};

  private sidePad(): number {
    return this.embeddedWorkspace ? 0 : ResponsiveLayout.horizontalPadding(this.windowWidthVp);
  }

  private startOffset(): number {
    if (this.embeddedWorkspace) { return 4; }
    return PAGE_DECOR_HEIGHT + WorkspaceLayout.effectiveTopInset(
      this.titleTopInset, this.decorIntegrated, this.titleButtonWidth, deviceInfo.deviceType
    ) + 4;
  }

  @State @Watch('refreshRulesSource') searchKeyword: string = '';
  @State @Watch('refreshRulesSource') ruleFilter: RuleFilter = 'all';
  @State @Watch('refreshRulesSource') orderByHits: boolean = false;
  @StorageProp('lexiFontScale') fontScale: number = 1;
  @State @Watch('clearMatch') testDomainInput: string = 'example.com';
  @State @Watch('clearMatch') testNetwork: RuleNetwork = '';
  @State @Watch('clearMatch') testSource: string = '';
  @State @Watch('clearMatch') testResolvedIp: string = '';
  @State @Watch('clearMatch') testProcess: string = '';
  @State advanced: boolean = false;
  @State matchResult: LexiRuleMatchResult | null = null;
  @State isRefreshingRules: boolean = false;
  @State rulesCount: number = 0;
  @State totalRules: number = 0;
  @State hasLiveRules: boolean = false;
  private allRules: LexiRuleEntry[] = [];
  private rulesSource: LexiLazyDataSource<LexiRuleEntry> = new LexiLazyDataSource<LexiRuleEntry>();
  private store: AppStateStore = AppStateStore.getInstance();

  aboutToAppear(): void {
    this.reloadRules();
    if (this.store.isRunning) { this.refreshRules(); }
  }

  private english(): boolean {
    return this.store.localeLang === 'en_US';
  }

  private clearMatch(): void {
    this.matchResult = null;
  }

  private reloadRules(): void {
    this.allRules = this.store.getEffectiveRules();
    this.totalRules = this.allRules.length;
    this.hasLiveRules = this.allRules.length > 0 && this.allRules[0].source === 'live';
    if (!this.hasLiveRules && this.ruleFilter !== 'override') {
      this.ruleFilter = 'all';
    }
    if (!this.hasLiveRules) { this.orderByHits = false; }
    this.refreshRulesSource();
    if (this.matchResult !== null) { this.runMatchTest(); }
  }

  private refreshRulesSource(): void {
    const items: LexiRuleEntry[] = RuleMatcher.visible(this.allRules, this.searchKeyword, this.ruleFilter, this.orderByHits);
    this.rulesCount = items.length;
    this.rulesSource.replaceAll(items);
  }

  private async refreshRules(): Promise<void> {
    if (this.isRefreshingRules) { return; }
    this.isRefreshingRules = true;
    try {
      await this.store.refreshRulesAsync();
      this.reloadRules();
    } finally {
      this.isRefreshingRules = false;
    }
  }

  private runMatchTest(): void {
    this.matchResult = RuleMatcher.testMatch(this.testDomainInput, this.allRules, this.english(), {
      network: this.testNetwork, source: this.testSource, resolvedIp: this.testResolvedIp,
      processName: this.testProcess
    });
  }

  private locateMatch(): void {
    const rule: LexiRuleEntry | null = this.matchResult?.rule ?? null;
    if (!rule) { return; }
    this.ruleFilter = 'all';
    this.searchKeyword = '#' + (rule.index + 1);
  }

  private sourceLabel(source: 'override' | 'profile' | 'live'): string {
    const isEn: boolean = this.store.localeLang === 'en_US';
    if (source === 'override') { return isEn ? 'Override' : '覆写'; }
    if (source === 'live') { return isEn ? 'Live' : '实时'; }
    return isEn ? 'Profile' : '配置';
  }

  @Builder
  headerActions() {
    DetailBarButton({
      palette: this.palette, immersive: this.liquidGlassEnabled, busy: this.isRefreshingRules,
      labelText: this.store.localeLang === 'en_US' ? 'Refresh rules' : '刷新规则',
      onPress: (): void => { this.refreshRules(); }
    })
  }

  @Builder
  pageHeader() {
    DetailTitleBar({
      palette: this.palette, immersive: this.liquidGlassEnabled,
      english: this.store.localeLang === 'en_US', showBack: this.showBackButton,
      titleText: this.store.localeLang === 'en_US' ? 'Rules' : '规则总览',
      countText: String(this.totalRules),
      onBack: (): void => { this.onBack(); },
      actions: (): void => { this.headerActions(); }
    })
  }

  @Builder
  sampleTestChip(sample: string) {
    Button(sample)
      .height(44).fontSize(TypeScale.SUB)
      .fontColor(this.palette.onSurfaceVariant)
      .padding({ left: 8, right: 8, top: 4, bottom: 4 })
      .backgroundColor(this.palette.block)
      .borderRadius(Radius.S)
      .animation(LexiMotion.selection(this.reduceMotion))
      .clickEffect(LexiMotion.press(this.reduceMotion))
      .onClick((): void => {
        this.testDomainInput = sample;
        this.runMatchTest();
      })
  }

  private stackMatch(): boolean {
    return this.windowWidthVp < 350 || (this.windowWidthVp < 470 && this.fontScale > 1.18);
  }

  @Builder
  matchAction() {
    Button(this.english() ? 'Test' : '匹配')
      .width(this.stackMatch() ? '100%' : 72).height(46)
      .fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium)
      .fontColor(this.palette.onPrimary).backgroundColor(this.palette.primary).borderRadius(Radius.M)
      .enabled(this.testDomainInput.trim().length > 0)
      .clickEffect(LexiMotion.press(this.reduceMotion))
      .onClick((): void => { this.runMatchTest(); })
  }

  @Builder
  extraCondition(label: string, value: string, change: (input: string) => void) {
    Column({ space: 5 }) {
      Text(label).fontSize(TypeScale.SUB).fontColor(this.palette.onSurfaceVariant)
      TextInput({ text: value })
        .height(46).fontSize(TypeScale.BODY).fontColor(this.palette.onSurface)
        .accessibilityText(label).backgroundColor(this.palette.block).borderRadius(Radius.M)
        .cancelButton({ style: CancelButtonStyle.INPUT })
        .onChange((input: string): void => { change(input); })
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  matchPanel() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text(this.english() ? 'Offline rule test' : '离线规则测试')
          .fontSize(TypeScale.BODY).fontWeight(FontWeight.Medium)
          .fontColor(this.palette.onSurface).layoutWeight(1)
        Button(this.advanced ? (this.english() ? 'Less' : '收起条件') :
          (this.english() ? 'More' : '更多条件'))
          .height(44).fontSize(TypeScale.CAPTION)
          .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
          .clickEffect(LexiMotion.press(this.reduceMotion))
          .accessibilitySelected(this.advanced)
          .onClick((): void => {
            LexiMotion.disclose(this.getUIContext(), this.reduceMotion, (): void => { this.advanced = !this.advanced; });
          })
      }
      .width('100%')
      .padding({ left: 14, right: 14 })
      Row({ space: 8 }) {
        TextInput({
          placeholder: this.english() ? 'Domain, URL or IP' : '域名、网址或 IP',
          text: this.testDomainInput
        })
          .id('rule-test-input')
          .accessibilityText(this.english() ? 'Domain, URL or IP and port' : '域名、网址或 IP 和端口')
          .layoutWeight(1).height(46).fontSize(TypeScale.BODY)
          .fontColor(this.palette.onSurface).placeholderColor(this.palette.onSurfaceVariant)
          .backgroundColor(this.palette.block).borderRadius(Radius.M)
          .cancelButton({ style: CancelButtonStyle.INPUT })
          .onChange((val: string): void => { this.testDomainInput = val; })
          .onSubmit((): void => { this.runMatchTest(); })
        if (!this.stackMatch()) { this.matchAction() }
      }
      .width('100%')
      .padding({ left: 14, right: 14 })
      List({ space: 6 }) {
        ListItem() { this.sampleTestChip('example.com') }
        ListItem() { this.sampleTestChip('192.168.1.1') }
        ListItem() { this.sampleTestChip('[2001:db8::1]:443') }
        ListItem() { this.sampleTestChip('example.invalid') }
      }
      .listDirection(Axis.Horizontal).alignListItem(ListItemAlign.Center).scrollBar(BarState.Off)
      .contentStartOffset(14).contentEndOffset(14).width('100%').height(46)

      Row({ space: 6 }) {
        MonitorChoice({
          palette: this.palette, inset: true, labelText: this.english() ? 'Any' : '未指定', picked: this.testNetwork === '',
          onPick: (): void => { this.testNetwork = ''; }
        })
        MonitorChoice({
          palette: this.palette, inset: true, labelText: 'TCP', picked: this.testNetwork === 'TCP',
          onPick: (): void => { this.testNetwork = 'TCP'; }
        })
        MonitorChoice({
          palette: this.palette, inset: true, labelText: 'UDP', picked: this.testNetwork === 'UDP',
          onPick: (): void => { this.testNetwork = 'UDP'; }
        })
      }
      .width('100%')
      .padding({ left: 14, right: 14 })

      if (this.advanced) {
        Column({ space: 10 }) {
          this.extraCondition(this.english() ? 'Resolved IP (optional)' : '域名对应的 IP（选填）',
            this.testResolvedIp, (value: string): void => { this.testResolvedIp = value; })
          this.extraCondition(this.english() ? 'Source IP or IP:port (optional)' : '来源 IP 或 IP:端口（选填）',
            this.testSource, (value: string): void => { this.testSource = value; })
          this.extraCondition(this.english() ? 'Process name (optional)' : '进程名（选填）',
            this.testProcess, (value: string): void => { this.testProcess = value; })
          Text(this.english() ? 'No DNS requests are made. For IPv6 with a port use [address]:port.'
            : '此测试不会发起 DNS 请求。IPv6 带端口时使用 [地址]:端口。')
            .width('100%').fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
        }
        .width('100%')
        .padding({ left: 14, right: 14 })
        .transition(LexiMotion.panel(this.reduceMotion))
      }
      if (this.testResolvedIp || this.testSource || this.testProcess) {
        Row() {
          Button(this.english() ? 'Clear extra conditions' : '清空附加条件')
            .height(44).fontSize(TypeScale.CAPTION)
            .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
            .clickEffect(LexiMotion.press(this.reduceMotion))
            .onClick((): void => {
              this.testSource = '';
              this.testResolvedIp = '';
              this.testProcess = '';
            })
        }
        .width('100%')
        .padding({ left: 14, right: 14 })
      }

      if (this.stackMatch()) {
        Column() {
          this.matchAction()
        }
        .width('100%')
        .padding({ left: 14, right: 14 })
      }
      if (this.matchResult !== null) {
        Column() {
          Column({ space: 6 }) {
            if (this.matchResult.matched && this.matchResult.rule !== null) {
              Text(`#${this.matchResult.rule.index + 1} · ${this.matchResult.rule.ruleType}${this.matchResult.rule.payload.length > 0 ? ',' + this.matchResult.rule.payload : ''} → ${this.matchResult.rule.targetProxy}`)
                .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
                .fontColor(this.palette.primaryText).copyOption(CopyOptions.LocalDevice)
              Button(this.english() ? 'Locate rule' : '定位规则')
                .fontSize(TypeScale.CAPTION).height(44)
                .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
                .clickEffect(LexiMotion.press(this.reduceMotion))
                .onClick((): void => { this.locateMatch(); })
            }
            if (this.matchResult.note.length > 0) {
              Text(this.matchResult.note)
                .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
            }
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%').padding(10).backgroundColor(this.palette.block).borderRadius(Radius.M)
        }
        .width('100%')
        .padding({ left: 14, right: 14 })
      }
    }
    .width('100%').padding({ top: 14, bottom: 14 }).backgroundColor(this.palette.card)
    .border({ width: 0.5, color: this.palette.cardBorder })
    .borderRadius(Radius.XL)
    .clip(true)
  }

  @Builder
  rulesToolbar() {
    Column({ space: 10 }) {
      Column() {
        MonitorSearchRow({
          palette: this.palette, keyword: this.searchKeyword, fullWidth: true,
          placeholderText: this.english() ? 'Type, content, target or #index' : '搜索类型、内容、出站或 #序号',
          shortPlaceholder: this.english() ? 'Search rules' : '搜索规则',
          onKeywordChange: (val: string): void => { this.searchKeyword = val; }
        })
      }
      .width('100%')
      .padding({ left: this.sidePad(), right: this.sidePad() })
      List({ space: 8 }) {
        ListItem() {
          MonitorChoice({
            palette: this.palette, labelText: this.english() ? 'All' : '全部', picked: this.ruleFilter === 'all',
            onPick: (): void => { this.ruleFilter = 'all'; this.searchKeyword = ''; }
          })
        }
        if (this.hasLiveRules) {
          ListItem() {
            MonitorChoice({
              palette: this.palette, labelText: this.english() ? 'With hits' : '有命中', picked: this.ruleFilter === 'hit',
              onPick: (): void => { this.ruleFilter = 'hit'; }
            })
          }
          ListItem() {
            MonitorChoice({
              palette: this.palette, labelText: this.english() ? 'Disabled' : '已停用', picked: this.ruleFilter === 'disabled',
              onPick: (): void => { this.ruleFilter = 'disabled'; }
            })
          }
          ListItem() {
            MonitorChoice({
              palette: this.palette, labelText: this.english() ? 'Hits ↓' : '命中数 ↓', picked: this.orderByHits,
              onPick: (): void => { this.orderByHits = !this.orderByHits; }
            })
          }
        }
        ListItem() {
          MonitorChoice({
            palette: this.palette, labelText: this.english() ? 'Overrides' : '仅覆写', picked: this.ruleFilter === 'override',
            onPick: (): void => { this.ruleFilter = 'override'; }
          })
        }
      }
      .listDirection(Axis.Horizontal).alignListItem(ListItemAlign.Center).scrollBar(BarState.Off)
      .contentStartOffset(this.sidePad()).contentEndOffset(this.sidePad())
      .width('100%').height(44)
      Row({ space: 6 }) {
        Text(this.hasLiveRules ? (this.english() ? 'Live rules' : '内核实时规则')
          : (this.english() ? 'Local rules' : '本地配置规则'))
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
        Text(this.rulesCount + ' / ' + this.totalRules)
          .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
          .fontFeature('"tnum" on')
          .layoutWeight(1)
        if (this.embeddedWorkspace) {
          Button(this.english() ? 'Refresh' : '刷新')
            .height(36).borderRadius(18).fontSize(TypeScale.CAPTION)
            .responseRegion({ x: 0, y: -4, width: '100%', height: 44 })
            .fontColor(this.palette.primaryText).backgroundColor(this.palette.primarySoft)
            .enabled(!this.isRefreshingRules)
            .clickEffect(LexiMotion.press(this.reduceMotion || this.isRefreshingRules))
            .onClick((): void => { this.refreshRules(); })
        }
      }
      .width('100%')
      .padding({ left: this.sidePad(), right: this.sidePad() })
    }
    .width('100%')
  }

  @Builder
  pageBody() {
    List({ space: 10 }) {
      ListItem() { this.matchPanel() }
        .padding({ top: this.startOffset(), left: this.sidePad(), right: this.sidePad() })
      ListItem() { this.rulesToolbar() }
      if (this.rulesCount === 0) {
        ListItem() {
          MonitorEmptyView({
            palette: this.palette,
            labelText: this.totalRules === 0 ? (this.english() ? 'No rules in this profile' : '当前配置暂无分流规则')
              : (this.english() ? 'No matching rules' : '没有符合条件的规则'),
            caption: this.totalRules === 0 ? '' : (this.english() ? 'Try another keyword or filter.' : '换个关键词或调整筛选条件。')
          })
        }
        .padding({ left: this.sidePad(), right: this.sidePad() })
      }
      LazyForEach(this.rulesSource, (rule: LexiRuleEntry) => {
        ListItem() {
          Column({ space: 7 }) {
            Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center,
              space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(5) } }) {
              Text('#' + (rule.index + 1))
                .fontSize(TypeScale.CAPTION).fontColor(this.palette.onSurfaceVariant)
              Text(rule.ruleType)
                .fontSize(TypeScale.CAPTION).fontWeight(FontWeight.Medium).fontColor(this.palette.primaryText)
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                .backgroundColor(this.palette.primarySoft).borderRadius(Radius.XS)
                .wordBreak(WordBreak.BREAK_WORD).constraintSize({ maxWidth: '100%' })
              Text(rule.disabled ? (this.english() ? 'Disabled' : '已停用') :
                this.sourceLabel(rule.liveOverride ? 'override' : rule.source))
                .fontSize(TypeScale.MICRO).fontColor(rule.disabled ? this.palette.warn : this.palette.onSurfaceVariant)
              if (rule.hitCount > 0) {
                Text(rule.hitCount + (this.english() ? ' hits' : ' 次命中'))
                  .fontSize(TypeScale.MICRO).fontColor(this.palette.onSurfaceVariant)
              }
            }
            .width('100%')
            if (rule.payload.length > 0) {
              Text(rule.payload + (rule.options ? '  ·  ' + rule.options : ''))
                .fontSize(TypeScale.SUB).fontColor(this.palette.onSurface)
                .width('100%').copyOption(CopyOptions.LocalDevice)
            }
            Text('→ ' + rule.targetProxy)
              .fontSize(TypeScale.SUB).fontWeight(FontWeight.Medium)
              .fontColor(rule.targetProxy === 'DIRECT' ? this.palette.ok :
                (rule.targetProxy === 'REJECT' ? this.palette.error : this.palette.primaryText))
              .width('100%').copyOption(CopyOptions.LocalDevice)
          }
          .width('100%').padding(14).backgroundColor(this.palette.card)
          .border({ width: 0.5, color: this.palette.cardBorder })
          .borderRadius(Radius.L)
          .opacity(rule.disabled ? 0.65 : 1)
        }
        .padding({ left: this.sidePad(), right: this.sidePad() })
      }, (rule: LexiRuleEntry): string =>
        `rule_${rule.source}_${rule.liveOverride}_${rule.index}_${rule.ruleType}_${rule.payload}_${rule.targetProxy}_${rule.options ?? ''}_${rule.hitCount}_${rule.disabled}`)
    }
    .cachedCount(10)
    .scrollBar(this.embeddedWorkspace ? BarState.Auto : BarState.Off)
    .height('100%').width('100%')
    .constraintSize({ maxWidth: this.embeddedWorkspace ? '100%' : ResponsiveLayout.contentMaxWidth(this.windowWidthVp) })
    .contentEndOffset(ResponsiveLayout.secondaryBottomPadding(this.bottomInset))
  }

  build() {
    if (this.embeddedWorkspace) {
      this.pageBody()
    } else {
      ImmersiveNavDestination({
        palette: this.palette,
        immersiveEnabled: this.liquidGlassEnabled,
        scrollUnderTitle: true,
        revisionTick: this.revisionTick,
        header: (): void => { this.pageHeader(); },
        bodyContent: (): void => { this.pageBody(); },
        onBackRequest: (): boolean => { this.onBack(); return true; }
      })
    }
  }
}
