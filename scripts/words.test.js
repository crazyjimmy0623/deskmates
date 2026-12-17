'use strict';
// What the characters say and the toasts, in English: the names and lines from the data tables are looked
// up in one table on each side (shared/words.js on Windows, DeskArt Words.swift on the Mac), which must say
// the same; the sentences written in place (actors.js, progress.js, fx.js) come out in either language,
// the Chinese unchanged.
// Run with: node --test scripts/words.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const Words = require('../src/shared/words');
const Catalog = require('../src/shared/catalog');
const { Actors, PASTIMES } = require('../src/main/actors');
const { Progress } = require('../src/main/progress');

const read = (p) => fs.readFileSync(path.join(__dirname, '..', p), 'utf8');
// The symbol in front of a line (glyphs.js turns it into an icon): the same in both languages.
const lead = (s) => /^\p{Extended_Pictographic}(️)?(‍\p{Extended_Pictographic}(️)?)*/u.exec(s)?.[0] || '';

test('the words table: words.js and Words.swift', () => {
  const swift = read('mac/Sources/DeskArt/Words.swift');
  const from = swift.indexOf('static let table');
  const body = swift.slice(from, swift.indexOf('\n    ]\n', from));
  const mac = {};
  for (const [, zh, en] of body.matchAll(/"((?:[^"\\]|\\.)*)": "((?:[^"\\]|\\.)*)"/g)) {
    assert.ok(!Object.hasOwn(mac, zh), `${zh} twice in Words.swift`);
    mac[zh] = en;
  }
  assert.ok(Object.keys(mac).length > 300);
  assert.deepEqual(Words.TABLE, mac);
});

test('every name and line the cores show has its English', () => {
  const names = [
    ...Object.values(Catalog.STATIONS).map((s) => s.name), ...Object.values(Catalog.RARITY).map((r) => r.name),
    ...Catalog.STAGES.map((s) => s.name), ...Catalog.ACHIEVEMENTS.map((a) => a.name), ...Catalog.ITEMS.map((i) => i.name),
    ...PASTIMES.flatMap((p) => p.says),
  ];
  assert.deepEqual(names.filter((n) => !Object.hasOwn(Words.TABLE, n)), []);
  for (const [zh, en] of Object.entries(Words.TABLE)) assert.equal(lead(en), lead(zh), zh);
});

test('english(): only what the table has', () => {
  assert.equal(Words.english('起步'), 'First Steps');
  assert.equal(Words.english('冷酷吉米'), 'Cool Jimmy');
  assert.equal(Words.english('隨便打的字'), '隨便打的字');
  assert.equal(Words.english('constructor'), 'constructor');
  assert.equal(Words.english(undefined), undefined);
});

function progressIn(zh) {
  const progress = {
    coins: 0, xp: 0, owned: [], achievements: {},
    stats: Object.fromEntries(['turns', 'toolCalls', 'edits', 'reads', 'pulls', 'activeMinutes', 'bugs', 'chests', 'focus'].map((k) => [k, 0])),
    checkIn: { last: '', streak: 0 }, days: {}, gifts: [],
  };
  const p = new Progress({ progress, touchProgress() {} }, () => zh);
  const toasts = [];
  p.on('toast', (t) => toasts.push(t.text));
  // A level that opens a stop (with more ground), the check-in, an achievement, a flow session.
  p.levelUp(Catalog.STAGES.find((s) => s.land && s.level > 1).level, 'user');
  p.levelUp(Catalog.TOP_LEVEL + 1, 'user');
  p.onFocusDone(25);
  for (let i = 0; i < 25; i++) p.onActiveMinute('code');
  return toasts;
}

test('progress toasts: Chinese as before, English the same lines', () => {
  const stage = Catalog.STAGES.find((s) => s.land && s.level > 1);
  const zh = progressIn(true);
  const en = progressIn(false);
  assert.equal(zh[0], `🎉 團隊升到 Lv.${stage.level}！解鎖「${stage.name}」`);
  assert.equal(en[0], `🎉 The team reached Lv.${stage.level}! Unlocked: ${Words.english(stage.name)}`);
  assert.equal(en[1], `🎁 A free pull waits at Recruit, and the plot can grow to ${stage.land}×${stage.land}`);
  const focusFirst = Catalog.ACHIEVEMENTS.find((a) => a.name === '專注新手');
  assert.ok(zh.includes(`🏆 成就解鎖：專注新手（+${focusFirst.reward} 金幣）`), zh.join('\n'));
  assert.ok(en.includes(`🏆 Achievement: Focus Beginner (+${focusFirst.reward} coins)`), en.join('\n'));
  assert.ok(zh.includes('📅 每日簽到：連續 1 天（+3 金幣）'));
  assert.ok(en.some((t) => t.startsWith('📅 Daily check-in: 1 ') && t.endsWith(' (+3 coins)')));
  assert.ok(zh.includes('🔥 專注 25 分鐘：寫程式（+3 金幣）'));
  assert.ok(en.includes('🔥 25 minutes of focus: Coding (+3 coins)'));
  assert.equal(en.length, zh.length);
  zh.forEach((t, i) => assert.equal(lead(en[i]), lead(t), t));
  assert.ok(en.every((t) => !/\p{Script=Han}/u.test(t)), en.join('\n'));
});

test('what the characters say follows the language, asked each time', () => {
  let zh = true;
  const settings = { sources: { activity: true, claude: true }, idleMinutes: 5, userName: '你', appMap: {}, characters: { projects: {} }, mode: 'island' };
  const a = new Actors({ settings, progress: { owned: [] }, room: {}, on() {}, touch() {} }, () => zh);
  try {
    a.claude({ event: 'SessionStart', session: 's1', project: 'p', cwd: '/p' });
    const mate = a.map.get('claude:s1');
    assert.equal(mate.say.text, '⚔️ 上工！');
    zh = false;
    a.claude({ event: 'PostToolUseFailure', session: 's1', tool: 'Bash' });
    assert.equal(mate.say.text, '💥 Bash failed');
    a.say(mate, '☕ 好香～');
    assert.equal(mate.say.text, '☕ Smells great');
    a.say(mate, '💬 隨便說的話');
    assert.equal(mate.say.text, '💬 隨便說的話', 'only lines from the table');
    a.setForeground('Code');
    assert.equal(a.map.get('user').name, 'You');
    settings.userName = '小明';
    a.setForeground('Code');
    assert.equal(a.map.get('user').name, '小明', 'a name you typed stays');
    zh = true;
    a.claude({ event: 'StopFailure', session: 's1' });
    assert.equal(mate.say.text, '💥 出錯了…');
  } finally {
    clearInterval(a.timer);
  }
});
