const assert = require('node:assert/strict');

module.exports = (test, runtime) => {
  const initial = [
    'mixed-port: 7890',
    'proxies:',
    '  - {name: Alpha, type: http, server: old.example, port: 8070}',
    '  - {name: Beta, type: http, server: vault.example, port: 8090, username: guest, password: OLD_VALUE}',
    '  - {name: Unchanged, type: http, server: third.example, port: 8080}',
    'proxy-groups:',
    '  - name: Manual',
    '    type: select',
    '    proxies: [Alpha, Beta, Unchanged]',
    'rules:',
    '  - IP-CIDR,192.0.2.0/24,Manual,no-resolve',
    '  - MATCH,DIRECT', ''
  ].join('\n');
  const incoming = initial.replaceAll('Alpha', 'New node').replace('OLD_VALUE', 'CHANGED_VALUE')
    .replace('old.example', 'new.example').replace('MATCH,DIRECT', 'DOMAIN,new.test,Manual\n  - MATCH,DIRECT');
  const load = async r => {
    r.httpState.response.result = initial;
    assert.equal(await r.store.addNewProfile('Review', 'https://sub.example/config?token=PRIVATE_TOKEN', 'url', ''), '');
    r.httpState.response.result = incoming;
    r.httpState.response.header = { 'Subscription-Userinfo': 'upload=100; download=1100; total=8000; expire=1893500000' };
    return r.store.getCurrentProfile();
  };
  const enableManaged = r => {
    r.store.isRunning = r.store.vpnEnabled = true;
    r.store.vpnManager.isSessionHealthy = async () => true;
    r.store.refreshOutboundIp = () => {};
  };

  test('Update guard: missing override groups block preview and one-tap updates without blocking unrelated rules', async () => {
    const r = runtime();
    try {
      const p = await load(r);
      const s = r.store;
      const before = JSON.stringify(p);
      const rule = { id: 'rule', ruleType: 'DOMAIN', payload: 'keep.test', enabled: true,
        targetGroup: 'Manual', noResolve: false };
      s.overrideRules = [rule, { ...rule, id: 'other', profileId: p.id }];
      r.httpState.response.result = incoming.replaceAll('Manual', 'Changed');
      const blocked = await s.previewSubscriptionAsync(p.id);
      assert.deepEqual(Array.from(blocked.report.missingTargets), ['Manual']);
      assert.match(await blocked.apply(), /覆写|override/i);
      assert.match(await s.syncProfileById(p.id), /覆写|override/i);
      assert.equal(JSON.stringify(p), before);
      s.overrideRules = [{ ...rule, enabled: false }, { ...rule, profileId: 'other-profile' },
        { ...rule, targetGroup: 'DIRECT' }];
      const ready = await s.previewSubscriptionAsync(p.id);
      assert.equal(ready.report.missingTargets.length, 0);
      s.overrideRules.push(rule);
      assert.match(await ready.apply(), /变更|changed/i);
      assert.equal(JSON.stringify(p), before);
      s.overrideRules.pop();
      assert.equal(await s.syncProfileById(p.id), '');
      assert.match(p.yamlContent, /Changed/);
    } finally { r.dispose(); }
  });

  test('Update guard: a synthetic display group cannot replace an actual outbound required by an active rule', async () => {
    const r = runtime();
    try {
      r.httpState.response.result = initial.replaceAll('Manual', 'Proxy');
      const s = r.store;
      assert.equal(await s.addNewProfile('Test', 'https://demo.test/sub', 'url', ''), '');
      const p = s.getCurrentProfile();
      s.overrideRules = [{ id: 'r', ruleType: 'DOMAIN', payload: 'example.test', enabled: true,
        targetGroup: 'Proxy', noResolve: false, profileId: p.id }];
      r.httpState.response.result = initial.split('proxy-groups:')[0] + 'rules:\n  - MATCH,DIRECT\n';
      const review = await s.previewSubscriptionAsync(p.id);
      assert.deepEqual(Array.from(review.report.missingTargets), ['Proxy']);
      assert.ok(await review.apply());
      r.httpState.response.result = initial.replaceAll('Alpha', 'Proxy');
      assert.equal(await s.syncProfileById(p.id), '', 'a real node with the same name is a valid outbound');
    } finally { r.dispose(); }
  });

  test('Update guard: automatic and manual updates keep the live profile on rejected reloads and avoid leaks', async () => {
    const r = runtime({ loaded: true });
    try {
      const p = await load(r);
      const s = r.store;
      p.lastUpdatedTimestamp = Date.now() - 25 * 3600000;
      const before = JSON.stringify(p);
      enableManaged(r);
      let reloads = 0;
      s.vpnManager.reloadRuntimeConfig = async () => { reloads++; throw Error('REJECT_PRIVATE_RESPONSE'); };
      const error = await s.syncProfileById(p.id);
      assert.ok(error);
      assert.doesNotMatch(error, /REJECT_PRIVATE_RESPONSE/);
      assert.equal(await s.checkAndRunAutoUpdateProfilesAsync(), 0);
      assert.equal(JSON.stringify(p), before);
      assert.equal(reloads, 2);
      assert.equal(s.isRunning, true);
      assert.equal(s.proxyGroups[0].selectedName, 'Alpha');
      r.httpState.response.result = initial;
      assert.equal(await s.syncProfileById(p.id), '');
      assert.equal(reloads, 2, 'quota-only refresh leaves live connections alone');
      assert.equal(p.totalBytes, 8000);
      assert.equal(s.isRunning, true);
      assert.equal(r.vpnState.tunDestroyed, 0);
    } finally { r.dispose(); }
  });

  test('Update guard: one-tap update waits for the live config and checks the active chain before commit', async () => {
    const r = runtime({ loaded: true });
    try {
      const p = await load(r);
      const s = r.store;
      enableManaged(r);
      let done, started;
      const wait = new Promise(resolve => { done = resolve; });
      const ready = new Promise(resolve => { started = resolve; });
      let calls = 0;
      s.vpnManager.reloadRuntimeConfig = async () => { calls++; started(); await wait; };
      s.chainConnected = true;
      s.connectedChainNames = ['Alpha', 'Beta'];
      s.connectedChainGroup = 'Manual';
      assert.match(await s.syncProfileById(p.id), /chain|代理链/i);
      assert.equal(calls, 0);
      s.chainConnected = false;
      const update = s.syncProfileById(p.id);
      await ready;
      assert.equal(p.isUpdating, true);
      assert.equal(p.yamlContent, initial);
      done();
      assert.equal(await update, '');
      assert.equal(p.isUpdating, false);
      assert.equal(p.yamlContent, incoming);
      assert.equal(s.proxyGroups[0].selectedName, 'New node');
      assert.equal(calls, 1);
    } finally { r.dispose(); }
  });

  test('Profiles: rename and reorder retain selections, pending previews, active id and backup order', async () => {
    const r = runtime();
    try {
      const p = await load(r);
      const s = r.store;
      assert.equal(await s.addNewProfile('Other', '', 'file', initial), '');
      const current = s.getCurrentProfile();
      const candidate = await s.previewSubscriptionAsync(p.id);
      s.selectProxyInGroup(s.proxyGroups[0].id, 'Beta');
      const before = JSON.stringify(s.profiles);
      for (const [id, label, index] of [
        ['gone', 'name', 0], [p.id, '  ', 0], [p.id, 'a\nb', 0], [p.id, 'Z'.repeat(81), 0],
        [p.id, 'new', -1], [p.id, 'new', 2], [p.id, 'new', 0.5]
      ]) {
        assert.notEqual(s.updateProfileDetails(id, label, index), '');
        assert.equal(JSON.stringify(s.profiles), before);
      }
      const calls = r.calls.length, requests = r.httpState.requests.length;
      assert.equal(s.updateProfileDetails(p.id, '  Renamed  ', 1), '');
      assert.equal(s.updateProfileDetails(current.id, 'Local', 0), '');
      assert.equal(s.profiles[1], p);
      assert.equal(s.getCurrentProfile(), current);
      assert.equal(s.proxyGroups[0].selectedName, 'Beta');
      assert.equal(r.calls.length, calls);
      assert.equal(r.httpState.requests.length, requests);
      assert.equal(await candidate.apply(), '');
      assert.equal(p.label, 'Renamed');
      assert.equal(p.yamlContent, incoming);
      const backup = await s.exportBackupContentAsync();
      assert.equal(s.updateProfileDetails(current.id, 'Different', 1), '');
      assert.equal(await s.restoreBackupContentAsync(backup), '');
      assert.equal(s.currentProfileId, current.id);
      assert.deepEqual(Array.from(s.profiles, entry => entry.label), ['Local', 'Renamed']);
    } finally { r.dispose(); }
  });

  test('Profiles: local edits preserve sync schedule and labels distinguish expiring or expired subscriptions', async () => {
    const r = runtime();
    try {
      const p = await load(r);
      const now = Date.now(), fmt = r.ProfileSummary;
      p.lastUpdatedTimestamp = now - 12 * 3600000;
      const due = fmt.nextSync(p);
      assert.equal(due, now + 12 * 3600000);
      p.expireTimestamp = Math.floor(now / 1000);
      assert.equal(fmt.subtitle(p, true, now), '12h ago · Expired');
      assert.equal(fmt.expired(p, now), true);
      p.expireTimestamp += 3600;
      assert.match(fmt.subtitle(p, false, now + 2000), /不足 1 小时/);
      p.expireTimestamp += 3700;
      assert.match(fmt.subtitle(p, true, now), /2h left/);
      assert.equal(r.store.saveProfileYaml(p.id, initial.replace('8070', '9080')).valid, true);
      assert.equal(fmt.nextSync(p), due);
      assert.match(fmt.subtitle(p, true, now), /edited/);
      assert.equal(fmt.dateTime(0), '—');
      assert.equal(fmt.dateTime(Infinity), '—');
      assert.equal(fmt.dateTime(new Date(2026, 0, 5, 9, 6).getTime()), '2026-01-05 09:06');
      assert.equal(await r.store.syncProfileById(p.id), '');
      assert.equal(p.lastEditedTimestamp, undefined);
      assert.ok(fmt.nextSync(p) > due);
      p.autoUpdate = false;
      assert.equal(fmt.nextSync(p), 0);
    } finally { r.dispose(); }
  });

  test('Review: compares credentials and group membership privately, applies the exact download once', async () => {
    const r = runtime();
    try {
      const p = await load(r);
      const s = r.store;
      s.selectProxyInGroup(s.proxyGroups[0].id, 'Beta');
      s.favoriteNodeNames = ['Alpha'];
      const before = JSON.stringify(p);
      const count = r.httpState.requests.length;
      const review = await s.previewSubscriptionAsync(p.id);
      assert.equal(JSON.stringify(p), before, 'opening or leaving the preview cannot edit the profile');
      assert.equal(r.httpState.requests.length, count + 1);
      const { report } = review;
      assert.equal(report.previous.nodes, 3);
      assert.equal(report.next.nodes, 3);
      assert.equal(report.next.usedBytes, 1200);
      assert.equal(report.next.totalBytes, 8000);
      assert.equal(report.next.expires, 1893500000);
      assert.equal(report.changedRules, true);
      assert.equal(report.next.rules, 3);
      assert.equal(report.partial, false);
      assert.equal(report.affectedSelections, 1);
      assert.deepEqual([report.added, report.removed, report.edited], [1, 1, 2]);
      const changes = Object.fromEntries(report.changes.map(c => [c.name, c]));
      assert.equal(changes.Alpha.favorite, true);
      assert.equal(changes.Alpha.kind, 'remove');
      assert.equal(changes.Beta.wasSelected, true);
      assert.equal(changes.Beta.kind, 'edit', 'password-only change');
      assert.equal(changes.Manual.entity, 'group');
      assert.equal(changes['New node'].kind, 'add');
      assert.doesNotMatch(JSON.stringify(review), /PRIVATE_TOKEN|OLD_VALUE|CHANGED_VALUE|\.example|password|guest/);
      r.httpState.response.result = 'completely different';
      assert.equal(await review.apply(), '');
      assert.equal(p.yamlContent, incoming);
      assert.equal(p.usedDownloadBytes, 1100);
      assert.equal(p.expireTimestamp, 1893500000);
      assert.equal(s.proxyGroups[0].selectedName, 'Beta');
      assert.notEqual(await review.apply(), '');
      assert.equal(r.httpState.requests.length, count + 1);
      assert.equal(p.isUpdating, false);
    } finally { r.dispose(); }
  });

  test('Review: merges pinned nodes on both ends and keeps local definitions on collisions', async () => {
    const r = runtime();
    try {
      const p = await load(r);
      const s = r.store;
      assert.equal(s.importUriTextToProfile(p.id, 'prepend', 'http://pre.local:80#First'), '');
      assert.equal(s.importUriTextToProfile(p.id, 'append', 'socks5://u:pw@post.local:1080#Last'), '');
      r.httpState.response.result = incoming.replace('proxy-groups:',
        '  - {name: Last, type: http, server: collision.invalid, port: 80}\nproxy-groups:');
      const review = await s.previewSubscriptionAsync(p.id);
      assert.equal(review.report.keptLocal, 2);
      assert.equal(review.report.next.nodes, 5);
      assert.equal(review.report.changes.some(c => ['First', 'Last'].includes(c.name)), false);
      assert.equal(await review.apply(), '');
      assert.deepEqual(Array.from(s.getImportedProfileNodes(), n => n.name),
        ['First', 'New node', 'Beta', 'Unchanged', 'Last']);
      assert.equal(s.getNodeByName('Last').server, 'post.local');
      assert.doesNotMatch(p.yamlContent, /collision\.invalid/);
    } finally { r.dispose(); }
  });

  test('Review: blocks stale confirmations after local edits, policy change, refresh and deletion', async () => {
    const r = runtime();
    try {
      const p = await load(r);
      const s = r.store;
      const a = await s.previewSubscriptionAsync(p.id);
      assert.equal(s.saveProfileYaml(p.id, initial.replace('old.example', 'edited.example')).valid, true);
      assert.notEqual(await a.apply(), '');
      assert.match(p.yamlContent, /edited.example/);
      const b = await s.previewSubscriptionAsync(p.id);
      p.updateChannel = 'direct';
      assert.notEqual(await b.apply(), '');
      const c = await s.previewSubscriptionAsync(p.id);
      r.httpState.response.result = initial;
      assert.equal(await s.syncProfileById(p.id), '');
      assert.notEqual(await c.apply(), '');
      assert.equal(p.yamlContent, initial);
      const d = await s.previewSubscriptionAsync(p.id);
      s.deleteProfile(p.id);
      assert.notEqual(await d.apply(), '');
      await assert.rejects(s.previewSubscriptionAsync(p.id));
      assert.equal(s.profiles.some(item => item.id === p.id), false);
    } finally { r.dispose(); }
  });

  test('Review: late downloads, non-configuration responses and channel failures leave the profile untouched', async () => {
    const r = runtime();
    try {
      const p = await load(r);
      const s = r.store;
      const inflight = s.previewSubscriptionAsync(p.id);
      assert.equal(s.importUriTextToProfile(p.id, 'prepend', 'http://pre.local:80#During'), '');
      await assert.rejects(inflight);
      const before = JSON.stringify(p);
      r.httpState.response.result = '<html>PRIVATE_TOKEN</html>';
      await assert.rejects(s.previewSubscriptionAsync(p.id), err => !/PRIVATE_TOKEN|https:/.test(err.message));
      r.httpState.throws = true;
      await assert.rejects(s.previewSubscriptionAsync(p.id), err => !/PRIVATE_TOKEN|https:/.test(err.message));
      assert.equal(JSON.stringify(p), before);
      assert.equal(p.isUpdating, false);
    } finally { r.dispose(); }
  });

  test('Review: controller rejection and missing chain nodes cannot silently replace a live profile', async () => {
    const r = runtime({ loaded: true });
    try {
      const p = await load(r);
      const s = r.store;
      enableManaged(r);
      const before = JSON.stringify(p);
      let calls = 0;
      s.vpnManager.reloadRuntimeConfig = async () => { calls++; throw Error('PRIVATE_TOKEN'); };
      const first = await s.previewSubscriptionAsync(p.id);
      const error = await first.apply();
      assert.ok(error);
      assert.doesNotMatch(error, /PRIVATE_TOKEN/);
      assert.equal(calls, 1);
      assert.equal(JSON.stringify(p), before);
      s.chainConnected = true;
      s.connectedChainNames = ['Alpha', 'Beta'];
      const second = await s.previewSubscriptionAsync(p.id);
      assert.match(await second.apply(), /chain|代理链/i);
      assert.equal(calls, 1);
      assert.equal(s.chainConnected, true);
      assert.equal(JSON.stringify(p), before);
      assert.equal(s.isRunning, true);
      assert.equal(r.vpnState.nativeStopCalls, 0);
      assert.equal(r.vpnState.tunDestroyed, 0);
    } finally { r.dispose(); }
  });

  test('Review: waits for live acceptance, drops removed selections, and prevents double application', async () => {
    const r = runtime({ loaded: true });
    try {
      const p = await load(r);
      const s = r.store;
      s.selectProxyInGroup(s.proxyGroups[0].id, 'Alpha');
      enableManaged(r);
      let complete, invoked;
      const started = new Promise(resolve => { invoked = resolve; });
      const proceed = new Promise(resolve => { complete = resolve; });
      let calls = 0;
      s.vpnManager.reloadRuntimeConfig = async (yaml, selected) => {
        calls++;
        invoked({ yaml, selected });
        await proceed;
      };
      const review = await s.previewSubscriptionAsync(p.id);
      const first = review.apply();
      const { yaml, selected } = await started;
      assert.equal(p.isUpdating, true);
      assert.equal(p.yamlContent, initial);
      assert.match(yaml, /new.example/);
      assert.equal(selected.Manual, 'New node');
      assert.notEqual(selected.GLOBAL, 'Alpha');
      assert.notEqual(await review.apply(), '');
      complete();
      assert.equal(await first, '');
      assert.equal(calls, 1);
      assert.equal(p.isUpdating, false);
      assert.equal(p.yamlContent, incoming);
      assert.equal(s.proxyGroups[0].selectedName, 'New node');
    } finally { r.dispose(); }
  });

  test('Review: quota-only refresh on inactive profile keeps the current runtime and primary selection', async () => {
    const r = runtime();
    try {
      const p = await load(r);
      const s = r.store;
      assert.equal(await s.addNewProfile('Local', '', 'file', initial.replaceAll('Alpha', 'Local')), '');
      const active = s.getCurrentProfile();
      await assert.rejects(s.previewSubscriptionAsync(active.id));
      enableManaged(r);
      r.httpState.response.result = initial;
      let calls = 0;
      s.vpnManager.reloadRuntimeConfig = async () => { calls++; };
      const review = await s.previewSubscriptionAsync(p.id);
      assert.equal(review.report.contentChanged, false);
      assert.equal(review.report.changes.length, 0);
      assert.equal(await review.apply(), '');
      assert.equal(calls, 0);
      assert.equal(s.currentProfileId, active.id);
      assert.equal(s.proxyGroups[0].selectedName, 'Local');
      assert.equal(p.totalBytes, 8000);
    } finally { r.dispose(); }
  });

  test('Review: group probe settings and rule options count even without membership or rule count changes', async () => {
    const r = runtime();
    try {
      const p = await load(r);
      r.httpState.response.result = initial.replace('type: select', 'type: select\n    interval: 300')
        .replace('Manual,no-resolve', 'Manual');
      const { report } = await r.store.previewSubscriptionAsync(p.id);
      assert.equal(report.changedRules, true);
      assert.equal(report.next.rules, report.previous.rules);
      assert.deepEqual(Array.from(report.changes, c => [c.entity, c.name, c.kind]), [['group', 'Manual', 'edit']]);
      const rules = r.RuleMatcher.parseYamlRules(initial);
      assert.equal(r.RuleMatcher.visible(rules, 'no-resolve', 'all', false).length, 1);
      r.httpState.response.result = initial.replace('OLD_VALUE}', 'OLD_VALUE}  # updated comment');
      const commentOnly = await r.store.previewSubscriptionAsync(p.id);
      assert.equal(commentOnly.report.changes.length, 0);
    } finally { r.dispose(); }
  });

  test('Review: metadata-only confirmation leaves current connections, delays and the VPN intact', async () => {
    const r = runtime();
    try {
      const p = await load(r);
      const s = r.store;
      enableManaged(r);
      r.httpState.response.result = initial;
      let calls = 0;
      s.vpnManager.reloadRuntimeConfig = async () => { calls++; };
      s.getNodeByName('Alpha').delayMs = 123;
      s.liveConnections = [{ id: 'still-open' }];
      const review = await s.previewSubscriptionAsync(p.id);
      assert.equal(await review.apply(), '');
      assert.equal(calls, 0);
      assert.equal(s.getNodeByName('Alpha').delayMs, 123);
      assert.equal(s.liveConnections[0].id, 'still-open');
      assert.equal(p.totalBytes, 8000);
    } finally { r.dispose(); }
  });

  test('Review: compatible live chain retains its group and exit, removed group is blocked', async () => {
    const r = runtime({ loaded: true });
    try {
      const p = await load(r);
      const s = r.store;
      s.selectProxyInGroup(s.proxyGroups[0].id, 'Beta');
      enableManaged(r);
      s.chainConnected = true;
      s.connectedChainGroup = 'Manual';
      s.connectedChainNames = ['Unchanged', 'Beta'];
      const calls = [];
      s.vpnManager.reloadRuntimeConfig = async (...args) => { calls.push(args); };
      const review = await s.previewSubscriptionAsync(p.id);
      assert.equal(await review.apply(), '');
      assert.equal(calls.length, 1);
      assert.match(calls[0][0], /dialer-proxy/);
      assert.equal(calls[0][1].Manual, 'Beta');
      assert.deepEqual(calls[0].slice(3, 5), ['Manual', 'Beta']);
      assert.equal(s.chainConnected, true);
      r.httpState.response.result = incoming.replaceAll('Manual', 'Other');
      const invalid = await s.previewSubscriptionAsync(p.id);
      assert.notEqual(await invalid.apply(), '');
      assert.equal(calls.length, 1);
      assert.equal(p.yamlContent, incoming);
    } finally { r.dispose(); }
  });
};
