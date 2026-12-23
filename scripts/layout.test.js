'use strict';
// Arranging the island's card: how wide each element is, where something in the hand lands (layout.js), the
// card's one width. The Mac's rules (mac/Tests/DeskmatesTests/LayoutTests.swift), and its numbers.
// Run with: node --test scripts/layout.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const { lift, tabSpot, fit, Lift, DWELL } = require('../src/renderer/isle/layout');

const read = (p) => fs.readFileSync(path.join(__dirname, '..', p), 'utf8').replace(/\r\n/g, '\n');
const isleJs = read('src/renderer/isle/isle.js');
const swift = read('mac/Sources/Deskmates/Card/Layout.swift');
const cardSwift = read('mac/Sources/Deskmates/Card/CardLayout.swift');
// The sizes and the function that shares out a row, out of isle.js (its own page, no module).
const line = (name) => {
  const m = new RegExp(`^  const ${name} = .*;$`, 'm').exec(isleJs);
  assert.ok(m, `${name} is in isle.js`);
  return m[0];
};
const { MIN, GROW, SPARE, CARD, ISLAND, BAR, LAYOUT, widths } = vm.runInNewContext(`(() => {
${['ISLAND', 'LOBE', 'BAR', 'CARD', 'LAYOUT', 'MIN', 'GROW', 'SPARE'].map(line).join('\n')}
${/^  function widths\([\s\S]*?^  }$/m.exec(isleJs)[0]}
return { MIN, GROW, SPARE, CARD, ISLAND, BAR, LAYOUT, widths }; })()`);
const near = (a, b, what) => assert.ok(Math.abs(a - b) < 0.01, `${what}: ${a}, not ${b}`);
const all = Object.keys(MIN);
const ROW = CARD.width - CARD.pad * 2;

// ---- Element ----

test('the least each element takes, who grows and who fills a row alone: isle.js and Layout.swift', () => {
  const specs = [...swift.matchAll(/Spec\(id: "(\w+)".*?min: (\d+)(, grows: true)?\)/g)].map(([, id, min, grows]) => [id, Number(min), !!grows]);
  assert.ok(specs.length >= 10);
  for (const [id, min, grows] of specs.filter(([id]) => id in MIN)) {
    assert.equal(MIN[id], min, id);
    assert.equal(GROW.includes(id), grows, `${id} grows`);
  }
  const spare = [.../static let spare = \[([^\]]*)\]/.exec(swift)[1].matchAll(/"(\w+)"/g)].map((m) => m[1]);
  assert.deepEqual([...SPARE], spare.filter((e) => e in MIN));
  for (const e of new Set(LAYOUT.flat())) assert.ok(e in MIN, `${e} has a width`);
  assert.equal(CARD.width, Number(/static let width: CGFloat = (\d+)/.exec(cardSwift)[1]));
});

test('widths: one takes what is left, those that grow fill up like water, the clock goes wide with room', () => {
  let w = widths(['clock', 'music'], 700);
  near(w.clock, 388, 'clock');
  near(w.music, 300, 'music');
  w = widths(['git', 'ai', 'battery'], 1000);
  near(w.ai, 398, 'ai');
  near(w.git, 398, 'git');
  near(w.battery, 180, 'battery');
  w = widths(['clock', 'ai'], 800);
  near(w.clock, 330, 'clock');
  near(w.ai, 458, 'ai');
  w = widths(['mates', 'git'], 500); // no room: the least
  assert.deepEqual([w.mates, w.git], [600, 300]);
});

test('alone on its page, every element fills the row; any page that fits fills it to the end', () => {
  for (const e of all) near(widths([e], ROW)[e], ROW, e);
  const need = (els) => els.reduce((s, e) => s + MIN[e], 0) + CARD.gap * (els.length - 1);
  for (const a of all) for (const b of all) for (const c of all) {
    const els = [...new Set([a, b, c])];
    if (need(els) > ROW) continue;
    const w = widths(els, ROW);
    near(els.reduce((s, e) => s + w[e], 0) + CARD.gap * (els.length - 1), ROW, els.join('+'));
  }
});

// ---- The card ----

const cardFit = (tabs, below = null, max = 760) => fit({ width: CARD.width, bar: BAR.half, island: ISLAND.w, pad: CARD.pad, barPad: CARD.barPad, max }, tabs, below);

test('one width whatever the tabs, as long as they fit beside the island', () => {
  for (const tabs of [60, 200, 330, 395]) assert.deepEqual(cardFit(tabs), { half: CARD.width / 2, below: false });
  const wide = cardFit(430); // a little short: the card grows for them
  assert.equal(wide.below, false);
  assert.equal(wide.half, ISLAND.w / 2 + 12 + 430 + CARD.barPad);
  assert.deepEqual(cardFit(460), { half: CARD.width / 2, below: true }); // a lot: a row of their own
});

test('something in the hand: the tabs stay on the row they are on', () => {
  assert.equal(cardFit(460, false).below, false);
  assert.ok(cardFit(460, false).half > CARD.width / 2);
  assert.equal(cardFit(300, true).below, true);
});

test('a narrow screen: as wide as there is room for', () => {
  assert.equal(cardFit(300, null, 504).half, 504);
  assert.equal(cardFit(460, false, 504).half, 504);
});

// ---- Where it lands (LiftTests) ----

const base = [{ id: 1, items: ['music', 'clock'] }, { id: 2, items: ['tray', 'shot'] }, { id: 3, items: ['git'] }];
const seen = (e) => e !== 'mates';
const page = (id, slot = null) => ({ kind: 'page', id, slot });
const fresh = (before = null) => ({ kind: 'fresh', before });
const off = { kind: 'off' };
const items = (pages) => pages.map((p) => p.items.join('+')).join(' | ');

test('the pages as they would be after letting go', () => {
  const at = (e, to) => items(lift([e], to, 9, base, seen));
  assert.equal(at('clock', page(2)), 'music | tray+shot+clock | git');
  assert.equal(at('clock', page(2, 0)), 'music | clock+tray+shot | git');
  assert.equal(at('clock', page(1, 0)), 'clock+music | tray+shot | git');
  assert.equal(at('clock', fresh()), 'music | tray+shot | git | clock');
  assert.equal(at('clock', fresh(2)), 'music | clock | tray+shot | git');
  assert.equal(at('clock', fresh(1)), 'clock | music | tray+shot | git');
  assert.equal(at('clock', off), 'music | tray+shot | git');
  assert.equal(at('battery', page(3, 1)), 'music+clock | tray+shot | git+battery'); // from the shelf
  assert.equal(items(base), 'music+clock | tray+shot | git', 'what it was is left alone');
});

test('a page it was the last of stays, empty; what is not seen now keeps its place', () => {
  const out = lift(['git'], page(1), 9, base, seen);
  assert.equal(items(out), 'music+clock+git | tray+shot | ');
  assert.deepEqual(out.map((p) => p.id), [1, 2, 3]);
  const hidden = [{ id: 1, items: ['mates', 'music', 'clock'] }, { id: 2, items: ['git'] }];
  assert.equal(items(lift(['git'], page(1, 0), 9, hidden, seen)), 'mates+git+music+clock | ');
});

test('a whole page: into another, or another place in the row', () => {
  const whole = (id, to, from = base) => lift(base.find((p) => p.id === id).items, to, id, from, seen);
  const show = (pages) => pages.map((p) => `${p.id}:${p.items.join()}`);
  assert.deepEqual(whole(3, fresh()), base); // just picked up: nothing has changed
  assert.deepEqual(whole(1, fresh(2)), base);
  assert.deepEqual(show(whole(3, page(2))), ['1:music,clock', '2:tray,shot,git', '3:']);
  assert.deepEqual(show(whole(2, page(1, 0))), ['1:tray,shot,music,clock', '2:', '3:git']);
  assert.deepEqual(show(whole(3, fresh(1))), ['3:git', '1:music,clock', '2:tray,shot']);
  assert.deepEqual(show(whole(1, fresh())), ['2:tray,shot', '3:git', '1:music,clock']);
  assert.deepEqual(show(whole(3, page(1), whole(3, fresh(2)))), ['1:music,clock,git', '3:', '2:tray,shot']); // moved along, then merged: the empty one stays where it had got to
});

// Tabs side by side from x = 30, `gap` apart.
const rowOf = (list, gap = 6) => {
  let x = 30;
  return list.map(([id, w]) => { const t = { id, left: x, right: x + w }; x += w + gap; return t; });
};

test('on a tab, or between two', () => {
  const tabs = rowOf([[1, 90], [2, 34], [3, 34]]);
  const at = (x) => tabSpot(x, tabs, 9);
  assert.deepEqual(at(75), { on: 1 });
  assert.deepEqual(at(143), { on: 2 });
  assert.deepEqual(at(20), { between: 1 });
  for (const x of [115, 123, 129]) assert.deepEqual(at(x), { between: 2 }); // the edge of one, the gap, the edge of the next
  assert.deepEqual(at(163), { between: 3 });
  assert.deepEqual(at(197), { between: null });
  assert.deepEqual(at(400), { between: null }); // over at the plus
});

test('the tabs have made room: a hand that has not moved gets the same answer', () => {
  const list = [[1, 90], [2, 34], [3, 34], [4, 57]];
  for (let x = 10; x < 300; x++) {
    const spot = tabSpot(x, rowOf(list), 9);
    if ('on' in spot) continue;
    const i = spot.between === null ? list.length : spot.between - 1;
    const now = tabSpot(x, rowOf([...list.slice(0, i), [9, 34], ...list.slice(i)]), 9);
    assert.ok(now.on === 9 || now.between === spot.between, `x=${x}: ${JSON.stringify(now)}`);
  }
});

// ---- From picking it up to letting go ----

const DEFAULT = [['music', 'clock', 'battery', 'ai'], ['tray', 'shot'], ['wallpaper'], ['pomodoro'], ['git'], ['mates']].map((els, i) => ({ id: i + 1, items: els }));
const need = (els) => els.reduce((s, e) => s + MIN[e], 0) + CARD.gap * Math.max(0, els.length - 1);
const WIDE = { full: [24, 6], tight: [14, 3], tiny: [9, 2] };
// The card as isle.js lays it out, without drawing it: a tab is its icons, squeezed when there are many; an
// emptied one is as wide as when it was picked up.
function card(pages = DEFAULT, { show = pages[0].id } = {}) {
  const c = { pages, show, hand: null, log: [] };
  const tabW = (p, pad) => p.items.length * 18 - 5 + pad + (p.items.includes('mates') ? 13 + pad : 0);
  c.tabs = () => {
    const now = c.hand ? c.hand.draft : c.pages;
    const [pad, gap] = Object.values(WIDE).find(([q, g]) => now.reduce((s, p) => s + tabW(p, q) + g, 13 + q) <= 395) || WIDE.tiny;
    return rowOf(now.map((p) => [p.id, p.items.length ? tabW(p, pad) : c.was.get(p.id)]), gap);
  };
  c.tab = (id) => { const t = c.tabs().find((q) => q.id === id); return t && { ...t, mid: (t.left + t.right) / 2 }; };
  const env = {
    row: (_x, y) => (y < 50 ? 'tabs' : y > 232 ? 'below' : 'page'),
    tabs: c.tabs,
    slot: (x) => {
      const p = c.hand.draft.find((q) => q.id === c.hand.show);
      const w = widths(p.items, ROW);
      let left = 40;
      return p.items.filter((e) => { const mid = left + w[e] / 2; left += w[e] + CARD.gap; return !c.hand.items.includes(e) && mid < x; }).length;
    },
    fits: (els) => need(els) <= ROW,
    visible: () => true,
    changed: () => { c.log.push(items(c.hand.draft)); },
  };
  const pick = (opts) => {
    c.was = new Map(c.tabs().map((t) => [t.id, t.right - t.left]));
    c.hand = new Lift({ base: c.pages, show: c.show, ...opts }, env);
    return c.hand;
  };
  c.pickBlock = (e) => {
    const p = c.pages.find((q) => q.id === c.show);
    const i = p.items.indexOf(e);
    return pick({ items: [e], fresh: 90, target: i < 0 ? off : page(p.id, i), full: i >= 0 });
  };
  c.pickPage = (id) => pick({ items: c.pages.find((p) => p.id === id).items, fresh: id, whole: true, target: fresh(c.pages[c.pages.findIndex((p) => p.id === id) + 1]?.id ?? null) });
  return c;
}
// A hand resting at x, never quite still, for as long as it takes twice over.
function rest(t, hand, x, y = 20) {
  for (let ms = 0; ms < DWELL * 5; ms += 20) {
    hand.move(x + [0, 2, 0, -2, 1, -1][(ms / 20) % 6], y);
    t.mock.timers.tick(20);
  }
}

test('passing over a tab changes nothing, resting there does; let go before that, it is done at once', (t) => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  const c = card();
  const h = c.pickBlock('clock');
  const [b, d] = [c.tab(2).mid, c.tab(3).mid];
  h.move(b, 20);
  t.mock.timers.tick(DWELL - 20);
  h.move(d, 20);
  t.mock.timers.tick(DWELL - 20);
  assert.equal(items(h.draft), items(DEFAULT), 'only passed over');
  t.mock.timers.tick(20);
  assert.equal(h.show, 3);
  assert.equal(items(h.draft), 'music+battery+ai | tray+shot | wallpaper+clock | pomodoro | git | mates');
  h.move(c.tab(4).mid, 20);
  assert.equal(items(h.release()), 'music+battery+ai | tray+shot | wallpaper | pomodoro+clock | git | mates');
  const n = c.log.length;
  t.mock.timers.tick(DWELL * 2);
  assert.equal(c.log.length, n, 'not once more');
});

test('a block over its page changes places; under it comes off; the last one stays', () => {
  const c = card();
  const h = c.pickBlock('music');
  assert.equal(h.full, true);
  h.move(1000, 120);
  assert.equal(items(h.draft).split(' | ')[0], 'clock+battery+ai+music');
  h.move(400, 260);
  assert.equal(h.hint, 'off');
  assert.equal(h.full, false);
  assert.equal(items(h.draft).split(' | ')[0], 'clock+battery+ai');
  h.move(50, 120);
  assert.equal(items(h.release()), items(DEFAULT));
  const one = card([{ id: 1, items: ['clock'] }]);
  const last = one.pickBlock('clock');
  last.move(400, 260);
  assert.equal(items(last.release()), 'clock');
  const shelf = card([{ id: 1, items: ['clock'] }]).pickBlock('git'); // not placed: nothing to take off
  shelf.move(400, 260);
  assert.equal(shelf.hint, null);
});

test('between two tabs: a page of its own there, shown; taken down off it again, back where it came from', (t) => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  const c = card();
  const h = c.pickBlock('battery');
  rest(t, h, c.tab(3).left - 1);
  assert.equal(items(h.draft), 'music+clock+ai | tray+shot | battery | wallpaper | pomodoro | git | mates');
  assert.equal(h.show, 90);
  h.move(500, 120);
  assert.equal(h.full, true, 'the whole block over its own page');
  h.move(500, 260);
  assert.equal(h.show, 1);
  assert.equal(items(h.draft), 'music+clock+ai | tray+shot | wallpaper | pomodoro | git | mates');
});

test('no room: said so, and nothing moves', (t) => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  const c = card();
  const h = c.pickBlock('ai');
  rest(t, h, c.tab(6).mid);
  assert.equal(h.hint, null, 'the mates and one more fit');
  const w = card(DEFAULT, { show: 6 });
  const whole = w.pickPage(6);
  rest(t, whole, w.tab(1).mid);
  assert.equal(whole.hint, 'there-full');
  assert.equal(items(whole.release()), items(DEFAULT));
  const d = card(DEFAULT, { show: 1 });
  const down = d.pickPage(6);
  down.move(500, 120);
  assert.equal(down.hint, 'all-full');
  assert.equal(items(down.release()), items(DEFAULT));
});

test('a page too full for a small screen: what was on it can go back there', (t) => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  const c = card([{ id: 1, items: ['music', 'clock', 'battery', 'ai', 'git'] }, { id: 2, items: ['tray'] }]);
  const h = c.pickBlock('clock');
  rest(t, h, c.tab(2).mid);
  assert.equal(h.show, 2);
  rest(t, h, c.tab(1).mid);
  assert.equal(h.show, 1);
  assert.equal(h.hint, null);
});

test('a page by its tab: down onto the page shown it goes in at the hand; anywhere else it goes back', (t) => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  const c = card(DEFAULT, { show: 2 });
  const h = c.pickPage(4);
  h.move(45, 120);
  assert.equal(h.hint, 'join');
  assert.equal(h.full, false);
  assert.equal(items(h.draft), 'music+clock+battery+ai | pomodoro+tray+shot | wallpaper |  | git | mates');
  h.move(500, 260);
  assert.equal(h.hint, null);
  assert.equal(items(h.draft), items(DEFAULT));
  assert.equal(items(h.release()), items(DEFAULT));
  const own = card(DEFAULT, { show: 4 }).pickPage(4); // the page shown itself: nothing to go into
  own.move(500, 120);
  assert.equal(items(own.release()), items(DEFAULT));
});

// Every tab onto every other, at a few places along it, the hand shaking a little: always that page, however
// the tabs change under it. (On the Mac they once came up one further along, and the next page got it.)
test('every page onto every other tab: that one, and it stays that one', (t) => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  const alone = [...all].map((e, i) => ({ id: i + 1, items: [e] }));
  const pairs = [['music', 'clock'], ['battery', 'ai'], ['tray', 'shot'], ['wallpaper', 'pomodoro'], ['git'], ['mates']].map((els, i) => ({ id: i + 1, items: els }));
  let n = 0;
  for (const pages of [DEFAULT, alone, pairs]) for (const a of pages) for (const b of pages) for (const at of [0.3, 0.5, 0.7]) {
    if (a === b) continue;
    const c = card(pages, { show: pages[0].id });
    const h = c.pickPage(a.id);
    const { left, right } = c.tab(b.id);
    const x = left + (right - left) * at;
    h.move(c.tab(a.id).mid, 20);
    rest(t, h, x);
    const room = need([...a.items, ...b.items]) <= ROW;
    const want = room ? pages.filter((p) => p !== a).map((p) => (p === b ? { ...p, items: [...b.items, ...a.items] } : p)) : pages;
    const said = `${items(pages)}: ${a.items} on ${b.items} at ${at}`;
    assert.equal(h.hint, room ? 'join' : 'there-full', said);
    assert.equal(items(h.release()), items(want), said);
    assert.ok(new Set(c.log).size <= 2, `${said}: ${c.log}`); // one change, no going back and forth
    n += 1;
  }
  assert.ok(n > 400);
});

test('every block onto every other tab, and into every gap: the same', (t) => {
  t.mock.timers.enable({ apis: ['setTimeout'] });
  for (const from of DEFAULT) for (const e of from.items) for (const b of DEFAULT) {
    if (b === from) continue;
    const c = card(DEFAULT, { show: from.id });
    let h = c.pickBlock(e);
    rest(t, h, c.tab(b.id).mid);
    const room = need([...b.items, e]) <= ROW;
    assert.equal(h.show, room ? b.id : from.id, `${e} on ${b.items}`);
    assert.ok(new Set(c.log).size <= 2, `${e} on ${b.items}: ${c.log}`);
    c.log.length = 0;
    h = c.pickBlock(e);
    rest(t, h, c.tab(b.id).left - 1);
    assert.equal(h.show, 90, `${e} before ${b.items}`);
    assert.equal(h.draft[h.draft.findIndex((p) => p.id === 90) + 1].id, b.id);
    assert.ok(new Set(c.log).size <= 2, `${e} before ${b.items}: ${c.log}`);
  }
});
