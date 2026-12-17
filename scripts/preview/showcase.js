// Records each ready-made house in its own weather as PNG frames:
//   electron scripts/preview/showcase.js <out-dir>
// then strings them into GIFs with ffmpeg (see the end of the run's output).
const { app, BrowserWindow } = require('electron');
const fs = require('fs');
const path = require('path');

const SCENES = [
  { room: 'shop', hour: 15, weather: 'petals' },
  { room: 'cyber', hour: 21, weather: 'rain' },
  { room: 'lake', hour: 18, weather: 'leaves' },
  { room: 'beach', hour: 12, weather: null },
  { room: 'cabin', hour: 22, weather: 'snow' },
];
const FPS = 12, SECONDS = 4;
const out = process.argv.slice(2).find((a) => !a.startsWith('-') && !a.endsWith('showcase.js') && a !== '.') || 'showcase';

app.whenReady().then(async () => {
  const win = new BrowserWindow({ show: false, width: 800, height: 600, webPreferences: { offscreen: true } });
  win.webContents.on('console-message', (e) => { if (e.level === 'error') console.log(`[page] ${e.message}`); });
  for (const s of SCENES) {
    const dir = path.join(out, s.room);
    fs.mkdirSync(dir, { recursive: true });
    await win.loadFile(path.join(__dirname, 'showcase.html'), { query: { room: s.room, hour: String(s.hour), weather: s.weather || '', z: '2' } });
    for (let i = 0; i < FPS * SECONDS; i++) {
      const url = await win.webContents.executeJavaScript(`frame(${Math.round((i * 1000) / FPS)})`);
      fs.writeFileSync(path.join(dir, `${String(i).padStart(3, '0')}.png`), Buffer.from(url.split(',')[1], 'base64'));
    }
    console.log('saved', dir);
  }
  app.quit();
});
