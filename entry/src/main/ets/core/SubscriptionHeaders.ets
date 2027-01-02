import { buffer } from '@kit.ArkTS';
import { LogPrivacy } from './LogPrivacy';

export interface SubscriptionMetadata {
  uploadBytes: number;
  downloadBytes: number;
  totalBytes: number;
  expireTimestamp: number;
  usageReported?: boolean;
  suggestedLabel?: string;
  suggestedIntervalMinutes?: number;
}

// Provider hints are informational. Never change the user's schedule or name from a response header.
export class SubscriptionHeaders {
  private static header(raw: Object, name: string): string {
    const entries: Record<string, Object> = raw as Record<string, Object>;
    for (const key of Object.keys(raw)) {
      if (key.toLowerCase() !== name) { continue; }
      let value: Object = entries[key];
      if (Array.isArray(value)) {
        if (value.length !== 1) { return ''; }
        value = value[0];
      }
      if (typeof value === 'number' && Number.isSafeInteger(value)) { return String(value); }
      if (typeof value !== 'string' || value.length > 4096 || /[\r\n\x00]/.test(value)) { return ''; }
      return value.trim();
    }
    return '';
  }

  static safeLabel(raw: string): string {
    if (typeof raw !== 'string' || /[\x00-\x1f\x7f-\x9f\u200b-\u200f\u2028-\u202e\u2060-\u206f\ufeff\ufffd]/.test(raw)) {
      return '';
    }
    const label: string = raw.trim();
    if (!label || label.length > 80 || label === '.' || label === '..' || /[\\/@?#=]/.test(label) ||
      /^[a-z0-9_-]{32,}$/i.test(label) || LogPrivacy.sanitize(label) !== label) { return ''; }
    return label;
  }

  // Only explicit, whole-hour suggestions from one hour to one year are actionable.
  static validInterval(minutes: number): boolean {
    return Number.isInteger(minutes) && minutes >= 60 && minutes <= 365 * 1440 && minutes % 60 === 0;
  }

  private static title(value: string): string {
    if (!/^base64:/i.test(value)) { return SubscriptionHeaders.safeLabel(value); }
    const encoded: string = value.slice(7).trim().replace(/-/g, '+').replace(/_/g, '/');
    if (!/^[A-Za-z0-9+/]+={0,2}$/.test(encoded) || encoded.length % 4 === 1) { return ''; }
    try {
      const padded: string = encoded + '='.repeat((4 - encoded.length % 4) % 4);
      const title: string = buffer.from(padded, 'base64').toString('utf-8');
      return SubscriptionHeaders.safeLabel(title);
    } catch (_error) { return ''; }
  }

  private static filename(disposition: string): string {
    const extended: RegExpMatchArray | null = disposition.match(/(?:^|;)\s*filename\*\s*=\s*"?UTF-8'[^']*'([^";]*)/i);
    const simple: RegExpMatchArray | null = disposition.match(/(?:^|;)\s*filename\s*=\s*(?:"([^"]*)"|([^;]+))/i);
    let value: string = '';
    if (extended) {
      try { value = decodeURIComponent(extended[1].trim()); } catch (_error) {}
    }
    if (!value && simple) { value = (simple[1] ?? simple[2] ?? '').trim(); }
    return SubscriptionHeaders.safeLabel(value.replace(/\.(?:yaml|yml|txt|conf)$/i, ''));
  }

  static parse(raw: Object): SubscriptionMetadata {
    const info: SubscriptionMetadata = {
      uploadBytes: 0, downloadBytes: 0, totalBytes: 0, expireTimestamp: 0, usageReported: false
    };
    if (!raw || typeof raw !== 'object' || Array.isArray(raw)) { return info; }
    const userInfo: string = SubscriptionHeaders.header(raw, 'subscription-userinfo');
    for (const part of userInfo.split(/[;,]/)) {
      const field: RegExpMatchArray | null = part.trim().match(/^(upload|download|total|expire)\s*=\s*(\d{1,16})$/i);
      if (!field) { continue; }
      const key: string = field[1].toLowerCase();
      const value: number = Number(field[2]);
      if (!Number.isSafeInteger(value)) { continue; }
      if (key === 'upload') { info.uploadBytes = value; info.usageReported = true; }
      if (key === 'download') { info.downloadBytes = value; info.usageReported = true; }
      if (key === 'total') { info.totalBytes = value; }
      if (key === 'expire' && value <= 253402300799) { info.expireTimestamp = value; }
    }
    if (!Number.isSafeInteger(info.uploadBytes + info.downloadBytes)) {
      info.uploadBytes = 0;
      info.downloadBytes = 0;
      info.usageReported = false;
    }
    const interval: string = SubscriptionHeaders.header(raw, 'profile-update-interval');
    if (/^\d{1,4}$/.test(interval) && SubscriptionHeaders.validInterval(Number(interval) * 60)) {
      info.suggestedIntervalMinutes = Number(interval) * 60;
    }
    const title: string = SubscriptionHeaders.title(SubscriptionHeaders.header(raw, 'profile-title')) ||
      SubscriptionHeaders.filename(SubscriptionHeaders.header(raw, 'content-disposition'));
    if (title) { info.suggestedLabel = title; }
    return info;
  }
}
