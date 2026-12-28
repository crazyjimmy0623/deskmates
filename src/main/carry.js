// Who is where, the island or the room, and the ones in the air between them. The same rule as the Mac's
// DeskCore Desk.swift (roomOpen, roomCast, carried, place) and Deskmates CarryLayer.swift: opening the room,
// everyone flies in, and closing it they all fly back to the island. Meanwhile the player can carry any of
// them out or in; those who turn up while it is open start on the island. The ones in the air (in the hand,
// or flying as the room opens or closes) are in neither. Every actor goes out with `place`: 'isle' | 'room' | 'air'.
//
// The room window's page is a see-through sheet over its whole screen (windows.js roomArena), so that page
// draws the ones in the air (room/carry.js), its window lifted over the others meanwhile (windows.js
// carryTop). A mate dragged off the island onto the room window (or down past the island's window) is handed
// to the sheet; the pointer stays the island's, so the island says when it moves and is let go, and where it
// is comes from here (the cursor). Points between here and the pages are each page's own (from its window's
// corner); here they are screen points.
//
//   island -> 'carry' { op: 'hover', id, dir, sw, k } | { op: 'move' } | { op: 'up' } | { op: 'reply', req, data }
//                    | { op: 'stood', id }: one back from the air is drawn there (the sheet's can go)
//   sheet  -> 'carry' { op: 'lift', id } | { op: 'place', id, room, isleX } | { op: 'land', id, isleX, dir } | { op: 'top', on }
//                    | { op: 'drawn', ids }: the ones taking off are drawn on the sheet (the island's can go)
//   sheet  -> 'carry:spot' { id, x, y } | { id, i } -> { x, hx, hy, k, in }: where on the island one lands (x: off its
//             middle; hx, hy: the hand over the feet there, on the sheet; k: points a mini pixel there). in: it goes
//             into the island there (hx, hy: the middle of what it goes into), as its card is open or it is the ball
//   sheet  -> 'carry:home' -> { x, y, w, h } | null: where the room shrinks into as it closes (on the sheet)
//   main   -> island 'carry' { op: 'taken', id } | { op: 'takeoff', req, ids } | { op: 'spot', req, id, x, i } | { op: 'land', id, x, dir }
//                    | { op: 'gone', ids }: drawn on the sheet now
//                    | { op: 'home', req } -> { island, button } boxes ({ x, y, w, h }, the island's own) | { orb: true }
//   main   -> sheet  'carry' { op: 'hold', id, x, y, dir, sw, k } | { op: 'move' | 'up', x, y } | { op: 'wait', spots } | { op: 'closing', ids } | { op: 'stood', id }
//                    | { op: 'isle', x, y, r }: where the island's mates stand (its middle, the hand's height; r: out to the
//                      first spot), for the size of the one held (nothing: the island isn't taking any)
const { screen } = require('electron');

// Whoever is still in the air this long after the room opened or closed comes down where the rule puts
// them (the sheet reloaded, the island didn't answer).
const SAFETY_MS = 6000;

function setup({ ipcMain, handle, store, actors, windows, sendActors }) {
  const carried = new Set();
  let roomOpen = false;
  let handed = null; // the one the island handed over, the pointer still held down there
  let inside = new Set(); // the ones in the room while it is open
  // (The showreel, showreel.js: everyone it shows lives in the room, as the video was made.)
  const roomCast = () => (windows.showreelFilter ? new Set(actors.list().map((a) => a.id)) : inside);
  const placeOf = (id, cast = roomCast()) => (carried.has(id) ? 'air' : roomOpen && cast.has(id) ? 'room' : 'isle');
  const annotate = (list) => {
    const cast = roomCast();
    return list.map((a) => ({ ...a, place: placeOf(a.id, cast) }));
  };
  const push = () => sendActors(actors.list());

  const alive = (w) => w && !w.isDestroyed();
  const toIsle = (m) => alive(windows.isle) && windows.isle.webContents.send('carry', m);
  const toSheet = (m) => alive(windows.room) && windows.room.webContents.send('carry', m);
  const corner = (w) => (alive(w) ? w.getBounds() : { x: 0, y: 0 });
  const onSheet = (p) => { const c = corner(windows.room); return { x: p.x - c.x, y: p.y - c.y }; };
  const fromIsle = (p) => { const c = corner(windows.isle); return { x: p.x + c.x, y: p.y + c.y }; };
  const inRoom = (p) => {
    const f = windows.rw.frame;
    return roomOpen && !!f && p.x >= f.x && p.x <= f.x + f.width && p.y >= f.y && p.y <= f.y + f.height;
  };

  // As the ball the island has nowhere of its own to give (orb: true): they come out of the ball, and go into it.
  const ball = () => (alive(windows.orb?.window) && windows.orb.window.isVisible() ? windows.orb.ball() : null);
  const fromBall = (s) => {
    if (!s?.orb) return s;
    const b = ball(), c = corner(windows.isle);
    return b && { ...s, in: true, x: b.x + b.width / 2 - c.x, y: b.y + b.height / 2 - c.y };
  };

  // Questions for the island, answered with { op: 'reply', req, data } (null if it says nothing in time).
  let reqs = 0;
  const waiting = new Map();
  const ask = (m) => new Promise((resolve) => {
    if (!alive(windows.isle)) { resolve(null); return; }
    const req = ++reqs;
    const t = setTimeout(() => { waiting.delete(req); resolve(null); }, 500);
    waiting.set(req, (data) => { clearTimeout(t); resolve(data); });
    windows.isle.webContents.send('carry', { ...m, req });
  });

  // One just got held (off the island or out of the room): where the island is, so they grow or shrink on the way.
  const tellIsle = () => ask({ op: 'spot', x: 0, i: 0 }).then((s) => {
    if (!s || s.in || s.orb || !Number.isFinite(s.x) || !Number.isFinite(s.hx) || !Number.isFinite(s.hy)) { toSheet({ op: 'isle' }); return; }
    toSheet({ op: 'isle', ...onSheet(fromIsle({ x: s.hx - s.x, y: s.hy })), r: Math.abs(s.x) });
  });

  function land(id, isleX, dir) {
    if (Number.isFinite(isleX)) toIsle({ op: 'land', id, x: isleX, dir });
    if (!carried.delete(id)) return;
    push();
  }

  // Let go: in the room, or back on the island.
  function place(id, room, isleX, dir) {
    if (Number.isFinite(isleX)) toIsle({ op: 'land', id, x: isleX, dir });
    carried.delete(id);
    if (room) inside.add(id); else inside.delete(id);
    push();
  }

  // (Nobody in the air any more and the sheet never said so: it is put down too, or it would stay up for good.)
  const later = (ids) => setTimeout(() => {
    for (const id of ids) if (carried.has(id) && id !== handed) land(id);
    if (!carried.size && windows.rw.carrying) windows.carryTop(false);
  }, SAFETY_MS);

  // The room opens: everyone takes off from the island (lifted first, so the room doesn't get them at its
  // door), and the sheet flies them in once the room has grown.
  windows.onRoomOpen = () => {
    if (roomOpen) return;
    const ids = actors.list().filter((a) => a.state !== 'leaving' && !carried.has(a.id)).map((a) => a.id);
    inside = new Set(ids);
    for (const id of ids) carried.add(id);
    roomOpen = true;
    const asked = ids.length ? ask({ op: 'takeoff', ids }) : Promise.resolve([]);
    push();
    asked.then((spots) => {
      const list = (Array.isArray(spots) ? spots : []).map(fromBall).filter((s) => s && ids.includes(s.id) && Number.isFinite(s.x) && Number.isFinite(s.y));
      // Nowhere on the island to take off from: in through the door.
      const gone = ids.filter((id) => !list.some((s) => s.id === id));
      for (const id of gone) carried.delete(id);
      if (list.length) toSheet({ op: 'wait', spots: list.map((s) => ({ id: s.id, dir: s.dir, k: s.k, in: !!s.in, ...onSheet(fromIsle(s)) })) });
      if (list.length && !roomOpen) toSheet({ op: 'closing', ids: [] }); // closed before the island answered: straight back
      if (gone.length) push();
      later(list.map((s) => s.id));
    });
  };

  // The room closes (before its page fades): the ones in it fly back to the island from where they stand.
  // Not on the screen (minimized): they are just back.
  windows.onRoomClose = (shown) => {
    if (!roomOpen) return;
    const cast = roomCast();
    const ids = shown ? actors.list().map((a) => a.id).filter((id) => cast.has(id) && !carried.has(id)) : [];
    // (With nobody down in it yet too: the ones still on their way in turn back, room/carry.js closing.)
    toSheet({ op: 'closing', ids });
    if (ids.length) {
      for (const id of ids) carried.add(id);
      windows.rw.carrying = true; // the sheet stays up till they are back (windows.js carryTop)
      later(ids);
    }
    roomOpen = false;
    push();
  };

  ipcMain.on('carry', (e, m) => {
    if (!m || typeof m !== 'object') return;
    if (alive(windows.isle) && e.sender === windows.isle.webContents) {
      if (m.op === 'reply') { waiting.get(m.req)?.(m.data); waiting.delete(m.req); return; }
      if (m.op === 'stood') { toSheet({ op: 'stood', id: String(m.id || '') }); return; }
      const p = screen.getCursorScreenPoint();
      if (m.op === 'hover') {
        const id = String(m.id || '');
        if (!roomOpen || handed || !id || carried.has(id) || windows.rw.minimized || !alive(windows.room)) return;
        const b = windows.isle.getBounds();
        if (!inRoom(p) && p.y < b.y + b.height - 24) return;
        handed = id;
        carried.add(id);
        toIsle({ op: 'taken', id });
        const sw = m.sw && typeof m.sw === 'object' ? { a: +m.sw.a || 0, w: +m.sw.w || 0 } : null;
        toSheet({ op: 'hold', id, ...onSheet(p), dir: m.dir < 0 ? -1 : 1, sw, k: +m.k || 2 });
        tellIsle();
        push();
        return;
      }
      if ((m.op === 'move' || m.op === 'up') && handed) {
        toSheet({ op: m.op, ...onSheet(p) });
        if (m.op === 'up') handed = null;
      }
      return;
    }
    if (!alive(windows.room) || e.sender !== windows.room.webContents) return;
    const id = String(m.id || '');
    if (m.op === 'lift' && id) { carried.add(id); tellIsle(); push(); }
    else if (m.op === 'place' && id) place(id, !!m.room, m.isleX, m.dir);
    else if (m.op === 'land' && id) land(id, m.isleX, m.dir);
    else if (m.op === 'drawn' && Array.isArray(m.ids)) toIsle({ op: 'gone', ids: m.ids.map(String) });
    else if (m.op === 'top') windows.carryTop(!!m.on);
  });

  // Where on the island one comes down: near a point of the sheet, or (closing) the i-th, sides taken in turn.
  handle('carry:spot', async (m) => {
    if (!m || typeof m !== 'object') return null;
    const i = Number.isInteger(m.i) ? m.i : -1;
    let x = 0;
    if (i < 0) {
      if (!Number.isFinite(m.x) || !Number.isFinite(m.y)) return null;
      x = m.x + corner(windows.room).x - corner(windows.isle).x;
    }
    const s = await ask({ op: 'spot', id: String(m.id || ''), x, i });
    const at = s?.orb ? fromBall(s) : s && { x: s.hx, y: s.hy };
    if (!at || !Number.isFinite(at.x) || !Number.isFinite(at.y)) return null;
    const h = onSheet(fromIsle(at));
    return { x: s.orb ? null : s.x, hx: h.x, hy: h.y, k: +s.k || 2, in: !!(s.in || s.orb) };
  });

  // Where a window that closes goes back into (tuck.js, room/window.js tuck): the island on the screen, or
  // its 房間 button with the card open (button), or the ball; null with none of them to be seen.
  async function home({ button = false } = {}) {
    if (windows.isleHidden) return null;
    if (!alive(windows.isle) || !windows.isle.isVisible()) return ball();
    const r = await ask({ op: 'home' });
    if (r?.orb) return ball();
    const box = (button && r?.button) || r?.island;
    if (!box || ![box.x, box.y, box.w, box.h].every(Number.isFinite) || box.w <= 0 || box.h <= 0) return null;
    const p = fromIsle(box);
    return { x: p.x, y: p.y, width: box.w, height: box.h };
  }
  // The room's: on its sheet.
  handle('carry:home', async () => {
    const b = await home({ button: true });
    if (!b) return null;
    const p = onSheet(b);
    return { x: p.x, y: p.y, w: b.width, h: b.height };
  });

  return { annotate, placeOf, home };
}

module.exports = { setup };
