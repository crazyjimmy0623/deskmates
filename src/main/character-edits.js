'use strict';
const Sprites = require('../shared/sprites');

// A dress-up recipe, keeping only known kinds of fields (it can come from a friend's card).
const RECIPE_COLORS = ['skin', 'body', 'leg', 'boot', 'hair', 'cape'];
function cleanRecipe(recipe) {
  const clean = {};
  for (const k of ['head', 'hat', 'body', 'extra']) if (typeof recipe?.[k] === 'string') clean[k] = recipe[k].slice(0, 20);
  clean.colors = {};
  for (const k of RECIPE_COLORS) {
    const v = recipe?.colors?.[k];
    if (typeof v === 'string' && /^#[0-9a-f]{6}$/i.test(v)) clean.colors[k] = v;
  }
  return clean;
}

function characterEdits(store) {
  // Every change to the characters is made on a copy, then saved and sent to every window in one
  // go. `change` returns null when there was nothing to change or { error } to refuse; anything
  // else is the answer, given once the change is saved.
  const editCharacters = (change) => {
    const chars = JSON.parse(JSON.stringify(store.settings.characters));
    const out = change(chars);
    if (out === null || out?.error) return out ?? undefined;
    store.updateSettings({ characters: chars });
    return out;
  };
  const equip = ({ target, skin, accessory }) => editCharacters((chars) => {
    let slot;
    if (target === 'user' || target === 'ai') slot = chars[target];
    else if (target.startsWith('resident:')) slot = (chars.residents || []).find((r) => r.id === target.slice(9));
    else if (target.startsWith('project:')) {
      // Folder names are anything: 'constructor' must not find Object's own, '__proto__' can't be a key.
      const name = target.slice(8);
      if (name === '__proto__') return null;
      if (!Object.hasOwn(chars.projects, name)) chars.projects[name] = { ...chars.ai };
      slot = chars.projects[name];
    }
    if (!slot) return null;
    if (skin !== undefined) slot.skin = skin;
    if (accessory !== undefined) slot.accessory = accessory;
  });
  const saveDrawing = ({ id, name, art, recipe, friend }) => editCharacters((chars) => {
    chars.drawings ??= [];
    const entry = { name: String(name || '').trim().slice(0, 12) || (friend ? '新朋友' : '我畫的角色') };
    const cleanArt = {};
    for (const k of ['base', 'walk', 'work', 'sleep', 'happy']) {
      const a = art?.[k];
      if (a && typeof a.px === 'string' && a.px.length <= 6000 && /^[0-9.a-zA-Z]*$/.test(a.px)
        && Array.isArray(a.pal) && a.pal.length <= 52 && a.pal.every((c) => /^#[0-9a-f]{6}$/i.test(c))) cleanArt[k] = { pal: a.pal, px: a.px, ...(a.w === Sprites.ART.W ? { w: a.w } : {}) };
    }
    if (art?.motion) {
      try { Sprites.decodeMotion(art.motion); } catch { return { error: '無效的角色動畫' }; }
      cleanArt.motion = art.motion;
    }
    if (cleanArt.base) entry.art = cleanArt;
    else if (recipe) entry.recipe = cleanRecipe(recipe);
    else return { error: '這張圖是空的' };
    let m = id && chars.drawings.find((x) => x.id === id);
    if (m) {
      delete m.art;
      delete m.recipe;
      Object.assign(m, entry);
    } else {
      const mine = chars.drawings.filter((x) => !!x.friend === !!friend).length;
      if (!friend && mine >= 12) return { error: '最多畫 12 個角色，先刪掉一個吧' };
      if (friend && mine >= 40) return { error: '朋友圖鑑滿了（40 位），先送走一位吧' };
      m = { id: Date.now().toString(36), ...entry, ...(friend ? { friend: true } : {}) };
      chars.drawings.push(m);
    }
    return { id: m.id };
  });
  // 調整位置: move the extras in one slot on one look by whole fine pixels (dx, dy), or put the slot
  // back (reset). Kept per look, so everyone wearing it gets the same fit.
  const SLOTS = Sprites.SLOTS;
  const fit = ({ skin, slot, dx = 0, dy = 0, reset = false } = {}) => editCharacters((chars) => {
    if (typeof skin !== 'string' || !skin || skin.length > 80 || skin === '__proto__' || !SLOTS.includes(slot)) return null;
    const all = chars.fits && typeof chars.fits === 'object' && !Array.isArray(chars.fits) ? chars.fits : {};
    const look = Object.hasOwn(all, skin) && all[skin] && typeof all[skin] === 'object' ? { ...all[skin] } : {};
    const was = Array.isArray(look[slot]) && look[slot].length === 2 ? look[slot] : [0, 0];
    const c = (n) => Math.max(-Sprites.FIT_MAX, Math.min(Sprites.FIT_MAX, Math.round(Number(n) || 0)));
    const next = reset ? [0, 0] : [c(was[0] + Number(dx || 0)), c(was[1] + Number(dy || 0))];
    if (next[0] === was[0] && next[1] === was[1]) return null;
    if (next[0] || next[1]) look[slot] = next; else delete look[slot];
    if (Object.keys(look).length) all[skin] = look; else delete all[skin];
    chars.fits = all;
  });
  return { editCharacters, equip, saveDrawing, fit };
}

module.exports = { cleanRecipe, characterEdits };
