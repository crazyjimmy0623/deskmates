'use strict';
// Characters flying between the island and the room as it opens and closes (src/main/carry.js), and the room's
// see-through sheet staying up till they are down (windows.js). Electron is a stand-in here.
// Run with: node --test scripts/carry.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const Module = require('module');

const electron = { app: { on() {}, getPath: () => '' }, ipcMain: { on() {} }, screen: { getCursorScreenPoint: () => ({ x: 0, y: 0 }) } };
const load = Module._load;
Module._load = function (request, ...rest) { return request === 'electron' ? electron : load.call(this, request, ...rest); };
const { setup } = require('../src/main/carry');
const { Windows } = require('../src/main/windows');
Module._load = load;

const settled = () => new Promise((r) => setImmediate(r));

// You and a resident. `answers: false`: the island says nothing till reply().
function make({ answers = true } = {}) {
  let onCarry;
  const sheet = [];
  const asked = [];
  const tops = [];
  const win = (send) => ({ isDestroyed: () => false, isVisible: () => true, getBounds: () => ({ x: 0, y: 0, width: 1920, height: 1080 }), webContents: { send } });
  const told = [];
  let spot;
  const isle = win((_c, m) => { if (!m.req) told.push(m); if (m.req) { asked.push(m); if (answers) reply(m); } });
  const room = win((_c, m) => sheet.push(m));
  const reply = (m, data) => onCarry({ sender: isle.webContents }, { op: 'reply', req: m.req, data: data || (m.op === 'takeoff' ? m.ids.map((id) => ({ id, x: 100, y: 20, dir: 1, k: 2 })) : null) });
  const windows = { isle, room, rw: { carrying: false }, carryTop(on) { tops.push(on); windows.rw.carrying = on; } };
  const settings = {};
  const list = [{ id: 'user', kind: 'user' }, { id: 'resident:a', kind: 'resident' }];
  const carry = setup({
    ipcMain: { on: (_c, fn) => { onCarry = fn; } }, handle: (c, fn) => { if (c === 'carry:spot') spot = fn; }, windows, sendActors() {},
    store: { settings, updateSettings: (patch) => Object.assign(settings, patch) }, actors: { list: () => list },
  });
  const fromSheet = (m) => onCarry({ sender: room.webContents }, m);
  const fromIsle = (m) => onCarry({ sender: isle.webContents }, m);
  return { windows, sheet, asked, tops, reply, fromSheet, fromIsle, list, told, spot: (m) => spot(m), places: () => list.map((a) => carry.placeOf(a.id)) };
}

test('closed while they are still on their way in: they are told to turn back', async (t) => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  const c = make();
  c.windows.onRoomOpen();
  await settled();
  assert.deepEqual(c.sheet.map((m) => m.op), ['wait']);
  assert.deepEqual(c.places(), ['air', 'air']);
  c.windows.onRoomClose(true);
  assert.deepEqual(c.sheet.at(-1), { op: 'closing', ids: [] }, 'nobody is down in it, and the sheet still hears');
  c.fromSheet({ op: 'land', id: 'user', isleX: 120 });
  c.fromSheet({ op: 'land', id: 'resident:a', isleX: -120 });
  assert.deepEqual(c.places(), ['isle', 'isle']);
});

test('closed before the island even answered: up, and straight back', async (t) => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  const c = make({ answers: false });
  c.windows.onRoomOpen();
  c.windows.onRoomClose(true);
  c.reply(c.asked[0]);
  await settled();
  assert.deepEqual(c.sheet.map((m) => m.op), ['closing', 'wait', 'closing']);
});

test('closed with them down in it: named, and the sheet stays up for them', async (t) => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  const c = make();
  c.windows.onRoomOpen();
  await settled();
  for (const id of ['user', 'resident:a']) c.fromSheet({ op: 'land', id });
  assert.deepEqual(c.places(), ['room', 'room']);
  c.windows.onRoomClose(true);
  assert.deepEqual(c.sheet.at(-1), { op: 'closing', ids: ['user', 'resident:a'] });
  assert.equal(c.windows.rw.carrying, true);
  // The sheet's page went away and says nothing more: they are down, and the sheet with them, all the same.
  t.mock.timers.tick(6000);
  assert.deepEqual(c.places(), ['isle', 'isle']);
  assert.deepEqual(c.tops, [false]);
});

test('opening the room, everyone flies in: also an AI, and one the player had carried out of it before', async (t) => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  const c = make();
  c.list.push({ id: 'claude:1', kind: 'ai' }, { id: 'claude:2', kind: 'ai', state: 'leaving' });
  c.windows.onRoomOpen();
  await settled();
  assert.deepEqual(c.sheet[0].spots.map((s) => s.id), ['user', 'resident:a', 'claude:1'], 'not the one on its way out');
  for (const id of ['user', 'resident:a', 'claude:1']) c.fromSheet({ op: 'land', id });
  assert.deepEqual(c.places(), ['room', 'room', 'room', 'isle']);
  c.list.push({ id: 'claude:3', kind: 'ai' }); // turned up meanwhile: on the island
  c.fromSheet({ op: 'lift', id: 'resident:a' });
  c.fromSheet({ op: 'place', id: 'resident:a', room: false, isleX: 200, dir: 1 });
  assert.deepEqual(c.places(), ['room', 'isle', 'room', 'isle', 'isle']);
  c.windows.onRoomClose(true);
  for (const id of ['user', 'claude:1']) c.fromSheet({ op: 'land', id });
  c.windows.onRoomOpen();
  await settled();
  assert.deepEqual(c.sheet.at(-1).spots.map((s) => s.id), ['user', 'resident:a', 'claude:1', 'claude:3']);
});

test('changing hands, each side says when it has them on the screen', async (t) => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  const c = make();
  c.windows.onRoomOpen();
  await settled();
  c.fromSheet({ op: 'drawn', ids: ['user'] });
  assert.deepEqual(c.told.at(-1), { op: 'gone', ids: ['user'] });
  c.fromSheet({ op: 'land', id: 'user', isleX: 190, dir: -1 });
  assert.deepEqual(c.told.at(-1), { op: 'land', id: 'user', x: 190, dir: -1 });
  c.fromIsle({ op: 'stood', id: 'user' });
  assert.deepEqual(c.sheet.at(-1), { op: 'stood', id: 'user' });
});

test('as the ball, they come out of it and go into it', async (t) => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  const c = make({ answers: false });
  c.windows.orb = { window: { isDestroyed: () => false, isVisible: () => true }, ball: () => ({ x: 900, y: 500, width: 48, height: 48 }) };
  c.windows.onRoomOpen();
  c.reply(c.asked[0], [{ id: 'user', dir: 1, k: 2, orb: true, in: true }, { id: 'resident:a', dir: 1, k: 2, orb: true, in: true }]);
  await settled();
  assert.deepEqual(c.sheet[0].spots[0], { id: 'user', dir: 1, k: 2, in: true, x: 924, y: 524 });
  const at = c.spot({ id: 'user', i: 0 });
  c.reply(c.asked.at(-1), { orb: true, k: 2 });
  assert.deepEqual(await at, { x: null, hx: 924, hy: 524, k: 2, in: true });
});

test('the sheet is not hidden under the ones flying home, and is once they are down', () => {
  const calls = [];
  const room = { isVisible: () => true, hide: () => calls.push('hide'), showInactive: () => calls.push('show') };
  const refresh = (rw) => {
    calls.length = 0;
    Windows.prototype.refreshVisibility.call({ room, isle: null, rw, overlays: [room], applySpaces() {}, updateIsleCover() {} });
    return calls.join();
  };
  assert.equal(refresh({ open: false, closing: true, carrying: false }), '', 'fading out');
  assert.equal(refresh({ open: false, closing: false, carrying: true }), '', 'faded out, someone still in the air');
  assert.equal(refresh({ open: false, closing: false, carrying: false }), 'hide');
});
