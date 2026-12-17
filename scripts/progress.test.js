'use strict';
// The unlock route: what the recruit machine gives at each level, the level-up gifts, how wide the
// ground may grow. Run with: node --test scripts/progress.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const { Progress, levelFor } = require('../src/main/progress');
const Catalog = require('../src/shared/catalog');
const Iso = require('../src/shared/iso');

const xpFor = (level) => 50 * (level - 1) ** 2;
function make({ level = 1, test: testMode = false, coins = 10000 } = {}) {
  const progress = {
    coins, xp: xpFor(level), owned: Catalog.ITEMS.filter((i) => i.rarity === 'starter').map((i) => i.id), achievements: {},
    stats: Object.fromEntries(['turns', 'toolCalls', 'edits', 'reads', 'pulls', 'activeMinutes', 'bugs', 'chests'].map((k) => [k, 0])),
    checkIn: { last: '', streak: 0 }, days: {}, gifts: [],
  };
  const p = new Progress({ progress, test: testMode, touchProgress() {} });
  const toasts = [];
  p.on('toast', (t) => toasts.push(t.text));
  return { p, progress, toasts };
}

test('every stop names real items, each once, all of them pullable', () => {
  const seen = new Set();
  for (const st of Catalog.STAGES) {
    assert.ok(Catalog.ITEMS.some((i) => i.id === st.icon), st.icon);
    for (const id of st.items) {
      const item = Catalog.ITEMS.find((i) => i.id === id);
      assert.ok(item, id);
      assert.ok(Catalog.RARITY[item.rarity].weight > 0, `${id} is never pulled`);
      assert.ok(!seen.has(id), `${id} twice`);
      seen.add(id);
    }
  }
  // Every level's machine has something rare or better, for the 10-pull's promise.
  for (let level = 1; level <= Catalog.TOP_LEVEL; level++) assert.ok(Catalog.poolFor(level).some((i) => i.rarity !== 'common'), `Lv${level}`);
});

test('pulls only give what the route has opened', () => {
  const { p } = make({ level: 3 });
  for (let n = 0; n < 30; n++) {
    for (const r of p.pull(10).results) assert.ok(Catalog.unlockLevel(r.id) <= 3, `${r.id} at Lv3`);
  }
});

test('test mode has the whole route open', () => {
  const { p } = make({ level: 1, test: true });
  assert.equal(p.openLevel, Catalog.TOP_LEVEL);
  assert.equal(p.snapshot().landMax, 16);
});

test('a level-up opens its stop, says so and leaves a free pull from it', () => {
  const { p, progress, toasts } = make({ level: 5 });
  // Achievements already had: their rewards would muddle the coins.
  for (const a of Catalog.ACHIEVEMENTS) progress.achievements[a.id] = 1;
  p.earn(0, xpFor(6) - progress.xp, 'user');
  assert.equal(levelFor(progress.xp), 6);
  assert.deepEqual(progress.gifts, [6]);
  assert.match(toasts.at(-2), /Lv\.6！解鎖「遊戲間」/);
  assert.match(toasts.at(-1), /招募送你一次免費抽/);
  const coins = progress.coins;
  const r = p.gift();
  assert.equal(r.level, 6);
  assert.equal(r.results.length, 1);
  assert.ok(Catalog.stageAt(6).items.includes(r.results[0].id));
  assert.equal(progress.coins, coins, 'the gift is free');
  assert.deepEqual(progress.gifts, []);
  assert.ok(p.gift().error);
});

test('jumping two levels at once gives both gifts', () => {
  const { p, progress } = make({ level: 6 });
  p.earn(0, xpFor(8) - progress.xp, 'user');
  assert.deepEqual(progress.gifts, [7, 8]);
});

test("tool calls fill today's bonus a point every 20, not every call", () => {
  const { p, progress } = make();
  for (let n = 0; n < 40; n++) p.onTool({ id: 'a' }, { tool: 'edit', rawTool: 'Edit' });
  assert.equal(progress.days[Object.keys(progress.days)[0]].bonus, 2);
  assert.equal(progress.xp, 1);
});

test('the ground grows by level, and a plot already wider keeps what it has', () => {
  assert.deepEqual([1, 2, 3, 4, 7, 10, 12].map(Catalog.landMaxFor), [8, 10, 10, 12, 14, 16, 16]);
  const room = Iso.starterRoom();
  assert.equal(Iso.growsPast(room, 8, 0, 8), true);
  assert.equal(Iso.growsPast(room, -1, 3, 8), true);
  assert.equal(Iso.growsPast(room, 3, 3, 8), false);
  assert.equal(Iso.growsPast(room, 8, 0, 10), false);
  // Laid out to 12 across before the cap: a hole inside can be filled again, but no further out.
  const wide = Iso.blueprintRoom('shop', 12);
  assert.equal(Iso.growsPast(wide, 5, 5, 8), false);
  assert.equal(Iso.growsPast(wide, 12, 0, 8), true);
});

test('ten duplicates in a row make the next pull something new, and something new empties the bar', () => {
  const { p, progress } = make({ level: 3 });
  // Everything at Lv3 owned but one: pulls are duplicates until the bar fills.
  const pool = Catalog.poolFor(3);
  const missing = pool.find((i) => i.rarity === 'common');
  for (const i of pool) if (i !== missing && !progress.owned.includes(i.id)) progress.owned.push(i.id);
  progress.dupes = Catalog.DUPE_PITY;
  const r = p.pull(1).results[0];
  assert.equal(r.id, missing.id);
  assert.equal(r.duplicate, false);
  assert.equal(progress.dupes, 0);
  // A duplicate fills one more pip, up to the top.
  p.pull(1);
  assert.equal(progress.dupes, 1);
  progress.dupes = Catalog.DUPE_PITY;
  p.pull(1);
  assert.equal(progress.dupes, Catalog.DUPE_PITY, 'everything owned: the bar stays full');
});

test("today's tally says where coins and XP came from", () => {
  const { p, progress } = make();
  for (const a of Catalog.ACHIEVEMENTS) progress.achievements[a.id] = 1;
  p.onTurn({ id: 'a', name: 'P' }); // 5 points: a coin, 2 XP
  for (let n = 0; n < 5; n++) p.onActiveMinute(null); // 10 points: 2 more coins, 3 more XP
  const day = progress.days[Object.keys(progress.days)[0]];
  assert.equal(day.coinsBy.turn, 1);
  assert.equal(day.xpBy.turn, 2);
  assert.equal(day.coinsBy.active, 2);
  assert.equal(day.xpBy.active, 3);
  assert.ok(day.coinsBy.checkin >= 3, 'the first minute of the day checks in');
  // Every gain that pops up over a mate has words for what it was for.
  for (const source of ['active', 'flow', 'focus', 'checkin', 'turn', 'tool', 'bonus']) assert.ok(Catalog.EARN[source]?.length === 2, source);
});

test('the computer in use pays a coin every 3 minutes and a point every 2', () => {
  const { p, progress } = make();
  for (const a of Catalog.ACHIEVEMENTS) progress.achievements[a.id] = 1;
  progress.checkIn.last = new Date().toLocaleDateString('sv'); // checked in already: only the minutes count
  const coins = progress.coins;
  const pops = [];
  p.on('coins', (c) => pops.push(c));
  for (let n = 0; n < 15; n++) p.onActiveMinute(null);
  assert.equal(progress.coins - coins, 5);
  assert.equal(progress.xp, 7);
  assert.deepEqual(pops.map((c) => [c.amount, c.source]), Array(5).fill([1, 'active']));
});

test("today's bonus: an AI's work and your own fill the same points, so a day pays the same at most", () => {
  const run = (fill) => {
    const { p, progress, toasts } = make();
    for (const a of Catalog.ACHIEVEMENTS) progress.achievements[a.id] = 1;
    progress.checkIn.last = new Date().toLocaleDateString('sv');
    const coins = progress.coins;
    fill(p);
    return { gained: progress.coins - coins, points: progress.days[Object.keys(progress.days)[0]].bonus, toasts, p, progress };
  };
  const ai = run((p) => { for (let n = 0; n < 150; n++) p.onTurn({ id: 'a', name: 'P' }); });
  const you = run((p) => { for (let n = 0; n < 400; n++) p.onActiveMinute(null); });
  for (const r of [ai, you]) {
    assert.equal(r.points, Catalog.BONUS_POINTS);
    assert.equal(r.gained, Catalog.BONUS_POINTS / Catalog.BONUS_COIN_EVERY + Catalog.BONUS_DONE, 'the coins, and the more for filling it');
    assert.equal(r.progress.xp, Catalog.BONUS_POINTS / Catalog.BONUS_XP_EVERY);
    assert.equal(r.toasts.filter((t) => t.startsWith('🎁 今日獎勵拿滿了')).length, 1, 'filling it is said once');
  }
  // Full: neither pays any more today, and the snapshot says so (the ring round the coin).
  const coins = ai.progress.coins;
  for (let n = 0; n < 30; n++) { ai.p.onActiveMinute(null); ai.p.onTool({ id: 'a' }, { tool: 'edit', rawTool: 'Edit' }); }
  assert.equal(ai.progress.coins, coins);
  assert.equal(ai.p.snapshot().bonus, Catalog.BONUS_POINTS);
});
