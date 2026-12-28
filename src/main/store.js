// Settings, progress and the room layout, persisted as one JSON file in userData.
const { app } = require('electron');
const { EventEmitter } = require('events');
const fs = require('fs');
const path = require('path');
const { ITEMS } = require('../shared/catalog');
const { same } = require('./sync-merge');

const STARTER_ITEMS = ITEMS.filter((i) => i.rarity === 'starter').map((i) => i.id);

const DEFAULTS = {
  settings: {
    layoutVersion: 13,
    hideInFullscreen: true,
    timeOfDay: 'clock', // clock | day | dusk | night
    weather: 'auto', // auto | clear | rain | snow | petals | leaves
    sources: { claude: true, activity: true },
    userName: '你',
    idleMinutes: 5,
    appMap: {}, // process name (lower case) -> station id or 'ignore'; overrides the built-in table
    characters: {
      user: { skin: 'office', accessory: null },
      ai: { skin: 'office', accessory: null }, // 'auto' = a different owned character per session
      projects: {}, // project name -> { skin, accessory }
      residents: [], // characters who simply live in the room: { id, name, skin, accessory }
      customs: [], // characters made in the studio: { id, name, recipe } - worn as skin 'mix:<id>'
      drawings: [], // hand-drawn characters and friends' cards: { id, name, art | recipe, friend } - skin 'draw:<id>'
      fits: {}, // 調整位置: skin -> { top|eyes|mouth|neck|hips|behind: [dx, dy] }, where the player moved its extras
    },
    pomodoro: { focus: 25, break: 5 },
    sync: null, // the link, once this computer shares its save with others (sync.js); never travels
    reminders: { water: 0, stretch: 0 }, // minutes between reminders, 0 = off
    ambient: true,
    language: 'system', // system | zh | en (the island's 語言)
    // The island's own settings, the same ones the macOS app keeps in ~/.deskmates/config.json.
    // Patch the whole object (updateSettings merges one level deep).
    island: {
      screenshotsToTray: true,
      clipboardHistory: 8, // how many copied texts to remember, 0 = off
      pomodoroQuiet: true, // mates stand still while focusing
      theme: null, // null = amber, or rose | sky | mint | violet | mono, or your own '#rrggbb'
      cardBack: null, // the card's glass: null = clear, 'frost' a darker veil, 'dark' nearly black (a busy wallpaper)
      // The room's frames a second (settings 效能, room.js fps): usually (null = '60', or '30', 'max' the
      // screen's), and on battery, with an app full screen, after 5 minutes away (null = '30', '60' and '30',
      // or '0' paused, '30', '60', 'max').
      roomFps: null,
      roomFpsBattery: null,
      roomFpsFull: null,
      roomFpsAway: null,
      islandStyle: null, // null = a capsule, 'notch' = flush with the top edge
      edgeHoverLearned: false, // this computer has opened the tucked-away island with the mouse
      islandScreen: null, // null = the main screen, 'mouse' = whichever screen the pointer is on
      clockMate: null, // who stands next to the clock: null = you, a resident's id, or 'none'
      mates: true, // false = just the bar: no mates beside the island, by the clock or on the ball, no mates page, room or game toasts
      rememberTabMinutes: 3, // reopened within this many minutes, the card stays on the page it was on
      shotDelay: 0, // the screenshot cell waits this many seconds before a photo: 0, 3 or 10
      shotPlaced: false, // the screenshot cell was put into a layout of your own once (isle.js placeShot)
      hotkey: 'ctrl+alt+space', // '' = none
      layout: null, // the card's pages: [[element, ...], ...], null = the default
      // The shortcuts block, in order (shared/shortcuts.js): paths of apps, files and folders (~ is the home
      // folder), 'terminal' (the first one installed) or 'terminal:wt' and so on. null = just the terminal,
      // which had its button on the AI block before; a first run starts with none.
      shortcuts: null,
      gitRoots: null, // folders to look for repos in, null = the usual places
    },
  },
  progress: {
    coins: 20,
    xp: 0,
    owned: STARTER_ITEMS,
    achievements: {}, // id -> unlock timestamp
    stats: {
      turns: 0, toolCalls: 0, edits: 0, reads: 0, failures: 0, permissions: 0, subagents: 0, maxHelpers: 0,
      nightTurns: 0, earlyTurns: 0, bugs: 0, focus: 0, chests: 0, ufos: 0, pulls: 0, activeMinutes: 0, streak: 0,
      flowSessions: 0, checkInBest: 0,
    },
    checkIn: { last: '', streak: 0 }, // the last day a check-in was paid, and the run of days
    gifts: [], // levels reached whose free pull (from what that level opened) hasn't been taken yet
    dupes: 0, // duplicates pulled in a row (Catalog.DUPE_PITY of them: the next pull is something new)
    days: {}, // 'YYYY-MM-DD' -> { turns, tools, activeMinutes, focus, projects: {}, toolsBy: {} }
  },
  room: null,
};

function mergeDefaults(defaults, value) {
  if (Array.isArray(defaults)) return Array.isArray(value) ? value : defaults;
  if (defaults && typeof defaults === 'object') {
    const out = { ...(value && typeof value === 'object' ? value : {}) };
    for (const [k, v] of Object.entries(defaults)) out[k] = mergeDefaults(v, out[k]);
    return out;
  }
  return value === undefined ? defaults : value;
}

// Test mode (`npm run test-mode`): coins never run out and everything is unlocked, played
// on a copy of the real save so nothing done while testing reaches it.
const TEST_COINS = 999999;

class Store extends EventEmitter {
  constructor({ test = false } = {}) {
    super();
    this.test = test;
    const dir = app.getPath('userData');
    this.file = path.join(dir, test ? 'deskmates-test.json' : 'deskmates.json');
    if (test && !fs.existsSync(this.file)) {
      try { fs.copyFileSync(path.join(dir, 'deskmates.json'), this.file); } catch { /* no real save yet: start fresh */ }
    }
    let raw = {};
    this.firstRun = false; // no save yet when we started: the island opens its settings card once
    try {
      raw = JSON.parse(fs.readFileSync(this.file, 'utf8'));
    } catch (err) {
      // First run: start from defaults. A save that can't be read is set aside first, so starting
      // over never writes on top of someone's coins; if even that fails, nothing is written at all.
      if (err.code === 'ENOENT') this.firstRun = true;
      else {
        const aside = `${this.file}.unreadable-${Date.now()}`;
        try {
          fs.renameSync(this.file, aside);
          console.error(`[deskmates] could not read the save (${err.message}); kept it as ${aside}`);
        } catch {
          this.readOnly = true;
          console.error(`[deskmates] could not read the save (${err.message}); not saving this run`);
        }
      }
    }
    // An older save gets changed on the way in (rooms start over, some characters leave): the file as it was
    // stays beside it, once. If the copy can't be made, nothing is written, as with a save that can't be read.
    if (Object.keys(raw).length && (raw.settings?.layoutVersion || 0) < DEFAULTS.settings.layoutVersion && !this.keepOld()) this.readOnly = true;
    this.data = mergeDefaults(DEFAULTS, raw);
    if (this.firstRun) this.data.settings.island.shortcuts = [];
    for (const id of STARTER_ITEMS) if (!this.data.progress.owned.includes(id)) this.data.progress.owned.push(id);
    // Things taken out of the game (Bru and Okai) leave the collection, and whoever wore one
    // changes back to the usual look.
    const known = new Set(ITEMS.map((i) => i.id));
    this.data.progress.owned = this.data.progress.owned.filter((id) => known.has(id));
    const wearable = (skin) => typeof skin !== 'string' || skin === 'auto' || /^(mix|draw|custom):/.test(skin) || known.has(`skin:${skin}`);
    const chars = this.data.settings.characters;
    for (const [slot, usual] of [[chars.user, 'office'], [chars.ai, 'office'], ...Object.values(chars.projects || {}).map((x) => [x, 'office']),
      ...(chars.residents || []).map((x) => [x, 'office'])]) {
      if (slot && !wearable(slot.skin)) slot.skin = usual;
    }
    const s = this.data.settings;
    // The taskbar strip and the corner room are gone: there is only the island and its room window,
    // which sizes the room itself.
    delete s.mode;
    delete s.scale;
    delete s.roomPos;
    delete s.roomZoom;
    // v2 rooms match Pixel Crew's proportions (28x21 tiles, 12x16 people at 2x); older rooms are reset once.
    // v3 docks a long room above the taskbar; older room layouts are reset once.
    if ((raw.settings?.layoutVersion || 0) < 3) {
      this.data.room = null;
    }
    // v4 draws art on a 2x fine grid.
    if ((raw.settings?.layoutVersion || 0) < 4) s.layoutVersion = 4;
    delete s.roomBounds;
    // v5 drops the medieval set: knight -> commander, mage -> scientist, crown -> VR, goblin/dragon -> bug/UFO.
    if (raw.settings && (raw.settings.layoutVersion || 0) < 5) { // a new save has no old knight to rename
      s.layoutVersion = 5;
      const RENAME = { 'skin:knight': 'skin:commander', 'skin:mage': 'skin:scientist', 'acc:crown': 'acc:vr' };
      const p = this.data.progress;
      // Only a knight the old save really had becomes the commander, not the free one seeded above.
      const hadKnight = Array.isArray(raw.progress?.owned) && raw.progress.owned.includes('skin:knight');
      p.owned = [...new Set(p.owned.map((id) => (id === 'skin:knight' && !hadKnight ? id : RENAME[id] || id)))];
      const slot = (c) => {
        if (!c) return;
        if (c.skin === 'knight') c.skin = 'commander';
        if (c.skin === 'mage') c.skin = 'scientist';
        if (c.accessory === 'crown') c.accessory = 'vr';
      };
      slot(s.characters.user);
      slot(s.characters.ai);
      Object.values(s.characters.projects || {}).forEach(slot);
      const st = p.stats;
      st.bugs = (st.bugs || 0) + (st.goblins || 0);
      st.ufos = (st.ufos || 0) + (st.dragons || 0);
      delete st.goblins;
      delete st.dragons;
      for (const [from, to] of [['goblins_10', 'bugs_10'], ['dragon', 'ufo']]) {
        if (p.achievements[from]) p.achievements[to] = p.achievements[from];
        delete p.achievements[from];
      }
    }
    // v6 gives AI sessions the scary robot by default.
    if ((raw.settings?.layoutVersion || 0) < 6) {
      s.layoutVersion = 6;
      if (s.characters.ai?.skin === 'auto') s.characters.ai.skin = 'droid';
    }
    // v7 replaced the long flat room with the isometric diorama; v8 made it a tower; v9 a street
    // corner; v10 adds the landing below the shop.
    if ((raw.settings?.layoutVersion || 0) < 10) {
      s.layoutVersion = 10;
      this.data.room = null;
    }
    // v11: only the office worker comes free; the other characters are pulled. The ones that used to come
    // free leave the collection, and whoever wore one changes to the office worker.
    if ((raw.settings?.layoutVersion || 0) < 11) {
      s.layoutVersion = 11;
      const gone = new Set(['scientist', 'cat', 'robot', 'droid']);
      this.data.progress.owned = this.data.progress.owned.filter((id) => !(id.startsWith('skin:') && gone.has(id.slice(5))));
      for (const [slot, usual] of [[chars.user, 'office'], [chars.ai, 'office'], ...Object.values(chars.projects || {}).map((x) => [x, 'office']),
        ...(chars.residents || []).map((x) => [x, 'office'])]) {
        if (slot && gone.has(slot.skin)) slot.skin = usual;
      }
    }
    // v12: the white-helm commander that v11 gave away goes back to being pulled, and whoever wore it
    // changes to the office worker.
    if ((raw.settings?.layoutVersion || 0) < 12) {
      if (raw.settings?.layoutVersion === 11) this.data.progress.owned = this.data.progress.owned.filter((id) => id !== 'skin:commander');
      s.layoutVersion = 12;
      if (!this.data.progress.owned.includes('skin:commander')) {
        for (const [slot, usual] of [[chars.user, 'office'], [chars.ai, 'office'], ...Object.values(chars.projects || {}).map((x) => [x, 'office']),
          ...(chars.residents || []).map((x) => [x, 'office'])]) if (slot?.skin === 'commander') slot.skin = usual;
      }
    }
    // v13: nothing to change here. The catalog grew a lot after 0.1.14, which drops the items it doesn't know
    // when it takes a synced save: the new number keeps the two from trading saves (sync.js).
    if ((raw.settings?.layoutVersion || 0) < 13) s.layoutVersion = 13;
    // The starters again, for whatever a migration above took out.
    for (const id of STARTER_ITEMS) if (!this.data.progress.owned.includes(id)) this.data.progress.owned.push(id);
    // After the migrations, so none of them takes back what test mode unlocks.
    if (test) {
      for (const i of ITEMS) if (!this.data.progress.owned.includes(i.id)) this.data.progress.owned.push(i.id);
      this.data.progress.coins = TEST_COINS;
    }
    this.saveTimer = null;
  }

  // <the save>.before-v13, made in one go: half a copy left by a full disk would pass for the real one next time.
  keepOld() {
    const keep = `${this.file}.before-v${DEFAULTS.settings.layoutVersion}`;
    if (fs.existsSync(keep)) return true;
    try {
      fs.copyFileSync(this.file, `${keep}.tmp`);
      fs.renameSync(`${keep}.tmp`, keep);
      return true;
    } catch (err) {
      try { fs.rmSync(`${keep}.tmp`, { force: true }); } catch { /* nothing more to do */ }
      console.error(`[deskmates] could not keep a copy of the old save (${err.message}); not saving this run`);
      return false;
    }
  }

  get settings() { return this.data.settings; }
  get progress() { return this.data.progress; }
  get room() { return this.data.room; }

  // quiet: saved, but not told about yet (the caller does what the change needs itself, and tells
  // everyone later with settingsChanged): telling every window at once is a stall of its own.
  updateSettings(patch, { quiet = false } = {}) {
    // Against the real defaults: with the current settings as defaults, a key the patch dropped
    // (a deleted app-map row, a forgotten project) would be copied straight back.
    this.data.settings = mergeDefaults(DEFAULTS.settings, { ...this.data.settings, ...patch });
    this.save();
    if (!quiet) this.emit('settings', this.data.settings);
  }
  settingsChanged() {
    this.emit('settings', this.data.settings);
  }

  // What sync.js remembers about its link: saved, and nobody else's business.
  setSync(link) {
    this.data.settings.sync = link;
    this.save();
  }

  // A save from another computer as this one would hold it: what is missing filled in, items this version
  // doesn't know left out. `keys` are the settings that travel; the rest are as this computer has them.
  fit(doc, keys) {
    const known = new Set(ITEMS.map((i) => i.id));
    const progress = mergeDefaults(DEFAULTS.progress, doc.progress);
    progress.owned = [...new Set([...progress.owned.filter((id) => known.has(id)), ...STARTER_ITEMS])];
    const patch = {};
    for (const k of keys) if (doc.settings?.[k] != null && Object.hasOwn(doc.settings, k)) patch[k] = doc.settings[k];
    return { progress, room: doc.room ?? null, settings: mergeDefaults(DEFAULTS.settings, { ...this.data.settings, ...patch }) };
  }

  // It takes the place of this one's coins, room and characters (sync.js). Only what is different is told
  // about: with two computers on this happens every few minutes, and mostly it is just the counts.
  adopt(doc, keys) {
    const was = { ...this.data };
    Object.assign(this.data, this.fit(doc, keys));
    this.save();
    for (const part of ['settings', 'room', 'progress']) if (!same(was[part], this.data[part])) this.emit(part, this.data[part]);
  }

  // `auto`: the page did it, not the player (the first room there is, an older one carried over).
  setRoom(room, { auto = false } = {}) {
    // When it was last changed, for when another computer changed it too (sync-merge.js).
    if (!auto && !same(this.data.room, room)) this.data.progress.roomAt = Date.now();
    this.data.room = room;
    this.save();
    this.emit('room', room);
  }

  touchProgress() {
    if (this.test) this.data.progress.coins = TEST_COINS;
    this.save();
    this.emit('progress', this.data.progress);
  }

  save() {
    this.emit('saved');
    clearTimeout(this.saveTimer);
    this.saveTimer = setTimeout(() => this.flush(), 800);
  }

  flush() {
    clearTimeout(this.saveTimer);
    if (!this.readOnly) this.write(this.data);
  }

  // 恢復初始設定 (reset.js): what is kept becomes the save, or with nothing kept there is none. Nothing is written
  // after that: until Deskmates is opened again, what is in memory is still the old one.
  startOver(kept) {
    clearTimeout(this.saveTimer);
    if (kept) this.write(kept);
    else fs.rmSync(this.file, { force: true });
    this.readOnly = true;
  }

  write(data) {
    const tmp = `${this.file}.tmp`;
    fs.mkdirSync(path.dirname(this.file), { recursive: true });
    // On disk before the rename, so a power cut can't leave an empty save behind.
    const fd = fs.openSync(tmp, 'w');
    try {
      fs.writeFileSync(fd, JSON.stringify(data, null, 2));
      fs.fsyncSync(fd);
    } finally {
      fs.closeSync(fd);
    }
    fs.renameSync(tmp, this.file);
  }
}

module.exports = { Store, DEFAULTS };
