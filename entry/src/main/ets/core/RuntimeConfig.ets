import { ClashUriBatchResult, ClashUriParser } from './ClashUriParser';
import { LexiChainBuildResult, ProxyChainConfig } from './ProxyChainConfig';
import { ParsedYamlSummary, YamlProfileParser } from './YamlProfileParser';

export interface RuntimeProfile {
  yaml: string;
  parsed: ParsedYamlSummary;
}

export interface LexiRuntimePolicy {
  mixedPort?: number;
  version: number;
  mode: string;
  dnsProxy: string;
  ipv6: boolean;
  blockStun: boolean;
  sniffer: boolean;
  forceDnsMapping: boolean;
  parsePureIp: boolean;
  enhancedMode: string;
  nameservers: string[];
  fallback: string[];
  rules: string[];
  selections: Record<string, string>;
  unifiedDelay?: boolean;
  tcpConcurrent?: boolean;
}

export class RuntimeConfig {
  private static cachedContent: string = '';
  private static cachedSource: RuntimeProfile | null = null;

  static needsConversion(content: string): boolean {
    return /^(ss|ssr|vmess|vless|trojan|hysteria2?|hy2|tuic|wireguard):\/\//m.test(content.trim());
  }

  static source(content: string): RuntimeProfile {
    if (RuntimeConfig.cachedSource !== null && RuntimeConfig.cachedContent === content) {
      return { yaml: RuntimeConfig.cachedSource.yaml, parsed: RuntimeConfig.cachedSource.parsed };
    }
    let yaml: string = content;
    if (RuntimeConfig.needsConversion(content)) {
      const parsed: ClashUriBatchResult = ClashUriParser.parseBatchUris(content);
      if (!parsed.entries.length) { throw new Error('无法编译节点订阅的隐私配置'); }
      yaml = ClashUriParser.buildCompleteYamlFromEntries(parsed.entries);
    }
    const result: RuntimeProfile = { yaml: yaml, parsed: YamlProfileParser.parseYaml(yaml) };
    RuntimeConfig.cachedContent = content;
    RuntimeConfig.cachedSource = result;
    return { yaml: result.yaml, parsed: result.parsed };
  }

  static chain(yaml: string, policy: LexiRuntimePolicy, nodes: string[]): LexiChainBuildResult {
    return ProxyChainConfig.build(RuntimeConfig.attach(yaml, policy), nodes);
  }

  static servers(raw: string): string[] {
    return raw.split(',').map((server: string): string => server.trim()).filter((server: string): boolean => server.length > 0);
  }

  // Keep the subscription intact and let the native YAML parser merge policy.
  // Strip previous app policy on re-compilation, including quoted keys and
  // indentless lists; place the replacement inside the YAML document markers.
  static attach(yaml: string, policy: LexiRuntimePolicy): string {
    const lines: string[] = yaml.replace(/^\uFEFF/, '').split(/\r?\n/);
    const output: string[] = [];
    let skipping: boolean = false;
    let hadGeodataMode: boolean = false;
    let documentSeen: boolean = false;
    let documentEnded: boolean = false;
    let insertAt: number = 0;
    for (let i: number = 0; i < lines.length; i++) {
      const line: string = lines[i];
      const clean: string = ProxyChainConfig.stripComment(line);
      if (clean.trim() === '---') {
        if (documentSeen) { throw new Error('运行配置不支持多文档 YAML'); }
        documentSeen = true;
        skipping = false;
        output.push(line);
        insertAt = output.length;
        continue;
      }
      if (clean.trim() === '...') { documentEnded = true; skipping = false; }
      else if (clean.trim().length > 0 && !clean.startsWith('%')) {
        if (documentEnded) { throw new Error('YAML 文档结束符后存在额外内容'); }
        documentSeen = true;
      }
      const rootField: boolean = /^\S/.test(clean) && !clean.startsWith('-') && clean.trim() !== '...';
      if (rootField) {
        const key: string = ProxyChainConfig.field(clean).key;
        if (key === 'geodata-mode') { hadGeodataMode = true; }
        skipping = key === 'lexiclash' || key === 'mode' || key === 'geodata-mode' ||
          (policy.unifiedDelay !== undefined && key === 'unified-delay') ||
          (policy.tcpConcurrent !== undefined && key === 'tcp-concurrent');
      }
      if (!skipping) { output.push(line); }
    }
    const additions: string[] = ['mode: ' + policy.mode, 'lexiclash: ' + JSON.stringify(policy)];
    if (hadGeodataMode) { additions.push('geodata-mode: false'); }
    if (policy.unifiedDelay !== undefined) {
      additions.push('unified-delay: ' + (policy.unifiedDelay ? 'true' : 'false'));
    }
    if (policy.tcpConcurrent !== undefined) {
      additions.push('tcp-concurrent: ' + (policy.tcpConcurrent ? 'true' : 'false'));
    }
    if (!/^keep-alive-interval\s*:/m.test(yaml)) { additions.push('keep-alive-interval: 15'); }
    if (!/^keep-alive-idle\s*:/m.test(yaml)) { additions.push('keep-alive-idle: 60'); }
    if (policy.tcpConcurrent === undefined && !/^tcp-concurrent\s*:/m.test(yaml)) {
      additions.push('tcp-concurrent: true');
    }
    output.splice(insertAt, 0, additions.join('\n'));
    return output.join('\n');
  }
}
