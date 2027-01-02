import { fileIo as fs } from '@kit.CoreFileKit';
import { writeStagedSync } from './FileWrites';

// Keep the UI and VPN extension staging files separate even when they share a destination.
export function writeTextAtomic(target: string, content: string, mode: number, suffix: string = '.tmp'): void {
  const temp: string = target + suffix;
  let opened: boolean = false;
  try {
    const file: fs.File = fs.openSync(temp, fs.OpenMode.CREATE | mode | fs.OpenMode.TRUNC);
    opened = true;
    try {
      writeStagedSync(file.fd, content);
    } finally {
      fs.closeSync(file);
    }
    fs.renameSync(temp, target);
  } catch (error) {
    if (opened) {
      try { fs.unlinkSync(temp); } catch (_cleanupError) { /* Keep the original write error. */ }
    }
    throw error as Error;
  }
}
