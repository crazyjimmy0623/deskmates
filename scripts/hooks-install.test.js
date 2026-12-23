'use strict';
// The Claude Code hooks, in a settings file of the test's own: put in, brought up to date, taken out, with
// everyone else's left alone; and the line itself, run with Deskmates there and closed.
// Run with: node --test scripts/hooks-install.test.js
const test = require('node:test');
const assert = require('node:assert/strict');
const { spawn } = require('node:child_process');
const fs = require('node:fs');
const http = require('node:http');
const os = require('node:os');
const path = require('node:path');

const windows = process.platform === 'win32';
const KEPT = process.env.DESKMATES_PORT;

// hooks-install with its settings in a folder of its own. No test may ever reach the real ~/.claude.
function fresh(t, { settings, port = 47999 } = {}) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'desk-claude-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  process.env.DESKMATES_PORT = String(port);
  delete require.cache[require.resolve('../src/main/hooks-install')];
  const hooks = require('../src/main/hooks-install');
  if (KEPT == null) delete process.env.DESKMATES_PORT; else process.env.DESKMATES_PORT = KEPT;
  hooks.settingsPath = path.join(dir, '.claude', 'settings.json');
  const put = (v) => {
    fs.mkdirSync(path.dirname(hooks.settingsPath), { recursive: true });
    fs.writeFileSync(hooks.settingsPath, typeof v === 'string' ? v : JSON.stringify(v));
  };
  if (settings !== undefined) put(settings);
  return {
    hooks, dir, put, url: `http://127.0.0.1:${port}/event`,
    raw: () => fs.readFileSync(hooks.settingsPath, 'utf8'),
    read: () => JSON.parse(fs.readFileSync(hooks.settingsPath, 'utf8')),
    old: { type: 'http', url: `http://127.0.0.1:${port}/event`, timeout: 2 },
  };
}
const THEIRS = { type: 'command', command: 'echo theirs' };

test('connected: one quiet hook an event; the ones around a tool never keep Claude waiting', (t) => {
  const { hooks, read } = fresh(t);
  assert.deepEqual([hooks.status().installed, hooks.status().partial], [false, false]);
  assert.equal(hooks.install().installed, true);
  assert.equal(hooks.install().installed, true, 'twice');
  const all = read().hooks;
  assert.deepEqual(Object.keys(all).sort(), [...hooks.EVENTS].sort());
  for (const [event, groups] of Object.entries(all)) {
    assert.equal(groups.length, 1, event);
    const [h] = groups[0].hooks;
    assert.equal(h.type, 'command');
    assert.equal(h.command, hooks.command(windows));
    assert.equal(!!h.async, /ToolUse|PermissionRequest/.test(event), event);
  }
});

test('the line for Windows reads the same in Git Bash and PowerShell', (t) => {
  const line = fresh(t).hooks.command(true);
  assert.match(line, /^curl\.exe -q /);
  assert.match(line, / -o NUL http:\/\/127\.0\.0\.1:47999\/event; exit 0$/);
  assert.doesNotMatch(line, /["`$|&<>\\]/, 'nothing one of them takes another way');
  assert.match(line, /'@-'/, 'a bare @ is PowerShell\'s own');
});

test('taken out: everyone else\'s stay as they were, whatever they look like', (t) => {
  const theirs = {
    model: 'opus',
    hooks: {
      PreToolUse: [{ matcher: 'Bash', hooks: [THEIRS] }, { matcher: 'odd' }, { hooks: [] }],
      Stop: [{ hooks: [{ type: 'http', url: 'http://127.0.0.1:47999/other' }, { type: 'command', command: 'curl http://127.0.0.1:47999/event' }] }],
      SomethingNew: 'not a list',
    },
  };
  const { hooks, read, put, old } = fresh(t, { settings: theirs });
  assert.equal(hooks.install().installed, true);
  assert.equal(read().hooks.PreToolUse.length, 4);
  assert.equal(hooks.uninstall().installed, false);
  assert.deepEqual(read(), theirs);
  // Ours put in someone's own group, and one from before: only those go.
  put({ hooks: { Stop: [{ matcher: 'x', hooks: [THEIRS, old, { type: 'command', command: hooks.command(windows) }] }], PreCompact: [{ hooks: [old] }] } });
  assert.equal(hooks.status().partial, true);
  hooks.uninstall();
  assert.deepEqual(read(), { hooks: { Stop: [{ matcher: 'x', hooks: [THEIRS] }] } });
});

test('nothing of ours in there: taking out writes nothing, not even a new file', (t) => {
  const { hooks } = fresh(t);
  assert.equal(hooks.uninstall().error, undefined);
  assert.ok(!fs.existsSync(path.dirname(hooks.settingsPath)));
  const other = fresh(t, { settings: '{ "model":"opus",  "hooks":{} }' });
  other.hooks.uninstall();
  assert.equal(other.raw(), '{ "model":"opus",  "hooks":{} }');
});

test('brought up to date once, where they are; what was taken out isn\'t put back', (t) => {
  const { hooks, read, put, old, raw } = fresh(t);
  assert.equal(hooks.upgrade(), 0);
  assert.ok(!fs.existsSync(hooks.settingsPath), 'nobody is connected by an upgrade');
  put({ hooks: { PreToolUse: [{ matcher: 'Edit', hooks: [THEIRS, old] }], Stop: [{ matcher: '', hooks: [old] }], SessionEnd: [{ hooks: [THEIRS] }] } });
  assert.equal(hooks.upgrade(), 2);
  const now = { type: 'command', command: hooks.command(windows) };
  assert.deepEqual(read().hooks, {
    PreToolUse: [{ matcher: 'Edit', hooks: [THEIRS, { ...now, async: true }] }],
    Stop: [{ matcher: '', hooks: [{ ...now, timeout: 5 }] }],
    SessionEnd: [{ hooks: [THEIRS] }],
  });
  const before = raw();
  assert.equal(hooks.upgrade(), 0);
  assert.equal(raw(), before);
});

test('a file that can\'t be read is never written over', (t) => {
  for (const bad of ['{ "hooks": {', '[]', '"text"', '{"hooks":[]}', '{"hooks":"no"}']) {
    const { hooks, raw, dir } = fresh(t, { settings: bad });
    for (const r of [hooks.install(), hooks.uninstall()]) assert.equal(r.error, 'read', bad);
    assert.throws(() => hooks.upgrade(), undefined, bad);
    assert.equal(hooks.status().installed, false);
    assert.equal(raw(), bad);
    assert.deepEqual(fs.readdirSync(path.join(dir, '.claude')), ['settings.json'], 'nothing left beside it');
  }
  // A folder where the file should be: neither.
  const { hooks } = fresh(t);
  fs.mkdirSync(hooks.settingsPath, { recursive: true });
  assert.equal(hooks.install().error, 'read');
  // An event that isn't a list: ours can't go in, and nothing is changed.
  const odd = fresh(t, { settings: '{"hooks":{"Stop":{"a":1}}}' });
  assert.equal(odd.hooks.install().error, 'read');
  assert.equal(odd.raw(), '{"hooks":{"Stop":{"a":1}}}');
});

test('the first copy kept is the user\'s own; Notepad\'s mark and a linked file are fine', (t) => {
  const mine = '\uFEFF{"model":"opus"}';
  const { hooks, read, dir } = fresh(t, { settings: mine });
  assert.equal(hooks.install().installed, true);
  assert.equal(fs.readFileSync(`${hooks.settingsPath}.bak-deskmates`, 'utf8'), mine);
  hooks.uninstall();
  assert.deepEqual(read(), { model: 'opus' });
  assert.equal(fs.readFileSync(`${hooks.settingsPath}.bak-deskmates`, 'utf8'), mine);
  if (windows) return; // links need rights there
  const real = path.join(dir, 'dotfiles.json');
  fs.renameSync(hooks.settingsPath, real);
  fs.chmodSync(real, 0o600);
  fs.symlinkSync(real, hooks.settingsPath);
  assert.equal(hooks.install().installed, true);
  assert.ok(fs.lstatSync(hooks.settingsPath).isSymbolicLink());
  assert.equal(fs.statSync(real).mode & 0o777, 0o600);
});

// The line itself, in the shells Claude Code uses: sh, or Git Bash and PowerShell on Windows.
const BASH = [process.env.CLAUDE_CODE_GIT_BASH_PATH, 'C:\\Program Files\\Git\\bin\\bash.exe'].find((p) => p && fs.existsSync(p));
const SHELLS = windows
  ? [['powershell.exe', ['-NoProfile', '-NonInteractive', '-Command']], ...(BASH ? [[BASH, ['-c']]] : [])]
  : [['/bin/sh', ['-c']]];
const input = JSON.stringify({ hook_event_name: 'PreToolUse', cwd: '中文', tool_input: { command: 'echo "a" & %PATH% $HOME `x` \'q\'\n' } });
function run([shell, args], line) {
  const proc = spawn(shell, [...args, line], { windowsHide: true });
  let said = '';
  proc.stdout.on('data', (b) => { said += b; });
  proc.stderr.on('data', (b) => { said += b; });
  proc.stdin.on('error', () => {});
  proc.stdin.end(input);
  return new Promise((ok, no) => { proc.once('error', no); proc.once('close', (code) => ok({ code, said })); });
}

test('the line: hands over the event as it is, says nothing, and ends well with Deskmates closed or stuck', async (t) => {
  const got = [];
  let answer = true;
  const server = http.createServer((req, res) => {
    const parts = [];
    req.on('data', (b) => parts.push(b));
    req.on('end', () => { got.push([req.url, req.headers['content-type'], Buffer.concat(parts).toString('utf8')]); if (answer) res.end('not for Claude'); });
  });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  const { hooks } = fresh(t, { port: server.address().port });
  const line = hooks.command(windows);
  for (const shell of SHELLS) {
    answer = true;
    assert.deepEqual(await run(shell, line), { code: 0, said: '' });
    assert.deepEqual(got.pop(), ['/event', 'application/json', input]);
    answer = false;
    assert.deepEqual(await run(shell, line), { code: 0, said: '' }, 'no answer');
  }
  server.closeAllConnections();
  await new Promise((r) => server.close(r));
  for (const shell of SHELLS) assert.deepEqual(await run(shell, line), { code: 0, said: '' }, 'closed');
});
