'use strict';
// The chrome's shared numbers are written twice, once a platform: tokens.css and common.js's theme
// colours on Windows, Tokens.swift and Theme.swift on the Mac. They must say the same.
// Run with: node --test scripts/tokens.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');

const read = (p) => fs.readFileSync(path.join(__dirname, '..', p), 'utf8');

test('theme colours: common.js and Theme.swift', () => {
  const js = [...read('src/renderer/common.js').matchAll(/\['(\w+)', '[^']*', '[^']*', '(#[0-9A-Fa-f]{6})', '(#[0-9A-Fa-f]{6})'\]/g)]
    .map(([, id, light, deep]) => [id, light.toLowerCase(), deep.toLowerCase()]);
  const swift = [...read('mac/Sources/Deskmates/Core/Theme.swift').matchAll(/Theme\(id: "(\w+)".*?light: hex\(0x([0-9a-f]{6})\), deep: hex\(0x([0-9a-f]{6})\)\)/g)]
    .map(([, id, light, deep]) => [id, `#${light}`, `#${deep}`]);
  assert.ok(js.length >= 6);
  assert.deepEqual(js, swift);
});

test('type sizes, radii and capsule heights: tokens.css and Tokens.swift', () => {
  const css = read('src/renderer/tokens.css');
  const swift = read('mac/Sources/Deskmates/Core/Tokens.swift');
  const px = (name) => Number(new RegExp(`--${name}: (\\d+)px`).exec(css)[1]);
  for (const s of ['hero', 'title', 'head', 'sub', 'body', 'small']) {
    assert.equal(Number(new RegExp(`case ${s} = (\\d+)`).exec(swift)[1]), px(`fs-${s}`), s);
  }
  for (const r of ['thumb', 'tile', 'plate', 'card']) {
    assert.equal(Number(new RegExp(`static let ${r}: CGFloat = (\\d+)`).exec(swift)[1]), px(`r-${r}`), r);
  }
  assert.equal(Number(/static let regular: CGFloat = (\d+)/.exec(swift)[1]), px('h-pill'));
  assert.equal(Number(/static let small: CGFloat = (\d+)/.exec(swift)[1]), px('h-pill-sm'));
});

test('whites: tokens.css and Tokens.swift', () => {
  const css = read('src/renderer/tokens.css');
  const swift = read('mac/Sources/Deskmates/Core/Tokens.swift');
  const pairs = { 'label-2': 'label2', 'label-3': 'label3', sep: 'sep', fill: 'fill', 'fill-hi': 'fillHi', on: 'on' };
  for (const [c, s] of Object.entries(pairs)) {
    const a = Number(new RegExp(`--${c}: rgba\\(255, 255, 255, ([0-9.]+)\\)`).exec(css)[1]);
    const b = Number(new RegExp(`static let ${s} = Color\\.white\\.opacity\\(([0-9.]+)\\)`).exec(swift)[1]);
    assert.equal(a, b, c);
  }
});
