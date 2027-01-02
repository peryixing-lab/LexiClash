const assert = require('node:assert/strict');

module.exports = (test, runtime) => {
  const original = ['mixed-port: 7890', 'proxies:',
    '  - {name: Lake, type: http, server: private.local, port: 8090, username: guest, password: OLD_SECRET}',
    '  - {name: Hill, type: http, server: other.local, port: 8091}', 'proxy-groups:',
    '  - name: Pick', '    type: select', '    proxies: [Lake, Hill, DIRECT]', 'rules:', '  - MATCH,Pick', ''].join('\n');
  const incoming = original.replaceAll('Lake', 'Sea').replace('OLD_SECRET', 'NEW_SECRET');
  const prepare = async r => {
    r.httpState.response.result = original;
    const s = r.store;
    assert.equal(await s.addNewProfile('Subscription', 'https://test.invalid/sub?token=TEST_TOKEN', 'url', ''), '');
    const p = s.getCurrentProfile();
    r.httpState.response.result = incoming;
    r.httpState.response.header = { 'Subscription-Userinfo': 'upload=100; download=2048; total=9000; expire=1920000000' };
    return p;
  };

  test('Versions: locally compare and restore exact content, keep latest subscription details, support redo', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const p = await prepare(r);
      const previous = p.yamlContent;
      assert.equal(s.getProfileVersions(p.id).length, 0);
      s.selectProxyInGroup(s.proxyGroups[0].id, 'Hill');
      assert.equal(await s.syncProfileById(p.id), '');
      const updated = p.yamlContent;
      assert.ok(updated.includes('NEW_SECRET'));
      const [version] = s.getProfileVersions(p.id);
      assert.equal(version.before, 'update');
      assert.equal(version.nodes, 2);
      assert.equal(version.rules, 1);
      assert.equal(version.localNodes, 0);
      assert.doesNotMatch(JSON.stringify(version), /TEST_TOKEN|SECRET|private.local|Lake/);
      assert.equal(s.updateProfileDetails(p.id, 'Renamed', 0), '');
      s.updateProfileSyncPolicy(p.id, 'direct', true, 120);
      const nextSync = r.ProfileSummary.nextSync(p);
      const serverTime = p.lastUpdatedTimestamp;
      const http = r.httpState.requests.length;
      const before = JSON.stringify(p);
      const review = await s.previewProfileVersionAsync(p.id, version.id);
      assert.equal(JSON.stringify(p), before);
      assert.equal(review.report.restore.canUndo, true);
      assert.equal(review.report.restore.remote, true);
      assert.equal(review.report.restore.version.savedAt, version.savedAt);
      assert.equal(review.report.previous.totalBytes, review.report.next.totalBytes);
      assert.deepEqual([review.report.removed, review.report.added], [1, 1]);
      assert.doesNotMatch(JSON.stringify(review), /TEST_TOKEN|SECRET|private.local/);
      version.id = 999;
      review.report.restore.version.before = 'yaml';
      assert.equal(s.getProfileVersions(p.id)[0].before, 'update');
      assert.equal(await review.apply(), '');
      assert.equal(p.yamlContent, previous);
      assert.equal(p.label, 'Renamed');
      assert.equal(p.updateChannel, 'direct');
      assert.equal(p.totalBytes, 9000);
      assert.equal(p.expireTimestamp, 1920000000);
      assert.equal(p.lastUpdatedTimestamp, serverTime);
      assert.ok(p.lastEditedTimestamp);
      assert.equal(r.ProfileSummary.nextSync(p), nextSync);
      assert.equal(s.proxyGroups[0].selectedName, 'Hill');
      assert.ok(await review.apply());
      const [reverse] = s.getProfileVersions(p.id);
      assert.equal(reverse.before, 'restore');
      assert.equal(s.getProfileVersions(p.id).length, 1);
      assert.equal(await (await s.previewProfileVersionAsync(p.id, reverse.id)).apply(), '');
      assert.equal(p.yamlContent, updated);
      assert.equal(r.httpState.requests.length, http);
    } finally { r.dispose(); }
  });

  test('Versions: undo and redo local node edits restore the original prepend and append pins for the next sync', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const p = await prepare(r);
      assert.equal(s.importUriTextToProfile(p.id, 'prepend', 'socks5://u:pw@local.test:1080#Head'), '');
      const withHead = p.yamlContent;
      assert.equal(s.importUriTextToProfile(p.id, 'append', 'socks5://u:pw@tail.test:1080#Tail'), '');
      const both = p.yamlContent;
      const [head] = s.getProfileVersions(p.id);
      assert.equal(head.before, 'nodes');
      const review = await s.previewProfileVersionAsync(p.id, head.id);
      assert.equal(review.report.restore.currentLocal, 2);
      assert.equal(review.report.restore.version.localNodes, 1);
      assert.equal(await review.apply(), '');
      assert.equal(p.yamlContent, withHead);
      assert.deepEqual(Array.from(p.localProxyNames.prepend), ['Head']);
      assert.equal(p.localProxyNames.append.length, 0);
      const [reverse] = s.getProfileVersions(p.id);
      assert.equal(await (await s.previewProfileVersionAsync(p.id, reverse.id)).apply(), '');
      assert.equal(p.yamlContent, both);
      assert.deepEqual(Array.from(p.localProxyNames.append), ['Tail']);
      assert.equal(await s.syncProfileById(p.id), '');
      assert.ok(p.yamlContent.includes('Head'));
      assert.ok(p.yamlContent.includes('Tail'));
      assert.ok(p.yamlContent.includes('Sea'));
    } finally { r.dispose(); }
  });

  test('Versions: failed or identical edits create no history, invalidation and deletion prevent stale restores', async () => {
    const r = runtime();
    try {
      const p = await prepare(r);
      const s = r.store;
      assert.equal(s.saveProfileYaml(p.id, 'broken').valid, false);
      assert.equal(s.saveProfileYaml(p.id, p.yamlContent).valid, true);
      r.httpState.response.result = original;
      assert.equal(await s.syncProfileById(p.id), '');
      assert.equal(s.getProfileVersions(p.id).length, 0);
      assert.equal(s.saveProfileYaml(p.id, incoming).valid, true);
      const [entry] = s.getProfileVersions(p.id);
      assert.equal(entry.before, 'yaml');
      const stale = await s.previewProfileVersionAsync(p.id, entry.id);
      assert.equal(s.saveProfileYaml(p.id, incoming.replace('8091', '8100')).valid, true);
      assert.ok(await stale.apply());
      assert.ok(p.yamlContent.includes('8100'));
      const cleared = await s.previewProfileVersionAsync(p.id, entry.id);
      s.clearProfileVersions(p.id);
      assert.equal(s.getProfileVersions(p.id).length, 0);
      assert.ok(await cleared.apply());
      await assert.rejects(() => s.previewProfileVersionAsync(p.id, entry.id));
      assert.equal(s.saveProfileYaml(p.id, original).valid, true);
      const [next] = s.getProfileVersions(p.id);
      assert.notEqual(next.id, entry.id);
      const removed = await s.previewProfileVersionAsync(p.id, next.id);
      s.deleteProfile(p.id);
      assert.equal(s.getProfileVersions(p.id).length, 0);
      assert.ok(await removed.apply());
      assert.equal(s.profiles.length, 0);
    } finally { r.dispose(); }
  });

  test('Versions: history is isolated by profile and excluded from persistence and backup restore', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const p = await prepare(r);
      assert.equal(await s.syncProfileById(p.id), '');
      const [version] = s.getProfileVersions(p.id);
      assert.equal(await s.addNewProfile('Local', '', 'custom', incoming), '');
      const other = s.getCurrentProfile();
      assert.equal(s.saveProfileYaml(other.id, incoming.replace('8091', '8092')).valid, true);
      const [local] = s.getProfileVersions(other.id);
      await assert.rejects(() => s.previewProfileVersionAsync(other.id, version.id));
      const review = await s.previewProfileVersionAsync(other.id, local.id);
      assert.equal(review.report.restore.remote, false);
      assert.equal(await review.apply(), '');
      assert.equal(other.lastEditedTimestamp, other.lastUpdatedTimestamp);
      assert.equal(p.yamlContent, other.yamlContent);
      const stale = await s.previewProfileVersionAsync(p.id, version.id);
      s.persistState();
      const backup = await s.exportBackupContentAsync();
      const decoded = await r.BackupSyncService.decodeBackup(backup, '');
      assert.equal(decoded.ok, true);
      assert.match(decoded.stateJson, /NEW_SECRET/);
      assert.doesNotMatch(decoded.stateJson, /OLD_SECRET|profileVersions/);
      assert.equal(await s.restoreBackupContentAsync(backup), '');
      assert.equal(s.getProfileVersions(p.id).length + s.getProfileVersions(other.id).length, 0);
      assert.ok(await stale.apply());
    } finally { r.dispose(); }
  });

  test('Versions: live restore waits for acceptance and keeps active YAML and history on rejection', async () => {
    const r = runtime({ loaded: true });
    try {
      const s = r.store;
      const p = await prepare(r);
      assert.equal(await s.syncProfileById(p.id), '');
      const [version] = s.getProfileVersions(p.id);
      const before = JSON.stringify(p);
      s.isRunning = s.vpnEnabled = true;
      s.refreshOutboundIp = () => {};
      s.vpnManager.isSessionHealthy = async () => true;
      s.vpnManager.reloadRuntimeConfig = async () => { throw Error('PRIVATE_CORE_DIAGNOSTICS'); };
      const failed = await s.previewProfileVersionAsync(p.id, version.id);
      const err = await failed.apply();
      assert.ok(err);
      assert.doesNotMatch(err, /SECRET|PRIVATE/);
      assert.equal(JSON.stringify(p), before);
      assert.equal(s.getProfileVersions(p.id)[0].id, version.id);
      assert.ok(await failed.apply());
      let finish;
      const accepted = new Promise(resolve => { finish = resolve; });
      let ready;
      const loaded = new Promise(resolve => { ready = resolve; });
      s.vpnManager.reloadRuntimeConfig = async yaml => { ready(yaml); await accepted; };
      const good = await s.previewProfileVersionAsync(p.id, version.id);
      const result = good.apply();
      assert.match(await loaded, /OLD_SECRET/);
      assert.ok(p.isUpdating);
      assert.match(p.yamlContent, /NEW_SECRET/);
      assert.equal(s.getProfileVersions(p.id)[0].id, version.id);
      finish();
      assert.equal(await result, '');
      assert.equal(p.isUpdating, false);
      assert.match(p.yamlContent, /OLD_SECRET/);
      assert.equal(s.getProfileVersions(p.id)[0].before, 'restore');
      assert.equal(r.vpnState.tunDestroyed, 0);
    } finally { r.dispose(); }
  });

  test('Versions: rollback cannot remove an outgoing group required by an enabled override', async () => {
    const r = runtime();
    try {
      const p = await prepare(r);
      const s = r.store;
      r.httpState.response.result = incoming.replaceAll('Pick', 'Required');
      assert.equal(await s.syncProfileById(p.id), '');
      s.overrideRules = [{ id: 'r', ruleType: 'DOMAIN', payload: 'example.test', enabled: true,
        targetGroup: 'Required', noResolve: false, profileId: p.id }];
      const [entry] = s.getProfileVersions(p.id);
      const review = await s.previewProfileVersionAsync(p.id, entry.id);
      assert.deepEqual(Array.from(review.report.missingTargets), ['Required']);
      assert.ok(await review.apply());
      assert.ok(p.yamlContent.includes('Required'));
      assert.equal(s.getProfileVersions(p.id)[0].id, entry.id);
    } finally { r.dispose(); }
  });

  test('Versions: per-profile history, global count and shared string budget evict old versions', async () => {
    const r = runtime();
    try {
      const history = new r.ProfileVersions();
      const p = await prepare(r);
      for (let n = 0; n < 5; n++) {
        const next = original + '# v' + n;
        history.save(p, next, 'yaml');
        p.yamlContent = next;
      }
      assert.equal(history.list(p.id).length, 3);
      assert.equal(history.find(p.id, 1), undefined);
      assert.deepEqual(Array.from(history.list(p.id), v => v.id), [5, 4, 3]);
      history.clear();
      for (let n = 0; n < 30; n++) { history.save({ ...p, id: 'p' + n }, incoming, 'yaml'); }
      assert.equal(history.list('p5').length, 0);
      assert.equal(history.list('p6').length, 1);
      history.clear();
      const big = 'x'.repeat(2 * 1024 * 1024 + 1);
      history.save({ ...p, id: 'a', yamlContent: big }, incoming, 'yaml');
      history.save({ ...p, id: 'b', yamlContent: big }, incoming, 'yaml');
      assert.equal(history.list('a').length, 0);
      assert.equal(history.list('b').length, 1);
      history.save({ ...p, id: 'c', yamlContent: big + big }, incoming, 'yaml');
      assert.equal(history.list('c').length, 0);
      assert.equal(history.list('b').length, 1);
    } finally { r.dispose(); }
  });

  test('Versions: large snapshots use isolated parsing and compare workers with matching fallback and no URL copy', async () => {
    const executions = [];
    let unavailable = false;
    const r = runtime({ taskHook(name, args) {
      executions.push({ name, arg: args[0] });
      if (unavailable) { throw Error('worker unavailable'); }
    } });
    try {
      const p = await prepare(r);
      const s = r.store;
      assert.equal(executions.length, 0, 'small profiles avoid worker overhead');
      const rules = Array.from({ length: 1550 }, (_, i) => '  - DOMAIN,entry-' + i + '.test,Pick').join('\n');
      const large = incoming.replace('  - MATCH,Pick', rules + '\n  - MATCH,Pick');
      r.httpState.response.result = large;
      s.selectProxyInGroup(s.proxyGroups[0].id, 'Lake');
      const review = await s.previewSubscriptionAsync(p.id);
      assert.deepEqual(executions.map(e => e.name), ['prepareProfileInput', 'compareProfile']);
      assert.doesNotMatch(JSON.stringify(executions), /TEST_TOKEN|test.invalid/);
      assert.equal(executions[1].arg.response.yamlContent, '');
      assert.equal(review.report.next.rules, 1551);
      assert.equal(review.report.affectedSelections, 1);
      assert.equal(review.report.changedRules, true);
      unavailable = true;
      const fallback = await s.previewSubscriptionAsync(p.id);
      assert.equal(JSON.stringify(fallback.report), JSON.stringify(review.report));
      unavailable = false;
      assert.equal(await review.apply(), '');
      const [entry] = s.getProfileVersions(p.id);
      const restore = await s.previewProfileVersionAsync(p.id, entry.id);
      assert.equal(restore.report.previous.rules, 1551);
      assert.equal(restore.report.next.rules, 1);
      assert.equal(await restore.apply(), '');
      assert.equal(executions.at(-1).name, 'compareProfile');
    } finally { r.dispose(); }
  });

  test('Versions: a comparison that finishes after an intervening edit never offers a stale preview', async () => {
    let edit;
    const r = runtime({ taskHook(name) { if (name === 'compareProfile') { edit(); } } });
    try {
      const p = await prepare(r);
      const s = r.store;
      r.httpState.response.result = incoming + '# ' + 'a'.repeat(34000);
      edit = () => { assert.equal(s.saveProfileYaml(p.id, original.replace('8090', '9011')).valid, true); };
      await assert.rejects(() => s.previewSubscriptionAsync(p.id), /变更|changed/i);
      assert.match(p.yamlContent, /9011/);
      assert.ok(!p.isUpdating);
    } finally { r.dispose(); }
  });
};
