// build.mjs injects the video manifest. Only MP4 URLs enter this Pages worker.
// Read at most one bounded part per pull. A cancelled seek stops further fetches.
export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const video = videos[url.pathname];
    if (!video) return env.ASSETS.fetch(request);
    if (!['GET', 'HEAD'].includes(request.method)) return new Response(null, { status: 405, headers: { Allow: 'GET, HEAD' } });
    const { size, tag, parts, step } = video;
    const headers = new Headers({
      'Content-Type': 'video/mp4', 'Accept-Ranges': 'bytes', 'ETag': tag,
      'Cache-Control': 'public, max-age=3600, no-transform', 'Access-Control-Allow-Origin': '*'
    });
    if (request.headers.get('If-None-Match') === tag) return new Response(null, { status: 304, headers });
    const range = request.headers.get('Range');
    const validator = request.headers.get('If-Range');
    const match = (!validator || validator === tag) && request.method === 'GET' && /^bytes=(\d*)-(\d*)$/i.exec(range || '');
    let start = 0, end = size - 1, status = 200;
    if (match && (match[1] || match[2])) {
      start = match[1] ? Number(match[1]) : Math.max(0, size - Number(match[2]));
      if (match[1] && match[2]) end = Math.min(end, Number(match[2]));
      if (start > end) {
        headers.set('Content-Range', 'bytes */' + size);
        return new Response(null, { status: 416, headers });
      }
      headers.set('Content-Range', 'bytes ' + start + '-' + end + '/' + size);
      status = 206;
    }
    const length = end - start + 1;
    headers.set('Content-Length', String(length));
    if (request.method === 'HEAD') return new Response(null, { status, headers });
    let index = Math.floor(start / step);
    const stream = new ReadableStream({
      async pull(controller) {
        const offset = index * step;
        const data = await env.ASSETS.fetch(new URL(parts[index++], url).href);
        if (!data.ok) throw new Error('Missing video part');
        const bytes = new Uint8Array(await data.arrayBuffer());
        if (bytes.length !== Math.min(step, size - offset)) throw new Error('Incorrect video part size');
        controller.enqueue(bytes.subarray(Math.max(0, start - offset), end - offset + 1));
        if (index * step > end) controller.close();
      }
    });
    const body = new FixedLengthStream(length);
    stream.pipeTo(body.writable).catch(() => {}); // Clients frequently cancel when seeking.
    return new Response(body.readable, { status, headers });
  }
};
