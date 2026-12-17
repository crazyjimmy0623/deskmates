// Is Unity compiling, or in Play? (Mac: Readers/UnityWatch.swift.) Asks the local server the
// com.unity.pipeline package opens (127.0.0.1 only; it needs the token the package writes to
// <project>/Library/Pipeline/.unity-pipeline-port). While scripts reload the server goes away and the
// file is deleted: that counts as compiling too. Projects are looked for one or two folders under
// Documents\GitHub, like the Mac. Without the package, compiling comes from Editor.log (unity-log.js)
// and Play isn't known.
const fs = require('fs');
const http = require('http');
const os = require('os');
const path = require('path');
const win = require('./session-window');

const ROOT = path.join(os.homedir(), 'Documents', 'GitHub');

function parse(file, pids) {
  try {
    const j = JSON.parse(fs.readFileSync(file, 'utf8'));
    if (!pids.has(j.pid) || !Number.isInteger(j.port) || typeof j.evalToken !== 'string') return null;
    return { pid: j.pid, port: j.port, token: j.evalToken };
  } catch {
    return null;
  }
}

function status(port, token) {
  return new Promise((resolve) => {
    const req = http.get({ host: '127.0.0.1', port, path: '/api/editor_status', timeout: 1500, headers: { Authorization: `Bearer ${token}` } }, (res) => {
      const parts = [];
      res.on('data', (c) => parts.push(c));
      res.on('end', () => {
        if (res.statusCode !== 200) return resolve(null);
        try { resolve(JSON.parse(Buffer.concat(parts).toString('utf8'))); } catch { resolve(null); }
      });
    });
    req.on('timeout', () => req.destroy());
    req.on('error', () => resolve(null));
  });
}

function watcher() {
  let descriptor = null; // the .unity-pipeline-port found (kept while a reload deletes it)
  let descriptorPid = 0;
  let nextScan = 0;
  let seenPid = 0; // this Unity's server answered (gone afterwards = reloading)
  let lostSince = 0;
  let last = { running: false, compiling: false, playing: false, known: false };

  function find(pids) {
    if (descriptor) {
      const d = parse(descriptor, pids);
      if (d) return d;
      // Gone while that Unity still runs: it is reloading, wait for it. Otherwise look again.
      if (!fs.existsSync(descriptor) && pids.has(descriptorPid)) return null;
      descriptor = null;
      nextScan = 0;
    }
    if (Date.now() < nextScan) return null;
    nextScan = Date.now() + 30000;
    const list = (dir) => { try { return fs.readdirSync(dir, { withFileTypes: true }).filter((e) => e.isDirectory()).map((e) => path.join(dir, e.name)); } catch { return []; } };
    const one = list(ROOT);
    for (const dir of [...one, ...one.flatMap(list)]) {
      const file = path.join(dir, 'Library', 'Pipeline', '.unity-pipeline-port');
      const d = parse(file, pids);
      if (d) { descriptor = file; descriptorPid = d.pid; return d; }
    }
    return null;
  }

  // { running, compiling, playing, known }: known = the package's server told us (else Play is unknown).
  // all: the process list already read (session-window.js processesAsync), else it is read here.
  return async function read(all = null) {
    if (!all) {
      try { all = win.processes(); } catch { return last; }
    }
    const pids = new Set([...all].filter(([, v]) => v.exe === 'unity.exe').map(([pid]) => pid));
    if (!pids.size) {
      seenPid = 0;
      last = { running: false, compiling: false, playing: false, known: false };
      return last;
    }
    const s = { running: true, compiling: false, playing: false, known: false };
    const d = find(pids);
    const st = d && await status(d.port, d.token);
    if (st) {
      lostSince = 0;
      seenPid = d.pid;
      s.known = true;
      s.compiling = !!(st.compiling || st.domainReloadInProgress);
      s.playing = typeof st.playMode === 'string' ? st.playMode !== 'stopped' : false;
    } else if (seenPid && pids.has(seenPid)) {
      lostSince ||= Date.now();
      if (Date.now() - lostSince < 180000) {
        // The file gone = reloading scripts; no answer = busy: keep what it last said.
        s.known = true;
        s.compiling = d ? last.compiling : true;
        s.playing = last.playing;
      } else {
        // Three minutes without it: not a reload (the package was removed, the server died). Look again.
        seenPid = 0;
        descriptor = null;
        lostSince = 0;
        nextScan = 0;
      }
    }
    last = s;
    return s;
  };
}

module.exports = { watcher };
