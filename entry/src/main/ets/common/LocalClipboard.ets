import { pasteboard } from '@kit.BasicServicesKit';

// Copies can contain sensitive text. Fail closed if the local-device setting
// cannot be applied. Never retry using the platform's default sharing scope.
export async function copyLocalText(text: string): Promise<boolean> {
  if (!text) { return false; }
  try {
    const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    const property: pasteboard.PasteDataProperty = data.getProperty();
    property.shareOption = pasteboard.ShareOption.LOCALDEVICE;
    data.setProperty(property);
    await pasteboard.getSystemPasteboard().setData(data);
    return true;
  } catch (_error) {
    return false;
  }
}
