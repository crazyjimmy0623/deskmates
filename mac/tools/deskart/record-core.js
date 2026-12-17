// Plays a fixed script of events through Deskmates' progress.js (coins, XP, achievements,
// check-in, pulls) with seeded randomness, and writes the resulting progress as JSON:
//   node tools/deskart/record-core.js <deskmates repo> <out dir>
// deskart-check core <out dir> plays the same script through DeskCore and compares.
const fs = require('fs');
const path = require('path');
const [, , repo = '..', out = '/tmp/deskart'] = process.argv;
const { Progress } = require(path.resolve(repo, 'src/main/progress.js'));
const { ITEMS } = require(path.resolve(repo, 'src/shared/catalog.js'));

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
const pulls = [p.pull(1), p.pull(10), p.pull(10), p.pull(1)];
// Ten duplicates in a row: the next pull is something not owned yet.
progress.dupes = 10;
pulls.push(p.pull(1));
// Two of the level-ups' free pulls taken (the third stays waiting in progress.gifts).
const gifts = [p.gift(), p.gift()];

// Times differ between runs: keep only which achievements were reached.
const result = { ...progress, achievements: Object.keys(progress.achievements).sort() };
fs.mkdirSync(out, { recursive: true });
fs.writeFileSync(path.join(out, 'core-js.json'), JSON.stringify({ progress: result, toasts, pulls, gifts }, null, 1));
console.log(`coins ${progress.coins}, xp ${progress.xp}, ${result.achievements.length} achievements, ${toasts.length} toasts -> ${out}`);
