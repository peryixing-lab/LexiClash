const assert = require('node:assert/strict');

module.exports = (test, runtime) => {
  const items = [
    { name: 'London', protocol: 'HTTP', regionCode: 'GB', delayMs: -1 },
    { name: 'Berlin', protocol: 'HTTP', regionCode: 'DE', delayMs: 120 },
    { name: 'Paris · A', protocol: 'SS', regionCode: 'FR', delayMs: 0 },
    { name: 'Paris · B', protocol: 'VMess', regionCode: 'FR', delayMs: 45 },
    { name: '東京', protocol: 'HTTP', regionCode: 'JP', delayMs: 71 }
  ].map((n, index) => ({ ...n, id: 'node' + index, server: 'PRIVATE_SERVER', providerName: 'PRIVATE_PROVIDER', port: 1234 }));
  const nodes = new Map(items.map(node => [node.name, node]));
  const lookup = name => nodes.get(name) ?? null;
  const all = items.map(n => n.name).concat(['DIRECT', 'REJECT']);
  const group = (name, nodeNames, groupType = 'Selector') =>
    ({ name, id: 'grp-' + name, nodeNames, groupType, selectedName: nodeNames[0] || '', hidden: false, iconText: '' });
  const groups = [
    group('Main', all), group('Euro ▸', ['Berlin', 'Paris · A', 'Paris · B']),
    group('West', ['London', 'Berlin'], 'Fallback'), group('Auto', ['東京', 'London'], 'URLTest'),
    group('Balance', ['Berlin', '東京'], 'LoadBalance'), group('Empty', [])
  ];
  const filter = { keyword: '', onlyFavorites: false, hideTimeout: false, protocol: 'ALL', region: 'ALL' };
  const names = values => Array.from(values, item => item.name);

  test('Proxy catalog: all current tab and grouped list combinations retain favorite-first stable ordering', () => {
    const r = runtime();
    try {
      const favorites = ['Paris · A', 'Berlin'];
      for (const keyword of ['', '  PAris ', 'HTTP', '东京', '東京', 'ss', '[', 'DIRECT']) {
        for (const onlyFavorites of [true, false]) {
          for (const hideTimeout of [true, false]) {
            for (const protocol of ['ALL', 'HTTP', 'VMess', 'DIRECT']) {
              for (const region of ['ALL', 'FR']) {
                const query = { keyword, onlyFavorites, hideTimeout, protocol, region };
                const expected = [...items, ...['DIRECT', 'REJECT'].map(name =>
                  ({ name, protocol: name, regionCode: 'GL', delayMs: 0 }))].filter(node =>
                  (!onlyFavorites || favorites.includes(node.name)) && (!hideTimeout || node.delayMs >= 0) &&
                  (protocol === 'ALL' || protocol === node.protocol) && (region === 'ALL' || region === node.regionCode) &&
                  [node.name, node.protocol].some(x => x.toLowerCase().includes(keyword.trim().toLowerCase())));
                for (const sort of ['none', 'name', 'delay']) {
                  const sorted = expected.slice().sort((a, b) => {
                    const delta = Number(favorites.includes(b.name)) - Number(favorites.includes(a.name));
                    if (delta) return delta;
                    if (sort === 'name') return a.name.localeCompare(b.name);
                    if (sort === 'delay') return (a.delayMs > 0 ? a.delayMs : 999999) - (b.delayMs > 0 ? b.delayMs : 999999);
                    return 0;
                  });
                  const catalog = new r.ProxyCatalog(query, favorites, lookup);
                  assert.deepEqual(names(catalog.members(groups[0], sort)), names(sorted));
                  const layout = catalog.layout([groups[0]], [groups[0].id], 2, sort);
                  const tab = r.ProxyListLayout.tab(groups[0], catalog.members(groups[0], sort), 2);
                  assert.equal(tab.length, Math.ceil(sorted.length / 2));
                  const displayed = [];
                  for (let i = 1; i < layout.length; i++) displayed.push(...names(layout.row(i).nodes));
                  assert.deepEqual(displayed, names(sorted));
                  for (const name of all) {
                    const index = displayed.indexOf(name);
                    assert.equal(layout.memberRow(groups[0].id, name), index < 0 ? -1 : 1 + Math.floor(index / 2));
                    assert.equal(tab.memberRow(groups[0].id, name), index < 0 ? -1 : Math.floor(index / 2));
                  }
                }
              }
            }
          }
        }
      }
      assert.deepEqual(groups[0].nodeNames, items.map(n => n.name).concat(['DIRECT', 'REJECT']));
    } finally { r.dispose(); }
  });

  test('Proxy catalog: search by group, policy or member counts shared names once and exposes no server metadata', async () => {
    const r = runtime();
    try {
      let lookups = 0;
      const catalog = new r.ProxyCatalog({ ...filter, keyword: 'hTtp', hideTimeout: true }, [],
        name => { lookups++; return lookup(name); });
      const found = await catalog.search(groups, '', 'all', () => true);
      assert.equal(found.matches, 2);
      assert.equal(lookups, all.length);
      assert.deepEqual(Array.from(found.groups, item => [item.name, item.count, item.canSelect]), [
        ['Main', 2, false], ['Euro ▸', 1, false], ['West', 1, true], ['Auto', 1, false], ['Balance', 2, false]
      ]);
      assert.doesNotMatch(JSON.stringify(found), /PRIVATE_|1234/);
      assert.deepEqual(names((await catalog.search(groups, ' euRO ', 'manual', () => true)).groups), ['Euro ▸']);
      assert.deepEqual(names((await catalog.search(groups, '', 'automatic', () => true)).groups), ['West', 'Auto']);
      assert.equal(lookups, all.length);
      const favorites = new r.ProxyCatalog({ ...filter, onlyFavorites: true }, ['東京'], lookup);
      const balance = await favorites.search(groups, '', 'balance', () => true);
      assert.equal(balance.groups[0].count, 1);
      assert.equal(balance.groups[0].canSelect, false);
      const empty = await new r.ProxyCatalog(filter, [], lookup).search(groups, 'Empty', 'all', () => true);
      assert.equal(empty.matches, 0);
      assert.equal(empty.groups.length, 1);
      assert.equal(await catalog.search(groups, '', 'all', () => false), null);
    } finally { r.dispose(); }
  });

  test('Proxy catalog: sixty groups of 5000 shared members use bounded lookups and lazy row materialization', async () => {
    const r = runtime({ realTimers: true });
    try {
      const big = Array.from({ length: 5000 }, (_, i) => ({ ...items[i % 5], name: 'lab-' + i, id: 'n' + i }));
      const map = new Map(big.map(n => [n.name, n]));
      const shared = Array.from({ length: 60 }, (_, i) => group('group-' + i, names(big)));
      let reads = 0;
      const catalog = new r.ProxyCatalog({ ...filter, keyword: 'lab-' }, [], name => {
        reads++;
        return map.get(name);
      });
      const found = await catalog.search(shared, '', 'all', () => true);
      assert.equal(found.matches, 5000);
      assert.equal(found.groups.length, 60);
      assert.equal(reads, 5000);
      assert.ok(found.groups.every(row => row.examples.length === 3 && row.count === 5000 && !row.canSelect));
      const expanded = [shared[0].id, shared[20].id, shared[59].id];
      for (const columns of [2, 3, 4]) {
        const tab = r.ProxyListLayout.tab(shared[0], catalog.members(shared[0], 'none'), columns);
        assert.equal(tab.row(0).nodes[0].name, 'lab-0');
        assert.equal(tab.row(tab.length - 1).nodes.at(-1).name, 'lab-4999');
        assert.equal(tab.memberRow(shared[0].id, 'lab-4999'), tab.length - 1);
        const layout = catalog.layout(shared, expanded, columns, 'none');
        const rows = Math.ceil(5000 / columns);
        assert.equal(layout.length, 60 + rows * 3);
        assert.equal(layout.indexOf('grp-group-20'), 20 + rows);
        assert.equal(layout.indexOf('grp-group-59'), 59 + rows * 2);
        assert.equal(layout.row(0).offset, -1);
        assert.equal(layout.row(rows + 1).expanded, false);
        assert.equal(layout.row(rows + 1).groupId, 'grp-group-1');
        assert.equal(layout.row(layout.length - 1).nodes.at(-1).name, 'lab-4999');
        assert.equal(layout.indexOf('missing'), -1);
        assert.equal(layout.memberRow('grp-group-59', 'lab-4999'), layout.length - 1);
        assert.equal(layout.memberRow('grp-group-20', 'lab-0'), 21 + rows);
        assert.equal(layout.memberRow('grp-group-1', 'lab-0'), -1);
        assert.equal(layout.memberRow('missing', 'lab-0'), -1);
        const source = new r.LexiLazyDataSource();
        let notified = 0;
        const listener = { onDataReloaded: () => notified++ };
        source.registerDataChangeListener(listener);
        source.registerDataChangeListener(listener);
        let rendered = 0;
        source.replaceVirtual(layout.length, i => { rendered++; return layout.row(i); });
        assert.equal(rendered, 0);
        assert.equal(source.totalCount(), layout.length);
        assert.equal(source.getData(1).nodes[0].name, 'lab-0');
        assert.equal(source.getData(layout.length - 1).nodes.at(-1).name, 'lab-4999');
        assert.equal(rendered, 2);
        source.replaceAll([], 'no-data');
        assert.equal(source.totalCount(), 0);
        assert.equal(notified, 2);
        source.unregisterDataChangeListener(listener);
        source.replaceAll(['scalar']);
        assert.equal(source.getData(0), 'scalar');
        assert.equal(notified, 2);
      }
      assert.equal(reads, 5000);
      let iterations = 0;
      const stale = await catalog.search(shared, '', 'all', () => ++iterations < 2);
      assert.equal(stale, null, 'do not publish any partial matches on cancellation');
    } finally { r.dispose(); }
  });

  test('Proxy catalog: recheck a confirmed single hit after late measurements, group changes or newer choices', async () => {
    const r = runtime();
    try {
      const current = () => true;
      const pool = group('Euro', ['DIRECT', 'London', 'Berlin']);
      const query = { ...filter, hideTimeout: true, protocol: 'HTTP' };
      const catalog = (get = lookup) => new r.ProxyCatalog(query, [], get);
      const [item] = (await catalog().search([pool], 'eur', 'manual', current)).groups;
      assert.equal(item.canSelect, true);
      const valid = (fresh, g = pool, active = current) => fresh.stillMatches(item, g, 'eur', 'manual', active);
      assert.equal(await valid(catalog()), true);
      const measured = name => name === 'London' ? { ...lookup(name), delayMs: 22 } : lookup(name);
      assert.equal(await valid(catalog(measured)), false, 'no longer unique');
      assert.equal(await valid(catalog(), group('Renamed', pool.nodeNames)), false);
      assert.equal(await valid(catalog(), { ...pool, selectedName: 'London' }), false);
      assert.equal(await valid(catalog(), { ...pool, groupType: 'LoadBalance' }), false);
      assert.equal(await valid(catalog(), group('Euro', ['DIRECT', '東京'])), false);
      assert.equal(await valid(catalog(), pool, () => false), false);
    } finally { r.dispose(); }
  });

  test('Proxy catalog: skip unrelated refreshes, repaint live values and rerank only when membership or order changes', () => {
    const r = runtime();
    try {
      const cache = new r.ProxyRowCache();
      const entries = items.map(node => ({ ...node }));
      const current = group('Current', entries.map(item => item.name));
      const second = group('Other', ['Paris · B', 'London']);
      const input = {
        groups: [current, second], current, nodes: entries, favorites: [], filter: { ...filter },
        expanded: [], columns: 3, tab: true, delays: 0, sort: 'none', language: 'en_US', size: 'normal'
      };
      let reads = 0;
      const update = () => cache.update(input, name => {
        reads++;
        return input.nodes.find(node => node.name === name);
      });
      const first = update();
      assert.equal(first.tabCount, 5);
      assert.equal(first.layout.memberRow(current.id, '東京'), 1);
      for (let n = 0; n < 100; n++) {
        assert.equal(update(), null);
        entries[0].delayMs = n + 1;
        input.delays++;
        const repaint = update();
        assert.equal(repaint.layout, first.layout);
        assert.equal(repaint.layout.row(0).nodes[0].delayMs, n + 1);
      }
      assert.equal(reads, 5, 'delay ticks do not repeat the filter pass in default order');
      input.size = 'min';
      assert.equal(update().layout, first.layout);
      current.selectedName = '東京';
      assert.equal(update().layout.row(1).selected, '東京');
      input.sort = 'delay';
      assert.equal(update().layout.row(0).nodes[0].name, 'Paris · B');
      entries[0].delayMs = 2;
      input.delays++;
      assert.equal(update().layout.row(0).nodes[0].name, 'London');
      input.filter.hideTimeout = true;
      input.sort = 'none';
      assert.equal(update().tabCount, 5);
      entries[0].delayMs = -1;
      input.delays++;
      assert.equal(update().tabCount, 4);
      input.favorites = ['東京'];
      assert.equal(update().layout.row(0).nodes[0].name, '東京');
      input.tab = false;
      input.expanded = [second.id];
      const grouped = update().layout;
      assert.equal(grouped.memberRow(current.id, '東京'), -1);
      assert.equal(grouped.memberRow(second.id, 'Paris · B'), 2);
      input.expanded.push(current.id);
      assert.equal(update().layout.memberRow(current.id, '東京'), 1);
      input.nodes = entries.map(n => ({ ...n, delayMs: 999 }));
      assert.equal(update().layout.row(1).nodes[0].delayMs, 999);
      input.groups = [current, second].slice();
      assert.notEqual(update(), null);
      assert.equal(update(), null);
      cache.clear();
      assert.notEqual(update(), null);
    } finally { r.dispose(); }
  });
};
