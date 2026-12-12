import type { resourceManager } from '@kit.LocalizationKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { http } from '@kit.NetworkKit';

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

export class GeoDataAssets {
  static readonly MMDB_RAWFILE: string = 'geoip.metadb';
  static readonly MMDB_TARGET: string = 'geoip.metadb';
  static readonly MMDB_VARIANTS: string[] = ['geoip.metadb', 'GEOIP.metadb', 'Country.mmdb', 'geoip.db'];
  static readonly GEOSITE_RAWFILE: string = 'geosite.dat';
  static readonly GEOSITE_TARGET: string = 'GeoSite.dat';
  static readonly GEOSITE_VARIANTS: string[] = ['GeoSite.dat', 'geosite.dat', 'GEOSITE.dat'];
  static readonly GEOIP_UPDATE_URL: string = 'https://testingcf.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@release/geoip.metadb';
  static readonly GEOSITE_UPDATE_URL: string = 'https://testingcf.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@release/geosite.dat';

  private static readonly MMDB_MIN_SIZE: number = 18;
  private static readonly MMDB_TAIL_WINDOW: number = 131072;
  private static readonly MMDB_MARKER: number[] = [
    0xab, 0xcd, 0xef, 0x4d, 0x61, 0x78, 0x4d, 0x69, 0x6e, 0x64, 0x2e, 0x63, 0x6f, 0x6d
  ];
  private static inFlight: Map<string, Promise<string[]>> = new Map<string, Promise<string[]>>();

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
      const headerBuf: ArrayBuffer = new ArrayBuffer(12);
      const headerView: Uint8Array = new Uint8Array(headerBuf);
      let offset: number = 0;
      let entryCount: number = 0;
      const file: fs.File = fs.openSync(filePath, fs.OpenMode.READ_ONLY);
      try {
        while (offset < size) {
          const wantLen: number = Math.min(12, size - offset);
          const got: number = fs.readSync(file.fd, headerBuf, { offset: offset, length: wantLen });
          if (got < 2 || headerView[0] !== 0x0a) {
            return false;
          }
          let entryLen: number = 0;
          let multiplier: number = 1;
          let varintLen: number = 0;
          let closed: boolean = false;
          for (let i: number = 1; i < got && varintLen < 5; i++) {
            const byte: number = headerView[i];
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
        fs.writeSync(file.fd, payload);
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
    targetName: string,
    rawfileName: string,
    variants: string[],
    validator: (filePath: string) => boolean,
    resources: LexiGeoResourceSource
  ): Promise<boolean> {
    let validExists: boolean = false;
    for (let i: number = 0; i < variants.length; i++) {
      const candidatePath: string = `${filesDir}/${variants[i]}`;
      let exists: boolean = false;
      try {
        exists = fs.accessSync(candidatePath);
      } catch (_err) {
        exists = false;
      }
      if (!exists) {
        continue;
      }
      if (validator(candidatePath)) {
        validExists = true;
      } else {
        try {
          fs.unlinkSync(candidatePath);
        } catch (_unlinkErr) {
          // Ignore stale cleanup failure; atomic rename may still replace target.
        }
      }
    }
    if (validExists) {
      return false;
    }
    const bytes: Uint8Array = await resources.getRawFileContent(rawfileName);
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
    return true;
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
    if (await GeoDataAssets.ensureAsset(
      filesDir,
      GeoDataAssets.MMDB_TARGET,
      GeoDataAssets.MMDB_RAWFILE,
      GeoDataAssets.MMDB_VARIANTS,
      (filePath: string): boolean => GeoDataAssets.isValidMmdbFile(filePath),
      resources
    )) {
      seeded.push(GeoDataAssets.MMDB_TARGET);
    }
    if (await GeoDataAssets.ensureAsset(
      filesDir,
      GeoDataAssets.GEOSITE_TARGET,
      GeoDataAssets.GEOSITE_RAWFILE,
      GeoDataAssets.GEOSITE_VARIANTS,
      (filePath: string): boolean => GeoDataAssets.isValidGeoSiteFile(filePath),
      resources
    )) {
      seeded.push(GeoDataAssets.GEOSITE_TARGET);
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
      const stagingPath: string = `${filesDir}/${targetName}.download.${Date.now()}.tmp`;
      GeoDataAssets.writeBinaryAtomic(stagingPath, bytes);
      const valid: boolean = kind === 'geoip'
        ? GeoDataAssets.isValidMmdbFile(stagingPath)
        : GeoDataAssets.isValidGeoSiteFile(stagingPath);
      if (!valid) {
        try { fs.unlinkSync(stagingPath); } catch (_err) {}
        throw new Error(`新下载的 ${targetName} 完整性校验失败，已保留原数据库`);
      }
      fs.renameSync(stagingPath, `${filesDir}/${targetName}`);
      const list: LexiGeoAssetInfo[] = GeoDataAssets.inspectLocalAssets(filesDir);
      const updated: LexiGeoAssetInfo | undefined = list.find((a: LexiGeoAssetInfo): boolean => a.kind === kind);
      if (updated !== undefined) {
        return updated;
      }
      throw new Error(`更新后的 ${targetName} 不可读`);
    } finally {
      client.destroy();
    }
  }
}
