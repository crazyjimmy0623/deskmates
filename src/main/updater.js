// Updates (Windows, the installed app only): electron-updater reads latest.yml from the newest GitHub
// Release (package.json build.publish). Checked a minute after start, then every 6 hours. A newer
// version downloads quietly in the background and goes in when Deskmates quits; the island says so with
// a button to update and restart now (isle/update.js, what it says is teller() here), and so does the
// tray menu.
// Shutting Windows down is not quitting: nothing is installed then (and an installer cut off halfway
// would leave no app at all). So a version still waiting at the next start goes in first: installWaiting().
//
// Each Windows release must carry Deskmates-Setup-<ver>.exe, its .blockmap and latest.yml (all three
// in dist/ after `npm run dist`). A release without latest.yml (a Mac-only one) is just a failed
// check: logged, nothing shown.
//
// setupUpdater({ note, onReady(version), onChange(), open(url) })
//   -> { ready() -> version | null, install(), says() -> what the island says | null, act(what was pressed) }
// installWaiting({ note }) -> true when this start has to end: the installer runs, and opens Deskmates itself
const { app } = require('electron');
const { spawn } = require('child_process');
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');

const MINUTE = 60 * 1000;
const DAY = 24 * 60 * MINUTE;
// electron-updater's own folder (updaterCacheDirName in app-update.yml).
const cacheDir = () => path.join(process.env.LOCALAPPDATA || path.join(require('os').homedir(), 'AppData', 'Local'), 'deskmates-updater');
const readJson = (file) => { try { return JSON.parse(fs.readFileSync(file, 'utf8')); } catch { return null; } };
const alive = (pid) => { try { process.kill(pid, 0); return true; } catch (e) { return e.code === 'EPERM'; } };

function newer(a, b) {
  const [x, y] = [a, b].map((v) => v.split('.').map(Number));
  for (let i = 0; i < 3; i++) if (x[i] !== y[i]) return x[i] > y[i];
  return false;
}

function sha512(file) {
  return new Promise((resolve, reject) => {
    const hash = crypto.createHash('sha512');
    fs.createReadStream(file, { highWaterMark: 1024 * 1024 }).on('error', reject)
      .on('data', (d) => hash.update(d)).on('end', () => resolve(hash.digest('base64')));
  });
}

// Resolves to the installer's process id once it runs.
function runInstaller(file) {
  return new Promise((resolve, reject) => {
    // What electron-updater's quitAndInstall(true, true) passes: quiet, then open Deskmates again.
    const p = spawn(file, ['--updated', '/S', '--force-run'], { detached: true, stdio: 'ignore' });
    p.once('error', reject);
    p.once('spawn', () => { p.unref(); resolve(p.pid); });
  });
}

// Before anything else starts. Whatever is wrong here, Deskmates opens as it is.
async function installWaiting({ note = () => {}, dir = cacheDir(), version = app.getVersion(), packaged = app.isPackaged, argv = process.argv, run = runInstaller, now = Date.now } = {}) {
  // --updated: the installer opened us, so it has just had its turn.
  if (process.platform !== 'win32' || !packaged || argv.includes('--updated')) return false;
  try {
    // Written by electron-updater once a download is complete and checked against latest.yml.
    const info = readJson(path.join(dir, 'pending', 'update-info.json'));
    const next = /^Deskmates-Setup-(\d+\.\d+\.\d+)\.exe$/.exec(info?.fileName || '')?.[1];
    if (!next || !newer(next, version) || info.isAdminRightsRequired) return false;
    // One try a day for each version: an installer that keeps failing must not keep Deskmates from opening.
    const triedFile = path.join(dir, 'tried-at-start.json');
    const tried = readJson(triedFile);
    if (tried?.version === next && now() - tried.at < DAY) {
      // Opened again while that installer is still at work: stay out of its way, it opens us when it is done.
      return now() - tried.at < 5 * MINUTE && !!tried.pid && alive(tried.pid);
    }
    const file = path.join(dir, 'pending', info.fileName);
    if (await sha512(file) !== info.sha512) { note(`updater: ${next} waiting, but the file is damaged`); return false; }
    const at = now();
    fs.writeFileSync(triedFile, JSON.stringify({ version: next, at })); // first: no note of the try, no try
    const pid = await run(file);
    try { fs.writeFileSync(triedFile, JSON.stringify({ version: next, at, pid })); } catch { /* the try is noted already */ }
    note(`updater: ${next} was waiting, installing it`);
    return true;
  } catch (e) {
    note(`updater: installing at start: ${e?.message || e}`);
    return false;
  }
}

const PAGE = 'https://github.com/crazyjimmy0623/deskmates/releases';

// What the island says about updates (isle/update.js): { kind, version, fresh, hushed } or null.
//   offer: one is downloaded; busy: it goes in now; failed; done: the installer just opened us with it.
//   fresh: this version was never told of before (the island grows and says it once); hushed: "Later" was
//   pressed less than a day ago. Both are kept in a small file, for the next start.
function teller({ file, version, updated = false, now = Date.now, changed = () => {}, install = () => {}, open = () => {}, later = setTimeout } = {}) {
  let kind = updated ? 'done' : '';
  let next = null;
  let kept = (file && readJson(file)) || {};
  const keep = (more) => {
    kept = { ...kept, ...more };
    if (file) try { fs.writeFileSync(file, JSON.stringify(kept)); } catch { /* told again at the next start, then */ }
  };
  const left = () => (kept.later === next && now() >= kept.laterAt ? Math.max(0, kept.laterAt + DAY - now()) : 0);
  const comeBack = () => { if (left()) later(changed, left() + 1000)?.unref?.(); };
  const says = () => {
    if (kind === 'done') return { kind, version, fresh: false, hushed: false };
    if (!next) return null;
    return { kind: kind || 'offer', version: next, fresh: kept.told !== next, hushed: kind !== 'busy' && left() > 0 };
  };
  const failed = () => { if (kind === 'busy') { kind = 'failed'; changed(); } };
  return {
    says,
    failed,
    ready(v) { if (next !== v) { next = v; if (kind === 'failed') kind = ''; } comeBack(); changed(); },
    act(what) {
      if (what === 'go') {
        if (!next || kind === 'busy') return;
        kind = 'busy';
        changed();
        // A moment for the island to say so. Still here a minute later: it did not go in.
        later(install, 600);
        later(failed, MINUTE)?.unref?.();
      } else if (what === 'later') { if (next && kind !== 'busy') { keep({ later: next, laterAt: now() }); comeBack(); changed(); } }
      else if (what === 'told') { if (next && kept.told !== next) { keep({ told: next }); changed(); } }
      else if (what === 'shown') { if (kind === 'done') { kind = ''; changed(); } }
      else if (what === 'notes') open(`${PAGE}/tag/v${kind === 'done' ? version : next || version}`);
      else if (what === 'get') open(`${PAGE}/latest`);
    },
  };
}

function setupUpdater({ note = () => {}, onReady = () => {}, onChange = () => {}, open = () => {} } = {}) {
  let ready = null;
  const none = { ready: () => null, install: () => {}, says: () => null, act: () => {} };
  // From the source, to look at it: DESKMATES_UPDATE=ready|busy|failed|done. Nothing is installed.
  const pretend = !app.isPackaged && process.env.DESKMATES_UPDATE;
  if (pretend) {
    const make = (updated) => teller({ version: '0.1.18', updated, changed: onChange, open, install: () => setTimeout(() => { t = make(true); onChange(); }, 2000) });
    let t = make(pretend === 'done'); // (pressed: two seconds later it is "done", as after the restart)
    if (pretend !== 'done') t.ready('0.1.18');
    if (pretend === 'busy' || pretend === 'failed') t.act('go');
    if (pretend === 'failed') t.failed();
    return { ...none, says: () => t.says(), act: (what) => t.act(what) };
  }
  if (process.platform !== 'win32' || !app.isPackaged) return none;
  let autoUpdater;
  try { ({ autoUpdater } = require('electron-updater')); } catch (e) { note(`updater: ${e.message}`); return none; }

  autoUpdater.logger = { info: () => {}, debug: () => {}, warn: (m) => note(`updater: ${m}`), error: (m) => note(`updater: ${m}`) };
  autoUpdater.autoDownload = true;
  autoUpdater.disableWebInstaller = true; // the full installer, never a web one
  autoUpdater.autoInstallOnAppQuit = true; // quitting installs it, quietly, without opening again
  // Quiet install, then Deskmates opens again. before-quit still saves and syncs first.
  const install = () => { if (ready) autoUpdater.quitAndInstall(true, true); };
  const tell = teller({
    file: path.join(cacheDir(), 'island.json'), version: app.getVersion(), updated: process.argv.includes('--updated'), changed: onChange, install, open,
  });
  autoUpdater.on('update-downloaded', (info) => {
    if (ready === info.version) return;
    ready = info.version;
    note(`updater: ${ready} downloaded`);
    onReady(ready);
    tell.ready(ready);
  });
  autoUpdater.on('update-available', (info) => note(`updater: ${info.version} found, downloading`));
  autoUpdater.on('error', (e) => { note(`updater: ${e?.message || e}`); tell.failed(); });

  const check = () => { autoUpdater.checkForUpdates().catch(() => { /* logged by 'error' */ }); };
  setTimeout(check, 60 * 1000).unref?.();
  setInterval(check, 6 * 60 * 60 * 1000).unref?.();

  return { ready: () => ready, install, says: tell.says, act: tell.act };
}

module.exports = { setupUpdater, installWaiting, teller };
