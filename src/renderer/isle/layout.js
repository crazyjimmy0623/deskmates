// Arranging the card's pages, without the drawing: where a block or a whole page in the hand would land,
// what the pages are then, how wide the card is. A copy of the Mac's (Card/Lift.swift, PageOps in
// Layout.swift, lifted() in CardBody+Editing.swift, CardLayout.fit); when one changes, change the other.
// isle.js draws it; scripts/layout.test.js runs it in Node.
(function (root) {
  // Where what is in the hand would go:
  //   { kind: 'page', id, slot }   that page, before its slot-th block that is seen (null: the end)
  //   { kind: 'fresh', before }    a page of its own, before that page (null: the end)
  //   { kind: 'off' }              off the card, back on the shelf
  const same = (a, b) => a.kind === b.kind && a.id === b.id && a.slot === b.slot && a.before === b.before;

  // The pages ([{ id, items }]) with `held` at `to`. The page it was the last of stays, empty: its tab must
  // not go from under the hand. It goes on the release.
  function lift(held, to, fresh, base, visible) {
    let out = base.map((p) => ({ id: p.id, items: p.items.filter((e) => !held.includes(e)) }));
    if (to.kind === 'fresh') {
      out = out.filter((p) => p.id !== fresh); // a whole page: its own tab moves there
      const i = out.findIndex((p) => p.id === to.before);
      out.splice(i < 0 ? out.length : i, 0, { id: fresh, items: [...held] });
    }
    if (to.kind !== 'page') return out;
    const p = out.find((q) => q.id === to.id);
    if (!p) return base;
    const next = to.slot === null ? undefined : p.items.filter(visible)[to.slot];
    p.items.splice(next === undefined ? p.items.length : p.items.indexOf(next), 0, ...held);
    return out;
  }

  // x in the row of tabs ([{ id, left, right }]): on a tab (into that page), or between two (a page of its
  // own, before that one; null: the end). A tab's own edges count as between, the gap alone is too thin to
  // hit. The page that has just been made (fresh) is itself all over, so a still hand gets one answer.
  function tabSpot(x, tabs, fresh) {
    for (let i = 0; i < tabs.length; i++) {
      const { id, left, right } = tabs[i];
      if (id === fresh) {
        if (x >= left - 3 && x <= right + 3) return { on: fresh };
        continue;
      }
      const edge = Math.min(10, (right - left) * 0.22);
      if (x < left + edge) return { between: id };
      if (x <= right - edge) return { on: id };
      if (x <= right + 3) return { between: tabs.slice(i + 1).find((t) => t.id !== fresh)?.id ?? null };
    }
    return { between: null };
  }

  // The card: half as wide as it is, and whether the tabs are on a row of their own under the island. The
  // same width for every page, less on a narrow screen (max). Only tabs that don't fit left of the island
  // even squeezed (tabs: their width then) change it: a little short, the card grows for them; a lot, they
  // move under the island. below: that row is kept as it is (something is in the hand: the tabs stay put).
  function fit({ width, bar, island, pad, barPad, max }, tabs, below = null) {
    const base = Math.min(Math.max(bar, width / 2), max);
    const left = island / 2 + 12 + tabs + barPad;
    const under = below ?? left > base + 40;
    return { half: Math.min(Math.max(base, under ? tabs / 2 + pad : left), max), below: under };
  }

  // What is in the hand from picking it up to letting go: a block, or a whole page by its tab. Every move
  // says where it would land; resting on a tab, or between two, takes DWELL ms before the card follows
  // (just passing over changes nothing). The card's side of it is in `env`:
  //   row(x, y)     'tabs', 'page', 'below' (the page), or null
  //   tabs()        the tabs as laid out, [{ id, left, right }]
  //   slot(x)       how many of the shown page's other blocks are left of x
  //   fits(items)   whether they go on one page
  //   visible(e)    whether it is drawn at all
  //   changed()     draft / show: the pages and the one shown to draw now; hint, full: what else changed
  const DWELL = 220;
  class Lift {
    // items: the block, or all of the page's. fresh: the number a page made for it gets (a whole page: its
    // own). show: the page shown. whole: a page was picked up. target: where it is now.
    constructor({ items, base, fresh, show, whole = false, target, full = false }, env) {
      Object.assign(this, { items, base, fresh, show, whole, target, full, env, hint: null, draft: base });
      this.home = show; // the page shown when it was picked up
      this.seat = whole ? target.before : null; // a whole page: the tab its own is before (its empty one stays there while it is merged)
      this.placed = base.some((p) => p.items.some((e) => items.includes(e)));
      this.others = base.some((p) => p.items.some((e) => !items.includes(e) && env.visible(e)));
      this.grip = null; // { spot, from, to }: the tabs change places after a change; a hand still within here is still on `spot`
      this.dwell = null; // { key, go, timer }
      this.x = 0;
    }

    // A whole page about to go into another.
    get joining() { return this.whole && this.target.kind === 'page'; }

    move(x, y) {
      this.x = x;
      const before = [this.hint, this.full].join();
      const row = this.env.row(x, y);
      if (row === 'tabs') this.overTabs(x);
      else {
        this.wait(null);
        if (row) this.grip = null;
        if (row === 'page') this.overPage(x);
        if (row === 'below') this.under();
      }
      if ([this.hint, this.full].join() !== before) this.env.changed();
    }

    overTabs(x) {
      const { grip, target, fresh } = this;
      this.full = false;
      const spot = grip && x >= grip.from && x <= grip.to ? grip.spot : tabSpot(x, this.env.tabs(), fresh);
      const go = (to) => { this.hold(spot); this.place(to); };
      if (!('on' in spot)) {
        const to = { kind: 'fresh', before: spot.between };
        this.hint = null;
        if (same(target, to)) this.wait(null);
        else this.wait(`between${spot.between}`, () => go(to));
        return;
      }
      const id = spot.on;
      if (id === (target.kind === 'page' ? target.id : target.kind === 'fresh' ? fresh : null)) {
        this.wait(null);
        this.say();
      } else if (id === fresh) { // a whole page back on its own tab
        this.hint = null;
        this.wait(`tab${id}`, () => go({ kind: 'fresh', before: this.seat }));
      } else if (this.room(id)) {
        this.hint = null;
        this.wait(`tab${id}`, () => go({ kind: 'page', id, slot: null }));
      } else {
        this.wait(null);
        this.back();
        this.hint = 'there-full';
      }
    }

    overPage(x) {
      const { show, whole } = this;
      if (show === null) return;
      if (show === this.fresh) { // the page made for it, or the very page in the hand: nothing to go into
        this.hint = null;
        this.full = !whole;
      } else if (this.room(show)) {
        this.full = !whole;
        this.place({ kind: 'page', id: show, slot: this.env.slot(x) });
        this.say();
      } else {
        this.full = false;
        this.back();
        this.hint = whole ? 'all-full' : 'here-full';
      }
    }

    under() {
      this.hint = null;
      if (this.whole) this.back();
      else if (this.others) { // (the last one stays: the card is never empty)
        this.full = false;
        this.place({ kind: 'off' });
        this.hint = this.placed ? 'off' : null;
      }
    }

    room(id) {
      const there = this.base.find((p) => p.id === id)?.items || [];
      if (this.items.every((e) => there.includes(e))) return true; // where it was (on a small screen a page may hold more than it shows)
      return this.env.fits([...there.filter((e) => !this.items.includes(e)), ...this.items]);
    }
    // A whole page no longer going into another: back to its own tab.
    back() { if (this.whole) this.place({ kind: 'fresh', before: this.seat }); }
    say() { this.hint = this.joining ? 'join' : null; }

    // Around the hand, never past the tab it is on.
    hold(spot) {
      const { x } = this;
      const t = 'on' in spot && this.env.tabs().find((q) => q.id === spot.on);
      this.grip = t ? { spot, from: Math.min(x, Math.max(x - 14, t.left)), to: Math.max(x, Math.min(x + 14, t.right)) }
        : { spot, from: x - 8, to: x + 8 };
    }

    place(to) {
      if (same(this.target, to)) return;
      const { items, fresh, whole, env } = this;
      // A whole page moved along first and then merged: its empty tab stays where it had got to.
      const base = whole ? lift(items, { kind: 'fresh', before: this.seat }, fresh, this.base, env.visible) : this.base;
      this.target = to;
      if (to.kind === 'fresh') this.seat = to.before;
      this.draft = lift(items, to, fresh, base, env.visible);
      if (to.kind === 'page') this.show = to.id;
      else if (to.kind === 'fresh') this.show = whole ? this.home : fresh;
      // Taken off the page just made for it: that page is gone, back to where it came from.
      else if (!this.draft.some((p) => p.id === this.show)) this.show = this.home;
      if (whole) this.say();
      env.changed();
    }

    // Done after a rest in the same place; another place (or null) starts over.
    wait(key, go) {
      if ((this.dwell?.key ?? null) === key) return;
      clearTimeout(this.dwell?.timer);
      this.dwell = key === null ? null : { key, go, timer: setTimeout(() => this.settle(), DWELL) };
    }
    settle() {
      const d = this.dwell;
      this.dwell = null;
      clearTimeout(d?.timer);
      d?.go();
    }
    // Let go. Resting on a tab but not long enough yet: that is where it goes all the same.
    // The pages then (an emptied one is gone now).
    release() {
      this.settle();
      return this.draft.filter((p) => p.items.length);
    }
  }

  const api = { DWELL, lift, tabSpot, fit, Lift };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.IsleLayout = api;
})(typeof window !== 'undefined' ? window : globalThis);
