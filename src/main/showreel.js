// --showreel: a tour played with the real mouse, recorded as the footage for a video that is cut
// afterwards (deskmates-promo/cut-v13.py): nothing here keeps time except the build's four drops (a beat
// apart); every stage is held a while and logged, and the edit cuts from one to the next.
//  1. A drop pops up and your character peeks out; it is moved twice, swung round twice and thrown
//     up, flying the last of the way into the island by itself.
//  2. Play on the music card; out beside the island your character says "HIT IT!", walks, is picked up and
//     swung about; tries on four looks; walks about in the last.
//  3. (Not shown) A session of Claude Code and of Codex starts: their mates are needed in 5.
//  4. The room comes out (only the room, no window behind it) and fills the screen: four clicks a beat
//     apart, each one piece (the tree, two blocks of the cabin, the desk on them); then the cabin in
//     five steps; then eight houses, quick, each in its own light and weather.
//  5. A buddy is drawn for Claude's mate (a few strokes by hand, then the stage done; three times), and
//     it is in the room. Last, the machine: each Rare and Epic character big, one pull at a time; then
//     ten at once, and Mia.
// Everything it changed (language, name, looks, what is owned, the island's pages, light, weather, the
// drop or bar) is put back at the end. Hands off the mouse.
const { screen } = require('electron');
const { spawn } = require('child_process');

const wait = (ms) => new Promise((r) => setTimeout(r, ms));
const ease = (t) => (t < 0.5 ? 2 * t * t : 1 - (-2 * t + 2) ** 2 / 2);

// The real pointer, moved and pressed by a PowerShell that reads one command a line. Moves are sent as
// input (not just a new cursor position): the island only notices a pointer that really moved.
function mouse(note) {
  const file = require('path').join(require('os').tmpdir(), 'deskmates-showreel-mouse.ps1');
  require('fs').writeFileSync(file, `Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public static class M {
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern int GetSystemMetrics(int i);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint x, uint y, uint d, UIntPtr e);
}
"@
[void][M]::SetProcessDPIAware()
$W = [M]::GetSystemMetrics(0) - 1; $H = [M]::GetSystemMetrics(1) - 1
while ($true) {
  $l = [Console]::In.ReadLine(); if ($l -eq $null -or $l -eq 'q') { break }
  $p = $l.Split(' ')
  if ($p[0] -eq 'm') { [M]::mouse_event(0x8001, [uint32]([int]$p[1] * 65535 / $W), [uint32]([int]$p[2] * 65535 / $H), 0, [UIntPtr]::Zero) }
  elseif ($p[0] -eq 'd') { [M]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero) }
  elseif ($p[0] -eq 'u') { [M]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero) }
}
`);
  const ps = spawn('powershell.exe', ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', file], { stdio: ['pipe', 'ignore', 'pipe'], windowsHide: true });
  ps.stderr.on('data', (d) => note(`showreel mouse: ${d}`));
  let at = screen.getCursorScreenPoint();
  const send = (s) => ps.stdin.write(`${s}\n`);
  // Points are in DIPs (as Electron gives them); the cursor is placed in real pixels.
  const put = (p) => {
    at = p;
    const r = screen.dipToScreenPoint({ x: Math.round(p.x), y: Math.round(p.y) });
    send(`m ${r.x} ${r.y}`);
  };
  return {
    put,
    // Glides there like a hand would: eased, about 1 px a ms but never slower than 250 ms.
    async to(p, ms) {
      const from = at;
      const T = ms ?? Math.max(250, Math.min(700, Math.hypot(p.x - from.x, p.y - from.y)));
      const t0 = Date.now();
      for (;;) {
        const t = Math.min(1, (Date.now() - t0) / T);
        put({ x: from.x + (p.x - from.x) * ease(t), y: from.y + (p.y - from.y) * ease(t) });
        if (t >= 1) break;
        await wait(8);
      }
    },
    down: () => send('d'),
    up: () => send('u'),
    async click(p) { if (p) await this.to(p); await wait(90); send('d'); await wait(70); send('u'); await wait(60); },
    quit: () => { send('u'); send('q'); },
  };
}

// Who gets drawn when no other art is given (see the cast in runShowreel): Mochi, the left half of a
// 32 x 44 picture (mirrored into the right) in the middle of the 48 x 44 board, one letter a colour,
// from row 11 down.
const ART_W = 48;
const ART_H = 44;
const ART_SIDE = (ART_W - 32) / 2;
// A list of 32 x 44 (the board as it was) in the middle of a 48 x 44 one; a 48 x 44 one as it is.
const fitArt = (list) => (list.length === 32 * ART_H ? Array.from({ length: ART_W * ART_H }, (_, i) => {
  const x = (i % ART_W) - ART_SIDE;
  return x >= 0 && x < 32 ? list[Math.floor(i / ART_W) * 32 + x] ?? null : null;
}) : list);
const ART_TOP = 11;
const ART = [
  '.........KK.....', '........KYYK....', '........KYYK....', '........KYYK....', '......KKKKKKKKKK',
  '.....KOOOOOOOOOO', '....KOOOOOOOOOOO', '...KOOOOOOOOOOOO', '...KOOOOOOOOOOOO', '..KOOOOOOOOOOOOO',
  '..KOOOOOWKOOOOOO', '..KOOOOOKKOOOOOO', '..KOOOOOKKOOOOOO', '..KOOPPOOOOOOOOO', '..KOOOOOOOOOOOOK',
  '...KOOOOOOOOOOOO', '....KOOOOOOOOOOO', '....KOOOCCCCCCCC', '...KKOOCCCCCCCCC', '..KOKOOCCCCCCCCC',
  '..KOKOOCCCCCCCCC', '..KOKOOCCCCCCCCC', '...KKOOCCCCCCCCC', '....KOOOCCCCCCCC', '....KOOOOOOOOOOO',
  '.....KOOOOOOOOOO', '......KOOOOOOOKK', '......KDDDDDK...', '......KDDDDDK...', '......KDDDDDK...',
  '.....KDDDDDDK...', '.....KDDDDDDK...', '.....KKKKKKKK...',
];
const INK = { K: '#2a2b33', O: '#d97757', C: '#f6cfa6', D: '#8d5a3c', Y: '#f0b54d', W: '#ffffff', P: '#ff8fb1' };
const mochi = () => {
  const px = new Array(ART_W * ART_H).fill(null);
  ART.forEach((row, i) => [...row].forEach((ch, x) => {
    if (INK[ch]) { px[(ART_TOP + i) * ART_W + ART_SIDE + x] = INK[ch]; px[(ART_TOP + i) * ART_W + ART_W - 1 - ART_SIDE - x] = INK[ch]; }
  }));
  return px;
};
// A picture's runs of one colour in rows y0..y1: what a stroke of the pen along a row paints.
const runsOf = (px, y0, y1) => {
  const out = [];
  for (let y = y0; y <= y1; y++) {
    for (let x = 0; x < ART_W;) {
      const c = px[y * ART_W + x];
      if (!c) { x += 1; continue; }
      let e = x;
      while (e + 1 < ART_W && px[y * ART_W + e + 1] === c) e += 1;
      out.push({ y, x0: x, x1: e, c });
      x = e + 1;
    }
  }
  return out;
};

// Deskmates Music Box: 118.7 beats a minute, a beat at 0.186 s + k * 60/118.7. Play is pressed with the
// song waiting on its beat 112, 32 beats before it gets loud (144).
const B = 60 / 118.7;
const SONG_AT = 0.186 + 112 * B;
// What the x1 pulls give in the video (the real machine is random): every Rare and Epic character,
// each shown big on its own, better and better.
const ROLLS = ['skin:cat', 'skin:robot', 'skin:droid', 'skin:ninja', 'skin:chef', 'skin:astronaut'];
// Then the ten-pull: a row of ten (none of the characters again), Mia (a legend) the best of
// them, so she is the one shown big after.
const TEN = ['obj:cauldron', 'acc:headphones', 'floor:magic', 'acc:vr', 'obj:telescope', 'wall:glass', 'acc:halo', 'floor:marble', 'obj:boat', 'skin:mia'];
// You, in the video: the stock character (the extras are drawn for its head, so they sit best on it).
const YOU = 'office';
// The wardrobe: you try these on, the sunglasses last (kept on for the rest: what is
// worn on top of the head is cut off by the top of the screen out by the island).
const EXTRAS = ['partyhat', 'halo', 'headphones', 'sunglasses'];
const WORN = EXTRAS[EXTRAS.length - 1];
// The island's elements arranged other ways on one page, one change at a time (after the wardrobe): the
// pomodoro comes out of its tab and the others make room; the clock and the music trade places; the clock
// goes into its tab; the screenshots come out of theirs, in front.
const ARRANGEMENTS = [['clock', 'music'], ['clock', 'music', 'pomodoro'], ['music', 'clock', 'pomodoro'], ['music', 'pomodoro'], ['shot', 'music', 'pomodoro']];
const LOOKS = EXTRAS.map((a) => `[data-acc="${a}"]`);
// The AI partners' looks until the drawing: Claude's mate a scientist, Codex's a ninja.
const LENT = [...EXTRAS.map((a) => `acc:${a}`), `skin:${YOU}`, 'skin:scientist', 'skin:ninja'];
// The build: the room's build bar comes up, a shelf and the tree on it are picked; the bar goes away
// and on a square of lawn the mouse puts down four pieces a beat apart, one per click as the build bar
// does (the tree, a block of the cabin, the next block, the computer desk on them), each with its
// sparks; never a whole house at a click. Then the cabin is finished in five
// steps, each shown whole at once (the room page works them out: see window.__reelSteps).
const PLACED = 4;
const STEPS = 5;
// Everyone's walk in the finished cabin, together along the lawn's front row (nothing stands in front
// of it, so nothing covers them): where each starts, then each leg: how far along the row, how long,
// and what Claude's mate says on it.
const WALK = {
  // A tile between them: side by side they cover each other. Claude's mate (the first) at the back end
  // of the row: its bubble then rises over the lawn, not over whoever stands behind it.
  from: [[1, 8], [3, 8], [5, 8]],
  legs: [{ dx: -1, ms: 1500 }, { dx: 0, ms: 1500 }, { dx: -1, ms: 1500 }, { dx: 0, ms: 2400, say: '✅ All done!' }],
};
// The first one drawn goes up in stages, the others in one: its own parts when the art says which pixel
// is which, else this many, top to bottom. Each stage starts with a few strokes by hand, then the rest
// of it is there at once.
const STAGES = 3;
const BY_HAND = 4;
// The houses after it, quick, each in its own light and its own weather: rain, blossom, leaves, snow
// (no sparks: RoomApp.quiet). The building before them stays clear.
const HOUSES = [
  { id: 'cyber', sky: { timeOfDay: 'night', weather: 'rain' } },
  { id: 'lake', sky: { timeOfDay: 'day', weather: 'petals' } },
  { id: 'beach', sky: { timeOfDay: 'dusk', weather: 'clear' } },
  { id: 'shop', sky: { timeOfDay: 'day', weather: 'leaves' } },
  { id: 'cabin', sky: { timeOfDay: 'night', weather: 'snow' } },
  { id: 'cyber', sky: { timeOfDay: 'dusk', weather: 'petals' } },
  { id: 'lake', sky: { timeOfDay: 'dusk', weather: 'leaves' } },
  { id: 'beach', sky: { timeOfDay: 'night', weather: 'rain' } },
];

async function runShowreel({ windows, store, actors, progress, dispatch, agent, note }) {
  // --showreel-part=draw: only the drawing and the room after it (to take that again).
  // --showreel-part=room: only the building, the lawn to the last house.
  // --showreel-part=roomopen: only the room coming out of the card.
  // --showreel-part=arrange: only the elements arranging themselves on the card, twice.
  // --showreel-part=gacha: only the machine, the x1 pulls and the x10.
  const part = (process.argv.find((x) => x.startsWith('--showreel-part=')) || '').split('=')[1] || '';
  const isle = () => windows.isle;
  for (let i = 0; i < 100 && !(isle() && windows.isleReady && windows.room); i++) await wait(200);
  if (!isle()) return note('showreel: no island');
  await wait(5000);

  const before = JSON.parse(JSON.stringify({ characters: store.settings.characters, language: store.settings.language, island: store.settings.island, userName: store.settings.userName, timeOfDay: store.settings.timeOfDay, weather: store.settings.weather }));
  // The save as it was, and a note that a tour is under way: if this is killed before it puts things
  // back, showreel.ps1 puts that save back itself.
  const fs = require('fs');
  const running = `${store.file}.showreel-running`;
  try { fs.copyFileSync(store.file, `${store.file}.before-showreel`); fs.writeFileSync(running, String(Date.now())); } catch { /* no save yet */ }
  // Only you and the sessions started here, on the island and in the room.
  const SESSION = `showreel-${Date.now().toString(36)}`;
  windows.showreelFilter = (list) => list.filter((a) => a.kind === 'user' || a.id.includes(SESSION));
  actors.emit('change', actors.list());
  // What was only lent for the video (looks, the pulls) is taken back at the end.
  const lent = [];
  const lend = (id) => { if (!store.progress.owned.includes(id)) { store.progress.owned.push(id); lent.push(id); } };
  for (const id of LENT) lend(id);
  store.touchProgress();
  // English for the video, you as the stock character with nothing on, the AI partners in their looks,
  // nobody living in the room, no project of this computer anywhere. The wallpaper is left as it is.
  store.updateSettings({ language: 'en', userName: 'You', timeOfDay: 'day', weather: 'clear', characters: { ...store.settings.characters, user: { skin: YOU, accessory: null }, ai: { skin: 'scientist', accessory: null }, projects: { 'pixel-shop': { skin: 'ninja', accessory: null } }, residents: [] } });
  // The pages: the clock, the music and screenshots; the page the elements are arranged on; the pomodoro
  // and the tray (where the pomodoro comes from); the AI partners; the mates.
  store.updateSettings({ island: { ...store.settings.island, layout: [['clock', 'music', 'shot'], ARRANGEMENTS[0], ['pomodoro', 'tray'], ['ai'], ['mates']] } });
  // The lines built into the app, which are only in Chinese, are left unsaid.
  actors.say = function say(a, text, ms, cls) {
    if (/[\u3400-\u9fff]/.test(String(text))) return;
    Object.getPrototypeOf(this).say.call(this, a, text, ms, cls);
  };
  // The pulls of the video: nothing is paid.
  let rolled = 0;
  progress.pull = (n) => {
    const ids = n === 10 ? TEN : [ROLLS[Math.min(rolled++, ROLLS.length - 1)]];
    ids.forEach(lend);
    store.touchProgress();
    return { results: ids.map((id) => ({ id, duplicate: false })) };
  };

  const m = mouse(note);
  await wait(2500); // PowerShell and its Add-Type take a moment; moves sent before would bunch up
  const page = (js) => isle().webContents.executeJavaScript(js, true);
  // A point in the island's page, on the screen.
  const onScreen = (p) => { const b = isle().getBounds(); return { x: b.x + p.x, y: b.y + p.y }; };
  const rectOf = async (sel) => {
    const r = await page(`(() => { const e = document.querySelector(${JSON.stringify(sel)}); if (!e) return null; const r = e.getBoundingClientRect(); return { x: r.left, y: r.top, w: r.width, h: r.height }; })()`);
    return r && { ...r, ...onScreen({ x: r.x, y: r.y }) };
  };
  const centre = async (sel) => { const r = await rectOf(sel); return r && { x: r.x + r.w / 2, y: r.y + r.h / 2 }; };
  // Every click on the card is only made while it is open: otherwise it lands on whatever is behind.
  const isOpen = () => page('IsleShowreel.isOpen()');
  const mustBeOpen = async (what) => { if (!(await isOpen())) throw new Error(`card not open (${what})`); };
  const openCard = async () => {
    const lobe = onScreen(await page('IsleShowreel.lobe()'));
    await m.to(lobe, 600);
    // Resting there: a hand never holds quite still, and the island reads the pointer as it moves.
    for (let i = 0; i < 30 && !(await isOpen()); i++) {
      m.put({ x: lobe.x + (i % 2), y: lobe.y });
      await wait(100);
    }
    await mustBeOpen('hover');
  };
  // The card can close under the pointer when a page changes height: it is opened again (on the same page).
  const reopen = async () => {
    if (await isOpen()) return;
    note('showreel: card closed, opening it again');
    await openCard();
    await wait(500);
  };
  const display = screen.getPrimaryDisplay().workArea;
  const rest = { x: display.x + display.width / 2 + 40, y: display.y + display.height * 0.55 };
  // Out of the picture while the room fills the screen.
  const away = { x: display.x + display.width * 0.95, y: display.y + display.height * 0.62 };
  // Off the card, well below it: the card shuts and the island is in sight again.
  const shut = async () => {
    await m.to({ x: display.x + display.width / 2 + 420, y: display.y + 620 }, 380);
    for (let i = 0; i < 20 && (await isOpen()); i++) await wait(100);
  };

  const orbPage = (js) => windows.orb.window.webContents.executeJavaScript(js, true);
  const claude = (extra) => dispatch({ session_id: SESSION, cwd: 'C:\\Projects\\cafe-app', ...extra });
  const codex = (event, extra) => agent('codex', event, { session_id: `${SESSION}-codex`, cwd: 'C:\\Projects\\pixel-shop', ...extra });
  const t0 = Date.now();
  // Every moment the edit cuts to is logged: @seconds since the tour began.
  const mark = (what) => note(`showreel: @${((Date.now() - t0) / 1000).toFixed(2)} ${what}`);
  const press = async () => { m.down(); await wait(60); m.up(); };
  // Something to press, once it is there (a page is drawn a moment after it is shown).
  const waitFor = async (sel, ms = 1500) => {
    for (const until = Date.now() + ms; Date.now() < until; await wait(40)) if (await page(`!!document.querySelector(${JSON.stringify(sel)})`)) return true;
    note(`showreel: no ${sel}`);
    return false;
  };
  // A tile brought into view first (the rows scroll), then its place on the screen.
  const tile = async (sel) => { await page(`document.querySelector(${JSON.stringify(sel)})?.scrollIntoView({ block: 'nearest', inline: 'nearest' })`); return centre(sel); };
  // The mates page is asked for by name: only then does it turn to the tab asked for.
  let pages = [];
  const go = (el, arg) => {
    const pg = el === 'mates' ? { id: 'mates' } : pages.find((x) => x.els.includes(el));
    return pg ? page(`IsleShowreel.go(${JSON.stringify(pg.id)}${arg ? `, ${JSON.stringify(arg)}` : ''})`) : Promise.resolve();
  };
  const me = () => [...actors.map.values()].find((a) => a.kind === 'user');
  // Round and round: `turns` circles of radius R about the point R above `at`, starting at the bottom.
  const circles = async (at, R, turns, T) => {
    const c = { x: at.x, y: at.y - R }, s0 = Date.now();
    for (;;) {
      const t = Math.min(1, (Date.now() - s0) / T);
      const a = Math.PI / 2 + ease(t) * Math.PI * 2 * turns;
      m.put({ x: c.x + R * Math.cos(a), y: c.y + R * Math.sin(a) });
      if (t >= 1) break;
      await wait(8);
    }
  };
  // The room: shown with nothing of its window (no dark sheet, no buttons), only the room.
  const bare = (on) => windows.askRoom(`(() => {
    document.getElementById('reel-bare')?.remove();
    if (${on}) { const s = document.createElement('style'); s.id = 'reel-bare'; s.textContent = '.rw-sheet, .rw-lights, .rw-controls, .rw-edit, .rw-edge { display: none !important; }'; document.head.append(s); }
  })()`);
  // One size all the way: the biggest that every room shown fits at with the build bar up (the room
  // window sizes the room in half steps, and would take it down one when the bar comes up, or for a
  // bigger house).
  const oneSize = (on) => {
    const f = windows.roomZoomFrame();
    return windows.askRoom(`(() => {
      const rooms = [RoomApp.state.room, window.__reelFull, ...(window.__reelHouses || [])].filter(Boolean);
      RoomApp.state.stepCap = ${on} ? Math.min(...rooms.map((r) => RoomWin.barStep(${f.width}, ${f.height}, r))) : 0;
    })()`).catch((e) => note(`showreel: room size: ${e?.message || e}`));
  };
  const roomOut = async () => {
    await bare(true);
    await oneSize(true);
    windows.rw.openFull = true; // straight to its biggest (windows.js openRoomWindow), not small first
    windows.toggleIslandRoom(true);
    mark('room out');
    for (let i = 0; i < 40 && windows.rw.growing; i++) await wait(20);
    await wait(500);
    if (!windows.rw.zoomed) windows.roomWin('zoom');
    mark('room zoom');
    if (!windows.rw.zoomed) note('showreel: room not zoomed');
  };
  // Out of the card by hand, straight to the whole desktop: the see-through glass grows from the card
  // with the room in it (its buttons hidden), then the glass fades away and only the room is left.
  const glassOnly = () => windows.askRoom(`(() => {
    document.getElementById('reel-bare')?.remove();
    const s = document.createElement('style'); s.id = 'reel-bare'; s.textContent = '.rw-lights, .rw-controls, .rw-edit, .rw-edge { display: none !important; }'; document.head.append(s);
  })()`);
  const glassAway = () => windows.askRoom(`(() => {
    const s = document.getElementById('reel-bare');
    if (s) s.textContent += ' .rw-sheet { opacity: 0 !important; transition: opacity 0.5s ease-in-out !important; }';
  })()`);
  const roomByHand = async () => {
    await glassOnly();
    await oneSize(true);
    await openCard();
    await wait(400);
    const b = await centre('[data-room]');
    if (!b) throw new Error('no room button');
    await m.to(b, 560);
    await wait(260);
    windows.rw.openFull = true;
    mark('room press');
    await press();
    for (let i = 0; i < 50 && !windows.rw.open; i++) await wait(20);
    if (!windows.rw.open) { note('showreel: the press did not open the room'); windows.rw.openFull = true; windows.toggleIslandRoom(true); }
    mark('room out');
    for (let i = 0; i < 60 && windows.rw.growing; i++) await wait(20);
    mark('room grown');
    await glassAway();
    await m.to(away, 420);
    await wait(200);
    await bare(true);
    if (!windows.rw.zoomed) windows.roomWin('zoom');
    mark('room zoom');
    if (!windows.rw.zoomed) note('showreel: room not zoomed');
  };
  const roomIn = async () => {
    if (windows.rw.zoomed) windows.roomWin('zoom');
    windows.toggleIslandRoom(false);
    await wait(900);
  };

  // The island's elements arranged other ways, in one shot (see ARRANGEMENTS).
  const arrange = async () => {
    // The island's elements arranged other ways, in one shot: the card open on the first arrangement;
    // then every two beats, by the clock, the elements glide into the next one by themselves. The
    // layout is put back after.
    pages = await page('IsleShowreel.pages()');
    const pageOf = (els) => pages.find((p) => JSON.stringify(p.els) === JSON.stringify(els));
    const first = pageOf(ARRANGEMENTS[0]);
    if (!first) throw new Error(`no page ${ARRANGEMENTS[0].join('+')}`);
    const kept = await page('IsleShowreel.layout()');
    await page(`IsleShowreel.go(${JSON.stringify(first.id)})`);
    await openCard();
    await wait(250);
    await reopen();
    // Held open, and the pointer out of the picture: nobody's hand in it, the elements move by themselves.
    await page('IsleShowreel.hold(true)');
    await m.to(away, 380);
    await wait(900);
    mark(`arrangement ${ARRANGEMENTS[0].join('+')}`);
    const beat1 = Date.now() + B * 1000;
    await wait(Math.max(0, beat1 - Date.now()));
    mark('sliding');
    for (let i = 1; i < ARRANGEMENTS.length; i++) {
      await wait(Math.max(0, beat1 + (2 * i - 1) * B * 1000 - Date.now()));
      page(`IsleShowreel.morph(${JSON.stringify(ARRANGEMENTS[i])})`).catch(() => {});
      mark(`arrangement ${ARRANGEMENTS[i].join('+')}`);
    }
    await wait(2 * B * 1000 + 300);
    mark('sliding done');
    await page('IsleShowreel.hold(false)');
    await shut();
    // Put back once the card is shut (not seen jumping back).
    await page(`IsleShowreel.setLayout(${JSON.stringify(kept)})`);
  };

  // The machine: at the end of the tour, or alone (--showreel-part=gacha).
  const machine = async () => {
    // x1 pressed once for each Rare and Epic character, each coming up big; then
    // x10 pressed once, the row of ten turns over, and Mia, a legend, the best of them, comes up big.
    await go('mates', 'gacha');
    await wait(300);
    await openCard();
    await reopen();
    await waitFor('[data-pull="10"]');
    await wait(600);
    mark('machine');
    const pull1 = await centre('[data-pull="1"]');
    if (!pull1) throw new Error('no recruit x1 button');
    await m.to(pull1, 380);
    await wait(250);
    for (const id of ROLLS) {
      // A Rare comes up after 0.64 s, an Epic waits, glowing, and comes up after 1.2 s (mates.js
      // turnOver); each is shown a while, then a click puts it away (the click lands on the
      // picture over the plate, not on the button) and the next is pulled.
      const epic = require('../shared/catalog').ITEMS.find((i) => i.id === id)?.rarity !== 'rare';
      const cycle = (epic ? 7 : 5) * B * 1000;
      await press();
      mark(`pull 1: ${id}`);
      await wait(cycle - 450);
      await press();
      await wait(450 - 60);
    }
    await wait(200);
    const pull10 = await centre('[data-pull="10"]');
    if (!pull10) throw new Error('no recruit x10 button');
    await m.to(pull10, 380);
    await wait(250);
    await press();
    mark('pull 10');
    // The row lies face down, gathers and turns over (mates.js turnOver), then the best one big.
    await wait(6600);
  };

  try {
    m.put(rest);
    if (!part) {
      // The song waits paused in the player (showreel.ps1 opened it): at the second the video starts it.
      // Not there (the player didn't open, or the card shows something else's): nothing is recorded.
      let song = null;
      for (let i = 0; i < 50 && !/deskmates/i.test(song?.title || ''); i++) { await wait(200); song = await page(`desk.invoke('media:get')`).catch(() => null); }
      if (!/deskmates/i.test(song?.title || '')) throw new Error(`the song is not in the player (the card has ${song ? JSON.stringify(song.title) : 'nothing'})`);
      await page(`desk.invoke('media:cmd', 'pause')`).catch(() => {});
      await wait(400);
      await page(`desk.invoke('media:cmd', 'seek', ${SONG_AT})`).catch(() => {});

      // 1. A drop pops up in the middle of the screen (opened by a click only, so reaching for it doesn't
      // open the card) and your character peeks out from behind it and hops on top.
      store.updateSettings({ island: { ...store.settings.island, launcher: 'orb', orbTrigger: 'click', orbPosition: { display: screen.getPrimaryDisplay().id, x: 0.5, y: 0.45 } } });
      windows.launcherSwitched();
      for (let i = 0; i < 60 && !windows.orb; i++) await wait(100);
      if (!windows.orb) throw new Error('no drop');
      await wait(1200);
      await orbPage(`document.body.style.opacity = '0'`);
      await wait(2500);
      mark('pop');
      windows.orb.full = true;
      windows.orb.applyShape();
      // The ball out of nothing; then he rises from behind it as far as the eyes, looks left and right,
      // ducks, and hops out on top. (Clipped along the line the feet stand on, so it is "behind" the ball.)
      await orbPage(`(() => {
        const img = document.querySelector('.mate img');
        img.style.opacity = '0';
        document.body.style.opacity = '1';
        const pop = [{ transform: 'scale(0)' }, { transform: 'scale(1.3)', offset: 0.55 }, { transform: 'scale(0.9)', offset: 0.78 }, { transform: 'scale(1)' }];
        for (const el of [document.querySelector('button'), document.querySelector('.goo')]) {
          const r = el.getBoundingClientRect();
          el.style.transformOrigin = (156 - r.left) + 'px ' + (62 - r.top) + 'px';
          el.animate(pop, { duration: 560, easing: 'ease-out' });
        }
        setTimeout(() => {
          const h = img.getBoundingClientRect().height || 40;
          const at = (d, x = 0, up = 0) => ({ transform: 'translate(' + x + 'px, ' + (d * h - up) + 'px)', clipPath: 'inset(-20px -20px ' + (d * h) + 'px -20px)' });
          img.style.opacity = '';
          img.animate([
            { ...at(1), offset: 0 },
            { ...at(0.52), offset: 0.16, easing: 'ease-out' },
            { ...at(0.52), offset: 0.26 },
            { ...at(0.5, -3), offset: 0.36 },
            { ...at(0.5, -3), offset: 0.44 },
            { ...at(0.5, 3), offset: 0.54 },
            { ...at(0.5, 3), offset: 0.62 },
            { ...at(0.7), offset: 0.74, easing: 'ease-in' },
            { ...at(0, 0, 13), offset: 0.87, easing: 'ease-out' },
            { ...at(0, 0, -2), offset: 0.95 },
            { ...at(0), offset: 1 },
          ], { duration: 2100, easing: 'linear' });
        }, 1100);
      })()`);
      await wait(1100 + 2100 + 400);
      windows.orb.full = false;
      windows.orb.applyShape();
      await wait(500);

      // The drop is moved twice, then held, swung round twice and thrown up: let go well short of the
      // top, it flies the rest of the way by itself and becomes the island. (One shot in the video.)
      const grab = async () => {
        const b = windows.orb.ball();
        const c = { x: b.x + b.width / 2, y: b.y + b.height / 2 };
        await m.to(c, 380);
        await wait(100);
        m.down();
        mark('grab');
        await wait(120);
        return c;
      };
      const carry = async (dx, dy, ms) => {
        const c = await grab();
        mark('drag');
        await m.to({ x: c.x + dx, y: c.y + dy }, ms);
        await wait(120);
        m.up();
        mark('drop down');
        await wait(450);
      };
      await carry(240, 70, 460);
      await carry(-390, 95, 560);
      // Then up towards the top's middle: the slot it goes back into (dashed) fades in up there as it
      // nears (windows.js dockPull), and it is swung round twice under it, the slot breathing with it.
      await grab();
      // (The circles go up to 2 x 95 above bc: kept short of the bar's range, 70 from the top.)
      const bc = { x: display.x + display.width / 2 - 40, y: display.y + 300 };
      mark('lift up');
      await m.to(bc, 650);
      await wait(250);
      mark('swing');
      await circles(bc, 95, 2, 1300);
      // A little wind-up, then faster and faster towards the top's middle, and let go half way there, at
      // full speed and still short of the top: the drop is going up, and where it is headed is the bar
      // (orb.js endMove: where it would be 0.12 s on). Slower or let go lower, it would just land.
      const from = { x: bc.x - 16, y: bc.y + 58 };
      await m.to(from, 190);
      mark('throw');
      { const to = { x: display.x + display.width / 2, y: display.y + 8 };
        const far = Math.hypot(to.x - from.x, to.y - from.y), ux = (to.x - from.x) / far, uy = (to.y - from.y) / far;
        const D = Math.min(420, Math.max(far - 250, far * 0.5)), T = 220, s0 = Date.now();
        for (;;) {
          const t = Math.min(1, (Date.now() - s0) / T);
          m.put({ x: from.x + ux * D * t * t, y: from.y + uy * D * t * t });
          if (t >= 1) break;
          await wait(6);
        }
        m.up();
        mark('let go');
        // The hand slows down over a short way and stays there.
        const end = { x: from.x + ux * D, y: from.y + uy * D };
        for (const s1 = Date.now(); ;) {
          const t = Math.min(1, (Date.now() - s1) / 70), e = 1 - (1 - t) ** 2;
          m.put({ x: end.x + ux * 22 * e, y: end.y + uy * 22 * e });
          if (t >= 1) break;
          await wait(8);
        } }
      await wait(1300);
      if (windows.orb) {
        // Not caught by the top: carried there, so the tour goes on.
        note('showreel: the throw fell short, carried to the top');
        await grab();
        await m.to({ x: display.x + display.width / 2, y: display.y + 8 }, 300);
        m.up();
        await wait(1500);
        if (windows.orb) throw new Error('the drop did not dock');
      }
      mark('docked');
      await wait(400);

      // 2. The card opens on its first page and play is pressed: the music starts here. The card shuts
      // and, out beside the island, your character says so.
      pages = await page('IsleShowreel.pages()');
      // The mates page drawn once while the card is shut, so it's ready when it's shown.
      await go('mates', 'equip:user');
      await wait(1000);
      await go('music');
      await wait(300);
      await openCard();
      await wait(400);
      const play = await centre('[data-c="toggle"]');
      if (!play) throw new Error('no play button');
      await m.to(play, 480);
      await wait(240);
      await press();
      mark('play');
      // The app's own: the button kicks, notes fly out of it, and you fly out of the island to just under
      // the card, big, cheering 🎶 HIT IT! (music.js kick, isle.js heroOut); the card shuts and you shrink
      // back beside the island (heroHome). The card stays open a moment, so it is all seen together.
      await wait(150);
      if (!(await page(`IsleShowreel.mate('user')`))) {
        note('showreel: you did not pop out on play');
        await page(`IsleShowreel.stand('user', 1)`);
        if (me()) actors.say(me(), '🎶 HIT IT!', 2600);
      }
      mark('hit it');
      await wait(1700);
      await shut();
      mark('card shut');
      await wait(1500);

      // He walks off along the edge; then he's picked up by the head, swung about and let go: he falls
      // back onto the edge.
      const mateW = await page('(() => { const r = IsleShowreel.mate("user"); return r ? r.w : 40; })()');
      await page(`IsleShowreel.walk('user', ${Math.round(150 + mateW)}, 1, 8)`);
      mark('walk');
      await m.to({ x: display.x + display.width / 2 + 560, y: display.y + 300 }, 900);
      await wait(2400);
      const head = async () => { const r = await page(`IsleShowreel.mate('user')`); return r && onScreen({ x: r.x, y: r.y + 9 }); };
      let held = await head();
      if (!held) throw new Error('your character is not out');
      await m.to(held, 420);
      await wait(200);
      held = (await head()) || held;
      m.put(held);
      await wait(100);
      m.down();
      mark('lift');
      await wait(120);
      const hand = { x: held.x + 40, y: held.y + 190 };
      await m.to(hand, 650);
      await wait(250);
      mark('swing him');
      for (const dx of [-150, 150, -150, 150]) await m.to({ x: hand.x + dx, y: hand.y }, 300);
      await m.to(hand, 200);
      await circles(hand, 80, 2, 1200);
      // Let go on the way up and sideways: off he goes, and down onto the edge.
      await m.to({ x: hand.x + 140, y: hand.y - 90 }, 160);
      m.up();
      mark('let him go');
      await m.to({ x: hand.x + 170, y: hand.y - 80 }, 120);
      // He lands knocked over (thrown hard; made sure of, not left to how fast the hand was): seen down
      // and up again before the wardrobe opens over him.
      await page(`IsleShowreel.knock('user')`);
      const fallen = () => page(`IsleShowreel.fallen('user')`);
      for (let i = 0; i < 30 && (await fallen()) !== 'down'; i++) await wait(100);
      if ((await fallen()) !== 'down') { await page(`IsleShowreel.knock('user')`); await wait(100); }
      mark((await fallen()) === 'down' ? 'knocked over' : 'NOT knocked over');
      for (let i = 0; i < 50 && (await fallen()) === 'down'; i++) await wait(100);
      mark('up again');
      await wait(700);

      // Dress up: the wardrobe, four looks one after another, big in the preview on the left. He keeps
      // the last on.
      await go('mates', 'equip:user');
      await wait(300);
      await openCard();
      await reopen();
      await waitFor(LOOKS[0]);
      await wait(700);
      mark('wardrobe');
      for (let i = 0; i < LOOKS.length; i++) {
        await reopen();
        const p = await tile(LOOKS[i]);
        if (!p) { note(`showreel: no ${LOOKS[i]}`); continue; }
        await m.to(p, 280);
        await wait(100);
        await press();
        mark(`look ${EXTRAS[i]} pressed`);
        // The card can shut on a press (the page is drawn again): opened again, it shows the same.
        await wait(350);
        await reopen();
        const worn = store.settings.characters?.user?.accessory;
        mark(`look ${EXTRAS[i]}${worn === EXTRAS[i] ? '' : ` (but wearing ${worn})`}`);
        await wait(1000);
      }
      // Out in it, walking about by the island.
      await shut();
      await page(`IsleShowreel.walk('user', -${Math.round(120 + mateW)}, -1, 8)`);
      mark(`walk in the ${WORN}`);
      await wait(3500);

      await arrange();

      // The AI partners' sessions start out of the picture (their page is not in the video): their mates
      // are needed later, to wear what is drawn.
      claude({ hook_event_name: 'SessionStart', source: 'startup' });
      claude({ hook_event_name: 'UserPromptSubmit', prompt: 'add a cart button' });
      claude({ hook_event_name: 'PreToolUse', tool_name: 'Edit', tool_input: { file_path: 'cart.js' } });
      codex('SessionStart', { source: 'startup' });
      codex('UserPromptSubmit', { prompt: 'fix the tests' });
      codex('Stop', {});
      await wait(600);
    } else {
      // Only one part: you in your last look, the AI partners at work. (No music: the edit lays
      // the song under it.)
      store.updateSettings({ characters: { ...store.settings.characters, user: { skin: YOU, accessory: WORN } } });
      // The island at the top, as after the throw (a drop has no card to hover open).
      if (store.settings.island.launcher !== 'edge') {
        store.updateSettings({ island: { ...store.settings.island, launcher: 'edge' } });
        windows.launcherSwitched();
        for (let i = 0; i < 40 && windows.orb; i++) await wait(100);
        if (windows.orb) throw new Error('the island did not come to the top');
        await wait(1500);
      }
      pages = await page('IsleShowreel.pages()');
      claude({ hook_event_name: 'SessionStart', source: 'startup' });
      claude({ hook_event_name: 'UserPromptSubmit', prompt: 'add a cart button' });
      claude({ hook_event_name: 'PreToolUse', tool_name: 'Edit', tool_input: { file_path: 'cart.js' } });
      codex('SessionStart', { source: 'startup' });
      codex('UserPromptSubmit', { prompt: 'fix the tests' });
      codex('Stop', {});
      await wait(1500);
      mark('part ' + part);
      // --showreel-part=arrange: only the elements arranging themselves, twice (to see it).
      if (part === 'arrange') {
        // The song playing (showreel.ps1 opened it): the music takes its place only while something plays.
        for (let i = 0; i < 50; i++) { if (/deskmates/i.test((await page(`desk.invoke('media:get')`).catch(() => null))?.title || '')) break; await wait(200); }
        await page(`desk.invoke('media:cmd', 'play')`).catch(() => {});
        await wait(1200);
        for (let i = 0; i < 2; i++) await arrange();
        mark('end');
        return;
      }
      // --showreel-part=gacha: only the machine (to see the pulls).
      if (part === 'gacha') {
        await machine();
        mark('end');
        await page(`document.querySelector('.mt-fx')?.remove()`);
        return;
      }
    }

    if (part !== 'draw') {
      // 4. You build: the room comes out on a square of lawn, the whole plot, at its biggest; the mouse
      // puts six things on it a beat apart; then the cabin is finished in five steps, each there at once
      // and standing still (nothing is seen going up). Every house after it is drawn in one frame that
      // holds the biggest of them, so none is cut off by the window and the picture doesn't jump.
      const n = await windows.askRoom(`(() => {
        window.__reelKeep = RoomApp.state.room;
        RoomApp.quiet = true;
        const full = Iso.blueprintRoom('cabin');
        const zs = full.zones;
        const lawn = (f) => { const zn = zs[f]; return zn && zn.z === 0 && zn.base === 'earth' && zn.kind === 'outdoor' && !zn.thin; };
        const houses = ${JSON.stringify(HOUSES.map((h) => h.id))}.map((id) => (id === 'cabin' ? full : Iso.generateRoom(id)));
        const all = houses.map((r) => Iso.bounds(r));
        const frame = { top: Math.max(...all.map((b) => b.top)), bottom: Math.max(...all.map((b) => b.bottom)), left: Math.max(...all.map((b) => b.left)), right: Math.max(...all.map((b) => b.right)) };
        const held = (r) => { Object.defineProperty(r, 'hold', { value: frame, enumerable: false }); return r; };
        for (const r of new Set(houses)) held(r);
        const grass = zs.findIndex((zn, f) => lawn(f));
        const cols = [...new Set(full.tiles.map((t) => t[0] + ',' + t[1]))].map((k) => k.split(',').map(Number));
        const plot = cols.map(([x, y]) => [x, y, grass]);
        const obj = (type, x, y, f) => full.objects.find((o) => o.type === type && o.x === x && o.y === y && (o.f || 0) === f);
        const inZone = (f) => full.objects.filter((o) => (o.f || 0) === f);
        // The cabin with only these of its zones standing on the plot, and these of its things.
        const part = (zones, objects) => {
          const set = new Set([grass, ...zones]);
          const tiles = plot.slice();
          for (const t of full.tiles) {
            if (!set.has(t[2]) || t[2] === grass) continue;
            for (let k = tiles.length - 1; k >= 0; k--) { const g = tiles[k]; if (g[0] === t[0] && g[1] === t[1] && zs[g[2]].z === zs[t[2]].z && plot.includes(g)) tiles.splice(k, 1); }
            tiles.push(t);
          }
          return held({ ...full, tiles, walls: full.walls.filter((w) => set.has(w[3])), rails: (full.rails || []).filter((r) => set.has(r[3])),
            flights: full.flights.filter((f) => set.has(f.from) && set.has(f.to)), objects: objects.filter(Boolean) });
        };
        // The lawn with only these tiles of the 木屋 layer (zone 1) standing on it, as blocks put down one
        // at a time; and these things.
        const blocks = (cells, objects) => held({ ...full, tiles: [...plot, ...full.tiles.filter((t) => t[2] === 1 && cells.some(([x, y]) => t[0] === x && t[1] === y))],
          walls: [], rails: [], flights: [], objects: objects.filter(Boolean) });
        // Four pieces put down by the mouse, one per click, as building really goes (a click puts one
        // block or one thing, never a whole house): the tree; a block of the cabin (its 木屋 layer, one
        // tile, one block up); the block beside it; the computer desk on the two.
        const tree = obj('tree', 0, 0, 0), desk = obj('desk', 3, 0, 1), fire = obj('campfire', 2, 7, 0), shelf = obj('bookshelf', 1, 2, 1);
        const hill = [...inZone(4), ...inZone(5)];
        const four = [tree, desk, fire];
        // Then five steps to the finished cabin, each shown whole at once (the edit cuts from one to the
        // next): the hill with its waterfall and pond, the ground floor furnished, the porch and its
        // steps, the loft, all of it.
        const g1 = [...new Set([...four, ...hill, shelf, ...inZone(1)])];
        const g2 = [...g1, ...inZone(2)];
        window.__reelSteps = [
          part([], [tree]), blocks([[3, 0]], [tree]), blocks([[3, 0], [4, 0]], [tree]), blocks([[3, 0], [4, 0]], [tree, desk]),
          part([1, 4, 5], [...four, ...hill]), part([1, 4, 5], g1), part([1, 2, 4, 5], g2), part([1, 2, 3, 4, 5], [...g2, ...inZone(3)]), full,
        ];
        // Where the mouse goes for each, [x, y, height] on the plot, and where its sparks go.
        const mid = (o, f) => { const fp = Iso.footprint(o); return [fp.x + fp.w / 2, fp.y + fp.d / 2, zs[f].z]; };
        window.__reelSpots = [mid(tree, 0), [3.5, 0.5, zs[0].z], [4.5, 0.5, zs[0].z], mid(desk, 1)];
        const at = (o, f) => { const [x, y] = mid(o, f); return { type: o.type, x, y, f }; };
        window.__reelAt = [at(tree, 0), { zone: 1, cells: [[3, 0]] }, { zone: 1, cells: [[4, 0]] }, at(desk, 1)];
        // A click shown where it lands: a ring that opens and fades (the pointer alone doesn't show one).
        window.__reelClick = (x, y) => {
          const e = document.createElement('div');
          e.style.cssText = 'position:fixed;left:' + x + 'px;top:' + y + 'px;width:14px;height:14px;margin:-7px 0 0 -7px;box-sizing:border-box;border:3px solid #fff;border-radius:50%;background:rgba(255,255,255,0.35);pointer-events:none;z-index:99999;transition:transform 0.34s ease-out, opacity 0.34s ease-out';
          document.body.append(e);
          requestAnimationFrame(() => requestAnimationFrame(() => { e.style.transform = 'scale(5)'; e.style.opacity = '0'; }));
          setTimeout(() => e.remove(), 450);
        };
        window.__reelFull = full;
        window.__reelHouses = houses;
        RoomApp.setRoom(part([], []));
        return window.__reelSteps.filter(Boolean).length;
      })()`);
      if (n !== PLACED + STEPS) note(`showreel: ${n} steps of the build, not ${PLACED + STEPS}`);
      // Opened by hand: the card opened, its Room button pressed, the room out small a while (the edit cuts
      // from that to the building, zoomed).
      await roomByHand();
      // --showreel-part=roomopen: only that (to see the room come out of the card).
      if (part === 'roomopen') { await wait(1500); mark('end'); return; }
      await wait(1600);
      mark('lawn');
      // A piece's spot on the screen: the room's own projection, then the canvas, then the window.
      const spot = async (i) => {
        const r = await windows.askRoom(`(() => {
          const [x, y, z] = window.__reelSpots[${i}]; const org = Iso.origin(RoomApp.state.room);
          const c = RoomApp.canvas.getBoundingClientRect(); const k = c.width / (RoomApp.canvas.width / RoomApp.Z());
          return { x: c.left + (org.x + Iso.TU * (x - y)) * k, y: c.top + (org.y + Iso.TU * (x + y) / 2 - z - 8) * k };
        })()`);
        const b = windows.room.getBounds();
        return r && { x: b.x + r.x, y: b.y + r.y, px: r.x, py: r.y };
      };
      // The build bar comes up (only it: the rest of the window stays hidden); the mouse picks the shelf
      // the tree is on, then the tree. Then the bar slides away, and nothing of it is seen again.
      const tile = async (kind, i) => {
        const r = await windows.askRoom(`(() => { const e = document.querySelectorAll('.rw-${kind}')[${i}]; if (!e) return null; e.scrollIntoView({ block: 'nearest', inline: 'center' }); const q = e.getBoundingClientRect(); return { x: q.left + q.width / 2, y: q.top + q.height / 2 }; })()`);
        const b = windows.room.getBounds();
        return r && { x: b.x + r.x, y: b.y + r.y };
      };
      await windows.askRoom(`(() => { const s = document.getElementById('reel-bare'); if (s) s.textContent = s.textContent.replace(' .rw-edit,', ''); RoomEditor.op({ op: 'edit', on: true }); })()`);
      mark('build bar');
      await wait(900);
      const where = await windows.askRoom(`(() => { const b = RoomEditor.state(); const s = b.shelves.findIndex((x) => x.items.some((i) => i.type === 'tree')); return s < 0 ? null : [s, b.shelves[s].items.findIndex((i) => i.type === 'tree')]; })()`);
      if (!where) note('showreel: no tree on the build bar');
      const chipAt = where && (await tile('chip', where[0]));
      if (chipAt) {
        await m.to(chipAt, 420);
        await wait(120);
        await press();
        mark('shelf');
        await wait(450);
      }
      const treeAt = where && (await tile('tile', where[1]));
      if (treeAt) {
        await m.to(treeAt, 380);
        await wait(120);
        await press();
        mark('picked');
        await wait(500);
      }
      // Away it goes (as when building ends), and what was in hand with it: only the room is left.
      await windows.askRoom(`(() => {
        RoomEditor.op({ op: 'shelf', id: 'furniture' });
        const s = document.createElement('style'); s.id = 'reel-bar-away';
        s.textContent = '.rw-edit { transform: translateY(110%) !important; opacity: 0 !important; pointer-events: none !important; transition: transform 0.32s ease-in, opacity 0.32s ease-in !important; }';
        document.head.append(s);
      })()`);
      mark('bar away');
      // A beat apart, by the clock: every spot found first (asking the room takes time), then each move
      // made inside its beat so the piece goes down right on it.
      const spots = [];
      for (let i = 0; i < PLACED; i++) spots.push(await spot(i));
      if (spots[0]) await m.to(spots[0], 300);
      const beat0 = Date.now() + 500;
      for (let i = 0; i < PLACED; i++) {
        if (i && spots[i]) await m.to(spots[i], Math.min(260, Math.max(60, beat0 + i * B * 1000 - Date.now() - 60)));
        await wait(Math.max(0, beat0 + i * B * 1000 - Date.now()));
        // The click, on the beat: the thing is there at once.
        windows.askRoom(`RoomApp.reelPut(window.__reelSteps[${i}], window.__reelAt[${i}]); ${spots[i] ? `window.__reelClick(${spots[i].px}, ${spots[i].py});` : ''}`);
        mark(`drop ${i + 1}`);
      }
      await wait(500);
      await m.to(away, 380);
      await wait(900);
      // The five steps, each standing still a second: nothing is seen going up.
      for (let i = 0; i < STEPS; i++) {
        await windows.askRoom(`RoomApp.setRoom(window.__reelSteps[${PLACED + i}])`);
        mark(`step ${i + 1}`);
        await wait(1000);
      }
      mark('cabin');
      await wait(1600);
      // Eight more, quick: each up in under a second in its own light, and held a moment.
      const UP = 800;
      for (const [i, h] of HOUSES.entries()) {
        store.updateSettings(h.sky);
        windows.askRoom(`RoomApp.assemble(window.__reelHouses[${i}], { ms: ${UP} })`);
        mark(`house ${h.id} ${h.sky.timeOfDay} ${h.sky.weather} going up`);
        await wait(UP + 350);
        mark(`house ${h.id} ${h.sky.timeOfDay} ${h.sky.weather}`);
        await wait(1100);
      }
      // Building ends when the room closes, and that saves the room: the real one first.
      await windows.askRoom(`(() => { RoomApp.setRoom(window.__reelKeep); RoomEditor.op({ op: 'edit', on: false }); document.getElementById('reel-bar-away')?.remove(); })()`).catch(() => {});
      await roomIn();
      // --showreel-part=room: only the building (what follows `finally` puts everything back).
      if (part === 'room') { mark('end'); return; }
    } else {
      // The drawing alone: the cabin ready for the room after it.
      await windows.askRoom(`(() => { window.__reelKeep = RoomApp.state.room; RoomApp.quiet = true; window.__reelFull = Iso.blueprintRoom('cabin'); })()`);
    }

    // 5. Characters are drawn on the board. The first in stages, a part of it at a time (its hat, its
    // head, its coat; top to bottom in thirds when no parts are given): each starts with a few strokes
    // by hand, then the part is all there. The others in one go. Each named and saved ("Drawn!"). Then
    // they are worn by Claude's mate, Codex's mate and you, and walk the lawn together.
    // Who: with DESKMATES_REEL_ART (a file of { cast: [{ name, px, parts? }] }, 48 x 44 colours each (or 32 x 44)
    // and which part each pixel is, kept out of this repository), those; without it, Mochi alone.
    let cast = [{ name: 'Mochi', px: mochi() }];
    try {
      const file = process.env.DESKMATES_REEL_ART;
      if (file) {
        const given = JSON.parse(fs.readFileSync(file, 'utf8')).cast
          .filter((w) => w?.name && Array.isArray(w.px) && (w.px.length === ART_W * ART_H || w.px.length === 32 * ART_H))
          .map((w) => ({ ...w, px: fitArt(w.px), ...(Array.isArray(w.parts) && w.parts.length === w.px.length ? { parts: fitArt(w.parts) } : {}) }));
        if (given.length) cast = given.slice(0, 3);
      }
    } catch (e) { note(`showreel: no art to draw from (${e?.message || e}), Mochi it is`); }
    note(`showreel: drawing ${cast.map((w) => w.name).join(', ')}`);

    await go('mates', 'equip:ai');
    await go('mates', 'studio');
    await openCard();
    await waitFor('[data-mode="draw"]');
    await page(`(() => { document.querySelector('[data-mode="draw"]')?.click(); })()`);
    await waitFor('[data-clear]');
    await reopen();
    await waitFor('.mt-board');
    await mustBeOpen('draw');
    // Each picture is drawn whole, not one half mirrored into the other.
    await page(`document.querySelector('[data-mirror].on')?.click()`);
    // Measured once it holds still: while the card is still growing it is somewhere else.
    const settled = async () => {
      let r = await rectOf('.mt-board');
      for (let i = 0; i < 30; i++) {
        await wait(100);
        const q = await rectOf('.mt-board');
        if (q && r && Math.abs(q.x - r.x) < 0.5 && Math.abs(q.y - r.y) < 0.5 && Math.abs(q.w - r.w) < 0.5) return q;
        r = q;
      }
      return r;
    };
    await wait(600);
    let board = await settled();
    if (!board) throw new Error('no drawing board');
    note(`showreel: board at ${Math.round(board.x)},${Math.round(board.y)} ${Math.round(board.w)}x${Math.round(board.h)}`);
    const cellOn = (x, y) => ({ x: board.x + x * 6 + 3, y: board.y + y * 6 + 3 });
    // The pen takes this colour: the palette's first swatch is given it and pressed (the art has colours
    // the palette doesn't; the board itself holds any colour).
    const INK_JS = `const ink = (c) => { const p = document.querySelector('[data-pen]'); if (p) { p.dataset.pen = c; p.click(); } };`;
    const ink = (c) => page(`(() => { ${INK_JS} ink(${JSON.stringify(c)}); })()`);
    // Runs, at once: for each, press, drag along, let go, from the page.
    const paint = (runs) => page(`(() => {
      const b = document.querySelector('.mt-board'); if (!b) return;
      const r = b.getBoundingClientRect();
      ${INK_JS}
      const at = (x, y) => ({ bubbles: true, button: 0, pointerId: 7, clientX: r.left + x * 6 + 3, clientY: r.top + y * 6 + 3 });
      let now = null;
      for (const s of ${JSON.stringify(runs)}) {
        if (s.c !== now) { ink(s.c); now = s.c; }
        b.dispatchEvent(new PointerEvent('pointerdown', at(s.x0, s.y)));
        for (let x = s.x0 + 1; x <= s.x1; x++) b.dispatchEvent(new PointerEvent('pointermove', at(x, s.y)));
        b.dispatchEvent(new PointerEvent('pointerup', at(s.x1, s.y)));
      }
    })()`);
    await m.to(cellOn(10, 14), 350);
    await wait(700);
    mark('board');
    for (const [k, who] of cast.entries()) {
      await reopen();
      await page(`document.querySelector('[data-clear]')?.click()`);
      await wait(250);
      board = (await settled()) || board;
      const rows = who.px.map((c, i) => (c ? Math.floor(i / ART_W) : -1)).filter((y) => y >= 0);
      const top = Math.min(...rows), tall = Math.max(...rows) + 1 - top;
      // Which stage each pixel goes up in.
      const parted = !k && Array.isArray(who.parts) && who.parts.length === who.px.length;
      const stages = k ? 1 : parted ? Math.max(...who.parts.filter((v) => v !== null)) + 1 : STAGES;
      const stageOf = (i) => (k ? 0 : parted ? who.parts[i] : Math.min(stages - 1, Math.floor(((Math.floor(i / ART_W) - top) * stages) / tall)));
      mark(`board empty for ${who.name}`);
      await wait(k ? 500 : 0);
      for (let i = 0; i < stages; i++) {
        const mine0 = who.px.map((c, j) => (c && stageOf(j) === i ? c : null));
        const ys = mine0.map((c, j) => (c ? Math.floor(j / ART_W) : -1)).filter((y) => y >= 0);
        if (!ys.length) continue;
        const y0 = Math.min(...ys), y1 = Math.max(...ys);
        const runs = runsOf(mine0, y0, y1);
        // By hand: the longest stroke of a few rows spread over the stage, back and forth, the way you
        // colour something in.
        const n = k ? 2 : BY_HAND;
        const mine = [];
        for (let j = 0; j < n; j++) {
          const y = y0 + Math.round(((y1 - y0) * (j + 0.5)) / n);
          const best = runs.filter((r) => r.y === y).sort((p, q) => (q.x1 - q.x0) - (p.x1 - p.x0))[0];
          if (best) mine.push(best);
        }
        await reopen();
        mark(`drawing ${who.name} ${i + 1} by hand`);
        for (const [j, r] of mine.entries()) {
          const [from, to] = j % 2 ? [r.x1, r.x0] : [r.x0, r.x1];
          await ink(r.c);
          await m.to(cellOn(from, r.y), 140);
          m.down();
          await wait(30);
          await m.to(cellOn(to, r.y), 150 + 18 * Math.abs(to - from));
          await wait(30);
          m.up();
          await wait(40);
        }
        await wait(250);
        // The rest of the stage, all there (the hand's rows again too: anything it missed is filled in).
        await paint(runs);
        if (i === stages - 1) await page(`(() => { const n = document.querySelector('.mt-name'); if (n) { n.value = ${JSON.stringify(who.name)}; n.dispatchEvent(new Event('input', { bubbles: true })); } })()`);
        mark(`drawn ${who.name} stage ${i + 1} of ${stages}`);
        await wait(1300);
      }
      await reopen();
      const save = await centre('[data-save]');
      if (!save) throw new Error('no save button');
      await m.to(save, 320);
      await wait(120);
      await press();
      mark(`saved ${who.name}`);
      await wait(2200);
      await page(`document.querySelector('.mt-fx')?.remove()`);
      const made = (store.settings.characters.drawings || []).filter((x) => !x.friend && x.name === who.name).pop();
      if (made) who.skin = `draw:${made.id}`; else note(`showreel: ${who.name} was not saved`);
      await wait(300);
    }

    // Who wears them: Claude's mate the first, Codex's the second, you the third. In the room, on the
    // lawn's front row, walking together (the room's own walking, only told where to).
    {
      const chars = store.settings.characters;
      const [one, two, three] = cast.map((w) => w.skin);
      store.updateSettings({ timeOfDay: 'day', weather: 'clear', characters: {
        ...chars,
        ...(one ? { ai: { skin: one, accessory: null } } : {}),
        ...(two ? { projects: { ...(chars.projects || {}), 'pixel-shop': { skin: two, accessory: null } } } : {}),
        ...(three ? { user: { skin: three, accessory: null } } : {}),
      } });
    }
    await windows.askRoom('RoomApp.setRoom(window.__reelFull)');
    await m.to(away, 380);
    await roomOut();
    await wait(1400);
    const mate = actors.map.get(`claude:${SESSION}`);
    const walkers = await windows.askRoom(`(() => {
      const first = ${JSON.stringify(`claude:${SESSION}`)};
      const ids = [...RoomApp.state.views.keys()].sort((a, b) => (b === first) - (a === first));
      const at = (x, y) => Iso.cells(RoomApp.state.room).list.find((c) => c.x === x && c.y === y && c.z === 0 && c.kind === 'floor' && walkable(c.id));
      if (!window.__reelDecide) {
        window.__reelDecide = decide;
        decide = (w, now) => { if (!(window.__reelWalkers || []).includes(w.id)) window.__reelDecide(w, now); };
      }
      window.__reelWalkers = ids;
      const from = ${JSON.stringify(WALK.from)};
      const here = ids.map((id, i) => (from[i] ? from[i].slice() : null));
      window.__reelStep = (dx) => ids.map((id, i) => {
        const v = RoomApp.state.views.get(id);
        if (!v || !here[i]) return false;
        const c = at(here[i][0] + dx, here[i][1]);
        if (!c) return false;
        here[i][0] += dx;
        return !!route(v, c.id);
      });
      return ids.map((id, i) => {
        const v = RoomApp.state.views.get(id), c = from[i] && at(from[i][0], from[i][1]);
        if (!v || !c) return false;
        releaseSpot(v);
        place(v, c);
        v.path = [];
        return true;
      });
    })()`).catch((e) => String(e));
    if (!Array.isArray(walkers) || walkers.includes(false)) note(`showreel: not everyone walks (${JSON.stringify(walkers)})`);
    await wait(500);
    mark(`walk: ${Array.isArray(walkers) ? walkers.length : 0} in the room`);
    let gone = 0;
    for (const [i, leg] of WALK.legs.entries()) {
      // Along the row, or (no dx) back to where they started.
      const dx = leg.dx || -gone;
      gone += dx;
      const ok = await windows.askRoom(`window.__reelStep && window.__reelStep(${dx})`).catch(() => null);
      if (!Array.isArray(ok) || ok.includes(false)) note(`showreel: leg ${i + 1} not walked by all (${JSON.stringify(ok)})`);
      if (mate && leg.say) actors.say(mate, leg.say, leg.ms - 200);
      mark(`walk leg ${i + 1}`);
      await wait(leg.ms);
    }
    await windows.askRoom('window.__reelWalkers = null').catch(() => {});
    await roomIn();

    if (!part) await machine();
    mark('end');
    await page(`document.querySelector('.mt-fx')?.remove()`);
    await wait(600);
  } catch (e) {
    note(`showreel: ${e?.stack || e}`);
  } finally {
    m.quit();
    await page(`desk.invoke('media:cmd', 'pause')`).catch(() => {});
    // The real room back before the window closes (closing ends building, and that saves the room).
    await windows.askRoom('RoomApp.quiet = false; window.__reelWalkers = null; if (window.__reelDecide) { decide = window.__reelDecide; window.__reelDecide = null; } window.__reelKeep && RoomApp.setRoom(window.__reelKeep); RoomApp.state.editing && RoomEditor.op({ op: \'edit\', on: false }); document.getElementById(\'reel-bar-away\')?.remove()').catch(() => {});
    if (windows.rw?.zoomed) windows.roomWin('zoom');
    windows.toggleIslandRoom(false);
    await oneSize(false);
    await bare(false).catch(() => {});
    await page('IsleShowreel.agents(null)').catch(() => {});
    await page('IsleShowreel.hold(false)').catch(() => {});
    claude({ hook_event_name: 'SessionEnd', reason: 'prompt_input_exit' });
    codex('SessionEnd', { reason: 'exit' });
    // Back as it was: your look, the drawing and who wore it, the language and name, the light and
    // weather, the island's pages and where the drop sits, and what was only lent. If the drop didn't
    // make it back to the top, the bar comes back as it was too.
    const launcher = store.settings.island.launcher;
    store.updateSettings({ characters: before.characters, language: before.language, island: before.island, userName: before.userName, timeOfDay: before.timeOfDay, weather: before.weather });
    if (launcher !== before.island.launcher) windows.launcherSwitched();
    delete progress.pull;
    delete actors.say;
    try { fs.rmSync(running, { force: true }); } catch { /* showreel.ps1 puts the save back then */ }
    actors.syncResidents();
    if (lent.length) {
      const owned = store.progress.owned;
      for (const id of lent) { const i = owned.indexOf(id); if (i >= 0) owned.splice(i, 1); }
      store.touchProgress();
    }
    windows.showreelFilter = null;
    actors.emit('change', actors.list());
    note('showreel: done');
  }
}

module.exports = { runShowreel };
