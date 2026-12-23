// 恢復初始設定 (the island's Settings › Data): start over, keeping what was chosen. The same three choices as the
// Mac's (mac/Sources/Deskmates/Core/Maintenance.swift), and as there nothing is destroyed: what isn't kept goes
// to the Recycle Bin. The save and the settings are one file here, so what goes there is a copy of it as it
// was, and the kept part is written anew. The login entry and the save in the cloud stay as they are.
const fs = require('fs');
const path = require('path');

// Of the save's settings, this computer's own (config.json on the Mac); the others are the game's and go with it.
const OWN = new Set(['language', 'island', 'devTools']);

// The save to start again with, or null with nothing kept of it: a first run then.
function keptSave({ settings, progress, room }, keep) {
  if (!keep.save && !keep.settings) return null;
  const { sync: _, ...rest } = settings; // the link to other computers never stays
  const s = Object.fromEntries(Object.entries(rest).filter(([k]) => k === 'layoutVersion' || (OWN.has(k) ? keep.settings : keep.save)));
  if (!keep.settings) s.island = { shortcuts: [] }; // as a first run has it (store.js)
  return keep.save ? { settings: s, progress, room } : { settings: s };
}

// Everything beside the save that isn't kept, as far as it is there.
function filesToGo(dir, keep) {
  const names = [];
  if (!keep.settings) names.push('tray.json');
  if (!keep.settings || !keep.save) names.push('room-window.json'); // where the room's window was (windows.js)
  if (!keep.save) {
    names.push('custom'); // characters put there by hand (assets.js)
    // Copies of the save set aside earlier (store.js, sync.js).
    names.push(...fs.readdirSync(dir).filter((n) => /^deskmates\.(json\.(before-v|unreadable-)|(before-sync|other-computer)-)/.test(n)));
  }
  if (!keep.wallpaper) names.push('wallpaper.json', 'wallpapers', 'wallpaper-thumbs', 'system-wallpaper', 'models');
  return names.map((n) => path.join(dir, n)).filter((p) => fs.existsSync(p));
}

// Returns { error } with the save still as it was, or { left }: the files that wouldn't go. After that nothing
// more is saved, and Deskmates has to be opened again.
//   trash(path)          to the Recycle Bin
//   disconnect()         our hooks out of the AI tools; what went wrong, or null
//   wallpapersOff()      ours off, the user's own back, the files let go
async function startOver({ store, sync, keep, trash, disconnect, wallpapersOff }) {
  const dir = path.dirname(store.file);
  store.flush();
  if (fs.existsSync(store.file)) {
    const copy = path.join(dir, `deskmates.before-reset-${Date.now()}.json`);
    try {
      fs.copyFileSync(store.file, copy);
      await trash(copy);
    } catch (err) {
      fs.rmSync(copy, { force: true });
      return { error: 'copy', detail: err.message };
    }
  }
  const error = disconnect();
  if (error) return { error: 'hooks', detail: error };
  sync.leave();
  try { store.startOver(keptSave(store.data, keep)); } catch (err) { return { error: 'write', detail: err.message }; }
  if (!keep.wallpaper) await wallpapersOff();
  const left = [];
  for (const p of filesToGo(dir, keep)) await trash(p).catch(() => left.push(p));
  return { left };
}

module.exports = { startOver, keptSave };
