'use strict';
// The unlock route (mates.js makeRoute) is wider than the card: it opens at the stop you have reached and
// stays where it was scrolled while the XP and the stops change. A stand-in page, just what it asks for.
// Run with: node --test scripts/route.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const Catalog = require('../src/shared/catalog');
const Sprites = require('../src/shared/sprites');
const Words = require('../src/shared/words');

const STOP = 88;
const WIDTH = 1000;
const floor = (level) => 50 * (level - 1) ** 2;

function make({ level = 15, narrow = false, laidOut = true } = {}) {
  const page = { draws: 0, road: null, left: null, html: '', laidOut };
  const body = {
    set innerHTML(html) {
      page.draws += 1;
      page.html = html;
      page.left = html.includes('data-xp-left') ? {} : null;
      const done = html.split('class="mt-st done').length - 1;
      page.road = !html.includes('class="mt-road"') ? null : {
        scrollLeft: 0, at: null, classList: { contains: (c) => c === 'mt-road' },
        get clientWidth() { return page.laidOut ? WIDTH : 0; },
        style: { setProperty(_name, v) { page.road.at = Number(v); } },
        querySelectorAll: () => Array.from({ length: done }, (_, i) => ({ offsetLeft: i * STOP, offsetWidth: STOP })),
      };
    },
    querySelector: (q) => (q === '.mt-road' ? page.road : q === '[data-xp-left]' ? page.left : null),
    querySelectorAll: () => [],
  };
  const on = {};
  const el = { querySelector: () => body, addEventListener: (type, f) => { on[type] = f; } };
  const context = { Catalog, Sprites, Words, Common: {}, URL, location: { href: 'file:///isle/index.html' }, document: {}, devicePixelRatio: 1 };
  context.window = context;
  vm.runInNewContext(fs.readFileSync(path.join(__dirname, '../src/renderer/isle/mates.js'), 'utf8'), context);
  let progress;
  const xp = (n) => { progress = { ...progress, xp: n }; };
  const reach = (n) => { progress = { xp: floor(n) + 10, level: n, open: n, levelFloor: floor(n), levelCeil: floor(n + 1), owned: [], gifts: [] }; };
  reach(level);
  const settings = { characters: { user: { skin: 'office', accessory: null } } };
  const kit = { L: (zh) => zh, esc: String, ic: () => '', addIcons() {}, plate: () => el, live: (f) => f(), settings: () => settings, progress: () => progress, actors: () => [], go() {} };
  const route = context.IsleElements.route.make(0, kit, { narrow });
  return {
    page, route, xp, reach,
    scroll: (x) => { page.road.scrollLeft = x; on.scroll({ target: page.road }); },
    click: (dataset) => on.click({ target: { closest: () => ({ dataset }) } }),
  };
}
const middle = (level) => (level - 1) * STOP + STOP / 2 - WIDTH / 2;

test('opens with the stop you have reached in the middle, and again each time it is opened', () => {
  const r = make({ level: 15 });
  r.route.update();
  assert.equal(r.page.road.scrollLeft, middle(15));
  r.scroll(0);
  r.route.reset();
  r.route.update();
  assert.equal(r.page.road.scrollLeft, middle(15));
  const early = make({ level: 2 });
  early.route.update();
  assert.equal(early.page.road.scrollLeft, 0);
});

test('not laid out yet: scrolled once it is', () => {
  const r = make({ laidOut: false });
  r.route.update();
  assert.equal(r.page.road.scrollLeft, 0);
  r.page.laidOut = true;
  r.route.update();
  assert.equal(r.page.road.scrollLeft, middle(15));
});

test('XP moves you along and counts down without drawing the road again', () => {
  const r = make({ level: 15 });
  r.route.update();
  const { draws, left: { textContent: left }, road: { at } } = r.page;
  r.scroll(300);
  r.xp(floor(15) + 500);
  r.route.update();
  assert.equal(r.page.draws, draws);
  assert.equal(r.page.road.scrollLeft, 300);
  assert.equal(Number(left) - Number(r.page.left.textContent), 490);
  assert.ok(r.page.road.at > at);
});

test('a stop clicked, a level reached: drawn again, scrolled where it was', () => {
  const r = make({ level: 15 });
  r.route.update();
  r.scroll(900);
  const draws = r.page.draws;
  r.click({ stage: '16' });
  assert.equal(r.page.draws, draws + 1);
  assert.equal(r.page.road.scrollLeft, 900);
  r.reach(16);
  r.route.update();
  assert.equal(r.page.draws, draws + 2);
  assert.equal(r.page.road.scrollLeft, 900);
});

test('the narrow one shows a stop in the road’s place: back from it, the road is where it was', () => {
  const r = make({ level: 15, narrow: true });
  r.route.update();
  r.scroll(700);
  r.click({ stage: '16' });
  assert.equal(r.page.road, null);
  r.click({ back: '1' });
  assert.equal(r.page.road.scrollLeft, 700);
});
