import { fileIo as fs } from '@kit.CoreFileKit';

// Configurations exceed Preferences' string limits. Atomically replace a file in the app sandbox instead.
export class StateRepository {
  private filePath: string = '';
  private lastSaved: string = '';
  errorMessage: string = '';

  initialize(filesDir: string, bundleName: string): string {
    this.filePath = filesDir + '/yueying-state.json';
    this.lastSaved = '';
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
    const temporary: string = this.filePath + '.tmp';
    try {
      const file: fs.File = fs.openSync(temporary, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      try { fs.writeSync(file.fd, raw); } finally { fs.closeSync(file); }
      fs.renameSync(temporary, this.filePath);
      this.lastSaved = raw;
      this.errorMessage = '';
    } catch (error) {
      this.errorMessage = '无法保存本地配置：' + (error as Error).message;
    }
  }
}
