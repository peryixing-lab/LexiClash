import { Configuration, ConfigurationConstant, common } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ThemeModeKind } from '../core/CoreProtocol';
import { PAGE_DECOR_HEIGHT, WORKSPACE_DECOR_HEIGHT } from './WorkspaceLayout';

export class ImmersiveWindowController {
  private static mainWindow: window.Window | null = null;
  private static abilityContext: common.UIAbilityContext | null = null;
  private static originalBars: window.SystemBarProperties | null = null;
  private static decorButtons: window.DecorButtonStyle | undefined = undefined;
  private static decorHeight: number = PAGE_DECOR_HEIGHT;
  private static showingWorkspace: boolean = false;
  private static lastResolvedDark: boolean = true;
  private static appliedColorMode: ThemeModeKind | null = null;
  private static lastThemeKey: string = '';
  private static themeGeneration: number = 0;
  private static barUpdateInFlight: boolean = false;
  private static pendingBarDark: boolean | null = null;
  private static avoidListening: boolean = false;
  private static sizeListening: boolean = false;
  private static titleBtnListening: boolean = false;
  private static windowStatusListening: boolean = false;

  private static avoidListener: (options: window.AvoidAreaOptions) => void =
    (options: window.AvoidAreaOptions): void => {
      if (options.type === window.AvoidAreaType.TYPE_KEYBOARD) {
        // ArkUI already resizes the content. Only move the overlapping tab bar out of the way.
        AppStorage.setOrCreate<boolean>('lexiKeyboardVisible', options.area.bottomRect.height > 0);
        return;
      }
      ImmersiveWindowController.updateInsets();
    };
  private static sizeListener: (size: window.Size) => void = (_size: window.Size): void => {
    ImmersiveWindowController.updateInsets();
  };
  private static titleBtnListener: (rect: window.TitleButtonRect) => void = (rect: window.TitleButtonRect): void => {
    ImmersiveWindowController.updateTitleButtonWidth(rect);
  };
  private static windowStatusListener: (status: window.WindowStatusType) => void =
    (status: window.WindowStatusType): void => {
      ImmersiveWindowController.updateWindowStatus(status);
    };

  static attach(mainWindow: window.Window, context: common.UIAbilityContext): void {
    ImmersiveWindowController.mainWindow = mainWindow;
    ImmersiveWindowController.abilityContext = context;
    ImmersiveWindowController.lastResolvedDark =
      context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    ImmersiveWindowController.lastThemeKey = '';
    try {
      ImmersiveWindowController.originalBars = mainWindow.getWindowSystemBarProperties();
    } catch (_error) {
      hilog.info(0x3200, 'LexiImmersive', 'Could not read initial system bar properties.');
    }
    AppStorage.setOrCreate<boolean>('lexiKeyboardVisible', false);
    AppStorage.setOrCreate<number>('lexiFontScale', context.config.fontSizeScale ?? 1);
    AppStorage.setOrCreate<number>('lexiTitleButtonWidth', 0);
    AppStorage.setOrCreate<number>('lexiLeftInset', 0);
    AppStorage.setOrCreate<number>('lexiRightInset', 0);
    AppStorage.setOrCreate<boolean>('lexiDecorIntegrated', false);
    AppStorage.setOrCreate<boolean>('lexiFloatingWindow', false);
    ImmersiveWindowController.updateInsets();
    try {
      mainWindow.on('avoidAreaChange', ImmersiveWindowController.avoidListener);
      ImmersiveWindowController.avoidListening = true;
    } catch (_error) {
      hilog.info(0x3200, 'LexiImmersive', 'Avoid-area monitoring unavailable.');
    }
    try {
      mainWindow.on('windowSizeChange', ImmersiveWindowController.sizeListener);
      ImmersiveWindowController.sizeListening = true;
    } catch (_error) {
      hilog.info(0x3200, 'LexiImmersive', 'Window-size monitoring unavailable.');
    }

    if (deviceInfo.deviceType === '2in1') {
      ImmersiveWindowController.integrateDecor();
    }
    ImmersiveWindowController.updateWindowStatus();
    if (canIUse('SystemCapability.Window.SessionManager')) {
      try {
        mainWindow.on('windowStatusDidChange', ImmersiveWindowController.windowStatusListener);
        ImmersiveWindowController.windowStatusListening = true;
      } catch (_statusErr) {
        ImmersiveWindowController.windowStatusListening = false;
      }
    }

    if (ImmersiveWindowController.decorButtons === undefined) {
      try {
        const btnRect: window.TitleButtonRect = mainWindow.getTitleButtonRect();
        ImmersiveWindowController.updateTitleButtonWidth(btnRect);
      } catch (_btnErr) {
        // Non-2in1/phone windows may not expose title button rect.
      }
      try {
        mainWindow.on('windowTitleButtonRectChange', ImmersiveWindowController.titleBtnListener);
        ImmersiveWindowController.titleBtnListening = true;
      } catch (_titleErr) {
        ImmersiveWindowController.titleBtnListening = false;
      }
    }

    AppStorage.setOrCreate<boolean>('lexiWindowReady', true);
  }

  static setWorkspaceVisible(visible: boolean): void {
    ImmersiveWindowController.showingWorkspace = visible;
    const win: window.Window | null = ImmersiveWindowController.mainWindow;
    if (win === null || ImmersiveWindowController.decorButtons === undefined) {
      return;
    }
    try {
      win.setWindowDecorHeight(visible ? WORKSPACE_DECOR_HEIGHT : PAGE_DECOR_HEIGHT);
      ImmersiveWindowController.updateTitleButtonWidth(win.getTitleButtonRect());
    } catch (_err) {
      ImmersiveWindowController.restoreDecor();
    }
  }

  static onConfigurationUpdate(config: Configuration): void {
    if (config.fontSizeScale !== undefined) {
      AppStorage.setOrCreate<number>('lexiFontScale', config.fontSizeScale);
    }
    if (config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK ||
      config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT) {
      const isDark: boolean = config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
      ImmersiveWindowController.themeGeneration += 1;
      ImmersiveWindowController.updateDecorButtonTheme(isDark);
      ImmersiveWindowController.scheduleSystemBarUpdate(isDark);
    }
  }

  private static updateWindowStatus(status?: window.WindowStatusType): void {
    const win: window.Window | null = ImmersiveWindowController.mainWindow;
    if (win === null || !canIUse('SystemCapability.Window.SessionManager')) {
      return;
    }
    try {
      const resolved: window.WindowStatusType = status ?? win.getWindowStatus();
      if (deviceInfo.deviceType === 'tablet' &&
        (resolved === window.WindowStatusType.FLOATING || resolved === window.WindowStatusType.MAXIMIZE)) {
        ImmersiveWindowController.integrateDecor();
      } else if (deviceInfo.deviceType === 'tablet' &&
        resolved === window.WindowStatusType.FULL_SCREEN &&
        ImmersiveWindowController.decorButtons !== undefined) {
        ImmersiveWindowController.restoreDecor();
      }
      AppStorage.setOrCreate<boolean>('lexiFloatingWindow', resolved === window.WindowStatusType.FLOATING);
      ImmersiveWindowController.updateInsets();
    } catch (_err) {
      // ignore
    }
  }

  private static integrateDecor(): void {
    const win: window.Window | null = ImmersiveWindowController.mainWindow;
    if (win === null || ImmersiveWindowController.decorButtons !== undefined ||
      !canIUse('SystemCapability.Window.SessionManager')) {
      return;
    }
    try {
      if (!win.getWindowDecorVisible()) {
        return;
      }
      ImmersiveWindowController.decorHeight = win.getWindowDecorHeight();
      ImmersiveWindowController.decorButtons = win.getDecorButtonStyle();
      if (!ImmersiveWindowController.titleBtnListening) {
        win.on('windowTitleButtonRectChange', ImmersiveWindowController.titleBtnListener);
        ImmersiveWindowController.titleBtnListening = true;
      }
      win.setWindowDecorHeight(
        ImmersiveWindowController.showingWorkspace ? WORKSPACE_DECOR_HEIGHT : PAGE_DECOR_HEIGHT
      );
      win.setWindowDecorVisible(false);
      ImmersiveWindowController.updateTitleButtonWidth(win.getTitleButtonRect());
      ImmersiveWindowController.updateDecorButtonTheme(ImmersiveWindowController.lastResolvedDark);
      AppStorage.setOrCreate<boolean>('lexiDecorIntegrated', true);
    } catch (_err) {
      ImmersiveWindowController.restoreDecor();
    }
  }

  private static updateDecorButtonTheme(isDark: boolean): void {
    ImmersiveWindowController.lastResolvedDark = isDark;
    const win: window.Window | null = ImmersiveWindowController.mainWindow;
    if (win === null || ImmersiveWindowController.decorButtons === undefined) {
      return;
    }
    try {
      win.setDecorButtonStyle({
        colorMode: isDark
          ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK
          : ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT
      });
    } catch (_err) {
      ImmersiveWindowController.restoreDecor();
    }
  }

  private static restoreDecor(): void {
    const win: window.Window | null = ImmersiveWindowController.mainWindow;
    if (win === null || ImmersiveWindowController.decorButtons === undefined) {
      AppStorage.setOrCreate<boolean>('lexiDecorIntegrated', false);
      return;
    }
    if (ImmersiveWindowController.titleBtnListening) {
      try {
        win.off('windowTitleButtonRectChange', ImmersiveWindowController.titleBtnListener);
      } catch (_err) {}
      ImmersiveWindowController.titleBtnListening = false;
    }
    try { win.setWindowDecorHeight(ImmersiveWindowController.decorHeight); } catch (_err) {}
    try { win.setDecorButtonStyle(ImmersiveWindowController.decorButtons); } catch (_err) {}
    try { win.setWindowDecorVisible(true); } catch (_err) {}
    ImmersiveWindowController.decorButtons = undefined;
    AppStorage.setOrCreate<boolean>('lexiDecorIntegrated', false);
    AppStorage.setOrCreate<number>('lexiTitleButtonWidth', 0);
  }

  private static updateTitleButtonWidth(rect: window.TitleButtonRect): void {
    if (rect === undefined || rect === null) {
      return;
    }
    // TitleButtonRect width and right are already expressed in vp (unlike window.Rect).
    const widthVp: number = Number(rect.width ?? 0);
    const rightVp: number = Number(rect.right ?? 0);
    AppStorage.setOrCreate<number>('lexiTitleButtonWidth', widthVp > 0 ? Math.max(0, widthVp + rightVp) : 0);
  }

  private static updateInsets(): void {
    const mainWindow: window.Window | null = ImmersiveWindowController.mainWindow;
    if (mainWindow === null) {
      return;
    }
    try {
      const system: window.AvoidArea = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const cutout: window.AvoidArea = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT);
      const indicator: window.AvoidArea = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      const props: window.WindowProperties = mainWindow.getWindowProperties();
      const windowHeight: number = props.windowRect.height;
      const windowWidth: number = props.windowRect.width;
      const top: number = Math.max(
        system.topRect.height > 0 ? system.topRect.top + system.topRect.height : 0,
        cutout.topRect.height > 0 ? cutout.topRect.top + cutout.topRect.height : 0
      );
      const bottom: number = Math.max(
        system.bottomRect.height > 0 ? windowHeight - system.bottomRect.top : 0,
        cutout.bottomRect.height > 0 ? windowHeight - cutout.bottomRect.top : 0,
        indicator.bottomRect.height > 0 ? windowHeight - indicator.bottomRect.top : 0
      );
      const left: number = Math.max(
        system.leftRect.width > 0 ? system.leftRect.left + system.leftRect.width : 0,
        cutout.leftRect.width > 0 ? cutout.leftRect.left + cutout.leftRect.width : 0
      );
      const right: number = Math.max(
        system.rightRect.width > 0 ? windowWidth - system.rightRect.left : 0,
        cutout.rightRect.width > 0 ? windowWidth - cutout.rightRect.left : 0
      );
      const uiContext = mainWindow.getUIContext();
      AppStorage.setOrCreate<number>('lexiTopInset', uiContext.px2vp(Math.max(0, top)));
      AppStorage.setOrCreate<number>('lexiBottomInset', uiContext.px2vp(Math.max(0, bottom)));
      AppStorage.setOrCreate<number>('lexiLeftInset', uiContext.px2vp(Math.max(0, left)));
      AppStorage.setOrCreate<number>('lexiRightInset', uiContext.px2vp(Math.max(0, right)));
      if (windowWidth > 0) {
        AppStorage.setOrCreate<number>('lexiWindowWidthVp', uiContext.px2vp(windowWidth));
      }
      if (windowHeight > 0) {
        AppStorage.setOrCreate<number>('lexiWindowHeightVp', uiContext.px2vp(windowHeight));
      }
    } catch (_error) {
      hilog.warn(0x3200, 'LexiImmersive', 'Could not refresh system and cutout insets.');
    }
  }

  private static scheduleSystemBarUpdate(isDark: boolean): void {
    if (ImmersiveWindowController.mainWindow === null || deviceInfo.deviceType === '2in1') {
      return;
    }
    ImmersiveWindowController.pendingBarDark = isDark;
    if (!ImmersiveWindowController.barUpdateInFlight) {
      ImmersiveWindowController.flushSystemBarUpdate();
    }
  }

  private static flushSystemBarUpdate(): void {
    const mainWindow: window.Window | null = ImmersiveWindowController.mainWindow;
    const targetDark: boolean | null = ImmersiveWindowController.pendingBarDark;
    if (mainWindow === null || targetDark === null || deviceInfo.deviceType === '2in1') {
      ImmersiveWindowController.barUpdateInFlight = false;
      ImmersiveWindowController.pendingBarDark = null;
      return;
    }
    ImmersiveWindowController.pendingBarDark = null;
    ImmersiveWindowController.barUpdateInFlight = true;
    const contentColor: string = targetDark ? '#FFFFFFFF' : '#FF1C1C1E';
    mainWindow.setWindowSystemBarProperties({
      statusBarColor: '#00000000',
      navigationBarColor: '#00000000',
      statusBarContentColor: contentColor,
      navigationBarContentColor: contentColor,
      enableStatusBarAnimation: false,
      enableNavigationBarAnimation: false
    }).then((): void => {
      ImmersiveWindowController.barUpdateInFlight = false;
      if (ImmersiveWindowController.pendingBarDark !== null) {
        ImmersiveWindowController.flushSystemBarUpdate();
      }
    }).catch((): void => {
      ImmersiveWindowController.barUpdateInFlight = false;
      ImmersiveWindowController.lastThemeKey = '';
      hilog.warn(0x3200, 'LexiImmersive', 'System bar appearance could not be updated.');
      if (ImmersiveWindowController.pendingBarDark !== null) {
        ImmersiveWindowController.flushSystemBarUpdate();
      }
    });
  }

  // A new accent or system appearance still updates the bars, without rebuilding the whole window.
  static applyColorMode(context: common.UIAbilityContext, mode: ThemeModeKind): boolean {
    if (ImmersiveWindowController.appliedColorMode === mode) { return true; }
    const requested: ConfigurationConstant.ColorMode = mode === 'dark'
      ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK
      : (mode === 'light'
        ? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT
        : ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    try {
      context.getApplicationContext().setColorMode(requested);
      ImmersiveWindowController.appliedColorMode = mode;
      return true;
    } catch (_error) {
      hilog.warn(0x3200, 'LexiImmersive', 'Could not apply color mode. Retrying on the next theme update.');
      return false;
    }
  }

  static applyTheme(mode: ThemeModeKind, isDark: boolean, pageColor: string): void {
    const mainWindow: window.Window | null = ImmersiveWindowController.mainWindow;
    const context: common.UIAbilityContext | null = ImmersiveWindowController.abilityContext;
    if (mainWindow === null || context === null) {
      return;
    }
    const themeKey: string = `${mode}_${isDark}_${pageColor}`;
    if (ImmersiveWindowController.lastThemeKey === themeKey) {
      return;
    }
    ImmersiveWindowController.lastThemeKey = themeKey;
    ImmersiveWindowController.themeGeneration += 1;
    const gen: number = ImmersiveWindowController.themeGeneration;
    try {
      if (!ImmersiveWindowController.applyColorMode(context, mode)) {
        ImmersiveWindowController.lastThemeKey = '';
        return;
      }
      if (ImmersiveWindowController.themeGeneration !== gen) {
        return;
      }
      ImmersiveWindowController.updateDecorButtonTheme(isDark);
      ImmersiveWindowController.scheduleSystemBarUpdate(isDark);
    } catch (_error) {
      ImmersiveWindowController.lastThemeKey = '';
    }
  }

  static detach(): void {
    const mainWindow: window.Window | null = ImmersiveWindowController.mainWindow;
    ImmersiveWindowController.restoreDecor();
    ImmersiveWindowController.showingWorkspace = false;
    if (mainWindow !== null) {
      if (ImmersiveWindowController.avoidListening) {
        try {
          mainWindow.off('avoidAreaChange', ImmersiveWindowController.avoidListener);
        } catch (_error) {
          hilog.info(0x3200, 'LexiImmersive', 'Avoid-area listener already released.');
        }
      }
      if (ImmersiveWindowController.sizeListening) {
        try {
          mainWindow.off('windowSizeChange', ImmersiveWindowController.sizeListener);
        } catch (_error) {
          hilog.info(0x3200, 'LexiImmersive', 'Window-size listener already released.');
        }
      }
      if (ImmersiveWindowController.titleBtnListening) {
        try {
          mainWindow.off('windowTitleButtonRectChange', ImmersiveWindowController.titleBtnListener);
        } catch (_error) {
          hilog.info(0x3200, 'LexiImmersive', 'Title-button listener already released.');
        }
      }
      if (ImmersiveWindowController.windowStatusListening) {
        try {
          mainWindow.off('windowStatusDidChange', ImmersiveWindowController.windowStatusListener);
        } catch (_error) {
          hilog.info(0x3200, 'LexiImmersive', 'Window-status listener already released.');
        }
      }
      try {
        const bars: window.SystemBarProperties | null = ImmersiveWindowController.originalBars;
        if (bars !== null && deviceInfo.deviceType !== '2in1') {
          mainWindow.setWindowSystemBarProperties(bars).catch((): void => {});
        }
      } catch (_error) {
        hilog.info(0x3200, 'LexiImmersive', 'Window already released during immersion cleanup.');
      }
    }
    try {
      ImmersiveWindowController.abilityContext?.getApplicationContext()
        .setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch (_error) {
      // ignore
    }
    ImmersiveWindowController.appliedColorMode = null;
    AppStorage.setOrCreate<boolean>('lexiKeyboardVisible', false);
    AppStorage.setOrCreate<boolean>('lexiWindowReady', false);
    AppStorage.setOrCreate<boolean>('lexiDecorIntegrated', false);
    AppStorage.setOrCreate<boolean>('lexiFloatingWindow', false);
    AppStorage.setOrCreate<number>('lexiTitleButtonWidth', 0);
    AppStorage.setOrCreate<number>('lexiLeftInset', 0);
    AppStorage.setOrCreate<number>('lexiRightInset', 0);
    ImmersiveWindowController.mainWindow = null;
    ImmersiveWindowController.abilityContext = null;
    ImmersiveWindowController.originalBars = null;
    ImmersiveWindowController.barUpdateInFlight = false;
    ImmersiveWindowController.pendingBarDark = null;
    ImmersiveWindowController.avoidListening = false;
    ImmersiveWindowController.sizeListening = false;
    ImmersiveWindowController.titleBtnListening = false;
    ImmersiveWindowController.windowStatusListening = false;
  }
}
