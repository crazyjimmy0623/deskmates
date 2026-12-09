// The ball's resting bar grows into the card the way the Mac's island does (IslandView,
// CardLayout.current): one spring (IslandController.open: response 0.42, damping 0.72 opening, 1
// closing) takes a rounded rectangle from the bar, where it is and as black as it is, to the card
// (the black clears into the glass over the first half), the card's contents grow from 0.7 to full size around the
// ball and fade in between 0.6 and 0.9 of the way. Every frame only moves a clip and a transform,
// so nothing inside the card is laid out or painted again.
function createOrbMotion({ shell, rim, ink, content }) {
  const reduced = matchMedia('(prefers-reduced-motion: reduce)');
  const BAR_H = 30; // the bar the ball rests as (orb.html .g-lobe): this high, as wide as what it says
  let barW = 60;
  const RADIUS = 40; // CardLayout.radius
  const open = { value: 0, velocity: 0, target: 0, damping: 1 };
  let frame = 0, previous = 0, active = false;
  let width = 0, height = 0, anchorX = 0, anchorY = 0;

  function draw() {
    if (!active) return;
    const p = Math.max(0, open.value);
    if (!width || !height || p < 0.002) {
      shell.style.visibility = 'hidden';
      shell.style.clipPath = 'inset(50%)'; // nothing of it, whatever inside it says it is visible
      content.style.opacity = '0';
      return;
    }
    const lerp = (a, b) => a + (b - a) * p;
    const x = lerp(anchorX - barW / 2, 0), y = lerp(anchorY - BAR_H / 2, 0);
    const w = lerp(barW, width), h = lerp(BAR_H, height);
    const r = Math.min(lerp(BAR_H / 2, RADIUS), w / 2, h / 2);
    const glass = Math.min(Math.max(p / 0.5, 0), 1);
    const px = (v) => v.toFixed(2) + 'px';
    shell.style.visibility = '';
    shell.style.clipPath = `xywh(${px(x)} ${px(y)} ${px(w)} ${px(h)} round ${px(r)})`;
    rim.style.transform = `translate(${px(x)}, ${px(y)})`;
    rim.style.width = px(w);
    rim.style.height = px(h);
    rim.style.borderRadius = px(r);
    rim.style.opacity = glass.toFixed(3); // the bar has no bright edge
    ink.style.opacity = (1 - glass).toFixed(3);
    content.style.transformOrigin = `${px(anchorX)} ${px(anchorY)}`;
    content.style.transform = `scale(${(0.7 + 0.3 * Math.min(p, 1.05)).toFixed(4)})`;
    content.style.opacity = Math.min(Math.max((p - 0.6) / 0.3, 0), 1).toFixed(3);
  }

  // Spring.step: k = (2π / response)², c = 4π · damping / response, in 1/240 s steps.
  function step(dt) {
    const k = (2 * Math.PI / 0.42) ** 2, c = 4 * Math.PI * open.damping / 0.42;
    while (dt > 0) {
      const h = Math.min(dt, 1 / 240);
      open.velocity += (k * (open.target - open.value) - c * open.velocity) * h;
      open.value += open.velocity * h;
      dt -= h;
    }
  }
  function settle() {
    cancelAnimationFrame(frame);
    frame = 0;
    open.value = open.target;
    open.velocity = 0;
    draw();
  }
  function tick(now) {
    step(Math.min((now - previous) / 1000, 1 / 30));
    previous = now;
    if (Math.abs(open.value - open.target) < 0.002 && Math.abs(open.velocity) < 0.04) settle();
    else {
      draw();
      frame = requestAnimationFrame(tick);
    }
  }
  // Leaving orb mode: hand the shell and the contents back to the island's own CSS.
  function release() {
    active = false;
    open.target = 0;
    settle();
    for (const k of ['clip-path', 'visibility']) shell.style.removeProperty(k);
    for (const k of ['transform', 'transform-origin', 'opacity']) content.style.removeProperty(k);
    rim.removeAttribute('style');
    ink.removeAttribute('style');
  }
  reduced.addEventListener('change', () => { if (reduced.matches) settle(); });
  return {
    get value() { return open.value; },
    // How wide the bar is now (orb.js lobes, by way of main).
    bar(w) {
      if (!(w > 0) || w === barW) return;
      barW = w;
      draw();
    },
    geometry(w, h, x, y) {
      if (w === width && h === height && x === anchorX && y === anchorY) return;
      width = w; height = h; anchorX = x; anchorY = y;
      draw();
    },
    // The ball was picked up and carried off with the card open: shrinking back into the spot it left
    // would point at nothing, so the card just fades where it is.
    cut() {
      if (!active || open.value < 0.002) return;
      cancelAnimationFrame(frame);
      frame = 0;
      open.target = 0;
      open.velocity = 0;
      shell.animate([{ opacity: 1 }, { opacity: 0 }], { duration: 120, easing: 'ease-out', fill: 'forwards' });
      // Gone at the end of it, by a timer: an animation's finish can be held back (a hidden window).
      setTimeout(() => {
        for (const a of shell.getAnimations()) a.cancel();
        if (open.target === 0 && !frame) { open.value = 0; draw(); }
      }, 130);
    },
    // Closed for a while and still showing (no frames came to finish it): gone now.
    hide() {
      if (!active || open.target !== 0 || open.value < 0.002) return;
      for (const a of shell.getAnimations()) a.cancel();
      settle();
    },
    open(on, orbMode) {
      if (!orbMode) {
        if (active) release();
        return;
      }
      const next = Number(on);
      if (open.target === next && active) return;
      active = true;
      open.target = next;
      open.damping = next ? 0.72 : 1; // a bounce opening, none closing (it would flicker around 0)
      if (reduced.matches) { settle(); return; }
      if (!frame) { previous = performance.now(); frame = requestAnimationFrame(tick); }
    },
  };
}
