const assert = require('node:assert/strict');

module.exports = (test, runtime) => {
  const text = [
    'mixed-port: 8170', 'proxies:',
    '  - {name: North, type: http, server: 127.0.0.1, port: 8100}',
    '  - {name: River, type: http, server: 127.0.0.1, port: 8101}',
    '  - {name: Hill, type: socks5, server: 127.0.0.1, port: 8102, dialer-proxy: North}',
    'proxy-groups:', '  - {name: Pool, type: select, proxies: [North, River, Hill, DIRECT]}',
    'rules:', '  - MATCH,Pool', ''
  ].join('\n');
  const other = text.replaceAll('Pool', 'Lake').replaceAll('North', 'Wood').replace('8170', '8377');
  const large = text + '# ' + 'q'.repeat(32768) + '\n';
  const readPolicy = yaml => JSON.parse(yaml.split('\n').find(line => line.startsWith('lexiclash: ')).slice(11));
  const blocked = () => {
    let open;
    let entered;
    const pending = new Promise(done => { open = done; });
    const ready = new Promise(done => { entered = done; });
    return { open, ready, wait: async (...args) => { entered(args); await pending; } };
  };
  async function prepare(r, first = text) {
    const s = r.store;
    s.localeLang = 'en_US';
    assert.equal(await s.addNewProfile('First', '', 'file', first), '');
    const a = s.getCurrentProfile();
    assert.equal(await s.addNewProfile('Last', '', 'file', other), '');
    const b = s.getCurrentProfile();
    s.outboundMode = 'global';
    s.isRunning = s.vpnEnabled = true;
    s.chainConnected = true;
    s.connectedChainNames = ['Wood', 'Hill'];
    s.connectedChainGroup = 'GLOBAL';
    s.selections = [
      { profileId: b.id, groupName: 'GLOBAL', nodeName: 'Hill' },
      { profileId: b.id, groupName: 'Lake', nodeName: 'Hill' },
      { profileId: a.id, groupName: 'Pool', nodeName: 'River' }
    ];
    s.overrideRules = [a, b].map((p, index) => ({
      id: p.id, profileId: p.id, ruleType: 'DOMAIN-SUFFIX', payload: index ? 'second.test' : 'first.test',
      targetGroup: index ? 'Lake' : 'Pool', enabled: true, noResolve: false
    }));
    s.vpnManager.isSessionHealthy = async () => true;
    s.refreshOutboundIp = async () => {};
    s.persistState();
    return { s, a, b };
  }

  test('Profile switch: wait for one confirmed reload with only the target profile, policy, port and picks', async () => {
    const r = runtime();
    try {
      const { s, a, b } = await prepare(r);
      const beforeFile = r.disk.get('/sandbox/yueying-state.json');
      const gate = blocked();
      let calls = 0;
      s.vpnManager.reloadRuntimeConfig = async (...args) => { calls++; await gate.wait(...args); };
      const pending = s.selectProfile(a.id);
      const [yaml, picks, mode, group, pick, close, confirm] = await gate.ready;
      const policy = readPolicy(yaml);
      assert.deepEqual(policy.selections, { Pool: 'River', GLOBAL: 'River' });
      assert.deepEqual({ ...picks }, policy.selections);
      assert.equal(policy.dnsProxy, 'River');
      assert.equal(policy.mixedPort, 8170);
      assert.deepEqual(policy.rules, ['DOMAIN-SUFFIX,first.test,Pool']);
      assert.deepEqual([mode, group, pick, close, confirm], ['global', 'GLOBAL', 'River', true, true]);
      assert.match(yaml, /dialer-proxy: North/);
      assert.equal(s.getCurrentProfile(), b);
      assert.equal(s.pendingProfileId, a.id);
      assert.equal(s.routeBusy, true);
      assert.equal(s.chainConnected, true);
      assert.equal(s.mixedPort, 8377);
      assert.notEqual(await s.selectProfile(a.id), '');
      assert.notEqual(await s.deleteProfile(a.id), '');
      assert.notEqual(await s.deleteProfile(b.id), '');
      assert.notEqual(await s.setOutboundMode('rule'), '');
      assert.equal(s.saveProfileYaml(a.id, other).valid, false);
      assert.notEqual(await s.addNewProfile('Other', '', 'file', text), '');
      assert.equal(s.profiles.length, 2);
      assert.equal(r.disk.get('/sandbox/yueying-state.json'), beforeFile);
      gate.open();
      assert.equal(await pending, '');
      assert.equal(s.getCurrentProfile(), a);
      assert.equal(s.pendingProfileId, '');
      assert.equal(s.routeBusy, false);
      assert.equal(s.chainConnected, false);
      assert.deepEqual(Array.from(s.connectedChainNames), []);
      assert.equal(s.mixedPort, 8170);
      assert.equal(s.proxyGroups[0].selectedName, 'River');
      assert.equal(calls, 1);
    } finally { r.dispose(); }
  });

  test('Profile switch: rejected switches, imports and active deletions preserve both profiles and the live chain', async () => {
    const r = runtime();
    try {
      const { s, a, b } = await prepare(r);
      const file = r.disk.get('/sandbox/yueying-state.json');
      const state = () => JSON.stringify([s.profiles, s.selections, s.chains, s.overrideRules, s.proxyGroups, s.connectedChainNames]);
      const original = state();
      let attempts = 0;
      s.vpnManager.reloadRuntimeConfig = async () => { attempts++; throw new Error('TEST_PRIVATE_URL'); };
      for (const operation of [
        () => s.selectProfile(a.id),
        () => s.deleteProfile(b.id),
        () => s.addNewProfile('Fresh', '', 'file', text)
      ]) {
        const error = await operation();
        assert.match(error, /not confirmed/);
        assert.equal(s.lastOperationError, error);
        assert.doesNotMatch(error, /TEST_PRIVATE_URL/);
        assert.equal(s.getCurrentProfile(), b);
        assert.equal(s.chainConnected, true);
        assert.equal(s.routeBusy, false);
        assert.equal(state(), original);
        assert.equal(r.disk.get('/sandbox/yueying-state.json'), file);
      }
      assert.equal(attempts, 3);
      s.vpnManager.isSessionHealthy = async () => false;
      assert.match(await s.selectProfile(a.id), /unavailable/);
      assert.equal(attempts, 3);
      assert.equal(state(), original);
    } finally { r.dispose(); }
  });

  test('Profile switch: delete only after verifying a replacement, remove only the deleted profile data', async () => {
    const r = runtime();
    try {
      const { s, a, b } = await prepare(r);
      const gate = blocked();
      s.vpnManager.reloadRuntimeConfig = gate.wait;
      const pending = s.deleteProfile(b.id);
      await gate.ready;
      assert.equal(s.profiles.length, 2);
      assert.equal(s.overrideRules.length, 2);
      gate.open();
      assert.equal(await pending, '');
      assert.equal(s.getCurrentProfile(), a);
      assert.deepEqual(Array.from(s.profiles, p => p.id), [a.id]);
      assert.deepEqual(Array.from(s.overrideRules, p => p.profileId), [a.id]);
      assert.deepEqual(Array.from(s.selections, p => p.profileId), [a.id]);
      assert.equal(JSON.parse(r.disk.get('/sandbox/yueying-state.json')).currentProfileId, a.id);
      assert.equal(s.chainConnected, false);
      assert.equal(s.isRunning, true);
    } finally { r.dispose(); }
  });

  test('Profile switch: stale parse, health and controller replies cannot replace a new session', async () => {
    for (const step of ['parse', 'health', 'reload']) {
      const gate = blocked();
      let armed = false;
      const r = runtime({ taskHook: async name => {
        if (armed && name === 'prepareSource' && step === 'parse') { await gate.wait(); }
      } });
      try {
        const { s, a, b } = await prepare(r, large);
        let sessionId = 'original';
        s.vpnManager.getRuntimeStatus = () => ({ sessionId });
        s.vpnManager.isSessionHealthy = async () => {
          if (step === 'health') { await gate.wait(); }
          return true;
        };
        let calls = 0;
        s.vpnManager.reloadRuntimeConfig = async () => {
          calls++;
          if (step === 'reload') { await gate.wait(); }
        };
        armed = true;
        const pending = s.selectProfile(a.id);
        await gate.ready;
        sessionId = 'replacement';
        gate.open();
        assert.match(await pending, /changed/);
        assert.equal(s.routeBusy, false);
        assert.equal(s.getCurrentProfile(), b);
        assert.equal(calls, step === 'reload' ? 1 : 0);
      } finally { r.dispose(); }
    }
  });

  test('Profile switch: keep instant small offline switching, parse large documents once off the UI thread', async () => {
    const jobs = [];
    const r = runtime({ taskHook: async name => { jobs.push(name); } });
    try {
      const { s, a, b } = await prepare(r, large);
      s.isRunning = s.vpnEnabled = s.chainConnected = false;
      jobs.length = 0;
      const pending = s.selectProfile(a.id);
      assert.equal(s.getCurrentProfile(), b);
      assert.equal(s.pendingProfileId, a.id);
      assert.equal(await pending, '');
      assert.equal(s.getCurrentProfile(), a);
      assert.deepEqual(jobs, ['prepareSource']);
      const ready = s.selectProfile(b.id);
      assert.equal(s.getCurrentProfile(), b);
      assert.equal(await ready, '');
      a.yamlContent = 'invalid';
      assert.notEqual(await s.selectProfile(a.id), '');
      assert.equal(s.getCurrentProfile(), b);
      assert.equal(s.pendingProfileId, '');
      assert.deepEqual(jobs, ['prepareSource']);
    } finally { r.dispose(); }
  });

  test('Profile switch: only a successful import becomes the active profile, including on a running tunnel', async () => {
    const r = runtime();
    try {
      const { s, b } = await prepare(r);
      let captured;
      s.vpnManager.reloadRuntimeConfig = async (...args) => {
        assert.equal(s.getCurrentProfile(), b);
        assert.equal(s.profiles.length, 2);
        captured = readPolicy(args[0]);
      };
      assert.equal(await s.addNewProfile('New', '', 'file', text), '');
      assert.equal(s.profiles.length, 3);
      assert.equal(s.getCurrentProfile().label, 'New');
      assert.equal(s.chainConnected, false);
      assert.deepEqual(captured.rules, []);
      assert.deepEqual(captured.selections, { Pool: 'North', GLOBAL: 'North' });
      assert.equal(captured.dnsProxy, 'North');
    } finally { r.dispose(); }
  });

  test('Profile switch: retain the last profile until the controller confirms stop and allow a retry', async () => {
    const r = runtime();
    try {
      const { s, a, b } = await prepare(r);
      assert.equal(await s.deleteProfile(a.id), '');
      const gate = blocked();
      s.vpnManager.stopVpn = async () => {
        await gate.wait();
        throw Error('unable to stop');
      };
      const pending = s.deleteProfile(b.id);
      await gate.ready;
      assert.equal(s.getCurrentProfile(), b);
      assert.equal(s.profiles.length, 1);
      assert.notEqual(await s.deleteProfile(b.id), '');
      gate.open();
      assert.notEqual(await pending, '');
      assert.equal(s.getCurrentProfile(), b);
      s.isRunning = s.vpnEnabled = true;
      let stopped = false;
      s.vpnManager.stopVpn = async () => { stopped = true; };
      assert.equal(await s.deleteProfile(b.id), '');
      assert.equal(stopped, true);
      assert.equal(s.profiles.length, 0);
      assert.equal(s.currentProfileId, '');
      assert.equal(s.proxyGroups.length, 0);
      assert.equal(s.proxyNodes.length, 0);
    } finally { r.dispose(); }
  });

  test('Profile switch: advanced source uses the native summary before publishing, with no stale rows on failure', async () => {
    const r = runtime();
    try {
      const { s, a, b } = await prepare(r);
      s.isRunning = s.vpnEnabled = s.chainConnected = false;
      a.yamlContent = 'advanced-fixture';
      r.controller.hasOfflineNativeProbes = () => true;
      r.controller.inspectProfileNative = async () => JSON.stringify({ error: 'UNEXPOSED_NATIVE_ERROR' });
      const denied = await s.selectProfile(a.id);
      assert.notEqual(denied, '');
      assert.doesNotMatch(denied, /UNEXPOSED_NATIVE_ERROR/);
      assert.equal(s.getCurrentProfile(), b);
      const gate = blocked();
      r.controller.inspectProfileNative = async () => {
        await gate.wait();
        return JSON.stringify({
          entries: [{ name: 'Sea', type: 'http' }],
          groups: [{ name: 'Remote', type: 'select', all: ['Sea'], now: 'Sea' }]
        });
      };
      const pending = s.selectProfile(a.id);
      await gate.ready;
      assert.equal(s.getCurrentProfile(), b);
      assert.equal(s.routeBusy, true);
      gate.open();
      assert.equal(await pending, '');
      assert.equal(s.getCurrentProfile(), a);
      assert.equal(s.proxyGroups[0].name, 'Remote');
      assert.equal(s.proxyGroups[0].selectedName, 'Sea');
      assert.equal(s.getNodeByName('Wood'), null);
    } finally { r.dispose(); }
  });
};
