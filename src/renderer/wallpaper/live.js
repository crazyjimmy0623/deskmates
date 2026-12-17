// A video wallpaper that answers the mouse (the Mac's LiveWallpaper.swift), drawn with WebGL2 at 30
// frames a second. It needs <name>.depth.png beside the video (near = white; made on import):
// - parallax: near things move further than far ones, against the mouse; it sways by itself too
// - the camera drifts and slowly zooms in and out
// - a click on the bare desktop starts a ripple there
// - a faint warm glow round the cursor (shows on dark pictures)
// <name>.live.json tunes it: {"parallax":0.025,"focus":0.5,"glow":0.1,"ripple":1,"drift":1}.
// The window gets no mouse input (it sits behind the icons): the main process tells it where the
// cursor is (wall.pointer) and where the desktop was clicked (wall.ripple).
(function () {
  const VERT = `#version 300 es
  out vec2 uv0;
  void main() {
    vec2 p = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2));
    uv0 = vec2(p.x, 1.0 - p.y);
    gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
  }`;
  // a: fill.xy cam.xy   b: zoom focus glow aspect   c: par.xy mouse.xy   d: ripple count
  const FRAG = `#version 300 es
  precision highp float;
  uniform sampler2D vid;
  uniform sampler2D dep;
  uniform vec4 a, b, c, d;
  uniform vec4 rip[4];
  in vec2 uv0;
  out vec4 o;
  float D(vec2 p) { return textureLod(dep, p, 0.0).r; }
  void main() {
    float aspect = b.w;
    vec2 uv = (uv0 - 0.5) * a.xy / b.x + 0.5 + a.zw;
    vec2 look = uv;
    // Ripples: a ring spreading out, fading.
    for (int i = 0; i < 4; i++) {
      if (i >= int(d.x)) break;
      vec2 dd = uv - rip[i].xy; dd.x *= aspect;
      float r = length(dd), t = rip[i].z, front = 0.06 + t * 0.32;
      float k = (r - front) / 0.035;
      float w = exp(-k * k) * rip[i].w * exp(-t * 1.5);
      if (r > 1e-4) look += (dd / r) * vec2(1.0 / aspect, 1.0) * sin((r - front) * 140.0) * 0.006 * w;
    }
    // Parallax (relief mapping): step from the nearest height towards the farthest; the first step
    // where what is there is nearer than the step is what is seen, then halve the gap a few times.
    float n = clamp(ceil(length(c.xy) * 480.0), 4.0, 32.0);
    int ni = int(n);
    float lo = 0.0, hi = 1.0 / n, prev = 1.0;
    for (int i = 0; i <= 32; i++) {
      if (i > ni) break;
      float h = 1.0 - float(i) / n;
      if (D(look - c.xy * (h - b.y)) >= h) { lo = h; hi = prev; break; }
      prev = h;
    }
    for (int i = 0; i < 4; i++) {
      float mid = (lo + hi) * 0.5;
      if (D(look - c.xy * (mid - b.y)) >= mid) lo = mid; else hi = mid;
    }
    vec2 q = look - c.xy * (lo - b.y);
    vec3 col = texture(vid, q).rgb;
    vec2 md = (uv - c.zw) * vec2(aspect, 1.0);
    col += exp(-dot(md, md) / 0.012) * b.z * vec3(1.0, 0.82, 0.55) * (0.5 + 0.5 * D(q));
    o = vec4(col, 1.0);
  }`;

  const TAU = Math.PI * 2;
  const clamp = (v, lo, hi) => Math.min(Math.max(v, lo), hi);
  const num = (v, def, lo, hi) => (Number.isFinite(Number(v)) ? clamp(Number(v), lo, hi) : def);
  // LiveWallpaper.Config, clamped the same way.
  function config(j) {
    j = j && typeof j === 'object' ? j : {};
    return {
      parallax: num(j.parallax, 0.025, 0, 0.1),
      focus: num(j.focus, 0.5, 0, 1),
      glow: num(j.glow, 0.1, 0, 1),
      ripple: num(j.ripple, 1, 0, 3),
      drift: num(j.drift, 1, 0, 3),
    };
  }

  // Shared by every live layer on this page (one per window; a change-over briefly has two).
  const input = {
    target: [0, 0], // the cursor relative to this screen, -1..1 each way
    at: [0.5, 0.5], // where on this screen (0..1, top-left origin)
    inside: false,
    ripples: [], // { x, y, t } in screen fractions
  };
  function pointer(x, y, inside) {
    input.at = [x, y];
    input.target = [clamp((x - 0.5) * 2, -1, 1), clamp((y - 0.5) * 2, -1, 1)];
    input.inside = !!inside;
  }
  function ripple(x, y) {
    const now = performance.now() / 1000;
    input.ripples = [...input.ripples.filter((r) => now - r.t < 2.5), { x, y, t: now }].slice(-4);
  }

  function compile(gl, type, src) {
    const s = gl.createShader(type);
    gl.shaderSource(s, src);
    gl.compileShader(s);
    if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s) || 'shader');
    return s;
  }
  function texture(gl, unit) {
    const t = gl.createTexture();
    gl.activeTexture(gl.TEXTURE0 + unit);
    gl.bindTexture(gl.TEXTURE_2D, t);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.MIRRORED_REPEAT);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.MIRRORED_REPEAT);
    return t;
  }
  const loadImage = (url) => new Promise((ok, fail) => {
    const img = new Image();
    img.onload = () => ok(img);
    img.onerror = () => fail(new Error(`image: ${url}`));
    img.src = url;
  });

  // The layer, the same shape as wall.js's others: { ready, pause, resume, destroy }. opts.covered()
  // says whether the display is covered right now. Throws when WebGL2 is not there (wall.js then
  // shows the plain video).
  function layer(spec, el, opts = {}) {
    const cfg = config(spec.live);
    const canvas = document.createElement('canvas');
    canvas.className = 'live';
    const gl = canvas.getContext('webgl2', { alpha: false, antialias: false, depth: false, stencil: false, preserveDrawingBuffer: false, powerPreference: 'default' });
    if (!gl) throw new Error('no webgl2');
    const prog = gl.createProgram();
    gl.attachShader(prog, compile(gl, gl.VERTEX_SHADER, VERT));
    gl.attachShader(prog, compile(gl, gl.FRAGMENT_SHADER, FRAG));
    gl.linkProgram(prog);
    if (!gl.getProgramParameter(prog, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(prog) || 'link');
    gl.useProgram(prog);
    const U = {};
    for (const k of ['vid', 'dep', 'a', 'b', 'c', 'd', 'rip']) U[k] = gl.getUniformLocation(prog, k);
    gl.uniform1i(U.vid, 0);
    gl.uniform1i(U.dep, 1);
    gl.bindVertexArray(gl.createVertexArray());
    const vtex = texture(gl, 0);
    const dtex = texture(gl, 1);

    const v = document.createElement('video');
    v.muted = true;
    v.loop = true;
    v.playsInline = true;
    v.preload = 'auto';
    v.disablePictureInPicture = true;
    v.src = spec.url;
    el.append(canvas);

    const born = performance.now() / 1000;
    let last = born;
    let smooth = [0, 0];
    let haveFrame = false;
    let fresh = true; // a new video frame to upload
    let raf = 0;
    let drawnAt = 0;
    let dead = false;
    let paused = !!opts.covered?.();

    const onFrame = () => {
      fresh = true;
      if (!dead) v.requestVideoFrameCallback?.(onFrame);
    };
    v.requestVideoFrameCallback?.(onFrame);

    const size = () => {
      const dpr = window.devicePixelRatio || 1;
      const w = Math.max(1, Math.round(window.innerWidth * dpr));
      const h = Math.max(1, Math.round(window.innerHeight * dpr));
      if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; }
    };

    function draw() {
      if (dead || !haveFrame) return;
      size();
      if (fresh || !v.requestVideoFrameCallback) {
        fresh = false;
        gl.activeTexture(gl.TEXTURE0);
        gl.bindTexture(gl.TEXTURE_2D, vtex);
        try { gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, v); } catch { /* not decodable this instant */ }
      }
      const nowS = performance.now() / 1000;
      const dt = Math.min(0.1, nowS - last);
      const t = nowS - born;
      last = nowS;
      const sa = canvas.width / Math.max(1, canvas.height);
      const va = (v.videoWidth || 16) / Math.max(1, v.videoHeight || 9);
      const fill = [Math.min(1, sa / va), Math.min(1, va / sa)];
      const zoom = Math.max(1, 1.05 + 0.012 * cfg.drift * Math.sin((TAU * t) / 37));
      const cam = [0.006 * Math.sin((TAU * t) / 23) * cfg.drift, 0.004 * Math.sin((TAU * t) / 29 + 1) * cfg.drift];
      const k = 1 - Math.exp(-dt * 3);
      smooth = [smooth[0] + (input.target[0] - smooth[0]) * k, smooth[1] + (input.target[1] - smooth[1]) * k];
      const sway = [Math.sin((TAU * t) / 17) * 0.3 * cfg.drift, Math.sin((TAU * t) / 13) * 0.3 * cfg.drift];
      const par = [-(smooth[0] + sway[0]) * cfg.parallax, -(smooth[1] + sway[1]) * cfg.parallax * 0.6];
      const toUV = (x, y) => [(x - 0.5) * fill[0] / zoom + 0.5 + cam[0], (y - 0.5) * fill[1] / zoom + 0.5 + cam[1]];
      const mu = toUV(input.at[0], input.at[1]);
      const rip = new Float32Array(16);
      let n = 0;
      for (const r of input.ripples) {
        const age = nowS - r.t;
        if (age >= 2.5 || age < 0 || n >= 4 || r.x < 0 || r.x > 1 || r.y < 0 || r.y > 1) continue;
        const p = toUV(r.x, r.y);
        rip.set([p[0], p[1], age, cfg.ripple], n * 4);
        n += 1;
      }
      gl.viewport(0, 0, canvas.width, canvas.height);
      gl.uniform4f(U.a, fill[0], fill[1], cam[0], cam[1]);
      gl.uniform4f(U.b, zoom, cfg.focus, input.inside ? cfg.glow : 0, va);
      gl.uniform4f(U.c, par[0], par[1], mu[0], mu[1]);
      gl.uniform4f(U.d, n, 0, 0, 0);
      gl.uniform4fv(U.rip, rip);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
    }

    // 30 a second, only while showing.
    function loop(ts) {
      raf = 0;
      if (dead || paused) return;
      raf = requestAnimationFrame(loop);
      if (ts - drawnAt < 1000 / 30 - 2) return;
      drawnAt = ts;
      draw();
    }
    const run = () => {
      if (dead) return;
      paused = !!opts.covered?.();
      if (paused) { v.pause(); cancelAnimationFrame(raf); raf = 0; return; }
      v.play().catch(() => {});
      if (!raf) raf = requestAnimationFrame(loop);
    };

    const ready = Promise.all([
      new Promise((ok, fail) => {
        if (v.readyState >= 2) return ok();
        v.addEventListener('loadeddata', ok, { once: true });
        v.addEventListener('error', () => fail(new Error('video')), { once: true });
      }),
      loadImage(spec.depth).then((img) => {
        if (dead) return;
        gl.activeTexture(gl.TEXTURE1);
        gl.bindTexture(gl.TEXTURE_2D, dtex);
        // The grey values as they are in the file (no colour management on a depth map).
        gl.pixelStorei(gl.UNPACK_COLORSPACE_CONVERSION_WEBGL, gl.NONE);
        gl.texImage2D(gl.TEXTURE_2D, 0, gl.R8, gl.RED, gl.UNSIGNED_BYTE, img);
        gl.pixelStorei(gl.UNPACK_COLORSPACE_CONVERSION_WEBGL, gl.BROWSER_DEFAULT_WEBGL);
      }),
    ]).then(() => {
      if (dead) return;
      haveFrame = true;
      fresh = true;
      draw(); // the first frame is there before the change-over starts
      run();
    });
    v.play().catch(() => {});

    return {
      ready,
      pause: run,
      resume: run,
      destroy() {
        dead = true;
        cancelAnimationFrame(raf);
        v.pause();
        v.removeAttribute('src');
        v.load();
        gl.getExtension('WEBGL_lose_context')?.loseContext();
      },
    };
  }

  window.Live = { layer, pointer, ripple, config };
})();
