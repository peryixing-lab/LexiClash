import { buffer, util } from '@kit.ArkTS';
import { fileIo as fs } from '@kit.CoreFileKit';

// Synchronous calls stage an atomic replacement. A short write must leave the old
// file in place even if the written prefix happens to be valid JSON or GeoData.
export function writeStagedSync(fd: number, data: string | ArrayBuffer): void {
  const expected: number = typeof data === 'string' ? buffer.byteLength(data, 'utf8') : data.byteLength;
  let written: number = 0;
  try { written = fs.writeSync(fd, data); }
  catch (_error) { throw new Error('无法写入临时文件，请检查存储空间和访问权限'); }
  if (written !== expected) { throw new Error('文件写入不完整，已取消替换'); }
}

// Document pickers may return a provider that accepts only part of each buffer.
// Advance by bytes so a partially written multi-byte character is never re-encoded.
export async function writeDocumentText(fd: number, content: string): Promise<void> {
  const bytes: Uint8Array = new util.TextEncoder().encodeInto(content);
  let start: number = bytes.byteOffset;
  const end: number = start + bytes.byteLength;
  const maxChunk: number = 262144;
  let chunk: number = maxChunk;
  while (start < end) {
    const size: number = Math.min(end - start, chunk);
    let written: number = 0;
    try { written = await fs.write(fd, bytes.buffer.slice(start, start + size)); }
    catch (error) {
      // Preserve picker cancellation and permission error codes for the caller.
      if (error instanceof Error) { throw error; }
      throw new Error('Document write failed');
    }
    if (!Number.isInteger(written) || written <= 0 || written > size) {
      throw new Error('Incomplete file write');
    }
    start += written;
    chunk = written < size ? written : Math.min(maxChunk, chunk * 2);
  }
}
