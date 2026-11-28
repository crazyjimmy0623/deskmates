// A PC and a Mac sharing one save, both pretend: this script plays the Windows side with the real
// src/main/sync.js, and runs `deskart-check sync` for the Mac side (DeskCore/Sync.swift).
//
//   cd sync-server && npx wrangler d1 execute deskmates-sync --local --file schema.sql && npx wrangler dev --local --port 8799
//   node tools/deskart/sync-check.js [repo=..] [server=http://127.0.0.1:8799] [deskart-check=.build/debug/deskart-check]
const Module = require('module');
const { execFileSync, spawn } = require('child_process');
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

  // Both change, the PC gets there first: the Mac takes the PC's and keeps its own in a file.
  const child = spawn(checker, ['sync', server, 'lose', code]);
  let said = '';
  child.stdout.on('data', (d) => { said += d; });
  const over = new Promise((done) => child.on('close', done));
  while (!said.includes('joined') && child.exitCode === null) await sleep(100);
  await sleep(3200);
  b.store.progress.coins = 700; b.store.touchProgress();
  check('PC uploads first', (await b.sync.run()) === 'ok');
  await over;
  console.log(said.trim().replace(/^/gm, '    '));
  check('Mac gives way and sets its own aside', said.includes('gave way coins=700 losing=true aside=2 asideCoins=1 ok=true'));

  console.log(failed ? `✗ ${failed} failed` : '✓ sync: a PC and a Mac share one save');
  process.exit(failed ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
