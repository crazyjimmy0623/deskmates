// Records roomdemo.html (one room, its house, time and weather changed as it runs) as PNG frames:
//   electron scripts/preview/roomdemo.js <out-dir> [--scale=2] [--fps=15] [--lang=en]
// then, for the README: ffmpeg -framerate 15 -i <out-dir>/%04d.png -vf "scale=960:-1:flags=area,split[a][b];[a]palettegen[p];[b][p]paletteuse" room.gif
const { app, BrowserWindow } = require('electron');
const fs = require('fs');
const path = require('path');

const args = process.argv.slice(2);
const opt = (k, d) => (args.find((a) => a.startsWith(`--${k}=`)) || '').split('=')[1] || d;
const out = args.find((a) => !a.startsWith('-') && !a.endsWith('roomdemo.js') && a !== '.') || 'roomdemo';
const S = Number(opt('scale', 2)), FPS = Number(opt('fps', 15));

process.on('unhandledRejection', (e) => { console.error(e); app.exit(1); });
app.whenReady().then(async () => {
  const win = new BrowserWindow({ show: false, width: 720 * S, height: 405 * S, webPreferences: { offscreen: true } });
  win.webContents.on('console-message', (e) => { if (e.level === 'error') console.log(`[page] ${e.message}`); });
  fs.mkdirSync(out, { recursive: true });
  await win.loadFile(path.join(__dirname, 'roomdemo.html'), { query: { s: String(S), lang: opt('lang', '') } });
  await new Promise((r) => setTimeout(r, 400)); // fonts
  const total = await win.webContents.executeJavaScript('TOTAL');
  for (let i = 0; i * 1000 / FPS < total; i++) {
    const url = await win.webContents.executeJavaScript(`frame(${Math.round((i * 1000) / FPS)})`);
    fs.writeFileSync(path.join(out, `${String(i).padStart(4, '0')}.png`), Buffer.from(url.split(',')[1], 'base64'));
  }
  console.log('saved', out, Math.ceil(total * FPS / 1000), 'frames');
  app.quit();
});
