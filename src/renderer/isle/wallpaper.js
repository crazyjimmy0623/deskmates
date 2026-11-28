// The island's 桌布 element (Island.swift `case "wallpaper"`): wide, the CarouselBar over a strip of
// thumbnails (WallpaperPicker.swift, at k = 1.45); narrow, the small WallpaperCard (HomeCards.swift)
// with ‹ › and a 輪播 toggle. The wallpapers themselves are src/main/wallpaper.js. Dropping a video on
// it adds it as a wallpaper.
(function () {
  const K = 1.45; // WallpaperPickerView(k: 1.45)
  const INTERVALS = [15, 30, 60, 300, 600, 1800, 3600];
  const S = 'fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round"';
  const ICONS = {
    playCircle: `<circle cx="12" cy="12" r="9.2" ${S} stroke-width="1.8"/><path d="M10 8.3v7.4l6-3.7z"/>`,
    playCircleFill: '<path fill-rule="evenodd" d="M12 2a10 10 0 1 1 0 20a10 10 0 1 1 0-20zM10 8.3v7.4l6-3.7z"/>',
    chevL: `<path d="M14.5 5.5 8 12l6.5 6.5" ${S} stroke-width="3"/>`,
    chevR: `<path d="M9.5 5.5 16 12l-6.5 6.5" ${S} stroke-width="3"/>`,
    downCircle: `<circle cx="12" cy="12" r="9.2" ${S} stroke-width="1.8"/><path d="M12 7v9M8.2 12.6 12 16.4l3.8-3.8" ${S} stroke-width="1.9"/>`,
    power: `<path d="M12 3.2v8" ${S} stroke-width="2.4"/><path d="M7.4 6.4a7.6 7.6 0 1 0 9.2 0" ${S} stroke-width="2.4"/>`,
  };

  // One copy of the library for every instance of the element (it is rebuilt with the card).
  let st = null; // what wallpaper:state / the 'wallpaper' broadcast says
  let rev = 0;
  let listening = false;
  const thumbs = new Map(); // id -> file URL (or a promise of one)

  function take(s) {
    if (!s) return;
    st = s;
    rev += 1;
  }

  // The tile picture, asked of the main process once per item.
  function thumbOf(kit, id, apply) {
    const t = thumbs.get(id);
    if (typeof t === 'string') return apply(t);
    if (t === null) return undefined;
    const p = t || kit.desk.invoke('wallpaper:thumb', id).catch(() => null);
    thumbs.set(id, p);
    p.then((url) => {
      thumbs.set(id, url || null);
      if (url) apply(url);
    });
    return undefined;
  }

  const nameOf = (kit, item) => (item ? (item.kind === 'pixel' ? kit.L('像素營火', 'Pixel campfire') : item.name) : kit.L('桌布', 'Wallpaper'));

  function make(w, kit) {
    kit.addIcons(ICONS);
    const { ic, esc, L, desk } = kit;
    if (!listening) {
      listening = true;
      desk.on('wallpaper', take);
    }
    desk.invoke('wallpaper:state').then(take).catch(() => {});

    const wide = w >= 520;
    const el = kit.plate(`wall${wide ? ' wide' : ' narrow'}`, w);
    const act = (fn) => kit.live(fn);
    const call = (ch, arg) => desk.invoke(ch, arg).then(take).catch(() => {});

    // Drop a video here: it becomes a wallpaper (Island.swift drop(): the wallpaper page takes videos).
    el.addEventListener('dragover', (e) => {
      if (![...(e.dataTransfer?.types || [])].includes('Files')) return;
      e.preventDefault();
      e.dataTransfer.dropEffect = 'copy';
      el.classList.add('drop');
    });
    el.addEventListener('dragleave', () => el.classList.remove('drop'));
    el.addEventListener('drop', (e) => {
      e.preventDefault();
      el.classList.remove('drop');
      const files = [...(e.dataTransfer?.files || [])];
      const paths = files.map((f) => desk.pathForFile?.(f) || f.path).filter((p) => p && /\.(mp4|webm|mov|m4v)$/i.test(p));
      if (paths.length) call('wallpaper:add', paths);
    });

    return wide ? makeWide(el, kit, act, call) : makeNarrow(el, kit, act, call);

    // ---- Wide: CarouselBar + the strip ----
    function makeWide(root) {
      root.innerHTML = '<div class="wbox"><div class="cbar"></div><div class="strip">'
        + `<div class="arrow" data-step="-1">${ic('chevL')}</div><div class="scroller"><div class="tiles"></div></div>`
        + `<div class="arrow" data-step="1">${ic('chevR')}</div></div></div>`;
      const bar = root.querySelector('.cbar');
      const scroller = root.querySelector('.scroller');
      const tiles = root.querySelector('.tiles');
      const pill = (text, icon, on, attrs, extra = '') => `<div class="pill${on ? ' on' : ''}${extra}" ${attrs}>${icon ? ic(icon) : ''}<span>${text}</span></div>`;

      root.addEventListener('click', (e) => {
        const t = e.target.closest('[data-step],[data-id],[data-rot],[data-sec],[data-add],[data-we],[data-power]');
        if (!t || !st) return;
        act(() => {
          if (t.dataset.step) call('wallpaper:step', Number(t.dataset.step));
          else if (t.dataset.id) call('wallpaper:select', t.dataset.id);
          else if (t.dataset.rot) call('wallpaper:carousel', { on: !st.carousel });
          else if (t.dataset.sec) call('wallpaper:carousel', { on: true, seconds: Number(t.dataset.sec) });
          else if (t.dataset.add) call('wallpaper:add');
          else if (t.dataset.we) call('wallpaper:engine', !st.engine);
          else if (t.dataset.power) call('wallpaper:enable', !st.enabled);
        });
      });
      // A mouse wheel scrolls the strip sideways (the Mac: two fingers on the trackpad).
      scroller.addEventListener('wheel', (e) => {
        if (Math.abs(e.deltaY) > Math.abs(e.deltaX)) {
          scroller.scrollLeft += e.deltaY;
          e.preventDefault();
        }
      }, { passive: false });

      let barKey = '';
      let listKey = '';
      let cur = null;
      let seen = -1;
      const drawBar = () => {
        const sec = (t) => (t < 60 ? L(`${t} 秒`, `${t}s`) : t < 3600 ? L(`${t / 60} 分`, `${t / 60}m`) : L('1 小時', '1h'));
        let right;
        if (st.status) right = `<div class="busy"><i></i>${L('複製中…', 'Copying…')}</div>`;
        else {
          const err = st.error ? `<span class="err" title="${esc(L(`複製不了 ${st.error.name}`, `Couldn't copy ${st.error.name}`))}">${esc(L(`複製不了 ${st.error.name}`, `Couldn't copy ${st.error.name}`))}</span>` : '';
          // Windows: Wallpaper Engine's own downloads, shown in the strip (no Steam login needed).
          const we = st.hasEngine ? pill('Wallpaper Engine', 'downCircle', st.engine, `data-we="1" title="${esc(L('顯示 Wallpaper Engine 已經下載的影片和網頁桌布', 'Show the video and web wallpapers Wallpaper Engine has downloaded'))}"`) : '';
          right = `${err}${we}${pill(L('加影片', 'Add video'), 'plus', false, 'data-add="1"')}`;
        }
        const rot = pill(st.carousel ? L('輪播中', 'Rotating') : L('輪播', 'Rotate'), st.carousel ? 'playCircleFill' : 'playCircle', st.carousel, 'data-rot="1"');
        const secs = st.carousel ? INTERVALS.map((t) => pill(sec(t), null, st.carouselSeconds === t, `data-sec="${t}"`)).join('') : '';
        // Windows: wallpapers start off; this turns them on and off (picking one also turns them on).
        const power = st.supported ? pill(L('桌布', 'Wallpaper'), 'power', st.enabled, `data-power="1" title="${esc(st.enabled ? L('關掉桌布', 'Turn wallpapers off') : L('打開桌布', 'Turn wallpapers on'))}"`) : '';
        bar.innerHTML = `${power}${rot}${secs}<span class="sp"></span>${right}`;
      };
      const drawTiles = () => {
        tiles.innerHTML = st.items.map((it) => `<div class="tile" data-id="${esc(it.id)}"><div class="pic${it.kind === 'pixel' ? ' px' : ''}"></div>`
          + `<div class="name">${esc(nameOf(kit, it))}</div></div>`).join('');
        // Pictures load as the strip scrolls to them.
        const io = new IntersectionObserver((entries) => {
          for (const en of entries) {
            if (!en.isIntersecting) continue;
            io.unobserve(en.target);
            const pic = en.target.querySelector('.pic');
            thumbOf(kit, en.target.dataset.id, (url) => {
              if (!pic.firstChild) pic.innerHTML = `<img src="${esc(url)}" alt="" draggable="false">`;
            });
          }
        }, { root: scroller, rootMargin: '0px 240px' });
        tiles.querySelectorAll('.tile').forEach((t) => io.observe(t));
      };
      const center = (smooth) => {
        const t = [...tiles.children].find((x) => x.dataset.id === st.current);
        if (!t) return;
        const left = t.offsetLeft + t.offsetWidth / 2 - scroller.clientWidth / 2;
        scroller.scrollTo({ left, behavior: smooth ? 'smooth' : 'auto' });
      };
      return {
        el: root,
        update() {
          if (!st || seen === rev) return;
          seen = rev;
          const bk = JSON.stringify([st.enabled, st.carousel, st.carouselSeconds, st.status, st.error, st.engine, st.hasEngine, kit.L(0, 1)]);
          if (bk !== barKey) { barKey = bk; drawBar(); }
          const lk = st.items.map((i) => i.id).join('|') + kit.L(0, 1);
          const fresh = lk !== listKey;
          if (fresh) { listKey = lk; drawTiles(); }
          root.classList.toggle('few', st.items.length < 2);
          root.classList.toggle('off', !st.enabled);
          tiles.querySelectorAll('.tile').forEach((t) => t.classList.toggle('on', t.dataset.id === st.current));
          if (fresh || cur !== st.current) {
            // On first show straight to it; afterwards a short glide (0.25 s on the Mac).
            requestAnimationFrame(() => center(!fresh));
            cur = st.current;
          }
        },
      };
    }

    // ---- Narrow: WallpaperCard ----
    function makeNarrow(root) {
      root.innerHTML = '<div class="card"><div class="shot"><div class="none">' + ic('photo') + '</div>'
        + `<div class="arrow l" data-step="-1">${ic('chevL')}</div><div class="arrow r" data-step="1">${ic('chevR')}</div></div>`
        + '<div class="foot"><span class="name"></span><span class="sp"></span><div class="toggle"></div></div></div>';
      const shot = root.querySelector('.shot');
      const name = root.querySelector('.name');
      const toggle = root.querySelector('.toggle');
      root.addEventListener('click', (e) => {
        const t = e.target.closest('[data-step],[data-rot],[data-power]');
        if (!t || !st) return;
        act(() => {
          if (t.dataset.step) call('wallpaper:step', Number(t.dataset.step));
          else if (t.dataset.rot) call('wallpaper:carousel', { on: !st.carousel });
          else if (t.dataset.power) call('wallpaper:enable', !st.enabled);
        });
      });
      let seen = -1;
      let shown = null;
      let key = '';
      return {
        el: root,
        update() {
          if (!st || seen === rev) return;
          seen = rev;
          const item = st.items.find((i) => i.id === st.current);
          name.textContent = nameOf(kit, item);
          root.classList.toggle('few', st.items.length < 2);
          root.classList.toggle('off', !st.enabled);
          const k = JSON.stringify([st.carousel, st.enabled, st.supported, kit.L(0, 1)]);
          if (k !== key) {
            key = k;
            const power = st.supported ? `<div class="pw${st.enabled ? ' on' : ''}" data-power="1" title="${esc(st.enabled ? L('關掉桌布', 'Turn wallpapers off') : L('打開桌布', 'Turn wallpapers on'))}">${ic('power')}</div>` : '';
            toggle.innerHTML = `${power}<div class="rot${st.carousel ? ' on' : ''}" data-rot="1">${ic(st.carousel ? 'playCircleFill' : 'playCircle')}<span>${st.carousel ? L('輪播中', 'Rotating') : L('輪播', 'Rotate')}</span></div>`;
          }
          if (item && shown !== item.id) {
            shown = item.id;
            const id = item.id;
            thumbOf(kit, id, (url) => {
              if (shown !== id) return;
              // The new picture fades in over the old one (0.3 s), then the old one goes.
              const img = document.createElement('img');
              img.className = `${item.kind === 'pixel' ? 'px' : ''}`;
              img.alt = '';
              img.draggable = false;
              img.onload = () => {
                shot.querySelectorAll('img.in').forEach((o) => setTimeout(() => o.remove(), 320));
                requestAnimationFrame(() => img.classList.add('in'));
              };
              img.src = url;
              shot.insertBefore(img, shot.querySelector('.arrow'));
            });
          }
        },
      };
    }
  }

  (window.IsleElements ||= {}).wallpaper = { make };
})();
