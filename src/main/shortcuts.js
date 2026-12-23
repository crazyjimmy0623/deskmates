// The island's shortcuts block, main-process side: what each shortcut looks like, opening it, the menus,
// and opening a terminal on a display. The rules are in shared/shortcuts.js, the terminals in terminals.js.
// (Mac: Card/Shortcuts.swift, and openShortcut / openTerminal in Island/IslandController.swift.)
//   'shortcuts:get'  ()            -> what the page draws (state(), also sent on 'shortcuts' when it changes)
//   'shortcuts:check' ()           looks again: moved or deleted files, terminals put in or taken out
//   'shortcuts:open' (item)        opens an app, a file or a folder
//   'shortcuts:save' (items)       the same ones in another order, or fewer
//   'shortcuts:drop' (paths, here) -> whether they became shortcuts (else they are the tray's); here: let go
//                                  on the block itself, where anything becomes one
//   'shortcuts:plus' ()            the ＋ menu
//   'shortcuts:menu' (item)        a shortcut's right-click menu
//   'isle:terminal' (display, id)  a new window of that terminal there (no display: the island's; no id:
//                                  the first one installed)
// Paths come only from what you drop, pick or wrote in the settings; one is opened only if it is in the
// saved list, through the shell itself (openPath), never as a command line.
const { app, BrowserWindow, Menu, dialog, nativeImage, screen, shell } = require('electron');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFile } = require('child_process');
const S = require('../shared/shortcuts');
const terminals = require('./terminals');

const LOOK_EVERY = 3000; // the page asks each time it is shown: not more often than this

function setup(ctx) {
  const { handle, broadcast, store, L } = ctx;
  const note = ctx.note || (() => {});
  const WINDOWS = process.platform === 'win32';
  const HOME = os.homedir();
  // Recording the showreel (--showreel): nothing of this computer's is shown.
  const SHOWREEL = process.argv.includes('--showreel');
  const say = (words) => broadcast('fx', { type: 'toast', text: L(...words) });
  const saved = () => S.listOf(store.settings?.island);
  const save = (list) => store.updateSettings({ island: { ...store.settings.island, shortcuts: list } });
  const add = (paths) => {
    const now = saved(), next = S.adding(paths, now, HOME);
    if (next.length !== now.length) save(next);
  };

  // ---- What each one looks like -------------------------------------------------------------

  const looks = new Map(); // item -> { name, app, missing, icon }
  const sharp = new Map(); // item or 'terminal:<id>' -> { icon, name }, from the shell (shortcut-icons.ps1)
  let here = {}, hereAt = 0; // the terminals installed: id -> program, and when they were looked for
  let sent = '';

  const state = () => (SHOWREEL ? { looks: {}, terminals: [], displays: 1, hidden: true } : {
    looks: Object.fromEntries(looks),
    terminals: Object.keys(here).map((id) => ({ id, name: L(...terminals.KNOWN[id].name), icon: iconOf(id) })),
    displays: screen.getAllDisplays().length,
  });
  const plain = new Map(); // terminal -> its icon at 32 px, until the sharp one is there
  const iconOf = (id) => sharp.get(`terminal:${id}`)?.icon || plain.get(id) || null;
  const send = () => {
    const s = state(), key = JSON.stringify(s);
    if (key === sent) return;
    sent = key;
    broadcast('shortcuts', s);
  };

  // Gone only when Windows says so: a file we may not look at (a Store app's) is there all the same.
  const gone = (p) => fs.promises.access(p).then(() => false, (e) => e.code === 'ENOENT' || e.code === 'ENOTDIR');
  // %SystemRoot%\... as shortcuts write it.
  const expand = (p) => String(p || '').replace(/%([^%]+)%/g, (all, name) => process.env[name] ?? all);
  // What a .lnk points at, or null when it can't be read.
  const linkOf = (p) => {
    if (S.ext(p) !== 'lnk' || !shell.readShortcutLink) return null;
    try {
      const l = shell.readShortcutLink(p);
      return { target: expand(l.target), icon: expand(l.icon), index: l.iconIndex || 0 };
    } catch { return null; }
  };
  const small = (p) => app.getFileIcon(p, { size: 'large' }).then((i) => (i.isEmpty() ? null : i.toDataURL()), () => null);

  async function look(item) {
    const p = S.pathOf(item, HOME);
    if (await gone(p)) {
      sharp.delete(item); // back again later, it may be another version with another icon
      return { name: looks.get(item)?.name || S.nameOf(item), app: looks.get(item)?.app ?? S.ext(p) === 'exe', missing: true, icon: looks.get(item)?.icon || null };
    }
    const link = linkOf(p);
    const target = link?.target;
    // Only a file on a drive of this computer is looked for: a share that is away takes many seconds.
    const missing = !!target && /^[a-z]:\\/i.test(target) && await gone(target);
    const s = sharp.get(item);
    return {
      name: (S.ext(p) === 'exe' && s?.name) || S.nameOf(item), app: S.isApp(p, link), missing,
      // (Of what it points at: Windows puts the arrow on the shortcut's own.)
      icon: s?.icon || looks.get(item)?.icon || await small(target && !missing ? target : p),
      link,
    };
  }

  // One after the other, the ones on a network share last: one that is away holds up only those.
  let looking = null, again = false, lookedAt = 0;
  function refresh() {
    if (SHOWREEL) return;
    if (looking) { again = true; return; }
    lookedAt = Date.now();
    looking = (async () => {
      if (WINDOWS && Date.now() - hereAt > 60000) { here = terminals.installed(); hereAt = Date.now(); } // (a few hundred files looked for)
      const list = saved().filter((i) => !S.isTerminal(i));
      for (const i of [...looks.keys()]) if (!list.includes(i)) looks.delete(i);
      send();
      for (const id of Object.keys(here)) if (!iconOf(id)) plain.set(id, await small(here[id]));
      const want = [];
      for (const i of list.sort((a, b) => a.startsWith('\\\\') - b.startsWith('\\\\'))) {
        const { link, ...l } = await look(i);
        looks.set(i, l);
        if (!sharp.has(i) && !l.missing) want.push({ item: i, link });
        if (i.startsWith('\\\\')) send();
      }
      send();
      await sharpen(want);
    })().catch((e) => note(`shortcuts: ${e?.stack || e}`)).finally(() => {
      looking = null;
      if (again) { again = false; refresh(); }
    });
  }

  // The icons again, large (a program's own from Electron is 32 px, and these are drawn at up to 68).
  async function sharpen(want) {
    if (!WINDOWS) return;
    const todo = Object.keys(here).filter((id) => !sharp.has(`terminal:${id}`))
      .map((id) => ({ key: `terminal:${id}`, icon: null, from: [...(terminals.KNOWN[id].icons || []), here[id]], app: null }));
    for (const { item, link } of want) {
      const p = S.pathOf(item, HOME);
      todo.push({ key: item, icon: link?.icon ? { file: link.icon, index: link.index } : null, from: [...(link?.target ? [link.target] : []), p], app: S.ext(p) === 'exe' ? p : null });
    }
    while (todo.length) {
      const now = todo.splice(0, 20); // (Windows holds one variable to 32,767 characters)
      const got = await icons(now);
      // (Also the ones without: not asked again every time the card opens.)
      for (const t of now) sharp.set(t.key, got.get(t.key) || {});
      for (const t of now) {
        const l = looks.get(t.key), s = sharp.get(t.key);
        if (l) looks.set(t.key, { ...l, icon: s.icon || l.icon, name: (t.app && s.name) || l.name });
      }
      send();
    }
  }
  function icons(todo) {
    // (In the environment, not the command line: paths in any language, and nothing to quote.)
    const script = Buffer.from(fs.readFileSync(path.join(__dirname, 'shortcut-icons.ps1'), 'utf8'), 'utf16le').toString('base64');
    return new Promise((resolve) => {
      execFile('powershell.exe', ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', script], {
        windowsHide: true, timeout: 30000, maxBuffer: 32 << 20, encoding: 'utf8', env: { ...process.env, DESKMATES_ICONS: JSON.stringify(todo) },
      }, (err, out) => {
        const got = new Map();
        for (const line of String(out || '').split(/\r?\n/)) {
          try {
            const r = JSON.parse(line);
            got.set(r.key, { icon: typeof r.png === 'string' ? `data:image/png;base64,${r.png}` : null, name: String(r.name || '').slice(0, 80) });
          } catch { /* not one of ours */ }
        }
        if (err && !got.size) note(`shortcut icons: ${err.code || err.signal || 'failed'}`);
        resolve(got);
      });
    });
  }

  // ---- Opening ------------------------------------------------------------------------------

  async function openItem(item) {
    const p = S.pathOf(item, HOME), l = looks.get(item);
    const name = l?.name || S.nameOf(item);
    // What a .lnk points at counts too: better our sentence than Windows' search for something like it.
    const target = linkOf(p)?.target;
    if (await gone(p) || (target && /^[a-z]:\\/i.test(target) && await gone(target))) {
      refresh();
      say([`找不到「${name}」了，滑過去按 ✕ 可以拿掉`, `“${name}” is gone. Hover it and press ✕ to remove it`]);
      return;
    }
    // The .lnk itself, so what it says about arguments, folder and "run as" holds.
    if (await shell.openPath(p)) say([`打不開「${name}」`, `Couldn't open “${name}”`]);
  }

  let line = Promise.resolve(); // one terminal at a time: each looks for the window that is new
  function openTerminal(displayId, id) {
    if (!WINDOWS) return;
    if (!Object.keys(here).length) here = terminals.installed(); // clicked before the first look round
    const use = S.which(id ? `${S.TERMINAL}:${id}` : S.TERMINAL, Object.keys(here));
    if (!use) { say(['找不到這個終端機', "That terminal isn't installed"]); refresh(); return; }
    // The island's own, also when the one asked for is gone by now.
    const d = screen.getAllDisplays().find((x) => x.id === displayId) || ctx.windows.isleDisplay();
    const area = screen.dipToScreenRect(null, d.workArea);
    line = line.then(async () => {
      const go = (t) => terminals.openOn(t, here[t], area, (url) => shell.openExternal(url));
      const how = await go(use);
      if (how !== 'failed' || use === 'cmd' || !here.cmd) return terminals.word(how, terminals.KNOWN[use].name);
      // Broken, or switched off in Windows' settings: the one that is always there.
      const [zh, en] = terminals.word(how, terminals.KNOWN[use].name);
      const [cmdZh, cmdEn] = terminals.KNOWN.cmd.name;
      return (await go('cmd')) === 'failed' ? [zh, en] : [`${zh}，先開了${cmdZh}`, `${en}, so here's ${cmdEn}`];
    }).then((words) => { if (words) say(words); }, (e) => note(`terminal: ${e?.stack || e}`));
  }

  // ---- The menus ------------------------------------------------------------------------------

  const picture = (url) => {
    const i = url ? nativeImage.createFromDataURL(url) : null;
    return i && !i.isEmpty() ? i.resize({ width: 16, height: 16, quality: 'best' }) : undefined;
  };
  // Windows' own window picks files or folders, not both, so the menu has one of each.
  async function pick(folder) {
    const r = await dialog.showOpenDialog({
      title: folder ? L('選要放到島上的資料夾', 'Pick folders to keep on the island') : L('選要放到島上的 App 或檔案', 'Pick apps or files to keep on the island'),
      buttonLabel: L('加入', 'Add'),
      // Where the Start menu keeps every app's shortcut: the nearest thing to the Mac's Applications.
      defaultPath: folder ? HOME : path.join(process.env.ProgramData || 'C:\\ProgramData', 'Microsoft', 'Windows', 'Start Menu', 'Programs'),
      properties: [folder ? 'openDirectory' : 'openFile', 'multiSelections'],
    });
    if (!r.canceled) add(r.filePaths);
  }
  function plus(e) {
    const have = saved().map((i) => S.which(i, Object.keys(here)));
    const more = state().terminals.filter((t) => !have.includes(t.id));
    Menu.buildFromTemplate([
      { label: L('App 或檔案…', 'App or file…'), click: () => pick(false) },
      { label: L('資料夾…', 'Folder…'), click: () => pick(true) },
      ...(more.length ? [{ type: 'separator' }, { label: L('終端機：開新視窗，放到最大', 'Terminal: a new window, maximized'), enabled: false }] : []),
      ...more.map((t) => ({ label: t.name, icon: picture(t.icon), click: () => save([...saved(), `${S.TERMINAL}:${t.id}`]) })),
    ]).popup({ window: BrowserWindow.fromWebContents(e.sender) || undefined });
  }
  // A terminal opens on the island's display; the menu has them all, left to right.
  function places(item) {
    const all = S.displays(screen.getAllDisplays().map((d) => ({ id: d.id, internal: d.internal, name: d.label, x: d.bounds.x, y: d.bounds.y })));
    const id = S.which(item, Object.keys(here));
    if (all.length < 2 || !id) return [];
    return [...all.map((d) => ({
      label: d.internal ? L('開在內建螢幕', 'Open on the built-in display')
        : L(`開在${d.n ? `螢幕 ${d.n}` : '外接螢幕'}${d.name ? `（${d.name}）` : ''}`, `Open on ${d.n ? `display ${d.n}` : 'the external display'}${d.name ? ` (${d.name})` : ''}`),
      click: () => openTerminal(d.id, id),
    })), { type: 'separator' }];
  }
  function menu(item, e) {
    Menu.buildFromTemplate([
      ...(S.isTerminal(item) ? places(item) : [{ label: L('在檔案總管中顯示', 'Show in Explorer'), click: () => shell.showItemInFolder(S.pathOf(item, HOME)) }]),
      { label: L('從捷徑拿掉', 'Remove from shortcuts'), click: () => save(saved().filter((i) => i !== item)) },
    ]).popup({ window: BrowserWindow.fromWebContents(e.sender) || undefined });
  }

  // ---- What the page asks for (handle() gives the event last) -----------------------------------

  const mine = (item) => typeof item === 'string' && saved().includes(item);
  handle('shortcuts:get', () => state());
  handle('shortcuts:check', () => { if (Date.now() - lookedAt > LOOK_EVERY) refresh(); });
  handle('shortcuts:open', (item) => { if (mine(item) && !S.isTerminal(item)) openItem(item).catch((e) => note(`shortcut: ${e?.stack || e}`)); });
  handle('shortcuts:save', (items) => {
    if (!Array.isArray(items)) return;
    const now = saved(), next = S.allowed(items, now);
    if (JSON.stringify(next) !== JSON.stringify(now)) save(next);
  });
  handle('shortcuts:drop', (paths, onBlock) => {
    const list = (Array.isArray(paths) ? paths : []).filter((p) => typeof p === 'string' && S.isPath(p)).slice(0, 100);
    if (!list.length || (onBlock !== true && !list.every((p) => S.isApp(p, linkOf(p))))) return false;
    add(list);
    return true;
  });
  handle('shortcuts:plus', (e) => plus(e));
  handle('shortcuts:menu', (item, e) => { if (mine(item)) menu(item, e); });
  handle('isle:terminal', (displayId, id) => openTerminal(displayId, typeof id === 'string' && S.TERMINALS.includes(id) ? id : null));

  // ---- Keeping up -------------------------------------------------------------------------------

  let was = JSON.stringify([saved(), L('zh', 'en')]);
  const onSettings = () => {
    const now = JSON.stringify([saved(), L('zh', 'en')]);
    if (now === was) return;
    was = now;
    refresh();
  };
  store.on?.('settings', onSettings);
  const events = ['display-added', 'display-removed', 'display-metrics-changed'];
  for (const n of events) screen.on(n, send);
  // A little after starting, with everything else done: the pictures are there before the card first opens.
  const first = setTimeout(refresh, 2500);

  return {
    stop() {
      clearTimeout(first);
      store.off?.('settings', onSettings);
      for (const n of events) screen.off(n, send);
    },
  };
}

module.exports = { setup };
