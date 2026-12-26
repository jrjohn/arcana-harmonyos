/**
 * Stand-ins for the HarmonyOS kits used by the user store, for tests that run without a device.
 *
 * - relationalStore runs the app's real SQL on SQLite (sql.js, WebAssembly).
 * - preferences keeps memory and "disk" apart: only flush() makes a change survive a restart.
 * - huks does real AES-256-GCM and follows the documented contract: encryption returns
 *   ciphertext + 16-byte tag, decryption needs the tag as HUKS_TAG_AE_TAG.
 * - hilog keeps every line in device().logLines; http answers with device().respond.
 * - connection reports device().online and the changes made with device().setOnline().
 *
 * What they cannot show: whether a real device accepts the same calls.
 *
 * State lives on globalThis so it survives jest.resetModules(), which tests use as "app restart".
 */
'use strict';

const { createCipheriv, createDecipheriv, randomBytes } = require('node:crypto');
const initSqlJs = require('sql.js');

class Device {
  disk = new Map();
  memory = new Map();
  databases = new Map();
  keys = new Map();
  sessions = new Map();
  nextHandle = 1;
  /** Operations performed since the last restart, e.g. 'sql:INSERT', 'prefs:flush', 'huks:encrypt' */
  log = [];
  /** Everything the app wrote to hilog, across restarts */
  logLines = [];
  /** The server: receives (url, options), returns { status, body } (or a promise) or throws */
  respond = () => { throw new Error('no server'); };
  /** Whether the system reports a network */
  online = true;
  networkHandlers = [];

  /** @param notify false: the system reports nothing, the app has to ask */
  setOnline(online, notify = true) {
    this.online = online;
    if (!notify) return;
    const event = online ? 'netAvailable' : 'netLost';
    this.networkHandlers.filter(([name]) => name === event).forEach(([, handler]) => handler());
  }

  /** Called before every operation; throw to make it fail */
  onOperation = () => undefined;

  step(name) {
    this.log.push(name);
    this.onOperation(name, this.log.length - 1);
  }

  /** The process is gone: unflushed preferences are lost, files and keys stay */
  restart() {
    this.memory.clear();
    this.sessions.clear();
    this.networkHandlers = [];
    this.log = [];
    this.onOperation = () => undefined;
  }
}

const holder = globalThis;

function device() {
  holder.__device ??= new Device();
  return holder.__device;
}

function resetDevice() {
  holder.__device = new Device();
  return holder.__device;
}

/** All rows of a query, read behind the app's back */
function rawRows(sql) {
  const db = device().databases.get('arcana.db');
  return db ? (db.exec(sql)[0]?.values ?? []) : [];
}

// ===== @kit.ArkData =====

const preferences = {
  async getPreferences(_context, name) {
    const d = device();
    d.step('prefs:open');
    if (!d.memory.has(name)) {
      d.memory.set(name, new Map(d.disk.get(name) ?? []));
    }
    const data = d.memory.get(name);
    return {
      async get(key, fallback) { return data.has(key) ? data.get(key) : fallback; },
      async put(key, value) { data.set(key, value); },
      async delete(key) { data.delete(key); },
      async clear() { data.clear(); },
      async flush() { d.step('prefs:flush'); d.disk.set(name, new Map(data)); },
    };
  },
};

function resultSet(rows) {
  let row = -1;
  let closed = false;
  const cell = (i) => {
    if (closed) throw new Error('ResultSet is closed');
    return rows[row][i];
  };
  return {
    goToFirstRow() { row = 0; return rows.length > 0; },
    goToNextRow() { row += 1; return row < rows.length; },
    getLong: (i) => Number(cell(i)),
    getString: (i) => String(cell(i)),
    isColumnNull: (i) => cell(i) === null,
    close() { closed = true; },
  };
}

const relationalStore = {
  SecurityLevel: { S1: 1, S2: 2, S3: 3, S4: 4 },
  async getRdbStore(_context, config) {
    const d = device();
    d.step('sql:open');
    if (!d.databases.has(config.name)) {
      const SQL = await initSqlJs();
      d.databases.set(config.name, new SQL.Database());
    }
    const db = d.databases.get(config.name);
    const bind = (args) => {
      if (args.includes(undefined)) throw new Error('undefined is not a ValueType');
      return args;
    };
    return {
      get version() { return Number(db.exec('PRAGMA user_version')[0].values[0][0]); },
      set version(v) { d.step('sql:version'); db.run(`PRAGMA user_version = ${v}`); },
      async executeSql(sql, args = []) {
        d.step(`sql:${sql.trim().split(/\s+/)[0]}`);
        db.run(sql, bind(args));
      },
      async querySql(sql, args = []) {
        d.step('sql:SELECT');
        const statement = db.prepare(sql, bind(args));
        const rows = [];
        while (statement.step()) rows.push(statement.get());
        statement.free();
        return resultSet(rows);
      },
    };
  },
};

// ===== @kit.UniversalKeystoreKit =====

/** Enum members stand for themselves; purposes are bit flags because the app combines them */
const names = () => new Proxy({}, { get: (_t, name) => String(name) });

const huks = {
  HuksTag: names(),
  HuksKeyAlg: names(),
  HuksKeySize: names(),
  HuksCipherMode: names(),
  HuksKeyPadding: names(),
  HuksKeyPurpose: { HUKS_KEY_PURPOSE_ENCRYPT: 1, HUKS_KEY_PURPOSE_DECRYPT: 2 },
  async hasKeyItem(alias) { return device().keys.has(alias); },
  async generateKeyItem(alias) {
    device().step('huks:generateKey');
    device().keys.set(alias, randomBytes(32));
  },
  async initSession(alias) {
    const d = device();
    if (!d.keys.has(alias)) throw new Error('12000011 key does not exist');
    d.sessions.set(d.nextHandle, alias);
    return { handle: d.nextHandle++ };
  },
  async abortSession(handle) { device().sessions.delete(handle); },
  async finishSession(handle, options) {
    const d = device();
    const alias = d.sessions.get(handle);
    if (alias === undefined) throw new Error('12000007 session does not exist');
    const param = (tag) => options.properties.find((p) => p.tag === tag)?.value;
    const bytes = (tag) => {
      const value = param(tag);
      if (!(value instanceof Uint8Array)) throw new Error(`12000002 ${tag} is missing`);
      return value;
    };
    if (param('HUKS_TAG_ALGORITHM') !== 'HUKS_ALG_AES' ||
        param('HUKS_TAG_KEY_SIZE') !== 'HUKS_AES_KEY_SIZE_256' ||
        param('HUKS_TAG_BLOCK_MODE') !== 'HUKS_MODE_GCM' ||
        param('HUKS_TAG_PADDING') !== 'HUKS_PADDING_NONE') {
      throw new Error('12000003 algorithm param is invalid');
    }
    const key = d.keys.get(alias);
    const nonce = bytes('HUKS_TAG_NONCE');
    const aad = bytes('HUKS_TAG_ASSOCIATED_DATA');
    const input = options.inData ?? new Uint8Array();
    let output;
    if (param('HUKS_TAG_PURPOSE') === 1) {
      d.step('huks:encrypt');
      const cipher = createCipheriv('aes-256-gcm', key, nonce).setAAD(aad);
      output = Buffer.concat([cipher.update(input), cipher.final(), cipher.getAuthTag()]);
    } else {
      d.step('huks:decrypt');
      const decipher = createDecipheriv('aes-256-gcm', key, nonce, { authTagLength: 16 }).setAAD(aad);
      decipher.setAuthTag(bytes('HUKS_TAG_AE_TAG'));
      output = Buffer.concat([decipher.update(input), decipher.final()]);
    }
    d.sessions.delete(handle);
    return { outData: new Uint8Array(output) };
  },
};

// ===== @kit.CryptoArchitectureKit, @kit.ArkTS =====

const cryptoFramework = {
  createRandom: () => ({ generateRandomSync: (n) => ({ data: new Uint8Array(randomBytes(n)) }) }),
};

const util = {
  TextEncoder: class { encodeInto(text) { return new Uint8Array(Buffer.from(text, 'utf8')); } },
  TextDecoder: { create: () => ({ decodeToString: (b) => Buffer.from(b).toString('utf8') }) },
  Base64Helper: class {
    encodeToStringSync(b) { return Buffer.from(b).toString('base64'); }
    decodeSync(text) { return new Uint8Array(Buffer.from(text, 'base64')); }
  },
};

// ===== @kit.PerformanceAnalysisKit, @kit.NetworkKit =====

const writeLog = (_domain, tag, format, ...args) => {
  device().logLines.push([tag, format, ...args].map(String).join(' '));
};
const hilog = { debug: writeLog, info: writeLog, warn: writeLog, error: writeLog, fatal: writeLog };

const http = {
  RequestMethod: names(),
  createHttp: () => ({
    async request(url, options) {
      const { status, body } = await device().respond(url, options);
      return { responseCode: status, result: body, header: { 'set-cookie': 'session=server-cookie' } };
    },
    destroy() {},
  }),
};

/** device().setOnline() is what the system tells the app; it says nothing about the server */
const connection = {
  NetBearType: names(),
  NetCap: names(),
  hasDefaultNet: async () => device().online,
  getDefaultNet: async () => ({ netId: 1 }),
  getNetCapabilities: async () => ({ bearerTypes: [], networkCap: [] }),
  createNetConnection: () => ({
    on(event, handler) { device().networkHandlers.push([event, handler]); },
    register(done) { done(); },
    unregister(done) { done(); },
  }),
};

/** One module object for every '@kit.*' import; anything not faked here is the generic no-op mock */
function harmonyKits() {
  // kit-mock.js is the file '@kit.*' maps to, so it is the one being replaced by this mock
  const generic = jest.requireActual('./kit-mock.js');
  const fakes = { preferences, relationalStore, huks, cryptoFramework, util, hilog, http, connection };
  return new Proxy(fakes, {
    get: (target, name) => (typeof name === 'string' && name in target ? target[name] : generic[name]),
  });
}

module.exports = { device, resetDevice, rawRows, harmonyKits };
