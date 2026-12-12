import { AppAccessControl } from './AppAccessControl';
import type { AppAccessItem } from './CoreProtocol';

export type LexiAppPresetCategoryId = 'all' | 'social' | 'finance' | 'media' | 'system';
export type LexiAppPresetItemCategory = 'social' | 'finance' | 'media' | 'system';

export interface LexiAppPresetItem {
  bundleName: string;
  appNameZh: string;
  appNameEn: string;
  category: LexiAppPresetItemCategory;
}

export interface LexiBundleExtractResult {
  bundleName: string;
  suggestedLabel: string;
  fromScreenshot: boolean;
}

export class AppAccessPresets {
  static readonly PRESETS: LexiAppPresetItem[] = [
    // Social & communication
    { bundleName: 'com.tencent.wechat', appNameZh: '微信', appNameEn: 'WeChat', category: 'social' },
    { bundleName: 'com.tencent.mqq', appNameZh: 'QQ', appNameEn: 'QQ', category: 'social' },
    { bundleName: 'com.xingin.xhs_hos', appNameZh: '小红书', appNameEn: 'RedNote', category: 'social' },
    { bundleName: 'com.sina.weibo.stage', appNameZh: '微博', appNameEn: 'Weibo', category: 'social' },
    { bundleName: 'com.ss.feishu', appNameZh: '飞书', appNameEn: 'Lark / Feishu', category: 'social' },
    { bundleName: 'com.dingtalk.hmos', appNameZh: '钉钉', appNameEn: 'DingTalk', category: 'social' },
    // Finance & banking
    { bundleName: 'com.alipay.mobile.client', appNameZh: '支付宝', appNameEn: 'Alipay', category: 'finance' },
    { bundleName: 'com.unionpay.hmos.wallet', appNameZh: '云闪付', appNameEn: 'UnionPay', category: 'finance' },
    { bundleName: 'com.cmbchina.harmony', appNameZh: '招商银行', appNameEn: 'CMB Bank', category: 'finance' },
    { bundleName: 'com.icbc.harmonyclient', appNameZh: '中国工商银行', appNameEn: 'ICBC', category: 'finance' },
    { bundleName: 'com.ccb.harmony', appNameZh: '中国建设银行', appNameEn: 'CCB', category: 'finance' },
    { bundleName: 'com.huawei.hmos.wallet', appNameZh: '华为钱包', appNameEn: 'Huawei Wallet', category: 'finance' },
    // Media, shopping & travel
    { bundleName: 'yylx.danmaku.bili', appNameZh: '哔哩哔哩', appNameEn: 'Bilibili', category: 'media' },
    { bundleName: 'com.ss.hm.ugc.aweme', appNameZh: '抖音', appNameEn: 'Douyin', category: 'media' },
    { bundleName: 'com.netease.cloudmusic.hm', appNameZh: '网易云音乐', appNameEn: 'NetEase Music', category: 'media' },
    { bundleName: 'com.taobao.taobao4hmos', appNameZh: '淘宝', appNameEn: 'Taobao', category: 'media' },
    { bundleName: 'com.jd.hm.mall', appNameZh: '京东', appNameEn: 'JD.com', category: 'media' },
    { bundleName: 'com.sankuai.hmeituan', appNameZh: '美团', appNameEn: 'Meituan', category: 'media' },
    { bundleName: 'com.amap.hmapp', appNameZh: '高德地图', appNameEn: 'Amap', category: 'media' },
    { bundleName: 'com.ctrip.harmonynext', appNameZh: '携程旅行', appNameEn: 'Trip.com / Ctrip', category: 'media' },
    { bundleName: 'com.chinarailway.ticketingHM', appNameZh: '铁路12306', appNameEn: 'Railway 12306', category: 'media' },
    // HarmonyOS built-in apps
    { bundleName: 'com.huawei.hmos.browser', appNameZh: '华为浏览器', appNameEn: 'Huawei Browser', category: 'system' },
    { bundleName: 'com.huawei.hmsapp.appgallery', appNameZh: '应用市场', appNameEn: 'AppGallery', category: 'system' },
    { bundleName: 'com.huawei.hmos.email', appNameZh: '电子邮件', appNameEn: 'Huawei Email', category: 'system' },
    { bundleName: 'com.huawei.hmos.photos', appNameZh: '图库', appNameEn: 'Gallery', category: 'system' },
    { bundleName: 'com.huawei.hmos.himovie', appNameZh: '华为视频', appNameEn: 'Huawei Video', category: 'system' },
    { bundleName: 'com.huawei.hmos.music', appNameZh: '华为音乐', appNameEn: 'Huawei Music', category: 'system' }
  ];

  static listByCategory(category: LexiAppPresetCategoryId, keyword: string = ''): LexiAppPresetItem[] {
    const kw: string = keyword.trim().toLowerCase();
    const out: LexiAppPresetItem[] = [];
    for (let i: number = 0; i < AppAccessPresets.PRESETS.length; i++) {
      const item: LexiAppPresetItem = AppAccessPresets.PRESETS[i];
      if (category !== 'all' && item.category !== category) {
        continue;
      }
      if (kw.length > 0 &&
        !item.bundleName.toLowerCase().includes(kw) &&
        !item.appNameZh.toLowerCase().includes(kw) &&
        !item.appNameEn.toLowerCase().includes(kw)) {
        continue;
      }
      out.push(item);
    }
    return out;
  }

  static findPreset(bundleName: string): LexiAppPresetItem | null {
    const clean: string = bundleName.trim();
    for (let i: number = 0; i < AppAccessPresets.PRESETS.length; i++) {
      if (AppAccessPresets.PRESETS[i].bundleName === clean) {
        return AppAccessPresets.PRESETS[i];
      }
    }
    return null;
  }

  static displayName(item: LexiAppPresetItem, english: boolean): string {
    return english ? item.appNameEn : item.appNameZh;
  }

  private static safeDecode(raw: string): string {
    try {
      return decodeURIComponent(raw);
    } catch (_err) {
      return raw;
    }
  }

  /**
   * Extracts a HarmonyOS bundleName from either:
   * - a screenshot URI / filename: `Screenshot_20261212_102030_com.tencent.wechat.png`
   * - a raw bundleName string: `com.tencent.wechat`
   * - a freeform text line containing a bundleName
   */
  static extractBundleFromText(raw: string, english: boolean = false): LexiBundleExtractResult | null {
    const decoded: string = AppAccessPresets.safeDecode(raw).trim();
    if (decoded.length === 0) {
      return null;
    }
    // Check filename segment first (handles `file://media/Photo/.../Screenshot_..._com.foo.bar.png`).
    const lastSlash: number = Math.max(decoded.lastIndexOf('/'), decoded.lastIndexOf('\\'));
    const tailSegment: string = lastSlash >= 0 ? decoded.substring(lastSlash + 1) : decoded;
    const withoutQuery: string = tailSegment.split('?')[0].split('#')[0];
    const withoutExt: string = withoutQuery.replace(/\.(png|jpe?g|webp|heic|heif|bmp|gif)$/i, '');
    const screenshotMatch: RegExpExecArray | null =
      /(?:^|.*[_-])([A-Za-z][A-Za-z0-9]*(?:\.[A-Za-z][A-Za-z0-9_]*){1,8})$/.exec(withoutExt);
    if (screenshotMatch !== null) {
      const candidate: string = screenshotMatch[1];
      if (AppAccessControl.isBundleName(candidate)) {
        const preset: LexiAppPresetItem | null = AppAccessPresets.findPreset(candidate);
        return {
          bundleName: candidate,
          suggestedLabel: preset !== null ? AppAccessPresets.displayName(preset, english) : '',
          fromScreenshot: withoutQuery !== withoutExt || /screenshot/i.test(withoutExt)
        };
      }
    }
    if (AppAccessControl.isBundleName(decoded)) {
      const preset: LexiAppPresetItem | null = AppAccessPresets.findPreset(decoded);
      return {
        bundleName: decoded,
        suggestedLabel: preset !== null ? AppAccessPresets.displayName(preset, english) : '',
        fromScreenshot: false
      };
    }
    // Fallback: locate a dotted bundle token anywhere in the string.
    const tokenRegex: RegExp = /\b([A-Za-z][A-Za-z0-9_]*(?:\.[A-Za-z][A-Za-z0-9_]*){2,8})\b/g;
    let match: RegExpExecArray | null = tokenRegex.exec(decoded);
    while (match !== null) {
      const token: string = match[1].replace(/\.(png|jpe?g|webp|heic|heif|bmp|gif)$/i, '');
      if (AppAccessControl.isBundleName(token)) {
        const preset: LexiAppPresetItem | null = AppAccessPresets.findPreset(token);
        return {
          bundleName: token,
          suggestedLabel: preset !== null ? AppAccessPresets.displayName(preset, english) : '',
          fromScreenshot: false
        };
      }
      match = tokenRegex.exec(decoded);
    }
    return null;
  }

  /**
   * Parses a multi-line text list (`bundleName # App Label` or plain bundleNames)
   * or exported JSON array into validated preset entries for batch import.
   */
  static parseBatchText(raw: string, english: boolean = false): LexiAppPresetItem[] {
    const trimmed: string = raw.trim();
    if (trimmed.length === 0) {
      return [];
    }
    const results: LexiAppPresetItem[] = [];
    const seen: Set<string> = new Set<string>();
    const appendCandidate = (bundle: string, label: string): void => {
      const cleanBundle: string = bundle.trim();
      if (!AppAccessControl.isBundleName(cleanBundle) || seen.has(cleanBundle) ||
        results.length >= AppAccessControl.MAX_APPS) {
        return;
      }
      seen.add(cleanBundle);
      const preset: LexiAppPresetItem | null = AppAccessPresets.findPreset(cleanBundle);
      const cleanLabel: string = label.trim().slice(0, 64);
      results.push({
        bundleName: cleanBundle,
        appNameZh: cleanLabel.length > 0 ? cleanLabel : (preset !== null ? preset.appNameZh : cleanBundle),
        appNameEn: cleanLabel.length > 0 ? cleanLabel : (preset !== null ? preset.appNameEn : cleanBundle),
        category: preset !== null ? preset.category : 'social'
      });
    };

    if (trimmed.startsWith('[') || trimmed.startsWith('{')) {
      try {
        const parsed: Object = JSON.parse(trimmed) as Object;
        const list: Object[] = Array.isArray(parsed)
          ? (parsed as Object[])
          : (Array.isArray((parsed as Record<string, Object>)['apps'])
            ? ((parsed as Record<string, Object>)['apps'] as Object[])
            : []);
        for (let i: number = 0; i < list.length; i++) {
          const item: Object = list[i];
          if (typeof item === 'string') {
            appendCandidate(item, '');
          } else if (item !== null && typeof item === 'object') {
            const obj: Record<string, Object> = item as Record<string, Object>;
            appendCandidate(String(obj['bundleName'] ?? ''), String(obj['appName'] ?? ''));
          }
        }
        if (results.length > 0) {
          return results;
        }
      } catch (_jsonErr) {
        // Fall through to line-based parsing.
      }
    }

    const lines: string[] = trimmed.split(/\r?\n/);
    for (let i: number = 0; i < lines.length; i++) {
      const line: string = lines[i].trim();
      if (line.length === 0 || line.startsWith('#')) {
        continue;
      }
      const hashIdx: number = line.indexOf('#');
      const left: string = (hashIdx >= 0 ? line.substring(0, hashIdx) : line).trim();
      const right: string = (hashIdx >= 0 ? line.substring(hashIdx + 1) : '').trim();
      const extracted: LexiBundleExtractResult | null = AppAccessPresets.extractBundleFromText(left, english);
      if (extracted !== null) {
        appendCandidate(extracted.bundleName, right.length > 0 ? right : extracted.suggestedLabel);
      }
    }
    return results;
  }

  static exportEntriesText(entries: AppAccessItem[]): string {
    const lines: string[] = ['# Yueying App Routing List (bundleName # label)'];
    for (let i: number = 0; i < entries.length; i++) {
      const item: AppAccessItem = entries[i];
      if (!AppAccessControl.isBundleName(item.bundleName)) {
        continue;
      }
      const label: string = item.appName.trim();
      if (label.length > 0 && label !== item.bundleName) {
        lines.push(`${item.bundleName} # ${label}`);
      } else {
        lines.push(item.bundleName);
      }
    }
    return lines.join('\n');
  }
}
