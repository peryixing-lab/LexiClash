// BackupSyncService.ets — Local encrypted/plain backup codec (PBKDF2-SHA256 + AES-256-GCM) and WebDAV client.
import { util } from '@kit.ArkTS';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { VERSION_NAME } from 'BuildProfile';

export interface LexiBackupEnvelope {
  format: string;
  schemaVersion: number;
  exportedAt: string;
  appVersion: string;
  encrypted: boolean;
  payload?: string;
  kdf?: string;
  iterations?: number;
  saltB64?: string;
  ivB64?: string;
  tagB64?: string;
  ciphertextB64?: string;
}

export interface LexiBackupDecodeResult {
  ok: boolean;
  stateJson: string;
  appVersion: string;
  exportedAt: string;
  encrypted: boolean;
  needsPassphrase: boolean;
  errorMessage: string;
}

export interface LexiWebdavConfig {
  url: string;
  username: string;
  password: string;
  remoteDir: string;
  useProxy: boolean;
}

export interface LexiWebdavResponse {
  statusCode: number;
  body: string;
}

export class BackupSyncService {
  static readonly BACKUP_FORMAT: string = 'yueying-backup';
  static readonly SCHEMA_VERSION: number = 1;
  private static readonly KDF_ITERATIONS: number = 100000;
  private static readonly AAD_TEXT: string = 'yueying-backup-v1';

  private static utf8Encode(text: string): Uint8Array {
    return new util.TextEncoder().encodeInto(text);
  }

  private static utf8Decode(bytes: Uint8Array): string {
    return util.TextDecoder.create('utf-8').decodeToString(bytes);
  }

  private static toBase64(bytes: Uint8Array): string {
    return new util.Base64Helper().encodeToStringSync(bytes);
  }

  private static fromBase64(b64: string): Uint8Array {
    return new util.Base64Helper().decodeSync(b64.trim());
  }

  private static concatBytes(first: Uint8Array | null | undefined, second: Uint8Array | null | undefined): Uint8Array {
    const a: Uint8Array = first ?? new Uint8Array(0);
    const b: Uint8Array = second ?? new Uint8Array(0);
    const out: Uint8Array = new Uint8Array(a.length + b.length);
    out.set(a, 0);
    out.set(b, a.length);
    return out;
  }

  private static async deriveAes256Key(passphrase: string, salt: Uint8Array, iterations: number): Promise<cryptoFramework.SymKey> {
    const kdf: cryptoFramework.Kdf = cryptoFramework.createKdf('PBKDF2|SHA256');
    const spec: cryptoFramework.PBKDF2Spec = {
      algName: 'PBKDF2',
      password: passphrase,
      salt: salt,
      iterations: iterations,
      keySize: 32
    };
    const derived: cryptoFramework.DataBlob = await kdf.generateSecret(spec);
    const gen: cryptoFramework.SymKeyGenerator = cryptoFramework.createSymKeyGenerator('AES256');
    return await gen.convertKey(derived);
  }

  static buildBackupFileName(encrypted: boolean, timestampMs: number = Date.now()): string {
    const d: Date = new Date(timestampMs);
    const pad = (n: number): string => (n < 10 ? `0${n}` : `${n}`);
    const stamp: string =
      `${d.getFullYear()}${pad(d.getMonth() + 1)}${pad(d.getDate())}-${pad(d.getHours())}${pad(d.getMinutes())}${pad(d.getSeconds())}`;
    return encrypted ? `yueying-backup-${stamp}.yybackup` : `yueying-backup-${stamp}.json`;
  }

  static async encodeBackup(stateJson: string, passphrase: string, appVersion: string): Promise<string> {
    const cleanPass: string = passphrase.trim();
    const exportedAt: string = new Date().toISOString();
    if (cleanPass.length === 0) {
      const plainEnvelope: LexiBackupEnvelope = {
        format: BackupSyncService.BACKUP_FORMAT,
        schemaVersion: BackupSyncService.SCHEMA_VERSION,
        exportedAt: exportedAt,
        appVersion: appVersion || VERSION_NAME,
        encrypted: false,
        payload: stateJson
      };
      return JSON.stringify(plainEnvelope, null, 2);
    }

    const rand: cryptoFramework.Random = cryptoFramework.createRandom();
    const saltBlob: cryptoFramework.DataBlob = rand.generateRandomSync(16);
    const ivBlob: cryptoFramework.DataBlob = rand.generateRandomSync(12);
    const symKey: cryptoFramework.SymKey = await BackupSyncService.deriveAes256Key(
      cleanPass,
      saltBlob.data,
      BackupSyncService.KDF_ITERATIONS
    );
    const cipher: cryptoFramework.Cipher = cryptoFramework.createCipher('AES256|GCM|PKCS7');
    const gcmSpec: cryptoFramework.GcmParamsSpec = {
      algName: 'GcmParamsSpec',
      iv: { data: ivBlob.data },
      aad: { data: BackupSyncService.utf8Encode(BackupSyncService.AAD_TEXT) },
      authTag: { data: new Uint8Array(16) }
    };
    await cipher.init(cryptoFramework.CryptoMode.ENCRYPT_MODE, symKey, gcmSpec);
    const plainBytes: Uint8Array = BackupSyncService.utf8Encode(stateJson);
    const encUpd: cryptoFramework.DataBlob = await cipher.update({ data: plainBytes });
    const encFin: cryptoFramework.DataBlob = await cipher.doFinal(null);
    const combined: Uint8Array = BackupSyncService.concatBytes(encUpd?.data, encFin?.data);
    if (combined.length < 16) {
      throw new Error('加密输出无效');
    }
    const ciphertext: Uint8Array = combined.slice(0, combined.length - 16);
    const authTag: Uint8Array = combined.slice(combined.length - 16);

    const encEnvelope: LexiBackupEnvelope = {
      format: BackupSyncService.BACKUP_FORMAT,
      schemaVersion: BackupSyncService.SCHEMA_VERSION,
      exportedAt: exportedAt,
      appVersion: appVersion || VERSION_NAME,
      encrypted: true,
      kdf: 'PBKDF2-SHA256',
      iterations: BackupSyncService.KDF_ITERATIONS,
      saltB64: BackupSyncService.toBase64(saltBlob.data),
      ivB64: BackupSyncService.toBase64(ivBlob.data),
      tagB64: BackupSyncService.toBase64(authTag),
      ciphertextB64: BackupSyncService.toBase64(ciphertext)
    };
    return JSON.stringify(encEnvelope, null, 2);
  }

  static async decodeBackup(rawText: string, passphrase: string): Promise<LexiBackupDecodeResult> {
    const trimmed: string = rawText.trim();
    if (trimmed.length === 0) {
      return {
        ok: false, stateJson: '', appVersion: '', exportedAt: '', encrypted: false,
        needsPassphrase: false, errorMessage: '备份文件内容为空'
      };
    }

    let parsedObj: Record<string, Object>;
    try {
      parsedObj = JSON.parse(trimmed) as Record<string, Object>;
    } catch (_err) {
      return {
        ok: false, stateJson: '', appVersion: '', exportedAt: '', encrypted: false,
        needsPassphrase: false, errorMessage: '备份文件不是有效的 JSON 格式'
      };
    }

    // Also allow restoring a raw un-enveloped yueying-state.json snapshot directly.
    if (parsedObj['format'] === undefined && parsedObj['version'] === 1 && Array.isArray(parsedObj['profiles'])) {
      return {
        ok: true,
        stateJson: trimmed,
        appVersion: 'legacy',
        exportedAt: '',
        encrypted: false,
        needsPassphrase: false,
        errorMessage: ''
      };
    }

    if (String(parsedObj['format'] ?? '') !== BackupSyncService.BACKUP_FORMAT) {
      return {
        ok: false, stateJson: '', appVersion: '', exportedAt: '', encrypted: false,
        needsPassphrase: false, errorMessage: '无法识别的备份格式（非跃萤备份文件）'
      };
    }

    const appVer: string = String(parsedObj['appVersion'] ?? '');
    const exportedAt: string = String(parsedObj['exportedAt'] ?? '');
    const encrypted: boolean = parsedObj['encrypted'] === true;

    if (!encrypted) {
      const payloadStr: string = typeof parsedObj['payload'] === 'string' ? String(parsedObj['payload']) : '';
      if (payloadStr.length === 0) {
        return {
          ok: false, stateJson: '', appVersion: appVer, exportedAt: exportedAt, encrypted: false,
          needsPassphrase: false, errorMessage: '备份文件缺少有效配置内容'
        };
      }
      return {
        ok: true,
        stateJson: payloadStr,
        appVersion: appVer,
        exportedAt: exportedAt,
        encrypted: false,
        needsPassphrase: false,
        errorMessage: ''
      };
    }

    const cleanPass: string = passphrase.trim();
    if (cleanPass.length === 0) {
      return {
        ok: false, stateJson: '', appVersion: appVer, exportedAt: exportedAt, encrypted: true,
        needsPassphrase: true, errorMessage: '该备份已加密，请先填写解密口令'
      };
    }

    try {
      const saltB64: string = String(parsedObj['saltB64'] ?? '');
      const ivB64: string = String(parsedObj['ivB64'] ?? '');
      const tagB64: string = String(parsedObj['tagB64'] ?? '');
      const ciphertextB64: string = String(parsedObj['ciphertextB64'] ?? '');
      const iterations: number = Math.max(10000, Math.min(500000, Number(parsedObj['iterations'] ?? BackupSyncService.KDF_ITERATIONS)));
      if (saltB64.length === 0 || ivB64.length === 0 || tagB64.length === 0 || ciphertextB64.length === 0) {
        return {
          ok: false, stateJson: '', appVersion: appVer, exportedAt: exportedAt, encrypted: true,
          needsPassphrase: false, errorMessage: '加密备份字段不完整，文件可能已损坏'
        };
      }
      const saltBytes: Uint8Array = BackupSyncService.fromBase64(saltB64);
      const ivBytes: Uint8Array = BackupSyncService.fromBase64(ivB64);
      const tagBytes: Uint8Array = BackupSyncService.fromBase64(tagB64);
      const cipherBytes: Uint8Array = BackupSyncService.fromBase64(ciphertextB64);

      const symKey: cryptoFramework.SymKey = await BackupSyncService.deriveAes256Key(cleanPass, saltBytes, iterations);
      const cipher: cryptoFramework.Cipher = cryptoFramework.createCipher('AES256|GCM|PKCS7');
      const gcmSpec: cryptoFramework.GcmParamsSpec = {
        algName: 'GcmParamsSpec',
        iv: { data: ivBytes },
        aad: { data: BackupSyncService.utf8Encode(BackupSyncService.AAD_TEXT) },
        authTag: { data: tagBytes }
      };
      await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, symKey, gcmSpec);
      const decUpd: cryptoFramework.DataBlob = await cipher.update({ data: cipherBytes });
      const decFin: cryptoFramework.DataBlob = await cipher.doFinal(null);
      const plainBytes: Uint8Array = BackupSyncService.concatBytes(decUpd?.data, decFin?.data);
      const plainText: string = BackupSyncService.utf8Decode(plainBytes);
      return {
        ok: true,
        stateJson: plainText,
        appVersion: appVer,
        exportedAt: exportedAt,
        encrypted: true,
        needsPassphrase: false,
        errorMessage: ''
      };
    } catch (_decErr) {
      return {
        ok: false, stateJson: '', appVersion: appVer, exportedAt: exportedAt, encrypted: true,
        needsPassphrase: false, errorMessage: '解密失败：口令不正确或备份文件已被篡改'
      };
    }
  }

  static normalizeWebdavUrl(baseUrl: string, remoteDir: string, fileName: string = ''): string {
    const cleanBase: string = baseUrl.trim().replace(/\/+$/, '');
    if (!cleanBase.startsWith('http://') && !cleanBase.startsWith('https://')) {
      return '';
    }
    const cleanDir: string = remoteDir.trim().replace(/^\/+|\/+$/g, '');
    const cleanFile: string = fileName.trim().replace(/^\/+/, '');
    let out: string = cleanBase;
    if (cleanDir.length > 0) {
      const segs: string[] = cleanDir.split('/').filter((s: string): boolean => s.length > 0);
      for (let i: number = 0; i < segs.length; i++) {
        out += '/' + encodeURIComponent(segs[i]);
      }
    }
    if (cleanFile.length > 0) {
      out += '/' + encodeURIComponent(cleanFile);
    } else {
      out += '/';
    }
    return out;
  }

  static buildBasicAuthHeader(username: string, password: string): string {
    if (username.trim().length === 0 && password.length === 0) {
      return '';
    }
    const encoded: string = BackupSyncService.toBase64(BackupSyncService.utf8Encode(`${username}:${password}`));
    return `Basic ${encoded}`;
  }

  static parsePropfindBackupNames(xmlBody: string): string[] {
    const found: string[] = [];
    const seen: Set<string> = new Set<string>();
    const regex: RegExp = /<(?:[A-Za-z0-9_-]+:)?href>([^<]+)<\/(?:[A-Za-z0-9_-]+:)?href>/gi;
    let match: RegExpExecArray | null = regex.exec(xmlBody);
    while (match !== null) {
      const rawHref: string = match[1].trim();
      const slashIdx: number = rawHref.lastIndexOf('/');
      const rawName: string = slashIdx >= 0 ? rawHref.substring(slashIdx + 1) : rawHref;
      let decoded: string = rawName;
      try {
        decoded = decodeURIComponent(rawName);
      } catch (_err) {
        decoded = rawName;
      }
      if (/\.(yybackup|json)$/i.test(decoded) && !seen.has(decoded)) {
        seen.add(decoded);
        found.push(decoded);
      }
      match = regex.exec(xmlBody);
    }
    found.sort((a: string, b: string): number => b.localeCompare(a));
    return found;
  }

  private static async sendWebdavRequest(
    url: string,
    method: string,
    cfg: LexiWebdavConfig,
    extraHeaders: Record<string, string>,
    body: string = '',
    proxyPort: number = 0
  ): Promise<LexiWebdavResponse> {
    const headers: rcp.RequestHeaders = {};
    const auth: string = BackupSyncService.buildBasicAuthHeader(cfg.username, cfg.password);
    if (auth.length > 0) {
      headers['authorization'] = auth;
    }
    const hKeys: string[] = Object.keys(extraHeaders);
    for (let i: number = 0; i < hKeys.length; i++) {
      headers[hKeys[i]] = extraHeaders[hKeys[i]];
    }
    const reqConfig: rcp.Configuration = {
      transfer: {
        timeout: {
          connectMs: 8000,
          transferMs: 25000
        }
      },
      proxy: cfg.useProxy && proxyPort > 0
        ? { url: `http://127.0.0.1:${proxyPort}` }
        : 'no-proxy'
    };
    const req: rcp.Request = new rcp.Request(
      url,
      method as rcp.HttpMethod,
      headers,
      body.length > 0 ? body : undefined,
      undefined,
      undefined,
      reqConfig
    );
    const session: rcp.Session = rcp.createSession();
    try {
      const resp: rcp.Response = await session.fetch(req);
      const text: string = resp.toString() ?? '';
      return {
        statusCode: resp.statusCode,
        body: text
      };
    } finally {
      session.close();
    }
  }

  static async testWebdavConnection(cfg: LexiWebdavConfig, proxyPort: number = 0): Promise<string> {
    const rootUrl: string = BackupSyncService.normalizeWebdavUrl(cfg.url, '');
    if (rootUrl.length === 0) {
      return '请输入以 http:// 或 https:// 开头的 WebDAV 服务器地址';
    }
    try {
      const resp: LexiWebdavResponse = await BackupSyncService.sendWebdavRequest(
        rootUrl,
        'PROPFIND',
        cfg,
        { 'depth': '0' },
        '',
        proxyPort
      );
      if (resp.statusCode === 200 || resp.statusCode === 207) {
        return '';
      }
      if (resp.statusCode === 401 || resp.statusCode === 403) {
        return `WebDAV 鉴权失败（HTTP ${resp.statusCode}），请检查账号与应用密码`;
      }
      return `WebDAV 服务响应异常（HTTP ${resp.statusCode}）`;
    } catch (err) {
      return `WebDAV 连接失败：${err instanceof Error ? err.message : String(err)}`;
    }
  }

  static async ensureRemoteDir(cfg: LexiWebdavConfig, proxyPort: number = 0): Promise<void> {
    const cleanDir: string = cfg.remoteDir.trim().replace(/^\/+|\/+$/g, '');
    if (cleanDir.length === 0) {
      return;
    }
    const segs: string[] = cleanDir.split('/').filter((s: string): boolean => s.length > 0);
    let current: string = '';
    for (let i: number = 0; i < segs.length; i++) {
      current = current.length > 0 ? `${current}/${segs[i]}` : segs[i];
      const dirUrl: string = BackupSyncService.normalizeWebdavUrl(cfg.url, current);
      const resp: LexiWebdavResponse = await BackupSyncService.sendWebdavRequest(
        dirUrl,
        'MKCOL',
        cfg,
        {},
        '',
        proxyPort
      );
      if (resp.statusCode === 401 || resp.statusCode === 403) {
        throw new Error(`创建远端目录无权限（HTTP ${resp.statusCode}）`);
      }
    }
  }

  static async uploadWebdavBackup(
    cfg: LexiWebdavConfig,
    fileName: string,
    content: string,
    proxyPort: number = 0
  ): Promise<string> {
    const targetUrl: string = BackupSyncService.normalizeWebdavUrl(cfg.url, cfg.remoteDir, fileName);
    if (targetUrl.length === 0) {
      return '请先填写有效的 WebDAV 服务器地址';
    }
    try {
      await BackupSyncService.ensureRemoteDir(cfg, proxyPort);
      const resp: LexiWebdavResponse = await BackupSyncService.sendWebdavRequest(
        targetUrl,
        'PUT',
        cfg,
        { 'content-type': 'application/json; charset=utf-8' },
        content,
        proxyPort
      );
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        return '';
      }
      if (resp.statusCode === 401 || resp.statusCode === 403) {
        return `WebDAV 上传鉴权失败（HTTP ${resp.statusCode}）`;
      }
      return `WebDAV 上传失败（HTTP ${resp.statusCode}）`;
    } catch (err) {
      return `WebDAV 上传异常：${err instanceof Error ? err.message : String(err)}`;
    }
  }

  static async listWebdavBackups(cfg: LexiWebdavConfig, proxyPort: number = 0): Promise<string[]> {
    const dirUrl: string = BackupSyncService.normalizeWebdavUrl(cfg.url, cfg.remoteDir);
    if (dirUrl.length === 0) {
      return [];
    }
    const resp: LexiWebdavResponse = await BackupSyncService.sendWebdavRequest(
      dirUrl,
      'PROPFIND',
      cfg,
      { 'depth': '1' },
      '',
      proxyPort
    );
    if (resp.statusCode === 404) {
      return [];
    }
    if (resp.statusCode !== 200 && resp.statusCode !== 207) {
      throw new Error(`读取云端备份列表失败（HTTP ${resp.statusCode}）`);
    }
    return BackupSyncService.parsePropfindBackupNames(resp.body);
  }

  static async downloadWebdavBackup(
    cfg: LexiWebdavConfig,
    fileName: string,
    proxyPort: number = 0
  ): Promise<string> {
    const fileUrl: string = BackupSyncService.normalizeWebdavUrl(cfg.url, cfg.remoteDir, fileName);
    if (fileUrl.length === 0) {
      throw new Error('WebDAV 地址无效');
    }
    const resp: LexiWebdavResponse = await BackupSyncService.sendWebdavRequest(
      fileUrl,
      'GET',
      cfg,
      {},
      '',
      proxyPort
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw new Error(`下载备份失败（HTTP ${resp.statusCode}）`);
    }
    return resp.body;
  }
}
