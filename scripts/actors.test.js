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

test('hooks sent in the background can change places: a tool that is over, or waiting for you, isn\'t begun again', () => {
  const { a } = make();
  a.store.settings.sources.claude = true;
  a.store.settings.characters = { user: {}, ai: {}, projects: {} };
  let tools = 0;
  a.on('tool', () => { tools++; });
  const say = (event, tool, toolId = '') => a.claude({ event, session: 's', cwd: '', project: 'p', tool, rawTool: tool, station: 'terminal', toolId });
  const ai = () => a.map.get('claude:s');
  say('UserPromptSubmit');
  say('PostToolUse', 'Read', '1');
  say('PreToolUse', 'Read', '1');
  assert.equal(ai().state, 'think');
  say('PermissionRequest', 'Bash');
  say('PreToolUse', 'Bash', '2');
  assert.equal(ai().state, 'wait', 'still your turn');
  assert.equal(tools, 2, 'both count');
  say('PostToolUse', 'Bash', '2');
  say('PreToolUse', 'Bash', '3');
  assert.equal(ai().state, 'work', 'the next one begins as always');
});
