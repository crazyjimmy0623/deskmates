/* global desk */
// The music card: the song playing now, from the system's media session (src/main/media.js), whatever
// app plays it. A copy of the Mac's (Island.swift musicView, progress, seek, mediaButton, musicScroll;
// Layout.swift MusicPlaceholder): the 112 cover with the player's icon in its corner, title and
// artist, the seek bar with its times, back / play-pause / forward. Two fingers on the card: up and
// down for the volume, sideways for the next or last song.
(function () {
  let kit = null; // kept from make(): shown() and title() are asked before and between makes
  let media = null; // what plays (null: nothing)
  let seekTarget = null; // { snap, at }: just jumped, and the player hasn't caught up yet
  let seekAt = 0; // the bar moves to a jump quickly, not over a second
  let scrub = null; // 0..1 while the bar is held
  const L = (zh, en) => (kit ? kit.L(zh, en) : zh);

  // SF Symbols on a 24 grid: backward.fill / forward.fill, play.fill, pause.fill, music.note.
  const FWD = 'M1.6 7.4v9.2c0 1.1 1.2 1.7 2.1 1.1L11 13v3.6c0 1.1 1.2 1.7 2.1 1.1l8.3-5.4c.8-.5.8-1.7 0-2.2L13.1 4.7C12.2 4.1 11 4.7 11 5.8V11L3.7 6.3c-.9-.6-2.1 0-2.1 1.1z';
  const ICONS = {
    muFwd: `<path d="${FWD}"/>`,
    muBack: `<path transform="matrix(-1 0 0 1 24 0)" d="${FWD}"/>`,
    muPlay: '<path d="M6.6 4.6v14.8c0 1.2 1.3 1.9 2.3 1.3l11.6-7.4c.9-.6.9-1.9 0-2.5L8.9 3.3c-1-.6-2.3.1-2.3 1.3z"/>',
    muPause: '<rect x="5.4" y="3.6" width="4.6" height="16.8" rx="1.4"/><rect x="14" y="3.6" width="4.6" height="16.8" rx="1.4"/>',
    muNote: '<path d="M15.6 2.4c-.6.2-1 .7-1 1.3v10.8a4.6 4.6 0 0 0-2.4-.6c-2.3 0-4.1 1.5-4.1 3.4s1.8 3.4 4.1 3.4 4.1-1.5 4.1-3.4V8.6l3.4-1.1c.6-.2 1-.7 1-1.3V2.9c0-.7-.7-1.2-1.4-1z"/>',
  };

  // NowPlaying.position: where the song is now (counting on while it plays; one speed when the
  // player gives none), inside the song.
  const position = (m, now) => {
    const p = m.elapsed + (m.playing ? ((now - m.stamp) / 1000) * (m.rate > 0 ? m.rate : 1) : 0);
    return m.duration > 0 ? Math.min(Math.max(p, 0), m.duration) : Math.max(p, 0);
  };
  const clock = (t) => {
    const s = Math.floor(t);
    return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
  };

  // What the main process read (readMusic). Just after a jump the player can still report the old
  // place: for 3 s that is kept off the screen, or the bar would jump back and forth. Another song,
  // or play / pause, is taken at once.
  let recheck = null;
  function accept(m) {
    const now = Date.now();
    let stale = false;
    if (seekTarget) {
      const was = seekTarget.snap;
      if (now - seekTarget.at >= 3000) seekTarget = null;
      else if (m) {
        if (m.title === was.title && m.app === was.app && m.duration === was.duration && m.playing === was.playing
          && Math.abs(position(m, now) - position(was, now)) > 1.5) stale = true;
        else seekTarget = null;
      } else stale = true;
    }
    if (!stale) media = m;
  }
  if (window.desk) {
    desk.on('media', accept);
    desk.invoke('media:get').then((m) => { if (m !== undefined) accept(m); }).catch(() => {});
  }
  const send = (name, value) => desk.invoke('media:cmd', name, value).catch(() => {});

  function seek(t) {
    if (!media) return;
    // The screen jumps there first; the player follows.
    media = { ...media, elapsed: t, stamp: Date.now() };
    seekTarget = { snap: media, at: Date.now() };
    seekAt = Date.now();
    send('seek', t);
    // A jump the player ignored shows itself once the 3 s are up.
    clearTimeout(recheck);
    recheck = setTimeout(() => desk.invoke('media:get').then((m) => { if (m !== undefined) accept(m); }).catch(() => {}), 3100);
  }

  // Click the cover or the words: the card closes and the player comes forward (PlayerFocus). The
  // island closes on Escape, so that is what this says.
  function openPlayer() {
    window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape' }));
    send('focus');
  }

  // musicScroll: deltas turned the Mac's way round (there + is up and left). Sideways past 70, and
  // clearly more sideways than up: one song per swipe, the glide after it included. Up or down: the
  // volume by 6 for every 24.
  const scroll = { x: 0, y: 0, at: 0, skipped: false };
  function onWheel(e) {
    if (!media) return;
    const k = e.deltaMode === 1 ? 40 : e.deltaMode === 2 ? 400 : 1;
    const now = Date.now();
    if (now - scroll.at > 400) Object.assign(scroll, { x: 0, y: 0, skipped: false });
    scroll.at = now;
    if (scroll.skipped) return;
    scroll.x -= e.deltaX * k;
    scroll.y -= e.deltaY * k;
    if (Math.abs(scroll.x) > 70 && Math.abs(scroll.x) > Math.abs(scroll.y) * 1.5) {
      scroll.skipped = true;
      send(scroll.x < 0 ? 'next' : 'prev'); // a swipe to the left: the next song
    } else if (Math.abs(scroll.y) > 24) {
      const up = scroll.y > 0;
      scroll.y = 0;
      send('volume', up ? 6 : -6);
    }
  }

  // Music, or a video? Only music gets the notes and "HIT IT!". A player that says video is one, and so
  // is a video player whatever it says. A browser says music for everything: there it counts as music
  // with an album to its name, or when it is no longer than ten minutes (a four-minute clip that isn't
  // a song still passes: nothing tells the two apart). Anything else is a music player.
  const VIDEO_APPS = /\b(vlc|mpv|mpc-hc|mpc-be|potplayer|kmplayer|kodi)\b|zunevideo|netflix|disney|amazonvideo|primevideo|bilibili/i;
  const BROWSERS = /\b(chrome|chromium|msedge|edge|firefox|brave|opera|vivaldi|arc|browser)\b/i;
  function isMusic(m) {
    if (!m) return false;
    const app = `${m.app || ''} ${m.name || ''}`;
    if (m.type === 2 || m.type === 3 || VIDEO_APPS.test(app)) return false;
    if (BROWSERS.test(app)) return !!m.album || (m.duration > 0 && m.duration <= 600);
    return true;
  }

  // Play pressed: the button kicks, a ring opens round it and notes fly out of it; and the island's
  // people hear it (isle.js: you pop out and say so).
  const NOTE_COLORS = ['#ffffff', 'var(--accent)', '#ff8fc7', '#7fd8ff', '#ffe066'];
  function kick(btn) {
    btn.classList.remove('mu-kick');
    void btn.offsetWidth;
    btn.classList.add('mu-kick');
    const r = btn.getBoundingClientRect();
    const x = r.left + r.width / 2;
    const y = r.top + r.height / 2;
    const put = (cls, html, style, ms) => {
      const e = document.createElement('i');
      e.className = cls;
      e.innerHTML = html;
      e.style.cssText = `left:${x}px;top:${y}px;${style}`;
      document.body.append(e);
      setTimeout(() => e.remove(), ms);
    };
    put('mu-ring', '', '', 650);
    for (let i = 0; i < 9; i++) {
      const a = -Math.PI / 2 + (i / 8 - 0.5) * Math.PI * 1.5 + (Math.random() - 0.5) * 0.3;
      const d = 60 + Math.random() * 70;
      put('mu-fly', kit.ic('muNote'), `--dx:${(Math.cos(a) * d).toFixed(0)}px;--dy:${(Math.sin(a) * d).toFixed(0)}px;--r:${((Math.random() - 0.5) * 70).toFixed(0)}deg;`
        + `--s:${(0.8 + Math.random() * 0.6).toFixed(2)};--t:${i * 22}ms;--c:${NOTE_COLORS[i % NOTE_COLORS.length]}`, 1100);
    }
    window.dispatchEvent(new CustomEvent('isle:hitit'));
  }

  (window.IsleElements ||= {}).music = {
    make(w, k) {
      if (!kit) k.addIcons(ICONS);
      kit = k;
      const { ic, esc, plate } = k;
      const el = plate('music', w);
      el.addEventListener('wheel', onWheel, { passive: true });
      let mode = '';
      let parts = null;
      let key = {};

      function card(tip) {
        el.className = 'plate music';
        el.innerHTML = `<div class="mu-cover"><div class="mu-art" title="${esc(tip)}"></div><img class="mu-app hidden" alt=""></div>`
          + '<div class="mu-info"><div class="mu-title mu-go"></div><div class="mu-artist mu-go"></div><div class="mu-sp"></div>'
          + '<div class="mu-prog"><div class="mu-bar"><div class="mu-track"><i></i></div></div><div class="mu-times num"><span></span><span></span></div></div>'
          + `<div class="mu-ctl"><div class="mu-b s16" data-c="prev">${ic('muBack')}</div><div class="mu-b s24" data-c="toggle"></div><div class="mu-b s16" data-c="next">${ic('muFwd')}</div></div></div>`;
        const q = (s) => el.querySelector(s);
        parts = { art: q('.mu-art'), app: q('.mu-app'), title: q('.mu-title'), artist: q('.mu-artist'), prog: q('.mu-prog'), bar: q('.mu-bar'),
          fill: q('.mu-track i'), times: el.querySelectorAll('.mu-times span'), toggle: q('[data-c="toggle"]') };
        key = {};
        parts.art.addEventListener('click', () => k.live(openPlayer));
        el.querySelectorAll('.mu-go').forEach((g) => g.addEventListener('click', () => k.live(openPlayer)));
        el.querySelectorAll('[data-c]').forEach((b) => b.addEventListener('click', () => k.live(() => {
          if (b.dataset.c === 'toggle' && media && !media.playing && isMusic(media)) kick(b);
          send(b.dataset.c);
        })));
        // Click or drag on the bar (14 high, easy to hit): while held, the bar grows a little and follows
        // the pointer at once, the times say where it would land; the song jumps there on the release.
        const at = (e) => {
          const r = parts.bar.getBoundingClientRect();
          return Math.min(Math.max((e.clientX - r.left) / Math.max(r.width, 1), 0), 1);
        };
        const show = (f) => {
          parts.fill.style.width = `${f * 100}%`;
          parts.times[0].textContent = clock(f * media.duration);
          parts.times[1].textContent = `-${clock(Math.max(0, media.duration - f * media.duration))}`;
        };
        parts.bar.addEventListener('pointerdown', (e) => {
          if (e.button !== 0 || !media || media.duration <= 0) return;
          parts.bar.setPointerCapture(e.pointerId);
          scrub = at(e);
          parts.prog.classList.add('scrub');
          show(scrub);
        });
        parts.bar.addEventListener('pointermove', (e) => {
          if (scrub === null || !media || media.duration <= 0) return;
          scrub = at(e);
          show(scrub);
        });
        const letGo = (e, jump) => {
          if (scrub === null) return;
          const f = e.type === 'pointerup' ? at(e) : scrub;
          scrub = null;
          parts.prog.classList.remove('scrub');
          key.sec = null; // the next update draws the bar again
          if (jump && media && media.duration > 0) k.live(() => seek(f * media.duration));
        };
        parts.bar.addEventListener('pointerup', (e) => letGo(e, true));
        parts.bar.addEventListener('pointercancel', (e) => letGo(e, false));
      }

      // A new picture fades in over the old one (0.35 s); no picture: the note on the warm gradient.
      function setArt(src) {
        const layer = document.createElement('div');
        layer.className = 'mu-layer';
        layer.innerHTML = src ? `<img src="${esc(src)}" alt="">` : ic('muNote');
        parts.art.append(layer);
        const old = [...parts.art.children].slice(0, -1);
        if (!old.length) layer.classList.add('on');
        else {
          void layer.offsetWidth;
          layer.classList.add('on');
          setTimeout(() => old.forEach((o) => o.remove()), 380);
        }
      }
      // Text that changes fades in (contentTransition(.opacity)).
      function setText(node, text) {
        node.textContent = text;
        node.classList.remove('mu-fade');
        void node.offsetWidth;
        node.classList.add('mu-fade');
      }

      return {
        el,
        resize: () => true,
        update(now) {
          if (!media) {
            // MusicPlaceholder: the element is placed, nothing plays.
            const text = L('音樂（有在播才出現）', 'Music (shows while playing)');
            if (mode === `empty|${text}`) return;
            mode = `empty|${text}`;
            parts = null;
            el.className = 'plate music empty';
            el.innerHTML = `<div class="mu-empty">${ic('muNote')}<span>${esc(text)}</span></div>`;
            return;
          }
          // Built again when the language changes (the cover's tooltip).
          const tip = L('跳到在播的地方', "Go to what's playing");
          if (mode !== `card|${tip}`) {
            mode = `card|${tip}`;
            card(tip);
          }
          const m = media;
          const p = parts;
          const set = (k2, v, fn) => { if (key[k2] !== v) { const first = !(k2 in key); key[k2] = v; fn(v, first); } };
          set('art', m.art || '', (v) => setArt(v));
          set('icon', m.icon || '', (v) => { p.app.classList.toggle('hidden', !v); if (v) p.app.src = v; });
          set('title', m.title, (v, first) => (first ? (p.title.textContent = v) : setText(p.title, v)));
          set('artist', m.artist, (v, first) => (first ? (p.artist.textContent = v) : setText(p.artist, v)));
          set('playing', m.playing, (v, first) => {
            p.toggle.innerHTML = ic(v ? 'muPause' : 'muPlay');
            if (!first) p.toggle.firstChild.classList.add('mu-swap');
          });
          // The bar only when the length is known; then the title keeps to one line (on the Mac the
          // column is 112 high and two lines don't fit beside the bar and the buttons).
          set('dur', m.duration > 0, (v) => { p.prog.classList.toggle('hidden', !v); p.title.classList.toggle('two', !v); });
          if (m.duration <= 0) return;
          if (scrub !== null) return; // held: the pointer says where it is
          // The bar every frame, where the song is (a second-by-second glide stuttered whenever an update
          // came a little late); to a jump, a quick glide. The times once a second.
          const pos = position(m, now);
          const snap = now - seekAt < 300;
          if (snap !== p.fill.classList.contains('snap')) p.fill.classList.toggle('snap', snap);
          const width = `${(Math.min(Math.max(pos / Math.max(m.duration, 0.001), 0), 1) * 100).toFixed(2)}%`;
          if (p.fill.style.width !== width) p.fill.style.width = width;
          set('sec', `${Math.floor(pos)}|${Math.floor(m.duration)}`, () => {
            p.times[0].textContent = clock(pos);
            p.times[1].textContent = `-${clock(Math.max(0, m.duration - pos))}`;
          });
        },
        destroy() {},
      };
    },
    // Element.info: the Mac's music.note and its name.
    title: () => L('音樂', 'Music'),
    // s.music != nil: a song is there, playing or paused (the home page then makes room for it).
    shown: () => !!media,
    playing: () => !!media?.playing && isMusic(media),
  };
})();
