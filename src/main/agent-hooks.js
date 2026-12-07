// Connects Codex and Antigravity (Gemini) to Deskmates: adds or removes our lifecycle hooks in their
// config, leaving everyone else's hooks alone. Each hook pipes the event JSON to our local server with
// curl (built into Windows 10 and later), so nothing extra has to be installed. "@-" is quoted so the same
// line works whether the agent runs it through cmd, PowerShell or a POSIX shell. When Deskmates is not
// running curl fails quietly and the agent carries on.
// The macOS app does the same in Swift (mac/Sources/Deskmates/Card/AgentHooks.swift).
const fs = require('fs');
const os = require('os');
const path = require('path');

const PORT = Number(process.env.DESKMATES_PORT) || 47321;
const BASE = `http://127.0.0.1:${PORT}/agent/`;
const CURL = process.platform === 'win32' ? 'curl.exe' : 'curl';

// Which events each agent sends, and where its hooks live.
const AGENTS = {
  codex: {
    file: path.join(os.homedir(), '.codex', 'hooks.json'),
    events: ['SessionStart', 'UserPromptSubmit', 'PreToolUse', 'PostToolUse', 'PermissionRequest', 'Stop', 'Interrupt', 'SessionEnd'],
  },
  agy: {
    file: path.join(os.homedir(), '.gemini', 'config', 'hooks.json'),
    events: ['SessionStart', 'PreInvocation', 'PreToolUse', 'PostToolUse', 'Stop'],
  },
};

const command = (agent, event) =>
  `${CURL} -s --connect-timeout 1 -m 2 -H "Content-Type: application/json" --data-binary "@-" ${BASE}${agent}/${event}`;
const isOurs = (h) => typeof h?.command === 'string' && h.command.includes(BASE);

function read(file) {
  const raw = fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : '';
  return { raw, data: raw.trim() ? JSON.parse(raw) : {} };
}

// The first time we change a file, keep the user's own copy (not one that already has our hooks in it).
function write(file, raw, data) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  const backup = `${file}.deskmates-backup`;
  if (raw && !raw.includes(BASE) && !fs.existsSync(backup)) fs.writeFileSync(backup, raw);
  const tmp = `${file}.deskmates-tmp`;
  fs.writeFileSync(tmp, JSON.stringify(data, null, 2) + '\n');
  fs.renameSync(tmp, file);
}

// Codex: { hooks: { Event: [ { hooks: [ {type, command, timeout} ] } ] } }, like Claude Code's.
function applyCodex(data, on) {
  const hooks = data.hooks && typeof data.hooks === 'object' ? data.hooks : {};
  for (const event of AGENTS.codex.events) {
    const groups = (Array.isArray(hooks[event]) ? hooks[event] : [])
      .map((g) => (Array.isArray(g?.hooks) ? { ...g, hooks: g.hooks.filter((h) => !isOurs(h)) } : g))
      .filter((g) => !Array.isArray(g?.hooks) || g.hooks.length > 0);
    if (on) groups.push({ hooks: [{ type: 'command', command: command('codex', event), timeout: 3 }] });
    if (groups.length) hooks[event] = groups;
    else delete hooks[event];
  }
  if (Object.keys(hooks).length) data.hooks = hooks;
  else delete data.hooks;
}

// Antigravity keeps each tool's hooks in a group of its own; ours is the "deskmates" group.
function applyAgy(data, on) {
  delete data.deskmates;
  if (!on) return;
  const group = {};
  for (const event of AGENTS.agy.events) {
    const handler = { type: 'command', command: command('agy', event) };
    group[event] = event === 'PreToolUse' || event === 'PostToolUse' ? [{ matcher: '.*', hooks: [handler] }] : [handler];
  }
  data.deskmates = group;
}

function status(agent) {
  const { file, events } = AGENTS[agent];
  try {
    const { data } = read(file);
    let count;
    if (agent === 'codex') {
      count = events.filter((e) => (data.hooks?.[e] ?? []).some((g) => (g?.hooks ?? []).some(isOurs))).length;
    } else {
      count = events.filter((e) => JSON.stringify(data.deskmates?.[e] ?? []).includes(BASE)).length;
    }
    return { installed: count === events.length, partial: count > 0 && count < events.length, file };
  } catch (err) {
    return { installed: false, partial: false, error: err.message, file };
  }
}

function set(agent, on) {
  if (!AGENTS[agent]) return { installed: false, error: `unknown agent ${agent}` };
  const { file } = AGENTS[agent];
  try {
    const { raw, data } = read(file);
    (agent === 'codex' ? applyCodex : applyAgy)(data, on);
    write(file, raw, data);
  } catch (err) {
    return { installed: false, partial: false, error: err.message, file };
  }
  return status(agent);
}

const statusAll = () => Object.fromEntries(Object.keys(AGENTS).map((a) => [a, status(a)]));

module.exports = { AGENTS, set, status, statusAll };
