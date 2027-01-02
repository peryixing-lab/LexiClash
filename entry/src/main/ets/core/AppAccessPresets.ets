import { AppAccessControl } from './AppAccessControl';
import type { AppAccessItem } from './CoreProtocol';

export type LexiAppPresetCategoryId =
  'all' | 'social' | 'finance' | 'media' | 'shopping' | 'tools' | 'system';
export type LexiAppPresetItemCategory =
  'social' | 'finance' | 'media' | 'shopping' | 'tools' | 'system';

export interface LexiAppPresetCategoryMeta {
  id: LexiAppPresetCategoryId;
  labelZh: string;
  labelEn: string;
}

export interface LexiAppPresetItem {
  bundleName: string;
  appNameZh: string;
  appNameEn: string;
  category: LexiAppPresetItemCategory;
  featured?: boolean;
  keywords?: string;
}

export interface LexiBundleExtractResult {
  bundleName: string;
  suggestedLabel: string;
  fromScreenshot: boolean;
}

export class AppAccessPresets {
  static readonly CATEGORIES: LexiAppPresetCategoryMeta[] = [
    { id: 'all', labelZh: '全部', labelEn: 'All' },
    { id: 'social', labelZh: '社交通讯', labelEn: 'Social' },
    { id: 'finance', labelZh: '支付银行', labelEn: 'Finance' },
    { id: 'media', labelZh: '影音阅读', labelEn: 'Media' },
    { id: 'shopping', labelZh: '购物出行', labelEn: 'Life & Travel' },
    { id: 'tools', labelZh: '办公工具', labelEn: 'Tools' },
    { id: 'system', labelZh: '系统应用', labelEn: 'System' }
  ];

  static readonly PRESETS: LexiAppPresetItem[] = [
    // Social & communication
    { bundleName: 'com.tencent.wechat', appNameZh: '微信', appNameEn: 'WeChat', category: 'social', featured: true, keywords: 'wx weixin 聊天 社交' },
    { bundleName: 'com.tencent.mqq', appNameZh: 'QQ', appNameEn: 'QQ', category: 'social', featured: true, keywords: 'tencent 聊天' },
    { bundleName: 'com.xingin.xhs_hos', appNameZh: '小红书', appNameEn: 'RedNote', category: 'social', featured: true, keywords: 'xhs xiaohongshu' },
    { bundleName: 'com.sina.weibo.stage', appNameZh: '微博', appNameEn: 'Weibo', category: 'social', featured: true, keywords: 'wb sina' },
    { bundleName: 'com.tencent.wework.hmos', appNameZh: '企业微信', appNameEn: 'WeCom', category: 'social', featured: true, keywords: 'wework qywx 办公' },
    { bundleName: 'com.ss.feishu', appNameZh: '飞书', appNameEn: 'Lark / Feishu', category: 'social', keywords: 'lark 办公' },
    { bundleName: 'com.dingtalk.hmos', appNameZh: '钉钉', appNameEn: 'DingTalk', category: 'social', keywords: 'dd 办公' },
    { bundleName: 'com.tencent.meeting.app', appNameZh: '腾讯会议', appNameEn: 'Tencent Meeting', category: 'social', keywords: 'wemeet meeting 会议' },
    { bundleName: 'com.zhihu.harmony', appNameZh: '知乎', appNameEn: 'Zhihu', category: 'social', featured: true, keywords: 'zh 问答 社区' },

    // Finance & banking
    { bundleName: 'com.alipay.mobile.client', appNameZh: '支付宝', appNameEn: 'Alipay', category: 'finance', featured: true, keywords: 'zfb 支付' },
    { bundleName: 'com.unionpay.hmos.wallet', appNameZh: '云闪付', appNameEn: 'UnionPay', category: 'finance', featured: true, keywords: 'ysf 银联 支付' },
    { bundleName: 'com.huawei.hmos.wallet', appNameZh: '华为钱包', appNameEn: 'Huawei Wallet', category: 'finance', keywords: 'wallet 支付 nfc' },
    { bundleName: 'com.cmbchina.harmony', appNameZh: '招商银行', appNameEn: 'CMB Bank', category: 'finance', featured: true, keywords: 'cmb 招行 银行' },
    { bundleName: 'com.icbc.harmonyclient', appNameZh: '中国工商银行', appNameEn: 'ICBC', category: 'finance', featured: true, keywords: 'icbc 工行 银行' },
    { bundleName: 'com.ccb.harmony', appNameZh: '中国建设银行', appNameEn: 'CCB', category: 'finance', keywords: 'ccb 建行 银行' },
    { bundleName: 'com.abchina.harmony', appNameZh: '中国农业银行', appNameEn: 'ABC Bank', category: 'finance', keywords: 'abc 农行 银行' },
    { bundleName: 'com.boc.bocsoft.mbs.personal', appNameZh: '中国银行', appNameEn: 'Bank of China', category: 'finance', keywords: 'boc 中行 银行' },
    { bundleName: 'com.bankcomm.harmony', appNameZh: '交通银行', appNameEn: 'Bank of Communications', category: 'finance', keywords: 'bocom 交行 银行' },
    { bundleName: 'com.psbc.mbank.hm', appNameZh: '邮储银行', appNameEn: 'PSBC', category: 'finance', keywords: 'psbc 邮政 银行' },

    // Media, music & reading
    { bundleName: 'yylx.danmaku.bili', appNameZh: '哔哩哔哩', appNameEn: 'Bilibili', category: 'media', featured: true, keywords: 'b站 bili 视频' },
    { bundleName: 'com.ss.hm.ugc.aweme', appNameZh: '抖音', appNameEn: 'Douyin', category: 'media', featured: true, keywords: 'dy 短视频' },
    { bundleName: 'com.kuaishou.hmapp', appNameZh: '快手', appNameEn: 'Kuaishou', category: 'media', keywords: 'ks 短视频' },
    { bundleName: 'com.tencent.videohm', appNameZh: '腾讯视频', appNameEn: 'Tencent Video', category: 'media', featured: true, keywords: 'txsp 视频' },
    { bundleName: 'com.qiyi.video.hmy', appNameZh: '爱奇艺', appNameEn: 'iQIYI', category: 'media', keywords: 'aqy iqiyi 视频' },
    { bundleName: 'com.youku.next', appNameZh: '优酷视频', appNameEn: 'Youku', category: 'media', keywords: 'yk 视频' },
    { bundleName: 'com.mgtv.hm', appNameZh: '芒果TV', appNameEn: 'Mango TV', category: 'media', keywords: 'mgtv 视频' },
    { bundleName: 'com.netease.cloudmusic.hm', appNameZh: '网易云音乐', appNameEn: 'NetEase Music', category: 'media', featured: true, keywords: 'wyy 音乐' },
    { bundleName: 'com.tencent.hm.qqmusic', appNameZh: 'QQ音乐', appNameEn: 'QQ Music', category: 'media', featured: true, keywords: 'qqmusic 音乐' },
    { bundleName: 'com.kugou.hmmusic', appNameZh: '酷狗音乐', appNameEn: 'Kugou Music', category: 'media', keywords: 'kg 音乐' },
    { bundleName: 'com.ximalaya.ting.xmharmony', appNameZh: '喜马拉雅', appNameEn: 'Ximalaya', category: 'media', keywords: 'xmly 听书 播客' },
    { bundleName: 'com.tencent.weread.hmos', appNameZh: '微信读书', appNameEn: 'WeChat Read', category: 'media', keywords: 'wxds 阅读' },
    { bundleName: 'com.dragon.read.next', appNameZh: '番茄免费小说', appNameEn: 'Fanqie Novel', category: 'media', keywords: 'fq 小说 阅读' },
    { bundleName: 'com.ss.hm.article.news', appNameZh: '今日头条', appNameEn: 'Toutiao', category: 'media', keywords: 'jrtt 资讯 新闻' },

    // Shopping, local life & travel
    { bundleName: 'com.taobao.taobao4hmos', appNameZh: '淘宝', appNameEn: 'Taobao', category: 'shopping', featured: true, keywords: 'tb 购物 电商' },
    { bundleName: 'com.jd.hm.mall', appNameZh: '京东', appNameEn: 'JD.com', category: 'shopping', featured: true, keywords: 'jd 购物 电商' },
    { bundleName: 'com.xunmeng.pinduoduo.hos', appNameZh: '拼多多', appNameEn: 'Pinduoduo', category: 'shopping', featured: true, keywords: 'pdd 购物 电商' },
    { bundleName: 'com.taobao.idlefish4hmos', appNameZh: '闲鱼', appNameEn: 'Idlefish', category: 'shopping', keywords: 'xy 二手 购物' },
    { bundleName: 'com.shizhuang.duapp.hmos', appNameZh: '得物', appNameEn: 'Dewu', category: 'shopping', keywords: 'dw 毒 购物' },
    { bundleName: 'com.sankuai.hmeituan', appNameZh: '美团', appNameEn: 'Meituan', category: 'shopping', featured: true, keywords: 'mt 外卖 本地' },
    { bundleName: 'me.ele.hmos', appNameZh: '饿了么', appNameEn: 'Ele.me', category: 'shopping', keywords: 'elm 外卖' },
    { bundleName: 'com.sankuai.dianping', appNameZh: '大众点评', appNameEn: 'Dianping', category: 'shopping', keywords: 'dzdp 美食 团购' },
    { bundleName: 'com.amap.hmapp', appNameZh: '高德地图', appNameEn: 'Amap', category: 'shopping', featured: true, keywords: 'gd 导航 地图' },
    { bundleName: 'com.baidu.hmmap', appNameZh: '百度地图', appNameEn: 'Baidu Maps', category: 'shopping', keywords: 'bddt 导航 地图' },
    { bundleName: 'com.sdu.didi.hmos.psnger', appNameZh: '滴滴出行', appNameEn: 'DiDi', category: 'shopping', featured: true, keywords: 'dd 打车 出行' },
    { bundleName: 'com.ctrip.harmonynext', appNameZh: '携程旅行', appNameEn: 'Trip.com / Ctrip', category: 'shopping', keywords: 'xc 机票 酒店' },
    { bundleName: 'com.chinarailway.ticketingHM', appNameZh: '铁路12306', appNameEn: 'Railway 12306', category: 'shopping', featured: true, keywords: '12306 火车 高铁' },
    { bundleName: 'com.cainiao.harmony', appNameZh: '菜鸟', appNameEn: 'Cainiao', category: 'shopping', keywords: 'cn 快递 物流' },
    { bundleName: 'com.sf.harmony', appNameZh: '顺丰速运', appNameEn: 'SF Express', category: 'shopping', keywords: 'sf 快递 物流' },

    // Office, AI & utilities
    { bundleName: 'cn.wps.mobileoffice.hap', appNameZh: 'WPS Office', appNameEn: 'WPS Office', category: 'tools', featured: true, keywords: 'wps 文档 办公' },
    { bundleName: 'com.baidu.baiduapp', appNameZh: '百度', appNameEn: 'Baidu', category: 'tools', keywords: 'bd 搜索' },
    { bundleName: 'com.quark.ohosbrowser', appNameZh: '夸克', appNameEn: 'Quark', category: 'tools', featured: true, keywords: 'kk 浏览器 网盘' },
    { bundleName: 'com.tencent.mtthm', appNameZh: 'QQ浏览器', appNameEn: 'QQ Browser', category: 'tools', keywords: 'qqllq 浏览器' },
    { bundleName: 'com.baidu.netdisk.hmos', appNameZh: '百度网盘', appNameEn: 'Baidu Netdisk', category: 'tools', keywords: 'bdwp 云盘' },
    { bundleName: 'com.larus.nova.hm', appNameZh: '豆包', appNameEn: 'Doubao', category: 'tools', featured: true, keywords: 'db ai 助手' },

    // HarmonyOS built-in apps
    { bundleName: 'com.huawei.hmos.browser', appNameZh: '华为浏览器', appNameEn: 'Huawei Browser', category: 'system', featured: true, keywords: 'hw 浏览器' },
    { bundleName: 'com.huawei.hmsapp.appgallery', appNameZh: '应用市场', appNameEn: 'AppGallery', category: 'system', featured: true, keywords: 'hw 商店 下载' },
    { bundleName: 'com.huawei.hmos.email', appNameZh: '电子邮件', appNameEn: 'Huawei Email', category: 'system', keywords: 'hw mail 邮箱' },
    { bundleName: 'com.huawei.hmos.photos', appNameZh: '图库', appNameEn: 'Gallery', category: 'system', keywords: 'hw 相册 照片' },
    { bundleName: 'com.huawei.hmos.himovie', appNameZh: '华为视频', appNameEn: 'Huawei Video', category: 'system', keywords: 'hw 视频' },
    { bundleName: 'com.huawei.hmos.music', appNameZh: '华为音乐', appNameEn: 'Huawei Music', category: 'system', keywords: 'hw 音乐' },
    { bundleName: 'com.huawei.hmsapp.books', appNameZh: '华为阅读', appNameEn: 'Huawei Books', category: 'system', keywords: 'hw 书城 阅读' },
    { bundleName: 'com.huawei.hmos.health', appNameZh: '运动健康', appNameEn: 'Huawei Health', category: 'system', keywords: 'hw 手表 健康' },
    { bundleName: 'com.huawei.hmos.meetime', appNameZh: '畅连', appNameEn: 'MeeTime', category: 'system', keywords: 'hw 通话 消息' },
    { bundleName: 'com.huawei.hmos.clouddrive', appNameZh: '云空间', appNameEn: 'Cloud Drive', category: 'system', keywords: 'hw 云盘 备份' },
    { bundleName: 'com.huawei.hmos.filemanager', appNameZh: '文件管理', appNameEn: 'Files', category: 'system', keywords: 'hw 文件' },
    { bundleName: 'com.huawei.hmos.notepad', appNameZh: '备忘录', appNameEn: 'Notepad', category: 'system', keywords: 'hw 笔记' },
    { bundleName: 'com.huawei.hmos.hinote', appNameZh: '华为笔记', appNameEn: 'Huawei Notes', category: 'system', keywords: 'hw 手写 笔记' },
    { bundleName: 'com.huawei.hmsapp.totemweather', appNameZh: '天气', appNameEn: 'Weather', category: 'system', keywords: 'hw weather' },
    { bundleName: 'com.huawei.hmos.calendar', appNameZh: '日历', appNameEn: 'Calendar', category: 'system', keywords: 'hw 日程' },
    { bundleName: 'com.huawei.hmos.vassistant', appNameZh: '小艺', appNameEn: 'Celia', category: 'system', keywords: 'hw ai 语音 助手' },
    { bundleName: 'com.huawei.hmos.settings', appNameZh: '系统设置', appNameEn: 'Settings', category: 'system', keywords: 'hw 设置' }
  ];

  static domesticPresets(): LexiAppPresetItem[] {
    return AppAccessPresets.PRESETS.filter(
      (item: LexiAppPresetItem): boolean => item.category !== 'system'
    );
  }

  static featuredPresets(): LexiAppPresetItem[] {
    return AppAccessPresets.PRESETS.filter(
      (item: LexiAppPresetItem): boolean => item.featured === true
    );
  }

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
        !item.appNameEn.toLowerCase().includes(kw) &&
        !(item.keywords !== undefined && item.keywords.toLowerCase().includes(kw))) {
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
