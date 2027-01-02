const assert = require('node:assert/strict');

module.exports = (test, runtime) => {
  const yaml = [
    'mode: rule', 'proxies:',
    '  - {name: North, type: http, server: 127.0.0.1, port: 8080}',
    '  - {name: South, type: http, server: 127.0.0.1, port: 8180, password: TEST_SECRET}',
    '  - {name: Lake, type: http, server: 127.0.0.1, port: 8280}',
    '  - {name: Hill, type: socks5, server: 127.0.0.1, port: 8380}',
    'proxy-groups:',
    '  - {name: Main, type: select, proxies: [North, South, Lake, DIRECT]}',
    '  - {name: Pacific, type: select, proxies: [Lake, Hill, DIRECT]}',
    '  - {name: Auto, type: url-test, proxies: [Lake, Hill]}',
    'rules:', '  - MATCH,Main', ''
  ].join('\n');
  const policy = text => JSON.parse(text.split('\n').find(row => row.startsWith('lexiclash: ')).slice(11));
  const draft = s => Array.from(s.getProxyChainDraft().nodeNames);
  const group = (s, name = 'Main') => s.proxyGroups.find(item => item.name === name);
  const prepare = async r => {
    const s = r.store;
    r.httpState.response.result = yaml;
    assert.equal(await s.addNewProfile('First', 'https://subscription.invalid/manual', 'url', ''), '');
    assert.equal(s.addProxyChainNode('North'), '');
    assert.equal(s.addProxyChainNode('South'), '');
    return s;
  };
  const managed = async r => {
    const s = await prepare(r);
    s.vpnEnabled = s.isRunning = true;
    s.refreshOutboundIp = async () => {};
    s.vpnManager.isSessionHealthy = async () => true;
    s.vpnManager.reloadRuntimeConfig = async () => {};
    assert.equal(await s.connectProxyChainAsync(), '');
    return s;
  };

  test('Chain lifecycle: a partial draft cannot replace or drop the live chain during a reload or reconnect', async () => {
    const r = runtime({ loaded: true });
    try {
      const s = await managed(r);
      s.getProxyChainDraft().targetGroup = 'Pacific';
      s.getProxyChainDraft().nodeNames = ['Hill'];
      assert.notEqual(s.getProxyChainValidationError(), '');
      const calls = [];
      s.vpnManager.reloadRuntimeConfig = async (...args) => { calls.push(args); };
      s.vpnManager.startVpn = async (...args) => { calls.push(args); throw new Error('mock reconnect declined'); };
      await s.restartVpnAfterConfigChangeAsync(false);
      assert.deepEqual(calls[0].slice(2), ['rule', 'Main', 'South', false]);
      assert.equal(await s.toggleRunningAsync(true), false);
      assert.match(s.lastOperationError, /mock reconnect declined/);
      assert.equal(calls.length, 2);
      for (const [text, selected] of calls) {
        assert.match(text, /dialer-proxy: "North"/);
        assert.equal(selected.Main, 'South');
        assert.equal(selected.Pacific, 'Lake');
        assert.equal(policy(text).dnsProxy, 'South');
        assert.equal(policy(text).selections.Main, 'South');
        assert.equal(policy(text).selections.Pacific, 'Lake');
      }
      assert.deepEqual(draft(s), ['Hill']);
    } finally { r.dispose(); }
  });

  test('Chain lifecycle: an unavailable live group blocks reload without installing plain nodes', async () => {
    const r = runtime({ loaded: true });
    try {
      const s = await managed(r);
      const calls = [];
      s.vpnManager.reloadRuntimeConfig = async (...args) => { calls.push(args); };
      s.vpnManager.startVpn = async (...args) => { calls.push(args); };
      for (const broken of [yaml.replaceAll('Main', 'Renamed'), yaml.replace('type: select', 'type: url-test'),
        yaml.replaceAll('South', 'West')]) {
        s.getCurrentProfile().yamlContent = broken;
        await s.restartVpnAfterConfigChangeAsync();
        assert.match(s.lastOperationError, /代理链/);
        assert.equal(await s.toggleRunningAsync(true), false);
        assert.equal(s.isRunning, true);
        assert.equal(s.chainConnected, true);
        assert.deepEqual(calls, []);
      }
    } finally { r.dispose(); }
  });

  test('Chain lifecycle: a failed first connection never saves the proposed exit', async () => {
    const r = runtime({ loaded: true });
    try {
      const s = await prepare(r);
      const before = JSON.stringify(s.selections);
      let request;
      s.vpnManager.startVpn = async (text, selected) => {
        request = [text, selected];
        throw new Error('initial start rejected');
      };
      // Errors supplied by the test bridge cross a VM realm and may stringify with a prefix.
      assert.match(await s.connectProxyChainAsync(), /^(Error: )?initial start rejected$/);
      assert.equal(request[1].Main, 'South');
      assert.equal(policy(request[0]).selections.Main, 'South');
      assert.equal(policy(request[0]).dnsProxy, 'South');
      assert.match(request[0], /dialer-proxy: "North"/);
      assert.equal(JSON.stringify(s.selections), before);
      assert.equal(group(s).selectedName, 'North');
      assert.equal(s.isChainConnecting, false);
      assert.equal(s.chainConnected, false);
    } finally { r.dispose(); }
  });

  test('Chain lifecycle: selecting a single node commits once on success and keeps the live selection on rejection', async () => {
    const r = runtime({ loaded: true });
    try {
      const s = await managed(r);
      const before = JSON.stringify(s.selections);
      const calls = [];
      let release;
      let gate;
      s.vpnManager.reloadRuntimeConfig = async (...args) => { calls.push(args); await gate; };
      for (const rejected of [true, false]) {
        gate = new Promise(resolve => { release = resolve; }).then(() => {
          if (rejected) { throw new Error('mock refused replacement'); }
        });
        const settled = new Promise(resolve => {
          const listener = () => {
            if (s.isChainConnecting) { return; }
            s.unsubscribe(listener);
            resolve();
          };
          s.subscribe(listener);
        });
        s.selectProxyInGroup(group(s).id, 'Lake');
        assert.equal(s.isChainConnecting, true);
        s.selectProxyInGroup(group(s).id, 'North');
        assert.equal(JSON.stringify(s.selections), before);
        assert.equal(s.chainConnected, true);
        assert.equal(group(s).selectedName, 'South');
        release();
        await settled;
        assert.equal(s.isChainConnecting, false);
        assert.equal(s.chainConnected, rejected);
        assert.equal(group(s).selectedName, rejected ? 'South' : 'Lake');
        assert.equal(calls.length, rejected ? 1 : 2);
        assert.equal(policy(calls.at(-1)[0]).selections.Main, 'Lake');
        assert.equal(policy(calls.at(-1)[0]).dnsProxy, 'Lake');
        assert.equal(calls.at(-1)[1].Main, 'Lake');
        assert.doesNotMatch(calls.at(-1)[0], /dialer-proxy/);
        assert.deepEqual(calls.at(-1).slice(2), ['rule', 'Main', 'Lake']);
        if (rejected) {
          assert.equal(JSON.stringify(s.selections), before);
          assert.match(s.lastOperationError, /refused replacement/);
        }
      }
      assert.deepEqual(draft(s), ['North', 'South']);
    } finally { r.dispose(); }
  });

  const plan = (label, targetGroup = 'Main', nodeNames = ['North', 'South']) =>
    ({ label, mode: targetGroup ? 'rule' : 'global', targetGroup, nodeNames });
  const saved = s => JSON.parse(JSON.stringify(s.openChainLibrary().saved));

  test('Chain plans: read-only validation agrees with compilation on malformed, ambiguous and escaped names', () => {
    const r = runtime();
    try {
      const cases = [[yaml, ['North', 'South']], [yaml, ['North', 'North']], [yaml, ['North', 'Removed']],
        [yaml.replace('name: Hill', 'name: North'), ['North', 'South']], [yaml, ['DIRECT', 'Lake']],
        ['---\n' + yaml + '---\nmode: direct\n', ['North', 'South']], ['proxies:\n  - *alias\n', ['North', 'South']],
        [yaml.replace('name: South', 'name: "S, #1"'), ['North', 'S, #1']]];
      for (const [text, names] of cases) {
        assert.equal(r.chain.validate(text, names), r.chain.build(text, names).errorMessage);
      }
    } finally { r.dispose(); }
  });

  test('Chain plans: validation uses snapshot-only workers and rejects late results after a mode or order change', async () => {
    const tasks = [];
    let hook = () => {};
    const r = runtime({ taskHook: async (name, args) => {
      if (name !== 'validateChain') return;
      tasks.push(args);
      await hook();
    } });
    try {
      const s = await prepare(r);
      assert.equal(await s.checkChainDraftAsync(), '');
      assert.equal(tasks.length, 0);
      const large = yaml + '# ' + 'z'.repeat(40000);
      assert.equal(s.saveProfileYaml(s.currentProfileId, large).valid, true);
      hook = () => { s.moveProxyChainNode(1, 0); };
      assert.match(await s.checkChainDraftAsync(), /变更/);
      assert.equal(tasks.length, 1);
      assert.equal(tasks[0][0], large);
      assert.deepEqual(tasks[0][1], ['North', 'South']);
      assert.doesNotMatch(JSON.stringify(tasks), /subscription\.invalid/);
      assert.deepEqual(draft(s), ['South', 'North']);
      hook = () => { s.setOutboundMode('global'); };
      assert.match(await s.checkChainDraftAsync(), /变更/);
      hook = () => { throw Error('worker unavailable'); };
      assert.equal(await s.checkChainDraftAsync(), '');
      assert.equal(s.isRunning, false);
      assert.equal(tasks.length, 3);
    } finally { r.dispose(); }
  });

  test('Chain preview: exports match live compilation, including selections, providers and worker fallback', async () => {
    const tasks = [];
    let unavailable = false;
    const r = runtime({ taskHook: async (name, args) => {
      tasks.push([name, args]);
      if (unavailable) throw Error('worker unavailable');
    } });
    try {
      const s = await prepare(r);
      const expected = s.buildProxyChainPreview().yamlContent;
      assert.match(expected, /TEST_SECRET/);
      assert.equal((await s.openChainPreview().build()).yamlContent, expected);
      assert.equal(tasks.length, 0);
      const extra = '\nproxy-providers:\n  Offline:\n    type: file\n    path: ./offline.yaml\n# ' + 'a'.repeat(40000);
      assert.equal(s.saveProfileYaml(s.currentProfileId, yaml + extra).valid, true);
      s.rememberProxySelection('Pacific', 'Hill');
      for (const mode of ['rule', 'global']) {
        s.setOutboundMode(mode);
        s.getProxyChainDraft().nodeNames = ['North', 'South'];
        for (unavailable of [false, true]) {
          tasks.length = 0;
          const action = s.openChainPreview();
          const result = await action.build();
          assert.equal(result.errorMessage, '');
          assert.deepEqual(tasks.map(([name]) => name), ['prepareSource', 'renderChain']);
          assert.doesNotMatch(JSON.stringify(tasks), /subscription\.invalid/);
          const compiled = s.buildProxyChainPreview().yamlContent;
          assert.equal(result.yamlContent, compiled);
          assert.equal(policy(compiled).selections.Pacific, 'Hill');
          assert.equal(policy(compiled).selections[mode === 'global' ? 'GLOBAL' : 'Main'], 'South');
          const tunnel = s.prepareTunnel(s.getCurrentProfile(), true);
          assert.equal(tunnel.yaml, compiled);
          assert.deepEqual({ ...tunnel.selected }, policy(compiled).selections);
          assert.equal(s.isRunning, false);
          assert.equal(action.current(), true);
        }
      }
    } finally { r.dispose(); }
  });

  test('Chain preview: late results never reveal an old export after a draft, profile, selection or policy change', async () => {
    let onTask = () => {};
    const r = runtime({ taskHook: async name => onTask(name) });
    try {
      const s = await prepare(r);
      assert.equal(s.saveProfileYaml(s.currentProfileId, yaml + '# ' + 'a'.repeat(40000)).valid, true);
      for (const mutate of [
        () => { s.moveProxyChainNode(1, 0); },
        () => { s.ipv6Enabled = !s.ipv6Enabled; },
        () => { s.getCurrentProfile().yamlContent += 'x'; },
        () => { s.rememberProxySelection('Pacific', group(s, 'Pacific').selectedName === 'Lake' ? 'Hill' : 'Lake'); },
        () => { group(s, 'Pacific').selectedName = group(s, 'Pacific').selectedName === 'Lake' ? 'Hill' : 'Lake'; }
      ]) {
        for (const stage of ['prepareSource', 'renderChain']) {
          const action = s.openChainPreview();
          onTask = name => { if (name === stage) mutate(); };
          const result = await action.build();
          assert.equal(result.yamlContent, '');
          assert.match(result.errorMessage, /变更/);
          assert.equal(action.current(), false);
          assert.equal((await action.build()).yamlContent, '');
        }
      }
      onTask = () => {};
      const action = s.openChainPreview();
      s.proxyNodes[0].delayMs = 42;
      assert.equal(action.current(), true);
      s.profiles = [];
      assert.equal(s.openChainPreview(), null);
      assert.equal(action.current(), false);
      assert.equal((await action.build()).yamlContent, '');
    } finally { r.dispose(); }
  });

  test('Chain plans: saved copies, labels and draft order survive restart with no endpoint or credential duplication', async () => {
    const r = runtime({ loaded: true });
    try {
      const s = await prepare(r);
      const first = s.openChainLibrary();
      first.draft.label = 'Work';
      assert.equal(first.save(first.draft, ''), '');
      first.draft.nodeNames.reverse();
      assert.equal(first.current(), false);
      assert.notEqual(first.remove('Work'), '');
      assert.deepEqual(saved(s), [plan('Work')]);
      assert.deepEqual(draft(s), ['North', 'South']);
      assert.equal(s.isRunning, false);
      assert.equal(s.openChainLibrary().save(plan('Weekend', 'Pacific', ['Hill', 'Lake']), ''), '');
      assert.equal(s.openChainLibrary().save(plan('Everywhere', '', ['South', 'Hill']), ''), '');
      const encoded = JSON.stringify(s.getCurrentProfile().savedChains);
      assert.doesNotMatch(encoded, /TEST_SECRET|127\.0\.0\.1|8080|https:|password/);
      s.persistState();
      const id = s.currentProfileId;
      r.AppStateStore.instance = null;
      const cold = r.AppStateStore.getInstance();
      cold.initialize('/sandbox');
      assert.equal(cold.currentProfileId, id);
      assert.equal(JSON.stringify(cold.getCurrentProfile().savedChains), encoded);
      assert.deepEqual(draft(cold), ['North', 'South']);
      assert.equal(cold.chainConnected, false);
      assert.equal(await cold.addNewProfile('Second', '', 'file', yaml), '');
      assert.deepEqual(saved(cold), []);
      assert.equal(cold.openChainLibrary().save(plan('Work'), ''), '');
      cold.selectProfile(id);
      assert.equal(JSON.stringify(saved(cold)), encoded);
    } finally { r.dispose(); }
  });

  test('Chain plans: edits and loading another rule group leave the active chain unchanged until explicitly applied', async () => {
    const r = runtime({ loaded: true });
    try {
      const s = await managed(r);
      const calls = [];
      s.vpnManager.reloadRuntimeConfig = async (...args) => { calls.push(args); };
      const live = JSON.stringify(s.openChainLibrary().live);
      const selected = JSON.stringify(s.selections);
      const next = plan('Afternoon', 'Pacific', ['Lake', 'Hill']);
      assert.equal(s.openChainLibrary().save(next, ''), '');
      assert.equal(s.openChainLibrary().use(next), '');
      assert.equal(s.getProxyChainDraft().targetGroup, 'Pacific');
      assert.deepEqual(draft(s), ['Lake', 'Hill']);
      next.nodeNames.pop();
      assert.equal(s.isProxyChainDraftApplied(), false);
      assert.equal(s.chainConnected, true);
      assert.equal(JSON.stringify(s.openChainLibrary().live), live);
      assert.equal(JSON.stringify(s.selections), selected);
      assert.equal(s.openChainLibrary().remove('Afternoon'), '');
      assert.deepEqual(saved(s), []);
      assert.deepEqual(calls, []);
      await s.restartVpnAfterConfigChangeAsync();
      assert.equal(calls.length, 1);
      assert.equal(policy(calls[0][0]).selections.Main, 'South');
      assert.equal(policy(calls[0][0]).selections.Pacific, 'Lake');
      assert.equal(policy(calls[0][0]).dnsProxy, 'South');
      assert.match(calls[0][0], /dialer-proxy: "North"/);
      assert.equal(await s.connectProxyChainAsync(), '');
      assert.equal(calls.length, 2);
      assert.deepEqual(calls[1].slice(2), ['rule', 'Pacific', 'Hill']);
      assert.equal(policy(calls[1][0]).dnsProxy, 'Hill');
      assert.equal(policy(calls[1][0]).selections.Pacific, 'Hill');
      assert.match(calls[1][0], /dialer-proxy: "Lake"/);
      assert.equal(s.isProxyChainDraftApplied(), true);
      assert.equal(s.openChainLibrary().live.targetGroup, 'Pacific');
    } finally { r.dispose(); }
  });

  test('Chain plans: incompatible modes never switch traffic, duplicate or out-of-group hops cannot be loaded', async () => {
    const r = runtime();
    try {
      const s = await prepare(r);
      const lib = s.openChainLibrary();
      const global = plan('Shared', '', ['North', 'Hill']);
      assert.match(lib.use(global), /全局/);
      assert.equal(s.outboundMode, 'rule');
      assert.deepEqual(draft(s), ['North', 'South']);
      for (const invalid of [plan('Same', 'Main', ['Lake', 'Lake']), plan('Bad', 'Main', ['North']),
        plan('Foreign', 'Main', ['Lake', 'Hill']), plan('Auto', 'Auto', ['Lake', 'Hill']),
        plan('Direct', 'Main', ['Lake', 'DIRECT']), plan('Missing', 'New', ['Lake', 'Hill'])]) {
        assert.notEqual(lib.use(invalid), '');
        assert.notEqual(lib.save(invalid, ''), '');
        assert.deepEqual(draft(s), ['North', 'South']);
      }
      assert.equal(lib.save(global, ''), '');
      s.setOutboundMode('global');
      const current = s.openChainLibrary();
      assert.equal(current.use(current.saved[0]), '');
      assert.deepEqual(draft(s), ['North', 'Hill']);
      assert.equal(s.outboundMode, 'global');
      assert.equal(s.getProxyChainDraft().targetGroup, 'Main');
      assert.equal(s.chainConnected, false);
      assert.equal(s.isRunning, false);
    } finally { r.dispose(); }
  });

  test('Chain plans: subscription changes report exact missing references and require explicit repairs', async () => {
    const r = runtime();
    try {
      const s = await prepare(r);
      const profile = s.getCurrentProfile();
      assert.equal(s.openChainLibrary().save(plan('Original'), ''), '');
      const stale = s.openChainLibrary();
      r.httpState.response.result = yaml.replaceAll('Main', 'New').replaceAll('South', 'South Pacific');
      assert.equal(await s.syncProfileById(profile.id), '');
      assert.equal(stale.current(), false);
      assert.notEqual(stale.remove('Original'), '');
      const lib = s.openChainLibrary();
      assert.deepEqual(saved(s), [plan('Original')]);
      const broken = lib.saved[0];
      const status = lib.catalog.inspect(broken);
      assert.equal(status.missingGroup, true);
      assert.deepEqual(Array.from(status.missing), ['South']);
      assert.equal(status.ready, false);
      assert.notEqual(lib.use(broken), '');
      assert.equal(lib.catalog.choices(broken, '').length, 0);
      assert.deepEqual(Array.from(lib.catalog.groups), ['New', 'Pacific']);
      broken.targetGroup = 'New';
      assert.deepEqual(Array.from(lib.catalog.choices(broken, 'PAC'), d => d.name), ['South Pacific']);
      assert.deepEqual(Array.from(lib.catalog.choices(broken, 'http'), d => d.name), ['South Pacific', 'Lake']);
      broken.nodeNames[1] = 'Hill';
      assert.deepEqual(Array.from(lib.catalog.inspect(broken).outside), ['Hill']);
      broken.nodeNames[1] = 'Lake';
      assert.equal(lib.catalog.inspect(broken).ready, true);
      assert.equal(lib.save(broken, 'Original'), '');
      assert.deepEqual(draft(s), ['North', 'South']);
      assert.equal(s.getProxyChainDraft().targetGroup, 'Main');
      assert.equal(s.openChainLibrary().use(broken), '');
      assert.deepEqual(draft(s), ['North', 'Lake']);
      assert.equal(s.getProxyChainDraft().targetGroup, 'New');
      assert.equal(s.isRunning, false);
      assert.equal(s.getProxyChainValidationError(), '');
    } finally { r.dispose(); }
  });

  test('Chain plans: conflicts, renames, size limit, stale sheet callbacks and busy updates are guarded', async () => {
    const r = runtime();
    try {
      const s = await prepare(r);
      const a = s.openChainLibrary();
      const b = s.openChainLibrary();
      assert.equal(a.save(plan('Trip'), ''), '');
      assert.notEqual(b.save(plan('Later'), ''), '');
      const lib = s.openChainLibrary();
      for (const label of ['', ' ', ' Wrong ', 'Trip', 'tRIP', 'line\nbreak', 'abc\u202Edef', '😃'.repeat(21)]) {
        assert.notEqual(lib.save(plan(label), ''), '', label);
      }
      assert.notEqual(lib.save(plan('Other'), 'Absent'), '');
      s.isChainConnecting = true;
      assert.notEqual(lib.remove('Trip'), '');
      s.isChainConnecting = false;
      assert.equal(lib.save(plan('TRIP'), 'Trip'), '');
      const old = s.openChainLibrary();
      s.moveProxyChainNode(1, 0);
      assert.notEqual(old.use(old.saved[0]), '');
      assert.deepEqual(draft(s), ['South', 'North']);
      for (let i = 1; i <= 31; i++) {
        assert.equal(s.openChainLibrary().save(plan('Trip ' + i), ''), '');
      }
      assert.equal(saved(s).length, 32);
      assert.notEqual(s.openChainLibrary().save(plan('Excess'), ''), '');
      assert.equal(s.openChainLibrary().save(plan('Updated'), 'TRIP'), '');
      assert.deepEqual(saved(s)[0], plan('Updated'));
      assert.equal(saved(s).length, 32);
    } finally { r.dispose(); }
  });

  test('Chain plans: portable backup detects only plan or pin changes, isolates copies, supports legacy and rejects bad shapes', async () => {
    const r = runtime();
    try {
      const s = await prepare(r);
      const p = s.getCurrentProfile();
      const legacy = await s.exportBackupContentAsync();
      assert.equal(s.openChainLibrary().save(plan('Trip'), ''), '');
      const encoded = await s.exportBackupContentAsync();
      const older = await s.previewBackupAsync(legacy);
      assert.equal(older.report.rows[0].match, 'changed');
      assert.equal(older.report.savedChains, 0);
      older.discard();
      const one = await s.previewBackupAsync(encoded);
      assert.equal(one.report.rows[0].match, 'same');
      assert.equal(one.report.savedChains, 1);
      assert.equal(one.report.rows[0].savedChains, 1);
      assert.doesNotMatch(JSON.stringify(one.report), /North|South|Trip|TEST_SECRET/);
      assert.equal(await one.apply('copy', [0]), '');
      const copy = s.profiles[1];
      assert.notEqual(copy.id, p.id);
      assert.deepEqual(Array.from(copy.savedChains[0].nodeNames), ['North', 'South']);
      assert.equal(s.openChainLibrary().remove('Trip'), '');
      assert.equal(p.savedChains, undefined);
      assert.equal(copy.savedChains.length, 1);
      assert.equal(await s.restoreBackupContentAsync(encoded), '');
      assert.deepEqual(saved(s), [plan('Trip')]);
      const snapshot = JSON.parse(JSON.parse(encoded).payload);
      for (const bad of [null, {}, 1, [null], [plan('Name'), plan('NAME')], [plan('A', '', [123, 456])],
          [plan('A', 'Main', ['North', 'North'])], [plan('')], [{ ...plan('Wrong'), mode: 'direct' }]]) {
        const payload = structuredClone(snapshot);
        payload.profiles[0].savedChains = bad;
        assert.notEqual((await s.previewBackupAsync(JSON.stringify(payload))).error, '');
        assert.deepEqual(saved(s), [plan('Trip')]);
      }
      const changed = structuredClone(snapshot);
      changed.profiles[0].localProxyNames = { prepend: [], append: ['North'],
        groupPins: [{ nodeName: 'North', groupName: 'Main' }] };
      assert.equal((await s.previewBackupAsync(JSON.stringify(changed))).report.rows[0].match, 'changed');
      assert.equal(await s.restoreBackupContentAsync(legacy), '');
      assert.deepEqual(saved(s), []);
    } finally { r.dispose(); }
  });
};
