// The shortcuts block's rules: what settings.island.shortcuts may hold, how the icons are laid out and
// where one being dragged goes. A copy of the Mac's (mac/Sources/Deskmates/Card/Shortcuts.swift, enum
// Shortcuts); scripts/shortcuts.test.js holds the same cases as its tests.
// Loaded by the main process (require) and by the island (<script>, exposes window.Shortcuts).
//
// An entry is the path of an app, a file or a folder (the home folder written ~, so the same settings
// read on another computer), or a terminal: 'terminal:wt' names one, plain 'terminal' is the first one
// installed.
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory();
  else root.Shortcuts = factory();
})(typeof self !== 'undefined' ? self : this, () => {
  const TERMINAL = 'terminal';
  // The terminals known on Windows (main/terminals.js), in the order plain 'terminal' tries them. Windows
  // Terminal first: it is what the island's terminal button always opened. What Windows brings itself last.
  const TERMINALS = ['wt', 'wezterm', 'alacritty', 'warp', 'gitbash', 'pwsh', 'powershell', 'cmd'];
  // Nothing saved yet: someone from before this block, whose terminal button was on the AI one. A first
  // run starts empty instead (main/store.js).
  const STANDARD = [TERMINAL];
  const GAP = 6, CELL_MIN = 54, CELL_H = 52;
  const BIG_FROM = 480, BIG_W = 88, BIG_H = 92; // one row in a wide block: as large as the tray's

  const isTerminal = (item) => item === TERMINAL || String(item).startsWith(`${TERMINAL}:`);
  // Which terminal an entry is, of the ones installed; null when it isn't there (kept, not shown).
  function which(item, installed) {
    if (!isTerminal(item)) return null;
    const id = item.slice(TERMINAL.length + 1);
    if (!id) return installed[0] ?? null;
    return installed.includes(id) ? id : null;
  }

  // C:\..., \\server\share\... or ~\...: whole paths only, so nothing depends on the folder we run in.
  const isPath = (s) => /^(?:[a-z]:[\\/]|\\\\[^\\/?.]|~[\\/])/i.test(s) && !/[\0-\x1f]/.test(s);
  const known = (s) => typeof s === 'string' && (s === TERMINAL || (isTerminal(s) ? TERMINALS.includes(s.slice(TERMINAL.length + 1)) : isPath(s)));
  // Written by hand, or by a newer version: what isn't known and what is there twice (Windows doesn't
  // tell upper from lower case) is left out.
  function clean(list) {
    const seen = new Set();
    return (Array.isArray(list) ? list : []).filter((s) => {
      if (!known(s) || seen.has(s.toLowerCase())) return false;
      seen.add(s.toLowerCase());
      return true;
    });
  }
  const listOf = (island) => clean(Array.isArray(island?.shortcuts) ? island.shortcuts : STANDARD);

  const slashes = (p) => p.replace(/\//g, '\\');
  // As it is saved: the home folder as ~, no slash at the end (but D:\ keeps its own).
  function key(path, home) {
    const p = slashes(path).replace(/([^\\:])\\+$/, '$1');
    const h = slashes(home || '').replace(/\\+$/, '');
    return h && p.toLowerCase().startsWith(`${h.toLowerCase()}\\`) ? `~${p.slice(h.length)}` : p;
  }
  const pathOf = (item, home) => (/^~[\\/]/.test(item) ? slashes(home).replace(/\\+$/, '') + slashes(item.slice(1)) : item);
  // The ones dropped in go last; one already there isn't added again.
  const adding = (paths, list, home) => clean([...list, ...paths.filter((p) => typeof p === 'string' && isPath(p)).map((p) => key(p, home))]);
  // A list as the page wants it saved (put in another order, one taken off, a terminal added): never a
  // path that wasn't there.
  function allowed(want, have) {
    const old = new Set(have.map((s) => s.toLowerCase()));
    return clean(want).filter((s) => isTerminal(s) || old.has(s.toLowerCase()));
  }

  const ext = (p) => (/\.([^.\\/]+)$/.exec(p)?.[1] || '').toLowerCase();
  // An app: an .exe, or a shortcut to one. link: what a .lnk points at ({ target }), null when it can't be
  // read. A shortcut to a Microsoft Store app has no file behind it, so no target: an app too.
  const isApp = (path, link) => ext(path) === 'exe' || (ext(path) === 'lnk' && !!link && (!link.target || ext(link.target) === 'exe'));
  // While something is dragged the page is told only the kinds, not the names: an .exe has one of its own,
  // a shortcut or a folder has none.
  const EXE = /^application\/(?:x-msdownload|x-msdos-program|x-dosexec|x-ms-shortcut|vnd\.microsoft\.portable-executable)$/i;
  const looksLikeApps = (types) => types.length > 0 && types.every((t) => EXE.test(t));

  // What Explorer calls it: a shortcut without .lnk and without what Windows adds when it makes one.
  function nameOf(item) {
    const p = item.replace(/[\\/]+$/, '');
    const base = p.split(/[\\/]/).pop();
    if (/^[a-z]:$/i.test(base)) return `${base}\\`;
    if (ext(base) === 'lnk') return base.slice(0, -4).replace(/ - (?:Shortcut|捷徑)(?: \(\d+\))?$/i, '') || base;
    return ['exe', 'url'].includes(ext(base)) ? base.slice(0, -4) || base : base;
  }

  // A name inside a Chinese sentence: a space where it meets the characters round it with a letter.
  const among = (name) => `${/^[!-~]/.test(name) ? ' ' : ''}${name}${/[!-~]$/.test(name) ? ' ' : ''}`;

  // ---- Laying them out ------------------------------------------------------------------------

  const columns = (width) => Math.max(1, Math.floor((width + GAP) / (CELL_MIN + GAP)));
  // width: inside the block; count: how many cells. Wide, and one row holds them all: large.
  function grid(width, count) {
    const big = width >= BIG_FROM && count * (BIG_W + GAP) <= width + GAP;
    const cols = big ? Math.max(1, count) : columns(width);
    return { big, cols, w: big ? BIG_W : (width - GAP * (cols - 1)) / cols, h: big ? BIG_H : CELL_H };
  }

  // The order while `item` is dragged: of every place it could take, the one whose cell is nearest the
  // hand. at: the column and row the hand has it over, fractions and all. span: how many cells an entry
  // takes (a terminal one a display).
  function order(list, item, at, cols, span = () => 1) {
    const rest = list.filter((s) => s !== item);
    if (rest.length === list.length) return list;
    let best = list, far = Infinity, before = 0;
    for (let k = 0; k <= rest.length; k++) {
      const d = Math.hypot((before % cols) - at.x, Math.floor(before / cols) - at.y);
      if (d < far - 0.001) {
        far = d;
        best = [...rest.slice(0, k), item, ...rest.slice(k)];
      }
      if (k < rest.length) before += span(rest[k]);
    }
    return best;
  }

  // The entries there is something to show for: a terminal that isn't installed waits in the settings,
  // and the same terminal twice ('terminal' and by its name) is one button.
  function shown(list, installed) {
    const terms = new Set();
    return list.filter((s) => {
      if (!isTerminal(s)) return true;
      const id = which(s, installed);
      if (!id || terms.has(id)) return false;
      terms.add(id);
      return true;
    });
  }
  // After dragging: the ones that weren't shown stay in the settings, last.
  const reordered = (now, list) => [...now, ...list.filter((s) => !now.includes(s))];

  // The displays left to right, as they stand on the desk. n: which of several external ones, 0 when there
  // is only one (a desktop computer often has two, which would look and be called the same).
  function displays(all) {
    const list = [...all].sort((a, b) => (a.x || 0) - (b.x || 0) || (a.y || 0) - (b.y || 0));
    const outer = list.filter((d) => !d.internal);
    return list.map((d) => ({ id: d.id, internal: !!d.internal, name: d.name || '', n: !d.internal && outer.length > 1 ? outer.indexOf(d) + 1 : 0 }));
  }

  return {
    TERMINAL, TERMINALS, STANDARD, GAP, isTerminal, which, isPath, clean, listOf, key, pathOf, adding, allowed,
    ext, isApp, looksLikeApps, nameOf, among, columns, grid, order, shown, reordered, displays,
  };
});
