const assert = require('node:assert/strict');

module.exports = (test, runtime) => {
  const base = Date.parse('2026-12-30T10:20:30.000Z');
  if (process.argv.includes('--native-traffic')) {
    test('Native traffic: pipe transfers through mihomo produce the expected ArkTS connection and dashboard totals', async () => {
      const proc = require('node:child_process').spawnSync('go',
        ['test', '-mod=readonly', '-count=1', '-run', '^TestLexiTrafficFrames$', '-v', '.'], {
          cwd: require('node:path').resolve(__dirname, '../../native/core'), encoding: 'utf8', timeout: 120000,
          env: { ...process.env, GOPROXY: 'off', GOWORK: 'off', GOTOOLCHAIN: 'local' }
        });
      if (proc.error) throw proc.error;
      assert.equal(proc.status, 0, proc.stdout + proc.stderr);
      const frames = Array.from(proc.stdout.matchAll(/LEXI_TRAFFIC (\{[^\n]*\})/g), match => match[1]);
      assert.equal(frames.length, 4);
      const r = runtime({ loaded: true, vpnHooks: { httpHandler: url => {
        assert.match(url, /\/connections$/);
        return { responseCode: 200, result: frames.shift() };
      } } });
      try {
        const s = r.store;
        let active = [], recent = [];
        const start = Date.parse(JSON.parse(frames[0]).connections[0].start);
        for (const dt of [0, 500, 1500, 2500]) {
          const snapshot = await s.vpnManager.getConnectionsSnapshot();
          const elapsed = s.updateTraffic('pipe', start + dt, snapshot);
          const rows = r.ConnectionMonitor.sample(snapshot.connections, active, recent, start + dt, elapsed);
          active = rows.active;
          recent = rows.recent;
          if (dt === 500) {
            const flow = active[0];
            assert.equal(flow.targetHost, 'service.example.test');
            assert.equal(flow.sourcePort, '9001');
            assert.equal(flow.destinationPort, '8443');
            assert.equal(flow.asnInfo, 'AS64500');
            assert.equal(flow.inboundType, 'Tun');
            assert.equal(flow.network, 'TCP');
            assert.equal(flow.exitNodeName, 'Demo Exit');
            assert.deepEqual(Array.from(flow.proxyChain), ['Demo Exit', 'Demo Group']);
            assert.equal(flow.ruleName, 'DomainSuffix');
            assert.equal(flow.rulePayload, 'example.test');
            assert.equal(flow.uploadSpeed, 1024);
            assert.equal(flow.downloadSpeed, 8192);
            assert.equal(s.currentDownloadSpeed, flow.downloadSpeed);
          }
          if (dt === 1500) {
            assert.equal(active.length, 0);
            assert.equal(recent[0].isActive, false);
            assert.equal(recent[0].downloadBytes, 4096);
            assert.equal(s.totalDownloadBytes, 6144);
            assert.equal(s.currentDownloadSpeed, 2048);
          }
        }
        assert.equal(s.currentDownloadSpeed, 0);
        assert.equal(s.totalDownloadBytes, 0);
        const trend = r.TrafficHistory.window(s.captureTraffic(), 1);
        assert.equal(trend.coveredMs, 1500);
        assert.equal(trend.download, 6144);
        assert.equal(trend.upload, 512);
        assert.equal(trend.downloadAverage, 4096);
      } finally { r.dispose(); }
    });
  }
  test('Traffic: weighted averages use deltas and real elapsed time, including idle intervals', () => {
    const r = runtime();
    try {
      const h = new r.TrafficHistory();
      assert.equal(h.record('a', base, 9000, 5000, 21).elapsedMs, 0);
      const first = h.record('a', base + 500, 9300, 5100, 8);
      assert.equal(first.uploadSpeed, 600);
      assert.equal(first.downloadSpeed, 200);
      const second = h.record('a', base + 2000, 9450, 7500, 10);
      assert.equal(second.uploadSpeed, 100);
      assert.equal(second.downloadSpeed, 1600);
      h.record('a', base + 2500, 9450, 7500, 5);
      const snapshot = h.capture();
      const win = r.TrafficHistory.window(snapshot, 1);
      assert.equal(win.points.length, 3);
      assert.equal(snapshot.totalUpload, 9450);
      assert.equal(snapshot.totalDownload, 7500);
      assert.equal(win.coveredMs, 2500);
      assert.equal(win.connectionPeak, 10);
      assert.equal(win.upload, 450);
      assert.equal(win.download, 2500);
      assert.equal(win.uploadPeak, 600);
      assert.equal(win.downloadPeak, 1600);
      assert.equal(win.uploadAverage, 180);
      assert.equal(win.downloadAverage, 1000);
      assert.equal(r.TrafficHistory.indexAt(win, 0), 0);
      assert.equal(r.TrafficHistory.indexAt(win, 0.65), 1);
      assert.equal(r.TrafficHistory.indexAt(win, 1), 2);
      h.record('a', base + 3500, 10450, 8500, 1);
      assert.equal(snapshot.points.length, 3);
      assert.equal(snapshot.lastAt, base + 2500);
      assert.equal(h.capture().points.length, 4);
    } finally { r.dispose(); }
  });

  test('Traffic: session replacement, counter resets and missing observations never invent throughput', () => {
    const r = runtime();
    try {
      const h = new r.TrafficHistory();
      const add = (ms, up, down = up) => h.record('one', base + ms, up, down, 0);
      add(0, 10000);
      add(1000, 11000);
      assert.equal(add(2000, 0, 99999).elapsedMs, 0);
      assert.equal(add(12000, 12345678, 12345678).downloadSpeed, 0);
      assert.equal(add(13000, 12346678).uploadSpeed, 1000);
      assert.equal(add(14000, NaN).elapsedMs, 0);
      assert.equal(h.capture().totalUpload, 12346678);
      assert.equal(add(15000, -1).elapsedMs, 0);
      assert.equal(add(16000, 20000000).downloadSpeed, 0);
      h.interrupt();
      assert.equal(add(17000, 30000000).elapsedMs, 0);
      add(18000, 30000500);
      const frame = h.capture();
      const stats = r.TrafficHistory.window(frame, 5);
      assert.equal(stats.points.length, 3);
      assert.equal(stats.coveredMs, 3000);
      assert.equal(stats.download, 2500);
      assert.equal(stats.uploadPeak, 1000);
      assert.equal(stats.downloadAverage, 833);
      assert.equal(r.TrafficHistory.indexAt(stats, 0.5), -1);
      assert.equal(r.TrafficHistory.indexAt(stats, 0.7), 1);
      assert.equal(r.TrafficHistory.indexAt(stats, Number.NaN), -1);
      assert.equal(h.record('two', base + 19000, 999999999, 999999999, 0).elapsedMs, 0);
      assert.equal(h.capture().points.length, 0);
      assert.equal(frame.points.length, 3);
      assert.equal(h.capture().totalUpload, 999999999);
      h.record('two', base + 20000, 1000000000, 1000000000, 0);
      h.record('two', base + 18000, 1000000000, 1000000000, 0);
      assert.equal(h.capture().points.length, 0);
    } finally { r.dispose(); }
  });

  test('Traffic: selection counts only complete intervals and retention is bounded by age and sample count', () => {
    const r = runtime();
    try {
      const h = new r.TrafficHistory();
      for (let i = 0; i <= 3600; i++) h.record('S', base + i * 1000, 100000 + i, i * 13, i % 3);
      const frame = h.capture();
      assert.equal(frame.points.length, 900);
      for (const minutes of [1, 5, 15]) {
        const stats = r.TrafficHistory.window(frame, minutes);
        assert.equal(stats.coveredMs, minutes * 60000);
        assert.equal(stats.upload, 60 * minutes);
        assert.equal(stats.download, 780 * minutes);
        assert.equal(stats.downloadAverage, 13);
      }
      h.record('S', frame.lastAt + 500, 103601, 46810, 5);
      const partial = r.TrafficHistory.window(h.capture(), 1);
      assert.equal(partial.coveredMs, 59500);
      assert.equal(partial.download, 59 * 13 + 10);
      assert.equal(r.TrafficHistory.indexAt(partial, 0), -1);
      for (let i = 0; i < 10000; i++) h.record('fast', base + i * 32, i, 2 * i, 0);
      assert.equal(h.capture().points.length, r.TrafficHistory.CAPACITY);
      h.record('fast', base + 2000000, 999999, 999999, 1);
      assert.equal(h.capture().points.length, 0);
      assert.equal(r.TrafficHistory.window(h.capture(), 5).uploadAverage, 0);
    } finally { r.dispose(); }
  });

  test('Traffic: dashboard totals, peaks, mini charts and session history stay consistent and out of backups', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const add = (key, ms, count) => s.updateTraffic(key, base + ms, {
        uploadTotal: count, downloadTotal: count * 2, connections: [{}, {}]
      });
      add('one', 0, 500);
      add('one', 2000, 1100);
      assert.equal(s.currentDownloadSpeed, 600);
      assert.equal(s.peakUploadSpeed, 300);
      assert.equal(s.downloadWaveHistory.at(-1), 600);
      const before = s.captureTraffic();
      assert.equal(before.points.length, 1);
      s.beginTrafficSession('one', true);
      assert.equal(s.currentDownloadSpeed, 0);
      assert.equal(s.captureTraffic().points.length, 1);
      assert.equal(add('one', 3000, 100000), 0);
      add('one', 4000, 100500);
      assert.equal(s.peakDownloadSpeed, 1000);
      assert.equal(s.captureTraffic().points.length, 2);
      add('two', 5000, 200000);
      assert.equal(s.currentDownloadSpeed, 0);
      assert.equal(s.totalUploadBytes, 200000);
      assert.equal(s.peakDownloadSpeed, 0);
      assert.ok(s.downloadWaveHistory.every(x => x === 0));
      assert.equal(s.captureTraffic().points.length, 0);
      assert.equal(before.points[0].connections, 2);
      s.beginTrafficSession('fresh');
      assert.equal(s.totalUploadBytes, 0);
      assert.equal(s.captureTraffic().lastAt, 0);
      const backup = await s.exportBackupContentAsync();
      assert.doesNotMatch(backup, /trafficHistory|peakDownloadSpeed|totalUploadBytes|currentUploadSpeed/);
    } finally { r.dispose(); }
  });

  test('Traffic: backgrounding and quick re-entry invalidate delayed samples from the same session', async () => {
    const r = runtime({ loaded: true });
    try {
      const s = r.store;
      s.isRunning = s.managedRuntime = s.vpnEnabled = true;
      s.lastSystemVpnCheckAt = Date.now();
      s.vpnManager.getRuntimeStatus = () => ({ status: 'running', sessionId: 's', updatedAt: Date.now() });
      let respond;
      s.vpnManager.getConnectionsSnapshot = () => new Promise(done => { respond = done; });
      const pending = s.pollLiveVpnStatsAsync();
      s.setAppInForeground(false);
      s.isAppInForeground = true;
      respond({ uploadTotal: 12345, downloadTotal: 123456, connections: [{ id: 'stale' }] });
      await pending;
      assert.equal(s.totalUploadBytes, 0);
      assert.equal(s.captureTraffic().lastAt, 0);
      assert.equal(s.liveConnections.length, 0);
    } finally { r.dispose(); }
  });
};
