/* global desk */
// The island's tray page: files kept for later (Watchers.swift TrayView) and, when the page is wide
// enough, the text copied lately beside it (Extras.swift ClipColumn). Files dragged onto the card go
// in (Island.swift drop); new screenshots come in by themselves (the main side, tray.js). Click a
// file to open it, drag it out to put it somewhere, right-click to show it in Explorer or take it out.
// Icons only, both of them: what each one is, it says in its tooltip.
(function () {
  const d = window.desk;
  // The SF Symbols this page uses that the island doesn't have, on its 24 grid.
  const S = 'fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round"';
  const ICONS = {
    // tray.and.arrow.down
    trayIn: `<path d="M12 2.8v9.4M8.3 8.7l3.7 3.7 3.7-3.7" ${S} stroke-width="1.9"/><path d="M3.4 13.6l2.1-5.2c.3-.7.9-1.1 1.6-1.1h.9M16 7.3h.9c.7 0 1.3.4 1.6 1.1l2.1 5.2v4.6c0 1.2-1 2.2-2.2 2.2H5.6c-1.2 0-2.2-1-2.2-2.2zM3.4 13.6h4.7a3.9 3.9 0 0 0 7.8 0h4.7" ${S} stroke-width="1.9"/>`,
    // arrow.down.circle.fill
    dropIn: '<path fill-rule="evenodd" d="M12 2a10 10 0 1 1 0 20a10 10 0 1 1 0-20zM10.9 6.4v7.5l-2.8-2.8-1.5 1.5 5.4 5.4 5.4-5.4-1.5-1.5-2.8 2.8V6.4z"/>',
    // doc.on.clipboard
    clipboard: `<path d="M8.6 20.6H6.2A2.2 2.2 0 0 1 4 18.4V6.4a2.2 2.2 0 0 1 2.2-2.2h8.2a2.2 2.2 0 0 1 2.2 2.2v1.5" ${S} stroke-width="1.7"/><rect x="7.4" y="2.4" width="5.8" height="3.6" rx="1.3"/><rect x="10.6" y="9.6" width="9.4" height="12" rx="1.9" ${S} stroke-width="1.7"/><path d="M13.3 13.8h4M13.3 17.2h4" ${S} stroke-width="1.5"/>`,
    // text.quote
    quote: `<path d="M3.2 5.5v13M7.6 6.6h13.2M7.6 12h13.2M7.6 17.4h8" ${S} stroke-width="2"/>`,
    // checkmark
    tick: `<path d="M5 12.8l4.4 4.4L19.2 7.2" ${S} stroke-width="2.4"/>`,
  };
  const VIDEO = /\.(mp4|webm|mov|m4v)$/i; // what the wallpaper page takes (wallpaper.js): those stay there

  let K = null; // the island's kit, from the first make()
  let files = []; // [{ path, name, icon }]
  let clips = []; // newest first
  let limit = 8; // clipboardHistory: 0 = off, and no column
  let copied = null; // the clip just clicked: a tick for 1.2 s
  let copiedTimer = 0;
  let target = false; // files are being dragged over the card
  let depth = 0;
  const live = new Set();
  const draw = () => live.forEach((v) => v.draw());
  const L = (zh, en) => (K ? K.L(zh, en) : zh);

  const takeClips = (c) => {
    if (!c) return;
    const had = limit > 0;
    clips = c.items || [];
    limit = c.limit ?? limit;
    // The column comes or goes: the page is laid out again.
    if (K && had !== limit > 0) K.refresh();
  };
  d.invoke('tray:get').then((s) => {
    files = s.items || [];
    takeClips(s.clips);
    draw();
  }).catch(() => {});
  d.on('tray', (s) => {
    files = s.items || [];
    draw();
  });
  d.on('clips', (c) => {
    takeClips(c);
    draw();
  });

  // ---- Files dragged onto the card (Island.swift drop) -----------------------------------

  const pathFor = (f) => {
    try {
      return d.pathFor?.(f) || d.pathForFile?.(f) || f.path || '';
    } catch {
      return '';
    }
  };
  const hasFiles = (e) => [...(e.dataTransfer?.types || [])].includes('Files');
  const trayPage = () => document.querySelector('.tray-wrap')?.closest('.page')?.dataset.id || null;
  // The page shown has the wallpaper and no tray: stay there, so a dropped video becomes a wallpaper.
  const toWallpaper = () => {
    const pg = document.querySelector('.page.on');
    if (!pg || pg.querySelector('.tray-wrap')) return false;
    return pg.dataset.id === 'wallpaper' || !!pg.querySelector('.plate.wall');
  };
  const showTray = () => {
    const id = trayPage();
    if (!id || !K) return;
    if (!toWallpaper() && K.page() !== id) K.show(id);
    else if (!K.isOpen()) K.show(K.page()); // onto the island with the card shut: it opens
  };
  const setTarget = (on) => {
    if (on === target) return;
    target = on;
    draw();
  };
  document.addEventListener('dragenter', (e) => {
    if (!hasFiles(e)) return;
    e.preventDefault();
    if (depth++ === 0) {
      setTarget(true);
      // Dragged onto the card while it shows another page: over to the tray (an app: to the shortcuts).
      if (!window.IsleShortcuts?.entering(e)) showTray();
    }
  });
  document.addEventListener('dragover', (e) => {
    if (!hasFiles(e)) return;
    e.preventDefault(); // or it can't be dropped here
    e.dataTransfer.dropEffect = 'copy';
    setTarget(!window.IsleShortcuts?.over(e)); // over the shortcuts, it becomes one of those
  });
  document.addEventListener('dragleave', (e) => {
    if (!hasFiles(e)) return;
    if (--depth <= 0) {
      depth = 0;
      setTarget(false);
    }
  });
  document.addEventListener('drop', (e) => {
    if (!hasFiles(e)) return;
    e.preventDefault();
    depth = 0;
    setTarget(false);
    const wall = toWallpaper();
    const paths = [...e.dataTransfer.files].map(pathFor).filter((p) => p && !(wall && VIDEO.test(p)));
    const keep = () => {
      if (!trayPage()) return;
      if (paths.length) d.invoke('tray:add', paths).catch(() => {});
      showTray();
    };
    // On the tray itself anything is kept; elsewhere apps become shortcuts (shortcuts.js).
    if (e.target.closest?.('.tray-wrap') || !window.IsleShortcuts) return keep();
    window.IsleShortcuts.drop(e, paths).then((took) => { if (!took) keep(); });
  });

  // ---- Lists that keep their rows: only new ones pop in (Motion.pop) -------------------

  function keyed(box, keys, make, fill, animate) {
    const old = box.nodes || new Map();
    const next = new Map();
    for (const [k, n] of old) if (!keys.includes(k)) n.remove();
    keys.forEach((k, i) => {
      let n = old.get(k);
      if (!n) {
        n = make(k);
        if (animate) n.classList.add('pop');
      }
      fill(n, k);
      next.set(k, n);
      if (box.children[i] !== n) box.insertBefore(n, box.children[i] || null);
    });
    box.nodes = next;
  }

  // ---- The element -------------------------------------------------------------------

  function make(w, kit) {
    K = kit;
    kit.addIcons(ICONS);
    const ic = kit.ic;
    const el = document.createElement('div');
    el.className = 'tray-wrap';
    // Wide enough (500): a column of copied text on the right, 12 apart; the tray has the rest.
    const lay = (n) => {
      el.style.width = `${Math.floor(n)}px`;
      el.classList.toggle('two', n >= 500 && limit > 0);
      el.style.setProperty('--clips-w', n >= 640 ? '300px' : '220px');
      return true;
    };
    lay(w);

    const plate = kit.plate('tray', w);
    const top = (icon) => `<div class="tray-head"><i class="what">${ic(icon)}</i><span class="sp"></span><span class="tray-sw"></span><span class="fchip tray-clear">${ic('trash')}</span></div>`;
    plate.innerHTML = top('tray')
      + '<div class="tray-zone"><div class="tray-drop"><svg class="dash"><rect/></svg><i></i></div><div class="tray-list"></div></div>';
    el.append(plate);
    const what = plate.querySelector('.what');
    const clear = plate.querySelector('.tray-clear');
    const sw = plate.querySelector('.tray-sw');
    // The tray's own two switches (TrayView.switches): screenshots come in by themselves, and the
    // copied text on the right.
    sw.addEventListener('click', (e) => {
      const c = e.target.closest('[data-sw]');
      if (!c) return;
      const isl = kit.settings()?.island || {};
      kit.live(() => kit.setIsland(c.dataset.sw === 'shots' ? { screenshotsToTray: !(isl.screenshotsToTray ?? true) } : { clipboardHistory: (isl.clipboardHistory ?? 8) > 0 ? 0 : 8 }));
    });
    let swKey = '';
    const drawSwitches = () => {
      const isl = kit.settings()?.island || {};
      const shots = isl.screenshotsToTray ?? true;
      const clipsOn = (isl.clipboardHistory ?? 8) > 0;
      const k = [shots, clipsOn, kit.L('zh', 'en')].join('|');
      if (k === swKey) return;
      swKey = k;
      sw.innerHTML = kit.chip('camera', null, shots,
        shots ? kit.L('截圖會自動放進托盤。按一下關掉', 'Screenshots land in the tray. Click to turn off') : kit.L('截圖不進托盤。按一下打開', 'Screenshots stay out of the tray. Click to turn on'), 'data-sw="shots"')
        + kit.chip('clipboard', null, clipsOn,
          clipsOn ? kit.L('記著剛剛複製的文字（托盤夠寬時在右邊）。按一下關掉', 'Keeps the text you copied (on the right when the tray is wide). Click to turn off') : kit.L('不記複製的文字。按一下打開', "Copied text isn't kept. Click to turn on"), 'data-sw="clips"');
    };
    const drop = plate.querySelector('.tray-drop');
    const list = plate.querySelector('.tray-list');

    clear.addEventListener('click', () => kit.live(() => d.invoke('tray:clear')));
    const itemOf = (e) => e.target.closest('.tray-item')?.dataset.path;
    list.addEventListener('click', (e) => {
      const p = itemOf(e);
      if (p) kit.live(() => d.invoke('tray:open', p));
    });
    // Out of the card: the system's drag with the real file, so any app or folder can take it.
    list.addEventListener('dragstart', (e) => {
      const p = itemOf(e);
      e.preventDefault();
      if (p) kit.live(() => d.send('tray:drag', p));
    });
    list.addEventListener('contextmenu', (e) => {
      const p = itemOf(e);
      e.preventDefault();
      if (p) kit.live(() => d.send('tray:menu', p));
    });
    // A mouse wheel turns the row (the Mac's is a sideways trackpad swipe).
    list.addEventListener('wheel', (e) => {
      if (Math.abs(e.deltaY) <= Math.abs(e.deltaX)) return;
      list.scrollLeft += e.deltaY;
      e.preventDefault();
    }, { passive: false });

    const col = kit.plate('clips', 300);
    col.innerHTML = `${top('clipboard')}<div class="clip-empty">${ic('quote')}</div><div class="clip-list"></div>`;
    el.append(col);
    col.querySelector('.tray-clear').addEventListener('click', () => kit.live(() => d.invoke('clip:clear')));
    col.querySelector('.clip-list').addEventListener('click', (e) => {
      const row = e.target.closest('.clip-row');
      if (!row) return;
      const s = row.text;
      kit.live(() => {
        d.invoke('clip:copy', s).catch(() => {});
        copied = s;
        clearTimeout(copiedTimer);
        copiedTimer = setTimeout(() => {
          if (copied === s) copied = null;
          draw();
        }, 1200);
        draw();
      });
    });

    let first = true;
    let lang = '';
    const view = {
      draw() {
        const n = files.length;
        const words = kit.L('zh', 'en');
        clear.classList.toggle('hidden', !n);
        drawSwitches();
        // Empty, or files over the card: the dashed box that says what to do.
        const box = !n || target;
        drop.classList.toggle('on', box);
        drop.classList.toggle('lit', target);
        list.classList.toggle('on', !box);
        const key = `${target}|${words}`;
        if (key !== lang) {
          lang = key;
          what.title = kit.L('托盤', 'Tray');
          clear.title = kit.L('清空托盤（檔案還在原本的地方）', 'Clear the tray (the files stay where they are)');
          drop.querySelector('i').innerHTML = ic(target ? 'dropIn' : 'trayIn');
          drop.title = kit.L('把檔案拖到島上先放著，之後再拖出去', 'Drag files onto the island to keep them here, drag them out later');
          col.querySelector('.what').title = kit.L('剛剛複製的：點一下再複製一次', 'Recently copied. Click one to copy it again');
          col.querySelector('.tray-clear').title = kit.L('清空複製的文字', 'Clear the copied text');
          col.querySelector('.clip-empty').title = kit.L('複製的文字會出現在這裡，點一下再複製一次', 'Text you copy shows up here. Click to copy it again');
        }
        keyed(list, files.map((f) => f.path), (p) => {
          const it = document.createElement('div');
          it.className = 'tray-item';
          it.draggable = true;
          it.dataset.path = p;
          it.innerHTML = '<div class="pic"></div><div class="name"></div>';
          return it;
        }, (it, p) => {
          const f = files.find((x) => x.path === p);
          const pic = it.firstChild;
          if (f.icon && pic.dataset.src !== f.icon) {
            pic.dataset.src = f.icon;
            pic.innerHTML = '';
            const img = new Image();
            img.src = f.icon;
            img.draggable = false;
            pic.append(img);
          }
          if (it.lastChild.textContent !== f.name) it.lastChild.textContent = f.name;
        }, !first);

        col.querySelector('.tray-clear').classList.toggle('hidden', !clips.length);
        col.querySelector('.clip-empty').classList.toggle('hidden', clips.length > 0);
        keyed(col.querySelector('.clip-list'), clips, (s) => {
          const row = document.createElement('div');
          row.className = 'clip-row';
          row.text = s;
          // One line: trimmed, the first 200 characters, line breaks as ⏎.
          row.innerHTML = `<span class="tx">${kit.esc([...s.trim()].slice(0, 200).join('').replace(/\r\n|\r|\n/g, ' ⏎ '))}</span><i></i>`;
          return row;
        }, (row, s) => {
          const on = copied === s;
          if (row.classList.contains('copied') !== on) {
            row.classList.toggle('copied', on);
            row.lastChild.innerHTML = on ? ic('tick') : '';
          }
        }, !first);
        first = false;
      },
    };
    live.add(view);
    view.draw();

    let seenAt = 0;
    return {
      el,
      resize: lay,
      update(now) {
        drawSwitches(); // the settings changed (the chips themselves, or from another computer)
        // Just shown: files moved or deleted since drop out (setExpanded's tray.prune()).
        if (now - seenAt > 400) d.invoke('tray:prune').catch(() => {});
        seenAt = now;
      },
      destroy() {
        live.delete(view);
      },
    };
  }

  (window.IsleElements ||= {}).tray = {
    make,
    // The tab says how full the tray is.
    title: () => (files.length ? L(`托盤 ${files.length}`, `Tray ${files.length}`) : L('托盤', 'Tray')),
  };
})();
