import { FlClashColorPalette, ThemeManager } from './ThemeManager';
import { ServiceProbeItem } from '../core/CoreProtocol';

export class ServicePresentation {
  static icon(iconName: string): Resource {
    if (iconName === 'google') return $r('app.media.google');
    if (iconName === 'github') return $r('app.media.github');
    if (iconName === 'openai') return $r('app.media.openai');
    if (iconName === 'claude') return $r('app.media.claude');
    if (iconName === 'youtube') return $r('app.media.youtube');
    if (iconName === 'netflix') return $r('app.media.netflix');
    if (iconName === 'spotify') return $r('app.media.spotify');
    if (iconName === 'disneyplus') return $r('app.media.disneyplus');
    if (iconName === 'gemini') return $r('app.media.gemini');
    if (iconName === 'discord') return $r('app.media.discord');
    if (iconName === 'bilibili') return $r('app.media.bilibili');
    return $r('app.media.tiktok');
  }

  static label(item: ServiceProbeItem, english: boolean): string {
    if (!item.enabled) { return english ? 'Off' : '已关闭'; }
    if (item.status === 'checking') { return english ? 'Checking…' : '检测中…'; }
    if (item.status === 'restricted') { return english ? 'Restricted' : '受限'; }
    if (item.status === 'available') {
      if (item.delayMs > 0) { return item.delayMs + ' ms'; }
      return english ? 'Available' : '可用';
    }
    if (item.delayMs > 0) { return english ? 'Unavailable' : '不可用'; }
    if (item.delayMs < 0) { return english ? 'Failed' : '检测失败'; }
    return english ? 'Pending' : '待检测';
  }

  static color(item: ServiceProbeItem, palette: FlClashColorPalette): string {
    if (!item.enabled || item.status === 'checking') { return palette.onSurfaceVariant; }
    if (item.status === 'restricted') { return palette.warn; }
    if (item.status === 'unavailable') { return item.delayMs === 0 ? palette.onSurfaceVariant : palette.error; }
    return item.delayMs > 0 ? ThemeManager.delayColor(item.delayMs, palette) : palette.ok;
  }
}
