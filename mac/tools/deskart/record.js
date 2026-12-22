// Records every fill Deskmates' sprites.js makes for a list of characters, so DeskArt (the Swift
// port) can be compared with it fill by fill:
//   node tools/deskart/record.js <deskmates repo> <out dir>
// writes cases.json (what to draw) and js.txt (what JavaScript drew). Then
//   swift run deskart-check <out dir>   writes swift.txt and reports the first differences.
const fs = require('fs');
const path = require('path');

const [, , repo = '..', out = '/tmp/deskart'] = process.argv;
const Sprites = require(path.resolve(repo, 'src/shared/sprites.js'));
fs.mkdirSync(out, { recursive: true });

// A canvas that only remembers fills, in device pixels.
function recorder() {
  const ops = [];
  let t = { a: 1, e: 0, f: 0 };
  const stack = [];
  return {
    ops, fillStyle: '#000', shadowColor: '', shadowBlur: 0,
    save() { stack.push({ ...t, blur: this.shadowBlur }); },
    restore() { const s = stack.pop(); t = { a: s.a, e: s.e, f: s.f }; this.shadowBlur = s.blur; },
    translate(x, y) { t.e += t.a * x; t.f += y; },
    setTransform(a, b, c, d, e, f) { t = { a, e, f }; },
    getTransform() { return { a: t.a, e: t.e, f: t.f }; },
    fillRect(x, y, w, h) {
      const X = t.a === 1 ? t.e + x : t.e - x - w;
      ops.push(`${X} ${t.f + y} ${w} ${h} ${this.fillStyle} ${this.shadowBlur}`);
    },
  };
}

// A little person to test drawn characters: head, body, two legs.
const AW = Sprites.ART.W, AH = Sprites.ART.H;
const figure = new Array(AW * AH).fill(null);
const rect = (x, y, w, h, c) => { for (let j = y; j < y + h; j++) for (let i = x; i < x + w; i++) figure[j * AW + i] = c; };
rect(10, 14, 12, 10, '#f6cfa6'); rect(13, 18, 2, 2, '#2b2233'); rect(18, 18, 2, 2, '#2b2233');
rect(9, 24, 14, 12, '#5aa7ff'); rect(10, 36, 4, 8, '#3b4256'); rect(18, 36, 4, 8, '#3b4256');
const drawnArt = Sprites.encodeArt(figure);
// Both legacy and wide RLE are used when the same drawing syncs across platforms.
const wide = figure.slice();
wide[0] = wide[wide.length - 1] = '#5aa7ff';
const wideArt = Sprites.encodeArt(wide);
if (drawnArt.w != null || wideArt.w !== 48) throw new Error('Unexpected sprite width');
Sprites.useDrawings([{ id: 't', art: { base: drawnArt } }, { id: 'wide', art: { base: wideArt } }]);

const recipes = [
  { id: 'r1', recipe: { head: 'cat', hat: 'none', body: 'fur', extra: 'tail', colors: { skin: '#9a9aa6', body: '#5aa7ff' } } },
  { id: 'r2', recipe: { head: 'face', hat: 'messy', body: 'apron', extra: 'cape', colors: { skin: '#c98e64', body: '#e2564a', leg: '#5a7a4a', boot: '#e8b13a', hair: '#ff8fb1' } } },
  { id: 'r3', recipe: { head: 'droid', hat: 'hair', body: 'suit', extra: 'backpack', colors: { skin: '#b8c0cc' } } },
];
Sprites.useCustoms(recipes);
// Extras the player moved (調整位置) on a stock look, a home-made one and a drawn one; one past the limit.
const fits = { office: { top: [1, -2], neck: [0, 1], behind: [-1, 0] }, 'mix:r2': { eyes: [2, 1], hips: [0, -3] }, 'draw:t': { top: [0, 3], eyes: [-1, 0], behind: [2, 1] }, cat: { top: [0, 12] }, robot: { top: [-2, 3] } };
Sprites.useFits(fits);

const skins = [...Object.keys(Sprites.SKINS).filter((k) => !k.includes(':')), 'knight', 'draw:t', 'draw:wide', ...recipes.map((r) => `mix:${r.id}`)];
const poses = ['rest', 'walk', 'type', 'keys', 'command', 'game', 'read', 'paint', 'wait', 'done', 'sleep', 'dangle', 'dance'];
// Every accessory the recruit machine has.
const accessories = require(path.resolve(repo, 'src/shared/catalog.js')).ITEMS.filter((i) => i.type === 'accessory').map((i) => i.id.slice(4));
const cases = [];
for (const skin of skins) {
  for (const pose of poses) {
    for (let frame = 0; frame < (pose === 'rest' ? 8 : 4); frame++) {
      cases.push({ kind: 'char', skin, pose, frame, hue: 210, unit: 2, facing: frame % 2 ? -1 : 1, prop: true });
    }
    cases.push({ kind: 'mini', skin, pose, frame: 1, hue: 30, unit: 2, facing: 1 });
  }
  for (const accessory of accessories) cases.push({ kind: 'char', skin, pose: 'rest', frame: 0, hue: 120, unit: 2, facing: 1, prop: false, accessory });
  // Several at once, in any order, one a slot (and one name that isn't an extra).
  for (const accessory of ['tutu,partyhat,foxtail,bowtie,mustache', 'lei,headphones,nope', 'jetpack,snorkel']) {
    cases.push({ kind: 'char', skin, pose: 'walk', frame: 1, hue: 60, unit: 2, facing: -1, prop: false, accessory });
    cases.push({ kind: 'mini', skin, pose: 'rest', frame: 0, hue: 60, unit: 2, facing: 1, accessory });
  }
  cases.push({ kind: 'char', skin, pose: 'type', frame: 1, id: `agent-${skin}`, unit: 4, facing: 1, prop: true });
}
// The bug a mate fights and the parcel (Sprites.FX): every frame, both ways round.
for (const skin of ['bug', 'chest']) for (const frame of [0, 1]) for (const facing of [1, -1]) cases.push({ kind: 'fx', skin, pose: '', frame, unit: 4, facing });

const lines = [];
for (const c of cases) {
  const col = c.id ? Sprites.colorsFor(c.id) : Sprites.colorsFor(c.hue);
  const ctx = recorder();
  if (c.kind === 'fx') Sprites.drawFxAt(ctx, c.unit, 3, 5, c.skin, c.frame, c.facing);
  else if (c.kind === 'mini') Sprites.drawMiniAt(ctx, c.unit, 3, 5, c.skin, c.pose, c.frame, col, c.facing, { accessory: c.accessory });
  else Sprites.drawCharacterAt(ctx, c.unit, 3, 5, c.skin, c.pose, c.frame, col, c.facing, { accessory: c.accessory, prop: c.prop });
  lines.push(`# ${JSON.stringify(c)}`, ...ctx.ops);
}
fs.writeFileSync(path.join(out, 'cases.json'), JSON.stringify({ cases, recipes, fits, drawn: { t: drawnArt, wide: wideArt } }, null, 1));
fs.writeFileSync(path.join(out, 'js.txt'), `${lines.join('\n')}\n`);
console.log(`${cases.length} cases, ${lines.length - cases.length} fills -> ${out}`);
