const assert = require('node:assert/strict');

module.exports = (test, runtime) => {
  const online = opts => {
    const r = runtime({ loaded: true, ...opts });
    r.store.isRunning = r.store.vpnEnabled = true;
    return r;
  };
  const rr = (data, type = 1, ttl = 60) => ({ name: 'example.org.', data, type, ttl });
  const response = (...answers) => ({ status: 0, answers, durationMs: 22 });

  test('DNS lab: system A+AAAA stays explicit and accepts domain URLs without ever sending paths or credentials', async () => {
    const sent = [];
    const r = runtime({ vpnHooks: { lookup: (host, opts) => {
      sent.push([host, opts.family]);
      return [{ address: opts.family === 1 ? '192.0.2.1' : '2001:db8::1' }];
    } } });
    try {
      const s = r.store;
      for (const host of ['127.0.0.1', 'bad..net', '.a.test', 'x', 'invalid.tld:0', 'https://user:p@secret.test/x',
        'https://exa mple.net', 'a.test\nb.test', '[2001:db8::1]', '300.3.2.1', 'bad.test:65536', 'sub.net\u200B']) {
        await assert.rejects(s.runDnsBatchAsync(host, 'A', true), undefined, host);
      }
      await assert.rejects(s.runDnsBatchAsync('example.org', 'CNAME', true));
      await assert.rejects(s.runDnsBatchAsync('example.org', 'A+AAAA', false));
      assert.equal(sent.length, 0);
      s.logcatEnabled = true;
      const records = await s.runDnsBatchAsync('https://Example.ORG.:9443/user?token=PRIVATE', 'A+AAAA', true);
      assert.deepEqual(sent, [['example.org', 1], ['example.org', 2]]);
      assert.deepEqual(Array.from(records, x => x.qtype), ['A', 'AAAA']);
      assert.equal(records[1].answers[0].ttl, -1);
      assert.equal(records[1].answerText, '2001:db8::1');
      assert.equal(records[0].initiator, 'app');
      assert.equal(records[0].responseCode, '');
      assert.equal(s.canRepeatDns(records[0]), true);
      assert.equal(s.dnsQueriesCount, 2);
      assert.doesNotMatch(JSON.stringify(s.coreLogs), /example\.org|192\.0\.2\.1|PRIVATE/);
      assert.doesNotMatch(JSON.stringify(records), /PRIVATE|user\?/);
      assert.doesNotMatch(await s.exportBackupContentAsync(), /example\.org|2001:db8::1/);
      s.isVpnTransitioning = true;
      assert.equal(s.canRepeatDns(records[0]), false);
      await assert.rejects(s.runDnsBatchAsync('example.org', 'A', true));
      assert.equal(sent.length, 2);
    } finally { r.dispose(); }
  });

  test('DNS lab: dual-stack partial failures retain the success, redact errors, and never switch resolver', async () => {
    let system = 0;
    const r = online({ vpnHooks: { lookup: () => { system++; return []; } } });
    try {
      const s = r.store;
      let resolve;
      const first = new Promise(done => { resolve = done; });
      const types = [];
      s.vpnManager.queryDns = async (host, type) => {
        types.push(type);
        if (type === 'A') return first;
        throw Error('secret-key-42');
      };
      const pending = s.runDnsBatchAsync('example.org', 'A+AAAA', false);
      assert.deepEqual(types, ['A', 'AAAA']);
      resolve(response(rr('198.18.0.1'), rr('edge.example.org.', 5, 15)));
      const result = await pending;
      assert.deepEqual(Array.from(result, x => x.outcome), ['answer', 'failed']);
      assert.match(result[0].answerText, /TTL 60s/);
      assert.equal(result[0].possibleFakeIp, true);
      assert.equal(result[0].answers[1].type, 5);
      assert.match(result[0].scope, /^core_\d+$/);
      assert.equal(s.canRepeatDns(result[0]), true);
      assert.doesNotMatch(JSON.stringify(s.dnsQueries), /secret-key-42/);
      assert.equal(r.DnsDiagnostics.visible(s.dnsQueries, '', 'issue').length, 1);
      assert.equal(r.DnsDiagnostics.visible(s.dnsQueries, 'EDGE', 'core').length, 1);
      assert.equal(r.DnsDiagnostics.visible(s.dnsQueries, '', 'system').length, 0);
      await assert.rejects(s.runDnsBatchAsync('example.org', 'A', true));
      s.currentProfileId = 'replacement';
      assert.equal(s.canRepeatDns(result[0]), false);
      s.isRunning = s.vpnEnabled = false;
      assert.equal(s.canRepeatDns(result[0]), false);
      assert.equal(system, 0);
    } finally { r.dispose(); }
  });

  test('DNS lab: comparison treats TTL, duplicates, case, record order and IPv6 spelling as equivalent', async () => {
    const r = online();
    try {
      const s = r.store;
      let reply;
      s.vpnManager.queryDns = async () => reply;
      const query = () => s.runDnsDiagnosticQueryAsync('example.org', 'AAAA');
      reply = response(rr('a.example.org.', 5), rr('2001:0db8::1', 28));
      assert.equal((await query()).comparison, '');
      reply = response(rr('2001:db8::1', 28, 8), rr('A.EXAMPLE.ORG', 5), rr('2001:db8::1', 28));
      assert.equal((await query()).comparison, 'same');
      reply = { ...response(), status: 3 };
      const nx = await query();
      assert.equal(nx.comparison, '');
      assert.equal(nx.outcome, 'error');
      assert.equal(nx.responseCode, 'NXDOMAIN');
      reply = response(rr('2001:db8::2', 28));
      assert.equal((await query()).comparison, 'changed');
      reply = response();
      assert.equal((await query()).outcome, 'empty');
      assert.equal(r.DnsDiagnostics.visible(s.dnsQueries, '', 'changed').length, 2);
      assert.equal(r.DnsDiagnostics.visible(s.dnsQueries, 'nxdomain', 'issue').length, 1);
      assert.equal(r.DnsDiagnostics.visible(s.dnsQueries, '', 'AAAA').length, 5);
      s.outboundMode = 'direct';
      assert.equal((await query()).comparison, '');
      s.dnsEnhancedMode = 'redir-host';
      reply = response(rr('198.18.0.1'));
      assert.equal((await query()).possibleFakeIp, false);
    } finally { r.dispose(); }
  });

  test('DNS lab: clearing history or switching a profile discards pending responses and never clears fake mappings', async () => {
    const r = online();
    try {
      const s = r.store;
      for (const interrupt of [() => s.clearDnsHistory(), () => { s.currentProfileId = 'other'; },
        () => { s.isRunning = false; }]) {
        let resolve;
        s.vpnManager.queryDns = () => new Promise(done => { resolve = done; });
        const pending = s.runDnsBatchAsync('example.org', 'AAAA', false);
        interrupt();
        resolve(response(rr('2001:db8::123', 28)));
        await assert.rejects(pending);
        assert.equal(s.dnsQueriesCount, 0);
      }
      assert.equal(r.httpState.requests.length, 0);
      s.isRunning = true;
      s.vpnManager.queryDns = async () => response(rr('192.0.2.1'));
      await s.runDnsBatchAsync('example.org', 'A', false);
      assert.equal(await s.flushDnsCacheAsync(), '');
      assert.equal(s.dnsQueriesCount, 1);
      assert.equal(r.httpState.requests.length, 1);
      assert.match(r.httpState.requests[0].url, /\/cache\/dns\/flush$/);
      s.vpnManager.flushDnsCache = async () => { throw Error('SENSITIVE'); };
      const error = await s.flushDnsCacheAsync();
      assert.ok(error && !error.includes('SENSITIVE'));
      s.clearDnsCache();
      await new Promise(resolve => setImmediate(resolve));
      assert.equal(s.dnsQueriesCount, 1);
      s.vpnManager.flushDnsCache = async () => {};
      s.clearDnsCache();
      await new Promise(resolve => setImmediate(resolve));
      assert.equal(s.dnsQueriesCount, 0);
    } finally { r.dispose(); }
  });

  test('DNS lab: malformed controller JSON, empty replies, truncated answers and bounded history', async () => {
    let json = {};
    const r = online({ vpnHooks: { httpHandler: async () => ({ responseCode: 200, result: JSON.stringify(json) }) } });
    try {
      const s = r.store, run = () => s.runDnsDiagnosticQueryAsync('example.org', 'HTTPS');
      await assert.rejects(run());
      for (const bad of [false, '', '0', 1.5, 4096]) {
        json = { Status: bad };
        await assert.rejects(run());
      }
      for (const bad of [null, { type: 1, data: {} }, { type: 1, data: '192.0.2.1', TTL: -2 },
        { type: '5', data: 'invalid' }, { type: 1, data: 'ok', name: 123 }]) {
        json = { Status: 0, Answer: [bad] };
        await assert.rejects(run());
      }
      json = { Status: 0, Answer: 'bad' };
      await assert.rejects(run());
      json = { Status: 0 };
      assert.equal((await run()).outcome, 'empty');
      json = { Status: 0, TC: true, Answer: [{ type: 65, TTL: 0, name: 'example.org.', data: '1 . alpn=h2' }] };
      const partial = await run();
      assert.equal(partial.truncated, true);
      assert.equal(partial.comparison, '');
      assert.equal(partial.answers[0].ttl, 0);
      json = { Status: 0, Answer: Array.from({ length: 80 }, (_, i) => ({ type: 1, data: '192.0.2.' + i })) };
      const many = await run();
      assert.equal(many.truncated, true);
      assert.equal(many.answers.length, 64);
      json = { Status: 0, Answer: [{ type: 65, data: 'x'.repeat(8192) }] };
      const oversized = await run();
      assert.equal(oversized.truncated, true);
      assert.equal(oversized.answers.length, 0);
      s.vpnManager.queryDns = async () => response(rr('192.0.2.1'));
      for (let i = 0; i < 105; i++) await run();
      assert.equal(s.dnsQueriesCount, 100);
      assert.equal(new Set(s.dnsQueries.map(x => x.id)).size, 100);
      s.removeDnsRecord(s.dnsQueries[2].id);
      assert.equal(s.dnsQueriesCount, 99);
      s.clearDnsHistory();
      assert.equal(s.dnsQueries.length, 0);
    } finally { r.dispose(); }
  });
};
