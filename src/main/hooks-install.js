// Adds or removes the Deskmates hooks in ~/.claude/settings.json. Ours are known by exactly what we write
// there; everyone else's are left as they are, and a file we can't read is never written over.
//
// Each hook hands the event's JSON to our local server with curl and always ends well. Before 0.1.15 they
// were Claude Code's own http hooks, but one that can't connect counts as failed: a red line at every tool
// use while Deskmates is closed (https://code.claude.com/docs/en/hooks#http-response-handling).
// The macOS app does the same in Swift (mac/Sources/Deskmates/Card/Settings.swift, ClaudeHook).
const fs = require('fs');
const os = require('os');
const path = require('path');

const PORT = Number(process.env.DESKMATES_PORT) || 47321;
const URL = `http://127.0.0.1:${PORT}/event`;
const EVENTS = [
  'SessionStart', 'SessionEnd', 'UserPromptSubmit',
  'PreToolUse', 'PostToolUse', 'PostToolUseFailure', 'PermissionRequest',
  'Notification', 'Stop', 'StopFailure', 'SubagentStart', 'SubagentStop', 'PreCompact',
];

// Claude Code on Windows gives this line to Git Bash, or to PowerShell where there is no Git: it has to read
// the same in both. So curl.exe (curl alone is another command in Windows PowerShell), single quotes (a bare
// @ means something there), and "; exit 0" rather than || or a redirect. The answer is dropped: what a hook
// prints can end up in front of Claude. Should this line ever change, isOurs has to know the old one too.
const command = (windows) => `${windows ? 'curl.exe' : 'curl'} -q -s --noproxy 127.0.0.1 --connect-timeout 0.3 -m 1`
  + ` -H 'Content-Type: application/json' --data-binary '@-' -o ${windows ? 'NUL' : '/dev/null'} ${URL}; exit 0`;
const COMMAND = command(process.platform === 'win32');

// The ones around every tool use run in the background: starting a shell on Windows takes a while, and a
// closed port isn't refused there but waited for. It also means none of ours can ever hold up or block a tool.
// The rest come about once a turn, and are waited for: Claude Code ends background hooks when it quits.
const BACKGROUND = new Set(['PreToolUse', 'PostToolUse', 'PostToolUseFailure', 'PermissionRequest']);
const hookFor = (event) => ({ type: 'command', command: COMMAND, ...(BACKGROUND.has(event) ? { async: true } : { timeout: 5 }) });

const isOld = (h) => h?.type === 'http' && h.url === URL;
const isOurs = (h) => isOld(h) || h?.command === COMMAND;
const isObject = (v) => !!v && typeof v === 'object' && !Array.isArray(v);

function read() {
  let file = api.settingsPath;
  let raw = '';
  try {
    file = fs.realpathSync(file); // kept elsewhere and linked here (dotfiles): the real one is changed, the link stays
    raw = fs.readFileSync(file, 'utf8');
  } catch (err) {
    if (err.code !== 'ENOENT') throw err;
  }
  const text = raw.trim(); // (a byte order mark goes too: Notepad puts one)
  const settings = text ? JSON.parse(text) : {};
  if (!isObject(settings) || (settings.hooks != null && !isObject(settings.hooks))) throw new Error('not the settings we know');
  return { file, raw, settings };
}

function write({ file, raw, settings }) {
  if (settings.hooks && !Object.keys(settings.hooks).length) delete settings.hooks;
  fs.mkdirSync(path.dirname(file), { recursive: true });
  // The first time we change it, keep the user's own copy (not one that already has our hooks in it).
  const backup = `${api.settingsPath}.bak-deskmates`;
  if (raw && !raw.includes(URL) && !fs.existsSync(backup)) fs.copyFileSync(file, backup);
  const tmp = `${file}.deskmates-tmp`;
  try {
    fs.writeFileSync(tmp, JSON.stringify(settings, null, 2) + '\n', { mode: raw ? fs.statSync(file).mode : 0o600 });
    fs.renameSync(tmp, file);
  } catch (err) {
    fs.rmSync(tmp, { force: true });
    throw err;
  }
}

// Every hook of ours becomes what `turn` gives (none: it goes, and the group with it when nothing else is in
// there). Returns how many there were.
function rewrite(settings, turn) {
  let count = 0;
  for (const [event, groups] of Object.entries(settings.hooks || {})) {
    if (!Array.isArray(groups) || !groups.some((g) => Array.isArray(g?.hooks) && g.hooks.some(isOurs))) continue;
    const kept = groups.flatMap((g) => {
      if (!Array.isArray(g?.hooks) || !g.hooks.some(isOurs)) return [g];
      const hooks = g.hooks.flatMap((h) => {
        if (!isOurs(h)) return [h];
        count++;
        return turn(event, h);
      });
      return hooks.length ? [{ ...g, hooks }] : [];
    });
    if (kept.length) settings.hooks[event] = kept;
    else delete settings.hooks[event];
  }
  return count;
}

// error: 'read' (nothing was changed) or 'write'.
function set(on) {
  let found;
  try {
    found = read();
    if (on && EVENTS.some((e) => found.settings.hooks?.[e] != null && !Array.isArray(found.settings.hooks[e]))) throw new Error('an event that is not a list');
  } catch (err) {
    return { ...status(), error: 'read', detail: err.message };
  }
  try {
    const { settings } = found;
    const had = rewrite(settings, () => []);
    if (on) {
      settings.hooks ??= {};
      for (const event of EVENTS) (settings.hooks[event] ??= []).push({ matcher: '', hooks: [hookFor(event)] });
    }
    if (on || had) write(found);
  } catch (err) {
    return { ...status(), error: 'write', detail: err.message };
  }
  return status();
}

// Installs from before 0.1.15: each http hook of ours becomes the quiet one, where it is. An event whose hook
// was taken out stays without, and nothing is connected that wasn't.
function upgrade() {
  const found = read();
  let count = 0;
  rewrite(found.settings, (event, h) => {
    if (!isOld(h)) return [h];
    count++;
    return [hookFor(event)];
  });
  if (count) write(found);
  return count;
}

function status() {
  const { settingsPath } = api;
  try {
    const { settings } = read();
    const installed = EVENTS.filter((e) => Array.isArray(settings.hooks?.[e]) && settings.hooks[e].some((g) => Array.isArray(g?.hooks) && g.hooks.some(isOurs)));
    return { installed: installed.length === EVENTS.length, partial: installed.length > 0 && installed.length < EVENTS.length, settingsPath };
  } catch (err) {
    return { installed: false, partial: false, error: err.message, settingsPath };
  }
}

const api = module.exports = {
  install: () => set(true),
  uninstall: () => set(false),
  upgrade,
  status,
  command,
  EVENTS,
  settingsPath: path.join(os.homedir(), '.claude', 'settings.json'),
};
