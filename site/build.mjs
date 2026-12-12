// Builds the Deskmates site into site/dist:
//   node site/build.mjs            the pages, styles, scripts, the fonts, and the game's drawing code
//   node site/build.mjs --media    also remakes site/media from docs/images (needs ffmpeg)
// dist/index.html is English, dist/zh/index.html is Traditional Chinese.
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';
import { STRINGS, LINKS } from './src/strings.mjs';
import { MARKS, ICONS } from './src/marks.mjs';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.join(here, '..');
const src = path.join(here, 'src');
const media = path.join(here, 'media');
const dist = path.join(here, 'dist');
const ORIGIN = process.env.DESKMATES_SITE_ORIGIN || 'https://sunscargames.com/deskmates';
// game-art.js is Mia and Bunbun as Monster Meal Time draws them (not under the MIT licence), for the studio's card.
const GAME = ['catalog.js', 'game-art.js', 'sprites.js', 'iso.js'];

// ---- Recordings: the README's GIFs as small looping videos -------------------------------
const CLIPS = { wallpaper: 'wallpaper.gif', wardrobe: 'wardrobe.gif', swing: 'swing.gif', room: 'room.gif', draw: 'draw-to-island.gif', cheer: 'cheer.gif', studio: 'studio.gif', done: 'done.gif', open: 'open.gif',
  orb: 'orb.gif', theme: 'theme.gif', switch: 'switch.gif' };
const STILL_AT = { done: 3, room: 8, wardrobe: 3.6, swing: 1.8, open: 2, draw: 2, orb: 6, theme: 3, switch: 3 };
const STILLS = { achievements: 'achievements.png', pomodoro: 'pomodoro.png' }; // pictures, not recordings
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
  for (const [name, png] of Object.entries(STILLS)) {
    execFileSync('ffmpeg', ['-v', 'error', '-y', '-i', path.join(root, 'docs/images', png), '-vf', 'scale=1200:-2', '-q:v', '3', path.join(media, `${name}.jpg`)]);
    console.log('media', name);
  }
  fs.copyFileSync(path.join(root, 'build/icon.png'), path.join(media, 'icon.png'));
  fs.copyFileSync(path.join(root, 'docs/images/social-preview.png'), path.join(media, 'social.png'));
}

// ---- Files --------------------------------------------------------------------------------
fs.rmSync(dist, { recursive: true, force: true });
fs.mkdirSync(path.join(dist, 'zh'), { recursive: true });
fs.mkdirSync(path.join(dist, 'fonts'), { recursive: true });
// Keep source MP4s intact locally. Pages serves the same bytes via bounded parts.
const forPages = !process.argv.includes('--static');
fs.cpSync(media, path.join(dist, 'media'), { recursive: true, filter: f => !forPages || !f.endsWith('.mp4') });
const itch = path.join(dist, 'media', 'itch');
fs.mkdirSync(itch, { recursive: true });
for (const gif of ['orb', 'room', 'draw-to-island', 'done']) {
  fs.copyFileSync(path.join(root, 'docs/images', gif + '.gif'), path.join(itch, gif + '.gif'));
}
if (forPages) {
  const videos = {};
  const step = 4 * 1024 * 1024;
  for (const name of fs.readdirSync(media).filter(f => f.endsWith('.mp4'))) {
    const buf = fs.readFileSync(path.join(media, name));
    const hash = createHash('sha256').update(buf).digest('hex');
    const parts = [];
    for (let i = 0; i < buf.length; i += step) {
      const file = '/media/' + hash.slice(0, 16) + '-' + parts.length + '.bin';
      fs.writeFileSync(path.join(dist, file), buf.subarray(i, i + step));
      parts.push(file);
    }
    videos['/media/' + name] = { parts, size: buf.length, tag: '"' + hash + '"', step };
  }
  fs.writeFileSync(path.join(dist, '_worker.js'), 'const videos=' + JSON.stringify(videos) + ';\n' +
    fs.readFileSync(path.join(src, 'video-worker.js'), 'utf8'));
  fs.writeFileSync(path.join(dist, '_routes.json'), JSON.stringify({ version: 1, include: Object.keys(videos), exclude: [] }));
}
for (const f of ['style.css', 'app.js']) fs.copyFileSync(path.join(src, f), path.join(dist, f));
const app = path.join(dist, 'app');
fs.mkdirSync(path.join(app, 'shared'), { recursive: true });
for (const f of GAME) fs.copyFileSync(path.join(root, 'src/shared', f), path.join(app, 'shared', f));

const hash = createHash('sha1');
for (const f of ['style.css', 'app.js', ...GAME.map((g) => `app/shared/${g}`)]) hash.update(fs.readFileSync(path.join(dist, f)));
for (const f of fs.readdirSync(media).filter((name) => /\.(?:jpg|mp4|png)$/.test(name)).sort()) {
  hash.update(f).update(fs.readFileSync(path.join(media, f)));
}
const v = hash.digest('hex').slice(0, 8);

// ---- Pictures beside the words (src/marks.mjs) ----------------------------------------------
// The app's icons.js is a page script: run it against a page that has nothing in it, and keep what it makes.
const appIcons = {};
vm.runInNewContext(fs.readFileSync(path.join(root, 'src/renderer/icons.js'), 'utf8'),
  { window: appIcons, document: { readyState: 'complete', querySelectorAll: () => [] } });
const mark = (name) => {
  if (!MARKS[name]) throw new Error(`no mark called ${name}`);
  return `<svg class="mark" viewBox="0 0 24 24" aria-hidden="true"><path d="${MARKS[name]}"/></svg>`;
};
const icon = (name) => {
  const mine = ICONS[name];
  if (mine) {
    const d = mine.flatMap((row, y) => [...row].map((c, x) => (c === '#' ? `M${x} ${y}h1v1h-1z` : ''))).join('');
    const w = Math.max(...mine.map((r) => r.length));
    return `<svg class="px-icon" width="${w * 2}" height="${mine.length * 2}" viewBox="0 0 ${w} ${mine.length}" shape-rendering="crispEdges" aria-hidden="true"><path fill="currentColor" d="${d}"/></svg>`;
  }
  const theirs = appIcons.Icons.svg(name, 2);
  if (!theirs) throw new Error(`no icon called ${name}, here or in src/renderer/icons.js`);
  return theirs;
};

// ---- Pages --------------------------------------------------------------------------------
const template = fs.readFileSync(path.join(src, 'index.html'), 'utf8');
const esc = (s) => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/"/g, '&quot;');
const hasTrailer = fs.existsSync(path.join(media, 'trailer.mp4'));
const hasTrailerStill = fs.existsSync(path.join(media, 'trailer.jpg'));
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
  // The trailer's place. Put trailer.mp4 (and trailer.jpg, its still) in site/media and it plays here.
  const trailerSlot = hasTrailer
    ? `<figure class="trailer"><video src="${page.base}media/trailer.mp4?v=${v}"${hasTrailerStill ? ` poster="${page.base}media/trailer.jpg?v=${v}"` : ''} controls playsinline preload="metadata" data-own aria-label="${esc(S.trailerLabel)}"></video></figure>`
    : `<figure class="trailer soon"><figcaption>${esc(S.trailerSoon)}</figcaption></figure>`;
  const clientJson = JSON.stringify({ repo: LINKS.repo.replace('https://github.com/', ''), say }).replace(/</g, '\\u003c');
  const html = template.replace(/\{\{(\w+)\}\}/g, (m, k) => {
    if (k === 'clientJson') return clientJson;
    if (k === 'trailerSlot') return trailerSlot;
    if (k.startsWith('mark_')) return mark(k.slice(5));
    if (k.startsWith('icon_')) return icon(k.slice(5));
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
const glyphs = subset(text + '0123456789:.,AMPamp 上午下午晚早凌晨中', path.join(dist, 'fonts'));
fs.copyFileSync(path.join(root, 'src/renderer/fonts/OFL.txt'), path.join(dist, 'fonts', 'OFL.txt'));

// The studio block is lettered in 內海字體 (NaikaiFont, SIL OFL), the font of the studio's game and
// site. The full font is 38 MB and lives in the game's repo, so the cut for these words is kept in
// site/fonts/ and cut again whenever that repo sits next to this one.
const naikaiCut = path.join(here, 'fonts/Naikai.woff2');
const naikaiFull = path.join(root, '../MonsterMealTime/MonsterMealTime/Assets/Font/NaikaiFont-Bold.ttf');
if (fs.existsSync(naikaiFull)) {
  const words = [...text.matchAll(/<section class="camp"[\s\S]*?<\/section>/g)]
    .map((m) => m[0].replace(/<[^>]+>/g, ' ').replace(/&[a-z]+;|&#\d+;/g, (e) => ({ '&amp;': '&', '&lt;': '<', '&gt;': '>', '&quot;': '"', '&#39;': "'" })[e] || ' '))
    .join('') + 'Sunscar Games 隙陽遊戲';
  const inputCut = path.join(dist, 'fonts', 'studio-tmp.woff2');
  const listFile = path.join(dist, 'fonts', 'naikai.txt');
  fs.writeFileSync(listFile, [...new Set(words)].filter((c) => c > ' ').sort().join(''));
  try {
    execFileSync('uv', ['run', '--quiet', '--with', 'fonttools', '--with', 'brotli', 'pyftsubset', naikaiFull, `--text-file=${listFile}`,
      '--flavor=woff2', `--output-file=${inputCut}`, '--layout-features=*'], { stdio: ['ignore', 'ignore', 'pipe'] });
    execFileSync('uv', ['run', '--quiet', '--with', 'fonttools', '--with', 'brotli', 'python',
      path.join(here, 'name-subset.py'), inputCut, naikaiCut], { stdio: ['ignore', 'ignore', 'pipe'] });
  } catch (e) {
    console.warn(`fonts: could not cut NaikaiFont (${String(e.stderr || e.message).trim().split('\n').pop()}); keeping the last cut`);
  }
  fs.rmSync(inputCut, { force: true });
  fs.rmSync(listFile);
} else if (fs.existsSync(naikaiCut)) {
  console.warn('fonts: the game repo is not beside this one, so the studio font was not cut again; new words in that block may fall back');
}
if (fs.existsSync(naikaiCut)) {
  fs.copyFileSync(naikaiCut, path.join(dist, 'fonts', 'Naikai.woff2'));
  fs.copyFileSync(path.join(here, 'fonts/Naikai-OFL.txt'), path.join(dist, 'fonts', 'Naikai-OFL.txt'));
}

const size = (dir) => fs.readdirSync(dir, { withFileTypes: true }).reduce((n, e) => n + (e.isDirectory() ? size(path.join(dir, e.name)) : fs.statSync(path.join(dir, e.name)).size), 0);
console.log(`built ${dist} (${(size(dist) / 1048576).toFixed(1)} MB, v=${v}, ${glyphs} glyphs)`);
