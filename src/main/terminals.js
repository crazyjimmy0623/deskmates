// The terminals the island can open, and opening one: a new window on the display asked for, filling it.
// (Mac: Readers/WindowFocus.swift, TerminalApp and NewTerminal.)
//
// The Mac first adds a desktop there; Windows has no supported way for one app to add a virtual desktop or
// to put another app's window on one, so the window opens on the desktop you are on.
//
// Where the window goes: Windows Terminal is told on its command line. The others have no such option, so
// (and to be sure of Windows Terminal too) their new window is looked for, moved to that display and
// maximized with the same documented calls session-window.js brings windows forward with.
//
// Nothing here goes through a shell: every program gets its arguments as a list.
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawn } = require('child_process');
const { TERMINALS, among } = require('../shared/shortcuts');

const W = path.win32;
const CONSOLE = ['conhost.exe', 'openconsole.exe', 'windowsterminal.exe']; // who draws a console program's window

// name: [zh, en]. files: where its installer puts it. path: looked for on PATH too (scoop, a portable
// copy). args: for a new window. console: no window of its own, Windows gives it one. link: opened by its
// own address. wins: the programs its new window may belong to. icons: tried before the program's own.
const KNOWN = {
  wt: {
    name: ['Windows 終端機', 'Windows Terminal'],
    files: (e) => [W.join(e.LOCALAPPDATA, 'Microsoft', 'WindowsApps', 'wt.exe')],
    path: 'wt.exe',
    // Its own window whatever "new instance behavior" says; any point on a display picks that display,
    // -M fills it.
    args: (at) => ['-w', 'new', ...(at ? ['--pos', `${Math.round(at.x)},${Math.round(at.y)}`, '-M'] : [])],
    wins: ['windowsterminal.exe'],
    // (The .exe on PATH is only a stand-in for the Store app, with no picture in it.)
    icons: ['shell:AppsFolder\\Microsoft.WindowsTerminal_8wekyb3d8bbwe!App', 'shell:AppsFolder\\Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe!App'],
  },
  wezterm: {
    name: ['WezTerm', 'WezTerm'],
    files: (e) => [W.join(e.ProgramFiles, 'WezTerm', 'wezterm-gui.exe')],
    path: 'wezterm-gui.exe',
    args: () => ['start'], // (one already running opens the window itself)
    wins: ['wezterm-gui.exe'],
  },
  alacritty: {
    name: ['Alacritty', 'Alacritty'],
    files: (e) => [W.join(e.ProgramFiles, 'Alacritty', 'alacritty.exe')],
    path: 'alacritty.exe',
    args: () => [],
    wins: ['alacritty.exe'],
  },
  warp: {
    name: ['Warp', 'Warp'],
    files: (e) => [W.join(e.LOCALAPPDATA, 'Programs', 'Warp', 'warp.exe'), W.join(e.ProgramFiles, 'Warp', 'warp.exe')],
    link: 'warp://action/new_window',
    wins: ['warp.exe'],
  },
  gitbash: {
    name: ['Git Bash', 'Git Bash'],
    files: (e) => [W.join(e.ProgramFiles, 'Git', 'git-bash.exe'), W.join(e.LOCALAPPDATA, 'Programs', 'Git', 'git-bash.exe')],
    // Only git itself is on PATH, from <Git>\cmd.
    path: '..\\git-bash.exe',
    args: () => ['--cd-to-home'],
    wins: ['mintty.exe', ...CONSOLE],
  },
  pwsh: {
    name: ['PowerShell', 'PowerShell'], // 7 and later; the one that comes with Windows is the next
    files: (e) => [W.join(e.ProgramFiles, 'PowerShell', '7', 'pwsh.exe')],
    path: 'pwsh.exe',
    console: true,
    wins: ['pwsh.exe', ...CONSOLE],
  },
  powershell: {
    name: ['Windows PowerShell', 'Windows PowerShell'],
    files: (e) => [W.join(e.SystemRoot, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe')],
    console: true,
    wins: ['powershell.exe', ...CONSOLE],
  },
  cmd: {
    name: ['命令提示字元', 'Command Prompt'],
    files: (e) => [W.join(e.SystemRoot, 'System32', 'cmd.exe')],
    console: true,
    wins: ['cmd.exe', ...CONSOLE],
  },
};

// ---- Which ones are here ------------------------------------------------------------------------

// The environment with the names as written above (Windows doesn't tell upper from lower case), and what
// they always are when one is missing.
function places(env) {
  const get = (name) => env[Object.keys(env).find((k) => k.toLowerCase() === name.toLowerCase())];
  const home = get('USERPROFILE') || os.homedir();
  return {
    LOCALAPPDATA: get('LOCALAPPDATA') || W.join(home, 'AppData', 'Local'),
    ProgramFiles: get('ProgramW6432') || get('ProgramFiles') || 'C:\\Program Files',
    SystemRoot: get('SystemRoot') || 'C:\\Windows',
    PATH: get('PATH') || '',
  };
}
// lstat: what is in WindowsApps are links that can be started but not followed, and stat says they
// aren't there.
const there = (file) => { try { fs.lstatSync(file); return true; } catch { return false; } };

// Its program on this computer, or null.
function find(id, env = process.env, has = there) {
  const t = KNOWN[id];
  if (!t) return null;
  const e = places(env);
  const tries = t.files(e);
  // Only whole paths on a drive: a share that is away would hold us up, a relative one could be anything.
  if (t.path) for (const dir of e.PATH.split(';')) if (/^[a-z]:[\\/]/i.test(dir)) tries.push(W.join(dir, t.path));
  return tries.find((f) => has(f)) || null;
}
// { id: program }, in the order plain 'terminal' tries them.
function installed(env = process.env, has = there) {
  const out = {};
  for (const id of TERMINALS) {
    const file = find(id, env, has);
    if (file) out[id] = file;
  }
  return out;
}

// ---- Opening one --------------------------------------------------------------------------------

// What to do for a new window of it. at: a point on the display, in the screen's own pixels.
function launch(id, file, at) {
  const t = KNOWN[id];
  if (t.link) return { link: t.link };
  if (t.console) return { console: file };
  return { file, args: t.args(at) };
}

const wait = (ms) => new Promise((r) => setTimeout(r, ms));

// The steps, whichever terminal. io: { start() -> whether it started, windows() -> its windows now, front
// to back, there(win): on that display, placed(win): and filling it, put(win), raise(win), wait(ms) }. Whatever can't be done, the most useful thing
// still is. Returns how it went:
//   'new'       a new window, where it was asked for
//   'elsewhere' a new window that would not be moved
//   'old'       no new window: the one it has, brought forward
//   'lost'      started, and no window seen
//   'failed'    it didn't start, and none is open
async function open(io) {
  const before = await io.windows();
  if (!(await io.start())) {
    if (!before.length) return 'failed';
    io.raise(before[0]);
    return 'old';
  }
  let win;
  for (let i = 0; i < 80 && win === undefined; i++) {
    await io.wait(100);
    win = (await io.windows()).find((w) => !before.includes(w));
  }
  if (win === undefined) {
    const [old] = await io.windows();
    if (old === undefined) return 'lost';
    io.raise(old);
    return 'old';
  }
  // It may still be starting: asked again now and then until it is there.
  for (let i = 0; i < 16 && !io.placed(win); i++) {
    if (i % 5 === 0) io.put(win);
    await io.wait(120);
  }
  io.raise(win);
  return io.there(win) ? 'new' : 'elsewhere';
}

// ---- Windows' side ------------------------------------------------------------------------------

let calls;
function native() {
  if (calls !== undefined) return calls;
  calls = null;
  const a = require('./session-window').native();
  if (!a) return calls;
  try {
    const u32 = a.koffi.load('user32.dll');
    const s32 = a.koffi.load('shell32.dll');
    calls = {
      zoomed: u32.func('bool __stdcall IsZoomed(uintptr_t hwnd)'),
      rect: u32.func('bool __stdcall GetWindowRect(uintptr_t hwnd, _Out_ uint8_t *rect)'),
      // (The ones that don't wait: a terminal still starting would hold up the whole app.)
      show: u32.func('bool __stdcall ShowWindowAsync(uintptr_t hwnd, int cmd)'),
      move: u32.func('bool __stdcall SetWindowPos(uintptr_t hwnd, uintptr_t after, int x, int y, int cx, int cy, uint32 flags)'),
      execute: s32.func('intptr_t __stdcall ShellExecuteW(uintptr_t hwnd, str16 op, str16 file, str16 params, str16 dir, int show)'),
    };
  } catch {
    calls = null;
  }
  return calls;
}

// Is a window with this rectangle on the area (its middle, so one a few pixels over the edge counts)?
const on = (r, area) => {
  const x = (r.left + r.right) / 2, y = (r.top + r.bottom) / 2;
  return x >= area.x && x < area.x + area.width && y >= area.y && y < area.y + area.height;
};

function run(file, args) {
  return new Promise((resolve) => {
    try {
      const p = spawn(file, args, { detached: true, stdio: 'ignore', windowsHide: false, cwd: os.homedir() });
      p.once('spawn', () => resolve(true));
      p.once('error', () => resolve(false));
      p.unref();
    } catch { resolve(false); }
  });
}
// A console program: opened the way Explorer opens it, so Windows gives it its window (in the terminal
// chosen as the default one) and it reads its own profile; from the home folder, as its Start menu entry.
function runConsole(file) {
  const n = native();
  if (n) {
    try { if (Number(n.execute(0, 'open', file, null, os.homedir(), 3 /* SW_SHOWMAXIMIZED */)) > 32) return Promise.resolve(true); } catch { /* the other way */ }
  }
  return run(W.join(places(process.env).SystemRoot, 'System32', 'cmd.exe'), ['/d', '/c', 'start', W.basename(file)]);
}

// area: that display's, without the taskbar, in the screen's own pixels (null: wherever it opens).
// openLink: Electron's shell.openExternal.
function windowsIo(id, file, area, openLink) {
  const s = require('./session-window');
  const n = native();
  const wins = new Set(KNOWN[id].wins);
  const how = launch(id, file, area && { x: area.x + Math.min(60, area.width / 2), y: area.y + Math.min(60, area.height / 2) });
  const exe = new Map(); // pid -> its program's name, asked once
  const there = (h) => {
    const b = Buffer.alloc(16);
    return !n || !area || (n.rect(h, b) && on({ left: b.readInt32LE(0), top: b.readInt32LE(4), right: b.readInt32LE(8), bottom: b.readInt32LE(12) }, area));
  };
  return {
    wait,
    start: () => (how.link ? openLink(how.link).then(() => true, () => false) : how.console ? runConsole(how.console) : run(how.file, how.args)),
    async windows() {
      const a = s.native();
      const list = s.windows().filter(([h, pid]) => pid !== process.pid && a.visible(h) && !a.owner(h, 4 /* GW_OWNER */));
      if (list.some(([, pid]) => !exe.has(pid))) {
        const all = await s.processesAsync().catch(() => s.processes());
        for (const [, pid] of list) if (!exe.has(pid)) exe.set(pid, all.get(pid)?.exe || '');
      }
      return list.filter(([, pid]) => wins.has(exe.get(pid))).map(([h]) => h);
    },
    there,
    placed: (h) => !n || !area || (n.zoomed(h) && there(h)),
    put(h) {
      // A maximized window stays on its display: back to a plain one, over there, and maximized again.
      if (n.zoomed(h)) n.show(h, 9 /* SW_RESTORE */);
      const dx = Math.round(area.width / 8), dy = Math.round(area.height / 8);
      n.move(h, 0, area.x + dx, area.y + dy, area.width - 2 * dx, area.height - 2 * dy, 0x4014 /* SWP_ASYNCWINDOWPOS | NOACTIVATE | NOZORDER */);
      n.show(h, 3 /* SW_MAXIMIZE */);
    },
    raise: (h) => { try { s.raise(h); } catch { /* it is there all the same */ } },
  };
}

// A new window of terminal `id` on the display with this area. As open(): how it went.
async function openOn(id, file, area, openLink) {
  const io = windowsIo(id, file, area, openLink);
  // Without the calls to look for windows (koffi missing, or refused): just opened.
  const sees = !!require('./session-window').native() && await io.windows().then(() => true, () => false);
  if (!sees) return (await io.start()) ? 'new' : 'failed';
  return open(io);
}

// What the island says about it, [zh, en]; null when there is nothing to say.
function word(how, name) {
  const zh = among(name[0]), en = name[1];
  const said = {
    elsewhere: [`${zh}開好了，但搬不到那個螢幕`, `${en} is open, but it couldn't be moved to that display`],
    old: [`${zh}沒有開新視窗，先切到它現在的視窗`, `${en} didn't open a new window, so here's the one it has`],
    lost: [`沒抓到${zh}的新視窗`, `The new ${en} window didn't show up`],
    failed: [`打不開${zh}`, `Couldn't open ${en}`],
  }[how];
  return said ? said.map((s) => s.trim()) : null;
}

module.exports = { KNOWN, find, installed, launch, open, openOn, on, word };
