// ThemeManager.ets — FlClash prism_ui Surface Levels, Seeded Color Scheme & I18n Engine

import { ColorStyleKind, ThemeModeKind } from '../core/CoreProtocol';

export interface SeedPresetItem {
  id: string;
  nameZh: string;
  nameEn: string;
  lightHex: string;
  darkHex: string;
  softHex: string;
  tintPageLight: string;
  tintCardLight: string;
  tintPageDark: string;
  tintCardDark: string;
}

export interface FlClashColorPalette {
  readonly isDark: boolean;
  readonly page: string;
  readonly card: string;
  readonly block: string; // tone
  readonly inset: string; // tone2
  readonly floating: string;
  readonly chrome: string;
  readonly divider: string;
  readonly cardBorder: string;
  readonly onSurface: string;
  readonly onSurfaceVariant: string;
  readonly tertiaryInk: string;
  readonly primary: string;
  readonly onPrimary: string;
  readonly primaryText: string;
  readonly primarySoft: string; // contrasting opaque selection surface
  readonly series2: string; // 45% primary over card for upload chart / core memory
  readonly scrim: string;
  readonly shadow: string;
  readonly ok: string;
  readonly okContainer: string;
  readonly onOkContainer: string;
  readonly warn: string;
  readonly warnContainer: string;
  readonly onWarnContainer: string;
  readonly error: string;
  readonly errorContainer: string;
  readonly onErrorContainer: string;
}

export class ThemeManager {
  // Components only read these colors. Resolve the contrast adjustments once per palette.
  private static readonly palettes: Map<string, FlClashColorPalette> = new Map<string, FlClashColorPalette>();

  static readonly SEED_PRESETS: SeedPresetItem[] = [
    {
      id: 'blue',
      nameZh: '经典蓝',
      nameEn: 'Ocean Blue',
      lightHex: '#0071EC',
      darkHex: '#0A84FF',
      softHex: '#3D6FB8',
      tintPageLight: '#EDF2FA',
      tintCardLight: '#FAFBFD',
      tintPageDark: '#0A0E15',
      tintCardDark: '#1A202B'
    },
    {
      id: 'amber',
      nameZh: '琥珀橙',
      nameEn: 'Sunset Amber',
      lightHex: '#F48B29',
      darkHex: '#FFAA55',
      softHex: '#B57B4C',
      tintPageLight: '#F7F1EB',
      tintCardLight: '#FDFBF8',
      tintPageDark: '#120F0B',
      tintCardDark: '#241F1A'
    },
    {
      id: 'emerald',
      nameZh: '翡翠绿',
      nameEn: 'Emerald Green',
      lightHex: '#15803D',
      darkHex: '#30D158',
      softHex: '#3D885D',
      tintPageLight: '#ECF5F0',
      tintCardLight: '#F9FCFA',
      tintPageDark: '#0A120E',
      tintCardDark: '#19261E'
    },
    {
      id: 'rose',
      nameZh: '珊瑚粉',
      nameEn: 'Coral Rose',
      lightHex: '#D81B45',
      darkHex: '#FF5A78',
      softHex: '#B85068',
      tintPageLight: '#F9EEF1',
      tintCardLight: '#FDF9FA',
      tintPageDark: '#140C0F',
      tintCardDark: '#271B20'
    },
    {
      id: 'indigo',
      nameZh: '极光紫',
      nameEn: 'Indigo Violet',
      lightHex: '#524CE0',
      darkHex: '#7D7AFF',
      softHex: '#6665B5',
      tintPageLight: '#F0EFF9',
      tintCardLight: '#FAFAFD',
      tintPageDark: '#0E0D16',
      tintCardDark: '#201E2E'
    },
    {
      id: 'cyan',
      nameZh: '冰川青',
      nameEn: 'Glacier Cyan',
      lightHex: '#0369A1',
      darkHex: '#38BDF8',
      softHex: '#3F82A6',
      tintPageLight: '#ECF5F9',
      tintCardLight: '#F8FCFD',
      tintPageDark: '#0A1115',
      tintCardDark: '#19242B'
    }
  ];

  private static byteToHex(value: number): string {
    const clamped: number = Math.max(0, Math.min(255, Math.round(value)));
    const hex: string = clamped.toString(16).toUpperCase();
    return hex.length < 2 ? '0' + hex : hex;
  }

  static hexToRgb(hex: string): number[] {
    const clean: string = hex.length === 9 ? hex.substring(3) : (hex.startsWith('#') ? hex.substring(1) : hex);
    if (clean.length !== 6) {
      return [0, 0, 0];
    }
    const r: number = parseInt(clean.substring(0, 2), 16);
    const g: number = parseInt(clean.substring(2, 4), 16);
    const b: number = parseInt(clean.substring(4, 6), 16);
    return [
      Number.isNaN(r) ? 0 : r,
      Number.isNaN(g) ? 0 : g,
      Number.isNaN(b) ? 0 : b
    ];
  }

  static luminance(hex: string): number {
    const rgb: number[] = ThemeManager.hexToRgb(hex);
    const linear: number[] = [0, 0, 0];
    for (let i = 0; i < 3; i++) {
      const c: number = rgb[i] / 255;
      linear[i] = c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
    }
    return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2];
  }

  static contrast(a: string, b: string): number {
    const la: number = ThemeManager.luminance(a);
    const lb: number = ThemeManager.luminance(b);
    const hi: number = la >= lb ? la : lb;
    const lo: number = la >= lb ? lb : la;
    return (hi + 0.05) / (lo + 0.05);
  }

  static mixHex(base: string, target: string, t: number): string {
    const a: number[] = ThemeManager.hexToRgb(base);
    const b: number[] = ThemeManager.hexToRgb(target);
    const ratio: number = Math.max(0, Math.min(1, t));
    const r: number = a[0] + (b[0] - a[0]) * ratio;
    const g: number = a[1] + (b[1] - a[1]) * ratio;
    const bl: number = a[2] + (b[2] - a[2]) * ratio;
    return '#' + ThemeManager.byteToHex(r) + ThemeManager.byteToHex(g) + ThemeManager.byteToHex(bl);
  }

  static ensureContrast(fg: string, bgs: string[], toward: string, min: number): string {
    for (let i = 0; i <= 15; i++) {
      const candidate: string = ThemeManager.mixHex(fg, toward, i * 0.04);
      let okAll: boolean = true;
      for (let j = 0; j < bgs.length; j++) {
        if (ThemeManager.contrast(candidate, bgs[j]) < min) {
          okAll = false;
          break;
        }
      }
      if (okAll) {
        return candidate;
      }
    }
    return ThemeManager.mixHex(fg, toward, 0.6);
  }

  static resolvePalette(
    themeMode: ThemeModeKind,
    seedId: string,
    colorStyle: ColorStyleKind,
    pureBlack: boolean
  ): FlClashColorPalette {
    // The window resolves automatic appearance before requesting the palette.
    const isDark: boolean = themeMode === 'dark';
    let preset: SeedPresetItem = ThemeManager.SEED_PRESETS[0];
    for (let i = 0; i < ThemeManager.SEED_PRESETS.length; i++) {
      if (ThemeManager.SEED_PRESETS[i].id === seedId) {
        preset = ThemeManager.SEED_PRESETS[i];
        break;
      }
    }

    const key: string = preset.id + '/' + colorStyle + (isDark ? (pureBlack ? '/black' : '/dark') : '/light');
    const cached: FlClashColorPalette | undefined = ThemeManager.palettes.get(key);
    if (cached !== undefined) { return cached; }

    let primaryColor: string = isDark ? preset.darkHex : preset.lightHex;
    if (colorStyle === 'soft') {
      primaryColor = preset.softHex;
    } else if (colorStyle === 'monochrome') {
      primaryColor = isDark ? '#F5F5F7' : '#1C1C1E';
    }
    // Use the same contrast floor for small filled controls as for their labels on cards.
    const onPrimaryColor: string = ThemeManager.contrast('#FFFFFF', primaryColor) >= 4.5
      ? '#FFFFFF' : (ThemeManager.contrast('#151211', primaryColor) >= 4.5 ? '#151211' : '#000000');

    let pageBg: string = isDark ? (pureBlack ? '#000000' : '#0D0D0F') : '#F2F2F7';
    let cardBg: string = isDark ? (pureBlack ? '#161618' : '#1C1C1E') : '#FFFFFF';
    const blockBg: string = isDark ? (pureBlack ? '#242426' : '#2C2C2E') : '#EFEFF4';
    const insetBg: string = isDark ? (pureBlack ? '#303033' : '#3A3A3C') : '#E5E5EA';
    const floatingBg: string = isDark ? '#242426' : '#FFFFFF';
    const chromeBg: string = isDark ? '#18181A' : '#E5E5EA';

    if (colorStyle === 'tinted') {
      pageBg = isDark ? (pureBlack ? '#000000' : preset.tintPageDark) : preset.tintPageLight;
      cardBg = isDark ? preset.tintCardDark : preset.tintCardLight;
    }

    // Test the darkest light surface / brightest dark surface, including selected controls.
    const softFill: string = ThemeManager.mixHex(cardBg, primaryColor, isDark ? 0.14 : 0.10);
    const primaryTextColor: string = ThemeManager.ensureContrast(
      primaryColor,
      [insetBg, softFill],
      isDark ? '#FFFFFF' : '#000000',
      4.5
    );

    const palette: FlClashColorPalette = {
      isDark: isDark,
      page: pageBg,
      card: cardBg,
      block: blockBg,
      inset: insetBg,
      floating: floatingBg,
      chrome: chromeBg,
      divider: isDark ? '#47545458' : '#263C3C43',
      cardBorder: isDark ? '#14FFFFFF' : '#0F000000',
      onSurface: isDark ? '#F5F5F7' : '#1C1C1E',
      onSurfaceVariant: isDark ? '#BCBCC2' : '#54545C',
      tertiaryInk: isDark ? '#66EBEBF5' : '#593C3C43',
      primary: primaryColor,
      onPrimary: onPrimaryColor,
      primaryText: primaryTextColor,
      primarySoft: softFill,
      series2: isDark ? ('#73' + primaryColor.substring(1)) : ('#66' + primaryColor.substring(1)),
      scrim: isDark ? '#8C000000' : '#66000000',
      shadow: isDark ? '#55000000' : '#1A000000',
      ok: isDark ? '#5EE09A' : '#126A43',
      okContainer: isDark ? '#173B26' : '#DCFCE7',
      onOkContainer: isDark ? '#6EE7B7' : '#15803D',
      warn: isDark ? '#FFC46B' : '#914600',
      warnContainer: isDark ? '#3D2B11' : '#FEF3C7',
      onWarnContainer: isDark ? '#FCD34D' : '#B45309',
      error: isDark ? '#FF9296' : '#B6222F',
      errorContainer: isDark ? '#3F1A1A' : '#FEE2E2',
      onErrorContainer: isDark ? '#FCA5A5' : '#B91C1C'
    };
    ThemeManager.palettes.set(key, palette);
    return palette;
  }

  static delayColor(delayMs: number, palette: FlClashColorPalette): string {
    if (delayMs < 0) {
      return palette.error;
    }
    if (delayMs === 0) {
      return palette.onSurfaceVariant;
    }
    if (delayMs < 260) {
      return palette.ok;
    }
    if (delayMs < 600) {
      return palette.primaryText;
    }
    return palette.warn;
  }

  static formatBytes(bytes: number): string {
    if (bytes <= 0) {
      return '0 B';
    }
    const units: string[] = ['B', 'KB', 'MB', 'GB', 'TB'];
    let val: number = bytes;
    let idx: number = 0;
    while (val >= 1024 && idx < units.length - 1) {
      val = val / 1024;
      idx++;
    }
    if (idx === 0) {
      return `${Math.round(val)} B`;
    }
    return `${val.toFixed(1)} ${units[idx]}`;
  }

  static formatSpeedValueAndUnit(bytesPerSec: number): string[] {
    if (bytesPerSec <= 0) {
      return ['0.0', 'KB/s'];
    }
    const kb: number = bytesPerSec / 1024;
    if (kb < 1000) {
      return [kb.toFixed(1), 'KB/s'];
    }
    const mb: number = kb / 1024;
    return [mb.toFixed(1), 'MB/s'];
  }

  static formatDurationHMS(totalSeconds: number): string {
    const hrs: number = Math.floor(totalSeconds / 3600);
    const mins: number = Math.floor((totalSeconds % 3600) / 60);
    const secs: number = Math.floor(totalSeconds % 60);
    const hStr: string = hrs < 10 ? `0${hrs}` : `${hrs}`;
    const mStr: string = mins < 10 ? `0${mins}` : `${mins}`;
    const sStr: string = secs < 10 ? `0${secs}` : `${secs}`;
    return `${hStr}:${mStr}:${sStr}`;
  }

  private static countryCode(raw: string): string {
    const code: string = raw.trim().toUpperCase();
    if (code === 'UK') { return 'GB'; }
    if (code === 'ZZ' || code === 'XX' || code === '--' || code === 'N/A' || code === 'UNKNOWN') { return ''; }
    return code;
  }

  static countryFlagEmoji(countryCode: string, countryName: string = ''): string {
    const code: string = ThemeManager.countryCode(countryCode);
    const nameLower: string = countryName.trim().toLowerCase();
    if (
      code === 'TW' ||
      code === 'TWN' ||
      nameLower.includes('taiwan') ||
      countryName.includes('台湾') ||
      countryName.includes('台灣')
    ) {
      return '\uD83C\uDDE8\uD83C\uDDF3';
    }
    if (code.length === 2) {
      const c1: number = code.charCodeAt(0);
      const c2: number = code.charCodeAt(1);
      if (c1 >= 65 && c1 <= 90 && c2 >= 65 && c2 <= 90) {
        return '\uD83C' + String.fromCharCode(0xDDE6 + (c1 - 65)) +
          '\uD83C' + String.fromCharCode(0xDDE6 + (c2 - 65));
      }
    }
    return '';
  }

  static countryDisplayName(countryCode: string, countryName: string = '', lang: string = 'zh_CN'): string {
    const code: string = ThemeManager.countryCode(countryCode);
    const rawName: string = countryName.trim();
    const nameLower: string = rawName.toLowerCase();
    const isEn: boolean = lang === 'en_US';
    if (
      code === 'TW' ||
      code === 'TWN' ||
      nameLower.includes('taiwan') ||
      rawName.includes('台湾') ||
      rawName.includes('台灣')
    ) {
      return isEn ? 'Taiwan, China' : '中国台湾';
    }
    const zhMap: Record<string, string> = {
      'CN': '中国',
      'HK': '中国香港',
      'MO': '中国澳门',
      'SG': '新加坡',
      'JP': '日本',
      'KR': '韩国',
      'US': '美国',
      'GB': '英国',
      'DE': '德国',
      'FR': '法国',
      'NL': '荷兰',
      'CA': '加拿大',
      'AU': '澳大利亚',
      'RU': '俄罗斯',
      'IN': '印度',
      'MY': '马来西亚',
      'TH': '泰国',
      'VN': '越南',
      'PH': '菲律宾',
      'ID': '印度尼西亚',
      'TR': '土耳其',
      'IT': '意大利',
      'ES': '西班牙',
      'BR': '巴西',
      'CH': '瑞士',
      'SE': '瑞典',
      'AE': '阿联酋'
    };
    const enMap: Record<string, string> = {
      'CN': 'China',
      'HK': 'Hong Kong',
      'MO': 'Macao',
      'SG': 'Singapore',
      'JP': 'Japan',
      'KR': 'South Korea',
      'US': 'United States',
      'GB': 'United Kingdom',
      'DE': 'Germany',
      'FR': 'France',
      'NL': 'Netherlands',
      'CA': 'Canada',
      'AU': 'Australia',
      'RU': 'Russia',
      'IN': 'India',
      'MY': 'Malaysia',
      'TH': 'Thailand',
      'VN': 'Vietnam',
      'PH': 'Philippines',
      'ID': 'Indonesia',
      'TR': 'Turkey',
      'IT': 'Italy',
      'ES': 'Spain',
      'BR': 'Brazil',
      'CH': 'Switzerland',
      'SE': 'Sweden',
      'AE': 'UAE'
    };
    const mapped: string | undefined = isEn ? enMap[code] : zhMap[code];
    if (mapped !== undefined && mapped.length > 0) {
      return mapped;
    }
    if (rawName.length === 0 || /^(unknown|n\/a|--|zz|xx|未知)$/i.test(rawName)) { return code; }
    return rawName;
  }

  static formatIpTypeLabel(ipType: string, lang: string): string {
    if (ipType === 'Residential') return I18n.t('residential', lang);
    if (ipType === 'DataCenter') return I18n.t('dataCenter', lang);
    if (ipType === 'Mobile') return I18n.t('mobileNetwork', lang);
    if (ipType === 'Business') return I18n.t('businessNetwork', lang);
    return I18n.t('ipTypeUnknown', lang);
  }

  static formatIpQualityLabel(qualityLevel: string, lang: string): string {
    if (qualityLevel === 'good') return I18n.t('qualityGood', lang);
    if (qualityLevel === 'risky') return I18n.t('qualityRisky', lang);
    return I18n.t('qualityNormal', lang);
  }

  static ipQualityTextColor(qualityLevel: string, palette: FlClashColorPalette): string {
    if (qualityLevel === 'good') return palette.onOkContainer;
    if (qualityLevel === 'risky') return palette.onWarnContainer;
    return palette.onSurfaceVariant;
  }

  static ipQualityBgColor(qualityLevel: string, palette: FlClashColorPalette): string {
    if (qualityLevel === 'good') return palette.okContainer;
    if (qualityLevel === 'risky') return palette.warnContainer;
    return palette.block;
  }
}

export class I18n {
  static t(key: string, lang: string): string {
    const isEn: boolean = lang === 'en_US';
    if (key === 'appName') return isEn ? 'Yueying' : '跃萤';
    if (key === 'dashboard') return isEn ? 'Dashboard' : '仪表盘';
    if (key === 'editDashboard') return isEn ? 'Edit Dashboard' : '编辑仪表盘';
    if (key === 'proxies') return isEn ? 'Proxies' : '代理';
    if (key === 'profiles') return isEn ? 'Profiles' : '配置';
    if (key === 'profile') return isEn ? 'Profile' : '配置';
    if (key === 'liveConnections') return isEn ? 'Live connections' : '实时连接';
    if (key === 'recentRequests') return isEn ? 'Recent requests' : '最近请求';
    if (key === 'dnsQueries') return isEn ? 'DNS queries' : 'DNS 查询';
    if (key === 'logs') return isEn ? 'Logs' : '日志';
    if (key === 'resources') return isEn ? 'Resources' : '外部资源';
    if (key === 'tools') return isEn ? 'Tools' : '工具';
    if (key === 'status') return isEn ? 'Status' : '状态';
    if (key === 'running') return isEn ? 'Running' : '运行中';
    if (key === 'stopped') return isEn ? 'Stopped' : '未运行';
    if (key === 'runTime') return isEn ? 'Run time' : '运行时长';
    if (key === 'organization') return isEn ? 'Organization' : '所属机构';
    if (key === 'residential') return isEn ? 'Residential' : '住宅宽带';
    if (key === 'dataCenter') return isEn ? 'DataCenter' : '数据中心';
    if (key === 'mobileNetwork') return isEn ? 'Mobile' : '移动网络';
    if (key === 'businessNetwork') return isEn ? 'Business' : '企业专线';
    if (key === 'ipTypeUnknown') return isEn ? 'Unknown Type' : '未知类型';
    if (key === 'qualityGood') return isEn ? 'Quality Good' : '质量优';
    if (key === 'qualityNormal') return isEn ? 'Standard' : '常规线路';
    if (key === 'qualityRisky') return isEn ? 'Risky' : '高风险';
    if (key === 'networkSpeed') return isEn ? 'Network speed' : '网络速度';
    if (key === 'upload') return isEn ? 'Upload' : '上传';
    if (key === 'download') return isEn ? 'Download' : '下载';
    if (key === 'peak') return isEn ? 'Peak' : '峰值';
    if (key === 'total') return isEn ? 'Total' : '总计';
    if (key === 'outboundMode') return isEn ? 'Outbound mode' : '出站模式';
    if (key === 'rule') return isEn ? 'Rule' : '规则';
    if (key === 'global') return isEn ? 'Global' : '全局';
    if (key === 'direct') return isEn ? 'Direct' : '直连';
    if (key === 'systemProxy') return isEn ? 'System proxy' : '系统代理';
    if (key === 'tun') return isEn ? 'TUN' : '虚拟网卡';
    if (key === 'intranetIp') return isEn ? 'Intranet IP' : '内网 IP';
    if (key === 'allowLan') return isEn ? 'Allow LAN' : '局域网代理';
    if (key === 'enabled') return isEn ? 'Enabled' : '已开启';
    if (key === 'disabled') return isEn ? 'Disabled' : '已关闭';
    if (key === 'daysLeft') return isEn ? 'days left' : '天后到期';
    if (key === 'used') return isEn ? 'used' : '已使用';
    if (key === 'serviceStatus') return isEn ? 'Service status' : '服务状态';
    if (key === 'memoryInfo') return isEn ? 'Memory info' : '内存信息';
    if (key === 'app') return isEn ? 'App' : '应用';
    if (key === 'core') return isEn ? 'Core' : '内核';
    if (key === 'proxyGroup') return isEn ? 'Proxy group' : '策略组';
    if (key === 'settings') return isEn ? 'Settings' : '设置';
    if (key === 'other') return isEn ? 'Other' : '其他';
    if (key === 'language') return isEn ? 'Language' : '语言';
    if (key === 'theme') return isEn ? 'Theme' : '主题与外观';
    if (key === 'accessControl') return isEn ? 'Access Control' : '分应用代理';
    if (key === 'backupRestore') return isEn ? 'Backup & Restore' : '备份与恢复';
    if (key === 'advancedConfig') return isEn ? 'Advanced Config' : '进阶与网络配置';
    if (key === 'general') return isEn ? 'General' : '常规设置';
    if (key === 'disclaimer') return isEn ? 'Disclaimer' : '免责声明';
    if (key === 'developerMode') return isEn ? 'Developer & NAPI Core' : '开发者与内核桥接';
    if (key === 'about') return (isEn ? 'About ' : '关于') + I18n.t('appName', lang);
    if (key === 'aboutDescription') return isEn
      ? 'A simple, open-source, ad-free proxy client powered by ClashMeta.'
      : '基于 ClashMeta 的多平台代理客户端，简单易用，开源无广告。';
    return key;
  }
}
