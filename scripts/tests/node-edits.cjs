const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const path = require('node:path');

module.exports = (test, runtime) => {
  const original = [
    'mixed-port: 7891', 'mode: rule', 'proxies:',
    '  - {name: Lake, type: http, server: 127.0.0.1, port: 8100}',
    '  - name: End', '    type: http', '    server: 127.0.0.1', '    port: 8101',
    'proxy-groups:',
    '  - name: One', '    type: select', '    proxies: [Lake, DIRECT]',
    '  - {name: Two, type: select, proxies: [End, DIRECT]}',
    'rules:', '  - MATCH,One', ''
  ].join('\n');
  const node = (name = 'Lake', port = 8200) =>
    ({ name, port, server: '127.0.0.1', type: 'http', username: 'test', password: 'SYNTHETIC_SECRET' });
  const members = (s, name) => Array.from(s.proxyGroups.find(g => g.name === name).nodeNames);
  const add = async (r, yaml = original) => {
    r.httpState.response.result = yaml;
    assert.equal(await r.store.addNewProfile('Test', 'https://subscription.invalid/link?token=TEST', 'url', ''), '');
    return r.store.getCurrentProfile();
  };

  for (const flag of [true, false, undefined]) {
    test(`Node import: VLESS REALITY support-x25519mlkem768=${flag} survives editing and backup`, async () => {
      const r = runtime();
      const restored = runtime();
      try {
        const s = r.store;
        assert.equal(await s.addNewProfile('Local', '', 'file', original), '');
        const p = s.getCurrentProfile();
        const option = flag === undefined ? '' : `&support-x25519mlkem768=${flag}`;
        const uri = 'vless://00000000-0000-4000-8000-000000000001@node.example.com:443?encryption=none' +
          '&flow=xtls-rprx-vision&fp=chrome&pbk=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' +
          `&security=reality&sid=0123456789abcdef&sni=www.example.com${option}&type=tcp#RealityTest`;
        const plan = await r.NodeImports.review(uri, s.currentNodeDestination(false));
        const entries = plan.selected([0]);
        assert.equal(entries[0].realityOpts.supportX25519MLKEM768, flag);
        assert.equal((await s.importNodesToProfileAsync(p.id, 'append', entries)).error, '');
        const check = yaml => {
          assert.match(yaml, /    reality-opts:\n      public-key: "A{43}"\n      short-id: "0123456789abcdef"/);
          assert.deepEqual(yaml.split('\n').filter(line => line.includes('support-x25519mlkem768')),
            flag === undefined ? [] : [`      support-x25519mlkem768: ${flag}`]);
        };
        check(r.RuntimeConfig.source(uri).yaml);
        check(p.yamlContent);
        const edited = p.yamlContent.replace('node.example.com', 'edited.example.com');
        assert.notEqual(edited, p.yamlContent);
        assert.equal(await (await s.openYamlSession(p.id).inspect(edited)).save(), '');
        check(p.yamlContent);
        const backup = await s.exportBackupContentAsync();
        assert.equal(await restored.store.restoreBackupContentAsync(backup), '');
        const yaml = restored.store.getCurrentProfile().yamlContent;
        assert.match(yaml, /edited\.example\.com/);
        check(yaml);
      } finally { r.dispose(); restored.dispose(); }
    });
  }

  test('Node import: only explicit booleans on REALITY links set support-x25519mlkem768', () => {
    const r = runtime();
    try {
      const link = 'vless://uuid@node.example:443?pbk=key&security=';
      const flag = '&support-x25519mlkem768=';
      for (const value of ['', 'invalid']) {
        assert.doesNotMatch(r.RuntimeConfig.source(link + 'reality' + flag + value).yaml, /support-x25519mlkem768/);
      }
      assert.doesNotMatch(r.RuntimeConfig.source(link + 'tls' + flag + 'true').yaml, /reality-opts/);
      assert.equal(r.uriParser.parseUri(link + 'reality' + flag + '1').realityOpts.supportX25519MLKEM768, true);
      assert.equal(r.uriParser.parseUri(link + 'reality' + flag + '0').realityOpts.supportX25519MLKEM768, false);
    } finally { r.dispose(); }
  });

  test('Node import: preview is safe to display, line-aware and stable after selecting only a subset', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const p = await add(r);
      const input = ['', '# header', 'socks5://a:DO_NOT_SHOW@127.0.0.1:8080#Lake', '',
        'invalid-secret-line', 'socks5://a:DO_NOT_SHOW@127.0.0.1:8081#Lake',
        'http://private.test:8900#Two'].join('\r\n');
      const plan = await r.NodeImports.review(input, s.currentNodeDestination(false));
      assert.deepEqual(Array.from(plan.rejected), [5]);
      assert.deepEqual(Array.from(plan.rows, x => [x.line, x.label]), [[3, 'Lake (2)'], [6, 'Lake (3)'], [7, 'Two (2)']]);
      assert.equal(plan.renamed, 3);
      assert.doesNotMatch(JSON.stringify(plan), /DO_NOT_SHOW|invalid-secret|private.test|127\.0\.0\.1/);
      for (const invalid of [[-1], [1, 1], [0, 2.2], [4], []]) assert.equal(plan.selected(invalid).length, 0);
      const selected = plan.selected([2, 1]);
      assert.deepEqual(Array.from(selected, e => e.name), ['Lake (3)', 'Two (2)']);
      assert.equal(selected[0].password, 'DO_NOT_SHOW');
      assert.equal((await s.importNodesToProfileAsync(p.id, 'append', selected)).error, '');
      assert.equal(s.getNodeByName('Lake (3)').port, 8081);
      assert.equal(s.getNodeByName('Lake (2)'), null);
      assert.equal(plan.current(), false);
      assert.equal(plan.selected([0]).length, 0);
    } finally { r.dispose(); }
  });

  test('Node import: decoded batch, new profile and chain destination changes', async () => {
    const r = runtime();
    try {
      const s = r.store;
      await add(r);
      s.setProxyChainGroup('One');
      const text = Buffer.from('http://127.0.0.1:8080#New\nhttp://127.0.0.1:8081#New').toString('base64');
      const plan = await r.NodeImports.review(text, s.currentNodeDestination(true));
      assert.deepEqual(Array.from(plan.rows, row => row.label), ['New', 'New (2)']);
      assert.equal(plan.current(), true);
      s.setProxyChainGroup('Two');
      assert.equal(plan.current(), false);
      const manual = r.NodeImports.manual(node('Proxy'), { label: 'New', reserved: ['Proxy', 'Auto'], current: () => true });
      assert.equal(manual.selected([0])[0].name, 'Proxy (2)');
    } finally { r.dispose(); }
  });

  test('Node draft: 5000 rows, filtered reordering, bulk changes, undo and group-safe reserved names', async () => {
    const tasks = [];
    const r = runtime({ taskHook: name => tasks.push(name) });
    try {
      const generated = Array.from({ length: 5000 }, (_, i) => node('Item-' + i, 8101 + i));
      const text = r.uriParser.buildCompleteYamlFromEntries(generated);
      const p = { yamlContent: text, label: 'Demo', localProxyNames: { prepend: ['Item-3'], append: [] } };
      let submitted;
      const session = { current: () => true, save: async (...args) => { submitted = args; return { error: '' }; } };
      const d = await r.NodeDraft.open(p, session);
      assert.ok(tasks.includes('readNodeCatalog'));
      assert.equal(d.remaining, 5000);
      assert.equal(d.rows('', 'local').items[0].name, 'Item-3');
      assert.equal(d.rows('HTTP', 'all').items.length, 5000);
      const dest = d.destination();
      assert.equal(dest.current(), true);
      assert.ok(dest.reserved.includes('Proxy') && dest.reserved.includes('Auto') && dest.reserved.includes('Item-3000'));
      d.add([node('First'), node('Second')], 'prepend');
      d.add([node('Last')], 'append');
      assert.equal(dest.current(), false);
      const second = d.rows('second', 'added').items[0];
      assert.equal(d.changeAdded(second, -1), true);
      assert.equal(d.changeAdded(second, 0), false, 'ignore stale row handles');
      assert.equal(d.changeAdded(d.rows('last', 'added').items[0], 0), true);
      assert.equal(d.addedCount, 2);
      const filtered = d.rows('Item-49', 'all');
      assert.equal(filtered.removable, 111);
      d.mark(filtered.items, true);
      assert.equal(d.removedCount, 111);
      d.mark(d.rows('Item-499', 'removed').items, false);
      assert.equal(d.rows('', 'removed').marked, 100);
      assert.equal(d.remaining, 4902);
      assert.doesNotMatch(JSON.stringify(d.rows('', 'added').items), /SYNTHETIC_SECRET/);
      await d.save();
      assert.deepEqual(Array.from(submitted[0], e => e.name), ['Second', 'First']);
      assert.equal(submitted[1].length, 0);
      assert.equal(submitted[2].length, 100);
      assert.equal(p.yamlContent, text);
    } finally { r.dispose(); }
  });

  async function importSecond(r) {
    const p = await add(r);
    const s = r.store;
    assert.equal(s.setProxyChainGroup('Two'), '');
    assert.equal(s.addProxyChainNode('End'), '');
    const batch = [node(), node('One', 8201)];
    const receipt = await s.importNodesToProfileAsync(p.id, 'prepend', batch, true);
    assert.equal(receipt.error, '');
    assert.equal(receipt.renamed, 2);
    assert.deepEqual(Array.from(receipt.added), ['Lake (2)', 'One (2)']);
    assert.doesNotMatch(JSON.stringify(receipt), /SYNTHETIC_SECRET|127\.0\.0\.1|subscription.invalid/);
    assert.deepEqual(batch.map(n => n.name), ['Lake', 'One']);
    assert.deepEqual(members(s, 'One'), ['Lake', 'DIRECT']);
    assert.deepEqual(members(s, 'Two'), ['Lake (2)', 'One (2)', 'End', 'DIRECT']);
    assert.deepEqual(Array.from(s.getProxyChainDraft().nodeNames), ['Lake (2)', 'One (2)', 'End']);
    assert.deepEqual(Array.from(p.localProxyNames.prepend), ['Lake (2)', 'One (2)']);
    assert.equal(s.getNodeByName('Lake').port, 8100);
    assert.equal(s.getNodeByName('Lake (2)').port, 8200);
    assert.equal(s.getProxyChainValidationError(), '');
    assert.equal(s.getProfileVersions(p.id)[0].before, 'nodes');
    return p.yamlContent;
  }

  test('Node edits: preserve prepend order in the selected group and use actual names for every chain hop', async () => {
    const r = runtime();
    try { await importSecond(r); } finally { r.dispose(); }
  });

  test('Node groups: a targeted chain import keeps its group through sync, local edits, history and restore', async () => {
    const r = runtime();
    try {
      const s = r.store;
      await importSecond(r);
      const p = s.getCurrentProfile();
      const pins = () => Array.from(s.getCurrentProfile().localProxyNames.groupPins, x => [x.nodeName, x.groupName]);
      const expected = [['Lake (2)', 'Two'], ['One (2)', 'Two']];
      assert.deepEqual(pins(), expected);
      assert.equal((await s.importNodesToProfileAsync(p.id, 'append', [node('Extra', 8202)])).error, '');
      assert.deepEqual(pins(), expected);
      r.httpState.response.result = original.replace('8100', '8110');
      assert.equal(await s.syncProfileById(p.id), '');
      assert.deepEqual(members(s, 'One'), ['Extra', 'Lake', 'DIRECT']);
      assert.deepEqual(members(s, 'Two'), ['Lake (2)', 'One (2)', 'End', 'DIRECT']);
      assert.deepEqual(pins(), expected);
      assert.equal(s.getNodeByName('Lake').port, 8110);
      const backup = await s.exportBackupContentAsync();
      const edited = p.yamlContent.replace('8110', '8111');
      const review = await s.openYamlSession(p.id).inspect(edited);
      assert.equal(await review.save(), '');
      assert.deepEqual(pins(), expected);
      const before = s.getProfileVersions(p.id)[0];
      assert.equal(await (await s.previewProfileVersionAsync(p.id, before.id)).apply(), '');
      assert.deepEqual(pins(), expected);
      assert.equal(await s.restoreBackupContentAsync(backup), '');
      assert.deepEqual(pins(), expected);
      assert.equal(s.getProxyChainValidationError(), '');
    } finally { r.dispose(); }
  });

  test('Node groups: automatic or one-click updates never silently move local nodes to another group', async () => {
    const r = runtime();
    try {
      const s = r.store;
      await importSecond(r);
      const p = s.getCurrentProfile();
      const unchanged = JSON.stringify(p);
      r.httpState.response.result = original.replace('name: Two', 'name: Different');
      assert.match(await s.syncProfileById(p.id, true), /本地节点/);
      assert.match(await s.syncProfileById(p.id), /本地节点/);
      assert.equal(JSON.stringify(p), unchanged);
      const preview = await s.previewSubscriptionAsync(p.id);
      assert.equal(preview.report.reassigned.count, 2);
      assert.equal(preview.report.reassigned.destination, 'One');
      preview.report.reassigned = undefined;
      assert.match(await preview.apply(), /预览/);
      assert.equal(JSON.stringify(p), unchanged);
      assert.equal(await preview.apply(true), '');
      assert.deepEqual(members(s, 'One'), ['Lake (2)', 'One (2)', 'Lake', 'DIRECT']);
      assert.deepEqual(Array.from(p.localProxyNames.groupPins, x => x.groupName), ['One', 'One']);
      assert.equal(await s.syncProfileById(p.id), '');
      const saved = p.yamlContent;
      r.httpState.response.result = original.replaceAll('type: select', 'type: fallback');
      await assert.rejects(s.previewSubscriptionAsync(p.id), /手动策略组/);
      assert.equal(p.yamlContent, saved);
    } finally { r.dispose(); }
  });

  test('Node groups: large updates merge in a worker with identical fallback and no subscription URL', async () => {
    const tasks = [];
    let unavailable = false;
    const r = runtime({ taskHook(name, args) {
      if (name === 'mergeProfile') {
        tasks.push(args);
        if (unavailable) { throw Error('worker unavailable'); }
      }
    } });
    try {
      const s = r.store;
      await importSecond(r);
      const p = s.getCurrentProfile();
      const extra = Array.from({ length: 1400 }, (_, i) => '  - DOMAIN,site' + i + '.test,One').join('\n');
      r.httpState.response.result = original.replace('  - MATCH,One', extra + '\n  - MATCH,One');
      const first = await s.previewSubscriptionAsync(p.id);
      assert.equal(tasks.length, 1);
      assert.doesNotMatch(JSON.stringify(tasks[0]), /subscription.invalid|token=TEST/);
      unavailable = true;
      const fallback = await s.previewSubscriptionAsync(p.id);
      assert.equal(tasks.length, 2);
      assert.equal(JSON.stringify(first.report), JSON.stringify(fallback.report));
      assert.equal(await first.apply(), '');
      assert.notEqual(await fallback.apply(), '');
      assert.equal(p.rulesCount, 1401);
      assert.deepEqual(members(s, 'Two'), ['Lake (2)', 'One (2)', 'End', 'DIRECT']);
      assert.equal(s.getNodeByName('Lake (2)').port, 8200);
    } finally { r.dispose(); }
  });

  test('Node groups: a late worker cannot overwrite an edit made during an in-flight merge', async () => {
    let duringMerge = () => {};
    const r = runtime({ taskHook(name) { if (name === 'mergeProfile') { duringMerge(); } } });
    try {
      const s = r.store;
      await importSecond(r);
      const p = s.getCurrentProfile();
      const extra = Array.from({ length: 1400 }, (_, i) => '  - DOMAIN,site' + i + '.test,One').join('\n');
      r.httpState.response.result = original.replace('  - MATCH,One', extra + '\n  - MATCH,One');
      const before = p.yamlContent;
      const local = JSON.stringify(p.localProxyNames);
      duringMerge = () => { p.yamlContent += '# concurrent change\n'; };
      assert.notEqual(await s.syncProfileById(p.id), '');
      assert.equal(p.yamlContent, before + '# concurrent change\n');
      assert.equal(p.isUpdating, false);
      await assert.rejects(s.previewSubscriptionAsync(p.id), /变|失效|changed/);
      assert.equal(p.yamlContent, before + '# concurrent change\n# concurrent change\n');
      assert.equal(JSON.stringify(p.localProxyNames), local);
      assert.equal(p.rulesCount, 1);
    } finally { r.dispose(); }
  });

  async function importToGroups(r) {
    const s = r.store;
    const p = await add(r);
    const draft = await r.NodeDraft.open(p, s.openNodeSession(p.id));
    assert.deepEqual(Array.from(draft.destination().groups), ['One', 'Two']);
    assert.deepEqual(Array.from(s.currentNodeDestination(false).groups), ['One', 'Two']);
    assert.deepEqual(Array.from(s.currentNodeDestination(true).groups ?? []), []);
    const links = ["/#Lake", "/#Discard", "/#One"].map((end, i) =>
      'http://127.0.0.1:' + (8300 + i) + end).join('\n');
    const plan = await r.NodeImports.review(links, draft.destination(), 'Two');
    assert.equal(plan.group, 'Two');
    assert.deepEqual(Array.from(plan.rows, row => row.label), ['Lake (2)', 'Discard', 'One (2)']);
    const second = plan.selected([2, 0]);
    assert.equal(draft.add(second, 'append', plan.group), true);
    assert.equal(plan.current(), false);
    assert.equal(draft.add([node('Fixed', 8303)], 'prepend', 'One'), true);
    assert.equal(draft.add([node('Auto', 8304)], 'append'), true);
    assert.equal(draft.add([node('Discard', 8305)], 'append', 'Two'), true);
    const staged = () => draft.rows('', 'added').items;
    assert.equal(draft.changeAdded(staged().find(x => x.name === 'Discard'), 0), true);
    assert.equal(draft.changeAdded(staged().find(x => x.name === 'One (2)'), -1), true);
    assert.equal(draft.changeAdded(staged().find(x => x.name === 'Auto'), -1), true);
    assert.deepEqual(Array.from(staged(), row => [row.name, row.group]), [
      ['Fixed', 'One'], ['One (2)', 'Two'], ['Auto', ''], ['Lake (2)', 'Two']
    ]);
    assert.equal(p.yamlContent, original);
    assert.equal((await draft.save()).error, '');
    assert.deepEqual(members(s, 'One'), ['Fixed', 'Auto', 'Lake', 'DIRECT']);
    assert.deepEqual(members(s, 'Two'), ['One (2)', 'Lake (2)', 'End', 'DIRECT']);
    assert.deepEqual(Array.from(p.localProxyNames.groupPins, pin => [pin.nodeName, pin.groupName]),
      [['Fixed', 'One'], ['One (2)', 'Two'], ['Lake (2)', 'Two']]);
    assert.deepEqual(Array.from(p.localProxyNames.append), ['One (2)', 'Auto', 'Lake (2)']);
    assert.deepEqual(Array.from(s.getProxyChainDraft().nodeNames), []);
    assert.doesNotMatch(p.yamlContent, /Discard/);
    return p.yamlContent;
  }

  test('Node destinations: reordered batches keep their target through save, reopen and subscription group reorder', async () => {
    const r = runtime();
    try {
      await importToGroups(r);
      const s = r.store;
      const p = s.getCurrentProfile();
      const fresh = await r.NodeDraft.open(p, s.openNodeSession(p.id));
      assert.deepEqual(Array.from(fresh.rows('', 'local').items, row => [row.name, row.group]), [
        ['Fixed', 'One'], ['One (2)', 'Two'], ['Auto', ''], ['Lake (2)', 'Two']
      ]);
      const split = original.indexOf('  - {name: Two');
      r.httpState.response.result = original.slice(0, original.indexOf('  - name: One')) +
        original.slice(split, original.indexOf('rules:')) + original.slice(original.indexOf('  - name: One'), split) +
        original.slice(original.indexOf('rules:'));
      assert.equal(await s.syncProfileById(p.id), '');
      assert.deepEqual(members(s, 'One'), ['Fixed', 'Lake', 'DIRECT']);
      assert.deepEqual(members(s, 'Two'), ['One (2)', 'Auto', 'Lake (2)', 'End', 'DIRECT']);
      assert.notEqual((await fresh.save()).error, '');
    } finally { r.dispose(); }
  });

  test('Node destinations: quick import binds assigned names, leaves the chain alone and removes only deleted pins', async () => {
    const r = runtime();
    try {
      const p = await add(r);
      const s = r.store;
      assert.equal(s.addProxyChainNode('Lake'), '');
      const result = await s.importNodesToProfileAsync(p.id, 'append', [node(), node('Lake', 8201)], false, 'Two');
      assert.equal(result.error, '');
      assert.deepEqual(Array.from(result.added), ['Lake (2)', 'Lake (3)']);
      assert.deepEqual(members(s, 'One'), ['Lake', 'DIRECT']);
      assert.deepEqual(members(s, 'Two'), ['Lake (2)', 'Lake (3)', 'End', 'DIRECT']);
      assert.deepEqual(Array.from(s.getProxyChainDraft().nodeNames), ['Lake']);
      const next = await s.openNodeSession(p.id).save([], [], ['Lake (2)']);
      assert.equal(next.error, '');
      assert.deepEqual(Array.from(p.localProxyNames.groupPins, pin => [pin.nodeName, pin.groupName]), [['Lake (3)', 'Two']]);
      assert.equal(await s.syncProfileById(p.id), '');
      assert.deepEqual(members(s, 'Two'), ['Lake (3)', 'End', 'DIRECT']);
    } finally { r.dispose(); }
  });

  test('Node destinations: invalid, non-manual or conflicting targets fail without saving any part of the batch', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const p = await add(r, original.replace('Two, type: select', 'Two, type: url-test'));
      const before = p.yamlContent;
      const draft = await r.NodeDraft.open(p, s.openNodeSession(p.id));
      assert.deepEqual(Array.from(draft.destination().groups), ['One']);
      assert.equal(draft.add([node()], 'prepend', 'Two'), false);
      assert.equal(draft.addedCount, 0);
      const link = 'http://127.0.0.1:8300/#Test';
      const rejected = await r.NodeImports.review(link, draft.destination(), 'Two');
      assert.equal(rejected.current(), false);
      assert.equal(rejected.selected([0]).length, 0);
      for (const group of ['Missing', 'Two', 'one', ' ']) {
        const failed = await s.importNodesToProfileAsync(p.id, 'append', [node()], false, group);
        assert.notEqual(failed.error, '');
        assert.equal(p.yamlContent, before);
        assert.equal(p.isUpdating, false);
      }
      assert.notEqual((await s.importNodesToProfileAsync(p.id, 'append', [node()], true, 'One')).error, '');
      for (const invalid of [['One'], ['One', 'One', 'One'], ['One', 'Two'], ['One', null]]) {
        assert.notEqual((await s.openNodeSession(p.id).save([node()], [node('Second')], [], invalid)).error, '');
        assert.equal(p.yamlContent, before);
      }
      assert.equal(s.getProfileVersions(p.id).length, 0);
    } finally { r.dispose(); }
  });

  const alternative = original.replace('name: One', 'name: Alpha').replace('MATCH,One', 'MATCH,Alpha')
    .replace('name: Two', 'name: Beta').replace('rules:', [
      '  - {name: Auto Group, type: url-test, proxies: [Lake, End]}',
      '  - {name: Gamma, type: select, proxies: [DIRECT]}',
      'rules:'
    ].join('\n'));

  test('Group migration: one download supports different replacement groups and keeps automatic nodes on the first selector', async () => {
    const r = runtime();
    try {
      await importToGroups(r);
      const s = r.store;
      const p = s.getCurrentProfile();
      const before = JSON.stringify(p);
      r.httpState.response.result = alternative;
      const count = r.httpState.requests.length;
      const first = await s.previewSubscriptionAsync(p.id);
      assert.deepEqual(Array.from(first.report.reassigned.groups), ['Alpha', 'Beta', 'Gamma']);
      const moves = review => Array.from(review.report.reassigned.moves, x => [x.previous, x.target, x.count]);
      assert.deepEqual(moves(first), [['One', 0, 1], ['Two', 0, 2]]);
      assert.deepEqual(Array.from(first.report.reassigned.moves[1].examples), ['One (2)', 'Lake (2)']);
      assert.doesNotMatch(JSON.stringify(first.report), /SYNTHETIC_SECRET|subscription\.invalid|127\.0\.0\.1/);
      for (const [from, to] of [[0, -1], [2, 0], [-1, 1], [0, 3], [0, 1.5], ['0', 1]]) {
        await assert.rejects(first.reassign(from, to), /变更/);
      }
      r.httpState.response.result = 'invalid content from a later request';
      first.report.reassigned.moves[0].target = 2;
      first.report.reassigned.groups[1] = 'fake';
      const next = await first.reassign(1, 1);
      assert.deepEqual(moves(next), [['One', 0, 1], ['Two', 1, 2]]);
      assert.match(await first.apply(true), /变更/);
      await assert.rejects(first.reassign(0, 1), /变更/);
      const last = await next.reassign(0, 2);
      assert.deepEqual(moves(last), [['One', 2, 1], ['Two', 1, 2]]);
      assert.match(await next.apply(true), /变更/);
      assert.equal(JSON.stringify(p), before);
      last.report.reassigned = undefined;
      assert.match(await last.apply(), /预览/);
      assert.equal(await last.apply(true), '');
      assert.match(await last.apply(true), /变更/);
      assert.equal(r.httpState.requests.length, count + 1);
      assert.deepEqual(members(s, 'Alpha'), ['Auto', 'Lake', 'DIRECT']);
      assert.deepEqual(members(s, 'Beta'), ['One (2)', 'Lake (2)', 'End', 'DIRECT']);
      assert.deepEqual(members(s, 'Gamma'), ['Fixed', 'DIRECT']);
      assert.deepEqual(Array.from(p.localProxyNames.groupPins, x => x.groupName), ['Gamma', 'Beta', 'Beta']);
      r.httpState.response.result = alternative;
      assert.equal(await s.syncProfileById(p.id), '');
      const unchanged = await s.previewSubscriptionAsync(p.id);
      assert.equal(unchanged.reassign, undefined);
      assert.equal(unchanged.report.reassigned, undefined);
      assert.deepEqual(members(s, 'Gamma'), ['Fixed', 'DIRECT']);
    } finally { r.dispose(); }
  });

  test('Group migration: changing a destination locks the prior confirmation until the worker returns', async () => {
    let block;
    const r = runtime({ taskHook: async name => { if (name === 'mergeProfile' && block) await block; } });
    try {
      const s = r.store;
      await importSecond(r);
      const p = s.getCurrentProfile();
      const oldPins = JSON.stringify(p.localProxyNames);
      r.httpState.response.result = alternative + '\n# ' + 'x'.repeat(40000);
      const review = await s.previewSubscriptionAsync(p.id);
      let release;
      block = new Promise(resolve => { release = resolve; });
      const update = review.reassign(0, 2);
      assert.match(await review.apply(true), /变更/);
      await assert.rejects(review.reassign(0, 1), /变更/);
      p.yamlContent += '# local edit\n';
      release();
      await assert.rejects(update, /变更/);
      assert.match(await review.apply(true), /变更/);
      assert.match(p.yamlContent, /# local edit/);
      assert.equal(JSON.stringify(p.localProxyNames), oldPins);
      assert.equal(p.isUpdating, false);
    } finally { r.dispose(); }
  });

  if (process.argv.includes('--native-policy')) {
    test('Node edits: mihomo reads the exact edited groups and uses the intended endpoints', async () => {
      const r = runtime();
      try {
        const yaml = await importSecond(r);
        const alternate = runtime();
        let staged;
        try { staged = await importToGroups(alternate); } finally { alternate.dispose(); }
        const result = spawnSync('go', ['test', '-mod=readonly', '-count=1', '-run', '^TestLexiArkNodes$', '-v', '.'], {
          cwd: path.resolve(__dirname, '../../native/core'), encoding: 'utf8', timeout: 120000,
          env: { ...process.env, GOPROXY: 'off', GOWORK: 'off', GOTOOLCHAIN: 'local', LEXI_TEST_NODES: yaml,
            LEXI_TEST_NODE_GROUPS: staged }
        });
        if (result.error) throw result.error;
        assert.equal(result.status, 0, result.stdout + result.stderr);
        assert.match(result.stdout, /--- PASS: TestLexiArkNodes/);
      } finally { r.dispose(); }
    });
  }

  test('Node edits: original, group and built-in names coexist, stale editors never overwrite a newer import', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const p = await add(r);
      const editor = s.openNodeSession(p.id);
      const receipt = await s.importNodesToProfileAsync(p.id, 'append', [node('DIRECT'), node('One'), node(), node()]);
      assert.equal(receipt.error, '');
      assert.deepEqual(Array.from(receipt.added), ['DIRECT (2)', 'One (2)', 'Lake (2)', 'Lake (3)']);
      assert.deepEqual(members(s, 'One'), [...receipt.added, 'Lake', 'DIRECT']);
      assert.deepEqual(members(s, 'Two'), ['End', 'DIRECT']);
      assert.equal(editor.current(), false);
      const current = p.yamlContent;
      assert.match((await editor.save([], [], ['End'])).error, /变更/);
      assert.equal(p.yamlContent, current);
      const saved = s.getProfileVersions(p.id)[0];
      assert.equal(await (await s.previewProfileVersionAsync(p.id, saved.id)).apply(), '');
      assert.equal(p.yamlContent, original);
      assert.equal(s.getNodeByName('Lake (2)'), null);
      const redo = s.getProfileVersions(p.id);
      assert.equal(redo.length, 1, 'current YAML must be excluded from the history');
      assert.equal(redo[0].before, 'restore');
      assert.equal(await (await s.previewProfileVersionAsync(p.id, redo[0].id)).apply(), '');
      assert.equal(p.yamlContent, current);
      assert.equal(s.getNodeByName('Lake (2)').port, 8200);
    } finally { r.dispose(); }
  });

  test('Node edits: deleting a node still used in rules, another proxy, a draft or the last member is rejected', async () => {
    const cases = [
      [original.replace('MATCH,One', 'MATCH,Lake'), /分流规则/],
      [original.replace('port: 8101', 'port: 8101\n    dialer-proxy: Lake'), /dialer-proxy/],
      [original.replace('[Lake, DIRECT]', '[Lake]'), /空策略组/],
      [original.replace('[End, DIRECT]', '[Lake]'), /空策略组/],
      [original, /代理链/]
    ];
    for (const [yaml, reason] of cases) {
      const r = runtime();
      try {
        const s = r.store;
        const p = await add(r, yaml);
        if (yaml === original) { assert.equal(s.addProxyChainNode('Lake'), ''); }
        const before = JSON.stringify(p);
        const editor = s.openNodeSession(p.id);
        assert.match((await editor.save([], [], ['Lake'])).error, reason);
        assert.equal(JSON.stringify(p), before);
        assert.equal(editor.current(), true);
        assert.equal(s.getProfileVersions(p.id).length, 0);
      } finally { r.dispose(); }
    }
  });

  test('Node edits: provider-backed groups remain valid when their last explicit member is removed', async () => {
    for (const group of [
      '  - {name: One, type: select, proxies: [Lake], use: [Pool]}',
      '  - name: One\n    type: select\n    use:\n      - Pool\n    proxies: [Lake]',
      '  - name: One\n    type: select\n    include-all-proxies: true\n    proxies:\n      - Lake'
    ]) {
      const r = runtime();
      try {
        const yaml = original.replace('  - name: One\n    type: select\n    proxies: [Lake, DIRECT]', group);
        const p = await add(r, yaml);
        const editor = r.store.openNodeSession(p.id);
        const receipt = await editor.save([], [], ['Lake']);
        assert.equal(receipt.error, '');
        assert.equal(receipt.removed, 1);
        assert.doesNotMatch(p.yamlContent, /Lake/);
        assert.match(p.yamlContent, /Pool|include-all-proxies: true/);
        assert.match(p.yamlContent, /proxies: \[\]/);
        assert.equal(r.store.getNodeByName('End').port, 8101);
      } finally { r.dispose(); }
    }
  });

  test('Node edits: retain comments, mixed quote styles and CRLF on unaffected YAML lines', () => {
    const r = runtime();
    try {
      const text = original
        .replace('proxies:\n', 'proxies: # upstream\n  # primary site\n')
        .replace('proxy-groups:\n', 'proxy-groups: # manual\n')
        .replace('proxies: [Lake, DIRECT]', 'proxies: # route\n      - Lake\n      # home\n      - \'DIRECT\'  # local')
        .replace('proxies: [End, DIRECT]}', 'proxies: [End,  "DIRECT"]}  # backup\n# rules follow')
        .replace(/\n/g, '\r\n');
      const changed = r.uriParser.applyProxiesSequenceEdit(text, [], [node('West #1')], ['Lake']);
      assert.equal(changed.errorMessage, '');
      const yaml = changed.yamlContent;
      assert.doesNotMatch(yaml, /(?<!\r)\n/);
      assert.match(yaml, /proxies: # upstream\r\n  # primary site\r\n  - name: End/);
      assert.match(yaml, /proxy-groups: # manual/);
      assert.match(yaml, /proxies: # route\r\n      - "West #1"\r\n      # home\r\n      - 'DIRECT'  # local/);
      assert.equal(yaml.slice(yaml.indexOf('  - {name: Two')), text.slice(text.indexOf('  - {name: Two')));
      const further = r.uriParser.applyProxiesSequenceEdit(yaml, [node('Fresh')], [], ['End'], 'Two');
      assert.equal(further.errorMessage, '');
      assert.match(further.yamlContent, /"Fresh", "DIRECT"\]}  # backup\r\n# rules follow/);
      const check = spawnSync('python3', ['-c', 'import sys,json,yaml; print(json.dumps(yaml.safe_load(sys.stdin)))'],
        { input: further.yamlContent, encoding: 'utf8' });
      assert.equal(check.status, 0, check.stderr);
      const profile = JSON.parse(check.stdout);
      assert.deepEqual(profile.proxies.map(item => item.name), ['Fresh', 'West #1']);
      assert.deepEqual(profile['proxy-groups'].map(g => g.proxies), [['West #1', 'DIRECT'], ['Fresh', 'DIRECT']]);
    } finally { r.dispose(); }
  });

  test('Node edits: an empty provider list cannot mask an empty group, and aliases are never rewritten', () => {
    const r = runtime();
    try {
      for (const use of ['[ ]', '[] # disabled', '', 'null', '~', '\n      # no providers']) {
        const yaml = original.replace('proxies: [Lake, DIRECT]', 'use: ' + use + '\n    proxies: [Lake] # last');
        const result = r.uriParser.applyProxiesSequenceEdit(yaml, [], [], ['Lake']);
        assert.equal(result.issue, 'emptyGroup', use);
        assert.equal(result.yamlContent, '');
      }
      for (const value of ['*members', '[*local, DIRECT]', '\n      - *local\n      - DIRECT']) {
        const yaml = original.replace('[Lake, DIRECT]', value);
        const result = r.uriParser.applyProxiesSequenceEdit(yaml, [node('West')], [], []);
        assert.equal(result.issue, 'sequence');
        assert.equal(result.yamlContent, '');
      }
      const missing = r.uriParser.applyProxiesSequenceEdit(original, [node('West')], [], [], 'missing');
      assert.equal(missing.issue, 'group');
    } finally { r.dispose(); }
  });

  test('Node edits: managed core rejection keeps prior YAML, pins, chain and version history', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const p = await add(r);
      s.setProxyChainGroup('One');
      s.addProxyChainNode('Lake');
      const before = JSON.stringify(p);
      const draft = JSON.stringify(s.getProxyChainDraft());
      s.isRunning = true;
      s.managedRuntime = true;
      s.vpnManager.getRuntimeStatus = () => ({ sessionId: 'active' });
      s.vpnManager.isSessionHealthy = async () => true;
      let attempted = '';
      s.vpnManager.reloadRuntimeConfig = async yaml => { attempted = yaml; throw Error('PRIVATE_ERROR'); };
      const receipt = await s.importNodesToProfileAsync(p.id, 'append', [node('New')], true);
      assert.match(attempted, /SYNTHETIC_SECRET/);
      assert.match(receipt.error, /未能生效/);
      assert.doesNotMatch(receipt.error, /SYNTHETIC_SECRET|PRIVATE_ERROR/);
      assert.equal(JSON.stringify(p), before);
      assert.equal(JSON.stringify(s.getProxyChainDraft()), draft);
      assert.equal(s.getProfileVersions(p.id).length, 0);
      assert.equal(s.getNodeByName('New'), null);
      assert.equal(s.isRunning, true);
    } finally { r.dispose(); }
  });

  test('Node edits: generated profiles avoid reserved names without mutating credentials or the input batch', () => {
    const r = runtime();
    try {
      const input = ['Proxy', 'Auto', 'REJECT', 'PASS-RULE', 'custom', 'custom', 'custom (2)'].map((name, i) => node(name, 8300 + i));
      const previous = JSON.stringify(input);
      const text = r.uriParser.buildCompleteYamlFromEntries(input);
      assert.equal(JSON.stringify(input), previous);
      const parsed = r.parser.parseYaml(text);
      const labels = ['Proxy (2)', 'Auto (2)', 'REJECT (2)', 'PASS-RULE (2)', 'custom', 'custom (2)', 'custom (2) (2)'];
      assert.deepEqual(Array.from(parsed.parsedNodes, n => n.name), labels);
      assert.equal(parsed.parsedGroups.length, 2);
      for (const group of parsed.parsedGroups) assert.deepEqual(Array.from(group.nodeNames), labels);
      assert.equal(text.split('SYNTHETIC_SECRET').length - 1, 7);
    } finally { r.dispose(); }
  });

  test('Node edits: concurrent change during a large batch and double submission preserve the newer chain', async () => {
    let release;
    let reached;
    const started = new Promise(res => { reached = res; });
    const wait = new Promise(res => { release = res; });
    const r = runtime({ taskHook: async name => { if (name === 'prepareNodes') { reached(); await wait; } } });
    try {
      const s = r.store;
      const p = await add(r);
      s.setProxyChainGroup('Two');
      const list = Array.from({ length: 60 }, (_, i) => node('same', 8300 + i));
      const first = s.importNodesToProfileAsync(p.id, 'prepend', list, true);
      await started;
      assert.match((await s.importNodesToProfileAsync(p.id, 'prepend', list, true)).error, /正在更新/);
      s.setProxyChainGroup('One');
      release();
      assert.match((await first).error, /已变更/);
      assert.equal(s.getProxyChainDraft().targetGroup, 'One');
      assert.equal(p.isUpdating, false);
      assert.equal(p.yamlContent, original);
      const retry = await s.importNodesToProfileAsync(p.id, 'append', list, true);
      assert.equal(retry.error, '');
      assert.equal(retry.renamed, 59);
      assert.equal(s.getProxyChainDraft().nodeNames.length, 60);
      assert.equal(s.getNodeByName('same (60)').port, 8359);
    } finally { release(); r.dispose(); }
  });
};
