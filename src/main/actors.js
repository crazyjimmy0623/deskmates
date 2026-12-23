// The single source of truth for every character on screen. Event sources (Claude hooks,
// the generic API, the activity monitor, the pomodoro timer) feed in; all windows render the snapshot.
const { EventEmitter } = require('events');
const path = require('path');
const { STATIONS, ITEMS } = require('../shared/catalog');
const Words = require('../shared/words');
const { stationForApp } = require('./app-map');
const { clip } = require('./summarize');

const DONE_MS = 6000;
const SLEEP_AFTER_MS = 3 * 60 * 1000;
const STALE_MS = 2 * 60 * 60 * 1000;
const LEAVE_MS = 6000;
const MAX_RESIDENTS = 6;
// Something playing, a call, a game or video full screen: you're here without the keyboard or mouse,
// for at most this long (a video left looping all night isn't you at the computer).
const PRESENT_MAX_S = 2 * 60 * 60;
// AI sessions on screen at once; past this the one quiet the longest goes home.
const MAX_AI = 30;
// What residents get up to, with how often (weights) and what they say when they start (in English
// from the words table, shared/words.js, when said).
const PASTIMES = [
  { station: 'read', w: 3, says: ['📖 這本好看', '📚 再一章就好'] },
  { station: 'coffee', w: 2, says: ['☕ 好香～', '☕ 續杯'] },
  { station: 'rest', w: 2, says: ['🛋️ 躺一下', '😌 好舒服'] },
  { station: 'music', w: 2, says: ['🎵 ♪～', '🎶 這首超讚'] },
  { station: 'game', w: 2, says: ['🎮 再一場！', '🎮 破關了！'] },
  { station: 'art', w: 2, says: ['🎨 畫點東西', '🖌️ 嗯…'] },
  { station: 'write', w: 1, says: ['✏️ 寫日記', '📝 記一下'] },
  { station: 'chat', w: 1, says: ['💬 哈囉～', '💬 今天好嗎？'] },
  { station: 'code', w: 1, says: ['💻 偷用一下電腦', '💻 查個東西'] },
  { station: 'web', w: 1, says: ['🌐 滑一下', '🌐 有新消息'] },
];

const TOOL_ICONS = {
  Read: '📖', Grep: '🔍', Glob: '🔍', ToolSearch: '🔍', LS: '📂',
  Edit: '🔨', Write: '🔨', MultiEdit: '🔨', NotebookEdit: '🔨',
  Bash: '⚡', PowerShell: '⚡', WebFetch: '🌐', WebSearch: '🌐',
  Agent: '🧙', Task: '🧙', Skill: '📜', TodoWrite: '📋', AskUserQuestion: '❓',
};
const VALID_STATES = new Set(['idle', 'think', 'work', 'wait', 'done', 'sleep']);
const SKIN_IDS = new Set(ITEMS.filter((i) => i.type === 'skin').map((i) => i.id.slice(5)));

class Actors extends EventEmitter {
  // zh(): whether the characters speak Chinese (the settings' language, or the system's), asked each time
  // they say something, so a change of language is heard at once.
  constructor(store, zh = () => true) {
    super();
    const words = Words.speaker(zh);
    this.t = words.t;
    this.name = words.name;
    this.store = store;
    this.map = new Map();
    this.pending = false;
    this.foreground = '';
    this.idleSeconds = 0;
    this.present = new Set(); // why you're here though idle: 'media', 'call', 'fullscreen' (setPresent)
    this.activeSeconds = 0;
    this.focus = null;
    this.customSkins = new Set();
    this.colorSeq = 0;
    this.timer = setInterval(() => this.tick(), 1000);
  }

  // ---- Snapshot ------------------------------------------------------------

  resolveLook(a) {
    const { characters } = this.store.settings;
    const owned = new Set(this.store.progress.owned);
    const resident = a.kind === 'resident' ? (characters.residents || []).find((r) => `resident:${r.id}` === a.id) : null;
    const pick = resident || (a.kind === 'user' ? characters.user : ((Object.hasOwn(characters.projects, a.name) && characters.projects[a.name]) || characters.ai));
    const fallback = 'office';
    let skin = pick?.skin || fallback;
    if (skin === 'auto') {
      // Rotate through owned characters, skipping the one the user wears.
      const userSkin = characters.user?.skin;
      const pool = [...SKIN_IDS].filter((s) => owned.has(`skin:${s}`) && s !== userSkin);
      skin = pool.length ? pool[a.seq % pool.length] : fallback;
    }
    const isCustom = (skin.startsWith('custom:') && this.customSkins.has(skin))
      || (skin.startsWith('mix:') && (characters.customs || []).some((m) => `mix:${m.id}` === skin))
      || (skin.startsWith('draw:') && (characters.drawings || []).some((m) => `draw:${m.id}` === skin));
    if (!isCustom && !(SKIN_IDS.has(skin) && owned.has(`skin:${skin}`))) skin = fallback;
    // Several extras at once ('partyhat,foxtail'): only the ones still owned.
    const accessory = String(pick?.accessory || '').split(',').filter((a) => a && owned.has(`acc:${a}`)).join(',') || null;
    return { skin, accessory };
  }

  list() {
    return [...this.map.values()].map((a) => ({
      id: a.id, kind: a.kind, source: a.source, name: a.name, cwd: a.cwd,
      state: a.state, station: a.station, label: a.label, icon: a.icon, prompt: a.prompt,
      helpers: a.helpers, since: a.since, startedAt: a.startedAt, hue: a.hue,
      say: a.say && a.say.until > Date.now() ? a.say : null,
      focus: a.kind === 'user' ? this.focus : null,
      ...this.resolveLook(a),
    }));
  }

  changed() {
    if (this.pending) return;
    this.pending = true;
    setImmediate(() => {
      this.pending = false;
      this.emit('change', this.list());
    });
  }

  // ---- Helpers -------------------------------------------------------------

  ensure(id, init) {
    let a = this.map.get(id);
    if (!a) {
      if (init.kind === 'ai') this.makeRoom();
      const now = Date.now();
      a = {
        id, kind: 'ai', source: 'api', name: '', cwd: '', state: 'idle', station: null, label: '', icon: '', prompt: '',
        helpers: 0, since: now, startedAt: now, lastEvent: now, turnStart: now, say: null, ...init,
        // Golden-angle hues keep every new character's colour far from the ones already on screen.
        seq: this.colorSeq,
        hue: id === 'user' ? 35 : Math.round((200 + this.colorSeq++ * 137.508) % 360),
      };
      this.map.set(id, a);
      this.changed();
    }
    return a;
  }

  makeRoom() {
    const ai = [...this.map.values()].filter((a) => a.kind === 'ai' && a.state !== 'leaving');
    if (ai.length < MAX_AI) return;
    this.leave(ai.reduce((old, a) => (a.lastEvent < old.lastEvent ? a : old)));
  }

  setState(a, state, station = null) {
    if (a.state === 'leaving') return;
    if (a.state === state && a.station === station) return;
    a.state = state;
    a.station = station;
    a.since = Date.now();
    this.changed();
  }

  // A line from the tables (what residents say) comes out in the app's language, as on the Mac.
  say(a, text, ms = 3000, cls = '') {
    if (!a) return;
    a.say = { text: this.name(text), cls, until: Date.now() + ms };
    this.changed();
  }

  sayTo(id, text, ms, cls) {
    this.say(this.map.get(id), text, ms, cls);
  }

  leave(a) {
    if (a.state === 'leaving') return;
    a.state = 'leaving';
    a.station = null;
    a.helpers = 0;
    this.say(a, this.t('👋 收工！', '👋 Done for the day!'), 2500);
    setTimeout(() => {
      this.map.delete(a.id);
      this.changed();
    }, LEAVE_MS);
  }

  remove(id) {
    const a = this.map.get(id);
    if (a && a.kind !== 'user') this.leave(a);
  }

  clearAll() {
    for (const a of this.map.values()) if (a.kind === 'ai') this.leave(a);
  }

  // ---- Claude Code hooks (and Codex / Antigravity, whose hooks look the same) ----

  // source: 'claude', or 'codex' / 'agy' for the other agents' lifecycle hooks (agent-hooks.js).
  claude(ev, source = 'claude') {
    if (source === 'claude' && !this.store.settings.sources.claude) return;
    const id = `${source}:${ev.session}`;
    let a = this.map.get(id);
    if (ev.event === 'SessionEnd') {
      if (a) this.leave(a);
      return;
    }
    if (!a) a = this.ensure(id, { kind: 'ai', source, name: ev.project, cwd: ev.cwd, demo: !!ev.demo });
    if (a.state === 'leaving') return;
    a.lastEvent = Date.now();
    if (ev.cwd && ev.project !== a.name) {
      a.name = ev.project;
      a.cwd = ev.cwd;
      this.changed();
    }
    const fromSubagent = !!ev.agentId;

    switch (ev.event) {
      case 'SessionStart':
        if (ev.source === 'compact') break;
        this.setState(a, 'idle');
        this.say(a, ev.source === 'resume' ? this.t('⚔️ 我回來了！', "⚔️ I'm back!") : this.t('⚔️ 上工！', '⚔️ On it!'), 2500);
        break;
      case 'UserPromptSubmit':
        a.prompt = ev.prompt || '';
        a.turnStart = Date.now();
        this.setState(a, 'think', 'code');
        if (ev.prompt) {
          const user = this.map.get('user');
          if (user && user.state !== 'sleep') {
            // The user's own character walks over and says it.
            this.say(user, `💬 ${ev.prompt}`, 5000);
            this.emit('talk', user, a);
          } else {
            this.say(a, `📝 ${ev.prompt}`, 2500);
          }
        }
        break;
      case 'PreToolUse':
        if (fromSubagent) break;
        // On Windows the hooks around a tool are sent in the background (hooks-install.js) and can change
        // places: this one may be over already, or waiting for your answer. It counts, but isn't begun again.
        if ((ev.toolId && ev.toolId === a.toolOver) || (a.state === 'wait' && a.label === ev.tool && Date.now() - a.askedAt < 2000)) {
          this.emit('tool', a, ev);
          break;
        }
        a.label = `${ev.tool}${ev.detail ? ` · ${ev.detail}` : ''}`;
        a.icon = TOOL_ICONS[ev.tool] || (ev.rawTool?.startsWith('mcp__') ? '🔌' : '🛠️');
        a.since = Date.now();
        this.setState(a, 'work', ev.station);
        this.changed();
        this.emit('tool', a, ev);
        break;
      case 'PostToolUse':
        if (fromSubagent) break;
        a.toolOver = ev.toolId;
        if (a.state === 'work' || a.state === 'wait') this.setState(a, 'think', 'code');
        break;
      case 'PostToolUseFailure':
        if (fromSubagent) break;
        a.toolOver = ev.toolId;
        this.setState(a, 'think', 'code');
        this.say(a, this.t(`💥 ${ev.tool} 失敗了`, `💥 ${ev.tool} failed`), 2500);
        this.emit('failure', a, ev);
        break;
      case 'PermissionRequest':
        a.label = ev.tool;
        a.askedAt = Date.now();
        this.setState(a, 'wait', 'wait');
        this.emit('permission', a);
        break;
      case 'Notification':
        if (ev.notificationType === 'permission_prompt' || ev.notificationType === 'elicitation_dialog' || /permission/i.test(ev.message)) this.setState(a, 'wait', 'wait');
        else if (ev.notificationType === 'idle_prompt' || /waiting for your input/i.test(ev.message)) {
          if (a.state !== 'sleep') this.say(a, this.t('💬 等你回覆～', '💬 Waiting for your reply'), 6000);
        } else if (ev.message) this.say(a, `🔔 ${clip(ev.message, 60)}`, 5000);
        break;
      case 'Stop':
        this.setState(a, 'done');
        this.emit('turn', a, { duration: Date.now() - a.turnStart });
        break;
      case 'Interrupt': // Codex: the user stopped the turn
        this.setState(a, 'done');
        break;
      case 'StopFailure':
        this.setState(a, 'idle');
        this.say(a, this.t('💥 出錯了…', '💥 Something went wrong…'), 5000);
        break;
      case 'SubagentStart':
        a.helpers += 1;
        this.changed();
        this.emit('helpers', a);
        break;
      case 'SubagentStop':
        a.helpers = Math.max(0, a.helpers - 1);
        this.changed();
        break;
      case 'PreCompact':
        this.emit('compact', a);
        break;
    }
  }

  // ---- Generic API & other tools -------------------------------------------

  api(p) {
    if (!p || typeof p !== 'object') return;
    const id = `api:${String(p.id || p.name || 'default').slice(0, 80)}`;
    let a = this.map.get(id);
    if (p.state === 'end') {
      if (a) this.leave(a);
      return;
    }
    a = a || this.ensure(id, { kind: 'ai', source: clip(p.source || 'api', 20), name: clip(p.name || p.id || 'API', 30) });
    if (a.state === 'leaving') return;
    a.lastEvent = Date.now();
    const station = STATIONS[p.station] ? p.station : null;
    a.label = clip(p.label || (station ? this.name(STATIONS[station].name) : ''), 40);
    a.icon = clip(p.icon || (station ? STATIONS[station].icon : ''), 4);
    if (VALID_STATES.has(p.state)) {
      if (p.state === 'think') a.turnStart = Date.now();
      // A turn is finishing, not saying "done" again: only coming into done counts, once.
      const finished = p.state === 'done' && a.state !== 'done';
      this.setState(a, p.state, station || (p.state === 'wait' ? 'wait' : null));
      if (finished) {
        this.emit('turn', a, { duration: Date.now() - a.turnStart });
        a.turnStart = Date.now();
      }
    }
    if (p.say) this.say(a, clip(p.say, 60), 4000);
    this.changed();
  }

  // Codex CLI `notify` payload: { type: 'agent-turn-complete', 'thread-id', cwd, 'last-assistant-message' }.
  codex(p) {
    if (!p || typeof p !== 'object') return;
    const id = `codex:${clip(p['thread-id'] || p.thread_id || 'default', 80)}`;
    const cwd = typeof p.cwd === 'string' ? p.cwd.slice(0, 260) : '';
    const name = cwd ? clip(path.win32.basename(path.posix.basename(cwd)), 40) : 'Codex';
    const a = this.ensure(id, { kind: 'ai', source: 'codex', name, cwd });
    a.lastEvent = Date.now();
    if (p.type === 'agent-turn-complete') {
      this.setState(a, 'done');
      this.emit('turn', a, { duration: 0 });
    }
  }

  // ---- The user's own activity ---------------------------------------------

  // alias: the app's other name (macOS: its file name when the menu bar shows a localized one).
  setForeground(app, alias = '') {
    this.foreground = app;
    this.foregroundAlias = alias;
    this.updateUser();
  }

  setIdle(seconds) {
    this.idleSeconds = seconds;
    this.updateUser();
  }

  // Watching, listening, in a call or full screen: you count as here (and earning) while idle, up to
  // PRESENT_MAX_S without input.
  setPresent(kind, on) {
    if (this.present.has(kind) === !!on) return;
    if (on) this.present.add(kind); else this.present.delete(kind);
    this.updateUser();
  }

  setFocus(focus) {
    this.focus = focus;
    this.updateUser();
    this.changed();
  }

  updateUser() {
    const s = this.store.settings;
    const existing = this.map.get('user');
    if (!s.sources.activity) {
      if (existing) {
        this.map.delete('user');
        this.changed();
      }
      return;
    }
    // Your name: only the stock one is translated, a name you typed stays as typed (Words.userName).
    const userName = s.userName === '你' ? this.name('你') : s.userName;
    const a = existing || this.ensure('user', { kind: 'user', source: 'activity', name: userName });
    a.lastEvent = Date.now();
    if (a.name !== userName) {
      a.name = userName;
      this.changed();
    }
    const away = this.idleSeconds >= s.idleMinutes * 60 && !(this.present.size > 0 && this.idleSeconds < PRESENT_MAX_S);
    if (away) {
      if (a.state !== 'sleep') {
        a.label = this.t('離開中', 'Away');
        this.setState(a, 'sleep', 'rest');
      }
      return;
    }
    if (a.state === 'sleep') this.say(a, this.t('👋 歡迎回來！', '👋 Welcome back!'), 3000);
    if (this.focus?.phase === 'break') {
      a.label = this.t('休息中', 'Resting');
      a.icon = '☕';
      this.setState(a, 'work', 'coffee');
      return;
    }
    const station = stationForApp(this.foreground, s.appMap, this.foregroundAlias);
    if (station === 'ignore') {
      if (a.state === 'sleep') this.setState(a, 'idle');
      return;
    }
    if (station) {
      a.label = `${this.name(STATIONS[station].name)} · ${this.foreground}`;
      a.icon = STATIONS[station].icon;
      this.setState(a, 'work', station);
    } else {
      a.label = this.foreground;
      a.icon = '';
      this.setState(a, 'idle');
    }
  }

  // ---- Residents -------------------------------------------------------------
  // Characters invited to live in the room, for everyone and especially people without AI: they
  // wander between the furniture there, read, nap, play and chat, and sleep at night.

  syncResidents() {
    const list = (this.store.settings.characters.residents || []).slice(0, MAX_RESIDENTS);
    const ids = new Set(list.map((r) => `resident:${r.id}`));
    for (const a of this.map.values()) if (a.kind === 'resident' && !ids.has(a.id)) this.leave(a);
    for (const r of list) {
      const id = `resident:${r.id}`;
      const a = this.map.get(id) || this.ensure(id, { kind: 'resident', source: 'resident', name: r.name, nextAt: 0 });
      if (a.state === 'leaving') continue;
      if (a.name !== r.name) {
        a.name = r.name;
        this.changed();
      }
    }
  }

  // Stations the room has furniture for (null: any, before the room is there).
  stationsHere() {
    const { OBJECTS } = require('../shared/iso');
    const room = this.store.room;
    if (!room?.objects) return null;
    return new Set(room.objects.map((o) => OBJECTS[o.type]?.station).filter(Boolean));
  }

  live(a, now) {
    if (now < (a.nextAt || 0)) return;
    const hour = new Date(now).getHours();
    if (hour >= 23 || hour < 7) {
      a.label = this.t('睡覺中', 'Sleeping');
      a.icon = '💤';
      this.setState(a, 'sleep', 'rest');
      a.nextAt = now + 10 * 60 * 1000;
      return;
    }
    if (a.state === 'sleep') this.say(a, this.t('🌞 早安！', '🌞 Good morning!'), 3000);
    // Now and then just stand about; otherwise take up something there is furniture for.
    const here = this.stationsHere();
    const options = PASTIMES.filter((p) => !here || here.has(p.station));
    if (!options.length || Math.random() < 0.25) {
      a.label = this.t('晃晃', 'Wandering');
      a.icon = '';
      this.setState(a, 'idle');
      a.nextAt = now + (40 + Math.random() * 80) * 1000;
      return;
    }
    let roll = Math.random() * options.reduce((s, p) => s + p.w, 0);
    const p = options.find((o) => (roll -= o.w) < 0) || options[0];
    a.label = this.name(STATIONS[p.station].name);
    a.icon = STATIONS[p.station].icon;
    this.setState(a, 'work', p.station);
    if (Math.random() < 0.6) this.say(a, p.says[Math.floor(Math.random() * p.says.length)], 3000);
    a.nextAt = now + (2 + Math.random() * 4) * 60 * 1000;
  }

  // ---- Clock ---------------------------------------------------------------

  tick() {
    const now = Date.now();
    for (const a of this.map.values()) {
      if (a.kind === 'resident') {
        if (a.state !== 'leaving') this.live(a, now);
        continue;
      }
      if (a.kind === 'user') continue;
      if (a.state === 'done' && now - a.since > DONE_MS) this.setState(a, 'idle');
      if (a.state === 'idle' && now - a.since > SLEEP_AFTER_MS) this.setState(a, 'sleep', 'rest');
      if (a.state !== 'leaving' && now - a.lastEvent > STALE_MS) this.leave(a);
    }
    const user = this.map.get('user');
    if (user && user.state !== 'sleep') {
      this.activeSeconds += 1;
      if (this.activeSeconds >= 60) {
        this.activeSeconds = 0;
        this.emit('active-minute', user.state === 'work' ? user.station : null);
      }
    }
  }
}

module.exports = { Actors, PASTIMES };
