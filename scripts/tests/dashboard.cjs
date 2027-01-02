const assert = require('node:assert/strict');

module.exports = (test, runtime) => {
  const now = new Date(2027, 0, 1, 9, 30).getTime();
  const name = '/sandbox/yueying-usage.json';

  test('Quick switch: only visible, selectable groups, deduplicated members and matching favorites', () => {
    const r = runtime();
    try {
      const base = { id: 'g1', name: 'Main', groupType: 'Selector', hidden: false,
        selectedName: 'North', nodeNames: ['North', 'West', 'West', 'Lake', 'Hill'] };
      const s = r.store;
      s.currentProfileId = 'p';
      s.currentGroupId = 'hidden';
      s.proxyGroups = [
        { ...base, id: 'hidden', hidden: true }, { ...base, id: 'balance', groupType: 'LoadBalance' },
        { ...base, id: 'auto', groupType: 'URLTest' }, { ...base, id: 'empty', nodeNames: [] }, base
      ];
      s.favoriteNodeNames = ['Absent', 'Lake', 'West'];
      assert.equal(s.quickGroup(), base);
      s.currentGroupId = 'auto';
      assert.equal(s.quickGroup().id, 'auto');
      s.chainConnected = true;
      assert.equal(s.quickGroup(), undefined);
      assert.deepEqual(Array.from(s.quickChoices(base, 'all', '')), ['Lake', 'West', 'North', 'Hill']);
      assert.deepEqual(Array.from(s.quickChoices(base, 'favorites', ' wE ')), ['West']);
      for (const i of [0, 1, 3]) assert.equal(s.quickChoices(s.proxyGroups[i], 'all', '').length, 0);
      assert.equal(r.httpState.requests.length, 0);
    } finally { r.dispose(); }
  });

  test('Quick switch: successful picks are reversible within their profile and group, stale nodes disappear', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const source = [
        'proxies:',
        '  - {name: North, type: http, server: 127.0.0.1, port: 8081}',
        '  - {name: Lake, type: http, server: 127.0.0.1, port: 8082}',
        'proxy-groups:',
        '  - {name: Main, type: select, proxies: [North, Lake]}',
        '  - {name: Other, type: select, proxies: [Lake, North]}',
        'rules:', '  - MATCH,Main', ''
      ].join('\n');
      assert.equal(await s.addNewProfile('QA', '', 'file', source), '');
      const group = s.quickGroup();
      const profile = s.currentProfileId;
      const recent = () => Array.from(s.quickChoices(s.quickGroup(), 'recent', ''));
      assert.notEqual(await s.selectProxyInGroup(group.id, 'Missing'), '');
      assert.deepEqual(recent(), []);
      assert.equal(await s.selectProxyInGroup(group.id, 'Lake'), '');
      assert.deepEqual(recent(), ['Lake', 'North']);
      assert.deepEqual(Array.from(s.quickChoices(s.proxyGroups[1], 'recent', '')), []);
      assert.equal(await s.selectProxyInGroup(group.id, 'North'), '');
      assert.deepEqual(recent(), ['North', 'Lake']);
      s.currentProfileId = 'other';
      assert.deepEqual(recent(), []);
      s.currentProfileId = profile;
      assert.deepEqual(Array.from(s.quickChoices({ ...s.quickGroup(), nodeNames: ['Lake'] }, 'recent', '')), ['Lake']);
      assert.doesNotMatch(await s.exportBackupContentAsync(), /quickNodes|recentChoices/);
      assert.equal(s.isRunning, false);
      assert.equal(r.httpState.requests.length, 0);
      s.removeProfileData(profile);
      assert.deepEqual(Array.from(s.quickChoices(group, 'recent', '')), []);
    } finally { r.dispose(); }
  });

  test('Usage: new sessions, cold attaches, foreground gaps, resets and bad readings never replay totals', () => {
    const r = runtime();
    try {
      const usage = new r.LocalUsage();
      usage.open('/sandbox', now);
      assert.equal(usage.report().today.recorded, false);
      usage.begin('started', now);
      usage.record('started', now + 1000, 12, 88);
      usage.record('started', now + 2000, 17, 100);
      assert.equal(usage.report().monthTotal, 117);
      usage.begin('started', now + 2000);
      usage.record('started', now + 600000, 210, 890);
      assert.equal(usage.report().monthTotal, 1100);
      usage.record('started', now + 601000, 1, 2);
      usage.record('started', now + 602000, -2, 3);
      usage.record('started', now + 603000, 4, Number.NaN);
      usage.record('started', now + 604000, 10, 20);
      assert.equal(usage.report().monthTotal, 1127);
      usage.record('cold', now + 606000, 100000, 200000);
      usage.record('cold', now + 607000, 100010, 200040);
      assert.equal(usage.report().monthTotal, 1177);
      usage.record('cold', now + 590000, 100020, 200050);
      usage.record('cold', now + 591000, 100021, 200051);
      assert.equal(usage.report().monthTotal, 1179);
      const copy = usage.report();
      copy.today.upload = 999;
      assert.equal(usage.report().monthTotal, 1179);
    } finally { r.dispose(); }
  });

  test('Usage: local weeks cross years and daylight changes, gap across midnight is not allocated', () => {
    const r = runtime();
    try {
      const u = new r.LocalUsage();
      const midnight = new Date(2027, 0, 1).getTime();
      u.open('/sandbox', midnight - 3000);
      u.begin('a', midnight - 3000);
      u.record('a', midnight - 1000, 100, 200);
      u.record('a', midnight + 1000, 102, 205);
      assert.equal(u.report().monthTotal, 7);
      assert.deepEqual(Array.from(u.report().week, x => x.date),
        ['2026-12-26', '2026-12-27', '2026-12-28', '2026-12-29', '2026-12-30', '2026-12-31', '2027-01-01']);
      assert.equal(u.report().week[5].upload, 100);
      assert.equal(u.report().today.download, 5);
      assert.equal(r.LocalUsage.sum(u.report().week).download, 205);
      const tomorrow = new Date(2027, 0, 2, 9).getTime();
      u.record('a', tomorrow, 10000, 20000);
      assert.equal(u.report().today.recorded, false);
      u.record('a', tomorrow + 1000, 10000, 20000);
      assert.equal(u.report().today.recorded, true);
      assert.equal(u.report().monthTotal, 7);
      u.rollDay(new Date(2027, 2, 16, 0, 1).getTime());
      assert.equal(u.report().week[0].date, '2027-03-10');
      u.rollDay(new Date(2027, 10, 9, 0, 1).getTime());
      assert.equal(u.report().week[0].date, '2027-11-03');
      assert.equal(u.report().monthTotal, 0);
      assert.equal(JSON.parse(r.disk.get(name)).days.length, 0);
    } finally { r.dispose(); }
  });

  test('Usage: only day aggregates and the reminder are stored, with throttled writes and a background flush', async () => {
    let writes = 0;
    const r = runtime({ vpnHooks: { onRename: (_, file) => { if (file === name) { writes++; } } } });
    try {
      const s = r.store;
      s.beginTrafficSession('my-session');
      const start = Date.now();
      for (let i = 1; i <= 65; i++) {
        s.updateTraffic('my-session', start + i * 1000, { uploadTotal: i, downloadTotal: i * 2, connections: [] });
      }
      assert.equal(writes, 2);
      s.setAppInForeground(false);
      assert.equal(writes, 3);
      const file = JSON.parse(r.disk.get(name));
      assert.deepEqual(Object.keys(file).sort(), ['days', 'limitGB', 'version']);
      assert.deepEqual(Object.keys(file.days[0]).sort(), ['date', 'download', 'upload']);
      assert.equal(file.days[0].upload, 65);
      assert.equal(file.days[0].download, 130);
      assert.equal(s.setMonthlyUsageLimit(1.5), true);
      assert.doesNotMatch(await s.exportBackupContentAsync(), /monthTotal|limitGB|localUsage|my-session/);
      const resumed = new r.LocalUsage();
      resumed.open('/sandbox', start + 70000);
      assert.equal(resumed.report().limitGB, 1.5);
      resumed.record('my-session', start + 70000, 70, 140);
      assert.equal(resumed.report().monthTotal, 195);
      resumed.record('my-session', start + 71000, 71, 142);
      assert.equal(resumed.report().monthTotal, 198);
      assert.equal(s.clearLocalUsage(), true);
      assert.equal(s.usageReport().monthTotal, 0);
      assert.equal(s.usageReport().limitGB, 1.5);
      assert.equal(s.totalDownloadBytes, 130);
      s.updateTraffic('my-session', start + 74000, { uploadTotal: 110, downloadTotal: 220, connections: [] });
      s.updateTraffic('my-session', start + 75000, { uploadTotal: 111, downloadTotal: 225, connections: [] });
      assert.equal(s.usageReport().monthTotal, 6);
    } finally { r.dispose(); }
  });

  test('Usage: valid limits, exact 80% and 100% thresholds, disabled reminders and 31 calendar days', () => {
    const r = runtime();
    try {
      const { LocalUsage: U } = r;
      for (const bad of ['NaN', ' ', '0', '-1', '4e2', '1.02', '1,2.3', '10000.1']) {
        assert.equal(U.parseLimit(bad), -1);
      }
      for (const value of ['0.1', '1', '50', '10000', '0,5']) {
        assert.equal(U.parseLimit(value), Number(value.replace(',', '.')));
      }
      const u = new U();
      u.open('/sandbox', now);
      assert.equal(u.setLimit(0.001, now), false);
      assert.equal(u.setLimit(5, now), true);
      u.begin('count', now);
      for (const [i, value, pct] of [[1, 4 * U.GB - 1, 79], [2, 4 * U.GB, 80], [3, 5 * U.GB, 100], [4, 6 * U.GB, 120]]) {
        u.record('count', now + 1000 * i, value, 0);
        assert.equal(U.percent(u.report()), pct);
      }
      assert.equal(u.setLimit(0, now), true);
      assert.equal(U.percent(u.report()), 0);
      for (let i = 2; i <= 41; i++) {
        const at = new Date(2027, 0, i, 10).getTime();
        u.begin('day' + i, at);
        u.record('day' + i, at + 1000, i, i * 2);
      }
      u.flush(new Date(2027, 1, 10, 11).getTime());
      const days = JSON.parse(r.disk.get(name)).days;
      assert.equal(days.length, 31);
      assert.equal(days[0].date, '2027-01-11');
      assert.equal(days.at(-1).date, '2027-02-10');
      assert.equal(u.report().month.length, 10);
    } finally { r.dispose(); }
  });

  test('Usage: failed atomic writes keep saved settings and counters, corrupted input needs explicit clearing', () => {
    let fail = false;
    const r = runtime({ vpnHooks: { onRename: (_, file) => { if (file === name && fail) throw Error('Storage full'); } } });
    try {
      const u = new r.LocalUsage();
      u.open('/sandbox', now);
      u.begin('start', now);
      u.record('start', now + 1000, 7, 4);
      assert.equal(u.setLimit(3.5, now + 1500), true);
      const saved = r.disk.get(name);
      fail = true;
      assert.equal(u.setLimit(6, now + 1600), false);
      assert.equal(u.clear(now + 1800), false);
      assert.equal(u.report().storageIssue, true);
      assert.equal(u.report().limitGB, 3.5);
      assert.equal(u.report().monthTotal, 11);
      assert.equal(r.disk.get(name), saved);
      fail = false;
      const bytes = { date: '2027-01-01', upload: 10, download: 20 };
      for (const bad of ['{', 'x'.repeat(16385), '{"version":2,"days":[],"limitGB":1}',
        ...[[{ ...bytes, upload: -1 }], [{ ...bytes, date: '2027-02-31' }], [bytes, bytes]]
          .map(days => JSON.stringify({ version: 1, limitGB: 2, days }))]) {
        r.disk.set(name, bad);
        u.open('/sandbox', now);
        assert.equal(u.report().storageIssue, true);
        u.begin('t', now);
        u.record('t', now + 1000, 4, 8);
        assert.equal(u.setLimit(1, now), false);
        assert.equal(r.disk.get(name), bad);
        assert.equal(u.clear(now), true);
        assert.equal(u.report().storageIssue, false);
        assert.equal(u.report().monthTotal, 0);
      }
    } finally { r.dispose(); }
  });
};
