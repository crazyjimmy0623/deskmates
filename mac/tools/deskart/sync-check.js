// A PC and a Mac sharing one save, both pretend: this script plays the Windows side with the real
// src/main/sync.js, and runs `deskart-check sync` for the Mac side (DeskCore/Sync.swift).
//
//   cd sync-server && npx wrangler d1 execute deskmates-sync --local --file schema.sql && npx wrangler dev --local --port 8799 --var MIN_GAP_MS:200
//   node tools/deskart/sync-check.js [repo=..] [server=http://127.0.0.1:8799] [deskart-check=.build/debug/deskart-check]
const Module = require('module');
const { execFileSync, spawn } = require('child_process');
const http = require('http');
const fs = require('fs');
const os = require('os');
const path = require('path');

const [, , repo = '..', server = 'http://127.0.0.1:8799', checker = '.build/debug/deskart-check'] = process.argv;
let userData = '';
const load = Module._load;
Module._load = function (request, ...rest) { // the store only asks Electron where the save lives
  return request === 'electron' ? { app: { getPath: () => userData } } : load.call(this, request, ...rest);
};
const { Store } = require(path.resolve(repo, 'src/main/store.js'));
const { Sync } = require(path.resolve(repo, 'src/main/sync.js'));

let failed = 0;
const check = (name, ok, extra = '') => { if (!ok) failed++; console.log(`${ok ? '✓' : '✗'} ${name}${extra ? `  (${extra})` : ''}`); };
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const pc = () => {
  userData = fs.mkdtempSync(path.join(os.tmpdir(), 'deskmates-sync-pc-'));
  const store = new Store();
  return { store, sync: new Sync(store, { server }) };
};
// Between a computer and the server: `lose(method)` says what goes wrong with a call (null, 'before' it
// arrives, or 'after': it arrives, and the answer doesn't come back).
const between = (lose) => new Promise((ready) => {
  const s = http.createServer(async (req, res) => {
    const parts = [];
    for await (const p of req) parts.push(p);
    const how = lose(req.method);
    if (how === 'before') { res.writeHead(502).end(); return; }
    const r = await fetch(server + req.url, { method: req.method, headers: { authorization: req.headers.authorization, 'content-type': 'application/json' }, body: req.method === 'PUT' ? Buffer.concat(parts) : undefined });
    const text = await r.text();
    if (how === 'after') { res.writeHead(502).end(); return; }
    res.writeHead(r.status, { 'content-type': 'application/json' }).end(r.status === 304 ? undefined : text);
  });
  s.listen(0, '127.0.0.1', () => ready({ url: `http://127.0.0.1:${s.address().port}`, close: () => { s.closeAllConnections(); s.close(); } }));
});
// The Mac side at work while this side does something too: { said(), joined, over }.
const macAtWork = (at, ...args) => {
  const child = spawn(checker, ['sync', at, ...args]);
  let said = '';
  child.stdout.on('data', (d) => { said += d; });
  child.stderr.on('data', (d) => { said += d; });
  const over = new Promise((done) => child.on('close', done));
  const joined = (async () => { while (!said.includes('joined') && child.exitCode === null) await sleep(20); })();
  return { said: () => said.trim(), joined, over, goOn: () => child.stdin.end('\n') };
};
const mac = (...args) => execFileSync(checker, ['sync', server, ...args], { encoding: 'utf8' }).trim();

(async () => {
  // The PC starts; the Mac joins, sees the PC's save, earns, and the PC follows.
  const a = pc();
  a.store.progress.coins = 777;
  a.store.progress.owned.push('skin:cat');
  a.store.updateSettings({ userName: '甲' });
  const made = await a.sync.create();
  check('PC makes a code', made.ok === true, made.error);
  const rev = a.store.settings.sync.rev;
  const out = mac('join', a.sync.code);
  console.log(out.replace(/^/gm, '    '));
  check('Mac opens the PC\'s save', out.includes(`arrived coins=777 name=甲 cat=true mode=room rev=${rev}`));
  check('Mac uploads its change', out.includes(`uploaded coins=1234 rev=${rev + 1} status=ok`));
  await a.sync.run();
  check('PC opens the Mac\'s save', a.store.progress.coins === 1234 && a.store.settings.sync.rev === rev + 1);

  // The Mac starts; the PC joins.
  const born = mac('create');
  console.log(born.replace(/^/gm, '    '));
  const code = /code=([0-9A-Z-]+)/.exec(born)?.[1];
  const b = pc();
  await sleep(100);
  const joined = await b.sync.join(code);
  check('PC joins the Mac\'s code', joined.ok === true, joined.error);
  check('PC has the Mac\'s coins and name', b.store.progress.coins === 4321 && b.store.settings.userName === '蘋果');

  // The Mac closes with something changed: the last upload on the way out reaches the PC.
  const closed = mac('quit', code);
  console.log(closed.replace(/^/gm, '    '));
  check('Mac uploads on the way out', closed.includes('closed coins=555 rev+1'));
  await b.sync.run();
  check('PC has what the Mac closed with', b.store.progress.coins === 555);

  // Both earn, the PC gets there first: the Mac has both, puts them up, and the PC has both too.
  const show = (text) => console.log(text.replace(/^/gm, '    '));
  const B = () => b.store.progress.coins;
  const earn = async (n) => { b.store.progress.coins += n; b.store.touchProgress(); await sleep(300); return b.sync.run(); };
  let m = macAtWork(server, 'both', code);
  await m.joined;
  check('PC uploads first', (await earn(200)) === 'ok');
  await m.over; show(m.said());
  check('Mac joins the two, nothing set aside for it', m.said().includes('together coins=756 room=false aside=1 ok=true'));
  await sleep(300);
  await b.sync.run();
  check('PC has both', B() === 756, String(B()));

  // The Mac's upload arrives and its answer doesn't; then it goes on.
  let left = 0;
  const go = await between((method) => (method === 'PUT' && left++ === 0 ? 'after' : null));
  const lost = macAtWork(go.url, 'lost', code);
  await lost.over; go.close(); show(lost.said());
  check('Mac counts once what it sent without an answer', /coins=757 failed\ncoins=758 ok/.test(lost.said()));
  await sleep(300);
  await b.sync.run();
  check('and so does the PC', B() === 758, String(B()));

  // The Mac closes in the middle of an upload, the PC having got there first; and with nobody in the way.
  for (const first of [true, false]) {
    const had = B();
    m = macAtWork(server, 'part', code);
    await m.joined;
    if (first) await earn(10);
    await m.over; show(m.said());
    const want = had + 2 + (first ? 10 : 0);
    check(`Mac closed on its way out${first ? ', after the PC' : ''}: each counts once`, m.said().includes(`back coins=${want} ok=true aside=1`), `want ${want}`);
    await sleep(300);
    await b.sync.run();
    check('the PC too', B() === want, String(B()));
  }

  // Both at work for a while, on a line that loses one in five.
  const { Progress } = require(path.resolve(repo, 'src/main/progress.js'));
  const work = new Progress(b.store);
  b.sync.joined = (level) => work.joined(level);
  let seed = 99;
  const random = () => { seed = (seed * 16807) % 2147483647; return seed / 2147483647; };
  let bad = false; // once the Mac has joined
  const poor = await between(() => { const x = bad ? random() : 1; return x < 0.1 ? 'before' : x < 0.2 ? 'after' : null; });
  b.sync.server = poor.url;
  const turns = b.store.progress.stats.turns;
  m = macAtWork(poor.url, 'soak', code, '60');
  await m.joined;
  bad = true;
  for (let i = 0; i < 60; i++) { work.onTurn({ id: 'p', name: 'pc' }); await b.sync.run(); await sleep(20 + random() * 60); }
  while (!m.said().includes('resting')) await sleep(20);
  bad = false;
  for (let i = 0; i < 10; i++) { await sleep(300); if ((await b.sync.run()) === 'ok') break; }
  // One more here first, so the Mac's last upload finds the save moved on.
  work.onTurn({ id: 'p', name: 'pc' });
  check('PC uploads just before the Mac closes', (await sleep(300), await b.sync.run()) === 'ok');
  await sleep(300);
  m.goOn();
  await m.over; show(m.said());
  b.sync.server = server;
  for (let i = 0; i < 10; i++) { await sleep(300); if ((await b.sync.run()) === 'ok') break; }
  poor.close();
  const p = b.store.progress;
  const done = +/turns=(\d+)/.exec(m.said())?.[1];
  const projects = Object.values(p.days).reduce((o, d) => { for (const [k, v] of Object.entries(d.projects)) o[k] = (o[k] || 0) + v; return o; }, {});
  check('a long time of it: every job counts once', p.stats.turns === turns + 61 + done && projects.pc === 61 && projects.mac === done, `${p.stats.turns} jobs, ${JSON.stringify(projects)}`);
  check('the Mac was never at a loss', m.said().includes('aside=1 left=0'));

  console.log(failed ? `✗ ${failed} failed` : '✓ sync: a PC and a Mac share one save');
  process.exit(failed ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
