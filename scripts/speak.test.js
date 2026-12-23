'use strict';
// When the island speaks up: an AI done after a long turn or waiting for you (session-notice.js), how
// the page says it in each form (isle.js say), and what waits while nobody can see it (unseen.js).
// Run with: node --test scripts/speak.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const vm = require('vm');
const { EventEmitter } = require('events');
const { summarize } = require('../src/main/summarize');
const { SessionNotices, sessionTitle } = require('../src/main/session-notice');
const { watchScreen, screenOff } = require('../src/main/unseen');

const root = path.join(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8').replace(/\r\n/g, '\n');

// ---- What the sessions say ----

function sessions({ en = false, title } = {}) {
  const said = [];
  const c = { t: 1e6 };
  const n = new SessionNotices({ L: (zh, e) => (en ? e : zh), say: (t) => said.push(t), now: () => c.t, title: title || (async () => '') });
  // A hook as it comes in, after `s` seconds.
  const hook = (event, more = {}, { s = 0, id = 'a', ...o } = {}) => {
    c.t += s * 1000;
    return n.hook(id, summarize({ hook_event_name: event, session_id: id, cwd: 'C:\\dev\\deskmates', ...more }), o);
  };
  return { said, hook, n };
}
const claude = { claude: true };

test('done: said for a turn of 30 s or more, once', async () => {
  const { said, hook } = sessions();
  await hook('UserPromptSubmit', { prompt: '修好存檔\n第二行' });
  await hook('PostToolUse', { tool_name: 'Edit' }, { s: 20 });
  await hook('Stop', {}, { s: 9 });
  assert.deepEqual(said, [], '29 s');
  await hook('UserPromptSubmit', { prompt: '修好存檔\n第二行' }, { s: 5 });
  await hook('PostToolUse', { tool_name: 'Edit' }, { s: 20 });
  await hook('Stop', {}, { s: 10 });
  await hook('Stop', {}, { s: 60 });
  assert.deepEqual(said, ['修好存檔 做完了！']);
});

test('done: not for a turn you stopped or one that ended in an error', async () => {
  const { said, hook } = sessions();
  for (const [event, o] of [['Interrupt', {}], ['StopFailure', {}], ['Stop', { failed: true }]]) {
    await hook('UserPromptSubmit', { prompt: 'x' });
    await hook(event, {}, { s: 40, ...o });
  }
  assert.deepEqual(said, []);
});

test('done: a turn cut off with Esc, which no hook tells, is not counted into the next', async () => {
  const { said, hook } = sessions();
  await hook('UserPromptSubmit', { prompt: 'x' }, claude);
  await hook('UserPromptSubmit', { prompt: 'y' }, { s: 600, ...claude });
  await hook('Stop', {}, { s: 5, ...claude });
  assert.deepEqual(said, []);
  // (Antigravity says a turn starts at every step of one, with no prompt in it.)
  for (let i = 0; i < 4; i++) await hook('UserPromptSubmit', {}, { s: 10 });
  await hook('Stop', {}, { s: 1 });
  assert.deepEqual(said, ['y 做完了！']);
});

test('Claude Code waits: its Notification is what is said, once, and again after you answered', async () => {
  const { said, hook } = sessions();
  const ask = { notification_type: 'permission_prompt', message: 'Claude needs your permission to use Bash' };
  await hook('UserPromptSubmit', {}, claude);
  await hook('PermissionRequest', { tool_name: 'Bash' }, claude);
  assert.deepEqual(said, [], 'the request alone: the notification follows');
  await hook('Notification', ask, claude);
  await hook('Notification', ask, claude);
  await hook('PreToolUse', { tool_name: 'Read' }, claude); // another one going on beside it
  await hook('Notification', ask, claude);
  assert.deepEqual(said, ['deskmates：Claude needs your permission to use Bash']);
  await hook('PostToolUse', { tool_name: 'Bash' }, claude);
  await hook('Notification', ask, claude);
  assert.equal(said.length, 2);
  await hook('PostToolUse', { tool_name: 'Bash' }, claude);
  await hook('Notification', { notification_type: 'elicitation_dialog', message: '' }, claude);
  assert.equal(said[2], 'deskmates 在等你');
});

test('Claude Code idle for a minute after its answer: not said', async () => {
  const { said, hook } = sessions();
  await hook('Notification', { notification_type: 'idle_prompt', message: 'Claude is waiting for your input' }, claude);
  await hook('SessionStart', { source: 'compact' }, claude);
  assert.deepEqual(said, []);
});

test('the time counts from your answer, as on the Mac', async () => {
  const { said, hook } = sessions();
  await hook('UserPromptSubmit', { prompt: 'x' });
  await hook('PermissionRequest', { tool_name: 'Bash', tool_input: { command: 'npm test' } }, { s: 60 });
  await hook('PostToolUse', { tool_name: 'Bash' }, { s: 60 });
  await hook('Stop', {}, { s: 10 });
  assert.deepEqual(said, ['x：Bash · npm test']);
});

test('Codex and Antigravity: the request says what it asks; English in English', async () => {
  const { said, hook } = sessions({ en: true });
  await hook('PreToolUse', { tool_name: 'Bash' }, { id: 'codex' });
  await hook('PermissionRequest', { tool_name: 'Bash', tool_input: { command: 'rm -rf build', description: 'Delete the build folder' } }, { id: 'codex' });
  await hook('PreToolUse', { tool_name: 'Bash' }, { id: 'agy' });
  await hook('Stop', {}, { id: 'agy', s: 31 });
  assert.deepEqual(said, ['deskmates: Delete the build folder', 'deskmates is done!']);
});

test('sessions are apart; one that ended starts over; those never ended are not kept for ever', async () => {
  const { said, hook, n } = sessions();
  await hook('UserPromptSubmit', { prompt: 'one' }, { id: '1' });
  await hook('UserPromptSubmit', { prompt: 'two' }, { id: '2', s: 20 });
  await hook('Stop', {}, { id: '1', s: 15 });
  await hook('Stop', {}, { id: '2' });
  assert.deepEqual(said, ['one 做完了！']);
  await hook('SessionEnd', {}, { id: '1' });
  assert.equal(n.sessions.has('1'), false);
  for (let i = 0; i < 150; i++) await hook('PreToolUse', {}, { id: `s${i}` });
  assert.equal(n.sessions.size, 100);
  assert.ok(n.sessions.has('s149'));
});

test('the title: the name in the transcript, else the prompt, else the folder', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'deskmates-'));
  const file = path.join(dir, 's.jsonl');
  const line = (o) => `${JSON.stringify(o)}\n`;
  const pad = line({ type: 'user', text: `說到 "ai-title" ${'長'.repeat(500000)}` });
  try {
    fs.writeFileSync(file, line({ type: 'ai-title', aiTitle: '第一個' }) + pad + line({ type: 'ai-title', aiTitle: ' 修存檔 ' }) + pad + line({ type: 'ai-title', aiTitle: ' ' }) + '{"type":"ai-title","aiTi');
    assert.equal(await sessionTitle(file), '修存檔');
    fs.appendFileSync(file, `\n${line({ type: 'agent-name', agentName: '我取的' })}${line({ type: 'ai-title', aiTitle: '之後的' })}`);
    assert.equal(await sessionTitle(file), '我取的', 'the name you gave it first');
    for (const no of [undefined, '', 'x.jsonl', path.join(dir, 'gone.jsonl'), '\\\\host\\share\\s.jsonl', '//host/share/s.jsonl', path.join(dir, 's.txt')]) assert.equal(await sessionTitle(no), '');
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
  const { said, hook } = sessions({ title: async (f) => (f === 'has' ? '我取的' : '') });
  await hook('UserPromptSubmit', { prompt: '這次問的' });
  await hook('Stop', {}, { s: 30, transcript: 'has' });
  await hook('UserPromptSubmit', { prompt: '這次問的' });
  await hook('Stop', {}, { s: 30, transcript: 'none' });
  assert.deepEqual(said, ['我取的 做完了！', '這次問的 做完了！']);
  await hook('UserPromptSubmit', { prompt: '長'.repeat(200) });
  await hook('Stop', {}, { s: 30 });
  assert.equal(said[2], `${'長'.repeat(39)}… 做完了！`, 'a long one leaves room for the rest');
});

// ---- The page: isle.js say, sayNext ----

function island(form = {}) {
  const c = { t: 1e6 };
  const jobs = [];
  const log = [];
  const ctx = vm.createContext({
    Date: { now: () => c.t },
    setTimeout: (fn, ms) => { const j = { at: c.t + ms, fn }; jobs.push(j); return j; },
    clearTimeout: (j) => { const i = jobs.indexOf(j); if (i >= 0) jobs.splice(i, 1); },
    window: { IsleShot: { picking: () => !!ctx.picking, recording: () => false } },
    shell: { classList: { contains: () => false } },
    pagesNow: () => [{ id: 'home', els: ['music', 'clock'] }, { id: 'git', els: ['git'] }],
    go: (id) => { ctx.page = id; },
    pop: () => log.push('pop'), pulseLine: () => log.push('pulse'),
    setOpen: (on) => { if (on !== ctx.open) log.push(on ? 'open' : 'close'); ctx.open = on; },
    orbMode: false, compact: false, open: false, dragId: null, message: null, page: 'home', picking: false, ...form,
  });
  vm.runInContext(/^  const sayQueue = \[\][\s\S]*?(?=^  desk\.on\('fx')/m.exec(read('src/renderer/isle/isle.js'))[0], ctx);
  // Time goes by; the card closes by itself once there is nothing on it (isle.js pointer).
  const pass = (ms) => {
    for (const end = c.t + ms; c.t < end;) {
      c.t += 50;
      for (const j of jobs.filter((x) => x.at <= c.t)) { jobs.splice(jobs.indexOf(j), 1); j.fn(); }
      if (ctx.open && !ctx.mine && !(ctx.message?.until > c.t)) ctx.setOpen(false);
    }
  };
  const shown = () => (ctx.message?.until > c.t ? ctx.message.text : null);
  return { ctx, log, pass, shown, say: (...a) => ctx.say(...a) };
}

test('an AI done or waiting opens the card and is said in all three forms, with the sound', () => {
  for (const form of [{}, { orbMode: true }, { compact: true }]) {
    const i = island(form);
    i.say('存檔 做完了！', true);
    assert.deepEqual([i.log, i.shown()], [['open', 'pop'], '存檔 做完了！'], JSON.stringify(form));
    i.pass(4200);
    assert.equal(i.ctx.open, false, 'and closes again');
  }
});

test('the rest keep the quiet way as a ball: a pulse, read when opened', () => {
  const i = island({ orbMode: true });
  i.say('升級了');
  assert.deepEqual([i.log, i.shown(), i.ctx.open], [['pulse'], '升級了', false]);
  i.say('升級了');
  assert.equal(i.log.length, 1, 'the same again while it waits to be read');
  i.pass(11000);
  i.say('升級了');
  assert.equal(i.log.length, 2, 'the same news another time is news');
});

test('as a ball, a level-up and an AI done together: the card for the one, then the pulse for the other', () => {
  for (const order of [['升級了', '存檔 做完了！'], ['存檔 做完了！', '升級了']]) {
    const i = island({ orbMode: true });
    for (const t of order) i.say(t, t !== '升級了');
    assert.equal(i.shown(), '存檔 做完了！');
    i.pass(4500);
    assert.deepEqual([i.shown(), i.ctx.open, i.log.at(-1)], ['升級了', false, 'pulse']);
  }
});

test('several at once: one after another, nothing twice, five at most', () => {
  const i = island({ orbMode: true });
  for (const t of ['a', 'b', 'b', 'c', 'd', 'e', 'f', 'g']) i.say(t, true);
  const heard = [];
  for (let n = 0; n < 40; n++) { if (i.shown() && heard.at(-1) !== i.shown()) heard.push(i.shown()); i.pass(1000); }
  assert.deepEqual(heard, ['a', 'b', 'c', 'd', 'e', 'f']);
});

test('nobody can see the island: held, in every form, and said one by one after', () => {
  for (const orbMode of [false, true]) {
    const i = island({ orbMode });
    vm.runInContext('unseen = true', i.ctx);
    for (const t of ['a', 'b', 'c', 'd', 'e', 'f']) i.say(t, true);
    i.say('升級了');
    i.pass(8 * 3600 * 1000);
    assert.deepEqual([i.log, i.shown()], [[], null]);
    vm.runInContext('unseen = false', i.ctx);
    const heard = [];
    for (let n = 0; n < 60; n++) { i.pass(500); if (i.shown() && heard.at(-1) !== i.shown()) heard.push(i.shown()); }
    assert.deepEqual(heard, ['a', 'b', 'c', 'd', 'e'], 'the first five, however old, as the Mac keeps them');
  }
  const i = island({ orbMode: true });
  vm.runInContext('unseen = true', i.ctx);
  i.say('升級了');
  i.pass(60000);
  assert.deepEqual(i.log, []);
  vm.runInContext('unseen = false', i.ctx);
  i.pass(1000);
  assert.deepEqual([i.log, i.shown()], [['pulse'], '升級了']);
});

test('the screen locked, asleep or off, till all of them are over; a notice that never came is made up for', () => {
  const pm = Object.assign(new EventEmitter(), { state: 'active', getSystemIdleState: () => pm.state });
  const told = [];
  let t = 1e6;
  const w = watchScreen({ powerMonitor: pm, tell: (on) => told.push(on), now: () => t });
  pm.emit('lock-screen');
  w.check(0); // the system hasn't got there yet
  assert.deepEqual(told, [true]);
  pm.state = 'locked';
  t += 60000;
  w.set('off', true);
  pm.emit('suspend');
  pm.emit('resume');
  pm.state = 'active';
  pm.emit('unlock-screen');
  assert.deepEqual(told, [true], 'still off');
  w.set('off', false);
  assert.deepEqual(told, [true, false]);
  // Unlock, resume or the screen coming on never heard of: the system's own word, and you at the keyboard.
  pm.emit('lock-screen');
  pm.emit('suspend');
  w.set('off', true);
  t += 6000;
  w.check(300);
  assert.equal(told.length, 3, 'nobody there yet');
  t += 6000;
  w.check(1);
  assert.deepEqual(told, [true, false, true, false]);
  pm.state = 'locked';
  t += 6000;
  w.check(1);
  assert.equal(told.at(-1), true, 'locked, and nothing said so');
});

test('the message about the screen: off, on, dimmed; another setting is not ours', () => {
  const m = (v, id = '5695e66f4a70a0478f24c28d936fda47') => Uint8Array.from([...Buffer.from(id, 'hex'), 4, 0, 0, 0, v, 0, 0, 0]);
  assert.deepEqual([0, 1, 2].map((v) => screenOff(m(v))), [true, false, false]);
  assert.equal(screenOff(m(0, '00'.repeat(16))), null);
  assert.equal(screenOff(new Uint8Array(4)), null);
});

test('main says when the island can be seen: once each time it changes, and to a page that starts over', () => {
  const src = read('src/main/windows.js');
  const body = /^  tellUnseen\(\) \{[\s\S]*?^  \}/m.exec(src)[0];
  const w = vm.runInNewContext(`({ ${body} })`);
  const sent = [];
  Object.assign(w, { isleHidden: false, isle: { isDestroyed: () => false, webContents: { send: (_c, m) => sent.push(m.unseen) } } });
  const steps = [['screenUnseen', true], ['isleHidden', true], ['screenUnseen', false], ['isleHidden', false], ['orb', { moving: {} }], ['orb', { moving: false }]];
  for (const [k, v] of steps) { w[k] = v; w.tellUnseen(); w.tellUnseen(); }
  assert.deepEqual(sent, [true, false, true, false]);
});

test('the card open on another page, or a box being drawn for a picture: it waits', () => {
  const i = island({ orbMode: true, open: true, mine: true, page: 'git' });
  i.say('存檔 做完了！', true);
  i.pass(5000);
  assert.equal(i.shown(), null);
  assert.equal(i.ctx.page, 'git');
  i.ctx.mine = false;
  i.ctx.open = false;
  i.ctx.picking = true;
  i.pass(3000);
  assert.equal(i.shown(), null);
  i.ctx.picking = false;
  i.pass(1100);
  assert.deepEqual([i.shown(), i.ctx.page], ['存檔 做完了！', 'home']);
});
