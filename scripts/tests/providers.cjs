const assert = require('node:assert/strict');

module.exports = (test, runtime) => {
  const stamp = '2026-12-30T11:12:13.987654321+08:00';
  const testUrl = 'https://check.invalid/PRIVATE_CHECK';
  const key = '套餐 A/B +%#';
  const proxyId = 'ProxyProvider_' + key;
  const epoch = Date.parse('2026-12-30T03:12:13.987Z');
  const latest = (delay, alive) => ({ alive, history: [{ delay: 56 }, { delay, time: stamp }] });
  const local = (delay, alive) => ({
    name: 'West ' + delay, type: 'Test', udp: true, server: 'PRIVATE_SERVER',
    ...latest(40, true), extra: { [testUrl]: latest(delay, alive) }
  });
  const body = (providers = {}) => JSON.stringify({ providers });
  const ruleBody = (count = 327) => body({ Set: { vehicleType: 'File', behavior: 'Domain',
    ruleCount: count, updatedAt: '0001-01-01T00:00:00Z', format: 'MrsRule' } });
  const proxyBody = (members = [local(101, true)]) => body({
    [key]: { testUrl, vehicleType: 'HTTP', url: 'PRIVATE_SUB', proxies: members,
      subscriptionInfo: { Upload: 0, Download: 200, Total: 3000, Expire: 1920000000 }, updatedAt: stamp },
    default: { vehicleType: 'Compatible', proxies: [{ name: 'ignored' }] }
  });
  const ok = result => ({ responseCode: 200, result });
  const active = (handler, taskHook) => {
    const r = runtime({ loaded: true, vpnHooks: { httpHandler: handler }, taskHook });
    r.store.isRunning = true;
    r.store.managedRuntime = true;
    r.store.vpnManager.getRuntimeStatus = () => ({ status: 'running', sessionId: 's', updatedAt: Date.now() });
    return r;
  };

  if (process.argv.includes('--native-providers')) {
    test('Native providers: inline rules and HTTP status mismatch read from loopback mihomo frames', async () => {
      const proc = require('node:child_process').spawnSync('go',
        ['test', '-mod=readonly', '-count=1', '-run', '^TestLexiProviderFrames$', '-v', '.'], {
          cwd: require('node:path').resolve(__dirname, '../../native/core'), encoding: 'utf8', timeout: 120000,
          env: { ...process.env, GOPROXY: 'off', GOWORK: 'off', GOTOOLCHAIN: 'local' }
        });
      if (proc.error) throw proc.error;
      assert.equal(proc.status, 0, proc.stdout + proc.stderr);
      const frames = Array.from(proc.stdout.matchAll(/LEXI_PROVIDER (\{[^\n]*\})/g), match => match[1]);
      assert.equal(frames.length, 2);
      const r = active(url => ok(url.endsWith('/rules') ? frames[1] : frames[0]));
      try {
        const data = await r.store.refreshExternalResourcesAsync();
        const proxy = data.find(row => row.name === 'Local');
        const rule = data.find(row => row.name === 'Demo');
        assert.equal(proxy.vehicleType, 'Inline');
        assert.equal(proxy.provider.testable, true);
        assert.deepEqual(Array.from(proxy.provider.members, m => m.state), ['passed', 'failed', 'unknown']);
        assert.equal(rule.behaviorText, 'Domain');
        assert.equal(rule.entriesCount, 2);
        assert.deepEqual(Array.from(rule.provider.rules), ['+.example.test', 'local.test']);
        assert.match(await r.store.updateExternalResourceAsync('RuleProvider_Demo'), /内联/);
        assert.doesNotMatch(JSON.stringify(proxy), /http:|127\.0\.0\.1/);
      } finally { r.dispose(); }
    });
  }

  test('Providers: respect per-URL status, distinguish untested, summarize, sort and strip private endpoints', () => {
    const r = runtime();
    try {
      const c = r.ProviderCatalog;
      const members = [local(200, true), local(120, false), local(0, true), local(40, true), local(41, true),
        { ...local(12, true), extra: { other: latest(22, true) } }, { name: 'https://demo.invalid/PRIVATE_KEY' },
        { name: 'Zero', type: 'Null', history: [{ delay: 0 }] }, { name: 'Typed', alive: true, history: [] }];
      const rows = c.parse(proxyBody(members), 'ProxyProvider');
      assert.equal(rows.length, 1);
      const { provider: info } = rows[0];
      assert.equal(rows[0].entriesCount, 9);
      assert.equal(rows[0].id, proxyId);
      assert.equal(info.updated, epoch);
      assert.equal(info.lastTest, epoch);
      assert.deepEqual([info.passed, info.failed, info.unknown, info.median], [4, 2, 3, 41]);
      assert.deepEqual([info.usage.upload, info.usage.download, info.usage.total, info.usage.expires], [0, 200, 3000, 1920000000]);
      assert.deepEqual(Array.from(c.filter(info.members, 'TEST', 'passed', true), item => item.index), [2, 3, 4, 0]);
      assert.deepEqual(Array.from(c.filter(info.members, 'west', 'failed', false), item => item.index), [1]);
      assert.equal(info.members[0].index, 0);
      assert.doesNotMatch(JSON.stringify(rows), /PRIVATE|invalid/);
      const [rule] = c.parse(ruleBody(), 'RuleProvider');
      assert.equal(rule.provider.format, 'MRS');
      assert.equal(rule.provider.updated, 0);
      assert.equal(rule.entriesCount, 327);
      for (const bad of ['{}', 'null', '{"providers":[]}', 'n/a']) {
        assert.throws(() => c.parse(bad, 'ProxyProvider'));
      }
    } finally { r.dispose(); }
  });

  test('Providers: cap detail only, count all entries and recover when workers cannot start', async () => {
    const arr = Array.from({ length: 5028 }, (_, i) => ({ name: 'Edge ' + i, ...latest(102, true) }));
    let parserCalled = 0;
    const r = active(url => ok(url.endsWith('/rules') ? ruleBody() : proxyBody(arr)), name => {
      if (name === 'parseProviders') { parserCalled++; throw new Error('unavailable'); }
    });
    try {
      const rows = await r.store.refreshExternalResourcesAsync();
      const { provider: p } = rows.find(entry => entry.id === proxyId);
      assert.equal(parserCalled, 1);
      assert.equal(p.passed, 5028);
      assert.equal(p.members.length, 5000);
      assert.equal(p.median, 102);
    } finally { r.dispose(); }
  });

  test('Providers: a failed endpoint preserves only its own stale data until recovery or session change', async () => {
    let phase = 0;
    const r = active(url => {
      if (url.endsWith('/rules')) { return ok(ruleBody(300 + phase)); }
      if (phase === 0) return ok(proxyBody());
      if (phase === 2) return ok(body());
      return ok('bad data');
    });
    try {
      const s = r.store;
      const current = () => s.externalResources.find(row => row.id === proxyId);
      await s.refreshExternalResourcesAsync();
      assert.ok(current() && !current().stale);
      phase = 1;
      await s.refreshExternalResourcesAsync();
      assert.equal(current().stale, true);
      assert.equal(s.externalResources.find(row => row.id === 'RuleProvider_Set').entriesCount, 301);
      assert.deepEqual(Array.from(s.resources.unavailable), ['ProxyProvider']);
      assert.match(await s.updateExternalResourceAsync(proxyId), /刷新/);
      phase = 2;
      await s.refreshExternalResourcesAsync();
      assert.equal(current(), undefined);
      assert.equal(s.resources.unavailable.length, 0);
      phase = 0;
      await s.refreshExternalResourcesAsync();
      phase = 1;
      s.vpnManager.getRuntimeStatus = () => ({ sessionId: 'replacement' });
      await s.refreshExternalResourcesAsync();
      assert.equal(current(), undefined);
      s.isRunning = false;
      await s.refreshExternalResourcesAsync();
      assert.equal(s.resources.unavailable.length, 0);
      assert.equal(s.externalResources.filter(row => row.category === 'GeoData').length, 2);
      assert.equal(s.externalResources.length, 2);
    } finally { r.dispose(); }
  });

  test('Providers: checks are explicit, per-source single flight, URL encoded, with safe errors and live refresh', async () => {
    const checks = [], puts = [];
    let release;
    const r = active(async (url, options) => {
      if (url.endsWith('/rules')) return ok(ruleBody());
      if (url.endsWith('/proxies')) return ok(proxyBody());
      if (options.method === 'PUT') {
        puts.push(url);
        return { responseCode: 503, result: JSON.stringify({ message: 'PRIVATE_ERROR https://do.not.show/sensitive' }) };
      }
      if (url.endsWith('/healthcheck')) {
        checks.push(url);
        await new Promise(resolve => { release = resolve; });
        return ok('');
      }
      throw new Error('unexpected request');
    });
    try {
      const s = r.store;
      await s.refreshExternalResourcesAsync();
      assert.equal(checks.length, 0);
      const check = s.checkProxyProviderAsync(proxyId);
      assert.equal(checks.length, 1);
      assert.ok(checks[0].endsWith('/providers/proxies/' + encodeURIComponent(key) + '/healthcheck'));
      await s.refreshExternalResourcesAsync();
      assert.equal(s.externalResources.find(row => row.id === proxyId).checking, true);
      assert.match(await s.updateExternalResourceAsync(proxyId), /进行/);
      assert.match(await s.checkProxyProviderAsync(proxyId), /进行/);
      assert.match(await s.checkProxyProviderAsync('RuleProvider_Set'), /没有/);
      assert.equal(puts.length, 0);
      release();
      assert.equal(await check, '');
      assert.equal(s.externalResources.find(row => row.id === proxyId).checking, false);
      assert.ok(await s.updateExternalResourceAsync(proxyId));
      assert.ok(puts[0].endsWith('/providers/proxies/' + encodeURIComponent(key)));
      assert.doesNotMatch(JSON.stringify([s.lastOperationError, s.coreLogs]), /PRIVATE_ERROR|sensitive|套餐/);
    } finally { r.dispose(); }
  });

  test('Providers: late refresh and in-flight checks cannot overwrite a new profile or clear its busy state', async () => {
    const releases = [];
    let calls = 0, delayed;
    const r = active(async url => {
      if (url.endsWith('/rules')) {
        if (++calls === 1) await new Promise(resolve => { delayed = resolve; });
        return ok(ruleBody(calls));
      }
      if (url.endsWith('/healthcheck')) {
        await new Promise(resolve => releases.push(resolve));
        return ok('');
      }
      return ok(proxyBody());
    });
    try {
      const s = r.store;
      const first = s.refreshExternalResourcesAsync();
      await s.refreshExternalResourcesAsync();
      const revision = s.resources.revision;
      delayed();
      await first;
      assert.equal(s.resources.revision, revision);
      const before = s.checkProxyProviderAsync(proxyId);
      s.currentProfileId = 'another';
      await s.refreshExternalResourcesAsync();
      const after = s.checkProxyProviderAsync(proxyId);
      releases[0]();
      assert.match(await before, /刷新/);
      assert.equal(s.externalResources.find(row => row.id === proxyId).checking, true);
      releases[1]();
      assert.equal(await after, '');
      const third = s.checkProxyProviderAsync(proxyId);
      s.vpnManager.getRuntimeStatus = () => ({ sessionId: 'new' });
      releases[2]();
      assert.match(await third, /刷新/);
      assert.equal(s.externalResources.some(entry => entry.provider), false);
    } finally { r.dispose(); }
  });
};
