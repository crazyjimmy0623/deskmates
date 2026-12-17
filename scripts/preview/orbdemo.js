// Records orbdemo.html (Windows: the island pulled down into a drop, set down, opened, tossed back)
// as PNG frames:
//   electron scripts/preview/orbdemo.js <out-dir> --wall=<picture> [--lang=en] [--scale=1] [--fps=15]
// then: ffmpeg -framerate 15 -i <out-dir>/%04d.png ... (palettegen/paletteuse for a GIF).
const { app, BrowserWindow } = require('electron');
const fs = require('fs');
const path = require('path');

const args = process.argv.slice(2);
const opt = (k, d) => (args.find((a) => a.startsWith(`--${k}=`)) || '').split('=').slice(1).join('=') || d;
const out = args.find((a) => !a.startsWith('-') && !a.endsWith('orbdemo.js') && a !== '.') || 'orbdemo';
const FPS = Number(opt('fps', 15)), S = Number(opt('scale', 1));
const wall = opt('wall', '');

process.on('unhandledRejection', (e) => { console.error(e); app.exit(1); });
app.whenReady().then(async () => {
  const win = new BrowserWindow({ show: false, width: 720, height: 405, webPreferences: { offscreen: true } });
  win.webContents.on('console-message', (e) => { if (e.level === 'error') console.log(`[page] ${e.message}`); });
  fs.mkdirSync(out, { recursive: true });
  await win.loadFile(path.join(__dirname, 'orbdemo.html'), { query: { s: String(S), lang: opt('lang', 'zh') } });
  // The wallpaper as a data URL: a canvas that drew a file from elsewhere could not be read back.
  if (wall) {
    const type = /\.png$/i.test(wall) ? 'image/png' : /\.webp$/i.test(wall) ? 'image/webp' : 'image/jpeg';
    const url = `data:${type};base64,${fs.readFileSync(wall).toString('base64')}`;
    await win.webContents.executeJavaScript(`setWall(${JSON.stringify(url)})`);
  }
  for (let i = 0; i < 100 && !(await win.webContents.executeJavaScript('isReady()')); i++) await new Promise((r) => setTimeout(r, 100));
  const total = await win.webContents.executeJavaScript('TOTAL');
  for (let i = 0; i * 1000 / FPS < total; i++) {
    const url = await win.webContents.executeJavaScript(`frame(${Math.round((i * 1000) / FPS)})`);
    fs.writeFileSync(path.join(out, `${String(i).padStart(4, '0')}.png`), Buffer.from(url.split(',')[1], 'base64'));
  }
  console.log('saved', out);
  app.quit();
});
