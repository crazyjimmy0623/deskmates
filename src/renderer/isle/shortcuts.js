// The island's shortcuts block (mac/Sources/Deskmates/Card/Shortcuts.swift ShortcutsView): the apps, files
// and folders you use, a click opens one. Let go of something on the block and it is added; an app may be
// let go anywhere on the card but the tray. ＋ picks one, or adds a terminal (one button a display). Drag
// one to put it elsewhere, the others make room; ✕ or a right click takes it off (only the shortcut goes).
// The rules are in shared/shortcuts.js; pictures, opening and the menus in main/shortcuts.js.
(function () {
  const d = window.desk;
  const R = window.Shortcuts;
  const S = 'fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round"';
  const ICONS = {
    // plus.square.dashed
    scAdd: `<rect x="3.4" y="3.4" width="17.2" height="17.2" rx="4.4" ${S} stroke-width="1.8" stroke-dasharray="3.4 2.9"/><path d="M12 8.2v7.6M8.2 12h7.6" ${S} stroke-width="1.8"/>`,
    // arrow.down.circle.fill
    scDrop: '<path fill-rule="evenodd" d="M12 2a10 10 0 1 1 0 20a10 10 0 1 1 0-20zM10.9 6.4v7.5l-2.8-2.8-1.5 1.5 5.4 5.4 5.4-5.4-1.5-1.5-2.8 2.8V6.4z"/>',
    // doc: a file whose picture is gone with it
    scFile: `<path d="M6.4 2.8h7L19 8.4v10.8a2 2 0 0 1-2 2H6.4a2 2 0 0 1-2-2V4.8a2 2 0 0 1 2-2z" ${S} stroke-width="1.6"/><path d="M13.2 3v5.6H19" ${S} stroke-width="1.6"/>`,
  };
  const START = 10; // px before a press is a drag: a click with a slip of the hand still opens
  const TAB_WAIT = 220; // files held on a tab this long turn to its page (Lift.dwellTime)

  let K = null; // the island's kit, from the first make()
  let state = { looks: {}, terminals: [], displays: [] }; // main's state()
  let ver = 0;
  let near = false; // files are being dragged over the card
  let over = false; // letting go now makes a shortcut
  let apps = false; // what is dragged is apps, as far as can be told
  let drag = null; // { item, order, dx, dy }: one held by the mouse, over the place it would take
  let dragged = false; // this press became a drag: its release is not a click
  const live = new Set();

  const take = (s) => {
    if (!s || !s.looks) return;
    state = s;
    ver++;
  };
  d.on('shortcuts', take);
  d.invoke('shortcuts:get').then(take).catch(() => {});

  const island = () => K?.settings()?.island || {};
  const saved = () => (state.hidden ? [] : R.listOf(island()));
  const list = () => R.shown(saved(), state.terminals.map((t) => t.id));
  // Shown at once, as main will have it: its answer takes a moment to come round.
  const save = (next) => {
    const s = K.settings();
    if (s) s.island = { ...s.island, shortcuts: next };
    d.invoke('shortcuts:save', next).catch(() => {});
  };
  const remove = (item) => save(saved().filter((i) => i !== item));

  // Nothing known about the displays yet: one.
  const displays = () => (state.displays.length ? state.displays : [{ id: 0, internal: false, name: '', n: 0 }]);
  const span = (item) => (R.isTerminal(item) ? displays().length : 1);
  // What is drawn: a cell for each, a terminal's one for each display.
  const cellsOf = (order) => order.flatMap((item) => {
    if (!R.isTerminal(item)) return [{ k: item, item }];
    const t = state.terminals.find((x) => x.id === R.which(item, state.terminals.map((y) => y.id)));
    return t ? displays().map((s) => ({ k: `${item}#${s.id}`, item, term: t, on: s })) : [];
  });

  // ---- Files dragged in from other windows ----------------------------------------------------
  // tray.js listens for them too, and asks here (IsleShortcuts) what is for this block.

  const hasFiles = (e) => [...(e.dataTransfer?.types || [])].includes('Files');
  const kinds = (e) => [...(e.dataTransfer?.items || [])].filter((i) => i.kind === 'file').map((i) => i.type);
  const plateIn = (e, sel) => !!e.target?.closest?.(sel);
  const myPage = () => document.querySelector('.plate.shortcuts')?.closest('.page')?.dataset.id || null;
  let quiet = 0;
  let tab = null, tabTimer = 0;
  const offTab = () => { clearTimeout(tabTimer); tab = null; };
  const leave = () => {
    clearTimeout(quiet);
    offTab();
    near = over = false;
  };
  const hover = (e) => {
    if (!hasFiles(e)) return;
    near = true;
    over = plateIn(e, '.plate.shortcuts') || (apps && !plateIn(e, '.tray-wrap'));
    // Dropped or taken away without a word (the card folded under it): not lit for ever.
    clearTimeout(quiet);
    quiet = setTimeout(leave, 3000);
    const t = e.target?.closest?.('.tabs .tab[data-p]')?.dataset.p;
    if (t === tab) return;
    offTab();
    if (!t || t === 'settings' || !K) return;
    tab = t;
    tabTimer = setTimeout(() => { if (K.page() !== t) K.go(t); }, TAB_WAIT);
  };
  document.addEventListener('dragenter', hover);
  document.addEventListener('dragover', hover);
  document.addEventListener('dragleave', (e) => { if (hasFiles(e) && !e.relatedTarget) leave(); });
  document.addEventListener('drop', leave);

  window.IsleShortcuts = {
    // Files came over the card: whether this block says which page is shown (else the tray does). Apps:
    // its own page. Something without a kind (a shortcut to an app, a folder) while its page is shown: stay.
    entering(e) {
      const mine = myPage(), what = kinds(e);
      apps = !!mine && R.looksLikeApps(what);
      if (!mine || !K) return false;
      if (apps) { K.show(mine); return true; }
      return K.isOpen() && K.page() === mine && what.some((t) => !t);
    },
    over: (e) => plateIn(e, '.plate.shortcuts'),
    // Let go on the card: whether it became shortcuts. On this block everything does, elsewhere only apps.
    async drop(e, paths) {
      const mine = myPage();
      if (!mine || !paths.length) return false;
      const took = await d.invoke('shortcuts:drop', paths, plateIn(e, '.plate.shortcuts')).catch(() => false);
      if (took && K.isOpen()) K.show(mine);
      return took;
    },
  };

  // ---- The block ------------------------------------------------------------------------------

  function make(w, kit) {
    if (!K) kit.addIcons(ICONS);
    K = kit;
    const { ic, esc } = kit;
    const el = kit.plate('shortcuts', w);
    el.innerHTML = `<div class="sc-head">${ic('grid')}<span class="sc-say"></span><span class="act term sc-plus">${ic('plus')}</span></div>`
      + '<div class="sc-zone"><div class="sc-drop"><svg class="dash"><rect/></svg><i></i></div><div class="sc-grid"><div class="sc-in"></div></div></div>';
    const zone = el.querySelector('.sc-zone');
    const drop = el.querySelector('.sc-drop');
    const box = el.querySelector('.sc-grid');
    const inner = el.querySelector('.sc-in');
    const words = el.querySelector('.sc-say');
    const plus = el.querySelector('.sc-plus');
    const nodes = new Map(); // cell -> its element
    let width = Math.floor(w) - 32;
    let g = R.grid(width, 1);
    let first = true;
    let key = '';
    const editing = () => !!el.closest('.editing');

    // A word in the title's place, while the card is open and you are looking at the block.
    let sayTimer = 0;
    const say = (text) => {
      words.textContent = words.title = text;
      words.classList.add('on');
      clearTimeout(sayTimer);
      sayTimer = setTimeout(() => words.classList.remove('on'), 4000);
    };

    const nameOf = (c) => (c.term ? c.term.name : state.looks[c.item]?.name || R.nameOf(c.item));
    const tip = (c) => {
      const L = kit.L, name = nameOf(c), zh = R.among(name);
      if (!c.term) return state.looks[c.item]?.missing ? L(`找不到「${name}」了`, `“${name}” is gone`) : name;
      if (displays().length < 2) return L(`開新的${zh}視窗，放到最大`, `New ${name} window, maximized`);
      const n = c.on.n ? ` ${c.on.n}` : '', model = c.on.name;
      const where = c.on.internal ? [L('內建', 'built-in'), ''] : [L(`外接${n}`, `external${n}`), model && n ? L(`（${model}）`, ` (${model})`) : ''];
      return L(`在${where[0]}螢幕${where[1]}開新的${zh}視窗，放到最大`, `New ${name} window, maximized, on the ${where[0]} display${where[1]}`);
    };
    // A terminal's little mark: which display it opens on; with one display ＋ (so it isn't taken for a
    // shortcut to the app itself).
    const badge = (c) => (displays().length < 2 ? ic('plus') : c.on.n ? String(c.on.n) : ic(c.on.internal ? 'laptop' : 'display'));

    function fill(n, c) {
      const look = state.looks[c.item];
      // An app is known by its picture (its name is in the tooltip); files and folders all look alike.
      const named = !c.term && !(look ? look.app : ['exe', 'lnk'].includes(R.ext(c.item)));
      const icon = (c.term ? c.term.icon : look?.icon) || '';
      const k = JSON.stringify([nameOf(c), named, !!look?.missing, c.term ? badge(c) : '', tip(c), icon.length, icon.slice(-24)]);
      if (n.dataset.key === k) return;
      n.dataset.key = k;
      n.classList.toggle('named', named);
      n.classList.toggle('gone', !!look?.missing);
      n.title = tip(c);
      n.setAttribute('aria-label', nameOf(c));
      const pic = n.querySelector('.pic');
      pic.innerHTML = (icon ? `<img src="${esc(icon)}" alt="" draggable="false">` : c.term ? ic('terminal') : look ? ic('scFile') : '') + (c.term ? `<b>${badge(c)}</b>` : '');
      n.querySelector('.name').textContent = named ? nameOf(c) : '';
    }

    function draw() {
      const now = list();
      const order = drag?.order || now;
      const cells = cellsOf(order);
      g = R.grid(width, cells.length);
      const empty = !now.length, target = empty || near;
      drop.classList.toggle('on', target);
      drop.classList.toggle('lit', over);
      box.classList.toggle('on', !target);
      box.classList.toggle('big', g.big);
      box.classList.toggle('moving', !!drag);
      const mark = over ? 'scDrop' : 'scAdd';
      if (drop.dataset.mark !== mark) { drop.dataset.mark = mark; drop.querySelector('i').innerHTML = ic(mark); }
      drop.title = kit.L('把常用的 App 拖到這裡，點一下就打開', 'Drag apps you use here, then click to open them');
      plus.title = kit.L('加一個捷徑', 'Add a shortcut');
      el.querySelector('.sc-head > svg').setAttribute('aria-label', kit.L('捷徑', 'Shortcuts'));

      for (const [k, n] of nodes) if (!cells.some((c) => c.k === k)) { n.remove(); nodes.delete(k); }
      cells.forEach((c, i) => {
        let n = nodes.get(c.k);
        const fresh = !n;
        if (fresh) {
          n = document.createElement('div');
          n.className = 'sc-cell';
          n.innerHTML = `<div class="face"><div class="pic"></div><div class="name"></div></div><div class="x">${ic('xmark')}</div>`;
          n.querySelector('.x').title = kit.L('從捷徑拿掉', 'Remove from shortcuts');
          n.cell = c;
          if (!first) n.classList.add('pop');
          nodes.set(c.k, n);
          inner.append(n);
        }
        n.cell = c;
        fill(n, c);
        const mine = drag?.item === c.item;
        n.classList.toggle('mine', mine); // follows the hand itself, not gliding with the others
        n.style.width = `${g.w}px`;
        n.style.height = `${g.h}px`;
        n.style.translate = `${(i % g.cols) * (g.w + R.GAP) + (mine ? drag.dx : 0)}px ${Math.floor(i / g.cols) * (g.h + R.GAP) + (mine ? drag.dy : 0)}px`;
      });
      inner.style.height = `${Math.ceil(cells.length / g.cols) * (g.h + R.GAP) - R.GAP}px`;
      first = false;
    }

    // ---- The mouse ----

    const cellAt = (e) => e.target.closest?.('.sc-cell');
    box.addEventListener('click', (e) => {
      const n = cellAt(e);
      if (!n || editing() || dragged) return;
      const c = n.cell;
      if (e.target.closest('.x')) return remove(c.item);
      if (c.term) {
        kit.close();
        d.invoke('isle:terminal', c.on.id, c.term.id).catch(() => {});
      } else if (state.looks[c.item]?.missing) {
        say(kit.L(`找不到「${nameOf(c)}」了，按 ✕ 可以拿掉`, `“${nameOf(c)}” is gone. Press ✕ to remove it`));
        d.invoke('shortcuts:check').catch(() => {}); // back again meanwhile: the next click opens it
      } else {
        kit.close();
        d.invoke('shortcuts:open', c.item).catch(() => {});
      }
    });
    box.addEventListener('contextmenu', (e) => {
      const n = cellAt(e);
      if (!n || editing()) return;
      e.preventDefault();
      e.stopPropagation(); // not the card's own menu too
      d.invoke('shortcuts:menu', n.cell.item).catch(() => {});
    });
    const add = () => { if (!editing()) d.invoke('shortcuts:plus').catch(() => {}); };
    plus.addEventListener('click', add);
    drop.addEventListener('click', add);

    // Dragging one to another place: the others make room, the one in the hand follows it.
    let hold = null; // { item, x, y, from, id }
    const slot = (item, order) => {
      const n = order.slice(0, order.indexOf(item)).reduce((s, i) => s + span(i), 0);
      return { x: n % g.cols, y: Math.floor(n / g.cols) };
    };
    box.addEventListener('pointerdown', (e) => {
      const n = cellAt(e);
      dragged = false;
      hold = e.button === 0 && n && !editing() && !e.target.closest('.x') ? { item: n.cell.item, x: e.clientX, y: e.clientY, top: box.scrollTop, id: e.pointerId } : null;
    });
    box.addEventListener('pointermove', (e) => {
      if (!hold || e.pointerId !== hold.id) return;
      if (!(e.buttons & 1)) return letGo(); // let go where we couldn't hear it
      if (editing()) return letGo(); // held still long enough to arrange the card instead
      const dx = e.clientX - hold.x, dy = e.clientY - hold.y + box.scrollTop - hold.top;
      if (!drag) {
        if (Math.hypot(dx, dy) < START) return;
        dragged = true;
        try { box.setPointerCapture(e.pointerId); } catch { /* let go already */ }
      }
      const now = list();
      if (!now.includes(hold.item)) return letGo();
      const pw = g.w + R.GAP, ph = g.h + R.GAP;
      const from = slot(hold.item, now);
      const order = R.order(now, hold.item, { x: from.x + dx / pw, y: from.y + dy / ph }, g.cols, span);
      const to = slot(hold.item, order);
      drag = { item: hold.item, order, dx: dx - (to.x - from.x) * pw, dy: dy - (to.y - from.y) * ph };
      draw();
    });
    box.addEventListener('pointerup', (e) => {
      if (!hold || e.pointerId !== hold.id) return;
      const done = drag;
      letGo();
      if (!done) return;
      const was = saved(), next = R.reordered(done.order, was);
      if (JSON.stringify(next) !== JSON.stringify(was)) save(next);
      draw();
      setTimeout(() => { dragged = false; }, 0); // after the click this release may bring
    });
    // Put back where it was: the pointer was taken away, or the card folded half way.
    function letGo() {
      const id = hold?.id;
      hold = null;
      if (!drag) return;
      drag = null;
      try { box.releasePointerCapture(id); } catch { /* gone */ }
      draw();
    }
    box.addEventListener('pointercancel', letGo);

    // As wide as it is given, whoever gives it (the layout can change under it without building it again).
    const sizes = new ResizeObserver(() => {
      const now = zone.clientWidth;
      if (!now || now === width) return;
      width = now;
      draw();
    });
    sizes.observe(zone);

    const view = { draw };
    live.add(view);
    draw();
    let seen = 0;
    return {
      el,
      update(now) {
        if (now - seen > 400) d.invoke('shortcuts:check').catch(() => {}); // just shown
        seen = now;
        const k = [ver, near, over, kit.L('zh', 'en'), JSON.stringify(island().shortcuts)].join('|');
        if (k === key) return;
        key = k;
        draw();
      },
      // The card folded: a drag half way is forgotten (its release will not come).
      reset() {
        letGo();
        dragged = false;
        words.classList.remove('on');
      },
      destroy() {
        clearTimeout(sayTimer);
        sizes.disconnect();
        live.delete(view);
        if (hold) drag = null;
      },
    };
  }

  (window.IsleElements ||= {}).shortcuts = { make };
})();
