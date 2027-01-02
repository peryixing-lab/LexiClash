import type { resourceManager } from '@kit.LocalizationKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { http } from '@kit.NetworkKit';
import { writeStagedSync } from './FileWrites';

export interface LexiGeoResourceProvider {
  getRawFileContent(path: string): Promise<Uint8Array>;
}

export interface LexiGeoAssetInfo {
  id: string;
  kind: 'geoip' | 'geosite';
  name: string;
  fileName: string;
  exists: boolean;
  valid: boolean;
  sizeBytes: number;
  sizeText: string;
  updatedAtText: string;
  downloadUrl: string;
}

export type LexiGeoResourceSource = resourceManager.ResourceManager | LexiGeoResourceProvider;

interface LexiGeoVerifiedStamp {
  fileName: string;
  size: number;
  mtime: number;
}

interface LexiGeoVerifiedManifest {
  geoip?: LexiGeoVerifiedStamp;
  geosite?: LexiGeoVerifiedStamp;
}

interface LexiGeoEnsureResult {
  seeded: boolean;
  stamp: LexiGeoVerifiedStamp | null;
}

export class GeoDataAssets {
  static readonly MMDB_RAWFILE: string = 'geoip.metadb';
  static readonly MMDB_TARGET: string = 'geoip.metadb';
  static readonly MMDB_VARIANTS: string[] = ['geoip.metadb', 'GEOIP.metadb', 'Country.mmdb', 'geoip.db'];
  static readonly GEOSITE_RAWFILE: string = 'geosite.dat';
  static readonly GEOSITE_TARGET: string = 'GeoSite.dat';
  static readonly GEOSITE_VARIANTS: string[] = ['GeoSite.dat', 'geosite.dat', 'GEOSITE.dat'];
  static readonly GEOIP_UPDATE_URL: string = 'https://testingcf.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@release/geoip.metadb';
  static readonly GEOSITE_UPDATE_URL: string = 'https://testingcf.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@release/geosite.dat';

  private static readonly VERIFIED_MANIFEST_FILE: string = '.geodata-verified.json';
  private static readonly GEOSITE_READ_CHUNK: number = 65536;
  private static readonly MMDB_MIN_SIZE: number = 18;
  private static readonly MMDB_TAIL_WINDOW: number = 131072;
  private static readonly MMDB_MARKER: number[] = [
    0xab, 0xcd, 0xef, 0x4d, 0x61, 0x78, 0x4d, 0x69, 0x6e, 0x64, 0x2e, 0x63, 0x6f, 0x6d
  ];
  private static inFlight: Map<string, Promise<string[]>> = new Map<string, Promise<string[]>>();

  private static readVerifiedManifest(filesDir: string): LexiGeoVerifiedManifest {
    try {
      const raw: string = fs.readTextSync(`${filesDir}/${GeoDataAssets.VERIFIED_MANIFEST_FILE}`);
      const parsed: LexiGeoVerifiedManifest = JSON.parse(raw) as LexiGeoVerifiedManifest;
      return parsed && typeof parsed === 'object' ? parsed : {};
    } catch (_err) {
      return {};
    }
  }

  private static writeVerifiedManifest(filesDir: string, manifest: LexiGeoVerifiedManifest): void {
    try {
      const targetPath: string = `${filesDir}/${GeoDataAssets.VERIFIED_MANIFEST_FILE}`;
      const payload: string = JSON.stringify(manifest);
      const encoded: Uint8Array = new Uint8Array(payload.length);
      for (let i: number = 0; i < payload.length; i++) {
        encoded[i] = payload.charCodeAt(i) & 0xff;
      }
      GeoDataAssets.writeBinaryAtomic(targetPath, encoded);
    } catch (_err) {
      // Best-effort acceleration manifest; never fail geodata operations.
    }
  }

  private static readStatStamp(filePath: string, fileName: string): LexiGeoVerifiedStamp | null {
    try {
      const st: fs.Stat = fs.statSync(filePath);
      const size: number = Number(st.size ?? 0);
      const mtime: number = Number(st.mtime ?? 0);
      if (Number.isFinite(size) && size > 0 && Number.isFinite(mtime) && mtime > 0) {
        return { fileName: fileName, size: size, mtime: mtime };
      }
    } catch (_err) {
      // Ignore stat error.
    }
    return null;
  }

  private static matchesStamp(current: LexiGeoVerifiedStamp | null, cached?: LexiGeoVerifiedStamp): boolean {
    return current !== null && cached !== undefined &&
      current.fileName === cached.fileName &&
      current.size === cached.size &&
      current.mtime === cached.mtime;
  }

  static isValidMmdbFile(filePath: string): boolean {
    try {
      if (!fs.accessSync(filePath)) {
        return false;
      }
      const stat: fs.Stat = fs.statSync(filePath);
      const size: number = Number(stat.size);
      if (!Number.isFinite(size) || size < GeoDataAssets.MMDB_MIN_SIZE) {
        return false;
      }
      const readLen: number = Math.min(size, GeoDataAssets.MMDB_TAIL_WINDOW);
      const buf: ArrayBuffer = new ArrayBuffer(readLen);
      let bytesRead: number = 0;
      const file: fs.File = fs.openSync(filePath, fs.OpenMode.READ_ONLY);
      try {
        bytesRead = fs.readSync(file.fd, buf, { offset: size - readLen, length: readLen });
      } finally {
        fs.closeSync(file);
      }
      const markerLen: number = GeoDataAssets.MMDB_MARKER.length;
      if (bytesRead < markerLen + 4) {
        return false;
      }
      const tail: Uint8Array = new Uint8Array(buf, 0, bytesRead);
      for (let pos: number = bytesRead - markerLen - 4; pos >= 0; pos--) {
        let matched: boolean = true;
        for (let j: number = 0; j < markerLen; j++) {
          if (tail[pos + j] !== GeoDataAssets.MMDB_MARKER[j]) {
            matched = false;
            break;
          }
        }
        if (matched) {
          return true;
        }
      }
      return false;
    } catch (_err) {
      return false;
    }
  }

  static isValidGeoSiteFile(filePath: string): boolean {
    try {
      if (!fs.accessSync(filePath)) {
        return false;
      }
      const stat: fs.Stat = fs.statSync(filePath);
      const size: number = Number(stat.size);
      if (!Number.isFinite(size) || size < 4) {
        return false;
      }
      const chunkSize: number = Math.min(size, GeoDataAssets.GEOSITE_READ_CHUNK);
      const chunkBuf: ArrayBuffer = new ArrayBuffer(chunkSize);
      const chunkView: Uint8Array = new Uint8Array(chunkBuf);
      let windowStart: number = -1;
      let windowEnd: number = -1;
      let offset: number = 0;
      let entryCount: number = 0;
      const file: fs.File = fs.openSync(filePath, fs.OpenMode.READ_ONLY);
      try {
        while (offset < size) {
          const wantLen: number = Math.min(12, size - offset);
          if (windowStart < 0 || offset < windowStart || offset + wantLen > windowEnd) {
            const readLen: number = Math.min(chunkSize, size - offset);
            const got: number = fs.readSync(file.fd, chunkBuf, { offset: offset, length: readLen });
            if (got < wantLen) {
              return false;
            }
            windowStart = offset;
            windowEnd = offset + got;
          }
          const localPos: number = offset - windowStart;
          const avail: number = Math.min(12, windowEnd - offset);
          if (avail < 2 || chunkView[localPos] !== 0x0a) {
            return false;
          }
          let entryLen: number = 0;
          let multiplier: number = 1;
          let varintLen: number = 0;
          let closed: boolean = false;
          for (let i: number = 1; i < avail && varintLen < 5; i++) {
            const byte: number = chunkView[localPos + i];
            varintLen++;
            entryLen += (byte & 0x7f) * multiplier;
            multiplier *= 128;
            if ((byte & 0x80) === 0) {
              closed = true;
              break;
            }
          }
          if (!closed || entryLen <= 0 || !Number.isSafeInteger(entryLen)) {
            return false;
          }
          offset += 1 + varintLen + entryLen;
          if (offset > size) {
            return false;
          }
          entryCount++;
        }
      } finally {
        fs.closeSync(file);
      }
      return entryCount > 0 && offset === size;
    } catch (_err) {
      return false;
    }
  }

  private static writeBinaryAtomic(targetPath: string, bytes: Uint8Array): void {
    const tmpPath: string = `${targetPath}.${Date.now()}.${Math.floor(Math.random() * 100000)}.tmp`;
    const backing: ArrayBuffer = bytes.buffer as ArrayBuffer;
    const payload: ArrayBuffer = bytes.byteOffset === 0 && bytes.byteLength === backing.byteLength
      ? backing
      : backing.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
    try {
      const file: fs.File = fs.openSync(tmpPath, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try {
        writeStagedSync(file.fd, payload);
      } finally {
        fs.closeSync(file);
      }
      fs.renameSync(tmpPath, targetPath);
    } catch (err) {
      try {
        if (fs.accessSync(tmpPath)) {
          fs.unlinkSync(tmpPath);
        }
      } catch (_cleanupErr) {
        // Ignore temp cleanup failure.
      }
      if (err instanceof Error) {
        throw err;
      }
      throw new Error(String(err));
    }
  }

  private static async ensureAsset(
    filesDir: string,
    kind: 'geoip' | 'geosite',
    targetName: string,
    rawfileName: string,
    variants: string[],
    validator: (filePath: string) => boolean,
    resources: LexiGeoResourceSource,
    manifest: LexiGeoVerifiedManifest
  ): Promise<LexiGeoEnsureResult> {
    const cachedStamp: LexiGeoVerifiedStamp | undefined = kind === 'geoip' ? manifest.geoip : manifest.geosite;
    let validExists: boolean = false;
    let verifiedStamp: LexiGeoVerifiedStamp | null = null;
    for (let i: number = 0; i < variants.length; i++) {
      const candidateName: string = variants[i];
      const candidatePath: string = `${filesDir}/${candidateName}`;
      let exists: boolean = false;
      try {
        exists = fs.accessSync(candidatePath);
      } catch (_err) {
        exists = false;
      }
      if (!exists) {
        continue;
      }
      const statStamp: LexiGeoVerifiedStamp | null = GeoDataAssets.readStatStamp(candidatePath, candidateName);
      if (GeoDataAssets.matchesStamp(statStamp, cachedStamp)) {
        validExists = true;
        verifiedStamp = statStamp;
        continue;
      }
      if (validator(candidatePath)) {
        validExists = true;
        if (verifiedStamp === null && statStamp !== null) {
          verifiedStamp = statStamp;
        }
      } else {
        try {
          fs.unlinkSync(candidatePath);
        } catch (_unlinkErr) {
          // Ignore stale cleanup failure; atomic rename may still replace target.
        }
      }
    }
    if (validExists) {
      return { seeded: false, stamp: verifiedStamp };
    }
    let bytes: Uint8Array;
    try {
      bytes = await resources.getRawFileContent(rawfileName);
    } catch (error) {
      throw new Error(`读取内置离线数据库失败 ${rawfileName}：${String(error)}`);
    }
    const targetPath: string = `${filesDir}/${targetName}`;
    GeoDataAssets.writeBinaryAtomic(targetPath, bytes);
    if (!validator(targetPath)) {
      try {
        fs.unlinkSync(targetPath);
      } catch (_unlinkErr) {
        // Ignore invalid output cleanup failure.
      }
      throw new Error(`内置离线数据库校验失败: ${targetName}`);
    }
    return { seeded: true, stamp: GeoDataAssets.readStatStamp(targetPath, targetName) };
  }

  static ensureSeeded(filesDir: string, resources?: LexiGeoResourceSource | null): Promise<string[]> {
    if (filesDir.length === 0 || resources === undefined || resources === null ||
      typeof resources.getRawFileContent !== 'function') {
      return Promise.resolve<string[]>([]);
    }
    const active: Promise<string[]> | undefined = GeoDataAssets.inFlight.get(filesDir);
    if (active !== undefined) {
      return active;
    }
    const task: Promise<string[]> = GeoDataAssets.seedMissingAssets(filesDir, resources)
      .finally((): void => {
        GeoDataAssets.inFlight.delete(filesDir);
      });
    GeoDataAssets.inFlight.set(filesDir, task);
    return task;
  }

  private static async seedMissingAssets(filesDir: string, resources: LexiGeoResourceSource): Promise<string[]> {
    const seeded: string[] = [];
    const manifest: LexiGeoVerifiedManifest = GeoDataAssets.readVerifiedManifest(filesDir);
    let manifestDirty: boolean = false;
    const mmdbResult: LexiGeoEnsureResult = await GeoDataAssets.ensureAsset(
      filesDir,
      'geoip',
      GeoDataAssets.MMDB_TARGET,
      GeoDataAssets.MMDB_RAWFILE,
      GeoDataAssets.MMDB_VARIANTS,
      (filePath: string): boolean => GeoDataAssets.isValidMmdbFile(filePath),
      resources,
      manifest
    );
    if (mmdbResult.seeded) {
      seeded.push(GeoDataAssets.MMDB_TARGET);
    }
    if (mmdbResult.stamp !== null && !GeoDataAssets.matchesStamp(mmdbResult.stamp, manifest.geoip)) {
      manifest.geoip = mmdbResult.stamp;
      manifestDirty = true;
    }
    const geoSiteResult: LexiGeoEnsureResult = await GeoDataAssets.ensureAsset(
      filesDir,
      'geosite',
      GeoDataAssets.GEOSITE_TARGET,
      GeoDataAssets.GEOSITE_RAWFILE,
      GeoDataAssets.GEOSITE_VARIANTS,
      (filePath: string): boolean => GeoDataAssets.isValidGeoSiteFile(filePath),
      resources,
      manifest
    );
    if (geoSiteResult.seeded) {
      seeded.push(GeoDataAssets.GEOSITE_TARGET);
    }
    if (geoSiteResult.stamp !== null && !GeoDataAssets.matchesStamp(geoSiteResult.stamp, manifest.geosite)) {
      manifest.geosite = geoSiteResult.stamp;
      manifestDirty = true;
    }
    if (manifestDirty) {
      GeoDataAssets.writeVerifiedManifest(filesDir, manifest);
    }
    return seeded;
  }

  private static formatSize(bytes: number): string {
    if (!Number.isFinite(bytes) || bytes <= 0) {
      return '0 B';
    }
    if (bytes < 1024) {
      return `${Math.round(bytes)} B`;
    }
    if (bytes < 1048576) {
      return `${(bytes / 1024).toFixed(1)} KB`;
    }
    return `${(bytes / 1048576).toFixed(2)} MB`;
  }

  private static formatMtime(mtimeSeconds: number): string {
    if (!Number.isFinite(mtimeSeconds) || mtimeSeconds <= 0) {
      return '内置离线库';
    }
    const ms: number = mtimeSeconds > 1000000000000 ? mtimeSeconds : mtimeSeconds * 1000;
    const d: Date = new Date(ms);
    const yyyy: number = d.getFullYear();
    const mm: string = d.getMonth() + 1 < 10 ? `0${d.getMonth() + 1}` : `${d.getMonth() + 1}`;
    const dd: string = d.getDate() < 10 ? `0${d.getDate()}` : `${d.getDate()}`;
    const hh: string = d.getHours() < 10 ? `0${d.getHours()}` : `${d.getHours()}`;
    const min: string = d.getMinutes() < 10 ? `0${d.getMinutes()}` : `${d.getMinutes()}`;
    return `${yyyy}-${mm}-${dd} ${hh}:${min}`;
  }

  private static inspectSingleAsset(
    filesDir: string,
    kind: 'geoip' | 'geosite',
    name: string,
    targetFile: string,
    variants: string[],
    downloadUrl: string,
    validator: (filePath: string) => boolean
  ): LexiGeoAssetInfo {
    let foundPath: string = '';
    for (let i: number = 0; i < variants.length; i++) {
      const candidate: string = `${filesDir}/${variants[i]}`;
      try {
        if (fs.accessSync(candidate)) {
          foundPath = candidate;
          break;
        }
      } catch (_err) {
        // ignore missing candidate
      }
    }
    if (foundPath.length === 0) {
      return {
        id: `geo_${kind}`,
        kind: kind,
        name: name,
        fileName: targetFile,
        exists: false,
        valid: false,
        sizeBytes: 0,
        sizeText: '未初始化',
        updatedAtText: '首次连接自动释放',
        downloadUrl: downloadUrl
      };
    }
    let sizeBytes: number = 0;
    let mtime: number = 0;
    try {
      const st: fs.Stat = fs.statSync(foundPath);
      sizeBytes = Number(st.size ?? 0);
      mtime = Number(st.mtime ?? 0);
    } catch (_statErr) {
      sizeBytes = 0;
    }
    const valid: boolean = validator(foundPath);
    return {
      id: `geo_${kind}`,
      kind: kind,
      name: name,
      fileName: targetFile,
      exists: true,
      valid: valid,
      sizeBytes: sizeBytes,
      sizeText: GeoDataAssets.formatSize(sizeBytes),
      updatedAtText: valid ? GeoDataAssets.formatMtime(mtime) : '校验异常',
      downloadUrl: downloadUrl
    };
  }

  static inspectLocalAssets(filesDir: string): LexiGeoAssetInfo[] {
    if (filesDir.length === 0) {
      return [];
    }
    return [
      GeoDataAssets.inspectSingleAsset(
        filesDir,
        'geoip',
        'GeoIP (geoip.metadb)',
        GeoDataAssets.MMDB_TARGET,
        GeoDataAssets.MMDB_VARIANTS,
        GeoDataAssets.GEOIP_UPDATE_URL,
        (filePath: string): boolean => GeoDataAssets.isValidMmdbFile(filePath)
      ),
      GeoDataAssets.inspectSingleAsset(
        filesDir,
        'geosite',
        'GeoSite (GeoSite.dat)',
        GeoDataAssets.GEOSITE_TARGET,
        GeoDataAssets.GEOSITE_VARIANTS,
        GeoDataAssets.GEOSITE_UPDATE_URL,
        (filePath: string): boolean => GeoDataAssets.isValidGeoSiteFile(filePath)
      )
    ];
  }

  static async downloadAndReplaceAsset(
    filesDir: string,
    kind: 'geoip' | 'geosite',
    downloadUrl: string = '',
    proxyPort: number = 0
  ): Promise<LexiGeoAssetInfo> {
    if (filesDir.length === 0) {
      throw new Error('应用沙箱目录未就绪');
    }
    const targetName: string = kind === 'geoip' ? GeoDataAssets.MMDB_TARGET : GeoDataAssets.GEOSITE_TARGET;
    const url: string = downloadUrl.trim().length > 0
      ? downloadUrl.trim()
      : (kind === 'geoip' ? GeoDataAssets.GEOIP_UPDATE_URL : GeoDataAssets.GEOSITE_UPDATE_URL);
    const client: http.HttpRequest = http.createHttp();
    let stagingPath: string = '';
    try {
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        connectTimeout: 10000,
        readTimeout: 45000,
        usingCache: false,
        usingProxy: proxyPort > 0 ? { host: '127.0.0.1', port: proxyPort, exclusionList: [] } : false,
        expectDataType: http.HttpDataType.ARRAY_BUFFER
      };
      const resp: http.HttpResponse = await client.request(url, options);
      if (resp.responseCode < 200 || resp.responseCode >= 300) {
        throw new Error(`下载失败（HTTP ${resp.responseCode}）`);
      }
      if (!resp.result || typeof resp.result === 'string') {
        throw new Error('下载内容为空或格式无效');
      }
      const rawBuf: ArrayBuffer = resp.result as ArrayBuffer;
      if (!(rawBuf.byteLength >= 32)) {
        throw new Error('下载内容为空或格式无效');
      }
      const bytes: Uint8Array = new Uint8Array(rawBuf);
      stagingPath = `${filesDir}/${targetName}.download.${Date.now()}.tmp`;
      GeoDataAssets.writeBinaryAtomic(stagingPath, bytes);
      const valid: boolean = kind === 'geoip'
        ? GeoDataAssets.isValidMmdbFile(stagingPath)
        : GeoDataAssets.isValidGeoSiteFile(stagingPath);
      if (!valid) {
        throw new Error(`新下载的 ${targetName} 完整性校验失败，已保留原数据库`);
      }
      fs.renameSync(stagingPath, `${filesDir}/${targetName}`);
      stagingPath = '';
      const updatedStamp: LexiGeoVerifiedStamp | null = GeoDataAssets.readStatStamp(`${filesDir}/${targetName}`, targetName);
      if (updatedStamp !== null) {
        const manifest: LexiGeoVerifiedManifest = GeoDataAssets.readVerifiedManifest(filesDir);
        if (kind === 'geoip') {
          manifest.geoip = updatedStamp;
        } else {
          manifest.geosite = updatedStamp;
        }
        GeoDataAssets.writeVerifiedManifest(filesDir, manifest);
      }
      const list: LexiGeoAssetInfo[] = GeoDataAssets.inspectLocalAssets(filesDir);
      const updated: LexiGeoAssetInfo | undefined = list.find((a: LexiGeoAssetInfo): boolean => a.kind === kind);
      if (updated !== undefined) {
        return updated;
      }
      throw new Error(`更新后的 ${targetName} 不可读`);
    } catch (error) {
      if (stagingPath.length > 0) {
        try { fs.unlinkSync(stagingPath); } catch (_cleanupError) { /* Best effort. */ }
      }
      throw error as Error;
    } finally {
      client.destroy();
    }
  }
}
