import { pasteboard } from '@kit.BasicServicesKit';

export async function readPastedText(result: PasteButtonOnClickResult): Promise<string> {
  if (result !== PasteButtonOnClickResult.SUCCESS) {
    throw new Error('PasteButton authorization required');
  }
  try {
    // PasteButton grants temporary read access. No persistent READ_PASTEBOARD permission is needed.
    // @SuppressWarnings permission
    const data: pasteboard.PasteData = await pasteboard.getSystemPasteboard().getData();
    return data.getPrimaryText() ?? '';
  } catch (error) {
    throw new Error(error instanceof Error ? error.message : String(error));
  }
}
