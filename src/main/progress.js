// Coins, XP, stats, achievements and the recruit (gacha) machine.
// Currency is only ever earned by working — there is no way to buy it.
const { EventEmitter } = require('events');
const { ITEMS, RARITY, ACHIEVEMENTS, STATIONS, TOP_LEVEL, PULL_COST, DUPLICATE_REFUND, DUPE_PITY, EVENT_SHARE, OFF_SEASON_SHARE, FESTIVE, eventsAt, BONUS_POINTS, BONUS_COIN_EVERY, BONUS_XP_EVERY, BONUS_DONE, BONUS_PAYS, stageAt, landMaxFor, poolFor } = require('../shared/catalog');
const Words = require('../shared/words');

const EDIT_TOOLS = new Set(['Edit', 'Write', 'MultiEdit', 'NotebookEdit']);
const READ_TOOLS = new Set(['Read', 'Grep', 'Glob', 'LS', 'NotebookRead']);
const KEEP_DAYS = 120;
// A flow session: this many active minutes on the same kind of work; a pause of up to about three
// minutes between them keeps the run going.
const FLOW_MINUTES = 25;
const FLOW_GAP_MS = 4.5 * 60000;

const dayKey = (d = new Date()) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;

function levelFor(xp) {
  return Math.floor(Math.sqrt(xp / 50)) + 1;
}

class Progress extends EventEmitter {
  // zh(): whether the toasts are in Chinese (the settings' language, or the system's), asked each time.
  constructor(store, zh = () => true) {
    super();
    const words = Words.speaker(zh);
    this.t = words.t;
    this.name = words.name;
    this.store = store;
    this.flow = { station: null, minutes: 0, at: 0 };
    // The glass house block became the glass wall (walls are built by hand): whoever drew it keeps glass.
    const owned = this.p?.owned;
    if (Array.isArray(owned) && owned.includes('block:glass') && !owned.includes('wall:glass')) owned.push('wall:glass');
    this.catchUp();
  }

  // The route got longer since this save last saw it: whoever is past the new stops already gets their free
  // pulls too. `routeEnd` is the last stop it knew (0.1.14 kept none, its route ended at Lv10).
  catchUp() {
    const p = this.p;
    if (!p || (p.routeEnd || 10) >= TOP_LEVEL) return;
    if (!Array.isArray(p.gifts)) p.gifts = [];
    const level = levelFor(p.xp);
    for (let l = (p.routeEnd || 10) + 1; l <= Math.min(level, TOP_LEVEL); l++) if (stageAt(l) && !p.gifts.includes(l)) p.gifts.push(l);
    p.routeEnd = TOP_LEVEL;
  }

  get p() { return this.store.progress; }

  // The level the unlock route counts from: test mode has everything open.
  get openLevel() {
    const level = levelFor(this.p.xp);
    return this.store.test ? Math.max(level, TOP_LEVEL) : level;
  }

  snapshot() {
    const p = this.p;
    const level = levelFor(p.xp);
    const open = this.openLevel;
    return {
      coins: p.coins, xp: p.xp, level,
      levelFloor: 50 * (level - 1) ** 2, levelCeil: 50 * level ** 2,
      // How far the route has opened, how far across the ground may reach, and the level-ups whose free pull is still waiting.
      open, landMax: landMaxFor(open), gifts: [...(p.gifts || [])], dupes: p.dupes || 0,
      owned: p.owned, achievements: p.achievements, stats: p.stats, days: p.days, today: dayKey(),
      // Today's bonus so far (points of BONUS_POINTS): the ring round the coin.
      bonus: p.days[dayKey()]?.bonus || 0,
    };
  }

  today() {
    const key = dayKey();
    const p = this.p;
    if (!p.days[key]) {
      p.days[key] = { turns: 0, tools: 0, activeMinutes: 0, focus: 0, projects: {}, toolsBy: {} };
      const keys = Object.keys(p.days).sort();
      while (keys.length > KEEP_DAYS) delete p.days[keys.shift()];
      this.updateStreak();
    }
    return p.days[key];
  }

  updateStreak() {
    const days = this.p.days;
    let streak = 0;
    const d = new Date();
    while (days[dayKey(d)]) {
      streak += 1;
      d.setDate(d.getDate() - 1);
    }
    this.p.stats.streak = streak;
  }

  // `source` goes into today's tally of where coins and XP came from (Catalog.EARN names them for the
  // gains that pop up over the mates).
  earn(coins, xp, actorId, source) {
    const p = this.p;
    const before = levelFor(p.xp);
    p.coins += coins;
    p.xp += xp;
    this.tally(source, coins, xp);
    // Worth a pop over the mate: coins, or a good few XP.
    if (coins > 0 || xp >= 5) this.emit('coins', { actorId, amount: coins, xp, source });
    const after = levelFor(p.xp);
    for (let level = before + 1; level <= after; level++) this.levelUp(level, actorId);
  }

  // Points toward today's bonus (今日獎勵; `kind` is what earned them, Catalog.BONUS_PAYS). They pay a coin
  // and XP as they pass every BONUS_COIN_EVERY and BONUS_XP_EVERY; the day's BONUS_POINTS in, filling it
  // pays BONUS_DONE and nothing more comes until tomorrow. The same for an AI's work and your own.
  bonus(kind, actorId) {
    const day = this.today();
    const had = day.bonus || 0;
    if (had >= BONUS_POINTS) return;
    const now = Math.min(BONUS_POINTS, had + BONUS_PAYS[kind]);
    day.bonus = now;
    const step = (every) => Math.floor(now / every) - Math.floor(had / every);
    this.earn(step(BONUS_COIN_EVERY), step(BONUS_XP_EVERY), actorId, kind);
    if (now < BONUS_POINTS) return;
    this.earn(BONUS_DONE, 0, 'user', 'bonus');
    this.emit('toast', { text: this.t(`🎁 今日獎勵拿滿了（+${BONUS_DONE} 金幣），明天再來`, `🎁 Today's bonus is full (+${BONUS_DONE} coins). More tomorrow`), actorId: 'user' });
  }

  tally(source, coins, xp) {
    if (!source || (!coins && !xp)) return;
    const day = this.today();
    if (coins) { day.coinsBy ||= {}; day.coinsBy[source] = (day.coinsBy[source] || 0) + coins; }
    if (xp) { day.xpBy ||= {}; day.xpBy[source] = (day.xpBy[source] || 0) + xp; }
  }

  // A new level. One that opens a stage of the route says what it opens and gives a free pull from it
  // (claimed on the 招募 page whenever, nothing runs out).
  levelUp(level, actorId) {
    const stage = stageAt(level);
    if (!stage) {
      this.emit('toast', { text: this.t(`🎉 團隊升到 Lv.${level}！`, `🎉 The team reached Lv.${level}!`), actorId });
      return;
    }
    if (!Array.isArray(this.p.gifts)) this.p.gifts = [];
    if (!this.p.gifts.includes(level)) this.p.gifts.push(level);
    // Two short lines: the island says one at a time, in a few words.
    this.emit('toast', { text: this.t(`🎉 團隊升到 Lv.${level}！解鎖「${stage.name}」`, `🎉 The team reached Lv.${level}! Unlocked: ${this.name(stage.name)}`), actorId });
    this.emit('toast', {
      text: stage.land
        ? this.t(`🎁 招募送一抽，地也能擴到 ${stage.land}×${stage.land}`, `🎁 A free pull waits at Recruit, and the plot can grow to ${stage.land}×${stage.land}`)
        : this.t('🎁 招募送你一次免費抽', '🎁 A free pull waits at Recruit'),
      actorId,
    });
  }

  // This save was just joined with another computer's (sync.js), which had come to level `from` at most: the
  // levels and achievements only the two together reach.
  joined(from) {
    const now = levelFor(this.p.xp);
    for (let level = from + 1; level <= now; level++) this.levelUp(level, 'user');
    this.catchUp();
    this.commit();
  }

  commit() {
    const s = this.p.stats;
    s.owned = this.p.owned.length;
    s.totalItems = ITEMS.filter((i) => i.rarity !== 'secret' || this.p.owned.includes(i.id)).length; // a secret one counts once owned
    for (const a of ACHIEVEMENTS) {
      if (this.p.achievements[a.id] || !a.test(s)) continue;
      this.p.achievements[a.id] = Date.now();
      this.p.coins += a.reward;
      this.tally('achievement', a.reward, 0);
      this.emit('toast', { text: this.t(`🏆 成就解鎖：${a.name}（+${a.reward} 金幣）`, `🏆 Achievement: ${this.name(a.name)} (+${a.reward} coins)`) });
    }
    delete s.owned;
    delete s.totalItems;
    this.store.touchProgress();
  }

  // ---- Earning ---------------------------------------------------------------

  onTool(actor, ev) {
    const s = this.p.stats;
    const day = this.today();
    s.toolCalls += 1;
    day.tools += 1;
    if (ev.tool && ev.tool !== '__proto__') day.toolsBy[ev.tool] = (Object.hasOwn(day.toolsBy, ev.tool) ? day.toolsBy[ev.tool] : 0) + 1;
    if (EDIT_TOOLS.has(ev.rawTool)) s.edits += 1;
    if (READ_TOOLS.has(ev.rawTool)) s.reads += 1;
    // A point of today's bonus every 20 calls (the job done pays on its own, in onTurn).
    if (s.toolCalls % 20 === 0) this.bonus('tool', actor.id);
    this.commit();
  }

  onTurn(actor) {
    const s = this.p.stats;
    const day = this.today();
    s.turns += 1;
    day.turns += 1;
    // Own counts only: a folder called 'constructor' would otherwise add 1 to Object's.
    if (actor.name !== '__proto__') day.projects[actor.name] = (Object.hasOwn(day.projects, actor.name) ? day.projects[actor.name] : 0) + 1;
    const hour = new Date().getHours();
    if (hour < 5) s.nightTurns += 1;
    if (hour >= 5 && hour < 7) s.earlyTurns += 1;
    this.bonus('turn', actor.id);
    this.commit();
  }

  onFailure() {
    this.p.stats.failures += 1;
    this.commit();
  }

  onPermission() {
    this.p.stats.permissions += 1;
    this.commit();
  }

  onHelpers(actor) {
    const s = this.p.stats;
    s.subagents += 1;
    s.maxHelpers = Math.max(s.maxHelpers, actor.helpers);
    this.commit();
  }

  // A minute of the user at the computer. `station` is the kind of work in the foreground (null
  // for anything unmapped); `focusing` while a pomodoro runs, which pays for itself.
  onActiveMinute(station = null, focusing = false) {
    const s = this.p.stats;
    s.activeMinutes += 1;
    this.today().activeMinutes += 1;
    this.bonus('active', 'user');
    this.checkIn();
    this.festival();
    this.onFlowMinute(station, focusing);
    this.commit();
  }

  // The first minute at the computer during a festival, once a festival each year: it's on, until when.
  festival(now = new Date()) {
    const p = this.p;
    for (const ev of eventsAt(now)) {
      if (p.festivals?.[ev.id] === ev.year) continue;
      p.festivals = { ...p.festivals, [ev.id]: ev.year };
      const [mm, dd] = ev.to.split('-').map(Number);
      const name = this.name(ev.name);
      this.emit('toast', { text: this.t(`${ev.mark} ${ev.name}到 ${mm}/${dd}：招募更容易抽到${ev.name}的東西`, `${ev.mark} ${name} until ${mm}/${dd}: pulls bring ${name} pieces more often`), actorId: 'user' });
    }
  }

  // Auto focus sessions, for people working without AI: 25 minutes on the same kind of work pay
  // like a pomodoro. Short pauses and unmapped programs don't break a run; switching to another
  // kind of work or a long pause starts over.
  onFlowMinute(station, focusing, now = Date.now()) {
    const f = this.flow;
    if (focusing || (f.at && now - f.at > FLOW_GAP_MS)) Object.assign(f, { station: null, minutes: 0, at: 0 });
    if (focusing || !station || station === 'ignore') return;
    if (station !== f.station) Object.assign(f, { station, minutes: 0 });
    f.minutes += 1;
    f.at = now;
    if (f.minutes < FLOW_MINUTES) return;
    f.minutes = 0;
    this.p.stats.flowSessions = (this.p.stats.flowSessions || 0) + 1;
    this.earn(3, 20, 'user', 'flow');
    const name = STATIONS[station] ? this.name(STATIONS[station].name) : station;
    this.emit('toast', { text: this.t(`🔥 專注 ${FLOW_MINUTES} 分鐘：${name}（+3 金幣）`, `🔥 ${FLOW_MINUTES} minutes of focus: ${name} (+3 coins)`), actorId: 'user' });
  }

  // Daily check-in: the first time each day, 3 coins and one more for every day in a row, up to 10.
  checkIn(now = new Date()) {
    const p = this.p;
    const today = dayKey(now);
    if (p.checkIn.last === today) return false;
    const yesterday = new Date(now);
    yesterday.setDate(yesterday.getDate() - 1);
    p.checkIn.streak = p.checkIn.last === dayKey(yesterday) ? p.checkIn.streak + 1 : 1;
    p.checkIn.last = today;
    p.stats.checkInBest = Math.max(p.stats.checkInBest || 0, p.checkIn.streak);
    const coins = Math.min(10, 2 + p.checkIn.streak);
    this.earn(coins, 5, 'user', 'checkin');
    this.emit('toast', { text: this.t(`📅 每日簽到：連續 ${p.checkIn.streak} 天（+${coins} 金幣）`, `📅 Daily check-in: ${p.checkIn.streak} days in a row (+${coins} coins)`), actorId: 'user' });
    this.commit();
    return true;
  }

  // A pomodoro pays by its length: 3 coins and 20 XP for 25 minutes, in proportion for others (a
  // few minutes earn nothing), and counts as that many 25-minute pomodoros - so a timer set to one
  // minute can't be run over and over for coins or the pomodoro achievements. Returns the coins.
  onFocusDone(minutes = 25) {
    const share = Math.max(0, minutes) / 25;
    const add = (v) => Math.round((v + share) * 100) / 100;
    this.p.stats.focus = add(this.p.stats.focus);
    this.today().focus = add(this.today().focus);
    // Pomodoros finished today, whatever their length: the island's "今天 N 輪".
    this.today().rounds = (this.today().rounds || 0) + 1;
    const coins = Math.floor(3 * share);
    this.earn(coins, Math.floor(20 * share), 'user', 'focus');
    this.commit();
    return coins;
  }

  onBug(actorId) {
    this.p.stats.bugs += 1;
    this.earn(1, 3, actorId, 'bug');
    this.commit();
  }

  onChest(actorId) {
    const coins = 3 + Math.floor(Math.random() * 6);
    this.p.stats.chests += 1;
    this.earn(coins, 5, actorId, 'chest');
    this.commit();
    return coins;
  }

  onUfo() {
    this.p.stats.ufos += 1;
    this.commit();
  }

  // ---- Building --------------------------------------------------------------

  // Coins spent on building (positive) or given back for taking things away (negative).
  spend(amount) {
    const p = this.p;
    const n = Math.round(Number(amount) || 0);
    if (n > 0 && p.coins < n) return { error: `金幣不足（需要 ${n}，現在有 ${p.coins}）` };
    p.coins -= n;
    p.built = (p.built || 0) + n; // the running total: a room that gives way to another computer's is paid back (sync-merge.js)
    this.commit();
    return { coins: p.coins };
  }

  // ---- Recruiting ------------------------------------------------------------

  pull(count = 1, now = new Date()) {
    const p = this.p;
    const cost = PULL_COST * count;
    if (p.coins < cost) return { error: `金幣不足（需要 ${cost}）` };
    p.coins -= cost;
    // Only what the route has opened so far.
    const fullPool = poolFor(this.openLevel);
    const rares = fullPool.filter((i) => i.rarity !== 'common');
    // During a festival some pulls come from what of its set isn't owned yet (Catalog.EVENTS). The other
    // festivals' things, out of their days, come up together only OFF_SEASON_SHARE of the time.
    const season = new Set(eventsAt(now).flatMap((e) => e.items));
    const away = (list) => list.filter((i) => FESTIVE.has(i.id) && !season.has(i.id));
    const home = (list) => list.filter((i) => !FESTIVE.has(i.id) || season.has(i.id));
    const festive = fullPool.filter((i) => season.has(i.id));
    const results = [];
    for (let n = 0; n < count; n++) {
      // A 10-pull always contains at least one rare-or-better.
      const pity = count >= 10 && n === count - 1 && rares.length > 0 && results.every((r) => ITEMS.find((i) => i.id === r.id).rarity === 'common');
      const missing = pity ? [] : festive.filter((i) => !p.owned.includes(i.id));
      let item;
      if (missing.length && Math.random() < EVENT_SHARE) item = this.roll(missing);
      else {
        const list = pity ? rares : fullPool;
        const out = away(list);
        const usual = home(list);
        item = this.roll(this.fresh(out.length && (!usual.length || Math.random() < OFF_SEASON_SHARE) ? out : usual, fullPool));
      }
      results.push(this.take(item));
    }
    this.commit();
    return { results };
  }

  // The oldest level-up's free pull, from the things that level opened. Returns like pull().
  gift() {
    const p = this.p;
    if (!Array.isArray(p.gifts) || !p.gifts.length) return { error: '沒有升級禮物可以領' };
    const level = p.gifts.shift();
    const pool = ITEMS.filter((i) => stageAt(level)?.items.includes(i.id) && RARITY[i.rarity].weight > 0);
    const results = pool.length ? [this.take(this.roll(this.fresh(pool)))] : [];
    this.commit();
    return { results, level };
  }

  // After DUPE_PITY duplicates in a row, only what isn't owned yet: from `pool`, else from `wider`
  // (a 10-pull's rare-or-better promise first), else the pool as it was (everything there is owned).
  fresh(pool, wider = pool) {
    if ((this.p.dupes || 0) < DUPE_PITY) return pool;
    const owned = new Set(this.p.owned);
    for (const list of [pool, wider]) {
      const fresh = list.filter((i) => !owned.has(i.id));
      if (fresh.length) return fresh;
    }
    return pool;
  }

  // One item out of a pool, by rarity weight.
  roll(pool) {
    const total = pool.reduce((sum, i) => sum + RARITY[i.rarity].weight, 0);
    let roll = Math.random() * total;
    for (const i of pool) {
      roll -= RARITY[i.rarity].weight;
      if (roll < 0) return i;
    }
    return pool[pool.length - 1];
  }

  // A pulled item into the collection; one already there gives coins back instead.
  take(item) {
    const p = this.p;
    const duplicate = p.owned.includes(item.id);
    if (duplicate) p.coins += DUPLICATE_REFUND;
    else p.owned.push(item.id);
    // The duplicates-in-a-row bar: one more, or empty again with something new.
    p.dupes = duplicate ? Math.min(DUPE_PITY, (p.dupes || 0) + 1) : 0;
    p.stats.pulls += 1;
    return { id: item.id, duplicate };
  }
}

module.exports = { Progress, levelFor, dayKey, KEEP_DAYS };
