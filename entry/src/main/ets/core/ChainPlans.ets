import type { OutboundModeType, ProxyChainPlan, ProxyGroupItem, ProxyNodeItem } from './CoreProtocol';

export interface ChainStatus {
  missingGroup: boolean;
  missing: string[];
  outside: string[];
  ready: boolean;
}

export interface ChainOption {
  name: string;
  protocol: string;
}

export interface ChainLibrary {
  profile: string;
  mode: OutboundModeType;
  draft: ProxyChainPlan;
  live?: ProxyChainPlan;
  saved: ProxyChainPlan[];
  catalog: ChainCatalog;
  current: () => boolean;
  save: (plan: ProxyChainPlan, replace: string) => string;
  remove: (label: string) => string;
  use: (plan: ProxyChainPlan) => string;
}

function key(name: string): string { return name.trim().toLowerCase(); }

function reference(name: string): boolean {
  return typeof name === 'string' && !!name.trim() && !/[\r\n\0]/.test(name);
}

export class ChainPlans {
  static readonly MAX_SAVED: number = 32;
  static readonly MAX_LABEL: number = 40;

  static labelValid(label: string): boolean {
    return reference(label) && label.length <= ChainPlans.MAX_LABEL && label === label.trim() &&
      !/[\u0000-\u001f\u007f-\u009f\u202a-\u202e\u2066-\u2069]/.test(label);
  }

  static shape(plan: ProxyChainPlan): boolean {
    if (!plan || !Array.isArray(plan.nodeNames) || plan.nodeNames.length < 2 ||
      !plan.nodeNames.every((name: string): boolean => reference(name)) ||
      new Set<string>(plan.nodeNames).size !== plan.nodeNames.length) { return false; }
    return plan.mode === 'global' ? plan.targetGroup === '' : plan.mode === 'rule' && reference(plan.targetGroup);
  }

  static copy(plan: ProxyChainPlan): ProxyChainPlan {
    return { label: plan.label, mode: plan.mode, targetGroup: plan.targetGroup, nodeNames: plan.nodeNames.slice() };
  }

  static sameRoute(left: ProxyChainPlan, right?: ProxyChainPlan): boolean {
    return !!right && left.mode === right.mode && left.targetGroup === right.targetGroup &&
      left.nodeNames.length === right.nodeNames.length &&
      left.nodeNames.every((name: string, i: number): boolean => right.nodeNames[i] === name);
  }

  // Profiles may be restored while a subscription is offline or has changed.
  // Keep a valid but unresolved plan until the user can repair it.
  static valid(list: ProxyChainPlan[]): boolean {
    if (!Array.isArray(list) || list.length > ChainPlans.MAX_SAVED) { return false; }
    const seen: Set<string> = new Set<string>();
    for (const plan of list) {
      if (!ChainPlans.shape(plan) || !ChainPlans.labelValid(plan.label) || seen.has(key(plan.label))) { return false; }
      seen.add(key(plan.label));
    }
    return true;
  }

  static saveError(plans: ProxyChainPlan[], label: string, replace: string, en: boolean): string {
    if (!ChainPlans.labelValid(label)) {
      return en ? 'Enter a name of 1–40 characters.' : '请输入 1 至 40 个字符的方案名称。';
    }
    if (replace && !plans.some((p: ProxyChainPlan): boolean => p.label === replace)) {
      return en ? 'The original plan was removed.' : '原方案已删除。';
    }
    if (plans.some((p: ProxyChainPlan): boolean => p.label !== replace && key(p.label) === key(label))) {
      return en ? 'A plan with this name already exists.' : '此名称已使用，请换一个名称。';
    }
    if (!replace && plans.length >= ChainPlans.MAX_SAVED) {
      return en ? 'Each profile can store 32 plans. Remove a plan first.' : '每份配置最多保存 32 个方案，请先移除一个。';
    }
    return '';
  }

  static summary(status: ChainStatus, en: boolean): string {
    const issues: string[] = [];
    if (status.missingGroup) { issues.push(en ? 'Group unavailable' : '原策略组不可用'); }
    if (status.missing.length) { issues.push(en ? 'Missing ' + status.missing.length : status.missing.length + ' 个节点已移除'); }
    if (status.outside.length) { issues.push(en ? 'Outside group ' + status.outside.length : status.outside.length + ' 个节点不在组内'); }
    if (issues.length) { return issues.join(' · '); }
    if (!status.ready) { return en ? 'Choose at least two distinct nodes.' : '请至少选择两个不同节点。'; }
    return en ? 'Ready' : '可用';
  }
}

// Built once per sheet. Names are the only durable node identifiers in Clash.
// A similar name, server address or previous position never substitutes a hop.
export class ChainCatalog {
  readonly groups: string[] = [];
  private nodes: ChainOption[] = [];
  private present: Set<string> = new Set<string>();
  private byGroup: Map<string, Set<string>> = new Map<string, Set<string>>();

  constructor(nodes: ProxyNodeItem[], groups: ProxyGroupItem[]) {
    for (const node of nodes) {
      if (node.port <= 0 || node.providerName === 'Group' || node.name === 'DIRECT' || node.name === 'REJECT') { continue; }
      this.nodes.push({ name: node.name, protocol: node.protocol });
      this.present.add(node.name);
    }
    for (const group of groups) {
      if (group.groupType !== 'Selector' || group.hidden) { continue; }
      this.groups.push(group.name);
      this.byGroup.set(group.name, new Set<string>(group.nodeNames));
    }
  }

  inspect(plan: ProxyChainPlan): ChainStatus {
    const allowed: Set<string> | undefined = plan.mode === 'global' ? undefined : this.byGroup.get(plan.targetGroup);
    const missingGroup: boolean = plan.mode === 'rule' && !allowed;
    const missing: string[] = [];
    const outside: string[] = [];
    for (const name of plan.nodeNames) {
      if (!this.present.has(name)) { missing.push(name); }
      else if (allowed && !allowed.has(name)) { outside.push(name); }
    }
    return { missingGroup: missingGroup, missing: missing, outside: outside,
      ready: !missingGroup && !missing.length && !outside.length && ChainPlans.shape(plan) };
  }

  choices(plan: ProxyChainPlan, keyword: string): ChainOption[] {
    const used: Set<string> = new Set<string>(plan.nodeNames);
    const allowed: Set<string> | undefined = this.byGroup.get(plan.targetGroup);
    const filter: string = key(keyword);
    return this.nodes.filter((item: ChainOption): boolean => !used.has(item.name) &&
      (plan.mode === 'global' || allowed?.has(item.name) === true) &&
      (!filter || key(item.name).includes(filter) || key(item.protocol).includes(filter)));
  }
}
