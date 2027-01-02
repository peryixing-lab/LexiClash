const assert = require('node:assert/strict');

module.exports = (test, runtime) => {
  const base = [
    'mixed-port: 9031', 'proxies:',
    '  - {name: Blue, type: http, server: 127.0.0.1, port: 9041}',
    '  - {name: White, type: http, server: 127.0.0.1, port: 9042}',
    'proxy-groups:', '  - {name: Work, type: select, proxies: [White, Blue, DIRECT]}',
    'rules:', '  - MATCH,Work', ''
  ].join('\n');
  const large = base.replace('9031', '9032').replace('  - MATCH',
    Array.from({ length: 1500 }, (_, index) => '  - DOMAIN,q' + index + '.example.test,Work\n').join('') + '  - MATCH');
  const incoming = Buffer.from(large).toString('base64');
  const policy = yaml => JSON.parse(yaml.split('\n').find(line => line.startsWith('lexiclash: ')).slice(11));
  const remote = async r => {
    const s = r.store;
    r.httpState.response.result = base;
    assert.equal(await s.addNewProfile('Fixture', 'https://sub.invalid/q?token=INPUT_PRIVATE', 'url', ''), '');
    const p = s.getCurrentProfile();
    s.isRunning = s.vpnEnabled = true;
    s.refreshOutboundIp = async () => {};
    s.vpnManager.isSessionHealthy = async () => true;
    s.rememberProxySelection('Work', 'Blue');
    r.httpState.response.result = incoming;
    return { s, p };
  };
  test('Profile input: bulk URI text, base64, standard YAML and unsupported workers yield identical profiles', async () => {
    const jobs = [];
    let supported = true;
    const r = runtime({ taskHook(name, args) {
      jobs.push(name);
      assert.equal(typeof args[0], 'string');
      if (!supported) { throw Error('no taskpool'); }
    } });
    try {
      const raw = Array.from({ length: 950 }, (_, i) => 'http://127.0.0.1:' + (11000 + i) + '#Local-' + i).join('\n');
      for (const input of [raw, Buffer.from(raw).toString('base64'), '\uFEFF' + large, incoming]) {
        supported = true;
        jobs.length = 0;
        const first = await r.store.normalizeAndConvertProfileContent(input);
        assert.equal(first.ok, true, first.errorMessage);
        assert.deepEqual(jobs, ['prepareProfileInput']);
        assert.equal(first.summary.proxiesCount, input === incoming || input.includes('mixed-port:') ? 2 : 950);
        supported = false;
        const fallback = await r.store.normalizeAndConvertProfileContent(input);
        assert.equal(JSON.stringify(first), JSON.stringify(fallback));
      }
      const invalid = await r.store.normalizeAndConvertProfileContent('http://#bad');
      assert.equal(invalid.ok, false);
    } finally { r.dispose(); }
  });

  test('Profile input: reuse the reviewed candidate for a live reload including active chains', async () => {
    for (const chained of [false, true]) {
      const jobs = [];
      const r = runtime({ taskHook: (name, args) => {
        jobs.push(name);
        assert.doesNotMatch(JSON.stringify(args), /INPUT_PRIVATE/);
      } });
      try {
        const { s, p } = await remote(r);
        if (chained) {
          s.chainConnected = true;
          s.connectedChainGroup = 'Work';
          s.connectedChainNames = ['White', 'Blue'];
        }
        const review = await s.previewSubscriptionAsync(p.id);
        assert.equal(review.report.next.rules, 1501);
        assert.deepEqual(jobs, ['prepareProfileInput', 'compareProfile']);
        let calls = 0;
        s.vpnManager.reloadRuntimeConfig = async (yaml, picks, mode, group, exit) => {
          calls++;
          assert.equal(mode, 'rule');
          assert.equal(group, chained ? 'Work' : '');
          assert.equal(exit, chained ? 'Blue' : '');
          assert.equal(policy(yaml).mixedPort, 9032);
          assert.equal(policy(yaml).selections.Work, 'Blue');
          assert.equal(policy(yaml).dnsProxy, 'Blue');
          assert.deepEqual({ ...picks }, policy(yaml).selections);
          assert.equal(yaml.includes('dialer-proxy'), chained);
          assert.match(yaml, /q1499.example.test/);
        };
        assert.equal(await review.apply(), '');
        assert.equal(calls, 1);
        assert.equal(p.rulesCount, 1501);
        assert.equal(s.mixedPort, 9032);
        assert.equal(s.chainConnected, chained);
        assert.deepEqual(jobs, ['prepareProfileInput', 'compareProfile', chained ? 'renderChain' : 'applyProfilePolicy']);
      } finally { r.dispose(); }
    }
  });

  test('Profile input: reject an in-flight apply if a session or connected chain changes in the worker', async () => {
    for (const chained of [false, true]) {
      let interrupt;
      const r = runtime({ taskHook: name => {
        if (name === 'applyProfilePolicy' || name === 'renderChain') { interrupt(); }
      } });
      try {
        const { s, p } = await remote(r);
        let sessionId = 'live';
        s.vpnManager.getRuntimeStatus = () => ({ sessionId });
        if (chained) {
          s.chainConnected = true;
          s.connectedChainGroup = 'Work';
          s.connectedChainNames = ['White', 'Blue'];
        }
        interrupt = () => {
          if (chained) { s.connectedChainNames = ['Blue', 'White']; }
          else { sessionId = 'new'; }
        };
        let calls = 0;
        s.vpnManager.reloadRuntimeConfig = async () => { calls++; };
        assert.notEqual(await s.syncProfileById(p.id), '');
        assert.equal(calls, 0);
        assert.equal(p.yamlContent, base);
        assert.equal(s.mixedPort, 9031);
        assert.equal(p.isUpdating, false);
        assert.equal(s.getProfileVersions(p.id).length, 0);
      } finally { r.dispose(); }
    }
  });
};
