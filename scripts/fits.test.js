'use strict';
// 調整位置: where the player moves the extras on a look (character-edits.js fit) and how the sprites use it.
const test = require('node:test');
const assert = require('node:assert');
const Sprites = require('../src/shared/sprites');
const { characterEdits } = require('../src/main/character-edits');

const fakeStore = () => {
  const store = { settings: { characters: { user: { skin: 'office', accessory: 'partyhat' }, ai: { skin: 'office', accessory: null }, projects: {}, residents: [] } } };
  store.updateSettings = (patch) => { store.settings = { ...store.settings, ...patch }; };
  return store;
};

test('a nudge adds up, stops at the limit and is forgotten when back at zero', () => {
  const store = fakeStore();
  const { fit } = characterEdits(store);
  fit({ skin: 'office', slot: 'top', dx: 1 });
  fit({ skin: 'office', slot: 'top', dy: -1 });
  assert.deepStrictEqual(store.settings.characters.fits, { office: { top: [1, -1] } });
  for (let i = 0; i < 20; i++) fit({ skin: 'office', slot: 'top', dy: -1 });
  assert.deepStrictEqual(store.settings.characters.fits.office.top, [1, -Sprites.FIT_MAX]);
  fit({ skin: 'office', slot: 'top', reset: true });
  assert.deepStrictEqual(store.settings.characters.fits, {});
});

test('only the six slots, and no odd skin names', () => {
  const store = fakeStore();
  const { fit } = characterEdits(store);
  for (const bad of [{ skin: 'office', slot: 'back' }, { skin: '__proto__', slot: 'top' }, { skin: '', slot: 'top' }, { skin: 'office', slot: 'constructor' }]) fit({ ...bad, dx: 1 });
  assert.strictEqual(store.settings.characters.fits, undefined);
});

test('each extra knows its slot; the back of the head goes with the face', () => {
  assert.strictEqual(Sprites.extraSlot('partyhat'), 'top');
  assert.strictEqual(Sprites.extraSlot('vr'), 'eyes');
  assert.strictEqual(Sprites.extraSlot('lei'), 'neck');
  assert.strictEqual(Sprites.extraSlot('thong'), 'hips');
  assert.strictEqual(Sprites.extraSlot('foxtail'), 'behind');
  assert.strictEqual(Sprites.extraSlot('nothing'), null);
  // The mustache and the clown nose have a slot of their own: worn with glasses, not instead of them.
  assert.strictEqual(Sprites.extraSlot('mustache'), 'mouth');
  assert.strictEqual(Sprites.extraSlot('clownnose'), 'mouth');
  assert.strictEqual(Sprites.wearToggle('glasses', 'mustache'), 'glasses,mustache');
  assert.strictEqual(Sprites.wearToggle('glasses,mustache', 'clownnose'), 'glasses,clownnose');
  for (const id of ['partyhat', 'glasses', 'mustache', 'bowtie', 'tutu', 'foxtail']) assert.ok(Sprites.SLOTS.includes(Sprites.extraSlot(id)), id);
});

test('every part of an extra moves together (the headphones: band on top, cups at the side)', () => {
  const col = Sprites.colorsFor(210);
  const tops = () => Sprites.buildCharacter('office', 'rest', 0, col, { accessory: 'headphones', prop: false }).slice(-2).map((g) => Math.min(...g.rects.map((r) => r[1])));
  Sprites.useFits({});
  const before = tops();
  Sprites.useFits({ office: { top: [0, 2] } });
  assert.deepStrictEqual(tops(), before.map((y) => y + 2));
  Sprites.useFits({});
});

test('a fit moves the extra on that look and nowhere else', () => {
  const col = Sprites.colorsFor(210);
  const hatY = (skin) => {
    const g = Sprites.buildCharacter(skin, 'rest', 0, col, { accessory: 'partyhat', prop: false });
    return Math.min(...g[g.length - 1].rects.map((r) => r[1]));
  };
  Sprites.useFits({});
  const office = hatY('office');
  const cat = hatY('cat');
  Sprites.useFits({ office: { top: [0, 3] } });
  assert.strictEqual(hatY('office'), office + 3);
  assert.strictEqual(hatY('cat'), cat);
  Sprites.useFits({});
});

test('several extras at once: one a slot, a press puts on or takes off', () => {
  assert.strictEqual(Sprites.wearToggle('', 'partyhat'), 'partyhat');
  assert.strictEqual(Sprites.wearToggle('partyhat', 'foxtail'), 'partyhat,foxtail');
  assert.strictEqual(Sprites.wearToggle('partyhat,foxtail', 'tophat'), 'foxtail,tophat');
  assert.strictEqual(Sprites.wearToggle('foxtail,tophat', 'foxtail'), 'tophat');
  assert.strictEqual(Sprites.wearToggle('tophat', 'nope'), 'tophat');
  assert.deepStrictEqual(Sprites.wornList('lei,nope,,lei,vr'), ['lei', 'vr']);
});

test('several extras are drawn behind first and the head last, whatever order they were put on', () => {
  const col = Sprites.colorsFor(210);
  const one = (acc) => Sprites.buildCharacter('office', 'rest', 0, col, { accessory: acc, prop: false }).length;
  const bare = one('');
  assert.strictEqual(one('partyhat,foxtail,bowtie'), bare + 3);
  const a = Sprites.buildCharacter('office', 'rest', 0, col, { accessory: 'partyhat,foxtail', prop: false });
  const b = Sprites.buildCharacter('office', 'rest', 0, col, { accessory: 'foxtail,partyhat', prop: false });
  assert.deepStrictEqual(a, b);
});
