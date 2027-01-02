import type { common } from '@kit.AbilityKit';
import { writeDocumentText } from './FileWrites';
import { copyLocalText } from '../common/LocalClipboard';
import { fileIo as fs, picker } from '@kit.CoreFileKit';

export type LogSaveResult = 'saved' | 'cancelled' | 'failed';

// Callers supply the exact text shown in the preview. Never re-read live data here.
export class LocalLogExport {
  static async copy(text: string): Promise<boolean> {
    return copyLocalText(text);
  }

  static async save(context: common.UIAbilityContext, text: string, filtered: boolean,
    english: boolean): Promise<LogSaveResult> {
    if (!text) { return 'failed'; }
    try {
      const dialog: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
      const stamp: string = new Date().toISOString().replace(/[:.]/g, '-').slice(0, 19);
      const uris: string[] = await dialog.save({
        newFileNames: [(filtered ? 'yueying-logs-' : 'yueying-diagnostics-') + stamp + '.txt'],
        fileSuffixChoices: [english ? 'Text|.txt' : '文本文件|.txt']
      });
      if (!uris.length) { return 'cancelled'; }
      const file: fs.File = await fs.open(uris[0], fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try {
        await writeDocumentText(file.fd, text);
      } finally {
        await fs.close(file);
      }
      return 'saved';
    } catch (_error) {
      return 'failed';
    }
  }
}
