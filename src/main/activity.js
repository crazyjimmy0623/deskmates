// Watches the foreground program (via a long-lived PowerShell helper, osascript on macOS) and keyboard/mouse idleness.
const { powerMonitor } = require('electron');
const { spawn, execFile } = require('child_process');
const { EventEmitter } = require('events');
const path = require('path');
const readline = require('readline');

class ActivityMonitor extends EventEmitter {
  constructor() {
    super();
    this.child = null;
    this.respawn = null;
    this.quickExits = 0;
    this.idleTimer = null;
    this.foreground = { app: '', fullscreen: false, alias: '' };
    this.idleSeconds = 0;
    this.stopped = true;
  }

  start() {
    if (!this.stopped) return;
    this.stopped = false;
    this.quickExits = 0;
    this.spawnHelper();
    this.idleTimer = setInterval(() => {
      this.idleSeconds = powerMonitor.getSystemIdleTime();
      this.emit('idle', this.idleSeconds);
    }, 5000);
    // Windows: the microphone or camera in use (a call) keeps you here though idle (actors.setPresent).
    // The system notes each program's last use; one still using it has LastUsedTimeStop 0.
    if (process.platform === 'win32') {
      this.callTimer = setInterval(() => this.checkCall(), 30000);
      this.checkCall();
    }
  }

  // The system notes each program's last use of the device; one still using it has LastUsedTimeStop 0.
  // A program that quit mid-call (an old Discord after an update) stays at 0 for ever, so only a use
  // that started in the last 12 hours counts.
  checkCall() {
    const base = 'HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\CapabilityAccessManager\\ConsentStore';
    const ask = (device) => new Promise((resolve) => {
      execFile('reg', ['query', `${base}\\${device}`, '/s'], { windowsHide: true, timeout: 8000, maxBuffer: 4 << 20 }, (err, out) => {
        if (err || !out) return resolve(false);
        const now = BigInt(Date.now());
        const live = out.split(/\r?\n\s*\r?\n/).some((block) => {
          const start = /LastUsedTimeStart\s+REG_QWORD\s+0x([0-9a-f]+)/i.exec(block);
          const stop = /LastUsedTimeStop\s+REG_QWORD\s+0x([0-9a-f]+)/i.exec(block);
          if (!start || !stop || BigInt(`0x${stop[1]}`) !== 0n) return false;
          const startMs = BigInt(`0x${start[1]}`) / 10000n - 11644473600000n; // FILETIME (100 ns since 1601) -> ms since 1970
          return now - startMs < 12n * 3600000n;
        });
        resolve(live);
      });
    });
    Promise.all([ask('microphone'), ask('webcam')]).then(([mic, cam]) => {
      const on = mic || cam;
      if (on !== this.inCall) { this.inCall = on; this.emit('call', on); }
    });
  }


  spawnHelper() {
    // Packaged builds unpack the script next to app.asar.
    const unpacked = (file) => path.join(__dirname, file).replace('app.asar', 'app.asar.unpacked');
    const child = process.platform === 'darwin'
      ? spawn('/usr/bin/osascript', ['-l', 'JavaScript', unpacked('foreground-mac.js')], { stdio: ['ignore', 'pipe', 'ignore'] })
      : spawn('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', unpacked('foreground.ps1'), '-ParentPid', String(process.pid)], {
        windowsHide: true,
        stdio: ['ignore', 'pipe', 'ignore'],
      });
    this.child = child;
    const born = Date.now();
    readline.createInterface({ input: child.stdout }).on('line', (line) => {
      if (line.startsWith('button|') && line.split('|').length === 2) {
        const down = line.trim() === 'button|True';
        this.emit('mouse-button', down);
        if (down) this.emit('input', 'click');
        return;
      }
      // A key pressed (which one is never known): your mate types along (Common.input).
      if (line.startsWith('input|')) {
        this.emit('input', 'key');
        return;
      }
      const [name, full, alias, zoom, x, y, pid, bounds] = line.trim().split('|');
      this.foreground = { app: name || '', fullscreen: full === 'True', alias: alias || '', maximized: zoom === 'True',
        monitor: x && y ? { x: Number(x), y: Number(y) } : null, pid: Number(pid),
        bounds: bounds ? bounds.split(',').map(Number) : null };
      this.emit('foreground', this.foreground);
    });
    child.on('error', (err) => console.error(`[deskmates] foreground helper: ${err.message}`));
    child.on('exit', (code) => {
      if (this.child === child) this.child = null;
      if (this.stopped) return;
      // The macOS helper's planned restart (see foreground-mac.js): straight back, not a failure.
      if (code === 75) {
        this.spawnHelper();
        return;
      }
      // A helper that dies straight away (a policy that blocks scripts, say) is tried less and less
      // often and then left alone, rather than a new PowerShell every five seconds for ever.
      this.quickExits = Date.now() - born < 30000 ? this.quickExits + 1 : 0;
      if (this.quickExits > 5) {
        console.error('[deskmates] the foreground helper keeps exiting; not starting it again this run');
        return;
      }
      this.respawn = setTimeout(() => {
        this.respawn = null;
        if (!this.stopped) this.spawnHelper();
      }, 5000 * 2 ** Math.max(0, this.quickExits - 1));
    });
  }

  stop() {
    this.stopped = true;
    clearInterval(this.idleTimer);
    clearInterval(this.callTimer);
    // A restart already on its way is called off too, or tracking would come back with the setting off.
    clearTimeout(this.respawn);
    this.respawn = null;
    this.child?.kill();
    this.child = null;
  }
}

module.exports = { ActivityMonitor };
