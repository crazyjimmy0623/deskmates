const { screen } = require('electron');

const SIZE = 48; // the ball
// The window is wider and taller than the ball: the time and music capsule beside it (either side,
// away from the screen's edge) and a mate standing on top. orb.html lays out the same numbers. Only
// what is drawn takes the pointer (setShape): the rest belongs to the app underneath.
const PADX = 132, TOP = 38, BOTTOM = 4;
const W = SIZE + 2 * PADX, H = TOP + SIZE + BOTTOM;
const BAR_REACH = 60; // how far the resting bar reaches past the ball's side (orb.js lobes)
const clamp = (v, max) => Math.round(Math.max(0, Math.min(v, max)));

// Whether the primary (physical) mouse button is still down, for a drag whose pointer-up was missed.
let buttonDown;
function primaryDown() {
  if (buttonDown !== undefined) return buttonDown ? buttonDown() : true;
  try {
    const user32 = require('koffi').load('user32.dll');
    const keyState = user32.func('int16_t __stdcall GetAsyncKeyState(int key)');
    const metric = user32.func('int __stdcall GetSystemMetrics(int index)');
    // GetAsyncKeyState reports physical buttons, so a swapped mouse asks for the right one.
    buttonDown = () => keyState(metric(23) ? 2 : 1) < 0;
  } catch {
    buttonDown = null;
  }
  return buttonDown ? buttonDown() : true;
}

// Store fractions of the usable area so a DPI, taskbar, or resolution change keeps the ball reachable.
function orbBounds(area, spot) {
  const width = Math.max(0, area.width - SIZE);
  const height = Math.max(0, area.height - SIZE);
  return {
    x: area.x + clamp(Number.isFinite(spot?.x) ? spot.x * width : width - 12, width),
    y: area.y + clamp(Number.isFinite(spot?.y) ? spot.y * height : height / 2, height),
    width: SIZE, height: SIZE,
  };
}

class Orb {
  constructor(window, store) {
    this.window = window;
    this.store = store;
    this.side = '';
    this.parts = [];
    this.full = false;
    this.restore();
    // Windows hit-tests (and draws) only the circle, the capsule and the mate: the transparent rest
    // belongs to the app underneath.
    this.circle = Array.from({ length: SIZE }, (_, y) => {
      const dx = Math.sqrt((SIZE / 2) ** 2 - (y + 0.5 - SIZE / 2) ** 2);
      const x = Math.ceil(SIZE / 2 - dx);
      return { x: PADX + x, y: TOP + y, width: SIZE - 2 * x, height: 1 };
    });
    this.applyShape();
  }

  // The page says what it draws besides the ball (capsule, mate), and whether the drop is wobbling
  // past its round outline (then the whole window, for a moment).
  shape(info) {
    const ok = r => r && [r.x, r.y, r.width, r.height].every(Number.isFinite) && r.width > 0 && r.height > 0;
    this.parts = (Array.isArray(info?.rects) ? info.rects : []).filter(ok).slice(0, 4).map(r => {
      const x = Math.max(0, Math.floor(r.x)), y = Math.max(0, Math.floor(r.y));
      return { x, y, width: Math.min(W - x, Math.ceil(r.x + r.width) - x), height: Math.min(H - y, Math.ceil(r.y + r.height) - y) };
    }).filter(r => r.width > 0 && r.height > 0);
    this.full = !!info?.full;
    this.applyShape();
  }

  applyShape() {
    if (this.window.isDestroyed() || !this.circle) return;
    this.window.setShape(this.moving || this.full ? [{ x: 0, y: 0, width: W, height: H }] : [...this.circle, ...this.parts]);
  }

  // Where the ball is on the screen (the window holds more around it).
  ball() {
    const b = this.window.getBounds();
    return { x: b.x + PADX, y: b.y + TOP, width: SIZE, height: SIZE };
  }

  place(x, y) {
    const b = this.window.getBounds();
    if (b.x !== x - PADX || b.y !== y - TOP || b.width !== W || b.height !== H) this.window.setBounds({ x: x - PADX, y: y - TOP, width: W, height: H });
  }

  // The capsule goes on the side with more room: left of a ball on the right half of its screen.
  tellSide() {
    const b = this.ball();
    const a = screen.getDisplayMatching(b).workArea;
    // Where the lobes can grow: either side of the ball (the time left, the song right), or, by a
    // screen's edge, both to the side with room.
    const roomL = b.x - a.x, roomR = a.x + a.width - b.x - SIZE;
    const side = roomL >= 110 && roomR >= 110 ? 'both' : roomL > roomR ? 'left' : 'right';
    if (side === this.side || this.window.isDestroyed()) return;
    this.side = side;
    this.window.webContents.send('isle', { side });
  }

  display() {
    const id = this.store.settings.island?.orbPosition?.display;
    return screen.getAllDisplays().find(d => d.id === id) || screen.getPrimaryDisplay();
  }

  restore() {
    if (this.moving || this.docking) return;
    const a = this.display().workArea;
    const b = orbBounds(a, this.store.settings.island?.orbPosition);
    // At rest it is a bar wider than the ball: all of it on the screen.
    const x = Math.max(a.x + BAR_REACH, Math.min(a.x + a.width - SIZE - BAR_REACH, b.x));
    this.place(a.width > SIZE + 2 * BAR_REACH ? x : b.x, b.y);
    this.tellSide();
  }

  // Dragging: the page asks for a step every frame it draws (orb.js), and the ball goes where the
  // pointer is, keeping the spot it was picked up by. Windows' own move loop (SC_MOVE) would hold the
  // whole main process while it runs: the island, the card and the ball's messages all stood still.
  // A drag or a dock that never finished (its end was missed) would refuse every pull after it: the
  // ball could be pointed at and opened but no longer moved. Stale ones are let go of here.
  // Into deskmates.log too (windows.js sets log), so a ball that got stuck can be looked up after.
  warn(text) {
    console.warn('[orb]', text);
    try { this.log?.(text); } catch { /* nowhere to write */ }
  }

  unstick() {
    const now = Date.now();
    if (this.docking && now - this.docking > 1500) {
      this.warn('cleared a dock that never finished');
      this.docking = false;
    }
    if (this.moving && now - this.moving.last > 1000 && !primaryDown()) {
      this.warn('cleared a drag that never ended');
      this.endMove();
    }
  }

  move(at, grabbed = false) {
    this.unstick();
    if (this.moving || this.docking || !this.window.isVisible()) {
      this.warn(`pull refused (${this.moving ? 'moving' : this.docking ? 'docking' : 'hidden'})`);
      return;
    }
    const start = this.ball();
    // Held by the spot it was pressed on: by the time the page says it moves, the pointer is already
    // a few pixels on, and the ball would stay that far behind it all the way.
    // at: where in the window it was pressed (the page's own screen coordinates go stale while main
    // moves the window).
    const inWindow = at && Number.isFinite(at.x) && Number.isFinite(at.y) && at.x >= 0 && at.x <= W && at.y >= 0 && at.y <= H;
    const cur = screen.getCursorScreenPoint();
    const p = inWindow ? { x: start.x - PADX + Math.round(at.x), y: start.y - TOP + Math.round(at.y) } : cur;
    // grabbed: carried off the island at the top of the screen. Its button is held over the island's
    // window, so this page never sees it let go: the button itself says when.
    // pos/vel: the ball on a spring behind the pointer (step), so it lags a fast pull and overshoots a
    // sudden stop, like something with weight, rather than being glued to the cursor.
    this.moving = { start, dx: p.x - start.x, dy: p.y - start.y, last: Date.now(), grabbed,
      pos: { x: start.x, y: start.y }, vel: { x: 0, y: 0 }, t: Date.now(), target: { x: start.x, y: start.y } };
    // The whole window while held: the stretched drop reaches past the round outline.
    this.applyShape();
    // If the page stops asking (hidden, crashed), the drag still ends when the button is let go.
    // The same when its let-go went missing while the page keeps asking: the button up two looks
    // running (the page's own 'drop' comes within a frame), it is set down, not stuck to the pointer.
    let up = 0;
    this.watch = setInterval(() => {
      if (!this.moving) return clearInterval(this.watch);
      up = primaryDown() ? 0 : up + 1;
      if (!up) return;
      if (this.moving.grabbed || Date.now() - this.moving.last > 250 || up >= 2) {
        if (up >= 2 && !this.moving.grabbed) this.warn('set down: the button was up and nobody said so');
        this.step();
        this.endMove();
      }
    }, this.moving.grabbed ? 30 : 100);
  }

  step() {
    if (!this.moving || this.window.isDestroyed()) return;
    this.moving.last = Date.now();
    const p = screen.getCursorScreenPoint();
    const a = screen.getDisplayNearestPoint(p).bounds;
    const x0 = Math.round(Math.max(a.x - SIZE / 2, Math.min(a.x + a.width - SIZE / 2, p.x - this.moving.dx)));
    const y0 = Math.round(Math.max(a.y - SIZE / 2, Math.min(a.y + a.height - SIZE / 2, p.y - this.moving.dy)));
    const m = this.moving, now = Date.now();
    // Near where it docks, drawn to it (windows.js dockPull).
    let x = x0, y = y0;
    if (this.onDrag) ({ x, y } = this.onDrag(x0, y0, !m.pulled) || { x, y });
    m.pulled = true;
    // Carried off the bar: the button is held over the island's window, so the drop's page gets no
    // pointer moves of its own to stretch by (orb.js sim.px).
    if (m.grabbed) this.window.webContents.send('isle', { pointer: { x: p.x, y: p.y } });
    const dt = Math.min(0.05, (now - m.t) / 1000);
    m.t = now;
    m.target = { x, y };
    // A stiff, slightly underdamped spring: ~0.1 s behind a quick pull, a small overshoot on a stop.
    const k = (2 * Math.PI / 0.13) ** 2, c = 4 * Math.PI * 0.62 / 0.13;
    for (let h = 1 / 240, left = dt; left > 1e-6; left -= h) {
      const st = Math.min(h, left);
      for (const ax of ['x', 'y']) {
        m.vel[ax] += (-k * (m.pos[ax] - m.target[ax]) - c * m.vel[ax]) * st;
        m.pos[ax] += m.vel[ax] * st;
      }
    }
    this.place(Math.round(m.pos.x), Math.round(m.pos.y));
  }

  endMove() {
    const m = this.moving;
    if (!m) return false;
    this.moving = false;
    clearInterval(this.watch);
    this.onDrag?.(null);
    if (this.window.isDestroyed()) return false;
    // Let go: the ball goes where the pointer is now; how far behind it still was, and how fast it was
    // going, the page plays out as the drop sliding the rest of the way (orb.js moveEnded).
    // Let go by the bar at the top, or thrown at it: straight up into it from where it is, with no
    // landing first (windows.js dockIfAtTop).
    const ahead = { x: m.pos.x + m.vel.x * 0.12, y: m.pos.y + m.vel.y * 0.12 };
    if (this.dockTest && this.onDrop && [m.target, m.pos, ahead].some(p => this.dockTest(p.x, p.y))) {
      this.place(Math.round(m.pos.x), Math.round(m.pos.y));
      this.window.webContents.send('isle', { moveEnded: true, docking: true });
      this.onDrop(true);
      return true;
    }
    const fling = { x: m.pos.x - m.target.x, y: m.pos.y - m.target.y, vx: m.vel.x, vy: m.vel.y };
    this.place(m.target.x, m.target.y);
    this.applyShape();
    this.window.webContents.send('isle', { moveEnded: true, fling });
    const end = this.ball();
    if (end.x === m.start.x && end.y === m.start.y) return false;
    const display = screen.getDisplayMatching(end);
    const a = display.workArea;
    const x = clamp(end.x - a.x, a.width - SIZE);
    const y = clamp(end.y - a.y, a.height - SIZE);
    this.store.updateSettings({ island: { ...this.store.settings.island, orbPosition: {
      display: display.id, x: x / Math.max(1, a.width - SIZE), y: y / Math.max(1, a.height - SIZE),
    } } });
    this.restore();
    if (this.onDrop) setImmediate(this.onDrop);
    return true;
  }
}

module.exports = { Orb, warmDrag: primaryDown, ORB_WINDOW: { width: W, height: H }, ORB_BALL: { x: PADX, y: TOP, size: SIZE } };
