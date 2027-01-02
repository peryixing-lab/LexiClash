const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const path = require('node:path');

module.exports = (test, runtime) => {
  const yaml = [
    'mode: rule', 'proxies:',
    '  - {name: North, type: http, server: 127.0.0.1, port: 8080}',
    '  - {name: Lake, type: http, server: 127.0.0.1, port: 8100}',
    '  - {name: Hill, type: socks5, server: 127.0.0.1, port: 8200, dialer-proxy: North}',
    'proxy-groups:',
    '  - {name: Main, type: select, proxies: [North, Lake, West, DIRECT]}',
    '  - {name: West, type: select, proxies: [Lake, Hill, DIRECT]}',
    '  - {name: Auto, type: url-test, proxies: [Lake, Hill]}',
    'rules:', '  - MATCH,Main', ''
  ].join('\n');
  const policy = text => JSON.parse(text.split('\n').find(row => row.startsWith('lexiclash: ')).slice(11));
  const group = (s, name = 'Main') => s.proxyGroups.find(item => item.name === name);
  const prepare = async (r, text = yaml) => {
    const s = r.store;
    assert.equal(await s.addNewProfile('QA', '', 'file', text), '');
    s.localeLang = 'en_US';
    s.isRunning = s.vpnEnabled = true;
    s.refreshOutboundAndServices = () => {};
    s.vpnManager.isSessionHealthy = async () => true;
    s.persistState();
    return s;
  };

  test('Proxy choice: regular switches publish only after acceptance, guard overlapping work and keep authored chains', async () => {
    const r = runtime();
    try {
      const s = await prepare(r);
      const main = group(s);
      for (const reject of [true, false]) {
        const before = JSON.stringify(s.selections);
        const beforeFile = r.disk.get('/sandbox/yueying-state.json');
        let confirm;
        let receive;
        const gate = new Promise(resolve => { confirm = resolve; });
        const entered = new Promise(resolve => { receive = resolve; });
        s.vpnManager.reloadRuntimeConfig = async (...args) => {
          receive(args);
          await gate;
          if (reject) throw new Error('server rejected TEST_SECRET');
        };
        const result = s.selectProxyInGroup(main.id, 'Lake');
        assert.equal(s.pendingProxyGroup, 'Main');
        assert.equal(s.pendingProxyName, 'Lake');
        assert.deepEqual(Array.from(s.quickChoices(main, 'recent', '')), []);
        const [config, selected, mode, target, pick] = await entered;
        assert.equal(mode, 'rule');
        assert.equal(target, 'Main');
        assert.equal(pick, 'Lake');
        assert.equal(selected.Main, 'Lake');
        assert.equal(policy(config).selections.Main, 'Lake');
        assert.equal(policy(config).dnsProxy, 'Lake');
        assert.match(config, /dialer-proxy: North/);
        assert.notEqual(await s.selectProxyInGroup(main.id, 'North'), '');
        s.setOutboundMode('global');
        s.deleteProfile(s.currentProfileId);
        assert.equal(s.profiles.length, 1);
        assert.equal(s.outboundMode, 'rule');
        assert.equal(group(s).selectedName, 'North');
        assert.equal(JSON.stringify(s.selections), before);
        assert.equal(s.getActiveSelectedProxyNode().name, 'North');
        assert.equal(r.disk.get('/sandbox/yueying-state.json'), beforeFile);
        confirm();
        const message = await result;
        assert.equal(message.length > 0, reject);
        assert.equal(s.routeBusy, false);
        assert.equal(group(s).selectedName, reject ? 'North' : 'Lake');
        assert.deepEqual(Array.from(s.quickChoices(group(s), 'recent', '')), reject ? [] : ['Lake', 'North']);
        assert.equal(s.lastOperationError, message);
        assert.doesNotMatch(message + JSON.stringify(s.coreLogs), /TEST_SECRET/);
        assert.equal(JSON.stringify(s.selections) === before, reject);
        s.persistState();
        const restarted = new r.AppStateStore();
        restarted.initialize('/sandbox');
        assert.equal(group(restarted).selectedName, reject ? 'North' : 'Lake');
      }
    } finally { r.dispose(); }
  });

  test('Proxy choice: global secondary group selection controls DNS and the exit through a subsequent reload', async () => {
    const r = runtime();
    try {
      const s = await prepare(r);
      s.outboundMode = 'global';
      s.autoCloseConnections = false;
      s.liveConnections = [{ id: 'keep' }];
      const calls = [];
      s.vpnManager.reloadRuntimeConfig = async (...args) => { calls.push(args); };
      assert.equal(await s.selectProxyInGroup(group(s, 'West').id, 'Hill'), '');
      assert.equal(calls.length, 1);
      const [config, selections, mode, name, target, close] = calls[0];
      assert.deepEqual([mode, name, target, close], ['global', 'West', 'Hill', false]);
      assert.equal(policy(config).dnsProxy, 'Hill');
      assert.equal(selections.West, 'Hill');
      assert.equal(selections.GLOBAL, 'Hill');
      assert.equal(s.getActiveSelectedProxyNode().name, 'Hill');
      assert.equal(s.liveConnections.length, 1);
      await s.restartVpnAfterConfigChangeAsync(false);
      assert.equal(calls[1][1].GLOBAL, 'Hill');
      assert.equal(policy(calls[1][0]).dnsProxy, 'Hill');
      s.persistState();
      const next = new r.AppStateStore();
      next.initialize('/sandbox');
      const restart = next.prepareTunnel(next.getCurrentProfile(), false);
      assert.equal(restart.selected.GLOBAL, 'Hill');
      assert.equal(policy(restart.yaml).dnsProxy, 'Hill');
    } finally { r.dispose(); }
  });

  test('Proxy choice: a late session or edited source cannot change a replacement profile', async () => {
    for (const phase of ['before', 'session', 'replace', 'stop']) {
      let transferred;
      let continueScan;
      const scan = new Promise(resolve => { transferred = resolve; });
      const gate = new Promise(resolve => { continueScan = resolve; });
      let enabled = false;
      const r = runtime({ taskHook: (name, args) => {
        if (enabled && name === 'applyProfilePolicy') {
          transferred(args);
          return gate;
        }
      } });
      try {
        const s = await prepare(r, yaml + '# ' + 'x'.repeat(33000));
        enabled = true;
        let calls = 0;
        let session = 'original';
        s.vpnManager.getRuntimeStatus = () => ({ sessionId: session });
        s.vpnManager.reloadRuntimeConfig = async () => {
          calls++;
          if (phase === 'session') session = 'reconnected';
          if (phase === 'replace') s.profiles = [{ ...s.profiles[0] }];
          if (phase === 'stop') s.isRunning = false;
        };
        const before = JSON.stringify(s.selections);
        const result = s.selectProxyInGroup(group(s).id, 'Lake');
        await scan;
        if (phase === 'before') s.getCurrentProfile().yamlContent += '# edited\n';
        continueScan();
        assert.notEqual(await result, '');
        assert.equal(calls, phase === 'before' ? 0 : 1);
        assert.equal(s.routeBusy, false);
        assert.equal(group(s).selectedName, 'North');
        assert.equal(JSON.stringify(s.selections), before);
      } finally { continueScan(); r.dispose(); }
    }
  });

  test('Proxy choice: selecting the fastest filtered node never falls back to the whole group', async () => {
    const r = runtime();
    try {
      const s = await prepare(r);
      const main = group(s);
      s.getNodeByName('North').delayMs = 8;
      s.getNodeByName('Lake').delayMs = 99;
      let calls = 0;
      s.vpnManager.reloadRuntimeConfig = async () => { calls++; };
      for (const names of [[], ['Hill'], ['DIRECT'], ['West']]) {
        assert.equal((await s.selectFastestNodeInGroupAsync(main.id, new Set(names))).ok, false);
      }
      assert.equal(calls, 0);
      const match = await s.selectFastestNodeInGroupAsync(main.id, new Set(['Lake']));
      assert.equal(match.nodeName, 'Lake');
      assert.equal(group(s).selectedName, 'Lake');
      s.vpnManager.reloadRuntimeConfig = async () => { throw Error('refused'); };
      assert.equal((await s.selectFastestNodeInGroupAsync(main.id)).ok, false);
      assert.equal(group(s).selectedName, 'Lake');
      assert.equal(calls, 1);
    } finally { r.dispose(); }
  });

  test('Proxy choice: a saved exit removed by a subscription falls back to a valid member', async () => {
    const r = runtime();
    try {
      const s = await prepare(r);
      s.isRunning = s.vpnEnabled = false;
      s.outboundMode = 'global';
      await s.selectProxyInGroup(group(s, 'West').id, 'Hill');
      assert.equal(policy(s.buildVpnRuntimeYaml(yaml)).dnsProxy, 'Hill');
      const next = yaml.replaceAll('Hill', 'Brook');
      const revised = policy(s.buildVpnRuntimeYaml(next, 7890));
      assert.equal(revised.selections.GLOBAL, 'North');
      assert.equal(revised.dnsProxy, 'North');
      assert.equal(revised.selections.West, 'Lake');
    } finally { r.dispose(); }
  });

  test('Proxy choice: a rejected group or mismatched GLOBAL confirmation restores previous runtime and files', async () => {
    for (const failed of ['West', 'GLOBAL', '']) {
      const configs = [];
      const selections = new Map();
      let closes = 0;
      const r = runtime({ vpnHooks: { httpHandler: async (url, options) => {
        if (url.endsWith('/configs?force=true')) {
          configs.push(JSON.parse(options.extraData).payload);
          return { responseCode: 204, result: '' };
        }
        if (url.includes('/proxies/')) {
          const name = decodeURIComponent(url.split('/proxies/')[1]);
          if (options.method === 'PUT') {
            selections.set(name, JSON.parse(options.extraData).name);
            return { responseCode: 204, result: '' };
          }
          return { responseCode: 200, result: JSON.stringify({ now: name === failed ? 'North' : selections.get(name) }) };
        }
        if (url.endsWith('/connections') && options.method === 'DELETE') closes++;
        return { responseCode: 200, result: JSON.stringify({ mode: 'global' }) };
      } } });
      try {
        const s = await prepare(r);
        s.outboundMode = 'global';
        const initial = s.buildVpnRuntimeYaml(yaml);
        const previous = JSON.stringify(policy(initial).selections);
        r.disk.set('/sandbox/config.yaml', initial);
        r.disk.set('/sandbox/proxy-selections.json', previous);
        const error = await s.selectProxyInGroup(group(s, 'West').id, 'Hill');
        assert.equal(Boolean(error), Boolean(failed));
        assert.equal(configs.length, failed ? 2 : 1);
        assert.equal(policy(configs[0]).selections.GLOBAL, 'Hill');
        assert.equal(closes, failed ? 0 : 1);
        if (failed) {
          assert.equal(configs[1], initial);
          assert.equal(r.disk.get('/sandbox/config.yaml'), initial);
          assert.equal(r.disk.get('/sandbox/proxy-selections.json'), previous);
          assert.equal(group(s, 'West').selectedName, 'Lake');
        } else {
          assert.equal(r.disk.get('/sandbox/config.yaml'), configs[0]);
          assert.equal(JSON.parse(r.disk.get('/sandbox/proxy-selections.json')).GLOBAL, 'Hill');
          assert.equal(group(s, 'West').selectedName, 'Hill');
        }
        assert.equal(s.isRunning, true);
        assert.equal(s.vpnEnabled, true);
      } finally { r.dispose(); }
    }
  });

  test('Mode change: a live chain and its picks survive rejection, a confirmed mode needs only one reload', async () => {
    const r = runtime();
    try {
      const s = await prepare(r);
      s.refreshOutboundIp = async () => {};
      s.chainConnected = true;
      s.connectedChainGroup = 'Main';
      s.connectedChainNames = ['North', 'Lake'];
      s.connectedChainMode = 'rule';
      s.rememberProxySelection('Main', 'Lake');
      s.persistState();
      const old = JSON.stringify(s.selections);
      let calls = 0;
      for (const reject of [true, false]) {
        let prepared;
        let finish;
        const seen = new Promise(resolve => { prepared = resolve; });
        const gate = new Promise(resolve => { finish = resolve; });
        s.vpnManager.reloadRuntimeConfig = async (...args) => {
          calls++;
          prepared(args);
          await gate;
          if (reject) throw Error('TEST_SECRET');
        };
        const pending = s.setOutboundMode('global');
        assert.equal(s.pendingOutboundMode, 'global');
        assert.equal(s.isChainConnecting, true);
        const [text, selected, mode, target, pick, close, confirm] = await seen;
        assert.equal(s.outboundMode, 'rule');
        assert.equal(s.chainConnected, true);
        assert.equal(JSON.stringify(s.selections), old);
        assert.equal(group(s).selectedName, 'Lake');
        assert.equal(await s.setOutboundMode('direct') !== '', true);
        assert.notEqual(await s.selectProxyInGroup(group(s).id, 'North'), '');
        assert.deepEqual([mode, target, pick, close, confirm], ['global', 'Main', 'DIRECT', true, true]);
        assert.equal(policy(text).mode, 'global');
        assert.equal(policy(text).selections.Main, 'DIRECT');
        assert.equal(selected.GLOBAL, policy(text).dnsProxy);
        assert.notEqual(selected.GLOBAL, 'DIRECT');
        assert.doesNotMatch(text, /dialer-proxy/);
        finish();
        const result = await pending;
        assert.equal(reject, Boolean(result));
        assert.doesNotMatch(result + JSON.stringify(s.coreLogs), /TEST_SECRET/);
        assert.equal(s.routeBusy, false);
        assert.equal(s.pendingOutboundMode, '');
        assert.equal(s.chainConnected, reject);
        assert.equal(s.outboundMode, reject ? 'rule' : 'global');
        assert.equal(calls, reject ? 1 : 2);
        assert.equal(group(s).selectedName, reject ? 'Lake' : 'DIRECT');
        assert.deepEqual(Array.from(s.connectedChainNames), reject ? ['North', 'Lake'] : []);
        s.persistState();
        const saved = JSON.parse(r.disk.get('/sandbox/yueying-state.json'));
        assert.equal(saved.outboundMode, reject ? 'rule' : 'global');
        if (reject) assert.equal(JSON.stringify(saved.selections), old);
      }
    } finally { r.dispose(); }
  });

  test('Mode change: accept a matching live mode, roll back missing or mismatched controller confirmation', async () => {
    for (const response of ['Rule', '', 'Direct', 'PATCH unsupported']) {
      const configs = [];
      const r = runtime({ vpnHooks: { httpHandler: async (url, options) => {
        if (url.endsWith('configs?force=true')) configs.push(JSON.parse(options.extraData).payload);
        if (url.endsWith('/configs') && response === 'PATCH unsupported' && options.method === 'PATCH') {
          return { responseCode: 405, result: '' };
        }
        if (url.endsWith('/configs') && options.method === 'GET') {
          const mode = response === 'PATCH unsupported' ? 'direct' : response;
          return { responseCode: 200, result: JSON.stringify(mode ? { mode } : {}) };
        }
        return { responseCode: 200, result: '{}' };
      } } });
      try {
        const s = await prepare(r);
        const expected = ['Direct', 'PATCH unsupported'].includes(response);
        const previous = s.buildVpnRuntimeYaml(yaml);
        r.disk.set('/sandbox/config.yaml', previous);
        const result = await s.setOutboundMode('direct');
        assert.equal(!result, expected);
        assert.equal(configs.length, expected ? 1 : 2);
        assert.equal(s.outboundMode, expected ? 'direct' : 'rule');
        assert.equal(s.routeBusy, false);
        assert.equal(policy(r.disk.get('/sandbox/config.yaml')).mode, s.outboundMode);
        assert.equal(s.isRunning, true);
      } finally { r.dispose(); }
    }
  });

  test('Mode change: global uses the manually viewed group, then rule restores the normal policy', async () => {
    const r = runtime();
    try {
      const s = await prepare(r);
      s.autoCloseConnections = false;
      const west = group(s, 'West');
      s.selectCurrentGroup(west.id);
      s.rememberProxySelection('West', 'Hill');
      const calls = [];
      s.vpnManager.reloadRuntimeConfig = async (...args) => { calls.push(args); };
      assert.equal(await s.setOutboundMode('global'), '');
      assert.deepEqual(calls[0].slice(2), ['global', 'GLOBAL', 'Hill', false, true]);
      assert.equal(policy(calls[0][0]).dnsProxy, 'Hill');
      assert.equal(policy(calls[0][0]).selections.GLOBAL, 'Hill');
      assert.equal(await s.setOutboundMode('rule'), '');
      assert.deepEqual(calls[1].slice(2), ['rule', '', '', false, true]);
      assert.equal(policy(calls[1][0]).dnsProxy, 'North');
      assert.equal(policy(calls[1][0]).selections.West, 'Hill');
    } finally { r.dispose(); }
  });

  if (process.argv.includes('--native-policy')) {
    test('Proxy choice: mihomo selects the same secondary exit for GLOBAL and DNS before and after restart', async () => {
      const r = runtime();
      try {
        const s = await prepare(r);
        s.outboundMode = 'global';
        let live;
        s.vpnManager.reloadRuntimeConfig = async config => { live = config; };
        assert.equal(await s.selectProxyInGroup(group(s, 'West').id, 'Hill'), '');
        s.persistState();
        const next = new r.AppStateStore();
        next.initialize('/sandbox');
        const restart = next.prepareTunnel(next.getCurrentProfile(), false).yaml;
        const removed = next.buildVpnRuntimeYaml(yaml.replaceAll('Hill', 'Brook'), 7890);
        const result = spawnSync('go', ['test', '-mod=readonly', '-count=1', '-run', '^TestLexiArkChoice$', '-v', '.'], {
          cwd: path.resolve(__dirname, '../../native/core'), encoding: 'utf8', timeout: 120000,
          env: { ...process.env, GOPROXY: 'off', GOWORK: 'off', GOTOOLCHAIN: 'local',
            LEXI_TEST_PROXY_CHOICE: JSON.stringify([live, restart, removed]) }
        });
        if (result.error) throw result.error;
        assert.equal(result.status, 0, result.stdout + result.stderr);
        assert.match(result.stdout, /--- PASS: TestLexiArkChoice/);
      } finally { r.dispose(); }
    });
  }

  test('Proxy choice: queued reloads and rollback never write into a replacement tunnel', async () => {
    const r = runtime();
    try {
      const manager = r.store.vpnManager;
      let session = 'A';
      manager.getRuntimeStatus = () => ({ sessionId: session });
      const requests = [];
      let enter;
      let done;
      const started = new Promise(resolve => { enter = resolve; });
      const wait = new Promise(resolve => { done = resolve; });
      manager.request = async path => { requests.push(path); enter(); await wait; return ''; };
      r.disk.set('/sandbox/config.yaml', 'original');
      const one = manager.reloadRuntimeConfig('in flight', {}, 'rule');
      const two = manager.reloadRuntimeConfig('queued', {}, 'rule');
      await started;
      session = 'B';
      r.disk.set('/sandbox/config.yaml', 'new session');
      r.disk.set('/sandbox/proxy-selections.json', '{"Main":"New"}');
      done();
      await Promise.all([assert.rejects(one, /会话/), assert.rejects(two, /会话/)]);
      assert.deepEqual(requests, ['/configs?force=true']);
      assert.equal(r.disk.get('/sandbox/config.yaml'), 'new session');
      assert.equal(r.disk.get('/sandbox/proxy-selections.json'), '{"Main":"New"}');
      await manager.reloadRuntimeConfig('new session reload', {}, '', '', '', false);
      assert.equal(r.disk.get('/sandbox/config.yaml'), 'new session reload');
    } finally { r.dispose(); }
  });
};
