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

test('festivals: dates, real pullable items, each in one festival', () => {
  const seen = new Set();
  for (const ev of Catalog.EVENTS) {
    if (ev.from) {
      assert.match(ev.from, /^\d\d-\d\d$/);
      assert.match(ev.to, /^\d\d-\d\d$/);
    } else {
      assert.ok(ev.on === 'easter' || Catalog.FESTIVAL_DAYS[ev.on], `${ev.id}: ${ev.on}`);
      assert.ok(ev.before >= 0 && ev.after >= 0, ev.id);
    }
    assert.ok(Catalog.ITEMS.some((i) => i.id === ev.icon), ev.icon);
    for (const id of ev.items) {
      const item = Catalog.ITEMS.find((i) => i.id === id);
      assert.ok(item && Catalog.RARITY[item.rarity].weight > 0, `${id} is never pulled`);
      assert.ok(!seen.has(id), `${id} in two festivals`);
      seen.add(id);
    }
  }
  for (const days of Object.values(Catalog.FESTIVAL_DAYS)) for (let y = 2026; y <= 2035; y++) assert.match(days[y], /^\d\d-\d\d$/, String(y));
  const on = (y, m, d) => Catalog.eventsAt(new Date(y, m - 1, d, 12)).map((e) => e.id).join('+') || null;
  // Fixed days, and the turn of the year.
  assert.equal(on(2026, 11, 30), null);
  assert.equal(on(2026, 12, 1), 'xmas');
  assert.equal(on(2026, 12, 26), 'xmas');
  assert.equal(on(2026, 12, 27), 'newyear');
  assert.equal(on(2027, 1, 5), 'newyear');
  assert.equal(on(2027, 1, 6), null);
  assert.equal(on(2027, 7, 10), 'summer');
  assert.equal(on(2027, 8, 25), 'summer');
  assert.equal(on(2027, 10, 31), 'halloween');
  // Lunar New Year 2027 is 2/6: a week before to the Lantern Festival, and Valentine's inside it.
  assert.equal(on(2027, 1, 29), null);
  assert.equal(on(2027, 1, 30), 'lunar');
  assert.equal(on(2027, 2, 14), 'valentine+lunar');
  assert.equal(on(2027, 2, 21), 'lunar');
  assert.equal(on(2027, 2, 22), null);
  // Easter 2027 is 3/28, 2028 4/16; Dragon Boat 2027 6/9; Mid-Autumn 2027 9/15.
  assert.equal(on(2027, 3, 17), null);
  assert.equal(on(2027, 3, 18), 'easter');
  assert.equal(on(2027, 4, 4), 'easter');
  assert.equal(on(2028, 4, 23), 'easter');
  assert.equal(on(2028, 4, 24), null);
  assert.equal(on(2027, 6, 2), 'duanwu');
  assert.equal(on(2027, 6, 12), 'duanwu');
  assert.equal(on(2027, 9, 5), 'moon');
  assert.equal(on(2027, 9, 18), 'moon');
  assert.equal(on(2027, 9, 19), null);
  // A run says its own days and the year it began.
  const ny = Catalog.eventsAt(new Date(2027, 0, 2))[0];
  assert.deepEqual([ny.from, ny.to, ny.year], ['12-27', '01-05', 2026]);
});

// Seeded Math.random for the pulls below; counts the calls.
function seeded(run) {
  const realRandom = Math.random;
  let seed = 7;
  const box = { calls: 0 };
  Math.random = () => { box.calls += 1; seed = (seed * 16807) % 2147483647; return seed / 2147483647; };
  try { return run(box); } finally { Math.random = realRandom; }
}

test("during a festival some pulls bring what of its set you don't have yet; once it's all yours, no more", () => {
  const xmas = Catalog.EVENTS.find((e) => e.id === 'xmas');
  const count = (results) => results.filter((r) => xmas.items.includes(r.id)).length;
  seeded((box) => {
    const off = make({ level: 10 });
    const on = make({ level: 10 });
    const outside = count(off.p.pull(10, new Date(2026, 6, 1)).results.concat(off.p.pull(10, new Date(2026, 6, 1)).results));
    const inside = on.p.pull(10, new Date(2026, 11, 20)).results.concat(on.p.pull(10, new Date(2026, 11, 20)).results);
    assert.ok(count(inside) > outside, `${count(inside)} in season, ${outside} out of it`);
    // With the set all owned a pull rolls only which side of the machine, then the item: no festival roll.
    const full = make({ level: 10 });
    full.progress.owned.push(...xmas.items);
    box.calls = 0;
    full.p.pull(10, new Date(2026, 11, 20));
    assert.equal(box.calls, 20);
  });
});

test("out of their days, all the festivals' things together are about OFF_SEASON_SHARE of pulls", () => {
  seeded(() => {
    const { p } = make({ level: 10, coins: 1e6 });
    let festive = 0;
    let all = 0;
    for (let n = 0; n < 400; n++) {
      for (const r of p.pull(10, new Date(2026, 6, 1)).results) { all += 1; if (Catalog.FESTIVE.has(r.id)) festive += 1; }
    }
    const share = festive / all;
    assert.ok(Math.abs(share - Catalog.OFF_SEASON_SHARE) < 0.03, `${(share * 100).toFixed(1)}%`);
    // The odds the 招募 page shows add up.
    const odds = Catalog.rarityOdds(Catalog.poolFor(10));
    assert.ok(Math.abs(Object.values(odds).reduce((a, b) => a + b, 0) - 1) < 1e-9);
  });
});

test('a festival is announced once a year, the first minute at the computer during it; two at once, both', () => {
  const { p, toasts } = make();
  p.festival(new Date(2026, 6, 1));
  assert.equal(toasts.length, 0);
  p.festival(new Date(2026, 11, 2, 9));
  p.festival(new Date(2026, 11, 20, 9));
  assert.equal(toasts.filter((t) => t.includes('聖誕節')).length, 1);
  assert.match(toasts[0], /12\/26/);
  p.festival(new Date(2027, 11, 3, 9));
  assert.equal(toasts.filter((t) => t.includes('聖誕節')).length, 2);
  p.festival(new Date(2027, 1, 14, 9));
  p.festival(new Date(2027, 1, 15, 9));
  assert.equal(toasts.filter((t) => t.includes('情人節') || t.includes('春節')).length, 2);
});

test('a longer route gives its free pulls to whoever is past the new stops already, once', () => {
  const { p, progress } = make({ level: 30 });
  const added = Catalog.STAGES.map((s) => s.level).filter((l) => l > 10);
  assert.deepEqual(progress.gifts, added);
  assert.equal(progress.routeEnd, Catalog.TOP_LEVEL);
  p.gift();
  new Progress({ progress, touchProgress() {} }); // opened again
  assert.deepEqual(progress.gifts, added.slice(1));
  // Part of the way up: only the stops reached; the next one comes with its level, not twice.
  const mid = make({ level: 13 });
  assert.deepEqual(mid.progress.gifts, [11, 12, 13]);
  mid.p.earn(0, xpFor(14) - mid.progress.xp, 'user');
  assert.deepEqual(mid.progress.gifts, [11, 12, 13, 14]);
  assert.deepEqual(make({ level: 10 }).progress.gifts, []);
});
