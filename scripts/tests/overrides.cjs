const assert = require('node:assert/strict');

module.exports = (test, runtime) => {
  const profile = (target = 'Office') => [
    'mixed-port: 7890', 'proxies:', '  - {name: Alpha, type: http, server: 127.0.0.1, port: 8080}',
    'proxy-groups:', '  - {name: ' + target + ', type: select, proxies: [Alpha, DIRECT]}',
    'rules:', '  - MATCH,DIRECT', ''
  ].join('\n');
  const add = async (store, target = 'Office') => {
    assert.equal(await store.addNewProfile(target, '', 'file', profile(target)), '');
    return store.currentProfileId;
  };
  const save = (ruleType, payload, targetGroup, profileOnly = false, id = '') => ({
    kind: 'save', profileOnly, id,
    rule: { id, ruleType, payload, noResolve: true, targetGroup, enabled: true }
  });
  const lines = (store, yaml = store.getCurrentProfile().yamlContent) => {
    const text = store.buildVpnRuntimeYaml(yaml).split('\n').find(line => line.startsWith('lexiclash: '));
    return JSON.parse(text.slice('lexiclash: '.length)).rules;
  };

  // Optional end-to-end check. Go and the local mihomo module cache are unnecessary for the host-only suite.
  if (process.argv.includes('--native-policy')) {
    test('Native policy: mihomo accepts the ArkTS overrides and routes the test matrix using bundled data', async () => {
      const r = runtime();
      try {
        const s = r.store;
        const id = await add(s);
        for (const kind of ['services', 'quic', 'lan', 'stun']) {
          assert.equal(await s.changeOverrideAsync(id, { kind }), '');
        }
        for (const [type, value, target] of [
          ['IP-CIDR6', '2001:db8::/32', 'Office'], ['DST-PORT', '8000-8100/808/888', 'Office'],
          ['DOMAIN-WILDCARD', '*.demo.test', 'REJECT-DROP']
        ]) {
          assert.equal(await s.changeOverrideAsync(id, save(type, value, target, true)), '');
        }
        const yaml = s.buildVpnRuntimeYaml(s.getCurrentProfile().yamlContent);
        const result = require('node:child_process').spawnSync('go',
          ['test', '-mod=readonly', '-count=1', '-run', '^TestLexiArkPolicy$', '-v', '.'], {
            cwd: require('node:path').resolve(__dirname, '../../native/core'), encoding: 'utf8', timeout: 120000,
            env: { ...process.env, GOPROXY: 'off', GOWORK: 'off', GOTOOLCHAIN: 'local', LEXI_TEST_POLICY: yaml }
          });
        if (result.error) throw result.error;
        assert.equal(result.status, 0, result.stdout + result.stderr);
        assert.match(result.stdout, /--- PASS: TestLexiArkPolicy/);
      } finally { r.dispose(); }
    });
  }

  test('Overrides: scoped rules, global rules and priority changes are identical in preview and runtime across profiles', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const a = await add(s);
      const b = await add(s, 'Home');
      assert.deepEqual(Array.from(s.getOverrideTargets(a)), ['DIRECT', 'REJECT', 'REJECT-DROP', 'Office']);
      assert.notEqual(await s.changeOverrideAsync(a, save('DOMAIN', 'site.test', 'Office')), '');
      assert.equal(await s.changeOverrideAsync(a, save('DOMAIN', 'Site.Test.', 'Office', true)), '');
      const scoped = s.overrideRules[0].id;
      assert.equal(await s.changeOverrideAsync(b, save('DOMAIN-SUFFIX', '.test', 'REJECT')), '');
      const global = s.overrideRules[0].id;
      assert.deepEqual(lines(s), ['DOMAIN-SUFFIX,test,REJECT']);
      assert.equal(s.testRuleMatch('site.test').rule.targetProxy, 'REJECT');
      assert.notEqual(await s.changeOverrideAsync(b, { kind: 'remove', id: scoped }), '');
      s.selectProfile(a);
      assert.equal(s.testRuleMatch('site.test').rule.targetProxy, 'REJECT');
      assert.equal(await s.changeOverrideAsync(a, { kind: 'up', id: scoped }), '');
      assert.deepEqual(lines(s), ['DOMAIN,site.test,Office', 'DOMAIN-SUFFIX,test,REJECT']);
      assert.equal(s.testRuleMatch('site.test').rule.targetProxy, 'Office');
      assert.equal(await s.changeOverrideAsync(a, { kind: 'down', id: scoped }), '');
      assert.equal(s.testRuleMatch('site.test').rule.targetProxy, 'REJECT');
      assert.equal(await s.changeOverrideAsync(a, { kind: 'toggle', id: global }), '');
      assert.equal(s.testRuleMatch('site.test').rule.targetProxy, 'Office');
      assert.equal(await s.changeOverrideAsync(a, save('DOMAIN', 'edited.test', 'Office', true, scoped)), '');
      assert.equal(s.overrideRules[1].id, scoped);
      assert.equal(s.testRuleMatch('site.test').rule.targetProxy, 'DIRECT');
      assert.deepEqual(lines(s), ['DOMAIN,edited.test,Office']);
      assert.equal(s.getCurrentProfile().yamlContent, profile('Office'));
      const backup = await s.exportBackupContentAsync();
      s.deleteProfile(a);
      assert.equal(s.overrideRules.length, 1);
      assert.equal(s.overrideRules[0].id, global);
      assert.equal(await s.restoreBackupContentAsync(backup), '');
      assert.equal(s.currentProfileId, a);
      assert.deepEqual(lines(s), ['DOMAIN,edited.test,Office']);
      assert.equal(await s.changeOverrideAsync(a, { kind: 'remove', id: scoped }), '');
      assert.deepEqual(lines(s), []);
    } finally { r.dispose(); }
  });

  test('Overrides: presets expand GEOSITE sets, do not duplicate, and match local networks and UDP only', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const id = await add(s);
      s.blockStun = false;
      for (const kind of ['services', 'services', 'quic', 'quic', 'lan', 'stun']) {
        assert.equal(await s.changeOverrideAsync(id, { kind }), '');
      }
      assert.equal(s.blockStun, true);
      assert.deepEqual(lines(s), ['DST-PORT,3478,REJECT', 'GEOIP,LAN,DIRECT,no-resolve',
        'AND,((NETWORK,UDP),(DST-PORT,443)),REJECT', 'GEOSITE,apple,DIRECT', 'GEOSITE,microsoft,DIRECT']);
      assert.equal(s.overrideRules.length, 4);
      for (const address of ['127.0.0.1', '10.1.2.3', '172.20.1.1', '192.168.1.2', '::1', 'fd00::1',
        'fe80::2', 'ff02::1', '::ffff:192.168.1.1', '224.0.0.1']) {
        assert.equal(s.testRuleMatch(address).rule.ruleType, 'GEOIP', address);
      }
      assert.equal(s.testRuleMatch('172.32.1.1:443', { network: 'UDP' }).rule.targetProxy, 'REJECT');
      assert.equal(s.testRuleMatch('172.32.1.1:443', { network: 'TCP' }).rule.targetProxy, 'DIRECT');
      const old = { ruleType: 'GEOSITE', id: 'old', payload: 'apple,microsoft', enabled: true, targetGroup: 'DIRECT' };
      s.overrideRules = [old];
      assert.equal(s.getEffectiveRules().length, 3);
      assert.deepEqual(lines(s), ['GEOSITE,apple,DIRECT', 'GEOSITE,microsoft,DIRECT']);
      assert.equal(s.overrideRules[0].payload, 'apple,microsoft');
    } finally { r.dispose(); }
  });

  test('Overrides: invalid addresses, ports, types, missing groups, duplicate conditions and extra fields are rejected', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const id = await add(s);
      for (const [type, value, target] of [
        ['DOMAIN-SUFFIX', 'https://a.test'], ['DOMAIN', 'x,REJECT'], ['DOMAIN', 'bad host'],
        ['DOMAIN', 'bad\nname'], ['DOMAIN', '*.test'], ['DOMAIN', 'x:80'], ['IP-CIDR6', '192.0.2.1/32'],
        ['IP-CIDR', '1.2.3.4/33'], ['IP-CIDR', '300.2.3.4/24'], ['SRC-IP-CIDR', '::1/129'],
        ['NETWORK', 'HTTP'], ['DST-PORT', '65536'], ['SRC-PORT', '443-1'], ['SRC-PORT', '80,90'],
        ['GEOIP', 'cn,REJECT'], ['GEOSITE', 'cn,'], ['DOMAIN', 'demo.org', 'Office,Other'],
        ['DOMAIN', 'valid.org', 'Proxy'], ['MATCH', 'x'], ['IN-USER', 'x']
      ]) {
        assert.notEqual(await s.changeOverrideAsync(id, save(type, value, target || 'DIRECT')), '', type + ',' + value);
      }
      assert.equal(s.overrideRules.length, 0);
      assert.equal(await s.changeOverrideAsync(id, save('ip-cidr6', '2001:db8::1', 'Office')), '');
      assert.equal(await s.changeOverrideAsync(id, save('DST-PORT', '80/443/8000-8100', 'REJECT')), '');
      assert.equal(await s.changeOverrideAsync(id, save('DOMAIN-WILDCARD', '*.test', 'DIRECT')), '');
      assert.notEqual(await s.changeOverrideAsync(id, save('DOMAIN-WILDCARD', '*.TEST', 'Office')), '');
      assert.deepEqual(lines(s), ['DOMAIN-WILDCARD,*.test,DIRECT', 'DST-PORT,80/443/8000-8100,REJECT',
        'IP-CIDR6,2001:db8::1/128,Office,no-resolve']);
      assert.equal(s.testRuleMatch('2001:db8::1').rule.targetProxy, 'Office');
    } finally { r.dispose(); }
  });

  test('Overrides: rejected live changes are atomic, inactive edits skip reload, and enabled policies wait for acceptance', async () => {
    const r = runtime({ loaded: true });
    try {
      const s = r.store;
      const a = await add(s);
      const b = await add(s, 'Home');
      s.blockStun = false;
      s.isRunning = s.vpnEnabled = true;
      s.vpnManager.isSessionHealthy = async () => true;
      let attempts = 0;
      s.vpnManager.reloadRuntimeConfig = async () => { attempts++; throw Error('REDACT_PRIVATE'); };
      const error = await s.changeOverrideAsync(b, { kind: 'stun' });
      assert.ok(error);
      assert.doesNotMatch(error, /REDACT_PRIVATE/);
      assert.equal(s.blockStun, false);
      assert.equal(s.overrideRules.length, 0);
      assert.equal(attempts, 1);
      assert.equal(await s.changeOverrideAsync(a, { kind: 'stun', profileOnly: true }), '');
      assert.equal(s.blockStun, false);
      assert.equal(attempts, 1);
      let release;
      const pending = new Promise(resolve => { release = resolve; });
      let payload = '';
      s.vpnManager.reloadRuntimeConfig = async yaml => { payload = yaml; await pending; };
      const op = s.changeOverrideAsync(b, { kind: 'quic' });
      await new Promise(resolve => setImmediate(resolve));
      assert.match(payload, /NETWORK,UDP/);
      assert.doesNotMatch(payload, /DST-PORT,3478/);
      assert.equal(s.overrideRules.length, 1);
      assert.notEqual(await s.changeOverrideAsync(b, { kind: 'lan' }), '');
      release();
      assert.equal(await op, '');
      assert.equal(s.overrideRules.length, 2);
      assert.equal(s.isRunning, true);
      assert.equal(r.vpnState.tunDestroyed, 0);
    } finally { r.dispose(); }
  });

  test('Overrides: confirmed quick rules validate endpoints and cannot overwrite another scope', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const a = await add(s);
      assert.equal((await s.applyQuickRuleAsync('api.service.co.uk:443', 'DIRECT', 'suffix', true)).ok, true);
      assert.equal(s.overrideRules[0].profileId, a);
      assert.equal(s.addQuickOverrideRule('cdn.service.co.uk', 'REJECT', 'suffix').ok, true);
      assert.equal(s.overrideRules.length, 2);
      assert.equal((await s.applyQuickRuleAsync('cdn.service.co.uk', 'Office', 'suffix', true)).ok, true);
      assert.equal(s.overrideRules.length, 2);
      assert.equal(s.overrideRules[0].targetGroup, 'REJECT');
      assert.equal(s.overrideRules[1].targetGroup, 'Office');
      assert.equal((await s.applyQuickRuleAsync('[2001:db8::5]:443', 'DIRECT', 'ip', false)).ruleText,
        'IP-CIDR6,2001:db8::5/128,DIRECT,no-resolve');
      for (const host of ['192.0.2.888', '2::3::4', '[::1]:99999', 'invalid.example', 'unknown', 'a,b.net']) {
        assert.equal((await s.applyQuickRuleAsync(host, 'DIRECT', 'ip', false)).ok, false, host);
      }
      s.isRunning = s.vpnEnabled = true;
      s.vpnManager.isSessionHealthy = async () => false;
      const failed = await s.applyQuickRuleAsync('x.example', 'DIRECT', 'domain', false);
      assert.equal(failed.ok, false);
      assert.equal(failed.appliedImmediately, false);
      assert.equal(s.overrideRules.length, 3);
    } finally { r.dispose(); }
  });

  test('Overrides: quick IP mode keeps explicit prefixes and never drops an invalid prefix', async () => {
    const r = runtime();
    try {
      const s = r.store;
      await add(s);
      assert.equal(s.addQuickOverrideRule('192.0.2.0/24', 'REJECT', 'ip').ruleText, 'IP-CIDR,192.0.2.0/24,REJECT,no-resolve');
      assert.equal((await s.applyQuickRuleAsync('2001:db8::/32', 'Office', 'ip', true)).ruleText,
        'IP-CIDR6,2001:db8::/32,Office,no-resolve');
      assert.equal(s.testRuleMatch('192.0.2.100').rule.targetProxy, 'REJECT');
      assert.equal(s.testRuleMatch('2001:db8:1::8').rule.targetProxy, 'Office');
      for (const host of ['192.0.2.1/33', '192.0.2.1/abc', '192.0.2.1:443/12', '[::1]/32', '::1/128/1']) {
        assert.equal(s.addQuickOverrideRule(host, 'DIRECT', 'ip').ok, false, host);
      }
      assert.equal(s.overrideRules.length, 2);
    } finally { r.dispose(); }
  });

  test('Overrides: connection simulation uses captured context locally and skips missing process metadata', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const yaml = profile().replace('  - MATCH,DIRECT', [
        '  - PROCESS-NAME,System,REJECT',
        '  - AND,((NETWORK,UDP),(DST-PORT,443),(IN-TYPE,Tun),(SRC-PORT,40101),(IP-CIDR6,2001:db8::/32)),Office',
        '  - MATCH,DIRECT'
      ].join('\n'));
      assert.equal(await s.addNewProfile('Simulate', '', 'file', yaml), '');
      const item = r.ConnectionMonitor.sample([{
        id: 'abc', metadata: { network: 'udp', type: 'Tun', host: 'api.test', sourceIP: '192.0.2.1',
          sourcePort: 40101, destinationIP: '2001:db8::9', destinationPort: 443 }
      }], [], [], Date.now(), 0).active[0];
      const requests = r.httpState.requests.length;
      const result = s.testConnectionRule(item);
      assert.equal(result.rule.targetProxy, 'Office');
      assert.equal(result.skippedDynamicRules, 1);
      item.network = 'TCP';
      assert.equal(s.testConnectionRule(item).rule.targetProxy, 'DIRECT');
      assert.equal(r.httpState.requests.length, requests);
    } finally { r.dispose(); }
  });
};
