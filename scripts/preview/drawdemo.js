// Records drawdemo.html (draw a character, then it walks beside the island) as PNG frames:
//   electron scripts/preview/drawdemo.js <out-dir>
const { app, BrowserWindow } = require('electron');
const fs = require('fs');
const path = require('path');

const FPS = 15;
const out = process.argv.slice(2).find((a) => !a.startsWith('-') && !a.endsWith('drawdemo.js') && a !== '.') || 'drawdemo';

app.whenReady().then(async () => {
  const win = new BrowserWindow({ show: false, width: 720, height: 405, webPreferences: { offscreen: true } });
  win.webContents.on('console-message', (e) => { if (e.level === 'error') console.log(`[page] ${e.message}`); });
  fs.mkdirSync(out, { recursive: true });
  await win.loadFile(path.join(__dirname, 'drawdemo.html'));
  await new Promise((r) => setTimeout(r, 300)); // fonts
  const total = await win.webContents.executeJavaScript('TOTAL');
  for (let i = 0; i * 1000 / FPS < total; i++) {
    const url = await win.webContents.executeJavaScript(`frame(${Math.round((i * 1000) / FPS)})`);
    fs.writeFileSync(path.join(out, `${String(i).padStart(3, '0')}.png`), Buffer.from(url.split(',')[1], 'base64'));
  }
  console.log('saved', out);
  app.quit();
});
