const assert = require('node:assert/strict');

module.exports = (test, runtime) => {
  const base = Date.parse('2026-01-02T03:04:05.000Z');
  const fixture = (id, extra = {}) => ({
    id, start: '2026-01-02T03:04:04.000123456Z', download: 123, upload: 10,
    metadata: { network: 'tcp', type: 'Tun', host: 'API.Example.test', process: 'My App',
      sourceIP: '192.0.2.7', sourcePort: '51234', destinationIP: '2001:db8::1',
      destinationPort: '443', destinationIPASN: 'AS64500' },
    rule: 'DomainSuffix', rulePayload: 'example.test', chains: ['HK Exit', 'Auto', 'Proxy'],
    ...extra
  });
  test('Monitor: real node, chain, timestamps, bytes and speeds survive reordering and close', () => {
    const r = runtime();
    try {
      const m = r.ConnectionMonitor;
      const first = m.sample([fixture('a'), fixture('b')], [], [], base, 0);
      const a = first.active[0];
      assert.equal(a.exitNodeName, 'HK Exit');
      assert.equal(a.exitRegionCode, 'HK');
      assert.equal(a.durationSeconds, 1);
      assert.equal(a.downloadSpeed, 0);
      assert.equal(a.uploadSpeed, 0);
      assert.equal(a.asnInfo, 'AS64500');
      assert.equal(a.inboundType, 'Tun');
      assert.equal(m.endpoint(a.destinationIp, a.destinationPort), '[2001:db8::1]:443');
      const second = m.sample([fixture('b'), fixture('a', { download: 1123, upload: 510 })],
        first.active, first.recent, base + 500, 500);
      assert.equal(second.active[1].downloadSpeed, 2000);
      assert.equal(second.active[1].uploadSpeed, 1000);
      assert.equal(second.recent[0].downloadBytes, 1123);
      assert.equal(second.recent[0].id, 'a');
      assert.equal(first.active[0].downloadBytes, 123, 'a paused snapshot stays immutable');
      const third = m.sample([fixture('b')], second.active, second.recent, base + 1500, 1000);
      assert.equal(third.recent[0].isActive, false);
      assert.equal(third.recent[0].downloadSpeed, 0);
      assert.equal(third.recent[0].downloadBytes, 1123);
      assert.equal(second.recent[0].isActive, true);
      assert.equal(third.recent[1].isActive, true);
    } finally { r.dispose(); }
  });

  test('Monitor: missing fields, invalid counters, sample gaps, reused IDs and bounded history', () => {
    const r = runtime();
    try {
      const m = r.ConnectionMonitor;
      const rows = [null, {}, { id: '' }, fixture('x', { metadata: { host: '', process: '',
        sourceIP: '192.0.2.7', destinationIP: '192.0.2.9', destinationPort: 65536 },
        chains: null, download: -1, upload: 'NaN', start: 'not-a-date' }), fixture('x')];
      const result = m.sample(rows, [], [], base, 1000);
      assert.equal(result.active.length, 1);
      const item = result.active[0];
      assert.equal(item.sourceProcess, '192.0.2.7');
      assert.equal(item.targetHost, '192.0.2.9');
      assert.equal(item.destinationPort, '');
      assert.equal(item.startTimeText, '—');
      assert.equal(item.exitNodeName, '—');
      assert.equal(item.downloadBytes + item.uploadBytes, 0);
      const batch = Array.from({ length: 300 }, (_, i) => fixture(String(i), { start: new Date(base + i).toISOString() }));
      const first = m.sample(batch, [], [], base + 1000, 0);
      const next = m.sample(batch.reverse(), first.active, first.recent, base + 2000, 1000);
      assert.equal(next.active.length, 300);
      assert.equal(next.recent.length, 200);
      assert.equal(next.recent[0].id, '299');
      assert.equal(next.recent.at(-1).id, '100');
      const sample = m.sample([fixture('1')], [], [], base, 0);
      for (const [gap, extra] of [[10000, { download: 500 }], [0, { download: 200 }],
        [1000, { download: 1000, upload: 9 }], [100, { download: 1234, start: new Date(base).toISOString() }]]) {
        const record = m.sample([fixture('1', extra)], sample.active, sample.recent, base + gap, gap).active[0];
        assert.equal(record.downloadSpeed, 0);
        assert.equal(record.uploadSpeed, 0);
      }
    } finally { r.dispose(); }
  });

  test('Monitor: literal and scoped filters, negative terms, ranks, sort and immutable selection', () => {
    const r = runtime();
    try {
      const m = r.ConnectionMonitor;
      const first = m.sample([fixture('a'), fixture('b', { download: 999 }),
        fixture('c', { chains: ['DIRECT'], metadata: { network: 'udp', destinationPort: 4430, host: 'cdn.test' } })],
        [], [], base, 0);
      const rows = m.markClosed(first.active, 'b');
      const ids = (q, net = 'ALL', status = 'all', sort = 'default') =>
        Array.from(m.select(rows, q, net, status, sort), row => row.id).join('');
      assert.equal(ids('my app'), 'ab');
      assert.equal(ids('2001:db8::1'), 'ab');
      assert.equal(ids('app:"My App" port:443 -via:direct rule:Suffix net:TCP'), 'ab');
      assert.equal(ids('host:TEST -ip:2001:db8::1'), 'c');
      assert.equal(ids('via:auto', 'TCP', 'closed'), 'b');
      assert.equal(ids('via:proxy', 'UDP'), '');
      assert.equal(ids('port:443'), 'ab');
      assert.equal(ids('', 'ALL', 'all', 'download'), 'bac');
      assert.equal(ids('', 'ALL', 'active'), 'ac');
      assert.equal(ids(''), 'abc');
      assert.equal(m.rank(rows, 'host')[0].count, 2);
      assert.equal(m.rank(rows, 'process')[0].downloadBytes, 1122);
      assert.equal(m.rank(rows, 'exit')[0].name, 'HK Exit');
      assert.equal(m.rank(rows, 'rule')[0].count, 3);
      assert.equal(m.totals(rows).uploadBytes, 30);
      assert.equal(m.totals(rows).downloadBytes, 1245);
    } finally { r.dispose(); }
  });

  test('Monitor: inactive records clear locally and late poll never repopulates a replaced VPN session', async () => {
    let release;
    let request;
    const pending = new Promise(resolve => { request = resolve; });
    const gate = new Promise(resolve => { release = resolve; });
    const r = runtime({ loaded: true, vpnHooks: { httpHandler: async url => {
      if (url.endsWith('/connections')) {
        request();
        await gate;
      }
      return { responseCode: 200, result: JSON.stringify({ connections: [fixture('late')], uploadTotal: 90, downloadTotal: 10 }) };
    } } });
    try {
      const { store, ConnectionMonitor: m } = r;
      store.isRunning = true;
      store.vpnEnabled = true;
      r.vpnState.systemVpnActive = true;
      const status = id => r.disk.set('/sandbox/vpn-status.json', JSON.stringify({
        status: 'running', cleanupComplete: false, sessionId: id, updatedAt: Date.now()
      }));
      status('one');
      const sample = m.sample([fixture('a'), fixture('b')], [], [], base, 0);
      store.recentRequests = m.markClosed(sample.recent, 'a');
      store.clearClosedRequests();
      assert.equal(store.recentRequestsCount, 1);
      assert.equal(store.recentRequests[0].id, 'b');
      const poll = store.pollLiveVpnStatsAsync();
      await pending;
      status('two');
      release();
      await poll;
      assert.equal(store.liveConnections.length, 0);
      assert.equal(store.recentRequestsCount, 1);
      assert.equal(store.totalDownloadBytes, 0);
      assert.equal(r.httpState.requests.some(req => req.options.method === 'DELETE'), false);
      assert.ok(!(await store.exportBackupContentAsync()).includes('API.Example.test'));
    } finally { release(); r.dispose(); }
  });
};
