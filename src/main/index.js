const { app, BrowserWindow, Menu, Tray, clipboard, dialog, globalShortcut, ipcMain, powerMonitor, screen, session, shell } = require('electron');
require('./launch-env').clean(); // first: everything we open gets this environment
const fs = require('fs');
const path = require('path');

app.setName('Deskmates');
if (process.platform === 'win32') app.setAppUserModelId('com.crazyjimmy0623.deskmates');
if (!app.requestSingleInstanceLock()) app.exit(0);
// Windows: Chromium stops drawing a window it thinks is covered or off the screen, and takes a few
// frames to start again. The drop's window waits off the screen to be pulled off the bar (windows.js
// warmOrb): it has to be drawn the moment it comes on. (The wallpaper pauses itself when covered.)
if (process.platform === 'win32') app.commandLine.appendSwitch('disable-features', 'CalculateNativeWinOcclusion');

const { Store } = require('./store');
const { Sync } = require('./sync');
const { Actors } = require('./actors');
const { Progress } = require('./progress');
const { Fx } = require('./fx');
const { Focus } = require('./focus');
const { ActivityMonitor } = require('./activity');
const { Windows, note } = require('./windows');

// A mistake somewhere in the main process is written down, not allowed to take the whole app out.
process.on('uncaughtException', (err) => note(`main error: ${err?.stack || err}`));
process.on('unhandledRejection', (err) => note(`main promise: ${err?.stack || err}`));

const { cleanRecipe, characterEdits } = require('./character-edits');

// Only a real local folder: the path comes from whoever posted the event, and opening a file runs it.
function isFolder(p) {
  if (typeof p !== 'string' || /^[\\/]{2}/.test(p)) return false;
  try { return fs.statSync(p).isDirectory(); } catch { return false; }
}

function loginItemOptions() {
  // In dev the app runs as electron.exe + project path, so both must be registered.
  return app.isPackaged ? {} : { path: process.execPath, args: [app.getAppPath()] };
}
const { startServer } = require('./server');
const { summarize } = require('./summarize');
const { runDemo } = require('./demo');
const { loadCustomAssets } = require('./assets');
const hooks = require('./hooks-install');
const agentHooks = require('./agent-hooks');

const PORT = Number(process.env.DESKMATES_PORT) || 47321;

let ctx = null;

// Whether this computer has a battery at all. Without one (a desktop PC) Chromium still reports a
// full battery on charge, so on Windows ask the system once; elsewhere the page's own reading stands.
let hasBattery = null;
let peripherals = [];

// 'ctrl+alt+space' (how the island writes it, like the macOS config) -> 'Control+Alt+Space'.
const accelerator = (s) => String(s).split('+').map((k) => ({ ctrl: 'Control', alt: 'Alt', option: 'Alt', shift: 'Shift', cmd: 'Super', win: 'Super', space: 'Space' }[k.toLowerCase()] || (k.length === 1 ? k.toUpperCase() : k[0].toUpperCase() + k.slice(1)))).join('+');

// 跟系統: Chinese when any of the system's languages, or its region, is Chinese (an English Windows set
// to Taiwan still gets Chinese), else English.
// Read once: Windows only changes its display language across a sign-out.
let sysLang = null;
const systemLang = () => (sysLang ||= [...app.getPreferredSystemLanguages(), app.getSystemLocale()].some((l) => /^zh/i.test(l)) ? 'zh' : 'en');
function checkBattery(done) {
  if (process.platform !== 'win32') return;
  const cmd = '(Get-CimInstance Win32_Battery | Measure-Object).Count';
  require('child_process').execFile('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', cmd], { windowsHide: true, timeout: 15000 }, (err, out) => {
    if (err) return;
    hasBattery = Number(String(out).trim()) > 0;
    done(hasBattery);
  });
}

function boot() {
  if (process.platform === 'darwin') app.dock?.setIcon(require('./icon').buildIcon(256));
  // Only from the source tree: an installed copy never has a way to unlimited coins.
  const testMode = !app.isPackaged && process.argv.includes('--test-mode');
  const store = new Store({ test: testMode });
  // Whether what the characters say, and the toasts, are in Chinese: the settings' language, or the
  // system's. Asked each time a line is said, so a change of language is heard at once.
  const zh = () => { const l = store.settings.language; return (!l || l === 'system' ? systemLang() : l) === 'zh'; };
  const L = (zhText, en) => (zh() ? zhText : en);
  const actors = new Actors(store, zh);
  const progress = new Progress(store, zh);
  const fx = new Fx(store, actors, progress, zh);
  const focus = new Focus(store, actors, progress, zh);
  const activity = new ActivityMonitor();
  const windows = new Windows(store);
  const sync = new Sync(store, { note });
  sync.joined = (level) => progress.joined(level);
  // The room page saves a moment after a change: what it still holds goes in first. A page that doesn't answer is not waited for.
  sync.beforeTake = () => Promise.race([windows.askRoom('window.RoomApp?.sendRoom()'), new Promise((done) => setTimeout(done, 1000))]);
  const assets = loadCustomAssets();
  actors.customSkins = new Set(assets.characters.map((c) => c.id));

  const debug = !!process.env.DESKMATES_DEBUG;
  // `demo`: the settings' show-and-tell. Its sessions act out the same, but earn nothing.
  // Which process a session runs in (Windows), from the first hooks that reach us: a click on its row
  // on the card brings its window forward (session-window.js).
  const sessionWindow = require('./session-window');
  const notePid = (id, meta) => {
    if (process.platform !== 'win32' || !meta?.port) return;
    const a = actors.map.get(id);
    if (!a || a.pid || (a.pidTries || 0) >= 3) return;
    a.pidTries = (a.pidTries || 0) + 1;
    a.pid = sessionWindow.sessionPid(meta.port, meta.serverPort) || 0;
  };
  // Recording the showreel: only its own made-up sessions; the AI tools really at work on this computer
  // say nothing in the video.
  const REEL = process.argv.includes('--showreel');
  // An AI done after a long turn, or waiting for you: the island's card opens and says it, whichever form
  // the island has (isle.js say). With the mates off too: it is about the work, not their game.
  const { SessionNotices } = require('./session-notice');
  const notices = new SessionNotices({ L, say: (text) => windows.broadcast('fx', { type: 'announce', text, loud: true }) });
  const dispatchClaude = (payload, { demo = false, meta = null } = {}) => {
    if (REEL && !demo) return;
    const ev = summarize(payload);
    if (debug) console.log('[deskmates] hook', ev?.event, ev?.project, ev?.tool || '');
    if (!ev) return;
    if (!demo && store.settings.sources.claude) notices.hook(`claude:${ev.session}`, ev, { claude: true, transcript: payload.transcript_path });
    actors.claude(demo ? { ...ev, demo: true } : ev);
    if (!demo) notePid(`claude:${ev.session}`, meta);
  };
  // Codex and Antigravity hooks (agent-hooks.js): POST /agent/<agent>/<Event> with the hook's own JSON.
  // Their payloads are shaped like Claude Code's, so they go through the same summary.
  const AGENT_NAMES = { codex: 'Codex', agy: 'Antigravity' };
  const dispatchAgent = (agent, event, p, meta, demo = false) => {
    if (!p || typeof p !== 'object' || (REEL && !demo)) return;
    if (agent === 'agy' && event === 'Stop' && !p.fullyIdle) return; // a step ended, not the whole turn
    const roots = Array.isArray(p.workspacePaths) ? p.workspacePaths : [];
    const name = { PreInvocation: 'UserPromptSubmit' }[event] || event; // agy: a turn starts
    const ev = summarize({
      ...p,
      hook_event_name: name,
      session_id: p.session_id || p.conversationId,
      cwd: typeof p.cwd === 'string' ? p.cwd : roots[0],
    });
    if (!ev) return;
    if (!ev.cwd) ev.project = AGENT_NAMES[agent];
    if (debug) console.log('[deskmates] hook', agent, ev.event, ev.project, ev.tool || '');
    const failed = agent === 'agy' && (!!p.error || p.terminationReason === 'error' || p.terminationReason === 'max_steps_exceeded');
    if (!demo) notices.hook(`${agent}:${ev.session}`, ev, { failed });
    actors.claude(demo ? { ...ev, demo: true } : ev, agent);
    notePid(`${agent}:${ev.session}`, meta);
  };
  const agentRoutes = Object.fromEntries(Object.entries(agentHooks.AGENTS).flatMap(([agent, { events }]) =>
    events.map((event) => [`/agent/${agent}/${event}`, (p, meta) => dispatchAgent(agent, event, p, meta)])));
  ctx = {
    store, actors, progress, fx, focus, activity, windows, sync,
    runDemo: () => runDemo((p) => dispatchClaude(p, { demo: true })),
  };

  // ---- Model → windows ------------------------------------------------------
  // Each with where it is (carry.js: on the island, in the room, or in the air between them).
  const sendActors = (list) => windows.broadcast('actors', carry.annotate(windows.showreelFilter ? windows.showreelFilter(list) : list));
  const carry = require('./carry').setup({ ipcMain, handle: (c, fn) => ipcMain.handle(c, (_e, ...args) => fn(...args)), store, actors, windows, sendActors });
  actors.on('change', sendActors);
  // Coins, XP and stats for real work only; a demo session just plays it out.
  const real = (fn) => (a, ...rest) => { if (!a?.demo) fn(a, ...rest); };
  actors.on('tool', real((a, ev) => progress.onTool(a, ev)));
  actors.on('turn', real((a) => progress.onTurn(a)));
  actors.on('failure', real(() => progress.onFailure()));
  actors.on('permission', real(() => progress.onPermission()));
  actors.on('helpers', real((a) => progress.onHelpers(a)));
  actors.on('active-minute', (station) => progress.onActiveMinute(station, !!focus.state));
  actors.on('talk', (from, to) => windows.broadcast('fx', { type: 'talk', actorId: from.id, targetId: to.id, duration: 6000 }));
  progress.on('coins', (d) => windows.broadcast('fx', { type: 'coins', ...d }));
  // Level ups, achievements, check-ins: the mates' game, so not said while the mates are off.
  progress.on('toast', (t) => { if (store.settings.island?.mates !== false) windows.broadcast('fx', { type: 'toast', ...t }); });
  fx.on('fx', (f) => windows.broadcast('fx', f));
  focus.on('announce', (a) => windows.broadcast('fx', { type: 'announce', ...a }));
  const sendPower = () => windows.broadcast('power', { hasBattery, peripherals });
  checkBattery(sendPower);
  if (process.platform === 'win32') {
    const fsPath = path.join(process.env.LOCALAPPDATA || app.getPath('appData'), 'Unity', 'Editor', 'Editor.log');
    // Unity: whether it is compiling / in Play (the card's top-right chip, 編譯中… beside your mate) from the
    // com.unity.pipeline package's server when there is one, else compiling from Editor.log; how a compile
    // went, and builds, from the log. With the mates off too, as on the Mac.
    const unityNews = new (require('./unity-news').UnityNews)({ L,
      bubble: (said) => windows.broadcast('isle', { unitySaid: said }),
      card: (text) => windows.broadcast('fx', { type: 'announce', text }) });
    const readUnity = require('./unity-log').watch(fsPath, (event, seconds) => unityNews.log(event, seconds));
    const unityStatus = require('./unity-status').watcher();
    // GPT / Gemini reviews (Mac: IslandController.readWatchers, Deskmates.forward(agents:)): a running
    // `codex exec` / `agy -p` walks out as a mate; done, it cheers and goes back in 20 s later. Not when a
    // Codex / Antigravity session the hooks report already shows it.
    const agentWatch = require('./agent-watch');
    const REVIEWER = { gpt: 'GPT', gemini: 'Gemini' };
    let reviewers = new Set();
    const reviewerRun = {};
    let unitySent = '';
    let watchTicks = 0;
    let watching = false;
    const readWatchers = async () => {
      if (watching) return;
      watching = true;
      try {
        // Read on a worker thread: here it held the main process, and the drop it moves, every 2 s.
        let all = null;
        try { all = await sessionWindow.processesAsync(); } catch { /* read on this thread instead */ }
        const seen = agentWatch.read(all);
        if (seen) {
          const covered = new Set(actors.list().filter((a) => a.kind === 'ai' && a.state !== 'leaving' && (a.source === 'codex' || a.source === 'agy'))
            .map((a) => (a.source === 'codex' ? 'gpt' : 'gemini')));
          const running = new Set([...seen].filter((k) => !covered.has(k)));
          for (const id of running) {
            if (reviewers.has(id)) continue;
            reviewerRun[id] = (reviewerRun[id] || 0) + 1;
            actors.api({ id, name: REVIEWER[id], source: id, state: 'work', station: 'terminal' });
          }
          for (const id of reviewers) {
            if (running.has(id)) continue;
            actors.api({ id, state: 'done', say: L('好了！', 'Done!') });
            const run = reviewerRun[id];
            setTimeout(() => { if (!reviewers.has(id) && reviewerRun[id] === run) actors.api({ id, state: 'end' }); }, 20000);
          }
          reviewers = running;
        }
        const u = await unityStatus(all);
        await readUnity(true); // after it: a compile that is over has its errors in the log by now
        const state = unityNews.state(u);
        const key = JSON.stringify(state);
        // Now and then again too, for a page that has just (re)loaded.
        if (key !== unitySent || ++watchTicks % 15 === 0) {
          unitySent = key;
          windows.broadcast('isle', { unityState: state });
        }
      } finally {
        watching = false;
      }
    };
    const watchTimer = setInterval(readWatchers, 2000);
    app.once('will-quit', () => clearInterval(watchTimer));
    let readingPower = false;
    const readPower = () => {
      if (readingPower) return;
      readingPower = true;
      const script = fs.readFileSync(path.join(__dirname, 'bluetooth-power.ps1'), 'utf8');
      require('child_process').execFile('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', script],
        { windowsHide: true, timeout: 50000 }, (err, out) => {
          readingPower = false;
          if (err) return;
          try { peripherals = JSON.parse(out.trim()); sendPower(); } catch { /* retry on next poll */ }
        });
    };
    readPower();
    const powerTimer = setInterval(readPower, 60000);
    app.once('will-quit', () => clearInterval(powerTimer));
  }
  // Settings as the windows get them: without the link to other computers (its code is the key to the save).
  const outward = (s) => { const { sync: _, ...rest } = s; return rest; };
  store.on('progress',() => windows.broadcast('progress', progress.snapshot()));
  store.on('room', (room) => windows.broadcast('room', room));
  // The shortcut that opens the island's card (and keeps it open until pressed again).
  let hotkey = null, hotkeyTaken = false;
  const applyHotkey = () => {
    const want = store.settings.island?.hotkey || '';
    if (want === hotkey) return;
    if (hotkey) globalShortcut.unregister(accelerator(hotkey));
    hotkey = want;
    hotkeyTaken = false;
    if (!want) return;
    try {
      const fire = () => {
        if (windows.isleOverride) {
          windows.isleOverride = false;
          windows.broadcast('isle', { dismiss: true });
          windows.refreshVisibility();
          return;
        }
        if (windows.isle && windows.isleHidden) {
          windows.isleOverride = true;
          windows.isle.show();
          windows.tellUnseen();
        }
        windows.broadcast('isle', { hotkey: true });
        // Focused, so clicking anywhere else (the window losing focus) closes it again.
        if (windows.isle && !windows.isle.isDestroyed()) windows.isle.focus();
      };
      hotkeyTaken = !globalShortcut.register(accelerator(want), fire);
      if (hotkeyTaken) note(`shortcut ${want} is taken`);
    } catch (e) { note(`shortcut ${want}: ${e.message}`); }
  };
  applyHotkey();
  let islandScreen = store.settings.island?.islandScreen ?? null;
  store.on('settings', (s) => {
    applyHotkey();
    // 島在哪個螢幕 changed: only then (moving the window on every save would close the card).
    if ((s.island?.islandScreen ?? null) !== islandScreen) {
      islandScreen = s.island?.islandScreen ?? null;
      windows.followIsle();
    }
    windows.broadcast('settings', outward(s));
    if (s.island?.mates === false && windows.rw?.open) windows.toggleIslandRoom(false); // mates off: the room goes back in
    windows.applyMode();
    windows.refreshVisibility();
    actors.updateUser();
    actors.syncResidents();
    actors.changed();
  });

  // ---- Inputs ---------------------------------------------------------------
  activity.on('foreground', ({ app: name, fullscreen, alias, maximized, monitor, pid, bounds }) => {
    if (store.settings.sources.activity) actors.setForeground(name, alias);
    actors.setPresent('fullscreen', !!fullscreen); // a game or a video full screen: you're here though idle
    if (pid === process.pid) return;
    const displayId = monitor ? screen.getDisplayNearestPoint(screen.screenToDipPoint(monitor)).id : null;
    windows.setForegroundCover(fullscreen, maximized, displayId, bounds);
  });
  activity.on('mouse-button', (down) => { windows.mouseDown = down; });
  // A key or a click (never which key): your mate types along, the bar to the next coin ticks.
  activity.on('input', (kind) => {
    if (store.settings.sources.activity && store.settings.island?.mates !== false) windows.broadcast('fx', { type: 'input', kind });
  });
  const screenWatch = require('./unseen').watchScreen({ powerMonitor, tell: (on) => windows.setScreenUnseen(on) });
  activity.on('idle', (seconds) => {
    screenWatch.check(seconds);
    windows.setAway(seconds >= 300);
    if (store.settings.sources.activity) actors.setIdle(seconds);
  });
  activity.on('call', (on) => actors.setPresent('call', on));
  // Always on: the island still hides over full-screen apps and knows when you're in a call. The
  // "Computer activity" switch only decides whether what you do moves the mates.
  activity.start();
  actors.updateUser();
  actors.syncResidents();
  // Opening the app counts as checking in for the day (once the windows are there to show it),
  // and so does being back at the keyboard on a later day with it still running, even with
  // activity tracking off.
  setTimeout(() => progress.checkIn(), 4000);
  setInterval(() => { if (powerMonitor.getSystemIdleTime() < 300) progress.checkIn(); }, 5 * 60 * 1000);

  // Lost the port to the island app starting at the same moment: quit without saving (app.exit skips before-quit).
  startServer.onBusy = () => { note('port taken: the island app runs the cast'); app.exit(0); };
  startServer(PORT, {
    '/event': (p, meta) => dispatchClaude(p, { meta }),
    '/api/event': (p) => actors.api(p),
    '/codex': (p) => actors.codex(p),
    ...agentRoutes,
  });

  // ---- IPC --------------------------------------------------------------------
  const handle = (channel, fn) => ipcMain.handle(channel, (e, ...args) => fn(...args, e));
  handle('init', () => ({
    settings: outward(store.settings), progress: progress.snapshot(), actors: carry.annotate(actors.list()), room: store.room,
    assets, hooks: hooks.status(), agents: agentHooks.statusAll(), version: app.getVersion(),
    platform: process.platform, power: { hasBattery, peripherals }, systemLang: systemLang(),
    // Settings › Data shows it in Explorer, as the Mac's shows config.json.
    settingsFile: path.basename(store.file),
    update: updater?.says() || null,
  }));
  // A character that only a secret name brings (catalog.secretSkin): into the collection, with a word about it.
  const unlockSecret = (skin) => {
    const id = `skin:${skin}`;
    const item = require('../shared/catalog').ITEMS.find((i) => i.id === id);
    if (!item || store.progress.owned.includes(id)) return false;
    store.progress.owned.push(id);
    progress.commit();
    store.save();
    progress.emit('toast', { text: L(`✨ ${item.name}來了！`, `✨ ${require('../shared/words').english(item.name)} is here!`), actorId: 'user' });
    return true;
  };
  handle('settings:set', (given) => {
    // The link to other computers is sync.js's alone; which shape the save has is the store's.
    const { sync: _, layoutVersion: __, ...patch } = given || {};
    const out = store.updateSettings(patch);
    // Your own name can be a secret one: its character comes along and you wear it. Only the first
    // time: afterwards you wear what you like.
    const secret = typeof patch?.userName === 'string' ? require('../shared/catalog').secretSkin(patch.userName) : null;
    if (secret && unlockSecret(secret)) equip({ target: 'user', skin: secret });
    return out;
  });
  // The same save on several computers (sync.js).
  handle('sync:state', () => sync.state);
  // The code itself is the key to the save: it goes by the clipboard and never reaches a page. Only
  // the island's settings card asks. Made: copied for you to paste on the other computer; 貼上: taken
  // from the clipboard.
  const refused = { error: '只有設定頁可以改同步' };
  const fromIsle = (e) => !!windows.isle && !windows.isle.isDestroyed() && e?.sender === windows.isle.webContents;
  const copySecret = async (text) => {
    app.emit('deskmates:secret-copy', text); // the clipboard history leaves it out
    await clipboard.writeText(text);
  };
  handle('sync:isle', async (what, ...a) => {
    if (!fromIsle(a.at(-1))) return refused;
    if (what === 'create') {
      const r = await sync.create();
      if (r?.ok && sync.code) await copySecret(sync.code);
      return r;
    }
    if (what === 'paste') return sync.join(String(await clipboard.readText() || ''));
    if (what === 'copy') {
      if (!sync.code) return { error: '還沒有同步碼' };
      await copySecret(sync.code);
      return { ok: true };
    }
    if (what === 'leave') return sync.leave();
    return null;
  });
  sync.on('state', (s) => windows.broadcast('sync', s));
  // With both computers on, saves are joined every few minutes: that is not news. What is: the first of it
  // after a while apart, and a room changed on both, of which only one can stay.
  sync.on('took', ({ room, late }) => {
    if (!room && !late) return;
    windows.broadcast('fx', {
      type: 'toast',
      text: room ? L('🔄 兩台電腦都改了房間，留下最後改的那一間', '🔄 The room was changed on both computers: kept the latest') : L('🔄 已同步另一台電腦的進度', '🔄 Synced with your other computer'),
    });
  });
  powerMonitor.on('resume', () => sync.run());
  sync.start();
  // The character studio's name box: a secret name brings its character (once into the collection)
  // and puts it on whoever is being dressed. Anything else: null, and the studio saves as usual.
  handle('secret:try', ({ name, target } = {}) => {
    const skin = require('../shared/catalog').secretSkin(name);
    if (!skin) return null;
    const fresh = unlockSecret(skin);
    equip({ target: typeof target === 'string' ? target : 'user', skin });
    return { skin, fresh, name: require('../shared/catalog').ITEMS.find((i) => i.id === `skin:${skin}`)?.name || skin };
  });
  handle('room:set', (room, how) => store.setRoom(room, { auto: how === 'auto' }));
  handle('gacha:pull', (count) => progress.pull(count === 10 ? 10 : 1));
  handle('gacha:gift', () => progress.gift());
  // The room window's route: the level-up gift is pulled at the island's 招募.
  handle('recruit:open', () => windows.openCard('mates', 'gacha'));
  handle('coins:spend', (amount) => progress.spend(amount));
  const { editCharacters, equip, saveDrawing, fit } = characterEdits(store);
  const removeResident = (id) => editCharacters((chars) => { chars.residents = (chars.residents || []).filter((x) => x.id !== id); });
  handle('equip', equip);
  handle('fit', fit);
  // The character studio: save a home-made character (new or edited), or throw one away.
  const saveCustom = ({ id, name, recipe }) => editCharacters((chars) => {
    chars.customs ??= [];
    const clean = cleanRecipe(recipe);
    const n = String(name || '').trim().slice(0, 12) || '我的角色';
    let m = id && chars.customs.find((x) => x.id === id);
    if (m) Object.assign(m, { name: n, recipe: clean });
    else {
      if (chars.customs.length >= 12) return { error: '最多做 12 個角色，先刪掉一個吧' };
      m = { id: Date.now().toString(36), name: n, recipe: clean };
      chars.customs.push(m);
    }
    return { id: m.id };
  });
  handle('custom:save', saveCustom);
  // Cast.removeHomemade: a character you made or drew ('mix:<id>' / 'draw:<id>') goes, and whoever
  // wore it is back in the office outfit.
  handle('homemade:remove', (skin) => {
    const [kind, id] = String(skin || '').split(/:(.*)/s);
    if (!id || (kind !== 'mix' && kind !== 'draw')) return;
    return editCharacters((chars) => {
      const list = kind === 'mix' ? 'customs' : 'drawings';
      if (!(chars[list] || []).some((x) => x.id === id)) return null;
      chars[list] = chars[list].filter((x) => x.id !== id);
      const back = (slot) => { if (slot && slot.skin === skin) slot.skin = 'office'; };
      back(chars.user);
      back(chars.ai);
      (chars.residents || []).forEach(back);
      Object.values(chars.projects || {}).forEach(back);
    });
  });
  // Drawn characters, and friends who arrived on a character card.
  handle('drawing:save', saveDrawing);
  // A window of ours that closes shrinks back into the island (tuck.js).
  const tuck = require('./tuck').setup({ windows, home: () => carry.home() });
  require('./creator')({ store, saveDrawing, equip, tuck, quitting: () => !!windows.quitting });
  handle('project:forget', (name) => editCharacters((chars) => { delete chars.projects[name]; }));
  handle('chest:open', (id) => fx.openChest(id));
  handle('fx:test', (kind) => fx.test(kind));
  handle('focus:toggle', () => (focus.state ? focus.stop() : focus.start()));
  // What went wrong with Claude Code's settings, in words (the Mac's ClaudeHook.set).
  const hookWords = (r) => (r.error ? { ...r, error: r.error === 'write' ? L('寫不進 ~/.claude/settings.json', "Couldn't write ~/.claude/settings.json")
    : L('~/.claude/settings.json 讀不懂，沒有改', "Couldn't read ~/.claude/settings.json; left it alone") } : r);
  handle('hooks:install', () => hookWords(hooks.install()));
  handle('hooks:uninstall', () => hookWords(hooks.uninstall()));
  if (app.isPackaged && !testMode && !REEL) {
    try { hooks.upgrade(); }
    catch (err) { note(`Could not update Claude Code hooks: ${err.message}`); }
    for (const agent of Object.keys(agentHooks.AGENTS)) {
      try { agentHooks.upgrade(agent); }
      catch (err) { note(`Could not update ${agent} hooks: ${err.message}`); }
    }
  }
  handle('agents:set', (agent, on) => agentHooks.set(String(agent), !!on));
  // Another program has the card's shortcut (it may have been closed since: tried again when asked).
  handle('hotkey:taken', () => {
    if (hotkeyTaken) { hotkey = null; applyHotkey(); }
    return hotkeyTaken;
  });
  handle('autostart:get', () => app.getLoginItemSettings(loginItemOptions()).openAtLogin);
  handle('autostart:set', (on) => app.setLoginItemSettings({ openAtLogin: !!on, ...loginItemOptions() }));

  // The island checks where the pointer is while its card is open, like the macOS one polls it:
  // forwarded mouse moves stop once the pointer is over another window.
  handle('isle:cursor', (e) => {
    const w = BrowserWindow.fromWebContents(e.sender);
    if (!w) return null;
    const p = screen.getCursorScreenPoint();
    const b = w.getBounds();
    return { x: p.x - b.x, y: p.y - b.y, down: !!windows.mouseDown };
  });
  // The card's right-click menu (Island.swift menu): 換角色 › ..., 編輯版面, 結束. The page sends the
  // words in its language and gets back what was picked.
  // `items`: [{ id, label, checked?, header? }] — a small menu of the page's own (a header is a
  // greyed-out title, like the Mac's Section). Else the card's menu: character, edit, quit.
  const menuItems = (items, pick) => items.slice(0, 40).map((it) => (it.header
    ? { label: String(it.label || '').slice(0, 80), enabled: false }
    : { label: String(it.label || '').slice(0, 80), type: it.checked == null ? 'normal' : 'checkbox', checked: !!it.checked, click: () => pick(String(it.id)) }));
  handle('isle:menu', ({ skins, words, items }, e) => new Promise((resolve) => {
    let picked = null;
    if (Array.isArray(items)) {
      Menu.buildFromTemplate(menuItems(items, (id) => { picked = id; }))
        .popup({ window: BrowserWindow.fromWebContents(e.sender), callback: () => setTimeout(() => resolve(picked), 0) });
      return;
    }
    const menu = Menu.buildFromTemplate([
      { label: words.character, submenu: skins.map((s) => ({ label: s.label, type: 'checkbox', checked: !!s.on, click: () => { picked = `skin:${s.id}`; } })) },
      { label: words.edit, click: () => { picked = 'edit'; } },
      { type: 'separator' },
      { label: words.quit, click: () => { picked = 'quit'; } },
    ]);
    menu.popup({ window: BrowserWindow.fromWebContents(e.sender), callback: () => setTimeout(() => resolve(picked), 0) });
  }));
  handle('settings:reveal', () => shell.showItemInFolder(store.file));
  // A row on the card's AI element: bring that session's window forward (Mac: IslandController.focus).
  // (handle() gives the event last: what the page sent comes first.)
  handle('ai:focus', (id) => {
    const a = actors.map.get(String(id));
    return !!a?.pid && sessionWindow.focusSession(a.pid);
  });

  // Island elements with a main-process side of their own (src/main/<name>.js setup()).
  const moduleCtx = { ipcMain, handle, broadcast: (c, d) => windows.broadcast(c, d), app, store, windows, note, L,
    onMedia: (m) => actors.setPresent('media', !!m?.playing) };
  const islandModules = [];
  for (const name of ['git', 'media', 'tray', 'shortcuts', 'shot', 'wallpaper', 'room-window']) {
    try { islandModules.push(require(`./${name}`).setup(moduleCtx)); } catch (e) { note(`${name}: ${e.stack || e}`); }
  }
  ctx.islandModules = islandModules;

  ipcMain.on('mouse:ignore', (e, ignore) => {
    const w = BrowserWindow.fromWebContents(e.sender);
    w?.setIgnoreMouseEvents(!!ignore, { forward: true });
    // Our own island's room window is drawn on a sheet over the whole screen: windows.js keeps watch
    // that it is never left taking clicks with the mouse off the window (startRoomBeat).
    if (w && w === windows.room) windows.rw.taking = !ignore;
  });
  // Pressed on the island (or its card) about a newer version: updater.js teller().
  ipcMain.on('update', (e, what) => { if (e.sender === windows.isle?.webContents) updater?.act(what); });
  // The room window's close button, like the island's 房間 button.
  ipcMain.on('room:hide', () => windows.toggleIslandRoom(false));
  ipcMain.on('room:drag', (_e, on) => windows.dragRoom(!!on));
  ipcMain.on('actor:menu', (e, id) => {
    const a = actors.map.get(id);
    if (!a) return;
    const items = [{ label: a.name || 'Deskmate', enabled: false }, { type: 'separator' }];
    if (isFolder(a.cwd)) items.push({ label: L('開啟專案資料夾', 'Open project folder'), click: () => shell.openPath(a.cwd) });
    const equip = a.kind === 'user' ? 'equip:user' : a.kind === 'resident' ? `equip:${a.id}` : `equip:project:${a.name}`;
    items.push({ label: L('換角色…', 'Change character…'), click: () => windows.openCard('mates', equip) });
    // You: just that (the pomodoro is on the card).
    if (a.kind === 'resident') {
      items.push({ label: L('請他搬走', 'Ask to move out'), click: () => removeResident(a.id.slice('resident:'.length)) });
    } else if (a.kind !== 'user') {
      items.push({ label: L('叫他下班', 'Send home'), click: () => actors.remove(id) });
    }
    Menu.buildFromTemplate(items).popup({ window: BrowserWindow.fromWebContents(e.sender) });
  });

  windows.applyMode();
  if (testMode) setTimeout(() => windows.broadcast('fx', { type: 'toast', text: L('🧪 測試模式：金幣無限、全部解鎖（玩的是存檔副本）', '🧪 Test mode: unlimited coins, everything unlocked (playing a copy of your save)') }), 2500);
  handle('app:quit', () => app.quit());
  // Settings › Data › Uninstall: Windows' own list of apps, where Deskmates' uninstaller is.
  handle('app:uninstall', () => (process.platform === 'win32' ? shell.openExternal('ms-settings:appsfeatures') : null));
  // Settings › Data › 恢復初始設定 (reset.js): only the island's settings card asks, after its own two steps.
  let resetting = false;
  handle('app:reset', async (picked, e) => {
    if (!fromIsle(e) || resetting) return null;
    const keep = { save: picked?.save !== false, wallpaper: picked?.wallpaper !== false, settings: picked?.settings !== false };
    if (testMode) return { error: L('測試模式玩的是存檔副本，不能重設', 'Test mode plays a copy of the save: nothing to reset') };
    resetting = true;
    note(`starting over, keeping ${JSON.stringify(keep)}`);
    if (windows.rw?.open) windows.toggleIslandRoom(false); // or quitting writes down where it was again
    const r = await require('./reset').startOver({
      store, sync, keep, trash: (p) => shell.trashItem(p),
      disconnect: () => hookWords(hooks.uninstall()).error || agentHooks.disconnect(),
      wallpapersOff: async () => { for (const m of islandModules) await m?.leave?.(); },
    }).catch((err) => ({ error: 'write', detail: err.message }));
    if (r.error) {
      resetting = false;
      note(`starting over: ${r.error} ${r.detail}`);
      return { error: r.error === 'hooks' ? r.detail : r.error === 'copy' ? L('存檔沒辦法先放一份到資源回收筒，沒有重設', "Couldn't put a copy of the save in the Recycle Bin. Nothing was reset")
        : L('寫不進存檔，沒有重設完', "Couldn't write the save. The reset didn't finish") };
    }
    if (r.left.length) {
      dialog.showErrorBox('Deskmates', `${L('這些沒有移到資源回收筒，可以自己刪掉：', "These didn't move to the Recycle Bin. You can delete them yourself:")}\n${r.left.join('\n')}`);
    }
    await session.defaultSession.clearCache().catch(() => {});
    // An update that is waiting goes in now, and opens Deskmates itself.
    if (updater?.ready()) updater.install();
    else {
      app.relaunch({ args: [...process.argv.slice(1).filter((a) => !a.startsWith('--open=')), '--open=settings'] });
      app.quit();
    }
    return { ok: true };
  });
  if (process.platform === 'win32') {
    try { require('./unseen').watchDisplay(windows.isle, (off) => screenWatch.set('off', off)); } catch (e) { note(`screen off: ${e.message}`); }
    trayIcon(windows, store);
  }
  updater = require('./updater').setupUpdater({ note, onReady: updateReady, onChange: () => windows.isle?.webContents.send('update', updater?.says() || null), open: (url) => shell.openExternal(url) });
  if (updater.says()) windows.isle?.webContents.send('update', updater.says()); // (opened before this: its init had none)
  screen.on('display-metrics-changed', () => windows.placeAll());
  screen.on('display-added', () => windows.placeAll());
  screen.on('display-removed', () => windows.placeAll());

  if (process.argv.includes('--demo')) setTimeout(() => ctx.runDemo(), 1500);
  if (process.argv.includes('--showreel') && process.platform === 'win32') {
    require('./showreel').runShowreel({ windows, store, actors, progress, focus, note, dispatch: (p) => dispatchClaude(p, { demo: true }), agent: (name, event, p) => dispatchAgent(name, event, p, null, true) });
  }
  for (const arg of process.argv) {
    const m = /^--open=(settings|mates|route)$/.exec(arg);
    if (m) windows.openCard(m[1]);
  }
}

// Windows: an icon in the notification area (the island has no taskbar button). Clicked, the
// card's settings; right-clicked, a small menu.
let tray = null;
let updater = null; // updater.js: a newer version downloaded and waiting
let trayLang = (zh) => zh;
function trayIcon(windows, store) {
  if (tray) return;
  const L = trayLang = (zh, en) => ((store.settings.language && store.settings.language !== 'system' ? store.settings.language : systemLang()) === 'zh' ? zh : en);
  tray = new Tray(require('./icon').buildIcon(16));
  tray.setToolTip('Deskmates');
  tray.on('click', () => windows.openCard('settings'));
  const menu = () => Menu.buildFromTemplate([
    { label: L('設定', 'Settings'), click: () => windows.openCard('settings') },
    { label: L('夥伴', 'Mates'), click: () => windows.openCard('mates') },
    { type: 'separator' },
    ...(updater?.ready() ? [{ label: L(`重新啟動，更新到 ${updater.ready()}`, `Restart to update to ${updater.ready()}`), click: () => updater.act('go') }] : []),
    { label: L('結束 Deskmates', 'Quit Deskmates'), click: () => app.quit() },
  ]);
  tray.on('right-click', () => tray.popUpContextMenu(menu()));
}

// A newer version is downloaded: it goes in when Deskmates quits or next starts, or now from the island
// (updater.js teller) or the tray menu. With no island to say so, the tray's icon does.
function updateReady(version) {
  if (!tray) return;
  tray.setToolTip(`Deskmates · ${trayLang(`${version} 已下載，結束或下次打開時更新`, `${version} downloaded, updates on quit or next start`)}`);
  if (ctx?.windows.isle && !ctx.windows.isle.isDestroyed()) return;
  try {
    tray.displayBalloon({
      title: trayLang(`Deskmates ${version} 已經下載好`, `Deskmates ${version} is ready`),
      content: trayLang('結束 Deskmates 或下次打開時會自動更新；也可以在這個圖示按右鍵，馬上重新啟動更新。', 'It goes in when Deskmates quits or next opens, or right-click this icon to restart into it now.'),
      iconType: 'info',
    });
  } catch { /* no balloons here */ }
}

app.on('second-instance', () => ctx?.windows.bringUp());
// macOS: clicking the Dock icon is the taskbar button.
app.on('activate', () => ctx?.windows.bringUp());
// If starting up fails, say so and quit: a process with no windows still holds the single-instance
// lock, so every later launch would quietly do nothing.
// The macOS island app now runs the cast itself on the same save and port: if it is already answering,
// say so and quit instead of two apps writing one save.
function islandRunning() {
  return new Promise((resolve) => {
    const req = require('http').get({ host: '127.0.0.1', port: Number(process.env.DESKMATES_PORT) || 47321, path: '/health', timeout: 800 }, (res) => {
      res.resume();
      resolve(res.statusCode === 200);
    });
    req.on('timeout', () => req.destroy());
    req.on('error', () => resolve(false));
  });
}
app.whenReady().then(async () => {
  // Windows: a version downloaded earlier goes in first, and opens Deskmates again (updater.js).
  if (process.platform === 'win32' && await require('./updater').installWaiting({ note })) return app.exit(0);
  if (await islandRunning()) {
    dialog.showMessageBoxSync({ message: 'Deskmates 已經住進島裡了', detail: '角色、房子、金幣現在由螢幕上方的島自己跑，用同一份存檔。這邊不用再開。' });
    return app.exit(0);
  }
  return boot();
}).catch((err) => {
  note(`boot failed: ${err?.stack || err}`);
  dialog.showErrorBox('Deskmates 開不起來', `${err?.message || err}\n\n詳細記錄在 ${path.join(app.getPath('userData'), 'deskmates.log')}`);
  app.exit(1);
});
// Keep running in the taskbar (the Dock on macOS) when panels close.
app.on('window-all-closed', () => {});
let lastSync = 'no'; // no | going | done
app.on('before-quit', (e) => {
  ctx?.store.flush();
  ctx?.activity.stop();
  if (lastSync === 'no') { // once, also when quitting waits for the last upload below
    globalShortcut.unregisterAll();
    for (const m of ctx?.islandModules || []) { try { m?.stop?.(); } catch { /* quitting anyway */ } }
  }
  // One last upload of what changed, then really quit (a few seconds at most). Asking to quit
  // again while that is under way waits for it too.
  if (lastSync === 'done' || !ctx?.sync.link) return;
  e.preventDefault();
  if (lastSync === 'going') return;
  lastSync = 'going';
  Promise.race([ctx.sync.stop(), new Promise((done) => setTimeout(done, 4000))]).catch(() => {}).finally(() => {
    lastSync = 'done';
    ctx.store.flush();
    app.quit();
  });
});
