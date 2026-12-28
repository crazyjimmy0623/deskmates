'use strict';
// Two computers with one save: joining what both did (sync-merge.js), and the rounds that carry it
// (sync.js) against a pretend server that now and then loses an answer. Run with: node --test scripts/sync-merge.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const Module = require('node:module');

let dir = '';
const load = Module._load;
Module._load = function (request, ...rest) { return request === 'electron' ? { app: { getPath: () => dir } } : load.call(this, request, ...rest); };
const { Store } = require('../src/main/store');
const { Sync } = require('../src/main/sync');
Module._load = load;
const { merge } = require('../src/main/sync-merge');
const { Progress, dayKey } = require('../src/main/progress');
const Code = require('../src/main/sync-code');
const Catalog = require('../src/shared/catalog');

const TODAY = '2026-12-28';
const copy = (v) => JSON.parse(JSON.stringify(v));
function save(progress = {}, { room = null, settings = {} } = {}) {
  return {
    v: 1, layoutVersion: 13, room,
    progress: {
      coins: 100, xp: 1000, owned: ['skin:office'], achievements: {}, stats: { turns: 10, checkInBest: 5, streak: 1, focus: 0 },
      checkIn: { last: '2026-12-27', streak: 5 }, gifts: [], dupes: 0, days: { '2026-12-27': { turns: 3, projects: { a: 3 } } }, routeEnd: Catalog.TOP_LEVEL, ...progress,
    },
    settings: { userName: '你', characters: { user: { skin: 'office', accessory: null }, projects: {}, residents: [], drawings: [] }, ...settings },
  };
}
// The save after `change` on one computer.
const after = (base, change) => { const s = copy(base); change(s.progress, s); return s; };
const join = (base, here, theirs, today = TODAY) => {
  const before = JSON.stringify([base, here, theirs]);
  const out = merge(base, here, theirs, today);
  assert.equal(JSON.stringify([base, here, theirs]), before, 'the three saves are left as they were');
  return out;
};

test('what is counted adds up, whatever is spent comes off', () => {
  const base = save();
  const here = after(base, (p) => { p.coins += 7; p.xp += 30; p.stats.turns += 2; p.stats.focus += 0.4; p.days[TODAY] = { turns: 2, projects: { a: 1, b: 1 } }; });
  const theirs = after(base, (p) => { p.coins -= 40; p.xp += 5; p.stats.turns += 3; p.stats.focus += 0.32; p.days[TODAY] = { turns: 3, projects: { a: 3 } }; });
  const { doc, gave } = join(base, here, theirs);
  assert.deepEqual([doc.progress.coins, doc.progress.xp, doc.progress.stats.turns, doc.progress.stats.focus], [67, 1035, 15, 0.72]);
  assert.deepEqual(doc.progress.days[TODAY], { turns: 5, projects: { a: 4, b: 1 } });
  assert.deepEqual(doc.progress.days['2026-12-27'], { turns: 3, projects: { a: 3 } });
  assert.deepEqual(gave, { here: [], theirs: [] });
});

test('the check-ins are the days either checked in on', () => {
  const run = (a, b) => join(save({ checkIn: { last: '2026-12-24', streak: 30 } }), save({ checkIn: a }), save({ checkIn: b })).doc.progress;
  // The one that went wrong: this Mac was there on the 25th, the other computer from the 26th on, starting over.
  assert.deepEqual(run({ last: '2026-12-25', streak: 31 }, { last: '2026-12-27', streak: 2 }).checkIn, { last: '2026-12-27', streak: 33 });
  assert.equal(run({ last: '2026-12-25', streak: 31 }, { last: '2026-12-27', streak: 2 }).stats.checkInBest, 33);
  assert.deepEqual(run({ last: '2026-12-27', streak: 2 }, { last: '2026-12-25', streak: 31 }).checkIn, { last: '2026-12-27', streak: 33 });
  assert.deepEqual(run({ last: '2026-12-25', streak: 31 }, { last: '2026-12-25', streak: 31 }).checkIn, { last: '2026-12-25', streak: 31 });
  assert.deepEqual(run({ last: '2026-12-25', streak: 31 }, { last: '2026-12-27', streak: 1 }).checkIn, { last: '2026-12-27', streak: 1 }, 'a day nobody was there still ends the run');
  assert.deepEqual(run({ last: '', streak: 0 }, { last: '2026-12-27', streak: 1 }).checkIn, { last: '2026-12-27', streak: 1 });
  assert.deepEqual(run({ last: '2026-12-27', streak: 4 }, { last: '2099-01-01', streak: 1 }).checkIn, { last: '2026-12-27', streak: 4 }, 'a clock that was years ahead');
  assert.deepEqual(join(save({ checkIn: { last: '2027-01-01', streak: 3 } }), save({ checkIn: { last: '2027-01-02', streak: 4 } }), save({ checkIn: { last: '2027-01-03', streak: 1 } }), '2027-01-03').doc.progress.checkIn, { last: '2027-01-03', streak: 5 });
});

test('what pays once a day pays once', () => {
  const base = save();
  const paid = (coins) => (p) => { p.coins += coins + 4; p.xp += 5 + 2; p.checkIn = { last: TODAY, streak: 6 }; p.days[TODAY] = { turns: 1, coinsBy: { checkin: coins, turn: 4 }, xpBy: { checkin: 5, turn: 2 } }; };
  const { progress: p } = join(base, after(base, paid(8)), after(base, paid(3))).doc;
  assert.equal(p.coins, 100 + 8 + 4 + 4);
  assert.equal(p.xp, 1000 + 5 + 2 + 2);
  assert.deepEqual(p.days[TODAY], { turns: 2, coinsBy: { checkin: 8, turn: 8 }, xpBy: { checkin: 5, turn: 4 } });
  assert.equal(p.checkIn.streak, 6);
});

test('today\'s bonus: never past full, and full only where it was paid', () => {
  const full = Catalog.BONUS_POINTS;
  const at = (b, l, r) => join(...[b, l, r].map((bonus) => save({ days: { [TODAY]: { turns: 0, bonus } } }))).doc.progress.days[TODAY].bonus;
  assert.equal(at(10, 20, 35), 45);
  assert.equal(at(full - 20, full - 5, full - 5), full - 1, 'nobody was paid for filling it: the next point does');
  assert.equal(at(full - 20, full, full - 5), full);
});

test('the collection is everything either has; the same find on both is a duplicate for one', () => {
  const found = Catalog.ITEMS.filter((i) => i.rarity === 'common').slice(0, 3).map((i) => i.id);
  const base = save();
  const here = after(base, (p) => { p.owned.push(found[0], found[1]); p.coins -= 20; });
  const theirs = after(base, (p) => { p.owned.push(found[1], found[2]); p.coins -= 20; });
  const { progress: p } = join(base, here, theirs).doc;
  assert.deepEqual(p.owned, ['skin:office', found[1], found[2], found[0]]);
  assert.equal(p.coins, 60 + Catalog.DUPLICATE_REFUND);
});

test('an achievement reached on both is paid once, the first time counts', () => {
  const a = Catalog.ACHIEVEMENTS[0];
  const base = save();
  const got = (when) => (p) => { p.achievements[a.id] = when; p.coins += a.reward; };
  const { progress: p } = join(base, after(base, got(2000)), after(base, got(1000))).doc;
  assert.deepEqual([p.coins, p.achievements[a.id]], [100 + a.reward, 1000]);
});

test('a free pull waits until one of them takes it', () => {
  const xp = (level) => 50 * (level - 1) ** 2;
  const gifts = (b, l, r) => join(...[b, l, r].map(([level, list]) => save({ xp: xp(level), gifts: list }))).doc.progress.gifts;
  assert.deepEqual(gifts([11, [11]], [11, [11]], [11, [11]]), [11]);
  assert.deepEqual(gifts([11, [11]], [11, []], [11, [11]]), [], 'taken here');
  assert.deepEqual(gifts([11, [11]], [11, [11]], [12, [12]]), [12], 'taken there, and one more reached');
  assert.deepEqual(gifts([10, []], [11, []], [11, [11]]), [], 'reached on both, taken on one');
  assert.deepEqual(gifts([10, []], [11, [11]], [10, []]), [11]);
});

test('settings: whichever side changed it, the server\'s when both did; characters one by one', () => {
  const base = save({}, { settings: { characters: { user: { skin: 'office', accessory: null }, projects: { p: { skin: 'cat' }, q: { skin: 'cat' } }, residents: [{ id: 'r1', name: 'a' }, { id: 'r2', name: 'b' }], drawings: [{ id: 'd1', name: 'x', art: [1] }] } } });
  const here = after(base, (_, s) => { const c = s.settings.characters; s.settings.userName = '甲'; c.user.skin = 'knight'; delete c.projects.p; c.residents.push({ id: 'r3', name: 'c' }); c.drawings[0].art = [2]; });
  const theirs = after(base, (_, s) => { const c = s.settings.characters; c.user.accessory = 'hat'; c.projects.q.skin = 'robot'; c.residents.shift(); c.drawings[0].art = [3]; c.drawings[0].name = 'y'; });
  const { doc, gave } = join(base, here, theirs);
  assert.deepEqual(doc.settings, {
    userName: '甲',
    characters: { user: { skin: 'knight', accessory: 'hat' }, projects: { q: { skin: 'robot' } }, residents: [{ id: 'r2', name: 'b' }, { id: 'r3', name: 'c' }], drawings: [{ id: 'd1', name: 'y', art: [3] }] },
  });
  assert.deepEqual(gave, { here: ['d1'], theirs: [] });
});

test('the room: the side that changed it; both: the last change stays, the other is paid back', () => {
  const base = save({ built: 50, roomAt: 1 }, { room: { objects: [1] } });
  const build = (n, cost, at) => (p, s) => { s.room = { objects: [1, n] }; p.coins -= cost; p.built += cost; p.roomAt = at; };
  const one = join(base, after(base, build(2, 30, 9)), after(base, (p) => { p.coins += 5; }));
  assert.deepEqual([one.doc.room.objects, one.doc.progress.coins, one.doc.progress.built, one.doc.progress.roomAt, one.gave], [[1, 2], 75, 80, 9, { here: [], theirs: [] }]);
  const mine = join(base, after(base, build(2, 30, 9)), after(base, build(3, 20, 8)));
  assert.deepEqual([mine.doc.room.objects, mine.doc.progress.coins, mine.doc.progress.built, mine.doc.progress.roomAt, mine.gave], [[1, 2], 70, 80, 9, { here: [], theirs: ['room'] }]);
  const other = join(base, after(base, build(2, 30, 8)), after(base, build(3, 20, 9)));
  assert.deepEqual([other.doc.room.objects, other.doc.progress.coins, other.doc.progress.built, other.doc.progress.roomAt, other.gave], [[1, 3], 80, 70, 9, { here: ['room'], theirs: [] }]);
});

test('no save to count from: the higher counts, both collections, the server\'s coins', () => {
  const l = save({ coins: 90, xp: 1200, owned: ['skin:office', 'skin:cat'], stats: { turns: 12 }, days: { [TODAY]: { turns: 2, coinsBy: { checkin: 8 } } }, checkIn: { last: '2026-12-26', streak: 9 } });
  const r = save({ coins: 140, xp: 1100, owned: ['skin:office', 'skin:robot'], stats: { turns: 11 }, days: { [TODAY]: { turns: 5, coinsBy: { checkin: 8 } } }, checkIn: { last: '2026-12-27', streak: 1 } });
  const { progress: p } = join(null, l, r).doc;
  assert.deepEqual([p.coins, p.xp, p.stats.turns, p.days[TODAY].turns, p.days[TODAY].coinsBy.checkin, p.checkIn.streak], [140, 1200, 12, 5, 8, 10]);
  assert.deepEqual(p.owned, ['skin:office', 'skin:robot', 'skin:cat']);
});

test('nothing new on one side: the other side\'s, untouched', () => {
  const base = save({ seen: { m: 3 } });
  const theirs = after(base, (p, s) => { p.coins = 5; p.seen.m = 4; p.stats.turns = 11; s.room = { objects: [] }; s.settings.userName = '乙'; });
  assert.deepEqual(join(base, base, theirs).doc, theirs);
  assert.equal(JSON.stringify(join(theirs, theirs, theirs).doc), JSON.stringify(theirs), 'in the same order too');
});

// ---- The rounds -----------------------------------------------------------------------------------

// sync-server/src/index.js in a few lines. `lose(method)`: what goes wrong with this call (null | 'before' it arrives | 'after').
function pretendServer() {
  const s = { row: null, lose: () => null, writes: 0 };
  s.call = async (method, code, query, body) => {
    const how = s.lose(method);
    await null;
    if (how === 'before') throw new Error('no way there');
    let r;
    if (method === 'GET') r = !s.row ? { status: 404 } : query === `?have=${s.row.rev}` ? { status: 304 } : { status: 200, data: { ...s.row } };
    else if (!s.row && body.base) r = { status: 404 };
    else if (s.row && s.row.rev !== body.base) r = { status: 409, data: { ...s.row } };
    else { s.row = { rev: (s.row?.rev || 1000) + 1, data: body.data }; s.writes++; r = { status: 200, data: { rev: s.row.rev } }; }
    await null;
    if (how === 'after') throw new Error('no answer');
    return r;
  };
  return s;
}
const made = [];
function computer(server) {
  dir = fs.mkdtempSync(path.join(os.tmpdir(), 'desk-sync-'));
  const c = { dir, tooks: [], toasts: [] };
  made.push(dir);
  c.open = () => {
    dir = c.dir;
    c.store = new Store();
    c.progress = new Progress(c.store);
    c.progress.on('toast', (t) => c.toasts.push(t.text));
    c.sync = new Sync(c.store, { server: 'http://nowhere' });
    c.sync.joined = (level) => c.progress.joined(level);
    c.sync.call = server.call;
    c.sync.on('took', (t) => c.tooks.push(t));
  };
  // As if the power went: what was not yet on disk is gone.
  c.crash = () => { clearTimeout(c.store.saveTimer); clearTimeout(c.sync.pushTimer); c.open(); };
  c.quiet = () => { clearTimeout(c.store.saveTimer); clearTimeout(c.sync.pushTimer); };
  c.aside = (name) => fs.readdirSync(c.dir).filter((f) => f.startsWith(`deskmates.${name}-`)).length;
  c.open();
  return c;
}
test.after(() => { for (const d of made) fs.rmSync(d, { recursive: true, force: true }); });
async function pair(t, n = 2) {
  const server = pretendServer();
  const all = [computer(server)];
  await all[0].sync.create();
  for (let i = 1; i < n; i++) { const c = computer(server); assert.equal((await c.sync.join(all[0].sync.code)).ok, true); all.push(c); }
  t.after(() => all.forEach((c) => c.quiet()));
  return { server, all, A: all[0], B: all[1] };
}

test('both at work: each keeps its own, both see both, nobody says anything', async (t) => {
  const { A, B } = await pair(t);
  for (let i = 0; i < 5; i++) {
    A.progress.onTurn({ id: 'a', name: 'one' });
    B.progress.onTurn({ id: 'b', name: 'two' });
    assert.equal(await A.sync.run(), 'ok');
    assert.equal(await B.sync.run(), 'ok');
  }
  await A.sync.run();
  assert.deepEqual([A.store.progress.stats.turns, B.store.progress.stats.turns], [10, 10]);
  assert.deepEqual(A.store.progress.days[dayKey()].projects, { one: 5, two: 5 });
  assert.equal(A.store.progress.coins, B.store.progress.coins);
  assert.deepEqual([...A.tooks, ...B.tooks].filter((x) => x.room || x.late), []);
  assert.deepEqual([A, B].map((c) => c.aside('before-sync')), [0, 1], 'only the save B had before it joined');
});

test('a room being built stays while the other computer earns; built on both, the last one stays', async (t) => {
  const { A, B } = await pair(t);
  A.store.setRoom({ objects: [] });
  A.store.progress.coins = 500; A.progress.commit();
  await A.sync.run(); await B.sync.run();
  A.progress.onBug('a'); await A.sync.run();
  B.store.setRoom({ objects: [1] }); B.progress.spend(12);
  const told = [];
  B.store.on('room', () => told.push('room'));
  await B.sync.run();
  assert.deepEqual([B.store.room.objects, told], [[1], []], 'and it is not drawn anew');
  await A.sync.run();
  assert.deepEqual(A.store.room.objects, [1]);
  const coins = A.store.progress.coins;
  A.store.setRoom({ objects: [1, 2] }); A.progress.spend(20); A.store.progress.roomAt = 5e12;
  B.store.setRoom({ objects: [1, 3] }); B.progress.spend(30); B.store.progress.roomAt = 6e12;
  await A.sync.run(); await B.sync.run(); await A.sync.run();
  for (const c of [A, B]) assert.deepEqual([c.store.room.objects, c.store.progress.coins], [[1, 3], coins - 30]);
  assert.equal(B.tooks.at(-1).room, true);
  assert.equal(B.aside('other-computer'), 1, 'the room that gave way is in a file');
});

test('a room edit still on its way when the other room comes in: both count, the last one stays', async (t) => {
  const { A, B } = await pair(t);
  A.store.setRoom({ objects: [] }, { auto: true });
  A.store.progress.coins = 500; A.progress.commit();
  assert.equal(A.store.progress.roomAt, undefined, 'the first room is nobody\'s work');
  await A.sync.run(); await B.sync.run();
  const { coins } = B.store.progress;
  A.store.setRoom({ objects: ['house'] }); A.progress.spend(200); await A.sync.run();
  B.progress.spend(5); // paid at once; the room itself comes a moment later
  await new Promise((r) => setTimeout(r, 5));
  B.sync.beforeTake = async () => { B.sync.beforeTake = async () => {}; await null; B.store.setRoom({ objects: ['chair'] }); };
  await B.sync.run(); await A.sync.run();
  for (const c of [A, B]) assert.deepEqual([c.store.room.objects, c.store.progress.coins], [['chair'], coins - 5]);
  assert.deepEqual([B.tooks.at(-1).room, B.aside('other-computer')], [true, 1]);
  B.sync.beforeTake = async () => { throw new Error('no page'); };
  A.progress.onBug('a'); await A.sync.run();
  assert.equal(await B.sync.run(), 'ok', 'a page that is gone holds nothing up');
});

test('a level only the two together reach is reached, once', async (t) => {
  const { A, B } = await pair(t);
  for (const c of [A, B]) for (const a of Catalog.ACHIEVEMENTS) c.store.progress.achievements[a.id] = 1;
  A.store.progress.xp = 50 * 5 ** 2 - 6; A.progress.commit(); // six short of Lv6
  await A.sync.run(); await B.sync.run();
  A.progress.earn(0, 4); A.progress.commit();
  B.progress.earn(0, 4); B.progress.commit();
  await A.sync.run(); await B.sync.run(); await A.sync.run();
  for (const c of [A, B]) assert.deepEqual(c.store.progress.gifts, [6]);
  assert.equal([...A.toasts, ...B.toasts].filter((x) => /Lv\.6/.test(x)).length, 1);
});

test('news after a while apart is said once', async (t) => {
  const { A, B } = await pair(t);
  A.progress.onBug('a'); await A.sync.run();
  B.store.settings.sync.at = Date.now() - 3 * 3600e3;
  await B.sync.run();
  A.progress.onBug('a'); await A.sync.run(); await B.sync.run();
  assert.deepEqual(B.tooks.map((x) => x.late), [true, false]);
});

test('the update from 0.1.16: a link without the save it agreed on', async (t) => {
  const { A, B } = await pair(t);
  for (const c of [A, B]) { const { code, rev, hash, at } = c.store.settings.sync; c.store.settings.sync = { code, rev, hash, at, sent: [] }; }
  A.progress.onTurn({ id: 'a', name: 'one' });
  await A.sync.run();
  assert.equal(await B.sync.run(), 'ok');
  assert.equal(B.store.progress.stats.turns, 1);
  A.progress.onTurn({ id: 'a', name: 'one' }); B.progress.onTurn({ id: 'b', name: 'one' });
  await A.sync.run(); await B.sync.run(); await A.sync.run();
  assert.deepEqual([A, B].map((c) => c.store.progress.stats.turns), [3, 3]);
});

test('an older copy of the save put back: what it had already sent does not count twice', async (t) => {
  const { A, B } = await pair(t);
  A.progress.onTurn({ id: 'a', name: 'one' }); A.progress.onTurn({ id: 'a', name: 'one' });
  A.store.flush();
  const file = path.join(A.dir, 'deskmates.json');
  const old = fs.readFileSync(file);
  await A.sync.run();
  B.progress.onTurn({ id: 'b', name: 'one' }); await B.sync.run();
  A.quiet(); fs.writeFileSync(file, old); A.open();
  await A.sync.run(); await B.sync.run();
  assert.deepEqual([A, B].map((c) => c.store.progress.stats.turns), [3, 3]);
  assert.equal(A.aside('before-sync'), 1);
});

// Anything in any order, answers lost, power cuts: in the end every computer has the same save, and
// everything that was done is in it exactly once.
test('a long time of it: nothing is lost and nothing counts twice', async (t) => {
  let seed = 7;
  const random = () => { seed = (seed * 16807) % 2147483647; return seed / 2147483647; };
  for (let game = 0; game < 8; game++) {
    const { server, all } = await pair(t, 2 + (game % 2));
    let turns = 0; let spent = 0; const found = new Set();
    all[0].store.progress.coins = 5000; for (const a of Catalog.ACHIEVEMENTS) all[0].store.progress.achievements[a.id] = 1;
    all[0].progress.commit();
    await all[0].sync.run(); for (const c of all) await c.sync.run();
    const bonusFree = 5000;
    server.lose = () => { const x = random(); return x < 0.12 ? 'before' : x < 0.24 ? 'after' : null; };
    for (let step = 0; step < 120; step++) {
      const c = all[Math.floor(random() * all.length)];
      const x = random();
      if (x < 0.35) { c.progress.onTurn({ id: 'a', name: `p${Math.floor(random() * 3)}` }); turns++; } else if (x < 0.45) { c.progress.spend(3); spent += 3; } else if (x < 0.5) {
        const id = Catalog.ITEMS[Math.floor(random() * Catalog.ITEMS.length)].id;
        if (!all.some((o) => o.store.progress.owned.includes(id))) { c.store.progress.owned.push(id); found.add(id); c.progress.commit(); }
      } else if (x < 0.55) { c.store.flush(); c.crash(); } else if (x < 0.6) { c.store.flush(); await c.sync.run(); c.crash(); } else await c.sync.run();
    }
    server.lose = () => null;
    for (let i = 0; i < 2; i++) for (const c of all) assert.equal(await c.sync.run(), 'ok');
    for (const c of all) {
      const p = c.store.progress;
      assert.equal(p.stats.turns, turns, `game ${game}: turns`);
      assert.equal(Object.values(p.days).reduce((n, d) => n + d.turns, 0), turns);
      const earned = Object.values(p.days).flatMap((d) => Object.values(d.coinsBy || {})).reduce((a, b) => a + b, 0);
      assert.equal(p.coins, bonusFree + earned - spent, `game ${game}: coins`);
      for (const id of found) assert.ok(p.owned.includes(id));
      assert.deepEqual(c.sync.doc(), all[0].sync.doc());
      assert.equal(c.store.settings.sync.rev, server.row.rev);
    }
    assert.equal(Code.open(all[0].store.settings.sync.code, server.row.data).progress.stats.turns, turns);
  }
});
