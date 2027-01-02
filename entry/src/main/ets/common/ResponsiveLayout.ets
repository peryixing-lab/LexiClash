// ResponsiveLayout.ets — Adaptive breakpoints & layout metrics for Phone, Tablet, and 2in1 PC
import { DashboardWidgetConfigItem } from '../core/CoreProtocol';

export class ResponsiveLayout {
  static readonly COMPACT_MAX_VP: number = 600;
  static readonly EXPANDED_MIN_VP: number = 840;
  static readonly WIDE_MIN_VP: number = 1080;

  static isCompact(widthVp: number): boolean {
    return widthVp < ResponsiveLayout.COMPACT_MAX_VP;
  }

  static isMedium(widthVp: number): boolean {
    return widthVp >= ResponsiveLayout.COMPACT_MAX_VP && widthVp < ResponsiveLayout.EXPANDED_MIN_VP;
  }

  static isExpanded(widthVp: number): boolean {
    return widthVp >= ResponsiveLayout.EXPANDED_MIN_VP;
  }

  static dashboardColumns(widthVp: number): number {
    if (widthVp >= ResponsiveLayout.WIDE_MIN_VP) {
      return 3;
    }
    if (widthVp >= ResponsiveLayout.COMPACT_MAX_VP) {
      return 2;
    }
    return 1;
  }

  static proxyColumnsTemplate(widthVp: number): string {
    if (widthVp < 360) {
      return '1fr';
    }
    if (widthVp >= ResponsiveLayout.WIDE_MIN_VP) {
      return '1fr 1fr 1fr 1fr';
    }
    if (widthVp >= ResponsiveLayout.COMPACT_MAX_VP) {
      return '1fr 1fr 1fr';
    }
    return '1fr 1fr';
  }

  static profilesColumnsTemplate(widthVp: number): string {
    if (widthVp >= 720) {
      return '1fr 1fr';
    }
    return '1fr';
  }

  // Width is the card interior, after page and card padding.
  static appearanceColumns(available: number, fontScale: number, english: boolean): number {
    const minCell: number = 56 + (english ? 93 : 56) * Math.max(1, fontScale);
    if (available * 0.322 >= minCell) { return 3; }
    return available * 0.486 >= minCell ? 2 : 1;
  }

  static seedGridColumnsTemplate(widthVp: number): string {
    if (widthVp >= ResponsiveLayout.COMPACT_MAX_VP) {
      return '1fr 1fr 1fr';
    }
    return '1fr 1fr';
  }

  static contentMaxWidth(widthVp: number): number {
    if (widthVp >= ResponsiveLayout.WIDE_MIN_VP) {
      return 1160;
    }
    if (widthVp >= ResponsiveLayout.EXPANDED_MIN_VP) {
      return 920;
    }
    if (widthVp >= ResponsiveLayout.COMPACT_MAX_VP) {
      return 740;
    }
    return Math.max(320, widthVp);
  }

  static cardRadius(widthVp: number): number {
    return widthVp >= ResponsiveLayout.COMPACT_MAX_VP ? 20 : 22;
  }

  static innerBlockRadius(widthVp: number): number {
    return widthVp >= ResponsiveLayout.COMPACT_MAX_VP ? 12 : 14;
  }

  static cardPadding(widthVp: number): number {
    return widthVp >= ResponsiveLayout.COMPACT_MAX_VP ? 16 : 18;
  }

  static dashboardGap(widthVp: number): number {
    if (widthVp >= ResponsiveLayout.EXPANDED_MIN_VP) {
      return 16;
    }
    if (widthVp >= ResponsiveLayout.COMPACT_MAX_VP) {
      return 14;
    }
    return 12;
  }

  static estimateDashboardWidgetHeight(
    widgetId: string,
    hasProfile: boolean,
    proxyGroupsCount: number
  ): number {
    if (widgetId === 'currentOutbound') { return hasProfile && proxyGroupsCount > 0 ? 230 : 154; }
    if (widgetId === 'networkSpeed') { return hasProfile ? 216 : 192; }
    if (widgetId === 'outboundMode') { return 114; }
    if (widgetId === 'vpnButton') { return 76; }
    if (widgetId === 'profiles') { return hasProfile ? 148 : 104; }
    if (widgetId === 'serviceStatus') { return 118; }
    if (widgetId === 'proxyGroups') {
      return proxyGroupsCount > 0 ? Math.min(276, 84 + Math.min(4, proxyGroupsCount) * 58) : 188;
    }
    if (widgetId === 'connectionStats') { return 92; }
    if (widgetId === 'intranetIp') { return 174; }
    if (widgetId === 'memoryInfo') { return 118; }
    return 132;
  }

  /**
   * Height-balanced Bento masonry packer for Tablet (2 cols) and 2in1 PC (3 cols).
   * Pins the first `colCount` widgets across row 1 so hero cards anchor the top edge,
   * then uses LPT (tallest-first) bin packing into the shortest column and preserves
   * original relative ordering inside each column.
   */
  static packDashboardColumns(
    enabledWidgets: DashboardWidgetConfigItem[],
    colCount: number,
    hasProfile: boolean,
    proxyGroupsCount: number
  ): DashboardWidgetConfigItem[][] {
    if (colCount <= 1) {
      return [enabledWidgets.slice()];
    }
    const columns: DashboardWidgetConfigItem[][] = [];
    const columnIndices: number[][] = [];
    const heights: number[] = [];
    for (let c: number = 0; c < colCount; c++) {
      columns.push([]);
      columnIndices.push([]);
      heights.push(0);
    }
    const gap: number = 16;
    const pinnedCount: number = Math.min(colCount, enabledWidgets.length);
    for (let i: number = 0; i < pinnedCount; i++) {
      const widget: DashboardWidgetConfigItem = enabledWidgets[i];
      const estHeight: number = ResponsiveLayout.estimateDashboardWidgetHeight(widget.id, hasProfile, proxyGroupsCount);
      columns[i].push(widget);
      columnIndices[i].push(i);
      heights[i] += estHeight + gap;
    }

    const restIndices: number[] = [];
    for (let i: number = pinnedCount; i < enabledWidgets.length; i++) {
      restIndices.push(i);
    }
    restIndices.sort((a: number, b: number): number => {
      const ha: number = ResponsiveLayout.estimateDashboardWidgetHeight(enabledWidgets[a].id, hasProfile, proxyGroupsCount);
      const hb: number = ResponsiveLayout.estimateDashboardWidgetHeight(enabledWidgets[b].id, hasProfile, proxyGroupsCount);
      if (hb !== ha) {
        return hb - ha;
      }
      return a - b;
    });

    for (let r: number = 0; r < restIndices.length; r++) {
      const idx: number = restIndices[r];
      const widget: DashboardWidgetConfigItem = enabledWidgets[idx];
      const estHeight: number = ResponsiveLayout.estimateDashboardWidgetHeight(widget.id, hasProfile, proxyGroupsCount);
      let targetCol: number = 0;
      let minHeight: number = heights[0];
      for (let c: number = 1; c < colCount; c++) {
        if (heights[c] < minHeight) {
          minHeight = heights[c];
          targetCol = c;
        }
      }
      columnIndices[targetCol].push(idx);
      heights[targetCol] += estHeight + gap;
    }

    for (let c: number = 0; c < colCount; c++) {
      const sortedIndices: number[] = columnIndices[c].slice().sort((a: number, b: number): number => a - b);
      columns[c] = sortedIndices.map((idx: number): DashboardWidgetConfigItem => enabledWidgets[idx]);
    }
    return columns;
  }

  static readingMaxWidth(widthVp: number): number {
    if (widthVp >= ResponsiveLayout.COMPACT_MAX_VP) {
      return 760;
    }
    return Math.max(320, widthVp);
  }

  static sheetMaxWidth(widthVp: number): number {
    if (widthVp >= ResponsiveLayout.COMPACT_MAX_VP) {
      return 520;
    }
    return Math.max(320, widthVp);
  }

  static horizontalPadding(widthVp: number): number {
    if (widthVp >= ResponsiveLayout.EXPANDED_MIN_VP) {
      return 24;
    }
    if (widthVp >= ResponsiveLayout.COMPACT_MAX_VP) {
      return 20;
    }
    return 16;
  }

  static bottomContentPadding(widthVp: number, bottomInset: number): number {
    // Expanded screens use left navigation rail instead of bottom dock.
    return ResponsiveLayout.isExpanded(widthVp) ? 28 + bottomInset : 104 + bottomInset;
  }

  static secondaryBottomPadding(bottomInset: number): number {
    return 28 + bottomInset;
  }

  static floatingBarWidth(widthVp: number, navBarStyle: string): number {
    const margin: number = navBarStyle === 'floating' ? 32 : 0;
    if (widthVp >= ResponsiveLayout.COMPACT_MAX_VP) {
      return Math.min(480, Math.max(220, widthVp - margin));
    }
    return Math.max(180, widthVp - margin);
  }
}
