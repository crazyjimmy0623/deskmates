// Random events: a bug on failures, a delivery box after long turns, a UFO on context compaction. And
// while you're at the computer, now and then a bug your mate fights by itself and a parcel to open:
// something happening while it's open, with or without AI (DeskCore Fx.swift on the Mac).
const { EventEmitter } = require('events');

const BUG_MS = 3500;
const CHEST_TTL_MS = 15 * 60 * 1000;
const LONG_TURN_MS = 10 * 60 * 1000;
// Your own: active minutes between bugs and between parcels (a random number in the range each time);
// a parcel of your own waits this long to be opened.
const BUG_EVERY = [15, 30];
const PARCEL_EVERY = [45, 75];
const PARCEL_TTL_MS = 2 * 60 * 60 * 1000;
const between = ([lo, hi], random = Math.random) => lo + Math.floor(random() * (hi - lo + 1));

class Fx extends EventEmitter {
  // zh(): whether the parcel's line is in Chinese (the settings' language, or the system's), asked each time.
  constructor(store, actors, progress, zh = () => true) {
    super();
    this.zh = zh;
    this.store = store;
    this.actors = actors;
    this.progress = progress;
    this.chests = new Map();
    this.seq = 0;
    this.nextBug = between(BUG_EVERY);
    this.nextParcel = between(PARCEL_EVERY);
    actors.on('active-minute', () => this.minute());
    actors.on('failure', (a) => this.bug(a));
    actors.on('turn', (a, { duration }) => {
      if (duration >= LONG_TURN_MS) this.chest(a);
    });
    actors.on('compact', (a) => this.ufo(a));
  }

  // The room's events setting on, and the mates out (none to fight a bug with the mates off).
  get enabled() { return this.store.settings.ambient !== false && this.store.settings.island?.mates !== false; }

  // A minute of you at the computer (actors.js tick): count down to your next bug and parcel.
  minute() {
    const me = this.actors.map.get('user');
    if (!this.enabled || !me || me.state === 'sleep') return;
    if (--this.nextBug <= 0) {
      this.nextBug = between(BUG_EVERY);
      this.bug(me);
    }
    if (--this.nextParcel <= 0) {
      this.nextParcel = between(PARCEL_EVERY);
      if (![...this.chests.values()].includes(me.id)) this.chest(me, PARCEL_TTL_MS);
    }
  }

  // Developer test (settings.devTools, the 資料管理 page): a bug or a parcel for your mate right now.
  test(kind) {
    const me = this.actors.map.get('user');
    if (!me || this.store.settings.devTools !== true) return;
    if (kind === 'bug') this.bug(me);
    else if (kind === 'chest' && ![...this.chests.values()].includes(me.id)) this.chest(me, PARCEL_TTL_MS);
  }

  nextId(kind) { return `${kind}-${Date.now()}-${++this.seq}`; }

  bug(a) {
    if (!this.enabled) return;
    this.emit('fx', { type: 'bug', id: this.nextId('bug'), actorId: a.id, duration: BUG_MS });
    // Caught: the coin pops up over them (progress 'coins', source 'bug').
    setTimeout(() => { if (!a.demo) this.progress.onBug(a.id); }, BUG_MS).unref?.();
  }

  chest(a, ttl = CHEST_TTL_MS) {
    if (!this.enabled || a.demo) return;
    const id = this.nextId('chest');
    this.chests.set(id, a.id);
    this.emit('fx', { type: 'chest', id, actorId: a.id });
    this.actors.say(a, this.zh() ? '📦 包裹送到！點我打開' : '📦 A parcel! Click to open', 4000);
    setTimeout(() => {
      if (this.chests.delete(id)) this.emit('fx', { type: 'chest-gone', id });
    }, ttl).unref?.(); // (a parcel waiting is no reason to keep the process up)
  }

  openChest(id) {
    const actorId = this.chests.get(id);
    if (!actorId) return null;
    this.chests.delete(id);
    const coins = this.progress.onChest(actorId);
    this.emit('fx', { type: 'chest-open', id, coins, actorId });
    return coins;
  }

  ufo(a) {
    if (!this.enabled) return;
    this.emit('fx', { type: 'ufo', id: this.nextId('ufo'), actorId: a?.id });
    if (!a?.demo) this.progress.onUfo();
  }
}

module.exports = { Fx };
