const assert = require('node:assert/strict');

module.exports = (test, runtime) => {
  const file = '/sandbox/yueying-state.json';
  const doc = name => [
    'mixed-port: 7891', 'proxies:',
    '  - {name: ' + name + ', type: http, server: secret.internal, port: 8080, password: PRIVATE_PASSWORD}',
    '  - {name: End, type: http, server: another.test, port: 8090}',
    'proxy-groups:', '  - {name: Pick, type: select, proxies: [' + name + ', End, DIRECT]}',
    'rules:', '  - MATCH,Pick', ''
  ].join('\n');

  async function seed(r, label = 'Home') {
    const s = r.store;
    assert.equal(await s.addNewProfile(label, '', 'file', doc('Alpha')), '');
    s.themeMode = 'light';
    s.saveWebdavSettings('https://test.invalid/dav', 'device-user', 'private-device', 'Here', false);
    s.persistState();
    return JSON.parse(r.disk.get(file));
  }

  const remote = state => {
    const original = state.profiles[0];
    const share = {
      ...original, label: 'Home', id: 'remote', yamlContent: doc('Beta'), sourceType: 'url', autoUpdate: true,
      url: 'https://private.invalid/config?token=PRIVATE_TOKEN', localProxyNames: { prepend: ['Beta'], append: [] }
    };
    return {
      ...state, profiles: [original, share, { ...share, label: 'https://sensitive.test/PRIVATE_URL', id: 'another' }],
      currentProfileId: 'remote', themeMode: 'dark', webdavUrl: 'https://wrong.invalid', webdavUser: 'do-not-copy',
      chains: [{ profileId: 'remote', targetGroup: 'Pick', nodeNames: ['Beta', 'End'] }],
      selections: [{ profileId: 'remote', groupName: 'Pick', nodeName: 'End' }],
      overrideRules: [
        { id: 'o1', profileId: 'remote', ruleType: 'DOMAIN', payload: 'one.test', targetGroup: 'Pick', noResolve: false, enabled: true },
        { id: 'o2', ruleType: 'DOMAIN', payload: 'two.test', targetGroup: 'REJECT', noResolve: false, enabled: false }
      ],
      favoriteNodeNames: ['Beta']
    };
  };

  test('Restore plan: preview and discard disclose no private data and cannot mutate profiles or settings', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const state = remote(await seed(r));
      const before = r.disk.get(file);
      const review = await s.previewBackupAsync(JSON.stringify(state));
      assert.equal(review.error, '');
      assert.deepEqual(Array.from(review.report.rows, item => item.match), ['same', 'name', 'new']);
      assert.deepEqual([review.report.replaced, review.report.removed, review.report.duplicates], [0, 0, 1]);
      assert.deepEqual([review.report.scheduled, review.report.rules, review.report.favorites, review.report.chains], [2, 2, 1, 1]);
      assert.equal(review.report.rows[1].scopedRules, 1);
      assert.equal(review.report.rows[1].localNodes, 1);
      assert.equal(review.report.rows[1].active, true);
      assert.doesNotMatch(JSON.stringify(review), /PRIVATE|https:|device-user|secret\.internal|one\.test|Beta/);
      assert.equal(s.profiles.length, 1);
      assert.equal(r.disk.get(file), before);
      review.discard();
      assert.notEqual(await review.apply('replace', []), '');
      assert.equal(r.disk.get(file), before);
      assert.equal(s.themeMode, 'light');
    } finally { r.dispose(); }
  });

  test('Restore plan: copies re-key linked records, preserve active objects and device settings, and stay manual', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const source = remote(await seed(r));
      const previous = s.getCurrentProfile();
      const group = s.proxyGroups[0];
      const review = await s.previewBackupAsync(JSON.stringify(source));
      review.report.rows[1].label = 'Not the source';
      review.report.rows[1].ordinal = 0;
      assert.equal(await review.apply('copy', [1]), '');
      assert.equal(s.getCurrentProfile(), previous);
      assert.equal(s.proxyGroups[0], group);
      assert.equal(s.profiles.length, 2);
      const copy = s.profiles[1];
      assert.notEqual(copy.id, 'remote');
      assert.equal(copy.label, 'Home（副本）');
      assert.equal(copy.autoUpdate, false);
      assert.equal(copy.yamlContent, source.profiles[1].yamlContent);
      assert.deepEqual(Array.from(copy.localProxyNames.prepend), ['Beta']);
      assert.equal(s.chains.at(-1).profileId, copy.id);
      assert.equal(s.overrideRules.length, 1);
      assert.equal(s.overrideRules[0].profileId, copy.id);
      assert.notEqual(s.overrideRules[0].id, 'o1');
      assert.equal(s.selections.at(-1).profileId, copy.id);
      assert.equal(s.themeMode, 'light');
      assert.equal(s.favoriteNodeNames.length, 0);
      assert.equal(s.webdavUser, 'device-user');
      assert.equal(s.webdavPassword, 'private-device');
      assert.notEqual(await review.apply('copy', [1]), '');
      assert.ok(!r.disk.has(file + '.restore.tmp'));
      const saved = JSON.parse(r.disk.get(file));
      assert.equal(saved.currentProfileId, previous.id);
      assert.equal(saved.profiles[1].id, copy.id);
      const again = await s.previewBackupAsync(JSON.stringify(source));
      assert.equal(await again.apply('copy', [1]), '');
      assert.equal(s.profiles[2].label, 'Home（副本 2）');
      assert.notEqual(copy.id, s.profiles[2].id);
      s.selectProfile(copy.id);
      assert.equal(s.proxyGroups[0].selectedName, 'End');
      assert.equal(s.getProxyChainDraft().nodeNames[0], 'Beta');
      assert.equal(s.testRuleMatch('one.test').rule.targetProxy, 'Pick');
    } finally { r.dispose(); }
  });

  test('Restore plan: old or malformed input, invalid selections and stale previews leave state untouched', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const state = remote(await seed(r));
      const original = r.disk.get(file);
      const encoded = JSON.stringify(state);
      for (const mutate of [
        data => data.version = 99,
        data => data.profiles.push(data.profiles[0]),
        data => data.profiles[0] = null,
        data => data.profiles[0].yamlContent = {},
        data => data.profiles[1].localProxyNames.append = 'bad',
        data => data.networkSettings.nameservers = true,
        data => data.chains[0].nodeNames = 5,
        data => data.selections[0].profileId = 'missing',
        data => data.overrideRules[0].profileId = 'unknown',
        data => data.overrideRules.push(null),
        data => data.tunSettings.mtu = 12,
        data => data.dashboardWidgets = [null]
      ]) {
        const changed = JSON.parse(encoded);
        mutate(changed);
        const review = await s.previewBackupAsync(JSON.stringify(changed));
        assert.ok(review.error, mutate.toString());
        assert.notEqual(await review.apply('replace', []), '');
        assert.equal(r.disk.get(file), original);
      }
      for (const invalid of ['null', '[]', '{"version":1}', '', 'broken']) {
        assert.ok((await s.previewBackupAsync(invalid)).error);
      }
      for (const choices of [[], [1, 1], [-1], [3], [1.5], ['1']]) {
        const review = await s.previewBackupAsync(encoded);
        assert.ok(await review.apply('copy', choices));
      }
      const review = await s.previewBackupAsync(encoded);
      s.themeMode = 'auto';
      assert.match(await review.apply('replace', []), /变更/);
      assert.equal(s.themeMode, 'auto');
      assert.equal(r.disk.get(file), original);
      assert.equal(s.profiles.length, 1);
      assert.deepEqual(JSON.parse(JSON.stringify(s.chains)), JSON.parse(original).chains);
    } finally { r.dispose(); }
  });

  test('Restore plan: preview downloads a single WebDAV snapshot and full restore retains only this device account', async () => {
    let downloads = 0, body = '';
    const r = runtime({ vpnHooks: { rcpHandler: async req => {
      if (req.method === 'GET') { downloads++; return { statusCode: 200, body }; }
      return { statusCode: 200, body: '' };
    } } });
    try {
      const s = r.store;
      const source = remote(await seed(r));
      body = await r.BackupSyncService.encodeBackup(JSON.stringify(source), 'example-only', '2.0.1');
      const review = await s.previewBackupFromWebdavAsync('demo.yybackup', 'example-only');
      assert.equal(review.error, '');
      assert.equal(review.report.encrypted, true);
      assert.equal(review.report.appVersion, '2.0.1');
      assert.ok(review.report.exported > 0);
      assert.equal(downloads, 1);
      body = '';
      assert.equal(await review.apply('replace', []), '');
      assert.equal(downloads, 1);
      assert.equal(s.currentProfileId, 'remote');
      assert.equal(s.profiles.length, 3);
      assert.ok(s.profiles[1].autoUpdate);
      assert.equal(s.overrideRules.length, 2);
      assert.equal(s.themeMode, 'dark');
      assert.equal(s.proxyGroups[0].selectedName, 'End');
      assert.equal(s.webdavUser, 'device-user');
      assert.equal(s.webdavPassword, 'private-device');
      assert.equal(JSON.parse(r.disk.get(file)).webdavUser, 'device-user');
      assert.doesNotMatch(r.disk.get(file), /private-device|do-not-copy/);
      assert.doesNotMatch(JSON.stringify(s.coreLogs), /PRIVATE|private-device/);
    } finally { r.dispose(); }
  });

  test('Restore plan: active VPN staging rolls back after refused reload, failed commit or concurrent edit', async () => {
    const hooks = {};
    const r = runtime({ loaded: true, vpnHooks: hooks });
    try {
      const s = r.store;
      const source = remote(await seed(r));
      const raw = JSON.stringify(source);
      const original = r.disk.get(file);
      const originalProfile = s.getCurrentProfile();
      const received = [];
      s.isRunning = true;
      s.managedRuntime = true;
      s.vpnManager.getRuntimeStatus = () => ({ sessionId: 's1' });
      s.vpnManager.isSessionHealthy = async () => true;
      let action = 'fail';
      s.vpnManager.reloadRuntimeConfig = async (payload, selections) => {
        received.push({ payload, selections });
        if (action === 'fail') throw new Error('PRIVATE_ERROR');
        if (action === 'edit') s.themeMode = 'auto';
      };
      assert.match(await s.restoreBackupContentAsync(raw), /内核/);
      assert.equal(s.getCurrentProfile(), originalProfile);
      assert.equal(s.themeMode, 'light');
      assert.equal(r.disk.get(file), original);
      assert.equal(r.disk.has(file + '.restore.tmp'), false);
      assert.ok(received[0].payload.includes('Beta'));
      assert.equal(received[0].selections.Pick, 'End');
      const calls = received.length;
      hooks.shortWrite = path => path.endsWith('.restore.tmp') ? 0 : undefined;
      assert.match(await s.restoreBackupContentAsync(raw), /可用空间/);
      assert.equal(received.length, calls);
      assert.equal(r.disk.get(file), original);
      hooks.shortWrite = undefined;
      action = 'ok';
      hooks.onRename = from => { if (from.endsWith('.restore.tmp')) throw new Error('Rename failed'); };
      assert.match(await s.restoreBackupContentAsync(raw), /原文件/);
      assert.equal(received.length, calls + 2);
      assert.ok(received.at(-1).payload.includes('Alpha'));
      assert.equal(s.getCurrentProfile(), originalProfile);
      assert.equal(r.disk.get(file), original);
      hooks.onRename = undefined;
      action = 'edit';
      assert.match(await s.restoreBackupContentAsync(raw), /变更/);
      assert.equal(s.themeMode, 'auto');
      assert.ok(received.at(-1).payload.includes('Alpha'));
      assert.equal(s.getCurrentProfile(), originalProfile);
      action = 'ok';
      assert.equal(await s.restoreBackupContentAsync(raw), '');
      assert.equal(s.currentProfileId, 'remote');
      assert.equal(s.themeMode, 'dark');
      assert.equal(s.isRunning, true);
      assert.equal(r.disk.has(file + '.restore.tmp'), false);
    } finally { r.dispose(); }
  });

  test('Restore plan: restart cleans orphaned state without opening or truncating a live restore', async () => {
    const r = runtime();
    try {
      const repo = r.store.repository;
      await seed(r);
      const committed = r.disk.get(file);
      const temp = file + '.restore.tmp';
      r.disk.set(temp, '{"profiles":[{"yamlContent":"PRIVATE_INCOMPLETE');
      r.disk.set(file + '.manual', 'unrelated');
      assert.equal(repo.initialize('/sandbox', 'test.app'), committed);
      assert.equal(r.disk.has(temp), false);
      assert.equal(r.disk.get(file + '.manual'), 'unrelated');
      const staged = repo.stageRestore('pending');
      assert.throws(() => repo.stageRestore('other'));
      assert.equal(repo.initialize('/sandbox', 'test.app'), committed);
      assert.equal(r.disk.get(temp), 'pending');
      staged.discard();
      assert.throws(() => staged.commit());
      repo.stageRestore('replacement').commit();
      staged.discard();
      assert.equal(r.disk.get(file), 'replacement');
      assert.equal(r.disk.has(temp), false);
    } finally { r.dispose(); }
  });

  test('Restore plan: selecting a valid profile alone skips unrelated invalid YAML and activates it on an empty device', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const state = remote(await seed(r));
      state.profiles[2].yamlContent = 'not valid YAML for this app';
      const backup = JSON.stringify(state);
      s.deleteProfile(s.currentProfileId);
      const full = await s.previewBackupAsync(backup);
      assert.equal(full.report.current, 0);
      assert.match(await full.apply('replace', []), /解析/);
      assert.equal(s.profiles.length, 0);
      const copy = await s.previewBackupAsync(backup);
      assert.equal(await copy.apply('copy', [1]), '');
      assert.equal(s.profiles.length, 1);
      assert.equal(s.profiles[0].id, s.currentProfileId);
      assert.equal(s.proxyGroups[0].selectedName, 'End');
      assert.equal(s.mixedPort, 7891);
      assert.equal(s.themeMode, 'light');
    } finally { r.dispose(); }
  });

  test('Restore plan: document reads handle split characters, truncation, invalid encoding and oversize files', async () => {
    let offset = 0, closed = 0;
    let data = Buffer.from('{"note":"测试🍊"}');
    const hooks = {
      backupStat: () => ({ size: data.length }),
      backupRead: (_, target, options) => {
        const bytes = data.subarray(offset, offset + Math.min(options.length, 2));
        new Uint8Array(target).set(bytes);
        offset += bytes.length;
        return bytes.length;
      },
      onFileClosed: () => { closed++; }
    };
    const r = runtime({ vpnHooks: hooks });
    try {
      assert.equal(await r.readBackupFile('/local', true), data.toString());
      offset = 0;
      data = Buffer.from([0x66, 0x80, 0x32]);
      await assert.rejects(r.readBackupFile('/local', true), /UTF-8/);
      hooks.backupStat = () => ({ size: 33 * 1024 * 1024 });
      await assert.rejects(r.readBackupFile('/local', false), /32 MB/);
      hooks.backupStat = () => ({ size: 11 });
      await assert.rejects(r.readBackupFile('/local', true), /entire/);
      assert.equal(closed, 4);
    } finally { r.dispose(); }
  });

  test('Restore plan: WebDAV history exposes every file with literal filtering, extension tabs and page clamping', () => {
    const r = runtime();
    try {
      const names = Array.from({ length: 33 }, (_, i) =>
        'backup[' + (32 - i) + '].' + (i % 3 ? 'YYBACKUP' : 'json'));
      const all = [];
      for (let page = 1; page <= 4; page++) {
        const result = r.backupPage(names, '', 'all', page);
        assert.equal(result.total, 33);
        assert.equal(result.pages, 4);
        assert.equal(result.page, page);
        assert.ok(result.names.length <= 10);
        all.push(...result.names);
      }
      assert.deepEqual(all, names);
      const clamped = r.backupPage(names, ' BaCkUp[ ', 'json', 4);
      assert.deepEqual([clamped.total, clamped.page, clamped.pages, clamped.names.length], [11, 2, 2, 1]);
      assert.equal(r.backupPage(names, '', 'yybackup', -4).total, 22);
      assert.equal(r.backupPage(names, 'missing', 'all', 1).page, 0);
      assert.equal(r.backupPage(names, 'missing', 'all', 1).names.length, 0);
    } finally { r.dispose(); }
  });
};
