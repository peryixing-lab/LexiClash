import { deviceInfo } from '@kit.BasicServicesKit';
import { LengthMetrics, uiMaterial } from '@kit.ArkUI';
import { LexiMotion } from './LexiMotion';
import { FlClashColorPalette } from './ThemeManager';

// Centralized HarmonyOS API 26+ Immersive Light (uiMaterial) style & cache engine.
// Navigation supplies the gradual blur behind the transparent title container;
// interactive chrome controls, floating dock, sheets, dialogs, and Select menus
// share one capability probe, low-power tier fallback, and bounded instance cache.
export class ImmersiveTitleStyle {
  private static readonly MAX_CACHE_ENTRIES: number = 64;
  private static supported: boolean | undefined = undefined;
  private static lowPower: boolean | undefined = undefined;
  private static materials: Map<string, uiMaterial.ImmersiveMaterial> =
    new Map<string, uiMaterial.ImmersiveMaterial>();

  static isSupported(): boolean {
    if (ImmersiveTitleStyle.supported === undefined) {
      try {
        if (!deviceInfo.apiAvailable('26.0.0')) {
          ImmersiveTitleStyle.supported = false;
        } else {
          ImmersiveTitleStyle.supported = uiMaterial.isImmersiveMaterialSupported();
        }
      } catch (_error) {
        ImmersiveTitleStyle.supported = false;
      }
    }
    return ImmersiveTitleStyle.supported;
  }

  static isLowPower(): boolean {
    if (ImmersiveTitleStyle.lowPower === undefined) {
      if (!ImmersiveTitleStyle.isSupported()) {
        ImmersiveTitleStyle.lowPower = false;
      } else {
        try {
          ImmersiveTitleStyle.lowPower =
            uiMaterial.getGlobalMaterialLevel() === uiMaterial.MaterialLevel.SMOOTH;
        } catch (_error) {
          ImmersiveTitleStyle.lowPower = false;
        }
      }
    }
    return ImmersiveTitleStyle.lowPower;
  }

  static isEnabled(enabled?: boolean): boolean {
    const preference: boolean = enabled !== undefined
      ? enabled
      : AppStorage.get<boolean>('lexiLiquidGlass') !== false;
    return preference && ImmersiveTitleStyle.isSupported();
  }

  static canColorInvert(enabled: boolean): boolean {
    return ImmersiveTitleStyle.isEnabled(enabled) && !ImmersiveTitleStyle.isLowPower();
  }

  static emptyMaterial(): uiMaterial.Material | undefined {
    try {
      if (!deviceInfo.apiAvailable('26.0.0')) {
        return undefined;
      }
      return uiMaterial.Material.empty;
    } catch (_error) {
      return undefined;
    }
  }

  static withAlpha(hex: string, alphaHex: string): string {
    if (!hex.startsWith('#') || hex.length !== 7) {
      return hex;
    }
    return `#${alphaHex}${hex.substring(1)}`;
  }

  private static scaleHex(hex: string, factor: number): string {
    if (!hex.startsWith('#') || hex.length !== 7) {
      return hex;
    }
    const r: number = Math.max(0, Math.min(255, Math.round(parseInt(hex.substring(1, 3), 16) * factor)));
    const g: number = Math.max(0, Math.min(255, Math.round(parseInt(hex.substring(3, 5), 16) * factor)));
    const b: number = Math.max(0, Math.min(255, Math.round(parseInt(hex.substring(5, 7), 16) * factor)));
    const rHex: string = r.toString(16).padStart(2, '0');
    const gHex: string = g.toString(16).padStart(2, '0');
    const bHex: string = b.toString(16).padStart(2, '0');
    return `#${rHex}${gHex}${bHex}`;
  }

  private static cachedImmersive(
    cacheKey: string,
    options: uiMaterial.ImmersiveOptions
  ): uiMaterial.ImmersiveMaterial {
    const cached: uiMaterial.ImmersiveMaterial | undefined = ImmersiveTitleStyle.materials.get(cacheKey);
    if (cached !== undefined) {
      return cached;
    }
    if (ImmersiveTitleStyle.materials.size >= ImmersiveTitleStyle.MAX_CACHE_ENTRIES) {
      ImmersiveTitleStyle.materials.clear();
    }
    const material: uiMaterial.ImmersiveMaterial = new uiMaterial.ImmersiveMaterial(options);
    ImmersiveTitleStyle.materials.set(cacheKey, material);
    return material;
  }

  static background(palette: FlClashColorPalette, enabled: boolean, active: boolean = false): ResourceColor {
    if (ImmersiveTitleStyle.isEnabled(enabled)) {
      return Color.Transparent;
    }
    return active ? palette.primary : palette.card;
  }

  static foreground(palette: FlClashColorPalette, enabled: boolean, active: boolean = false): ResourceColor {
    if (active) {
      return palette.onPrimary;
    }
    if (ImmersiveTitleStyle.canColorInvert(enabled)) {
      return $r('sys.color.font_primary');
    }
    return palette.onSurface;
  }

  static iconForeground(palette: FlClashColorPalette, enabled: boolean, active: boolean = false): ResourceColor {
    if (active) {
      return palette.onPrimary;
    }
    if (ImmersiveTitleStyle.canColorInvert(enabled)) {
      return $r('sys.color.icon_primary');
    }
    return palette.onSurface;
  }

  static pressEffect(
    enabled: boolean,
    reduceMotion: boolean,
    kind: 'icon' | 'button' | 'row' = 'button'
  ): ClickEffect | null {
    if (reduceMotion) {
      return null;
    }
    if (ImmersiveTitleStyle.isEnabled(enabled) && !ImmersiveTitleStyle.isLowPower()) {
      return null;
    }
    return LexiMotion.press(false, kind);
  }

  static material(
    palette: FlClashColorPalette,
    enabled: boolean,
    active: boolean = false,
    reduceMotion: boolean = false
  ): uiMaterial.Material | undefined {
    if (!ImmersiveTitleStyle.isEnabled(enabled)) {
      return ImmersiveTitleStyle.emptyMaterial();
    }
    if (ImmersiveTitleStyle.isLowPower()) {
      const solidHex: string = active ? palette.primary : palette.card;
      return ImmersiveTitleStyle.cachedImmersive(`title_low_${solidHex}`, {
        style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
        materialColor: solidHex,
        colorInvert: false,
        interactive: false,
        applyShadow: true,
        lightEffect: null
      });
    }
    let tint: string;
    if (active) {
      const darkTextOnPrimary: boolean = palette.onPrimary.toUpperCase() !== '#FFFFFF';
      const baseHex: string = darkTextOnPrimary
        ? palette.primary
        : ImmersiveTitleStyle.scaleHex(palette.primary, palette.isDark ? 0.80 : 0.88);
      tint = ImmersiveTitleStyle.withAlpha(baseHex, palette.isDark ? 'BA' : 'BF');
    } else {
      tint = ImmersiveTitleStyle.withAlpha(palette.card, palette.isDark ? '5C' : '4A');
    }
    const lightColor: string = active ? palette.onPrimary : palette.primary;
    const interactive: boolean = !reduceMotion;
    const invert: boolean = !active;
    const cacheKey: string = `title_${tint}_${lightColor}_${interactive ? 1 : 0}_${invert ? 1 : 0}`;
    return ImmersiveTitleStyle.cachedImmersive(cacheKey, {
      style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
      materialColor: tint,
      colorInvert: invert,
      interactive: interactive,
      applyShadow: true,
      lightEffect: { color: lightColor }
    });
  }

  static searchMaterial(palette: FlClashColorPalette, enabled: boolean): uiMaterial.Material | undefined {
    if (!ImmersiveTitleStyle.isEnabled(enabled)) {
      return ImmersiveTitleStyle.emptyMaterial();
    }
    if (ImmersiveTitleStyle.isLowPower()) {
      return ImmersiveTitleStyle.cachedImmersive(`search_low_${palette.card}`, {
        style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
        materialColor: palette.card,
        colorInvert: false,
        interactive: false,
        applyShadow: true,
        lightEffect: null
      });
    }
    const tint: string = ImmersiveTitleStyle.withAlpha(palette.card, palette.isDark ? '52' : '47');
    return ImmersiveTitleStyle.cachedImmersive(`search_${tint}`, {
      style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
      materialColor: tint,
      colorInvert: false,
      interactive: false,
      applyShadow: true,
      lightEffect: null
    });
  }

  static dockMaterial(
    palette: FlClashColorPalette,
    reduceMotion: boolean = false
  ): uiMaterial.ImmersiveMaterial | undefined {
    if (!ImmersiveTitleStyle.isSupported()) {
      return undefined;
    }
    if (ImmersiveTitleStyle.isLowPower()) {
      return ImmersiveTitleStyle.cachedImmersive(`dock_low_${palette.floating}`, {
        style: uiMaterial.ImmersiveStyle.THIN,
        materialColor: palette.floating,
        colorInvert: false,
        interactive: false,
        applyShadow: true,
        lightEffect: null
      });
    }
    const tint: string = ImmersiveTitleStyle.withAlpha(palette.floating, palette.isDark ? '4D' : '40');
    const interactive: boolean = !reduceMotion;
    const cacheKey: string = `dock_${tint}_${palette.primary}_${interactive ? 1 : 0}`;
    return ImmersiveTitleStyle.cachedImmersive(cacheKey, {
      style: uiMaterial.ImmersiveStyle.THIN,
      materialColor: tint,
      colorInvert: false,
      interactive: interactive,
      applyShadow: true,
      lightEffect: { color: palette.primary }
    });
  }

  static dockMaskColor(palette: FlClashColorPalette): string {
    return ImmersiveTitleStyle.withAlpha(palette.page, palette.isDark ? 'A6' : 'B8');
  }

  static dockedGlassColor(palette: FlClashColorPalette): string {
    return ImmersiveTitleStyle.withAlpha(palette.floating, palette.isDark ? '88' : 'A8');
  }

  static sheetMaterial(palette: FlClashColorPalette, enabled?: boolean): uiMaterial.Material | undefined {
    if (!ImmersiveTitleStyle.isEnabled(enabled)) {
      return undefined;
    }
    if (ImmersiveTitleStyle.isLowPower()) {
      return ImmersiveTitleStyle.cachedImmersive(`sheet_low_${palette.card}`, {
        style: uiMaterial.ImmersiveStyle.ULTRA_THICK,
        materialColor: palette.card,
        colorInvert: false,
        interactive: false,
        applyShadow: true,
        lightEffect: null
      });
    }
    const tint: string = ImmersiveTitleStyle.withAlpha(palette.card, palette.isDark ? '9E' : '94');
    return ImmersiveTitleStyle.cachedImmersive(`sheet_${tint}`, {
      style: uiMaterial.ImmersiveStyle.ULTRA_THICK,
      materialColor: tint,
      colorInvert: false,
      interactive: false,
      applyShadow: true,
      lightEffect: null
    });
  }

  static dialogMaterial(palette: FlClashColorPalette, enabled?: boolean): uiMaterial.Material | undefined {
    if (!ImmersiveTitleStyle.isEnabled(enabled)) {
      return ImmersiveTitleStyle.emptyMaterial();
    }
    if (ImmersiveTitleStyle.isLowPower()) {
      return ImmersiveTitleStyle.cachedImmersive(`dialog_low_${palette.card}`, {
        style: uiMaterial.ImmersiveStyle.ULTRA_THICK,
        materialColor: palette.card,
        colorInvert: false,
        interactive: false,
        applyShadow: true,
        lightEffect: null
      });
    }
    const tint: string = ImmersiveTitleStyle.withAlpha(palette.card, palette.isDark ? 'A6' : '99');
    return ImmersiveTitleStyle.cachedImmersive(`dialog_${tint}_${palette.primary}`, {
      style: uiMaterial.ImmersiveStyle.ULTRA_THICK,
      materialColor: tint,
      colorInvert: false,
      interactive: false,
      applyShadow: true,
      lightEffect: { color: palette.primary }
    });
  }

  static selectBackground(palette: FlClashColorPalette, enabled: boolean): ResourceColor {
    if (ImmersiveTitleStyle.isEnabled(enabled)) {
      return Color.Transparent;
    }
    return palette.block;
  }

  static selectMaterial(
    palette: FlClashColorPalette,
    enabled: boolean,
    reduceMotion: boolean = false
  ): uiMaterial.Material | undefined {
    if (!ImmersiveTitleStyle.isEnabled(enabled)) {
      return ImmersiveTitleStyle.emptyMaterial();
    }
    if (ImmersiveTitleStyle.isLowPower()) {
      return ImmersiveTitleStyle.cachedImmersive(`select_low_${palette.block}`, {
        style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
        materialColor: palette.block,
        colorInvert: false,
        interactive: false,
        applyShadow: false,
        lightEffect: null
      });
    }
    const tint: string = ImmersiveTitleStyle.withAlpha(palette.block, palette.isDark ? '66' : '52');
    const interactive: boolean = !reduceMotion;
    const cacheKey: string = `select_${tint}_${palette.primary}_${interactive ? 1 : 0}`;
    return ImmersiveTitleStyle.cachedImmersive(cacheKey, {
      style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
      materialColor: tint,
      colorInvert: false,
      interactive: interactive,
      applyShadow: false,
      lightEffect: { color: palette.primary }
    });
  }

  static menuMaterial(palette: FlClashColorPalette, enabled: boolean): uiMaterial.Material | undefined {
    if (!ImmersiveTitleStyle.isEnabled(enabled)) {
      return ImmersiveTitleStyle.emptyMaterial();
    }
    if (ImmersiveTitleStyle.isLowPower()) {
      return ImmersiveTitleStyle.cachedImmersive(`menu_low_${palette.floating}`, {
        style: uiMaterial.ImmersiveStyle.THICK,
        materialColor: palette.floating,
        colorInvert: false,
        interactive: false,
        applyShadow: true,
        lightEffect: null
      });
    }
    const tint: string = ImmersiveTitleStyle.withAlpha(palette.floating, palette.isDark ? '99' : '8C');
    return ImmersiveTitleStyle.cachedImmersive(`menu_${tint}_${palette.primary}`, {
      style: uiMaterial.ImmersiveStyle.THICK,
      materialColor: tint,
      colorInvert: false,
      interactive: false,
      applyShadow: true,
      lightEffect: { color: palette.primary }
    });
  }

  static controlMaterial(enabled: boolean): uiMaterial.Material | undefined {
    if (ImmersiveTitleStyle.isEnabled(enabled)) {
      return undefined;
    }
    return ImmersiveTitleStyle.emptyMaterial();
  }

  static scrim(palette: FlClashColorPalette): string {
    return ImmersiveTitleStyle.withAlpha(palette.page, palette.isDark ? '99' : 'A6');
  }

  static scrimMid(palette: FlClashColorPalette): string {
    return ImmersiveTitleStyle.withAlpha(palette.page, palette.isDark ? '4D' : '52');
  }

  static scrimTransparent(palette: FlClashColorPalette): string {
    return ImmersiveTitleStyle.withAlpha(palette.page, '00');
  }

  static titleTheme(palette: FlClashColorPalette): CustomTheme {
    return { colors: { compBackgroundGray: palette.page } };
  }

  static titleBarOptions(immersiveEnabled: boolean, scrollUnderTitle: boolean): NavigationTitleOptions {
    const useScrollEffect: boolean = ImmersiveTitleStyle.isEnabled(immersiveEnabled) && scrollUnderTitle;
    return {
      barStyle: BarStyle.STACK,
      backgroundColor: useScrollEffect ? undefined : Color.Transparent,
      scrollEffectOptions: useScrollEffect
        ? {
          scrollEffectType: ScrollEffectType.GRADUAL_BLUR,
          blurEffectiveStartOffset: LengthMetrics.vp(0),
          blurEffectiveEndOffset: LengthMetrics.vp(8)
        }
        : undefined,
      systemMaterial: useScrollEffect ? undefined : ImmersiveTitleStyle.emptyMaterial()
    };
  }
}
