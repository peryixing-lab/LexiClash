const assert = require('node:assert/strict');

module.exports = (test, runtime) => {
  const yaml = ['proxies:', '  - {name: A, type: http, server: local.example, port: 8888}',
    'proxy-groups:', '  - {name: Choice, type: select, proxies: [A, DIRECT]}', 'rules:', '  - MATCH,Choice', ''].join('\n');
  const prepare = async (r, count) => {
    r.httpState.response.result = yaml;
    for (let i = 0; i < count; i++) {
      assert.equal(await r.store.addNewProfile('Fixture ' + i, 'https://test.invalid/PRIVATE_' + i, 'url', ''), '');
    }
    return Array.from(r.store.profiles);
  };
  const gate = () => {
    let open;
    const promise = new Promise(resolve => { open = resolve; });
    return { promise, open };
  };
  const ok = () => ({ ok: true, yamlContent: yaml, totalBytes: 123, uploadBytes: 3, downloadBytes: 6,
    expireTimestamp: 0, errorMessage: '' });

  test('Sync queue: three at a time, no duplicate batch, stop leaves current requests intact', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const ps = await prepare(r, 8);
      assert.equal(await s.addNewProfile('Local', '', 'custom', yaml), '');
      ps[0].autoUpdate = false;
      const requests = [];
      const barrier = gate();
      r.controller.fetchSubscriptionFromUrl = async url => {
        requests.push(url);
        await barrier.promise;
        return ok();
      };
      const pending = s.updateAllSubscriptionsAsync();
      const batch = s.subscriptionUpdates.progress;
      assert.equal(batch.total, 8);
      assert.equal(batch.active, 3);
      assert.equal(ps.filter(p => p.isUpdating).length, 3);
      await s.updateAllSubscriptionsAsync();
      assert.deepEqual(requests, ps.slice(0, 3).map(p => p.url));
      s.subscriptionUpdates.stop();
      s.subscriptionUpdates.dismiss();
      assert.equal(batch.stopped, true);
      assert.equal(s.subscriptionUpdates.progress, batch);
      barrier.open();
      await pending;
      assert.equal(requests.length, 3);
      assert.equal(ps[0].totalBytes, 123, 'manual updates include subscriptions with automatic updates disabled');
      assert.equal(ps[3].totalBytes, 0);
      assert.equal(batch.active, 0);
      assert.equal(batch.updated, 3);
      assert.equal(batch.skipped, 5);
      assert.equal(batch.running, false);
      assert.ok(ps.every(p => !p.isUpdating));
      s.subscriptionUpdates.dismiss();
      assert.equal(s.subscriptionUpdates.progress, null);
    } finally { r.dispose(); }
  });

  test('Sync queue: specific error categories stay in memory, retry processes only remaining failures', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const ps = await prepare(r, 6);
      ps[1].updateChannel = 'proxy';
      r.controller.fetchSubscriptionFromUrl = async url => {
        if (url === ps[0].url) { throw Error('PRIVATE_SERVER_EXCEPTION'); }
        if (url === ps[1].url) { return { ok: false, errorMessage: 'PRIVATE_PROXY' }; }
        if (url === ps[2].url) { return { ...ok(), yamlContent: '<html>PRIVATE_LOGIN</html>' }; }
        if (url === ps[3].url) { return { ok: false, errorMessage: 'HTTP 503 PRIVATE_SERVER' }; }
        return ok();
      };
      await s.updateAllSubscriptionsAsync();
      const updates = s.subscriptionUpdates;
      assert.equal(updates.progress.updated, 2);
      assert.equal(updates.progress.failed, 4);
      assert.equal(updates.failedCount, 4);
      const errors = ps.map(p => updates.failure(p.id));
      assert.deepEqual(errors.map(e => e?.httpStatus), [0, 0, 0, 503, undefined, undefined]);
      assert.deepEqual(errors.map(e => e?.issue), ['network', 'proxy', 'format', 'network', undefined, undefined]);
      assert.doesNotMatch(JSON.stringify(errors), /PRIVATE/);
      assert.doesNotMatch(JSON.stringify(s.coreLogs), /PRIVATE_SERVER|PRIVATE_PROXY|PRIVATE_LOGIN/);
      assert.doesNotMatch(JSON.stringify(s.profiles), /scheduled|PRIVATE_SERVER|PRIVATE_PROXY|PRIVATE_LOGIN/);
      assert.match(await s.syncProfileById(ps[3].id), /503/);
      assert.doesNotMatch(await s.syncProfileById(ps[3].id), /PRIVATE/);
      const retried = [];
      r.controller.fetchSubscriptionFromUrl = async url => { retried.push(url); return ok(); };
      assert.equal(await (await s.previewSubscriptionAsync(ps[0].id)).apply(), '');
      s.deleteProfile(ps[1].id);
      assert.equal(updates.failedCount, 2);
      retried.length = 0;
      await s.updateAllSubscriptionsAsync(true);
      assert.deepEqual(retried, [ps[2].url, ps[3].url]);
      assert.equal(updates.progress.total, 2);
      assert.equal(updates.progress.updated, 2);
      assert.equal(updates.failedCount, 0);
    } finally { r.dispose(); }
  });

  test('Sync queue: scheduled updates recheck pending and in-flight policy changes and never count missing entries', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const ps = await prepare(r, 7);
      const now = Date.now();
      for (const p of ps) { p.lastUpdatedTimestamp = now - 25 * 3600000; }
      const barrier = gate();
      const requests = [];
      s.logcatEnabled = true;
      r.controller.fetchSubscriptionFromUrl = async url => {
        requests.push(url);
        await barrier.promise;
        if (url === ps[5].url) { throw Error('PRIVATE_TOKEN'); }
        return ok();
      };
      const pending = s.checkAndRunAutoUpdateProfilesAsync(now);
      assert.equal(await s.checkAndRunAutoUpdateProfilesAsync(now), 0);
      ps[0].autoUpdate = false;
      ps[1].autoUpdateIntervalMinutes = 48 * 60;
      ps[2].lastUpdatedTimestamp = now;
      ps[3].isUpdating = true;
      s.deleteProfile(ps[4].id);
      barrier.open();
      assert.equal(await pending, 1);
      assert.deepEqual(requests, [ps[0].url, ps[5].url, ps[6].url]);
      assert.equal(ps[0].totalBytes, 0);
      assert.equal(ps[6].totalBytes, 123);
      assert.equal(s.subscriptionUpdates.failure(ps[0].id).issue, 'changed');
      assert.equal(s.subscriptionUpdates.failure(ps[5].id).scheduled, true);
      assert.equal(s.subscriptionUpdates.failedCount, 2);
      const logs = s.coreLogs.filter(e => e.sourceText === 'AutoSync');
      assert.equal(logs.length, 2);
      assert.ok(logs.some(e => e.level === 'warning' && /2/.test(e.payloadText)));
      assert.doesNotMatch(JSON.stringify(logs), /PRIVATE|test.invalid/);
    } finally { r.dispose(); }
  });

  test('Sync queue: pending edits, a manual sync and deletion do not trigger additional downloads', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const ps = await prepare(r, 7);
      const requests = [];
      const barrier = gate();
      r.controller.fetchSubscriptionFromUrl = async url => {
        requests.push(url);
        await barrier.promise;
        return ok();
      };
      const pending = s.updateAllSubscriptionsAsync();
      ps[3].updateChannel = 'proxy';
      ps[4].lastUpdatedTimestamp += 1;
      s.deleteProfile(ps[5].id);
      s.deleteProfile(ps[1].id);
      barrier.open();
      await pending;
      assert.deepEqual(requests, [ps[0].url, ps[1].url, ps[2].url, ps[6].url]);
      assert.equal(s.subscriptionUpdates.progress.skipped, 4);
      assert.equal(s.subscriptionUpdates.progress.updated, 3);
      assert.equal(s.subscriptionUpdates.failedCount, 0);
      assert.equal(ps[1].totalBytes, 0);
    } finally { r.dispose(); }
  });

  test('Sync queue: backup restore invalidates pending downloads even when profile IDs are reused', async () => {
    const r = runtime();
    try {
      const s = r.store;
      await prepare(r, 5);
      const backup = await s.exportBackupContentAsync();
      const barrier = gate();
      let downloads = 0;
      r.controller.fetchSubscriptionFromUrl = async () => { downloads++; await barrier.promise; return ok(); };
      const pending = s.updateAllSubscriptionsAsync();
      assert.equal(await s.restoreBackupContentAsync(backup), '');
      barrier.open();
      await pending;
      assert.equal(downloads, 3);
      assert.equal(s.subscriptionUpdates.progress, null);
      assert.equal(s.subscriptionUpdates.failedCount, 0);
      assert.ok(s.profiles.every(p => !p.isUpdating && p.totalBytes === 0));
    } finally { r.dispose(); }
  });
};
