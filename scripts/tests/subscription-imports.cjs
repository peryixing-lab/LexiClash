const assert = require('node:assert/strict');

module.exports = (test, runtime) => {
  const file = '/sandbox/yueying-state.json';
  const yaml = [
    'mixed-port: 8712', 'proxies:',
    '  - {name: Green, type: http, server: 127.0.0.1, port: 8700, password: PRIVATE_NODE}',
    'proxy-groups:', '  - {name: Manual, type: select, proxies: [Green, DIRECT]}',
    'rules:', '  - MATCH,Manual', ''
  ].join('\n');
  const response = (body = yaml) => ({
    ok: true, yamlContent: body, usedChannel: 'direct', usageReported: true, uploadBytes: 9, downloadBytes: 73,
    totalBytes: 12345, expireTimestamp: 1800000000, suggestedLabel: 'Suggested', suggestedIntervalMinutes: 360
  });
  const drain = async (review, channel = 'auto') => review.download(channel, () => {});
  const statuses = review => Array.from(review.snapshot().rows, row => row.status);
  const links = count => Array.from({ length: count }, (_, i) => 'https://sub.test/' + i + '?key=PRIVATE_URL').join('\n');
  const lock = () => {
    let open;
    const waiting = new Promise(resolve => { open = resolve; });
    return { open, waiting };
  };

  test('Batch import: check before fetching, preserve signed queries and exclude duplicate, credential and malformed links', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const urls = [];
      r.controller.fetchSubscriptionFromUrl = async address => { urls.push(address); return response(); };
      assert.equal(await s.addNewProfile('Old', 'https://sub.test/old', 'url', ''), '');
      urls.length = 0;
      const rows = [
        '\uFEFF# local note', '   ', 'https://SUB.TEST:443/old#ignore',
        'First | https://sub.test/path?a=B%2BC&key=PRIVATE_URL#other',
        'https://SUB.test:443/path?a=B%2BC&key=PRIVATE_URL', 'http://127.0.0.1:17777/x',
        'https://user:PRIVATE_AUTH@sub.test/other', 'http://', 'file:///tmp/file', 'https://no spaces.test',
        'clash://install-config?name=%E9%9B%A8&url=' + encodeURIComponent('https://sub.test/path?a=b%2BC&key=PRIVATE_URL'),
        'ss://cannot-be-a-subscription', 'https://sub.test/%XY', 'https://sub.test:0/a',
        'https://sub.test:99999/a', 'https://sub.test/a\\@sub.test',
        'First | HTTPS://sub.test/path?key=PRIVATE_URL&a=B%2BC'
      ];
      const review = s.openSubscriptionImports(rows.join('\r\n'));
      assert.equal(urls.length, 0);
      assert.equal(review.snapshot().selected, 4);
      assert.equal(review.snapshot().plain, true);
      assert.equal(review.snapshot().rows[0].line, 3);
      assert.deepEqual(statuses(review), ['exists', 'new', 'duplicate', 'new', 'invalid', 'invalid',
        'invalid', 'invalid', 'new', 'invalid', 'invalid', 'invalid', 'invalid', 'invalid', 'new']);
      assert.doesNotMatch(JSON.stringify([review, review.snapshot()]), /PRIVATE_|\/path|\/old|install-config|user:/);
      assert.deepEqual(Array.from(review.snapshot().rows.filter(row => row.selected), item => item.name),
        ['First', '配置 2', '雨', 'First (2)']);
      review.select(6, false);
      assert.equal(review.snapshot().plain, false);
      review.select(7, true);
      assert.equal(review.snapshot().selected, 3);
      await drain(review);
      assert.deepEqual(urls, ['https://sub.test/path?a=B%2BC&key=PRIVATE_URL',
        'https://sub.test/path?a=b%2BC&key=PRIVATE_URL', 'https://sub.test/path?key=PRIVATE_URL&a=B%2BC']);
      assert.equal(s.profiles.length, 1);
      assert.doesNotMatch(JSON.stringify(review.snapshot()), /PRIVATE_|\/path|Green|Manual/);
      review.close();
      assert.equal(review.snapshot().rows.length, 0);
      assert.notEqual(review.apply(), '');
      assert.equal(s.profiles.length, 1);
    } finally { r.dispose(); }
  });

  test('Batch import: cap two active downloads, stop queued work, retry failures, save only reviewed items in input order', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const plan = s.openSubscriptionImports(links(6));
      const barrier = lock();
      const calls = [];
      let parallel = 0;
      let peak = 0;
      let block = true;
      r.controller.fetchSubscriptionFromUrl = async (address, channel, port) => {
        const id = Number(new URL(address).pathname.slice(1));
        calls.push([id, channel, port]);
        peak = Math.max(peak, ++parallel);
        if (block) { await barrier.waiting; }
        parallel--;
        if (block && id === 0) { throw Error('PRIVATE_RESPONSE'); }
        return response(yaml.replaceAll('Green', 'Node' + id));
      };
      plan.select(6, false);
      plan.select(0, false);
      assert.equal(plan.snapshot().selected, 0);
      await drain(plan);
      assert.equal(calls.length, 0);
      plan.select(0, true);
      plan.select(6, false);
      const running = drain(plan, 'direct');
      assert.equal(plan.snapshot().active, 2);
      assert.equal(plan.snapshot().queued, 3);
      await drain(plan, 'auto');
      assert.notEqual(plan.apply(), '');
      assert.equal(calls.length, 2);
      plan.cancel();
      assert.equal(plan.snapshot().cancelling, true);
      barrier.open();
      await running;
      assert.equal(calls.length, 2);
      assert.equal(s.profiles.length, 0);
      assert.deepEqual(statuses(plan), ['network', 'ready', 'skipped', 'skipped', 'skipped', 'new']);
      assert.equal(plan.snapshot().retry, 4);
      block = false;
      await drain(plan, 'auto');
      assert.equal(peak, 2);
      assert.deepEqual(calls.map(row => row[0]), [0, 1, 0, 2, 3, 4]);
      assert.deepEqual(statuses(plan), ['ready', 'ready', 'ready', 'ready', 'ready', 'new']);
      plan.select(4, false);
      assert.equal(plan.snapshot().selected, 4);
      const submitted = plan.snapshot();
      submitted.rows[3].selected = true;
      submitted.rows[0].name = 'do-not-save';
      assert.equal(plan.apply(), '');
      assert.equal(s.profiles.length, 4);
      assert.deepEqual(Array.from(s.profiles, p => p.label), ['配置 1', '配置 2', '配置 3', '配置 5']);
      assert.deepEqual(Array.from(s.profiles, p => p.updateChannel), ['auto', 'direct', 'auto', 'auto']);
      assert.ok(s.profiles.every(p => !p.autoUpdate && p.suggestedLabel === 'Suggested' && p.totalBytes === 12345));
      assert.equal(s.getCurrentProfile().id, s.profiles[0].id);
      assert.equal(s.proxyGroups[0].selectedName, 'Node0');
      assert.equal(s.mixedPort, 8712);
      assert.equal(s.isRunning, false);
      assert.equal(new Set(s.profiles.map(p => p.id)).size, 4);
      assert.equal(plan.snapshot().step, 'done');
      assert.equal(plan.snapshot().rows.length, 0);
      assert.notEqual(plan.apply(), '');
      const cold = new r.AppStateStore();
      cold.initialize('/sandbox');
      assert.equal(cold.profiles.length, 4);
      assert.equal(cold.currentProfileId, s.currentProfileId);
      assert.equal(cold.proxyGroups[0].selectedName, 'Node0');
      assert.equal(cold.profiles[1].updateChannel, 'direct');
    } finally { r.dispose(); }
  });

  test('Batch import: an existing running profile and chain stay intact across overlaps and failed disk writes', async () => {
    let fail = false;
    let renames = 0;
    const r = runtime({ vpnHooks: {
      onRename(from, to) {
        if (from === file + '.restore.tmp') {
          renames++;
          if (fail) throw Error('STORAGE_PRIVATE');
        }
      }
    } });
    try {
      const s = r.store;
      assert.equal(await s.addNewProfile('Active', '', 'file', yaml), '');
      const old = s.getCurrentProfile();
      s.isRunning = s.chainConnected = s.vpnEnabled = true;
      s.connectedChainNames = ['Teal', 'Green'];
      s.connectedChainGroup = 'Manual';
      s.persistState();
      const originalDisk = r.disk.get(file);
      let downloads = 0;
      let reloads = 0;
      s.vpnManager.reloadRuntimeConfig = async () => { reloads++; };
      r.controller.fetchSubscriptionFromUrl = async (address, channel, port) => {
        downloads++;
        assert.equal(port, 8712);
        return response(yaml.replaceAll('Green', 'Pink'));
      };
      const a = s.openSubscriptionImports(links(3));
      const b = s.openSubscriptionImports(links(1));
      await Promise.all([drain(a), drain(b)]);
      assert.equal(downloads, 4);
      assert.equal(s.profiles.length, 1);
      fail = true;
      const error = b.apply();
      assert.notEqual(error, '');
      assert.doesNotMatch(error, /STORAGE_PRIVATE/);
      assert.equal(s.profiles.length, 1);
      assert.equal(r.disk.get(file), originalDisk);
      assert.equal(r.disk.has(file + '.restore.tmp'), false);
      assert.equal(b.snapshot().selected, 1);
      fail = false;
      assert.equal(b.apply(), '');
      assert.equal(s.profiles.length, 2);
      assert.notEqual(a.apply(), '');
      assert.equal(s.profiles.length, 2, 'requires explicit re-confirmation after a duplicate appears');
      assert.deepEqual(statuses(a), ['exists', 'ready', 'ready']);
      s.pendingProxyGroup = 'Manual';
      assert.notEqual(a.apply(), '');
      s.pendingProxyGroup = '';
      assert.equal(a.apply(), '');
      assert.equal(renames, 3);
      assert.equal(downloads, 4);
      assert.equal(reloads, 0);
      assert.equal(s.getCurrentProfile(), old);
      assert.equal(s.proxyGroups[0].selectedName, 'Green');
      assert.deepEqual(s.connectedChainNames, ['Teal', 'Green']);
      assert.equal(s.chainConnected, true);
      assert.equal(s.profiles.length, 4);
      assert.equal(JSON.parse(r.disk.get(file)).profiles.length, 4);
      assert.equal(JSON.parse(r.disk.get(file)).currentProfileId, old.id);
    } finally { r.dispose(); }
  });

  test('Batch import: a closed review discards late results, unsupported input, missing proxy and bad responses stay local', async () => {
    const r = runtime();
    try {
      const s = r.store;
      s.localeLang = 'en_US';
      assert.throws(() => s.openSubscriptionImports(' \n# note '), /one subscription/);
      assert.throws(() => s.openSubscriptionImports(links(31)), /30/);
      assert.throws(() => s.openSubscriptionImports('x'.repeat(262145)), /too long/);
      const gate = lock();
      let requests = 0;
      r.controller.fetchSubscriptionFromUrl = async () => { requests++; await gate.waiting; return response(); };
      const cancelled = s.openSubscriptionImports(links(8));
      const pending = drain(cancelled);
      assert.equal(requests, 2);
      cancelled.close();
      gate.open();
      await pending;
      assert.equal(requests, 2);
      assert.deepEqual(statuses(cancelled), []);
      assert.equal(cancelled.snapshot().step, 'done');
      assert.notEqual(cancelled.apply(), '');
      const plan = s.openSubscriptionImports(links(3));
      await drain(plan, 'proxy');
      assert.deepEqual(statuses(plan), ['proxy', 'proxy', 'proxy']);
      assert.equal(requests, 2);
      let changed = 0;
      r.controller.fetchSubscriptionFromUrl = async () => {
        const index = changed++;
        if (index === 0) return response('<html>PRIVATE_RESPONSE</html>');
        if (index === 1) return response('mixed-port: 8123\nproxies: []');
        return { ok: false, errorMessage: 'PRIVATE_RESPONSE' };
      };
      await drain(plan, 'direct');
      assert.deepEqual(statuses(plan), ['format', 'format', 'network']);
      assert.doesNotMatch(JSON.stringify(plan.snapshot()), /PRIVATE_RESPONSE/);
      assert.notEqual(plan.apply(), '');
      assert.equal(s.profiles.length, 0);
    } finally { r.dispose(); }
  });

  test('Batch import: normalize endpoint identity including literal IPv6, ports, fragments and long Unicode labels', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const label = '星'.repeat(75) + '🌟';
      const rows = [
        label + ' | HTTP://[::1]:80/a?x=1#abc', 'http://[0:0:0:0:0:0:0:1]/a?x=1',
        label + ' | https://SUB.test:8490', 'https://sub.test:8490/#same',
        'https://sub.test:443?one', 'https://sub.test/?one#same',
        'https://sub.test:00000/a', 'https://sub.test:/b', 'https://sub.test:+80/c', 'https://sub.test:65536',
        'http://sub.test:00080/path', 'http://sub.test/path', 'https://[::1]:65535/'
      ];
      const p = s.openSubscriptionImports(rows.join('\n'));
      const state = p.snapshot();
      assert.deepEqual(statuses(p), ['new', 'duplicate', 'new', 'duplicate', 'new', 'duplicate',
        'invalid', 'invalid', 'invalid', 'invalid', 'new', 'duplicate', 'new']);
      assert.equal(state.rows[0].origin, 'http://[::1]');
      assert.equal(state.rows[2].origin, 'https://sub.test:8490');
      assert.equal(state.rows[2].name, '星'.repeat(75) + ' (2)');
      assert.equal(state.rows[12].origin, 'https://[::1]:65535');
      assert.equal(state.plain, true);
      let i = 0;
      r.controller.fetchSubscriptionFromUrl = async () => ++i === 2 ? { ok: false } : response();
      await drain(p);
      assert.equal(p.snapshot().plain, false, 'retry only includes HTTPS');
      assert.equal(p.snapshot().retry, 1);
      assert.equal(p.snapshot().selected, 4);
      p.close();
    } finally { r.dispose(); }
  });

  test('Batch import: cap retained text, recheck duplicates before download, preserve explicit selection on retry', async () => {
    const r = runtime();
    try {
      const s = r.store;
      let fetches = 0;
      r.controller.fetchSubscriptionFromUrl = async () => { fetches++; return response(); };
      const p = s.openSubscriptionImports(links(5));
      assert.equal(await s.addNewProfile('Other', 'https://sub.test/0?key=PRIVATE_URL#label', 'url', ''), '');
      assert.equal(fetches, 1);
      const realDownload = s.downloadImport.bind(s);
      let retry = false;
      s.downloadImport = async (address, name, channel) => {
        if (!retry && address.includes('/4?')) return { error: 'network' };
        const received = await realDownload(address, name, channel);
        if (address.includes('/3?')) received.item.profile.yamlContent = 'x'.repeat(12 * 1024 * 1024 + 1);
        return received;
      };
      await drain(p);
      assert.equal(fetches, 4);
      assert.deepEqual(statuses(p), ['exists', 'ready', 'ready', 'limit', 'network']);
      assert.equal(p.snapshot().retry, 1);
      p.select(3, false);
      retry = true;
      await drain(p);
      assert.equal(fetches, 5);
      assert.equal(p.snapshot().selected, 2);
      assert.deepEqual(statuses(p), ['exists', 'ready', 'ready', 'limit', 'ready']);
      assert.equal(p.apply(), '');
      assert.deepEqual(Array.from(s.profiles, row => new URL(row.url).pathname), ['/0', '/1', '/4']);
      assert.equal(s.profiles[0].label, 'Other');
    } finally { r.dispose(); }
  });
};
