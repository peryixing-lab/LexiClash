import { taskpool } from '@kit.ArkTS';
import type { ExternalResourceItem } from './CoreProtocol';
import { ProviderCatalog, ProviderCategory } from './ProviderCatalog';

@Concurrent
function parseProviders(raw: string, category: ProviderCategory): ExternalResourceItem[] {
  return ProviderCatalog.parse(raw, category);
}

export async function readProviders(raw: string, category: ProviderCategory): Promise<ExternalResourceItem[]> {
  if (raw.length >= 65536) {
    try { return await taskpool.execute(parseProviders, raw, category) as ExternalResourceItem[]; }
    catch (_error) { /* A launch failure should not hide a valid list. */ }
  }
  return ProviderCatalog.parse(raw, category);
}
