// An AI that finished a long turn, or waits for you, is said on the island's opened card: the rules and the
// words of the Mac's mac/tools/claude-hooks/claude-status.sh (its last block), for every agent whose hooks
// reach us. Kept here per session, apart from the characters (actors.js): those go by more events than
// these, and nod off by themselves.
const fs = require('fs');
const path = require('path');
const { clip } = require('./summarize');

const LONG_MS = 30 * 1000; // a shorter turn: you are most likely still looking at it
const MAX_SESSIONS = 100; // ones that never said goodbye; past this the one quiet the longest is forgotten

// What a hook makes of its session: 'working', 'waiting', 'done', or '' for nothing new.
function stateAfter(ev, was, claude) {
  switch (ev.event) {
    case 'UserPromptSubmit': case 'PostToolUse': case 'PostToolUseFailure': return 'working';
    // (Another tool starting while one waits for you is no answer.)
    case 'PreToolUse': return was === 'waiting' ? '' : 'working';
    // Claude Code asks once more in a Notification, in its own words, and only when you haven't answered by
    // then: that is the one said, as on the Mac. The others have just the request.
    case 'PermissionRequest': return claude ? '' : 'waiting';
    case 'Notification':
      return ev.notificationType === 'permission_prompt' || ev.notificationType === 'elicitation_dialog'
        || (!ev.notificationType && /permission/i.test(ev.message)) ? 'waiting' : '';
    case 'Stop': case 'StopFailure': case 'Interrupt': return 'done';
    default: return '';
  }
}

// What a Claude session is called: its own name, else the title Claude gave it, the last of each in its
// transcript (claude-status.sh transcript_title). '' when there is none. Read a piece at a time: they get long.
async function sessionTitle(file) {
  // The path comes from whoever posted the event: a transcript on this computer, nothing on the network.
  if (typeof file !== 'string' || !path.isAbsolute(file) || /^[\\/]{2}/.test(file) || !/\.jsonl$/i.test(file)) return '';
  const found = {};
  const scan = (buf) => {
    for (const [type, field] of [['agent-name', 'agentName'], ['ai-title', 'aiTitle']]) {
      for (let at = buf.lastIndexOf(`"${type}"`); at >= 0; at = at > 0 ? buf.lastIndexOf(`"${type}"`, at - 1) : -1) {
        const end = buf.indexOf(10, at);
        try {
          const line = JSON.parse(buf.toString('utf8', buf.lastIndexOf(10, at) + 1, end < 0 ? buf.length : end));
          const text = line.type === type ? clip(line[field], 80) : '';
          if (text) { found[type] = text; break; }
        } catch { /* half a line, still being written */ }
      }
    }
  };
  try {
    let rest = Buffer.alloc(0);
    for await (const chunk of fs.createReadStream(file, { highWaterMark: 1 << 20 })) {
      const buf = Buffer.concat([rest, chunk]);
      const whole = buf.lastIndexOf(10) + 1;
      scan(buf.subarray(0, whole));
      rest = buf.subarray(whole);
    }
    scan(rest);
  } catch { /* no such transcript: the prompt or the folder names it */ }
  return found['agent-name'] || found['ai-title'] || '';
}

class SessionNotices {
  // L(zh, en): the words in the app's language. say(text): the card opens with it.
  constructor({ L, say, now = Date.now, title = sessionTitle }) {
    Object.assign(this, { L, say, now, title });
    this.sessions = new Map(); // id -> { state, since, name }, the one heard from last at the end
  }

  // ev: a hook as summarize() gives it. failed: the turn ended in an error, which is no "done" (Claude Code
  // has an event of its own for that, StopFailure).
  async hook(id, ev, { claude = false, transcript = '', failed = false } = {}) {
    const s = this.sessions.get(id) || { state: '', since: 0, name: '' };
    this.sessions.delete(id);
    if (ev.event === 'SessionEnd') return;
    this.sessions.set(id, s);
    if (this.sessions.size > MAX_SESSIONS) this.sessions.delete(this.sessions.keys().next().value);
    if (ev.title) s.name = ev.title;
    const state = stateAfter(ev, s.state, claude);
    if (!state) return;
    const now = this.now();
    // Only coming into a state says something, so each wait and each finish is said once. (Asked anew while
    // it still counts as working: the turn before was cut off with Esc, which Claude Code tells nobody.)
    if (state === s.state) { if (ev.title) s.since = now; return; }
    const long = s.state === 'working' && now - s.since >= LONG_MS;
    s.state = state;
    s.since = now;
    if (state !== 'waiting' && !(ev.event === 'Stop' && long && !failed)) return;
    const name = clip((transcript && await this.title(transcript)) || s.name || ev.project, 40); // room for the rest
    if (state === 'done') return this.say(this.L(`${name} 做完了！`, `${name} is done!`));
    const asks = ev.message || [ev.tool, ev.detail].filter(Boolean).join(' · ');
    this.say(asks ? this.L(`${name}：${asks}`, `${name}: ${asks}`) : this.L(`${name} 在等你`, `${name} is waiting for you`));
  }
}

module.exports = { SessionNotices, sessionTitle };
