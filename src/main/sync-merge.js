// Two computers changed the same save since they last agreed: one save with what both did.
//
// `base` is the save they agreed on, `here` this computer's now, `theirs` the one on the server. What
// is counted (coins, XP, the stats, each day's work) is theirs plus what was added here since; what is
// collected (items, achievements, days) is everything either has; the check-ins are the days either
// checked in on. What pays once a day pays once, whichever computers it happened on. A setting is
// whichever side changed it, the server's when both did. The room is one piece: changed on both, the one
// changed last stays, and what the other one cost to build is given back.
//
// Nothing here is changed in place, and nothing is read but the three saves and the day it is. The macOS
// app does exactly the same (mac/Sources/DeskCore/SyncMerge.swift; mac/tools/deskart/record-merge.js
// compares the two).
const { ITEMS, RARITY, ACHIEVEMENTS, BONUS_POINTS, DUPLICATE_REFUND } = require('../shared/catalog');
const { levelFor, KEEP_DAYS } = require('./progress');

// Where a day's coins and XP came from that pay once a day (progress.js tally).
const ONCE = ['checkin', 'bonus'];
// Records, not counts.
const BEST = new Set(['maxHelpers', 'checkInBest']);

const isObject = (v) => !!v && typeof v === 'object' && !Array.isArray(v);
const num = (v) => (typeof v === 'number' && Number.isFinite(v) ? v : 0);
const cents = (v) => Math.round(v * 100) / 100; // pomodoros count in hundredths
const keysOf = (...all) => [...new Set(all.flatMap((o) => (isObject(o) ? Object.keys(o) : [])))];
const get = (o, k) => (isObject(o) && Object.hasOwn(o, k) ? o[k] : undefined);
// `__proto__` as a key would be the object's parent, not a key.
const put = (o, k, v) => { if (v !== undefined && k !== '__proto__') o[k] = v; };

// The same value, in whatever order its keys are.
function same(a, b) {
  if (a === b) return true;
  if (Array.isArray(a)) return Array.isArray(b) && a.length === b.length && a.every((v, i) => same(v, b[i]));
  if (!isObject(a) || !isObject(b)) return false;
  const ka = Object.keys(a);
  return ka.length === Object.keys(b).length && ka.every((k) => Object.hasOwn(b, k) && same(a[k], b[k]));
}

const named = (list) => Array.isArray(list) && list.length > 0 && list.every((x) => isObject(x) && typeof x.id === 'string');
const listed = (list) => list === undefined || (Array.isArray(list) && (!list.length || named(list)));

// Whichever side changed it; both: object by object, list by list (things with an id), else the server's.
// `gave` hears of a thing with an id that was changed on both, where this computer's gives way.
function three(b, l, r, gave = () => {}) {
  if (same(l, b) || same(l, r)) return r;
  if (same(r, b)) return l;
  if (isObject(l) && isObject(r)) {
    const out = {};
    for (const k of keysOf(r, l)) put(out, k, three(get(b, k), get(l, k), get(r, k), gave));
    return out;
  }
  if ((named(l) || named(r)) && listed(l) && listed(r)) {
    const by = (list) => new Map((Array.isArray(list) ? list : []).filter(isObject).map((x) => [x.id, x]));
    const [B, L, R] = [by(b), by(l), by(r)];
    const out = [];
    for (const id of new Set([...R.keys(), ...L.keys()])) {
      const [x, y, z] = [B.get(id), L.get(id), R.get(id)];
      // One drawing or character is one piece: half of each would be neither.
      if (same(y, x) || same(y, z)) { if (z) out.push(z); } else if (same(z, x)) { if (y) out.push(y); } else {
        if (y && z) gave(id);
        out.push(z || y); // changed on one side, gone on the other: it stays
      }
    }
    return out;
  }
  return r === undefined ? l : r;
}

// Counts, one inside another: theirs, and what was added here.
function sum(b, l, r) {
  if (l === undefined || r === undefined) return l === undefined ? r : l;
  if (typeof l === 'number' && typeof r === 'number') return Math.max(0, cents(r + l - num(b)));
  if (isObject(l) && isObject(r)) {
    const out = {};
    for (const k of keysOf(r, l)) put(out, k, sum(get(b, k), get(l, k), get(r, k)));
    return out;
  }
  return three(b, l, r);
}

const highest = (l, r) => {
  const out = {};
  for (const k of keysOf(r, l)) put(out, k, Math.max(num(get(l, k)), num(get(r, k))));
  return out;
};

// A day as a number, so that the next day is one more. null = not a day.
const dayName = (n) => new Date(n * 86400000).toISOString().slice(0, 10);
function dayNo(key) {
  const at = typeof key === 'string' && /^\d{4}-\d\d-\d\d$/.test(key) ? Date.parse(`${key}T00:00:00Z`) / 86400000 : NaN;
  return Number.isInteger(at) && dayName(at) === key ? at : null;
}

// Each side's check-ins are a run of days that ends on its last one. Two runs that touch are one run.
// A day still to come (a clock that was wrong) is no check-in; tomorrow may be today further east.
function checkIns(l, r, today) {
  const run = (c) => {
    const end = dayNo(get(c, 'last'));
    return end === null || end > today + 1 ? null : { end, start: end - Math.max(1, num(get(c, 'streak'))) + 1 };
  };
  const [a, b] = [run(l), run(r)];
  if (!a || !b) return a ? l : r;
  const [late, early] = a.end >= b.end ? [a, b] : [b, a];
  const start = early.end >= late.start - 1 ? Math.min(early.start, late.start) : late.start;
  return { ...r, last: dayName(late.end), streak: late.end - start + 1 };
}

// The free pulls still waiting. One is waiting only if no side that has reached its level has taken it.
function gifts(l, r) {
  const list = (p) => (Array.isArray(get(p, 'gifts')) ? p.gifts : []).filter((x) => typeof x === 'number');
  const taken = (p, level) => levelFor(num(p.xp)) >= level && (num(p.routeEnd) || 10) >= level && !list(p).includes(level);
  return [...new Set([...list(l), ...list(r)])].filter((level) => !taken(l, level) && !taken(r, level)).sort((a, b) => a - b);
}

// The day's work of both. `twice.coins` and `twice.xp`: what was paid on both for what pays once a day.
function daysOf(b, l, r, twice) {
  const out = {};
  for (const k of keysOf(r, l)) {
    const [x, y, z] = [get(b, k), get(l, k), get(r, k)];
    const day = sum(x, y, z);
    if (isObject(y) && isObject(z)) {
      for (const [by, what] of [['coinsBy', 'coins'], ['xpBy', 'xp']]) {
        for (const source of ONCE) {
          const had = num(get(get(x, by), source));
          const both = Math.min(num(get(get(y, by), source)), num(get(get(z, by), source))) - had;
          if (both <= 0) continue;
          twice[what] += both;
          day[by][source] -= both;
        }
      }
      // Full only where it was filled, and paid: short of that, the next point fills it.
      if (num(day.bonus) >= BONUS_POINTS) day.bonus = Math.max(num(y.bonus), num(z.bonus)) >= BONUS_POINTS ? BONUS_POINTS : BONUS_POINTS - 1;
    }
    put(out, k, day);
  }
  const old = Object.keys(out).sort();
  while (old.length > KEEP_DAYS) delete out[old.shift()];
  return out;
}

// Days worked in a row up to the last one there is (progress.js updateStreak).
function streakOf(days, today) {
  const all = new Set(Object.keys(days).map(dayNo).filter((n) => n !== null && n <= today + 1));
  let n = all.size ? Math.max(...all) : 0;
  let streak = 0;
  while (all.has(n)) { streak += 1; n -= 1; }
  return streak;
}

const PULLED = new Set(ITEMS.filter((i) => RARITY[i.rarity].weight > 0).map((i) => i.id));

const OWN = new Set(['coins', 'xp', 'owned', 'achievements', 'stats', 'checkIn', 'gifts', 'days', 'festivals', 'routeEnd', 'built', 'roomAt', 'seen']);

function progressOf(b, l, r, today, rooms) {
  const out = {};
  // Everything first as any value would be (in the order theirs has it); what has rules of its own after.
  for (const k of keysOf(r, l)) put(out, k, OWN.has(k) ? get(r, k) ?? get(l, k) : three(get(b, k), get(l, k), get(r, k)));

  const twice = { coins: 0, xp: 0 };
  out.days = daysOf(get(b, 'days'), l.days, r.days, twice);
  out.checkIn = checkIns(l.checkIn, r.checkIn, today);
  out.owned = [...new Set([...r.owned, ...l.owned])];
  out.gifts = gifts(l, r);
  if (out.festivals) out.festivals = highest(l.festivals, r.festivals);
  if (out.routeEnd) out.routeEnd = Math.max(num(l.routeEnd), num(r.routeEnd));
  if (!same(l.dupes, b.dupes) && !same(r.dupes, b.dupes)) out.dupes = Math.max(num(l.dupes), num(r.dupes));

  out.stats = {};
  for (const k of keysOf(r.stats, l.stats)) {
    const [y, z] = [get(l.stats, k), get(r.stats, k)];
    put(out.stats, k, BEST.has(k) ? Math.max(num(y), num(z)) : sum(get(b.stats, k), y, z));
  }
  out.stats.checkInBest = Math.max(num(out.stats.checkInBest), num(out.checkIn?.streak));
  out.stats.streak = streakOf(out.days, today) || Math.max(num(l.stats.streak), num(r.stats.streak));

  // An achievement both reached was paid on both; one thing both pulled is a duplicate for one of them.
  let coins = num(r.coins) + num(l.coins) - num(b.coins) - twice.coins;
  out.achievements = {};
  for (const k of keysOf(r.achievements, l.achievements)) {
    const [y, z] = [get(l.achievements, k), get(r.achievements, k)];
    put(out.achievements, k, y === undefined || z === undefined ? y ?? z : Math.min(num(y), num(z)));
    if (y !== undefined && z !== undefined && get(b.achievements, k) === undefined) coins -= ACHIEVEMENTS.find((a) => a.id === k)?.reward || 0;
  }
  for (const id of l.owned) if (PULLED.has(id) && r.owned.includes(id) && !b.owned.includes(id)) coins += DUPLICATE_REFUND;

  // `built`: what building has cost so far (progress.js spend). The room that gives way is paid back.
  const spent = { here: num(l.built) - num(b.built), theirs: num(r.built) - num(b.built) };
  const back = rooms.gave ? spent[rooms.gave] : 0;
  if (out.built !== undefined) out.built = num(b.built) + spent.here + spent.theirs - back;
  out.coins = Math.max(0, coins + back);
  // XP only ever goes up, also when a day's check-in counts once.
  out.xp = Math.max(num(l.xp), num(r.xp), num(r.xp) + num(l.xp) - num(b.xp) - twice.xp);
  if (rooms.at) out.roomAt = rooms.at; else delete out.roomAt;
  if (r.seen === undefined) delete out.seen; else out.seen = r.seen; // sync.js: whose uploads are in it
  return out;
}

// No save to count from (the first time after an update, say): what both have is what they agreed on.
// Counts come out as the higher of the two, collections as both together, coins and settings as theirs.
function meet(l, r) {
  if (typeof l === 'number' && typeof r === 'number') return Math.min(l, r);
  if (isObject(l) && isObject(r)) {
    const out = {};
    for (const k of Object.keys(l)) if (Object.hasOwn(r, k)) put(out, k, meet(l[k], r[k]));
    return out;
  }
  return r;
}
function guess(l, r) {
  const p = l.progress;
  return {
    progress: { ...meet(p, r.progress), owned: p.owned.filter((id) => r.progress.owned.includes(id)), coins: p.coins, dupes: p.dupes, built: num(p.built) },
    room: null,
    settings: {},
  };
}

// All three as Store.fit gives them. Returns { doc, gave: { here: [...], theirs: [...] } }: what was changed
// on both computers and had to give way ('room', or the id of a drawing or character), by whose it was.
function merge(base, here, theirs, today) {
  const b = base || guess(here, theirs);
  const gave = { here: [], theirs: [] };
  const at = (p) => num(p.roomAt);

  // Whose room stays, and whether the other one was changed too.
  let mine = false;
  let both = false;
  if (!same(here.room, b.room) && !same(here.room, theirs.room)) {
    both = !same(theirs.room, b.room);
    mine = !both || theirs.room === null || (here.room !== null && at(here.progress) > at(theirs.progress));
  }
  const rooms = { at: at((mine ? here : theirs).progress), gave: both ? (mine ? 'theirs' : 'here') : null };
  if (both && here.room !== null && theirs.room !== null) gave[rooms.gave].push('room');

  const settings = {};
  for (const k of keysOf(theirs.settings, here.settings)) put(settings, k, three(get(b.settings, k), get(here.settings, k), get(theirs.settings, k), (id) => gave.here.push(id)));
  return { doc: { ...theirs, progress: progressOf(b.progress, here.progress, theirs.progress, dayNo(today), rooms), room: (mine ? here : theirs).room, settings }, gave };
}

module.exports = { merge, same };
