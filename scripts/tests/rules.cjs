const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');

module.exports = (test, runtime) => {
  const rulesOf = (matcher, ...rules) => matcher.parseYamlRules('rules:\n' + rules.map(r => '  - ' + r).join('\n'));

  test('Rule lab: lightweight comparisons agree with materialized rule lists including malformed input, normalized aliases and order', () => {
    const r = runtime();
    try {
      const m = r.RuleMatcher;
      const base = ['DOMAIN,a.test,Proxy', 'DOMAIN,b.test,DIRECT', 'DOMAIN,c.test,REJECT', 'MATCH,DIRECT'];
      const cases = [
        '', 'rules: []', 'rules: ["DOMAIN,a.test,Proxy", "DOMAIN,b.test,DIRECT", "DOMAIN,c.test,REJECT", "MATCH,DIRECT"]',
        "rules: ['DOMAIN,a.test,Proxy', 'DOMAIN,b.test,DIRECT', 'DOMAIN,c.test,REJECT', 'MATCH,DIRECT']",
        'rules: ["DOMAIN,a.test,Proxy",\n "MATCH,DIRECT"]', 'rules: ["DOMAIN,a,Proxy"', 'proxies: []\nrules: # none\n'
      ];
      const variants = ['DOMAIN,a.test,Proxy', 'DOMAIN, a.test, Proxy # hi', 'domain,a.test,Proxy',
        '"DOMAIN,a.test,Proxy"', 'AND,((NETWORK,UDP),(DST-PORT,443)),REJECT', 'FINAL,DIRECT',
        'RULE-SET,example,DIRECT', 'IP-CIDR,192.0.2.0/24,Proxy,no-resolve', 'MATCH,Proxy,extra',
        'GEOIP,LAN,DIRECT,src', 'IPCIDR,a,DIRECT', 'IP-CIDR,a,DIRECT', 'DOMAIN,same.test,', 'bad',
        'DOMAIN,a.test,#value', '# comment', '', "''", 'DOMAIN,b.test,REJECT', 'DOMAIN,,Proxy'];
      const asYaml = a => 'rules:\n' + a.map(line => '  - ' + line).join('\n') + '\nfoo: 1';
      cases.push(asYaml(base), asYaml(base.slice().reverse()), asYaml(base.slice(1)));
      for (const item of variants) { cases.push(asYaml([item, ...base.slice(1)]), asYaml([...base, item])); }
      const parsed = cases.map(y => m.parseYamlRules(y));
      for (let i = 0; i < cases.length; i++) {
        for (let j = 0; j < cases.length; j++) {
          const diff = m.compareYamlRules(cases[i], cases[j]);
          assert.equal(diff.previous, parsed[i].length);
          assert.equal(diff.next, parsed[j].length);
          assert.equal(diff.changed, JSON.stringify(parsed[i]) !== JSON.stringify(parsed[j]), i + ' vs ' + j);
        }
      }
    } finally { r.dispose(); }
  });

  test('Rule lab: live overrides require a matching prefix and preserve reported hit counts, order and disabled flags', () => {
    const r = runtime();
    try {
      const m = r.RuleMatcher;
      const overrides = [
        { ruleType: 'NETWORK', payload: 'UDP', targetGroup: 'Office', enabled: true },
        { ruleType: 'AND', payload: '((NETWORK,UDP),(DST-PORT,443))', targetGroup: 'REJECT', enabled: true },
        { ruleType: 'IP-CIDR6', payload: '2001:0db8::/32', targetGroup: 'DIRECT', enabled: true, noResolve: true }
      ];
      const live = [
        { ruleType: 'NETWORK', payload: 'udp', targetProxy: 'Office' },
        { ruleType: 'AND', payload: '((Network,udp) && (DstPort,443))', targetProxy: 'REJECT' },
        { ruleType: 'IP-CIDR', payload: '2001:db8::/32', targetProxy: 'DIRECT' },
        { ruleType: 'MATCH', payload: '', targetProxy: 'Node #1' }
      ].map((entry, index) => ({ ...entry, index, hitCount: index + 7, source: 'live', disabled: index === 0 }));
      const tagged = m.combineRules(overrides, '', live);
      assert.equal(tagged[0].source, 'live');
      assert.equal(tagged[0].disabled, true);
      assert.equal(tagged[2].options, 'no-resolve');
      assert.equal(tagged[2].payload, live[2].payload);
      assert.equal(tagged[3].liveOverride, undefined);
      assert.equal(live[0].liveOverride, undefined);
      assert.deepEqual(Array.from(m.visible(tagged, '', 'override', true), x => x.hitCount), [9, 8, 7]);
      assert.equal(m.visible(tagged, '#1', 'all', false).length, 1);
      live[2].targetProxy = 'REJECT';
      assert.equal(m.visible(m.combineRules(overrides, '', live), '', 'override', true).length, 0);
      assert.equal(m.visible(m.combineRules(overrides, '', live.slice(0, 2)), '', 'override', true).length, 0);
    } finally { r.dispose(); }
  });

  test('Rule lab: IPv4/IPv6 CIDR and suffix bits agree with independent ipaddress calculations', () => {
    const r = runtime();
    try {
      const check = spawnSync('python3', ['-c', `
import random, json, ipaddress as ip
rand = random.Random(196812)
cases = []
for address, length in [(ip.IPv4Address, 32), (ip.IPv6Address, 128)]:
  for prefix in range(length + 1):
    raw = rand.getrandbits(length)
    network = ip.ip_network(str(address(raw)) + '/' + str(prefix), strict=False)
    for suffix in [False, True]:
      for positive in [False, True]:
        test = raw ^ (1 << (rand.randrange(length))) if not positive else raw
        if positive and prefix < length:
          test ^= (1 << (length - 1 if suffix else 0))
        expected = ((test ^ raw) & ((1 << prefix) - 1)) == 0 if suffix else address(test) in network
        cases.append([address(test).exploded,str(address(raw))+'/'+str(prefix),suffix,expected])
print(json.dumps(cases))`], { encoding: 'utf8' });
      assert.equal(check.status, 0, check.stderr);
      const cases = JSON.parse(check.stdout);
      assert.equal(cases.length, 648);
      for (const [dest, cidr, suffix, expected] of cases) {
        const rules = rulesOf(r.RuleMatcher, (suffix ? 'IP-SUFFIX' : 'IP-CIDR') + ',' + cidr + ',Exit');
        assert.equal(r.RuleMatcher.testMatch(dest, rules).matched, expected, JSON.stringify({ dest, cidr, suffix }));
      }
    } finally { r.dispose(); }
  });

  test('Rule lab: compressed and embedded IPv6, ports, URL defaults, malformed addresses', () => {
    const r = runtime();
    try {
      const m = r.RuleMatcher;
      const rules = rulesOf(m, 'IP-CIDR6,2001:db8:0:0:8000::/65,B', 'IP-CIDR6,::ffff:192.0.2.0/120,M',
        'IP-CIDR,192.0.2.0/24/,Invalid', 'DST-PORT,80/441-443/8080,HTTPS', 'MATCH,DIRECT');
      const match = input => m.testMatch(input, rules).rule?.targetProxy;
      assert.equal(match('[2001:db8::8000:0:0:2]:443'), 'B');
      assert.equal(match('2001:db8::7000:0:0:1'), 'DIRECT');
      assert.equal(match('2001:db8:0000:0000:ffff:0:0:1'), 'B');
      assert.equal(match('::ffff:c000:201'), 'M');
      assert.equal(match('[::ffff:192.0.2.11]:8080'), 'M');
      assert.equal(match('192.0.2.1'), 'DIRECT');
      assert.equal(match('https://Example.com./hello?arg=1'), 'HTTPS');
      assert.equal(match('http://[2001:db8::1]?q=1'), 'HTTPS');
      assert.equal(match('example.com:442'), 'HTTPS');
      assert.equal(match('example.com:8443'), 'DIRECT');
      assert.equal(m.testMatch('https://Example.com.?p=1', rules).normalizedInput, 'example.com');
      for (const name of ['[::', '1::2::3', ':::', '2:3:4:5:6:7:8', '[::1]:65536', '[::1]suffix',
        '256.0.0.1', '999.0.0.1', 'bad host', 'a:0', '192.0.2.03', 'http://', 'user:pw@example.test']) {
        assert.equal(match(name), undefined, 'must not fall through to MATCH: ' + name);
      }
      assert.equal(m.testMatch('example.com', rules, true, { source: 'local' }).matched, false);
      assert.equal(m.testMatch('example.com', rules, false, { resolvedIp: '2001:::f' }).matched, false);
    } finally { r.dispose(); }
  });

  test('Rule lab: quoted and inline YAML, wildcard, regex commas, source fields, missing metadata', () => {
    const r = runtime();
    try {
      const m = r.RuleMatcher;
      const rules = m.parseYamlRules(`"rules": [
        'DOMAIN-REGEX,^api[0-9]{1,3}\\.example$,API',
        "DOMAIN-WILDCARD,?.*.test,Wildcard", 'DOMAIN,foo.test,Group #1',
        "IP-CIDR,192.0.2.0/24,Source,src", "SRC-PORT,5000-5100,Local",
        "PROCESS-NAME-WILDCARD,*browser,App", "MATCH,Final"
      ] # ignored
      `);
      assert.equal(rules.length, 7);
      assert.equal(m.testMatch('api42.example', rules).rule.targetProxy, 'API');
      assert.equal(m.testMatch('B.C.D.test', rules).rule.targetProxy, 'Wildcard');
      assert.equal(m.testMatch('foo.test', rules).rule.targetProxy, 'Group #1');
      assert.equal(m.testMatch('192.0.2.8', rules).rule.targetProxy, 'Final');
      assert.equal(m.testMatch('192.0.2.8', rules).skippedDynamicRules, 3);
      assert.equal(m.testMatch('example.test', rules, true, { source: '192.0.2.8' }).rule.targetProxy, 'Source');
      assert.equal(m.testMatch('foo', rules, true, { source: '[::1]:5050' }).rule.targetProxy, 'Local');
      assert.equal(m.testMatch('foo', rules, true, { processName: 'TestBrowser' }).rule.targetProxy, 'App');
      const withIp = rulesOf(m, 'IP-CIDR,192.0.2.0/24,A', 'MATCH,DIRECT');
      assert.equal(m.testMatch('foo', withIp, false, { resolvedIp: '192.0.2.5' }).rule.targetProxy, 'A');
      assert.equal(m.testMatch('192.0.3.1', withIp, false, { resolvedIp: '192.0.2.5' }).rule.targetProxy, 'DIRECT');
    } finally { r.dispose(); }
  });

  test('Rule lab: logical rules, null propagation, native names, disabled and unsupported rules', () => {
    const r = runtime();
    try {
      const m = r.RuleMatcher;
      const rules = rulesOf(m, 'NOT,((RULE-SET,remote)),NotKnown',
        'AND,((NETWORK,UDP),(OR,((DST-PORT,443),(DOMAIN-SUFFIX,test)))),Quic',
        'OR,((GEOSITE,cn),(DOMAIN,site.example)),OrResult', 'MATCH,Final');
      const udp = { network: 'UDP' };
      assert.equal(m.testMatch('[::1]:443', rules, false, udp).rule.targetProxy, 'Quic');
      assert.equal(m.testMatch('A.Test', rules, false, udp).skippedDynamicRules, 1);
      assert.equal(m.testMatch('site.example', rules, false, udp).rule.targetProxy, 'OrResult');
      const maybe = m.testMatch('foo.test', rules, true);
      assert.equal(maybe.rule.targetProxy, 'Final');
      assert.equal(maybe.skippedDynamicRules, 3);
      assert.match(maybe.note, /#1 NOT/);
      assert.equal(m.testMatch('x', rulesOf(m, 'NOT,((NETWORK,UDP)),Ok'), false, { network: 'TCP' }).matched, true);
      const live = [{ ruleType: 'AND', payload: '((Network,UDP) && (DstPort,443))', targetProxy: 'Live1', index: 0 },
        { ruleType: 'Not', payload: '(!(Network,UDP))', targetProxy: 'Live2', index: 1 }];
      assert.equal(m.testMatch('foo:443', live, false, udp).rule.targetProxy, 'Live1');
      assert.equal(m.testMatch('foo:443', live, false, { network: 'TCP' }).rule.targetProxy, 'Live2');
      live[0].disabled = true;
      assert.equal(m.testMatch('foo:443', live, false, udp).matched, false);
    } finally { r.dispose(); }
  });

  test('Rule lab: all rows beyond #2000 are searchable, hit sorting never changes matching priority', () => {
    const r = runtime();
    try {
      const m = r.RuleMatcher;
      const rows = m.parseYamlRules('rules:\n' + Array.from({ length: 5000 }, (_, i) =>
        '  - DOMAIN,site' + i + '.test,Target-' + i).join('\n') + '\n  - MATCH,Final');
      rows[5000].hitCount = 77;
      rows[1].hitCount = 2;
      rows[3].disabled = true;
      assert.equal(m.visible(rows, '', 'all', false).length, 5001);
      assert.equal(m.visible(rows, '#2003', 'all', false)[0].payload, 'site2002.test');
      assert.equal(m.visible(rows, 'site4999', 'all', false)[0].index, 4999);
      assert.equal(m.visible(rows, '', 'hit', true)[0].targetProxy, 'Final');
      assert.equal(m.visible(rows, '', 'disabled', false).length, 1);
      assert.equal(m.testMatch('site4999.test', rows).rule.index, 4999);
      assert.equal(rows[0].index, 0);
    } finally { r.dispose(); }
  });

  test('Rule lab: effective rules discard stale live results on fetch failure, newer request or profile change', async () => {
    const r = runtime({ loaded: true });
    try {
      const store = r.store;
      store.isRunning = true;
      store.managedRuntime = true;
      store.overrideRules = [{ id: 'one', ruleType: 'DOMAIN', targetGroup: 'Offline', payload: 'a.test', enabled: true }];
      const rows = rulesOf(r.RuleMatcher, 'DOMAIN,a.test,Live');
      rows[0].source = 'live';
      store.vpnManager.getRules = async () => rows;
      assert.equal((await store.refreshRulesAsync())[0].targetProxy, 'Live');
      store.vpnManager.getRules = async () => { throw Error('offline'); };
      assert.equal((await store.refreshRulesAsync())[0].targetProxy, 'Offline');
      let release;
      store.vpnManager.getRules = () => new Promise(resolve => { release = resolve; });
      const pending = store.refreshRulesAsync();
      store.currentProfileId = 'new';
      release(rows);
      assert.equal((await pending)[0].targetProxy, 'Offline');
      const older = store.refreshRulesAsync();
      store.vpnManager.getRules = async () => [];
      await store.refreshRulesAsync();
      release(rows);
      assert.equal((await older)[0].targetProxy, 'Offline');
    } finally { r.dispose(); }
  });
};
