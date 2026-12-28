// The server by itself, then pretend computers running the real src/main/sync.js against it.
//
//   npx wrangler d1 execute deskmates-sync --local --file schema.sql
//   npx wrangler dev --local --port 8799 --var MIN_GAP_MS:300      (a short gap between writes, or this takes minutes)
//   node test.js [server=http://127.0.0.1:8799]
const Module = require('module');
const fs = require('fs');
const os = require('os');
const path = require('path');
const crypto = require('crypto');

const REPO = path.resolve(__dirname, '..');
const URL_ = process.argv[2] || 'http://127.0.0.1:8799';
let userData = '';
const realLoad = Module._load;
Module._load = function (request, ...rest) {
  if (request === 'electron') return { app: { getPath: () => userData } };
  return realLoad.call(this, request, ...rest);
};
const { Store } = require(`${REPO}/src/main/store.js`);
const { Sync } = require(`${REPO}/src/main/sync.js`);
const Code = require(`${REPO}/src/main/sync-code.js`);

let failed = 0;
const check = (name, ok, extra = '') => { if (!ok) failed++; console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${extra ? `  ${extra}` : ''}`); };
const GAP = 400; // a little over MIN_GAP_MS
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const call = async (method, p, body, pass) => {
  const res = await fetch(URL_ + p, { method, headers: { ...(pass ? { authorization: `Bearer ${pass}` } : {}), ...(body ? { 'content-type': 'application/json' } : {}) }, body: body ? JSON.stringify(body) : undefined });
  const text = res.status === 304 ? '' : await res.text();
  let data = null; try { data = text ? JSON.parse(text) : null; } catch { /* */ }
  return { status: res.status, data };
};
const computer = (name) => {
  userData = fs.mkdtempSync(path.join(os.tmpdir(), `deskmates-sync-${name}-`));
  const store = new Store();
  const sync = new Sync(store, { server: URL_, note: (m) => console.log(`     [${name}] ${m}`) });
  return { store, sync, dir: userData };
};
const aside = (c, name = 'before-sync') => fs.readdirSync(c.dir).filter((f) => f.startsWith(`deskmates.${name}-`)).sort().map((f) => JSON.parse(fs.readFileSync(path.join(c.dir, f), 'utf8')));

// The day's count of new saves: from the runs before this one, and from the first half of it.
const clearCount = () => require('child_process').execFileSync('npx', ['--yes', 'wrangler@4', 'd1', 'execute', 'deskmates-sync', '--local', '--command', 'DELETE FROM starts'], { cwd: `${REPO}/sync-server`, env: { ...process.env, CI: '1', WRANGLER_SEND_METRICS: 'false' }, stdio: 'ignore' });

(async () => {
  clearCount();
  // ---- the server by itself ----
  const idFor = (p) => crypto.createHash('sha256').update(`deskmates-sync-id-v1:${p}`).digest('hex').slice(0, 32);
  const pass = crypto.randomBytes(32).toString('hex');
  const id = idFor(pass);
  const other = crypto.randomBytes(32).toString('hex');
  check('health', (await call('GET', '/health')).status === 200);
  check('no pass: 403', (await call('GET', `/v1/save/${id}`)).status === 403);
  check('no save yet: 404', (await call('GET', `/v1/save/${id}`, null, pass)).status === 404);
  check('update of nothing: 404', (await call('PUT', `/v1/save/${id}`, { base: 3, data: 'QUJD' }, pass)).status === 404);
  let r = await call('PUT', `/v1/save/${id}`, { base: 0, data: 'QUJD' }, pass);
  const rev = r.data?.rev;
  check('first save: a rev from the clock', r.status === 200 && rev > 1700000000, String(rev));
  r = await call('GET', `/v1/save/${id}`, null, pass);
  check('read it back', r.status === 200 && r.data.rev === rev && r.data.data === 'QUJD');
  check('someone else\'s pass cannot read: 403', (await call('GET', `/v1/save/${id}`, null, other)).status === 403);
  check('someone else\'s pass cannot write: 403', (await call('PUT', `/v1/save/${id}`, { base: rev, data: 'WFla' }, other)).status === 403);
  check('nor start over it: 403', (await call('PUT', `/v1/save/${id}`, { base: 0, data: 'WFla' }, other)).status === 403);
  check('nothing new: 304', (await call('GET', `/v1/save/${id}?have=${rev}`, null, pass)).status === 304);
  r = await call('PUT', `/v1/save/${id}`, { base: 0, data: 'WFla' }, pass);
  check('second "first save": 409 with the first', r.status === 409 && r.data.rev === rev && r.data.data === 'QUJD');
  check('too soon: 429', (await call('PUT', `/v1/save/${id}`, { base: rev, data: 'WFla' }, pass)).status === 429);
  await sleep(GAP);
  r = await call('PUT', `/v1/save/${id}`, { base: rev, data: 'WFla' }, pass);
  check('update: rev + 1', r.status === 200 && r.data.rev === rev + 1);
  r = await call('PUT', `/v1/save/${id}`, { base: rev, data: 'QUJD' }, pass);
  check('update from an old rev: 409 with the newer', r.status === 409 && r.data.rev === rev + 1 && r.data.data === 'WFla');
  check('not base64: 400', (await call('PUT', `/v1/save/${id}`, { base: rev + 1, data: '<script>' }, pass)).status === 400);
  check('too large: 413', (await call('PUT', `/v1/save/${id}`, { base: rev + 1, data: 'A'.repeat(500 * 1024) }, pass)).status === 413);
  check('bad id: 404', (await call('GET', '/v1/save/xyz', null, pass)).status === 404);
  check('an id cannot be reserved with a pass of one\'s own: 403', (await call('PUT', `/v1/save/${crypto.randomBytes(16).toString('hex')}`, { base: 0, data: 'QUJD' }, other)).status === 403);
  check('other method: 405', (await call('DELETE', `/v1/save/${id}`, null, pass)).status === 405);
  // So many new saves a day from one address, then no more: also when they all ask at the same moment.
  const fresh = () => { const p = crypto.randomBytes(32).toString('hex'); return call('PUT', `/v1/save/${idFor(p)}`, { base: 0, data: 'QUJD' }, p).then((x) => x.status); };
  const burst = await Promise.all(Array.from({ length: 25 }, fresh));
  const started = 1 + burst.filter((x) => x === 200).length;
  check('new saves a day are counted, asked all at once', started === 10 && burst.every((x) => x === 200 || x === 429), `${started} started`);
  check('and none after', (await fresh()) === 429);
  // One home's IPv6 addresses count as one sender, however they are written.
  const { sender } = await import(`${REPO}/sync-server/src/sender.mjs`);
  check('sender: IPv4 as it is', sender('203.0.113.7') === '203.0.113.7');
  check('sender: the first half of an IPv6 address', sender('2001:db8:1:2:aaaa:bbbb:cccc:dddd') === '2001:db8:1:2' && sender('2001:db8:1:2::9') === '2001:db8:1:2');
  check('sender: written short, same home', sender('2001:db8::1') === '2001:db8:0:0' && sender('2001:db8::2') === sender('2001:0db8:0:0:5::1'));
  check('sender: written short, another home', sender('2001:db8:0:1::1') !== sender('2001:db8::1') && sender('::1') === '0:0:0:0');
  // The rest of the test needs to start saves too: yesterday's count is another row, so pretend it's another address.
  console.log('     (clearing the day\'s count for the rest)');
  clearCount();

  // ---- two computers ----
  const A = computer('A');
  const B = computer('B');
  A.store.progress.coins = 777;
  A.store.progress.owned.push('skin:cat');
  A.store.updateSettings({ userName: '甲', mode: 'room', scale: 4 });
  A.store.setRoom({ plot: 'test-room' });
  B.store.progress.coins = 5;
  B.store.updateSettings({ userName: '乙', mode: 'strip', scale: 2 });
  B.store.flush();

  const made = await A.sync.create();
  const code = A.sync.code;
  check('A makes a code', made.ok === true && /^[0-9A-Z]{5}(-[0-9A-Z]{5}){3}$/.test(code || ''), made.error || code);
  const rev0 = A.store.settings.sync?.rev;
  check('A is in step', rev0 > 0 && A.sync.status === 'ok');
  check('state for the windows carries no code', !JSON.stringify(A.sync.state).includes(code.slice(0, 5)));
  check('wrong code: not found', (await B.sync.join(Code.pretty(Code.create()))).error === '找不到這個同步碼');
  check('not a code', !!(await B.sync.join('hello')).error);
  check('B is untouched by the failed tries', B.store.settings.sync === null && B.store.progress.coins === 5);
  const joined = await B.sync.join(code.toLowerCase().replace(/-/g, ' '));
  check('B joins with the code typed loosely', joined.ok === true, joined.error || '');
  check('B has A\'s coins', B.store.progress.coins === 777);
  check('B has A\'s collection', B.store.progress.owned.includes('skin:cat'));
  check('B has A\'s name and room', B.store.settings.userName === '甲' && B.store.room?.plot === 'test-room');
  check('B keeps its own display settings', B.store.settings.mode === 'strip' && B.store.settings.scale === 2);
  check('B\'s old save was set aside', aside(B).at(-1)?.progress.coins === 5);
  check('the code is not in what travels', !JSON.stringify(A.sync.doc()).includes(A.store.settings.sync.code));
  r = await call('GET', `/v1/save/${Code.idOf(A.store.settings.sync.code)}`, null, Code.passOf(A.store.settings.sync.code));
  check('server copy is unreadable', r.status === 200 && !Buffer.from(r.data.data, 'base64').toString('latin1').includes('coins'));

  // A earns, B follows.
  await sleep(GAP);
  A.store.progress.coins = 800;
  A.store.touchProgress();
  check('A uploads the change', (await A.sync.run()) === 'ok' && A.store.settings.sync.rev === rev0 + 1);
  await B.sync.run();
  check('B follows, nothing set aside for it', B.store.progress.coins === 800 && B.store.settings.sync.rev === rev0 + 1 && aside(B).length === 1);
  await B.sync.run();
  check('nothing new: B stays', B.store.settings.sync.rev === rev0 + 1 && B.sync.status === 'ok');

  // Both earn; A gets there first; B has both and puts them up, and A has both the next time it asks.
  await sleep(GAP);
  A.store.progress.coins += 100; A.store.touchProgress();
  B.store.progress.coins += 11; B.store.touchProgress();
  await A.sync.run();
  await sleep(GAP);
  let took = null; B.sync.once('took', (t) => { took = t; });
  check('B joins the two', (await B.sync.run()) === 'ok' && B.store.progress.coins === 911 && took && !took.room && !took.late, `coins ${B.store.progress.coins}`);
  check('nothing had to be set aside', aside(B).length === 1);
  await A.sync.run();
  check('A has both', A.store.progress.coins === 911 && A.store.settings.sync.rev === rev0 + 3 && B.store.settings.sync.rev === rev0 + 3);

  // An upload whose answer is lost, and more earned since: nothing is lost, nothing counts twice.
  await sleep(GAP);
  A.store.progress.coins += 10; A.store.touchProgress();
  const realCall = A.sync.call.bind(A.sync);
  A.sync.call = async (...a) => { await realCall(...a); throw new Error('the answer got lost'); };
  check('A\'s upload seems to fail', (await A.sync.run()) === 'offline');
  A.sync.call = realCall;
  A.store.progress.coins += 10; A.store.touchProgress();
  await sleep(GAP);
  check('A carries on', (await A.sync.run()) === 'ok' && A.store.progress.coins === 931 && A.store.settings.sync.rev === rev0 + 5, `coins ${A.store.progress.coins} rev +${A.store.settings.sync.rev - rev0}`);

  // Leaving while a round is under way: the late answer must not bring the link back.
  await sleep(GAP);
  A.store.progress.coins += 10; A.store.touchProgress();
  const going = A.sync.run();
  const C = computer('C');
  check('C joins', (await C.sync.join(code)).ok === true);
  await going;
  await sleep(GAP);
  C.store.progress.coins += 10; C.store.touchProgress();
  const late = C.sync.run();
  C.sync.leave();
  check('a round finishing after leaving is dropped', (await late) === 'dropped' && C.store.settings.sync === null);

  // A newer Deskmates on the other side: leave both alone. An older one: this one's goes up, theirs is kept.
  await sleep(GAP);
  await A.sync.run();
  await B.sync.run();
  const before = B.store.progress.coins;
  A.store.data.settings.layoutVersion += 1; A.store.progress.coins = 950; A.store.touchProgress();
  await sleep(GAP);
  await A.sync.run();
  check('B sees a newer Deskmates and keeps its own', (await B.sync.run()) === 'newer' && B.store.progress.coins === before);
  check('a computer on the old version cannot join', /比較新/.test((await computer('D').sync.join(code)).error || ''));
  B.store.progress.coins = 5; B.store.touchProgress();
  await B.sync.run();
  check('the older one still does not write over the newer', B.sync.status === 'newer');
  // A (newer) meets a save written by an older Deskmates.
  const E = computer('E');
  E.store.progress.coins = 31;
  await E.sync.create();
  const F = computer('F');
  F.store.data.settings.layoutVersion += 1;
  check('a newer computer is told to wait at the door', /比較舊/.test((await F.sync.join(E.sync.code)).error || ''));
  F.store.data.settings.layoutVersion -= 1;
  await F.sync.join(E.sync.code);
  F.store.data.settings.layoutVersion += 1; F.store.progress.coins = 32; F.store.touchProgress();
  await sleep(GAP);
  E.store.progress.coins = 33; E.store.touchProgress();
  await E.sync.run();
  await sleep(GAP);
  check('newer over older: its own goes up', (await F.sync.run()) === 'ok' && F.store.progress.coins === 32);
  check('and the older one\'s is kept in a file', aside(F, 'other-computer').at(-1)?.progress.coins === 33);

  // Leaving keeps the local save.
  B.sync.leave();
  check('B leaves and keeps what it has', B.store.settings.sync === null && B.store.progress.coins === 5);

  // The save round-trips through disk with the link in it.
  A.store.flush();
  check('link is saved in the file', JSON.parse(fs.readFileSync(path.join(A.dir, 'deskmates.json'), 'utf8')).settings.sync.rev === A.store.settings.sync.rev);

  // A save too big to send.
  const G = computer('G');
  G.store.updateSettings({ userName: 'x'.repeat(400 * 1024) });
  check('too big to send: says so, no link left', (await G.sync.create()).error === '存檔太大，同步不了' && G.store.settings.sync === null);

  console.log(failed ? `\n${failed} FAILED` : '\nall passed');
  process.exit(failed ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
