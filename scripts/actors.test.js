'use strict';
// You at the computer: when you count as here (and earning) and when as away.
// Run with: node --test scripts/actors.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const { Actors } = require('../src/main/actors');

const made = [];
test.after(() => made.forEach((a) => clearInterval(a.timer))); // its clock ticks every second

function make() {
  const settings = { sources: { activity: true }, idleMinutes: 5, userName: '你', appMap: {}, characters: {}, mode: 'island' };
  const a = new Actors({ settings, progress: { owned: [] }, room: {}, on() {}, touch() {} });
  made.push(a);
  a.setForeground('Code');
  return { a, me: () => a.map.get('user') };
}

test('idle past the minutes set: away', () => {
  const { a, me } = make();
  a.setIdle(60);
  assert.notEqual(me().state, 'sleep');
  a.setIdle(5 * 60);
  assert.equal(me().state, 'sleep');
});

test('something playing or a call keeps you here, up to two hours without input', () => {
  const { a, me } = make();
  a.setPresent('media', true);
  a.setIdle(40 * 60);
  assert.notEqual(me().state, 'sleep', 'watching a video');
  a.setIdle(2 * 60 * 60);
  assert.equal(me().state, 'sleep', 'a video left looping all night is not you');
  a.setIdle(10 * 60);
  a.setPresent('media', false);
  assert.equal(me().state, 'sleep', 'nothing playing any more');
  a.setPresent('call', true);
  assert.notEqual(me().state, 'sleep', 'in a call');
});
