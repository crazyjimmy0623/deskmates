// The web demo's stand-in for the app's main process (src/main/index.js): the same store, progress,
// actors and focus classes, wired the same way, answering the same channels the pages use. What needs
// the computer itself (windows, the foreground app, hooks, files) is left out: those channels answer
// nothing, so a page written for a newer app still loads.
(() => {
  if (window.__deskHub) return;
  const PURSE = 200; // a new visitor's coins: enough for a ten-pull and some furniture

  // The show-and-tell session speaks Chinese (demo.js); the English page hears this instead.
  const EN = {
    '幫我把玩家跳躍的手感調得更俐落一點': 'Make the player jump feel snappier',
    '研究一下 hook 文件': 'Look into the hook docs',
    '搜尋 hook 文件': 'Search the hook docs',
    '跑一下測試': 'Run the tests',
  };

  function start(lang) {
    const need = window.DeskMain.require;
    const { Store } = need('store');
    const { Progress } = need('progress');
    const { Actors, MAX_RESIDENTS } = need('actors');
    const { Fx } = need('fx');
    const { Focus } = need('focus');
    const { summarize } = need('summarize');
    const { runDemo } = need('demo');
    const { BUILT_IN } = need('app-map');

    const store = new Store();
    if (store.firstRun) store.progress.coins = PURSE;
    store.settings.language = lang;
    // Your own buddy's name tag, until you have named yourself: 你 or You, as the page speaks.
    if (['你', 'You'].includes(store.settings.userName)) store.settings.userName = lang === 'zh' ? '你' : 'You';
    const actors = new Actors(store);
    const progress = new Progress(store);
    const fx = new Fx(store, actors, progress);
    const focus = new Focus(store, actors, progress, () => lang === 'zh');

    // ---- Model → pages (JSON across the gap, as IPC copies what it carries) ----
    const subs = new Map();
    const cast = (channel, data) => {
      const list = subs.get(channel);
      if (!list?.size) return;
      const text = JSON.stringify(data);
      for (const fn of [...list]) {
        try { fn(text); } catch { list.delete(fn); } // a page that has gone away
      }
    };
    const on = (channel, fn) => {
      if (!subs.has(channel)) subs.set(channel, new Set());
      subs.get(channel).add(fn);
      return () => subs.get(channel).delete(fn);
    };
    const outward = (s) => { const { sync: _, ...rest } = s; return rest; };
    const real = (fn) => (a, ...rest) => { if (!a?.demo) fn(a, ...rest); };
    actors.on('change', (list) => cast('actors', list));
    actors.on('tool', real((a, ev) => progress.onTool(a, ev)));
    actors.on('turn', real((a) => progress.onTurn(a)));
    actors.on('failure', real(() => progress.onFailure()));
    actors.on('permission', real(() => progress.onPermission()));
    actors.on('helpers', real((a) => progress.onHelpers(a)));
    actors.on('active-minute', (station) => progress.onActiveMinute(station, !!focus.state));
    actors.on('talk', (from, to) => cast('fx', { type: 'talk', actorId: from.id, targetId: to.id, duration: 6000 }));
    progress.on('coins', (d) => cast('fx', { type: 'coins', ...d }));
    progress.on('toast', (t) => cast('fx', { type: 'toast', ...t }));
    fx.on('fx', (f) => cast('fx', f));
    focus.on('announce', (a) => cast('fx', { type: 'announce', ...a }));
    store.on('progress', () => cast('progress', progress.snapshot()));
    store.on('room', (room) => cast('room', room));
    store.on('settings', (s) => {
      cast('settings', outward(s));
      actors.updateUser();
      actors.syncResidents();
      actors.changed();
    });
    actors.updateUser();
    actors.syncResidents();

    // ---- Pages → model ----
    const editCharacters = (change) => {
      const chars = JSON.parse(JSON.stringify(store.settings.characters));
      const out = change(chars);
      if (out === null || out?.error) return out ?? undefined;
      store.updateSettings({ characters: chars });
      return out;
    };
    const equip = ({ target, skin, accessory } = {}) => editCharacters((chars) => {
      let slot;
      if (target === 'user' || target === 'ai') slot = chars[target];
      else if (String(target).startsWith('resident:')) slot = (chars.residents || []).find((r) => r.id === target.slice(9));
      if (!slot) return null;
      if (skin !== undefined) slot.skin = skin;
      if (accessory !== undefined) slot.accessory = accessory;
    });
    const addResident = (arg) => editCharacters((chars) => {
      const { name, skin } = typeof arg === 'object' && arg ? arg : { name: arg };
      chars.residents ??= [];
      if (chars.residents.length >= MAX_RESIDENTS) return { error: lang === 'zh' ? `房間最多住 ${MAX_RESIDENTS} 位居民` : `A room holds ${MAX_RESIDENTS} residents at most` };
      const id = `${Date.now().toString(36)}${chars.residents.length}`;
      const n = String(name || '').trim().slice(0, 12) || (lang === 'zh' ? `居民 ${chars.residents.length + 1}` : `Resident ${chars.residents.length + 1}`);
      chars.residents.push({ id, name: n, skin: typeof skin === 'string' ? skin.slice(0, 40) : 'office', accessory: null });
      return { id };
    });
    const notHere = () => ({ error: lang === 'zh' ? '網頁體驗版做不到這件事，下載後就可以' : 'The web demo can\'t do this. The app can.' });

    const playAI = () => runDemo((p) => {
      const q = { ...p };
      if (lang === 'en') {
        if (EN[q.prompt]) q.prompt = EN[q.prompt];
        if (q.tool_input && EN[q.tool_input.description]) q.tool_input = { ...q.tool_input, description: EN[q.tool_input.description] };
      }
      const ev = summarize(q);
      if (ev) actors.claude({ ...ev, demo: true });
    });

    const handlers = {
      init: () => ({
        settings: outward(store.settings), progress: progress.snapshot(), actors: actors.list(), room: store.room,
        assets: { characters: [], tiles: [] }, focus: focus.state, hooks: {}, agents: {}, version: 'web', port: 0, appMapBuiltIn: BUILT_IN,
        platform: 'win32', island: { limit: null }, power: { hasBattery: false, peripherals: [] }, systemLang: lang, settingsFile: '',
      }),
      'settings:set': (patch) => {
        const { sync: _, layoutVersion: __, mode: ___, language: ____, ...rest } = patch || {};
        return store.updateSettings(rest);
      },
      'room:set': (room) => store.setRoom(room),
      'gacha:pull': (count) => progress.pull(count === 10 ? 10 : 1),
      'coins:spend': (amount) => progress.spend(amount),
      equip,
      'resident:add': addResident,
      'resident:rename': ({ id, name } = {}) => editCharacters((chars) => {
        const r = (chars.residents || []).find((x) => x.id === id);
        if (!r) return null;
        r.name = String(name || '').trim().slice(0, 12) || r.name;
      }),
      'resident:remove': (id) => editCharacters((chars) => { chars.residents = (chars.residents || []).filter((x) => x.id !== id); }),
      'drawing:save': notHere,
      'custom:save': notHere,
      'card:save': notHere,
      'chest:open': (id) => fx.openChest(id),
      'focus:start': () => focus.start(),
      'focus:stop': () => focus.stop(),
      'focus:toggle': () => (focus.state ? focus.stop() : focus.start()),
      demo: playAI,
      'actors:clear': () => actors.clearAll(),
    };
    const signals = {
      'actor:pat': (id) => {
        const a = actors.map.get(id);
        if (a) actors.say(a, (lang === 'zh' ? ['❤️', '嘿嘿', '好舒服～', '再摸一下！'] : ['❤️', 'Hehe', 'That\'s nice', 'Again!'])[Math.floor(Math.random() * 4)], 1500);
      },
    };
    const call = (channel, ...args) => handlers[channel]?.(...args);

    addEventListener('pagehide', () => { if (!store.readOnly) store.flush(); });

    return {
      lang, store, progress, actors, call, on, playAI,
      // For a page in a frame: text in, text out.
      invoke: async (channel, argsText) => {
        const out = await call(channel, ...JSON.parse(argsText || '[]'));
        return out === undefined ? undefined : JSON.stringify(out);
      },
      send: (channel, argsText) => { signals[channel]?.(...JSON.parse(argsText || '[]')); },
      listen: (channel, cb) => on(channel, (text) => cb(JSON.parse(text))),
      // "You are in this program now" (the real app asks the system), or away from the keyboard.
      // No program: a name the app map doesn't know, so your buddy is simply about (an empty name
      // is one of the map's "ignore" entries, which would leave them doing what they were).
      use: (app) => { actors.setIdle(0); actors.setForeground(app || (lang === 'zh' ? '桌面' : 'Desktop')); },
      away: () => actors.setIdle((store.settings.idleMinutes || 5) * 60 + 1),
      // Start over: the save goes, and nothing that was about to be written comes back.
      reset: () => {
        clearTimeout(store.saveTimer);
        store.readOnly = true;
        try { localStorage.removeItem(window.DeskMain.KEY); } catch { /* nothing was kept anyway */ }
      },
    };
  }

  let hub = null;
  window.__deskHub = { start: (lang) => (hub ??= start(lang === 'zh' ? 'zh' : 'en')), get: () => hub };
})();
