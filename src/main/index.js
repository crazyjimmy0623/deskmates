const { app, BrowserWindow, ClipboardItem, Menu, Tray, clipboard, dialog, globalShortcut, ipcMain, nativeImage, powerMonitor, screen, shell } = require('electron');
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
const { Actors, MAX_RESIDENTS } = require('./actors');
const { Progress, dayKey } = require('./progress');
const { Fx } = require('./fx');
const { Focus } = require('./focus');
const { ActivityMonitor } = require('./activity');
const { Windows, note } = require('./windows');

// A mistake somewhere in the main process is written down, not allowed to take the whole app out.
process.on('uncaughtException', (err) => note(`main error: ${err?.stack || err}`));
process.on('unhandledRejection', (err) => note(`main promise: ${err?.stack || err}`));

// A dress-up recipe, keeping only known kinds of fields (it can come from a friend's card).
const RECIPE_COLORS = ['skin', 'body', 'leg', 'boot', 'hair', 'cape'];
function cleanRecipe(recipe) {
  const clean = {};
  for (const k of ['head', 'hat', 'body', 'extra']) if (typeof recipe?.[k] === 'string') clean[k] = recipe[k].slice(0, 20);
  clean.colors = {};
  for (const k of RECIPE_COLORS) {
    const v = recipe?.colors?.[k];
    if (typeof v === 'string' && /^#[0-9a-f]{6}$/i.test(v)) clean.colors[k] = v;
  }
  return clean;
}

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
const { loadCustomAssets, openCustomFolder } = require('./assets');
const hooks = require('./hooks-install');
const agentHooks = require('./agent-hooks');
const { BUILT_IN } = require('./app-map');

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
const systemLang = () => ([...app.getPreferredSystemLanguages(), app.getSystemLocale()].some((l) => /^zh/i.test(l)) ? 'zh' : 'en');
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
  const actors = new Actors(store);
  const progress = new Progress(store);
  const fx = new Fx(store, actors, progress);
  const focus = new Focus(store, actors, progress, () => { const l = store.settings.language; return (!l || l === 'system' ? systemLang() : l) === 'zh'; });
  const activity = new ActivityMonitor();
  const windows = new Windows(store);
  const sync = new Sync(store, { note });
  let assets = loadCustomAssets();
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
  const dispatchClaude = (payload, { demo = false, meta = null } = {}) => {
    if (REEL && !demo) return;
    const ev = summarize(payload);
    if (debug) console.log('[deskmates] hook', ev?.event, ev?.project, ev?.tool || '');
    if (!ev) return;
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
  actors.on('change', (list) => windows.broadcast('actors', windows.showreelFilter ? windows.showreelFilter(list) : list));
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
    // Unity: its bubbles from Editor.log; whether it is compiling / in Play (the card's top-right chip)
    // from the com.unity.pipeline package's server when there is one, else compiling from the log.
    let logCompiling = false;
    const readUnity = require('./unity-log').watch(fsPath, (event) => {
      if (event === 'compile') logCompiling = true;
      else if (event === 'compiled' || event === 'error') logCompiling = false;
      windows.broadcast('isle', { unity: event });
    });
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
      if (!windows.ownIsland || watching) return;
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
            const l = store.settings.language;
            const zh = (!l || l === 'system' ? systemLang() : l) === 'zh';
            actors.api({ id, state: 'done', say: zh ? '好了！' : 'Done!' });
            const run = reviewerRun[id];
            setTimeout(() => { if (!reviewers.has(id) && reviewerRun[id] === run) actors.api({ id, state: 'end' }); }, 20000);
          }
          reviewers = running;
        }
        const u = await unityStatus(all);
        const state = { compiling: u.known ? u.compiling : u.running && logCompiling, playing: u.known && u.playing };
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
      if (!windows.ownIsland || readingPower) return;
      readingPower = true;
      const script = fs.readFileSync(path.join(__dirname, 'bluetooth-power.ps1'), 'utf8');
      require('child_process').execFile('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', script],
        { windowsHide: true, timeout: 50000 }, (err, out) => {
          readingPower = false;
          if (err) return;
          try { peripherals = JSON.parse(out.trim()); sendPower(); } catch { /* retry on next poll */ }
        });
    };
    let wasIsland = windows.ownIsland;
    readPower();
    store.on('settings', () => {
      if (!wasIsland && windows.ownIsland) readPower();
      wasIsland = windows.ownIsland;
    });
    const powerTimer = setInterval(readPower, 60000);
    const unityTimer = setInterval(() => readUnity(windows.ownIsland), 1500);
    app.once('will-quit', () => { clearInterval(powerTimer); clearInterval(unityTimer); });
  }
  // Settings as the windows get them: without the link to other computers (its code is the key to the save).
  const outward = (s) => { const { sync: _, ...rest } = s; return rest; };
  store.on('progress',() => windows.broadcast('progress', progress.snapshot()));
  store.on('room', (room) => windows.broadcast('room', room));
  // The shortcut that opens the island's card (and keeps it open until pressed again).
  let hotkey = null;
  const applyHotkey = () => {
    const want = store.settings.island?.hotkey || '';
    if (want === hotkey) return;
    if (hotkey) globalShortcut.unregister(accelerator(hotkey));
    hotkey = want;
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
        }
        windows.broadcast('isle', { hotkey: true });
        // Focused, so clicking anywhere else (the window losing focus) closes it again.
        if (windows.isle && !windows.isle.isDestroyed()) windows.isle.focus();
      };
      if (!globalShortcut.register(accelerator(want), fire)) note(`shortcut ${want} is taken`);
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
    if (s.sources.activity || windows.ownIsland) activity.start(); else activity.stop();
    actors.updateUser();
    actors.syncResidents();
    actors.changed();
  });

  // ---- Inputs ---------------------------------------------------------------
  activity.on('foreground', ({ app: name, fullscreen, alias, maximized, monitor, pid, bounds }) => {
    if (store.settings.sources.activity) actors.setForeground(name, alias);
    if (pid === process.pid) return;
    const displayId = monitor ? screen.getDisplayNearestPoint(screen.screenToDipPoint(monitor)).id : null;
    windows.setForegroundCover(fullscreen, maximized, displayId, bounds);
  });
  activity.on('mouse-button', (down) => { windows.mouseDown = down; });
  activity.on('idle', (seconds) => { if (store.settings.sources.activity) actors.setIdle(seconds); });
  if (store.settings.sources.activity || windows.ownIsland) activity.start();
  actors.updateUser();
  actors.syncResidents();
  // Opening the app counts as checking in for the day (once the windows are there to show it),
  // and so does being back at the keyboard on a later day with it still running, even with
  // activity tracking off.
  setTimeout(() => progress.checkIn(), 4000);
  setInterval(() => { if (powerMonitor.getSystemIdleTime() < 300) progress.checkIn(); }, 5 * 60 * 1000);

  // The macOS island app (mac/) reads who lives here and what the room looks like.
  const looks = new Map(); // actor id -> { key, sheet }
  let assetsRev = 0; // bumped when custom sprite sheets are reloaded from disk
  // Everyone the island shows: you, the residents, then the AI partners (Claude, GPT, Gemini...), at most 8 of those.
  const ISLAND_AI = 8;
  const islandMates = () => {
    const all = actors.list();
    const people = all.filter((a) => a.kind === 'user' || a.kind === 'resident');
    const ai = all.filter((a) => a.kind === 'ai').slice(0, ISLAND_AI);
    return [...people, ...ai];
  };
  const lookKey = (a) => {
    const chars = store.settings.characters;
    const own = [...(chars.customs || []), ...(chars.drawings || [])].find((m) => a.skin === `mix:${m.id}` || a.skin === `draw:${m.id}`);
    return require('crypto').createHash('sha1').update(JSON.stringify([a.skin, a.accessory, a.hue, own || null, a.skin?.startsWith('custom:') ? assetsRev : 0])).digest('hex').slice(0, 12);
  };
  const json = (o) => ({ type: 'application/json', body: JSON.stringify(o) });
  // Filled in further down (the 夥伴 page's data and buttons); the server looks routes up per request.
  const islandCallRoutes = {};
  const islandGetRoutes = {};
  // Lost the port to the island app starting at the same moment: quit without saving (app.exit skips before-quit).
  startServer.onBusy = () => { note('port taken: the island app runs the cast'); app.exit(0); };
  startServer(PORT, {
    '/event': (p, meta) => dispatchClaude(p, { meta }),
    '/api/event': (p) => actors.api(p),
    '/codex': (p) => actors.codex(p),
    ...agentRoutes,
    '/api/island/room/toggle': (p) => windows.toggleIslandRoom(typeof p?.open === 'boolean' ? p.open : undefined, p?.seq),
    // The island's card grew a room-sized space: { x, y, w, h } in screen points (top-left origin).
    '/api/island/room/place': (p) => windows.placeIslandRoom(p),
  }, Object.assign(islandGetRoutes, {
    '/api/island': () => json({
      mode: store.settings.mode,
      roomOpen: !!windows.islandOpen,
      roomSize: windows.roomSize(),
      mates: islandMates().map((a) => ({
        id: a.id, kind: a.kind, source: a.source || '', name: a.name, state: a.state, label: a.label || '', icon: a.icon || '',
        say: a.say?.text || '', look: lookKey(a),
      })),
    }),
    // A sprite sheet, made once per look.
    '/api/island/sprite': async (q) => {
      const a = islandMates().find((m) => m.id === q.get('id'));
      if (!a) return null;
      const key = lookKey(a);
      const hit = looks.get(a.id);
      if (hit?.key === key) return json(hit.sheet);
      const sheet = await windows.askRoom(`window.__islandSprite(${JSON.stringify(a.id)})`);
      if (!sheet) return null;
      looks.set(a.id, { key, sheet: { ...sheet, look: key } });
      return json({ ...sheet, look: key });
    },
    '/api/island/room.png': async () => {
      const b64 = await windows.askRoom('window.__islandRoom()');
      return b64 ? { type: 'image/png', body: Buffer.from(b64, 'base64') } : null;
    },
  }), islandCallRoutes);

  // ---- The island app's 夥伴 page (it draws it natively) ----------------
  const { ITEMS, RARITY, ACHIEVEMENTS, PULL_COST, DUPLICATE_REFUND } = require('../shared/catalog');
  const Sprites = require('../shared/sprites');
  const icons = new Map(); // catalog item id -> PNG (home-made characters are drawn fresh)
  const png = (b64) => (b64 ? { type: 'image/png', body: Buffer.from(b64, 'base64') } : null);
  const collection = () => {
    const snap = progress.snapshot();
    const owned = new Set(snap.owned);
    const listed = ITEMS.filter((i) => i.rarity !== 'secret' || owned.has(i.id)); // a secret one shows up once owned
    const stats = { ...snap.stats, owned: snap.owned.length, totalItems: listed.length };
    const chars = store.settings.characters;
    const slot = (target, name, s) => ({ target, name, skin: s?.skin || '', accessory: s?.accessory || null });
    return {
      coins: snap.coins, level: snap.level, xp: snap.xp, levelFloor: snap.levelFloor, levelCeil: snap.levelCeil,
      pullCost: PULL_COST, refund: DUPLICATE_REFUND,
      rarity: Object.fromEntries(Object.entries(RARITY).map(([k, r]) => [k, { name: r.name, color: r.color }])),
      items: listed.map((i) => ({ id: i.id, type: i.type, rarity: i.rarity, name: i.name, desc: i.desc || '', owned: owned.has(i.id) })),
      achievements: ACHIEVEMENTS.map((a) => ({
        id: a.id, name: a.name, desc: a.desc, reward: a.reward, done: !!snap.achievements[a.id],
        count: stats[a.count] || 0, goal: typeof a.goal === 'string' ? stats[a.goal] || 0 : a.goal,
      })),
      homemade: [
        ...(chars.customs || []).map((m) => ({ id: `mix:${m.id}`, name: m.name })),
        ...(chars.drawings || []).filter((d) => !d.friend).map((d) => ({ id: `draw:${d.id}`, name: d.name })),
      ],
      people: [
        slot('user', store.settings.userName || '你', chars.user),
        slot('ai', 'AI 夥伴', chars.ai),
        ...(chars.residents || []).map((r) => slot(`resident:${r.id}`, r.name, r)),
      ],
      parts: Object.fromEntries(Object.entries(Sprites.PARTS).map(([kind, opts]) => [kind, Object.entries(opts).map(([key, name]) => {
        const from = Sprites.PART_FROM[`${kind}:${key}`];
        return { key, name, open: !from || owned.has(`skin:${from}`) };
      })])),
      swatches: Sprites.SWATCHES,
    };
  };
  const islandGets = {
    '/api/island/collection': () => json(collection()),
    '/api/island/icon': async (q) => {
      const id = String(q.get('id') || '');
      const cacheable = !/^(mix|draw|custom):/.test(id);
      if (cacheable && icons.has(id)) return icons.get(id);
      const out = png(await windows.askRoom(`window.__islandIcon(${JSON.stringify(id)})`));
      if (out && cacheable) icons.set(id, out);
      return out;
    },
  };
  const islandCalls = islandCallRoutes;
  Object.assign(islandCalls, {
    '/api/island/equip': (p) => {
      if (typeof p?.target !== 'string') return json({ error: 'no target' });
      equip({ target: p.target, skin: typeof p.skin === 'string' ? p.skin : undefined, accessory: p.accessory === null || typeof p.accessory === 'string' ? p.accessory : undefined });
      return json(collection());
    },
    '/api/island/pull': (p) => json({ ...progress.pull(p?.count === 10 ? 10 : 1), collection: collection() }),
    '/api/island/preview': async (p) => png(await windows.askRoom(`window.__islandRecipe(${JSON.stringify(cleanRecipe(p?.recipe))})`)),
    // The room page: how big the card is (the room zooms to fit), and building with the island's buttons.
    '/api/island/room/view': (p) => {
      const n = (v) => (Number.isFinite(v) && v > 0 ? v : null);
      if (windows.island) windows.setIslandArea(n(p?.maxW) && n(p?.maxH) ? { maxW: p.maxW, maxH: p.maxH } : null);
      return json({ size: windows.roomSize() });
    },
    '/api/island/build': async (p) => json(await windows.askRoom(`window.__islandBuild(${JSON.stringify({
      op: String(p?.op || ''), on: !!p?.on, type: String(p?.type || ''), x: Number(p?.x) || 0, y: Number(p?.y) || 0, button: p?.button === 2 ? 2 : 0,
      n: Number(p?.n) || 0, id: String(p?.id || ''), pay: Number.isFinite(p?.pay) ? p.pay : null, dry: !!p?.dry,
    })})`)),
    // The island's drawing board: a character as 48x44 pixels to start from, and saving one (then wearing it).
    '/api/island/art': async (p) => {
      const skin = String(p?.skin || '');
      const d = skin.startsWith('draw:') && (store.settings.characters.drawings || []).find((x) => `draw:${x.id}` === skin);
      if (d?.art?.base) return json({ id: d.id, name: d.name, px: Sprites.decodeArt(d.art.base) });
      const px = skin ? await windows.askRoom(`window.__islandArt(${JSON.stringify(skin)})`) : null;
      return json({ id: null, name: '', px: Array.isArray(px) ? Sprites.fitArt(px) : new Array(Sprites.ART.W * Sprites.ART.H).fill(null) });
    },
    '/api/island/draw': (p) => {
      // 48 x 44, or 32 x 44 (the board as it was: put in the middle).
      const n = Sprites.ART.W * Sprites.ART.H;
      if (!Array.isArray(p?.px) || (p.px.length !== n && p.px.length !== Sprites.ART_NARROW * Sprites.ART.H)) return json({ error: '圖的大小不對' });
      const px = Sprites.fitArt(p.px).map((c) => (typeof c === 'string' && /^#[0-9a-f]{6}$/i.test(c) ? c.toLowerCase() : null));
      if (!px.some(Boolean)) return json({ error: '先畫點東西吧' });
      const id = typeof p.id === 'string' ? p.id : undefined;
      // Only the front is drawn on the island: poses drawn in the guild book stay as they were.
      const old = id && (store.settings.characters.drawings || []).find((x) => x.id === id && !x.friend);
      const art = { ...(old?.art || {}), base: Sprites.encodeArt(px) };
      const mine = (store.settings.characters.drawings || []).filter((x) => !x.friend).length;
      const out = saveDrawing({ id: old ? id : undefined, name: old?.name || p.name || `我畫的角色 ${mine + 1}`, art });
      if (out?.id && typeof p.target === 'string') equip({ target: p.target, skin: `draw:${out.id}` });
      return json({ ...(out || {}), collection: collection() });
    },
    '/api/island/custom': (p) => {
      const out = saveCustom({ id: typeof p?.id === 'string' ? p.id : undefined, name: p?.name, recipe: p?.recipe });
      if (out?.id && typeof p?.target === 'string') equip({ target: p.target, skin: `mix:${out.id}` });
      return json({ ...(out || {}), collection: collection() });
    },
  });
  Object.assign(islandGetRoutes, islandGets);

  // ---- IPC --------------------------------------------------------------------
  const handle = (channel, fn) => ipcMain.handle(channel, (e, ...args) => fn(...args, e));
  handle('init', () => ({
    settings: outward(store.settings), progress: progress.snapshot(), actors: actors.list(), room: store.room,
    assets, focus: focus.state, hooks: hooks.status(), agents: agentHooks.statusAll(), version: app.getVersion(), port: PORT, appMapBuiltIn: BUILT_IN,
    platform: process.platform, island: { limit: windows.islandLimit || null }, power: { hasBattery, peripherals }, systemLang: systemLang(),
    // The settings card's last line, as the Mac's shows ~/.deskmates/config.json.
    settingsFile: path.basename(store.file),
  }));
  // A character that only a secret name brings (catalog.secretSkin): into the collection, with a word about it.
  const unlockSecret = (skin) => {
    const id = `skin:${skin}`;
    const item = require('../shared/catalog').ITEMS.find((i) => i.id === id);
    if (!item || store.progress.owned.includes(id)) return false;
    store.progress.owned.push(id);
    progress.commit();
    store.save();
    progress.emit('toast', { text: `✨ ${item.name}來了！`, actorId: 'user' });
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
  // The code itself is the key to the save: only the settings page gets to see it.
  // Asked by the settings page itself (its own window, or its frame in the island), and nothing else.
  const settingsPage = path.join(__dirname, '..', 'renderer', 'settings', 'index.html');
  const fromSettings = (e) => {
    try {
      const u = new URL(e.senderFrame.url);
      return u.protocol === 'file:' && path.relative(require('url').fileURLToPath(u), settingsPage) === '';
    } catch { return false; }
  };
  const refused = { error: '只有設定頁可以改同步' };
  // (the event comes last, after whatever the page sent along)
  handle('sync:code', (...a) => (fromSettings(a.at(-1)) ? sync.code : null));
  handle('sync:create', (...a) => (fromSettings(a.at(-1)) ? sync.create() : refused));
  handle('sync:join', (code, ...a) => (fromSettings(a.at(-1)) ? sync.join(code) : refused));
  handle('sync:leave', (...a) => (fromSettings(a.at(-1)) ? sync.leave() : refused));
  // The island's settings card (as the Mac's): the code goes by the clipboard and never reaches the
  // page. Made: copied for you to paste on the other computer; 貼上: taken from the clipboard.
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
  sync.on('took', ({ losing }) => windows.broadcast('fx', { type: 'toast', text: losing ? '🔄 另一台電腦的進度比較新，換成那一份了' : '🔄 已同步另一台電腦的進度' }));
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
  handle('room:set', (room) => store.setRoom(room));
  handle('room:resize', (size) => windows.resizeRoom(size.width, size.height, size.drawerH || 0));
  handle('gacha:pull', (count) => progress.pull(count === 10 ? 10 : 1));
  handle('coins:spend', (amount) => progress.spend(amount));
  // Every change to the characters is made on a copy, then saved and sent to every window in one
  // go. `change` returns null when there was nothing to change or { error } to refuse; anything
  // else is the answer, given once the change is saved.
  const editCharacters = (change) => {
    const chars = JSON.parse(JSON.stringify(store.settings.characters));
    const out = change(chars);
    if (out === null || out?.error) return out ?? undefined;
    store.updateSettings({ characters: chars });
    return out;
  };
  const removeResident = (id) => editCharacters((chars) => { chars.residents = (chars.residents || []).filter((x) => x.id !== id); });
  const equip = ({ target, skin, accessory }) => editCharacters((chars) => {
    let slot;
    if (target === 'user' || target === 'ai') slot = chars[target];
    else if (target.startsWith('resident:')) slot = (chars.residents || []).find((r) => r.id === target.slice(9));
    else if (target.startsWith('project:')) {
      // Folder names are anything: 'constructor' must not find Object's own, '__proto__' can't be a key.
      const name = target.slice(8);
      if (name === '__proto__') return null;
      if (!Object.hasOwn(chars.projects, name)) chars.projects[name] = { ...chars.ai };
      slot = chars.projects[name];
    }
    if (!slot) return null;
    if (skin !== undefined) slot.skin = skin;
    if (accessory !== undefined) slot.accessory = accessory;
  });
  handle('equip', equip);
  // Residents: invite one in (a starter look; change it like any other character), rename, see them out.
  handle('resident:add', (arg) => editCharacters((chars) => {
    const { name, skin } = typeof arg === 'object' && arg ? arg : { name: arg };
    chars.residents ??= [];
    if (chars.residents.length >= MAX_RESIDENTS) return { error: `房間最多住 ${MAX_RESIDENTS} 位居民` };
    const id = Date.now().toString(36);
    const n = String(name || '').trim().slice(0, 12) || `居民 ${chars.residents.length + 1}`;
    // A resident with a secret name arrives as that character, and it joins the collection.
    const secret = require('../shared/catalog').secretSkin(name); // the whole name, before it was cut to 12
    if (secret) unlockSecret(secret);
    chars.residents.push({ id, name: n, skin: secret || (typeof skin === 'string' ? skin.slice(0, 40) : 'office'), accessory: null });
    return { id };
  }));
  handle('resident:rename', ({ id, name }) => editCharacters((chars) => {
    const r = (chars.residents || []).find((x) => x.id === id);
    if (!r) return null;
    r.name = String(name || '').trim().slice(0, 12) || r.name;
  }));
  handle('resident:remove', (id) => removeResident(id));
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
  handle('custom:remove', (id) => editCharacters((chars) => { chars.customs = (chars.customs || []).filter((x) => x.id !== id); }));
  // Drawn characters, and friends who arrived on a character card.
  const saveDrawing = ({ id, name, art, recipe, friend }) => editCharacters((chars) => {
    chars.drawings ??= [];
    const entry = { name: String(name || '').trim().slice(0, 12) || (friend ? '新朋友' : '我畫的角色') };
    const cleanArt = {};
    for (const k of ['base', 'walk', 'work', 'sleep', 'happy']) {
      const a = art?.[k];
      if (a && typeof a.px === 'string' && a.px.length <= 6000 && /^[0-9.a-zA-Z]*$/.test(a.px)
        && Array.isArray(a.pal) && a.pal.length <= 52 && a.pal.every((c) => /^#[0-9a-f]{6}$/i.test(c))) cleanArt[k] = { pal: a.pal, px: a.px, ...(a.w === Sprites.ART.W ? { w: a.w } : {}) };
    }
    if (cleanArt.base) entry.art = cleanArt;
    else if (recipe) entry.recipe = cleanRecipe(recipe);
    else return { error: '這張圖是空的' };
    let m = id && chars.drawings.find((x) => x.id === id);
    if (m) {
      delete m.art;
      delete m.recipe;
      Object.assign(m, entry);
    } else {
      const mine = chars.drawings.filter((x) => !!x.friend === !!friend).length;
      if (!friend && mine >= 12) return { error: '最多畫 12 個角色，先刪掉一個吧' };
      if (friend && mine >= 40) return { error: '朋友圖鑑滿了（40 位），先送走一位吧' };
      m = { id: Date.now().toString(36), ...entry, ...(friend ? { friend: true } : {}) };
      chars.drawings.push(m);
    }
    return { id: m.id };
  });
  handle('drawing:save', saveDrawing);
  handle('drawing:remove', (id) => editCharacters((chars) => { chars.drawings = (chars.drawings || []).filter((x) => x.id !== id); }));
  // A picture to keep (a card, the weekly card): into Pictures\Deskmates, then shown there.
  const savePicture = (fileName, dataUrl) => {
    const dir = path.join(app.getPath('pictures'), 'Deskmates');
    fs.mkdirSync(dir, { recursive: true });
    const file = path.join(dir, `${fileName}-${Date.now() % 100000}.png`);
    fs.writeFileSync(file, Buffer.from(String(dataUrl).split(',')[1], 'base64'));
    shell.showItemInFolder(file);
    return file;
  };
  handle('card:save', ({ dataUrl, name, kind }) => {
    // Names come from cards too: nothing a file name can't hold, control characters included.
    const safe = String(name || '角色').replace(/[\\/:*?"<>|\u0000-\u001f]/g, '').trim().slice(0, 12) || '角色';
    return savePicture(`${safe}-${kind === 'room' ? '房間卡' : '角色卡'}`, dataUrl);
  });
  handle('project:forget', (name) => editCharacters((chars) => { delete chars.projects[name]; }));
  handle('chest:open', (id) => fx.openChest(id));
  handle('focus:start', () => focus.start());
  handle('focus:stop', () => focus.stop());
  handle('focus:toggle', () => (focus.state ? focus.stop() : focus.start()));
  handle('hooks:install', () => hooks.install());
  handle('hooks:uninstall', () => hooks.uninstall());
  handle('agents:set', (agent, on) => agentHooks.set(String(agent), !!on));
  handle('assets:reload', () => {
    assets = loadCustomAssets();
    assetsRev += 1;
    actors.customSkins = new Set(assets.characters.map((c) => c.id));
    windows.broadcast('assets', assets);
    actors.changed();
    return assets;
  });
  handle('assets:open-folder', () => openCustomFolder());
  handle('demo', () => ctx.runDemo());
  handle('autostart:get', () => app.getLoginItemSettings(loginItemOptions()).openAtLogin);
  handle('autostart:set', (on) => app.setLoginItemSettings({ openAtLogin: !!on, ...loginItemOptions() }));
  handle('actors:clear', () => actors.clearAll());
  handle('actors:regroup', () => windows.broadcast('command', { type: 'regroup' }));
  handle('share:save', (dataUrl) => savePicture(`deskmates-${dayKey()}`, dataUrl));
  handle('share:copy', async (dataUrl) => {
    // Electron 44's clipboard only has the promise API (write with ClipboardItems); older ones writeImage.
    if (clipboard.writeImage) clipboard.writeImage(nativeImage.createFromDataURL(dataUrl));
    else {
      const png = nativeImage.createFromDataURL(dataUrl).toPNG();
      await clipboard.write([new ClipboardItem({ 'image/png': new Blob([png], { type: 'image/png' }) })]);
    }
    return true;
  });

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
  // The AI card's "＋ 終端": a new Windows Terminal (or a plain console without it).
  handle('settings:reveal', () => shell.showItemInFolder(store.file));
  // A row on the card's AI element: bring that session's window forward (Mac: IslandController.focus).
  handle('ai:focus', (_e, id) => {
    const a = actors.map.get(String(id));
    return !!a?.pid && sessionWindow.focusSession(a.pid);
  });
  // 開新終端 (Mac: NewTerminal, a full-screen Ghostty in a new Space on that display): a new Windows
  // Terminal window, maximized on the display asked for; cmd when there is no Windows Terminal.
  handle('isle:displays', () => screen.getAllDisplays().map((d) => ({ id: d.id, internal: !!d.internal })));
  handle('isle:terminal', (_e, displayId) => {
    const { spawn } = require('child_process');
    const run = (cmd, args) => {
      const p = spawn(cmd, args, { detached: true, stdio: 'ignore', windowsHide: false });
      p.unref();
      return p;
    };
    const d = screen.getAllDisplays().find((x) => x.id === displayId);
    // --pos takes physical pixels; any point inside that display's work area picks it, then -M fills it.
    const at = d && screen.dipToScreenPoint({ x: d.workArea.x + 60, y: d.workArea.y + 60 });
    const args = at ? ['-w', 'new', '--pos', `${Math.round(at.x)},${Math.round(at.y)}`, '-M'] : ['-w', 'new'];
    run('wt.exe', args).on('error', () => run('cmd.exe', ['/c', 'start', 'cmd.exe']));
  });

  // Island elements with a main-process side of their own (src/main/<name>.js setup()).
  const moduleCtx = { ipcMain, handle, broadcast: (c, d) => windows.broadcast(c, d), app, store, windows, note };
  const islandModules = [];
  for (const name of ['git', 'media', 'tray', 'shot', 'wallpaper', 'room-window']) {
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
  // The room's "switch to the strip" button; in island mode it puts the room back in the notch.
  ipcMain.on('room:hide', () => (windows.island ? windows.toggleIslandRoom(false) : store.updateSettings({ mode: 'strip' })));
  ipcMain.on('room:drag', (_e, on) => windows.dragRoom(!!on));
  ipcMain.on('actor:pat', (_e, id) => {
    const a = actors.map.get(id);
    if (!a) return;
    actors.say(a, ['❤️', '嘿嘿', '好舒服～', '再摸一下！'][Math.floor(Math.random() * 4)], 1500);
    windows.broadcast('fx', { type: 'heart', actorId: id });
  });
  ipcMain.on('actor:menu', (e, id) => {
    const a = actors.map.get(id);
    if (!a) return;
    const items = [{ label: a.name || 'Deskmate', enabled: false }, { type: 'separator' }];
    if (isFolder(a.cwd)) items.push({ label: '開啟專案資料夾', click: () => shell.openPath(a.cwd) });
    const equip = a.kind === 'user' ? 'equip:user' : a.kind === 'resident' ? `equip:${a.id}` : `equip:project:${a.name}`;
    items.push({ label: '換角色…', click: () => windows.openGuild(equip) });
    if (a.kind === 'user' && windows.island) {
      // Island mode keeps to the essentials: no pomodoro there.
    } else if (a.kind === 'user') {
      items.push(focus.state ? { label: '🍅 停止番茄鐘', click: () => focus.stop() } : { label: '🍅 開始專注', click: () => focus.start() });
    } else if (a.kind === 'resident') {
      items.push({ label: '請他搬走', click: () => removeResident(a.id.slice('resident:'.length)) });
    } else {
      items.push({ label: '叫他下班', click: () => actors.remove(id) });
    }
    Menu.buildFromTemplate(items).popup({ window: BrowserWindow.fromWebContents(e.sender) });
  });

  const modeArg = process.argv.find((arg) => /^--mode=(room|strip|island)$/.test(arg));
  if (modeArg) store.updateSettings({ mode: modeArg.slice(7) });
  windows.applyMode();
  if (testMode) setTimeout(() => windows.broadcast('fx', { type: 'toast', text: '🧪 測試模式：金幣無限、全部解鎖（玩的是存檔副本）' }), 2500);
  handle('app:quit', () => app.quit());
  if (process.platform === 'win32') {
    trayIcon(windows, store);
    updater = require('./updater').setupUpdater({ note, onReady: updateReady });
  }
  screen.on('display-metrics-changed', () => windows.placeStrip());
  screen.on('display-added', () => windows.placeStrip());
  screen.on('display-removed', () => windows.placeStrip());

  if (process.argv.includes('--demo')) setTimeout(() => ctx.runDemo(), 1500);
  if (process.argv.includes('--showreel') && process.platform === 'win32') {
    require('./showreel').runShowreel({ windows, store, actors, progress, focus, note, dispatch: (p) => dispatchClaude(p, { demo: true }), agent: (name, event, p) => dispatchAgent(name, event, p, null, true) });
  }
  for (const arg of process.argv) {
    const m = /^--open=(settings|guild)$/.exec(arg);
    if (m) m[1] === 'settings' ? windows.openSettings() : windows.openGuild();
  }
}

// Windows: an icon in the notification area (the windows have no taskbar button). Clicked, the
// settings; right-clicked, a small menu.
let tray = null;
let updater = null; // updater.js: a newer version downloaded and waiting
let trayLang = (zh) => zh;
function trayIcon(windows, store) {
  if (tray) return;
  const L = trayLang = (zh, en) => ((store.settings.language && store.settings.language !== 'system' ? store.settings.language : systemLang()) === 'zh' ? zh : en);
  tray = new Tray(require('./icon').buildIcon(16));
  tray.setToolTip('Deskmates');
  tray.on('click', () => windows.openSettings());
  const menu = () => Menu.buildFromTemplate([
    { label: L('設定', 'Settings'), click: () => windows.openSettings() },
    { label: L('夥伴手冊', 'Handbook'), click: () => windows.openGuild() },
    { type: 'separator' },
    ...(updater?.ready() ? [{ label: L(`重新啟動，更新到 ${updater.ready()}`, `Restart to update to ${updater.ready()}`), click: () => updater.install() }] : []),
    { label: L('結束 Deskmates', 'Quit Deskmates'), click: () => app.quit() },
  ]);
  tray.on('right-click', () => tray.popUpContextMenu(menu()));
}

// A newer version is downloaded: the tray's icon says so once; it goes in when Deskmates quits, or
// now from the tray menu.
function updateReady(version) {
  if (!tray) return;
  tray.setToolTip(`Deskmates · ${trayLang(`${version} 已下載，結束時更新`, `${version} downloaded, updates on quit`)}`);
  try {
    tray.displayBalloon({
      title: trayLang(`Deskmates ${version} 已經下載好`, `Deskmates ${version} is ready`),
      content: trayLang('結束 Deskmates 時會自動更新；也可以在這個圖示按右鍵，馬上重新啟動更新。', 'It goes in when Deskmates quits, or right-click this icon to restart into it now.'),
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
