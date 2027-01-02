const assert = require('node:assert/strict');

module.exports = (test, runtime) => {
  const profile = (n = 3, host = 'a') => {
    const names = Array.from({ length: n }, (_, i) => 'node' + i);
    return [
      'proxies:',
      ...names.map((name, i) => '  - {name: ' + name + ', type: http, server: ' + host + '.example, port: ' + (8080 + i) + '}'),
      'proxy-groups:',
      '  - {name: One, type: select, proxies: [' + names.join(', ') + ', REJECT]}',
      '  - {name: Two, type: select, proxies: [node0, node2]}',
      'rules:',
      '  - MATCH,One', ''
    ].join('\n');
  };
  const load = async (r, n = 3) => {
    const s = r.store;
    assert.equal(await s.addNewProfile('Delay', '', 'file', profile(n)), '');
    return s.proxyGroups[0].id;
  };
  const online = s => { s.isRunning = s.vpnEnabled = s.managedRuntime = true; };
  const latch = () => {
    let release;
    const promise = new Promise(resolve => { release = resolve; });
    return { release, promise };
  };

  test('Delay: the configured target reaches both offline native calls, including after reset', async () => {
    const calls = [];
    const r = runtime({ loaded: true, vpnHooks: {
      testProfileDelay: async (yaml, name, url) => {
        calls.push([name, url]);
        return '{"delay":52}';
      },
      beginDelayJob: (yaml, names, url) => {
        calls.push([JSON.parse(names), url]);
        return 'job';
      },
      pollDelayJob: () => '{"results":[{"name":"node0","delay":61}],"done":true}'
    } });
    try {
      const s = r.store;
      const id = await load(r);
      const target = 'https://probe.example/check?q=1&v=2';
      assert.equal(s.setTestUrl(target), true);
      await s.testSingleNodeDelay('node0');
      await s.testGroupDelays(id, ['node0']);
      assert.equal(s.getNodeDelayHistory('node0').successful, 2);
      const defaultTarget = s.resetTestUrl();
      await s.testSingleNodeDelay('node0');
      assert.deepEqual(calls, [['node0', target], [['node0'], target], ['node0', defaultTarget]]);
      assert.equal(s.getNodeDelayHistory('node0').successful, 1);
    } finally { r.dispose(); }
  });

  test('Delay: transient controller errors recover once, permanent errors and cancelled jobs do not retry', async () => {
    const attempts = [];
    const pending = latch();
    const r = runtime({ loaded: true, vpnHooks: {
      httpHandler: async url => {
        if (!url.includes('/delay?')) return { responseCode: 200, result: '{}' };
        const name = url.split('/proxies/')[1].split('/')[0];
        attempts.push(name);
        if (name === 'node2') await pending.promise;
        if (name === 'node1') return { responseCode: 404, result: '{}' };
        if (url.includes('timeout=8000')) return { responseCode: 200, result: '{"delay":112}' };
        return { responseCode: name === 'node0' ? 503 : 504, result: '{}' };
      }
    } });
    try {
      const s = r.store;
      const id = await load(r);
      online(s);
      await s.testSingleNodeDelay('node0');
      assert.equal(s.getNodeByName('node0').delayMs, 112);
      assert.equal(s.getNodeDelayHistory('node0').samples.length, 1);
      await s.testGroupDelays(id, ['node0', 'node1']);
      assert.equal(s.getGroupDelayProgress(id).failed, 1);
      assert.equal(s.getNodeDelayHistory('node0').successful, 2);
      assert.equal(s.getNodeByName('node1').delayMs, -1);
      const run = s.testGroupDelays(id, ['node2']);
      s.cancelGroupDelays(id);
      pending.release();
      await run;
      assert.deepEqual(attempts.sort(), ['node0', 'node0', 'node0', 'node0', 'node1', 'node2']);
      assert.equal(s.getNodeDelayHistory('node2').samples.length, 0);
    } finally { r.dispose(); }
  });

  test('Delay: changing the target while waiting suppresses stale retries and results', async () => {
    const pending = latch();
    let calls = 0;
    const r = runtime({ loaded: true, vpnHooks: {
      httpHandler: async url => {
        if (!url.includes('/delay?')) return { responseCode: 200, result: '{}' };
        calls++;
        await pending.promise;
        return url.includes('node0') ? { responseCode: 504, result: '{}' } : { responseCode: 200, result: '{"delay":42}' };
      }
    } });
    try {
      const s = r.store;
      const id = await load(r);
      online(s);
      const run = s.testGroupDelays(id, ['node0', 'node1']);
      assert.equal(s.setTestUrl('https://other.example/check'), true);
      pending.release();
      await run;
      assert.equal(calls, 2);
      assert.equal(s.getGroupDelayProgress(id).status, 'cancelled');
      assert.equal(s.getGroupDelayProgress(id).complete, 0);
      assert.ok(s.proxyNodes.every(n => !n.isTesting && n.delayMs === 0));
    } finally { r.dispose(); }
  });

  test('Delay: bounded history excludes failures from median, keeps URL context separate and stays out of backups', async () => {
    const r = runtime();
    try {
      await load(r);
      const s = r.store;
      online(s);
      const samples = [12, 19, -1, 30, NaN, 60, Infinity, 20, 7, 94, 0, 10, 1, 80];
      s.vpnManager.testProxyDelay = async () => samples.shift();
      for (let i = 0; i < 14; i++) await s.testSingleNodeDelay('node0');
      const history = s.getNodeDelayHistory('node0');
      assert.equal(history.source, 'online');
      assert.equal(history.samples.length, 12);
      assert.equal(history.successful, 8);
      assert.equal(history.minimum, 1);
      assert.equal(history.maximum, 94);
      assert.equal(history.median, 25);
      assert.equal(history.samples[0].ms, -1);
      assert.equal(s.getNodeByName('node0').delayMs, 80);
      assert.doesNotMatch(await s.exportBackupContentAsync(), /delayTests|"samples"|"median"/);
      s.testUrl = 'https://different.example/path';
      s.vpnManager.testProxyDelay = async () => 100;
      await s.testSingleNodeDelay('node0');
      assert.equal(s.getNodeDelayHistory('node0').samples.length, 1);
      s.clearNodeDelayHistory('node0');
      assert.equal(s.getNodeDelayHistory('node0').samples.length, 0);
      assert.equal(s.getNodeByName('node0').delayMs, 100, 'last usable result stays available to fastest pick');
    } finally { r.dispose(); }
  });

  test('Delay: cancel releases immediately, stops pending work and ignores late completions after rapid restart', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const id = await load(r, 35);
      online(s);
      const old = latch();
      let started = 0;
      s.vpnManager.testProxyDelay = async () => { started++; return old.promise; };
      const first = s.testGroupDelays(id);
      await s.testGroupDelays(id);
      assert.equal(started, 16);
      assert.equal(s.getGroupDelayProgress(id).total, 35);
      assert.equal(s.getNodeByName('REJECT').isTesting, false);
      s.cancelGroupDelays(id);
      assert.equal(s.getGroupDelayProgress(id).status, 'cancelled');
      assert.ok(s.proxyNodes.every(n => !n.isTesting));
      const fresh = latch();
      s.vpnManager.testProxyDelay = async () => fresh.promise;
      const second = s.testGroupDelays(id, ['node0', 'node1', 'node1', 'REJECT', 'missing']);
      old.release(405);
      await first;
      assert.equal(started, 16);
      assert.equal(s.getGroupDelayProgress(id).total, 2);
      assert.equal(s.getGroupDelayProgress(id).complete, 0);
      assert.equal(s.getNodeByName('node0').isTesting, true);
      assert.equal(s.getNodeByName('node0').delayMs, 0);
      assert.equal(s.getNodeByName('missing'), null);
      fresh.release(42);
      await second;
      assert.equal(s.getGroupDelayProgress(id).complete, 2);
      assert.equal(s.getNodeDelayHistory('node0').samples.length, 1);
      assert.equal(s.getNodeByName('node0').delayMs, 42);
      assert.equal(s.getNodeByName('node2').delayMs, 0);
      assert.ok(s.proxyNodes.every(n => !n.isTesting));
    } finally { r.dispose(); }
  });

  test('Delay: rejected probes clear all flags, concurrent groups skip busy nodes, failure retry is scoped', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const id = await load(r);
      online(s);
      const held = latch();
      const requested = [];
      const other = s.proxyGroups[1].id;
      s.vpnManager.testProxyDelay = async name => {
        requested.push(name);
        if (name === 'node0') return held.promise;
        if (name === 'node1') throw Error('timeout');
        return 60;
      };
      const single = s.testSingleNodeDelay('node0');
      const batch = s.testGroupDelays(id);
      await s.testGroupDelays(other);
      await batch;
      assert.equal(s.getGroupDelayProgress(id).failed, 1);
      assert.equal(s.getGroupDelayProgress(id).skipped, 1);
      assert.equal(s.getGroupDelayProgress(other).skipped, 2);
      assert.deepEqual(requested.sort(), ['node0', 'node1', 'node2']);
      assert.equal(s.getNodeByName('node0').isTesting, true);
      assert.equal(s.getNodeByName('node1').delayMs, -1);
      held.release(120);
      await single;
      s.vpnManager.testProxyDelay = async name => { requested.push(name); return 34; };
      await s.retryFailedDelays(id);
      assert.equal(requested.length, 4);
      assert.equal(requested[3], 'node1');
      assert.equal(s.getGroupDelayProgress(id).failed, 0);
      assert.equal(s.getNodeDelayHistory('node1').samples.length, 2);
      assert.equal(s.getNodeDelayHistory('node1').successful, 1);
      s.dismissGroupDelayProgress(id);
      assert.equal(s.getGroupDelayProgress(id), null);
      assert.ok(s.proxyNodes.every(n => !n.isTesting));
    } finally { r.dispose(); }
  });

  test('Delay: native polling ignores duplicates and unknown nodes, malformed results restore previous delays', async () => {
    const r = runtime();
    try {
      const id = await load(r);
      const s = r.store;
      const cancelled = [];
      r.controller.hasOfflineNativeProbes = () => true;
      r.controller.beginOfflineDelayJobNative = () => 'nativeJob';
      r.controller.cancelOfflineDelayJobNative = job => cancelled.push(job);
      r.controller.pollOfflineDelayJobNative = () => JSON.stringify({ results: [
        { name: 'node0', delay: 150 }, { name: 'node0', delay: 8 }, { name: 'unknown', delay: 6 },
        { name: 'node1', error: 'timeout' }, { name: 'node2', delay: 75 }
      ], done: true });
      await s.testGroupDelays(id);
      assert.equal(s.getGroupDelayProgress(id).complete, 3);
      assert.equal(s.getGroupDelayProgress(id).failed, 1);
      assert.equal(s.getNodeByName('unknown'), null);
      assert.equal(s.getNodeByName('node0').delayMs, 150);
      assert.equal(s.getNodeDelayHistory('node0').samples.length, 1);
      assert.equal(s.getNodeDelayHistory('node0').source, 'offline');
      r.controller.pollOfflineDelayJobNative = () => '{';
      await s.testGroupDelays(id);
      assert.equal(s.getGroupDelayProgress(id).status, 'incomplete');
      assert.equal(s.getNodeByName('node0').delayMs, 150);
      assert.equal(s.getNodeDelayHistory('node0').samples.length, 1);
      assert.deepEqual(cancelled, ['nativeJob']);
      assert.ok(s.proxyNodes.every(n => !n.isTesting));
      assert.equal(s.getGroupById(id).isTestingGroup, false);
    } finally { r.dispose(); }
  });

  test('Delay: switching profiles cancels native jobs and separates identically named nodes', async () => {
    const r = runtime({ realTimers: true });
    try {
      const id = await load(r);
      const s = r.store;
      const firstId = s.currentProfileId;
      const cancelled = [];
      r.controller.hasOfflineNativeProbes = () => true;
      r.controller.beginOfflineDelayJobNative = () => 'release-me';
      r.controller.cancelOfflineDelayJobNative = job => cancelled.push(job);
      r.controller.pollOfflineDelayJobNative = () => JSON.stringify({ results: [{ name: 'node0', delay: 20 }], done: false });
      const op = s.testGroupDelays(id);
      assert.equal(s.getGroupDelayProgress(id).complete, 1);
      assert.equal(await s.addNewProfile('B', '', 'file', profile(3, 'b')), '');
      await op;
      assert.deepEqual(cancelled, ['release-me']);
      assert.equal(s.getNodeByName('node0').server, 'b.example');
      assert.equal(s.getNodeByName('node0').delayMs, 0);
      assert.equal(s.getNodeDelayHistory('node0').samples.length, 0);
      assert.equal(s.getGroupDelayProgress(id), null);
      s.selectProfile(firstId);
      assert.equal(s.getNodeDelayHistory('node0').samples.length, 1);
      assert.equal(s.saveProfileYaml(firstId, profile(3, 'changed')).valid, true);
      assert.equal(s.getNodeDelayHistory('node0').samples.length, 0);
    } finally { r.dispose(); }
  });

  test('Delay: single probe and group selection during a run cannot leave stale results or a busy flag', async () => {
    const r = runtime();
    try {
      const id = await load(r);
      const s = r.store;
      online(s);
      s.vpnManager.selectProxy = async () => {};
      const phase = latch();
      s.vpnManager.testProxyDelay = async () => phase.promise;
      const op = s.testGroupDelays(id);
      s.selectProxyInGroup(id, 'node1');
      assert.equal(s.getGroupById(id).isTestingGroup, true);
      phase.release(22);
      await op;
      assert.equal(s.getGroupById(id).isTestingGroup, false);
      const late = latch();
      s.vpnManager.testProxyDelay = async () => late.promise;
      const single = s.testSingleNodeDelay('node0');
      s.isRunning = s.vpnEnabled = s.managedRuntime = false;
      late.release(777);
      await single;
      assert.equal(s.getNodeByName('node0').isTesting, false);
      assert.equal(s.getNodeByName('node0').delayMs, 22);
      assert.equal(s.getNodeDelayHistory('node0').samples.length, 1);
    } finally { r.dispose(); }
  });
};
