// The web demo runs the app's own main-process modules (src/main) in the page: the store, coins and
// recruiting, the characters, and the show-and-tell AI session. build.mjs puts their source where
// MODULES is; this file gives them the few Node things they ask for. The save is one localStorage item.
(() => {
  const KEY = 'deskmates-demo';

  class EventEmitter {
    on(name, fn) { ((this.$l ??= {})[name] ??= []).push(fn); return this; }
    once(name, fn) { const g = (...a) => { this.off(name, g); fn.apply(this, a); }; return this.on(name, g); }
    off(name, fn) { const l = this.$l?.[name]; if (l) this.$l[name] = l.filter((f) => f !== fn); return this; }
    removeListener(name, fn) { return this.off(name, fn); }
    emit(name, ...args) { const l = this.$l?.[name]; if (!l?.length) return false; for (const f of [...l]) f.apply(this, args); return true; }
  }

  const tail = (p, seps) => {
    const s = String(p).replace(/[\\/]+$/, '');
    return s.slice(Math.max(...seps.map((c) => s.lastIndexOf(c))) + 1);
  };
  const path = {
    win32: { basename: (p) => tail(p, ['\\', '/']) },
    posix: { basename: (p) => tail(p, ['/']) },
    basename: (p) => tail(p, ['/']),
    dirname: () => '',
    join: (...parts) => parts.filter(Boolean).join('/'),
  };
  // store.js reads and writes one file: here that file is the localStorage item.
  const fs = {
    readFileSync() {
      let text = null;
      try { text = localStorage.getItem(KEY); } catch { /* storage is off (a private window, an embed): play without a save */ }
      if (text == null) throw Object.assign(new Error('no save yet'), { code: 'ENOENT' });
      return text;
    },
    writeFileSync(_fd, text) { try { localStorage.setItem(KEY, text); } catch { /* full or off: this visit just isn't kept */ } },
    existsSync: () => false,
    mkdirSync() {}, openSync: () => 1, fsyncSync() {}, closeSync() {}, renameSync() {}, copyFileSync() {},
  };
  const given = {
    events: { EventEmitter }, path, fs,
    electron: { app: { getPath: () => '' } },
    '../shared/catalog': () => window.Catalog,
    '../shared/iso': () => window.Iso,
  };
  const proc = { platform: 'win32', env: {}, argv: [] };
  const soon = (fn, ...args) => setTimeout(fn, 0, ...args); // setImmediate

  const defs = {};
  const made = {};
  function need(name) {
    if (name in given) return typeof given[name] === 'function' ? given[name]() : given[name];
    const id = name.replace(/^\.\//, '');
    if (!defs[id]) throw new Error(`demo: ${name} is not in the bundle`);
    if (!made[id]) {
      made[id] = { exports: {} };
      defs[id](need, made[id], made[id].exports, proc, soon);
    }
    return made[id].exports;
  }

  /*MODULES*/

  window.DeskMain = { require: need, KEY };
})();
