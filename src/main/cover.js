// What lies over one of our windows that others can cover (the room): Windows doesn't say, so the windows
// in front of it are gone through one by one. (The Mac asks the window itself: occlusionState, and the
// window number under the pointer, RoomWindow.swift.)
// Only where windows are and what kind they are is read: never titles or contents.

// The shell's own see-through sheets over the whole screen, as wallpaper-host.ps1 Covered leaves out. (Not the
// desktop, which that one does leave out: it is at the very back, but Win+D can bring it in front of the room.)
const SHELL = new Set(['Windows.UI.Core.CoreWindow', 'XamlExplorerHostIslandWindow']);

let calls;
function native() {
  if (calls !== undefined) return calls;
  calls = null;
  const s = require('./session-window');
  const a = s.native();
  if (!a) return calls;
  try {
    const u32 = a.koffi.load('user32.dll');
    const dwm = a.koffi.load('dwmapi.dll');
    calls = {
      shown: (h) => a.visible(h) && !a.iconic(h),
      inFront: (h) => a.owner(h, 3 /* GW_HWNDPREV */),
      pid: (h) => { const pid = [0]; a.threadPid(h, pid); return pid[0]; },
      classOf: s.classOf,
      style: u32.func('int32 __stdcall GetWindowLongW(uintptr_t hwnd, int index)'),
      rect: u32.func('bool __stdcall GetWindowRect(uintptr_t hwnd, _Out_ uint8_t *rect)'),
      attr: dwm.func('int32 __stdcall DwmGetWindowAttribute(uintptr_t hwnd, uint32 attr, _Out_ uint8_t *buf, uint32 size)'),
    };
  } catch {
    calls = null;
  }
  return calls;
}

const handle = (win) => { const b = win.getNativeWindowHandle(); return b.length >= 8 ? Number(b.readBigUInt64LE(0)) : b.readUInt32LE(0); };
// Not on the desktop you are on (or put aside by Windows, as an app that sleeps is).
const cloaked = (n, h) => { const b = Buffer.alloc(4); return n.attr(h, 14 /* DWMWA_CLOAKED */, b, 4) === 0 && b.readInt32LE(0) !== 0; };

// The other programs' windows in front of `win`: { x, y, width, height }, in the screen's own pixels. Not
// see-through ones and ones that let clicks fall through (0x80000 LAYERED, 0x20 TRANSPARENT: overlays,
// which can lie over the whole screen with nothing in them). None where it can't be told.
function over(win, n = native()) {
  const rects = [];
  if (!n) return rects;
  try {
    // (Windows come and go meanwhile: never round and round.)
    for (let h = n.inFront(handle(win)), i = 0; h && i < 5000; h = n.inFront(h), i++) {
      if (!n.shown(h) || n.style(h, -20 /* GWL_EXSTYLE */) & 0x80020 || n.pid(h) === process.pid || cloaked(n, h) || SHELL.has(n.classOf(h))) continue;
      const b = Buffer.alloc(16);
      // As drawn; GetWindowRect has a few pixels of nothing round it.
      if (n.attr(h, 9 /* DWMWA_EXTENDED_FRAME_BOUNDS */, b, 16) !== 0 && !n.rect(h, b)) continue;
      const [x, y, right, bottom] = [0, 4, 8, 12].map((at) => b.readInt32LE(at));
      if (right > x && bottom > y) rects.push({ x, y, width: right - x, height: bottom - y });
    }
  } catch { /* what was found so far */ }
  return rects;
}

// Is `win` on another desktop (Task View's) than the one you are on?
function elsewhere(win, n = native()) {
  try { return !!n && cloaked(n, handle(win)); } catch { return false; }
}

// Is `r` wholly under these? Looked at in 144 places, so a sliver left showing at an edge doesn't count.
const inside = (r, x, y) => x >= r.x && y >= r.y && x < r.x + r.width && y < r.y + r.height;
function hides(rects, r) {
  if (!rects.length) return false;
  for (let i = 0; i < 144; i++) {
    const x = r.x + (r.width * ((i % 12) + 0.5)) / 12, y = r.y + (r.height * (Math.floor(i / 12) + 0.5)) / 12;
    if (!rects.some((o) => inside(o, x, y))) return false;
  }
  return true;
}

module.exports = { over, elsewhere, hides };
