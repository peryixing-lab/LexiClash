const assert = require('node:assert/strict');

module.exports = (test, runtime) => {
  const url = 'https://demo.test/subscribe?token=KEEP_PRIVATE';
  const yaml = [
    'proxies:', '  - {name: One, type: http, server: node.demo.test, port: 8090}',
    'proxy-groups:', '  - {name: Manual, type: select, proxies: [One]}',
    'rules:', '  - MATCH,DIRECT', ''
  ].join('\n');
  const fetch = async (r, header) => {
    r.httpState.response.result = yaml;
    r.httpState.response.header = header;
    const result = await r.controller.fetchSubscriptionFromUrl(url, 'direct', 0);
    assert.ok(result.ok, result.errorMessage);
    return result;
  };

  test('Subscription headers: quota is isolated from unrelated fields, supports case and whitespace, preserves zero', async () => {
    const r = runtime();
    try {
      const headers = {
        'X-Trace': 'upload=111; download=333; total=123; expire=666',
        'Set-Cookie': 'expire=444; total=456',
        'SuBsCrIpTiOn-UsErInFo': [' Upload = 0 ; Download = 123 , Total = 3072; Expire = 1900000000; other=456'],
        'PrOfIlE-UpDaTe-InTeRvAl': ' 6 '
      };
      const res = await fetch(r, headers);
      assert.deepEqual([res.uploadBytes, res.downloadBytes, res.totalBytes, res.expireTimestamp], [0, 123, 3072, 1900000000]);
      assert.equal(res.suggestedIntervalMinutes, 360);
      assert.equal(res.usageReported, true);
      assert.equal(res.usedChannel, 'direct');
      const missing = await fetch(r, { 'Set-Cookie': 'upload=321; total=777; expire=888' });
      assert.deepEqual([missing.uploadBytes, missing.downloadBytes, missing.totalBytes, missing.expireTimestamp], [0,0,0,0]);
      assert.equal(missing.usageReported, false);
      const zero = await fetch(r, { 'subscription-userinfo': 'total=120; upload=0; download=0' });
      assert.equal(zero.usageReported, true);
      assert.equal(r.httpState.requests.length, r.httpState.destroyed);
    } finally { r.dispose(); }
  });

  test('Subscription headers: malformed, enormous and ambiguous numbers cannot become quota or a schedule', async () => {
    const r = runtime();
    try {
      for (const interval of ['0', '2.5', 99999, '-1', '24 hours', '6\nx', ['1','2'], {}, null]) {
        const res = await fetch(r, { 'profile-update-interval': interval,
          'subscription-userinfo': 'myupload=100; download=-1; total=123oops; expire=1900000000000' });
        assert.equal(res.suggestedIntervalMinutes, undefined);
        assert.deepEqual([res.uploadBytes,res.downloadBytes,res.totalBytes,res.expireTimestamp], [0,0,0,0]);
      }
      const unsafe = await fetch(r, {
        'subscription-userinfo': 'upload=9007199254740991; download=1; total=9999999999999999'
      });
      assert.equal(unsafe.usageReported, false);
      assert.deepEqual([unsafe.uploadBytes,unsafe.downloadBytes,unsafe.totalBytes], [0,0,0]);
    } finally { r.dispose(); }
  });

  test('Subscription headers: optional provider name handles UTF-8 filenames and base64 without accepting private links', async () => {
    const r = runtime();
    try {
      const label = '测试订阅 · Central';
      const content = 'attachment; filename="fallback.yml"; filename*=UTF-8\'zh\'' + encodeURIComponent(label) + '.yaml';
      assert.equal((await fetch(r, { 'Content-Disposition': content })).suggestedLabel, label);
      assert.equal((await fetch(r, { 'Content-Disposition': 'attachment; filename="Sample name.yaml"' })).suggestedLabel, 'Sample name');
      const encoded = 'base64:' + Buffer.from('本地测试 🌐').toString('base64url');
      assert.equal((await fetch(r, { 'PROFILE-TITLE': encoded, 'Content-Disposition': content })).suggestedLabel, '本地测试 🌐');
      for (const bad of [url, 'password:KEEP_PRIVATE', '../path', 'user@private.org', 'a'.repeat(81),
        'bad\u202Etext', 'foo\nbar', 'base64:***', 'base64:' + Buffer.from(url).toString('base64')]) {
        const res = await fetch(r, { 'Profile-Title': bad });
        assert.equal(res.suggestedLabel, undefined, bad);
        assert.doesNotMatch(JSON.stringify(res), /KEEP_PRIVATE/);
      }
      assert.equal((await fetch(r, { 'Content-Disposition': 'attachment; filename*=UTF-8\'\'%GG' })).suggestedLabel, undefined);
    } finally { r.dispose(); }
  });

  test('Subscription headers: import, preview, manual sync and backups preserve local decisions and exact hints', async () => {
    const r = runtime();
    try {
      const s = r.store;
      const http = r.httpState;
      http.response.result = yaml;
      http.response.header = { 'Profile-Update-Interval': '6', 'Profile-Title': 'First',
        'Subscription-Userinfo': 'total=4000' };
      assert.equal(await s.addNewProfile('My local name', url, 'url', ''), '');
      const p = s.getCurrentProfile();
      assert.equal(p.label, 'My local name');
      assert.equal(p.autoUpdateIntervalMinutes, 1440);
      assert.equal(p.suggestedIntervalMinutes, 360);
      assert.equal(p.suggestedLabel, 'First');
      assert.equal(r.ProfileSummary.hasUsage(p), false);
      s.updateProfileSyncPolicy(p.id, 'direct', false, 720);
      http.response.header = { 'Profile-Update-Interval': '3', 'Profile-Title': 'Second',
        'Subscription-Userinfo': 'upload=0; download=0; total=4000' };
      const next = await s.previewSubscriptionAsync(p.id);
      const review = next.report;
      assert.equal(review.contentChanged, false);
      assert.equal(review.previous.hasUsage, false);
      assert.equal(review.next.hasUsage, true);
      assert.equal(review.previous.suggestedInterval, 360);
      assert.equal(review.next.suggestedInterval, 180);
      assert.equal(review.next.suggestedLabel, 'Second');
      assert.doesNotMatch(JSON.stringify(review), /KEEP_PRIVATE|demo\.test/);
      assert.equal(p.suggestedLabel, 'First');
      http.response.header = {};
      assert.equal(await next.apply(), '');
      assert.equal(http.requests.length, 2);
      assert.equal(p.autoUpdate, false);
      assert.equal(p.autoUpdateIntervalMinutes, 720);
      assert.equal(p.suggestedIntervalMinutes, 180);
      assert.equal(p.suggestedLabel, 'Second');
      assert.equal(p.label, 'My local name');
      assert.equal(s.useSuggestedInterval(p.id, 360), false);
      assert.equal(s.useSuggestedInterval('missing', 180), false);
      p.isUpdating = true;
      assert.equal(s.useSuggestedInterval(p.id, 180), false);
      p.isUpdating = false;
      assert.equal(s.useSuggestedInterval(p.id, 180), true);
      assert.equal(p.updateChannel, 'direct');
      assert.equal(p.autoUpdate, true);
      assert.equal(p.autoUpdateIntervalMinutes, 180);
      assert.equal(r.ProfileSummary.nextSync(p), p.lastUpdatedTimestamp + 180 * 60000);
      assert.equal(http.requests.length, 2, 'opting in never triggers extra fetches');
      const backup = await s.exportBackupContentAsync();
      assert.equal(await s.syncProfileById(p.id), '');
      assert.equal(p.autoUpdateIntervalMinutes, 180);
      assert.equal(p.suggestedIntervalMinutes, undefined);
      assert.equal(p.suggestedLabel, undefined);
      assert.equal(r.ProfileSummary.hasUsage(p), false);
      assert.equal(await s.restoreBackupContentAsync(backup), '');
      assert.equal(s.getCurrentProfile().suggestedLabel, 'Second');
      assert.equal(s.getCurrentProfile().suggestedIntervalMinutes, 180);
      assert.equal(s.getCurrentProfile().autoUpdateIntervalMinutes, 180);
      assert.equal(s.getCurrentProfile().usageReported, true);
    } finally { r.dispose(); }
  });
};
