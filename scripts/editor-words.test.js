'use strict';
// The room editor in English: what the building rules (iso.js) answer, and everything the editor says and
// names (room/editor.js, room.js, window.js), has its English, the Mac's where the Mac says the same.
// Run with: node --test scripts/editor-words.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const Words = require('../src/shared/words');
const Catalog = require('../src/shared/catalog');
const Iso = require('../src/shared/iso');

const read = (p) => fs.readFileSync(path.join(__dirname, '..', p), 'utf8').replace(/\r\n/g, '\n');
const HAN = /\p{Script=Han}/u;

// The Chinese texts written in a script, '#' for what is filled in: { text, line, before (the code just
// before it), paired: said in both languages, L('中', 'en') or ['中', 'en'] }.
function texts(src) {
  const found = [];
  const open = []; // the brackets open here: { L: an L(…) call's, arg: which of its arguments, zh: its Chinese ones }
  let i = 0;
  let prev = ''; // the last character that says whether a / starts a regular expression
  const lineAt = (at) => src.slice(0, at).split('\n').length;
  const add = (text, from) => {
    if (!HAN.test(text)) return;
    const t = { text, line: lineAt(from), before: src.slice(Math.max(0, from - 12), from), paired: /^\s*,\s*(['"`])(?:(?!\1)[^\p{Script=Han}\n])+\1/u.test(src.slice(i)) };
    found.push(t);
    const call = open.findLast((b) => b.L);
    if (call?.arg === 0) call.zh.push(t);
  };
  const quoted = (q) => {
    const from = i++;
    let s = '';
    while (src[i] !== q) {
      if (q === '`' && src.startsWith('${', i)) { i += 2; inside('}'); s += '#'; continue; }
      if (src[i] === '\\') i++;
      s += src[i++];
    }
    i++;
    add(s, from);
  };
  const regex = () => {
    for (let set = false; src[++i] !== '/' || set;) { if (src[i] === '\\') i++; else if (src[i] === '[') set = true; else if (src[i] === ']') set = false; }
    i++;
  };
  // Up to the closing bracket `end`, and past it.
  function inside(end) {
    const b = { L: end === ')' && /(?<![\w$])L\($/.test(src.slice(Math.max(0, i - 3), i)), arg: 0, zh: [] };
    open.push(b);
    prev = '(';
    while (i < src.length && src[i] !== end) {
      const c = src[i];
      if (src.startsWith('//', i)) { while (i < src.length && src[i] !== '\n') i++; continue; }
      if (src.startsWith('/*', i)) { i = src.indexOf('*/', i) + 2; continue; }
      if (/['"`]/.test(c)) quoted(c);
      else if (c === '/' && !/[\w$)\]}'"`]/.test(prev)) regex();
      else {
        i++;
        const close = { '(': ')', '[': ']', '{': '}' }[c];
        if (close) { inside(close); prev = close; continue; }
        if (c === ',') b.arg++;
        if (!/\s/.test(c)) prev = c;
        continue;
      }
      prev = "'";
    }
    i++;
    open.pop();
    if (b.L && b.arg > 0) for (const t of b.zh) t.paired = true;
  }
  inside('');
  return found;
}

test('what the building rules answer: its English is the Mac\'s, and nothing is left over', () => {
  // (Names of floors, blocks and blueprints are in the words table, below.)
  const answers = texts(read('src/shared/iso.js')).filter((t) => !/(name|desc)(:| =) $/.test(t.before)).map((t) => t.text);
  assert.ok(answers.length > 20);
  assert.deepEqual([...new Set(answers)].sort(), Object.keys(Words.REFUSALS).sort());
  // Swift's \(…), whatever is in it, as '#'.
  const filled = (s) => {
    let out = '';
    for (let i = 0; i < s.length; i++) {
      if (!s.startsWith('\\(', i)) { out += s[i]; continue; }
      let depth = 1;
      for (i += 2; depth; i++) depth += s[i] === '(' ? 1 : s[i] === ')' ? -1 : 0;
      i--;
      out += '#';
    }
    return out;
  };
  const mac = Object.fromEntries([...read('mac/Sources/DeskArt/IsoModel.swift').matchAll(/Words\.t\("(.*?)", "(.*?)"\)/g)].map(([, zh, en]) => [filled(zh), filled(en)]));
  for (const [zh, en] of Object.entries(Words.REFUSALS)) assert.equal(en, mac[zh], zh);
});

test('a refusal with numbers in it keeps them, any other text stays as it is', () => {
  assert.equal(Words.refusal('太陡了：這個高度至少要隔 3 格'), 'Too steep: this height needs at least 3 tiles between');
  assert.equal(Words.refusal('地最大 12×12，這邊鋪不出去了'), "The ground can be 12×12 at most: it can't go further this way");
  assert.equal(Words.refusal('Too high'), 'Too high');
  assert.equal(Words.refusal('隨便 3 格'), '隨便 3 格');
});

test('every Chinese text in the room window\'s scripts has its English by it, or in the words table', () => {
  assert.deepEqual(texts("a = L('甲', 'A') + L(x ? '乙' : `丙${L('丁', 'D')}`, 'B'); b = [['戊', 'E']]; // 己\n c = '庚'; d = L('辛'); e = L('A', '壬');")
    .filter((t) => !t.paired).map((t) => t.text), ['庚', '辛', '壬'], 'the check itself');
  for (const f of ['editor.js', 'room.js', 'window.js', 'carry.js']) {
    const left = texts(read(`src/renderer/room/${f}`)).filter((t) => !t.paired && !Object.hasOwn(Words.TABLE, t.text));
    assert.deepEqual(left.map((t) => `${f}:${t.line} ${t.text}`), []);
  }
});

// The editor itself on a room of its own, in one language: click(tile, z) is a click on that spot.
function editor(lang) {
  const canvas = { on: {}, style: {}, addEventListener: (k, f) => { canvas.on[k] = f; }, dispatchEvent: (e) => canvas.on[e.type]?.(e), getBoundingClientRect: () => ({ left: 0, top: 0, width: 100, height: 100 }) };
  const picture = { width: 1, height: 1, getContext: () => ({ getImageData: () => ({ data: [0, 0, 0, 0] }) }) };
  const L = (zh, en) => (lang === 'en' ? en : zh);
  const state = { room: Iso.starterRoom(), progress: { coins: 9999, owned: Catalog.ITEMS.map((i) => i.id), landMax: 99 }, editing: false };
  let at = { x: 0, y: 0 };
  const window = { addEventListener() {}, devicePixelRatio: 1 };
  const RoomApp = {
    state, quiet: true, finePoint: () => at, setRoom: (r) => { state.room = r; }, putUpRoom: (r) => { state.room = r; },
    replaceBill: () => ({ missing: [], total: 5, back: 0, pay: 5, short: false }),
  };
  const c = vm.createContext({
    window, RoomApp, Catalog, Words, Common: { L, onDprChange() {} }, desk: { invoke() {} }, console, performance, MouseEvent: function MouseEvent(type, o) { Object.assign(this, { type }, o); },
    document: { getElementById: () => canvas, createElement: () => picture }, setTimeout: () => 0, clearTimeout() {}, setInterval: () => 0, clearInterval() {}, requestAnimationFrame() {},
    Iso: { ...Iso, objectSprite: () => ({ canvas: picture }), pickAt: () => c.erase },
  });
  vm.runInContext(/^function missingText[\s\S]*?^}/m.exec(read('src/renderer/room/room.js'))[0], c);
  RoomApp.missingText = c.missingText;
  vm.runInContext(read('src/renderer/room/editor.js'), c);
  const op = (o) => window.RoomEditor.op(o);
  const click = (x, y, z, more) => { at = Iso.project(state.room, x * Iso.TU, y * Iso.TU, z); return op({ op: 'click', ...more }).note; };
  return { state, op, click, RoomApp, erase: (hit) => { c.erase = hit; op({ op: 'erase', on: true }); return op({ op: 'click' }).note; } };
}

// Building away on the starting lawn: every note that comes of it, in the order they came.
function build(lang) {
  const e = editor(lang);
  const { state, op, click, erase, RoomApp } = e;
  const all = state.progress.owned;
  const own = (...gone) => { state.progress.owned = all.filter((id) => !gone.includes(id)); };
  const notes = [];
  const add = (...n) => notes.push(...n);
  const block = (id, kind) => op({ op: 'block', id, kind }).note;
  const paint = (key, id) => op({ op: 'paint', key, id }).note;
  op({ op: 'edit', on: true });
  // Blocks and the ground: paid, no coins, not unlocked, past what the level allows.
  block('brick');
  add(click(4.5, 2.5, 0));
  state.progress.coins = 0;
  add(click(4.5, 3.5, 0));
  state.progress.coins = 9999;
  own('block:brick');
  add(block('brick'));
  own();
  block('grass');
  state.progress.landMax = 8;
  add(click(8.5, 2.5, 0));
  state.progress.landMax = Math.max(...Catalog.STAGES.map((s) => s.land || 0));
  add(click(state.progress.landMax + 0.5, 2.5, 0));
  state.progress.landMax = 99;
  // Stairs: what stops them (said while pointing too), and up.
  block('stairs', 'stairs');
  add(op({ op: 'hover', x: 0, y: 0 }).note, click(20.5, 20.5, 0), click(4.5, 3.5, 0));
  block('spiral', 'spiral');
  add(click(5.5, 2.5, 0), click(2.5, 2.5, 0));
  // Floors: none picked, one tile, a whole storey.
  op({ op: 'shelf', id: 'floor' });
  add(click(0.5, 1.5, 0));
  paint('floor', 'wood');
  add(click(0.5, 1.5, 0), click(0.5, 1.5, 0, { shift: true }));
  state.room.zones[0].name = '';
  paint('floor', 'grass');
  add(click(0.5, 1.5, 0, { shift: true }));
  // Walls and the railing.
  op({ op: 'shelf', id: 'wall' });
  add(click(1, 5.5, 0));
  paint('wall', 'brick');
  add(click(1, 5.5, 0));
  paint('wall', 'navy');
  add(click(1, 5.5, 0), click(1, 5.5, 0));
  paint('wall', 'rail');
  add(click(1, 5.5, 0), click(1, 5.5, 0));
  // Taken away.
  add(erase({ object: 0 }), erase({ block: { x: 4, y: 2, f: 1, z: 32, face: 'top' } }), erase({ stair: { x: 4, y: 3 } }));
  // A whole house: something missing, too dear, dearer than it was, built.
  const bill = (b) => { RoomApp.replaceBill = () => ({ missing: [], total: 5, back: 0, pay: 5, short: false, ...b }); };
  bill({ missing: ['obj:desk', 'obj:sofa'] });
  add(op({ op: 'plan', id: 'shop' }).note);
  bill({ missing: Catalog.ITEMS.map((i) => i.id).filter((id) => id.startsWith('obj:')).slice(0, 9) });
  add(op({ op: 'plan', id: 'shop' }).note);
  bill({ short: true, pay: 12345 });
  add(op({ op: 'plan', id: 'shop' }).note);
  bill({ pay: 7 });
  add(op({ op: 'plan', id: 'shop', pay: 5 }).note, op({ op: 'plan', id: 'shop', pay: 7 }).note);
  bill({ pay: -7 });
  add(op({ op: 'plan', id: 'lake' }).note);
  return { notes, state: op({ op: 'state' }) };
}

test('building away: the same notes in either language, no Chinese left in English', () => {
  const zh = build('zh');
  const en = build('en');
  // (Prices come from the catalog: '#' for any number.)
  const said = (notes) => notes.filter(Boolean).map((n) => n.replace(/\d+/g, '#'));
  assert.deepEqual(en.notes.filter((n) => HAN.test(n)), []);
  const pairs = said(zh.notes).map((n, i) => [n, said(en.notes)[i]]);
  assert.equal(said(en.notes).length, pairs.length);
  assert.deepEqual(pairs, [
    ['（花了 # 金幣）', ' (spent # coins)'],
    ['金幣不夠：要 #，手上只有 #', 'Not enough coins: it costs # and you have #'],
    ['還沒解鎖「磚地基」，到招募機抽抽看', 'Not unlocked yet: Brick Foundation. Try your luck at Recruit'],
    ['地現在最大 #×#，團隊 Lv.# 可以擴到 #×#', 'The plot is #×# at most for now. At team Lv.# it can grow to #×#'],
    ['地最大 #×#，這邊鋪不出去了', "The ground can be #×# at most: it can't go further this way"],
    ['樓梯要放在地板上，旁邊要有比較高的地方', 'Stairs go on a floor with something higher next to it'],
    ['樓梯要放在地板上，旁邊要有比較高的地方', 'Stairs go on a floor with something higher next to it'],
    ['樓梯蓋好了（花了 # 金幣）', 'Stairs built (spent # coins)'],
    ['旋轉樓梯蓋好了（花了 # 金幣）', 'Spiral stairs built (spent # coins)'],
    ['旁邊要有比較高的地方（最多五層）', 'There must be something higher next to it (five levels at most)'],
    ['先選一樣下面的樣式', 'Pick a style below first'],
    ['這格換成「木地板」了', 'This tile is now Wood Floor'],
    ['草地整層換成「木地板」了', 'Grass is now all Wood Floor'],
    ['這層整層換成「草地」了', 'This storey is now all Grass'],
    ['先選一種牆', 'Pick a wall first'],
    ['（花了 # 金幣）', ' (spent # coins)'],
    ['換成「深藍牆」', 'Now Navy Wall'],
    ['拆掉一面牆', 'One wall taken down'],
    ['放了欄杆', 'Railing put up'],
    ['拆掉欄杆', 'Railing taken down'],
    ['已刪除：電腦桌（退回 # 金幣）', 'Removed: Computer Desk (# coins back)'],
    ['已拆掉一格（退回 # 金幣）', 'One block removed (# coins back)'],
    ['已刪除樓梯', 'Stairs removed'],
    ['還缺：電腦桌、沙發，抽到才能蓋', 'Missing: Computer Desk, Sofa. Recruit them before building'],
    ['還缺：電腦桌、伺服器、書櫃、地球儀、會議桌、櫃台鈴 等 # 樣，抽到才能蓋', 'Missing: Computer Desk, Server, Bookshelf, Globe, Meeting Table, Counter Bell and more (# in all). Recruit them before building'],
    ['金幣不夠：要 #，手上只有 #', 'Not enough coins: it costs # and you have #'],
    ['價錢變成 # 金幣了，再確認一次', 'The price is now # coins. Confirm again'],
    ['「街角小店」蓋好了（花了 # 金幣）', 'Corner Shop is built (spent # coins)'],
    ['「湖畔溫室」蓋好了（退回 # 金幣）', 'Lakeside Greenhouse is built (# coins back)'],
  ]);
  // Shelves, pieces, blocks, floors, walls and blueprints.
  assert.doesNotMatch(JSON.stringify(en.state), HAN);
  assert.match(JSON.stringify(zh.state), /家具.*欄杆/);
});
