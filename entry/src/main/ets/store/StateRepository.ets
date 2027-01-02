import { fileIo as fs } from '@kit.CoreFileKit';
import { writeTextAtomic } from '../core/AtomicTextFile';
import { writeStagedSync } from '../core/FileWrites';

export interface StagedState {
  commit: () => void;
  discard: () => void;
}

// Configurations exceed Preferences' string limits. Atomically replace a file in the app sandbox instead.
export class StateRepository {
  private filePath: string = '';
  private lastSaved: string = '';
  private pendingRestore: string = '';
  errorMessage: string = '';

  initialize(filesDir: string, bundleName: string): string {
    this.filePath = filesDir + '/yueying-state.json';
    this.lastSaved = '';
    this.errorMessage = '';
    // A terminated process can leave private configuration data in the staging
    // file. Only the renamed state is committed. Never adopt a partial restore.
    const stale: string = this.filePath + '.restore.tmp';
    if (this.pendingRestore !== stale) {
      try {
        if (fs.accessSync(stale)) { fs.unlinkSync(stale); }
      } catch (_cleanup) { /* A cleanup failure must not block loading the saved state. */ }
    }
    try {
      if (fs.accessSync(this.filePath)) {
        this.lastSaved = fs.readTextSync(this.filePath);
        return this.lastSaved;
      }
      // Previous releases used the last component of the bundle name as the filename prefix.
      const legacyPrefix: string = bundleName.substring(bundleName.lastIndexOf('.') + 1);
      const legacyPath: string = `${filesDir}/${legacyPrefix}-state.json`;
      if (!fs.accessSync(legacyPath)) { return ''; }
      const raw: string = fs.readTextSync(legacyPath);
      try {
        fs.renameSync(legacyPath, this.filePath);
        this.lastSaved = raw;
      } catch (_migrationError) {
        // Continue using the loaded data and retry the write on the next save.
      }
      return raw;
    } catch (error) {
      this.errorMessage = '无法读取本地配置：' + (error as Error).message;
      return '';
    }
  }

  save(raw: string): void {
    if (this.filePath.length === 0 || raw === this.lastSaved) { return; }
    try {
      writeTextAtomic(this.filePath, raw, fs.OpenMode.READ_WRITE);
      this.lastSaved = raw;
      this.errorMessage = '';
    } catch (error) {
      this.errorMessage = '无法保存本地配置：' + (error as Error).message;
    }
  }

  // A restore can await a core reload. Regular UI saves continue to use their
  // own temporary file until the caller has checked that the preview is current.
  stageRestore(raw: string): StagedState {
    if (!this.filePath) { throw new Error('State directory unavailable'); }
    if (this.pendingRestore) { throw new Error('A restore is already staged'); }
    const target: string = this.filePath;
    const pending: string = target + '.restore.tmp';
    this.pendingRestore = pending;
    let active: boolean = true;
    const discard = (): void => {
      if (!active) { return; }
      active = false;
      this.pendingRestore = '';
      try { fs.unlinkSync(pending); } catch (_cleanup) { /* The file may already be gone. */ }
    };
    try {
      const file: fs.File = fs.openSync(pending, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try { writeStagedSync(file.fd, raw); } finally { fs.closeSync(file); }
    } catch (error) {
      discard();
      throw error as Error;
    }
    return {
      discard: discard,
      commit: (): void => {
        if (!active || this.filePath !== target) { throw new Error('State path changed'); }
        try { fs.renameSync(pending, target); }
        catch (error) { discard(); throw error as Error; }
        active = false;
        this.pendingRestore = '';
        this.lastSaved = raw;
        this.errorMessage = '';
      }
    };
  }
}
