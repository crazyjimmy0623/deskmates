// Joins made-up saves of two computers with the Windows app's sync-merge.js and writes them down with
// what came out:
//   node tools/deskart/record-merge.js <deskmates repo> <out dir>
// deskart-check merge <out dir> joins the same ones with DeskCore/SyncMerge.swift and compares.
const fs = require('fs');
const path = require('path');
const [, , repo = '..', out = '/tmp/deskart'] = process.argv;
const { merge } = require(path.resolve(repo, 'src/main/sync-merge.js'));
const { ITEMS, ACHIEVEMENTS } = require(path.resolve(repo, 'src/shared/catalog.js'));

let seed = 4242;
const random = () => { seed = (seed * 16807) % 2147483647; return seed / 2147483647; };
const upTo = (n) => Math.floor(random() * n);
const one = (list) => list[upTo(list.length)];
const maybe = (chance) => random() < chance;
const copy = (v) => JSON.parse(JSON.stringify(v));
const TODAY = '2027-01-02';
const day = (back) => new Date(Date.parse(`${TODAY}T00:00:00Z`) - back * 86400000).toISOString().slice(0, 10);
const room = () => ({ iso: 5, objects: Array.from({ length: upTo(4) }, () => ({ type: one(['desk', 'plant', 'lamp']), x: upTo(8), flip: maybe(0.5) })), rails: null });
const mate = () => ({ id: `m${upTo(6)}`, name: one(['a', 'b', '小明']), skin: one(['office', 'cat']), accessory: one([null, 'hat']) });
const unlike = (list) => list.filter((x, i) => list.findIndex((y) => y.id === x.id) === i);

// Something happens on a computer, in the save `s`.
const EVENTS = [
  (p) => { const n = upTo(9); p.coins += n; p.xp += upTo(400); const d = (p.days[day(upTo(3))] ||= { turns: 0, projects: {} }); d.turns = (d.turns || 0) + 1; d.projects ||= {}; const k = one(['a', 'b', '專案']); d.projects[k] = (d.projects[k] || 0) + 1; d.coinsBy ||= {}; d.coinsBy.turn = (d.coinsBy.turn || 0) + n; p.stats.turns = (p.stats.turns || 0) + 1; },
  (p) => { const back = upTo(3); const last = day(back); if (p.checkIn.last >= last) return; p.checkIn = { last, streak: p.checkIn.last === day(back + 1) ? p.checkIn.streak + 1 : 1 }; const n = Math.min(10, 2 + p.checkIn.streak); p.coins += n; p.xp += 5; const d = (p.days[last] ||= { turns: 0 }); d.coinsBy = { ...d.coinsBy, checkin: n }; d.xpBy = { ...d.xpBy, checkin: 5 }; },
  (p) => { const d = (p.days[TODAY] ||= { turns: 0 }); const had = d.bonus || 0; if (had >= 300) return; d.bonus = Math.min(300, had + upTo(200)); if (d.bonus === 300) { p.coins += 10; d.coinsBy = { ...d.coinsBy, bonus: 10 }; } },
  (p) => { const { id } = one(ITEMS); if (p.owned.includes(id)) p.coins += 3; else p.owned.push(id); p.coins -= 10; p.dupes = upTo(10); },
  (p) => { const a = one(ACHIEVEMENTS); if (!p.achievements[a.id]) { p.achievements[a.id] = 1000 + upTo(1000); p.coins += a.reward; } },
  (p) => { if (p.gifts.length) p.gifts.shift(); },
  (p) => { p.stats.focus = Math.round(((p.stats.focus || 0) + 0.12 * (1 + upTo(20))) * 100) / 100; p.stats.maxHelpers = Math.max(p.stats.maxHelpers || 0, upTo(9)); },
  (p, s) => { const cost = upTo(40) - 10; s.room = maybe(0.05) ? null : room(); p.coins -= cost; p.built = (p.built || 0) + cost; if (maybe(0.8)) p.roomAt = 1e12 + upTo(1000); },
  (p, s) => { s.settings.userName = one(['你', '甲', '乙']); },
  (p, s) => { const c = s.settings.characters; c.user = { ...c.user, [one(['skin', 'accessory'])]: one(['cat', 'hat', null]) }; if (maybe(0.5)) c.projects[one(['p', 'q'])] = { skin: one(['cat', 'office']) }; else delete c.projects[one(['p', 'q'])]; },
  (p, s) => { const list = one(['residents', 'customs', 'drawings']); const c = s.settings.characters; c[list] = maybe(0.3) ? c[list].slice(1) : unlike([...c[list], mate()]); },
  (p, s) => { const c = s.settings.characters; for (const x of c.drawings) x.name = one(['a', 'b', 'c']); c.fits = { ...c.fits, [one(['cat', 'fox'])]: { eyes: [upTo(3), upTo(3)] } }; },
  (p) => { p.seen = { ...p.seen, [one(['A', 'B'])]: upTo(50) }; p.festivals = { ...p.festivals, [one(['xmas', 'newyear'])]: 2026 + upTo(2) }; if (maybe(0.3)) p.routeEnd = one([10, 16, 22]); if (maybe(0.2)) p.later = one([1, [1, 2], { x: 1 }]); },
];
const happen = (s, n) => { const o = copy(s); for (let i = 0; i < n; i++) one(EVENTS)(o.progress, o); return o; };
const start = () => ({
  v: 1, layoutVersion: 13, room: maybe(0.8) ? room() : null,
  progress: { coins: upTo(300), xp: upTo(9000), owned: ITEMS.filter(() => maybe(0.1)).map((i) => i.id), achievements: {}, stats: { turns: upTo(50), checkInBest: upTo(9) }, checkIn: maybe(0.1) ? { last: '', streak: 0 } : { last: day(1 + upTo(5)), streak: 1 + upTo(20) },
    gifts: [2, 5, 11, 12].filter(() => maybe(0.4)), dupes: 0, days: Object.fromEntries(Array.from({ length: maybe(0.1) ? 119 : upTo(8) }, (_, i) => [day(i + 1), { turns: upTo(5) }])) },
  settings: { userName: '你', pomodoro: { focus: 25, break: 5 }, characters: { user: { skin: 'office', accessory: null }, projects: {}, residents: unlike([mate(), mate()]), customs: [], drawings: unlike([mate()]) } },
});

const cases = [];
for (let i = 0; i < 1500; i++) {
  const base = happen(start(), upTo(6));
  const here = happen(base, upTo(9));
  const theirs = happen(base, upTo(9));
  if (maybe(0.03)) theirs.progress.checkIn = { last: '2099-02-31', streak: 3 };
  const known = maybe(0.85);
  const { doc, gave } = merge(known ? base : null, here, theirs, TODAY);
  cases.push({ base: known ? base : null, here, theirs, today: TODAY, doc, gave: { here: gave.here.sort(), theirs: gave.theirs.sort() } });
}
fs.mkdirSync(out, { recursive: true });
fs.writeFileSync(path.join(out, 'merge-js.json'), JSON.stringify(cases));
console.log(`${cases.length} joinings, ${cases.filter((c) => c.gave.here.length + c.gave.theirs.length).length} with something giving way -> ${out}`);
