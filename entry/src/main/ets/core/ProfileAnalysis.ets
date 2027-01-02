import { NodeEditRequest, NodeEdits, NodeProposal } from './NodeEdits';
import { taskpool } from '@kit.ArkTS';
import type { SubscriptionFetchResult } from './CoreController';
import type { LexiSavedProxySelection, LocalProxyNames, ProfileSubscriptionModel } from './CoreProtocol';
import { ClashUriBatchResult, ClashUriParser } from './ClashUriParser';
import { LexiChainBuildResult, ProxyChainConfig } from './ProxyChainConfig';
import { LexiRuntimePolicy, RuntimeConfig, RuntimeProfile } from './RuntimeConfig';
import { ChoiceReport, SavedChoices } from './SavedChoices';
import { SubscriptionDiff, SubscriptionReport } from './SubscriptionDiff';
import { ParsedYamlSummary, YamlProfileParser } from './YamlProfileParser';
import { YamlInspection, YamlScan } from './YamlInspection';

interface ProfileComparison {
  current: ProfileSubscriptionModel;
  incoming: string;
  summary: ParsedYamlSummary;
  response: SubscriptionFetchResult | null;
  keptLocal: number;
  selections: LexiSavedProxySelection[];
  favorites: string[];
  targets: string[];
}

export interface MergedProfile {
  yaml: string;
  summary: ParsedYamlSummary;
}

export interface ProfileInput {
  yaml: string;
  summary: ParsedYamlSummary;
  conversionError: string;
}

// Keep decoding and conversion in the same job as parsing. A base64 node
// subscription may expand to a much larger YAML document.
@Concurrent
function prepareProfileInput(raw: string): ProfileInput {
  let yaml: string = YamlProfileParser.normalizeInput(raw);
  if (!/^\s*proxies\s*:/m.test(yaml) && ClashUriParser.hasAnySupportedUriLine(yaml)) {
    const batch: ClashUriBatchResult = ClashUriParser.parseBatchUris(yaml);
    if (!batch.entries.length) {
      return {
        yaml: yaml, summary: YamlProfileParser.parseYaml(''),
        conversionError: batch.errors.length ? batch.errors[0] : '无法解析节点链接，请检查 URI 格式'
      };
    }
    yaml = ClashUriParser.buildCompleteYamlFromEntries(batch.entries);
  }
  return { yaml: yaml, summary: YamlProfileParser.parseYaml(yaml), conversionError: '' };
}

@Concurrent
function mergeProfile(current: string, incoming: string, count: number, local: LocalProxyNames): MergedProfile | null {
  try {
    const text: string = ClashUriParser.mergeLocalProxies(incoming, count, current, local);
    const parsed: ParsedYamlSummary = YamlProfileParser.parseYaml(text);
    return parsed.valid ? { yaml: text, summary: parsed } : null;
  } catch (_error) {
    return null;
  }
}

@Concurrent
function parseProfile(text: string): ParsedYamlSummary {
  return YamlProfileParser.parseYaml(text);
}

@Concurrent
function applyProfilePolicy(text: string, policy: LexiRuntimePolicy): string {
  return RuntimeConfig.attach(text, policy);
}

@Concurrent
function validateChain(text: string, names: string[]): string {
  return ProxyChainConfig.validate(text, names);
}

@Concurrent
function prepareSource(content: string): RuntimeProfile {
  return RuntimeConfig.source(content);
}

@Concurrent
function renderChain(text: string, policy: LexiRuntimePolicy, names: string[]): LexiChainBuildResult {
  return RuntimeConfig.chain(text, policy, names);
}

@Concurrent
function prepareNodes(input: NodeEditRequest): NodeProposal {
  return NodeEdits.prepare(input);
}

@Concurrent
function inspectYaml(text: string): YamlScan {
  return YamlInspection.scan(text);
}

@Concurrent
function inspectSavedChoices(text: string, choices: LexiSavedProxySelection[]): ChoiceReport {
  return SavedChoices.inspect(text, choices);
}

@Concurrent
function compareProfile(request: ProfileComparison): SubscriptionReport {
  return SubscriptionDiff.compare(request.current, request.incoming, request.summary, request.response,
    request.keptLocal, request.selections, request.favorites, request.targets);
}

// Keep the common small-profile path cheap. Large rule lists must not stall ArkUI animations.
// Both paths use the same pure parser. Never send an observed store or a subscription URL to a task.
export class ProfileAnalysis {
  private static readonly THRESHOLD: number = 32 * 1024;

  static isLarge(content: string): boolean {
    return content.length >= ProfileAnalysis.THRESHOLD;
  }

  static async input(raw: string): Promise<ProfileInput> {
    // Short URI lists can expand several times in size when serialized as
    // YAML. Dispatch earlier for input than for an already normalized document.
    if (raw.length >= ProfileAnalysis.THRESHOLD / 4) {
      try { return await taskpool.execute(prepareProfileInput, raw) as ProfileInput; }
      catch (_error) { /* Keep identical normalization on SDKs without a worker. */ }
    }
    return prepareProfileInput(raw);
  }

  static async source(content: string): Promise<RuntimeProfile> {
    if (content.length >= ProfileAnalysis.THRESHOLD) {
      try { return await taskpool.execute(prepareSource, content) as RuntimeProfile; }
      catch (_error) { /* Use the synchronous compiler if taskpool is unavailable. */ }
    }
    return RuntimeConfig.source(content);
  }

  static async attach(text: string, policy: LexiRuntimePolicy): Promise<string> {
    if (text.length >= ProfileAnalysis.THRESHOLD) {
      try { return await taskpool.execute(applyProfilePolicy, text, policy) as string; }
      catch (_error) { /* Use the same source and policy when a worker is unavailable. */ }
    }
    return RuntimeConfig.attach(text, policy);
  }

  static async renderChain(text: string, policy: LexiRuntimePolicy, names: string[]): Promise<LexiChainBuildResult> {
    if (text.length >= ProfileAnalysis.THRESHOLD) {
      try { return await taskpool.execute(renderChain, text, policy, names) as LexiChainBuildResult; }
      catch (_error) { /* Retries the same snapshot, never a newly selected profile. */ }
    }
    return RuntimeConfig.chain(text, policy, names);
  }

  static async chainError(text: string, names: string[]): Promise<string> {
    if (text.length >= ProfileAnalysis.THRESHOLD) {
      try { return await taskpool.execute(validateChain, text, names) as string; }
      catch (_error) { /* Same validation on runtimes without taskpool. */ }
    }
    return validateChain(text, names);
  }

  static async merge(current: string, incoming: string, count: number, local: LocalProxyNames): Promise<MergedProfile | null> {
    if (current.length + incoming.length >= ProfileAnalysis.THRESHOLD) {
      try { return await taskpool.execute(mergeProfile, current, incoming, count, local) as MergedProfile | null; }
      catch (_error) { /* Keep a synchronous path on devices without taskpool. */ }
    }
    return mergeProfile(current, incoming, count, local);
  }

  static async editNodes(input: NodeEditRequest): Promise<NodeProposal> {
    if (input.original.length >= ProfileAnalysis.THRESHOLD || input.append.length + input.prepend.length >= 48) {
      try { return await taskpool.execute(prepareNodes, input) as NodeProposal; }
      catch (_error) { /* Use the same implementation without taskpool support. */ }
    }
    return NodeEdits.prepare(input);
  }

  static async choices(text: string, saved: LexiSavedProxySelection[]): Promise<ChoiceReport> {
    if (ProfileAnalysis.isLarge(text) && saved.length > 0) {
      try { return await taskpool.execute(inspectSavedChoices, text, saved) as ChoiceReport; }
      catch (_error) { /* Keep the local check available when taskpool is unavailable. */ }
    }
    return SavedChoices.inspect(text, saved);
  }

  static async inspect(text: string): Promise<YamlScan> {
    if (text.length >= ProfileAnalysis.THRESHOLD) {
      try { return await taskpool.execute(inspectYaml, text) as YamlScan; }
      catch (_error) { /* Use the same diagnostics when a task cannot be dispatched. */ }
    }
    return YamlInspection.scan(text);
  }

  static async parse(text: string): Promise<ParsedYamlSummary> {
    if (text.length >= ProfileAnalysis.THRESHOLD) {
      try { return await taskpool.execute(parseProfile, text) as ParsedYamlSummary; }
      catch (_error) { /* A runtime without a worker can still parse this profile. */ }
    }
    return YamlProfileParser.parseYaml(text);
  }

  static async compare(current: ProfileSubscriptionModel, incoming: string, summary: ParsedYamlSummary,
    response: SubscriptionFetchResult | null, keptLocal: number, selections: LexiSavedProxySelection[],
    favorites: string[], targets: string[]): Promise<SubscriptionReport> {
    if (current.yamlContent.length + incoming.length >= ProfileAnalysis.THRESHOLD) {
      const request: ProfileComparison = {
        current: {
          id: current.id, label: current.label, url: '', sourceType: current.sourceType,
          yamlContent: current.yamlContent, groupsCount: current.groupsCount, proxiesCount: current.proxiesCount,
          rulesCount: current.rulesCount, usedUploadBytes: current.usedUploadBytes, usedDownloadBytes: current.usedDownloadBytes,
          totalBytes: current.totalBytes, expireTimestamp: current.expireTimestamp, usageReported: current.usageReported,
          suggestedLabel: current.suggestedLabel, suggestedIntervalMinutes: current.suggestedIntervalMinutes,
          lastUpdatedText: '', autoUpdate: false, autoUpdateIntervalMinutes: 0, isUpdating: false
        },
        incoming: incoming, summary: summary, keptLocal: keptLocal,
        response: response ? {
          ok: true, yamlContent: '', errorMessage: '', usedChannel: response.usedChannel,
          uploadBytes: response.uploadBytes, downloadBytes: response.downloadBytes, totalBytes: response.totalBytes,
          expireTimestamp: response.expireTimestamp, usageReported: response.usageReported,
          suggestedLabel: response.suggestedLabel, suggestedIntervalMinutes: response.suggestedIntervalMinutes
        } : null,
        selections: selections.filter((s: LexiSavedProxySelection): boolean => s.profileId === current.id)
          .map((s: LexiSavedProxySelection): LexiSavedProxySelection => {
            return { profileId: s.profileId, groupName: s.groupName, nodeName: s.nodeName };
          }),
        favorites: favorites.slice(), targets: targets.slice()
      };
      try { return await taskpool.execute(compareProfile, request) as SubscriptionReport; }
      catch (_error) { /* Fall back to the same snapshot if task serialization is unavailable. */ }
      return compareProfile(request);
    }
    return SubscriptionDiff.compare(current, incoming, summary, response, keptLocal, selections, favorites, targets);
  }
}
