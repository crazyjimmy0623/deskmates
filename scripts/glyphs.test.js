'use strict';
// The symbols in front of what the characters say: one table on each side (glyphs.js on Windows,
// Glyphs.swift on the Mac), emoji to SF Symbol. Windows draws each symbol from symbols.js, so each
// must be there; and every emoji the two cores put in front of a line has one, so no colour emoji is
// left in a bubble. (The Mac's own test checks each symbol exists on the system.)
// Run with: node --test scripts/glyphs.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const Glyphs = require('../src/renderer/glyphs.js');

const read = (p) => fs.readFileSync(path.join(__dirname, '..', p), 'utf8');

test('emoji to SF Symbol: glyphs.js and Glyphs.swift', () => {
  const swift = read('mac/Sources/Deskmates/Core/Glyphs.swift');
  const from = swift.indexOf('static let emoji:');
  const mac = Object.fromEntries([...swift.slice(from, swift.indexOf('\n    ]\n', from)).matchAll(/"([^"]+)": "([\w.]+)"/g)].map(([, e, n]) => [e, n]));
  assert.deepEqual(mac, Glyphs.EMOJI);
});

test('Windows draws every one of them (symbols.js)', () => {
  const ctx = { window: {} };
  vm.runInNewContext(read('src/renderer/symbols.js'), ctx);
  const { SYM } = ctx.window.Symbols;
  for (const name of new Set(Object.values(Glyphs.EMOJI))) {
    assert.ok(Glyphs.SYM_OF[name], `${name}: where it is in symbols.js`);
    assert.ok(SYM[Glyphs.SYM_OF[name]], `${name}: symbols.js has ${Glyphs.SYM_OF[name]}`);
  }
});

test('every emoji the cores say has a symbol', () => {
  const files = ['src/main/actors.js', 'src/main/focus.js', 'src/main/progress.js', 'src/main/fx.js', 'src/shared/catalog.js',
    'src/renderer/common.js', 'src/renderer/isle/isle.js',
    'mac/Sources/DeskCore/Actors.swift', 'mac/Sources/DeskCore/Progress.swift', 'mac/Sources/DeskCore/Catalog.swift',
    'mac/Sources/DeskCore/Fx.swift', 'mac/Sources/DeskCore/Cast.swift', 'mac/Sources/DeskCore/Desk.swift',
    'mac/Sources/DeskArt/RoomEngine.swift', 'mac/Sources/Deskmates/Island/IslandController+Crowd.swift'];
  const emoji = /\p{Extended_Pictographic}(️)?(‍\p{Extended_Pictographic}(️)?)*/gu;
  const missing = new Set();
  for (const f of files) {
    // Strings only: comments may name an emoji.
    for (const line of read(f).split('\n').filter((l) => !/^\s*(\/\/|\*)/.test(l))) {
      for (const [e] of line.matchAll(emoji)) if (!Glyphs.of(e)) missing.add(`${e} (${f})`);
    }
  }
  assert.deepEqual([...missing], []);
});
