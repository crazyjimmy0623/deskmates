// Serve only the Deskmates subtree. Do not forward studio cookies or credentials.
const prefix = '/deskmates';
const pages = 'https://deskmates-c3m.pages.dev';

export default {
  async fetch(request) {
    const url = new URL(request.url);
    const path = url.pathname.slice(prefix.length);
    if (url.hostname !== 'sunscargames.com' || !url.pathname.startsWith(prefix) || (path && !path.startsWith('/'))) {
      return new Response('Not found', { status: 404 });
    }
    if (!['GET', 'HEAD'].includes(request.method)) {
      return new Response(null, { status: 405, headers: { Allow: 'GET, HEAD' } });
    }
    if (!path || path === '/zh') {
      url.pathname += '/';
      return Response.redirect(url.href, 308);
    }
    const headers = new Headers();
    for (const key of ['accept', 'range', 'if-range', 'if-none-match', 'if-modified-since']) {
      if (request.headers.has(key)) headers.set(key, request.headers.get(key));
    }
    const upstream = new URL(pages);
    upstream.pathname = path;
    upstream.search = url.search;
    const res = await fetch(upstream, { method: request.method, headers, redirect: 'manual' });
    const out = new Response(res.body, res);
    out.headers.delete('set-cookie');
    if (out.headers.has('location')) {
      const to = new URL(out.headers.get('location'), upstream);
      if (to.origin !== pages) return new Response(null, { status: 502 });
      out.headers.set('location', url.origin + prefix + to.pathname + to.search + to.hash);
    }
    return out;
  }
};
