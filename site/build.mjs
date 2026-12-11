// Builds the Deskmates site into site/dist:
//   node site/build.mjs            the pages, styles, scripts, the game's drawing code and the fonts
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

// ---- Recordings: the README's GIFs as small looping videos -------------------------------
const CLIPS = { room: 'room.gif', draw: 'draw-to-island.gif', cheer: 'cheer.gif', studio: 'studio.gif', done: 'done.gif', open: 'open.gif' };
if (process.argv.includes('--media')) {
  fs.mkdirSync(media, { recursive: true });
  for (const [name, gif] of Object.entries(CLIPS)) {
    const from = path.join(root, 'docs/images', gif);
    const even = 'scale=trunc(iw/2)*2:trunc(ih/2)*2:flags=neighbor';
    execFileSync('ffmpeg', ['-v', 'error', '-y', '-i', from, '-vf', even, '-c:v', 'libx264', '-crf', '21', '-preset', 'veryslow',
      '-pix_fmt', 'yuv420p', '-movflags', '+faststart', '-an', path.join(media, `${name}.mp4`)]);
    execFileSync('ffmpeg', ['-v', 'error', '-y', '-i', from, '-vf', even, '-frames:v', '1', '-q:v', '3', path.join(media, `${name}.jpg`)]);
    console.log('media', name);
  }
  fs.copyFileSync(path.join(root, 'build/icon.png'), path.join(media, 'icon.png'));
  fs.copyFileSync(path.join(root, 'docs/images/social-preview.png'), path.join(media, 'social.png'));
}

// ---- Files --------------------------------------------------------------------------------
fs.rmSync(dist, { recursive: true, force: true });
fs.mkdirSync(path.join(dist, 'zh'), { recursive: true });
fs.mkdirSync(path.join(dist, 'game'), { recursive: true });
fs.mkdirSync(path.join(dist, 'fonts'), { recursive: true });
fs.cpSync(media, path.join(dist, 'media'), { recursive: true });
for (const f of ['style.css', 'app.js']) fs.copyFileSync(path.join(src, f), path.join(dist, f));
for (const f of GAME) fs.copyFileSync(path.join(root, 'src/shared', f), path.join(dist, 'game', f));

const hash = createHash('sha1');
for (const f of ['style.css', 'app.js', ...GAME.map((g) => `game/${g}`)]) hash.update(fs.readFileSync(path.join(dist, f)));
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
const chars = [...new Set(text + '0123456789:.,AMPamp 上午下午晚早凌晨中')].filter((c) => c > ' ').sort().join('');
const listFile = path.join(dist, 'fonts', 'chars.txt');
fs.writeFileSync(listFile, chars);
for (const w of ['R', 'B']) {
  const from = path.join(root, 'src/renderer/fonts', `GenSenRounded-${w}.woff2`);
  const to = path.join(dist, 'fonts', `GenSenRounded-${w}.woff2`);
  try {
    execFileSync('uv', ['run', '--quiet', '--with', 'fonttools', '--with', 'brotli', 'pyftsubset', from, `--text-file=${listFile}`,
      '--flavor=woff2', `--output-file=${to}`, '--layout-features=*'], { stdio: ['ignore', 'ignore', 'pipe'] });
  } catch (e) {
    console.warn(`fonts: could not subset (${String(e.stderr || e.message).trim().split('\n').pop()}); copying the whole file`);
    fs.copyFileSync(from, to);
  }
}
fs.rmSync(listFile);
fs.copyFileSync(path.join(root, 'src/renderer/fonts/OFL.txt'), path.join(dist, 'fonts', 'OFL.txt'));

const size = (dir) => fs.readdirSync(dir, { withFileTypes: true }).reduce((n, e) => n + (e.isDirectory() ? size(path.join(dir, e.name)) : fs.statSync(path.join(dir, e.name)).size), 0);
console.log(`built ${dist} (${(size(dist) / 1048576).toFixed(1)} MB, v=${v}, ${chars.length} glyphs)`);
