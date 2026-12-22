'use strict';
const { BrowserWindow, dialog, ipcMain } = require('electron');
const fs = require('node:fs/promises');
const path = require('node:path');
const Sprites = require('../shared/sprites');

module.exports = ({ store, saveDrawing, equip, tuck, quitting }) => {
  let win, init, target;
  ipcMain.handle('creator:open', (_, request) => {
    if (win && !win.isDestroyed()) { win.show(); win.focus(); return; }
    target = request.target;
    if (typeof target !== 'string') return;
    const current = store.settings.characters.drawings?.find(d => 'draw:' + d.id === request.skin);
    init = { zh: request.zh, who: request.who, name: current?.name, art: current?.art };
    win = new BrowserWindow({
      width: 940, height: 636, useContentSize: true, minWidth: 760, minHeight: 550,
      backgroundColor: '#101422', autoHideMenuBar: true,
      webPreferences: { preload: path.join(__dirname, '../creator/preload.js'), sandbox: true, contextIsolation: true, nodeIntegration: false }
    });
    win.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
    win.webContents.on('will-navigate', e => e.preventDefault());
    // Closed: it shrinks back into the island (tuck.js), as the Mac's does; quitting, it just goes.
    tuck?.ready();
    const w = win;
    let tucking = false;
    w.on('close', (e) => {
      if (tucking || !tuck || quitting?.()) return;
      e.preventDefault();
      tucking = true;
      tuck.run(w);
    });
    win.on('closed', () => { if (win === w) win = init = target = null; });
    return win.loadFile(path.join(__dirname, '../creator/index.html'));
  });
  ipcMain.handle('creator:request', async (e, data) => {
    if (!win || e.sender !== win.webContents || e.senderFrame !== win.webContents.mainFrame) throw Error('creator');
    const { action, name, motion, png } = data;
    if (action === 'init') return init;
    if (action === 'save') {
      const front = Sprites.decodeMotion(motion).rest.frames[0].pic;
      const base = Sprites.encodeArt(front.map(c => c?.slice(0,7) || null));
      const result = saveDrawing({ name, art: { base, motion } });
      if (result?.id) equip({ target, skin: 'draw:' + result.id });
      return result;
    }
    let bytes, ext;
    if (action === 'template') {
      bytes = await fs.readFile(path.join(__dirname, '../creator/Deskmates.aseprite'));
      ext = 'aseprite';
    } else if (action !== 'export') throw Error('action');
    else if (png) {
      if (typeof png !== 'string' || png.length > 100000 || !png.startsWith('iVBORw0KGgo')) throw Error('png');
      bytes = Buffer.from(png,'base64'); ext = 'png';
    } else {
      Sprites.decodeMotion(motion);
      bytes = JSON.stringify({ version: 1, name, motion }); ext = 'deskmate';
    }
    const safe = String(name || 'Deskmates').replace(/[^\p{L}\p{N} _-]/gu,'_').slice(0,32);
    const { canceled, filePath } = await dialog.showSaveDialog(win, {
      defaultPath: safe + '.' + ext, filters: [{ name: ext, extensions: [ext] }]
    });
    if (canceled) return { canceled };
    if (path.extname(filePath).toLowerCase() !== '.' + ext) throw Error('extension');
    await fs.writeFile(filePath, bytes);
    return { ok: true };
  });
};
