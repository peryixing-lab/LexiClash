import { taskpool } from '@kit.ArkTS';
import { ClashUriParser } from './ClashUriParser';
import { ParsedYamlSummary, YamlProfileParser } from './YamlProfileParser';

export interface StartupRepair {
  index: number;
  yaml: string;
  valid: boolean;
  proxies: number;
  groups: number;
  rules: number;
}

export interface StartupProfiles {
  repairs: StartupRepair[];
  active?: ParsedYamlSummary;
}

// The worker receives YAML only. Return changed documents and the active
// outline, never another full copy of all profiles or subscription metadata.
@Concurrent
function scanSavedProfiles(texts: string[], current: number): StartupProfiles {
  const result: StartupProfiles = { repairs: [] };
  for (let index: number = 0; index < texts.length; index++) {
    const original: string = texts[index];
    const healed: string = ClashUriParser.repairBrokenProxiesIndent(original);
    if (index !== current && original === healed) { continue; }
    const summary: ParsedYamlSummary = YamlProfileParser.parseYaml(healed, true);
    if (healed !== original) {
      result.repairs.push({
        index: index, yaml: healed, valid: summary.valid,
        proxies: summary.proxiesCount, groups: summary.groupsCount, rules: summary.rulesCount
      });
    }
    if (index === current) { result.active = summary; }
  }
  return result;
}

export class ProfileStartup {
  static large(texts: string[]): boolean {
    let total: number = 0;
    for (const text of texts) {
      total += text.length;
      if (total >= 32768) { return true; }
    }
    return false;
  }

  static scan(texts: string[], current: number): StartupProfiles {
    return scanSavedProfiles(texts, current);
  }

  static async scanAsync(texts: string[], current: number): Promise<StartupProfiles> {
    try { return await taskpool.execute(scanSavedProfiles, texts, current) as StartupProfiles; }
    catch (_error) { return scanSavedProfiles(texts, current); }
  }
}
