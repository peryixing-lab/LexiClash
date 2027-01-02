import { util } from '@kit.ArkTS';
import { fileIo as fs } from '@kit.CoreFileKit';

// The envelope and its embedded JSON may be present simultaneously. Reserve a
// bounded read buffer and fail explicitly instead of parsing a truncated prefix.
const LIMIT_BYTES: number = 32 * 1024 * 1024;
const CHUNK_BYTES: number = 256 * 1024;

export async function readBackupFile(uri: string, english: boolean): Promise<string> {
  let file: fs.File | undefined = undefined;
  const invalid: string = english ? 'Could not read the entire backup.' : '未能完整读取备份文件。';
  let message: string = invalid;
  try {
    file = await fs.open(uri, fs.OpenMode.READ_ONLY);
    const length: number = Number((await fs.stat(file.fd)).size);
    if (!Number.isSafeInteger(length) || length <= 0) {
      message = english ? 'The file is empty or unavailable.' : '备份为空或文件不可用。';
      throw new Error(message);
    }
    if (length > LIMIT_BYTES) {
      message = english ? 'The local backup exceeds 32 MB.' : '本地备份超过 32 MB。';
      throw new Error(message);
    }
    const output: Uint8Array = new Uint8Array(length);
    const block: ArrayBuffer = new ArrayBuffer(Math.min(length, CHUNK_BYTES));
    let offset: number = 0;
    while (offset < length) {
      const size: number = Math.min(block.byteLength, length - offset);
      const read: number = await fs.read(file.fd, block, { length: size });
      if (!Number.isInteger(read) || read <= 0 || read > size) { throw new Error(invalid); }
      output.set(new Uint8Array(block, 0, read), offset);
      offset += read;
    }
    if (Number((await fs.stat(file.fd)).size) !== length) { throw new Error(invalid); }
    message = english ? 'Invalid UTF-8 backup data.' : '备份文件不是有效的 UTF-8 文本。';
    return util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(output);
  } catch (_error) {
    // Picker/provider messages may contain the full document URI.
    throw new Error(message);
  } finally {
    if (file !== undefined) {
      try { await fs.close(file); } catch (_error) { /* Read-only descriptor, preserve the read result. */ }
    }
  }
}

export type BackupExtension = 'all' | 'json' | 'yybackup';

export interface BackupPage {
  names: string[];
  page: number;
  pages: number;
  total: number;
}

export function backupPage(names: string[], keyword: string, extension: BackupExtension, requested: number): BackupPage {
  const query: string = keyword.trim().toLowerCase();
  const filtered: string[] = names.filter((file: string): boolean => {
    const name: string = file.toLowerCase();
    return (extension === 'all' || name.endsWith('.' + extension)) && (!query || name.includes(query));
  });
  const pageSize: number = 10;
  const pages: number = Math.ceil(filtered.length / pageSize);
  const page: number = Math.min(pages, Math.max(1, Number.isInteger(requested) ? requested : 1));
  return { names: page ? filtered.slice((page - 1) * pageSize, page * pageSize) : [],
    page: page, pages: pages, total: filtered.length };
}
