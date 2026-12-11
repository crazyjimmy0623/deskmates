// Builds the Deskmates site into site/dist:
//   node site/build.mjs            the pages, styles, scripts, the fonts, and the app's own code for the web demo
//   node site/build.mjs --media    also remakes site/media from docs/images (needs ffmpeg)
// dist/index.html is English, dist/zh/index.html is Traditional Chinese.
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { STRINGS, LINKS } from './src/strings.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.join(here, '..');
const src = path.join(here, 'src');
const media = path.join(here, 'media');
const dist = path.join(here, 'dist');
const ORIGIN = 'https://deskmates.sunscargames.com';
const GAME = ['catalog.js', 'sprites.js', 'iso.js']; // not game-art.js: that is Monster Meal Time's art
// The web demo: the app's room page with what it loads (src/renderer), and the main-process modules
// behind it (src/main), which demo/main.js runs in the page.
const APP = ['theme.css', 'overlay.css', 'island.css', 'island-mode.js', 'sideways.js', 'common.js', 'icons.js', 'drawer.js', 'guild/pixels.js',
  'room/index.html', 'room/room.css', 'room/window.css', 'room/room.js', 'room/editor.js', 'room/window.js'];
const MAIN = ['store', 'progress', 'actors', 'app-map', 'summarize', 'fx', 'focus', 'demo'];
const MAIN_GIVEN = ['events', 'path', 'fs', 'electron', '../shared/catalog', '../shared/iso']; // what demo/main.js stands in for

// ---- Recordings: the README's GIFs as small looping videos -------------------------------
const CLIPS = { room: 'room.gif', draw: 'draw-to-island.gif', cheer: 'cheer.gif', studio: 'studio.gif', done: 'done.gif', open: 'open.gif' };
const STILL_AT = { done: 3, room: 20, open: 2, draw: 2 };
if (process.argv.includes('--media')) {
  fs.mkdirSync(media, { recursive: true });
  for (const [name, gif] of Object.entries(CLIPS)) {
    const from = path.join(root, 'docs/images', gif);
    const even = 'scale=trunc(iw/2)*2:trunc(ih/2)*2:flags=neighbor';
    execFileSync('ffmpeg', ['-v', 'error', '-y', '-i', from, '-vf', even, '-c:v', 'libx264', '-crf', '21', '-preset', 'veryslow',
      '-pix_fmt', 'yuv420p', '-movflags', '+faststart', '-an', path.join(media, `${name}.mp4`)]);
    // The still shown before it plays: a moment with something in it.
    execFileSync('ffmpeg', ['-v', 'error', '-y', '-ss', String(STILL_AT[name] || 0), '-i', from, '-vf', even, '-frames:v', '1', '-q:v', '3', path.join(media, `${name}.jpg`)]);
    console.log('media', name);
  }
  fs.copyFileSync(path.join(root, 'build/icon.png'), path.join(media, 'icon.png'));
  fs.copyFileSync(path.join(root, 'docs/images/social-preview.png'), path.join(media, 'social.png'));
}

// ---- Files --------------------------------------------------------------------------------
fs.rmSync(dist, { recursive: true, force: true });
fs.mkdirSync(path.join(dist, 'zh'), { recursive: true });
fs.mkdirSync(path.join(dist, 'fonts'), { recursive: true });
fs.cpSync(media, path.join(dist, 'media'), { recursive: true });
for (const f of ['style.css', 'app.js']) fs.copyFileSync(path.join(src, f), path.join(dist, f));
const app = path.join(dist, 'app');
fs.mkdirSync(path.join(app, 'shared'), { recursive: true });
for (const f of GAME) fs.copyFileSync(path.join(root, 'src/shared', f), path.join(app, 'shared', f));

// ---- The web demo ---------------------------------------------------------------------------
let appText = ''; // every word the app's pages can show, for their fonts
for (const f of APP) {
  const to = path.join(app, 'renderer', f);
  fs.mkdirSync(path.dirname(to), { recursive: true });
  fs.copyFileSync(path.join(root, 'src/renderer', f), to);
  if (/\.(js|html)$/.test(f)) appText += fs.readFileSync(to, 'utf8');
}
appText += fs.readFileSync(path.join(root, 'src/shared/catalog.js'), 'utf8') + fs.readFileSync(path.join(src, 'demo/hub.js'), 'utf8');
// The room page, as the demo loads it: demo/bridge.js in place of the preload, the hub behind it,
// and none of Monster Meal Time's art. Each change must find its place, or the app has moved on.
{
  const file = path.join(app, 'renderer/room/index.html');
  let page = fs.readFileSync(file, 'utf8');
  const change = (from, to) => {
    if (!from.test(page)) throw new Error(`demo: the room page has no ${from} any more`);
    page = page.replace(from, to);
  };
  change(/\s*<meta http-equiv="Content-Security-Policy"[^>]*>/, '');
  change(/\s*<script src="\.\.\/\.\.\/shared\/game-art\.js"><\/script>/, '');
  change(/(\s*)<script src="\.\.\/island-mode\.js"><\/script>/, '$1<script src="../../../demo/bridge.js"></script>$&');
  change(/(\s*)<script src="\.\.\/\.\.\/shared\/iso\.js"><\/script>/, '$&$1<script src="../../../demo/main.js"></script>$1<script src="../../../demo/hub.js"></script>');
  change(/(\s*)<\/head>/, '$1  <link rel="stylesheet" href="../../../demo/room.css">$&');
  fs.writeFileSync(file, page);
}
// The main-process modules, each as a function demo/main.js can call.
{
  const wrapped = MAIN.map((name) => {
    const code = fs.readFileSync(path.join(root, 'src/main', `${name}.js`), 'utf8');
    for (const [, want] of code.matchAll(/require\('([^']+)'\)/g)) {
      if (!MAIN_GIVEN.includes(want) && !MAIN.includes(want.replace(/^\.\//, ''))) throw new Error(`demo: src/main/${name}.js now needs ${want}, which the web demo has no stand-in for`);
    }
    return `  defs[${JSON.stringify(name)}] = function (require, module, exports, process, setImmediate) {\n${code}\n  };`;
  }).join('\n');
  fs.mkdirSync(path.join(dist, 'demo'), { recursive: true });
  const runtime = fs.readFileSync(path.join(src, 'demo/main.js'), 'utf8');
  if (!runtime.includes('/*MODULES*/')) throw new Error('demo: demo/main.js has lost its MODULES mark');
  fs.writeFileSync(path.join(dist, 'demo/main.js'), runtime.replace('/*MODULES*/', () => wrapped));
  for (const f of ['hub.js', 'bridge.js', 'room.css']) fs.copyFileSync(path.join(src, 'demo', f), path.join(dist, 'demo', f));
}

const hash = createHash('sha1');
for (const f of ['style.css', 'app.js', 'demo/main.js', 'demo/hub.js', ...GAME.map((g) => `app/shared/${g}`)]) hash.update(fs.readFileSync(path.join(dist, f)));
const v = hash.digest('hex').slice(0, 8);

// ---- Pages --------------------------------------------------------------------------------
const template = fs.readFileSync(path.join(src, 'index.html'), 'utf8');
const esc = (s) => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/"/g, '&quot;');
const pages = { en: { file: 'index.html', url: `${ORIGIN}/`, base: '' }, zh: { file: 'zh/index.html', url: `${ORIGIN}/zh/`, base: '../' } };
let text = '';
for (const [lang, page] of Object.entries(pages)) {
  const S = STRINGS[lang];
  const other = lang === 'en' ? 'zh' : 'en';
  const say = Object.fromEntries(Object.keys(S).filter((k) => k.startsWith('say_')).map((k) => [k.slice(4), S[k]]));
  const values = {
    ...S, ...LINKS, v, base: page.base, origin: ORIGIN, canonical: page.url, urlEn: pages.en.url, urlZh: pages.zh.url,
    otherUrl: lang === 'en' ? 'zh/' : '../', otherLangCode: STRINGS[other].lang,
    macGuide: lang === 'zh' ? LINKS.macGuideZh : LINKS.macGuide,
    privacy: lang === 'zh' ? LINKS.privacyZh : LINKS.privacy,
  };
  const clientJson = JSON.stringify({ repo: LINKS.repo.replace('https://github.com/', ''), say }).replace(/</g, '\\u003c');
  const html = template.replace(/\{\{(\w+)\}\}/g, (m, k) => {
    if (k === 'clientJson') return clientJson;
    if (!(k in values)) throw new Error(`${lang}: no string for {{${k}}}`);
    return esc(values[k]);
  });
  fs.writeFileSync(path.join(dist, page.file), html);
  text += html;
}
fs.writeFileSync(path.join(dist, 'robots.txt'), `User-agent: *\nAllow: /\nSitemap: ${ORIGIN}/sitemap.xml\n`);
fs.writeFileSync(path.join(dist, 'sitemap.xml'), `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${Object.values(pages).map((p) => `  <url><loc>${p.url}</loc></url>`).join('\n')}\n</urlset>\n`);

// ---- Fonts: only the characters the pages use ---------------------------------------------
// The clock and the time slider print digits and am/pm words the pages do not contain.
const subset = (words, dir) => {
  const chars = [...new Set(words)].filter((c) => c > ' ').sort().join('');
  fs.mkdirSync(dir, { recursive: true });
  const listFile = path.join(dir, 'chars.txt');
  fs.writeFileSync(listFile, chars);
  for (const w of ['R', 'M', 'B']) {
    const from = path.join(root, 'src/renderer/fonts', `GenSenRounded-${w}.woff2`);
    const to = path.join(dir, `GenSenRounded-${w}.woff2`);
    try {
      execFileSync('uv', ['run', '--quiet', '--with', 'fonttools', '--with', 'brotli', 'pyftsubset', from, `--text-file=${listFile}`,
        '--flavor=woff2', `--output-file=${to}`, '--layout-features=*'], { stdio: ['ignore', 'ignore', 'pipe'] });
    } catch (e) {
      console.warn(`fonts: could not subset (${String(e.stderr || e.message).trim().split('\n').pop()}); copying the whole file`);
      fs.copyFileSync(from, to);
    }
  }
  fs.rmSync(listFile);
  return chars.length;
};
const latin = Array.from({ length: 95 }, (_, i) => String.fromCharCode(32 + i)).join('');
const glyphs = subset(text + '0123456789:.,AMPamp 上午下午晚早凌晨中', path.join(dist, 'fonts'));
// The app's pages bring their own words (and the names of everything in the catalog).
const appGlyphs = subset(appText + latin, path.join(app, 'renderer/fonts'));
fs.copyFileSync(path.join(root, 'src/renderer/fonts/OFL.txt'), path.join(dist, 'fonts', 'OFL.txt'));

const size = (dir) => fs.readdirSync(dir, { withFileTypes: true }).reduce((n, e) => n + (e.isDirectory() ? size(path.join(dir, e.name)) : fs.statSync(path.join(dir, e.name)).size), 0);
console.log(`built ${dist} (${(size(dist) / 1048576).toFixed(1)} MB, v=${v}, ${glyphs} + ${appGlyphs} glyphs)`);
