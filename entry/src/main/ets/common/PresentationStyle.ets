import { UIContext } from '@kit.ArkUI';
import { ImmersiveTitleStyle } from './ImmersiveTitleStyle';
import { LexiMotion } from './LexiMotion';
import { Radius } from './DesignTokens';
import { ResponsiveLayout } from './ResponsiveLayout';
import { FlClashColorPalette } from './ThemeManager';

type SheetLayout = 'content' | 'form' | 'largeForm' | 'large';

export interface SheetHooks {
  onWillDismiss?: (action: DismissSheetAction) => void;
  onDisappear?: () => void;
  // Only skip the default bounce when the same guard allows immediate dismissal.
  canDismiss?: () => boolean;
}

class SheetCover {
  private depth: number = 0;
  private restingHeight: number = 0;
  private last: number = 1;
  private opened: (covered: boolean) => void;
  private follow?: (fraction: number) => void;

  constructor(opened: (covered: boolean) => void, follow?: (fraction: number) => void) {
    this.opened = opened;
    this.follow = follow;
  }

  change(opening: boolean): void {
    console.info('gestureQA cover ' + opening + ' ' + this.depth);
    const previous: number = this.depth;
    this.depth = Math.max(0, this.depth + (opening ? 1 : -1));
    if (previous === this.depth) { return; }
    if (previous === 0 || this.depth === 0) {
      this.restingHeight = 0;
      this.last = 1;
      this.opened(this.depth > 0);
    } else if (this.last < 1) {
      this.last = 1;
      this.follow?.(1);
    }
  }

  height(px: number): void {
    if (this.depth !== 1 || !Number.isFinite(px) || px <= 0) { return; }
    // The initial bottom-sheet height and later drag samples are both in px.
    // Expanding to a taller detent must not shrink an already covered page.
    if (!this.restingHeight) { this.restingHeight = px; console.info('gestureQA sheet base ' + px); }
    const fraction: number = Math.min(1, px / this.restingHeight);
    if (this.last === fraction) { return; }
    console.info('gestureQA height ' + px + ' rest ' + this.restingHeight + ' fraction ' + fraction);
    this.last = fraction;
    this.follow?.(fraction);
  }

  detent(px: number): void {
    if (this.depth !== 1 || !Number.isFinite(px) || px <= 0) { return; }
    if (!this.restingHeight || px < this.restingHeight) { this.restingHeight = px; console.info('gestureQA sheet base ' + px); }
    this.height(px);
  }
}

// Leave resizing, safe areas, keyboard avoidance and back gestures to the system sheet.
export class PresentationStyle {
  // Only the first sheet recedes the page and only the last restores it. These
  // hooks follow the native lifecycle, so an aborted drag never exposes the page.
  private static readonly covers: Map<number, SheetCover> = new Map<number, SheetCover>();

  static observeSheets(context: UIContext, onCover: (covered: boolean) => void,
    onProgress?: (fraction: number) => void): () => void {
    const id: number | undefined = context.getWindowId();
    if (id === undefined) { return (): void => {}; }
    const cover: SheetCover = new SheetCover(onCover, onProgress);
    PresentationStyle.covers.set(id, cover);
    return (): void => {
      if (PresentationStyle.covers.get(id) === cover) { PresentationStyle.covers.delete(id); }
    };
  }

  static windowSheet(context: UIContext, palette: FlClashColorPalette, width: number,
    size: SheetLayout = 'content', hooks?: SheetHooks): SheetOptions {
    const options: SheetOptions = PresentationStyle.sheet(palette, width, size, hooks);
    const id: number | undefined = context.getWindowId();
    if (id !== undefined) {
      options.onWillAppear = (): void => { PresentationStyle.covers.get(id)?.change(true); };
      options.onWillDisappear = (): void => { PresentationStyle.covers.get(id)?.change(false); };
      if (options.preferType === SheetType.BOTTOM) {
        options.onHeightDidChange = (px: number): void => { PresentationStyle.covers.get(id)?.height(px); };
        options.onDetentsDidChange = (px: number): void => { PresentationStyle.covers.get(id)?.detent(px); };
      }
    }
    return options;
  }

  static sheet(palette: FlClashColorPalette, width: number, size: SheetLayout = 'content',
    hooks?: SheetHooks): SheetOptions {
    const compact: boolean = ResponsiveLayout.isCompact(width);
    const extend: boolean = compact && size !== 'content';
    const expandedHeight: string = size === 'form' ? '74%' : '86%';
    // A centered editor can fit its fields. A long virtual list still needs a bounded viewport.
    const fit: boolean = size === 'content' || (!compact && (size === 'form' || size === 'largeForm'));
    const sheetMat = ImmersiveTitleStyle.sheetMaterial(palette);
    const options: SheetOptions = {
      preferType: compact ? SheetType.BOTTOM : SheetType.CENTER,
      height: fit ? SheetSize.FIT_CONTENT : expandedHeight,
      maskColor: palette.scrim,
      showClose: false,
      enableOutsideInteractive: false,
      dragBar: extend,
      keyboardAvoidMode: size !== 'content' ? SheetKeyboardAvoidMode.RESIZE_ONLY :
        SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE,
      radius: {
        topLeft: Radius.SHEET, topRight: Radius.SHEET,
        bottomLeft: compact ? 0 : Radius.SHEET, bottomRight: compact ? 0 : Radius.SHEET
      }
    };
    if (sheetMat !== undefined) {
      options.systemMaterial = sheetMat;
    } else {
      options.backgroundColor = palette.card;
    }
    if (extend) {
      options.detents = [expandedHeight, '95%'];
      options.scrollSizeMode = ScrollSizeMode.CONTINUOUS;
    }
    const canDismiss: (() => boolean) | undefined = hooks?.canDismiss;
    if (canDismiss) {
      options.onWillSpringBackWhenDismiss = (action: SpringBackAction): void => {
        if (!canDismiss()) { action.springBack(); }
      };
      options.onWillDismiss = (action: DismissSheetAction): void => {
        if (canDismiss()) { action.dismiss(); }
        else { hooks?.onWillDismiss?.(action); }
      };
    } else if (hooks?.onWillDismiss) { options.onWillDismiss = hooks.onWillDismiss; }
    if (hooks?.onDisappear) { options.onDisappear = hooks.onDisappear; }
    return options;
  }

  // Leave space for the header, privacy controls and actions even on a short
  // window with larger text. Only the report area scrolls in the usual case.
  static logPreviewHeight(height: number, fontScale: number): number {
    if (height <= 0) { return 232; }
    return Math.min(232, Math.max(132, Math.floor(height / (3 * Math.max(1, fontScale)))));
  }

  // Keep the heading and actions inside the centered sheet when the form grows.
  static editorMaxHeight(width: number, height: number): number | string {
    return ResponsiveLayout.isCompact(width) || height <= 0 ? '100%' : height * 0.87;
  }

  // Keep native dialog semantics. Keyboard focus starts on the safe action for a two-button choice.
  static choice(palette: FlClashColorPalette, intent: 'normal' | 'destructive',
    content: AlertDialogParamWithButtons): AlertDialogParamWithButtons {
    const destructive: boolean = intent === 'destructive';
    const dialogMat = ImmersiveTitleStyle.dialogMaterial(palette);
    content.alignment = DialogAlignment.Center;
    content.transition = LexiMotion.dialog(LexiMotion.reduced());
    if (ImmersiveTitleStyle.isEnabled() && dialogMat !== undefined) {
      content.systemMaterial = dialogMat;
    } else {
      content.backgroundColor = palette.card;
      if (dialogMat !== undefined) {
        content.systemMaterial = dialogMat;
      }
    }
    content.cornerRadius = Radius.XXL;
    content.primaryButton.defaultFocus = true;
    content.primaryButton.fontColor = palette.onSurface;
    content.primaryButton.backgroundColor = palette.block;
    content.secondaryButton.fontColor = destructive ? palette.onErrorContainer : palette.onPrimary;
    content.secondaryButton.backgroundColor = destructive ? palette.errorContainer : palette.primary;
    return content;
  }

  static discard(palette: FlClashColorPalette, english: boolean, message: string,
    discard: () => void): AlertDialogParamWithButtons {
    return PresentationStyle.choice(palette, 'destructive', {
      title: english ? 'Discard unsaved changes?' : '放弃未保存的修改？',
      message: message,
      primaryButton: { value: english ? 'Keep editing' : '继续编辑', action: (): void => {} },
      secondaryButton: { value: english ? 'Discard' : '放弃修改', action: discard }
    });
  }

  static notice(palette: FlClashColorPalette, content: AlertDialogParamWithConfirm): AlertDialogParamWithConfirm {
    const dialogMat = ImmersiveTitleStyle.dialogMaterial(palette);
    content.alignment = DialogAlignment.Center;
    content.transition = LexiMotion.dialog(LexiMotion.reduced());
    if (ImmersiveTitleStyle.isEnabled() && dialogMat !== undefined) {
      content.systemMaterial = dialogMat;
    } else {
      content.backgroundColor = palette.card;
      if (dialogMat !== undefined) {
        content.systemMaterial = dialogMat;
      }
    }
    content.cornerRadius = Radius.XXL;
    if (content.confirm) {
      content.confirm.fontColor = palette.primaryText;
      content.confirm.backgroundColor = palette.primarySoft;
    }
    return content;
  }

  static actionSheet(palette: FlClashColorPalette, width: number, title: string, message: string,
    options: string[], english: boolean, onSelect: (index: number) => void,
    onCancel: () => void = (): void => {}): ActionSheetOptions {
    const compact: boolean = ResponsiveLayout.isCompact(width);
    const dialogMat = ImmersiveTitleStyle.dialogMaterial(palette);
    const sheets: SheetInfo[] = options.map((label: string, index: number): SheetInfo => ({
      title: label,
      action: (): void => { onSelect(index); }
    }));
    const config: ActionSheetOptions = {
      title: title,
      message: message,
      autoCancel: true,
      alignment: compact ? DialogAlignment.Bottom : DialogAlignment.Center,
      offset: { dx: 0, dy: compact ? -16 : 0 },
      cornerRadius: Radius.XXL,
      transition: LexiMotion.actionSheet(LexiMotion.reduced()),
      sheets: sheets,
      confirm: {
        value: english ? 'Cancel' : '取消',
        style: DialogButtonStyle.DEFAULT,
        action: onCancel
      },
      cancel: onCancel
    };
    if (ImmersiveTitleStyle.isEnabled() && dialogMat !== undefined) {
      config.systemMaterial = dialogMat;
    } else {
      config.backgroundColor = palette.card;
      if (dialogMat !== undefined) {
        config.systemMaterial = dialogMat;
      }
    }
    return config;
  }

  static pickAction(context: UIContext, palette: FlClashColorPalette, title: string, message: string,
    options: string[], english: boolean, width?: number): Promise<number> {
    const viewportWidth: number = width ?? (AppStorage.get<number>('lexiWindowWidthVp') ?? 390);
    return new Promise<number>((resolve: (index: number) => void): void => {
      let settled: boolean = false;
      const finish = (index: number): void => {
        if (settled) { return; }
        settled = true;
        resolve(index);
      };
      try {
        context.showActionSheet(PresentationStyle.actionSheet(
          palette, viewportWidth, title, message, options, english,
          (index: number): void => { finish(index); },
          (): void => { finish(-1); }
        ));
      } catch (_err) {
        finish(-1);
      }
    });
  }
}
