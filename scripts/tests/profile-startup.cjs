const assert = require('node:assert/strict');

module.exports = (test, runtime) => {
  const filename = '/sandbox/yueying-state.json';
  const yaml = [
    'mixed-port: 8170', 'proxies:',
    '  - name: Wind', '    type: http', '    server: 127.0.0.1', '    port: 8100',
    '  - {name: Rain, type: http, server: 127.0.0.1, port: 8101}',
    'proxy-groups:', '  - {name: Main, type: select, proxies: [Wind, Rain, DIRECT]}',
    'rules:', '  - MATCH,Main', ''
  ].join('\n');
  const broken = yaml.replace('  - {name: Rain', '    - {name: Rain');
  const large = yaml + '# ' + 'q'.repeat(32768) + '\n';
  function seed(r, texts = [large], selected = 0) {
    const s = r.store;
    s.profiles = texts.map((text, index) => ({
      id: 'p_' + index, label: 'Private label ' + index, sourceType: 'url',
      url: 'https://example.invalid/TEST_ONLY', yamlContent: text, lastUpdatedText: '',
      usedUploadBytes: 0, usedDownloadBytes: 0, totalBytes: 0, expireTimestamp: 0,
      lastUpdatedTimestamp: 1234, autoUpdate: false, autoUpdateIntervalMinutes: 60,
      isUpdating: true, groupsCount: 1, proxiesCount: 2, rulesCount: 1
    }));
    s.currentProfileId = s.profiles[selected].id;
    s.chains = [];
    s.selections = [{ profileId: s.currentProfileId, groupName: 'Main', nodeName: 'Rain' }];
    s.localeLang = 'en_US';
    s.themeMode = 'dark';
    s.outboundMode = 'rule';
    s.favoriteNodeNames = ['Rain'];
    s.webdavRemoteDir = 'Remote Folder';
    s.testUrl = 'https://example.invalid/probe';
    s.ipv6Enabled = true;
    s.hideTimeoutProxies = true;
    s.tunMtu = 1400;
    s.persistState();
    return new r.AppStateStore();
  }
  function blocked() {
    let finish;
    const ready = new Promise(resolve => { finish = resolve; });
    const scans = [];
    const r = runtime({ taskHook: (name, args) => {
      if (name !== 'scanSavedProfiles') return;
      scans.push(args);
      return ready;
    } });
    return { r, scans, finish };
  }

  test('Startup: wait for saved profiles before auto updates, widget snapshots and toggles', async () => {
    const { r, scans, finish } = blocked();
    try {
      const s = seed(r);
      const events = [];
      s.continueStartup = () => events.push('loaded:' + s.getActiveSelectedProxyNode()?.name);
      s.initialize('/sandbox', true);
      assert.equal(s.themeMode, 'dark');
      assert.equal(s.localeLang, 'en_US');
      assert.equal(s.profiles[0].isUpdating, false);
      assert.equal(s.getActiveSelectedProxyNode(), null);
      assert.equal(s.getProxyChainDraft().targetGroup, '');
      assert.equal(s.chains.length, 0, 'rendering a pending dashboard must not cache an empty group');
      s.syncWidgetSnapshot(true);
      assert.equal(scans.length, 1);
      assert.equal(scans[0][1], 0);
      assert.ok(!JSON.stringify(scans).match(/Private label|TEST_ONLY|Remote Folder|probe/));
      s.profiles[0].autoUpdate = true;
      s.syncProfileById = async () => { events.push('sync:' + s.proxyGroups[0]?.name); return ''; };
      s.isVpnTransitioning = true;
      const results = [
        s.awaitStartupReadyAsync(0).then(() => events.push('ready')),
        s.checkAndRunAutoUpdateProfilesAsync().then(n => events.push('updates:' + n)),
        s.toggleRunningAsync().then(() => events.push('toggle'))
      ];
      await new Promise(resolve => setImmediate(resolve));
      assert.deepEqual(events, []);
      finish();
      await Promise.all(results);
      assert.equal(events.shift(), 'loaded:Rain');
      assert.deepEqual(events.sort(), ['ready', 'sync:Main', 'toggle', 'updates:1']);
      assert.equal(s.mixedPort, 8170);
      assert.equal(s.getProxyChainDraft().targetGroup, 'Main');
      assert.equal(r.WidgetStateBridge.readSnapshot('/sandbox').nodeName, 'Rain');
    } finally { finish(); r.dispose(); }
  });

  test('Startup: a widget mode on cold start preserves all saved settings even on immediate exit', async () => {
    for (const text of [yaml, large]) {
      const { r, scans, finish } = blocked();
      try {
        const s = seed(r, [text]);
        const expected = JSON.parse(r.disk.get(filename));
        expected.outboundMode = 'global';
        expected.networkSettings.mode = 'global';
        expected.profiles[0].isUpdating = false;
        r.WidgetStateBridge.writePendingMode('/sandbox', 'global');
        s.initialize('/sandbox', true);
        assert.equal(scans.length, text === yaml ? 0 : 1);
        assert.equal(s.outboundMode, 'global');
        assert.deepEqual(JSON.parse(r.disk.get(filename)), expected);
        assert.equal(r.WidgetStateBridge.consumePendingMode('/sandbox'), null);
        finish();
        await s.awaitStartupReadyAsync();
        assert.equal(s.getNodeByName('Rain').port, 8101);
        assert.equal(s.tunMtu, 1400);
      } finally { finish(); r.dispose(); }
    }
  });

  test('Startup: cumulative size uses a single worker and repairs both active and inactive profiles', async () => {
    const { r, scans, finish } = blocked();
    try {
      const text = broken + '#' + 'x'.repeat(17000);
      const s = seed(r, [text, text], 1);
      r.store.profiles[0].proxiesCount = 0;
      r.store.persistState();
      s.initialize('/sandbox', true);
      assert.equal(scans.length, 1);
      assert.equal(scans[0][1], 1);
      finish();
      await s.awaitStartupReadyAsync();
      const saved = JSON.parse(r.disk.get(filename));
      for (const profile of saved.profiles) {
        assert.equal(profile.yamlContent, r.uriParser.repairBrokenProxiesIndent(text));
        assert.notEqual(profile.yamlContent, text);
        assert.equal(profile.proxiesCount, 2);
      }
      assert.equal(s.getActiveSelectedProxyNode().name, 'Rain');
      assert.equal(s.currentProfileId, 'p_1');
    } finally { finish(); r.dispose(); }
  });

  test('Startup: ignore worker results after replacement, removal and in-place edits', async () => {
    const { r, finish } = blocked();
    try {
      const s = seed(r, [broken, broken, broken, large]);
      s.initialize('/sandbox', true);
      const chosen = s.profiles[0];
      const removed = s.profiles.splice(1, 1)[0];
      s.profiles[1] = { ...s.profiles[1] };
      chosen.yamlContent = yaml.replaceAll('Rain', 'Sun');
      s.applyParsedProfileToRuntime(r.parser.parseYaml(chosen.yamlContent));
      finish();
      await s.awaitStartupReadyAsync();
      assert.equal(s.getNodeByName('Rain'), null);
      assert.equal(s.getNodeByName('Sun').port, 8101);
      assert.equal(removed.yamlContent, broken);
      assert.equal(s.profiles[1].yamlContent, broken);
    } finally { finish(); r.dispose(); }
  });

  test('Startup: obsolete scans cannot overwrite a second initialization or trigger auto-run twice', async () => {
    const { r, finish } = blocked();
    try {
      const s = seed(r);
      let continuations = 0;
      s.continueStartup = () => continuations++;
      s.initialize('/sandbox', true);
      const first = s.startupTask;
      seed(r, [yaml.replaceAll('Wind', 'Sky')]);
      s.initialize('/sandbox', true);
      assert.equal(s.getNodeByName('Sky').port, 8100, 'small profiles load synchronously');
      finish();
      await first;
      assert.equal(continuations, 1);
      assert.equal(s.getNodeByName('Wind'), null);
    } finally { finish(); r.dispose(); }
  });

  test('Startup: failed worker dispatch uses the same parser without losing settings', async () => {
    let attempts = 0;
    const r = runtime({ taskHook: name => {
      if (name === 'scanSavedProfiles') { attempts++; throw new Error('Worker unavailable'); }
    } });
    try {
      const s = seed(r);
      s.initialize('/sandbox', true);
      await s.awaitStartupReadyAsync();
      assert.equal(attempts, 1);
      assert.equal(s.lastOperationError, '');
      assert.equal(s.getActiveSelectedProxyNode().name, 'Rain');
      assert.equal(s.themeMode, 'dark');
    } finally { r.dispose(); }
  });

  test('Startup: YAML, BOM, CRLF and base64 summaries remain identical after the repair pass', () => {
    const r = runtime();
    try {
      for (const text of [yaml, broken, '\uFEFF' + broken, broken.replaceAll('\n', '\r\n'),
        Buffer.from(broken).toString('base64'), yaml + '  # ignored\n', large]) {
        const healed = r.uriParser.repairBrokenProxiesIndent(text);
        const expected = r.parser.parseYaml(healed);
        assert.deepEqual(r.parser.parseYaml(healed, true), expected);
      }
    } finally { r.dispose(); }
  });

  test('Startup: a late native summary cannot replace a newer edit or a restored copy with the same ID', async () => {
    const r = runtime();
    try {
      for (const replace of [false, true]) {
        const s = seed(r);
        s.initialize('/sandbox');
        const profile = s.getCurrentProfile();
        const before = s.proxyNodes;
        s.parseWithNativeFallback = async () => r.parser.parseYaml(yaml.replaceAll('Wind', 'Wrong'));
        const stale = s.restoreSummaryFromNativeAsync(profile);
        if (replace) s.profiles = [{ ...profile }];
        else profile.yamlContent = yaml;
        await stale;
        assert.equal(s.proxyNodes, before);
        assert.equal(s.getNodeByName('Wrong'), null);
      }
    } finally { r.dispose(); }
  });
};
