'use strict';
// The save on its way in: an older one is kept beside the new one before anything in it changes.
// Run with: node --test scripts/store.test.js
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
const NOW = DEFAULTS.settings.layoutVersion;

function start(t, save) {
  dir = fs.mkdtempSync(path.join(os.tmpdir(), 'desk-store-'));
  const here = dir;
  t.after(() => fs.rmSync(here, { recursive: true, force: true }));
  if (save !== undefined) fs.writeFileSync(path.join(here, 'deskmates.json'), typeof save === 'string' ? save : JSON.stringify(save));
  const at = (name) => path.join(here, name);
  return { at, files: () => fs.readdirSync(here).sort(), text: (name) => fs.readFileSync(at(name), 'utf8') };
}
const OLD = { settings: { layoutVersion: 9, userName: '小明' }, progress: { coins: 500, owned: ['skin:cat'] }, room: { objects: [] } };
const KEEP = `deskmates.json.before-v${NOW}`;

test('an older save is kept as it was, once, before it changes', (t) => {
  const { files, text, at } = start(t, OLD);
  const s = new Store();
  assert.equal(text(KEEP), JSON.stringify(OLD));
  assert.ok(!s.readOnly);
  s.flush();
  assert.equal(JSON.parse(text('deskmates.json')).settings.layoutVersion, NOW);
  assert.equal(JSON.parse(text('deskmates.json')).room, null, 'the room started over');
  assert.deepEqual(files(), ['deskmates.json', KEEP]);
  // An old save put back by hand later: the first copy stays the one kept.
  fs.writeFileSync(at('deskmates.json'), JSON.stringify({ ...OLD, progress: { coins: 1 } }));
  new Store().flush();
  assert.equal(text(KEEP), JSON.stringify(OLD));
});

test('a save of now, no save, or an empty one: no copy', (t) => {
  for (const save of [{ settings: { layoutVersion: NOW } }, undefined, {}]) {
    const { files } = start(t, save);
    new Store().flush();
    assert.deepEqual(files(), ['deskmates.json']);
  }
});

test('the copy can\'t be made: nothing is written', (t) => {
  const { files, text } = start(t, OLD);
  const copy = fs.copyFileSync;
  const log = console.error;
  console.error = () => {};
  fs.copyFileSync = (_from, to) => { fs.writeFileSync(to, 'half'); throw new Error('disk full'); };
  let s;
  try { s = new Store(); } finally { fs.copyFileSync = copy; console.error = log; }
  assert.equal(s.progress.coins, 500, 'played from memory');
  s.flush();
  assert.equal(text('deskmates.json'), JSON.stringify(OLD));
  assert.deepEqual(files(), ['deskmates.json'], 'and no half copy left behind');
});
