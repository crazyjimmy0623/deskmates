// A newer version, told by the island itself: the black bar grows to both sides (the mates beside it are
// pushed along), says which version on the left with "Update & Restart" on the right, and after a few
// seconds is its own size again. From then on a small ring sits beside the clock; the card has the same
// button at its top right. As the ball: the ring is in its bar (orb.html). One black shape all along,
// nothing new beside it. A copy of the Mac's Island/IslandUpdate.swift: keep the numbers in step.
//
// What there is to say comes from the main process (updater.js): { kind, version, fresh, hushed } or null.
//   kind: 'offer' (downloaded, waiting), 'busy' (going in now), 'failed', 'done' (just updated)
(function () {
  const RING = 15;       // the ring beside the clock
  const WITH_RING = 90;  // the lobes' width with it there (76 without)

  // The sign, `size` across: a thin ring with an arrow down (there is one), "!" (it failed) or a tick (done);
  // going in, an arc that turns. Drawn as inline SVG so that the ball's page (orb.html) can use it too.
  const MARK = {
    offer: 'M11 6.4v8.6M7.4 11.6 11 15.2l3.6-3.6', failed: 'M11 6v6.2M11 15.7v.1', done: 'M6.9 11.4l2.9 2.9 5.4-6',
  };
  function ring(kind, size, color) {
    const line = Math.max(1.5, size / 11) * (22 / size);
    const r = 11 - line / 2;
    const c = color || (kind === 'done' ? 'var(--green)' : kind === 'failed' ? 'var(--yellow)' : 'var(--accent)');
    const at = 'fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round"';
    return `<svg class="uring ${kind}" width="${size}" height="${size}" viewBox="0 0 22 22" style="color:${c}" aria-hidden="true">`
      + `<circle cx="11" cy="11" r="${r}" ${at} stroke-width="${line}"${kind === 'busy' ? ' opacity=".25"' : ''}/>`
      + (kind === 'busy' ? `<circle class="arc" cx="11" cy="11" r="${r}" ${at} stroke-width="${line}" stroke-dasharray="${2 * Math.PI * r * 0.28} 99"/>`
        : `<path d="${MARK[kind]}" ${at} stroke-width="${kind === 'failed' ? 2.6 : 2.3}"/>`) + '</svg>';
  }

  function words(say, L) {
    const v = say.version;
    return {
      offer: { text: L(`${v} 可以更新了`, `${v} is ready`), button: L('更新並重新啟動', 'Update & Restart'), act: 'go', wait: true },
      busy: { text: L('正在更新', 'Updating'), side: L('馬上回來', 'Back in a moment') },
      failed: { text: L('沒有更新成功', 'Couldn’t update'), button: L('下載', 'Download'), act: 'get', wait: true },
      done: { text: L(`已更新到 ${v}`, `Updated to ${v}`), button: L('更新內容', 'What’s New'), act: 'notes', plain: true },
    }[say.kind];
  }
  // Put away for a day ("Later"): the island keeps quiet, only Settings still says it.
  const shown = (say) => (say && !(say.hushed && say.kind !== 'done') ? say : null);

  // h: { shell, L, esc, icon(name), send(action), clear(), over(), open(), resize(lobe, was, lobe at rest),
  //   sound(), rest, orb(), alert() }
  function create(h) {
    let given = null;      // as main has it
    let say = null;        // what the island has to say of it
    let speaking = false;
    let until = 0;
    let need = WITH_RING;
    let key = '';
    let hush = 0;          // how faint a mate crossing the bar is while it speaks (0…1)
    let orbDone = 0;
    let told = '';
    const el = document.createElement('div');
    el.className = 'say';
    h.shell.append(el);
    el.addEventListener('click', (e) => {
      const act = e.target.closest('[data-up]')?.dataset.up;
      if (act) { h.send(act); if (act === 'notes') until = 0; } else h.open();
    });

    // The words go in before the bar moves, so the last ones are never seen leaving.
    function draw() {
      if (!say) return;
      const w = words(say, h.L);
      const k = JSON.stringify([say.kind, w]);
      if (k === key) return;
      key = k;
      el.innerHTML = `<div class="sl">${ring(say.kind, 22)}<span>${h.esc(w.text)}</span></div><div class="sr">`
        + (w.side ? `<span class="aside">${h.esc(w.side)}</span>` : '')
        + (w.wait ? `<button type="button" class="later" data-up="later" title="${h.L('晚點再說', 'Later')}" aria-label="${h.L('晚點再說', 'Later')}">${h.icon('xmark')}</button>` : '')
        + (w.button ? `<button type="button" class="act${w.plain ? '' : ' pri'}" data-up="${w.act}">${h.esc(w.button)}</button>` : '') + '</div>';
      // Both sides as wide as the wider one, so the bar stays centred on the island.
      need = Math.ceil(Math.max(el.firstChild.offsetWidth, el.lastChild.offsetWidth, WITH_RING));
    }
    const speak = (s) => { until = Date.now() + s * 1000; h.sound(); };
    let lobe = h.rest;
    function size() {
      const want = speaking ? need : say ? WITH_RING : h.rest;
      if (want === lobe) return;
      const was = lobe;
      lobe = want;
      h.resize(want, was, say ? WITH_RING : h.rest); // (the battery and the clock stay where they are while it speaks)
    }

    return {
      set(next) {
        given = next || null;
        const was = say?.kind;
        say = shown(given);
        // Pressed, or it went wrong: the island says so (with the card open, its button does).
        if (say && say.kind !== was && (say.kind === 'busy' || say.kind === 'failed')) until = Date.now() + 6000;
        draw();
      },
      redraw: draw, // another language, the font just loaded
      measure() { key = ''; draw(); size(); },
      step(dt) {
        const now = Date.now();
        hush = speaking ? Math.min(1, hush + dt * 7) : Math.max(0, hush - dt * 4);
        if (!say && !speaking && lobe === h.rest) return;
        const fresh = say?.kind === 'offer' && say.fresh && told !== say.version;
        if (h.orb()) { // the ball: a glow the first time; just updated, the tick stays 8 seconds
          if (fresh) { told = say.version; h.alert(); h.sound(); h.send('told'); }
          if (say?.kind === 'done') { orbDone ||= now; if (now - orbDone > 8000) h.send('shown'); }
        }
        const clear = h.clear();
        if (say && clear && !speaking) {
          if (say.kind === 'done' && !until) speak(6);
          else if (fresh) { told = say.version; speak(8); h.send('told'); }
        }
        if (speaking && h.over()) until = Math.max(until, now + 800); // the pointer is on it: waits for you
        const on = !!say && clear && (now < until || say.kind === 'busy');
        if (speaking && !on && clear && say?.kind === 'done') h.send('shown');
        if (on !== speaking) { speaking = on; h.shell.classList.toggle('speaking', on); }
        size();
      },
      get speaking() { return speaking; },
      get hush() { return hush; },
      get kind() { return say?.kind || ''; },
      // Beside the clock.
      ring: () => (say ? ring(say.kind, RING) : ''),
      // The card's top right.
      chip() {
        if (!say) return '';
        const w = words(say, h.L);
        const pri = say.kind === 'offer';
        const text = pri ? h.L(`更新到 ${say.version}`, `Update to ${say.version}`) : w.text;
        return `<button type="button" class="uchip${pri ? ' pri' : ''}"${w.act ? ` data-up="${w.act}"` : ''} title="${h.esc(w.button || text)}">${pri ? h.icon('down') : ring(say.kind, 14)}${h.esc(text)}</button>`;
      },
      // Settings › Data: also while it is put away.
      row(row, act, pill) {
        if (!given || given.kind === 'done') return '';
        const w = words(given, h.L);
        const label = h.L(`Deskmates ${given.version} 可以更新了`, `Deskmates ${given.version} is available`);
        return row('down', label, label, (w.button ? pill(h.esc(w.button), true, `data-up="${w.act}"`) : `<span class="aside">${h.esc(w.text)}</span>`)
          + act(h.L('更新內容', 'What’s New'), 'data-up="notes"'));
      },
      state: () => JSON.stringify(given),
    };
  }

  window.IsleUpdate = { ring, words, shown, create, RING, WITH_RING };
})();
