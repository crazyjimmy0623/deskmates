// The island's Git card, main-process half: a copy of the Mac's GitWatch (mac/Sources/Deskmates/
// Readers/GitWatch.swift). Looks one level under a few folders for repos, reads `git status` for each, and
// opens one in GitHub Desktop when clicked. Read-only: never fetches, pulls or writes the index.
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFile, spawn } = require('child_process');
const { shell, Menu, BrowserWindow } = require('electron');

const EVERY = 60 * 1000; // the Mac's poll: "Git 分頁上的數字每分鐘"
const FIRST = 15 * 1000; // the Mac's first non-forced read lands at tick 450 (15 s in)
const TIMEOUT = 5000; // a stuck repo (network drive) is killed after 5 s, like the Mac
const PARALLEL = 4; // repos read at once: quick without a burst of git.exe
const CLEAN_MAX = 40; // every dirty repo is listed; clean ones at most 40

// '~' and %VAR% the way a person writes a folder in settings.
const expand = (p) => path.resolve(os.homedir(), String(p)
  .replace(/^~(?=$|[\\/])/, os.homedir())
  .replace(/%([^%]+)%/g, (m, k) => process.env[k] ?? m));

// The folders to look in: settings.island.gitRoots, or the usual Windows homes of repos (the Mac's
// default is ~/Documents/GitHub only; on Windows people keep them in several places).
function roots(store, app) {
  const set = store.settings?.island?.gitRoots;
  let list;
  if (Array.isArray(set) && set.length) list = set.filter((s) => typeof s === 'string' && s.trim()).map(expand);
  else {
    const home = os.homedir();
    let docs = path.join(home, 'Documents');
    try { docs = app.getPath('documents'); } catch { /* not ready: the plain one */ }
    // Documents may be moved into OneDrive, so both spellings.
    list = [path.join(home, 'dev'), path.join(home, 'source', 'repos'), path.join(docs, 'GitHub'), path.join(home, 'Documents', 'GitHub'), path.join(home, 'projects')];
  }
  const seen = new Set();
  return list.filter((p) => !seen.has(p.toLowerCase()) && seen.add(p.toLowerCase()));
}

// git.exe: the one on PATH, else Git for Windows' usual place, else the copy inside GitHub Desktop
// (an app started from Explorer may not have Git's folder on its PATH).
let gitExe = null;
function findGit() {
  if (gitExe) return Promise.resolve(gitExe);
  const local = process.env.LOCALAPPDATA || path.join(os.homedir(), 'AppData', 'Local');
  const cands = ['git', path.join(process.env.ProgramFiles || 'C:\\Program Files', 'Git', 'cmd', 'git.exe')];
  const gd = desktopApp();
  if (gd) cands.push(path.join(path.dirname(gd), 'resources', 'app', 'git', 'cmd', 'git.exe'));
  cands.push(path.join(local, 'Programs', 'Git', 'cmd', 'git.exe'));
  const tryOne = (i) => new Promise((resolve) => {
    if (i >= cands.length) return resolve(null);
    execFile(cands[i], ['--version'], { windowsHide: true, timeout: TIMEOUT }, (err) => {
      if (!err) { gitExe = cands[i]; resolve(gitExe); } else resolve(tryOne(i + 1));
    });
  });
  return tryOne(0);
}

// GitHub Desktop's own exe in its newest app-x.y.z folder: what its `github` command line runs.
function desktopApp() {
  const local = process.env.LOCALAPPDATA || path.join(os.homedir(), 'AppData', 'Local');
  const base = path.join(local, 'GitHubDesktop');
  try {
    const ver = (n) => n.slice(4).split('.').map((x) => parseInt(x, 10) || 0);
    const newer = (a, b) => { const x = ver(a); const y = ver(b); for (let i = 0; i < 3; i++) if (x[i] !== y[i]) return y[i] - x[i]; return 0; };
    for (const d of fs.readdirSync(base).filter((n) => /^app-\d/.test(n)).sort(newer)) {
      const exe = path.join(base, d, 'GitHubDesktop.exe');
      if (fs.existsSync(exe)) return exe;
    }
  } catch { /* not installed per-user */ }
  for (const exe of [path.join(base, 'GitHubDesktop.exe'), path.join(process.env.ProgramFiles || 'C:\\Program Files', 'GitHub Desktop', 'GitHubDesktop.exe')]) {
    if (fs.existsSync(exe)) return exe;
  }
  return null;
}

// One repo: `git status --porcelain=v2 --branch`. Every line that isn't a "# branch" header is a
// changed file (the Mac counts v1's lines the same way). null when git fails (not a repo, not
// trusted, too slow): the Mac leaves those out.
function status(git, dir) {
  return new Promise((resolve) => {
    execFile(git, ['-C', dir, 'status', '--porcelain=v2', '--branch', '--untracked-files=normal'], {
      windowsHide: true, timeout: TIMEOUT, maxBuffer: 64 * 1024 * 1024,
      // No optional locks: reading status must never touch the index while GitHub Desktop works.
      env: { ...process.env, GIT_OPTIONAL_LOCKS: '0', GIT_TERMINAL_PROMPT: '0' },
    }, (err, out) => {
      if (err) return resolve(null);
      let branch = '';
      let ahead = 0;
      let behind = 0;
      let changed = 0;
      for (const line of String(out).split('\n')) {
        if (!line) continue;
        if (line.startsWith('# branch.head ')) branch = line.slice(14).trim();
        else if (line.startsWith('# branch.ab ')) {
          const m = /\+(\d+) -(\d+)/.exec(line);
          if (m) { ahead = +m[1]; behind = +m[2]; }
        } else if (line[0] !== '#') changed++;
      }
      // v1 (what the Mac reads) calls a detached HEAD "HEAD (no branch)".
      if (branch === '(detached)') branch = 'HEAD (no branch)';
      resolve({ id: dir, name: path.basename(dir), branch, changed, ahead, behind, dirty: changed > 0 || ahead > 0 });
    });
  });
}

// Every folder one level under each root that has a .git (folder, or file for worktrees).
async function scan(rootList) {
  const git = await findGit();
  if (!git) return [];
  const dirs = [];
  for (const root of rootList) {
    let names;
    try { names = fs.readdirSync(root); } catch { continue; }
    for (const n of names.sort()) {
      if (n.startsWith('.')) continue;
      const dir = path.join(root, n);
      if (fs.existsSync(path.join(dir, '.git'))) dirs.push(dir);
    }
  }
  const out = [];
  let next = 0;
  const worker = async () => {
    while (next < dirs.length) {
      const r = await status(git, dirs[next++]);
      if (r) out.push(r);
    }
  };
  await Promise.all(Array.from({ length: Math.min(PARALLEL, dirs.length) }, worker));
  // Changed and unpushed first, then by name; clean ones at most 40.
  const byName = (a, b) => { const x = a.name.toLowerCase(); const y = b.name.toLowerCase(); return x < y ? -1 : x > y ? 1 : 0; };
  return [...out.filter((r) => r.dirty).sort(byName), ...out.filter((r) => !r.dirty).sort(byName).slice(0, CLEAN_MAX)];
}

function setup(ctx) {
  const { handle, broadcast, app, store } = ctx;
  let repos = [];
  let loaded = false;
  let reading = false;
  let last = 0;
  // Recording the showreel (--showreel): made-up repos, not the ones on this computer.
  const SHOWREEL = process.argv.includes('--showreel') && [
    ['deskmates', 'main', 3, 1], ['pixel-editor', 'main', 0, 0], ['monster-meal-time', 'dev', 12, 0], ['website', 'main', 1, 2],
  ].map(([name, branch, changed, ahead]) => ({ id: `C:\Projects\${name}`, name, branch, changed, ahead, behind: 0, dirty: changed > 0 || ahead > 0 }));
  const snapshot = () => (SHOWREEL ? { repos: SHOWREEL, loaded: true } : { repos, loaded });

  // force = the card just showed the Git page (or its refresh button); otherwise once a minute.
  function refresh(force = false) {
    // (a little under a minute: the timer itself ticks every minute and must not just miss)
    if (reading || (!force && Date.now() - last < EVERY - 2000)) return;
    reading = true;
    last = Date.now();
    scan(roots(store, app)).catch(() => []).then((list) => {
      reading = false;
      const was = loaded;
      loaded = true;
      if (!was || JSON.stringify(list) !== JSON.stringify(repos)) {
        repos = list;
        broadcast('git', snapshot());
      }
    });
  }

  // GitWatch.open: settings.island.gitApp names what opens a repo (default GitHub Desktop; a full
  // path to an .exe also works); when it isn't there, the folder opens in Explorer (the Mac: Finder).
  function open(dir) {
    const name = store.settings?.island?.gitApp || 'GitHub Desktop';
    const run = (exe, args) => {
      const p = spawn(exe, args, { detached: true, stdio: 'ignore', windowsHide: false, cwd: dir });
      p.unref();
      return p;
    };
    if (/^(github( desktop)?|githubdesktop(\.exe)?)$/i.test(name.trim())) {
      const exe = desktopApp();
      if (exe) {
        // Exactly what GitHub Desktop's `github <path>` runs; adds the repo if it isn't listed yet.
        run(exe, [`--cli-open=${dir}`]).on('error', () => {
          shell.openExternal(`x-github-client://openLocalRepo/${encodeURIComponent(dir)}`).catch(() => shell.openPath(dir));
        });
        return;
      }
    } else if (path.isAbsolute(name) && fs.existsSync(name)) {
      run(name, [dir]).on('error', () => shell.openPath(dir));
      return;
    }
    shell.openPath(dir);
  }

  // The Mac's right-click menu on a row: show the folder, open a terminal there. The page passes
  // the words so they follow its language.
  function menu(dir, labels, e) {
    const [showLabel, termLabel] = Array.isArray(labels) ? labels : [];
    const items = [
      { label: String(showLabel || 'Show in File Explorer'), click: () => shell.showItemInFolder(dir) },
      {
        label: String(termLabel || 'Open in Terminal'),
        click: () => {
          // Windows Terminal in that folder ('-d .' with cwd: no quoting of the path), else a console.
          const go = (cmd, args) => {
            const p = spawn(cmd, args, { detached: true, stdio: 'ignore', windowsHide: false, cwd: dir });
            p.unref();
            return p;
          };
          go('wt.exe', ['-d', '.']).on('error', () => go('cmd.exe', ['/c', 'start', 'cmd.exe']));
        },
      },
    ];
    Menu.buildFromTemplate(items).popup({ window: e && BrowserWindow.fromWebContents(e.sender) });
  }

  // Only paths this scan found can be opened (the page never names arbitrary folders).
  const known = (dir) => typeof dir === 'string' && repos.some((r) => r.id === dir);

  handle('git:list', () => snapshot());
  // Pass true or false: handle() appends the event, so a bare call would see it as the argument.
  handle('git:refresh', (force) => { refresh(force === true); return snapshot(); });
  handle('git:open', (dir) => { if (known(dir)) open(dir); });
  handle('git:menu', (dir, labels, e) => { if (known(dir)) menu(dir, labels, e); });

  const first = setTimeout(() => refresh(), FIRST);
  const timer = setInterval(() => refresh(), EVERY);
  return {
    refresh,
    stop() { clearTimeout(first); clearInterval(timer); },
  };
}

module.exports = { setup, scan, roots, status, desktopApp };
