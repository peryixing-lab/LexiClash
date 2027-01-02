const assert = require('node:assert/strict');

module.exports = (test, runtime, mmdb) => {
  test('File writes: incomplete UTF-8 state or credentials never replace the last complete file, then retry', () => {
    const statePath = '/sandbox/yueying-state.json';
    const credPath = '/sandbox/webdav-creds.json';
    let interrupted = false;
    const r = runtime({ vpnHooks: {
      shortWrite: (file, text) => {
        if (interrupted && [statePath + '.tmp', credPath + '.tmp'].includes(file)) return text.length;
      }
    } });
    try {
      const s = r.store;
      s.themeMode = 'dark';
      s.saveWebdavSettings('https://example.invalid', '名字', '旧值', '存档', false);
      s.persistState();
      const prior = r.disk.get(statePath);
      const credentials = r.disk.get(credPath);
      assert.ok(prior.includes('名字'));
      assert.ok(credentials.includes('旧值'));
      s.themeMode = 'light';
      interrupted = true;
      assert.equal(s.saveWebdavSettings('https://other.invalid', '另一个用户', '新值🔖', '存档', false), false);
      assert.equal(s.getWebdavConfig().username, '名字');
      assert.equal(s.getWebdavConfig().password, '旧值');
      s.persistState();
      assert.match(s.repository.errorMessage, /写入不完整/);
      assert.equal(r.disk.get(statePath), prior);
      assert.equal(r.disk.get(credPath), credentials);
      assert.equal(r.disk.has(statePath + '.tmp'), false);
      assert.equal(r.disk.has(credPath + '.tmp'), false);
      interrupted = false;
      s.webdavBackups = ['from-old-account.json'];
      assert.equal(s.saveWebdavSettings('https://example.invalid', '名字', '新值🔖', '存档', false), true);
      assert.equal(s.webdavBackups.length, 0);
      s.persistState();
      assert.equal(JSON.parse(r.disk.get(statePath)).themeMode, 'light');
      assert.ok(!r.disk.get(statePath).includes('新值'));
      assert.equal(JSON.parse(r.disk.get(credPath)).password, '新值🔖');
      assert.equal(s.repository.errorMessage, '');
    } finally { r.dispose(); }
  });

  test('File writes: short core staging bypasses native validation and a partial GeoData file cannot replace a valid one', async () => {
    const original = mmdb(80);
    const prefix = mmdb(110);
    const full = Buffer.concat([prefix, Buffer.alloc(512)]);
    const r = runtime({ loaded: true, vpnHooks: {
      shortWrite: file => {
        if (file.endsWith('.yaml')) return 0;
        if (file.includes('.download.')) return prefix.length;
      },
      httpHandler: () => ({ responseCode: 200, result: full.buffer.slice(full.byteOffset, full.byteOffset + full.byteLength) })
    } });
    try {
      const error = r.controller.execute('config.validate', JSON.stringify({ yaml: 'mode: rule\nrules: [MATCH,DIRECT]' }));
      assert.match(error, /写入不完整/);
      assert.equal(r.calls.some(x => x.method === 'config.validate'), false);
      assert.equal(Array.from(r.disk.keys()).some(x => x.endsWith('.yaml')), false);
      r.disk.set('/sandbox/geoip.metadb', original);
      await assert.rejects(r.GeoDataAssets.downloadAndReplaceAsset('/sandbox', 'geoip'), /写入不完整/);
      assert.deepEqual(r.disk.get('/sandbox/geoip.metadb'), original);
      assert.equal(Array.from(r.disk.keys()).some(x => x.includes('.download.')), false);
    } finally { r.dispose(); }
  });

  test('File writes: large picker exports keep exact multibyte text over short writes and refuse invalid lengths', async () => {
    const chunks = [];
    let maximum = 0, closed = 0;
    const hooks = {
      chooseLogFile: () => ['/output'],
      writeFileChunk: (_, bytes) => {
        maximum = Math.max(maximum, bytes.length);
        const next = Math.min(bytes.length, 3101);
        chunks.push(bytes.slice(0, next));
        return next;
      },
      onFileClosed: () => { closed++; }
    };
    const r = runtime({ vpnHooks: hooks });
    try {
      const text = '☁ 文件 🌈\r\n'.repeat(40000);
      assert.equal(await r.LocalLogExport.save({}, text, false, true), 'saved');
      assert.equal(Buffer.concat(chunks).toString('utf8'), text);
      assert.ok(maximum <= 262144);
      for (const invalid of [-1, 0, 9999, 0.1, NaN]) {
        hooks.writeFileChunk = () => invalid;
        assert.equal(await r.LocalLogExport.save({}, 'file', true, true), 'failed');
      }
      assert.equal(closed, 6);
    } finally { r.dispose(); }
  });
};
