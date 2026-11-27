/* global desk, Sprites, Common */
// The island: mates walk beside a black capsule at the top of the screen; touching it grows the
// capsule into a card of pages. Geometry and behaviour follow the macOS app.
(function () {
  const $ = (id) => document.getElementById(id);
  const P = {
    clock: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
    battery: '<rect x="3" y="8" width="16" height="9" rx="2.5"/><path d="M21.5 11v3"/>',
    sparkle: '<path d="M12 2l2.2 6.3L20.5 10.5l-6.3 2.2L12 19l-2.2-6.3L3.5 10.5l6.3-2.2zM19 16l.8 2.2L22 19l-2.2.8L19 22l-.8-2.2L16 19l2.2-.8z"/>',
    timer: '<circle cx="12" cy="13.5" r="7.5"/><path d="M12 13.5V9.5M10 3h4"/>',
    cup: '<path d="M5 9h11v5a5 5 0 0 1-5 5h-1a5 5 0 0 1-5-5zM16 10.5h1.5a2.5 2.5 0 0 1 0 5H16M8 3v3M12 3v3"/>',
    house: '<path d="M4 11l8-7 8 7v8a1 1 0 0 1-1 1h-4v-6h-6v6H5a1 1 0 0 1-1-1z"/>',
    people: '<circle cx="9" cy="8" r="3"/><path d="M3 19c0-3.3 2.7-5.5 6-5.5s6 2.2 6 5.5"/><circle cx="17" cy="9" r="2.3"/><path d="M16.5 13.6c2.6.2 4.5 2 4.5 4.9"/>',
    gear: '<circle cx="12" cy="12" r="6"/><circle cx="12" cy="12" r="2"/><path d="M12 2.5v3.5M12 18v3.5M2.5 12H6M18 12h3.5M5.3 5.3l2.5 2.5M16.2 16.2l2.5 2.5M5.3 18.7l2.5-2.5M16.2 7.8l2.5-2.5"/>',
    play: '<path d="M8 5l11 7-11 7z"/>',
    stop: '<rect x="6" y="6" width="12" height="12" rx="2"/>',
    laptop: '<rect x="5" y="5" width="14" height="10" rx="1.5"/><path d="M3 19h18"/>',
    bolt: '<path d="M13 2L5 13h5l-1 9 8-11h-5z"/>',
    check: '<path d="M5 12.5l4.5 4.5L19 7.5"/>',
    spin: '<path d="M12 3a9 9 0 1 0 9 9"/>',
    bang: '<path d="M12 5v9M12 18.5v.01"/>',
    dot: '<circle cx="12" cy="12" r="4"/>',
  };
  const FILLED = new Set(['sparkle', 'play', 'stop', 'bolt', 'dot']);
  const ic = (n, extra = '', style = '') => `<svg class="ic ${FILLED.has(n) ? 'f' : ''} ${extra}" viewBox="0 0 24 24"${style ? ` style="${style}"` : ''}>${P[n]}</svg>`;
  const esc = (s) => String(s ?? '').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  const { mmss } = Common;

  // The drawn island (no notch on this screen): 186 x 32, 6 down; the bar adds a 76-wide lobe each side.
  const ISLAND = { w: 186, h: 32, top: 6 };
  const BAR_HALF = ISLAND.w / 2 + 76;
  const FEET = ISLAND.top + ISLAND.h;
  const CARD = { w: 1060, side: 20, gap: 12, h: 245, tall: 399 };
  const WALK = 22; // px a second
  const TALL = new Set(['mates', 'settings']);
  const FRAME = { mates: 'guild', settings: 'settings' };
  // What each page holds. Music, tray and Git wait for their Windows sources.
  const PAGES = [
    { id: 'home', icons: ['clock', 'battery', 'sparkle'], els: ['clock', 'battery', 'ai'] },
    { id: 'pomo', icons: ['timer'], title: '番茄鐘', els: ['pomodoro'] },
  ];
  const MIN = { battery: 180, pomodoro: 190, clock: 240, ai: 250 };
  const GROW = ['ai'];
  const FILL = ['clock', 'pomodoro', 'battery'];

  const shell = $('shell');
  const tabsEl = $('tabs');
  const bodyEl = $('body');
  const walkersEl = $('walkers');

  let settings = null;
  let progress = null;
  let actors = [];
  let battery = null;
  let roomOpen = false;
  let open = false;
  let sticky = false; // opened from a menu: stays until the mouse has been in and out
  let entered = false;
  let closedAt = 0;
  let page = 'home';
  let message = null; // { text, until }
  let parts = [];
  let ignored = true;
  let rev = 0; // bumped when the looks themselves change (home-made characters, custom sheets)
  const views = new Map();

  const user = () => actors.find((a) => a.kind === 'user');
  const cardW = () => Math.min(CARD.w, window.innerWidth - 20);
  const mid = () => window.innerWidth / 2;

  // ---- Pictures of the mates ---------------------------------------------------

  const tmp = document.createElement('canvas');
  const sil = document.createElement('canvas');
  const whole = () => Math.max(1, Math.round(window.devicePixelRatio || 1));
  // Device pixels per sprite pixel: whole, so the picture stays crisp, and rounded down, so a mate
  // is never taller than the space under the top of the screen (125 % -> 2, 150 % -> 3, 200 % -> 4).
  const unit = (k) => Math.max(1, Math.floor(2 * k * (window.devicePixelRatio || 1) + 1e-6));
  // The room-size figure, k times, with a one-pixel dark rim like the macOS island draws.
  function drawMate(canvas, actor, pose, frame, facing, k, now) {
    const dpr = window.devicePixelRatio || 1;
    const u = unit(k);
    const o = whole();
    const w = Sprites.MINI.W * u;
    const h = Sprites.MINI.H * u;
    if (canvas.width !== w + 2 * o || canvas.height !== h + 2 * o) {
      canvas.width = w + 2 * o;
      canvas.height = h + 2 * o;
    }
    // Every time: the display scaling can change while the canvas keeps its size.
    canvas.style.width = `${canvas.width / dpr}px`;
    canvas.style.height = `${canvas.height / dpr}px`;
    tmp.width = w;
    tmp.height = h;
    const t = tmp.getContext('2d');
    t.imageSmoothingEnabled = false;
    Common.drawMiniAt(t, u, 0, 0, actor, pose, frame, facing, now);
    sil.width = w;
    sil.height = h;
    const s = sil.getContext('2d');
    s.drawImage(tmp, 0, 0);
    s.globalCompositeOperation = 'source-in';
    s.fillStyle = '#1C1C1C';
    s.fillRect(0, 0, w, h);
    const g = canvas.getContext('2d');
    g.clearRect(0, 0, canvas.width, canvas.height);
    for (const [dx, dy] of [[o, 0], [-o, 0], [0, o], [0, -o]]) g.drawImage(sil, o + dx, o + dy);
    g.drawImage(tmp, o, o);
  }
  const mateSize = (k = 1) => {
    const dpr = window.devicePixelRatio || 1;
    const u = unit(k);
    return { w: (Sprites.MINI.W * u + 2 * whole()) / dpr, h: (Sprites.MINI.H * u + 2 * whole()) / dpr, rim: whole() / dpr };
  };

  // ---- Walkers ----------------------------------------------------------------

  function createView(actor, slot) {
    const el = document.createElement('div');
    el.className = 'walker';
    const pic = document.createElement('canvas');
    pic.className = 'pic';
    const bub = document.createElement('div');
    bub.className = 'bub hidden';
    const badge = document.createElement('div');
    badge.className = 'badge hidden';
    el.append(pic, bub, badge);
    walkersEl.append(el);
    // You and the residents keep to the left; AI partners take the right first, then alternate.
    const side = actor.kind === 'ai' ? (slot % 2 ? -1 : 1) : -1;
    const { w } = mateSize();
    const inner = BAR_HALF + w / 2 + 2;
    const v = { id: actor.id, actor, el, pic, bub, badge, side, slot, x: side * (inner + Math.min(190, Math.max(0, mid() - w / 2 - inner) + w)), target: null, pauseUntil: 0, facing: -side, key: '', badgeKey: '', say: '' };
    views.set(v.id, v);
    return v;
  }

  function syncActors() {
    const seen = new Set();
    let ai = 0;
    for (const a of actors) if (a.kind !== 'ai' || ++ai <= 6) seen.add(a.id);
    // Those who left go first, so a newcomer takes the place they stood in.
    for (const v of [...views.values()]) {
      if (seen.has(v.id)) continue;
      v.el.remove();
      views.delete(v.id);
    }
    for (const a of actors) {
      if (!seen.has(a.id)) continue;
      let v = views.get(a.id);
      if (!v) {
        const used = new Set([...views.values()].filter((o) => o.actor.kind === 'ai').map((o) => o.slot));
        let slot = 0;
        while (a.kind === 'ai' && used.has(slot)) slot++;
        v = createView(a, slot);
      }
      v.actor = a;
    }
  }

  function stepWalker(v, dt, now) {
    const a = v.actor;
    const size = mateSize();
    const inner = BAR_HALF + size.w / 2 + 2;
    // No further than the window goes (a narrow screen).
    const reach = Math.max(0, Math.min(a.kind === 'ai' ? 140 : 150, mid() - size.w / 2 - inner));
    let speed = WALK;
    if (a.state === 'leaving') {
      v.target = v.side * (inner + reach + 90);
      speed *= 1.5;
    } else if (a.state === 'wait') {
      v.target = v.side * (inner + 8 + Math.floor(v.slot / 2) * (size.w + 4));
      speed *= 1.6;
    } else if (a.state === 'done' || a.state === 'sleep') {
      v.target = null;
    } else if (v.target === null && now > v.pauseUntil) {
      // Somewhere nobody else on this side stands or is heading, so they don't walk into each other.
      const taken = [...views.values()].filter((o) => o !== v && o.side === v.side).map((o) => o.target ?? o.x);
      for (let tries = 0; tries < 8; tries++) {
        v.target = v.side * (inner + Math.min(4, reach) + Math.random() * Math.max(0, reach - 4));
        if (taken.every((t) => Math.abs(t - v.target) > size.w + 4)) break;
      }
    }
    let moving = false;
    if (v.target !== null) {
      const d = v.target - v.x;
      const step = speed * dt;
      if (Math.abs(d) <= step) {
        v.x = v.target;
        if (a.state !== 'wait' && a.state !== 'leaving') {
          v.target = null;
          v.pauseUntil = now + 1500 + Math.random() * 3500;
        }
      } else {
        v.x += Math.sign(d) * step;
        v.facing = Math.sign(d);
        moving = true;
      }
    }
    if (!moving && (a.state === 'wait' || a.state === 'done')) v.facing = -v.side;

    const { pose, frame } = Common.poseFor(a, { moving, dragging: false, now, atStation: false });
    const key = [a.skin, a.accessory, a.hue, pose, frame, v.facing, window.devicePixelRatio, rev].join('|');
    if (key !== v.key) {
      v.key = key;
      drawMate(v.pic, a, pose, frame, v.facing, 1, now);
    }
    const top = FEET - size.h + size.rim;
    v.el.style.transform = `translate(${Math.round(mid() + v.x - size.w / 2)}px, ${top}px)`;
    v.el.classList.toggle('hop', a.state === 'wait' && !moving);
    v.el.classList.toggle('gone', a.state === 'leaving' && Math.abs(v.x) > inner + reach + 40);

    const badge = a.state === 'wait' ? 'bang' : a.state === 'done' ? 'check' : '';
    if (badge !== v.badgeKey) {
      v.badgeKey = badge;
      v.badge.classList.toggle('hidden', !badge);
      v.badge.innerHTML = badge ? ic(badge, '', `color:var(--${badge === 'bang' ? 'yellow' : 'green'})`) : '';
    }
    // Above the head is above the top of the screen here, so the mark sits at the top edge, on the
    // shoulder away from the island.
    v.badge.style.top = `${Math.max(-6, 1 - top)}px`;
    v.badge.style.left = `${v.side > 0 ? size.w - 6 : -8}px`;
    v.say = Common.bubbleFor(a, now)?.text || '';
    if (!v.say && a.kind === 'user' && message && message.until > now) v.say = message.text;
    // On the side away from the island.
    const gap = size.w + (badge ? 12 : 4);
    v.bub.style.left = v.side > 0 ? `${gap}px` : '';
    v.bub.style.right = v.side > 0 ? '' : `${gap}px`;
  }

  // One bubble a side, or they pile up on each other: whoever waits for you first, then what you
  // say yourself, then whoever stands furthest out.
  function arrangeBubbles() {
    for (const side of [-1, 1]) {
      const rank = (v) => (v.actor.state === 'wait' ? 2000 : v.actor.kind === 'user' ? 1000 : 0) + Math.abs(v.x);
      const talkers = [...views.values()].filter((v) => v.side === side && v.say).sort((a, b) => rank(b) - rank(a));
      for (const v of views.values()) {
        if (v.side !== side) continue;
        const text = v === talkers[0] ? v.say : '';
        if (text !== v.bub.textContent) v.bub.textContent = text;
        v.bub.classList.toggle('hidden', !text);
      }
    }
  }

  // ---- Elements ---------------------------------------------------------------

  const plate = (cls, w) => {
    const el = document.createElement('div');
    el.className = `plate ${cls}`;
    el.style.width = `${Math.floor(w)}px`;
    return el;
  };
  const ring = (pct, color, size = 46, sw = 5) => {
    const r = (size - sw) / 2;
    const c = 2 * Math.PI * r;
    return `<svg viewBox="0 0 ${size} ${size}"><circle cx="${size / 2}" cy="${size / 2}" r="${r}" fill="none" stroke="rgba(255,255,255,.14)" stroke-width="${sw}"/>`
      + `<circle cx="${size / 2}" cy="${size / 2}" r="${r}" fill="none" stroke="${color}" stroke-width="${sw}" stroke-linecap="round" stroke-dasharray="${(c * Math.max(0, Math.min(100, pct))) / 100} ${c}"/></svg>`;
  };
  const clockText = (d) => `${d.getHours()}:${String(d.getMinutes()).padStart(2, '0')}`;

  const MAKE = {
    clock(w) {
      const compact = w < 330;
      const el = plate(`clock${compact ? ' compact' : ''}`, w);
      const pic = document.createElement('canvas');
      const box = document.createElement('div');
      el.append(pic, box);
      let key = '';
      let text = '';
      return {
        el,
        update(now) {
          const me = user();
          if (me) {
            const k = Math.max(1, Math.min(4, Math.floor((CARD.h - 69 - 32) * 0.95 / (Sprites.MINI.H * 2)), Math.floor((compact ? 64 : 130) / (Sprites.MINI.W * 2))));
            const { pose, frame } = Common.poseFor(me, { moving: false, dragging: false, now, atStation: false });
            const kk = [me.skin, me.accessory, me.hue, pose, frame, k, window.devicePixelRatio, rev].join('|');
            if (kk !== key) {
              key = kk;
              drawMate(pic, me, pose, frame, 1, k, now);
            }
          }
          const d = new Date(now);
          const html = message && message.until > now
            ? `<div class="msg">${esc(message.text)}</div>`
            : `<div class="time num">${clockText(d)}</div><div class="date">${d.getMonth() + 1}月${d.getDate()}日 週${'日一二三四五六'[d.getDay()]}</div>`;
          if (html !== text) {
            text = html;
            box.innerHTML = html;
          }
        },
      };
    },
    battery(w) {
      const el = plate('battery one', w);
      let key = '';
      return {
        el,
        update() {
          if (!battery) return;
          const pct = Math.round(battery.level * 100);
          const k = `${pct}|${battery.charging}`;
          if (k === key) return;
          key = k;
          const color = battery.charging ? 'var(--green)' : pct <= 20 ? 'var(--red)' : 'rgba(255,255,255,.9)';
          el.innerHTML = `<div class="dev"><div class="ring">${ring(pct, color)}${ic('laptop')}</div><small class="num">${pct}%${battery.charging ? ic('bolt') : ''}</small></div>`;
        },
      };
    },
    ai(w) {
      const el = plate(w < 400 ? 'compact' : '', w);
      el.innerHTML = `<div class="head">${ic('sparkle', '', 'color:var(--accent-deep)')}AI</div><div class="rows"></div>`;
      const rows = el.querySelector('.rows');
      const LOOK = { think: ['spin', 'orange'], work: ['spin', 'orange'], wait: ['bang', 'yellow'], done: ['check', 'green'] };
      let key = '';
      return {
        el,
        update(now) {
          const list = actors.filter((a) => a.kind === 'ai' && a.state !== 'leaving').slice(0, 8);
          const ago = (a) => {
            const m = Math.floor((now - (a.since || a.startedAt || now)) / 60000);
            return m < 1 ? '剛剛' : m < 60 ? `${m} 分` : `${Math.floor(m / 60)} 時`;
          };
          const k = list.map((a) => [a.id, a.name, a.state, a.label, ago(a)].join('~')).join('|') || 'none';
          if (k === key) return;
          key = k;
          rows.className = list.length ? 'rows' : 'empty';
          rows.innerHTML = list.length ? list.map((a) => {
            const [icon, color] = LOOK[a.state] || ['dot', ''];
            const tint = color ? `color:var(--${color})` : 'color:rgba(255,255,255,.3)';
            const label = a.state === 'work' && a.label ? a.label : Common.STATE_LABEL[a.state] || '';
            return `<div class="row"><em>${ic(icon, icon === 'spin' ? 'spin' : '', tint)}</em><b>${esc(a.name || 'AI')}</b><u style="${tint}">${esc(label)}</u><i>${ago(a)}</i></div>`;
          }).join('') : '還沒有 AI 在工作';
        },
      };
    },
    pomodoro(w) {
      const small = w < 440;
      const el = plate(`pomo${small ? ' small' : ''}`, w);
      const caps = (k, list) => list.map((n) => `<div class="cap" data-k="${k}" data-n="${n}">${n}</div>`).join('');
      el.innerHTML = `<div class="pring"><svg viewBox="0 0 136 136"><circle cx="68" cy="68" r="63" fill="none" stroke="rgba(255,255,255,.14)" stroke-width="10"/>`
        + `<circle class="arc" cx="68" cy="68" r="63" fill="none" stroke-width="10" stroke-linecap="round"/></svg><div class="num"><small></small><span></span></div></div>`
        + `<div class="opts"><div class="opt"><span>專注</span>${caps('focus', [15, 25, 50])}</div><div class="opt"><span>休息</span>${caps('break', [5, 10, 15])}</div>`
        + '<div class="opt go-row"><div class="cap go" data-go="1"></div></div></div>';
      const arc = el.querySelector('.arc');
      const label = el.querySelector('small');
      const digits = el.querySelector('.pring span');
      const go = el.querySelector('.go');
      const C = 2 * Math.PI * 63;
      el.addEventListener('click', (e) => {
        const cap = e.target.closest('.cap');
        if (!cap) return;
        if (cap.dataset.go) desk.invoke('focus:toggle');
        else desk.invoke('settings:set', { pomodoro: { ...settings.pomodoro, [cap.dataset.k]: Number(cap.dataset.n) } });
      });
      let key = '';
      return {
        el,
        update(now) {
          const f = user()?.focus;
          const pomo = settings.pomodoro || { focus: 25, break: 5 };
          const left = f ? Math.max(0, f.endsAt - now) : pomo.focus * 60000;
          const k = [f?.phase, Math.ceil(left / 1000), pomo.focus, pomo.break].join('|');
          if (k === key) return;
          key = k;
          arc.setAttribute('stroke', f?.phase === 'break' ? 'var(--green)' : f ? 'var(--accent)' : 'rgba(255,255,255,.3)');
          arc.setAttribute('stroke-dasharray', `${C * (f ? left / f.total : 1)} ${C}`);
          label.textContent = f?.phase === 'break' ? '休息' : '專注';
          digits.textContent = mmss(left);
          go.innerHTML = f ? `${ic('stop')}停止` : `${ic('play')}開始`;
          el.querySelectorAll('.cap[data-k]').forEach((c) => c.classList.toggle('sel', pomo[c.dataset.k] === Number(c.dataset.n)));
        },
      };
    },
  };

  // Everyone starts at their narrowest; the clock takes its wide form when there is room, then the
  // growers share what is left (with none on the page, the first filler takes it all).
  function widths(els, total) {
    const w = Object.fromEntries(els.map((e) => [e, MIN[e]]));
    let left = total - els.reduce((s, e) => s + MIN[e], 0) - CARD.gap * (els.length - 1);
    let grow = els.filter((e) => GROW.includes(e));
    if (els.includes('clock') && grow.length && left >= 90) {
      w.clock = 330;
      left -= 90;
    }
    if (!grow.length) grow = [FILL.find((e) => els.includes(e))].filter(Boolean);
    for (const e of grow) w[e] += Math.max(0, left) / grow.length;
    return w;
  }

  function build() {
    document.documentElement.style.setProperty('--card-w', `${cardW()}px`);
    bodyEl.querySelectorAll('.page.made').forEach((p) => p.remove());
    parts = [];
    for (const p of PAGES) {
      const els = p.els.filter((e) => e !== 'battery' || battery);
      const total = cardW() - CARD.side * 2;
      // Too narrow for all of them: the last ones wait for a wider screen.
      while (els.length > 1 && els.reduce((s, e) => s + MIN[e], 0) + CARD.gap * (els.length - 1) > total) els.pop();
      const w = widths(els, total);
      const pg = document.createElement('div');
      pg.className = 'page made';
      pg.dataset.id = p.id;
      for (const e of els) {
        const part = MAKE[e](w[e]);
        pg.append(part.el);
        parts.push({ page: p.id, ...part });
      }
      bodyEl.prepend(pg);
    }
    for (const id of Object.keys(FRAME)) {
      if (bodyEl.querySelector(`.page[data-id="${id}"]`)) continue;
      const pg = document.createElement('div');
      pg.className = 'page';
      pg.dataset.id = id;
      pg.append(document.createElement('iframe'));
      bodyEl.append(pg);
    }
    go(page);
  }

  function drawTabs() {
    tabsEl.innerHTML = PAGES.map((p) => `<div class="tab ${p.id === page ? 'sel' : ''}" data-p="${p.id}">${p.icons.map((i) => ic(i)).join('')}${p.title ? `<span class="t">${p.title}</span>` : ''}</div>`).join('')
      + `<div class="pair"><div class="half ${roomOpen ? 'sel' : ''}" data-room="1">${ic('house')}<span class="t">房間</span></div>`
      + `<div class="half ${page === 'mates' ? 'sel' : ''}" data-p="mates">${ic('people')}<span class="t">夥伴</span></div></div>`
      + `<div class="tab ${page === 'settings' ? 'sel' : ''}" data-p="settings">${ic('gear')}</div>`;
  }
  function drawStatus() {
    if (!progress) return;
    $('status').innerHTML = `<div class="chip">Lv ${progress.level}</div><div class="chip coin num"><i></i>${progress.coins}</div>`;
  }

  // `arg`: the guild book's tab to turn to (e.g. 'gacha', 'equip:user').
  function go(id, arg) {
    page = id;
    drawTabs();
    bodyEl.querySelectorAll('.page').forEach((p) => p.classList.toggle('on', p.dataset.id === id));
    shell.style.setProperty('--h', `${TALL.has(id) ? CARD.tall : CARD.h}px`);
    const frame = FRAME[id] && bodyEl.querySelector(`.page[data-id="${id}"] iframe`);
    if (!frame) return;
    if (!frame.getAttribute('src')) frame.src = `../${FRAME[id]}/index.html?docked=1${arg ? `&tab=${encodeURIComponent(arg)}` : ''}`;
    else if (arg) frame.contentWindow?.postMessage({ guildTab: arg }, '*');
  }

  tabsEl.addEventListener('click', (e) => {
    if (e.target.closest('[data-room]')) return desk.send('isle:room');
    const t = e.target.closest('[data-p]');
    if (t) go(t.dataset.p);
  });

  // ---- Opening and closing ------------------------------------------------------

  function setOpen(on) {
    if (on === open) return;
    // Away for more than three minutes: back to the first page.
    if (on && !sticky && closedAt && Date.now() - closedAt > 180000) go('home');
    open = on;
    shell.classList.toggle('open', on);
    walkersEl.classList.toggle('away', on);
    if (!on) {
      sticky = false;
      entered = false;
      closedAt = Date.now();
    }
  }
  // Clicks pass through the window except over the island, the card or a mate.
  function setIgnore(on) {
    if (on === ignored) return;
    ignored = on;
    // The embedded pages keep their own mouse events: while clicks pass through, they stand aside so
    // a pointer arriving straight over one is still seen here.
    document.body.classList.toggle('pass', on);
    desk.send('mouse:ignore', on);
  }
  const inside = (el, x, y, slack = 0) => {
    const r = el.getBoundingClientRect();
    return x >= r.left - slack && x <= r.right + slack && y >= r.top - slack && y <= r.bottom + slack;
  };
  // Over the island as it is going to be, not as it is halfway through growing or shrinking:
  // a pointer on a mate beside the bar is on the card it opens from the first frame, so the card
  // doesn't close again under it.
  const onIsland = (x, y, slack = 0) => {
    const w = open ? cardW() : 2 * BAR_HALF;
    const top = open ? 1 : 3.5;
    const h = open ? (TALL.has(page) ? CARD.tall : CARD.h) : 36;
    return Math.abs(x - mid()) <= w / 2 + slack && y >= top - slack && y <= top + h + slack;
  };
  document.addEventListener('mousemove', (e) => {
    let over = onIsland(e.clientX, e.clientY, open ? 6 : 0);
    if (!over && !open) for (const v of views.values()) over ||= inside(v.pic, e.clientX, e.clientY);
    if (over) {
      entered = true;
      setOpen(true);
      setIgnore(false);
    } else {
      if (!(sticky && !entered)) setOpen(false);
      setIgnore(true);
    }
  });
  document.documentElement.addEventListener('mouseleave', (e) => {
    // Onto an embedded page, not out of the window.
    if (open && e.clientY >= 1 && onIsland(e.clientX, e.clientY)) return;
    if (!(sticky && !entered)) setOpen(false);
    setIgnore(true);
  });
  window.addEventListener('keydown', (e) => {
    if (e.key !== 'Escape') return;
    setOpen(false);
    setIgnore(true); // the next mouse move says where the pointer really is
  });
  window.addEventListener('resize', build);

  // ---- The loop -----------------------------------------------------------------

  let last = performance.now();
  let lobeKey = '';
  function frame(t) {
    const dt = Math.min(0.05, (t - last) / 1000);
    last = t;
    const now = Date.now();
    requestAnimationFrame(frame); // first: one bad frame must not stop the island for good
    for (const v of views.values()) stepWalker(v, dt, now);
    arrangeBubbles();
    if (open) for (const p of parts) if (p.page === page) p.update(now);

    const f = user()?.focus;
    const pct = battery ? Math.round(battery.level * 100) : null;
    const right = f ? `${mmss(Math.max(0, f.endsAt - now))}|${f.phase}` : clockText(new Date(now));
    const key = `${pct}|${battery?.charging}|${right}`;
    if (key !== lobeKey) {
      lobeKey = key;
      const tint = battery?.charging ? 'color:var(--green)' : pct !== null && pct <= 20 ? 'color:var(--red)' : '';
      $('lobe-left').innerHTML = pct === null ? '' : `${ic('battery', '', tint)}<span class="num">${pct}%</span>`;
      const color = f ? `color:var(--${f.phase === 'break' ? 'green' : 'accent'})` : '';
      $('lobe-right').innerHTML = f ? `${ic(f.phase === 'break' ? 'cup' : 'timer', '', color)}<span style="${color}">${right.split('|')[0]}</span>` : right;
    }
  }

  // ---- Wiring -------------------------------------------------------------------

  desk.on('actors', (list) => {
    actors = list;
    syncActors();
  });
  desk.on('progress', (p) => {
    progress = p;
    drawStatus();
  });
  const useLooks = (s) => {
    Sprites.useCustoms(s.characters?.customs);
    Sprites.useDrawings(s.characters?.drawings);
    rev += 1;
  };
  desk.on('settings', (s) => {
    settings = s;
    useLooks(s);
  });
  desk.on('assets', (a) => {
    Common.loadSheets(a);
    rev += 1;
  });
  desk.on('fx', (f) => {
    if (f.type === 'toast' && f.text) message = { text: f.text, until: Date.now() + 4000 };
  });
  desk.on('isle', (s) => {
    roomOpen = !!s.roomOpen;
    drawTabs();
  });
  // "Change character…" and friends: the card opens on that page and waits for the mouse.
  desk.on('dock:open', ({ pane, tab }) => {
    sticky = true;
    entered = false;
    go(pane === 'settings' ? 'settings' : 'mates', tab);
    setOpen(true);
  });

  desk.invoke('init').then((init) => {
    settings = init.settings;
    progress = init.progress;
    actors = init.actors;
    useLooks(settings);
    Common.loadSheets(init.assets);
    build();
    drawStatus();
    syncActors();
    requestAnimationFrame(frame);
    navigator.getBattery?.().then((b) => {
      battery = b;
      build();
    }).catch(() => {});
  });
})();
