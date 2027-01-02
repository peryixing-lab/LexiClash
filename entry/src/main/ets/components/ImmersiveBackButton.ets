import { LexiMotion } from '../common/LexiMotion';
import { PageLayer } from '../common/PageMotion';
import { ImmersiveTitleStyle } from '../common/ImmersiveTitleStyle';
import { FlClashColorPalette, ThemeManager } from '../common/ThemeManager';

interface BackHandler {
  run: () => boolean;
  pending?: () => boolean;
}

export class BackNavigationCoordinator {
  private static handlers: Map<string, BackHandler> = new Map<string, BackHandler>();

  static register(key: string, handler: () => boolean, pending?: () => boolean): void {
    BackNavigationCoordinator.handlers.set(key, { run: handler, pending: pending });
  }

  static hasPendingAction(key: string): boolean {
    return BackNavigationCoordinator.handlers.get(key)?.pending?.() === true;
  }

  static unregister(key: string): void {
    BackNavigationCoordinator.handlers.delete(key);
  }

  static dispatch(key: string): boolean {
    return BackNavigationCoordinator.handlers.get(key)?.run() ?? false;
  }
}

export class ImmersivePageTransition {
  static isAnimated(): boolean {
    return !LexiMotion.reduced();
  }

  static push(stack: NavPathStack, name: string, animate: boolean = true): void {
    const names: string[] = stack.getAllPathName();
    if (names.length > 0 && names[names.length - 1] === name) {
      return;
    }
    stack.pushPath(new NavPathInfo(name, new PageLayer()), {
      launchMode: LaunchMode.MOVE_TO_TOP_SINGLETON,
      animated: animate && ImmersivePageTransition.isAnimated()
    });
  }

  static replace(stack: NavPathStack, name: string): void {
    stack.replacePath(new NavPathInfo(name, new PageLayer()), ImmersivePageTransition.isAnimated());
  }

  static pop(stack: NavPathStack): boolean {
    if (stack.size() <= 0) {
      return false;
    }
    stack.pop(ImmersivePageTransition.isAnimated());
    return true;
  }

  static clear(stack: NavPathStack): void {
    if (stack.size() > 0) {
      stack.clear(ImmersivePageTransition.isAnimated());
    }
  }
}

@Component
export struct ImmersiveBackButton {
  @StorageProp('lexiReduceMotion') reduceMotion: boolean = false;
  @Prop palette: FlClashColorPalette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  @Prop immersiveEnabled: boolean = true;
  @Prop english: boolean = false;
  onBack: () => void = (): void => {};

  build() {
    Button({ type: ButtonType.Circle, buttonStyle: ButtonStyleMode.TEXTUAL }) {
      SymbolGlyph($r('sys.symbol.chevron_left'))
        .fontSize(20)
        .fontColor([ImmersiveTitleStyle.iconForeground(this.palette, this.immersiveEnabled, false)])
    }
    .id('secondary-back')
    .width(44)
    .height(44)
    .padding(0)
    .backgroundColor(ImmersiveTitleStyle.background(this.palette, this.immersiveEnabled, false))
    .systemMaterial(ImmersiveTitleStyle.material(
      this.palette, this.immersiveEnabled, false, this.reduceMotion
    ))
    .clickEffect(ImmersiveTitleStyle.pressEffect(this.immersiveEnabled, this.reduceMotion, 'icon'))
    .accessibilityText(this.english ? 'Back' : '返回')
    .onClick((): void => {
      this.onBack();
    })
  }
}
