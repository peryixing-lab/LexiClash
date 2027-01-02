import type { ProfileSubscriptionModel } from './CoreProtocol';
import { localDateTime } from '../common/LocalTime';

// Keep local edits separate from the last sync, which also controls auto-update scheduling.
export class ProfileSummary {
  static kind(profile: ProfileSubscriptionModel, en: boolean): string {
    if (profile.sourceType === 'url') { return en ? 'Remote' : '远程'; }
    if (profile.sourceType === 'custom') { return en ? 'Custom' : '自定义'; }
    return en ? 'Local' : '本地';
  }

  static dashboardCounts(profile: ProfileSubscriptionModel | null, en: boolean): string {
    if (!profile) { return en ? 'Import a subscription or a local file' : '可导入订阅链接或本地配置文件'; }
    // The runtime node list also contains entries for groups and built-in routes.
    const groups: number = profile.groupsCount;
    const nodes: number = profile.proxiesCount;
    if (!en) { return groups + ' 个策略组 · ' + nodes + ' 个节点'; }
    return groups + (groups === 1 ? ' group' : ' groups') + ' · ' + nodes + (nodes === 1 ? ' node' : ' nodes');
  }

  static dateTime(ms: number): string {
    return localDateTime(ms);
  }

  static hasUsage(profile: ProfileSubscriptionModel | null): boolean {
    if (!profile) { return false; }
    // Older profiles had no flag and displayed usage when a total was present.
    return profile.usageReported ?? (profile.totalBytes > 0 || profile.usedUploadBytes + profile.usedDownloadBytes > 0);
  }

  static interval(minutes: number, en: boolean): string {
    return minutes > 0 ? String(minutes / 60) + (en ? 'h' : ' 小时') : '—';
  }

  static nextSync(profile: ProfileSubscriptionModel): number {
    if (profile.sourceType !== 'url' || !profile.autoUpdate ||
      !profile.lastUpdatedTimestamp || profile.lastUpdatedTimestamp <= 0) { return 0; }
    return profile.lastUpdatedTimestamp + Math.max(60, profile.autoUpdateIntervalMinutes || 1440) * 60000;
  }

  static expired(profile: ProfileSubscriptionModel, now: number = Date.now()): boolean {
    return profile.expireTimestamp > 0 && profile.expireTimestamp * 1000 <= now;
  }

  static subtitle(profile: ProfileSubscriptionModel, en: boolean, now: number = Date.now()): string {
    const updated: number = profile.lastUpdatedTimestamp ?? 0;
    const edited: boolean = (profile.lastEditedTimestamp ?? 0) > updated;
    const stamp: number = edited ? profile.lastEditedTimestamp ?? 0 : updated;
    const ago: number = Math.max(0, Math.floor((now - stamp) / 60000));
    let time: string = '';
    if (stamp > 0) {
      if (ago < 1) { time = en ? 'Just now' : '刚刚'; }
      else if (ago < 60) { time = ago + (en ? 'm ago' : ' 分钟前'); }
      else if (ago < 1440) { time = Math.floor(ago / 60) + (en ? 'h ago' : ' 小时前'); }
      else { time = Math.floor(ago / 1440) + (en ? 'd ago' : ' 天前'); }
      if (edited) { time += en ? ' (edited)' : '编辑'; }
      else if (profile.lastUpdatedText?.includes('代理')) { time += en ? ' (proxy)' : '（代理）'; }
    } else {
      time = en ? 'Update time unknown' : '更新时间未知';
    }
    if (!(profile.expireTimestamp > 0)) { return time; }
    return time + ' · ' + ProfileSummary.expiry(profile, en, now);
  }

  static expiry(profile: ProfileSubscriptionModel, en: boolean, now: number = Date.now()): string {
    if (!(profile.expireTimestamp > 0)) { return ProfileSummary.kind(profile, en); }
    const left: number = profile.expireTimestamp * 1000 - now;
    if (left <= 0) { return en ? 'Expired' : '已到期'; }
    if (left < 3600000) { return en ? '<1h left' : '不足 1 小时到期'; }
    if (left < 86400000) { return Math.floor(left / 3600000) + (en ? 'h left' : ' 小时后到期'); }
    return Math.floor(left / 86400000) + (en ? 'd left' : ' 天后到期');
  }
}
