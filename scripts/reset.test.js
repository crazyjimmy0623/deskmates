'use strict';
// 恢復初始設定 in a folder of the test's own: what stays, what goes to the (pretend) Recycle Bin, and that the
// save is never touched before a copy of it is safe.
// Run with: node --test scripts/reset.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const Module = require('node:module');

let dir = ''; // where the pretend app keeps its data
const load = Module._load;
Module._load = function (request, ...rest) { return request === 'electron' ? { app: { getPath: () => dir } } : load.call(this, request, ...rest); };
const { Store, DEFAULTS } = require('../src/main/store');
Module._load = load;
const { startOver } = require('../src/main/reset');

const SAVE = {
  settings: { layoutVersion: DEFAULTS.settings.layoutVersion, userName: '小明', language: 'en', island: { theme: 'sky', shortcuts: ['terminal'] }, sync: { code: 'key', rev: 3 } },
  progress: { coins: 777 }, room: { objects: [{ type: 'desk' }] },
};
const FILES = ['tray.json', 'room-window.json', 'custom/characters/me/a.png', 'deskmates.json.before-v13', 'deskmates.before-sync-1.json', 'deskmates.other-computer-1.json',
  'wallpaper.json', 'wallpapers/a.mp4', 'wallpaper-thumbs/a.jpg', 'system-wallpaper/a.jpg', 'models/m.onnx', 'original-wallpaper.jpg', 'deskmates.log', 'Cache/x'];

function start(t) {
  dir = fs.mkdtempSync(path.join(os.tmpdir(), 'desk-reset-'));
  const here = dir;
  t.after(() => fs.rmSync(here, { recursive: true, force: true }));
  for (const f of FILES) { fs.mkdirSync(path.dirname(path.join(here, f)), { recursive: true }); fs.writeFileSync(path.join(here, f), f); }
  fs.writeFileSync(path.join(here, 'deskmates.json'), JSON.stringify(SAVE));
  const store = new Store();
  t.after(() => clearTimeout(store.saveTimer));
  const did = [];
  const bin = {}; // name -> what was in it
  return {
    store, did, bin, files: () => fs.readdirSync(here).sort(), save: () => JSON.parse(fs.readFileSync(path.join(here, 'deskmates.json'), 'utf8')),
    go: (keep, more = {}) => startOver({
      store, keep: { save: true, wallpaper: true, settings: false, ...keep },
      sync: { leave: () => { did.push('sync'); store.updateSettings({ sync: null }); } },
      trash: async (p) => { const n = path.basename(p).replace(/\d{6,}/, 'N'); did.push(n); bin[n] = fs.statSync(p).isFile() ? fs.readFileSync(p, 'utf8') : 'folder'; fs.rmSync(p, { recursive: true }); },
      disconnect: () => { did.push('hooks'); return null; },
      wallpapersOff: async () => { did.push('wallpapers off'); },
      ...more,
    }),
  };
}
const ALL = [...new Set([...FILES.map((f) => f.split('/')[0]), 'deskmates.json'])].sort();

test('as it is offered: the game and the wallpapers stay, the settings start over', async (t) => {
  const { store, did, bin, files, save, go } = start(t);
  assert.deepEqual(await go({}), { left: [] });
  assert.deepEqual(did, ['deskmates.before-reset-N.json', 'hooks', 'sync', 'tray.json', 'room-window.json']);
  assert.equal(JSON.parse(bin['deskmates.before-reset-N.json']).settings.island.theme, 'sky', 'as it was');
  assert.deepEqual(files(), ALL.filter((f) => f !== 'tray.json' && f !== 'room-window.json'));
  const s = save();
  assert.deepEqual([s.progress.coins, s.settings.userName, s.room], [777, '小明', SAVE.room]);
  assert.deepEqual([s.settings.island, s.settings.language, 'sync' in s.settings], [{ shortcuts: [] }, undefined, false]);
  // The app still runs for a moment, with the old one in memory: none of that is written.
  store.progress.coins = 1;
  store.touchProgress();
  store.flush();
  assert.equal(save().progress.coins, 777);
  // Opened again: everything of one's own as on a first day, and nothing to bring up to date.
  const again = new Store();
  assert.deepEqual([again.settings.island.theme, again.settings.language, again.settings.sync, again.progress.coins, again.firstRun], [null, 'system', null, 777, false]);
});

test('nothing kept: a first run, with the old save and all its copies in the bin', async (t) => {
  const { did, files, go } = start(t);
  await go({ save: false, wallpaper: false, settings: false });
  assert.ok(did.indexOf('wallpapers off') < did.indexOf('wallpapers'), 'let go of first');
  assert.deepEqual(files(), ['Cache', 'deskmates.log', 'original-wallpaper.jpg'], 'the user\'s own picture stays');
  assert.equal(new Store().firstRun, true);
});

test('only the settings kept: the game starts over', async (t) => {
  const { files, save, go } = start(t);
  await go({ save: false, settings: true });
  const s = save();
  assert.deepEqual(Object.keys(s), ['settings']);
  assert.deepEqual([s.settings.language, s.settings.island.theme, s.settings.userName], ['en', 'sky', undefined]);
  assert.deepEqual(files(), ALL.filter((f) => !/^(custom|room-window\.json|deskmates\.(json\.|before|other).*)$/.test(f)));
  const again = new Store();
  assert.deepEqual([again.progress.coins, again.room, again.firstRun], [DEFAULTS.progress.coins, null, false]);
  assert.ok(!files().includes('deskmates.json.before-v13'), 'not taken for an older save');
});

test('no copy, or hooks that can\'t be taken out: nothing is reset', async (t) => {
  for (const more of [{ trash: async () => { throw new Error('no bin'); } }, { disconnect: () => 'unreadable' }]) {
    const { store, did, files, save, go } = start(t);
    const r = await go({ save: false, wallpaper: false }, more);
    assert.equal(r.error, more.trash ? 'copy' : 'hooks');
    assert.deepEqual(files(), ALL);
    assert.equal(save().progress.coins, 777);
    assert.ok(!did.includes('sync'));
    store.progress.coins = 778;
    store.flush();
    assert.equal(save().progress.coins, 778, 'and Deskmates goes on as before');
  }
});

test('a file that won\'t go is named, the rest is done', async (t) => {
  const { files, go } = start(t);
  const r = await go({ wallpaper: false }, { trash: async (p) => { if (/wallpapers$/.test(p)) throw new Error('in use'); fs.rmSync(p, { recursive: true }); } });
  assert.deepEqual(r.left.map((p) => path.basename(p)), ['wallpapers']);
  assert.ok(files().includes('wallpapers') && !files().includes('models'));
});
