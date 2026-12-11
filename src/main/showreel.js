// --showreel: a tour played with the real mouse, recorded as the footage for a video that is cut
// afterwards (deskmates-promo/cut-v13.py): nothing here keeps time except the build's four drops (a beat
// apart); every stage is held a while and logged, and the edit cuts from one to the next.
//  1. A drop pops up and the little knight peeks out; it is moved twice, swung round twice and thrown
//     up, flying the last of the way into the island by itself.
//  2. Play on the music card; out beside the island the knight says "HIT IT!", walks, is picked up and
//     swung about; tries on four looks; walks about in the last.
//  3. AI partners: Claude Code and Codex lit on the AI page, a session of each; their mates come out of
//     the island at work, and Codex is done.
//  4. The room comes out (only the room, no window behind it) and fills the screen: four pieces put on
//     the lawn a beat apart, the cabin's shell, everything in it; then eight houses, quick.
//  5. A buddy is drawn for Claude's mate (a few strokes by hand, then the stage done; three times), and
//     it is in the room. Last, the machine: four faces and Mia.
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

// The buddy that gets drawn: the left half of a 32 x 44 picture (the board mirrors it), one letter a
// colour, from row 11 down. Painted colour by colour, outline first, a stroke for each run in a row.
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
const strokes = (letter) => {
  const out = [];
  ART.forEach((row, i) => {
    for (let x = 0; x < row.length;) {
      if (row[x] !== letter) { x += 1; continue; }
      let e = x;
      while (row[e + 1] === letter) e += 1;
      out.push({ y: ART_TOP + i, x0: x, x1: e });
      x = e + 1;
    }
  });
  return out;
};

// Deskmates Music Box: 118.7 beats a minute, a beat at 0.186 s + k * 60/118.7. Play is pressed with the
// song waiting on its beat 112, 32 beats before it gets loud (144).
const B = 60 / 118.7;
const SONG_AT = 0.186 + 112 * B;
// What the x1 pulls give in the video (the real machine is random): better and better, Mia last.
const ROLLS = ['skin:cat', 'skin:robot', 'skin:droid', 'skin:bunbun', 'skin:mia'];
// The ten-pull: a row of ten, Mia (a legend) the best of them, so she is the one shown big after.
const TEN = ['skin:cat', 'obj:arcade', 'acc:vr', 'skin:robot', 'floor:magic', 'skin:chef', 'obj:piano', 'skin:astronaut', 'wall:glass', 'skin:mia'];
// The wardrobe: the knight tries these on, the sunglasses last (he keeps them on for the rest: what is
// worn on top of the head is cut off by the top of the screen out by the island).
const EXTRAS = ['partyhat', 'halo', 'headphones', 'sunglasses'];
const WORN = EXTRAS[EXTRAS.length - 1];
// The island's elements in other arrangements, one after another on the card (after the wardrobe).
const ARRANGEMENTS = [['clock', 'music', 'pomodoro'], ['clock', 'tray'], ['music', 'shot'], ['pomodoro', 'clock', 'shot']];
const LOOKS = EXTRAS.map((a) => `[data-acc="${a}"]`);
// The AI partners' looks until the drawing: Claude's mate a scientist, Codex's a ninja.
const LENT = [...EXTRAS.map((a) => `acc:${a}`), 'skin:knight', 'skin:scientist', 'skin:ninja'];
// The build: the cabin's lawn with these of its pieces dropped onto the grass, a beat apart; its floors,
// walls and stairs; then everything in it.
// Six, in one sweep of the mouse from the back corner round the front of the lawn.
const DROPS = [
  { type: 'tree', x: 0, y: 0 }, { type: 'bush', x: 0, y: 6 }, { type: 'campfire', x: 2, y: 7 },
  { type: 'logpile', x: 5, y: 5 }, { type: 'lantern', x: 6, y: 6 }, { type: 'tree', x: 8, y: 8 },
];
// The buddy's walk in the finished cabin: along the lawn's front row (nothing stands in front of it, so
// nothing covers it), saying something on each leg. [x, y] on the cabin's lawn, what it says, how long.
const WALK = [
  { from: [5, 8], to: [0, 8], say: "🎨 Hi, I'm Mochi!", ms: 2300 },
  { to: [4, 8], say: '🔨 Fixing cart.js…', ms: 2100 },
  { say: '✅ All done!', ms: 2400 },
];
// The buddy, painted in three stages: each starts with a few rows of one colour by hand, then the rest
// of the stage is there at once.
const STAGES = [
  { hand: 'O', rows: [16, 17, 18, 19], rest: ['K', 'O'] },
  { hand: 'C', rows: [28, 29, 30, 31], rest: ['C', 'D'] },
  { hand: 'Y', rows: [12, 13, 14], rest: ['Y', 'W', 'P'] },
];
// The houses after it, quick, each in its own light. No weather anywhere (and no sparks: RoomApp.quiet):
// things falling across the picture distract over the hard cuts.
const HOUSES = [
  { id: 'cyber', sky: { timeOfDay: 'night', weather: 'clear' } },
  { id: 'lake', sky: { timeOfDay: 'day', weather: 'clear' } },
  { id: 'beach', sky: { timeOfDay: 'dusk', weather: 'clear' } },
  { id: 'shop', sky: { timeOfDay: 'day', weather: 'clear' } },
  { id: 'cabin', sky: { timeOfDay: 'night', weather: 'clear' } },
  { id: 'cyber', sky: { timeOfDay: 'dusk', weather: 'clear' } },
  { id: 'lake', sky: { timeOfDay: 'dusk', weather: 'clear' } },
  { id: 'beach', sky: { timeOfDay: 'night', weather: 'clear' } },
];

async function runShowreel({ windows, store, actors, progress, dispatch, agent, note }) {
  // --showreel-part=draw: only the drawing and the room after it (to take that again).
  // --showreel-part=room: only the building, the lawn to the last house.
  // --showreel-part=roomopen: only the room coming out of the card.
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
  // English for the video, you as the little knight with nothing on, the AI partners in their looks,
  // nobody living in the room, no project of this computer anywhere. The wallpaper is left as it is.
  store.updateSettings({ language: 'en', userName: 'You', timeOfDay: 'day', weather: 'clear', characters: { ...store.settings.characters, user: { skin: 'knight', accessory: null }, ai: { skin: 'scientist', accessory: null }, projects: { 'pixel-shop': { skin: 'ninja', accessory: null } }, residents: [] } });
  // The pages: the clock, the music and screenshots; the other arrangements; the AI partners; the mates.
  store.updateSettings({ island: { ...store.settings.island, layout: [['clock', 'music', 'shot'], ...ARRANGEMENTS, ['ai'], ['mates']] } });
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
  const roomOut = async () => {
    await bare(true);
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
      // open the card) and the knight peeks out from behind it and hops on top.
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
      const bc = await grab();
      mark('swing');
      await circles(bc, 95, 2, 1300);
      // A little wind-up, then faster and faster towards the top's middle, and let go 420 px on, at full
      // speed and still some 300 px short of the top: the drop is going up, and where it is headed is
      // the bar (orb.js endMove: where it would be 0.12 s on). Slower or let go lower, it would just land.
      const from = { x: bc.x - 16, y: bc.y + 58 };
      await m.to(from, 190);
      mark('throw');
      { const to = { x: display.x + display.width / 2, y: display.y + 8 };
        const far = Math.hypot(to.x - from.x, to.y - from.y), ux = (to.x - from.x) / far, uy = (to.y - from.y) / far;
        const D = Math.min(420, far - 250), T = 220, s0 = Date.now();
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
      // and, out beside the island, the knight says so.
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
      await wait(500);
      await shut();
      await page(`IsleShowreel.stand('user', 1)`);
      if (me()) actors.say(me(), '🎶 HIT IT!', 2600);
      mark('hit it');
      await wait(2700);

      // He walks off along the edge; then he's picked up by the head, swung about and let go: he falls
      // back onto the edge.
      const mateW = await page('(() => { const r = IsleShowreel.mate("user"); return r ? r.w : 40; })()');
      await page(`IsleShowreel.walk('user', ${Math.round(150 + mateW)}, 1, 8)`);
      mark('walk');
      await m.to({ x: display.x + display.width / 2 + 560, y: display.y + 300 }, 900);
      await wait(2400);
      const head = async () => { const r = await page(`IsleShowreel.mate('user')`); return r && onScreen({ x: r.x, y: r.y + 9 }); };
      let held = await head();
      if (!held) throw new Error('the knight is not out');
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
      await wait(2200);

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
      await page(`IsleShowreel.setLayout(${JSON.stringify(kept)})`);
      mark('sliding done');
      await page('IsleShowreel.hold(false)');
      await shut();

      // 3. AI partners: the AI page with Claude Code and Codex lit; a session of each starts.
      await go('ai');
      await page('IsleShowreel.agents(true)');
      await wait(300);
      await openCard();
      await wait(300);
      mark('ai page');
      await wait(500);
      claude({ hook_event_name: 'SessionStart', source: 'startup' });
      claude({ hook_event_name: 'UserPromptSubmit', prompt: 'add a cart button' });
      claude({ hook_event_name: 'PreToolUse', tool_name: 'Edit', tool_input: { file_path: 'cart.js' } });
      mark('claude row');
      await wait(900);
      codex('SessionStart', { source: 'startup' });
      codex('UserPromptSubmit', { prompt: 'fix the tests' });
      codex('PreToolUse', { tool_name: 'Bash', tool_input: { command: 'npm test' } });
      mark('codex row');
      await wait(2200);
      // Shut: their mates are out by the island, at work.
      await shut();
      mark('ai mates');
      await wait(3200);
      codex('Stop', {});
      mark('codex done');
      await wait(2600);
    } else {
      // Only one part: the knight in his last look, the AI partners at work. (No music: the edit lays
      // the song under it.)
      store.updateSettings({ characters: { ...store.settings.characters, user: { skin: 'knight', accessory: WORN } } });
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
    }

    if (part !== 'draw') {
      // 4. You build: the room comes out on a square of lawn, the whole plot, at its biggest; six
      // things are put on the grass a beat apart; the cabin's floors, walls and stairs go up on it; then
      // everything in it drops in. Every house after it is drawn in one frame that holds the biggest of
      // them, so none is cut off by the window and the picture doesn't jump from one to the next.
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
        const drops = ${JSON.stringify(DROPS)}.map((p) => full.objects.find((o) => o.type === p.type && o.x === p.x && o.y === p.y && lawn(o.f || 0))).filter(Boolean);
        const fz = (o) => zs[o.f || 0]?.z || 0;
        const grass = zs.findIndex((zn, f) => lawn(f));
        const cols = [...new Set(full.tiles.map((t) => t[0] + ',' + t[1]))].map((k) => k.split(',').map(Number));
        window.__reelFull = full;
        window.__reelHouses = houses;
        window.__reelDrops = drops;
        window.__reelPlot = cols.map(([x, y]) => [x, y, grass]);
        window.__reelShell = held({ ...full, objects: drops.slice() });
        window.__reelRest = full.objects.filter((o) => !drops.includes(o)).sort((a, b) => fz(a) - fz(b) || (a.x + a.y) - (b.x + b.y));
        RoomApp.setRoom(held({ ...full, tiles: window.__reelPlot.slice(), objects: [], flights: [], walls: [], rails: [] }));
        return drops.length;
      })()`);
      if (n !== DROPS.length) note(`showreel: only ${n} pieces to drop`);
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
          const o = window.__reelDrops[${i}]; const R = RoomApp.state.room; const fp = Iso.footprint(o); const org = Iso.origin(R);
          const x = fp.x + fp.w / 2, y = fp.y + fp.d / 2, z = Iso.floorZ(R, o.f || 0);
          const c = RoomApp.canvas.getBoundingClientRect(); const k = c.width / (RoomApp.canvas.width / RoomApp.Z());
          return { x: c.left + (org.x + Iso.TU * (x - y)) * k, y: c.top + (org.y + Iso.TU * (x + y) / 2 - z - 8) * k };
        })()`);
        const b = windows.room.getBounds();
        return r && { x: b.x + r.x, y: b.y + r.y };
      };
      // A beat apart, by the clock: every spot found first (asking the room takes time), then each move
      // made inside its beat so the piece goes down right on it.
      const spots = [];
      for (let i = 0; i < n; i++) spots.push(await spot(i));
      if (spots[0]) await m.to(spots[0], 300);
      const beat0 = Date.now() + 500;
      for (let i = 0; i < n; i++) {
        if (i && spots[i]) await m.to(spots[i], Math.min(260, Math.max(60, beat0 + i * B * 1000 - Date.now() - 60)));
        await wait(Math.max(0, beat0 + i * B * 1000 - Date.now()));
        windows.askRoom(`RoomApp.dropIn(window.__reelDrops[${i}])`);
        mark(`drop ${i + 1}`);
      }
      await wait(500);
      await m.to(away, 380);
      await wait(900);
      windows.askRoom(`RoomApp.assemble(window.__reelShell, { ms: 1300, have: window.__reelDrops, ground: window.__reelPlot })`);
      mark('shell going up');
      await wait(1300 + 250);
      mark('shell');
      await wait(1400);
      const dropMs = await windows.askRoom(`(() => {
        const objs = window.__reelRest, per = Math.max(1, Math.ceil(objs.length / 32));
        let i = 0;
        const t = setInterval(() => {
          for (const o of objs.slice(i, i + per)) RoomApp.dropIn(o);
          i += per;
          if (i >= objs.length) { clearInterval(t); RoomApp.setRoom(window.__reelFull); }
        }, 40);
        return Math.ceil(objs.length / per) * 40;
      })()`);
      mark('furniture dropping in');
      await wait((dropMs || 1300) + 250);
      mark('cabin');
      await wait(2200);
      // Eight more, quick: each up in under a second in its own light, and held a moment.
      const UP = 800;
      for (const [i, h] of HOUSES.entries()) {
        store.updateSettings(h.sky);
        windows.askRoom(`RoomApp.assemble(window.__reelHouses[${i}], { ms: ${UP} })`);
        mark(`house ${h.id} ${h.sky.timeOfDay} going up`);
        await wait(UP + 350);
        mark(`house ${h.id} ${h.sky.timeOfDay}`);
        await wait(1100);
      }
      await roomIn();
      // --showreel-part=room: only the building (what follows `finally` puts everything back).
      if (part === 'room') { mark('end'); return; }
    } else {
      // The drawing alone: the cabin ready for the room after it.
      await windows.askRoom(`(() => { window.__reelKeep = RoomApp.state.room; RoomApp.quiet = true; window.__reelFull = Iso.blueprintRoom('cabin'); })()`);
    }

    // 5. A buddy is drawn for Claude's mate, in three stages: each starts with a few rows by hand, then
    // the stage is all there. Named and saved ("Drawn!").
    await go('mates', 'equip:ai');
    await go('mates', 'studio');
    await openCard();
    await waitFor('[data-mode="draw"]');
    await page(`(() => { document.querySelector('[data-mode="draw"]')?.click(); })()`);
    await waitFor('[data-clear]');
    await page(`(() => { document.querySelector('[data-clear]')?.click(); })()`);
    await reopen();
    await waitFor('.mt-board');
    await mustBeOpen('draw');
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
    const pen = (letter) => page(`document.querySelector('[data-pen="${INK[letter]}"]')?.click()`);
    // A colour's runs, at once: press, drag along, let go, from the page.
    const paint = (runs) => page(`(() => {
      const b = document.querySelector('.mt-board'); if (!b) return;
      const r = b.getBoundingClientRect();
      const at = (x, y) => ({ bubbles: true, button: 0, pointerId: 7, clientX: r.left + x * 6 + 3, clientY: r.top + y * 6 + 3 });
      for (const s of ${JSON.stringify(runs)}) {
        b.dispatchEvent(new PointerEvent('pointerdown', at(s.x0, s.y)));
        for (let x = s.x0 + 1; x <= s.x1; x++) b.dispatchEvent(new PointerEvent('pointermove', at(x, s.y)));
        b.dispatchEvent(new PointerEvent('pointerup', at(s.x1, s.y)));
      }
    })()`);
    await m.to(cellOn(10, 14), 350);
    await wait(700);
    mark('board');
    for (let i = 0; i < STAGES.length; i++) {
      const st = STAGES[i];
      // By hand: a stroke along each row, back and forth, the way you colour something in.
      await reopen();
      board = (await settled()) || board;
      await pen(st.hand);
      const mine = strokes(st.hand).filter((r) => st.rows.includes(r.y));
      mark(`drawing ${i + 1} by hand`);
      for (let j = 0; j < mine.length; j++) {
        const r = mine[j];
        const [a, b] = j % 2 ? [r.x1, r.x0] : [r.x0, r.x1];
        await m.to(cellOn(a, r.y), 140);
        m.down();
        await wait(30);
        await m.to(cellOn(b, r.y), 150 + 18 * Math.abs(b - a));
        await wait(30);
        m.up();
        await wait(40);
      }
      await wait(250);
      // The rest of the stage, all there.
      for (const letter of st.rest) {
        await pen(letter);
        await paint(strokes(letter)); // the hand's rows again too: anything it missed is filled in
      }
      if (i === STAGES.length - 1) await page(`(() => { const n = document.querySelector('.mt-name'); if (n) { n.value = 'Mochi'; n.dispatchEvent(new Event('input', { bubbles: true })); } })()`);
      mark(`drawn stage ${i + 1}`);
      await wait(1300);
    }
    await reopen();
    const save = await centre('[data-save]');
    if (!save) throw new Error('no save button');
    await m.to(save, 320);
    await wait(120);
    await press();
    mark('saved');
    await wait(2200);
    await page(`document.querySelector('.mt-fx')?.remove()`);

    // Claude's mate is the buddy now: in the room, at work, the knight beside it.
    store.updateSettings({ timeOfDay: 'day', weather: 'clear' });
    await windows.askRoom('RoomApp.setRoom(window.__reelFull)');
    await m.to(away, 380);
    await roomOut();
    await wait(1400);
    const mochi = actors.map.get(`claude:${SESSION}`);
    // It walks where the tour says (not to its desk inside): the room's own walking, only told where to.
    const walker = await windows.askRoom(`(() => {
      const id = ${JSON.stringify(`claude:${SESSION}`)};
      const v = RoomApp.state.views.get(id);
      if (!v) return 'no view';
      const at = (x, y) => Iso.cells(RoomApp.state.room).list.find((c) => c.x === x && c.y === y && c.z === 0 && c.kind === 'floor' && walkable(c.id));
      if (!window.__reelDecide) {
        window.__reelDecide = decide;
        decide = (w, now) => { if (w.id !== window.__reelWalker) window.__reelDecide(w, now); };
      }
      window.__reelWalker = id;
      window.__reelGo = (x, y) => { const c = at(x, y); return !!c && route(v, c.id); };
      const c = at(${WALK[0].from[0]}, ${WALK[0].from[1]});
      if (!c) return 'no cell';
      releaseSpot(v);
      place(v, c);
      v.path = [];
      return 'ok';
    })()`).catch((e) => String(e));
    if (walker !== 'ok') note(`showreel: the buddy does not walk (${walker})`);
    await wait(500);
    mark('mochi in the room');
    for (const [i, leg] of WALK.entries()) {
      if (leg.to) {
        const ok = await windows.askRoom(`window.__reelGo && window.__reelGo(${leg.to[0]}, ${leg.to[1]})`).catch(() => false);
        if (!ok) note(`showreel: no way to ${leg.to}`);
      }
      if (mochi) actors.say(mochi, leg.say, leg.ms - 200);
      mark(`mochi says ${i + 1}`);
      await wait(leg.ms);
    }
    await windows.askRoom('window.__reelWalker = null').catch(() => {});
    await roomIn();

    if (!part) {
      // Last, the machine: x10 pressed once; the row of ten turns over, and Mia, a legend, the best of
      // them, comes up big.
      await go('mates', 'gacha');
      await wait(300);
      await openCard();
      await reopen();
      await waitFor('[data-pull="10"]');
      await wait(600);
      mark('machine');
      const pull10 = await centre('[data-pull="10"]');
      if (!pull10) throw new Error('no recruit x10 button');
      await m.to(pull10, 380);
      await wait(250);
      await press();
      mark('pull 10');
      await wait(5200);
    }
    mark('end');
    await page(`document.querySelector('.mt-fx')?.remove()`);
    await wait(600);
  } catch (e) {
    note(`showreel: ${e?.stack || e}`);
  } finally {
    m.quit();
    await page(`desk.invoke('media:cmd', 'pause')`).catch(() => {});
    if (windows.rw?.zoomed) windows.roomWin('zoom');
    windows.toggleIslandRoom(false);
    await bare(false).catch(() => {});
    await windows.askRoom('RoomApp.quiet = false; window.__reelWalker = null; if (window.__reelDecide) { decide = window.__reelDecide; window.__reelDecide = null; } window.__reelKeep && RoomApp.setRoom(window.__reelKeep)').catch(() => {});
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
