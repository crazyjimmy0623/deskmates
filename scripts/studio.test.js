'use strict';
// 完成 in the character studio (isle/mates.js finishParts) with main's own saving (index.js saveCustom): pressed
// twice, one character, not two. The functions are taken out of the pages' own files.
// Run with: node --test scripts/studio.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const { cleanRecipe, characterEdits } = require('../src/main/character-edits');

const read = (p) => fs.readFileSync(path.join(__dirname, '..', 'src', p), 'utf8').replace(/\r\n/g, '\n');
const part = (src, re) => { const m = re.exec(src); assert.ok(m, String(re)); return m[0]; };

function studio() {
  const store = { settings: { characters: { user: { skin: 'office' }, ai: { skin: 'office' }, projects: {}, residents: [], customs: [], drawings: [] } }, updateSettings: (p) => Object.assign(store.settings, p) };
  const { editCharacters, equip } = characterEdits(store);
  let ids = 0;
  const main = vm.createContext({ editCharacters, cleanRecipe, Date: { now: () => 1000 + ids++ } });
  vm.runInContext(`${part(read('main/index.js'), /^ {2}const saveCustom = [\s\S]*?^ {2}\}\);/m).trim()} this.saveCustom = saveCustom;`, main);
  const said = [];
  const page = vm.createContext({
    // Answered a moment later, as over IPC.
    desk: { invoke: (channel, arg) => new Promise((done) => setImmediate(() => done(channel === 'custom:save' ? main.saveCustom(arg) : equip(arg)))) },
    ui: { lastMade: null, name: '', note: null }, bodyKey: '', icons: new Map(), Sprites: { SKINS: {}, skinFor: () => null }, kit: null,
    collection: () => ({ people: [{ target: 'user', name: '你' }], homemade: store.settings.characters.customs.map((c) => ({ id: `mix:${c.id}` })) }),
    partsName: (m) => `我的角色 ${m.homemade.length + 1}`, trySecret: async () => false, says: (e) => e, L: (zh) => zh, celebrate: (c) => said.push(c.sub),
  });
  const js = read('renderer/isle/mates.js');
  vm.runInContext([part(js, /^ {2}let making = .*$/m), part(js, /^ {4}async function finishParts[\s\S]*?^ {4}\}/m), part(js, /^ {4}const finish = .*$/m),
    'this.press = (target, rec) => { finish(target, rec); return making; };'].join('\n'), page);
  // (Done once it is worn too, one answer later.)
  const press = (rec, target = 'user') => page.press(target, rec).then(() => new Promise((r) => setImmediate(r)));
  return { ui: page.ui, said, press, chars: () => store.settings.characters };
}
const look = (hat, colors = {}) => ({ head: 'face', hat, body: 'shirt', extra: 'none', colors });

test('完成 pressed twice makes one character, and the second press keeps its name', async () => {
  const s = studio();
  s.ui.name = '小明';
  s.press(look('hair', { hair: '#112233', skin: '#ffffff' }));
  await s.press(look('hair', { skin: '#ffffff', hair: '#112233' }));
  const [one, ...more] = s.chars().customs;
  assert.deepEqual([more.length, one.name, s.chars().user.skin], [0, '小明', `mix:${one.id}`]);
  assert.deepEqual(s.said, ['小明・穿在你身上', '小明・穿在你身上']);
});

test('the same parts with a new name rename it; other parts, another person or a deleted one make a new one', async () => {
  const s = studio();
  await s.press(look('hair'));
  s.ui.name = '阿光';
  await s.press(look('hair'));
  assert.deepEqual(s.chars().customs.map((c) => c.name), ['阿光']);
  await s.press(look('chef'));
  await s.press(look('chef'), 'ai');
  assert.deepEqual(s.chars().customs.map((c) => c.name), ['阿光', '我的角色 2', '我的角色 3']);
  s.chars().customs.pop();
  await s.press(look('chef'), 'ai');
  assert.equal(s.chars().customs.length, 3);
  assert.equal(s.chars().ai.skin, `mix:${s.chars().customs[2].id}`);
});

test('no more room for one: said, and the ones made can still be saved again', async () => {
  const s = studio();
  for (let i = 0; i < 12; i++) await s.press(look(`h${i}`));
  await s.press(look('h11'));
  assert.equal(s.ui.note, null);
  await s.press(look('new'));
  assert.equal(s.ui.note, '最多做 12 個角色，先刪掉一個吧');
  assert.equal(s.chars().customs.length, 12);
});
