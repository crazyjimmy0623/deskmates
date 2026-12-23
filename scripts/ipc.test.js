'use strict';
// The pages and the main process talk over named channels, and preload.js lets only the ones on its lists
// through: one left off fails quietly (the room lost its way back into the island like that). Read from the
// sources, no Electron. Run with: node --test scripts/ipc.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');

const root = path.join(__dirname, '..', 'src');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');
const files = (dir) => fs.readdirSync(path.join(root, dir), { recursive: true, withFileTypes: true })
  .filter((f) => f.isFile() && /\.(js|html)$/.test(f.name)).map((f) => path.relative(root, path.join(f.parentPath, f.name)));

const preload = read('preload.js');
const list = (name) => new Set([...new RegExp(`const ${name} = new Set\\(\\[([^\\]]*)\\]\\)`).exec(preload)[1].matchAll(/'([^']+)'/g)].map((m) => m[1]));
const INVOKE = list('INVOKE');
const SEND = list('SEND');
const LISTEN = list('LISTEN');

// Every channel named in the first argument of a call matching `call`: [channel, file]. (Both sides of a ?:.)
function named(dir, call) {
  const out = [];
  for (const file of files(dir)) {
    for (const m of read(file).matchAll(new RegExp(`${call}\\(([^,)]*)`, 'g'))) {
      for (const [, channel] of m[1].matchAll(/'([a-z][a-z:-]*)'/g)) out.push([channel, file]);
    }
  }
  return out;
}
const channels = (dir, call) => new Set(named(dir, call).map(([channel]) => channel));

test('every channel a page uses is on the preload lists', () => {
  // (desk is `d` in shot.js, and wallpaper.js invokes through its own call().)
  const invoked = [...named('renderer', '\\b(?:desk|d)\\.invoke'), ...named('renderer', '\\bcall')];
  const sent = named('renderer', '\\b(?:desk|d)\\.send');
  const heard = named('renderer', '\\b(?:desk|d)\\.on');
  assert.ok(invoked.length > 40 && sent.length > 10 && heard.length > 10, 'the calls are found');
  for (const channel of ['carry:home', 'carry:spot', 'hooks:install', 'wallpaper:remove', 'shot:take']) {
    assert.ok(invoked.some(([c]) => c === channel), `${channel} is found`);
  }
  assert.deepEqual(invoked.filter(([c]) => !INVOKE.has(c)), [], 'invoked, not in INVOKE');
  assert.deepEqual(sent.filter(([c]) => !SEND.has(c)), [], 'sent, not in SEND');
  assert.deepEqual(heard.filter(([c]) => !LISTEN.has(c)), [], 'listened to, not in LISTEN');
});

test('every channel on the preload lists is answered in the main process', () => {
  const handled = channels('main', '\\bhandle');
  const on = channels('main', '\\bipcMain\\.on');
  assert.deepEqual([...INVOKE].filter((c) => !handled.has(c)), [], 'in INVOKE, no handler');
  assert.deepEqual([...SEND].filter((c) => !on.has(c)), [], 'in SEND, nobody listens');
});

test('handle() gives what the page sent first and the event last', () => {
  assert.match(read('main/index.js'), /const handle = \(channel, fn\) => ipcMain\.handle\(channel, \(e, \.\.\.args\) => fn\(\.\.\.args, e\)\);/);
  // The event first, as ipcMain.handle has it, and something after: that something is never what was sent.
  // (Alone it is right: nothing was sent, so the event is all there is.)
  const wrong = files('main').flatMap((file) => [...read(file).matchAll(/(?<!ipcMain\.)\bhandle\('([^']+)', *(?:async *)?\( *_?(?:e|ev|event) *,/g)].map((m) => `${file}: ${m[1]}`));
  assert.deepEqual(wrong, []);
});
