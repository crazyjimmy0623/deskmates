// The Deskmates sync server: one small Cloudflare Worker and one D1 table.
//
// It keeps one save per sync code and never sees what is in it. A sync code is made on the
// player's own computer; from it the apps work out three things (src/main/sync-code.js):
//   - a pass, which has to come with every request and is never kept here,
//   - an id, which names the save here and is a hash of the pass, and
//   - a key, which never leaves the computer and which the save is locked with (AES-GCM).
// So a row here is an id, a number and a blob nobody but the code's owner can read; and knowing
// an id (from a log, say) is not enough to read, replace or reserve it: the pass has to hash to it.
//
//   GET /v1/save/<id>[?have=<rev>]     200 { rev, data } | 304 (still at <rev>) | 404 (no such save)
//   PUT /v1/save/<id>  { base, data }  200 { rev }       | 409 { rev, data } (someone saved since <base>)
//   both with  Authorization: Bearer <pass>              | 403 (the pass does not hash to <id>)
//
// `base` is the rev the sender last saw (0 for a save that doesn't exist yet): two computers that
// both changed something can't silently overwrite each other; the second one is handed the newer save.
// A rev only ever goes up, also across a save being forgotten and made again (it starts at the clock).

import { sender } from './sender.mjs';

const MAX_DATA = 400 * 1024; // characters of base64: a save is around 10 KB, hand-drawn characters add some
const MIN_GAP = 20000; // ms between two writes to one save (MIN_GAP_MS overrides, for tests); the apps wait minutes
const NEW_PER_DAY = 10; // new saves one address may start in a day
const KEEP_DAYS = 365; // a save nobody touched for this long is forgotten

// How many rows a write touched (`changes`; `rows_written` where a D1 doesn't say).
const wrote = (result) => (result.meta.changes ?? result.meta.rows_written ?? 0) > 0;

const json = (status, body) => new Response(body === undefined ? null : JSON.stringify(body), {
  status,
  headers: body === undefined ? {} : { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' },
});

async function sha256(text) {
  const bytes = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return [...new Uint8Array(bytes)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

// The body as text, or null once it is longer than `cap` bytes (the rest is not read).
async function readUpTo(request, cap) {
  if (Number(request.headers.get('content-length')) > cap || !request.body) return request.body ? null : '';
  const reader = request.body.getReader();
  const parts = [];
  let size = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.byteLength;
    if (size > cap) { await reader.cancel(); return null; }
    parts.push(value);
  }
  const all = new Uint8Array(size);
  let at = 0;
  for (const p of parts) { all.set(p, at); at += p.byteLength; }
  return new TextDecoder().decode(all);
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname === '/health') return json(200, { ok: true });
    const m = /^\/v1\/save\/([0-9a-f]{32})$/.exec(url.pathname);
    if (!m) return json(404, { error: 'not found' });
    const id = m[1];
    const pass = /^Bearer ([0-9a-f]{64})$/.exec(request.headers.get('authorization') || '')?.[1];
    if (!pass) return json(403, { error: 'no pass' });
    if ((await sha256(`deskmates-sync-id-v1:${pass}`)).slice(0, 32) !== id) return json(403, { error: 'wrong pass' });
    const gap = Number(env.MIN_GAP_MS) || MIN_GAP;

    if (request.method === 'GET') {
      const row = await env.DB.prepare('SELECT rev, data FROM saves WHERE id = ?').bind(id).first();
      if (!row) return json(404, { error: 'no save' });
      if (url.searchParams.get('have') === String(row.rev)) return json(304);
      return json(200, { rev: row.rev, data: row.data });
    }

    if (request.method === 'PUT') {
      const text = await readUpTo(request, MAX_DATA * 2); // room for the wrapping, and for a client that writes / as \/
      if (text === null) return json(413, { error: 'too large' });
      let body;
      try { body = JSON.parse(text); } catch { return json(400, { error: 'bad json' }); }
      const { base, data } = body || {};
      if (!Number.isSafeInteger(base) || base < 0 || typeof data !== 'string' || !data || !/^[A-Za-z0-9+/]+={0,2}$/.test(data)) {
        return json(400, { error: 'bad save' });
      }
      if (data.length > MAX_DATA) return json(413, { error: 'too large' });
      const now = Date.now(); // read after the body: a request that takes its time is not counted as an early one

      const row = await env.DB.prepare('SELECT rev, data, at FROM saves WHERE id = ?').bind(id).first();
      if (!row) {
        if (base !== 0) return json(404, { error: 'no save' });
        // A new save: so many a day from one address, counted without keeping the address itself.
        // Once the count is full nothing more is written for that address today (the look first), and
        // several asking at the same moment cannot all slip under it (the count goes up only while below).
        const who = await sha256(`${new Date(now).toISOString().slice(0, 10)}|${sender(request.headers.get('cf-connecting-ip') || '')}`);
        const seen = await env.DB.prepare('SELECT n FROM starts WHERE who = ?').bind(who).first();
        if (seen && seen.n >= NEW_PER_DAY) return json(429, { error: 'too many new saves today' });
        const counted = await env.DB.prepare('INSERT INTO starts (who, n, at) VALUES (?, 1, ?) ON CONFLICT(who) DO UPDATE SET n = n + 1 WHERE n < ?').bind(who, now, NEW_PER_DAY).run();
        if (!wrote(counted)) return json(429, { error: 'too many new saves today' });
        const rev = Math.floor(now / 1000); // never a number an earlier save under this id has had
        const made = await env.DB.prepare('INSERT INTO saves (id, rev, data, at) VALUES (?, ?, ?, ?) ON CONFLICT(id) DO NOTHING').bind(id, rev, data, now).run();
        if (wrote(made)) return json(200, { rev });
        const first = await env.DB.prepare('SELECT rev, data FROM saves WHERE id = ?').bind(id).first(); // another computer got there first
        return first ? json(409, { rev: first.rev, data: first.data }) : json(404, { error: 'no save' });
      }
      if (row.rev !== base) return json(409, { rev: row.rev, data: row.data });
      if (now - row.at < gap) return json(429, { error: 'too soon' });
      // Only if nobody else saved in between: the rev in the WHERE makes the check and the write one step.
      const done = await env.DB.prepare('UPDATE saves SET rev = rev + 1, data = ?, at = ? WHERE id = ? AND rev = ?').bind(data, now, id, base).run();
      if (wrote(done)) return json(200, { rev: base + 1 });
      const cur = await env.DB.prepare('SELECT rev, data FROM saves WHERE id = ?').bind(id).first();
      return cur ? json(409, { rev: cur.rev, data: cur.data }) : json(404, { error: 'no save' });
    }

    return json(405, { error: 'GET or PUT' });
  },

  // Once a day: forget saves nobody has touched for a year, and yesterday's counts.
  async scheduled(event, env) {
    const now = Date.now();
    await env.DB.batch([
      env.DB.prepare('DELETE FROM saves WHERE at < ?').bind(now - KEEP_DAYS * 86400000),
      env.DB.prepare('DELETE FROM starts WHERE at < ?').bind(now - 2 * 86400000),
    ]);
  },
};
