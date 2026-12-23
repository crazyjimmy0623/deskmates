'use strict';
// What Unity has to say: read from Editor.log (unity-log.js) and the package's server (unity-status.js), said
// small beside your mate or on the card (unity-news.js), as the Mac's IslandController+Readers.swift does.
// Run with: node --test scripts/unity.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { UnityNews } = require('../src/main/unity-news');
const { watch } = require('../src/main/unity-log');

const OFF = { running: false, compiling: false, playing: false, known: false };
// Read every 2 s, as main does. run(seconds, what the log said this time, what the state is from now on).
function unity({ known = false, en = false } = {}) {
  const small = [], card = [], shown = [];
  let t = 1e6;
  let at = { running: true, compiling: false, playing: false, known };
  const n = new UnityNews({ L: (zh, e) => (en ? e : zh), now: () => t, bubble: (b) => small.push(b.error ? `!${b.text}` : b.text), card: (c) => card.push(c) });
  const run = (secs, log = [], state = {}) => {
    at = { ...at, ...state };
    for (const l of log) n.log(...[l].flat());
    for (let i = 0; i < Math.max(1, secs / 2); i++) { shown.push(n.state(at).compiling); t += 2000; }
  };
  n.state(at);
  return { small, card, shown, run };
}

test('a short compile is said beside your mate, 30 s or more on the card with the time; with the package and without', () => {
  for (const known of [false, true]) {
    const u = unity({ known });
    u.run(28, ['compile'], { compiling: known });
    assert.deepEqual([u.small, u.card, u.shown.every(Boolean)], [[], [], true], 'nothing said while it lasts');
    u.run(4, ['compiled'], { compiling: false });
    assert.deepEqual([u.small, u.card, u.shown.at(-1)], [['編譯好了！'], [], false]);
    u.run(30, ['compile'], { compiling: known });
    u.run(4, ['compiled'], { compiling: false });
    assert.deepEqual([u.small.length, u.card], [1, ['Unity 編譯好了（30 秒）']]);
  }
});

test('errors: the same, small or on the card', () => {
  for (const known of [false, true]) {
    const u = unity({ known, en: true });
    u.run(6, ['compile'], { compiling: known });
    u.run(4, ['error'], { compiling: false });
    u.run(44, ['compile'], { compiling: known });
    u.run(4, ['error'], { compiling: false });
    u.run(6, ['compile'], { compiling: known });
    u.run(4, ['compiled'], { compiling: false });
    assert.deepEqual([u.small, u.card], [['!Unity compilation failed', 'Compiled!'], ['Unity compilation failed (44s)']]);
  }
});

test('over between two looks, or the log late with it: still said, once', () => {
  let u = unity();
  u.run(4, ['compile', 'compiled']);
  u.run(4, ['compile', 'error']);
  assert.deepEqual(u.small, ['編譯好了！', '!Unity 編譯失敗']);
  u = unity({ known: true });
  u.run(4, ['compile'], { compiling: true });
  u.run(2, [], { compiling: false });
  u.run(4, ['compiled']);
  assert.deepEqual(u.small, ['編譯好了！']);
  u.run(4, ['compile'], { compiling: true });
  u.run(2, [], { compiling: false });
  u.run(4, ['error']);
  assert.deepEqual(u.small.slice(1), ['編譯好了！', '!Unity 編譯失敗']);
});

test('Unity closed while compiling, its server gone, or an end that never comes: not a compile done', () => {
  let u = unity();
  u.run(40, ['compile']);
  u.run(4, [], OFF);
  u.run(4, [], { running: true });
  assert.deepEqual([u.small, u.card], [[], []]);
  u = unity({ known: true });
  u.run(180, ['compile'], { compiling: true });
  u.run(4, [], { known: false, compiling: false });
  assert.deepEqual([u.small, u.card, u.shown.at(-1)], [[], [], false]);
  u = unity();
  u.run(620, ['compile']);
  assert.deepEqual([u.small, u.card, u.shown.at(-1)], [[], [], false]);
});

test('Play, once: from the package, else from the log', () => {
  for (const known of [false, true]) {
    const u = unity({ known });
    u.run(4, ['play']);
    u.run(10, [], { playing: known });
    assert.deepEqual([u.small, u.card], [['Play ▶'], []]);
  }
});

test('builds go on the card, with the time', () => {
  const u = unity();
  for (const b of [['built', 12], ['built', 125], ['failed', 3]]) u.run(2, [b]);
  assert.deepEqual([u.small, u.card], [[], ['Build 好了！（12 秒）', 'Build 好了！（2 分 5 秒）', 'Build 失敗了']]);
});

test('Editor.log: only what is new, a build with its seconds', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'deskmates-'));
  const file = path.join(dir, 'Editor.log');
  const got = [];
  try {
    const r = watch(file, (...a) => got.push(a.filter((x) => x !== undefined)));
    fs.writeFileSync(file, "Build completed with a result of 'Succeeded' in 9 seconds (9000 ms)\n");
    await r(true);
    fs.appendFileSync(file, '[ScriptCompilation] Requested script compilation because: x\nAssets/A.cs(1,1): error CS1002: ; expected\nAssets/A.cs(2,1): error CS1002: ; expected\n');
    await r(true);
    fs.appendFileSync(file, "Build completed with a result of 'Succeeded' in 125 seconds (125000 ms)\nBuild completed with a result of 'Failed' in 3 seconds (3000 ms)\nEntering Playm");
    await r(true);
    assert.deepEqual(got, [['compile'], ['error'], ['built', 125], ['failed', 3]]);
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
});
