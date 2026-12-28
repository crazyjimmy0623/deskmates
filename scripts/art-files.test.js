'use strict';
// Everything under src/art goes out with the apps, the site and the public repo. A picture nothing reads,
// such as furniture drawn but not in the game yet, must not be there. Run with: node --test scripts/art-files.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');

const root = path.join(__dirname, '..');
const art = path.join(root, 'src', 'art');
const manifest = require(path.join(art, 'manifest.js'));
const files = fs.readdirSync(art, { recursive: true }).map((f) => String(f).replace(/\\/g, '/')).filter((f) => /\.\w+$/.test(f) && f !== 'manifest.js').sort();

test('every picture in src/art is one the game reads', () => {
  const named = new Set(JSON.stringify(manifest).match(/[\w/-]+\.png/g));
  // Read by their file names: the app icon's pieces (mac/tools/icon, scripts) and the trailer's Mochi (showreel.js).
  const byName = new Set(['icon/person-16.png', 'icon/person-32.png', 'icon/tile-16.png', 'icon/tile-32.png', 'ui/mochi.png']);
  assert.deepEqual(files.filter((f) => !named.has(f) && !byName.has(f)), [], 'nothing reads these: keep them in the private art repo');
  assert.deepEqual([...named, ...byName].filter((f) => !files.includes(f)), [], 'missing');
});

test('every object with a picture has a place in the game', () => {
  const Iso = require(path.join(root, 'src', 'shared', 'iso.js'));
  assert.deepEqual(Object.keys(manifest.objects).filter((k) => !Iso.OBJECTS[k]), []);
});
