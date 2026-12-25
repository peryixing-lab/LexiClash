// WorkspaceLayout.ets — Adaptive Tablet & 2in1 Workspace Metrics (aligned with LumiKit)

export const WORKSPACE_MAX_WIDTH: number = 1600;
export const WORKSPACE_TOOL_MAX_WIDTH: number = 1040;
export const WORKSPACE_DECOR_HEIGHT: number = 84;
export const WORKSPACE_HEADER_HEIGHT: number = 76;
export const PAGE_DECOR_HEIGHT: number = 64;

export interface WorkspacePageEntry {
  duration: number;
  x: number;
  y: number;
}

export class WorkspaceLayout {
  static isWorkspaceDevice(device: string): boolean {
    return device === 'tablet' || device === '2in1';
  }

  /**
   * Rail width for Tablet & 2in1 windows (including split-screen / resized windows).
   * Returns 0 when the window should fall back to mobile bottom navigation.
   */
  static railWidth(width: number, device: string): number {
    if (width < 720 || !WorkspaceLayout.isWorkspaceDevice(device)) {
      return 0;
    }
    if (width >= 1280) {
      return 212;
    }
    if (width >= 1040) {
      return 192;
    }
    return 80;
  }

  static useWorkspace(width: number, device: string): boolean {
    return WorkspaceLayout.railWidth(width, device) > 0;
  }

  static isExpandedRail(width: number, device: string): boolean {
    return WorkspaceLayout.railWidth(width, device) > 80;
  }

  static padding(width: number): number {
    return width >= 1200 ? 32 : 24;
  }

  static bodyWidth(width: number, rail: number): number {
    return Math.max(0, Math.min(WORKSPACE_MAX_WIDTH, width - rail) - 2 * WorkspaceLayout.padding(width));
  }

  static sidePadding(width: number, rail: number): number {
    const body: number = WorkspaceLayout.bodyWidth(width, rail);
    const pad: number = WorkspaceLayout.padding(width);
    return Math.max(pad, Math.floor((width - rail - body) / 2));
  }

  static headerHeight(useWorkspace: boolean, buttonInset: number): number {
    if (!useWorkspace) {
      return PAGE_DECOR_HEIGHT;
    }
    return buttonInset > 0 ? WORKSPACE_DECOR_HEIGHT : WORKSPACE_HEADER_HEIGHT;
  }

  static effectiveTopInset(topInset: number, decorIntegrated: boolean, buttonInset: number, device: string): number {
    if (decorIntegrated && (buttonInset > 0 || device === '2in1')) {
      return 0;
    }
    return Math.max(0, topInset);
  }

  static searchWidth(bodyWidth: number, buttonInset: number): number {
    return Math.min(340, Math.max(156, Math.floor((bodyWidth - buttonInset) * 0.34)));
  }

  static proxyColumns(bodyWidth: number, compactCard: boolean): number {
    const minimum: number = compactCard ? 228 : 262;
    return Math.max(2, Math.min(4, Math.floor((bodyWidth + 12) / (minimum + 12))));
  }

  static proxyColumnsTemplate(bodyWidth: number, compactCard: boolean): string {
    const cols: number = WorkspaceLayout.proxyColumns(bodyWidth, compactCard);
    if (cols >= 4) {
      return '1fr 1fr 1fr 1fr';
    }
    if (cols === 3) {
      return '1fr 1fr 1fr';
    }
    return '1fr 1fr';
  }

  static profileColumns(bodyWidth: number): number {
    if (bodyWidth >= 1160) {
      return 3;
    }
    if (bodyWidth >= 680) {
      return 2;
    }
    return 1;
  }

  static profileColumnsTemplate(bodyWidth: number): string {
    const cols: number = WorkspaceLayout.profileColumns(bodyWidth);
    if (cols >= 3) {
      return '1fr 1fr 1fr';
    }
    if (cols === 2) {
      return '1fr 1fr';
    }
    return '1fr';
  }

  static dashboardColumns(bodyWidth: number): number {
    if (bodyWidth >= 1060) {
      return 3;
    }
    if (bodyWidth >= 660) {
      return 2;
    }
    return 1;
  }

  static pageEntry(width: number, device: string, from: number, to: number, reduced: boolean): WorkspacePageEntry {
    if (reduced || from === to) {
      return { duration: 0, x: 0, y: 0 };
    }
    if (width >= 720 && device === '2in1') {
      return { duration: 200, x: 0, y: 8 };
    }
    if ((width >= 720 && device === 'tablet') || width >= 840) {
      return { duration: 240, x: 0, y: 12 };
    }
    return { duration: 220, x: to > from ? 20 : -20, y: 0 };
  }
}
