/* Host-side regression tests for pure ArkTS logic. Kits/native calls are explicit test doubles;
 * these tests do not claim to verify device VPN or real proxy traffic. Run: node scripts/test-runtime.cjs */
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const nodeCrypto = require('node:crypto');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const tsPath = process.env.LEXI_TYPESCRIPT_PATH || '/Applications/DevEco-Studio.app/Contents/tools/hvigor/hvigor/node_modules/typescript';
const ts = require(tsPath);
const root = path.resolve(__dirname, '..');
const appJson = JSON.parse(fs.readFileSync(path.join(root, 'AppScope/app.json5'), 'utf8'));
const cases = [];
function test(name, fn) { cases.push({ name, fn }); }

// Reuse immutable compiled code for the duration of this process. Module instances,
// globals, timers, mock devices and imports still belong to each runtime() call.
const scripts = new Map();
function compiledScript(file) {
  if (!scripts.has(file)) {
    const { outputText } = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
      fileName: file.replace(/\.ets$/, '.ts'),
      compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.CommonJS }
    });
    scripts.set(file, new vm.Script(outputText, { filename: file }));
  }
  return scripts.get(file);
}

// Mirror ArkUI's mutable effect chains so reusing a transition across dialogs is detectable.
function effect(kind, value) {
  return {
    kind, value,
    combine(other) { this.paired = other; return this; },
    animation(options) { this.options = options; return this; }
  };
}

function runtime({
  loaded = false, fail = () => null, nativeThrows = false, resultFor, wrongId = false, realTimers = false,
  vpnHooks = {}, taskHook, appStorage = new Map()
} = {}) {
  const cache = new Map();
  const calls = [];
  const disk = new Map();
  const openModes = new Map();
  const vpnState = {
    observerCount: 0, observerCallback: null, unsubscribed: 0,
    startCalls: [], stopCalls: [], tunCreates: [], tunDestroyed: 0, closedFds: [],
    nativeLaunchCalls: [], proxyLaunchCalls: [], nativeStartTunCalls: [], nativeStopCalls: 0,
    physicalNetId: 100, netConnections: [], keepAliveStarts: [], keepAliveStops: 0,
    keepAliveCancelCb: null, keepAliveSuspendCb: null, keepAliveActiveCb: null, faultWatcher: null, notifications: [],
    keepAliveStoppedIds: [], systemVpnActive: false, systemVpnAddress: '172.19.0.1',
    suspendDelays: [], cancelledSuspendDelays: [], authPrompts: [], dataTransferProgress: [],
    runningLockHolds: [], runningLockUnholds: 0, formUpdates: []
  };
  const native = {
    testProfileDelay: vpnHooks.testProfileDelay,
    beginDelayJob: vpnHooks.beginDelayJob,
    pollDelayJob: vpnHooks.pollDelayJob,
    cancelDelayJob: vpnHooks.cancelDelayJob,
    nativeInitCore: () => JSON.stringify({ id: 0, result: loaded ? { initialized: true } : null, error: loaded ? null : 'CORE_UNAVAILABLE' }),
    nativeIsGoCoreLoaded: () => loaded,
    nativeGetCoreVersion: () => loaded ? 'test core' : 'Proxy core unavailable',
    nativeInvokeMethod: raw => {
      if (nativeThrows) throw Error('native failure');
      const request = JSON.parse(raw);
      calls.push(request);
      return JSON.stringify({ id: wrongId ? 'wrong-id' : request.id,
        result: request.method === 'privacy.capabilities' ? { version: 1 } : resultFor ? resultFor(request) : request.method === 'proxy.testDelay' ? { value: 48 } : { ok: true }, error: fail(request, calls) });
    },
    launchAsync: async (filesDir, secret) => {
      vpnState.nativeLaunchCalls.push({ filesDir, secret });
      return vpnHooks.launchAsync ? vpnHooks.launchAsync(filesDir, secret) : '';
    },
    launchProxyAsync: async (filesDir, secret) => {
      vpnState.proxyLaunchCalls.push({ filesDir, secret });
      return vpnHooks.launchProxyAsync ? vpnHooks.launchProxyAsync(filesDir, secret) : '';
    },
    startTunAsync: async fd => {
      vpnState.nativeStartTunCalls.push(fd);
      return vpnHooks.startTunAsync ? vpnHooks.startTunAsync(fd) : true;
    },
    getTunError: () => (vpnHooks.getTunError ? vpnHooks.getTunError() : 'tun failed'),
    stopAsync: async () => {
      vpnState.nativeStopCalls++;
      if (vpnHooks.stopAsync) return vpnHooks.stopAsync();
    }
  };
  const fakeFs = {
    open: async file => ({ fd: file }),
    stat: async file => vpnHooks.backupStat?.(file) ?? fakeFs.statSync(file),
    read: async (fd, target, options) => vpnHooks.backupRead(fd, target, options),
    write: async (fd, bytes) => vpnHooks.writeFileChunk(fd, new Uint8Array(bytes)),
    close: async file => { vpnHooks.onFileClosed?.(file.fd); },
    OpenMode: { READ_ONLY: 0, CREATE: 1, READ_WRITE: 2, TRUNC: 4, WRITE_ONLY: 8, APPEND: 16 },
    accessSync: file => disk.has(file),
    readText: async file => {
      if (!disk.has(file)) throw Error('not found');
      const val = disk.get(file);
      return Buffer.isBuffer(val) ? val.toString('utf8') : val;
    },
    readTextSync: file => {
      const val = disk.get(file);
      return Buffer.isBuffer(val) ? val.toString('utf8') : val;
    }, mkdirSync() {}, unlinkSync: file => disk.delete(file),
    openSync: (file, mode) => {
      openModes.set(file, mode);
      if (mode & 4) disk.set(file, '');
      return { fd: file };
    },
    writeSync: (file, data) => {
      const short = vpnHooks.shortWrite?.(file, data);
      if (typeof short === 'number') {
        const bytes = typeof data === 'string' ? Buffer.from(data) : Buffer.from(new Uint8Array(data));
        disk.set(file, bytes.subarray(0, Math.max(short, 0)));
        return short;
      }
      const append = (openModes.get(file) & 16) !== 0;
      if (typeof data === 'string') {
        const prev = disk.get(file);
        disk.set(file, append ? (typeof prev === 'string' ? prev : '') + data : data);
        return Buffer.byteLength(data);
      }
      const chunk = ArrayBuffer.isView(data)
        ? Buffer.from(data.buffer, data.byteOffset, data.byteLength)
        : Buffer.from(new Uint8Array(data));
      if (append) {
        const prev = disk.get(file);
        const prevBuf = Buffer.isBuffer(prev) ? prev : prev ? Buffer.from(String(prev), 'utf8') : Buffer.alloc(0);
        disk.set(file, Buffer.concat([prevBuf, chunk]));
      } else {
        disk.set(file, chunk);
      }
      return chunk.length;
    },
    readSync: (file, arrayBuffer, options) => {
      vpnHooks.onFileRead?.(file);
      const raw = disk.get(file);
      if (raw === undefined) return 0;
      const src = Buffer.isBuffer(raw) ? raw : Buffer.from(String(raw), 'utf8');
      const offset = Math.max(0, Number(options?.offset ?? 0));
      const maxLen = options?.length !== undefined ? Math.min(Number(options.length), arrayBuffer.byteLength) : arrayBuffer.byteLength;
      const slice = src.subarray(offset, offset + maxLen);
      new Uint8Array(arrayBuffer, 0, slice.length).set(slice);
      return slice.length;
    },
    statSync: file => {
      const val = disk.get(file);
      return { size: val === undefined ? 0 : Buffer.isBuffer(val) ? val.length : Buffer.byteLength(val) };
    },
    closeSync: fd => { if (typeof fd === 'number') vpnState.closedFds.push(fd); },
    renameSync: (from, to) => {
      vpnHooks.onRename?.(from, to);
      disk.set(to, disk.get(from));
      disk.delete(from);
    },
  };
  const httpState = { requests: [], destroyed: 0, response: { responseCode: 200, result: '', header: {} }, throws: false };
  const network = {
    http: {
      RequestMethod: { GET: 'GET', HEAD: 'HEAD', PATCH: 'PATCH', PUT: 'PUT', POST: 'POST', DELETE: 'DELETE' },
      HttpDataType: { STRING: 0, ARRAY_BUFFER: 2 },
      AddressFamily: { DEFAULT: 0, ONLY_V4: 1, ONLY_V6: 2 },
      createHttp: () => ({
        request: async (url, options) => {
          httpState.requests.push({ url, options });
          if (httpState.throws) throw Error('HTTP failed');
          if (vpnHooks.httpHandler) return vpnHooks.httpHandler(url, options);
          return httpState.response;
        },
        destroy: () => { httpState.destroyed++; },
      })
    },
    socket: {
      constructTCPSocketInstance: () => {
        const handlers = {};
        return {
          on: (ev, cb) => { handlers[ev] = cb; },
          connect: async opts => {
            if (vpnHooks.tcpConnect) {
              const banner = await vpnHooks.tcpConnect(opts);
              if (banner && handlers.message) {
                handlers.message({ message: Uint8Array.from(Buffer.from(banner, 'utf8')).buffer });
              }
            } else if (handlers.error) {
              handlers.error(new Error('mock socket closed'));
            }
          },
          send: async opts => {
            if (vpnHooks.tcpSend) {
              const reply = await vpnHooks.tcpSend(opts);
              if (reply && handlers.message) {
                handlers.message({ message: Uint8Array.from(Buffer.from(reply, 'utf8')).buffer });
              }
            }
          },
          close: async () => {}
        };
      }
    },
    vpnExtension: {
      startVpnExtensionAbility: async want => {
        vpnState.startCalls.push(want);
        if (vpnHooks.onStartAbility) return vpnHooks.onStartAbility(want, vpnState);
      },
      stopVpnExtensionAbility: async want => {
        vpnState.stopCalls.push(want);
        if (vpnHooks.onStopAbility) return vpnHooks.onStopAbility(want, vpnState);
      },
      createVpnObserver: () => {
        vpnState.observerCount++;
        return {
          onAuthorizationResult: cb => { vpnState.observerCallback = cb; },
          offAuthorizationResult: () => { vpnState.observerCallback = null; vpnState.unsubscribed++; }
        };
      },
      createVpnConnection: () => ({
        create: async cfg => {
          vpnState.tunCreates.push(cfg);
          const fd = vpnHooks.createTunFd ? await vpnHooks.createTunFd(cfg) : 77;
          vpnState.systemVpnActive = true;
          return fd;
        },
        destroy: async () => { vpnState.tunDestroyed++; vpnState.systemVpnActive = false; }
      })
    },
    VpnExtensionAbility: class VpnExtensionAbility {
      constructor() {
        this.context = {
          filesDir: '/sandbox',
          resourceManager: vpnHooks.rawFiles ? {
            getRawFileContent: async name => {
              if (!Object.prototype.hasOwnProperty.call(vpnHooks.rawFiles, name)) {
                throw Error(`Rawfile not found: ${name}`);
              }
              return new Uint8Array(vpnHooks.rawFiles[name]);
            }
          } : null
        };
      }
    },
    connection: {
      FamilyType: { FAMILY_TYPE_IPV4: 1, FAMILY_TYPE_IPV6: 2 },
      getAddressesByNameWithOptions: async (host, options) => vpnHooks.lookup(host, options),
      NetCap: { NET_CAPABILITY_INTERNET: 12, NET_CAPABILITY_NOT_VPN: 15 },
      NetBearType: { BEARER_WIFI: 1, BEARER_VPN: 4 },
      getDefaultNet: async () => ({ netId: vpnState.physicalNetId }),
      getDefaultNetSync: () => ({ netId: vpnState.physicalNetId }),
      getAllNets: async () => [{ netId: vpnState.physicalNetId }, ...(vpnState.systemVpnActive ? [{ netId: 900 }] : [])],
      getNetCapabilities: async net => ({ bearerTypes: [net.netId === 900 ? 4 : 1] }),
      getConnectionProperties: async net => ({ linkAddresses: net.netId === 900
        ? [{ address: { address: vpnState.systemVpnAddress, family: 1 }, prefixLength: 30 }] : [] }),
      createNetConnection: () => {
        const handlers = {};
        const conn = {
          on: (ev, cb) => { handlers[ev] = cb; },
          register: cb => { if (cb) cb(undefined); },
          unregister: cb => { if (cb) cb(undefined); },
          _emit: (ev, arg) => { if (handlers[ev]) handlers[ev](arg); }
        };
        vpnState.netConnections.push(conn);
        return conn;
      }
    }
  };
  function load(file) {
    file = path.resolve(file);
    if (cache.has(file)) return cache.get(file).exports;
    const module = { exports: {} };
    cache.set(file, module);
    const requireLocal = specifier => {
      if (specifier === 'BuildProfile') return { VERSION_NAME: appJson.app.versionName };
      if (specifier === '@kit.ArkTS') return {
        url: { URL: { parseURL: input => new URL(input) } },
        buffer: { Buffer, from: Buffer.from, byteLength: Buffer.byteLength },
        taskpool: {
          execute: async (fn, ...args) => {
            const snapshot = structuredClone(args);
            if (taskHook) { await taskHook(fn.name, snapshot); }
            return structuredClone(await fn(...snapshot));
          }
        },
        util: {
          TextEncoder: class TextEncoder {
            encodeInto(str) { return Uint8Array.from(Buffer.from(String(str), 'utf8')); }
          },
          TextDecoder: {
            create: (encoding, options) => ({
              decodeToString: bytes => options?.fatal ? new TextDecoder(encoding, options).decode(bytes) : Buffer.from(bytes).toString('utf8')
            })
          },
          Base64Helper: class Base64Helper {
            encodeToStringSync(bytes) { return Buffer.from(bytes).toString('base64'); }
            decodeSync(str) { return Uint8Array.from(Buffer.from(String(str), 'base64')); }
          }
        }
      };
      if (specifier === '@kit.CoreFileKit') return {
        fileIo: fakeFs,
        picker: { DocumentViewPicker: class DocumentViewPicker {
          async save(options) { return vpnHooks.chooseLogFile(options); }
        } }
      };
      if (specifier === '@kit.NetworkKit') return network;
      if (specifier === '@kit.NotificationKit') return { notificationManager: {
        SlotType: { SERVICE_INFORMATION: 2, LIVE_VIEW: 6 },
        ContentType: { NOTIFICATION_CONTENT_BASIC_TEXT: 0, NOTIFICATION_CONTENT_SYSTEM_LIVE_VIEW: 5 },
        publish: async request => {
          if (vpnHooks.publishNotification) await vpnHooks.publishNotification(request);
          vpnState.notifications.push(request);
        }
      } };
      if (specifier === '@kit.BackgroundTasksKit') return {
        backgroundTaskManager: {
          BackgroundMode: { DATA_TRANSFER: 1, TASK_KEEPING: 9 },
          BackgroundTaskMode: { MODE_DATA_TRANSFER: 1, MODE_TASK_KEEPING: 9, MODE_SPECIAL_SCENARIO_PROCESSING: 13 },
          BackgroundTaskSubmode: {
            SUBMODE_NORMAL_NOTIFICATION: 2,
            SUBMODE_LIVE_VIEW_NOTIFICATION: 3,
            SUBMODE_MEDIA_PROCESS_NORMAL_NOTIFICATION: 9
          },
          UserAuthResult: { NOT_SUPPORTED: 0, NOT_DETERMINED: 1, DENIED: 2, GRANTED_ONCE: 3, GRANTED_ALWAYS: 4 },
          ContinuousTaskCancelReason: { USER_CANCEL: 1, SYSTEM_CANCEL: 2 },
          ContinuousTaskDetailedCancelReason: {
            USER_CANCEL_REMOVE_NOTIFICATION: 3,
            SYSTEM_CANCEL_DATA_TRANSFER_NOT_UPDATE: 12,
            SYSTEM_CANCEL_USER_UNAUTHORIZED: 14
          },
          ContinuousTaskSuspendReason: {
            SYSTEM_SUSPEND_DATA_TRANSFER_LOW_SPEED: 4,
            SYSTEM_SUSPEND_USER_UNAUTHORIZED: 19
          },
          ContinuousTaskRequest: class {
            isModeSupported() {
              if (typeof vpnHooks.specialScenarioSupported === 'boolean') return vpnHooks.specialScenarioSupported;
              return true;
            }
            async checkSpecialScenarioAuthResult() {
              if (vpnHooks.checkSpecialScenarioAuthResult) return vpnHooks.checkSpecialScenarioAuthResult();
              return typeof vpnHooks.specialScenarioAuth === 'number' ? vpnHooks.specialScenarioAuth : 1;
            }
            async checkSpecialScenarioAuth() {
              if (vpnHooks.checkSpecialScenarioAuth) return vpnHooks.checkSpecialScenarioAuth();
              return typeof vpnHooks.specialScenarioAuth === 'number' ? vpnHooks.specialScenarioAuth : 1;
            }
            requestAuthFromUserByDialog(_ctx, cb) {
              vpnState.authPrompts.push('dialog');
              if (vpnHooks.requestAuthFromUserByDialog) return vpnHooks.requestAuthFromUserByDialog(_ctx, cb);
              cb(typeof vpnHooks.specialScenarioDialogResult === 'number' ? vpnHooks.specialScenarioDialogResult : 4);
            }
            requestAuthFromUser(_ctx, cb) {
              vpnState.authPrompts.push('banner');
              if (vpnHooks.requestAuthFromUser) return vpnHooks.requestAuthFromUser(_ctx, cb);
              cb(typeof vpnHooks.specialScenarioDialogResult === 'number' ? vpnHooks.specialScenarioDialogResult : 3);
            }
          },
          on: (type, cb) => {
            if (type === 'continuousTaskCancel') vpnState.keepAliveCancelCb = cb;
            else if (type === 'continuousTaskSuspend') vpnState.keepAliveSuspendCb = cb;
            else if (type === 'continuousTaskActive') vpnState.keepAliveActiveCb = cb;
          },
          requestSuspendDelay: (reason, _cb) => {
            const requestId = vpnState.suspendDelays.length + 101;
            vpnState.suspendDelays.push({ requestId, reason });
            return { requestId, actualDelayTime: 180000 };
          },
          cancelSuspendDelay: id => {
            vpnState.cancelledSuspendDelays.push(id);
          },
          startBackgroundRunning: async (_ctx, mode) => {
            vpnState.keepAliveStarts.push(mode);
            if (vpnHooks.startBackgroundRunning) return vpnHooks.startBackgroundRunning(mode);
            const modes = Array.from(mode?.backgroundTaskModes || []);
            if (modes.includes(13)) {
              return { notificationId: 72, continuousTaskId: 92, slotType: 2, contentType: 0 };
            }
            if (modes.includes(9)) {
              return { notificationId: 73, continuousTaskId: 93, slotType: 2, contentType: 0 };
            }
            return { notificationId: 71, continuousTaskId: 91, slotType: 6, contentType: 5 };
          },
          stopBackgroundRunning: async (_ctx, id) => {
            vpnState.keepAliveStops += 1;
            vpnState.keepAliveStoppedIds.push(id);
          },
          updateDataTransferProgress: (_ctx, info) => {
            vpnState.dataTransferProgress.push(info);
            if (vpnHooks.updateDataTransferProgress) vpnHooks.updateDataTransferProgress(_ctx, info);
          },
          getAllContinuousTasks: async () => vpnState.keepAliveStarts.length > vpnState.keepAliveStops ? [{ id: 1 }] : []
        }
      };
      if (specifier === '@kit.ArkUI') {
        const EMPTY_MATERIAL = Object.freeze({ kind: 'empty' });
        class MockMaterial {
          static get empty() { return EMPTY_MATERIAL; }
        }
        class MockImmersiveMaterial extends MockMaterial {
          constructor(options) {
            super();
            this.options = options || {};
          }
        }
        return {
          window: {
            AvoidAreaType: {
              TYPE_SYSTEM: 0,
              TYPE_CUTOUT: 1,
              TYPE_SYSTEM_GESTURE: 2,
              TYPE_KEYBOARD: 3,
              TYPE_NAVIGATION_INDICATOR: 4
            },
            WindowStatusType: { FULL_SCREEN: 1, MAXIMIZE: 2, FLOATING: 4 }
          },
          LengthMetrics: { vp: value => ({ value, unit: 'vp' }) },
          uiMaterial: {
            ImmersiveStyle: { ULTRA_THIN: 0, THIN: 1, REGULAR: 2, THICK: 3, ULTRA_THICK: 4 },
            MaterialLevel: { EXQUISITE: 0, GENTLE: 1, SMOOTH: 2 },
            Material: MockMaterial,
            ImmersiveMaterial: MockImmersiveMaterial,
            isImmersiveMaterialSupported: () => vpnHooks.materialSupported === true,
            getGlobalMaterialLevel: () => vpnHooks.materialLevel ?? 0
          },
          curves: {
            cubicBezierCurve: (...coordinates) => coordinates,
            springMotion: (response, damping, overlap) => ({ response, damping, overlap })
          },
          FrameCallback: class FrameCallback {}
        };
      }
      if (specifier === '@kit.AbilityKit') return {
        ConfigurationConstant: {
          ColorMode: { COLOR_MODE_DARK: 0, COLOR_MODE_LIGHT: 1, COLOR_MODE_NOT_SET: -1 }
        },
        abilityAccessCtrl: {
          GrantStatus: { PERMISSION_GRANTED: 0, PERMISSION_DENIED: -1 },
          createAtManager: () => ({
            checkAccessToken: async (_tokenId, perm) => {
              if (perm === 'ohos.permission.KEEP_BACKGROUND_RUNNING_SPECIAL_SCENARIO' && vpnHooks.specialScenarioPermission) {
                return 0;
              }
              return -1;
            }
          })
        },
        bundleManager: {
          BundleFlag: { GET_BUNDLE_INFO_WITH_APPLICATION: 1 },
          getBundleInfoForSelf: async () => ({ appInfo: { accessTokenId: 12345 } })
        },
        wantAgent: {
          OperationType: { START_ABILITY: 1 },
          WantAgentFlags: { UPDATE_PRESENT_FLAG: 3 },
          getWantAgent: async info => info
        }
      };
      if (specifier === '@kit.BasicServicesKit') return {
        pasteboard: {
          MIMETYPE_TEXT_PLAIN: 'text/plain', ShareOption: { LOCALDEVICE: 1 },
          createData: (mime, value) => ({
            mime, value, getProperty() { return {}; }, setProperty(p) { this.property = p; }
          }),
          getSystemPasteboard: () => ({ getData: vpnHooks.getPasteData, setData: vpnHooks.setPasteData })
        },
        deviceInfo: {
          get deviceType() { return vpnHooks.deviceType || 'phone'; },
          apiAvailable: version => {
            if (typeof vpnHooks.apiAvailable === 'function') return vpnHooks.apiAvailable(version);
            return vpnHooks.api261 === true && version === '26.0.1';
          }
        },
        runningLock: {
          RunningLockType: { BACKGROUND_USER_IDLE: 129 },
          isSupported: () => vpnHooks.runningLockSupported !== false,
          create: async (name, type) => ({
            hold: timeout => { vpnState.runningLockHolds.push({ name, type, timeout }); },
            isHolding: () => vpnState.runningLockHolds.length > vpnState.runningLockUnholds,
            unhold: () => { vpnState.runningLockUnholds++; }
          })
        }
      };
      if (specifier === '@kit.PerformanceAnalysisKit') return {
        hilog: { info() {}, warn() {}, error() {}, debug() {} },
        hiAppEvent: { addWatcher(w) { vpnState.faultWatcher = w; }, EventType: { FAULT: 1 }, domain: { OS: 'OS' },
          event: { APP_CRASH: 'APP_CRASH', APP_FREEZE: 'APP_FREEZE', APP_KILLED: 'APP_KILLED', RESOURCE_OVERLIMIT: 'RESOURCE_OVERLIMIT' } }
      };
      if (specifier === '@kit.RemoteCommunicationKit') return {
        rcp: {
          Request: class Request {
            constructor(url, method = 'GET', headers = {}, content = undefined, cookies = undefined, transferRange = undefined, configuration = undefined) {
              this.url = url;
              this.method = method;
              this.headers = headers;
              this.content = content;
              this.configuration = configuration;
            }
          },
          createSession: () => ({
            fetch: async req => {
              const res = vpnHooks.rcpHandler
                ? await vpnHooks.rcpHandler(req)
                : { statusCode: 200, body: '' };
              return {
                statusCode: res.statusCode,
                toString: () => res.body ?? ''
              };
            },
            close() {}
          })
        }
      };
      if (specifier === '@kit.CryptoArchitectureKit') return {
        cryptoFramework: {
          CryptoMode: { ENCRYPT_MODE: 0, DECRYPT_MODE: 1 },
          createRandom: () => ({
            generateRandomSync: len => ({
              data: Uint8Array.from(Array.from({ length: len }, (_, i) => (0xa5 + i * 17) & 0xff))
            })
          }),
          createKdf: () => ({
            generateSecret: async spec => ({
              data: Uint8Array.from(nodeCrypto.pbkdf2Sync(
                Buffer.from(spec.password, 'utf8'),
                Buffer.from(spec.salt),
                spec.iterations,
                spec.keySize,
                'sha256'
              ))
            })
          }),
          createSymKeyGenerator: () => ({
            convertKey: async blob => ({ rawKey: Buffer.from(blob.data) })
          }),
          createCipher: () => {
            let mode = 0;
            let engine = null;
            return {
              init: async (opMode, symKey, spec) => {
                mode = opMode;
                if (opMode === 0) {
                  engine = nodeCrypto.createCipheriv('aes-256-gcm', symKey.rawKey, Buffer.from(spec.iv.data));
                  if (spec.aad?.data?.length) engine.setAAD(Buffer.from(spec.aad.data));
                } else {
                  engine = nodeCrypto.createDecipheriv('aes-256-gcm', symKey.rawKey, Buffer.from(spec.iv.data));
                  if (spec.aad?.data?.length) engine.setAAD(Buffer.from(spec.aad.data));
                  engine.setAuthTag(Buffer.from(spec.authTag.data));
                }
              },
              update: async blob => ({ data: Uint8Array.from(engine.update(Buffer.from(blob.data))) }),
              doFinal: async blob => {
                const chunks = [];
                if (blob?.data?.length) chunks.push(engine.update(Buffer.from(blob.data)));
                chunks.push(engine.final());
                if (mode === 0) chunks.push(engine.getAuthTag());
                return { data: Uint8Array.from(Buffer.concat(chunks)) };
              }
            };
          }
        }
      };
      if (specifier === '@kit.FormKit') return {
        FormExtensionAbility: class FormExtensionAbility {
          constructor() {
            this.context = { filesDir: '/sandbox' };
          }
        },
        formInfo: {
          FormParam: { IDENTITY_KEY: 'ohos.extra.param.key.form_identity', DIMENSION_KEY: 'ohos.extra.param.key.form_dimension' },
          FormState: { READY: 1 }
        },
        formBindingData: {
          createFormBindingData: obj => ({ data: obj })
        },
        formProvider: {
          updateForm: async (formId, binding) => {
            if (vpnHooks.onFormUpdate) await vpnHooks.onFormUpdate(formId, binding);
            vpnState.formUpdates.push({ formId, data: binding.data });
          }
        }
      };
      if (specifier === 'libclash_bridge.so') return native;
      if (specifier.startsWith('.')) return load(path.resolve(path.dirname(file), specifier + '.ets'));
      throw Error('Unexpected import: ' + specifier);
    };
    const intervals = new Set();
    const timeouts = new Set();
    const context = vm.createContext({
      module, exports: module.exports, require: requireLocal, console, Buffer,
      canIUse: vpnHooks.canIUse ?? (() => true),
      $r: resource => ({ resource }),
      Color: { Transparent: 'transparent' },
      BarStyle: { STACK: 'stack' },
      ScrollEffectType: { GRADUAL_BLUR: 'gradual_blur' },
      PasteButtonOnClickResult: { SUCCESS: 0, TEMPORARY_AUTHORIZATION_FAILED: 1 },
      AppStorage: { get: key => appStorage.get(key), setOrCreate: (key, value) => appStorage.set(key, value) },
      ClickEffectLevel: { LIGHT: 'light' },
      NavigationSystemTransitionType: { NONE: 'none', DEFAULT: 'default', FADE: 'fade' },
      NavigationOperation: { PUSH: 1, POP: 2, REPLACE: 3 },
      Curve: { Linear: 'linear' },
      ScrollSizeMode: { CONTINUOUS: 'continuous' },
      TransitionEffect: {
        IDENTITY: Object.freeze({ kind: 'identity' }),
        opacity: value => effect('opacity', value),
        scale: value => effect('scale', value),
        translate: value => effect('translate', value),
        asymmetric: (enter, exit) => ({ enter, exit })
      },
      SheetType: { BOTTOM: 'bottom', CENTER: 'center' },
      SheetSize: { FIT_CONTENT: 'fit' },
      SheetKeyboardAvoidMode: { TRANSLATE_AND_RESIZE: 'moveAndResize', RESIZE_ONLY: 'resize' },
      DialogAlignment: { Center: 'center', Bottom: 'bottom' },
      DialogButtonStyle: { DEFAULT: 0, HIGHLIGHT: 1 },
      ...(vpnHooks.Date ? { Date: vpnHooks.Date } : {}),
      setInterval: realTimers ? ((fn, ms) => { const id = setInterval(fn, Math.min(ms || 10, 10)); intervals.add(id); return id; }) : (() => 1),
      setTimeout: realTimers ? ((fn, ms) => { const id = setTimeout(() => { timeouts.delete(id); fn(); }, ms > 5000 ? ms : Math.min(ms || 1, 5)); timeouts.add(id); return id; }) : (() => 1),
      clearTimeout: realTimers ? (id => { timeouts.delete(id); clearTimeout(id); }) : (() => {}),
      clearInterval: realTimers ? (id => { intervals.delete(id); clearInterval(id); }) : (() => {})
    });
    vpnState._timers.push({ intervals, timeouts });
    compiledScript(file).runInContext(context);
    return module.exports;
  }
  vpnState._timers = [];
  const dispose = () => {
    for (const bucket of vpnState._timers) {
      for (const id of bucket.intervals) clearInterval(id);
      for (const id of bucket.timeouts) clearTimeout(id);
      bucket.intervals.clear();
      bucket.timeouts.clear();
    }
  };
  const { ProxyChainConfig } = load(path.join(root, 'entry/src/main/ets/core/ProxyChainConfig.ets'));
  const { ClashUriParser } = load(path.join(root, 'entry/src/main/ets/core/ClashUriParser.ets'));
  const { YamlProfileParser } = load(path.join(root, 'entry/src/main/ets/core/YamlProfileParser.ets'));
  const { AppStateStore } = load(path.join(root, 'entry/src/main/ets/store/AppStateStore.ets'));
  const { CoreController } = load(path.join(root, 'entry/src/main/ets/core/CoreController.ets'));
  const { ThemeManager } = load(path.join(root, 'entry/src/main/ets/common/ThemeManager.ets'));
  const { ResponsiveLayout } = load(path.join(root, 'entry/src/main/ets/common/ResponsiveLayout.ets'));
  const { LexiMotion, SectionAnimator } = load(path.join(root, 'entry/src/main/ets/common/LexiMotion.ets'));
  const { PageLayer, PageMotion } = load(path.join(root, 'entry/src/main/ets/common/PageMotion.ets'));
  const { PresentationStyle } = load(path.join(root, 'entry/src/main/ets/common/PresentationStyle.ets'));
  const { ImmersiveTitleStyle } = load(path.join(root, 'entry/src/main/ets/common/ImmersiveTitleStyle.ets'));
  const { ServicePresentation } = load(path.join(root, 'entry/src/main/ets/common/ServicePresentation.ets'));
  const windowTheme = () => load(path.join(root, 'entry/src/main/ets/common/ImmersiveWindowController.ets')).ImmersiveWindowController;
  const { BackgroundKeepAlive } = load(path.join(root, 'entry/src/main/ets/core/BackgroundKeepAlive.ets'));
  const { RuntimeDiagnostics } = load(path.join(root, 'entry/src/main/ets/core/RuntimeDiagnostics.ets'));
  BackgroundKeepAlive.setAbilityContext({ bundleName: 'com.lovexjy.lexiclash' });
  const { VpnAuthorization } = load(path.join(root, 'entry/src/main/ets/core/VpnAuthorization.ets'));
  const { AppAccessControl } = load(path.join(root, 'entry/src/main/ets/core/AppAccessControl.ets'));
  const { AppAccessPresets } = load(path.join(root, 'entry/src/main/ets/core/AppAccessPresets.ets'));
  const { TunConfig } = load(path.join(root, 'entry/src/main/ets/core/TunConfig.ets'));
  const { GeoDataAssets } = load(path.join(root, 'entry/src/main/ets/core/GeoDataAssets.ets'));
  const { LogPrivacy } = load(path.join(root, 'entry/src/main/ets/core/LogPrivacy.ets'));
  const { LogMonitor, LogTimeline } = load(path.join(root, 'entry/src/main/ets/core/LogMonitor.ets'));
  const { readBackupFile, backupPage } = load(path.join(root, 'entry/src/main/ets/core/BackupFile.ets'));
  const { LocalLogExport } = load(path.join(root, 'entry/src/main/ets/core/LocalLogExport.ets'));
  const { DnsDiagnostics } = load(path.join(root, 'entry/src/main/ets/core/DnsDiagnostics.ets'));
  const { YamlDocument } = load(path.join(root, 'entry/src/main/ets/core/YamlDocument.ets'));
  const { NodeDraft } = load(path.join(root, 'entry/src/main/ets/core/NodeDraft.ets'));
  const { NodeImports } = load(path.join(root, 'entry/src/main/ets/core/NodeImports.ets'));
  const { ProxyCatalog, ProxyListLayout, ProxyRowCache } = load(path.join(root, 'entry/src/main/ets/core/ProxyCatalog.ets'));
  const { LexiLazyDataSource } = load(path.join(root, 'entry/src/main/ets/common/LazyDataSource.ets'));
  const { ProviderCatalog } = load(path.join(root, 'entry/src/main/ets/core/ProviderCatalog.ets'));
  const { YamlInspection } = load(path.join(root, 'entry/src/main/ets/core/YamlInspection.ets'));
  const { ProfileVersions } = load(path.join(root, 'entry/src/main/ets/core/ProfileVersions.ets'));
  const { ProfileSummary } = load(path.join(root, 'entry/src/main/ets/core/ProfileSummary.ets'));
  const { RuleMatcher } = load(path.join(root, 'entry/src/main/ets/core/RuleMatcher.ets'));
  const { LocalUsage } = load(path.join(root, 'entry/src/main/ets/core/LocalUsage.ets'));
  const { QuickNodes } = load(path.join(root, 'entry/src/main/ets/core/QuickNodes.ets'));
  const { TrafficHistory } = load(path.join(root, 'entry/src/main/ets/core/TrafficHistory.ets'));
  const { ConnectionMonitor } = load(path.join(root, 'entry/src/main/ets/core/ConnectionMonitor.ets'));
  const { ImportCoordinator } = load(path.join(root, 'entry/src/main/ets/core/ImportCoordinator.ets'));
  const { readPastedText } = load(path.join(root, 'entry/src/main/ets/common/ClipboardPaste.ets'));
  const { BackupSyncService } = load(path.join(root, 'entry/src/main/ets/core/BackupSyncService.ets'));
  const { RuntimeConfig } = load(path.join(root, 'entry/src/main/ets/core/RuntimeConfig.ets'));
  const { IpPurityService } = load(path.join(root, 'entry/src/main/ets/core/IpPurityService.ets'));
  const { WidgetStateBridge } = load(path.join(root, 'entry/src/main/ets/core/WidgetStateBridge.ets'));
  const EntryFormAbility = load(path.join(root, 'entry/src/main/ets/formextensionability/EntryFormAbility.ets')).default;
  const LexiVpnExtension = load(path.join(root, 'entry/src/main/ets/vpnextension/LexiVpnExtension.ets')).default;
  const store = AppStateStore.getInstance();
  store.initialize('/sandbox');
  return { chain: ProxyChainConfig, uriParser: ClashUriParser, parser: YamlProfileParser, ThemeManager, ResponsiveLayout, LexiMotion, SectionAnimator, PageLayer, PageMotion, PresentationStyle, ImmersiveTitleStyle, ServicePresentation, windowTheme, BackgroundKeepAlive, RuntimeDiagnostics, GeoDataAssets, LogPrivacy, LogMonitor, LogTimeline, LocalLogExport, readBackupFile, backupPage, DnsDiagnostics, YamlDocument, YamlInspection, NodeImports, NodeDraft, ProxyCatalog, ProxyListLayout, ProxyRowCache, LexiLazyDataSource, ProviderCatalog, ProfileSummary, ProfileVersions, RuleMatcher, ConnectionMonitor, TrafficHistory, LocalUsage, QuickNodes, ImportCoordinator, readPastedText, BackupSyncService, RuntimeConfig, IpPurityService, WidgetStateBridge, EntryFormAbility, AppAccessPresets, store, AppStateStore, controller: CoreController.getInstance(), VpnAuthorization, AppAccessControl, TunConfig, LexiVpnExtension, vpnState, calls, disk, httpState, dispose };
}

const fixture = `mixed-port: 7890
mode: rule
proxies:
  - name: '入口, A'
    type: trojan
    server: entry.example
    port: 443
    password: 'secret:#, preserved'
    dialer-proxy: old-route
    ws-opts:
      path: /a
      headers:
        name: nested-header
        server: nested-server
      early-data-header-name: Sec-WebSocket-Protocol
  - {name: '出口 B', type: socks5, server: exit.example, port: 1080, username: user, password: 'p,a:ss#word', dialer-proxy: old-route, udp: false}
  - name: C
    type: http
    server: third.example
    port: 8080
proxy-groups:
  - name: Proxy
    type: select
    proxies:
      - '入口, A'
      - '出口 B'
      - C
      - DIRECT
  - name: Other
    type: select
    proxies: [C, DIRECT]
rules:
  - MATCH,Proxy
`;

async function imported(options) {
  const r = runtime(options);
  assert.equal(await r.store.addNewProfile('测试', '', 'file', fixture), '');
  return r;
}
function names(r) { return Array.from(r.store.getProxyChainDraft().nodeNames); }
function pair(r) { assert.equal(r.store.addProxyChainNode('入口, A'), ''); assert.equal(r.store.addProxyChainNode('出口 B'), ''); }

test('YAML: preserves credentials, nested options and rules; wires B through A', () => {
  const r = runtime();
  const built = r.chain.build(fixture, ['入口, A', '出口 B']);
  assert.equal(built.errorMessage, '');
  assert.ok(built.yamlContent.includes("password: 'secret:#, preserved'"));
  assert.ok(built.yamlContent.includes("password: 'p,a:ss#word'"));
  assert.ok(built.yamlContent.includes('name: nested-header'));
  assert.ok(built.yamlContent.includes('dialer-proxy: "入口, A"'));
  assert.ok(!built.yamlContent.includes('old-route'));
  assert.ok(built.yamlContent.endsWith('  - MATCH,Proxy\n'));
});
test('YAML: supports inline proxies arrays with quoted commas and nested maps', () => {
  const r = runtime();
  const yaml = `proxies: [{name: 'A, 1', type: http, server: a, port: 80, ws-opts: {headers: {Host: 'a,b'}}}, {name: B, type: socks5, server: b, port: 1080}]\nrules: [MATCH,DIRECT]`;
  const built = r.chain.build(yaml, ['A, 1', 'B']);
  assert.equal(built.errorMessage, '');
  assert.ok(built.yamlContent.includes("Host: 'a,b'"));
  assert.ok(built.yamlContent.includes('dialer-proxy: "A, 1"'));
  assert.equal(r.parser.parseYaml(yaml).proxiesCount, 2);
});
test('YAML: supports indentless sequences and quoted/escaped names', () => {
  const r = runtime();
  const yaml = 'proxies:\n- name: "A \\"quoted\\""\n  type: http\n  server: a\n  port: 80\n- name: B\n  type: http\n  server: b\n  port: 80\n';
  const parsed = r.parser.parseYaml(yaml);
  assert.equal(parsed.proxiesCount, 2);
  const built = r.chain.build(yaml, ['A "quoted"', 'B']);
  assert.equal(built.errorMessage, '');
  assert.ok(built.yamlContent.includes('dialer-proxy: "A \\"quoted\\""'));
});
test('YAML: rejects duplicate, missing, builtin nodes and aliases', () => {
  const r = runtime();
  for (const chain of [['C', 'C'], ['C', 'missing'], ['C', 'DIRECT'], ['C', 'REJECT']]) assert.notEqual(r.chain.build(fixture, chain).errorMessage, '');
  assert.notEqual(r.chain.build('proxies:\n  - *node', ['A', 'B']).errorMessage, '');
});
test('YAML: clearing follows Verge and removes all top-level dialer links', () => {
  const r = runtime();
  const built = r.chain.build(fixture, []);
  assert.equal(built.errorMessage, '');
  assert.ok(!built.yamlContent.includes('dialer-proxy:'));
});
test('YAML: an independent YAML parser confirms all other proxy fields are unchanged', () => {
  const r = runtime();
  const generated = r.chain.build(fixture, ['入口, A', '出口 B', 'C']);
  const result = spawnSync('python3', ['-c', [
    'import json, sys, yaml',
    'source, compiled = json.load(sys.stdin)',
    'a, b = yaml.safe_load(source), yaml.safe_load(compiled)',
    'for proxy in a["proxies"]: proxy.pop("dialer-proxy", None)',
    'assert b["proxies"][1].pop("dialer-proxy") == "入口, A"',
    'assert b["proxies"][2].pop("dialer-proxy") == "出口 B"',
    'assert a == b, "Fields other than dialer-proxy changed"',
  ].join('\n')], { input: JSON.stringify([fixture, generated.yamlContent]), encoding: 'utf8' });
  assert.equal(result.status, 0, result.stderr);
});
test('YAML: top-level comments with colons do not terminate the proxies section', () => {
  const r = runtime();
  const yaml = fixture.replace('  - {name:', '# second node: keep parsing\n  - {name:');
  const built = r.chain.build(yaml, ['入口, A', '出口 B']);
  assert.equal(built.errorMessage, '');
});
test('YAML: supports document boundaries and rejects multiple documents', () => {
  const r = runtime();
  const simple = "---\nproxies:\n  - {name: A, type: http, server: a, port: 80}\n  - {name: B, type: http, server: b, port: 80}\n...\n";
  const built = r.chain.build(simple, ['A', 'B']);
  assert.equal(built.errorMessage, '');
  assert.ok(built.yamlContent.indexOf('dialer-proxy: "A"') < built.yamlContent.indexOf('...'));
  assert.notEqual(r.chain.build(simple + '---\nmode: rule', ['A', 'B']).errorMessage, '');
});
test('Parser: nested name/server fields do not overwrite proxy metadata', () => {
  const summary = runtime().parser.parseYaml(fixture);
  assert.equal(summary.valid, true);
  assert.equal(summary.proxiesCount, 3);
  assert.equal(summary.parsedNodes[0].name, '入口, A');
  assert.equal(summary.parsedNodes[0].server, 'entry.example');
  assert.equal(summary.parsedNodes[1].udp, false);
  assert.deepEqual(Array.from(summary.parsedGroups[0].nodeNames), ['入口, A', '出口 B', 'C', 'DIRECT']);
});
test('Profiles: empty groups have no default selection and generated groups contain only imported nodes', async () => {
  const r = runtime();
  try {
    const empty = 'proxies: []\nproxy-groups:\n  - name: Empty\n    type: select\n    proxies: []\n';
    assert.equal(await r.store.addNewProfile('empty', '', 'file', empty), '');
    assert.equal(r.store.proxyGroups[0].nodeNames.length, 0);
    assert.equal(r.store.proxyGroups[0].selectedName, '');
    assert.equal(r.store.buildSelectedMap(empty).Empty, undefined);
    const nodes = 'socks5://one.example:1080#One\nsocks5://two.example:1080#Two';
    assert.equal(await r.store.addNewProfile('nodes', '', 'file', nodes), '');
    for (const group of r.store.proxyGroups) {
      assert.deepEqual(Array.from(group.nodeNames), ['One', 'Two']);
    }
    assert.equal(r.store.getNodeByName('DIRECT'), null);
    assert.equal(r.store.getNodeByName('REJECT'), null);
    const bare = r.parser.parseYaml(fixture.split('proxy-groups:')[0]);
    assert.deepEqual(Array.from(bare.parsedGroups[0].nodeNames), ['入口, A', '出口 B', 'C']);
  } finally { r.dispose(); }
});
test('Parser: inline member names can contain commas', () => {
  const summary = runtime().parser.parseYaml("proxies: []\nproxy-groups:\n  - name: Group\n    type: select\n    proxies: ['A, 1', B]\n");
  assert.deepEqual(Array.from(summary.parsedGroups[0].nodeNames), ['A, 1', 'B']);
});
test('Draft: duplicate prevention, reorder, remove and minimum length', async () => {
  const r = await imported();
  assert.notEqual(r.store.getProxyChainValidationError(), '');
  pair(r);
  assert.equal(r.store.getProxyChainValidationError(), '');
  assert.notEqual(r.store.addProxyChainNode('入口, A'), '');
  r.store.moveProxyChainNode(0, 1);
  assert.deepEqual(names(r), ['出口 B', '入口, A']);
  r.store.removeProxyChainNode('入口, A');
  assert.notEqual(r.store.getProxyChainValidationError(), '');
});
test('Draft: rule group changes clear nodes; global accepts independent nodes', async () => {
  const r = await imported(); pair(r);
  assert.equal(r.store.setProxyChainGroup('Other'), '');
  assert.deepEqual(names(r), []);
  assert.notEqual(r.store.addProxyChainNode('入口, A'), '');
  r.store.setOutboundMode('global');
  assert.equal(r.store.addProxyChainNode('入口, A'), '');
  assert.notEqual(r.store.addProxyChainNode('DIRECT'), '');
  r.store.setOutboundMode('direct');
  assert.notEqual(r.store.getProxyChainValidationError(), '');
});
test('Lifecycle: missing core never reports running, VPN, memory or chain success', async () => {
  const r = await imported(); pair(r);
  assert.equal(r.store.toggleRunning(), false);
  assert.equal(r.store.isRunning, false);
  assert.equal(r.store.vpnEnabled, false);
  assert.notEqual(r.store.connectProxyChain(), '');
  assert.equal(r.store.chainConnected, false);
  assert.equal(r.store.memorySnapshot.appBytes, 0);
  r.store.restartCore(); assert.equal(r.store.isRunning, false);
  assert.equal(await r.controller.testNodeDelay('C', '', 'https://example.test', 1000), -1);
  assert.equal(r.httpState.requests.length, 0);
  assert.equal(await r.controller.probeOutboundIpInfo(), null);
});
test('Connection: validates, applies full config then selects last node', async () => {
  const r = await imported({ loaded: true }); pair(r);
  assert.equal(r.store.toggleRunning(), true);
  assert.equal(r.store.vpnEnabled, false);
  r.calls.length = 0;
  assert.equal(r.store.connectProxyChain(), '');
  assert.deepEqual(r.calls.slice(0, 3).map(c => c.method), ['config.validate', 'config.setup', 'proxy.select']);
  assert.equal(r.calls[2].arguments['proxy-name'], '出口 B');
  assert.equal(r.calls[2].arguments['group-name'], 'Proxy');
  assert.ok(r.disk.get(r.calls[1].arguments.base.path).includes('dialer-proxy: "入口, A"'));
  assert.equal(typeof r.calls[1].id, 'string');
  assert.equal(r.store.isProxyChainDraftApplied(), true);
  assert.equal(r.store.disconnectProxyChain(), '');
  assert.equal(r.store.chainConnected, false);
  assert.equal(r.calls.at(-1).method, 'connection.closeAll');
  assert.equal(r.calls.at(-2).arguments['proxy-name'], 'DIRECT');
});
test('Connection: global mode selects GLOBAL and preserves source YAML', async () => {
  const r = await imported({ loaded: true }); pair(r); r.store.setOutboundMode('global');
  r.store.toggleRunning(); assert.equal(r.store.connectProxyChain(), '');
  assert.ok(r.disk.get(r.calls.at(-2).arguments.base.path).includes('mode: global'));
  assert.equal(r.calls.at(-1).arguments['group-name'], 'GLOBAL');
  assert.equal(r.store.getCurrentProfile().yamlContent, fixture);
});
test('Connection: validation failure leaves state and runtime config unchanged', async () => {
  let reject = false;
  const r = await imported({ loaded: true, fail: req => reject && req.method === 'config.validate' ? 'bad config' : null });
  pair(r); r.store.toggleRunning(); r.calls.length = 0; reject = true;
  assert.equal(r.store.connectProxyChain(), 'bad config');
  assert.deepEqual(r.calls.map(c => c.method), ['config.validate']);
  assert.equal(r.store.chainConnected, false);
});
test('Connection: failed exit selection rolls back full runtime config', async () => {
  const r = await imported({ loaded: true, fail: req => req.method === 'proxy.select' ? 'cannot select' : null });
  pair(r); r.store.toggleRunning();
  assert.equal(r.store.connectProxyChain(), 'cannot select');
  assert.equal(r.calls.at(-1).method, 'config.setup');
  assert.equal(r.disk.get(r.calls.at(-1).arguments.base.path), r.store.runtimeYaml(fixture));
  assert.equal(r.store.chainConnected, false);
});
test('Lifecycle: listener failure does not mark the application running', async () => {
  const r = await imported({ loaded: true, fail: req => req.method === 'listener.start' ? 'listen failed' : null });
  assert.equal(r.store.toggleRunning(), false); assert.equal(r.store.isRunning, false);
  assert.equal(r.store.lastOperationError, 'listen failed');
});
test('Selection: invalid group or foreign member never changes active group', async () => {
  const r = await imported(); const group = r.store.proxyGroups[0]; const before = group.selectedName;
  r.store.selectProxyInGroup('missing-id', 'C'); assert.equal(group.selectedName, before);
  r.store.selectProxyInGroup(group.id, 'missing-node'); assert.equal(group.selectedName, before);
});
test('Persistence: profiles, drafts, order and selection survive cold store reload', async () => {
  const r = await imported(); pair(r); r.store.moveProxyChainNode(1, 0);
  r.store.selectProxyInGroup(r.store.proxyGroups[0].id, 'C');
  r.store.themeMode = 'light'; r.store.persistState();
  assert.ok(r.disk.has('/sandbox/yueying-state.json'));
  const savedId = r.store.currentProfileId;
  r.AppStateStore.instance = null;
  const restored = r.AppStateStore.getInstance(); restored.initialize('/sandbox');
  assert.equal(restored.currentProfileId, savedId);
  assert.equal(restored.profiles.length, 1);
  assert.deepEqual(Array.from(restored.getProxyChainDraft().nodeNames), ['出口 B', '入口, A']);
  assert.equal(restored.proxyGroups[0].selectedName, 'C');
  assert.equal(restored.themeMode, 'light'); assert.equal(restored.chainConnected, false);
});
test('Persistence: upgrades the previous state filename without losing saved data', async () => {
  const r = await imported();
  const currentPath = '/sandbox/yueying-state.json';
  const bundleName = 'com.lovexjy.lexiclash';
  const legacyPath = `/sandbox/${bundleName.split('.').at(-1)}-state.json`;
  r.store.localeLang = 'en_US';
  r.store.persistState();
  const saved = r.disk.get(currentPath);
  assert.ok(saved);
  r.disk.set(legacyPath, saved);
  r.disk.delete(currentPath);
  r.AppStateStore.instance = null;
  const restored = r.AppStateStore.getInstance();
  restored.initialize('/sandbox');
  assert.equal(restored.localeLang, 'en_US');
  assert.equal(restored.profiles.length, 1);
  assert.equal(r.disk.get(currentPath), saved);
  assert.equal(r.disk.has(legacyPath), false);
});
test('Profiles: deleting the last scratch profile leaves no selected group, even after relaunch', async () => {
  const r = runtime();
  try {
    const s = r.store;
    for (let i = 0; i < 3; i++) {
      assert.equal(await s.addNewProfile('', '', 'custom', ''), '');
      const id = s.currentProfileId;
      assert.equal(s.currentGroupId, '');
      assert.equal(s.proxyNodes.length + s.proxyGroups.length, 0);
      assert.equal(s.importUriTextToProfile(id, 'prepend', 'socks5://exit.local:1080#LocalNode'), '');
      assert.deepEqual(Array.from(s.getGroupById(s.currentGroupId).nodeNames), ['LocalNode']);
      s.deleteProfile(id);
      s.deleteProfile(id);
      assert.equal(s.currentProfileId, '');
      assert.equal(s.getCurrentProfile(), null);
      assert.equal(s.currentGroupId, '');
      assert.equal(s.getGroupById(''), null);
      assert.equal(s.proxyNodes.length + s.proxyGroups.length, 0);
      assert.equal(s.getEffectiveRules().length, 0);
    }
    s.persistState();
    r.AppStateStore.instance = null;
    const restored = r.AppStateStore.getInstance();
    restored.initialize('/sandbox');
    assert.equal(restored.getCurrentProfile(), null);
    assert.equal(restored.proxyGroups.length, 0);
  } finally { r.dispose(); }
});

test('Profiles: fresh installs have no profiles, nodes, groups or active rules', () => {
  const r = runtime();
  try {
    const s = r.store;
    assert.equal(s.hasProfiles(), false);
    assert.equal(s.currentProfileId, '');
    assert.equal(s.getCurrentProfile(), null);
    assert.equal(s.currentGroupId, '');
    assert.equal(s.proxyGroups.length + s.proxyNodes.length + s.getEffectiveRules().length, 0);
    assert.equal(s.isRunning, false);
    assert.equal(r.httpState.requests.length, 0);
    assert.equal(r.vpnState.startCalls.length, 0);
  } finally { r.dispose(); }
});

const legacySample = {
  id: 'prof_default_sample', sourceType: 'custom', label: '示例配置', lastUpdatedText: '默认内置',
  url: '', proxiesCount: 0, groupsCount: 3, rulesCount: 7, autoUpdate: false,
  yamlContent: `mixed-port: 7890
allow-lan: false
mode: rule
log-level: info
ipv6: false
unified-delay: true
tcp-concurrent: true

proxies: []

proxy-groups:
  - name: 默认策略
    type: select
    proxies:
      - DIRECT
      - REJECT
  - name: 广告拦截
    type: select
    proxies:
      - REJECT
      - DIRECT
  - name: 漏网之鱼
    type: select
    proxies:
      - 默认策略
      - DIRECT
      - REJECT

rules:
  - DOMAIN-SUFFIX,example.invalid,广告拦截
  - IP-CIDR,127.0.0.0/8,DIRECT,no-resolve
  - IP-CIDR,10.0.0.0/8,DIRECT,no-resolve
  - IP-CIDR,172.16.0.0/12,DIRECT,no-resolve
  - IP-CIDR,192.168.0.0/16,DIRECT,no-resolve
  - GEOIP,CN,DIRECT
  - MATCH,漏网之鱼
`
};

test('Profiles: upgrade removes only the original sample and its saved selections and drafts', async () => {
  const r = await imported();
  try {
    pair(r);
    const userId = r.store.currentProfileId;
    r.store.selectProxyInGroup(r.store.proxyGroups[0].id, 'C');
    r.store.persistState();
    const path = '/sandbox/yueying-state.json';
    const saved = JSON.parse(r.disk.get(path));
    saved.profiles.unshift(legacySample);
    saved.currentProfileId = legacySample.id;
    saved.chains.push({ profileId: legacySample.id, nodeNames: [] });
    saved.selections.push({ profileId: legacySample.id, groupName: '默认策略', nodeName: 'DIRECT' });
    r.disk.set(path, JSON.stringify(saved));
    const restored = new r.AppStateStore();
    restored.initialize('/sandbox');
    assert.equal(restored.currentProfileId, userId);
    assert.equal(restored.getCurrentProfile().yamlContent, fixture);
    assert.equal(restored.proxyGroups[0].selectedName, 'C');
    assert.deepEqual(Array.from(restored.getProxyChainDraft().nodeNames), ['入口, A', '出口 B']);
    const migrated = JSON.parse(r.disk.get(path));
    assert.equal(migrated.currentProfileId, userId);
    assert.deepEqual(migrated.profiles.map(p => p.id), [userId]);
    assert.ok(!r.disk.get(path).includes(legacySample.id));
  } finally { r.dispose(); }
});

test('Profiles: old backups drop untouched samples but preserve edited profiles and explicit routing options', async () => {
  const r = runtime();
  try {
    const s = r.store;
    s.persistState();
    const state = JSON.parse(r.disk.get('/sandbox/yueying-state.json'));
    const restore = async profile => {
      state.profiles = [profile];
      state.currentProfileId = profile.id;
      const backup = await r.BackupSyncService.encodeBackup(JSON.stringify(state), '', appJson.app.versionName);
      assert.equal(await s.restoreBackupContentAsync(backup), '');
    };
    await restore({ ...legacySample, label: 'Sample Profile', lastUpdatedText: 'Built-in' });
    assert.equal(s.currentProfileId, '');
    assert.equal(s.profiles.length + s.proxyGroups.length + s.proxyNodes.length, 0);
    await restore({ ...legacySample, yamlContent: legacySample.yamlContent.replace('7890', '7891') });
    assert.equal(s.mixedPort, 7891);
    assert.deepEqual(Array.from(s.proxyGroups[0].nodeNames), ['DIRECT', 'REJECT']);
    assert.equal(s.importUriTextToProfile(legacySample.id, 'prepend', 'socks5://exit.local:1080#LocalNode'), '');
    const edited = s.getCurrentProfile().yamlContent;
    await restore(s.getCurrentProfile());
    assert.equal(s.getCurrentProfile().yamlContent, edited);
    assert.ok(s.getNodeByName('LocalNode'));
    await restore({ ...legacySample, id: 'user-created' });
    assert.equal(s.currentProfileId, 'user-created');
  } finally { r.dispose(); }
});

test('Tools: system DNS is explicit, family-specific and never a VPN fallback', async () => {
  const queries = [];
  const r = runtime({ vpnHooks: { lookup: (host, opts) => {
    queries.push([host, opts.family]);
    return [{ address: opts.family === 1 ? '192.0.2.1' : '2001:db8::1' }];
  } } });
  try {
    const s = r.store;
    assert.equal((await s.runDnsDiagnosticQueryAsync('www.huawei.com', 'A', true)).answerText, '192.0.2.1');
    assert.equal((await s.runDnsDiagnosticQueryAsync('www.huawei.com', 'AAAA', true)).answerText, '2001:db8::1');
    assert.equal(s.dnsQueriesCount, 2);
    assert.equal(s.dnsQueries[0].initiator, 'app');
    await assert.rejects(s.runDnsDiagnosticQueryAsync('www.huawei.com', 'CNAME', true));
    s.isRunning = s.vpnEnabled = true;
    s.vpnManager.queryDns = async () => { throw Error('resolver unavailable'); };
    await assert.rejects(s.runDnsDiagnosticQueryAsync('www.huawei.com', 'A', true), /resolver unavailable/);
    assert.deepEqual(queries, [['www.huawei.com', 1], ['www.huawei.com', 2]]);
  } finally { r.dispose(); }
});

test('Profiles: switching and deleting isolate chain drafts', async () => {
  const r = await imported(); pair(r); const first = r.store.currentProfileId;
  await r.store.addNewProfile('第二个', '', 'file', fixture);
  assert.deepEqual(names(r), []);
  r.store.selectProfile(first); assert.deepEqual(names(r), ['入口, A', '出口 B']);
  const before = r.store.currentProfileId; r.store.selectProfile('missing-profile'); assert.equal(r.store.currentProfileId, before);
  r.store.deleteProfile(first); assert.notEqual(r.store.currentProfileId, first);
});
test('Profiles: subscription update invalidates removed chain nodes', async () => {
  const r = await imported(); pair(r);
  const saved = r.store.saveProfileYaml(r.store.currentProfileId, fixture.replaceAll('出口 B', 'New Exit'));
  assert.equal(saved.valid, true); assert.notEqual(r.store.getProxyChainValidationError(), '');
});
test('Profiles: manual and automatic refresh preserve local nodes, credentials, selection and order after restart', async () => {
  const r = runtime();
  try {
    r.httpState.response.result = fixture;
    assert.equal(await r.store.addNewProfile('订阅', 'https://sub.example/config', 'url', ''), '');
    const id = r.store.currentProfileId;
    const local = r.uriParser.buildEntryFromManualForm({
      protocol: 'socks5', name: '本地入口', server: 'local.example', port: 1080,
      username: 'alice', password: 'p:#,word', clientFingerprint: '', udp: true, network: 'tcp'
    });
    assert.equal(r.store.importNodesToProfile(id, 'prepend', [local]), '');
    assert.equal(r.store.importUriTextToProfile(id, 'append', 'https://bob:pass@exit.local:8443#本地出口'), '');
    r.store.selectProxyInGroup(r.store.proxyGroups[0].id, '本地出口');
    r.store.persistState();
    r.AppStateStore.instance = null;
    const store = r.AppStateStore.getInstance();
    store.initialize('/sandbox');
    const profile = store.getCurrentProfile();
    r.httpState.response.result = fixture.replaceAll('出口 B', '新出口').replace('third.example', 'updated.example');
    assert.equal(await store.syncProfileById(id), '');
    const expected = ['本地入口', '入口, A', '新出口', 'C', '本地出口'];
    assert.deepEqual(Array.from(store.getImportedProfileNodes(), n => n.name), expected);
    assert.equal(store.getNodeByName('C').server, 'updated.example');
    assert.equal(store.proxyGroups[0].selectedName, '本地出口');
    assert.equal(profile.proxiesCount, expected.length);
    const merged = profile.yamlContent;
    assert.ok(merged.includes('password: "p:#,word"'));
    assert.ok(merged.includes('tls: true'));
    assert.equal(await store.checkAndRunAutoUpdateProfilesAsync(Date.now() + 25 * 3600000), 1);
    assert.equal(profile.yamlContent, merged, 'repeated refresh must be idempotent');
    assert.deepEqual(Array.from(store.proxyGroups[0].nodeNames).filter(n => n.startsWith('本地')), ['本地入口', '本地出口']);
    assert.equal(store.applyProfileProxiesEdit(id, [], [], ['本地入口']), '');
    assert.equal(await store.syncProfileById(id), '');
    assert.deepEqual(Array.from(store.getImportedProfileNodes(), n => n.name), expected.slice(1));
  } finally { r.dispose(); }
});
test('Profiles: preserve only the edited subscription’s additions across refreshes and name collisions', async () => {
  const r = runtime();
  try {
    r.httpState.response.result = fixture;
    assert.equal(await r.store.addNewProfile('订阅 A', 'https://sub.example/a', 'url', ''), '');
    const first = r.store.getCurrentProfile();
    const local = r.uriParser.parseUri('http://me:pw@my.example:8080#C');
    assert.equal(r.store.applyProfileProxiesEdit(first.id, [], [local], []), '');
    assert.equal(r.store.getNodeByName('C (2)').server, 'my.example');
    assert.equal(await r.store.addNewProfile('订阅 B', 'https://sub.example/b', 'url', ''), '');
    const second = r.store.getCurrentProfile();
    r.httpState.response.result = 'socks5://upstream.example:1080#C%20(2)\nss://YWVzLTI1Ni1nY206cGFzcw@other.example:443#Other';
    assert.equal(await r.store.syncProfileById(first.id), '');
    assert.equal(second.yamlContent, fixture);
    assert.equal(r.store.getNodeByName('C (2)'), null);
    r.store.selectProfile(first.id);
    assert.equal(r.store.getNodeByName('C (2)').server, 'my.example');
    assert.equal(r.store.getImportedProfileNodes().filter(n => n.name === 'C (2)').length, 1);
    assert.equal(r.store.getNodeByName('C'), null);
    assert.equal(await r.store.syncProfileById(second.id), '');
    assert.ok(!second.yamlContent.includes('my.example'));
    assert.ok(second.yamlContent.includes('upstream.example'));
  } finally { r.dispose(); }
});
test('Profiles: upgrade older mixed YAML and URI subscriptions without pinning obsolete upstream nodes', async () => {
  const r = runtime();
  try {
    for (const source of [fixture, 'http://old.example:80#Old\nsocks5://old.example:1080#Old2']) {
      r.httpState.response.result = source;
      assert.equal(await r.store.addNewProfile('旧版订阅', 'https://sub.example/legacy', 'url', ''), '');
      const profile = r.store.getCurrentProfile();
      const pre = r.uriParser.parseUri('socks5://u:p@pre.example:1080#Pre');
      const post = r.uriParser.parseUri('http://u:p@post.example:8080#Post');
      profile.yamlContent = r.uriParser.applyProxiesSequenceEdit(profile.yamlContent, [pre], [post], []).yamlContent;
      delete profile.localProxyNames; // 1.3.0 only persisted the merged YAML.
      r.httpState.response.result = 'http://new.example:80#New';
      assert.equal(await r.store.syncProfileById(profile.id), '');
      assert.deepEqual(Array.from(r.store.getImportedProfileNodes(), n => n.name), ['Pre', 'New', 'Post']);
    }
  } finally { r.dispose(); }
});
test('Profiles: edits while refreshing and raw YAML changes survive backup, failed fetch and indentation changes', async () => {
  const r = runtime();
  try {
    r.httpState.response.result = fixture;
    assert.equal(await r.store.addNewProfile('订阅', 'https://sub.example/yaml', 'url', ''), '');
    const id = r.store.currentProfileId;
    const refresh = r.store.syncProfileById(id);
    assert.equal(r.store.importUriTextToProfile(id, 'append', 'socks5://u:pw@exit.local:1080#Local'), '');
    assert.equal(await refresh, '');
    const edited = r.store.getCurrentProfile().yamlContent.replace('password: "pw"', 'password: "new: #pw"')
      .replace('proxy-groups:', '  - {name: Extra, type: http, server: another.local, port: 8800}\nproxy-groups:');
    assert.equal(r.store.saveProfileYaml(id, edited).valid, true);
    const backup = await r.store.exportBackupContentAsync();
    r.store.deleteProfile(id);
    assert.equal(await r.store.restoreBackupContentAsync(backup), '');
    r.httpState.response.result = 'not a subscription';
    assert.notEqual(await r.store.syncProfileById(id), '');
    assert.equal(r.store.getCurrentProfile().yamlContent, edited);
    r.httpState.response.result = 'proxies:\n    - {name: Remote, type: http, server: new.example, port: 8080}\n' +
      'proxy-groups:\n    - {name: Pick, type: select, proxies: [Remote, DIRECT]}\nrules:\n    - MATCH,Pick\n';
    assert.equal(await r.store.syncProfileById(id), '');
    const yaml = r.store.getCurrentProfile().yamlContent;
    const check = spawnSync('python3', ['-c', 'import sys,json,yaml; print(json.dumps(yaml.safe_load(sys.stdin)))'],
      { input: yaml, encoding: 'utf8' });
    assert.equal(check.status, 0, check.stderr);
    const merged = JSON.parse(check.stdout);
    assert.deepEqual(merged.proxies.map(n => n.name), ['Remote', 'Local', 'Extra']);
    assert.equal(merged.proxies[1].password, 'new: #pw');
    assert.deepEqual(merged['proxy-groups'][0].proxies, ['Local', 'Extra', 'Remote', 'DIRECT']);
    assert.deepEqual(merged.rules, ['MATCH,Pick']);
  } finally { r.dispose(); }
});
test('Profiles: changed selectors still expose local nodes and unsupported lists do not replace working data', async () => {
  const r = runtime();
  try {
    r.httpState.response.result = fixture;
    assert.equal(await r.store.addNewProfile('订阅', 'https://sub.example/groups', 'url', ''), '');
    const profile = r.store.getCurrentProfile();
    assert.equal(r.store.importUriTextToProfile(profile.id, 'prepend', 'http://local.example:80#Local'), '');
    r.httpState.response.result = 'proxies: [\n  {name: Remote, type: http, server: remote.example, port: 80}\n]\n' +
      'proxy-groups:\n  - name: Pick\n    type: select\n    proxies: [\n      Remote, DIRECT\n    ]\n';
    assert.equal(await r.store.syncProfileById(profile.id), '');
    assert.deepEqual(Array.from(r.store.proxyGroups[0].nodeNames), ['Local', 'Remote', 'DIRECT']);
    r.httpState.response.result = 'proxy-providers:\n  Plan: {type: file, path: plan.yaml}\n' +
      'proxy-groups:\n  - name: Pick\n    type: select\n    use: [Plan]\n';
    assert.equal(await r.store.syncProfileById(profile.id), '');
    assert.ok(profile.yamlContent.includes('use: [Plan]'));
    assert.ok(profile.yamlContent.includes('proxies: ["Local"]'));
    assert.equal(profile.proxiesCount, 1);
    const saved = profile.yamlContent;
    r.httpState.response.result = 'members: &members [DIRECT]\nproxy-groups:\n  - name: Pick\n    type: select\n    proxies: *members\n';
    assert.notEqual(await r.store.syncProfileById(profile.id), '');
    assert.equal(profile.isUpdating, false);
    assert.equal(profile.yamlContent, saved);
  } finally { r.dispose(); }
});
test('Profiles: base64 YAML and share-link URIs convert to complete YAML while invalid inputs are rejected', async () => {
  const r = runtime();
  assert.equal(await r.store.addNewProfile('base64', '', 'file', Buffer.from(fixture).toString('base64')), '');
  assert.equal(r.store.getCurrentProfile().yamlContent, fixture);
  assert.equal(await r.store.addNewProfile('uri', '', 'file', 'socks5://alice:s%40ecret@socks.example:1080?udp=1#HK-SOCKS5\ntrojan://password@demo.invalid:443?sni=demo.invalid#TestTrojan'), '');
  const convertedYaml = r.store.getCurrentProfile().yamlContent;
  assert.ok(convertedYaml.includes('proxies:'));
  assert.ok(convertedYaml.includes('type: socks5'));
  assert.ok(convertedYaml.includes('username: "alice"'));
  assert.ok(convertedYaml.includes('proxy-groups:'));
  assert.equal(r.store.proxyNodes.some(n => n.name === 'HK-SOCKS5' && n.protocol === 'SOCKS5'), true);
  assert.notEqual(await r.store.addNewProfile('baduri', '', 'file', 'ftp://unsupported.invalid:21#Bad'), '');
  assert.equal(r.store.profiles.length, 2);
});
test('HTTP: subscription requests destroy resources on success and failure', async () => {
  const r = runtime(); r.httpState.response.result = fixture;
  const reply = await r.controller.fetchSubscriptionFromUrl('clash://install-config?url=https%3A%2F%2Fexample.test%2Fsub%3Fa%3D1%26b%3D2&name=test');
  assert.equal(reply.ok, true);
  assert.equal(r.httpState.requests[0].url, 'https://example.test/sub?a=1&b=2');
  r.httpState.throws = true; assert.equal((await r.controller.fetchSubscriptionFromUrl('https://example.test')).ok, false);
  assert.equal(r.httpState.destroyed, 2);
});
test('Controller: native exceptions and malformed responses never become success', () => {
  const r = runtime({ loaded: true, nativeThrows: true });
  assert.notEqual(r.controller.execute('listener.start'), '');
  assert.notEqual(r.controller.responseError('not JSON'), '');
  assert.notEqual(r.controller.responseError('{"id":1}'), '');
});
test('Controller: wrong response id cannot confirm an operation', () => {
  const r = runtime({ loaded: true, wrongId: true });
  assert.notEqual(r.controller.execute('listener.start'), '');
});
test('Controller: FlClash validation errors returned as result strings are rejected', () => {
  const r = runtime({ loaded: true, resultFor: () => 'configuration is invalid' });
  assert.equal(r.controller.execute('config.validate', JSON.stringify({ yaml: fixture })), 'configuration is invalid');
  assert.equal([...r.disk.keys()].filter(file => file.endsWith('.yaml')).length, 0);
});
test('Controller: delay and memory follow FlClash response schemas', async () => {
  const r = runtime({ loaded: true, resultFor: req => req.method === 'core.memory'
    ? { rss: 100, 'heap-inuse': 50, 'heap-idle': 20, 'stack-inuse': 10, 'runtime-other': 20 }
    : { value: 48 } });
  assert.equal(await r.controller.testNodeDelay('出口 B', '', 'https://example.test', 1000), 48);
  assert.equal(r.controller.queryMemoryStats(true).coreRssBytes, 100);
  assert.equal(r.controller.queryMemoryStats(true).heapInuseBytes, 50);
  assert.equal(r.httpState.requests.length, 0);
});
test('Controller: outbound IP comes from core-routed response with no fabricated quality score', async () => {
  const r = runtime({ loaded: true, resultFor: () => ({ body: JSON.stringify({ success: true,
    ip: '192.0.2.1', country_code: 'US', country: 'United States', connection: { isp: 'Test ISP', asn: 64500 }, timezone: { id: 'Etc/UTC' } }) }) });
  const info = await r.controller.probeOutboundIpInfo();
  assert.equal(info.ip, '192.0.2.1'); assert.equal(info.asn, 'AS64500'); assert.equal(info.qualityScore, 0);
  assert.deepEqual(r.calls.at(-1).arguments.urls, ['https://ipwho.is/']);
  assert.equal(r.httpState.requests.length, 0);
});
test('Lifecycle: saved proxy selection and test URL are included in setup', async () => {
  const r = await imported({ loaded: true });
  r.store.selectProxyInGroup(r.store.proxyGroups[0].id, 'C');
  r.store.toggleRunning();
  const setup = r.calls.find(call => call.method === 'config.setup');
  assert.equal(setup.arguments['selected-map'].Proxy, 'C');
  assert.equal(setup.arguments.options['test-url'], r.store.testUrl);
});

test('VPN: VpnAuthorization retains single observer across repeated attempts', () => {
  const r = runtime({ loaded: true });
  r.VpnAuthorization.subscribe(() => {});
  r.VpnAuthorization.unsubscribe();
  r.VpnAuthorization.subscribe(() => {});
  r.VpnAuthorization.unsubscribe();
  assert.equal(r.vpnState.observerCount, 1);
  assert.equal(r.vpnState.unsubscribed, 2);
});

test('VPN: toggleRunningAsync launches LexiVpnExtension, creates TUN, patches mode, and disconnects cleanly', async () => {
  let extension = null;
  let currentMode = 'rule';
  const r = runtime({
    loaded: true,
    realTimers: true,
    vpnHooks: {
      onStartAbility: () => {
        extension = new r.LexiVpnExtension();
        extension.onCreate();
      },
      onStopAbility: () => {
        if (extension) extension.onDestroy();
      },
      httpHandler: (url, options) => {
        if (url.endsWith('/version')) return { responseCode: 200, result: JSON.stringify({ version: 'mihomo-test' }) };
        if (url.endsWith('/configs') && options.method === 'PATCH') {
          currentMode = JSON.parse(options.extraData).mode;
          return { responseCode: 204, result: '' };
        }
        if (url.endsWith('/configs')) return { responseCode: 200, result: JSON.stringify({ mode: currentMode }) };
        return { responseCode: 200, result: JSON.stringify({ up: 0, down: 0, connections: [] }) };
      }
    }
  });
  await r.store.addNewProfile('主配置', '', 'file', fixture);
  r.store.selectProxyInGroup(r.store.proxyGroups[0].id, 'C');
  r.store.setOutboundMode('global');

  try {
    const connected = await r.store.toggleRunningAsync();
    assert.equal(connected, true);
    assert.equal(r.store.isRunning, true);
    assert.equal(r.store.vpnEnabled, true);
    assert.equal(r.store.coreStatus, 'connected');
    assert.equal(r.vpnState.nativeLaunchCalls.length, 1);
    assert.deepEqual(r.vpnState.nativeStartTunCalls, [77]);
    assert.equal(r.vpnState.tunCreates[0].mtu, 1400);
    assert.deepEqual(Array.from(r.vpnState.tunCreates[0].dnsAddresses), ['172.19.0.2']);
    assert.match(r.disk.get('/sandbox/config.yaml'), /^mode: global$/m);
    assert.equal(r.httpState.requests.some(req => req.options.method === 'PATCH'), false);
    assert.equal(JSON.parse(r.disk.get('/sandbox/proxy-selections.json')).Proxy, 'C');
    assert.equal(JSON.parse(r.disk.get('/sandbox/vpn-status.json')).status, 'running');

    const disconnected = await r.store.toggleRunningAsync();
    assert.equal(disconnected, true);
    assert.equal(r.store.isRunning, false);
    assert.equal(r.store.vpnEnabled, false);
    assert.equal(r.store.coreStatus, 'disconnected');
    assert.equal(r.vpnState.tunDestroyed, 1);
    assert.equal(r.vpnState.nativeStopCalls, 1);
  } finally {
    r.dispose();
  }
});

test('VPN: authorization denial and TUN failure leave VPN disconnected with error message', async () => {
  const denied = runtime({
    loaded: true,
    realTimers: true,
    vpnHooks: {
      onStartAbility: (_want, state) => new Promise(() => {
        setTimeout(() => { if (state.observerCallback) state.observerCallback(false); }, 5);
      }),
      httpHandler: () => { throw Error('ECONNREFUSED'); }
    }
  });
  try {
    await denied.store.addNewProfile('主配置', '', 'file', fixture);
    const denialOk = await denied.store.toggleRunningAsync();
    assert.equal(denialOk, false);
    assert.equal(denied.store.isRunning, false);
    assert.equal(denied.store.vpnEnabled, false);
    assert.match(denied.store.lastOperationError, /未授权/);
    assert.equal(denied.store.vpnManager.shouldKeepVpnRunning(), false);
    assert.equal(denied.vpnState.proxyLaunchCalls.length, 0);
  } finally {
    denied.dispose();
  }

  let ext = null;
  const tunFail = runtime({
    loaded: true,
    realTimers: true,
    vpnHooks: {
      onStartAbility: () => {
        ext = new tunFail.LexiVpnExtension();
        ext.onCreate();
      },
      onStopAbility: () => { if (ext) ext.onDestroy(); },
      startTunAsync: async () => false,
      getTunError: () => 'bad tun fd 77'
    }
  });
  try {
    await tunFail.store.addNewProfile('主配置', '', 'file', fixture);
    const tunOk = await tunFail.store.toggleRunningAsync();
    assert.equal(tunOk, false);
    assert.equal(tunFail.store.isRunning, false);
    assert.equal(tunFail.store.vpnEnabled, false);
    assert.match(tunFail.store.lastOperationError, /bad tun fd 77/);
    assert.equal(tunFail.vpnState.proxyLaunchCalls.length, 0);
    assert.equal(tunFail.vpnState.tunDestroyed, 1);
    assert.equal(tunFail.vpnState.nativeStopCalls, 1);
  } finally {
    tunFail.dispose();
  }
});

test('UriParser: parses socks5/http/ss/ssr/vmess/vless/trojan/hy/hy2/tuic/wg/anytls matching clash-verge-rev', () => {
  const r = runtime();
  const socks = r.uriParser.parseUri('socks5://u1:p%3A1@198.51.100.2:1080?tls=1&udp=1&skip-cert-verify=1&ip-version=ipv4#SocksExit');
  assert.equal(socks.type, 'socks5');
  assert.equal(socks.name, 'SocksExit');
  assert.equal(socks.server, '198.51.100.2');
  assert.equal(socks.port, 1080);
  assert.equal(socks.username, 'u1');
  assert.equal(socks.password, 'p:1');
  assert.equal(socks.tls, true);
  assert.equal(socks.udp, true);
  assert.equal(socks.skipCertVerify, true);
  assert.equal(socks.ipVersion, 'ipv4');

  const http = r.uriParser.parseUri('https://user:pass@proxy.example:8443?skip-cert-verify=1#HttpTls');
  assert.equal(http.type, 'http');
  assert.equal(http.tls, true);
  assert.equal(http.port, 8443);

  const ssUserInfo = Buffer.from('aes-256-gcm:secret-ss').toString('base64');
  const ss = r.uriParser.parseUri(`ss://${ssUserInfo}@ss.example:8388?uot=1&tfo=1#SSNode`);
  assert.equal(ss.type, 'ss');
  assert.equal(ss.cipher, 'aes-256-gcm');
  assert.equal(ss.password, 'secret-ss');
  assert.equal(ss.udpOverTcp, true);

  const vmessJson = Buffer.from(JSON.stringify({ ps: 'VM', add: 'vm.example', port: '443', id: 'uuid-1', scy: 'auto', net: 'ws', host: 'cdn.example', path: '/ws', tls: 'tls' })).toString('base64');
  const vmess = r.uriParser.parseUri(`vmess://${vmessJson}`);
  assert.equal(vmess.type, 'vmess');
  assert.equal(vmess.name, 'VM');
  assert.equal(vmess.wsOpts.path, '/ws');

  const vless = r.uriParser.parseUri('vless://uuid-2@vl.example:443?security=reality&sni=www.apple.com&fp=chrome&pbk=pub123&sid=abcd&flow=xtls-rprx-vision#VLReality');
  assert.equal(vless.type, 'vless');
  assert.equal(vless.flow, 'xtls-rprx-vision');
  assert.equal(vless.realityOpts.publicKey, 'pub123');
  assert.equal(vless.realityOpts.shortId, 'abcd');

  const hy2 = r.uriParser.parseUri('hy2://pwd-hy2@hy2.example:443?sni=hy2.example&insecure=1&obfs=salamander&obfs-password=obfspwd#HY2');
  assert.equal(hy2.type, 'hysteria2');
  assert.equal(hy2.obfs, 'salamander');

  const tuic = r.uriParser.parseUri('tuic://uuid-t:pass-t@tuic.example:443?congestion_controller=bbr&alpn=h3#TuicNode');
  assert.equal(tuic.type, 'tuic');
  assert.equal(tuic.congestionController, 'bbr');

  const wg = r.uriParser.parseUri('wg://privKey==@wg.example:51820?publickey=pubKey==&address=10.0.0.2/32&mtu=1280#WG');
  assert.equal(wg.type, 'wireguard');
  assert.equal(wg.ip, '10.0.0.2');
  assert.equal(wg.mtu, 1280);

  const anytls = r.uriParser.parseUri('anytls://any-pass@any.example:443?sni=any.example&fp=chrome#AnyTLS');
  assert.equal(anytls.type, 'anytls');
  assert.equal(anytls.password, 'any-pass');

  const fullYaml = r.uriParser.buildCompleteYamlFromEntries([socks, vless, hy2]);
  const pyCheck = spawnSync('python3', ['-c', 'import sys, yaml; d = yaml.safe_load(sys.stdin.read()); assert len(d["proxies"]) == 3; assert d["proxies"][0]["type"] == "socks5"'], {
    input: fullYaml, encoding: 'utf8'
  });
  assert.equal(pyCheck.status, 0, pyCheck.stderr);
  assert.throws(() => r.uriParser.parseUri('ftp://bad.example:21'));
});

test('ProfileSeq & Chain: prepend/append/delete proxies (clash-verge-rev seq semantics) and readChain', async () => {
  const r = await imported({ loaded: true });
  const pre = r.uriParser.parseUri('socks5://u:p@pre.example:1080#前置-Socks5');
  const app = r.uriParser.parseUri('socks5://u2:p2@exit.socks:1080#落地-Socks5');
  assert.equal(r.store.applyProfileProxiesEdit(r.store.currentProfileId, [pre], [app], ['C']), '');
  const updatedYaml = r.store.getCurrentProfile().yamlContent;
  assert.ok(!updatedYaml.includes('\n  - name: C\n'));
  const listed = Array.from(r.uriParser.listProfileProxyBlocks(updatedYaml)).map(x => x.name);
  assert.equal(listed[0], '前置-Socks5');
  assert.equal(listed[listed.length - 1], '落地-Socks5');
  assert.ok(r.store.proxyGroups[0].nodeNames.includes('前置-Socks5'));
  assert.ok(r.store.proxyGroups[0].nodeNames.includes('落地-Socks5'));
  assert.ok(!r.store.proxyGroups[0].nodeNames.includes('C'));

  const chained = r.chain.build(updatedYaml, ['入口, A', '落地-Socks5']);
  assert.equal(chained.errorMessage, '');
  assert.deepEqual(Array.from(r.chain.readChain(chained.yamlContent, '落地-Socks5')), ['入口, A', '落地-Socks5']);
});

test('VPN Chain: connectProxyChainAsync hot-reloads active VPN via PUT /configs?force=true without tunnel drop', async () => {
  let extension = null;
  let putConfigPayloads = [];
  let putSelections = [];
  let deletedConnections = 0;
  let currentMode = 'rule';
  const r = runtime({
    loaded: true,
    realTimers: true,
    vpnHooks: {
      onStartAbility: () => { extension = new r.LexiVpnExtension(); extension.onCreate(); },
      onStopAbility: () => { if (extension) extension.onDestroy(); },
      httpHandler: (url, options) => {
        if (url.endsWith('/version')) return { responseCode: 200, result: JSON.stringify({ version: 'mihomo-test' }) };
        if (url.includes('/configs?force=true') && options.method === 'PUT') {
          putConfigPayloads.push(JSON.parse(options.extraData).payload);
          return { responseCode: 204, result: '' };
        }
        if (url.endsWith('/configs') && options.method === 'PATCH') {
          currentMode = JSON.parse(options.extraData).mode;
          return { responseCode: 204, result: '' };
        }
        if (url.endsWith('/configs')) return { responseCode: 200, result: JSON.stringify({ mode: currentMode }) };
        if (url.includes('/proxies/') && options.method === 'PUT') {
          const name = JSON.parse(options.extraData).name;
          putSelections.push({ group: decodeURIComponent(url.split('/proxies/')[1]), name });
          return { responseCode: 204, result: '' };
        }
        if (url.includes('/proxies/')) {
          const group = decodeURIComponent(url.split('/proxies/')[1]);
          const last = [...putSelections].reverse().find(s => s.group === group);
          return { responseCode: 200, result: JSON.stringify({ now: last ? last.name : 'DIRECT' }) };
        }
        if (url.endsWith('/connections') && options.method === 'DELETE') {
          deletedConnections++;
          return { responseCode: 204, result: '' };
        }
        return { responseCode: 200, result: JSON.stringify({ up: 0, down: 0, connections: [] }) };
      }
    }
  });
  try {
    await r.store.addNewProfile('主配置', '', 'file', fixture);
    assert.equal(r.store.importUriTextToProfile(r.store.currentProfileId, 'append', 'socks5://u:p@exit.socks:1080#Socks落地'), '');
    assert.equal(await r.store.toggleRunningAsync(), true);
    assert.equal(r.store.addProxyChainNode('入口, A'), '');
    assert.equal(r.store.addProxyChainNode('Socks落地'), '');

    assert.equal(await r.store.connectProxyChainAsync(), '');
    assert.equal(r.store.chainConnected, true);
    assert.equal(r.vpnState.startCalls.length, 1); // TUN did not restart!
    assert.equal(putConfigPayloads.length, 1);
    assert.ok(putConfigPayloads[0].includes('dialer-proxy: "入口, A"'));
    assert.equal(putSelections.at(-1).name, 'Socks落地');
    assert.ok(deletedConnections >= 1);

    assert.equal(await r.store.disconnectProxyChainAsync(), '');
    assert.equal(r.store.chainConnected, false);
    assert.equal(putConfigPayloads.length, 2);
    assert.ok(!putConfigPayloads[1].includes('dialer-proxy:'));
    assert.equal(putSelections.at(-1).name, 'DIRECT');

    await r.store.toggleRunningAsync();
  } finally {
    r.dispose();
  }
});

test('Chain Imported Nodes: lists all imported nodes, resolves active selection through nested groups, and picks direct-node Selector', async () => {
  const nestedSub = `
proxies:
  - { name: HK-01, type: trojan, server: hk1.example, port: 443, password: p1 }
  - { name: US-02, type: socks5, server: us2.example, port: 1080, username: u, password: p2 }
proxy-groups:
  - name: MainSelect
    type: select
    proxies: [AutoGroup, DIRECT]
  - name: AutoGroup
    type: url-test
    url: https://www.gstatic.com/generate_204
    interval: 300
    proxies: [HK-01, US-02]
  - name: ManualNodes
    type: select
    proxies: [HK-01, US-02, DIRECT]
rules:
  - MATCH,MainSelect
`;
  const r = runtime({ loaded: true });
  try {
    assert.equal(await r.store.addNewProfile('机场订阅', '', 'file', nestedSub), '');
    const importedNodes = r.store.getImportedProfileNodes();
    assert.deepEqual(Array.from(importedNodes).map(n => n.name), ['HK-01', 'US-02']);

    // MainSelect only contains [AutoGroup, DIRECT], so chain draft must prefer ManualNodes (which has direct proxy nodes)
    const draft = r.store.getProxyChainDraft();
    assert.equal(draft.targetGroup, 'ManualNodes');
    assert.deepEqual(Array.from(r.store.getChainCandidates()).map(n => n.name), ['HK-01', 'US-02']);

    // Selecting US-02 in ManualNodes makes getActiveSelectedProxyNode return US-02
    const manualGrp = r.store.proxyGroups.find(g => g.name === 'ManualNodes');
    r.store.selectProxyInGroup(manualGrp.id, 'US-02');
    assert.equal(r.store.getActiveSelectedProxyNode().name, 'US-02');

    // Even if draft targets MainSelect -> AutoGroup -> HK-01, active selected leaf node still resolves cleanly
    r.store.setProxyChainGroup('MainSelect');
    assert.equal(r.store.getActiveSelectedProxyNode().name, 'HK-01');
  } finally {
    r.dispose();
  }
});

test('Indent Repair & Prepend: preserves 4-space subscription indent on prepend and heals previously mixed-indent YAML', async () => {
  const fourSpaceSub = [
    'mixed-port: 7890',
    'proxies:',
    "    - { name: 'HK-Node-1', type: vless, server: hk1.example.com, port: 443, uuid: 11111111-1111-1111-1111-111111111111, reality-opts: { public-key: abc, short-id: def } }",
    "    - { name: 'SG-Node-2', type: trojan, server: sg2.example.com, port: 443, password: secret }",
    'proxy-groups:',
    '  - name: Main',
    '    type: select',
    '    proxies:',
    '      - HK-Node-1',
    '      - SG-Node-2',
    '      - DIRECT',
    'rules:',
    '  - MATCH,Main',
  ].join('\n');
  const r = runtime({ loaded: true });
  try {
    assert.equal(await r.store.addNewProfile('4Space', '', 'file', fourSpaceSub), '');
    assert.equal(r.store.importUriTextToProfile(r.store.currentProfileId, 'prepend', 'socks5://u:p@38.246.131.191:443#SOCKS5-Exit'), '');
    const importedAfterPrepend = r.store.getImportedProfileNodes();
    assert.deepEqual(Array.from(importedAfterPrepend).map(n => n.name), ['SOCKS5-Exit', 'HK-Node-1', 'SG-Node-2']);
    const built = r.chain.build(r.store.getCurrentProfile().yamlContent, ['HK-Node-1', 'SOCKS5-Exit']);
    assert.equal(built.errorMessage, '');
    const pyCheck = spawnSync('python3', ['-c', 'import sys, yaml; cfg = yaml.safe_load(sys.stdin.read()); assert len(cfg["proxies"]) == 3'], { input: built.yamlContent, encoding: 'utf8' });
    assert.equal(pyCheck.status, 0, pyCheck.stderr);

    // Also test healing an already-broken mixed-indent (2-space + 4-space) YAML from disk
    const brokenMixed = [
      'proxies:',
      '  - name: "SOCKS5-Exit"',
      '    type: socks5',
      '    server: "38.246.131.191"',
      '    port: 443',
      '    username: "u"',
      '    password: "p"',
      "    - { name: 'HK-Node-1', type: vless, server: hk1.example.com, port: 443 }",
      "    - { name: 'SG-Node-2', type: trojan, server: sg2.example.com, port: 443, password: secret }",
      'proxy-groups:',
      '  - name: Main',
      '    type: select',
      '    proxies: [SOCKS5-Exit, HK-Node-1, SG-Node-2, DIRECT]',
    ].join('\n');
    const repairedSummary = r.parser.parseYaml(brokenMixed);
    assert.equal(repairedSummary.proxiesCount, 3);
    assert.deepEqual(Array.from(repairedSummary.parsedNodes).map(n => n.name), ['SOCKS5-Exit', 'HK-Node-1', 'SG-Node-2']);
  } finally {
    r.dispose();
  }
});

test('VPN Outbound Mode: switching rule/global/direct syncs GLOBAL group & flushes connections', async () => {
  let extension = null;
  let currentMode = 'rule';
  const groupState = { Proxy: '入口, A', GLOBAL: 'DIRECT' };
  let closeAllCount = 0;
  const r = runtime({
    loaded: true,
    realTimers: true,
    vpnHooks: {
      onStartAbility: () => {
        extension = new r.LexiVpnExtension();
        extension.onCreate();
      },
      onStopAbility: () => {
        if (extension) extension.onDestroy();
      },
      httpHandler: (url, options) => {
        if (url.endsWith('/version')) return { responseCode: 200, result: JSON.stringify({ version: 'mihomo-test' }) };
        if (url.endsWith('/configs') && options.method === 'PATCH') {
          currentMode = JSON.parse(options.extraData).mode;
          return { responseCode: 204, result: '' };
        }
        if (url.endsWith('/configs')) return { responseCode: 200, result: JSON.stringify({ mode: currentMode }) };
        if (url.includes('/proxies/')) {
          const grp = decodeURIComponent(url.split('/proxies/')[1]);
          if (options.method === 'PUT') {
            groupState[grp] = JSON.parse(options.extraData).name;
            return { responseCode: 204, result: '' };
          }
          return { responseCode: 200, result: JSON.stringify({ now: groupState[grp] || '' }) };
        }
        if (url.endsWith('/connections') && options.method === 'DELETE') {
          closeAllCount += 1;
          return { responseCode: 204, result: '' };
        }
        return { responseCode: 200, result: JSON.stringify({ uploadTotal: 0, downloadTotal: 0, connections: [] }) };
      }
    }
  });
  try {
    await r.store.addNewProfile('主配置', '', 'file', fixture);
    r.store.selectProxyInGroup(r.store.proxyGroups[0].id, '出口 B');
    const ok = await r.store.toggleRunningAsync();
    assert.equal(ok, true);
    assert.equal(currentMode, 'rule');
    assert.equal(JSON.parse(r.disk.get('/sandbox/proxy-selections.json')).GLOBAL, '出口 B');

    // Switch to global -> must patch mode AND select GLOBAL to the active node ('出口 B'), never DIRECT
    assert.equal(await r.store.setOutboundMode('global'), '');
    assert.equal(currentMode, 'global');
    assert.equal(groupState.GLOBAL, '出口 B');
    assert.ok(closeAllCount >= 1);

    // Selecting another node in Proxies while in global mode must also sync GLOBAL
    assert.equal(await r.store.selectProxyInGroup(r.store.proxyGroups[0].id, 'C'), '');
    assert.equal(groupState.Proxy, 'C');
    assert.equal(groupState.GLOBAL, 'C');

    // Switch to direct and back to rule cleanly
    assert.equal(await r.store.setOutboundMode('direct'), '');
    assert.equal(currentMode, 'direct');
    let reloaded = r.httpState.requests.filter(req => req.url.includes('/configs?force=true')).at(-1);
    assert.equal(JSON.parse(JSON.parse(reloaded.options.extraData).payload.split('\n').find(line => line.startsWith('lexiclash: ')).slice(11)).mode, 'direct');
    assert.equal(await r.store.setOutboundMode('rule'), '');
    assert.equal(currentMode, 'rule');
    reloaded = r.httpState.requests.filter(req => req.url.includes('/configs?force=true')).at(-1);
    assert.equal(JSON.parse(JSON.parse(reloaded.options.extraData).payload.split('\n').find(line => line.startsWith('lexiclash: ')).slice(11)).mode, 'rule');

    await r.store.toggleRunningAsync();
  } finally {
    r.dispose();
  }
});

test('Outbound location: normalized flags match localized names, missing countries leave no placeholders', () => {
  const { ThemeManager: theme } = runtime();
  assert.equal(theme.countryFlagEmoji(' us '), '🇺🇸');
  assert.equal(theme.countryDisplayName(' us ', 'United States'), '美国');
  assert.equal(theme.countryFlagEmoji('uk'), '🇬🇧');
  assert.equal(theme.countryDisplayName(' UK ', '', 'en_US'), 'United Kingdom');
  for (const missing of ['ZZ', 'XX', 'unknown', ' -- ', 'N/A', '']) {
    assert.equal(theme.countryFlagEmoji(missing), '');
    assert.equal(theme.countryDisplayName(missing, 'Unknown'), '');
  }
  assert.equal(theme.countryDisplayName('', 'Example Region'), 'Example Region');
});

test('ThemeManager: countryFlagEmoji & countryDisplayName treat TW as China PR flag', () => {
  const { ThemeManager } = runtime();
  assert.equal(ThemeManager.countryFlagEmoji('CN', 'China'), '🇨🇳');
  assert.equal(ThemeManager.countryFlagEmoji('TW', 'Taiwan'), '🇨🇳');
  assert.equal(ThemeManager.countryFlagEmoji('tw', ''), '🇨🇳');
  assert.equal(ThemeManager.countryFlagEmoji('', '中国台湾'), '🇨🇳');
  assert.equal(ThemeManager.countryFlagEmoji('HK', 'Hong Kong'), '🇭🇰');
  assert.equal(ThemeManager.countryFlagEmoji('SG', 'Singapore'), '🇸🇬');
  assert.equal(ThemeManager.countryFlagEmoji('US', 'United States'), '🇺🇸');
  assert.equal(ThemeManager.countryDisplayName('TW', 'Taiwan', 'zh_CN'), '中国台湾');
  assert.equal(ThemeManager.countryDisplayName('CN', 'China', 'zh_CN'), '中国');
  assert.equal(ThemeManager.countryDisplayName('HK', 'Hong Kong', 'zh_CN'), '中国香港');
  assert.equal(ThemeManager.countryDisplayName('SG', 'Singapore', 'zh_CN'), '新加坡');
});

test('IP Classification: derives genuine ipType & qualityLevel without fabricating scores', () => {
  const { controller } = runtime();
  const CoreCls = controller.constructor;
  const plain = v => JSON.parse(JSON.stringify(v));
  assert.deepEqual(plain(CoreCls.classifyOutboundIp('Amazon.com, Inc.', 'AS16509')), { ipType: 'DataCenter', qualityLevel: 'normal' });
  assert.deepEqual(plain(CoreCls.classifyOutboundIp('GLOBAL COMMUNICATION NETWORK LIMITED', 'AS152179', { isHosting: true, hasIntelFlags: true })), { ipType: 'DataCenter', qualityLevel: 'normal' });
  assert.deepEqual(plain(CoreCls.classifyOutboundIp('FDCservers.net', 'AS30058', { isProxy: true })), { ipType: 'DataCenter', qualityLevel: 'risky' });
  assert.deepEqual(plain(CoreCls.classifyOutboundIp('China Telecom', 'AS4134', { isHosting: false, hasIntelFlags: true })), { ipType: 'Residential', qualityLevel: 'good' });
  assert.deepEqual(plain(CoreCls.classifyOutboundIp('T-Mobile USA', 'AS21928', { isMobile: true, hasIntelFlags: true })), { ipType: 'Mobile', qualityLevel: 'good' });
  assert.deepEqual(plain(CoreCls.classifyOutboundIp('Unknown Transit Co', 'AS999999', { isAbuser: true })), { ipType: 'Business', qualityLevel: 'risky' });
  assert.deepEqual(plain(CoreCls.classifyOutboundIp('Mystery Operator', 'AS999999')), { ipType: '', qualityLevel: 'normal' });
});

test('Node labels: region codes survive numbering and separators without matching parts of words', () => {
  const r = runtime();
  try {
    for (const [name, region] of [
      ['Node 12 · Long description', 'GL'], ['Singapore node', 'SG'], ['深圳 · hk02', 'HK'],
      ['DE01', 'DE'], ['05-de-备用', 'DE'], ['USAGE', 'GL'], ['Node 04 · UK', 'UK'],
      ['US01', 'US'], ['剩余流量 20GB', 'GL'], ['Node 01 · business', 'GL'],
      ['TW-01', 'TW'], ['普通线路 / JP 2', 'JP'], ['東京 🇯🇵', 'JP']
    ]) {
      assert.equal(r.parser.inferRegionFromName(name), region, name);
    }
  } finally { r.dispose(); }
});

test('ThemeManager: readable text on surfaces, selections and status badges across all presets', () => {
  const { ThemeManager } = runtime();
  for (const seed of ThemeManager.SEED_PRESETS) {
    for (const style of ['vivid', 'tinted', 'soft', 'monochrome']) {
      for (const [mode, black] of [['light', false], ['dark', false], ['dark', true]]) {
        const p = ThemeManager.resolvePalette(mode, seed.id, style, black);
        const check = (fg, bg) => {
          const ratio = ThemeManager.contrast(p[fg], p[bg]);
          assert.ok(ratio >= 4.5, [seed.id, style, mode, black, fg, bg, ratio].join(' '));
        };
        check('onPrimary', 'primary');
        for (const bg of ['page', 'card', 'block', 'inset', 'floating', 'chrome', 'primarySoft']) {
          for (const fg of ['onSurface', 'onSurfaceVariant', 'primaryText', 'ok', 'warn', 'error']) {
            check(fg, bg);
          }
        }
        check('onErrorContainer', 'errorContainer');
        check('onOkContainer', 'okContainer');
        check('onWarnContainer', 'warnContainer');
        for (const ms of [-1, 0, 120, 360, 850]) {
          assert.ok(ThemeManager.contrast(ThemeManager.delayColor(ms, p), p.block) >= 4.5);
        }
      }
    }
  }
});

test('Motion: direct tab changes have a bounded direction, while wide sections enter vertically', () => {
  const { LexiMotion: motion } = runtime();
  const next = motion.section(0, 3, false, false);
  const previous = motion.section(3, 0, false, false);
  const shortcut = motion.section(2, 7, true, false);
  assert.ok(next.x > 0 && next.x <= 16);
  assert.equal(next.x, motion.section(0, 1, false, false).x);
  assert.equal(previous.x, -next.x);
  assert.equal(next.y, 0);
  assert.equal(shortcut.x, 0);
  assert.equal(motion.section(7, 2, true, false).y, -shortcut.y);
  assert.ok(next.scale >= 0.98 && next.scale < shortcut.scale && shortcut.scale < 1);
  assert.equal(next.scale, previous.scale);
  assert.ok(shortcut.y > 0 && shortcut.y < next.x);
  for (const spec of [next, previous, shortcut]) {
    assert.ok(spec.opacity > 0.5 && spec.opacity < 1);
    assert.ok(spec.duration > 0 && spec.duration < 250);
  }
  const idle = { duration: 0, opacity: 1, scale: 1, x: 0, y: 0 };
  for (const wide of [false, true]) {
    assert.deepEqual({ ...motion.section(0, 0, wide, false) }, idle);
    assert.deepEqual({ ...motion.section(0, 3, wide, true) }, idle);
  }
});

test('Motion: glass, docked and solid indicators track a single position and honor reduced motion', () => {
  const { LexiMotion: motion } = runtime();
  for (const selected of [0, 1, 2, 3]) {
    for (const slot of [0, 1, 2, 3]) {
      const offset = parseFloat(motion.indicatorOffset(selected, slot));
      assert.equal(slot + offset / 100, selected);
      assert.equal(motion.indicatorOffset(selected), motion.indicatorOffset(selected, 0));
    }
  }
  const icon = motion.tabIcon(true, false);
  assert.ok(icon.x > 1 && icon.x < 1.15 && icon.x === icon.y);
  assert.equal(motion.tabIcon(false, false).x, 1);
  assert.equal(motion.tabIcon(true, true).x, 1);
  assert.ok(motion.tabSelection(false).curve.damping > 0.7);
  assert.equal(motion.tabSelection(true).duration, 0);
  assert.equal(motion.tabSelection(true).curve.response, undefined);
});

test('Motion: a late frame cannot finish a newer tab entry or resume a dismissed page', () => {
  const { LexiMotion: motion, SectionAnimator } = runtime();
  const animation = new SectionAnimator();
  const pending = [], finished = [], durations = [];
  const context = {
    postFrameCallback(frame) { pending.push(frame); },
    animateTo(options, apply) { durations.push(options.duration); apply(); }
  };
  for (const [from, to] of [[0, 2], [2, 3], [3, 2]]) {
    animation.settle(context, motion.section(from, to, false, false), () => finished.push(to));
  }
  assert.deepEqual(finished, []);
  pending[0].onFrame(1);
  pending[2].onFrame(2);
  pending[1].onFrame(3);
  assert.deepEqual(finished, [2]);
  animation.settle(context, motion.section(2, 1, true, false), () => finished.push(1));
  animation.cancel();
  pending[3].onFrame(4);
  assert.deepEqual(finished, [2]);
  animation.settle(context, motion.section(2, 3, false, true), () => finished.push(3));
  assert.deepEqual(finished, [2, 3]);
  assert.equal(pending.length, 4);
  assert.deepEqual(durations, [motion.section(3, 2, false, false).duration]);
});

test('Motion: button scale respects target size and reduced motion keeps disclosure actions immediate', () => {
  const { LexiMotion: motion } = runtime();
  const icon = motion.press(false, 'icon'), button = motion.press(false), row = motion.press(false, 'row');
  assert.ok(icon.scale >= 0.95 && icon.scale < button.scale && button.scale < row.scale && row.scale < 1);
  for (const role of ['icon', 'button', 'row']) assert.equal(motion.press(true, role), null);
  const durations = [];
  let changes = 0;
  const context = { animateTo(options, apply) { durations.push(options.duration); apply(); } };
  for (const reduced of [true, false]) motion.disclose(context, reduced, () => { changes++; });
  assert.equal(changes, 2);
  assert.deepEqual(durations, [motion.DISCLOSURE]);
  assert.equal(motion.timing(motion.SELECTION, true).duration, 0);
  assert.equal(motion.navigation(false, 719), 'default');
  assert.equal(motion.navigation(false, 720), 'fade');
  for (const width of [320, 720, 1366]) assert.equal(motion.navigation(true, width), 'none');
});

test('Motion: dialogs get fresh effects and immediately respect live accessibility changes', () => {
  const appStorage = new Map();
  const { LexiMotion: motion, PresentationStyle, ThemeManager } = runtime({ appStorage });
  const palette = ThemeManager.resolvePalette('light', 'amber', 'vivid', false);
  const alert = () => PresentationStyle.discard(palette, false, 'draft', () => {}).transition;
  const first = alert(), second = alert();
  assert.notEqual(first.enter, second.enter);
  assert.notEqual(first.enter.paired, second.enter.paired);
  assert.equal(first.enter.kind, 'opacity');
  assert.equal(first.enter.paired.kind, 'scale');
  assert.ok(first.enter.paired.value.x > 1 && first.enter.paired.value.x < 1.1);
  assert.equal(first.enter.paired.value.x, first.enter.paired.value.y);
  assert.equal(first.enter.options.curve.damping, 1);
  assert.equal(first.exit.kind, 'opacity');
  assert.equal(first.exit.paired, undefined);
  assert.ok(first.exit.options.duration < 200);
  appStorage.set('lexiWindowWidthVp', 1024);
  const wide = alert();
  assert.ok(wide.enter.paired.value.x > first.enter.paired.value.x && wide.enter.paired.value.x < 1.2);
  assert.equal(motion.launch(false).enter.kind, 'identity');
  assert.equal(motion.step(false, true).enter.paired.value.x, -motion.step(false, false).enter.paired.value.x);
  assert.ok(motion.step(false).enter.paired.value.y > 0);
  appStorage.set('lexiReduceMotion', true);
  const notice = PresentationStyle.notice(palette, { message: 'done' });
  for (const effect of [alert(), notice.transition, motion.step(true), motion.dock(true), motion.launch(true)]) {
    assert.equal(effect.kind, 'identity');
  }
  appStorage.set('lexiReduceMotion', false);
  assert.equal(alert().enter.kind, 'opacity');

  // ActionSheet and inline popup panel transitions adapt to viewport width and reduceMotion.
  appStorage.set('lexiWindowWidthVp', 390);
  const compactSheet = PresentationStyle.actionSheet(palette, 390, 'DNS', 'Choose', ['A', 'B'], false, () => {});
  assert.equal(compactSheet.alignment, 'bottom');
  assert.equal(compactSheet.offset.dy, -16);
  assert.equal(compactSheet.transition.enter.kind, 'opacity');
  assert.equal(compactSheet.transition.enter.paired.kind, 'translate');
  assert.ok(compactSheet.transition.enter.paired.value.y > 0);
  assert.equal(compactSheet.transition.exit.kind, 'opacity');
  assert.equal(compactSheet.transition.exit.paired.kind, 'translate');

  appStorage.set('lexiWindowWidthVp', 1024);
  const wideSheet = PresentationStyle.actionSheet(palette, 1024, 'DNS', 'Choose', ['A', 'B'], false, () => {});
  assert.equal(wideSheet.alignment, 'center');
  assert.equal(wideSheet.offset.dy, 0);
  assert.equal(wideSheet.transition.enter.paired.kind, 'scale');

  const panel = motion.panel(false);
  assert.equal(panel.enter.kind, 'opacity');
  assert.equal(panel.enter.paired.kind, 'scale');
  assert.equal(panel.enter.paired.paired.kind, 'translate');
  assert.equal(panel.exit.kind, 'opacity');
  assert.equal(panel.exit.paired.kind, 'translate');

  const popover = motion.popover(false);
  assert.equal(popover.enter.kind, 'opacity');
  assert.equal(popover.enter.paired.kind, 'scale');
  assert.equal(popover.enter.paired.value.centerX, '88%');
  assert.equal(popover.enter.paired.value.centerY, '0%');
  assert.equal(popover.exit.kind, 'opacity');
  assert.equal(popover.exit.paired.kind, 'scale');

  appStorage.set('lexiReduceMotion', true);
  assert.equal(motion.actionSheet(true).kind, 'identity');
  assert.equal(motion.panel(true).kind, 'identity');
  assert.equal(motion.popover(true).kind, 'identity');
  assert.equal(PresentationStyle.actionSheet(palette, 390, 'DNS', 'Choose', ['A'], false, () => {}).transition.kind, 'identity');
});

test('Presentation: overlapping sheets share one backdrop per window and preserve native dismissal', () => {
  const { PresentationStyle: style, LexiMotion: motion, ThemeManager } = runtime();
  const palette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  const a = { getWindowId: () => 12 }, b = { getWindowId: () => 14 };
  const transitions = [], other = [];
  const detach = style.observeSheets(a, covered => transitions.push(covered));
  const close = style.observeSheets(b, covered => other.push(covered));
  const hooks = { onDisappear() {}, onWillDismiss() {} };
  const first = style.windowSheet(a, palette, 360, 'form', hooks);
  const second = style.windowSheet(a, palette, 360);
  const third = style.windowSheet(b, palette, 920);
  assert.equal(first.onDisappear, hooks.onDisappear);
  assert.equal(first.onWillDismiss, hooks.onWillDismiss);
  first.onWillAppear();
  first.onWillDismiss();
  second.onWillAppear();
  third.onWillAppear();
  first.onWillDisappear();
  assert.deepEqual(transitions, [true]);
  second.onWillDisappear();
  second.onWillDisappear();
  assert.deepEqual(transitions, [true, false]);
  assert.deepEqual(other, [true]);
  third.onWillDisappear();
  assert.deepEqual(other, [true, false]);
  detach();
  close();
  first.onWillAppear();
  assert.deepEqual(transitions, [true, false]);
  const compact = motion.backdropScale(1, false, false);
  const wide = motion.backdropScale(1, false, true);
  assert.ok(compact > 0.96 && compact < wide && wide < 1);
  assert.equal(motion.backdropScale(0, false, false), 1);
  assert.equal(motion.backdropScale(1, true, false), 1);
  assert.equal(motion.backdropTiming().curve.damping, 1);
});

test('Presentation: short windows and large fonts leave room for log sheet actions', () => {
  const { PresentationStyle: style } = runtime();
  assert.equal(style.logPreviewHeight(0, 1), 232);
  assert.equal(style.logPreviewHeight(810, 1), 232);
  assert.equal(style.logPreviewHeight(1440, 1), 232);
  assert.ok(style.logPreviewHeight(640, 1.45) < 160);
  assert.ok(style.logPreviewHeight(640, 1.45) < style.logPreviewHeight(640, 1));
  assert.equal(style.logPreviewHeight(320, 2), 132);
});

test('Presentation: sheet sizes, keyboard avoidance and dismissal callbacks follow the window', () => {
  const { PresentationStyle, ThemeManager } = runtime();
  const palette = ThemeManager.resolvePalette('light', 'amber', 'vivid', false);
  assert.equal(PresentationStyle.editorMaxHeight(599, 910), '100%');
  assert.equal(PresentationStyle.editorMaxHeight(600, 0), '100%');
  for (const height of [360, 540, 960, 1200]) {
    const limit = PresentationStyle.editorMaxHeight(960, height);
    assert.ok(limit > height * 0.8 && limit < height * 0.9);
  }
  const small = PresentationStyle.sheet(palette, 359);
  assert.equal(small.preferType, 'bottom');
  assert.equal(small.height, 'fit');
  assert.equal(small.keyboardAvoidMode, 'moveAndResize');
  assert.equal(small.detents, undefined);
  assert.equal(small.radius.bottomLeft, 0);
  assert.equal(small.backgroundColor, palette.card);
  assert.equal(small.maskColor, palette.scrim);
  assert.equal(small.enableOutsideInteractive, false);
  const shortForm = PresentationStyle.sheet(palette, 360, 'form');
  assert.equal(shortForm.height, '74%');
  assert.equal(shortForm.keyboardAvoidMode, 'resize');
  assert.deepEqual(Array.from(shortForm.detents), ['74%', '95%']);
  const tallForm = PresentationStyle.sheet(palette, 320, 'largeForm');
  assert.equal(tallForm.height, '86%');
  assert.deepEqual(Array.from(tallForm.detents), ['86%', '95%']);
  const hooks = { onWillDismiss() {}, onDisappear() {} };
  const form = PresentationStyle.sheet(palette, 599, 'large', hooks);
  assert.equal(form.preferType, 'bottom');
  assert.deepEqual(Array.from(form.detents), ['86%', '95%']);
  assert.equal(form.dragBar, true);
  assert.equal(form.keyboardAvoidMode, 'resize');
  assert.equal(form.onWillDismiss, hooks.onWillDismiss);
  assert.equal(form.onDisappear, hooks.onDisappear);
  for (const width of [600, 840, 1200]) {
    const wide = PresentationStyle.sheet(palette, width, 'large');
    assert.equal(wide.preferType, 'center');
    assert.equal(wide.height, '86%');
    assert.equal(wide.dragBar, false);
    assert.equal(wide.detents, undefined);
    assert.equal(wide.radius.bottomRight, wide.radius.topRight);
    assert.equal(wide.onWillDismiss, undefined);
    for (const size of ['form', 'largeForm']) {
      const editor = PresentationStyle.sheet(palette, width, size);
      assert.equal(editor.preferType, 'center');
      assert.equal(editor.height, 'fit');
      assert.equal(editor.keyboardAvoidMode, 'resize');
      assert.equal(editor.detents, undefined);
    }
  }
});

test('Presentation: keyboard visibility is independent of navigation insets and resets on detach', () => {
  const appStorage = new Map([['lexiBottomInset', 20]]);
  const r = runtime({ appStorage });
  try {
    const controller = r.windowTheme();
    const keyboard = height => controller.avoidListener({ type: 3, area: { bottomRect: { height } } });
    keyboard(880);
    assert.equal(appStorage.get('lexiKeyboardVisible'), true);
    assert.equal(appStorage.get('lexiBottomInset'), 20);
    controller.avoidListener({ type: 0, area: { bottomRect: { height: 0 } } });
    assert.equal(appStorage.get('lexiKeyboardVisible'), true);
    keyboard(0);
    assert.equal(appStorage.get('lexiKeyboardVisible'), false);
    keyboard(720);
    controller.detach();
    assert.equal(appStorage.get('lexiKeyboardVisible'), false);
  } finally { r.dispose(); }
});

test('Presentation: alerts preserve actions and keep destructive choices out of default focus', () => {
  const { PresentationStyle, ThemeManager } = runtime();
  for (const mode of ['light', 'dark']) {
    const palette = ThemeManager.resolvePalette(mode, 'blue', 'vivid', false);
    let result = 'draft';
    const alert = PresentationStyle.discard(palette, mode === 'dark', 'test', () => { result = 'discarded'; });
    assert.equal(alert.alignment, 'center');
    assert.equal(alert.primaryButton.defaultFocus, true);
    assert.notEqual(alert.secondaryButton.defaultFocus, true);
    assert.equal(alert.primaryButton.value, mode === 'dark' ? 'Keep editing' : '继续编辑');
    assert.equal(alert.secondaryButton.backgroundColor, palette.errorContainer);
    assert.equal(alert.secondaryButton.fontColor, palette.onErrorContainer);
    alert.primaryButton.action();
    assert.equal(result, 'draft');
    alert.secondaryButton.action();
    assert.equal(result, 'discarded');
    const normal = PresentationStyle.choice(palette, 'normal', {
      message: 'test',
      primaryButton: { value: 'Cancel', action: () => { result = 'cancelled'; } },
      secondaryButton: { value: 'Save', action: () => { result = 'saved'; } }
    });
    assert.equal(normal.secondaryButton.backgroundColor, palette.primary);
    normal.primaryButton.action();
    assert.equal(result, 'cancelled');
    normal.secondaryButton.action();
    assert.equal(result, 'saved');
    const notice = PresentationStyle.notice(palette, {
      message: 'test', confirm: { value: 'OK', action: () => { result = 'ok'; } }
    });
    assert.equal(notice.confirm.fontColor, palette.primaryText);
    notice.confirm.action();
    assert.equal(result, 'ok');
  }
});

test('Immersive Light: guards API 26.0.0, caches tier-aware materials, and respects reduceMotion', () => {
  // Below API 26.0.0: never reports supported and never returns Material.empty.
  const pre26 = runtime({ vpnHooks: { apiAvailable: () => false, materialSupported: true } });
  try {
    const { ImmersiveTitleStyle, ThemeManager } = pre26;
    const palette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
    assert.equal(ImmersiveTitleStyle.isSupported(), false);
    assert.equal(ImmersiveTitleStyle.emptyMaterial(), undefined);
    assert.equal(ImmersiveTitleStyle.dockMaterial(palette, false), undefined);
    assert.equal(ImmersiveTitleStyle.sheetMaterial(palette, true), undefined);
    assert.equal(ImmersiveTitleStyle.background(palette, true, false), palette.card);
    assert.equal(ImmersiveTitleStyle.background(palette, true, true), palette.primary);
  } finally { pre26.dispose(); }

  // High-computing API 26.0.0 device: translucent tints, caching, colorInvert & reduceMotion.
  const high = runtime({
    vpnHooks: { apiAvailable: v => v === '26.0.0', materialSupported: true, materialLevel: 0 }
  });
  try {
    const { ImmersiveTitleStyle, ThemeManager } = high;
    const dark = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
    const light = ThemeManager.resolvePalette('light', 'amber', 'vivid', false);
    assert.equal(ImmersiveTitleStyle.isSupported(), true);
    assert.equal(ImmersiveTitleStyle.isLowPower(), false);
    assert.equal(ImmersiveTitleStyle.background(dark, true, false), 'transparent');
    assert.equal(ImmersiveTitleStyle.background(dark, false, false), dark.card);

    const idleDark = ImmersiveTitleStyle.material(dark, true, false, false);
    const idleDarkAgain = ImmersiveTitleStyle.material(dark, true, false, false);
    assert.strictEqual(idleDark, idleDarkAgain);
    assert.equal(idleDark.options.style, 0);
    assert.equal(idleDark.options.materialColor, '#5C' + dark.card.substring(1));
    assert.equal(idleDark.options.colorInvert, true);
    assert.equal(idleDark.options.interactive, true);
    assert.equal(idleDark.options.lightEffect.color, dark.primary);
    assert.equal(ImmersiveTitleStyle.iconForeground(dark, true, false).resource, 'sys.color.icon_primary');
    assert.equal(ImmersiveTitleStyle.foreground(dark, true, false).resource, 'sys.color.font_primary');

    const reduced = ImmersiveTitleStyle.material(dark, true, false, true);
    assert.equal(reduced.options.interactive, false);

    const activeDark = ImmersiveTitleStyle.material(dark, true, true, false);
    assert.equal(activeDark.options.colorInvert, false);
    assert.ok(activeDark.options.materialColor.startsWith('#BA'));
    assert.equal(ImmersiveTitleStyle.foreground(dark, true, true), dark.onPrimary);

    const disabled = ImmersiveTitleStyle.material(dark, false, false, false);
    assert.equal(disabled.kind, 'empty');

    const dock = ImmersiveTitleStyle.dockMaterial(light, false);
    assert.equal(dock.options.style, 1);
    assert.equal(dock.options.materialColor, '#40' + light.floating.substring(1));
    assert.equal(dock.options.interactive, true);
    assert.equal(dock.options.lightEffect.color, light.primary);
    assert.equal(ImmersiveTitleStyle.dockMaskColor(dark), '#A6' + dark.page.substring(1));

    const sel = ImmersiveTitleStyle.selectMaterial(dark, true, false);
    assert.equal(sel.options.style, 0);
    assert.equal(sel.options.applyShadow, false);
    const menu = ImmersiveTitleStyle.menuMaterial(dark, true);
    assert.equal(menu.options.style, 3);
    assert.equal(menu.options.applyShadow, true);
    assert.equal(ImmersiveTitleStyle.selectMaterial(dark, false, false).kind, 'empty');
    assert.equal(ImmersiveTitleStyle.menuMaterial(dark, false).kind, 'empty');
    assert.equal(ImmersiveTitleStyle.controlMaterial(true), undefined);
    assert.equal(ImmersiveTitleStyle.controlMaterial(false).kind, 'empty');

    const scrollTitle = ImmersiveTitleStyle.titleBarOptions(true, true);
    assert.equal(scrollTitle.backgroundColor, undefined);
    assert.equal(scrollTitle.scrollEffectOptions.scrollEffectType, 'gradual_blur');
    assert.equal(scrollTitle.scrollEffectOptions.blurEffectiveStartOffset.value, 0);
    assert.equal(scrollTitle.scrollEffectOptions.blurEffectiveEndOffset.value, 8);
    assert.equal(scrollTitle.systemMaterial, undefined);
    const fixedTitle = ImmersiveTitleStyle.titleBarOptions(true, false);
    assert.equal(fixedTitle.backgroundColor, 'transparent');
    assert.equal(fixedTitle.scrollEffectOptions, undefined);
    assert.equal(fixedTitle.systemMaterial.kind, 'empty');
    assert.equal(ImmersiveTitleStyle.scrim(dark), '#99' + dark.page.substring(1));
    assert.equal(ImmersiveTitleStyle.scrimMid(dark), '#4D' + dark.page.substring(1));
    assert.equal(ImmersiveTitleStyle.scrimTransparent(dark), '#00' + dark.page.substring(1));
  } finally { high.dispose(); }

  // Low-computing SMOOTH device: degrades to opaque theme tints without blur ghosting.
  const low = runtime({
    vpnHooks: { apiAvailable: v => v === '26.0.0', materialSupported: true, materialLevel: 2 }
  });
  try {
    const { ImmersiveTitleStyle, ThemeManager } = low;
    const light = ThemeManager.resolvePalette('light', 'blue', 'vivid', false);
    assert.equal(ImmersiveTitleStyle.isLowPower(), true);
    const btn = ImmersiveTitleStyle.material(light, true, false, false);
    assert.equal(btn.options.materialColor, light.card);
    assert.equal(btn.options.colorInvert, false);
    assert.equal(btn.options.interactive, false);
    assert.equal(btn.options.lightEffect, null);
    assert.equal(ImmersiveTitleStyle.iconForeground(light, true, false), light.onSurface);
    assert.equal(ImmersiveTitleStyle.dockMaterial(light, false).options.materialColor, light.floating);
  } finally { low.dispose(); }
});

test('Immersive Light: sheets and alerts follow the in-app liquid glass toggle without conflicting backgrounds', () => {
  const appStorage = new Map([['lexiLiquidGlass', true]]);
  const r = runtime({
    appStorage,
    vpnHooks: { apiAvailable: v => v === '26.0.0', materialSupported: true, materialLevel: 0 }
  });
  try {
    const { PresentationStyle, ThemeManager } = r;
    const palette = ThemeManager.resolvePalette('dark', 'indigo', 'tinted', false);

    // Liquid Glass ON: ULTRA_THICK material set, solid backgroundColor omitted.
    const glassSheet = PresentationStyle.sheet(palette, 390, 'large');
    assert.equal(glassSheet.backgroundColor, undefined);
    assert.equal(glassSheet.systemMaterial.options.style, 4);
    assert.equal(glassSheet.systemMaterial.options.materialColor, '#9E' + palette.card.substring(1));

    const glassAlert = PresentationStyle.notice(palette, { message: 'ok' });
    assert.equal(glassAlert.backgroundColor, undefined);
    assert.equal(glassAlert.systemMaterial.options.style, 4);

    // Liquid Glass OFF: solid backgroundColor restored, AlertDialog passes Material.empty.
    appStorage.set('lexiLiquidGlass', false);
    const solidSheet = PresentationStyle.sheet(palette, 390, 'large');
    assert.equal(solidSheet.backgroundColor, palette.card);
    assert.equal(solidSheet.systemMaterial, undefined);

    const solidAlert = PresentationStyle.choice(palette, 'normal', {
      message: 'save',
      primaryButton: { value: 'No', action: () => {} },
      secondaryButton: { value: 'Yes', action: () => {} }
    });
    assert.equal(solidAlert.backgroundColor, palette.card);
    assert.equal(solidAlert.systemMaterial.kind, 'empty');
  } finally { r.dispose(); }
});

test('Immersive Light: window controller computes 4-edge cutout insets and resets on detach', () => {
  const appStorage = new Map();
  const r = runtime({ appStorage });
  try {
    const controller = r.windowTheme();
    const emptyRect = { left: 0, top: 0, width: 0, height: 0 };
    const fakeWindow = {
      getWindowSystemBarProperties: () => ({}),
      setWindowSystemBarProperties: () => Promise.resolve(),
      getWindowProperties: () => ({ windowRect: { width: 2400, height: 1080 } }),
      getUIContext: () => ({ px2vp: px => px / 3 }),
      getWindowAvoidArea: type => {
        if (type === 0) return { topRect: { left: 0, top: 0, width: 2400, height: 90 }, leftRect: emptyRect, rightRect: emptyRect, bottomRect: emptyRect };
        if (type === 1) return { topRect: emptyRect, leftRect: { left: 12, top: 300, width: 84, height: 120 }, rightRect: { left: 2340, top: 0, width: 60, height: 100 }, bottomRect: emptyRect };
        return { topRect: emptyRect, leftRect: emptyRect, rightRect: emptyRect, bottomRect: { left: 0, top: 1020, width: 2400, height: 60 } };
      },
      on() {},
      off() {},
      getWindowStatus: () => 1,
      getTitleButtonRect: () => ({ width: 0, right: 0 })
    };
    const fakeContext = {
      config: { colorMode: 0, fontSizeScale: 1 },
      getApplicationContext: () => ({ setColorMode() {} })
    };
    controller.attach(fakeWindow, fakeContext);
    assert.equal(appStorage.get('lexiTopInset'), 30);
    assert.equal(appStorage.get('lexiBottomInset'), 20);
    assert.equal(appStorage.get('lexiLeftInset'), 32);
    assert.equal(appStorage.get('lexiRightInset'), 20);
    controller.detach();
    assert.equal(appStorage.get('lexiLeftInset'), 0);
    assert.equal(appStorage.get('lexiRightInset'), 0);
  } finally { r.dispose(); }
});

test('Presentation: service status takes precedence over stale timings and color', () => {
  const { ServicePresentation, ThemeManager } = runtime();
  const palette = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
  for (const [enabled, status, delayMs, zh, en, color] of [
    [false, 'available', 31, '已关闭', 'Off', palette.onSurfaceVariant],
    [true, 'checking', 21, '检测中…', 'Checking…', palette.onSurfaceVariant],
    [true, 'restricted', 28, '受限', 'Restricted', palette.warn],
    [true, 'available', 0, '可用', 'Available', palette.ok],
    [true, 'available', -1, '可用', 'Available', palette.ok],
    [true, 'unavailable', 20, '不可用', 'Unavailable', palette.error],
    [true, 'available', 34, '34 ms', '34 ms'],
    [true, 'unavailable', 0, '待检测', 'Pending'],
    [true, 'unavailable', -1, '检测失败', 'Failed']
  ]) {
    const item = { enabled, status, delayMs };
    assert.equal(ServicePresentation.label(item, false), zh);
    assert.equal(ServicePresentation.label(item, true), en);
    assert.equal(ServicePresentation.color(item, palette), color ?? ThemeManager.delayColor(delayMs, palette));
  }
});

test('Presentation: accent names reflow for narrow cards, English and larger text', () => {
  const { ResponsiveLayout } = runtime();
  assert.equal(ResponsiveLayout.appearanceColumns(297, 1, false), 2);
  assert.equal(ResponsiveLayout.appearanceColumns(297, 1, true), 1);
  assert.equal(ResponsiveLayout.appearanceColumns(420, 1, false), 3);
  assert.equal(ResponsiveLayout.appearanceColumns(420, 1.6, false), 2);
  assert.equal(ResponsiveLayout.appearanceColumns(700, 1.35, true), 3);
  assert.equal(ResponsiveLayout.appearanceColumns(228, 2, true), 1);
});

test('Appearance: reuse the palette and only notify the window when the selected mode changes', () => {
  const r = runtime();
  try {
    const { ThemeManager } = r;
    const base = ThemeManager.resolvePalette('light', 'amber', 'vivid', false);
    assert.strictEqual(ThemeManager.resolvePalette('light', 'amber', 'vivid', false), base);
    assert.notStrictEqual(ThemeManager.resolvePalette('light', 'amber', 'soft', false), base);
    assert.notStrictEqual(ThemeManager.resolvePalette('light', 'blue', 'vivid', false), base);
    const dark = ThemeManager.resolvePalette('dark', 'amber', 'vivid', false);
    assert.notStrictEqual(dark, base);
    assert.notStrictEqual(ThemeManager.resolvePalette('dark', 'amber', 'vivid', true), dark);
    const changes = [];
    const context = { getApplicationContext: () => ({ setColorMode: value => changes.push(value) }) };
    const controller = r.windowTheme();
    for (const mode of ['light', 'light', 'dark', 'dark', 'auto', 'auto', 'light']) {
      controller.applyColorMode(context, mode);
    }
    assert.deepEqual(changes, [1, 0, -1, 1]);
    assert.equal(controller.applyColorMode({ getApplicationContext: () => {
      throw Error('Window unavailable');
    } }, 'dark'), false);
    assert.equal(controller.applyColorMode(context, 'dark'), true);
    assert.deepEqual(changes, [1, 0, -1, 1, 0]);
  } finally { r.dispose(); }
});

test('ThemeManager: launch backgrounds and widget defaults match the light and dark app palettes', () => {
  const r = runtime();
  try {
    const roles = {
      start_window_background: 'page', widget_bg: 'card', widget_block: 'block',
      widget_on_surface: 'onSurface', widget_on_surface_variant: 'onSurfaceVariant',
      widget_primary: 'primary', widget_on_primary: 'onPrimary', widget_primary_soft: 'primarySoft', widget_ok: 'ok'
    };
    for (const [folder, mode] of [['base', 'light'], ['dark', 'dark']]) {
      const filename = path.join(root, 'entry/src/main/resources', folder, 'element/color.json');
      const colors = JSON.parse(fs.readFileSync(filename, 'utf8')).color;
      const values = Object.fromEntries(colors.map(({ name, value }) => [name, value]));
      const p = r.ThemeManager.resolvePalette(mode, 'amber', 'vivid', false);
      for (const [resource, role] of Object.entries(roles)) {
        assert.equal(values[resource], p[role], folder + ' ' + resource);
      }
      assert.ok(r.ThemeManager.contrast(values.widget_muted, values.widget_bg) >= 3);
    }
  } finally { r.dispose(); }
});

test('Dashboard: profile counts exclude group aliases and built-in routes', async () => {
  const r = await imported();
  try {
    const profile = r.store.getCurrentProfile();
    assert.ok(r.store.proxyNodes.length > profile.proxiesCount);
    assert.equal(r.ProfileSummary.dashboardCounts(profile, false), '2 个策略组 · 3 个节点');
    assert.equal(r.ProfileSummary.dashboardCounts(profile, true), '2 groups · 3 nodes');
    assert.equal(r.ProfileSummary.dashboardCounts({ groupsCount: 1, proxiesCount: 1 }, true), '1 group · 1 node');
    assert.match(r.ProfileSummary.dashboardCounts(null, false), /导入/);
  } finally { r.dispose(); }
});

test('Dashboard: the extra VPN shortcut is optional and saved visibility and order survive a restart', () => {
  const r = runtime();
  try {
    const shortcut = r.store.dashboardWidgets.findIndex(item => item.id === 'vpnButton');
    assert.ok(shortcut > 0);
    assert.equal(r.store.dashboardWidgets[shortcut].enabled, false);
    assert.equal(r.store.dashboardWidgets.find(item => item.id === 'currentOutbound').enabled, true);
    r.store.toggleDashboardWidget('vpnButton');
    r.store.moveDashboardWidget(shortcut, -1);
    r.store.persistState();
    r.AppStateStore.instance = null;
    const restored = r.AppStateStore.getInstance();
    restored.initialize('/sandbox');
    assert.equal(restored.dashboardWidgets[shortcut - 1].id, 'vpnButton');
    assert.equal(restored.dashboardWidgets[shortcut - 1].enabled, true);
  } finally { r.dispose(); }
});

test('ResponsiveLayout: computes phone, tablet, and PC 2in1 breakpoints', () => {
  const { ResponsiveLayout } = runtime();
  assert.equal(ResponsiveLayout.isCompact(390), true);
  assert.equal(ResponsiveLayout.dashboardColumns(390), 1);
  assert.equal(ResponsiveLayout.proxyColumnsTemplate(320), '1fr');
  assert.equal(ResponsiveLayout.proxyColumnsTemplate(359), '1fr');
  assert.equal(ResponsiveLayout.proxyColumnsTemplate(360), '1fr 1fr');
  assert.equal(ResponsiveLayout.proxyColumnsTemplate(390), '1fr 1fr');

  assert.equal(ResponsiveLayout.isMedium(768), true);
  assert.equal(ResponsiveLayout.dashboardColumns(768), 2);
  assert.equal(ResponsiveLayout.proxyColumnsTemplate(768), '1fr 1fr 1fr');
  assert.equal(ResponsiveLayout.floatingBarWidth(768, 'floating'), 480);

  assert.equal(ResponsiveLayout.isExpanded(1280), true);
  assert.equal(ResponsiveLayout.dashboardColumns(1280), 3);
  assert.equal(ResponsiveLayout.proxyColumnsTemplate(1280), '1fr 1fr 1fr 1fr');
  assert.equal(ResponsiveLayout.bottomContentPadding(1280, 0), 28);
  assert.equal(ResponsiveLayout.bottomContentPadding(390, 14), 118);
  assert.equal(ResponsiveLayout.secondaryBottomPadding(0), 28);
  assert.equal(ResponsiveLayout.secondaryBottomPadding(14), 42);
  assert.equal(ResponsiveLayout.cardRadius(390), 22);
  assert.equal(ResponsiveLayout.cardRadius(768), 20);
  assert.equal(ResponsiveLayout.cardRadius(1280), 20);
  assert.equal(ResponsiveLayout.dashboardGap(1280), 16);

  const sampleWidgets = [
    'currentOutbound', 'networkSpeed', 'outboundMode', 'vpnButton', 'profiles',
    'serviceStatus', 'proxyGroups', 'connectionStats', 'intranetIp', 'memoryInfo'
  ].map(id => ({ id, titleKey: id, descKey: id, enabled: true, removable: true, desktopOnly: false }));
  const cols3 = ResponsiveLayout.packDashboardColumns(sampleWidgets, 3, false, 0);
  assert.equal(cols3.length, 3);
  assert.equal(cols3[0][0].id, 'currentOutbound');
  assert.equal(cols3[1][0].id, 'networkSpeed');
  assert.equal(cols3[2][0].id, 'outboundMode');
  assert.equal(cols3.reduce((sum, col) => sum + col.length, 0), 10);
  const heights3 = cols3.map(col => col.reduce((s, w) => s + ResponsiveLayout.estimateDashboardWidgetHeight(w.id, false, 0) + 16, 0));
  assert.ok(Math.max(...heights3) - Math.min(...heights3) <= 150, `3-col Bento spread should stay balanced: ${heights3.join(',')}`);

  const cols2 = ResponsiveLayout.packDashboardColumns(sampleWidgets, 2, true, 3);
  assert.equal(cols2.length, 2);
  assert.equal(cols2[0][0].id, 'currentOutbound');
  assert.equal(cols2[1][0].id, 'networkSpeed');
  assert.equal(cols2.reduce((sum, col) => sum + col.length, 0), 10);
  const heights2 = cols2.map(col => col.reduce((s, w) => s + ResponsiveLayout.estimateDashboardWidgetHeight(w.id, true, 3) + 16, 0));
  assert.ok(Math.max(...heights2) - Math.min(...heights2) <= 120, `2-col Bento spread should stay balanced: ${heights2.join(',')}`);
});

test('KeepAlive & Network Recovery: injects keep-alive YAML, tracks continuous task, pauses/resumes polling, and keeps the tunnel on netId change', async () => {
  let extension = null;
  const r = runtime({
    loaded: true,
    realTimers: true,
    vpnHooks: {
      onStartAbility: () => {
        extension = new r.LexiVpnExtension();
        extension.onCreate();
      },
      onStopAbility: () => {
        if (extension) extension.onDestroy();
      },
      httpHandler: (url, options) => {
        if (url.endsWith('/version')) return { responseCode: 200, result: JSON.stringify({ version: 'mihomo-test' }) };
        if (url.endsWith('/configs') && options.method === 'PATCH') return { responseCode: 204, result: '' };
        if (url.endsWith('/configs')) return { responseCode: 200, result: JSON.stringify({ mode: 'rule' }) };
        if (url.includes('/proxies/')) return { responseCode: 200, result: JSON.stringify({ now: '出口 B' }) };
        if (url.endsWith('/connections')) return { responseCode: 200, result: JSON.stringify({ uploadTotal: 1048576, downloadTotal: 2097152, connections: [] }) };
        if (url.endsWith('/cache/fakeip/flush')) return { responseCode: 204, result: '' };
        return { responseCode: 200, result: '{}' };
      }
    }
  });
  try {
    r.BackgroundKeepAlive.setAbilityContext({ bundleName: 'com.lovexjy.lexiclash' });
    await r.store.addNewProfile('主配置', '', 'file', fixture);
    const started = await r.store.toggleRunningAsync();
    assert.equal(started, true);
    assert.ok(r.disk.get('/sandbox/config.yaml').includes('keep-alive-interval: 15'));
    assert.ok(r.disk.get('/sandbox/config.yaml').includes('keep-alive-idle: 60'));
    await new Promise(resolve => setTimeout(resolve, 15)); // Notifications finish after connection readiness.
    assert.equal(r.vpnState.keepAliveStarts.length, 1);
    assert.equal(r.BackgroundKeepAlive.isActive(), true);

    // Aged status timestamp (>15s during OS sleep) stays healthy if /version controller answers
    const st = JSON.parse(r.disk.get('/sandbox/vpn-status.json'));
    st.updatedAt = Date.now() - 60000;
    r.disk.set('/sandbox/vpn-status.json', JSON.stringify(st));
    assert.equal(await r.store.vpnManager.isSessionHealthy(), true);

    // Backgrounding pauses heavy 1s polling; foregrounding resumes cleanly without dropping VPN
    r.store.setAppInForeground(false);
    await new Promise(res => setTimeout(res, 25));
    const reqsAtBg = r.httpState.requests.length;
    await new Promise(res => setTimeout(res, 35));
    // Accelerated timers run several two-minute notification updates in this window.
    const bgRequests = r.httpState.requests.slice(reqsAtBg);
    assert.ok(bgRequests.length > 0 && bgRequests.every(req => req.url.endsWith('/connections')));
    assert.ok(r.vpnState.notifications.length >= 2);
    assert.equal(r.vpnState.notifications.at(-1).id, 71);
    assert.equal(r.vpnState.notifications.at(-1).content.systemLiveView.text, '已传输 3.00 MiB');
    r.store.setAppInForeground(true);
    await new Promise(res => setTimeout(res, 40));
    assert.equal(r.store.isRunning, true);

    // Handover releases upstream sockets while preserving the same system VPN.
    const conn = r.vpnState.netConnections[r.vpnState.netConnections.length - 1];
    const startCallsBefore = r.vpnState.startCalls.length;
    const beforeHandover = r.httpState.requests.length;
    r.store.setAppInForeground(false);
    conn._emit('netAvailable', { netId: 100 });
    conn._emit('netAvailable', { netId: 202 });
    const waitDeadline = Date.now() + 500;
    const closedUpstream = () => r.httpState.requests.slice(beforeHandover).some(req => req.url.endsWith('/connections') && req.options.method === 'DELETE');
    while (Date.now() < waitDeadline && !closedUpstream()) {
      await new Promise(res => setTimeout(res, 15));
    }
    assert.ok(closedUpstream());
    assert.equal(r.vpnState.startCalls.length, startCallsBefore);
    assert.equal(r.vpnState.tunDestroyed, 0);
    assert.equal(r.store.isRunning, true);

    await r.store.toggleRunningAsync();
    assert.equal(r.vpnState.keepAliveStops, 1);
    assert.equal(r.BackgroundKeepAlive.isActive(), false);
    const stoppedCount = r.vpnState.notifications.length;
    await new Promise(res => setTimeout(res, 30));
    assert.equal(r.vpnState.notifications.length, stoppedCount);
  } finally {
    r.BackgroundKeepAlive.setAbilityContext(null);
    r.dispose();
  }
});

test('KeepAlive: an open-ended transfer stays unfinished while displaying real traffic, including idle updates', async () => {
  const r = runtime({ realTimers: true });
  try {
    await r.BackgroundKeepAlive.start('com.lovexjy.lexiclash', 'EntryAbility', async () => 3145728);
    assert.deepEqual(Array.from(r.vpnState.keepAliveStarts[0].backgroundTaskModes), [1]);
    assert.deepEqual(Array.from(r.vpnState.keepAliveStarts[0].backgroundTaskSubmodes), [3]);
    await new Promise(resolve => setTimeout(resolve, 35));
    assert.ok(r.vpnState.notifications.length >= 2);
    for (const notification of r.vpnState.notifications) {
      assert.equal(notification.id, 71);
      assert.equal(notification.isAlertOnce, true);
      assert.equal(notification.template.name, 'downloadTemplate');
      assert.ok(notification.template.data.progressValue >= 1 && notification.template.data.progressValue <= 99);
      assert.equal(notification.template.data.fileName, '已传输 3.00 MiB');
    }
    assert.notEqual(
      r.vpnState.notifications[1].template.data.progressValue,
      r.vpnState.notifications[0].template.data.progressValue,
      'Rolling progressValue must advance on idle updates to prevent 10-minute TASK_DETECTION cancel'
    );
    await r.BackgroundKeepAlive.stop();
    assert.deepEqual(r.vpnState.keepAliveStoppedIds, [91]);
  } finally { r.dispose(); }
});

test('KeepAlive API 26.0.0 runtime: keeps the manual live-view fallback', async () => {
  const r = runtime({ realTimers: true });
  try {
    await r.BackgroundKeepAlive.start('com.lovexjy.lexiclash', 'EntryAbility', async () => 3145728);
    assert.equal(r.vpnState.keepAliveStarts[0].progressInfo, undefined);
    await new Promise(resolve => setTimeout(resolve, 25));
    assert.equal(r.vpnState.dataTransferProgress.length, 0);
    assert.ok(r.vpnState.notifications.length >= 2);
    await r.BackgroundKeepAlive.stop();
  } finally { r.dispose(); }
});

test('KeepAlive: a rejected initial notification rolls back its task and leaves the start/stop queue usable', async () => {
  let rejectNotification = true;
  const r = runtime({ vpnHooks: { publishNotification: () => {
    if (rejectNotification) throw { code: 1600004, message: 'Notification disabled' };
  } } });
  try {
    await assert.rejects(r.BackgroundKeepAlive.start('com.lovexjy.lexiclash', 'EntryAbility', async () => 0), /1600004/);
    assert.equal(r.BackgroundKeepAlive.isActive(), false);
    assert.deepEqual(r.vpnState.keepAliveStoppedIds, [91]);
    rejectNotification = false;
    await r.BackgroundKeepAlive.stop();
    await r.BackgroundKeepAlive.start('com.lovexjy.lexiclash', 'EntryAbility', async () => 0);
    assert.equal(r.BackgroundKeepAlive.isActive(), true);
    assert.ok(r.vpnState.notifications[0].template.data.progressValue >= 1 && r.vpnState.notifications[0].template.data.progressValue <= 99);
    await r.BackgroundKeepAlive.stop();
    assert.equal(r.vpnState.keepAliveStops, 2);
  } finally { r.dispose(); }
});

test('KeepAlive: stopping during the initial traffic read cannot publish or leave a task running', async () => {
  let resolveTraffic;
  const r = runtime();
  try {
    const starting = r.BackgroundKeepAlive.start('com.lovexjy.lexiclash', 'EntryAbility',
      () => new Promise(resolve => { resolveTraffic = resolve; }));
    const rejected = assert.rejects(starting, /已取消/);
    while (!resolveTraffic) await new Promise(resolve => setImmediate(resolve));
    const stopping = r.BackgroundKeepAlive.stop();
    resolveTraffic(1024);
    await rejected;
    await stopping;
    assert.equal(r.vpnState.notifications.length, 0);
    assert.equal(r.BackgroundKeepAlive.isActive(), false);
    assert.deepEqual(r.vpnState.keepAliveStoppedIds, [91]);
    await r.BackgroundKeepAlive.start('com.lovexjy.lexiclash', 'EntryAbility', async () => 2048);
    assert.equal(r.BackgroundKeepAlive.isActive(), true);
    await r.BackgroundKeepAlive.stop();
  } finally { r.dispose(); }
});

test('KeepAlive: destroying the UI during task creation releases the late task without publishing', async () => {
  let finishTask;
  const r = runtime({ vpnHooks: { startBackgroundRunning: () => new Promise(resolve => { finishTask = resolve; }) } });
  try {
    const starting = r.BackgroundKeepAlive.start('com.lovexjy.lexiclash', 'EntryAbility', async () => 0);
    const rejected = assert.rejects(starting, /已取消/);
    while (!finishTask) await new Promise(resolve => setImmediate(resolve));
    r.BackgroundKeepAlive.setAbilityContext(null);
    finishTask({ notificationId: 71, continuousTaskId: 91 });
    await rejected;
    assert.deepEqual(r.vpnState.keepAliveStoppedIds, [91]);
    assert.equal(r.vpnState.notifications.length, 0);
    assert.equal(r.BackgroundKeepAlive.isActive(), false);
  } finally { r.dispose(); }
});

test('KeepAlive: dismissing the notification does not silently rearm on resume or misreport a healthy VPN', async () => {
  const r = runtime({ realTimers: true });
  try {
    r.httpState.response.result = JSON.stringify({ version: 'mihomo-test' });
    r.vpnState.systemVpnActive = true;
    r.disk.set('/sandbox/vpn-status.json', JSON.stringify({ status: 'running', cleanupComplete: false }));
    await r.BackgroundKeepAlive.start('com.lovexjy.lexiclash', 'EntryAbility', async () => 1024);
    r.vpnState.keepAliveCancelCb({ id: 91, reason: 1, detailedReason: 3 });
    assert.equal(r.BackgroundKeepAlive.isActive(), false);
    assert.match(r.BackgroundKeepAlive.getLastError(), /通知已被关闭/);
    const notificationCount = r.vpnState.notifications.length;
    assert.equal(await r.store.vpnManager.isSessionHealthy(), true);
    assert.equal(r.vpnState.keepAliveStarts.length, 1);
    await new Promise(resolve => setTimeout(resolve, 25));
    assert.equal(r.vpnState.notifications.length, notificationCount);
    await r.store.restoreExistingVpnSessionAsync();
    assert.equal(r.store.isRunning, true);
    assert.match(r.store.lastOperationError, /通知已被关闭/);
    await r.BackgroundKeepAlive.start('com.lovexjy.lexiclash', 'EntryAbility', async () => 2048);
    assert.equal(r.vpnState.keepAliveStarts.length, 2);
    assert.equal(r.BackgroundKeepAlive.getLastError(), '');
    await r.BackgroundKeepAlive.stop();
  } finally { r.dispose(); }
});

test('KeepAlive: a transient refresh failure is visible and the next real update recovers without restarting VPN', async () => {
  let failRefresh = false;
  const r = runtime({ realTimers: true, vpnHooks: { publishNotification: () => {
    if (failRefresh) throw { code: 1600003, message: 'Service unavailable' };
  } } });
  try {
    await r.BackgroundKeepAlive.start('com.lovexjy.lexiclash', 'EntryAbility', async () => 4096);
    failRefresh = true;
    await new Promise(resolve => setTimeout(resolve, 25));
    assert.match(r.BackgroundKeepAlive.getLastError(), /1600003/);
    assert.equal(r.BackgroundKeepAlive.isActive(), true);
    failRefresh = false;
    await new Promise(resolve => setTimeout(resolve, 25));
    assert.equal(r.BackgroundKeepAlive.getLastError(), '');
    assert.equal(r.vpnState.keepAliveStarts.length, 1);
    const lastProg = r.vpnState.notifications.at(-1).template.data.progressValue;
    assert.ok(lastProg >= 1 && lastProg <= 99);
    await r.BackgroundKeepAlive.stop();
  } finally { r.dispose(); }
});

test('VPN startup: rejected background protection fails connection and releases the native core and TUN', async () => {
  let extension;
  const r = runtime({ loaded: true, realTimers: true, vpnHooks: {
    onStartAbility: () => { extension = new r.LexiVpnExtension(); extension.onCreate(); },
    onStopAbility: () => { if (extension) extension.onDestroy(); },
    startBackgroundRunning: () => { throw { code: 9800006, message: 'Notification verification failed' }; }
  } });
  try {
    await r.store.addNewProfile('主配置', '', 'file', fixture);
    assert.equal(await r.store.toggleRunningAsync(), false);
    assert.equal(r.store.isRunning, false);
    assert.equal(r.store.coreStatus, 'disconnected');
    assert.match(r.store.lastOperationError, /9800006/);
    assert.equal(r.vpnState.tunDestroyed, 1);
    assert.equal(r.vpnState.nativeStopCalls, 1);
    assert.equal(r.BackgroundKeepAlive.isActive(), false);
  } finally { r.dispose(); }
});

test('VPN health: a reachable controller and cached running state cannot substitute for the system tunnel', async () => {
  const r = runtime({ loaded: true });
  try {
    r.httpState.response.result = JSON.stringify({ version: 'test' });
    r.disk.set('/sandbox/vpn-status.json', JSON.stringify({ sessionId: 'lost', status: 'running', updatedAt: Date.now(), cleanupComplete: false }));
    assert.equal(await r.store.vpnManager.isSessionHealthy(), false);
    assert.equal(r.vpnState.keepAliveStarts.length, 0);
    r.vpnState.systemVpnActive = true;
    r.vpnState.systemVpnAddress = '192.0.2.1';
    assert.equal(await r.store.vpnManager.isSessionHealthy(), false, 'an unrelated VPN is not our tunnel');
    r.vpnState.systemVpnAddress = '172.19.0.1';
    assert.equal(await r.store.vpnManager.isSessionHealthy(), true);
    await r.BackgroundKeepAlive.stop();
  } finally { r.dispose(); }
});

test('VPN health: polling clears a phantom connection and tells the extension to release its resources', async () => {
  const r = runtime({ loaded: true });
  try {
    r.store.isRunning = true;
    r.store.vpnEnabled = true;
    r.store.managedRuntime = true;
    r.store.coreStatus = 'connected';
    r.disk.set('/sandbox/vpn-status.json', JSON.stringify({ sessionId: 'lost', status: 'running', updatedAt: Date.now(), cleanupComplete: false }));
    await r.store.pollLiveVpnStatsAsync();
    assert.equal(r.store.isRunning, false);
    assert.equal(r.store.vpnEnabled, false);
    assert.equal(r.store.coreStatus, 'disconnected');
    assert.match(r.store.lastOperationError, /系统 VPN 连接已断开/);
    assert.equal(JSON.parse(r.disk.get('/sandbox/vpn-command.json')).action, 'stop');
  } finally { r.dispose(); }
});

test('VPN health: returning to the foreground clears stale UI when the system VPN has vanished', async () => {
  const r = runtime({ loaded: true });
  try {
    r.store.isRunning = true;
    r.store.vpnEnabled = true;
    r.store.managedRuntime = true;
    r.store.coreStatus = 'connected';
    r.disk.set('/sandbox/vpn-status.json', JSON.stringify({ sessionId: 'lost', status: 'running', updatedAt: Date.now(), cleanupComplete: false }));
    await r.store.restoreExistingVpnSessionAsync();
    assert.equal(r.store.isRunning, false);
    assert.equal(r.store.coreStatus, 'disconnected');
  } finally { r.dispose(); }
});

test('VPN health: a transient controller error preserves a fresh live tunnel, but a dead extension cannot stay connected', async () => {
  const r = runtime({ loaded: true });
  try {
    r.store.isRunning = true;
    r.store.vpnEnabled = true;
    r.store.managedRuntime = true;
    r.vpnState.systemVpnActive = true;
    r.httpState.throws = true;
    const status = { sessionId: 'stalled', status: 'running', updatedAt: Date.now(), cleanupComplete: false };
    r.disk.set('/sandbox/vpn-status.json', JSON.stringify(status));
    await r.store.pollLiveVpnStatsAsync();
    await r.store.pollLiveVpnStatsAsync();
    await r.store.pollLiveVpnStatsAsync();
    assert.equal(r.store.isRunning, true);
    status.updatedAt = Date.now() - 60000;
    r.disk.set('/sandbox/vpn-status.json', JSON.stringify(status));
    await r.store.pollLiveVpnStatsAsync();
    assert.equal(r.store.isRunning, false);
    assert.match(r.store.lastOperationError, /停止响应/);
  } finally { r.dispose(); }
});

test('Diagnostics: the bounded journal survives events, masks credentials, and separates UI and VPN logs', () => {
  const r = runtime();
  try {
    r.RuntimeDiagnostics.watch('/sandbox', 'ui');
    r.RuntimeDiagnostics.record('UI background');
    r.RuntimeDiagnostics.record('secret=private-token https://private.example/config');
    const journal = r.disk.get('/sandbox/runtime-ui.log');
    assert.match(journal, /UI background/);
    assert.match(journal, /\[redacted\]/);
    assert.ok(!journal.includes('private-token') && !journal.includes('private.example'));
    r.disk.set('/sandbox/runtime-ui.log', 'x'.repeat(65536));
    r.RuntimeDiagnostics.record('latest cancellation');
    assert.ok(r.disk.get('/sandbox/runtime-ui.log').length < 4000);
    r.RuntimeDiagnostics.watch('/sandbox', 'vpn');
    r.RuntimeDiagnostics.record('VPN extension destroyed');
    assert.match(r.disk.get('/sandbox/runtime-ui.log'), /latest cancellation/);
    assert.match(r.disk.get('/sandbox/runtime-vpn.log'), /extension destroyed/);
  } finally { r.dispose(); }
});

test('Startup: awaitStartupReadyAsync resolves within maxWaitMs even when controller is unavailable', async () => {
  const r = runtime({ loaded: true, realTimers: true });
  try {
    const t0 = Date.now();
    await r.store.awaitStartupReadyAsync(40);
    assert.ok(Date.now() - t0 < 300);
  } finally {
    r.dispose();
  }
});

test('Privacy: runtime policy merges overrides and settings without rewriting subscription fields', async () => {
  const r = await imported({ loaded: true });
  try {
    r.store.overrideRules = [
      { id: 'on', ruleType: 'DST-PORT', payload: '19302', targetGroup: 'REJECT', enabled: true, noResolve: false },
      { id: 'off', ruleType: 'DST-PORT', payload: '80', targetGroup: 'REJECT', enabled: false, noResolve: false }
    ];
    r.store.ipv6Enabled = true;
    r.store.snifferEnabled = false;
    r.store.dnsNameserver = 'https://resolver.example/dns-query';
    const yaml = r.store.buildVpnRuntimeYaml(fixture);
    const policy = JSON.parse(yaml.split('\n').find(line => line.startsWith('lexiclash: ')).slice('lexiclash: '.length));
    assert.deepEqual(policy.rules, ['DST-PORT,19302,REJECT']);
    assert.equal(policy.ipv6, true);
    assert.equal(policy.sniffer, false);
    assert.deepEqual(policy.nameservers, ['https://resolver.example/dns-query']);
    assert.equal(policy.selections.Proxy, '入口, A');
    const result = spawnSync('python3', ['-c', 'import json,sys,yaml; a,b=json.load(sys.stdin); a=yaml.safe_load(a); b=yaml.safe_load(b); assert a["proxies"]==b["proxies"]; assert a["rules"]==b["rules"]'], { input: JSON.stringify([fixture, yaml]), encoding: 'utf8' });
    assert.equal(result.status, 0, result.stderr);
    assert.equal(r.store.getCurrentProfile().yamlContent, fixture);
  } finally { r.dispose(); }
});

test('Privacy: recompilation handles YAML document markers and replaces stale policy', async () => {
  const r = await imported();
  try {
    const yaml = r.store.buildVpnRuntimeYaml('---\n' + fixture + '...\n');
    const again = r.store.buildVpnRuntimeYaml(yaml);
    assert.equal(again, yaml);
    assert.equal((again.match(/^lexiclash:/gm) || []).length, 1);
    const result = spawnSync('python3', ['-c', 'import sys,yaml; d=yaml.safe_load(sys.stdin.read()); assert d["lexiclash"]["version"]==1'], { input: again, encoding: 'utf8' });
    assert.equal(result.status, 0, result.stderr);
    assert.throws(() => r.store.buildVpnRuntimeYaml('---\nmode: rule\n---\nmode: direct'), /多文档/);
  } finally { r.dispose(); }
});

test('Privacy: proxy-chain DNS pins the exit while TCP-only chains remain usable', async () => {
  const r = await imported();
  try {
    pair(r);
    const compiled = r.store.buildProxyChainPreview();
    assert.equal(compiled.errorMessage, '');
    const policy = JSON.parse(compiled.yamlContent.split('\n').find(line => line.startsWith('lexiclash: ')).slice(11));
    assert.equal(policy.dnsProxy, '出口 B');
    assert.equal(policy.selections.Proxy, '出口 B');
    assert.match(r.store.getProxyChainUdpWarning(), /UDP.*拒绝/);
  } finally { r.dispose(); }
});

test('Privacy: network settings survive restart', async () => {
  const r = await imported();
  try {
    r.store.ipv6Enabled = true; r.store.blockStun = false;
    r.store.dnsNameserver = 'https://resolver.example/dns-query';
    r.store.persistState();
    r.store.ipv6Enabled = false; r.store.blockStun = true;
    r.store.initialize('/sandbox');
    assert.equal(r.store.ipv6Enabled, true);
    assert.equal(r.store.blockStun, false);
    assert.equal(r.store.dnsNameserver, 'https://resolver.example/dns-query');
  } finally { r.dispose(); }
});

test('Privacy: old core cannot silently ignore the privacy policy', async () => {
  const r = await imported({ loaded: true, fail: req => req.method === 'privacy.capabilities' ? 'unknown method' : null });
  try {
    assert.equal(await r.store.toggleRunningAsync(), false);
    assert.equal(r.vpnState.nativeLaunchCalls.length, 0);
    assert.match(r.store.lastOperationError, /防泄露策略/);
  } finally { r.dispose(); }
});

test('Privacy: rejected reload preserves restart config and active tunnel', async () => {
  let rejected = true;
  const r = runtime({ loaded: true, vpnHooks: { httpHandler: () => ({ responseCode: rejected ? 400 : 200, result: rejected ? 'invalid profile' : '' }) } });
  try {
    r.disk.set('/sandbox/config.yaml', fixture);
    await assert.rejects(r.store.vpnManager.reloadRuntimeConfig('invalid', {}, 'rule'), /HTTP 400/);
    assert.equal(r.disk.get('/sandbox/config.yaml'), fixture);
    assert.equal(r.vpnState.tunDestroyed, 0);
    rejected = false;
    await r.store.vpnManager.reloadRuntimeConfig(fixture, {}, '');
    assert.equal(r.disk.get('/sandbox/config.yaml'), fixture);
  } finally { r.dispose(); }
});

test('Privacy: unavailable controller does not remove VPN routes during a settings update', async () => {
  const r = await imported({ loaded: true });
  try {
    r.store.isRunning = true; r.store.vpnEnabled = true;
    r.store.vpnManager.isSessionHealthy = async () => false;
    await r.store.restartVpnAfterConfigChangeAsync();
    assert.equal(r.store.isRunning, true);
    assert.equal(r.vpnState.nativeStopCalls, 0);
    assert.equal(r.vpnState.tunDestroyed, 0);
    assert.match(r.store.lastOperationError, /保留当前 VPN/);
  } finally { r.dispose(); }
});

test('Privacy: DNS flush clears resolver answers and preserves fake-IP mappings', async () => {
  const r = runtime({ loaded: true });
  try {
    await r.store.vpnManager.flushDnsCache();
    assert.equal(r.httpState.requests.length, 1);
    assert.match(r.httpState.requests[0].url, /\/cache\/dns\/flush$/);
  } finally { r.dispose(); }
});

test('Privacy: overlapping reloads cannot apply an older config after a newer one', async () => {
  const order = [];
  const r = runtime({ loaded: true, vpnHooks: { httpHandler: async (url, options) => {
    if (url.includes('/configs?force=true')) {
      const name = JSON.parse(options.extraData).payload;
      order.push(name + ':start');
      if (name === 'first') await new Promise(resolve => setTimeout(resolve, 15));
      order.push(name + ':end');
    }
    return { responseCode: 200, result: '' };
  } } });
  try {
    await Promise.all([r.store.vpnManager.reloadRuntimeConfig('first', {}, ''), r.store.vpnManager.reloadRuntimeConfig('second', {}, '')]);
    assert.deepEqual(order, ['first:start', 'first:end', 'second:start', 'second:end']);
    assert.equal(r.disk.get('/sandbox/config.yaml'), 'second');
  } finally { r.dispose(); }
});

test('Privacy: ordinary connections cannot fabricate DNS queries or upstream evidence', async () => {
  const r = runtime({ loaded: true, vpnHooks: { httpHandler: () => ({ responseCode: 200, result: JSON.stringify({
    uploadTotal: 1, downloadTotal: 2, connections: [{ id: 'one', metadata: { host: 'example.test', destinationIP: '192.0.2.1', network: 'TCP' }, chains: ['Exit'] }]
  }) }) } });
  try {
    r.store.isRunning = true; r.store.vpnEnabled = true;
    r.vpnState.systemVpnActive = true;
    r.disk.set('/sandbox/vpn-status.json', JSON.stringify({ status: 'running', cleanupComplete: false }));
    await r.store.pollLiveVpnStatsAsync();
    assert.equal(r.store.liveConnections.length, 1);
    assert.equal(r.store.dnsQueries.length, 0);
    assert.equal(r.store.dnsQueriesCount, 0);
  } finally { r.dispose(); }
});

test('App routing: saves enabled state, mode, labels and unchecked entries across restart', () => {
  const r = runtime();
  try {
    assert.match(r.store.addAppAccessEntry('not a bundle', ''), /包名/);
    assert.equal(r.store.addAppAccessEntry(' com.example.browser ', 'Browser'), '');
    assert.equal(r.store.addAppAccessEntry('com.example.video', 'Video'), '');
    assert.match(r.store.addAppAccessEntry('com.example.browser', ''), /已在列表/);
    r.store.setAppAccessSelected('com.example.video', false);
    r.store.setAppAccessEnabled(true);
    r.store.setAppAccessMode('whitelist');
    r.store.persistState();
    r.store.appAccessList = []; r.store.accessControlEnabled = false; r.store.accessControlMode = 'blacklist';
    r.store.initialize('/sandbox');
    assert.equal(r.store.accessControlEnabled, true);
    assert.equal(r.store.accessControlMode, 'whitelist');
    assert.equal(r.store.appAccessList[0].appName, 'Browser');
    assert.equal(r.store.appAccessList[1].isSelected, false);
    assert.deepEqual(Array.from(r.store.getAppAccessPolicy().bundleNames), ['com.example.browser']);
    r.store.removeAppAccessEntry('com.example.browser');
    assert.match(r.AppAccessControl.validationError(r.store.getAppAccessPolicy()), /至少/);
    // Existing state files upgrade with app routing disabled.
    const legacy = JSON.parse(r.disk.get('/sandbox/yueying-state.json'));
    delete legacy.appAccessList; delete legacy.accessControlMode; delete legacy.accessControlEnabled;
    r.disk.set('/sandbox/yueying-state.json', JSON.stringify(legacy));
    r.store.initialize('/sandbox');
    assert.equal(r.store.accessControlEnabled, false);
    assert.equal(r.store.appAccessList.length, 0);
  } finally { r.dispose(); }
});

test('App routing: invalid and empty allowlists never release an existing VPN or replace its command', async () => {
  const r = runtime({ loaded: true });
  try {
    const existing = '{"sessionId":"current","action":"start"}';
    r.disk.set('/sandbox/vpn-command.json', existing);
    for (const policy of [
      { enabled: true, mode: 'whitelist', bundleNames: [] },
      { enabled: true, mode: 'blacklist', bundleNames: ['bad package'] },
      { enabled: true, mode: 'blacklist', bundleNames: Array.from({ length: 257 }, (_, i) => `com.test.app${i}`) },
      { enabled: true, mode: 'bogus', bundleNames: ['com.test.app'] }
    ]) {
      await assert.rejects(r.store.vpnManager.startVpn(fixture, {}, policy));
    }
    assert.equal(r.vpnState.stopCalls.length, 0);
    assert.equal(r.disk.get('/sandbox/vpn-command.json'), existing);
    r.store.isRunning = true; r.store.vpnEnabled = true;
    r.store.setAppAccessEnabled(true); r.store.setAppAccessMode('whitelist');
    assert.equal(await r.store.applyAppAccessChangesAsync(), false);
    assert.equal(r.store.isRunning, true);
    assert.equal(r.vpnState.stopCalls.length, 0);
  } finally { r.dispose(); }
});

test('App routing: session command reaches system VPN allowlist and bypass list exclusively', async () => {
  for (const mode of ['whitelist', 'blacklist', 'disabled', 'empty-blacklist', 'legacy']) {
    const r = runtime({ loaded: true });
    let extension;
    try {
      const policy = { enabled: mode !== 'disabled', mode: mode === 'whitelist' ? 'whitelist' : 'blacklist',
        bundleNames: mode === 'empty-blacklist' ? [] : ['com.example.browser'] };
      r.store.vpnManager.prepareStartFiles(fixture, {}, policy);
      if (mode === 'legacy') {
        const command = JSON.parse(r.disk.get('/sandbox/vpn-command.json'));
        delete command.accessControl;
        delete command.tun;
        r.disk.set('/sandbox/vpn-command.json', JSON.stringify(command));
      }
      extension = new r.LexiVpnExtension(); extension.onCreate(); await extension.startup;
      assert.equal(r.vpnState.tunCreates.length, 1);
      const cfg = r.vpnState.tunCreates[0];
      assert.deepEqual(cfg.trustedApplications && Array.from(cfg.trustedApplications), mode === 'whitelist' ? ['com.example.browser'] : undefined);
      assert.deepEqual(cfg.blockedApplications && Array.from(cfg.blockedApplications), mode === 'blacklist' ? ['com.example.browser'] : undefined);
      assert.equal(cfg.isIPv6Accepted, true);
      const status = JSON.parse(r.disk.get('/sandbox/vpn-status.json'));
      assert.equal(status.status, 'running');
      assert.equal(status.accessControl.enabled, mode !== 'disabled' && mode !== 'legacy');
    } finally {
      if (extension) { extension.onDestroy(); await extension.stopping; }
      r.dispose();
    }
  }
});

test('App routing: extension rejects an invalid allowlist before native startup', async () => {
  const r = runtime({ loaded: true });
  try {
    r.store.vpnManager.prepareStartFiles(fixture, {});
    const command = JSON.parse(r.disk.get('/sandbox/vpn-command.json'));
    command.accessControl = { enabled: true, mode: 'whitelist', bundleNames: [] };
    r.disk.set('/sandbox/vpn-command.json', JSON.stringify(command));
    const extension = new r.LexiVpnExtension(); extension.onCreate(); await extension.startup;
    assert.equal(r.vpnState.nativeLaunchCalls.length, 0);
    assert.equal(r.vpnState.tunCreates.length, 0);
    assert.match(JSON.parse(r.disk.get('/sandbox/vpn-status.json')).error, /至少/);
  } finally { r.dispose(); }
});

test('App routing: drafts do not change capture until explicit reconnect, which preserves the proxy chain', async () => {
  let extension;
  const r = runtime({ loaded: true, realTimers: true, vpnHooks: {
    onStartAbility: () => { extension = new r.LexiVpnExtension(); extension.onCreate(); },
    onStopAbility: () => { if (extension) extension.onDestroy(); },
    httpHandler: () => ({ responseCode: 200, result: JSON.stringify({ version: 'test', mode: 'rule', now: '出口 B', uploadTotal: 0, downloadTotal: 0, connections: [] }) })
  } });
  try {
    await r.store.addNewProfile('主配置', '', 'file', fixture);
    pair(r);
    r.store.chainConnected = true;
    r.store.connectedChainNames = ['入口, A', '出口 B'];
    assert.equal(await r.store.toggleRunningAsync(), true);
    assert.equal(r.vpnState.tunCreates.length, 1);
    r.store.addAppAccessEntry('com.example.browser', 'Browser');
    r.store.setAppAccessEnabled(true); r.store.setAppAccessMode('whitelist');
    assert.equal(r.vpnState.tunCreates.length, 1);
    assert.equal(r.store.hasPendingAppAccessChanges(), true);
    assert.equal(await r.store.applyAppAccessChangesAsync(), true);
    assert.equal(r.vpnState.tunDestroyed, 1);
    assert.equal(r.vpnState.tunCreates.length, 2);
    assert.deepEqual(Array.from(r.vpnState.tunCreates[1].trustedApplications), ['com.example.browser']);
    assert.equal(r.store.hasPendingAppAccessChanges(), false);
    assert.equal(r.store.chainConnected, true);
    assert.deepEqual(Array.from(r.store.connectedChainNames), ['入口, A', '出口 B']);
    assert.ok(r.disk.get('/sandbox/config.yaml').includes('dialer-proxy: "入口, A"'));
    assert.equal(await r.store.applyAppAccessChangesAsync(), true);
    assert.equal(r.vpnState.tunCreates.length, 2);
    // Disabling must recreate an unrestricted connection without losing the saved list.
    r.store.setAppAccessEnabled(false);
    assert.equal(await r.store.applyAppAccessChangesAsync(), true);
    assert.equal(r.vpnState.tunCreates[2].trustedApplications, undefined);
    assert.equal(r.vpnState.tunCreates[2].blockedApplications, undefined);
    assert.equal(r.store.appAccessList.length, 1);
    await r.store.toggleRunningAsync();
  } finally { r.dispose(); }
});

test('TUN: persists stack and MTU, rejects invalid drafts and upgrades older state', () => {
  const r = runtime();
  try {
    for (const [stack, mtu] of [['invalid', 1400], ['system', 1279], ['system', 9001], ['mixed', 1400.5]]) {
      assert.notEqual(r.store.setTunSettings(stack, mtu), '');
    }
    assert.equal(r.store.tunStack, 'system'); assert.equal(r.store.tunMtu, 1400);
    assert.equal(r.store.setTunSettings('mixed', 1500), '');
    r.store.persistState();
    r.store.tunStack = 'system'; r.store.tunMtu = 1400;
    r.store.initialize('/sandbox');
    assert.equal(r.store.tunStack, 'mixed'); assert.equal(r.store.tunMtu, 1500);
    const saved = JSON.parse(r.disk.get('/sandbox/yueying-state.json'));
    delete saved.tunSettings;
    r.disk.set('/sandbox/yueying-state.json', JSON.stringify(saved));
    r.store.initialize('/sandbox');
    assert.equal(r.store.tunStack, 'system'); assert.equal(r.store.tunMtu, 1400);
  } finally { r.dispose(); }
});

test('TUN: both stack and MTU travel in the session, with MTU applied to the system interface', async () => {
  for (const stack of ['system', 'gvisor', 'mixed']) {
    const r = runtime({ loaded: true });
    let extension;
    try {
      const tun = { stack, mtu: 1500 };
      r.store.vpnManager.prepareStartFiles(fixture, {}, r.AppAccessControl.unrestricted(), tun);
      assert.deepEqual(JSON.parse(r.disk.get('/sandbox/vpn-command.json')).tun, tun);
      extension = new r.LexiVpnExtension(); extension.onCreate(); await extension.startup;
      assert.equal(r.vpnState.tunCreates.length, 1);
      assert.equal(r.vpnState.tunCreates[0].mtu, 1500);
      assert.deepEqual(JSON.parse(r.disk.get('/sandbox/vpn-status.json')).tun, tun);
      assert.equal(r.vpnState.tunCreates[0].isIPv4Accepted, true);
      assert.equal(r.vpnState.tunCreates[0].isIPv6Accepted, true);
    } finally {
      if (extension) { extension.onDestroy(); await extension.stopping; }
      r.dispose();
    }
  }
});

test('TUN: invalid settings never release the old session or create a system interface', async () => {
  const r = runtime({ loaded: true });
  try {
    const command = { sessionId: 'current', action: 'start', secret: 'test', tun: { stack: 'system', mtu: 1000 } };
    r.disk.set('/sandbox/vpn-command.json', JSON.stringify(command));
    await assert.rejects(r.store.vpnManager.startVpn(fixture, {}, r.AppAccessControl.unrestricted(), command.tun), /MTU/);
    assert.equal(r.vpnState.stopCalls.length, 0);
    const extension = new r.LexiVpnExtension(); extension.onCreate(); await extension.startup;
    assert.equal(r.vpnState.nativeLaunchCalls.length, 0);
    assert.equal(r.vpnState.tunCreates.length, 0);
  } finally { r.dispose(); }
});

test('TUN: all connections use the system VPN and settings reconnect preserves app routing and chain', async () => {
  let extension;
  const r = runtime({ loaded: true, realTimers: true, vpnHooks: {
    onStartAbility: () => { extension = new r.LexiVpnExtension(); extension.onCreate(); },
    onStopAbility: () => { if (extension) extension.onDestroy(); },
    httpHandler: () => ({ responseCode: 200, result: JSON.stringify({ version: 'test', mode: 'rule', now: '出口 B', uploadTotal: 0, downloadTotal: 0, connections: [] }) })
  } });
  try {
    assert.equal(r.store.isRunning, false);
    assert.equal(r.store.vpnEnabled, false);
    await r.store.addNewProfile('主配置', '', 'file', fixture);
    const backup = JSON.parse(await r.store.exportBackupContentAsync());
    const legacy = JSON.parse(backup.payload);
    legacy.tunModeEnabled = false;
    backup.payload = JSON.stringify(legacy);
    assert.equal(await r.store.restoreBackupContentAsync(JSON.stringify(backup)), '');
    assert.equal(JSON.parse(r.disk.get('/sandbox/yueying-state.json')).tunModeEnabled, undefined);
    r.store.addAppAccessEntry('com.example.browser', 'Browser');
    r.store.setAppAccessEnabled(true); r.store.setAppAccessMode('whitelist');
    pair(r); r.store.chainConnected = true; r.store.connectedChainNames = ['入口, A', '出口 B'];
    assert.equal(await r.store.toggleRunningAsync(), true);
    assert.equal(r.vpnState.tunCreates.length, 1);
    assert.equal(r.vpnState.proxyLaunchCalls.length, 0);
    assert.equal(r.store.setTunSettings('gvisor', 1500), '');
    assert.equal(r.store.hasPendingTunChanges(), true);
    assert.equal(r.vpnState.tunCreates.length, 1);
    assert.equal(await r.store.applyTunSettingsAsync(), true);
    assert.equal(r.vpnState.tunDestroyed, 1);
    assert.equal(r.vpnState.tunCreates.length, 2);
    assert.equal(r.vpnState.tunCreates[1].mtu, 1500);
    assert.deepEqual(Array.from(r.vpnState.tunCreates[1].trustedApplications), ['com.example.browser']);
    assert.equal(JSON.parse(r.disk.get('/sandbox/vpn-command.json')).tun.stack, 'gvisor');
    assert.equal(r.store.hasPendingTunChanges(), false);
    assert.equal(r.store.chainConnected, true);
    assert.ok(r.disk.get('/sandbox/config.yaml').includes('dialer-proxy: "入口, A"'));
    assert.equal(await r.store.applyTunSettingsAsync(), true);
    assert.equal(r.vpnState.tunCreates.length, 2);
    await r.store.toggleRunningAsync();
    assert.equal(r.store.isRunning, false);
    assert.equal(r.store.vpnEnabled, false);
    assert.equal(r.vpnState.tunDestroyed, 2);
  } finally { r.dispose(); }
});

test('Startup: a clean runtime skips dead-controller probes and waits for background readiness', async () => {
  let extension;
  const r = runtime({ loaded: true, realTimers: true, vpnHooks: {
    onStartAbility: () => { extension = new r.LexiVpnExtension(); extension.onCreate(); },
    onStopAbility: () => { if (extension) extension.onDestroy(); }
  } });
  await r.store.addNewProfile('主配置', '', 'file', fixture);
  let finishNotification;
  try {
    await r.store.vpnManager.releaseVpn();
    assert.equal(r.httpState.requests.length, 0);
    assert.equal(r.vpnState.stopCalls.length, 0);
    r.BackgroundKeepAlive.start = () => new Promise(resolve => { finishNotification = resolve; });
    const connecting = r.store.toggleRunningAsync();
    assert.equal(await Promise.race([connecting, new Promise(resolve => setTimeout(() => resolve('pending'), 100))]), 'pending');
    assert.equal(r.store.coreStatus, 'connecting');
    assert.equal(r.httpState.requests.some(req => req.url.endsWith('/configs') && req.options.method === 'PATCH'), false);
    finishNotification();
    assert.equal(await connecting, true);
    assert.equal(r.store.coreStatus, 'connected');
    await r.store.toggleRunningAsync();
  } finally { if (finishNotification) finishNotification(); r.dispose(); }
});

for (const staleDisabledSetting of [false, true]) {
  test(`Chain: replace live nodes, retain old chain on failed selection, and retry without disconnect (legacy disabled setting=${staleDisabledSetting})`, async () => {
    let extension;
    let failSelection = false;
    let groupState = { Proxy: '入口, A', GLOBAL: '出口 B' };
    let reloads = [];
    const r = runtime({ loaded: true, realTimers: true, vpnHooks: {
      onStartAbility: () => { extension = new r.LexiVpnExtension(); extension.onCreate(); },
      onStopAbility: () => { if (extension) extension.onDestroy(); },
      httpHandler: (url, options) => {
        if (url.includes('/configs?force=true')) {
          const yaml = JSON.parse(options.extraData).payload;
          reloads.push(yaml);
          const policy = JSON.parse(yaml.split('\n').find(line => line.startsWith('lexiclash: ')).slice(11));
          groupState = { ...groupState, ...policy.selections };
          return { responseCode: 204, result: '' };
        }
        if (url.includes('/proxies/')) {
          const group = decodeURIComponent(url.split('/proxies/')[1]);
          if (options.method === 'PUT') {
            const name = JSON.parse(options.extraData).name;
            if (failSelection && group === 'Proxy' && name === 'C') return { responseCode: 503, result: '{"message":"selection temporarily unavailable"}' };
            groupState[group] = name;
            return { responseCode: 204, result: '' };
          }
          return { responseCode: 200, result: JSON.stringify({ now: groupState[group] }) };
        }
        if (url.endsWith('/cache/dns/flush')) return { responseCode: 404, result: '' }; // Cleanup is optional.
        return { responseCode: 200, result: JSON.stringify({ version: 'test', mode: 'rule', uploadTotal: 0, downloadTotal: 0, connections: [] }) };
      }
    } });
    try {
      await r.store.addNewProfile('主配置', '', 'file', fixture);
      if (staleDisabledSetting) {
        r.store.persistState();
        const saved = JSON.parse(r.disk.get('/sandbox/yueying-state.json'));
        saved.tunEnabled = false;
        saved.tunModeEnabled = false;
        r.disk.set('/sandbox/yueying-state.json', JSON.stringify(saved));
        r.store.initialize('/sandbox');
      }
      pair(r);
      assert.equal(await r.store.connectProxyChainAsync(), '');
      assert.equal(r.store.vpnEnabled, true);
      assert.equal(r.vpnState.tunCreates.length, 1);
      assert.equal(r.vpnState.proxyLaunchCalls.length, 0);
      const starts = r.vpnState.startCalls.length;
      // Change a running chain's exit and make the confirmation fail once.
      r.store.removeProxyChainNode('出口 B'); r.store.addProxyChainNode('C');
      const previousYaml = r.disk.get('/sandbox/config.yaml');
      failSelection = true;
      assert.match(await r.store.connectProxyChainAsync(), /selection temporarily unavailable/);
      assert.equal(r.store.isRunning, true);
      assert.equal(r.store.chainConnected, true);
      assert.deepEqual(Array.from(r.store.connectedChainNames), ['入口, A', '出口 B']);
      assert.equal(r.disk.get('/sandbox/config.yaml'), previousYaml);
      assert.equal(reloads.at(-1), previousYaml);
      failSelection = false;
      assert.equal(await r.store.connectProxyChainAsync(), '');
      assert.deepEqual(Array.from(r.store.connectedChainNames), ['入口, A', 'C']);
      assert.equal(r.store.isProxyChainDraftApplied(), true);
      assert.equal(r.vpnState.startCalls.length, starts);
      assert.equal(r.vpnState.tunDestroyed, 0);
      assert.equal(groupState.Proxy, 'C');
      await r.store.toggleRunningAsync();
    } finally { r.dispose(); }
  });
}

test('KeepAlive & Watchdog: recovers killed VPN extension on LowMemoryKill and keeps publishing live view notifications', async () => {
  let extension;
  const r = runtime({ loaded: true, realTimers: true, vpnHooks: {
    onStartAbility: () => { extension = new r.LexiVpnExtension(); extension.onCreate(); },
    onStopAbility: () => { if (extension) extension.onDestroy(); }
  } });
  try {
    r.RuntimeDiagnostics.watch('/sandbox', 'ui');
    await r.store.addNewProfile('主配置', '', 'file', fixture);
    r.httpState.response.result = JSON.stringify({ version: 'mihomo-test', mode: 'rule', uploadTotal: 2048, downloadTotal: 4096, connections: [] });
    assert.equal(await r.store.toggleRunningAsync(), true);
    assert.equal(r.vpnState.startCalls.length, 1);
    const firstSession = JSON.parse(r.disk.get('/sandbox/vpn-command.json')).sessionId;

    // Simulate OS LowMemoryKill terminating com.lovexjy.lexiclash:vpn in the background.
    const initialNotifications = r.vpnState.notifications.length;
    r.vpnState.systemVpnActive = false;
    r.vpnState.faultWatcher.onReceive('OS', [{
      appEventInfos: [{
        name: 'APP_KILLED',
        params: {
          time: Date.now(),
          foreground: false,
          reason: 'LowMemoryKill',
          last_exit_detail_info: {
            pid: '22442',
            process_name: 'com.lovexjy.lexiclash:vpn',
            kill_reason: 'LowMemoryKill',
            pss: '238220'
          }
        }
      }]
    }]);

    // startCalls counts attempts before TUN readiness, keep-alive and recovery logging.
    // Wait for the actual watchdog task without starting another recovery from the test.
    const recovery = r.store.vpnManager.recoveringPromise;
    assert.ok(recovery, 'The fault callback should initiate recovery');
    let timeout;
    try {
      assert.equal(await Promise.race([recovery, new Promise((_, reject) => {
        timeout = setTimeout(() => reject(Error('Watchdog recovery did not complete')), 2000);
      })]), true);
    } finally { clearTimeout(timeout); }
    assert.equal(r.vpnState.startCalls.length, 2, 'Watchdog should automatically relaunch LexiVpnExtension');
    const recoveredSession = JSON.parse(r.disk.get('/sandbox/vpn-command.json')).sessionId;
    assert.notEqual(recoveredSession, firstSession);
    assert.equal(r.vpnState.systemVpnActive, true);
    assert.equal(r.BackgroundKeepAlive.isActive(), true);
    assert.ok(r.vpnState.notifications.length > initialNotifications, 'Recovery should publish transfer progress');
    const combinedLog = (r.disk.get('/sandbox/runtime-ui.log') || '') + '\n' + (r.disk.get('/sandbox/runtime-vpn.log') || '');
    assert.match(combinedLog, /process=com\.lovexjy\.lexiclash:vpn/);
    assert.match(combinedLog, /VPN session recovered in background/);
    await r.store.toggleRunningAsync();
  } finally { r.dispose(); }
});

test('KeepAlive: periodic refresh falls back to cached bytes when readBytes throws so OS never cancels for 10-min silence', async () => {
  let shouldThrow = false;
  const r = runtime({ realTimers: true });
  try {
    await r.BackgroundKeepAlive.start('com.lovexjy.lexiclash', 'EntryAbility', async () => {
      if (shouldThrow) throw { code: 2300007, message: 'Failed to connect to the server' };
      return 5242880;
    });
    assert.equal(r.vpnState.notifications.length, 1);
    shouldThrow = true;
    await new Promise(res => setTimeout(res, 25));
    assert.ok(r.vpnState.notifications.length >= 2, 'Notification must still be published using cached bytes');
    assert.equal(r.vpnState.notifications.at(-1).template.data.fileName, '已传输 5.00 MiB');
    assert.equal(r.BackgroundKeepAlive.isActive(), true);
    await r.BackgroundKeepAlive.stop();
  } finally { r.dispose(); }
});

test('KeepAlive & Watchdog: continuousTaskSuspend clears active state, stops suspended task, and re-arms keep-alive without dropping healthy VPN', async () => {
  let extension;
  const r = runtime({ loaded: true, realTimers: true, vpnHooks: {
    onStartAbility: () => { extension = new r.LexiVpnExtension(); extension.onCreate(); },
    onStopAbility: () => { if (extension) extension.onDestroy(); }
  } });
  try {
    await r.store.addNewProfile('主配置', '', 'file', fixture);
    r.httpState.response.result = JSON.stringify({ version: 'mihomo-test', mode: 'rule', uploadTotal: 1024, downloadTotal: 2048, connections: [] });
    assert.equal(await r.store.toggleRunningAsync(), true);
    assert.equal(r.vpnState.keepAliveStarts.length, 1);
    assert.equal(r.vpnState.startCalls.length, 1);

    // Non-suspended state updates must not tear down the task.
    r.vpnState.keepAliveSuspendCb({ continuousTaskId: 91, suspendState: false, suspendReason: 4 });
    assert.equal(r.vpnState.keepAliveStarts.length, 1);
    assert.equal(r.BackgroundKeepAlive.isActive(), true);

    // OS suspends continuous task due to low speed -> watchdog stops old task and re-arms keep-alive.
    r.vpnState.keepAliveSuspendCb({ continuousTaskId: 91, suspendState: true, suspendReason: 4 });
    const deadline = Date.now() + 1000;
    while (Date.now() < deadline && r.vpnState.keepAliveStarts.length < 2) {
      await new Promise(res => setTimeout(res, 15));
    }
    assert.equal(r.vpnState.keepAliveStarts.length, 2);
    assert.deepEqual(r.vpnState.keepAliveStoppedIds, [91]);
    assert.equal(r.vpnState.startCalls.length, 1, 'Healthy VPN tunnel must not restart');
    assert.equal(r.BackgroundKeepAlive.isActive(), true);
    await r.store.toggleRunningAsync();
  } finally { r.dispose(); }
});

test('VPN recovery: skips relaunch while user stopVpn is in flight and waits for extension teardown before restart', async () => {
  let extension;
  let stopGate = null;
  const r = runtime({ loaded: true, realTimers: true, vpnHooks: {
    onStartAbility: () => { extension = new r.LexiVpnExtension(); extension.onCreate(); },
    onStopAbility: async () => {
      if (extension) extension.onDestroy();
      if (stopGate) await stopGate;
    }
  } });
  try {
    r.RuntimeDiagnostics.watch('/sandbox', 'ui');
    await r.store.addNewProfile('主配置', '', 'file', fixture);
    r.httpState.response.result = JSON.stringify({ version: 'mihomo-test', mode: 'rule', uploadTotal: 1024, downloadTotal: 2048, connections: [] });
    assert.equal(await r.store.toggleRunningAsync(), true);
    assert.equal(r.vpnState.startCalls.length, 1);

    // Start disconnecting; a fault notification arriving during teardown must not relaunch VPN.
    let resolveStopGate;
    stopGate = new Promise(res => { resolveStopGate = res; });
    const stopping = r.store.toggleRunningAsync();
    await new Promise(res => setTimeout(res, 10));
    const recoveredDuringStop = await r.store.vpnManager.recoverVpnIfInterrupted('vpn-process-died:test');
    assert.equal(recoveredDuringStop, false);
    resolveStopGate();
    await stopping;
    assert.equal(r.vpnState.startCalls.length, 1);
    assert.equal(r.store.isRunning, false);
  } finally { r.dispose(); }
});

test('KeepAlive: uses MODE_SPECIAL_SCENARIO_PROCESSING with dialog consent and stays silent without duplicate notifications', async () => {
  let extension;
  let rejectBasicNotification = true;
  const r = runtime({
    loaded: true,
    realTimers: true,
    vpnHooks: {
      specialScenarioPermission: true,
      specialScenarioAuth: 1,
      specialScenarioDialogResult: 4,
      onStartAbility: () => { extension = new r.LexiVpnExtension(); extension.onCreate(); },
      onStopAbility: () => { if (extension) extension.onDestroy(); },
      publishNotification: req => {
        if (rejectBasicNotification && req.content?.notificationContentType === 0) {
          throw { code: 1600004, message: 'Notification slot mismatched or muted' };
        }
      }
    }
  });
  try {
    r.RuntimeDiagnostics.watch('/sandbox', 'ui');
    await r.store.addNewProfile('主配置', '', 'file', fixture);
    r.httpState.response.result = JSON.stringify({ version: 'mihomo-test', mode: 'rule', uploadTotal: 1024, downloadTotal: 2048, connections: [] });
    assert.equal(await r.store.toggleRunningAsync(), true);
    assert.deepEqual(Array.from(r.vpnState.authPrompts), ['dialog']);
    assert.equal(r.vpnState.keepAliveStarts.length, 1);
    assert.deepEqual(Array.from(r.vpnState.keepAliveStarts[0].backgroundTaskModes), [13]);
    assert.deepEqual(Array.from(r.vpnState.keepAliveStarts[0].backgroundTaskSubmodes), [9]);
    assert.equal(r.BackgroundKeepAlive.getActiveMode(), 'specialScenario');
    assert.equal(r.BackgroundKeepAlive.getLastStatus(), 'running:specialScenario');
    assert.equal(r.BackgroundKeepAlive.isActive(), true);
    assert.equal(r.vpnState.runningLockHolds.length, 0, 'specialScenario ACL mode must not acquire non-ACL RunningLock');
    rejectBasicNotification = false;
    await new Promise(res => setTimeout(res, 25));
    assert.equal(r.vpnState.notifications.length, 0, 'specialScenario must rely on silent OS bgtaskmgr notification instead of triggering ringtone updates');
    const combinedLog = (r.disk.get('/sandbox/runtime-ui.log') || '') + '\n' + (r.disk.get('/sandbox/runtime-vpn.log') || '');
    assert.match(combinedLog, /VPN keepalive heartbeat ok mode=specialScenario/);
    await r.store.toggleRunningAsync();
    assert.deepEqual(r.vpnState.keepAliveStoppedIds, [92]);
    assert.equal(r.BackgroundKeepAlive.getActiveMode(), 'none');
  } finally { r.dispose(); }
});

test('KeepAlive: falls back to MODE_DATA_TRANSFER when special scenario consent is denied or unauthorized in background', async () => {
  let authState = 1;
  const r = runtime({
    loaded: true,
    realTimers: true,
    vpnHooks: {
      specialScenarioPermission: true,
      checkSpecialScenarioAuthResult: () => authState,
      specialScenarioDialogResult: 2
    }
  });
  try {
    await r.BackgroundKeepAlive.start('com.lovexjy.lexiclash', 'EntryAbility', async () => 4096, true);
    assert.deepEqual(Array.from(r.vpnState.authPrompts), ['dialog']);
    assert.equal(r.BackgroundKeepAlive.getActiveMode(), 'dataTransfer');
    assert.deepEqual(Array.from(r.vpnState.keepAliveStarts[0].backgroundTaskModes), [1]);
    assert.deepEqual(Array.from(r.vpnState.keepAliveStarts[0].backgroundTaskSubmodes), [3]);
    await r.BackgroundKeepAlive.stop();

    // Background recovery (!userInitiated) with NOT_DETERMINED must not pop dialog and must fall back cleanly.
    r.vpnState.authPrompts.length = 0;
    await r.BackgroundKeepAlive.start('com.lovexjy.lexiclash', 'EntryAbility', async () => 8192, false);
    assert.equal(r.vpnState.authPrompts.length, 0);
    assert.equal(r.BackgroundKeepAlive.getActiveMode(), 'dataTransfer');

    // Authorized special scenario that later receives SYSTEM_CANCEL_USER_UNAUTHORIZED (14) clears specialScenario mode.
    await r.BackgroundKeepAlive.stop();
    authState = 4;
    await r.BackgroundKeepAlive.start('com.lovexjy.lexiclash', 'EntryAbility', async () => 16384, true);
    assert.equal(r.BackgroundKeepAlive.getActiveMode(), 'specialScenario');
    r.vpnState.keepAliveCancelCb({ id: 92, reason: 2, detailedReason: 14 });
    assert.equal(r.BackgroundKeepAlive.isActive(), false);
    await r.BackgroundKeepAlive.start('com.lovexjy.lexiclash', 'EntryAbility', async () => 16384, false);
    assert.equal(r.BackgroundKeepAlive.getActiveMode(), 'dataTransfer');
    await r.BackgroundKeepAlive.stop();
  } finally { r.dispose(); }
});

test('VPN watchdog: shields recovery with suspend delay, detects background TUN loss, and retries 2203002 collision', async () => {
  let extension;
  let createCalls = 0;
  let trigger2203002Once = false;
  const r = runtime({
    loaded: true,
    realTimers: true,
    vpnHooks: {
      specialScenarioPermission: true,
      specialScenarioAuth: 4,
      onStartAbility: () => { extension = new r.LexiVpnExtension(); extension.onCreate(); },
      onStopAbility: () => { if (extension) extension.onDestroy(); },
      createTunFd: () => {
        createCalls++;
        if (trigger2203002Once) {
          trigger2203002Once = false;
          throw { code: 2203002, message: 'VPN connection already exists' };
        }
        return 77 + createCalls;
      }
    }
  });
  try {
    await r.store.addNewProfile('主配置', '', 'file', fixture);
    const largeConnections = Array.from({ length: 120 }, (_, i) => ({
      id: `c${i}`,
      metadata: { host: `host-${i}.example.com`, destinationIP: '198.51.100.1', network: 'TCP' },
      chains: ['Exit']
    }));
    r.httpState.response.result = JSON.stringify({
      version: 'mihomo-test',
      mode: 'rule',
      uploadTotal: 2048,
      downloadTotal: 4096,
      connections: largeConnections
    });
    assert.ok(r.httpState.response.result.length > 8192);
    assert.equal(await r.store.toggleRunningAsync(), true);
    assert.equal(r.vpnState.startCalls.length, 1);

    // Move app to background (stops 1s UI ticker) and drop the TUN silently while HTTP stays responsive.
    r.store.setAppInForeground(false);
    trigger2203002Once = true;
    r.vpnState.systemVpnActive = false;
    const deadline = Date.now() + 2000;
    while (
      Date.now() < deadline &&
      (r.vpnState.startCalls.length < 2 || createCalls < 3 || !r.vpnState.systemVpnActive ||
        r.vpnState.suspendDelays.length < 1 || r.vpnState.cancelledSuspendDelays.length < r.vpnState.suspendDelays.length)
    ) {
      await new Promise(res => setTimeout(res, 15));
    }
    assert.ok(r.vpnState.startCalls.length >= 2, 'Background periodic probe should detect missing TUN and recover extension');
    assert.ok(createCalls >= 3, 'Extension should retry transient 2203002 collision on quick recovery');
    assert.equal(r.vpnState.systemVpnActive, true);
    assert.ok(r.vpnState.suspendDelays.length >= 1);
    assert.deepEqual(
      Array.from(r.vpnState.cancelledSuspendDelays),
      r.vpnState.suspendDelays.map(d => d.requestId)
    );
    await r.store.toggleRunningAsync();
  } finally { r.dispose(); }
});

test('KeepAlive non-ACL phone: rolls progressValue 1..99, holds/renews RunningLock, and relays suspend delay', async () => {
  let extension;
  const r = runtime({
    loaded: true,
    realTimers: true,
    vpnHooks: {
      specialScenarioPermission: false,
      deviceType: 'phone',
      onStartAbility: () => { extension = new r.LexiVpnExtension(); extension.onCreate(); },
      onStopAbility: () => { if (extension) extension.onDestroy(); }
    }
  });
  try {
    await r.store.addNewProfile('主配置', '', 'file', fixture);
    r.httpState.response.result = JSON.stringify({ version: 'mihomo-test', mode: 'rule', uploadTotal: 1024, downloadTotal: 2048, connections: [] });
    assert.equal(await r.store.toggleRunningAsync(), true);
    assert.equal(r.BackgroundKeepAlive.getActiveMode(), 'dataTransfer');
    assert.equal(r.BackgroundKeepAlive.getLastStatus(), 'running:dataTransfer');
    assert.ok(r.vpnState.runningLockHolds.length >= 1);
    assert.equal(r.vpnState.runningLockHolds[0].type, 129);
    assert.equal(r.vpnState.runningLockHolds[0].timeout, 300000);

    await new Promise(res => setTimeout(res, 25));
    const progresses = r.vpnState.notifications.map(n => n.template?.data?.progressValue);
    assert.ok(progresses.length >= 2);
    assert.ok(progresses.every(p => p >= 1 && p <= 99));
    assert.ok(r.vpnState.notifications.every(n => n.isAlertOnce === true), 'dataTransfer updates must set isAlertOnce=true');
    assert.notEqual(progresses[1], progresses[0]);
    assert.ok(r.vpnState.runningLockHolds.length >= 2, 'Periodic tick must renew RunningLock window');

    // Simulate OS continuousTaskSuspend -> must unhold lock, acquire relay suspend delay, re-arm, and release relay delay.
    r.vpnState.keepAliveSuspendCb({ continuousTaskId: 91, suspendState: true, suspendReason: 4 });
    const deadline = Date.now() + 1000;
    while (Date.now() < deadline && r.vpnState.keepAliveStarts.length < 2) {
      await new Promise(res => setTimeout(res, 15));
    }
    assert.equal(r.vpnState.keepAliveStarts.length, 2);
    assert.ok(r.vpnState.suspendDelays.some(d => d.reason === 'keepalive-suspend-relay'));
    assert.ok(r.vpnState.runningLockUnholds >= 1);
    assert.deepEqual(
      Array.from(r.vpnState.cancelledSuspendDelays),
      r.vpnState.suspendDelays.map(d => d.requestId)
    );
    await r.store.toggleRunningAsync();
    assert.ok(r.vpnState.runningLockUnholds >= 2, 'Stopping VPN must release RunningLock');
  } finally { r.dispose(); }
});

test('KeepAlive non-ACL 2in1: uses MODE_TASK_KEEPING silently without duplicate notifications and manages RunningLock', async () => {
  const r = runtime({
    realTimers: true,
    vpnHooks: {
      specialScenarioPermission: false,
      deviceType: '2in1'
    }
  });
  try {
    await r.BackgroundKeepAlive.start('com.lovexjy.lexiclash', 'EntryAbility', async () => 65536, true);
    assert.equal(r.BackgroundKeepAlive.getActiveMode(), 'taskKeeping');
    assert.equal(r.BackgroundKeepAlive.getLastStatus(), 'running:taskKeeping');
    assert.deepEqual(Array.from(r.vpnState.keepAliveStarts[0].backgroundTaskModes), [9]);
    assert.deepEqual(Array.from(r.vpnState.keepAliveStarts[0].backgroundTaskSubmodes), [2]);
    assert.equal(r.vpnState.runningLockHolds.length, 1);
    assert.equal(r.vpnState.runningLockHolds[0].type, 129);
    await new Promise(res => setTimeout(res, 25));
    assert.equal(r.vpnState.notifications.length, 0);
    assert.ok(r.vpnState.runningLockHolds.length >= 2);
    await r.BackgroundKeepAlive.stop();
    assert.deepEqual(r.vpnState.keepAliveStoppedIds, [93]);
    assert.equal(r.vpnState.runningLockUnholds, 1);
    assert.equal(r.BackgroundKeepAlive.getActiveMode(), 'none');
  } finally { r.dispose(); }
});

function buildTestMmdbBuffer(payloadLen = 64) {
  const marker = Buffer.from('\xab\xcd\xefMaxMind.com', 'latin1');
  const meta = Buffer.from('\xe9binary\xa0', 'latin1');
  return Buffer.concat([Buffer.alloc(payloadLen, 0x11), marker, meta]);
}

function buildTestGeoSiteBuffer() {
  const makeEntry = payloadText => {
    const body = Buffer.from(payloadText, 'utf8');
    assert.ok(body.length < 128);
    return Buffer.concat([Buffer.from([0x0a, body.length]), body]);
  };
  return Buffer.concat([makeEntry('cn-record'), makeEntry('gfw-record')]);
}

test('GeoDataAssets: seeds missing databases, repairs truncated files, and preserves valid user files', async () => {
  const validMmdb = buildTestMmdbBuffer();
  const validGeoSite = buildTestGeoSiteBuffer();
  let reads = 0;
  const r = runtime();
  try {
    const provider = {
      getRawFileContent: async name => {
        reads++;
        if (name === 'geoip.metadb') return new Uint8Array(validMmdb);
        if (name === 'geosite.dat') return new Uint8Array(validGeoSite);
        throw Error('unexpected rawfile ' + name);
      }
    };

    // 1. Missing files -> seed both
    const first = await r.GeoDataAssets.ensureSeeded('/sandbox', provider);
    assert.deepEqual(Array.from(first), ['geoip.metadb', 'GeoSite.dat']);
    assert.equal(r.GeoDataAssets.isValidMmdbFile('/sandbox/geoip.metadb'), true);
    assert.equal(r.GeoDataAssets.isValidGeoSiteFile('/sandbox/GeoSite.dat'), true);
    assert.equal(reads, 2);

    // 2. Existing valid custom files -> do not overwrite
    const customMmdb = buildTestMmdbBuffer(96);
    const customGeoSite = Buffer.concat([buildTestGeoSiteBuffer(), Buffer.from([0x0a, 0x04, 0x31, 0x32, 0x33, 0x34])]);
    r.disk.set('/sandbox/geoip.metadb', customMmdb);
    r.disk.set('/sandbox/GeoSite.dat', customGeoSite);
    const second = await r.GeoDataAssets.ensureSeeded('/sandbox', provider);
    assert.deepEqual(Array.from(second), []);
    assert.equal(r.disk.get('/sandbox/geoip.metadb').length, customMmdb.length);
    assert.equal(r.disk.get('/sandbox/GeoSite.dat').length, customGeoSite.length);
    assert.equal(reads, 2);

    // 3. Truncated files & invalid Country.mmdb sibling -> delete bad siblings and repair atomically
    r.disk.set('/sandbox/geoip.metadb', Buffer.alloc(2048, 0x22));
    r.disk.set('/sandbox/Country.mmdb', Buffer.alloc(128, 0x33));
    r.disk.set('/sandbox/GeoSite.dat', Buffer.from([0x0a, 0x50, 0x41, 0x42]));
    const third = await r.GeoDataAssets.ensureSeeded('/sandbox', provider);
    assert.deepEqual(Array.from(third), ['geoip.metadb', 'GeoSite.dat']);
    assert.equal(r.disk.has('/sandbox/Country.mmdb'), false);
    assert.equal(r.GeoDataAssets.isValidMmdbFile('/sandbox/geoip.metadb'), true);
    assert.equal(r.GeoDataAssets.isValidGeoSiteFile('/sandbox/GeoSite.dat'), true);
    assert.equal(reads, 4);
  } finally { r.dispose(); }
});

test('GeoDataAssets: validates bundled rawfile geoip.metadb & geosite.dat in repo', () => {
  const r = runtime();
  try {
    const rawMmdb = fs.readFileSync(path.join(root, 'entry/src/main/resources/rawfile/geoip.metadb'));
    const rawGeoSite = fs.readFileSync(path.join(root, 'entry/src/main/resources/rawfile/geosite.dat'));
    r.disk.set('/sandbox/geoip.metadb', rawMmdb);
    r.disk.set('/sandbox/GeoSite.dat', rawGeoSite);
    assert.equal(r.GeoDataAssets.isValidMmdbFile('/sandbox/geoip.metadb'), true);
    assert.equal(r.GeoDataAssets.isValidGeoSiteFile('/sandbox/GeoSite.dat'), true);
  } finally { r.dispose(); }
});

test('Startup speed: coalesces concurrent session restores and exits releaseVpn early for recently killed extensions', async () => {
  const r = runtime({ loaded: true, realTimers: true });
  try {
    r.vpnState.systemVpnActive = true;
    r.httpState.response.result = JSON.stringify({ version: 'mihomo-fast', 'mixed-port': 7890, uploadTotal: 0, downloadTotal: 0, connections: [] });
    r.disk.set('/sandbox/vpn-status.json', JSON.stringify({
      sessionId: 'alive-1', status: 'running', updatedAt: Date.now(), cleanupComplete: false
    }));
    await Promise.all([
      r.store.restoreExistingVpnSessionAsync(),
      r.store.restoreExistingVpnSessionAsync(),
      r.store.restoreExistingVpnSessionAsync()
    ]);
    assert.equal(r.store.isRunning, true);
    const versionProbes = r.httpState.requests.filter(req => req.url.endsWith('/version')).length;
    assert.equal(versionProbes, 1, 'concurrent cold-start restores must share a single controller probe');
    await r.BackgroundKeepAlive.stop();

    // Simulate OS killing the VPN extension moments ago (runtimeIsFresh still true, TUN & controller gone).
    r.vpnState.systemVpnActive = false;
    r.httpState.throws = true;
    r.disk.set('/sandbox/vpn-status.json', JSON.stringify({
      sessionId: 'dead-recent', status: 'running', updatedAt: Date.now(), cleanupComplete: false
    }));
    r.disk.set('/sandbox/vpn-command.json', JSON.stringify({
      sessionId: 'dead-recent', action: 'start', requestedAt: Date.now(), secret: 'sec'
    }));
    const t0 = Date.now();
    await r.store.vpnManager.releaseVpn();
    const elapsed = Date.now() - t0;
    assert.ok(elapsed < 2000, `releaseVpn must exit quickly when prior extension is already dead (took ${elapsed}ms)`);
  } finally { r.dispose(); }
});

test('RuntimeConfig: normalizes subscription geodata-mode to false so bundled geoip.metadb is used offline', () => {
  const r = runtime();
  try {
    const policy = {
      mixedPort: 7890, version: 1, mode: 'rule', dnsProxy: '', ipv6: false, blockStun: true,
      sniffer: true, forceDnsMapping: true, parsePureIp: true, enhancedMode: 'fake-ip',
      nameservers: ['https://1.1.1.1/dns-query'], fallback: ['https://1.0.0.1/dns-query'],
      rules: [], selections: {}
    };
    const yaml = 'mixed-port: 7890\ngeodata-mode: true\nmode: global\nproxies: []\n';
    const compiled = r.RuntimeConfig.attach(yaml, policy);
    assert.equal((compiled.match(/^geodata-mode\s*:/mg) || []).length, 1);
    assert.match(compiled, /^geodata-mode: false$/m);
    assert.match(compiled, /^mode: rule$/m);
  } finally { r.dispose(); }
});

test('VPN startup: LexiVpnExtension repairs corrupt geodata before launchAsync and reports stalled startup stage on timeout', async () => {
  const validMmdb = buildTestMmdbBuffer();
  const validGeoSite = buildTestGeoSiteBuffer();
  let extension = null;
  let mmdbValidAtLaunch = false;
  let geoSiteValidAtLaunch = false;
  const r = runtime({
    loaded: true,
    realTimers: true,
    vpnHooks: {
      rawFiles: {
        'geoip.metadb': validMmdb,
        'geosite.dat': validGeoSite
      },
      onStartAbility: () => {
        extension = new r.LexiVpnExtension();
        extension.onCreate();
      },
      onStopAbility: () => { if (extension) extension.onDestroy(); },
      launchAsync: async () => {
        mmdbValidAtLaunch = r.GeoDataAssets.isValidMmdbFile('/sandbox/geoip.metadb');
        geoSiteValidAtLaunch = r.GeoDataAssets.isValidGeoSiteFile('/sandbox/GeoSite.dat');
        return '';
      }
    }
  });
  try {
    r.httpState.response.result = JSON.stringify({ version: 'mihomo-test', mode: 'rule', uploadTotal: 0, downloadTotal: 0, connections: [] });
    r.disk.set('/sandbox/geoip.metadb', Buffer.alloc(1024, 0x99));
    await r.store.addNewProfile('主配置', '', 'file', fixture);
    assert.equal(await r.store.toggleRunningAsync(), true);
    assert.equal(mmdbValidAtLaunch, true, 'geoip.metadb must be valid before launchAsync executes');
    assert.equal(geoSiteValidAtLaunch, true, 'GeoSite.dat must be valid before launchAsync executes');
    const st = JSON.parse(r.disk.get('/sandbox/vpn-status.json'));
    assert.equal(st.status, 'running');
    assert.equal(st.stage, 'running');
    await r.store.toggleRunningAsync();
  } finally { r.dispose(); }

  // Timeout while stalled inside native core must report the stalled stage instead of claiming extension never started.
  let stalling = false;
  let nowOffset = 0;
  const BaseDate = Date;
  class FastDate extends Date {
    static now() {
      if (stalling) nowOffset += 5000;
      return BaseDate.now() + nowOffset;
    }
  }

  let stuckExt = null;
  const stalled = runtime({
    loaded: true,
    realTimers: true,
    vpnHooks: {
      Date: FastDate,
      onStartAbility: () => {
        stuckExt = new stalled.LexiVpnExtension();
        stuckExt.onCreate();
      },
      onStopAbility: () => { if (stuckExt) stuckExt.onDestroy(); },
      launchAsync: () => new Promise(() => {
        stalling = true;
      })
    }
  });
  try {
    stalled.httpState.throws = true;
    await stalled.store.addNewProfile('主配置', '', 'file', fixture);
    const ok = await stalled.store.toggleRunningAsync();
    assert.equal(ok, false);
    assert.match(stalled.store.lastOperationError, /内核配置加载/);
  } finally { stalled.dispose(); }
});

test('CoreController: races Tier-1 outbound IP endpoints in parallel, destroys losers, and falls back to Tier-2', async () => {
  const tier1Mode = { failAll: false };
  const r = runtime({
    loaded: true,
    realTimers: true,
    vpnHooks: {
      httpHandler: async url => {
        if (url.includes('ip-api.com/json/?fields')) {
          if (tier1Mode.failAll) return { responseCode: 503, result: '' };
          await new Promise(res => setTimeout(res, 120));
          return { responseCode: 500, result: '' };
        }
        if (url.includes('api.ip.sb')) {
          if (tier1Mode.failAll) throw Error('timeout');
          await new Promise(res => setTimeout(res, 5));
          return { responseCode: 200, result: JSON.stringify({ ip: '198.51.100.77', country_code: 'HK', country: 'Hong Kong', organization: 'Cloudflare', asn: 13335, timezone: 'Asia/Hong_Kong' }) };
        }
        if (url.includes('ipwho.is')) {
          if (tier1Mode.failAll) return { responseCode: 200, result: JSON.stringify({ success: false }) };
          await new Promise(res => setTimeout(res, 150));
          return { responseCode: 200, result: JSON.stringify({ success: true, ip: '203.0.113.99' }) };
        }
        if (url.includes('ipapi.is')) {
          return { responseCode: 200, result: JSON.stringify({ ip: '203.0.113.55', location: { country_code: 'JP', country: 'Japan' }, company: { name: 'NTT Communications', type: 'isp' }, asn: { asn: 4713, type: 'isp' } }) };
        }
        if (url.includes('ipinfo.io')) {
          await new Promise(res => setTimeout(res, 80));
          return { responseCode: 200, result: JSON.stringify({ ip: '203.0.113.66' }) };
        }
        return { responseCode: 404, result: '' };
      }
    }
  });
  try {
    r.controller.setVpnTunnelActive(true);
    r.controller.setRuntimeProxyPort(7890);
    const t0 = Date.now();
    const fast = await r.controller.probeOutboundIpInfo();
    const elapsed = Date.now() - t0;
    assert.equal(fast.ip, '198.51.100.77');
    assert.equal(fast.countryCode, 'HK');
    assert.equal(r.httpState.requests.length, 3, 'Tier-1 must launch all 3 endpoints immediately');
    assert.ok(elapsed < 80, `Winner must resolve immediately instead of waiting on slow/failing peers (${elapsed}ms)`);
    assert.equal(r.httpState.destroyed, 3, 'All losing HttpRequest instances must be destroyed once a winner resolves');

    tier1Mode.failAll = true;
    r.httpState.requests.length = 0;
    r.httpState.destroyed = 0;
    const fallback = await r.controller.probeOutboundIpInfo();
    assert.equal(fallback.ip, '203.0.113.55');
    assert.equal(fallback.ipType, 'Residential');
    assert.equal(r.httpState.requests.length, 5);
    assert.equal(r.httpState.destroyed, 5);
  } finally { r.dispose(); }
});

test('AppStateStore: newer refreshOutboundIp supersedes stale in-flight probe', async () => {
  let callIndex = 0;
  const r = runtime({
    loaded: true,
    realTimers: true,
    vpnHooks: {
      httpHandler: async url => {
        if (!url.includes('ip-api.com')) {
          return { responseCode: 503, result: '' };
        }
        const mine = ++callIndex;
        if (mine === 1) {
          await new Promise(res => setTimeout(res, 40));
          return { responseCode: 200, result: JSON.stringify({ status: 'success', query: '198.51.100.1', countryCode: 'US', country: 'United States', isp: 'Old ISP', as: 'AS64501 Old', hosting: true }) };
        }
        await new Promise(res => setTimeout(res, 5));
        return { responseCode: 200, result: JSON.stringify({ status: 'success', query: '198.51.100.2', countryCode: 'JP', country: 'Japan', isp: 'New ISP', as: 'AS64502 New', hosting: false }) };
      }
    }
  });
  try {
    r.store.isRunning = true;
    r.controller.setVpnTunnelActive(true);
    const first = r.store.refreshOutboundIp();
    const second = r.store.refreshOutboundIp();
    await Promise.all([first, second]);
    await new Promise(res => setTimeout(res, 60));
    assert.equal(r.store.outboundIpInfo.ip, '198.51.100.2');
    assert.equal(r.store.outboundIpInfo.countryCode, 'JP');
    assert.equal(r.store.isProbingIp, false);
  } finally { r.dispose(); }
});

test('CoreController: probeServiceAvailability uses HEAD with bounded 6-worker concurrency', async () => {
  let inFlight = 0;
  let maxInFlight = 0;
  const r = runtime({
    loaded: true,
    realTimers: true,
    vpnHooks: {
      httpHandler: async (_url, options) => {
        assert.equal(options.method, 'HEAD');
        inFlight++;
        maxInFlight = Math.max(maxInFlight, inFlight);
        await new Promise(res => setTimeout(res, 8));
        inFlight--;
        return { responseCode: 204, result: '' };
      }
    }
  });
  try {
    r.controller.setVpnTunnelActive(true);
    const names = ['google', 'github', 'openai', 'claude', 'youtube', 'netflix', 'spotify', 'disney', 'gemini', 'discord', 'bilibili', 'tiktok'];
    const out = await r.controller.probeServiceAvailability(names);
    assert.equal(out.length, 12);
    assert.ok(out.every(item => item.status === 'available' && item.delay > 0));
    assert.ok(maxInFlight <= 6 && maxInFlight >= 2, `Expected 2..6 concurrent workers, saw ${maxInFlight}`);
  } finally { r.dispose(); }
});

test('VpnRuntimeManager & AppStateStore: 16 delay workers retry timed-out nodes once with a longer timeout', async () => {
  let inFlight = 0;
  let maxInFlight = 0;
  const delayRequests = [];
  const r = runtime({
    loaded: true,
    realTimers: true,
    vpnHooks: {
      httpHandler: async url => {
        if (!url.includes('/delay')) return { responseCode: 200, result: JSON.stringify({ uploadTotal: 0, downloadTotal: 0 }) };
        delayRequests.push(url);
        inFlight++;
        maxInFlight = Math.max(maxInFlight, inFlight);
        await new Promise(res => setTimeout(res, 8));
        inFlight--;
        if (url.includes('dead')) {
          return { responseCode: 504, result: JSON.stringify({ message: 'Get "https://www.gstatic.com/generate_204": i/o timeout' }) };
        }
        return { responseCode: 200, result: JSON.stringify({ delay: 88 }) };
      }
    }
  });
  try {
    // 1. Direct testProxyDelay against HTTP 504 proxy timeout does not retry by default.
    const deadDelay = await r.store.vpnManager.testProxyDelay('dead-node');
    assert.equal(deadDelay, -1);
    assert.equal(delayRequests.length, 1);
    assert.match(delayRequests[0], /timeout=4000/);

    // The fast pass keeps its original budget. Only the four timed-out nodes need a second attempt.
    delayRequests.length = 0;
    const nodeDefs = Array.from({ length: 20 }, (_, i) => `{ name: 'n${i}${i % 5 === 0 ? '-dead' : ''}', type: http, server: 127.0.0.1, port: ${8000 + i} }`).join('\n  - ');
    const nodeNames = Array.from({ length: 20 }, (_, i) => `n${i}${i % 5 === 0 ? '-dead' : ''}`);
    const yaml20 = `mixed-port: 7890\nmode: rule\nproxies:\n  - ${nodeDefs}\nproxy-groups:\n  - name: BatchGroup\n    type: select\n    proxies: [${nodeNames.join(', ')}]\nrules:\n  - MATCH,BatchGroup\n`;
    await r.store.addNewProfile('批量测速', '', 'file', yaml20);
    r.disk.set('/sandbox/vpn-status.json', JSON.stringify({
      sessionId: 'delay-batch', status: 'running', updatedAt: Date.now(), cleanupComplete: false
    }));
    r.vpnState.systemVpnActive = true;
    r.store.isRunning = true;
    r.store.vpnEnabled = true;
    r.store.managedRuntime = true;
    let notifyCount = 0;
    r.store.subscribe(() => { notifyCount++; });
    await r.store.testGroupDelays(r.store.proxyGroups[0].id);
    assert.equal(delayRequests.filter(u => u.includes('timeout=3500')).length, 20);
    assert.equal(delayRequests.length, 24);
    assert.equal(delayRequests.filter(u => u.includes('-dead/') && u.includes('timeout=8000')).length, 4);
    assert.equal(r.store.getNodeDelayHistory('n0-dead').samples.length, 1);
    assert.equal(r.store.getGroupDelayProgress(r.store.proxyGroups[0].id).failed, 4);
    assert.ok(maxInFlight >= 10 && maxInFlight <= 16, `Expected 10..16 concurrent group workers, saw ${maxInFlight}`);
    assert.ok(notifyCount < 20, `Throttled notifications should collapse bursts (saw ${notifyCount})`);
    assert.equal(r.store.getNodeByName('n0-dead').delayMs, -1);
    assert.equal(r.store.getNodeByName('n1').delayMs, 88);
  } finally { r.dispose(); }
});

test('P1 WidgetStateBridge & EntryFormAbility: syncs snapshots, cross-checks stopped VPN, prunes stale form IDs, and switches mode', async () => {
  let activeMode = 'rule';
  const r = runtime({
    loaded: true,
    vpnHooks: {
      onFormUpdate: async formId => {
        if (formId === 'stale-form') {
          throw { code: 16501001, message: 'form does not exist' };
        }
      },
      httpHandler: async (url, options) => {
        if (url.endsWith('/configs') && options?.method === 'PATCH') {
          activeMode = JSON.parse(options.extraData).mode;
          return { responseCode: 204, result: '' };
        }
        if (url.endsWith('/configs')) {
          return { responseCode: 200, result: JSON.stringify({ mode: activeMode }) };
        }
        if (url.endsWith('/connections') && options?.method === 'DELETE') {
          return { responseCode: 204, result: '' };
        }
        return { responseCode: 200, result: JSON.stringify({ uploadTotal: 1048576, downloadTotal: 2097152, connections: [] }) };
      }
    }
  });
  try {
    const formAbility = new r.EntryFormAbility();
    const initial = formAbility.onAddForm({ parameters: { 'ohos.extra.param.key.form_identity': 'form-1' } });
    assert.equal(initial.data.running, false);
    assert.equal(initial.data.mode, 'rule');
    r.WidgetStateBridge.registerFormId('/sandbox', 'stale-form');
    assert.deepEqual(Array.from(r.WidgetStateBridge.listFormIds('/sandbox')), ['form-1', 'stale-form']);

    // Simulate a live VPN status snapshot and switch mode directly from the 2x4 card event.
    r.disk.set('/sandbox/vpn-status.json', JSON.stringify({
      sessionId: 's1', status: 'running', error: '', updatedAt: Date.now(), cleanupComplete: false
    }));
    formAbility.onFormEvent('form-1', JSON.stringify({ action: 'set_mode', mode: 'global' }));
    await new Promise(res => setTimeout(res, 20));
    assert.equal(activeMode, 'global');
    assert.deepEqual(Array.from(r.WidgetStateBridge.listFormIds('/sandbox')), ['form-1'], 'Stale 16501001 form ID must be pruned');
    const latestUpdate = r.vpnState.formUpdates[r.vpnState.formUpdates.length - 1];
    assert.equal(latestUpdate.formId, 'form-1');
    assert.equal(latestUpdate.data.mode, 'global');

    // UI store adopts the pending mode set by the widget upon foreground resume.
    r.store.setAppInForeground(false);
    r.store.setAppInForeground(true);
    await new Promise(res => setTimeout(res, 20));
    assert.equal(r.store.outboundMode, 'global');

    // Once vpn-status reports stopped, WidgetStateBridge must not lie about running=true.
    r.disk.set('/sandbox/vpn-status.json', JSON.stringify({
      sessionId: 's1', status: 'stopped', error: '', updatedAt: Date.now(), cleanupComplete: true
    }));
    const afterStop = r.WidgetStateBridge.readSnapshot('/sandbox');
    assert.equal(afterStop.running, false);
    formAbility.onRemoveForm('form-1');
    assert.deepEqual(Array.from(r.WidgetStateBridge.listFormIds('/sandbox')), []);
  } finally { r.dispose(); }
});

test('P1 AppAccessPresets: extracts bundle names from screenshots/URIs, imports batches, and round-trips exports', async () => {
  const r = runtime();
  try {
    const fromUri = r.AppAccessPresets.extractBundleFromText(
      'file://media/Photo/42/IMG_1734/Screenshot_20261212_102030_com.tencent.wechat.png',
      false
    );
    assert.ok(fromUri !== null);
    assert.equal(fromUri.bundleName, 'com.tencent.wechat');
    assert.equal(fromUri.suggestedLabel, '微信');
    assert.equal(fromUri.fromScreenshot, true);

    const encoded = r.AppAccessPresets.extractBundleFromText(
      'file%3A%2F%2Fmedia%2FPhoto%2FScreenshot_20261212_102030_com.alipay.mobile.client.jpg',
      true
    );
    assert.equal(encoded.bundleName, 'com.alipay.mobile.client');
    assert.equal(encoded.suggestedLabel, 'Alipay');

    const batch = r.AppAccessPresets.parseBatchText([
      '# comment line',
      'com.tencent.wechat # WeChat',
      'Screenshot_20261212_yylx.danmaku.bili.png',
      'not-a-bundle',
      'com.tencent.wechat # duplicate'
    ].join('\n'), false);
    assert.equal(batch.length, 2);
    const added = r.store.importAppAccessBatch(batch);
    assert.equal(added, 2);
    assert.equal(r.store.appAccessList.length, 2);

    const exported = r.store.exportAppAccessListText();
    assert.ok(exported.includes('com.tencent.wechat # WeChat'));
    assert.ok(exported.includes('yylx.danmaku.bili # 哔哩哔哩'));
    const roundTrip = r.AppAccessPresets.parseBatchText(exported, false);
    assert.equal(roundTrip.length, 2);

    // Expanded HarmonyOS NEXT preset catalog integrity & keyword search
    assert.ok(r.AppAccessPresets.PRESETS.length >= 60);
    const uniqueBundles = new Set(r.AppAccessPresets.PRESETS.map(item => item.bundleName));
    assert.equal(uniqueBundles.size, r.AppAccessPresets.PRESETS.length);
    for (const preset of r.AppAccessPresets.PRESETS) {
      assert.equal(r.AppAccessControl.isBundleName(preset.bundleName), true, `invalid bundle ${preset.bundleName}`);
    }
    for (const cat of ['social', 'finance', 'media', 'shopping', 'tools', 'system']) {
      assert.ok(r.AppAccessPresets.listByCategory(cat).length >= 5, `category ${cat} should have presets`);
    }
    const pddSearch = r.AppAccessPresets.listByCategory('all', 'pdd');
    assert.ok(pddSearch.some(item => item.bundleName === 'com.xunmeng.pinduoduo.hos'));
    const bankSearch = r.AppAccessPresets.listByCategory('finance', '银行');
    assert.ok(bankSearch.length >= 5);
    assert.ok(r.AppAccessPresets.featuredPresets().length >= 20);
    assert.ok(r.AppAccessPresets.domesticPresets().every(item => item.category !== 'system'));

    // Batch selection & cleanup helpers in AppStateStore
    const batchImported = r.store.importAppAccessBatch(r.AppAccessPresets.listByCategory('tools'));
    assert.ok(batchImported >= 5);
    const uncheckedTools = r.store.setAppAccessBatchSelected(
      r.AppAccessPresets.listByCategory('tools').map(item => item.bundleName),
      false
    );
    assert.equal(uncheckedTools, r.AppAccessPresets.listByCategory('tools').length);
    const removedUnselected = r.store.clearAppAccessList(true);
    assert.equal(removedUnselected, uncheckedTools);
    assert.equal(r.store.appAccessList.length, 2);
    assert.equal(r.store.setAllAppAccessSelected(false), 2);
    assert.equal(r.store.getAppAccessPolicy().bundleNames.length, 0);
    assert.equal(r.store.setAllAppAccessSelected(true), 2);
    assert.equal(r.store.clearAppAccessList(false), 2);
    assert.equal(r.store.appAccessList.length, 0);
  } finally { r.dispose(); }
});

test('P1 Diagnostics: real /dns/query diagnostic probe, quick override rules, and redacted diagnostic bundle', async () => {
  const dnsUrls = [];
  const r = runtime({
    loaded: true,
    vpnHooks: {
      httpHandler: async url => {
        if (url.includes('/dns/query')) {
          dnsUrls.push(url);
          if (url.includes('type=AAAA')) {
            return { responseCode: 200, result: JSON.stringify({ Status: 3 }) };
          }
          return {
            responseCode: 200,
            result: JSON.stringify({
              Status: 0,
              Answer: [{ name: 'github.com.', type: 1, TTL: 60, data: '198.18.0.12' }]
            })
          };
        }
        return { responseCode: 200, result: JSON.stringify({ ok: true }) };
      }
    }
  });
  try {
    // 1. DNS diagnostic requires active VPN.
    await assert.rejects(() => r.store.runDnsDiagnosticQueryAsync('github.com', 'A'), /启动 VPN/);
    r.store.isRunning = true;
    r.store.managedRuntime = true;
    const fakeIpRec = await r.store.runDnsDiagnosticQueryAsync('https://github.com/peryixing-lab', 'A');
    assert.equal(fakeIpRec.domain, 'github.com');
    assert.ok(fakeIpRec.answerText.includes('198.18.0.12'));
    assert.ok(fakeIpRec.upstreamServer.includes('Fake-IP'));
    const nxRec = await r.store.runDnsDiagnosticQueryAsync('missing.example', 'AAAA');
    assert.ok(nxRec.upstreamServer.includes('NXDOMAIN'));
    assert.equal(dnsUrls.length, 2);

    // 2. Quick override rules cover suffix (multi-part TLD), exact domain, IPv4, IPv6, and dedup.
    r.store.isRunning = false;
    r.store.managedRuntime = false;
    const r1 = r.store.addQuickOverrideRule('api.service.co.uk:443', 'DIRECT', 'suffix');
    assert.equal(r1.ok, true);
    assert.equal(r1.ruleText, 'DOMAIN-SUFFIX,service.co.uk,DIRECT');
    const r1Update = r.store.addQuickOverrideRule('cdn.service.co.uk', 'REJECT', 'suffix');
    assert.equal(r1Update.ruleText, 'DOMAIN-SUFFIX,service.co.uk,REJECT');
    assert.equal(r.store.overrideRules.length, 1, 'Duplicate suffix rule must update in place');
    const r2 = r.store.addQuickOverrideRule('203.0.113.9', 'DIRECT', 'ip');
    assert.equal(r2.ruleText, 'IP-CIDR,203.0.113.9/32,DIRECT,no-resolve');
    const r3 = r.store.addQuickOverrideRule('[2001:db8::1]', 'REJECT', 'suffix');
    assert.equal(r3.ruleText, 'IP-CIDR6,2001:db8::1/128,REJECT,no-resolve');

    // 3. Diagnostic bundle aggregates journals and redacts URLs, secrets, Bearer tokens, and share URIs.
    r.RuntimeDiagnostics.watch('/sandbox', 'ui');
    r.RuntimeDiagnostics.record('Sub https://sub.secret.example/api?token=abc password=my-pass vless://uuid@host:443#n Bearer super.jwt.token');
    r.store.appendLog('info', 'Test', 'Sub', 'Imported ss://YWVzLTI1Ni1nY206cGFzcw@1.2.3.4:8388#node secret=topsecret');
    const report = r.store.buildDiagnosticReportText();
    assert.ok(report.includes('# Yueying Sanitized Diagnostic Report'));
    assert.equal(report.split('\n').find(line => line.startsWith('Version:')), `Version: ${appJson.app.versionName}`);
    assert.ok(!report.includes('sub.secret.example'));
    assert.ok(!report.includes('my-pass'));
    assert.ok(!report.includes('super.jwt.token'));
    assert.ok(!report.includes('YWVzLTI1Ni1nY206cGFzcw'));
    assert.ok(!report.includes('topsecret'));
    assert.ok(report.includes('[URL]'));
    assert.ok(report.includes('Bearer [redacted]'));
  } finally { r.dispose(); }
});

test('P2 Node Favorites & Fastest Pick: persists favorites and selects lowest-latency proxy node', async () => {
  const r = runtime({ loaded: true });
  try {
    await r.store.addNewProfile('节点测试', '', 'file', fixture);
    const grp = r.store.proxyGroups[0];
    assert.ok(grp);
    assert.equal(r.store.selectFastestNodeInGroup(grp.id).ok, false, 'Untested group cannot pick fastest');
    r.store.getNodeByName('入口, A').delayMs = 180;
    r.store.getNodeByName('出口 B').delayMs = 45;
    const pick = r.store.selectFastestNodeInGroup(grp.id);
    assert.equal(pick.ok, true);
    assert.equal(pick.nodeName, '出口 B');
    assert.equal(pick.delayMs, 45);
    assert.equal(r.store.getGroupById(grp.id).selectedName, '出口 B');

    assert.equal(r.store.toggleFavoriteNode('出口 B'), true);
    assert.equal(r.store.isNodeFavorite('出口 B'), true);
    r.store.persistState();
    const persisted = JSON.parse(r.disk.get('/sandbox/yueying-state.json'));
    assert.deepEqual(persisted.favoriteNodeNames, ['出口 B']);
    assert.equal(r.store.toggleFavoriteNode('出口 B'), false);
    assert.equal(r.store.isNodeFavorite('出口 B'), false);
  } finally { r.dispose(); }
});

test('P2 Rules & Matcher: combines overrides + profile rules, tests DOMAIN/SUFFIX/IP-CIDR, and reads live /rules', async () => {
  const r = runtime({
    loaded: true,
    vpnHooks: {
      httpHandler: async url => {
        if (url.endsWith('/rules')) {
          return {
            responseCode: 200,
            result: JSON.stringify({
              rules: [
                { index: 0, type: 'DomainSuffix', payload: 'openai.com', proxy: 'Exit', extra: { hitCount: 7, disabled: false } },
                { index: 1, type: 'Match', payload: '', proxy: 'DIRECT', extra: { hitCount: 42, disabled: false } }
              ]
            })
          };
        }
        return { responseCode: 200, result: JSON.stringify({ ok: true }) };
      }
    }
  });
  try {
    const ruleYaml = `mixed-port: 7890
proxies:
  - { name: Exit, type: http, server: 127.0.0.1, port: 8080 }
proxy-groups:
  - name: Proxy
    type: select
    proxies: [Exit]
rules:
  - DOMAIN,exact.example.com,DIRECT
  - GEOSITE,cn,DIRECT
  - IP-CIDR,192.168.0.0/16,DIRECT,no-resolve
  - DOMAIN-SUFFIX,github.com,Proxy
  - MATCH,Proxy
`;
    await r.store.addNewProfile('规则配置', '', 'file', ruleYaml);
    r.store.addQuickOverrideRule('blocked.test', 'REJECT', 'domain');

    const mOverride = r.store.testRuleMatch('https://blocked.test/path');
    assert.equal(mOverride.matched, true);
    assert.equal(mOverride.rule.targetProxy, 'REJECT');
    assert.equal(mOverride.rule.source, 'override');

    const mCidr = r.store.testRuleMatch('192.168.12.34');
    assert.equal(mCidr.matched, true);
    assert.equal(mCidr.rule.ruleType, 'IP-CIDR');
    assert.equal(mCidr.skippedDynamicRules, 1);

    const mSuffix = r.store.testRuleMatch('api.github.com:443');
    assert.equal(mSuffix.matched, true);
    assert.equal(mSuffix.rule.payload, 'github.com');

    // Live /rules query when VPN running
    r.store.isRunning = true;
    r.store.managedRuntime = true;
    const live = await r.store.refreshRulesAsync();
    assert.equal(live.length, 2);
    assert.equal(live[0].hitCount, 7);
    assert.equal(live[0].source, 'live');
    assert.equal(live[0].ruleType, 'DOMAIN-SUFFIX');
    assert.equal(r.store.testRuleMatch('www.openai.com').rule.targetProxy, 'Exit');
  } finally { r.dispose(); }
});

test('P2 External Resources & CSPRNG: validates downloaded GeoData before replacing, updates providers, and uses CSPRNG secret', async () => {
  const validMmdb = buildTestMmdbBuffer();
  let returnCorrupt = true;
  const providerPuts = [];
  const r = runtime({
    loaded: true,
    vpnHooks: {
      httpHandler: async (url, options) => {
        if (url.includes('geoip.metadb')) {
          const buf = returnCorrupt ? Buffer.from('corrupt-geoip-payload-12345678901234567890') : validMmdb;
          return { responseCode: 200, result: buf.buffer.slice(buf.byteOffset, buf.byteOffset + buf.byteLength) };
        }
        if (url.endsWith('/providers/proxies')) {
          return { responseCode: 200, result: JSON.stringify({ providers: { SubA: { vehicleType: 'HTTP', proxies: [1, 2, 3], updatedAt: '2026-12-12T02:00:00Z' } } }) };
        }
        if (url.endsWith('/providers/rules')) {
          return { responseCode: 200, result: JSON.stringify({ providers: { RejectSet: { vehicleType: 'HTTP', behavior: 'domain', ruleCount: 512, updatedAt: '2026-12-12T02:00:00Z' } } }) };
        }
        if (options?.method === 'PUT' && url.includes('/providers/')) {
          providerPuts.push(url);
          return { responseCode: 204, result: '' };
        }
        return { responseCode: 200, result: JSON.stringify({ ok: true }) };
      }
    }
  });
  try {
    // Seed existing valid geoip.metadb
    r.disk.set('/sandbox/geoip.metadb', validMmdb);
    r.store.isRunning = true;
    r.store.managedRuntime = true;
    const resources = await r.store.refreshExternalResourcesAsync();
    assert.ok(resources.some(item => item.id === 'geo_geoip' && item.behaviorText === '已校验'));
    assert.ok(resources.some(item => item.id === 'ProxyProvider_SubA' && item.entriesCount === 3));
    assert.ok(resources.some(item => item.id === 'RuleProvider_RejectSet' && item.entriesCount === 512));

    // Corrupt online download must fail validation and keep original valid file intact.
    const errCorrupt = await r.store.updateExternalResourceAsync('geo_geoip');
    assert.match(errCorrupt, /校验失败/);
    assert.equal(r.GeoDataAssets.isValidMmdbFile('/sandbox/geoip.metadb'), true);

    // Valid online download succeeds and replaces atomically.
    returnCorrupt = false;
    const errValid = await r.store.updateExternalResourceAsync('geo_geoip');
    assert.equal(errValid, '');

    // Provider PUT update works cleanly.
    const errProv = await r.store.updateExternalResourceAsync('RuleProvider_RejectSet');
    assert.equal(errProv, '');
    assert.equal(providerPuts.length, 1);

    // CSPRNG token produces deterministic 32-hex suffix from mock cryptoFramework.
    r.store.vpnManager.prepareStartFiles(fixture, {});
    const secret = r.store.vpnManager.getSecret();
    assert.match(secret, /^[0-9a-f]+_[0-9a-f]{32}$/);
    assert.ok(secret.endsWith('a5b6c7d8e9fa0b1c2d3e4f60718293a4'));
  } finally { r.dispose(); }
});

test('P3 Release Hygiene: version metadata, en/base string parity, and ArkGuard keep-rules stay aligned', () => {
  const entryPkg = JSON.parse(fs.readFileSync(path.join(root, 'entry/oh-package.json5'), 'utf8'));
  const entryBuild = JSON.parse(fs.readFileSync(path.join(root, 'entry/build-profile.json5'), 'utf8'));
  assert.equal(appJson.app.versionName, '1.6.0');
  assert.equal(appJson.app.versionCode, 200612087);
  assert.equal(appJson.app.buildVersion, '7');
  assert.equal(entryPkg.version, appJson.app.versionName);

  const checkParity = (baseRel, enRel) => {
    const baseEntries = JSON.parse(fs.readFileSync(path.join(root, baseRel), 'utf8')).string;
    const enEntries = JSON.parse(fs.readFileSync(path.join(root, enRel), 'utf8')).string;
    const baseKeys = baseEntries.map(item => item.name).sort();
    const enKeys = enEntries.map(item => item.name).sort();
    assert.deepEqual(enKeys, baseKeys, `Resource key mismatch between ${baseRel} and ${enRel}`);
    for (const item of enEntries) {
      assert.ok(typeof item.value === 'string' && item.value.trim().length > 0, `Empty en value for ${item.name}`);
    }
  };
  checkParity('AppScope/resources/base/element/string.json', 'AppScope/resources/en/element/string.json');
  checkParity('entry/src/main/resources/base/element/string.json', 'entry/src/main/resources/en/element/string.json');

  const releaseOpt = entryBuild.buildOptionSet.find(item => item.name === 'release');
  assert.equal(releaseOpt?.arkOptions?.obfuscation?.ruleOptions?.enable, true);
  const rulesText = fs.readFileSync(path.join(root, 'entry/obfuscation-rules.txt'), 'utf8');
  assert.ok(!/^\s*-compact\b/m.test(rulesText), 'Do not strip line numbers in release stack traces');
  assert.ok(!/^\s*-enable-string-property-obfuscation\b/m.test(rulesText), 'Do not obfuscate string-literal JSON keys');
  const ruleLines = new Set(rulesText.split(/\r?\n/).map(line => line.trim()));
  for (const criticalProp of [
    'localProxyNames', 'prepend', 'append',
    'limitGB', 'days', 'date', 'upload', 'download',
    'favoriteNodeNames', 'tunSettings', 'networkSettings', 'overrideRules',
    'sessionId', 'cleanupComplete', 'accessControl', 'bundleNames',
    'lexiAction', 'trafficText', 'statusLabel', 'modeLabel',
    'hitCount', 'vehicleType', 'ruleCount', 'uploadTotal', 'downloadTotal',
    'last_exit_detail_info', 'process_name', 'launchAsync', 'probeVideo', 'durationMs',
    'webdavUrl', 'webdavUser', 'webdavRemoteDir', 'webdavUseProxy',
    'lastUpdatedTimestamp', 'updateChannel', 'saltB64', 'ivB64', 'tagB64', 'ciphertextB64', 'fileUri'
  ]) {
    assert.ok(ruleLines.has(criticalProp), `Missing ArkGuard keep rule for ${criticalProp}`);
  }
  assert.ok(fs.existsSync(path.join(root, 'CHANGELOG.md')));
});

test('P0 ImportCoordinator: parses clash:// DeepLinks, file URIs, QR share URIs, and YAML payloads', () => {
  const r = runtime({ loaded: true });
  try {
    const dl = r.ImportCoordinator.parseDeepLink(
      'clash://install-config?url=https%3A%2F%2Fsub.example.com%2Fapi%3Ftoken%3Dabc&name=My%20Sub'
    );
    assert.equal(dl.kind, 'subscription_url');
    assert.equal(dl.url, 'https://sub.example.com/api?token=abc');
    assert.equal(dl.name, 'My Sub');

    const fileIntent = r.ImportCoordinator.parseDeepLink('file://docs/storage/Users/currentUser/Download/office%20vpn.yaml');
    assert.equal(fileIntent.kind, 'file_uri');
    assert.equal(fileIntent.name, 'office vpn');

    const qrNode = r.ImportCoordinator.classifyScannedPayload('vless://11111111-2222-3333-4444-555555555555@example.com:443#Tokyo');
    assert.equal(qrNode.kind, 'share_uris');

    const qrYaml = r.ImportCoordinator.classifyScannedPayload('mixed-port: 7890\nproxies:\n  - {name: A, type: http, server: 1.1.1.1, port: 80}');
    assert.equal(qrYaml.kind, 'yaml_content');
    assert.equal(r.ImportCoordinator.classifyScannedPayload('hello world'), null);
  } finally { r.dispose(); }
});

test('Clipboard import only reads after successful PasteButton authorization', async () => {
  let reads = 0;
  const r = runtime({ vpnHooks: { getPasteData: async () => {
    reads++;
    return { getPrimaryText: () => 'com.example.one\ncom.example.two' };
  } } });
  try {
    await assert.rejects(r.readPastedText(1), /authorization/);
    assert.equal(reads, 0);
    assert.equal(await r.readPastedText(0), 'com.example.one\ncom.example.two');
    assert.equal(reads, 1);
  } finally { r.dispose(); }
});

test('Profile imports respect the byte limit and close files on success, empty content and read errors', async () => {
  const closed = [];
  const r = runtime({ vpnHooks: {
    onFileClosed: file => closed.push(file),
    onFileRead: file => { if (file === 'broken') throw Object.assign(Error('cancelled'), { code: 13900001 }); }
  } });
  try {
    r.disk.set('profile', '测试 abc');
    r.disk.set('empty', '');
    r.disk.set('broken', 'unreadable');
    assert.equal(await r.ImportCoordinator.readProfileText('profile', 6), '测试');
    assert.equal(await r.ImportCoordinator.readProfileText('empty'), '');
    await assert.rejects(r.ImportCoordinator.readProfileText('broken'), { code: 13900001 });
    assert.deepEqual(closed, ['profile', 'empty', 'broken']);
  } finally { r.dispose(); }
});

test('Widget atomic write failure preserves the last complete snapshot and removes staging files', () => {
  let attempted = false;
  const r = runtime({ vpnHooks: {
    onRename: (_, to) => {
      if (to.startsWith('/widget/')) { attempted = true; throw Error('rename failed'); }
    }
  } });
  try {
    const target = '/widget/' + r.WidgetStateBridge.STATE_FILE;
    r.disk.set(target, 'previous');
    r.WidgetStateBridge.writeSnapshot('/widget', { running: true });
    assert.ok(attempted);
    assert.equal(r.disk.get(target), 'previous');
    assert.ok(![...r.disk.keys()].some(key => key.startsWith('/widget/') && key.endsWith('.tmp')));
  } finally { r.dispose(); }
});

test('Missing crypto capabilities never downgrade password-protected backups to plain text', async () => {
  let missing = '';
  const r = runtime({ vpnHooks: { canIUse: cap => cap !== missing } });
  try {
    const backup = r.BackupSyncService;
    const encrypted = await backup.encodeBackup('{}', 'pass', 'test');
    for (const part of ['Rand', 'Kdf', 'Key.SymKey', 'Cipher']) {
      missing = 'SystemCapability.Security.CryptoFramework.' + part;
      await assert.rejects(backup.encodeBackup('{}', 'pass', 'test'), /不支持/);
      assert.equal(JSON.parse(await backup.encodeBackup('{}', '', 'test')).encrypted, false);
      const result = await backup.decodeBackup(encrypted, 'pass');
      assert.equal(result.ok, part === 'Rand');
      if (!result.ok) assert.match(result.errorMessage, /不支持/);
    }
  } finally { r.dispose(); }
});

test('KeepAlive skips unsupported running locks without dropping transfer notifications', async () => {
  const r = runtime({ vpnHooks: { specialScenarioPermission: false, runningLockSupported: false } });
  try {
    await r.BackgroundKeepAlive.start('com.lovexjy.lexiclash', 'EntryAbility', async () => 64);
    assert.equal(r.BackgroundKeepAlive.getActiveMode(), 'dataTransfer');
    assert.equal(r.vpnState.runningLockHolds.length, 0);
    assert.equal(r.vpnState.notifications.length, 1);
    await r.BackgroundKeepAlive.stop();
  } finally { r.dispose(); }
});

test('P0 BackupSyncService: round-trips plain & AES-256-GCM backups, rejects bad passphrases, and syncs WebDAV', async () => {
  const davStore = new Map();
  const davMethods = [];
  const r = runtime({
    loaded: true,
    vpnHooks: {
      rcpHandler: async req => {
        davMethods.push(`${req.method} ${req.url}`);
        if (req.method === 'PROPFIND') {
          if (req.headers?.['depth'] === '0') {
            return { statusCode: 207, body: '<d:multistatus/>' };
          }
          const hrefs = [...davStore.keys()].map(k => `<d:response><d:href>/dav/Yueying/${encodeURIComponent(k)}</d:href></d:response>`).join('');
          return { statusCode: 207, body: `<d:multistatus>${hrefs}</d:multistatus>` };
        }
        if (req.method === 'MKCOL') return { statusCode: 201, body: '' };
        if (req.method === 'PUT') {
          const name = decodeURIComponent(req.url.split('/').pop());
          davStore.set(name, String(req.content ?? ''));
          return { statusCode: 201, body: '' };
        }
        if (req.method === 'GET') {
          const name = decodeURIComponent(req.url.split('/').pop());
          return davStore.has(name) ? { statusCode: 200, body: davStore.get(name) } : { statusCode: 404, body: '' };
        }
        return { statusCode: 405, body: '' };
      }
    }
  });
  try {
    await r.store.addNewProfile('主配置', '', 'file', fixture);
    r.store.toggleFavoriteNode('出口 B');
    r.store.addQuickOverrideRule('backup.test', 'DIRECT', 'domain');
    r.store.saveWebdavSettings('https://dav.example.com/dav/', 'alice', 'super-secret-pass', 'Yueying', false);

    // Encrypted AES-256-GCM round-trip + exclude WebDAV password from portable snapshot.
    const encrypted = await r.store.exportBackupContentAsync('passphrase-123');
    assert.equal(JSON.parse(encrypted).appVersion, appJson.app.versionName);
    assert.ok(!encrypted.includes('super-secret-pass'), 'WebDAV password must not leak into backup');
    assert.ok(!encrypted.includes('backup.test'), 'Encrypted payload must not expose plaintext');

    const missingPassErr = await r.store.restoreBackupContentAsync(encrypted, '');
    assert.match(missingPassErr, /口令/);
    const wrongPassErr = await r.store.restoreBackupContentAsync(encrypted, 'wrong-pass');
    assert.match(wrongPassErr, /解密失败/);

    // Mutate state, then restore cleanly from encrypted backup.
    while (r.store.profiles.length > 0) {
      r.store.deleteProfile(r.store.profiles[0].id);
    }
    assert.equal(r.store.profiles.length, 0);
    const restoreErr = await r.store.restoreBackupContentAsync(encrypted, 'passphrase-123');
    assert.equal(restoreErr, '');
    assert.equal(r.store.profiles.length, 1);
    assert.equal(r.store.isNodeFavorite('出口 B'), true);
    assert.ok(r.store.overrideRules.some(rule => rule.payload === 'backup.test'));

    // WebDAV test -> upload -> list -> restore
    assert.equal(await r.store.testWebdavConnectionAsync(), '');
    assert.equal(r.store.webdavConnected, true);
    assert.equal(await r.store.uploadBackupToWebdavAsync('cloud-key'), '');
    const list = await r.store.listWebdavBackupsAsync();
    assert.equal(list.length, 1);
    assert.ok(list[0].endsWith('.yybackup'));

    while (r.store.profiles.length > 0) {
      r.store.deleteProfile(r.store.profiles[0].id);
    }
    assert.equal(await r.store.restoreBackupFromWebdavAsync(list[0], 'cloud-key'), '');
    assert.equal(r.store.profiles.length, 1);
    assert.ok(davMethods.some(m => m.startsWith('PROPFIND ')) && davMethods.some(m => m.startsWith('MKCOL ')) && davMethods.some(m => m.startsWith('PUT ')) && davMethods.some(m => m.startsWith('GET ')));
  } finally { r.dispose(); }
});

test('P0 Performance Stream: live stats polling notifies liveStatsListeners without firing structural listeners', async () => {
  const r = runtime({
    loaded: true,
    vpnHooks: {
      httpHandler: async url => {
        if (url.endsWith('/connections')) {
          return { responseCode: 200, result: JSON.stringify({ uploadTotal: 4096, downloadTotal: 8192, connections: [] }) };
        }
        return { responseCode: 200, result: JSON.stringify({ ok: true }) };
      }
    }
  });
  try {
    let structuralCalls = 0;
    let liveCalls = 0;
    r.store.subscribe(() => { structuralCalls++; });
    r.store.subscribeLiveStats(() => { liveCalls++; });

    r.disk.set('/sandbox/vpn-status.json', JSON.stringify({
      sessionId: 'sess-live-1',
      status: 'running',
      error: '',
      updatedAt: Date.now(),
      cleanupComplete: false
    }));
    r.store.isRunning = true;
    r.store.managedRuntime = true;
    r.store.lastSystemVpnCheckAt = Date.now();
    await r.store.pollLiveVpnStatsAsync();
    assert.equal(structuralCalls, 0, 'Live telemetry poll must not trigger structural revisionTick');
    assert.equal(liveCalls, 1, 'Live telemetry poll must notify liveStatsListeners');
    assert.equal(r.store.totalDownloadBytes, 8192);
  } finally { r.dispose(); }
});

test('P0 Subscription Auto-Update & Dual-Channel: falls back from direct to local proxy and runs scheduled auto-sync', async () => {
  const seenProxies = [];
  let syncedYaml = fixture.replace('出口 B', '出口 B2');
  const r = runtime({
    loaded: true,
    vpnHooks: {
      httpHandler: async (url, options) => {
        if (url === 'https://blocked-sub.example/clash.yaml') {
          const usedProxy = Boolean(options?.usingProxy && typeof options.usingProxy === 'object');
          seenProxies.push(usedProxy);
          if (!usedProxy) {
            throw new Error('direct blocked');
          }
          return { responseCode: 200, result: syncedYaml, header: { 'subscription-userinfo': 'upload=100; download=900; total=1000; expire=1900000000' } };
        }
        return { responseCode: 200, result: JSON.stringify({ ok: true }) };
      }
    }
  });
  try {
    // Enable active VPN port so 'auto' dual-channel can fall back from blocked direct to 127.0.0.1:7890.
    r.store.isRunning = true;
    r.store.mixedPort = 7890;
    const addErr = await r.store.addNewProfile('双通道订阅', 'https://blocked-sub.example/clash.yaml', 'url', '');
    assert.equal(addErr, '');
    assert.deepEqual(seenProxies, [false, true], 'Auto channel must try direct first then fall back to local proxy');

    // Scheduled auto-update skips fresh profiles and updates overdue profiles silently.
    const prof = r.store.getCurrentProfile();
    r.store.updateProfileSyncPolicy(prof.id, 'auto', true, 720);
    assert.equal(await r.store.checkAndRunAutoUpdateProfilesAsync(Date.now()), 0, 'Fresh profile should not auto-update');

    prof.lastUpdatedTimestamp = Date.now() - 13 * 3600 * 1000;
    syncedYaml = fixture.replace('出口 B', '出口 AutoUpdated');
    const updatedCount = await r.store.checkAndRunAutoUpdateProfilesAsync(Date.now());
    assert.equal(updatedCount, 1);
    assert.ok(prof.yamlContent.includes('出口 AutoUpdated'));
    assert.equal(prof.lastUpdatedText, '刚刚（代理）');
  } finally { r.dispose(); }
});

test('General Settings: unifiedDelay, tcpConcurrent, autoCloseConnections, and testUrl persist and wire into runtime', async () => {
  const closedEvents = [];
  const reloadedPayloads = [];
  const delayUrls = [];
  let mode = 'rule';
  const selected = new Map();
  const r = runtime({
    loaded: true,
    vpnHooks: {
      httpHandler: async (url, options) => {
        if (url.endsWith('/connections') && options?.method === 'DELETE') {
          closedEvents.push(url);
          return { responseCode: 204, result: '' };
        }
        if (url.includes('/configs?force=true') && options?.method === 'PUT') {
          const body = JSON.parse(String(options.extraData || '{}'));
          reloadedPayloads.push(String(body.payload || ''));
          return { responseCode: 204, result: '' };
        }
        if (url.includes('/proxies/') && url.includes('/delay?')) {
          delayUrls.push(url);
          return { responseCode: 200, result: JSON.stringify({ delay: 42 }) };
        }
        if (url.endsWith('/configs')) {
          if (options.method === 'PATCH') mode = JSON.parse(options.extraData).mode;
          return { responseCode: 200, result: JSON.stringify({ mode }) };
        }
        if (url.includes('/proxies/')) {
          if (options.method === 'PUT') selected.set(url, JSON.parse(options.extraData).name);
          return { responseCode: 200, result: JSON.stringify({ now: selected.get(url) }) };
        }
        return { responseCode: 200, result: JSON.stringify({ ok: true }) };
      }
    }
  });
  try {
    assert.equal(await r.store.addNewProfile('常规设置测试', '', 'custom', fixture), '');
    r.store.unifiedDelay = false;
    r.store.tcpConcurrent = false;
    r.store.autoCloseConnections = false;
    assert.equal(r.store.setTestUrl('not-a-url'), false);
    assert.equal(r.store.setTestUrl('https://cp.cloudflare.com/generate_204'), true);
    r.store.persistState();

    // Runtime YAML reflects unified-delay & tcp-concurrent flags idempotently.
    const compiled = r.store.buildVpnRuntimeYaml(fixture);
    assert.ok(/^unified-delay:\s*false$/m.test(compiled));
    assert.ok(/^tcp-concurrent:\s*false$/m.test(compiled));
    assert.equal(r.store.buildVpnRuntimeYaml(compiled), compiled);

    // Switching mode with autoCloseConnections=false keeps existing connections alive.
    r.disk.set('/sandbox/vpn-status.json', JSON.stringify({
      sessionId: 'sess-gen-1', status: 'running', error: '', updatedAt: Date.now(), cleanupComplete: false
    }));
    r.store.isRunning = true;
    r.store.vpnEnabled = true;
    assert.equal(await r.store.setOutboundMode('global'), '');
    assert.equal(mode, 'global');
    assert.equal(closedEvents.length, 0, 'Must not close connections when autoCloseConnections is false');
    assert.ok(reloadedPayloads.length > 0 && reloadedPayloads[reloadedPayloads.length - 1].includes('tcp-concurrent: false'));

    // Switching mode with autoCloseConnections=true closes existing connections.
    r.store.autoCloseConnections = true;
    assert.equal(await r.store.setOutboundMode('rule'), '');
    assert.equal(mode, 'rule');
    assert.equal(closedEvents.length, 1, 'Must close connections once when autoCloseConnections is true');

    // Group delay test uses customized testUrl.
    const grp = r.store.proxyGroups[0];
    await r.store.testGroupDelays(grp.id);
    assert.ok(delayUrls.some(u => u.includes(encodeURIComponent('https://cp.cloudflare.com/generate_204'))));

    // Persistence across cold store reload preserves all General Settings.
    r.store.autoCloseConnections = false;
    r.store.persistState();
    const restored = new r.AppStateStore();
    restored.initialize('/sandbox');
    assert.equal(restored.unifiedDelay, false);
    assert.equal(restored.tcpConcurrent, false);
    assert.equal(restored.autoCloseConnections, false);
    assert.equal(restored.testUrl, 'https://cp.cloudflare.com/generate_204');
  } finally { r.dispose(); }
});

test('IpPurityService parses Scamalytics, native/broadcast, DNSBL, unlocks, DNS leaks and syncs AppStateStore', async () => {
  const scamHtml = `
    <div class="score">Fraud Score: 12</div>
    <pre>"ip":"203.0.113.88","score":"12","risk":"low","is_blacklisted_external": false</pre>
    <table>
      <tr><th>Country Code</th><td>SG</td></tr>
      <tr><th>ASN</th><td><a>4773</a></td></tr>
      <tr><th>ISP Name</th><td>Singtel Fibre Broadband</td></tr>
      <tr><th>VPN</th><td><div class="risk no">No</div></td></tr>
      <tr><th>Tor Exit Node</th><td><div class="risk no">No</div></td></tr>
      <tr><th>Server</th><td><div class="risk no">No</div></td></tr>
      <tr><th>Public Proxy</th><td><div class="risk no">No</div></td></tr>
      <tr><th>Web Proxy</th><td><div class="risk no">No</div></td></tr>
      <tr><th>Search Engine Robot</th><td><div class="risk no">No</div></td></tr>
      <tr><th>Firehol</th><td><div class="risk no">No</div></td></tr>
      <tr><th>Spamhaus</th><td><div class="risk no">No</div></td></tr>
      <tr><th>X4Bnet Spambot</th><td><div class="risk no">No</div></td></tr>
    </table>
  `;

  const r = runtime({
    loaded: true,
    realTimers: true,
    vpnHooks: {
      tcpConnect: async () => 'HTTP/1.1 200 Connection established\r\n\r\n',
      tcpSend: async opts => (String(opts?.data || '').startsWith('CONNECT ') ? '220 mx.google.com ESMTP ready\r\n' : ''),
      httpHandler: async (url, options) => {
        if (url.includes('1.0.0.1/cdn-cgi/trace')) {
          return { responseCode: 200, result: 'ip=203.0.113.88\nloc=SG\ncolo=SIN\n' };
        }
        if (url.includes('2606:4700:4700::1111') || url.includes('6.ipw.cn')) {
          throw new Error('IPv6 disabled');
        }
        if (url.includes('myip.ipip.net/json')) {
          return { responseCode: 200, result: JSON.stringify({ ret: 'ok', data: { ip: '114.114.114.114', location: ['中国', '江苏', '南京', '', '电信'] } }) };
        }
        if (url.includes('edns.ip-api.com/json')) {
          return { responseCode: 200, result: JSON.stringify({ dns: { ip: '172.253.1.1', geo: 'Singapore - Google LLC' } }) };
        }
        if (url.includes('ip-api.com/json')) {
          const isDnsIp = url.includes('172.253.1.1');
          return {
            responseCode: 200,
            result: JSON.stringify({
              status: 'success',
              query: isDnsIp ? '172.253.1.1' : '203.0.113.88',
              country: 'Singapore',
              countryCode: 'SG',
              regionName: 'Central Singapore',
              city: 'Singapore',
              timezone: 'Asia/Singapore',
              isp: isDnsIp ? 'Google LLC' : 'Singtel Fibre Broadband',
              org: isDnsIp ? 'Google Public DNS' : 'Singtel Fibre',
              as: isDnsIp ? 'AS15169 Google LLC' : 'AS4773 Singtel',
              reverse: 'bb-203-0-113-88.singnet.com.sg',
              mobile: false,
              proxy: false,
              hosting: false
            })
          };
        }
        if (url.includes('scamalytics.com/ip/')) {
          return { responseCode: 200, result: scamHtml };
        }
        if (url.includes('rdap.apnic.net/ip/')) {
          return { responseCode: 200, result: JSON.stringify({ country: 'SG', name: 'SINGNET-SG' }) };
        }
        if (url.includes('ipwho.is/')) {
          return {
            responseCode: 200,
            result: JSON.stringify({
              success: true,
              ip: '203.0.113.88',
              country: 'Singapore',
              country_code: 'SG',
              city: 'Singapore',
              connection: { asn: 4773, isp: 'Singtel Fibre', org: 'Singtel' },
              timezone: { id: 'Asia/Singapore' }
            })
          };
        }
        if (url.includes('api.ip.sb/geoip')) {
          return {
            responseCode: 200,
            result: JSON.stringify({
              ip: '203.0.113.88',
              country_code: 'SG',
              country: 'Singapore',
              asn: 4773,
              isp: 'Singtel Fibre',
              asn_organization: 'Singtel'
            })
          };
        }
        if (url.includes('api.ipapi.is')) {
          return {
            responseCode: 200,
            result: JSON.stringify({
              ip: '203.0.113.88',
              company: { name: 'Singtel', type: 'isp', abuser_score: '0.0012 (Very Low)' },
              asn: { asn: 4773, org: 'Singtel', type: 'isp', country: 'SG' },
              location: { country_code: 'SG', country: 'Singapore', city: 'Singapore', timezone: 'Asia/Singapore' },
              is_datacenter: false,
              is_proxy: false,
              is_vpn: false,
              is_tor: false,
              is_abuser: false
            })
          };
        }
        if (url.includes('ipleak.net') || url.includes('bash.ws')) {
          return { responseCode: 200, result: '{}' };
        }
        if (url.includes('cloudflare-dns.com/dns-query') || url.includes('dns.alidns.com/resolve')) {
          if (url.includes('type=MX') || url.includes('type=15')) {
            return { responseCode: 200, result: JSON.stringify({ Status: 0, Answer: [{ type: 15, data: '5 gmail-smtp-in.l.google.com.' }] }) };
          }
          // Simulate SpamCop hit only for 198.51.100.99 (99.100.51.198.bl.spamcop.net)
          if (url.includes('99.100.51.198.bl.spamcop.net')) {
            return { responseCode: 200, result: JSON.stringify({ Status: 0, Answer: [{ type: 1, data: '127.0.0.2' }] }) };
          }
          return { responseCode: 200, result: JSON.stringify({ Status: 3, Answer: [] }) };
        }
        if (url.includes('chatgpt.com/cdn-cgi/trace')) {
          return { responseCode: 200, result: 'loc=SG\nip=203.0.113.88\n' };
        }
        if (url.includes('netflix.com/title/')) {
          return { responseCode: 200, result: '<html>"id":"SG","countryName":"Singapore"</html>' };
        }
        if (url.includes('youtube.com/premium')) {
          return { responseCode: 200, result: '<html>"contentRegion":"SG" ad-free</html>' };
        }
        if (url.includes('tiktok.com')) {
          return { responseCode: 200, result: '<html>"region":"SG"</html>' };
        }
        if (url.includes('primevideo.com')) {
          return { responseCode: 200, result: '<html>"currentTerritory":"SG"</html>' };
        }
        return { responseCode: 200, result: '<html>OK</html>' };
      }
    }
  });

  try {
    const Svc = r.IpPurityService;
    // 1. Unit validation & helpers
    assert.equal(Svc.isPublicIp('8.8.8.8'), true);
    assert.equal(Svc.isPublicIp('192.168.1.1'), false);
    assert.equal(Svc.isPublicIp('100.64.0.1'), false);
    assert.equal(Svc.isPublicIp('2606:4700:4700::1111'), true);
    assert.equal(Svc.isPublicIp('fe80::1'), false);
    assert.equal(Svc.reverseIpv4ForDnsbl('203.0.113.88'), '88.113.0.203');
    assert.equal(Svc.maskIpAddress('203.0.113.88', true), '203.0.*.*');
    assert.equal(Svc.classifyDnsblAnswers(0, ['127.255.255.254']), '', 'Open-resolver refusal must not count as blacklist hit');
    assert.equal(Svc.classifyDnsblAnswers(0, ['127.0.0.2']), '127.0.0.2');

    // Native vs Broadcast detection
    assert.equal(Svc.evaluateNativeStatus('SG', 'SG', ['SG', 'SG']).nativeKind, 'native');
    assert.equal(Svc.evaluateNativeStatus('HK', 'US', ['HK', 'HK']).nativeKind, 'broadcast');

    // DNS leak detection
    const leaked = Svc.evaluateDnsLeak(true, 'SG', [
      { ip: '223.5.5.5', countryCode: 'CN', countryName: 'China', asn: 'AS37963', isp: 'AliDNS', providerName: 'EDNS', isDomestic: true }
    ]);
    assert.equal(leaked.status, 'leaked');

    // 2. Full proxy-tunnel purity run & AppStateStore sync
    assert.equal(await r.store.addNewProfile('纯净度测试', '', 'custom', fixture), '');
    r.store.isRunning = true;
    r.store.mixedPort = 7890;
    const report = await r.store.runIpPurityCheckAsync('auto');
    assert.equal(report.phase, 'completed');
    assert.equal(report.usedProxy, true);
    assert.equal(report.targetIp, '203.0.113.88');
    assert.equal(report.countryCode, 'SG');
    assert.equal(report.nativeKind, 'native');
    assert.equal(report.lineType, 'Residential');
    assert.equal(report.fraudScore, 12);
    assert.ok(report.purityScore >= 85, `Expected high purity score, got ${report.purityScore}`);
    assert.equal(report.purityGrade, 'excellent');
    assert.equal(report.dnsLeak.status, 'safe');
    assert.equal(report.reputation.dnsblListed, 0);
    assert.equal(report.domesticDirectExit.ip, '114.114.114.114');

    // Verify proxy routing was honored on target queries while domestic comparison used direct (usingProxy: false)
    const ipApiReq = r.httpState.requests.find(req => req.url.includes('ip-api.com/json/203.0.113.88'));
    assert.equal(ipApiReq.options.usingProxy.host, '127.0.0.1');
    assert.equal(ipApiReq.options.usingProxy.port, 7890);
    const domesticReq = r.httpState.requests.find(req => req.url.includes('myip.ipip.net/json'));
    assert.equal(domesticReq.options.usingProxy, false);

    // Verify Dashboard outboundIpInfo synced automatically
    assert.equal(r.store.outboundIpInfo.ip, '203.0.113.88');
    assert.equal(r.store.outboundIpInfo.qualityScore, report.purityScore);
    assert.equal(r.store.outboundIpInfo.qualityLevel, 'good');

    // Verify masked share report hides full IP and includes reference-only disclaimer
    const md = Svc.buildShareReportText(report, 'zh_CN', true);
    assert.ok(md.includes('203.0.*.*'));
    assert.ok(!md.includes('203.0.113.88'));
    assert.ok(md.includes('仅供参考'));

    // 3. Custom IP DNSBL hit check
    const customRep = await r.store.runIpPurityCheckAsync('custom', '198.51.100.99');
    assert.equal(customRep.phase, 'completed');
    assert.equal(customRep.reputation.dnsblListed, 1);
    assert.equal(customRep.reputation.listedZones[0].label, 'SpamCop');
  } finally { r.dispose(); }
});

test('IpPurityService hard-aborts stalled HTTP/TCP endpoints and never hangs at 24%', async () => {
  const progressLog = [];
  const r = runtime({
    loaded: true,
    realTimers: true,
    vpnHooks: {
      // Simulate blackholed TCP sockets that never resolve or emit error
      tcpConnect: () => new Promise(() => {}),
      httpHandler: (url) => {
        // Fast primary exit discovery
        if (url.includes('1.0.0.1/cdn-cgi/trace')) {
          return Promise.resolve({ responseCode: 200, result: 'ip=198.51.100.42\nloc=US\ncolo=LAX\n' });
        }
        if (url.includes('ip-api.com/json/198.51.100.42')) {
          return Promise.resolve({
            responseCode: 200,
            result: JSON.stringify({
              status: 'success', query: '198.51.100.42', country: 'United States', countryCode: 'US',
              regionName: 'California', city: 'Los Angeles', isp: 'CloudHost LLC', org: 'CloudHost',
              as: 'AS64500 CloudHost', mobile: false, proxy: false, hosting: true
            })
          });
        }
        // Simulate completely hung / blackholed endpoints (RDAP, Scamalytics, IPv6, Netflix, etc.)
        return new Promise(() => {});
      }
    }
  });
  try {
    r.IpPurityService.timeoutScale = 0.08;
    r.store.isRunning = true;
    r.store.mixedPort = 7890;
    const svc = r.IpPurityService.getInstance();
    const onProgress = rep => { progressLog.push(rep.progressPercent); };
    svc.subscribe(onProgress);
    const rep = await r.store.runIpPurityCheckAsync('auto');
    svc.unsubscribe(onProgress);
    assert.equal(rep.phase, 'completed');
    assert.equal(rep.progressPercent, 100);
    assert.equal(rep.targetIp, '198.51.100.42');
    assert.equal(rep.lineType, 'DataCenter');
    assert.ok(progressLog.length >= 10, 'Progress must advance incrementally per probe without stalling');
  } finally {
    r.IpPurityService.timeoutScale = 1;
    r.dispose();
  }
});

test('IpPurityService & CoreController extract unified-delay TTFB RTT via performanceTiming instead of multi-MB download time', async () => {
  const netflixUrls = [];
  const r = runtime({
    loaded: true,
    realTimers: true,
    vpnHooks: {
      tcpConnect: () => Promise.resolve('HTTP/1.1 200 Connection established\r\n220 mx.example ESMTP\r\n'),
      httpHandler: async (url) => {
        if (url.includes('1.0.0.1/cdn-cgi/trace')) {
          return {
            responseCode: 200,
            result: 'ip=203.0.113.88\nloc=SG\ncolo=SIN\n',
            performanceTiming: { firstSendTiming: 410.2, firstReceiveTiming: 498.4, totalFinishTiming: 505.0 }
          };
        }
        if (url.includes('chatgpt.com/cdn-cgi/trace')) {
          return {
            responseCode: 200,
            result: 'loc=SG\nip=203.0.113.88\n',
            performanceTiming: { firstSendTiming: 580.0, firstReceiveTiming: 672.3, totalFinishTiming: 680.0 }
          };
        }
        if (url.includes('claude.ai/cdn-cgi/trace')) {
          return {
            responseCode: 200,
            result: 'loc=SG\n',
            performanceTiming: { firstSendTiming: 600.0, firstReceiveTiming: 704.1, totalFinishTiming: 710.0 }
          };
        }
        if (url.includes('netflix.com/title/')) {
          netflixUrls.push(url);
          return {
            responseCode: 200,
            result: '<html>"id":"SG","countryName":"Singapore"</html>',
            performanceTiming: { firstSendTiming: 710.5, firstReceiveTiming: 825.4, totalFinishTiming: 2480.0 }
          };
        }
        if (url.includes('youtube.com/premium')) {
          return {
            responseCode: 200,
            result: '<html>"contentRegion":"SG" ad-free</html>',
            performanceTiming: { firstSendTiming: 690.0, firstReceiveTiming: 798.2, totalFinishTiming: 2310.0 }
          };
        }
        return {
          responseCode: 200,
          result: '{}',
          performanceTiming: { firstSendTiming: 500.0, firstReceiveTiming: 590.0, totalFinishTiming: 1400.0 }
        };
      }
    }
  });
  try {
    assert.equal(
      r.IpPurityService.extractHttpRttMs({ firstSendTiming: 640.2, firstReceiveTiming: 752.4, totalFinishTiming: 2150.0 }, 2160),
      112
    );
    r.store.isRunning = true;
    r.store.mixedPort = 7890;
    r.controller.setVpnTunnelActive(true);
    r.controller.setRuntimeProxyPort(7890);

    const rep = await r.store.runIpPurityCheckAsync('auto');
    assert.equal(rep.phase, 'completed');
    const chatgpt = rep.mediaUnlocks.find(m => m.id === 'chatgpt');
    const claude = rep.mediaUnlocks.find(m => m.id === 'claude');
    const netflix = rep.mediaUnlocks.find(m => m.id === 'netflix');
    const youtube = rep.mediaUnlocks.find(m => m.id === 'youtube');
    assert.equal(chatgpt.delayMs, 92, 'ChatGPT should report trace post-handshake RTT (92ms), not Promise.all wall-clock');
    assert.equal(claude.delayMs, 104, 'Claude should report trace post-handshake RTT (104ms)');
    assert.equal(netflix.delayMs, 115, 'Netflix should report post-handshake TTFB (115ms), not 2480ms HTML body download');
    assert.equal(youtube.delayMs, 108, 'YouTube should report post-handshake TTFB (108ms), not 2310ms HTML body download');
    assert.equal(netflixUrls.length, 1, 'Netflix full-unlock fast path should skip second 900KB request');

    const srvProbe = await r.controller.probeSingleServiceUrl('youtube', 'https://www.youtube.com');
    assert.equal(srvProbe.delay, 90, 'Dashboard service probe should also report post-handshake RTT');
  } finally { r.dispose(); }
});

test('KeepAlive specialScenario: falls back from unsupported dialog to banner auth and supports live upgrade from dataTransfer', async () => {
  let extension;
  let dialogAuthOutcome = 0; // NOT_SUPPORTED (e.g. CreateUIExtension unavailable during VPN dialog transition)
  let bannerAuthOutcome = 1; // NOT_DETERMINED initially
  let storedAuthState = 1;
  const r = runtime({
    loaded: true,
    realTimers: true,
    vpnHooks: {
      specialScenarioPermission: true,
      checkSpecialScenarioAuthResult: () => storedAuthState,
      requestAuthFromUserByDialog: (_ctx, cb) => {
        cb(dialogAuthOutcome);
      },
      requestAuthFromUser: (_ctx, cb) => {
        cb(bannerAuthOutcome);
      },
      onStartAbility: () => { extension = new r.LexiVpnExtension(); extension.onCreate(); },
      onStopAbility: () => { if (extension) extension.onDestroy(); }
    }
  });
  try {
    await r.store.addNewProfile('特殊场景升级测试', '', 'file', fixture);
    r.httpState.response.result = JSON.stringify({ version: 'mihomo-test', mode: 'rule', uploadTotal: 2048, downloadTotal: 4096, connections: [] });

    // 1. Idle preflight activation when dialog returns NOT_SUPPORTED (0) but banner grants GRANTED_ALWAYS (4)
    bannerAuthOutcome = 4;
    const preflightRes = await r.store.activateSpecialScenarioKeepAliveAsync();
    assert.equal(preflightRes.ok, true);
    assert.deepEqual(Array.from(r.vpnState.authPrompts), ['dialog', 'banner']);
    assert.equal(r.vpnState.keepAliveStarts.length, 1);
    assert.equal(r.vpnState.keepAliveStarts[0].combinedTaskNotification, false);
    assert.equal(r.vpnState.keepAliveStarts[0].continuousTaskId, -1);
    assert.deepEqual(r.vpnState.keepAliveStoppedIds, [92], 'Idle preflight must stop temporary verification task immediately');

    // 2. Simulate VPN initially falling back to dataTransfer (when neither dialog nor banner confirmed yet),
    //    then user taps "授权并切换为特殊场景保活" while VPN is running -> must live-upgrade to specialScenario!
    r.vpnState.authPrompts.length = 0;
    storedAuthState = 1;
    bannerAuthOutcome = 1;
    assert.equal(await r.store.toggleRunningAsync(), true);
    assert.equal(r.BackgroundKeepAlive.getActiveMode(), 'dataTransfer');
    assert.equal(r.BackgroundKeepAlive.getLastStatus(), 'running:dataTransfer');

    // User now grants via banner on manual activation button
    bannerAuthOutcome = 4;
    storedAuthState = 1;
    const upgradeRes = await r.store.activateSpecialScenarioKeepAliveAsync();
    assert.equal(upgradeRes.ok, true);
    assert.equal(upgradeRes.activeMode, 'specialScenario');
    assert.equal(r.BackgroundKeepAlive.getActiveMode(), 'specialScenario');
    assert.equal(r.BackgroundKeepAlive.getLastStatus(), 'running:specialScenario');
    assert.ok(r.vpnState.keepAliveStoppedIds.includes(91), 'Old dataTransfer continuous task must be stopped on upgrade');

    await r.store.toggleRunningAsync();
    assert.equal(r.BackgroundKeepAlive.getActiveMode(), 'none');
  } finally { r.dispose(); }
});

test('False-timeout resilience: realistic SSR readTimeouts, 32-char EDNS, OpenAI iOS mobile API, Claude JA3 403 tolerance, mixed-port precedence, and HEAD->GET / system-TUN fallback', async () => {
  const ednsUrls = [];
  const ssrReadTimeouts = {};
  let sawOpenAiMobileStatusUrl = false;
  let transientGeminiFailures = 0;

  const r = runtime({
    loaded: true,
    realTimers: true,
    vpnHooks: {
      tcpConnect: () => Promise.resolve('220 mx.example ESMTP\r\n'),
      httpHandler: async (url, options) => {
        // Simulate stale/unreachable local HTTP proxy port 7899 while system VPN TUN (usingProxy === false) works
        if (options && options.usingProxy && typeof options.usingProxy === 'object' && options.usingProxy.port === 7899) {
          throw new Error('ECONNREFUSED 127.0.0.1:7899');
        }
        // Simulate CDN dropping HEAD requests while accepting GET
        if (options && options.method === 'HEAD' && url.includes('netflix.com')) {
          throw new Error('HEAD reset by CDN');
        }
        if (url.includes('.edns.ip-api.com/json')) {
          ednsUrls.push(url);
          const subMatch = url.match(/^https?:\/\/([a-z0-9]+)\.edns\.ip-api\.com\/json$/);
          if (!subMatch || subMatch[1].length !== 32) {
            return { responseCode: 404, result: 'Not Found' };
          }
          return {
            responseCode: 200,
            result: JSON.stringify({ dns: { ip: '172.253.2.1', geo: 'United States - Google' } })
          };
        }
        if (url.includes('1.0.0.1/cdn-cgi/trace')) {
          return {
            responseCode: 200,
            result: 'ip=203.0.113.77\nloc=US\ncolo=SJC\n',
            performanceTiming: { firstSendTiming: 200, firstReceiveTiming: 285, totalFinishTiming: 295 }
          };
        }
        if (url.includes('ip-api.com/json')) {
          return {
            responseCode: 200,
            result: JSON.stringify({
              status: 'success', query: '203.0.113.77', country: 'United States', countryCode: 'US',
              regionName: 'California', city: 'San Jose', isp: 'ISP Corp', org: 'ISP Corp',
              as: 'AS64511 ISP Corp', mobile: false, proxy: false, hosting: false
            }),
            performanceTiming: { firstSendTiming: 210, firstReceiveTiming: 300, totalFinishTiming: 320 }
          };
        }
        if (url.includes('chatgpt.com/cdn-cgi/trace')) {
          return {
            responseCode: 200,
            result: 'loc=US\nip=203.0.113.77\n',
            performanceTiming: { firstSendTiming: 300, firstReceiveTiming: 388, totalFinishTiming: 395 }
          };
        }
        if (url.includes('api.openai.com/compliance/cookie_requirements')) {
          return { responseCode: 200, result: '{"needs_cookie_consent":false}' };
        }
        if (url.includes('ios.chat.openai.com/public-api/mobile/server_status/v1')) {
          sawOpenAiMobileStatusUrl = true;
          return { responseCode: 200, result: '{"status":"normal"}' };
        }
        if (url.includes('claude.ai/cdn-cgi/trace')) {
          return {
            responseCode: 200,
            result: 'loc=US\n',
            performanceTiming: { firstSendTiming: 310, firstReceiveTiming: 402, totalFinishTiming: 410 }
          };
        }
        if (url === 'https://claude.ai/') {
          // Simulate Cloudflare non-browser JA3 403 challenge without region ban
          return { responseCode: 403, result: '<html><title>Just a moment...</title></html>' };
        }
        if (url.includes('gemini.google.com')) {
          ssrReadTimeouts.gemini = options.readTimeout;
          if (transientGeminiFailures === 0) {
            transientGeminiFailures += 1;
            throw new Error('Transient TLS reset');
          }
          return {
            responseCode: 200,
            result: '<html>["US","en"]</html>',
            performanceTiming: { firstSendTiming: 400, firstReceiveTiming: 495, totalFinishTiming: 3400 }
          };
        }
        if (url.includes('netflix.com/title/')) {
          ssrReadTimeouts.netflix = options.readTimeout;
          return {
            responseCode: 200,
            result: '<html>"id":"US","countryName":"United States"</html>',
            performanceTiming: { firstSendTiming: 500, firstReceiveTiming: 610, totalFinishTiming: 3900 }
          };
        }
        if (url.includes('disneyplus.com')) {
          ssrReadTimeouts.disney = options.readTimeout;
          return {
            responseCode: 200,
            result: '<html><link rel="manifest" href="https://www.disneyplus.com/manifest.json"/><a href="https://www.disneyplus.com/en-us">Home</a><!-- asset_unavailable_fallback --></html>',
            performanceTiming: { firstSendTiming: 450, firstReceiveTiming: 560, totalFinishTiming: 3800 }
          };
        }
        if (url.includes('youtube.com/premium')) {
          ssrReadTimeouts.youtube = options.readTimeout;
          return {
            responseCode: 200,
            result: '<html>"contentRegion":"US" ad-free</html>',
            performanceTiming: { firstSendTiming: 420, firstReceiveTiming: 515, totalFinishTiming: 3250 }
          };
        }
        if (url.includes('primevideo.com')) {
          ssrReadTimeouts.primevideo = options.readTimeout;
          return {
            responseCode: 200,
            result: '<html>"currentTerritory":"US"</html>',
            performanceTiming: { firstSendTiming: 480, firstReceiveTiming: 590, totalFinishTiming: 5100 }
          };
        }
        if (url.includes('open.spotify.com')) {
          ssrReadTimeouts.spotify = options.readTimeout;
          return {
            responseCode: 200,
            result: '<html>{"userCountry":"US"}</html>',
            performanceTiming: { firstSendTiming: 390, firstReceiveTiming: 480, totalFinishTiming: 2800 }
          };
        }
        if (url.includes('tiktok.com')) {
          ssrReadTimeouts.tiktok = options.readTimeout;
          return {
            responseCode: 200,
            result: '<html>{"region":"US"}</html>',
            performanceTiming: { firstSendTiming: 410, firstReceiveTiming: 505, totalFinishTiming: 3100 }
          };
        }
        if (url.includes('reddit.com')) {
          return {
            responseCode: 200,
            result: '<shreddit-app country="US"></shreddit-app>',
            performanceTiming: { firstSendTiming: 360, firstReceiveTiming: 450, totalFinishTiming: 2700 }
          };
        }
        return {
          responseCode: 200,
          result: '{}',
          performanceTiming: { firstSendTiming: 300, firstReceiveTiming: 380, totalFinishTiming: 900 }
        };
      }
    }
  });
  try {
    // 1. mixed-port must never be clobbered by a later top-level port:
    const parsedPorts = r.parser.parseYaml(
      'mixed-port: 10808\nport: 7890\nproxies:\n  - { name: US, type: ss, server: 1.2.3.4, port: 443, cipher: aes-128-gcm, password: pwd }\n'
    );
    assert.equal(parsedPorts.valid, true);
    assert.equal(parsedPorts.mixedPort, 10808);

    // 2. Run full IP purity check when configured port 7899 fails -> must seamlessly fall back to system VPN TUN (usingProxy: false)
    r.controller.setVpnTunnelActive(true);
    r.controller.setRuntimeProxyPort(7899);
    r.controller.setSystemTunFallbackAllowed(true);
    const rep = await r.IpPurityService.getInstance().runFullCheckAsync({
      channel: 'proxy',
      isVpnRunning: true,
      mixedPort: 7899,
      activeNodeName: 'US-Node',
      canFallbackToSystemTun: true
    });
    assert.equal(rep.phase, 'completed');
    assert.equal(rep.targetIp, '203.0.113.77');

    // Verify every media service succeeded as unlocked (no false timeouts, no manifest/JA3 false positives)
    for (const id of ['chatgpt', 'claude', 'gemini', 'google_captcha', 'netflix', 'youtube', 'tiktok', 'disney', 'primevideo', 'spotify', 'reddit']) {
      const item = rep.mediaUnlocks.find(m => m.id === id);
      assert.equal(item.status, 'unlocked', `Expected ${id} to be unlocked, got ${item.status} (${item.detailCode})`);
    }
    assert.equal(sawOpenAiMobileStatusUrl, true, 'ChatGPT check must probe /public-api/mobile/server_status/v1');
    assert.equal(rep.mediaUnlocks.find(m => m.id === 'disney').regionCode, 'US', 'Disney+ must parse /en-us instead of /manifest');
    assert.equal(rep.mediaUnlocks.find(m => m.id === 'gemini').delayMs, 95, 'Gemini retry must preserve accurate TTFB RTT');

    // Verify SSR readTimeouts are >= 9500ms so 3-5.3s HTML downloads are never killed by CURLOPT_TIMEOUT_MS
    for (const [srv, rt] of Object.entries(ssrReadTimeouts)) {
      assert.ok(rt >= 9500, `Expected ${srv} readTimeout >= 9500ms, got ${rt}ms`);
    }

    // Verify edns.ip-api.com subdomain length is strictly 32 chars and DNS leak succeeded
    assert.ok(ednsUrls.length >= 2);
    for (const u of ednsUrls) {
      assert.match(u, /^https?:\/\/[a-z0-9]{32}\.edns\.ip-api\.com\/json$/);
    }
    assert.equal(rep.dnsLeak.resolvers.length, 1);
    assert.equal(rep.dnsLeak.resolvers[0].ip, '172.253.2.1');

    // 3. Dashboard service probe & outbound IP probe must also recover via HEAD->GET + system-TUN fallback
    const netflixProbe = await r.controller.probeSingleServiceUrl('netflix', 'https://www.netflix.com/favicon.ico');
    assert.equal(netflixProbe.status, 'available');
    const outboundIp = await r.controller.probeOutboundIpInfo();
    assert.equal(outboundIp.ip, '203.0.113.77');
  } finally { r.dispose(); }
});

test('Attribution & Risk Factors: ARIN RDAP vCard parsing, ip.guide fallback, ipquery/proxycheck/IPPure, IP.SB browser UA, and stripped ipapi.is handling', async () => {
  const seenIpSbUserAgents = [];
  let scamAvailable = false;
  let rdapReturnsNoCountry = false;
  let ipPureIp = '128.241.19.124';

  const r = runtime({
    loaded: true,
    realTimers: true,
    vpnHooks: {
      tcpConnect: () => Promise.resolve('220 mx.example ESMTP\r\n'),
      httpHandler: async (url, options) => {
        if (url.includes('1.0.0.1/cdn-cgi/trace')) {
          return { responseCode: 200, result: 'ip=128.241.19.124\nloc=US\ncolo=LAX\n' };
        }
        if (url.includes('ip-api.com/json/128.241.19.124')) {
          return {
            responseCode: 200,
            result: JSON.stringify({
              status: 'success', query: '128.241.19.124', country: 'United States', countryCode: 'US',
              regionName: 'California', city: 'Los Angeles', isp: 'NTT America, Inc.', org: 'NTT America',
              as: 'AS2914 NTT America, Inc.', mobile: false, proxy: false, hosting: false
            })
          };
        }
        if (url.includes('api.ip.sb/geoip')) {
          const ua = String(options?.header?.['User-Agent'] ?? '');
          seenIpSbUserAgents.push(ua);
          if (ua.toLowerCase().includes('curl/')) {
            return { responseCode: 403, result: '<html>403 Forbidden</html>' };
          }
          return {
            responseCode: 200,
            result: JSON.stringify({
              ip: '128.241.19.124', country_code: 'US', country: 'United States',
              asn: 2914, isp: 'NTT America', asn_organization: 'NTT America, Inc.'
            })
          };
        }
        if (url.includes('api.ipapi.is/?q=')) {
          // Simulate current stripped free-tier response (no risk booleans, no location.country_code)
          return {
            responseCode: 200,
            result: JSON.stringify({
              ip: '128.241.19.124',
              hostname: null,
              is_bogon: false,
              company: 'NTT America, Inc.',
              asn: 'AS2914 NTT America, Inc.',
              city: 'Los Angeles',
              region: 'California',
              country: 'United States',
              docs: 'https://ipapi.is/free-tier.html?ref=api'
            })
          };
        }
        if (url.includes('api.ipquery.io/128.241.19.124')) {
          return {
            responseCode: 200,
            result: JSON.stringify({
              ip: '128.241.19.124',
              isp: { asn: 'AS2914', org: 'NTT America, Inc.', isp: 'NTT America, Inc.' },
              location: { country: 'United States', country_code: 'US', city: 'Los Angeles', state: 'California', timezone: 'America/Los_Angeles' },
              risk: { is_mobile: false, is_vpn: false, is_tor: false, is_proxy: true, is_datacenter: false, risk_score: 42 }
            })
          };
        }
        if (url.includes('proxycheck.io/v2/128.241.19.124')) {
          return {
            responseCode: 200,
            result: JSON.stringify({
              status: 'ok',
              '128.241.19.124': {
                asn: 'AS2914', provider: 'NTT America, Inc.', organisation: 'NTT Communications',
                country: 'United States', isocode: 'US', region: 'California', city: 'Los Angeles',
                proxy: 'no', type: 'Residential', risk: 15
              }
            })
          };
        }
        if (url.includes('my.ippure.com/v1/info')) {
          return {
            responseCode: 200,
            result: JSON.stringify({
              ip: ipPureIp, asn: 2914, asOrganization: 'NTT DATA',
              country: 'United States', countryCode: 'US', region: 'California', city: 'Los Angeles',
              fraudScore: 28, isResidential: false, isBroadcast: false
            })
          };
        }
        if (url.includes('scamalytics.com/ip/128.241.19.124')) {
          if (!scamAvailable) {
            return { responseCode: 503, result: 'Service Unavailable' };
          }
          return {
            responseCode: 200,
            result: '<html><pre>{"score":"11","is_blacklisted_external":false}</pre><table>' +
              '<tr><th>Country Code</th><td>US</td></tr>' +
              '<tr><th>ASN</th><td><a>2914</a></td></tr>' +
              '<tr><th>Datacenter</th><td><div class="risk yes">Yes</div></td></tr>' +
              '<tr><th>IPsum</th><td><div class="risk yes">Yes</div></td></tr>' +
              '<tr><th>Residential Proxy</th><td><div class="risk no">No</div></td></tr>' +
              '<tr><th>Anonymizing VPN</th><td><div class="risk no">No</div></td></tr>' +
              '<tr><th>Tor Exit Node</th><td><div class="risk no">No</div></td></tr>' +
              '<tr><th>Search Engine Robot</th><td><div class="risk no">No</div></td></tr>' +
              '<tr><th>Firehol</th><td><div class="risk no">No</div></td></tr>' +
              '<tr><th>IP2ProxyLite</th><td><div class="risk no">No</div></td></tr>' +
              '<tr><th>Spamhaus</th><td><div class="risk no">No</div></td></tr>' +
              '<tr><th>X4Bnet Spambot</th><td><div class="risk no">No</div></td></tr>' +
              '</table></html>'
          };
        }
        if (url.includes('rdap.arin.net/registry/ip/128.241.19.124')) {
          if (rdapReturnsNoCountry) {
            return { responseCode: 200, result: JSON.stringify({ name: 'NO-COUNTRY-NET' }) };
          }
          return {
            responseCode: 200,
            result: JSON.stringify({
              name: 'NTTA-128-241',
              entities: [
                {
                  roles: ['registrant'],
                  vcardArray: ['vcard', [
                    ['adr', { label: '15809 Bear Creek Pkwy\nRedmond\nWA\n98052\nUnited States' }, 'text', ['', '', '', '', '', '', '']]
                  ]]
                }
              ]
            })
          };
        }
        if (url.includes('rdap.apnic.net') || url.includes('rdap.db.ripe.net')) {
          return { responseCode: 404, result: '{}' };
        }
        if (url.includes('ip.guide/128.241.19.124')) {
          return {
            responseCode: 200,
            result: JSON.stringify({
              network: { autonomous_system: { asn: 2914, country: 'HK', rir: 'APNIC' } }
            })
          };
        }
        if (url.includes('ipwho.is/128.241.19.124')) {
          return {
            responseCode: 200,
            result: JSON.stringify({
              success: true, ip: '128.241.19.124', country: 'United States', country_code: 'US',
              connection: { asn: 2914, isp: 'NTT America, Inc.', org: 'NTT America, Inc.', type: 'isp', rir: 'arin' }
            })
          };
        }
        return { responseCode: 200, result: '{}' };
      }
    }
  });

  try {
    const Svc = r.IpPurityService;
    // Unit checks for new RDAP / country helpers
    assert.equal(Svc.countryNameToIso('United States of America'), 'US');
    assert.equal(Svc.countryNameToIso('Hong Kong SAR'), 'HK');
    assert.equal(Svc.countryNameToIso('de'), 'DE');
    assert.equal(Svc.parseRdapCountry({
      entities: [{ roles: ['registrant'], vcardArray: ['vcard', [['adr', { label: '1600 Amphitheatre\nMountain View\nCA\nUnited States' }, 'text', ['', '', '', '', '', '', '']]]] }]
    }), 'US');
    assert.equal(Svc.evaluateNativeStatus('US', '', ['US', 'US'], 'broadcast').nativeKind, 'broadcast');
    assert.equal(Svc.evaluateNativeStatus('US', '', ['US', 'US'], 'native').nativeKind, 'native');

    // Run 1: Scamalytics down, ARIN RDAP omits top-level country (uses registrant vCard!)
    const rep1 = await Svc.getInstance().runFullCheckAsync({
      channel: 'direct', isVpnRunning: false, mixedPort: 0, activeNodeName: ''
    });
    assert.equal(rep1.phase, 'completed');
    assert.equal(rep1.registeredCountryCode, 'US');
    assert.equal(rep1.netblockName, 'NTTA-128-241');
    assert.equal(rep1.nativeKind, 'native');
    assert.equal(rep1.factorProxy, true, 'ipquery.io is_proxy=true must trigger Proxy risk factor');
    assert.equal(rep1.factorServer, true, 'IPPure isResidential=false must flag server/IDC');
    assert.equal(rep1.fraudScore, 28, 'IPPure fraudScore should populate hero bar when Scamalytics is unavailable');
    assert.equal(rep1.fraudScoreSource, 'IPPure');
    assert.ok(seenIpSbUserAgents.length > 0 && seenIpSbUserAgents.every(ua => !ua.toLowerCase().includes('curl/')), 'api.ip.sb must use browser UA to avoid 403');
    assert.ok(rep1.sourceMatrix.some(row => row.sourceName === 'MaxMind (IP.SB)'), 'MaxMind (IP.SB) row must succeed');
    assert.ok(rep1.sourceMatrix.some(row => row.sourceName === 'ipquery.io' && row.proxy === 'yes'));
    assert.ok(rep1.sourceMatrix.some(row => row.sourceName === 'proxycheck.io' && row.proxy === 'no'));
    assert.ok(rep1.sourceMatrix.some(row => row.sourceName === 'IPPure' && row.server === 'yes'));
    assert.ok(!rep1.sourceMatrix.some(row => row.sourceName === 'ipapi.is'), 'Stripped free-tier ipapi.is row must be omitted when rich risk DBs respond');

    // Run 2: Scamalytics recovers (Datacenter + IPsum), RDAP lacks country (falls back to ip.guide -> HK vs US = broadcast), mismatched IPPure ignored
    scamAvailable = true;
    rdapReturnsNoCountry = true;
    ipPureIp = '9.9.9.9';
    const rep2 = await Svc.getInstance().runFullCheckAsync({
      channel: 'direct', isVpnRunning: false, mixedPort: 0, activeNodeName: ''
    });
    assert.equal(rep2.fraudScore, 11);
    assert.equal(rep2.fraudScoreSource, 'Scamalytics');
    assert.equal(rep2.factorAbuser, true, 'Scamalytics IPsum=Yes must trigger Abuse risk factor');
    assert.ok(rep2.reputation.listedZones.some(z => z.zone === 'ipsum.stamparm'));
    assert.equal(rep2.registeredCountryCode, 'HK', 'ip.guide fallback must supply AS country when RDAP omits country');
    assert.equal(rep2.nativeKind, 'broadcast');
    assert.ok(!rep2.sourceMatrix.some(row => row.sourceName === 'IPPure'), 'Mismatched IPPure exit IP must never pollute report');
  } finally { r.dispose(); }
});

test('Real-device polish: deduplicated region/city, Disney+ skypeuripreview false-positive fix, SMTP close fail-fast, and IPIP Chinese country code', async () => {
  const closeRegistered = [];
  const r = runtime({
    loaded: true,
    realTimers: true,
    vpnHooks: {
      httpHandler: async (url) => {
        if (url.includes('ip-api.com/json/')) {
          return {
            responseCode: 200,
            result: JSON.stringify({
              status: 'success', query: '128.241.19.124', country: 'United States', countryCode: 'US',
              regionName: 'California', city: 'Los Angeles', isp: 'NTT America, Inc.', org: 'NTT America',
              as: 'AS2914 NTT America, Inc.', mobile: false, proxy: false, hosting: false
            })
          };
        }
        if (url.includes('myip.ipip.net/json')) {
          return {
            responseCode: 200,
            result: JSON.stringify({ ret: 'ok', data: { ip: '128.241.19.124', location: ['美国', '加利福尼亚州', '洛杉矶', '', 'ntt.com'] } })
          };
        }
        if (url.includes('disneyplus.com')) {
          // Real Disney+ HTML snippet containing "skypeuripreview" and "region":"us"
          return {
            responseCode: 200,
            result: '<html><script>const bots={teamsbot:"skypeuripreview"};const cfg={"region":"us"};</script></html>'
          };
        }
        return { responseCode: 200, result: '{}' };
      },
      tcpConnect: () => {
        closeRegistered.push(true);
        return Promise.reject(new Error('peer closed'));
      }
    }
  });
  try {
    const rep = await r.IpPurityService.getInstance().runFullCheckAsync({
      channel: 'proxy', isVpnRunning: true, mixedPort: 7890, activeNodeName: 'US-Node'
    });
    assert.equal(rep.region, 'California', 'Region seed must not fold city into region string');
    assert.equal(rep.city, 'Los Angeles');
    assert.equal(rep.domesticDirectExit.countryCode, 'US', 'IPIP.net Chinese country name must map to ISO code');
    const disney = rep.mediaUnlocks.find(m => m.id === 'disney');
    assert.equal(disney.status, 'unlocked', 'skypeuripreview must never trigger Disney+ preview_region');
    assert.equal(disney.regionCode, 'US', 'Disney+ must extract "region":"us"');
    assert.ok(closeRegistered.length >= 6, 'SMTP sockets must probe cleanly');
  } finally { r.dispose(); }
});

require('./tests/connections.cjs')(test, runtime);
require('./tests/traffic.cjs')(test, runtime);
require('./tests/dashboard.cjs')(test, runtime);
require('./tests/providers.cjs')(test, runtime);
require('./tests/file-writes.cjs')(test, runtime, buildTestMmdbBuffer);
require('./tests/backup-review.cjs')(test, runtime);
require('./tests/rules.cjs')(test, runtime);
require('./tests/subscription-review.cjs')(test, runtime);
require('./tests/subscription-headers.cjs')(test, runtime);
require('./tests/subscription-updates.cjs')(test, runtime);
require('./tests/profile-versions.cjs')(test, runtime);
require('./tests/node-edits.cjs')(test, runtime);
require('./tests/profile-startup.cjs')(test, runtime);
require('./tests/proxy-choice.cjs')(test, runtime);
require('./tests/proxy-catalog.cjs')(test, runtime);
require('./tests/profile-activation.cjs')(test, runtime);
require('./tests/saved-choices.cjs')(test, runtime);
require('./tests/profile-input.cjs')(test, runtime);
require('./tests/subscription-imports.cjs')(test, runtime);
require('./tests/chain-plans.cjs')(test, runtime);
require('./tests/yaml-editor.cjs')(test, runtime);
require('./tests/proxy-delay.cjs')(test, runtime);
require('./tests/overrides.cjs')(test, runtime);
require('./tests/dns.cjs')(test, runtime);
require('./tests/logs.cjs')(test, runtime);

(async () => {
  // A pending Promise alone does not keep Node running. A test that never
  // resolves must not turn a partial run into a successful process exit.
  process.exitCode = 1;
  let failed = 0;
  const filter = process.argv.find(arg => arg.startsWith('--filter='))?.slice('--filter='.length);
  const selected = filter ? cases.filter(c => c.name.includes(filter)) : cases;
  if (selected.length === 0) throw new Error('No tests matched ' + filter);
  for (const { name, fn } of selected) {
    try { await fn(); console.log('PASS ' + name); }
    catch (error) { failed++; console.error('FAIL ' + name + '\n' + error.stack); }
  }
  const native = selected.some(c => c.name.startsWith('Native ') || c.name.startsWith('Node edits: mihomo reads'));
  console.log(`${selected.length - failed}/${selected.length} passed (host logic${native ? " and offline Go core checks" : ""}; system networking is mocked)`);
  process.exitCode = failed ? 1 : 0;
})();
