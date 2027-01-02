const assert = require('node:assert/strict');

module.exports = (test, runtime) => {
  const yaml = ['mixed-port: 7890', 'proxies:',
    '  - {name: Alpha, type: http, server: private.example, port: 7901, username: test, password: OLD_SECRET}',
    '  - {name: Beta, type: http, server: secondary.example, port: 7910}', 'proxy-groups:',
    '  - name: Choice', '    type: select', '    proxies: [Alpha, Beta, DIRECT]',
    'rules:', '  - DOMAIN,example.test,Choice', '  - MATCH,DIRECT', ''].join('\n');
  const prepare = async r => {
    r.httpState.response.result = yaml;
    assert.equal(await r.store.addNewProfile('Profile', 'https://qa.invalid/PRIVATE_SUB', 'url', ''), '');
    return r.store.getCurrentProfile();
  };

  test('YAML groups: filters preserve explicit members, order and legacy handling of invalid expressions', () => {
    const r = runtime();
    try {
      const names = ['HK Broad', 'hk slow', 'US Local', '東京', 'HK Broad', 'HK Closed'];
      const parsed = r.parser.parseYaml(['proxies:',
        ...names.map((name, i) => '  - {name: ' + name + ', type: http, server: 127.0.0.1, port: ' + (8000 + i) + '}'),
        'proxy-groups:',
        '  - {name: A, type: select, proxies: [DIRECT, US Local, DIRECT], include-all: true, filter: "^hk", exclude-filter: "SLOW|closed"}',
        '  - name: B', '    type: select', '    include-all-proxies: true', '    filter: "["',
        '    exclude-filter: "HK"', '    proxies: [東京, hk slow]',
        '  - {name: C, type: select, filter: "東京|local", exclude-filter: "("}',
        '  - {name: D, type: select, proxies: [DIRECT], include-all: false}',
        'rules:', '  - MATCH,A'].join('\n'));
      assert.equal(parsed.valid, true);
      assert.deepEqual(Array.from(parsed.parsedGroups, group => Array.from(group.nodeNames)), [
        ['DIRECT', 'US Local', 'DIRECT', 'HK Broad'],
        ['東京', 'hk slow', 'US Local'], ['US Local', '東京'], ['DIRECT']
      ]);
    } finally { r.dispose(); }
  });

  test('YAML editor: UTF-16 offsets, line ends, quoted section names, literal search and bounded matches', () => {
    const r = runtime();
    try {
      const text = ['\uFEFF"proxies":', '  - name: 集合🌍[a.*+?]', '  - name: İTest', '', "'rules':", '  - MATCH,Test', ''].join('\r\n');
      const doc = new r.YamlDocument(text);
      assert.equal(doc.lineCount, 7);
      assert.deepEqual(Array.from(doc.sections, s => [s.name, s.line]), [['proxies', 1], ['rules', 5]]);
      for (let n = 1; n <= doc.lineCount; n++) {
        const range = doc.lineRange(n);
        assert.equal(text.slice(range.start, range.end), text.split('\r\n')[n - 1]);
        assert.equal(doc.lineAt(range.start), n);
        assert.equal(doc.lineAt(range.end), n);
      }
      assert.equal(doc.lineRange(0), null);
      assert.equal(doc.lineRange(8), null);
      assert.equal(doc.lineRange(1.2), null);
      assert.equal(doc.lineAt(-4), 1);
      const matches = doc.find('test', false).items;
      assert.deepEqual(Array.from(matches, a => doc.lineAt(a.start)), [3, 6]);
      for (const range of matches) { assert.equal(text.slice(range.start, range.end), 'Test'); }
      for (const term of ['集合🌍', '[a.*+?]', '🌍[a.*+?]', '"', "'"]) {
        const hit = doc.find(term, true).items[0];
        assert.equal(text.slice(hit.start, hit.end), term);
      }
      assert.equal(doc.find('test', true).items.length, 0);
      assert.equal(doc.find('', false).items.length, 0);
      const capped = new r.YamlDocument('a'.repeat(12000)).find('a', false);
      assert.deepEqual([capped.items.length, capped.truncated], [2000, true]);
      assert.equal(new r.YamlDocument('').lineCount, 1);
    } finally { r.dispose(); }
  });

  test('YAML editor: line hints for invalid ports, duplicates, indentation and unresolved references carry no secrets', () => {
    const r = runtime();
    try {
      const inspect = r.YamlInspection;
      assert.equal(inspect.scan(yaml).issues.length, 0);
      const text = yaml.replace('7890', '99999').replace('{name: Beta', '{name: Alpha')
        .replace('Alpha, Beta', 'Missing, Beta')
        .replace('example.test,Choice', 'secret.test,Missing')
        .replace('  - MATCH,DIRECT', '  - DOMAIN,private.example,Missing\n  - DOMAIN,private\n  - MATCH,DIRECT')
        + 'mixed-port: 8000\ndns:\n\tenable: true\n';
      const scan = inspect.scan(text);
      const rows = Array.from(scan.issues, i => [i.kind, i.line, i.relatedLine, i.count]);
      assert.deepEqual(rows, [['port', 1, 0, 1], ['duplicateName', 4, 3, 1], ['groupMember', 6, 0, 1],
        ['ruleTarget', 10, 0, 2], ['ruleFormat', 12, 0, 1], ['duplicateKey', 14, 1, 1], ['tab', 16, 0, 1]]);
      assert.equal(scan.issueCount, 8);
      assert.doesNotMatch(JSON.stringify(scan.issues), /SECRET|private|Missing|secret.test/);
      const open = inspect.scan(yaml.replace('Beta, DIRECT]', 'Beta, DIRECT'));
      assert.ok(open.issues.some(i => i.kind === 'flow' && i.line === 8));
      const many = inspect.scan(yaml + 'port: 80\n'.repeat(100));
      assert.equal(many.issueCount, 99);
      assert.equal(many.issues.length, 48);
    } finally { r.dispose(); }
  });

  test('YAML editor: no inferred missing names for aliases/providers, protected scalar bodies or valid multiline flow', () => {
    const r = runtime();
    try {
      const inspect = r.YamlInspection;
      const dynamic = yaml.replace('Alpha, Beta', 'FutureServer, Beta').replace('example.test,Choice', 'example.test,FromProvider');
      assert.equal(inspect.scan(dynamic + 'proxy-providers:\n  remote:\n    type: file\n').issueCount, 0);
      assert.equal(inspect.scan(dynamic + 'templates: &default {type: http}\n').issueCount, 0);
      assert.equal(inspect.scan(yaml + 'notes: |-\n  \tText that begins with a tab\n  example: [x\n').issueCount, 0);
      assert.equal(inspect.scan(yaml.replace('proxies: [Alpha, Beta, DIRECT]', 'proxies: [\n      Alpha,\n      Beta, DIRECT]')).issueCount, 0);
      const inline = yaml.split('rules:')[0] + 'rules: ["DOMAIN,example.test,Missing", "MATCH,DIRECT"]\n';
      assert.equal(inspect.scan(inline).ruleCount, 2);
      assert.deepEqual(Array.from(inspect.scan(inline).issues, i => [i.kind, i.line]), [['ruleTarget', 9]]);
    } finally { r.dispose(); }
  });

  test('YAML editor: offline worker check, native refusal and post-review edits cannot replace the saved profile', async () => {
    const calls = [];
    const r = runtime({ loaded: true, taskHook: name => calls.push(name) });
    try {
      const s = r.store;
      const p = await prepare(r);
      const before = JSON.stringify(p);
      const editor = s.openYamlSession(p.id);
      assert.equal(editor.original, p.yamlContent);
      r.controller.inspectProfileNative = async () => JSON.stringify({ error: 'private.example:SECRET' });
      const bad = await editor.inspect(yaml.replace('7890', '8080'));
      assert.equal(bad.valid, false);
      assert.equal(bad.nativeStatus, 'unreadable');
      assert.ok(await bad.save());
      assert.doesNotMatch(JSON.stringify(bad), /SECRET|private.example/);
      assert.equal(JSON.stringify(p), before);
      r.controller.inspectProfileNative = async () => JSON.stringify({ entries: [], groups: [] });
      const draft = yaml.replace('7890', '8080') + '# ' + 'X'.repeat(40000);
      const review = await editor.inspect(draft);
      assert.equal(review.valid, true);
      assert.equal(review.nativeStatus, 'readable');
      assert.deepEqual(calls, ['inspectYaml']);
      const other = s.openYamlSession(p.id);
      assert.equal(await (await other.inspect(yaml.replace('7890', '7895'))).save(), '');
      assert.match(await review.save(), /原配置已变化|reopen/i);
      assert.ok(p.yamlContent.includes('7895'));
      assert.equal(s.getProfileVersions(p.id)[0].before, 'yaml');
      assert.equal(s.getProfileVersions(p.id).length, 1);
    } finally { r.dispose(); }
  });

  test('YAML editor: unavailable inspection falls back, missing overrides block, live acceptance gates the commit', async () => {
    const r = runtime({ loaded: true });
    try {
      const s = r.store;
      const p = await prepare(r);
      const editor = s.openYamlSession(p.id);
      s.overrideRules = [{ id: 'r', ruleType: 'DOMAIN', payload: 'safe.test', targetGroup: 'Choice', enabled: true, noResolve: false }];
      const blocked = await editor.inspect(yaml.replaceAll('Choice', 'Renamed'));
      assert.equal(blocked.valid, false);
      assert.equal(blocked.issues[0].kind, 'missingOverride');
      assert.ok(await blocked.save());
      const draft = yaml.replace('7890', '7896');
      s.isRunning = s.vpnEnabled = true;
      s.refreshOutboundIp = () => {};
      s.vpnManager.isSessionHealthy = async () => true;
      s.vpnManager.reloadRuntimeConfig = async () => { throw Error('PRIVATE_DATA'); };
      const bad = await editor.inspect(draft);
      assert.equal(bad.nativeStatus, 'unavailable');
      const result = await bad.save();
      assert.ok(result);
      assert.doesNotMatch(result, /PRIVATE_DATA/);
      assert.equal(p.yamlContent, yaml);
      assert.equal(s.getProfileVersions(p.id).length, 0);
      let loads = 0;
      s.vpnManager.reloadRuntimeConfig = async () => { loads++; };
      const good = await editor.inspect(draft);
      assert.equal(await good.save(), '');
      assert.equal(p.yamlContent, draft);
      assert.equal(s.mixedPort, 7896);
      assert.equal(loads, 1);
      assert.ok(await good.save());
      assert.equal(loads, 1);
      assert.equal(r.vpnState.tunDestroyed, 0);
    } finally { r.dispose(); }
  });
};
