// Plays a fixed script of events through Deskmates' progress.js (coins, XP, achievements,
// check-in, pulls) with seeded randomness, and writes the resulting progress as JSON:
//   node tools/deskart/record-core.js <deskmates repo> <out dir>
// deskart-check core <out dir> plays the same script through DeskCore and compares.
const fs = require('fs');
const path = require('path');
const [, , repo = '..', out = '/tmp/deskart'] = process.argv;
const { Progress } = require(path.resolve(repo, 'src/main/progress.js'));
const { ITEMS, eventsAt } = require(path.resolve(repo, 'src/shared/catalog.js'));

// Same LCG as the Swift side.
let seed = 12345;
Math.random = () => { seed = (seed * 16807) % 2147483647; return seed / 2147483647; };

const progress = {
  coins: 20, xp: 0, owned: [...ITEMS.filter((i) => i.rarity === 'starter').map((i) => i.id), 'block:glass'], achievements: {},
  stats: Object.fromEntries(['turns', 'toolCalls', 'edits', 'reads', 'failures', 'permissions', 'subagents', 'maxHelpers', 'nightTurns',
    'earlyTurns', 'bugs', 'focus', 'chests', 'ufos', 'pulls', 'activeMinutes', 'streak', 'flowSessions', 'checkInBest'].map((k) => [k, 0])),
  checkIn: { last: '', streak: 0 }, days: {}, gifts: [], dupes: 0,
};
const store = { progress, touchProgress() {} };
const p = new Progress(store);
const toasts = [];
p.on('toast', (t) => toasts.push(t.text));

const tools = ['Edit', 'Read', 'Bash', 'Grep', 'Write', 'Glob'];
for (let i = 0; i < 260; i++) p.onTool({ id: 'a1' }, { tool: tools[i % 6].toLowerCase(), rawTool: tools[i % 6] });
for (let i = 0; i < 120; i++) p.onTurn({ id: 'a1', name: i % 3 ? 'MonsterMealTime' : 'Deskmates' });
for (let i = 0; i < 3; i++) p.onFailure();
p.onPermission();
p.onHelpers({ helpers: 6 });
for (let i = 0; i < 60; i++) p.onActiveMinute(i < 40 ? 'code' : 'web', false);
p.onFocusDone(25); p.onFocusDone(10);
for (let i = 0; i < 12; i++) p.onBug('a1');
for (let i = 0; i < 11; i++) p.onChest('a1');
p.onUfo();
p.spend(7); p.spend(-3);
p.store.progress.coins += 400;
// Out of any festival, then two 10-pulls at Christmas (some from its set not owned yet).
const OFF = new Date(2026, 6, 1, 12);
const XMAS = new Date(2026, 11, 20, 12);
const pulls = [p.pull(1, OFF), p.pull(10, OFF), p.pull(10, OFF), p.pull(1, OFF), p.pull(10, XMAS), p.pull(10, XMAS)];
// Ten duplicates in a row: the next pull is something not owned yet.
progress.dupes = 10;
pulls.push(p.pull(1, OFF));
// Two of the level-ups' free pulls taken (the third stays waiting in progress.gifts).
const gifts = [p.gift(), p.gift()];

// The festivals on, every day of ten years, kept where it changes: '2027-01-30 lunar 01-30..02-21 2027'.
const festivals = [];
for (let d = new Date(2026, 0, 1, 12); d.getFullYear() < 2036; d.setDate(d.getDate() + 1)) {
  const on = eventsAt(d);
  const line = on.length ? on.map((ev) => `${ev.id} ${ev.from}..${ev.to} ${ev.year}`).join(' + ') : '-';
  if (festivals.length && festivals[festivals.length - 1].endsWith(` ${line}`)) continue;
  festivals.push(`${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')} ${line}`);
}

// Times differ between runs: keep only which achievements were reached.
const result = { ...progress, achievements: Object.keys(progress.achievements).sort() };
fs.mkdirSync(out, { recursive: true });
fs.writeFileSync(path.join(out, 'core-js.json'), JSON.stringify({ progress: result, toasts, pulls, gifts, festivals }, null, 1));
console.log(`coins ${progress.coins}, xp ${progress.xp}, ${result.achievements.length} achievements, ${toasts.length} toasts -> ${out}`);
