import { LengthMetrics, uiMaterial } from '@kit.ArkUI';
import { FlClashColorPalette } from './ThemeManager';

// Like LexiNote's title chips, keep native material on the controls themselves.
// Navigation supplies the gradual blur behind the transparent title container.
export class ImmersiveTitleStyle {
  private static supported: boolean | undefined = undefined;
  private static materials: Map<string, uiMaterial.ImmersiveMaterial> =
    new Map<string, uiMaterial.ImmersiveMaterial>();

  static isSupported(): boolean {
    if (ImmersiveTitleStyle.supported === undefined) {
      try {
        ImmersiveTitleStyle.supported = uiMaterial.isImmersiveMaterialSupported();
      } catch (error) {
        ImmersiveTitleStyle.supported = false;
      }
    }
    return ImmersiveTitleStyle.supported;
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

  static background(palette: FlClashColorPalette, enabled: boolean, active: boolean = false): ResourceColor {
    if (enabled && ImmersiveTitleStyle.isSupported()) {
      return Color.Transparent;
    }
    return active ? palette.primary : palette.card;
  }

  static foreground(palette: FlClashColorPalette, _enabled: boolean, active: boolean = false): string {
    return active ? palette.onPrimary : palette.onSurface;
  }

  static material(palette: FlClashColorPalette, enabled: boolean, active: boolean = false): uiMaterial.Material {
    if (!enabled || !ImmersiveTitleStyle.isSupported()) {
      return uiMaterial.Material.empty;
    }
    let tint: string;
    if (active) {
      const darkTextOnPrimary: boolean = palette.onPrimary.toUpperCase() !== '#FFFFFF';
      const baseHex: string = darkTextOnPrimary
        ? palette.primary
        : ImmersiveTitleStyle.scaleHex(palette.primary, palette.isDark ? 0.78 : 0.88);
      tint = '#D9' + baseHex.substring(1);
    } else {
      tint = (palette.isDark ? '#CC' : '#38') + palette.card.substring(1);
    }
    const lightColor: string = active ? palette.onPrimary : palette.primary;
    const cacheKey: string = `${tint}_${lightColor}`;
    const cached: uiMaterial.ImmersiveMaterial | undefined = ImmersiveTitleStyle.materials.get(cacheKey);
    if (cached !== undefined) {
      return cached;
    }
    const material: uiMaterial.ImmersiveMaterial = new uiMaterial.ImmersiveMaterial({
      style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
      materialColor: tint,
      interactive: true,
      applyShadow: true,
      lightEffect: { color: lightColor }
    });
    ImmersiveTitleStyle.materials.set(cacheKey, material);
    return material;
  }

  static scrim(palette: FlClashColorPalette): string {
    return (palette.isDark ? '#E6' : '#E6') + palette.page.substring(1);
  }

  static scrimTransparent(palette: FlClashColorPalette): string {
    return '#00' + palette.page.substring(1);
  }

  static titleTheme(palette: FlClashColorPalette): CustomTheme {
    return { colors: { compBackgroundGray: palette.page } };
  }

  static titleBarOptions(immersiveEnabled: boolean, scrollUnderTitle: boolean): NavigationTitleOptions {
    return {
      barStyle: BarStyle.STACK,
      backgroundColor: Color.Transparent,
      scrollEffectOptions: immersiveEnabled && scrollUnderTitle
        ? {
          scrollEffectType: ScrollEffectType.GRADUAL_BLUR,
          blurEffectiveStartOffset: LengthMetrics.vp(8),
          blurEffectiveEndOffset: LengthMetrics.vp(32)
        }
        : undefined,
      systemMaterial: immersiveEnabled && scrollUnderTitle ? undefined : uiMaterial.Material.empty
    };
  }
}
