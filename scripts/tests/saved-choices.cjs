const assert = require('node:assert/strict');

module.exports = (test, runtime) => {
  const text = [
    'mixed-port: 8123', 'proxies:',
    '  - {name: Rain, type: http, server: qa.invalid, port: 8111, password: SECRET_CREDENTIAL}',
    '  - {name: Dawn, type: http, server: 127.0.0.1, port: 8211}',
    '  - {name: Mist, type: http, server: 127.0.0.1, port: 8311}',
    'proxy-groups:',
    '  - name: North', '    type: select', '    proxies: [Rain, Dawn, DIRECT]',
    '  - {name: South, type: select, proxies: [Rain, Mist]}',
    'rules:', '  - MATCH,North', ''
  ].join('\n');
  const pick = (p, groupName, nodeName) => ({ profileId: p.id, groupName, nodeName });
  const prepare = async (r, content = text) => {
    const s = r.store;
    s.localeLang = 'en_US';
    r.httpState.response.result = content;
    assert.equal(await s.addNewProfile('QA', 'https://sub.invalid/config?token=TEST_TOKEN', 'url', ''), '');
    const p = s.getCurrentProfile();
    s.selections = [
      pick(p, 'Gone', 'Rain'), pick(p, 'North', 'Mist'), pick(p, 'South', 'Absent'), pick(p, 'GLOBAL', 'Dawn')
    ];
    return { s, p };
  };

  test('Saved choices: distinguish missing node, missing group, and no longer a member without changing valid picks', async () => {
    const r = runtime();
    try {
      const { s, p } = await prepare(r);
      const previous = s.selections.slice();
      s.favoriteNodeNames = ['Mist', 'Absent'];
      const group = s.proxyGroups[0];
      const review = await s.reviewSavedChoices(p.id);
      assert.equal(review.report.checked, 4);
      assert.equal(review.report.unknown, 0);
      assert.deepEqual(Array.from(review.report.unavailable, item => item.reason), ['group', 'member', 'node']);
      assert.doesNotMatch(JSON.stringify(review.report), /qa.invalid|SECRET_CREDENTIAL|TEST_TOKEN|https:/);
      assert.equal(s.countSavedChoices(p.id), 4);
      assert.equal(s.selections[0], previous[0]);
      assert.notEqual(review.undo(), '');
      assert.equal(review.forget(), '');
      assert.equal(s.countSavedChoices(p.id), 1);
      assert.equal(s.selections[0], previous[3]);
      assert.equal(s.proxyGroups[0], group);
      assert.deepEqual(s.favoriteNodeNames, ['Mist', 'Absent']);
      assert.notEqual(review.forget(), '');
      assert.equal(review.undo(), '');
      assert.deepEqual(s.selections, previous);
      assert.notEqual(review.undo(), '');
      assert.notEqual(review.forget(), '');
    } finally { r.dispose(); }
  });

  test('Saved choices: no destructive decisions for providers, aliases, duplicate names or incomplete parsing', async () => {
    const r = runtime();
    try {
      const { s, p } = await prepare(r);
      for (const unusual of [
        text + 'proxy-providers:\n  provider:\n    type: file\n    path: local.yaml\n',
        text.replace('    type: select', '    type: select\n    use: [Library]'),
        text.replace('    proxies: [Rain, Dawn, DIRECT]', '    proxies: *my-list'),
        text.replace('name: South', 'name: North'),
        text.replace('name: Rain', 'name: Dawn'),
        'proxies: []', 'bad profile'
      ]) {
        p.yamlContent = unusual;
        const review = await s.reviewSavedChoices(p.id);
        assert.ok(review.report.unknown > 0, unusual);
        assert.equal(review.report.unavailable.length, 0);
        assert.notEqual(review.forget(), '');
        assert.equal(s.selections.length, 4);
      }
    } finally { r.dispose(); }
  });

  test('Saved choices: stale, concurrent, reloaded and masked-name cases can never forget unrelated selections', async () => {
    const r = runtime();
    try {
      const { s, p } = await prepare(r);
      const first = await s.reviewSavedChoices(p.id);
      p.yamlContent += '# another change';
      assert.notEqual(first.forget(), '');
      const secret = 'https://sub.invalid/PRIVATE_TOKEN';
      const other = { id: 'kept' };
      const keep = pick(other, 'North', secret);
      s.selections = [keep, pick(p, 'North', secret), pick(p, 'South', 'Rain'), pick(p, 'GLOBAL', 'DIRECT')];
      const next = await s.reviewSavedChoices(p.id);
      assert.equal(next.report.unavailable.length, 1);
      assert.equal(next.report.unavailable[0].node, '[URL]');
      assert.doesNotMatch(JSON.stringify(next.report), /PRIVATE_TOKEN/);
      next.report.unavailable[0].index = 1;
      p.isUpdating = true;
      assert.notEqual(next.forget(), '');
      p.isUpdating = false;
      assert.equal(next.forget(), '');
      assert.equal(s.selections[0], keep);
      assert.equal(s.selections[1].nodeName, 'Rain');
      assert.equal(s.selections[2].nodeName, 'DIRECT');
      s.rememberProxySelection('North', 'Dawn');
      assert.notEqual(next.undo(), '');
      assert.equal(s.selections.at(-1).nodeName, 'Dawn');
      const stale = await s.reviewSavedChoices(p.id);
      await s.deleteProfile(p.id);
      assert.notEqual(stale.forget(), '');
      assert.equal(await s.reviewSavedChoices(p.id), null);
    } finally { r.dispose(); }
  });

  test('Saved choices: a preview flags group-only loss, the preference survives update and works again on restore', async () => {
    const r = runtime();
    try {
      const { s, p } = await prepare(r);
      s.selections = [pick(p, 'North', 'Dawn'), pick(p, 'South', 'Mist')];
      r.httpState.response.result = text.replace('[Rain, Dawn, DIRECT]', '[Rain, DIRECT]');
      const preview = await s.previewSubscriptionAsync(p.id);
      assert.equal(preview.report.affectedSelections, 0);
      assert.equal(preview.report.unavailableChoices, 1);
      assert.equal(await preview.apply(), '');
      assert.equal(s.proxyGroups[0].selectedName, 'Rain');
      assert.equal(s.proxyGroups[1].selectedName, 'Mist');
      const review = await s.reviewSavedChoices(p.id);
      assert.equal(review.report.unavailable.length, 1);
      const version = s.getProfileVersions(p.id)[0];
      const restore = await s.previewProfileVersionAsync(p.id, version.id);
      assert.equal(restore.report.unavailableChoices, 0);
      assert.equal(await restore.apply(), '');
      assert.equal(s.proxyGroups[0].selectedName, 'Dawn');
      assert.notEqual(review.forget(), '');
    } finally { r.dispose(); }
  });

  test('Saved choices: large inspections use one isolated worker and stale replies are discarded', async () => {
    let finish;
    let entered;
    const waiting = new Promise(done => { finish = done; });
    const started = new Promise(done => { entered = done; });
    const r = runtime({ taskHook: async (name, args) => {
      if (name !== 'inspectSavedChoices') return;
      assert.doesNotMatch(JSON.stringify(args), /TEST_TOKEN/);
      entered();
      await waiting;
    } });
    try {
      const { s, p } = await prepare(r, text + '# ' + 'x'.repeat(33000) + '\n');
      const review = s.reviewSavedChoices(p.id);
      await started;
      s.rememberProxySelection('South', 'Rain');
      finish();
      assert.equal(await review, null);
      const fresh = await s.reviewSavedChoices(p.id);
      assert.equal(fresh.report.unavailable.length, 2);
    } finally { r.dispose(); }
  });
};
