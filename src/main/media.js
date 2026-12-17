// The song playing now, for the island's music card (Island.swift musicView; the Mac reads the same
// through MediaRemote, Watchers.swift MediaControl). A long-lived hidden PowerShell (media.ps1) reads
// the system's media session and takes play / pause / skip / seek / volume / focus on stdin.
//   invoke 'media:get'                -> the state below, or null when nothing plays
//   invoke 'media:cmd' (name, value)  -> play | pause | toggle | next | prev | seek <s> | volume <step> | focus
//   broadcast 'media'                 -> { title, artist, album, app, name, playing, elapsed, duration,
//                                          stamp, rate, type, art, icon } or null
// `type`: what the player says it plays (0 unknown, 1 music, 2 video, 3 image).
// `elapsed` is the second the player was at, at `stamp` (ms): the card counts on from there itself.
const { nativeImage } = require('electron');
const { spawn } = require('child_process');
const fs = require('fs');
const path = require('path');
const readline = require('readline');

// Reads the script that follows on stdin up to '#END' and runs it with the same reader: the script is
// too long for a command line, and a file inside app.asar is out of PowerShell's reach.
const LOADER = "$in = New-Object IO.StreamReader([Console]::OpenStandardInput(), (New-Object Text.UTF8Encoding($false))); "
  + "$src = New-Object Text.StringBuilder; while ($null -ne ($l = $in.ReadLine()) -and $l -ne '#END') { [void]$src.AppendLine($l) }; "
  + '. ([scriptblock]::Create($src.ToString()))';
const COMMANDS = ['play', 'pause', 'toggle', 'next', 'prev', 'seek', 'volume', 'focus'];

function setup(ctx) {
  const { handle, broadcast, app, note } = ctx;
  let state = null;
  if (process.platform !== 'win32') {
    handle('media:get', () => null);
    handle('media:cmd', () => false);
    return { stop() {} };
  }

  let child = null;
  let stopped = false;
  let respawn = null;
  let quickExits = 0;
  let art = '';
  const icons = new Map(); // logo or exe path -> data URL ('' = none), asked once each
  let lastError = '';

  // The player's own icon, small in the cover's corner (the Mac shows the app's icon there too): a
  // Store app's tile picture, else the icon in its exe.
  async function iconFor(exe, logo) {
    const k = logo || exe;
    if (!k) return '';
    if (icons.has(k)) return icons.get(k);
    icons.set(k, '');
    try {
      const img = logo ? nativeImage.createFromPath(logo) : await app.getFileIcon(exe, { size: 'large' });
      if (!img.isEmpty()) icons.set(k, img.toDataURL());
    } catch { /* no icon then */ }
    return icons.get(k);
  }

  // Where the song is now, counting on from where the player last said it was.
  const position = (s, now = Date.now()) => s.elapsed + (s.playing ? ((now - s.stamp) / 1000) * (s.rate > 0 ? s.rate : 1) : 0);

  // Every window hears only real changes: another song, play / pause, a jump. The player saying it is
  // one second further on, as expected, isn't one.
  function publish(next) {
    const was = state;
    state = next;
    const same = was && next && ['title', 'artist', 'album', 'app', 'playing', 'duration', 'art', 'icon'].every((k) => was[k] === next[k])
      && Math.abs(position(was) - position(next)) < 1.5;
    if (same || (!was && !next)) return;
    broadcast('media', state);
    ctx.onMedia?.(state); // something playing: you're here though idle (actors.setPresent)
  }

  async function take(line) {
    let msg;
    try {
      msg = JSON.parse(line);
    } catch {
      return;
    }
    // Said once, not every second it goes on.
    if (msg.error) {
      if (msg.error !== lastError) note(`media: ${msg.error}`);
      lastError = msg.error;
      return;
    }
    lastError = '';
    if (!msg.title) {
      art = '';
      publish(null);
      return;
    }
    if (typeof msg.art === 'string') art = msg.art;
    const icon = await iconFor(msg.exe, msg.logo);
    publish({
      title: msg.title, artist: msg.artist || '', album: msg.album || '', app: msg.app || '', name: msg.name || '',
      playing: !!msg.playing, elapsed: Number(msg.elapsed) || 0, duration: Number(msg.duration) || 0,
      stamp: Number(msg.stamp) || Date.now(), rate: Number(msg.rate) || 0, type: Number(msg.type) || 0, art, icon,
    });
  }

  function start() {
    const script = fs.readFileSync(path.join(__dirname, 'media.ps1'), 'utf8');
    const enc = Buffer.from(LOADER, 'utf16le').toString('base64');
    const c = spawn('powershell.exe', ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', enc], {
      windowsHide: true,
      stdio: ['pipe', 'pipe', 'ignore'],
      env: { ...process.env, DESKMATES_PID: String(process.pid) },
    });
    child = c;
    const born = Date.now();
    c.stdin.on('error', () => {}); // written to after it died: the exit below deals with it
    c.stdin.write(`${script}\n#END\n`);
    // One line at a time: an icon being looked up must not let an older line land after a newer one.
    let queue = Promise.resolve();
    readline.createInterface({ input: c.stdout }).on('line', (l) => { queue = queue.then(() => take(l)); });
    c.on('error', (err) => note(`media helper: ${err.message}`));
    c.on('exit', (code) => {
      if (child === c) child = null;
      if (stopped) return;
      publish(null);
      // One that dies at once (scripts blocked, no WinRT) is tried less and less often, then let be.
      quickExits = Date.now() - born < 30000 ? quickExits + 1 : 0;
      if (quickExits > 5) {
        note('media helper keeps exiting; not starting it again this run');
        return;
      }
      note(`media helper exited (${code}); starting it again`);
      respawn = setTimeout(() => { respawn = null; if (!stopped) start(); }, 5000 * 2 ** Math.max(0, quickExits - 1));
    });
  }

  handle('media:get', () => state);
  handle('media:cmd', (name, value) => {
    if (!COMMANDS.includes(name) || !child) return false;
    const n = Number(value);
    if ((name === 'seek' || name === 'volume') && !Number.isFinite(n)) return false;
    child.stdin.write(name === 'seek' || name === 'volume' ? `${name} ${n}\n` : `${name}\n`);
    return true;
  });
  start();

  return {
    stop() {
      stopped = true;
      clearTimeout(respawn);
      child?.stdin.end(); // it ends itself when stdin closes; kill in case it is stuck
      child?.kill();
      child = null;
    },
  };
}

module.exports = { setup };
