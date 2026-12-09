// Local HTTP endpoint: Claude Code hooks (/event), a generic API (/api/event), a Codex adapter (/codex)
// and, for the macOS island app, read-only GETs under /api/island.
// Binds to 127.0.0.1 only and always answers with an empty 204, so a hook response can never steer Claude.
const http = require('http');

const MAX_BODY = 20 * 1024 * 1024;

// gets: GET path -> async (query) => { type, body } | null (null = 404). Same browser rule as POSTs.
// calls: POST path -> async (json) => { type, body } — a POST that answers (the island app's buttons).
function startServer(port, routes, gets = {}, calls = {}) {
  const server = http.createServer((req, res) => {
    if (req.method === 'GET' && req.url === '/health') {
      res.writeHead(200, { 'Content-Type': 'text/plain' }).end('ok');
      return;
    }
    // A browser always says where a request comes from; hooks, curl and Codex never do. Without this
    // any web page could post here (a no-cors fetch needs no preflight) and drive the characters.
    if (req.headers.origin || req.headers['sec-fetch-site']) {
      res.writeHead(403).end();
      return;
    }
    if (req.method === 'GET') {
      let url;
      try { url = new URL(req.url, 'http://127.0.0.1'); } catch { url = null; }
      const get = url && gets[url.pathname];
      if (!get) {
        res.writeHead(404).end();
        return;
      }
      Promise.resolve()
        .then(() => get(url.searchParams))
        .then((out) => {
          if (!out) res.writeHead(404).end();
          else res.writeHead(200, { 'Content-Type': out.type, 'Cache-Control': 'no-store' }).end(out.body);
        })
        .catch(() => res.writeHead(500).end());
      return;
    }
    const call = req.method === 'POST' && calls[req.url];
    if (call) {
      const parts = [];
      let n = 0;
      req.on('data', (c) => { n += c.length; if (n <= MAX_BODY) parts.push(c); });
      req.on('end', () => {
        let body;
        try { body = JSON.parse(Buffer.concat(parts).toString('utf8') || '{}'); } catch { body = null; }
        if (n > MAX_BODY || !body) { res.writeHead(400).end(); return; }
        Promise.resolve()
          .then(() => call(body))
          .then((out) => {
            if (!out) res.writeHead(404).end();
            else res.writeHead(200, { 'Content-Type': out.type, 'Cache-Control': 'no-store' }).end(out.body);
          })
          .catch(() => res.writeHead(500).end());
      });
      return;
    }
    const handler = req.method === 'POST' && routes[req.url];
    if (!handler) {
      res.writeHead(404).end();
      return;
    }
    const chunks = [];
    let size = 0;
    req.on('data', (c) => {
      size += c.length;
      if (size <= MAX_BODY) chunks.push(c);
    });
    req.on('end', () => {
      // The handler runs before the answer goes out: while the sender's connection is still open it can
      // be told apart in the TCP table (session-window.js), so a click on its row finds its window.
      if (size <= MAX_BODY) {
        try {
          handler(JSON.parse(Buffer.concat(chunks).toString('utf8')), { port: req.socket.remotePort, serverPort: port });
        } catch {
          // Malformed payloads are ignored; Deskmates must never get in the way.
        }
      }
      res.writeHead(204).end();
    });
  });
  server.on('error', (err) => {
    console.error(`[deskmates] server error: ${err.message}`);
    if (err.code === 'EADDRINUSE') startServer.onBusy?.(err);
  });
  server.listen(port, '127.0.0.1', () => console.log(`[deskmates] listening on http://127.0.0.1:${port}`));
  return server;
}

module.exports = { startServer };
