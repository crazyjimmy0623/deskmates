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

// You and a resident who live in the room. `answers: false`: the island says nothing till reply().
function make({ answers = true } = {}) {
  let onCarry;
  const sheet = [];
  const asked = [];
  const tops = [];
  const win = (send) => ({ isDestroyed: () => false, isVisible: () => true, getBounds: () => ({ x: 0, y: 0, width: 1920, height: 1080 }), webContents: { send } });
  const isle = win((_c, m) => { if (m.req) { asked.push(m); if (answers) reply(m); } });
  const room = win((_c, m) => sheet.push(m));
  const reply = (m) => onCarry({ sender: isle.webContents }, { op: 'reply', req: m.req, data: m.op === 'takeoff' ? m.ids.map((id) => ({ id, x: 100, y: 20, dir: 1, k: 2 })) : null });
  const windows = { isle, room, rw: { carrying: false }, carryTop(on) { tops.push(on); windows.rw.carrying = on; } };
  const settings = { roomCast: ['resident:a', 'user'] };
  const list = [{ id: 'user', kind: 'user' }, { id: 'resident:a', kind: 'resident' }];
  const carry = setup({
    ipcMain: { on: (_c, fn) => { onCarry = fn; } }, handle() {}, windows, sendActors() {},
    store: { settings, updateSettings: (patch) => Object.assign(settings, patch) }, actors: { list: () => list },
  });
  const fromSheet = (m) => onCarry({ sender: room.webContents }, m);
  return { windows, sheet, asked, tops, reply, fromSheet, places: () => list.map((a) => carry.placeOf(a.id)) };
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

test('the sheet is not hidden under the ones flying home, and is once they are down', () => {
  const calls = [];
  const room = { isVisible: () => true, hide: () => calls.push('hide'), showInactive: () => calls.push('show') };
  const refresh = (rw) => {
    calls.length = 0;
    Windows.prototype.refreshVisibility.call({ room, isle: null, rw, overlays: [room], applySpaces() {}, updateIsleCover() {}, shouldShow: () => rw.open });
    return calls.join();
  };
  assert.equal(refresh({ open: false, closing: true, carrying: false }), '', 'fading out');
  assert.equal(refresh({ open: false, closing: false, carrying: true }), '', 'faded out, someone still in the air');
  assert.equal(refresh({ open: false, closing: false, carrying: false }), 'hide');
});
