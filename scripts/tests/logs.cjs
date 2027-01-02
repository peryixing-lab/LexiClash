const assert = require('node:assert/strict');

module.exports = (test, runtime) => {
  test('Log viewer: partial UTF-8 saves, cancellation, failed writes and device-only copy match preview bytes', async () => {
    const written = [];
    const closed = [];
    const pasted = [];
    let target = ['/selected'];
    let options;
    const hooks = {
      chooseLogFile: settings => { options = settings; return target; },
      writeFileChunk: (fd, data) => {
        assert.equal(fd, '/selected');
        const chunk = data.slice(0, 3);
        written.push(...chunk);
        return chunk.byteLength;
      },
      onFileClosed: fd => { closed.push(fd); },
      setPasteData: data => { pasted.push(data); }
    };
    const r = runtime({ vpnHooks: hooks });
    try {
      const service = r.LocalLogExport;
      const text = '应用日志 🎛️\n[INFO] Good';
      assert.equal(await service.save({}, text, true, false), 'saved');
      assert.match(options.newFileNames[0], /^yueying-logs-.*\.txt$/);
      assert.equal(Buffer.from(written).toString('utf8'), text);
      assert.deepEqual(closed, ['/selected']);
      target = [];
      assert.equal(await service.save({}, text, false, true), 'cancelled');
      assert.match(options.newFileNames[0], /^yueying-diagnostics-/);
      assert.equal(closed.length, 1);
      target = ['/no-space'];
      hooks.writeFileChunk = () => 0;
      assert.equal(await service.save({}, text, false, true), 'failed');
      hooks.writeFileChunk = () => { throw Error('write failure'); };
      assert.equal(await service.save({}, text, false, true), 'failed');
      assert.deepEqual(closed, ['/selected', '/no-space', '/no-space']);
      assert.equal(await service.copy(''), false);
      assert.equal(await service.copy(text), true);
      assert.equal(pasted.length, 1);
      assert.equal(pasted[0].value, text);
      assert.equal(pasted[0].property.shareOption, 1);
      hooks.setPasteData = () => { throw Error('clipboard denied'); };
      assert.equal(await service.copy(text), false);
    } finally { r.dispose(); }
  });

  test('Log viewer: sensitive fields and links are masked in collection, replay and export, including older journal files', async () => {
    const r = runtime();
    try {
      const { LogPrivacy: mask, RuntimeDiagnostics: diag, store } = r;
      const lines = [
        'plain secret=TEST_VALUE',
        'pass\u0000word=TEST_VALUE',
        'auth_token=TEST_VALUE',
        JSON.stringify({ message: JSON.stringify({ password: 'TEST_VALUE', token: 'TEST_VALUE' }) }),
        'access_token=TEST_VALUE, sessionId=TEST_VALUE',
        'password: "TEST_VALUE one two,three\\\" TEST_VALUE" error=ok',
        'invalid password="bad TEST_VALUE without closing quote',
        'private-key: TEST_VALUE',
        'pre-shared-key: TEST_VALUE',
        'Cookie: session=TEST_VALUE; foo=TEST_VALUE',
        'Set-Cookie: TEST_VALUE; Path=/',
        'Proxy-Authorization: Basic TEST_VALUE',
        'https:\\/\\/TEST_VALUE.invalid\\/x',
        'Bearer TEST_VALUE',
        '-----BEGIN PRIVATE KEY-----\nTEST_VALUE\n-----END PRIVATE KEY-----',
        JSON.stringify({ nested: { password: 'tricky TEST_VALUE , "hello"', token: 'TEST_VALUE', apiKey: 'TEST_VALUE' } }),
        ...['http', 'https', 'wss', 'ss', 'ssr', 'socks5', 'vmess', 'vless', 'trojan', 'hysteria', 'hy', 'hy2',
          'hysteria2', 'tuic', 'wg', 'wireguard', 'anytls', 'clash', 'flclash', 'lexiclash',
          'ssconf', 'clash-verge', 'ssh', 'mieru'].map(x => x + '://TEST_VALUE@host#name')
      ];
      for (const line of lines) {
        const safe = mask.sanitize(line);
        assert.doesNotMatch(safe, /TEST_VALUE/, line);
        assert.equal(mask.sanitize(safe), safe, line);
      }
      diag.watch('/sandbox', 'ui');
      r.disk.set('/sandbox/runtime-ui.log', lines.join('\n'));
      const history = await diag.readJournalAsync('ui', 100);
      assert.equal(history.length > 20, true);
      assert.doesNotMatch(history.join('\n'), /TEST_VALUE/);
      assert.equal((await diag.readJournalAsync('vpn')).length, 0);
      store.appendLog('error', 'auth', 'secret=TEST_VALUE', 'url=https://TEST_VALUE.invalid/path');
      assert.doesNotMatch(JSON.stringify(store.coreLogs), /TEST_VALUE/);
      assert.doesNotMatch(store.buildDiagnosticReportText(), /TEST_VALUE/);
      const report = store.buildDiagnosticReportAsync();
      store.appendLog('warning', 'New', 'After preview', 'Added after opening');
      const snapshot = await report;
      assert.doesNotMatch(snapshot, /TEST_VALUE|Added after opening/);
      assert.match(snapshot, /auth/);
      assert.match(snapshot, /UI Process Journal/);
      assert.equal(mask.sanitize('VPN connected after 15ms'), 'VPN connected after 15ms');
    } finally { r.dispose(); }
  });

  test('Log viewer: network masking removes addresses and hostnames without hiding times, ports or versions', () => {
    const r = runtime();
    try {
      const text = '09:20:30 v1.5.0 192.0.2.1:443 [2001:db8::1]:8053 ::1 foo@dept.example.org api.demo.test';
      const safe = r.LogPrivacy.hideAddresses(text);
      assert.doesNotMatch(safe, /192\.0|2001|::1|foo@|demo\.test/);
      assert.match(safe, /09:20:30 v1\.5\.0/);
      assert.match(safe, /:443/);
      assert.match(safe, /:8053/);
      assert.equal(r.LogPrivacy.hideAddresses(safe), safe);
      assert.equal(r.LogPrivacy.hideAddresses('host:2001:db8::25 ::ffff:192.0.2.10 [fe80::1%en0]:23'),
        'host:[IP] [IP] [[IP]]:23');
      assert.equal(r.LogPrivacy.hideAddresses('user+label@example.test demo.xn--p1ai v1.2.0 03:02:01'),
        '[email] [host] v1.2.0 03:02:01');
    } finally { r.dispose(); }
  });

  test('Log viewer: sorting and filters use actual timestamps, literal text, source, severity and tag', () => {
    const r = runtime();
    try {
      const log = r.LogMonitor;
      const now = Date.parse('2026-12-31T01:01:10Z');
      const ui = log.journal('ui', ['unknown timestamp', '2026-12-30T23:59:59.000Z Opened',
        '2026-12-31T01:01:00.000Z Foreground', '2026-12-31T01:01:00.000Z Foreground']);
      const vpn = log.journal('vpn', ['2026-12-31T01:00:59.000Z TUN status=ready']);
      const app = log.appEvents([
        { id: 'appId', level: 'error', timeText: '09:01:08', timestamp: now - 2000, tag: 'SimpleTag',
          sourceText: 'Tap', payloadText: 'plain .*(literal)' }
      ]);
      const all = log.merge(app, ui, vpn);
      assert.deepEqual(Array.from(all, x => x.channel), ['app', 'ui', 'ui', 'vpn', 'ui', 'ui']);
      assert.equal(new Set(all.map(x => x.id)).size, all.length);
      assert.equal(all[1].level, 'event');
      const find = opts => log.visible(all, { source: 'all', level: 'all', search: '', minutes: 0, now, ...opts });
      assert.equal(find({ minutes: 5 }).length, 4);
      assert.equal(find({ search: 'simpleTAG' }).length, 1);
      assert.equal(find({ search: '.*(' }).length, 1);
      assert.equal(find({ source: 'app', search: 'tap' }).length, 1);
      assert.equal(find({ source: 'ui', level: 'error' }).length, 0);
      assert.equal(find({ source: 'vpn', level: 'event' }).length, 1);
      assert.equal(find({ source: 'ui' }).length, 4);
      const text = log.exportText(find({ minutes: 1, source: 'ui' }));
      assert.doesNotMatch(text, /TUN|literal|Opened|unknown/);
      assert.equal(text.split('\n').length, 2);
      assert.equal(text.split('Foreground').length - 1, 2);
      assert.equal(log.group(all, true).length, 5);
      assert.equal(log.group(all, false).length, 6);
    } finally { r.dispose(); }
  });

  test('Log viewer: folding requires adjacent equivalent records from one source and respects its time window', () => {
    const r = runtime();
    try {
      const c = r.LogMonitor;
      const events = c.journal('vpn', [
        '2026-12-31T03:00:00.000Z Duplicate', '2026-12-31T03:01:01.000Z Duplicate',
        '2026-12-31T03:01:02.000Z Duplicate', '2026-12-31T03:01:03.000Z Other', '2026-12-31T03:01:04.000Z Duplicate'
      ]);
      const original = JSON.stringify(events);
      const combined = c.merge([], c.journal('ui', ['2026-12-31T03:01:05.000Z Duplicate']), events);
      assert.deepEqual(Array.from(c.group(combined, true), g => g.count), [1,1,1,2,1]);
      assert.equal(c.exportText(combined).split('\n').length, 6);
      assert.equal(JSON.stringify(events), original);
    } finally { r.dispose(); }
  });

  test('Log viewer: pause freezes records and time without pausing collection, clear leaves process journals intact', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const t = new r.LogTimeline();
      s.appendLog('debug', 'QA', 'one', 'before');
      t.syncApp(s.coreLogs);
      t.setJournals(['2026-12-31T03:00:00.000Z Started'], []);
      t.pause(99);
      const frozen = t.records();
      for (let i = 0; i < 120; i++) s.appendLog('warning', 'Test', 'more', 'after ' + i);
      t.syncApp(s.coreLogs);
      assert.equal(t.pending(), 100);
      assert.equal(t.records(), frozen);
      assert.equal(t.now(), 99);
      assert.equal(s.coreLogs.length, 100);
      assert.equal(new Set(s.coreLogs.map(x => x.id)).size, 100);
      t.resume();
      assert.equal(t.pending(), 0);
      assert.equal(t.records().length, 101);
      s.clearAppLogs();
      t.syncApp(s.coreLogs);
      assert.equal(t.records().length, 1);
      assert.equal(t.records()[0].payloadText, 'Started');
      s.appendLog('debug', 'QA', 'two', 'collecting');
      assert.equal(s.coreLogs.length, 1);
    } finally { r.dispose(); }
  });
};
