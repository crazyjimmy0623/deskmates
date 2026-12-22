// The little pictures in what the characters say (bubbles on the island and in the room, the clock's
// line while someone talks, HIT IT). The two cores still put an emoji in front of a line ("🍅 專注
// 完成！"); where the line is drawn, a known emoji becomes the SF Symbol the Mac draws for it, in the
// words' own colour (white, yellow while waiting, green when done), as the card's own icons are. So no
// colour emoji is left in the chrome. Unknown emoji stay as they are. The Mac has the same table
// (Core/Glyphs.swift, checked by scripts/glyphs.test.js); Windows draws the symbol from symbols.js.
(function (root) {
  // Which emoji becomes which SF Symbol (without U+FE0F, the "draw it as emoji" mark).
  const EMOJI = {
    '❗': 'hand.raised.fill', '❕': 'hand.raised.fill', '🔔': 'hand.raised.fill',
    '⚠': 'exclamationmark.triangle.fill', '🧪': 'exclamationmark.triangle.fill', '💥': 'exclamationmark.triangle.fill',
    '✅': 'checkmark', '✔': 'checkmark', '🔄': 'checkmark',
    '✨': 'sparkles', '🌟': 'sparkles',
    '💭': 'ellipsis.bubble.fill', '💬': 'bubble.left.fill',
    '📖': 'book.fill', '📚': 'book.fill',
    '🔍': 'magnifyingglass', '🔎': 'magnifyingglass',
    '📂': 'folder.fill', '📁': 'folder.fill',
    '🔨': 'hammer.fill', '🛠': 'hammer.fill', '🔧': 'hammer.fill',
    '⚡': 'bolt.fill', '🌐': 'globe',
    '✏': 'pencil', '📝': 'pencil', '📜': 'pencil', '📋': 'pencil',
    '❓': 'questionmark', '❔': 'questionmark',
    '🔌': 'powerplug.fill', '💻': 'laptopcomputer',
    '🎨': 'paintpalette.fill', '🖌': 'paintpalette.fill',
    '🎮': 'gamecontroller.fill', '🎵': 'music.note', '🎶': 'music.note',
    '🧑‍🤝‍🧑': 'person.2.fill', '👥': 'person.2.fill', '🧙': 'person.2.fill',
    '💤': 'zzz', '🛋': 'zzz', '😌': 'zzz',
    '☕': 'cup.and.saucer.fill', '👋': 'hand.wave.fill',
    '⚔': 'flag.fill', '🗡': 'flag.fill',
    '🌞': 'sun.max.fill', '☀': 'sun.max.fill',
    '🍅': 'timer', '⏰': 'alarm.fill', '⏱': 'alarm.fill',
    '💧': 'drop.fill', '🙆': 'figure.arms.open',
    '🎉': 'arrow.up.circle.fill', '⬆': 'arrow.up.circle.fill',
    '🎁': 'gift.fill', '🎄': 'gift.fill', '🎃': 'flame.fill', '🥮': 'star.fill', '🎐': 'sun.max.fill', '🐉': 'flag.fill', '🐣': 'sparkle', '💝': 'heart.fill', '🧧': 'gift.fill', '🎆': 'sparkles', '🏆': 'trophy.fill', '🔥': 'flame.fill', '📅': 'calendar', '📦': 'shippingbox.fill',
    '⭐': 'star.fill', '🏡': 'house.fill', '🏠': 'house.fill', '🤖': 'sparkle',
    '❤': 'heart.fill', '♥': 'heart.fill',
  };
  // Where each of those is in symbols.js.
  const SYM_OF = {
    'hand.raised.fill': 'hand', 'exclamationmark.triangle.fill': 'warn', checkmark: 'check', sparkles: 'sparkles',
    'ellipsis.bubble.fill': 'bubbleDots', 'bubble.left.fill': 'bubble', 'book.fill': 'book', magnifyingglass: 'search',
    'folder.fill': 'folder', 'hammer.fill': 'hammer', 'bolt.fill': 'bolt', globe: 'globe', pencil: 'pencil',
    questionmark: 'question', 'powerplug.fill': 'plug', laptopcomputer: 'laptop', 'paintpalette.fill': 'palette',
    'gamecontroller.fill': 'pad', 'music.note': 'music', 'person.2.fill': 'people', zzz: 'zzz',
    'cup.and.saucer.fill': 'cup', 'hand.wave.fill': 'wave', 'flag.fill': 'flag', 'sun.max.fill': 'sun', timer: 'timer',
    'alarm.fill': 'alarm', 'drop.fill': 'drop', 'figure.arms.open': 'arms', 'arrow.up.circle.fill': 'upCircle',
    'gift.fill': 'gift', 'trophy.fill': 'trophy', 'flame.fill': 'flame', calendar: 'calendar', 'shippingbox.fill': 'box',
    'star.fill': 'star', 'house.fill': 'house', sparkle: 'sparkle', 'heart.fill': 'heart',
  };

  // The symbol for one letter of a line (a grapheme: an emoji with its joiners), or null.
  const of = (ch) => EMOJI[String(ch).replace(/️/g, '')] || null;

  // An <svg> as tall as the words (1em), in their colour. In a bubble its black outline is a
  // drop-shadow (components.css), as the words' is a text-shadow.
  function svg(name) {
    const body = root.Symbols?.SYM[SYM_OF[name]];
    return body ? `<svg class="gl" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">${body}</svg>` : '';
  }

  // Text made safe for HTML (the renderers' one escaper).
  const ESC = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' };
  const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ESC[c]);
  // The letters of a line as people see them (an emoji with its joiners is one).
  const seg = typeof Intl !== 'undefined' && Intl.Segmenter ? new Intl.Segmenter(undefined, { granularity: 'grapheme' }) : null;
  const graphemes = (text) => (seg ? Array.from(seg.segment(text), (s) => s.segment) : Array.from(text));

  // A whole line as HTML: the known emoji drawn, the rest escaped. The same few lines come back
  // every frame (the clock's message), so they are kept.
  const made = new Map();
  function html(text) {
    const t = String(text ?? '');
    let out = made.get(t);
    if (out === undefined) {
      out = graphemes(t).map((ch) => { const n = of(ch); return (n && svg(n)) || esc(ch); }).join('');
      if (made.size > 200) made.clear();
      made.set(t, out);
    }
    return out;
  }

  const api = { EMOJI, SYM_OF, of, svg, html, esc, graphemes };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.Glyphs = api;
})(typeof window !== 'undefined' ? window : globalThis);
