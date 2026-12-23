'use strict';
// The shortcuts block's main-process side with a pretend Electron: what the page may ask for and what it may
// not, where dropped things go, the pictures, and opening a terminal when something is wrong. Nothing is opened.
// Run with: node --test scripts/shortcuts-main.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const { EventEmitter } = require('events');
const fs = require('fs');
const Module = require('module');

const said = { opened: [], shown: [], menus: [], asked: [] };
let links = {}; // .lnk -> what it points at
let picks = null;
const image = { isEmpty: () => false, toDataURL: () => 'data:image/png;base64,small', resize: () => image };
const electron = {
  app: { getFileIcon: async () => image },
  BrowserWindow: { fromWebContents: () => null },
  Menu: { buildFromTemplate: (items) => ({ popup: () => said.menus.push(items) }) },
  dialog: { showOpenDialog: async (o) => { said.asked.push(o); return picks ? { canceled: false, filePaths: picks } : { canceled: true, filePaths: [] }; } },
  nativeImage: { createFromDataURL: () => image },
  screen: Object.assign(new EventEmitter(), {
    getAllDisplays: () => [{ id: 1, internal: true, label: '', bounds: { x: 0, y: 0 }, workArea: { x: 0, y: 0, width: 1536, height: 824 } },
      { id: 2, internal: false, label: 'DELL', bounds: { x: 1536, y: 0 }, workArea: { x: 1536, y: 0, width: 1920, height: 1040 } }],
    getCursorScreenPoint: () => ({ x: 5, y: 5 }),
    getDisplayNearestPoint: () => electron.screen.getAllDisplays()[0],
    dipToScreenRect: (_w, r) => r,
  }),
  shell: {
    openPath: async (p) => { said.opened.push(p); return p.includes('broken') ? 'Failed to open path' : ''; },
    openExternal: async () => {},
    showItemInFolder: (p) => said.shown.push(p),
    readShortcutLink: (p) => { if (!(p in links)) throw new Error('no'); return { target: links[p] }; },
  },
};
let pictures = () => []; // what shortcut-icons.ps1 would print for what it is asked
const children = { ...require('child_process'), execFile: (_file, _args, o, done) => setImmediate(() => done(null, pictures(JSON.parse(o.env.DESKMATES_ICONS)).map((r) => JSON.stringify(r)).join('\r\n'))) };
const load = Module._load;
Module._load = function (request, parent, ...rest) {
  if (request === 'electron') return electron;
  if (request === 'child_process' && /[\\/]main[\\/]shortcuts\.js$/.test(parent?.filename || '')) return children;
  return load.call(this, request, parent, ...rest);
};
const T = require('../src/main/terminals');
const { setup } = require('../src/main/shortcuts');

// On the pretend computer these are there; the Windows paths mean nothing to this one.
const here = new Set();
const access = fs.promises.access;
fs.promises.access = async (p) => {
  if (!/^[A-Z]:\\/i.test(String(p))) return access(p);
  if (!here.has(p)) throw Object.assign(new Error('gone'), { code: String(p).includes('WindowsApps') ? 'EPERM' : 'ENOENT' });
};

function start(t, shortcuts, { windows = true, terminals = { wt: 'C:\\wt.exe', cmd: 'C:\\cmd.exe' } } = {}) {
  for (const k of Object.keys(said)) said[k].length = 0;
  links = {};
  picks = null;
  pictures = () => [];
  here.clear();
  const platform = Object.getOwnPropertyDescriptor(process, 'platform');
  Object.defineProperty(process, 'platform', { value: windows ? 'win32' : 'darwin' });
  const was = { installed: T.installed, openOn: T.openOn };
  T.installed = () => terminals;
  const handlers = {}, sent = [];
  const store = Object.assign(new EventEmitter(), {
    settings: { island: { shortcuts, theme: 'sky' } },
    updateSettings(patch) { this.settings = { ...this.settings, ...patch }; this.emit('settings', this.settings); },
  });
  const part = setup({ handle: (c, fn) => { handlers[c] = fn; }, broadcast: (c, d) => sent.push([c, d]), store, windows: { isleDisplay: () => electron.screen.getAllDisplays()[1] }, L: (_zh, en) => en, note: (n) => sent.push(['note', n]) });
  const settle = async () => { for (let i = 0; i < 40; i++) await new Promise((r) => setImmediate(r)); };
  t.after(async () => {
    part.stop();
    await settle(); // what is still being looked at, before the next one's computer
    Object.assign(T, was);
    Object.defineProperty(process, 'platform', platform);
  });
  const event = { sender: {} };
  return {
    store, sent, call: (c, ...a) => handlers[c](...a, event), list: () => store.settings.island.shortcuts,
    toasts: () => sent.filter(([c]) => c === 'fx').map(([, d]) => d.text),
    settle,
  };
}

test('only what is in the list is opened, and never as a terminal', async (t) => {
  const s = start(t, ['C:\\a.exe', '~\\b.txt', 'terminal']);
  here.add('C:\\a.exe');
  here.add('C:\\Windows\\System32\\calc.exe');
  for (const bad of ['C:\\Windows\\System32\\calc.exe', 'terminal', '', null, 7, ['C:\\a.exe'], { toString: () => 'C:\\a.exe' }, 'https://example.com']) s.call('shortcuts:open', bad);
  await s.settle();
  assert.deepEqual(said.opened, []);
  s.call('shortcuts:open', 'C:\\a.exe');
  await s.settle();
  assert.deepEqual([said.opened, s.toasts()], [['C:\\a.exe'], []]);
});

test('a .lnk is opened itself, so its arguments and "run as" hold', async (t) => {
  const s = start(t, ['C:\\Game.lnk']);
  here.add('C:\\Game.lnk');
  here.add('C:\\Game\\game.exe');
  links = { 'C:\\Game.lnk': 'C:\\Game\\game.exe' };
  s.call('shortcuts:open', 'C:\\Game.lnk');
  await s.settle();
  assert.deepEqual(said.opened, ['C:\\Game.lnk']);
  here.delete('C:\\Game\\game.exe'); // what it points at was uninstalled
  s.call('shortcuts:open', 'C:\\Game.lnk');
  await s.settle();
  assert.equal(said.opened.length, 1);
  assert.match(s.toasts()[0], /“Game” is gone/);
  links['C:\\Game.lnk'] = 'C:\\Program Files\\WindowsApps\\game.exe'; // not ours to look at: there, for all we know
  s.call('shortcuts:open', 'C:\\Game.lnk');
  await s.settle();
  assert.equal(said.opened.length, 2);
});

test('gone, or it would not open: one sentence', async (t) => {
  const s = start(t, ['C:\\gone.exe', 'C:\\broken.exe']);
  here.add('C:\\broken.exe');
  s.call('shortcuts:open', 'C:\\gone.exe');
  s.call('shortcuts:open', 'C:\\broken.exe');
  await s.settle();
  assert.deepEqual(said.opened, ['C:\\broken.exe']);
  assert.equal(s.toasts().length, 2);
});

test('saving: another order or fewer, nothing new, and the other settings stay', (t) => {
  const s = start(t, ['C:\\a.exe', 'C:\\b.exe', 'terminal']);
  s.call('shortcuts:save', ['terminal', 'C:\\evil.exe', 'C:\\a.exe', 'C:\\a.exe', 3]);
  assert.deepEqual(s.list(), ['terminal', 'C:\\a.exe']);
  assert.equal(s.store.settings.island.theme, 'sky');
  s.call('shortcuts:save', 'C:\\a.exe');
  s.call('shortcuts:save');
  assert.deepEqual(s.list(), ['terminal', 'C:\\a.exe']);
});

test('dropped: on the block anything, elsewhere only apps', (t) => {
  const s = start(t, []);
  links = { 'C:\\App.lnk': 'C:\\App\\app.exe', 'C:\\Doc.lnk': 'C:\\doc.pdf', 'C:\\Store.lnk': '' };
  assert.equal(s.call('shortcuts:drop', ['C:\\doc.pdf'], false), false);
  assert.equal(s.call('shortcuts:drop', ['C:\\Doc.lnk'], false), false);
  assert.equal(s.call('shortcuts:drop', ['C:\\App.lnk', 'C:\\doc.pdf'], false), false); // together: the tray's
  assert.deepEqual(s.list(), []);
  assert.equal(s.call('shortcuts:drop', ['C:\\App.lnk', 'C:\\Store.lnk', 'C:\\x.exe'], false), true);
  assert.equal(s.call('shortcuts:drop', ['C:\\doc.pdf', 'C:\\Projects', 'C:\\x.exe'], true), true);
  assert.deepEqual(s.list(), ['C:\\App.lnk', 'C:\\Store.lnk', 'C:\\x.exe', 'C:\\doc.pdf', 'C:\\Projects']);
  for (const bad of [null, 'C:\\x.exe', [], ['x.exe'], [3], ['https://example.com/x.exe']]) assert.equal(s.call('shortcuts:drop', bad, true), false);
});

test('the ＋ menu: files, folders, and the terminals not there yet', async (t) => {
  const s = start(t, ['terminal']); // = wt
  s.call('shortcuts:check');
  await s.settle();
  s.call('shortcuts:plus');
  const [menu] = said.menus;
  assert.deepEqual(menu.filter((i) => i.label).map((i) => i.label), ['App or file…', 'Folder…', 'Terminal: a new window, maximized', 'Command Prompt']);
  menu.at(-1).click();
  assert.deepEqual(s.list(), ['terminal', 'terminal:cmd']);
  picks = ['D:\\Work'];
  menu[1].click();
  await s.settle();
  assert.deepEqual(said.asked[0].properties, ['openDirectory', 'multiSelections']);
  assert.deepEqual(s.list(), ['terminal', 'terminal:cmd', 'D:\\Work']);
});

test('right click: shown in Explorer, taken off; a terminal has no file', (t) => {
  const s = start(t, ['C:\\a.exe', 'terminal']);
  s.call('shortcuts:menu', 'C:\\other.exe');
  assert.equal(said.menus.length, 0);
  s.call('shortcuts:menu', 'C:\\a.exe');
  said.menus[0][0].click();
  assert.deepEqual(said.shown, ['C:\\a.exe']);
  said.menus[0][1].click();
  assert.deepEqual(s.list(), ['terminal']);
  s.call('shortcuts:menu', 'terminal');
  assert.ok(!said.menus[1].some((i) => /Explorer/.test(i.label)));
});

test('what they look like: names, sharp pictures, what is missing', async (t) => {
  const s = start(t, ['C:\\code.exe', 'C:\\Game.lnk', 'C:\\Projects', 'C:\\old.pdf', 'C:\\Dead.lnk']);
  for (const p of ['C:\\code.exe', 'C:\\Game.lnk', 'C:\\Game\\game.exe', 'C:\\Projects', 'C:\\Dead.lnk']) here.add(p);
  links = { 'C:\\Game.lnk': 'C:\\Game\\game.exe', 'C:\\Dead.lnk': 'C:\\nothing\\x.exe' };
  let asked = 0;
  pictures = (todo) => {
    asked += todo.length;
    assert.deepEqual(todo.find((x) => x.key === 'C:\\Game.lnk').from, ['C:\\Game\\game.exe', 'C:\\Game.lnk']); // what it points at first: no arrow on it
    return todo.map((x) => ({ key: x.key, png: x.key === 'C:\\Projects' ? null : `big:${x.key}`, name: x.app ? 'Visual Studio Code' : '' }));
  };
  s.call('shortcuts:check');
  await s.settle();
  const { looks, terminals, displays } = s.call('shortcuts:get');
  assert.deepEqual(Object.fromEntries(Object.entries(looks).map(([k, l]) => [k, [l.name, l.app, l.missing, l.icon]])), {
    'C:\\code.exe': ['Visual Studio Code', true, false, 'data:image/png;base64,big:C:\\code.exe'],
    'C:\\Game.lnk': ['Game', true, false, 'data:image/png;base64,big:C:\\Game.lnk'],
    'C:\\Projects': ['Projects', false, false, 'data:image/png;base64,small'], // none from the shell: Electron's
    'C:\\old.pdf': ['old.pdf', false, true, null],
    'C:\\Dead.lnk': ['Dead', true, true, 'data:image/png;base64,small'],
  });
  assert.deepEqual(terminals.map((x) => [x.id, x.name, x.icon]), [['wt', 'Windows Terminal', 'data:image/png;base64,big:terminal:wt'], ['cmd', 'Command Prompt', 'data:image/png;base64,big:terminal:cmd']]);
  assert.equal(displays, 2);
  assert.deepEqual(s.sent.filter(([c]) => c === 'note'), []);
  // Asked for once, not every time the card opens.
  const before = asked;
  s.store.updateSettings({ island: { ...s.store.settings.island, shortcuts: ['C:\\code.exe', 'C:\\Projects'] } });
  await s.settle();
  assert.equal(asked, before);
  assert.deepEqual(Object.keys(s.call('shortcuts:get').looks), ['C:\\code.exe', 'C:\\Projects']);
});

test('a terminal: on the display asked for, and a word when it went another way', async (t) => {
  const s = start(t, ['terminal']);
  const went = [];
  let how = () => 'new';
  T.openOn = async (id, file, area) => { went.push([id, file, area.x]); return how(id); };
  s.call('isle:terminal', 2, 'cmd');
  s.call('isle:terminal', 1, 'cmd');
  s.call('isle:terminal', null, null); // the AI block's button: the first one there is, where the island is
  s.call('isle:terminal', null, 'cmd'); // a click: where the island is
  s.call('isle:terminal', 99, 'wt'); // a display that is gone: there too
  await s.settle();
  assert.deepEqual(went, [['cmd', 'C:\\cmd.exe', 1536], ['cmd', 'C:\\cmd.exe', 0], ['wt', 'C:\\wt.exe', 1536], ['cmd', 'C:\\cmd.exe', 1536], ['wt', 'C:\\wt.exe', 1536]]);
  // Its right-click menu: every display, then taking it off.
  said.menus.length = went.length = 0;
  s.call('shortcuts:menu', 'terminal');
  assert.deepEqual(said.menus[0].map((i) => i.label || i.type), ['Open on the built-in display', 'Open on the external display (DELL)', 'separator', 'Remove from shortcuts']);
  said.menus[0][0].click();
  await s.settle();
  assert.deepEqual(went, [['wt', 'C:\\wt.exe', 0]]);
  assert.deepEqual(s.toasts(), []);
  how = () => 'old';
  s.call('isle:terminal', 1, 'wt');
  await s.settle();
  assert.match(s.toasts()[0], /didn't open a new window/);
  how = (id) => (id === 'wt' ? 'failed' : 'new'); // Windows Terminal broken: the Command Prompt, as before
  went.length = 0;
  s.call('isle:terminal', 1, 'wt');
  await s.settle();
  assert.deepEqual(went.map(([id]) => id), ['wt', 'cmd']);
  assert.equal(s.toasts()[1], "Couldn't open Windows Terminal, so here's Command Prompt");
  how = () => 'failed';
  s.call('isle:terminal', 1, 'cmd');
  await s.settle();
  assert.equal(s.toasts()[2], "Couldn't open Command Prompt");
});

test('no terminal at all, or one with a made-up name', async (t) => {
  const s = start(t, ['terminal'], { terminals: {} });
  T.openOn = async () => assert.fail('nothing to open');
  s.call('isle:terminal', 1, 'wt');
  assert.equal(s.toasts()[0], "That terminal isn't installed");
  s.call('isle:terminal', 1, '..\\evil');
  await s.settle();
  assert.equal(s.toasts().length, 2);
});
