'use strict';
// A version downloaded earlier goes in at the next start, in a folder of the test's own: when it does, when it
// must not, and that a failing installer never keeps Deskmates from opening.
// Run with: node --test scripts/updater.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { installWaiting } = require('../src/main/updater');

const skip = process.platform !== 'win32' && 'Windows only';
const HOUR = 60 * 60 * 1000;

function start(t, { name = 'Deskmates-Setup-0.1.16.exe', body = Buffer.from('installer'), info = {} } = {}) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'desk-updater-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true, maxRetries: 10, retryDelay: 100 }));
  const file = path.join(dir, 'pending', name);
  fs.mkdirSync(path.dirname(file));
  fs.writeFileSync(file, body);
  const sha512 = crypto.createHash('sha512').update(body).digest('base64');
  fs.writeFileSync(path.join(dir, 'pending', 'update-info.json'), JSON.stringify({ fileName: name, sha512, isAdminRightsRequired: false, ...info }));
  const ran = [];
  const notes = [];
  const s = {
    dir, file, ran, notes, time: Date.now(), pid: 0,
    go: (more = {}) => installWaiting({ dir, version: '0.1.15', packaged: true, argv: [], note: (m) => notes.push(m), now: () => s.time, run: async (f) => { ran.push(f); return s.pid; }, ...more }),
  };
  return s;
}

test('a newer version that is waiting is installed', { skip }, async (t) => {
  const s = start(t);
  assert.equal(await s.go(), true);
  assert.deepEqual(s.ran, [s.file]);
});

test('0.1.10 is newer than 0.1.9; the same and older ones stay where they are', { skip }, async (t) => {
  const s = start(t, { name: 'Deskmates-Setup-0.1.10.exe' });
  assert.equal(await s.go({ version: '0.1.10' }), false);
  assert.equal(await s.go({ version: '0.2.0' }), false);
  assert.equal(s.ran.length, 0);
  assert.equal(await s.go({ version: '0.1.9' }), true);
});

test('nothing runs from the source tree, or right after the installer opened us', { skip }, async (t) => {
  const s = start(t);
  assert.equal(await s.go({ packaged: false }), false);
  assert.equal(await s.go({ argv: ['Deskmates.exe', '--updated'] }), false);
  assert.equal(s.ran.length, 0);
});

test('nothing waiting, a damaged file, or a name that is not ours: opens as it is', { skip }, async (t) => {
  assert.equal(await start(t).go({ dir: path.join(os.tmpdir(), 'desk-updater-not-there') }), false);
  const damaged = start(t);
  fs.appendFileSync(damaged.file, 'x');
  assert.equal(await damaged.go(), false);
  const gone = start(t);
  fs.rmSync(gone.file);
  assert.equal(await gone.go(), false);
  const other = start(t, { info: { fileName: '..\\Deskmates-Setup-0.1.16.exe' } });
  assert.equal(await other.go(), false);
  assert.equal(damaged.ran.length + gone.ran.length + other.ran.length, 0);
});

test('an installer that did not work is tried again a day later, not at every start', { skip }, async (t) => {
  const s = start(t);
  assert.equal(await s.go(), true);
  assert.equal(await s.go(), false);
  s.time += 23 * HOUR;
  assert.equal(await s.go(), false);
  assert.equal(s.ran.length, 1);
  s.time += 2 * HOUR;
  assert.equal(await s.go(), true);
  assert.equal(s.ran.length, 2);
});

test('opened again while the installer is at work: that start ends too, for five minutes at most', { skip }, async (t) => {
  const s = start(t);
  s.pid = process.pid; // one that is certainly running
  assert.equal(await s.go(), true);
  assert.equal(await s.go(), true);
  assert.equal(s.ran.length, 1);
  s.time += 6 * 60 * 1000;
  assert.equal(await s.go(), false);
});

test('an installer that will not start: noted, and opens as it is', { skip }, async (t) => {
  const s = start(t); // not a real program: the real way of running it fails
  assert.equal(await s.go({ run: undefined }), false);
  assert.match(s.notes.join('\n'), /installing at start/);
  assert.equal(await s.go({ run: undefined }), false);
});

test('a real program is started', { skip }, async (t) => {
  const s = start(t, { body: fs.readFileSync(path.join(process.env.SystemRoot, 'System32', 'whoami.exe')) });
  assert.equal(await s.go({ run: undefined }), true);
  const { pid } = JSON.parse(fs.readFileSync(path.join(s.dir, 'tried-at-start.json'), 'utf8'));
  assert.ok(pid > 0);
  // Its file can only be deleted once it has ended.
  for (let i = 0; i < 100; i++) {
    try { fs.rmSync(s.file); break; } catch { await new Promise((r) => setTimeout(r, 50)); }
  }
});
