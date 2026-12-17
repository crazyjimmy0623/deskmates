'use strict';
// While you're at the computer, now and then a bug your mate fights and a parcel to open (fx.js).
// Run with: node --test scripts/fx.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const { EventEmitter } = require('events');
const { Fx } = require('../src/main/fx');

function make(state = 'work') {
  const actors = new EventEmitter();
  const me = { id: 'user', state };
  actors.map = new Map([['user', me]]);
  actors.say = () => {};
  const paid = [];
  const progress = { onBug: (id) => paid.push(['bug', id]), onChest: (id) => { paid.push(['chest', id]); return 5; } };
  const fx = new Fx({ settings: { ambient: true, island: { mates: true } } }, actors, progress);
  const events = [];
  fx.on('fx', (f) => events.push(f));
  const minutes = (n) => { for (let i = 0; i < n; i++) actors.emit('active-minute', 'code'); };
  return { fx, me, events, paid, minutes };
}

test('a bug within 30 minutes at the computer, a parcel within 75, one parcel waiting at a time', () => {
  const { fx, events, minutes } = make();
  minutes(30);
  assert.ok(events.some((f) => f.type === 'bug' && f.actorId === 'user'));
  minutes(45);
  const parcels = () => events.filter((f) => f.type === 'chest');
  assert.equal(parcels().length, 1);
  minutes(80);
  assert.equal(parcels().length, 1, 'the first one is still waiting');
  assert.equal(fx.openChest(parcels()[0].id), 5);
  assert.equal(fx.openChest(parcels()[0].id), null, 'opened once');
});

test('nothing while you are away, or with the mates off', () => {
  const away = make('sleep');
  away.minutes(200);
  assert.equal(away.events.length, 0);
  const off = make();
  off.fx.store.settings.island.mates = false;
  off.minutes(200);
  assert.equal(off.events.length, 0);
});
