// Keeps the save the same on every computer that was given the same sync code.
//
// What travels: coins and everything earned, the room, the characters, your name and the few
// settings that are about the game. What stays: how this computer shows it (mode, sizes, where the
// window sits) and which programs it watches. The save is locked with the code before it leaves
// (sync-code.js); the server (sync-server/) only ever holds something it cannot read.
//
// One rule decides everything: the server gives each save a number (rev) that goes up with every
// write, and a write names the rev it started from. Start from an old one and the server hands
// back the newer save instead; this computer then takes that one, and what it had is set aside in a
// file first (deskmates.before-sync-<time>.json; no file, no taking). Uploads follow a change within
// minutes, so what gives way like that is a few minutes on one of two computers used at once.
//
// The macOS app does the same in mac/Sources/DeskCore/Sync.swift.
const { EventEmitter } = require('events');
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const Code = require('./sync-code');

// Where sync-server runs (DESKMATES_SYNC_URL points somewhere else, for trying things out); empty = this build has no sync.
const SERVER = process.env.DESKMATES_SYNC_URL || 'https://deskmates-sync.sunscargames.workers.dev';

// A build that knows fewer items than another drops the ones it doesn't know from what it takes in
// (store.adopt): a change to the catalog goes with a new layoutVersion, which keeps the two apart.
const TRAVELS = ['userName', 'characters', 'pomodoro', 'reminders', 'appMap', 'timeOfDay', 'weather', 'ambient'];
const QUIET = 20 * 1000; // upload this long after the last change...
const APART = 3 * 60 * 1000; // ...but not more often than this
const LOOK = 10 * 60 * 1000; // ask for news this often
const MAX_BLOB = 400 * 1024; // what the server takes
const KEPT = 5; // set-aside saves to keep
const SENT = 4; // uploads whose answer may have been lost, remembered by fingerprint

const digest = (doc) => crypto.createHash('sha256').update(JSON.stringify(doc)).digest('hex').slice(0, 16);
const isObject = (v) => !!v && typeof v === 'object' && !Array.isArray(v);
// A save this version can take as it is.
const sound = (doc) => isObject(doc) && doc.v === 1 && Number.isInteger(doc.layoutVersion) && isObject(doc.progress) && isObject(doc.settings)
  && Array.isArray(doc.progress.owned) && doc.progress.owned.every((id) => typeof id === 'string') && (doc.room === null || isObject(doc.room));

class Sync extends EventEmitter {
  constructor(store, { server = SERVER, note = () => {} } = {}) {
    super();
    this.store = store;
    this.server = server.replace(/\/+$/, '');
    this.note = note;
    // idle | ok | offline | newer (the other computer's Deskmates is) | full (the save is too big to send)
    this.status = 'idle';
    this.busy = null;
    this.linking = false; // a code is being made or taken up: one at a time
    this.gen = 0; // goes up whenever the link is made, changed for another or dropped: late answers for an old one are ignored
    this.pushTimer = null;
    this.lastPush = 0;
  }

  get available() { return !!this.server && !this.store.test && !this.store.readOnly; }
  get link() { return this.store.settings.sync || null; }
  // For every window: no code in here.
  get state() {
    const l = this.link;
    return { available: this.available, on: !!l, status: l ? this.status : 'idle', at: l?.at || 0 };
  }
  // For the settings page only.
  get code() { return this.link ? Code.pretty(this.link.code) : null; }

  start() {
    if (!this.available) return;
    this.store.on('saved', () => this.changed());
    this.lookTimer = setInterval(() => this.run(), LOOK);
    if (this.link) this.run();
  }

  // Something was saved: upload once things have been quiet for a moment.
  changed() {
    if (!this.link || this.applying) return;
    clearTimeout(this.pushTimer);
    this.pushTimer = setTimeout(() => this.run(), Math.max(QUIET, this.lastPush + APART - Date.now()));
  }

  // The part of the save that travels.
  doc() {
    const s = this.store.settings;
    const settings = {};
    for (const k of TRAVELS) settings[k] = s[k];
    return { v: 1, layoutVersion: s.layoutVersion, progress: this.store.progress, room: this.store.room, settings };
  }

  async call(method, code, query, body) {
    const res = await fetch(`${this.server}/v1/save/${Code.idOf(code)}${query}`, {
      method,
      headers: { authorization: `Bearer ${Code.passOf(code)}`, ...(body ? { 'content-type': 'application/json' } : {}) },
      body: body ? JSON.stringify(body) : undefined,
      signal: AbortSignal.timeout(10000),
    });
    const text = res.status === 304 ? '' : await res.text();
    let data = null;
    try { data = text ? JSON.parse(text) : null; } catch { /* an error page from somewhere in between */ }
    return { status: res.status, data };
  }

  // The link itself: a new one, another one, none. Anything still on its way for the old one is dropped.
  relink(link) {
    this.gen++;
    clearTimeout(this.pushTimer);
    this.applying = true;
    try { this.store.updateSettings({ sync: link }); } finally { this.applying = false; }
  }

  // What this computer remembers about the link it has.
  remember(patch) {
    if (!this.link) return;
    this.applying = true;
    try { this.store.updateSettings({ sync: { ...this.link, ...patch } }); } finally { this.applying = false; }
  }

  setStatus(status) {
    if (status !== this.status) { this.status = status; this.note(`sync: ${status}`); }
    this.emit('state', this.state);
    return status;
  }

  // One round: take what is newer on the server, or put up what changed here. Never two at once.
  // Resolves to how it went: ok | offline | newer | older | full | later | dropped.
  run() {
    if (!this.available || !this.link) return Promise.resolve('idle');
    this.busy ??= this.round(this.gen, 0)
      .catch((err) => { this.note(`sync failed: ${err?.message || err}`); return this.setStatus('offline'); })
      .finally(() => { this.busy = null; });
    return this.busy;
  }

  async round(gen, depth) {
    clearTimeout(this.pushTimer);
    const { code, rev, hash } = this.link;
    const dropped = () => gen !== this.gen; // the link changed while the server was answering
    const doc = this.doc();
    const mine = digest(doc);

    if (mine === hash) {
      const r = await this.call('GET', code, `?have=${rev}`);
      if (dropped()) return 'dropped';
      if (r.status === 304) return this.setStatus('ok');
      if (r.status === 404) return this.again(gen, depth); // the server no longer has it: put this computer's up as a new one
      if (r.status !== 200 || !r.data) throw new Error(`GET ${r.status}`);
      return this.take(gen, depth, r.data);
    }
    const data = Code.seal(code, doc);
    if (data.length > MAX_BLOB) return this.setStatus('full');
    this.lastPush = Date.now();
    // If the answer gets lost, the save found up there next time is known as one of this computer's own.
    this.remember({ sent: [...(this.link.sent || []).filter((h) => h !== mine), mine].slice(-SENT) });
    const r = await this.call('PUT', code, '', { base: rev, data });
    if (dropped()) return 'dropped';
    if (r.status === 200 && Number.isSafeInteger(r.data?.rev)) {
      this.remember({ rev: r.data.rev, hash: mine, sent: [], at: Date.now() });
      return this.setStatus('ok');
    }
    if (r.status === 409 && r.data) return this.take(gen, depth, r.data);
    if (r.status === 404 && rev) return this.again(gen, depth);
    if (r.status === 413) return this.setStatus('full');
    if (r.status === 429) { this.changed(); return 'later'; } // too soon after the last one: again in a while
    throw new Error(`PUT ${r.status}`);
  }

  again(gen, depth) {
    if (depth) throw new Error('the save keeps vanishing');
    this.remember({ rev: 0, hash: '' });
    return this.round(gen, depth + 1);
  }

  // The server holds a save this computer didn't start from.
  take(gen, depth, remote) {
    const { code, sent } = this.link;
    if (!Number.isSafeInteger(remote.rev) || typeof remote.data !== 'string') throw new Error('bad answer');
    const doc = Code.open(code, remote.data);
    const here = this.store.settings.layoutVersion;
    if (!isObject(doc) || doc.v !== 1 || !Number.isInteger(doc.layoutVersion)) throw new Error('not a save');
    if (doc.layoutVersion > here) return this.setStatus('newer'); // made by a newer Deskmates: leave both alone
    if (!sound(doc)) throw new Error('not a save');
    // This computer's own upload, whose answer never arrived: nothing to take, carry on from it.
    const theirs = digest(doc);
    if (!depth && (sent || []).includes(theirs)) {
      this.remember({ rev: remote.rev, hash: theirs, sent: [] });
      return this.round(gen, depth + 1);
    }
    if (doc.layoutVersion < here) {
      // Made by an older Deskmates, which this one cannot bring up to date in place: this computer's
      // save goes up instead (the older one is then told to update), and theirs is kept in a file.
      if (depth || !this.keep('other-computer', doc)) throw new Error('could not keep the older save');
      this.remember({ rev: remote.rev, hash: '' });
      return this.round(gen, depth + 1);
    }
    // Whatever changed here since the last time the two agreed gives way; into a file first.
    const losing = digest(this.doc()) !== this.link.hash;
    if (losing && !this.setAside()) throw new Error('could not set this save aside');
    this.applying = true;
    try { this.store.adopt(doc, TRAVELS); } finally { this.applying = false; }
    this.remember({ rev: remote.rev, hash: digest(this.doc()), sent: [], at: Date.now() });
    this.emit('took', { losing });
    return this.setStatus('ok');
  }

  // A copy of something about to be replaced: deskmates.<name>-<time>.json next to the save. The last few are kept.
  keep(name, content) {
    try {
      const dir = path.dirname(this.store.file);
      const stem = `${path.basename(this.store.file, '.json')}.${name}-`;
      const made = `${stem}${Date.now()}-${crypto.randomBytes(3).toString('hex')}.json`;
      fs.writeFileSync(path.join(dir, made), JSON.stringify(content, null, 2), { flag: 'wx' });
      try { // the copy is made; clearing out older ones is a nicety
        const old = fs.readdirSync(dir).filter((f) => f.startsWith(stem) && f.endsWith('.json') && f !== made).sort().slice(0, 1 - KEPT);
        for (const f of old) fs.rmSync(path.join(dir, f), { force: true });
      } catch (err) { this.note(`sync: could not clear older copies (${name}): ${err.message}`); }
      return true;
    } catch (err) {
      this.note(`sync: could not keep a copy (${name}): ${err.message}`);
      return false;
    }
  }

  setAside() { return this.keep('before-sync', this.store.data); }

  // ---- What the settings page asks for ----

  async settled() { try { await this.busy; } catch { /* its own business */ } }

  // A new code for this computer's save.
  async create() {
    if (!this.available) return { error: '這個版本沒有同步' };
    if (this.linking) return { error: '等一下再試' };
    this.linking = true;
    try { return await this.createNow(); } finally { this.linking = false; }
  }

  async createNow() {
    const gen = this.gen;
    await this.settled();
    if (gen !== this.gen) return { error: '等一下再試' }; // stopped, or linked otherwise, while waiting
    this.relink({ code: Code.create(), rev: 0, hash: '', at: 0 });
    const how = await this.run();
    if (how === 'ok') return { ok: true };
    this.relink(null);
    this.setStatus('idle');
    return { error: how === 'full' ? '存檔太大，同步不了' : '連不上同步伺服器，等一下再試' };
  }

  // A code made on another computer: this computer's save is replaced by that one.
  async join(text) {
    if (!this.available) return { error: '這個版本沒有同步' };
    const code = Code.normalize(text);
    if (!code) return { error: '同步碼是 20 個字，再看一次有沒有打錯' };
    if (this.linking) return { error: '等一下再試' };
    this.linking = true;
    try { return await this.joinNow(code); } finally { this.linking = false; }
  }

  async joinNow(code) {
    const gen = this.gen;
    await this.settled();
    let r;
    try { r = await this.call('GET', code, ''); } catch { return { error: '連不上同步伺服器，等一下再試' }; }
    if (r.status === 404 || r.status === 403) return { error: '找不到這個同步碼' };
    if (r.status !== 200 || !Number.isSafeInteger(r.data?.rev) || typeof r.data.data !== 'string') return { error: '同步伺服器現在怪怪的，等一下再試' };
    let doc;
    try { doc = Code.open(code, r.data.data); } catch { return { error: '這個同步碼打不開那份存檔' }; }
    const here = this.store.settings.layoutVersion;
    if (!isObject(doc) || doc.v !== 1 || !Number.isInteger(doc.layoutVersion)) return { error: '那份存檔讀不懂' };
    if (doc.layoutVersion > here) return { error: '另一台電腦的 Deskmates 比較新，先更新這一台' };
    if (doc.layoutVersion < here) return { error: '另一台電腦的 Deskmates 比較舊，先更新那一台' };
    if (!sound(doc)) return { error: '那份存檔讀不懂' };
    if (gen !== this.gen) return { error: '等一下再試' }; // stopped, or linked otherwise, in the meantime
    if (!this.setAside()) return { error: '這台的存檔備份不了，先不換' };
    this.relink({ code, rev: r.data.rev, hash: '', at: 0 });
    try {
      this.applying = true;
      this.store.adopt(doc, TRAVELS);
    } catch (err) {
      // Part of that save may be in already: better no link than this mix going up under either code.
      this.note(`sync: could not take the save: ${err.message}`);
      this.relink(null);
      this.setStatus('idle');
      return { error: '那份存檔讀不懂' };
    } finally { this.applying = false; }
    this.remember({ hash: digest(this.doc()), at: Date.now() });
    this.setStatus('ok');
    return { ok: true };
  }

  // Stop: this computer keeps what it has, the save on the server stays for the others.
  leave() {
    this.relink(null);
    this.setStatus('idle');
    return { ok: true };
  }

  // On the way out: whatever is under way first, then one last upload if something changed since.
  async stop() {
    clearInterval(this.lookTimer);
    clearTimeout(this.pushTimer);
    if (!this.available || !this.link) return;
    await this.settled();
    this.lastPush = 0;
    await this.run();
  }
}

module.exports = { Sync };
