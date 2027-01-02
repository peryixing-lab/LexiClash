/* Host lifecycle tests; real media processing is validated separately on device. */
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const ts = require(process.env.LEXI_TYPESCRIPT_PATH || '/Applications/DevEco-Studio.app/Contents/tools/hvigor/hvigor/node_modules/typescript');
const root = path.resolve(__dirname, '..');
const cases = [];
const test = (name, run) => cases.push({ name, run });
function deferred() { let resolve; const promise = new Promise(r => { resolve = r; }); return { promise, resolve }; }

function runtime(hooks = {}) {
  const files = new Map([['file:///input.mp4', { size: 10000, valid: true }]]);
  const handles = new Map();
  const handleModes = new Map();
  const cache = new Map();
  const calls = { clip: [], tasks: [], stopped: [], order: [], notifications: [], saved: [], cancelled: false };
  const context = { filesDir: '/sandbox', cacheDir: '/cache', abilityInfo: { bundleName: 'com.lovexjy.lexiclash', name: 'EntryAbility' },
    resourceManager: { getRawFileContent: async () => new Uint8Array(64) } };
  let nextFd = 10;
  const locate = input => typeof input === 'number' ? handles.get(input) : input;
  const fileIo = {
    OpenMode: { READ_ONLY: 0, WRITE_ONLY: 1, READ_WRITE: 2, CREATE: 4, TRUNC: 8 },
    open: async (name, mode) => {
      if (!files.has(name) || (mode & 8)) files.set(name, { size: 0, valid: false });
      const fd = nextFd++; handles.set(fd, name); handleModes.set(fd, mode); return { fd };
    },
    close: async file => {
      const fd = typeof file === 'number' ? file : file.fd;
      handles.delete(fd); handleModes.delete(fd);
    },
    statSync: input => ({ size: files.get(locate(input)).size }),
    accessSync: name => files.has(name), mkdirSync: name => files.set(name, { size: 0 }),
    write: async (fd, data) => files.set(locate(fd), { size: data.byteLength, valid: true }),
    renameSync: (from, to) => { files.set(to, files.get(from)); files.delete(from); },
    unlinkSync: name => files.delete(name),
    copyFile: async (from, to) => { calls.saved.push(locate(to)); files.set(locate(to), files.get(locate(from))); }
  };
  const metadata = { durationMs: 20000, width: 1280, height: 720, rotation: 0, actualStartMs: 0, actualEndMs: 0,
    hasAudio: hooks.hasAudio !== undefined ? hooks.hasAudio : true };
  const native = {
    probeVideo: async fd => {
      assert.ok(handles.has(fd));
      if (!files.get(locate(fd)).valid) throw Error('File was not finalized');
      return { ...metadata };
    },
    clipVideo: async (input, output, start, end) => {
      // OH_AVMuxer_Create requires O_RDWR on destination fd.
      assert.ok((handleModes.get(output) & fileIo.OpenMode.READ_WRITE) !== 0, 'clipVideo output fd must be opened READ_WRITE');
      calls.clip.push({ input, output, start, end });
      calls.cancelled = false;
      if (hooks.clipGate) await hooks.clipGate.promise;
      if (calls.cancelled) throw Error('导出已取消');
      files.set(locate(output), { size: 5000, valid: true });
      return { ...metadata, actualStartMs: Math.ceil(start / 2000) * 2000, actualEndMs: end };
    },
    cancelVideoClip: () => { calls.cancelled = true; }, getVideoClipProgress: () => 50
  };
  const media = {
    ContainerFormatType: { CFT_MPEG_4: 'mp4' },
    CodecMimeType: { VIDEO_AVC: 'video/avc', AUDIO_AAC: 'audio/mp4a-latm' },
    AVImageQueryOptions: { AV_IMAGE_QUERY_NEXT_SYNC: 0, AV_IMAGE_QUERY_CLOSEST_SYNC: 2 },
    createAVImageGenerator: async () => ({
      fdSrc: null,
      fetchFrameByTime: async () => ({ release() {} }),
      release: async () => {}
    }),
    createAVTranscoder: async () => {
      if (hooks.transcoder801) {
        const err = new Error('Capability not supported');
        err.code = 801;
        throw err;
      }
      const handlers = {};
      const transcoder = {
        on: (event, handler) => { handlers[event] = handler; },
        prepare: async config => {
          assert.ok((handleModes.get(transcoder.fdDst) & fileIo.OpenMode.READ_WRITE) !== 0, 'AVTranscoder fdDst must be opened READ_WRITE');
          calls.config = config;
          if (hooks.prepareFails) throw Error('Unsupported media');
          if (hooks.prepare801) {
            const err = new Error('Capability not supported');
            err.code = 801;
            throw err;
          }
        },
        start: async () => {
          calls.order.push('start');
          if (hooks.encodingStarted) hooks.encodingStarted.resolve();
          if (!hooks.holdEncoding) queueMicrotask(() => {
            handlers.progressUpdate?.(75); files.set(locate(transcoder.fdDst), { size: 4096, valid: false }); handlers.complete();
          });
        },
        cancel: async () => { calls.order.push('cancel'); },
        release: async () => {
          calls.order.push('release');
          if (hooks.releaseFails) throw Error('Media release failed');
          const name = locate(transcoder.fdDst);
          if (files.has(name)) files.get(name).valid = true;
        }
      };
      return transcoder;
    }
  };
  class MockContinuousTaskRequest {
    async checkSpecialScenarioAuth() { if (hooks.firstAuth) throw Error('Not authorized yet'); return 4; }
    requestAuthFromUser(_ctx, callback) { calls.order.push('auth'); callback(hooks.denyAuth ? 2 : 3); }
  }
  if (hooks.api26Auth) {
    MockContinuousTaskRequest.prototype.checkSpecialScenarioAuthResult = async () => {
      calls.order.push('check-result');
      return hooks.firstAuth ? 1 : 4;
    };
    MockContinuousTaskRequest.prototype.requestAuthFromUserByDialog = (_ctx, callback) => {
      if (hooks.dialogThrows) { throw Error('Dialog unavailable'); }
      calls.order.push('dialog-auth');
      callback(hooks.denyAuth ? 2 : 3);
    };
  }
  const backgroundTaskManager = {
    BackgroundTaskMode: { MODE_SPECIAL_SCENARIO_PROCESSING: 13 },
    BackgroundTaskSubmode: { SUBMODE_MEDIA_PROCESS_NORMAL_NOTIFICATION: 9 },
    UserAuthResult: { NOT_DETERMINED: 1, DENIED: 2, GRANTED_ONCE: 3, GRANTED_ALWAYS: 4 },
    ContinuousTaskRequest: MockContinuousTaskRequest,
    on() {}, off() {},
    startBackgroundRunning: async (_ctx, request) => { calls.tasks.push(request); return { continuousTaskId: 777 }; },
    stopBackgroundRunning: async (_ctx, id) => { calls.stopped.push(id); }
  };
  const kits = {
    '@kit.CoreFileKit': { fileIo, fileUri: { getUriFromPath: file => 'file://' + file }, picker: { DocumentViewPicker: class {
      async select() { return ['file:///input.mp4']; }
      async save() { return ['file:///chosen.mp4']; }
    } } },
    '@kit.ImageKit': { image: {} },
    '@kit.MediaLibraryKit': { photoAccessHelper: { PhotoViewPicker: class { async select() { return { photoUris: ['file:///input.mp4'] }; } }, PhotoViewMIMETypes: { VIDEO_TYPE: 'video/*' } } },
    '@kit.MediaKit': { media }, '@kit.BackgroundTasksKit': { backgroundTaskManager }, '@kit.BasicServicesKit': {},
    '@kit.AbilityKit': {
      abilityAccessCtrl: { GrantStatus: { PERMISSION_GRANTED: 0 }, createAtManager: () => ({ checkAccessToken: async () => hooks.permission ? 0 : -1 }) },
      bundleManager: { BundleFlag: { GET_BUNDLE_INFO_WITH_APPLICATION: 1 }, getBundleInfoForSelf: async () => ({ appInfo: { accessTokenId: 1 } }) },
      wantAgent: { OperationType: { START_ABILITY: 1 }, WantAgentFlags: { UPDATE_PRESENT_FLAG: 1 }, getWantAgent: async info => info }
    }, 'libvideo_editor.so': native
  };
  const canIUse = cap => {
    if (hooks.noMediaCore && cap === 'SystemCapability.Multimedia.Media.Core') return false;
    if (hooks.noTranscoder && cap === 'SystemCapability.Multimedia.Media.AVTranscoder') return false;
    if (hooks.noRemux && (cap === 'SystemCapability.Multimedia.Media.Spliter' || cap === 'SystemCapability.Multimedia.Media.Muxer')) return false;
    return true;
  };
  function load(name) {
    if (cache.has(name)) return cache.get(name).exports;
    const module = { exports: {} }; cache.set(name, module);
    const source = fs.readFileSync(path.join(root, 'entry/src/main/ets/core', name + '.ets'), 'utf8');
    const compiled = ts.transpileModule(source, { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 } });
    const requireMock = specifier => {
      if (kits[specifier]) return kits[specifier];
      if (specifier === './RuntimeDiagnostics') return { RuntimeDiagnostics: { record() {} } };
      if (specifier.startsWith('./')) return load(specifier.slice(2));
      throw Error('Unmocked import: ' + specifier);
    };
    vm.runInNewContext(compiled.outputText, { module, exports: module.exports, require: requireMock, console,
      setTimeout, clearTimeout, setInterval, clearInterval, canIUse }, { filename: name + '.ets' });
    return module.exports;
  }
  const { VideoEditingModel: model } = load('VideoEditingModel');
  const { VideoEditorService } = load('VideoEditorService');
  return { model, service: VideoEditorService.getInstance(), calls, files, handles, context };
}
const options = { startMs: 2000, endMs: 12000, quality: '720p', background: false };

test('Trim validation rejects missing media, out-of-bounds and sub-second selections', async () => {
  const r = runtime();
  assert.match(r.model.validate(r.model.emptySource(), options), /选择/);
  const source = await r.service.openSource('file:///input.mp4', 'Example');
  for (const range of [{ startMs: -1 }, { startMs: NaN }, { endMs: 30000 }, { startMs: 11900 }, { endMs: Infinity }]) {
    assert.ok(r.model.validate(source, { ...options, ...range }));
  }
  assert.equal(r.model.validate(source, options), '');
  assert.equal(r.model.time(62500), '01:02.5');
  assert.equal(r.model.time(59999), '01:00.0');
});
test('Resolution choices preserve orientation, use even dimensions, and never upscale', async () => {
  const r = runtime();
  const source = await r.service.openSource('file:///input.mp4', 'Example');
  assert.deepEqual({ ...r.model.dimensions({ ...source, width: 1920, height: 1080 }, '720p') }, { width: 1280, height: 720 });
  assert.deepEqual({ ...r.model.dimensions({ ...source, width: 1080, height: 1920 }, '720p') }, { width: 720, height: 1280 });
  assert.deepEqual({ ...r.model.dimensions({ ...source, width: 640, height: 480 }, '1080p') }, { width: 640, height: 480 });
});
test('A completed file is published only after the encoder releases and a media probe succeeds', async () => {
  const r = runtime(); await r.service.openSource('file:///input.mp4', 'Example');
  await r.service.exportVideo(r.context, options);
  const state = r.service.snapshot();
  assert.equal(state.phase, 'completed'); assert.equal(state.outputBytes, 4096);
  assert.equal(state.actualStartMs, 2000); assert.equal(state.actualEndMs, 12000);
  assert.ok(r.files.get(state.outputPath).valid);
  assert.equal(r.calls.tasks.length, 0); assert.equal(r.handles.size, 0);
  assert.ok(![...r.files.keys()].some(name => /temporary|partial/.test(name)));
  assert.equal(await r.service.saveOutput(r.context), true); assert.deepEqual(r.calls.saved, ['file:///chosen.mp4']);
});
test('Devices without AVTranscoder export directly via lossless MP4 remux', async () => {
  const r = runtime({ noTranscoder: true });
  assert.equal(r.service.supportsTranscode(), false);
  await r.service.openSource('file:///input.mp4', 'Example');
  await r.service.exportVideo(r.context, options);
  const state = r.service.snapshot();
  assert.equal(state.phase, 'completed');
  assert.equal(state.remuxOnly, true);
  assert.equal(state.outputBytes, 5000);
  assert.equal(r.calls.clip.length, 1);
  assert.equal(r.calls.order.length, 0);
  assert.equal(r.handles.size, 0);
  assert.ok(![...r.files.keys()].some(name => /temporary|partial/.test(name)));
});
test('Missing Media.Core skips thumbnail generation and preserves the lossless export path', async () => {
  const r = runtime({ noMediaCore: true });
  assert.equal(await r.service.createThumbnail('file:///input.mp4'), null);
  assert.equal(r.service.supportsTranscode(), false);
  await r.service.openSource('file:///input.mp4', 'Example');
  await r.service.exportVideo(r.context, options);
  assert.equal(r.service.snapshot().phase, 'completed');
  assert.equal(r.service.snapshot().remuxOnly, true);
  assert.equal(r.handles.size, 0);
});
test('An 801 error during transcoder creation releases files and exports the remuxed clip', async () => {
  const r = runtime({ transcoder801: true });
  await r.service.openSource('file:///input.mp4', 'Example');
  await r.service.exportVideo(r.context, options);
  assert.equal(r.service.snapshot().phase, 'completed');
  assert.equal(r.service.snapshot().remuxOnly, true);
  assert.equal(r.handles.size, 0);
});
test('Runtime AVTranscoder 801 capability error falls back cleanly to lossless remux', async () => {
  const r = runtime({ prepare801: true });
  await r.service.openSource('file:///input.mp4', 'Example');
  await r.service.exportVideo(r.context, options);
  const state = r.service.snapshot();
  assert.equal(state.phase, 'completed');
  assert.equal(state.remuxOnly, true);
  assert.equal(state.outputBytes, 5000);
  assert.equal(r.handles.size, 0);
});
test('Silent videos omit audio transcoding parameters and local file picker loads sources', async () => {
  const r = runtime({ hasAudio: false });
  const chosen = await r.service.chooseVideoFile(r.context);
  assert.equal(chosen.name, 'input.mp4');
  assert.equal(chosen.hasAudio, false);
  await r.service.exportVideo(r.context, options);
  assert.equal(r.service.snapshot().phase, 'completed');
  assert.equal(r.calls.config.audioCodec, undefined);
  assert.equal(r.calls.config.audioBitrate, undefined);
});
test('Background export without the ACL fails honestly before any media job starts', async () => {
  const r = runtime(); await r.service.openSource('file:///input.mp4', 'Example');
  await r.service.exportVideo(r.context, { ...options, background: true });
  assert.equal(r.service.snapshot().phase, 'failed'); assert.match(r.service.snapshot().message, /尚未授权/);
  assert.equal(r.calls.clip.length, 0); assert.equal(r.calls.tasks.length, 0); assert.equal(r.handles.size, 0);
});
test('Authorized export requests the media-processing subtype and releases only its own task', async () => {
  const r = runtime({ permission: true, firstAuth: true }); await r.service.openSource('file:///input.mp4', 'Example');
  await r.service.exportVideo(r.context, { ...options, background: true });
  assert.equal(r.service.snapshot().phase, 'completed');
  assert.deepEqual(Array.from(r.calls.tasks[0].backgroundTaskModes), [13]);
  assert.deepEqual(Array.from(r.calls.tasks[0].backgroundTaskSubmodes), [9]);
  assert.ok(r.calls.order.includes('auth')); assert.deepEqual(r.calls.stopped, [777]);
});
test('A denied user authorization cannot become a background task or a completed video', async () => {
  const r = runtime({ permission: true, firstAuth: true, denyAuth: true }); await r.service.openSource('file:///input.mp4', 'Example');
  await r.service.exportVideo(r.context, { ...options, background: true });
  assert.equal(r.service.snapshot().phase, 'failed'); assert.equal(r.calls.tasks.length, 0); assert.equal(r.calls.clip.length, 0);
});
test('Backgrounding a foreground-only export cancels it, closes handles and removes partial files', async () => {
  const gate = deferred(); const r = runtime({ clipGate: gate }); await r.service.openSource('file:///input.mp4', 'Example');
  const exporting = r.service.exportVideo(r.context, options);
  while (r.calls.clip.length === 0) await new Promise(resolve => setImmediate(resolve));
  r.service.onAppBackground(); gate.resolve(); await exporting;
  assert.equal(r.service.snapshot().phase, 'cancelled'); assert.match(r.service.snapshot().message, /前台/);
  assert.equal(r.handles.size, 0); assert.ok(![...r.files.keys()].some(name => /temporary|partial|LexiClip/.test(name)));
});
test('Cancelling the encoder waits for cancellation before release and never publishes a result', async () => {
  const started = deferred(); const r = runtime({ holdEncoding: true, encodingStarted: started });
  await r.service.openSource('file:///input.mp4', 'Example');
  const exporting = r.service.exportVideo(r.context, options); await started.promise;
  r.service.cancel(); await exporting;
  assert.equal(r.service.snapshot().phase, 'cancelled'); assert.equal(r.service.snapshot().outputUri, '');
  assert.deepEqual(r.calls.order, ['start', 'cancel', 'release']); assert.equal(r.handles.size, 0);
});
test('Encoder preparation or release failures still close every file and stop background protection', async () => {
  for (const failure of ['prepareFails', 'releaseFails']) {
    const r = runtime({ permission: true, [failure]: true }); await r.service.openSource('file:///input.mp4', 'Example');
    await r.service.exportVideo(r.context, { ...options, background: true });
    assert.equal(r.service.snapshot().phase, 'failed'); assert.equal(r.handles.size, 0);
    assert.deepEqual(r.calls.stopped, [777]); assert.ok(![...r.files.keys()].some(name => /temporary|partial/.test(name)));
  }
});
test('API 26 export background auth prefers checkSpecialScenarioAuthResult and requestAuthFromUserByDialog', async () => {
  const r = runtime({ permission: true, firstAuth: true, api26Auth: true });
  await r.service.openSource('file:///input.mp4', 'Example');
  await r.service.exportVideo(r.context, { ...options, background: true });
  assert.equal(r.service.snapshot().phase, 'completed');
  assert.ok(r.calls.order.includes('check-result'));
  assert.ok(r.calls.order.includes('dialog-auth'));
  assert.ok(!r.calls.order.includes('auth'));
  assert.deepEqual(r.calls.stopped, [777]);
});

(async () => {
  let failed = 0;
  for (const entry of cases) {
    try { await entry.run(); console.log('PASS ' + entry.name); }
    catch (error) { failed++; console.error('FAIL ' + entry.name + '\n' + error.stack); }
  }
  console.log(`${cases.length - failed}/${cases.length} passed (host lifecycle; media APIs mocked)`);
  process.exitCode = failed ? 1 : 0;
})();
