// Keeps the save the same on every computer that was given the same sync code.
//
// What travels: coins and everything earned, the room, the characters, your name and the few
// settings that are about the game. What stays: how this computer shows it (mode, sizes, where the
// window sits) and which programs it watches. The save is locked with the code before it leaves
// (sync-code.js); the server (sync-server/) only ever holds something it cannot read.
//
// The server gives each save a number (rev) that goes up with every write, and a write names the rev it
// started from. Start from an old one and the server hands back the save it has instead: this computer
// then joins that one with its own (sync-merge.js: what each did since they last agreed) and puts the two
// together up at once. So with two computers on, both keep what they earn, and neither says a word.
//
// Joining needs the save the two last agreed on, so that is remembered with the link (`base`). And it has
// to know which of this computer's uploads the server's save already has in it, or what they brought would
// be counted twice: each upload has a number, and `progress.seen` says how far each computer's have come.
// An upload whose answer never arrived is remembered too (`out`), until the server's save tells.
//
// What cannot be joined, the same room changed on both, is set aside in a file first
// (deskmates.before-sync-<time>.json this computer's, deskmates.other-computer-<time>.json the other's;
// no file, no joining).
//
// The macOS app does the same in mac/Sources/DeskCore/Sync.swift.
const { EventEmitter } = require('events');
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const zlib = require('zlib');
const Code = require('./sync-code');
const { merge } = require('./sync-merge');
const { levelFor, dayKey } = require('./progress');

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
const LATE = 60 * 60 * 1000; // this long since the last trade: worth saying that the other computer's progress is here
const TRIES = 3; // joinings in one round, when others keep getting there first

const digest = (doc) => crypto.createHash('sha256').update(JSON.stringify(doc)).digest('hex').slice(0, 16);
// The save as the link remembers it, on this computer only.
const pack = (doc) => zlib.deflateRawSync(JSON.stringify(doc)).toString('base64');
const unpack = (text) => JSON.parse(zlib.inflateRawSync(Buffer.from(text, 'base64')).toString('utf8'));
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
    // Two saves were just joined; the other one had come to this level at most (index.js: Progress.joined).
    this.joined = () => {};
    // About to take the other save in: anything still on its way into this one (a room edit not written yet)
    // goes in now, so it counts as changed here.
    this.beforeTake = async () => {};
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
  doc() { return this.docOf(this.store); }
  docOf({ progress, room, settings: s }) {
    const settings = {};
    for (const k of TRAVELS) settings[k] = s[k];
    return { v: 1, layoutVersion: this.store.settings.layoutVersion, progress, room, settings };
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

  // What this computer remembers about the link it has:
  //   code       the sync code
  //   me, n      this computer's name in `progress.seen`, and the number of its last upload
  //   rev, hash  the save it last agreed on with the server: its number there, and its fingerprint here
  //   base       { rev, data }: that save itself
  //   out        { n, data }: an upload that got no answer
  //   at         when they last agreed
  remember(patch) {
    if (!this.link) return;
    this.applying = true;
    try { this.store.setSync({ ...this.link, ...patch }); } finally { this.applying = false; }
  }

  // The server's save and this computer's are the same up to here.
  agree(rev, doc) {
    const { code, me, n } = this.link;
    this.applying = true;
    try { this.store.setSync({ code, me, n, rev, hash: digest(doc), base: { rev, data: pack(doc) }, out: null, at: Date.now() }); } finally { this.applying = false; }
  }

  // A save that travelled, as this version would hold it.
  fit(doc) { return this.docOf(this.store.fit(doc, TRAVELS)); }

  // The save `theirs` and this computer's both come from, null if that can't be told.
  baseFor(theirs) {
    const { me, rev, base, out } = this.link;
    const n = theirs.progress.seen?.[me] || 0;
    try {
      if (out && out.n === n) return this.fit(unpack(out.data)); // that upload did arrive
      if (!base || base.rev !== rev) return null;
      const doc = unpack(base.data);
      return (doc.progress.seen?.[me] || 0) === n ? this.fit(doc) : null; // else: an upload this computer knows nothing of
    } catch { return null; }
  }

  setStatus(status) {
    if (status !== this.status) { this.status = status; this.note(`sync: ${status}`); }
    this.emit('state', this.state);
    return status;
  }

  // One round: take in what is new on the server, and put up what changed here. Never two at once.
  // Resolves to how it went: ok | offline | newer | older | full | later | dropped.
  run() {
    if (!this.available || !this.link) return Promise.resolve('idle');
    this.busy ??= this.round(this.gen, 0)
      .catch((err) => { this.note(`sync failed: ${err?.message || err}`); return this.setStatus('offline'); })
      .finally(() => { this.busy = null; });
    return this.busy;
  }

  async round(gen, tries) {
    clearTimeout(this.pushTimer);
    if (!this.link.me) this.remember({ me: crypto.randomBytes(4).toString('hex'), n: 0 });
    const { code, rev, hash, me } = this.link;
    const dropped = () => gen !== this.gen; // the link changed while the server was answering
    const same = digest(this.doc()) === hash;
    // From before this version, and nothing changed since: this is the save they agreed on.
    if (same && this.link.base?.rev !== rev) this.remember({ base: { rev, data: pack(this.doc()) } });

    // Nothing to put up: ask for news. Also when the last upload got no answer, to know whether it arrived.
    if (same || this.link.out) {
      const r = await this.call('GET', code, `?have=${rev}`);
      if (dropped()) return 'dropped';
      if (r.status === 404 && rev) return this.again(gen, tries); // the server no longer has it: put this computer's up as a new one
      if (r.status === 200 && r.data) return this.take(gen, tries, r.data);
      if (r.status !== 304 && r.status !== 404) throw new Error(`GET ${r.status}`);
      if (same) return this.setStatus('ok');
    }

    const n = Math.max(this.link.n || 0, this.store.progress.seen?.[me] || 0) + 1;
    const doc = this.doc();
    doc.progress = { ...doc.progress, seen: { ...doc.progress.seen, [me]: n } };
    const data = Code.seal(code, doc);
    if (data.length > MAX_BLOB) return this.setStatus('full');
    const before = this.lastPush;
    this.lastPush = Date.now();
    // On disk before it leaves: whatever happens to the answer, this computer knows what it sent.
    this.store.progress.seen = doc.progress.seen;
    this.remember({ n, out: { n, data: pack(doc) } });
    this.store.flush();
    const r = await this.call('PUT', code, '', { base: rev, data });
    if (dropped()) return 'dropped';
    if (r.status === 200 && Number.isSafeInteger(r.data?.rev)) {
      this.agree(r.data.rev, unpack(this.link.out.data)); // as it was sent: more may have been earned since
      return this.setStatus('ok');
    }
    if (r.status < 500) { this.remember({ out: null }); this.lastPush = before; } // turned away: it is not up there
    if (r.status === 409 && r.data) return this.take(gen, tries, r.data);
    if (r.status === 404 && rev) return this.again(gen, tries);
    if (r.status === 413) return this.setStatus('full');
    if (r.status === 429) { this.changed(); return 'later'; } // too soon after the last one: again in a while
    throw new Error(`PUT ${r.status}`);
  }

  again(gen, tries) {
    if (!this.link.rev) throw new Error('the save keeps vanishing');
    this.remember({ rev: 0, hash: '', base: null, out: null });
    return this.round(gen, tries + 1);
  }

  // The server holds a save this computer didn't start from.
  async take(gen, tries, remote) {
    const { code, at } = this.link;
    if (!Number.isSafeInteger(remote.rev) || typeof remote.data !== 'string') throw new Error('bad answer');
    const doc = Code.open(code, remote.data);
    const version = this.store.settings.layoutVersion;
    if (!isObject(doc) || doc.v !== 1 || !Number.isInteger(doc.layoutVersion)) throw new Error('not a save');
    if (doc.layoutVersion > version) return this.setStatus('newer'); // made by a newer Deskmates: leave both alone
    if (!sound(doc)) throw new Error('not a save');
    if (doc.layoutVersion < version) {
      // Made by an older Deskmates, which this one cannot bring up to date in place: this computer's
      // save goes up instead (the older one is then told to update), and theirs is kept in a file.
      if (tries >= TRIES || !this.keep('other-computer', doc)) throw new Error('could not keep the older save');
      this.remember({ rev: remote.rev, hash: '', base: null, out: null });
      return this.round(gen, tries + 1);
    }
    try { await this.beforeTake(); } catch (err) { this.note(`sync: the room page didn't answer: ${err?.message || err}`); }
    if (gen !== this.gen) return 'dropped';
    const theirs = this.fit(doc);
    const here = this.doc();
    let next = theirs;
    let gave = { here: [], theirs: [] };
    const joining = digest(here) !== this.link.hash;
    if (joining) {
      const base = this.baseFor(theirs);
      ({ doc: next, gave } = merge(base, here, theirs, dayKey()));
      // What has to give way goes into a file first; everything here, when what the two agreed on isn't known.
      if ((!base || gave.here.length) && !this.setAside()) throw new Error('could not set this save aside');
      if (gave.theirs.length && !this.keep('other-computer', doc)) throw new Error('could not set the other save aside');
    }
    const level = Math.max(levelFor(here.progress.xp), levelFor(theirs.progress.xp));
    this.applying = true;
    try {
      this.store.adopt(next, TRAVELS);
      if (joining) this.joined(level);
    } finally { this.applying = false; }
    this.agree(remote.rev, theirs);
    this.emit('took', { room: gave.here.includes('room') || gave.theirs.includes('room'), late: Date.now() - (at || 0) > LATE });
    if (digest(this.doc()) === this.link.hash) return this.setStatus('ok');
    // What was done here goes up at once: the other computer has it the next time it looks.
    if (tries < TRIES) return this.round(gen, tries + 1);
    this.changed();
    return 'later';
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
    this.relink({ code: Code.create(), rev: 0, hash: '', at: Date.now() });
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
    this.relink({ code, rev: r.data.rev, hash: '', at: Date.now() });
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
    this.agree(r.data.rev, this.doc());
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
