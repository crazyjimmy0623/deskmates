'use strict';
// The shortcuts block: what is saved, how the icons are laid out, dragging one to another place, which
// terminal and how it is opened. The same cases as the Mac's (mac/Tests/DeskmatesTests/ShortcutTests.swift)
// where the two do the same, and Windows' own. No Electron, nothing is opened.
// Run with: node --test scripts/shortcuts.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const S = require('../src/shared/shortcuts');
const T = require('../src/main/terminals');
const LaunchEnv = require('../src/main/launch-env');

const HOME = 'C:\\Users\\x';

// ---- What is saved ----

test('old settings keep the terminal; an emptied list stays empty', () => {
  assert.deepEqual(S.listOf({}), ['terminal']);
  assert.deepEqual(S.listOf(undefined), ['terminal']);
  assert.deepEqual(S.listOf({ shortcuts: null }), ['terminal']);
  assert.deepEqual(S.listOf({ shortcuts: [] }), []);
});

test('unknown and duplicate entries are dropped', () => {
  assert.deepEqual(S.clean(['', 'C:\\a.exe', 'terminal', 'C:\\a.exe']), ['C:\\a.exe', 'terminal']);
  assert.deepEqual(S.clean(['C:\\A.exe', 'c:\\a.EXE', 'D:\\', '\\\\nas\\share\\x.pdf', '~\\Desktop']), ['C:\\A.exe', 'D:\\', '\\\\nas\\share\\x.pdf', '~\\Desktop']);
  assert.deepEqual(S.clean(['terminal:wt', 'terminal:com.apple.Terminal', 'terminal:', 'terminal:constructor']), ['terminal:wt']);
  assert.deepEqual(S.clean([null, 3, {}, ['C:\\a.exe'], 'a.exe', '..\\a.exe', 'https://example.com', 'shell:startup', '\\\\?\\C:\\a.exe', 'C:\\a\0b']), []);
  assert.deepEqual(S.clean('C:\\a.exe'), []);
  assert.deepEqual(S.clean(undefined), []);
});

test('home is written as ~', () => {
  assert.equal(S.key('C:\\Users\\x\\Documents\\x y.txt', HOME), '~\\Documents\\x y.txt');
  assert.equal(S.key('c:/users/X/Documents/x y.txt', HOME), '~\\Documents\\x y.txt');
  assert.equal(S.pathOf('~\\Documents\\x y.txt', HOME), 'C:\\Users\\x\\Documents\\x y.txt');
  assert.equal(S.pathOf('~/Documents/x y.txt', `${HOME}\\`), 'C:\\Users\\x\\Documents\\x y.txt');
  assert.equal(S.key('C:\\Users\\xavier\\a.txt', HOME), 'C:\\Users\\xavier\\a.txt'); // someone else's
  assert.equal(S.key('C:\\Games\\', HOME), 'C:\\Games');
  assert.equal(S.key('D:\\', HOME), 'D:\\');
  assert.equal(S.pathOf('D:\\x', HOME), 'D:\\x');
});

test('dropped ones go last, and only once', () => {
  const a = 'C:\\Program Files\\A\\a.exe', b = 'C:\\B\\b.lnk';
  assert.deepEqual(S.adding([a, b, a], ['terminal'], HOME), ['terminal', a, b]);
  assert.deepEqual(S.adding([a.toUpperCase()], [a, 'terminal'], HOME), [a, 'terminal']);
  assert.deepEqual(S.adding(['https://example.com', '', null, 'x.exe'], [], HOME), []);
  assert.deepEqual(S.adding([`${HOME}\\Desktop\\Game.lnk`], [], HOME), ['~\\Desktop\\Game.lnk']);
});

test('the page can reorder and take off, never bring in a path', () => {
  const have = ['C:\\a.exe', 'terminal', '~\\b.txt'];
  assert.deepEqual(S.allowed(['~\\b.txt', 'C:\\a.exe'], have), ['~\\b.txt', 'C:\\a.exe']);
  assert.deepEqual(S.allowed(['C:\\Windows\\System32\\calc.exe', 'terminal:cmd', 'C:\\a.exe', 7], have), ['terminal:cmd', 'C:\\a.exe']);
  assert.deepEqual(S.allowed('C:\\a.exe', have), []);
});

test('apps and files go to different places', () => {
  assert.ok(S.isApp('C:\\A\\a.exe') && S.isApp('C:\\A\\B.EXE'));
  assert.ok(S.isApp('C:\\a.lnk', { target: 'C:\\A\\a.exe' }));
  assert.ok(S.isApp('C:\\Calculator.lnk', { target: '' })); // a Store app: no file behind it
  assert.ok(!S.isApp('C:\\a.lnk', { target: 'C:\\notes.txt' }));
  assert.ok(!S.isApp('C:\\a.lnk', { target: 'C:\\Projects' }));
  assert.ok(!S.isApp('C:\\a.lnk', null)); // unreadable
  assert.ok(!S.isApp('C:\\x.png') && !S.isApp('C:\\folder.exe\\x'));
  assert.ok(S.looksLikeApps(['application/x-msdownload']));
  assert.ok(!S.looksLikeApps(['application/x-msdownload', 'image/png']));
  assert.ok(!S.looksLikeApps(['']) && !S.looksLikeApps([]));
});

test('names, as Explorer shows them', () => {
  assert.equal(S.nameOf('~\\Desktop\\Google Chrome.lnk'), 'Google Chrome');
  assert.equal(S.nameOf('C:\\x\\Foo.exe - Shortcut.lnk'), 'Foo.exe');
  assert.equal(S.nameOf('C:\\x\\Foo - 捷徑 (2).lnk'), 'Foo');
  assert.equal(S.nameOf('C:\\Games\\game.exe'), 'game');
  assert.equal(S.nameOf('C:\\x\\Hollow Knight.url'), 'Hollow Knight');
  assert.equal(S.nameOf('C:\\x\\report.final.pdf'), 'report.final.pdf');
  assert.equal(S.nameOf('C:\\x\\Projects'), 'Projects');
  assert.equal(S.nameOf('D:\\'), 'D:\\');
});

// ---- Laying them out ----

test('columns fit', () => {
  assert.equal(S.columns(178), 3); // the block at its narrowest (210): 178 inside
  assert.equal(S.columns(300), 5);
  assert.equal(S.columns(20), 1);
});

test('large in a wide block, as long as one row holds them', () => {
  assert.deepEqual(S.grid(600, 5), { big: true, cols: 5, w: 88, h: 92 });
  assert.equal(S.grid(600, 6).big, true); // 6 * 94 - 6 = 558
  assert.equal(S.grid(600, 7).big, false);
  assert.equal(S.grid(479, 1).big, false);
  const g = S.grid(178, 9);
  assert.ok(Math.abs(g.cols * g.w + (g.cols - 1) * S.GAP - 178) < 1e-9); // the cells fill the row
  assert.equal(S.grid(600, 0).cols, 1);
});

test('dragging puts it where the hand is', () => {
  const l = ['a', 'b', 'c', 'd', 'e']; // three columns: a b c / d e
  assert.deepEqual(S.order(l, 'a', { x: 0.2, y: 0.1 }, 3), l);
  assert.deepEqual(S.order(l, 'a', { x: 2.1, y: 0 }, 3), ['b', 'c', 'a', 'd', 'e']);
  assert.deepEqual(S.order(l, 'a', { x: 0, y: 1 }, 3), ['b', 'c', 'd', 'a', 'e']);
  assert.deepEqual(S.order(l, 'e', { x: 0, y: -2 }, 3), ['e', 'a', 'b', 'c', 'd']);
  assert.deepEqual(S.order(l, 'a', { x: 9, y: 9 }, 3), ['b', 'c', 'd', 'e', 'a']);
  assert.deepEqual(S.order(l, 'zzz', { x: 0, y: 0 }, 3), l);
  // A terminal with two displays takes two places.
  assert.deepEqual(S.order(['terminal', 'a', 'b'], 'a', { x: 0, y: 0 }, 3, (s) => (s === 'terminal' ? 2 : 1)), ['a', 'terminal', 'b']);
});

test('every place can be reached', () => {
  const l = [...'01234567'];
  for (const item of l) for (let to = 0; to < l.length; to++) {
    const got = S.order(l, item, { x: to % 3, y: Math.floor(to / 3) }, 3);
    assert.equal(got.indexOf(item), to);
    assert.deepEqual(got.filter((s) => s !== item), l.filter((s) => s !== item));
  }
});

test('what is not shown is kept', () => {
  const list = ['terminal:wezterm', 'C:\\a.exe', 'terminal', 'terminal:wt', 'C:\\b.exe'];
  const now = S.shown(list, ['wt', 'cmd']);
  assert.deepEqual(now, ['C:\\a.exe', 'terminal', 'C:\\b.exe']); // 'terminal' is wt here: one button
  assert.deepEqual(S.reordered(['C:\\b.exe', 'C:\\a.exe', 'terminal'], list), ['C:\\b.exe', 'C:\\a.exe', 'terminal', 'terminal:wezterm', 'terminal:wt']);
});

test('displays: left to right, numbered when several look alike', () => {
  assert.deepEqual(S.displays([{ id: 1, internal: true, x: 0, y: 0 }]), [{ id: 1, internal: true, name: '', n: 0 }]);
  assert.deepEqual(S.displays([{ id: 1, internal: true, x: 0, y: 0 }, { id: 2, x: -1920, y: 0, name: 'DELL' }]).map((d) => [d.id, d.n]), [[2, 0], [1, 0]]);
  assert.deepEqual(S.displays([{ id: 7, x: 1920, y: 0 }, { id: 5, x: 0, y: 0 }]).map((d) => [d.id, d.n]), [[5, 1], [7, 2]]);
});

// ---- Which terminal ----

test('which terminal', () => {
  const have = ['wt', 'powershell', 'cmd'];
  assert.equal(S.which('terminal', have), 'wt'); // as it was before this block: the first one there is
  assert.equal(S.which('terminal', ['powershell', 'cmd']), 'powershell');
  assert.equal(S.which('terminal', []), null);
  assert.equal(S.which('terminal:cmd', have), 'cmd');
  assert.equal(S.which('terminal:wezterm', have), null); // not installed: not shown
  assert.equal(S.which('C:\\Windows\\System32\\cmd.exe', have), null); // a shortcut to the app itself isn't one
  assert.ok(!S.isTerminal('~\\terminal') && !S.isTerminal('terminals'));
  assert.deepEqual(Object.keys(T.KNOWN).sort(), [...S.TERMINALS].sort());
  assert.equal(S.TERMINALS.at(-1), 'cmd'); // always there
});

const ENV = {
  LOCALAPPDATA: 'C:\\Users\\x\\AppData\\Local', ProgramFiles: 'C:\\Program Files', SystemRoot: 'C:\\Windows', USERPROFILE: HOME,
  Path: 'C:\\Windows\\system32;D:\\Tools\\Git\\cmd;C:\\Users\\x\\scoop\\shims;bin;\\\\nas\\tools;;C:\\Users\\x\\AppData\\Local\\Microsoft\\WindowsApps\\',
};
const has = (...files) => (f) => files.some((x) => x.toLowerCase() === f.toLowerCase());

test('only the terminals that are here', () => {
  const sys = ['C:\\Windows\\System32\\cmd.exe', 'C:\\Windows\\System32\\WindowsPowerShell\\v1.0\\powershell.exe'];
  assert.deepEqual(Object.keys(T.installed(ENV, has(...sys))), ['powershell', 'cmd']);
  assert.deepEqual(T.installed(ENV, () => false), {});
  const all = T.installed(ENV, has(...sys, 'C:\\Users\\x\\AppData\\Local\\Microsoft\\WindowsApps\\wt.exe', 'D:\\Tools\\Git\\git-bash.exe', 'C:\\Users\\x\\scoop\\shims\\alacritty.exe'));
  assert.deepEqual(Object.keys(all), ['wt', 'alacritty', 'gitbash', 'powershell', 'cmd']);
  assert.equal(all.gitbash, 'D:\\Tools\\Git\\git-bash.exe'); // found from git's own place on PATH
  assert.equal(all.alacritty, 'C:\\Users\\x\\scoop\\shims\\alacritty.exe');
  assert.equal(T.find('nope', ENV, () => true), null);
});

test('PATH: only whole paths on a drive are looked in', () => {
  const asked = [];
  T.installed(ENV, (f) => { asked.push(f); return false; });
  assert.ok(asked.length > 10);
  assert.deepEqual(asked.filter((f) => !/^[A-Z]:\\/.test(f)), []);
});

test('an environment with names missing still finds what is always there', () => {
  assert.equal(T.find('cmd', {}, () => true), 'C:\\Windows\\System32\\cmd.exe');
  assert.equal(T.find('gitbash', { ProgramW6432: 'C:\\Program Files', ProgramFiles: 'C:\\Program Files (x86)' }, () => true), 'C:\\Program Files\\Git\\git-bash.exe');
});

test('how each one is started: a program and a list, never a command line', () => {
  assert.deepEqual(T.launch('wt', 'C:\\wt.exe', { x: 1980.4, y: -60 }), { file: 'C:\\wt.exe', args: ['-w', 'new', '--pos', '1980,-60', '-M'] });
  assert.deepEqual(T.launch('wt', 'C:\\wt.exe', null), { file: 'C:\\wt.exe', args: ['-w', 'new'] });
  assert.deepEqual(T.launch('gitbash', 'D:\\Git\\git-bash.exe', null), { file: 'D:\\Git\\git-bash.exe', args: ['--cd-to-home'] });
  assert.deepEqual(T.launch('wezterm', 'C:\\w.exe', null).args, ['start']);
  for (const id of ['cmd', 'powershell', 'pwsh']) assert.deepEqual(T.launch(id, 'C:\\p.exe', { x: 0, y: 0 }), { console: 'C:\\p.exe' });
  assert.match(T.launch('warp', 'C:\\warp.exe', null).link, /^warp:\/\//);
  for (const id of S.TERMINALS) {
    const t = T.KNOWN[id];
    assert.ok(t.wins.length && t.wins.every((w) => /^[a-z-]+\.exe$/.test(w)), id); // as processes() names them
    assert.equal(t.name.length, 2, id);
  }
});

// A pretend desktop: windows by number, front to back.
function desk({ wins = [], starts = true, opens = 9, after = 3, moves = true, onIt = false } = {}) {
  const log = [];
  let t = 0;
  let here = onIt;
  return {
    log,
    start: async () => { log.push('start'); return starts; },
    windows: async () => (starts && opens != null && log.includes('start') && t >= after ? [opens, ...wins] : [...wins]),
    there: () => here, placed: () => here,
    put: (w) => { log.push(`put ${w}`); if (moves) here = true; },
    raise: (w) => log.push(`raise ${w}`),
    wait: async () => { t++; },
  };
}

test('opening one: the new window goes to the display and comes forward', async () => {
  const io = desk({ wins: [1, 2] });
  assert.equal(await T.open(io), 'new');
  assert.deepEqual(io.log, ['start', 'put 9', 'raise 9']);
  const there = desk({ onIt: true });
  assert.equal(await T.open(there), 'new');
  assert.deepEqual(there.log, ['start', 'raise 9']); // where it should be already: left alone
});

test('whatever goes wrong, the most useful thing is still done', async () => {
  const stays = desk({ moves: false });
  assert.equal(await T.open(stays), 'elsewhere');
  assert.equal(stays.log.at(-1), 'raise 9');
  assert.ok(stays.log.filter((l) => l === 'put 9').length > 1); // asked more than once
  const tab = desk({ wins: [1, 2], opens: null }); // a tab in the window it has
  assert.equal(await T.open(tab), 'old');
  assert.equal(tab.log.at(-1), 'raise 1');
  const none = desk({ opens: null });
  assert.equal(await T.open(none), 'lost');
  const broken = desk({ wins: [4], starts: false });
  assert.equal(await T.open(broken), 'old');
  assert.deepEqual(broken.log, ['start', 'raise 4']);
  assert.equal(await T.open(desk({ starts: false })), 'failed');
});

test('one short sentence for each of those, none when it went well', () => {
  assert.equal(T.word('new', ['甲', 'A']), null);
  for (const how of ['elsewhere', 'old', 'lost', 'failed']) {
    const [zh, en] = T.word(how, ['甲', 'A']);
    assert.ok(zh.includes('甲') && en.includes('A') && zh.length < 30 && en.length < 70, how);
  }
});

test('on a display: by the middle, so a maximized window a few pixels over counts', () => {
  const area = { x: 1920, y: 0, width: 1920, height: 1040 };
  assert.ok(T.on({ left: 1912, top: -8, right: 3848, bottom: 1048 }, area));
  assert.ok(!T.on({ left: 0, top: 0, right: 1920, bottom: 1040 }, area));
  assert.ok(T.on({ left: -1500, top: 0, right: -100, bottom: 900 }, { x: -1920, y: 0, width: 1920, height: 1040 }));
});

// ---- Started from somewhere ----

test('launched from a tool, no marks are left', () => {
  const mine = { PATH: 'C:\\Windows', USERPROFILE: HOME, CLAUDE_CONFIG_DIR: 'C:\\x', DESKMATES_PORT: '1' };
  const marks = { CLAUDECODE: '1', CLAUDE_CODE_SESSION_ID: 'x', TERM_PROGRAM: 'vscode', VSCODE_GIT_IPC_HANDLE: 'x', WT_SESSION: 'x', WT_PROFILE_ID: 'x', ConEmuPID: '3', MSYSTEM: 'MINGW64', SHLVL: '2' };
  assert.deepEqual(LaunchEnv.markers({ ...mine, ...marks }), Object.keys(marks).sort());
  assert.deepEqual(LaunchEnv.markers(mine), []);
  assert.deepEqual(LaunchEnv.markers({ ...mine, WT_SESSION: 'x' }), ['WT_SESSION']); // Windows Terminal sets no TERM
  assert.deepEqual(LaunchEnv.markers({ CLAUDE_CODE_USE_BEDROCK: '1', PATH: 'x' }), []); // from the Start menu: set by you, left alone
  const env = { ...mine, ...marks };
  LaunchEnv.clean(env);
  assert.deepEqual(env, mine);
});

test('the marks go before anything else is loaded', () => {
  const src = fs.readFileSync(path.join(__dirname, '..', 'src', 'main', 'index.js'), 'utf8').split('\n');
  assert.ok(src.findIndex((l) => l.includes("require('./launch-env').clean()")) <= 1);
});

// ---- The pictures' script ----

test('the picture script fits on a command line, and PowerShell leaves its C# alone', () => {
  const src = fs.readFileSync(path.join(__dirname, '..', 'src', 'main', 'shortcut-icons.ps1'), 'utf8').replace(/\r\n/g, '\n');
  assert.ok(Buffer.from(src, 'utf16le').toString('base64').length < 32000); // Windows' limit is 32,767 with the rest
  const cs = src.split('@"\n')[1].split('\n"@')[0];
  assert.ok(cs.includes('class ShortcutIcon'));
  assert.ok(!/[$`]/.test(cs)); // either would be read as PowerShell's inside @"..."@
});

// ---- The rule for whose card gets it ----

test('the block is on the usual card, next to the tray; a first run starts with no shortcuts', () => {
  const read = (p) => fs.readFileSync(path.join(__dirname, '..', p), 'utf8');
  assert.match(read('src/renderer/isle/isle.js'), /const LAYOUT = \[.*\['tray', 'shortcuts', 'shot'\]/);
  assert.match(read('src/main/store.js'), /if \(this\.firstRun\) this\.data\.settings\.island\.shortcuts = \[\]/);
  assert.match(read('mac/Sources/Deskmates/Core/Config.swift'), /fresh\.shortcuts = \[\]/);
});
