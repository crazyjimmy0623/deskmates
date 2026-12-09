// Updates (Windows, the installed app only): electron-updater reads latest.yml from the newest GitHub
// Release (package.json build.publish). Checked a minute after start, then every 6 hours. A newer
// version downloads quietly in the background and goes in when Deskmates quits; the tray menu also
// offers to restart into it now, and its icon says so once with a balloon.
//
// Each Windows release must carry Deskmates-Setup-<ver>.exe, its .blockmap and latest.yml (all three
// in dist/ after `npm run dist`). A release without latest.yml (a Mac-only one) is just a failed
// check: logged, nothing shown.
//
// setupUpdater({ note, onReady(version) }) -> { ready() -> version | null, install() }
const { app } = require('electron');

function setupUpdater({ note = () => {}, onReady = () => {} } = {}) {
  let ready = null;
  const none = { ready: () => null, install: () => {} };
  if (process.platform !== 'win32' || !app.isPackaged) return none;
  let autoUpdater;
  try { ({ autoUpdater } = require('electron-updater')); } catch (e) { note(`updater: ${e.message}`); return none; }

  autoUpdater.logger = { info: () => {}, debug: () => {}, warn: (m) => note(`updater: ${m}`), error: (m) => note(`updater: ${m}`) };
  autoUpdater.autoDownload = true;
  autoUpdater.disableWebInstaller = true; // the full installer, never a web one
  autoUpdater.autoInstallOnAppQuit = true; // quitting installs it, quietly, without opening again
  autoUpdater.on('update-downloaded', (info) => {
    if (ready === info.version) return;
    ready = info.version;
    note(`updater: ${ready} downloaded`);
    onReady(ready);
  });
  autoUpdater.on('update-available', (info) => note(`updater: ${info.version} found, downloading`));
  autoUpdater.on('error', (e) => note(`updater: ${e?.message || e}`));

  const check = () => { autoUpdater.checkForUpdates().catch(() => { /* logged by 'error' */ }); };
  setTimeout(check, 60 * 1000).unref?.();
  setInterval(check, 6 * 60 * 60 * 1000).unref?.();

  return {
    ready: () => ready,
    // Quiet install, then Deskmates opens again. before-quit still saves and syncs first.
    install: () => { if (ready) autoUpdater.quitAndInstall(true, true); },
  };
}

module.exports = { setupUpdater };
