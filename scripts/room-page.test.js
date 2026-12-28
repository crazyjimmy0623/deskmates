'use strict';
// Pieces of the room's page and the island's that need no window: which of the two has a parcel, and the
// ladybug when the room changes under it. The functions are taken out of the pages' own files.
// Run with: node --test scripts/room-page.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const vm = require('vm');

const read = (p) => fs.readFileSync(path.join(__dirname, '..', 'src', 'renderer', p), 'utf8').replace(/\r\n/g, '\n');
const roomJs = read('room/room.js');
const isleJs = read('isle/isle.js');
// A function at the top level of room.js, whole.
const fn = (name) => {
  const m = new RegExp(`^function ${name}\\([\\s\\S]*?^}`, 'm').exec(roomJs);
  assert.ok(m, `${name} is in room.js`);
  return m[0];
};

function room() {
  const boxes = new Set(); // the click boxes on the page
  const opened = [];
  const c = vm.createContext({
    state: { parcels: new Map(), views: new Map(), fx: [], room: {}, open: new Set() },
    cellOf: (id) => ({ id }),
    Iso: { parcelSpot: (_room, _open, from, taken) => { let id = from.id + 1; while (taken.has(id)) id += 1; return { id, x: id, y: 0, z: 0 }; } },
    Common: { L: (zh) => zh },
    desk: { invoke: (channel, id) => opened.push([channel, id]) },
    overlay: { append: (el) => boxes.add(el) },
    document: { createElement: () => { const el = { on: {}, addEventListener: (k, f) => { el.on[k] = f; }, remove: () => boxes.delete(el) }; return el; } },
  });
  vm.runInContext(fn('layParcels'), c);
  return { state: c.state, boxes, opened, lay: () => c.layParcels(), here: () => c.state.fx.filter((o) => o.type === 'chest').map((o) => o.id) };
}
const parcelAway = (actors, actorId) => vm.runInNewContext(`${/const parcelAway = .*;/.exec(isleJs)[0]} parcelAway({ actorId })`, { actors, actorId });

test('a parcel is in one place: the room while its mate is in there, else by the island', () => {
  const r = room();
  r.state.parcels.set('p1', 'user');
  for (const place of ['isle', 'air', 'room', 'air', 'isle', 'room', null]) { // null: not about any more
    const actors = place ? [{ id: 'user', place }] : [];
    if (place === 'room') r.state.views.set('user', { cell: 5, leftAt: null }); else r.state.views.delete('user');
    r.lay();
    r.lay(); // asked again on every change of the cast: nothing twice
    const inRoom = r.here().length;
    assert.equal(inRoom, place === 'room' ? 1 : 0, `in the room, mate ${place}`);
    assert.equal(r.boxes.size, inRoom, 'its click box goes with it');
    assert.equal(parcelAway(actors, 'user') ? 0 : 1, 1 - inRoom, `by the island, mate ${place}`);
  }
});

test('in the room: off the mates and each other, opened by a click, gone as its mate fades out', () => {
  const r = room();
  r.state.parcels.set('p1', 'user');
  r.state.parcels.set('p2', 'user');
  const me = { cell: 5, leftAt: null };
  r.state.views.set('user', me);
  r.lay();
  assert.deepEqual(r.here(), ['p1', 'p2']);
  assert.deepEqual(r.state.fx.map((o) => o.cell), [6, 7]);
  r.state.fx[1].hit.on.click();
  assert.deepEqual(r.opened, [['chest:open', 'p2']]);
  // Opened: it stays to show its coins, whoever leaves.
  r.state.parcels.delete('p2');
  r.state.fx[1].open = true;
  me.leftAt = 1;
  r.lay();
  assert.deepEqual(r.here(), ['p2']);
});

test('the island takes clicks on the parcels it shows, whether the room is open or not', () => {
  const m = /const onParcel = [\s\S]*?\n {2}\}\);/.exec(isleJs);
  assert.ok(m);
  assert.doesNotMatch(m[0], /roomOpen/);
  assert.match(m[0], /parcelAway\(c\)/);
});

test('the tile under the ladybug is taken away: it stays put instead of stopping the room', () => {
  const cells = { 3: { id: 3 } };
  const c = vm.createContext({ BUG_SPEED: 4.5, SWAT_MS: 1100, TU: 8, cellOf: (id) => cells[id], bugTile: (from) => ({ id: from.id + 1 }), findPath: (a, b) => [{ id: a }, { id: b }] });
  vm.runInContext(fn('bugStep'), c);
  const v = { x: 0, y: 0, z: 0, path: [], dragging: false };
  const bug = (cell) => ({ cell, x: 1, y: 0, z: 0, path: [], facing: -1, swatUntil: 100 });
  const gone = bug(9);
  assert.doesNotThrow(() => c.bugStep(v, gone, 0.016, 200));
  assert.equal(gone.path.length, 0);
  const there = bug(3);
  c.bugStep(v, there, 0.016, 200);
  assert.deepEqual([there.swatUntil, there.path.length], [0, 2], 'swatted, it runs off');
});

test('a changed room is sent once, as it was when it was changed, by the timer or when asked for', () => {
  const sent = [];
  const c = vm.createContext({ state: {}, Iso: { resetCells() {} }, layout() {}, rebuildNav() {}, clone: (o) => JSON.parse(JSON.stringify(o)),
    desk: { invoke: (...a) => { sent.push(a); return 'saved'; } }, setTimeout: (f) => { c.fire = f; return 1; }, clearTimeout: () => { c.fire = null; } });
  vm.runInContext(`${fn('setRoom')}\n${fn('sendRoom')}`, c);
  assert.equal(c.sendRoom(), null, 'nothing changed: nothing to send');
  const r = { objects: [1, 2] };
  c.setRoom(r, { save: true });
  r.objects.pop(); // picked up right after
  assert.equal(c.sendRoom(), 'saved');
  assert.deepEqual([JSON.stringify(sent), c.fire], ['[["room:set",{"objects":[1,2]}]]', null]);
  c.setRoom(r, { save: true });
  c.fire();
  assert.equal(sent.length, 2);
  c.setRoom({ objects: [] });
  assert.equal(c.sendRoom(), null, 'only shown: not sent');
});
