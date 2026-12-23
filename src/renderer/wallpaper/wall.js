/* global Campfire */
// The desktop wallpaper page (one window per display, behind the desktop icons). Three kinds, like
// the Mac (VideoWallpaper.swift): a looping muted video, a web wallpaper (index.html, served by the
// main process from its own folder), or the pixel campfire. There is no bridge: the main process
// drives it with executeJavaScript(`wall.show(...)`) and friends.
(function () {
  const stage = document.getElementById('stage');
  let current = null; // { spec, layer }
  let covered = false;
  const FADE = 260; // compositor-only dissolve, in ms

  // ---- The pixel campfire ----------------------------------------------------------------------

  const loadImage = (url) => new Promise((ok, fail) => {
    const img = new Image();
    img.onload = () => ok(img);
    img.onerror = () => fail(new Error(`image: ${url}`));
    img.src = url;
  });

  // The Mac's own art when it was copied over (spec.art = { png, layout }), else painted to fit
  // the screen at 4 points a cell.
  async function artFor(spec, sw, sh) {
    if (spec.art?.png) {
      try {
        const img = await loadImage(spec.art.png);
        const c = document.createElement('canvas');
        c.width = img.naturalWidth;
        c.height = img.naturalHeight;
        const g = c.getContext('2d');
        g.drawImage(img, 0, 0);
        return { W: c.width, H: c.height, data: g.getImageData(0, 0, c.width, c.height).data, layout: spec.art.layout };
      } catch { /* fall back to the painted one */ }
    }
    return Campfire.paint(Math.max(64, Math.ceil(sw / 4)), Math.max(48, Math.ceil(sh / 4)));
  }

  function pixelLayer(spec, el) {
    const back = document.createElement('canvas');
    const bun = document.createElement('canvas');
    el.append(back, bun);
    let anim = null;
    let timer = null;
    let bunFrame = -1;
    let geo = null;
    const place = () => {
      if (!anim) return;
      const sw = window.innerWidth;
      const sh = window.innerHeight;
      const dpr = window.devicePixelRatio || 1;
      // Aspect fill: one background cell = s points.
      const s = Math.max(sw / anim.W, sh / anim.H);
      const ox = (sw - anim.W * s) / 2;
      const oy = (sh - anim.H * s) / 2;
      Object.assign(back.style, { left: `${ox}px`, top: `${oy}px`, width: `${anim.W * s}px`, height: `${anim.H * s}px` });
      // 邦邦 at half a cell a pixel, feet on his spot.
      const unit = Math.max(1, Math.round((s / 2) * dpr));
      Campfire.drawBunbun(bun, unit, Date.now());
      const bw = bun.width / dpr;
      const bh = bun.height / dpr;
      Object.assign(bun.style, { left: `${ox + anim.bunbunAt.x * s - bw / 2}px`, top: `${oy + anim.bunbunAt.y * s - bh}px`, width: `${bw}px`, height: `${bh}px` });
      geo = { unit };
    };
    const tick = () => {
      const t = Date.now() / 1000;
      back.getContext('2d').putImageData(anim.tick(t), 0, 0);
      const f = Math.floor(Date.now() / 160) % 8;
      if (f !== bunFrame && geo) bunFrame = Campfire.drawBunbun(bun, geo.unit, Date.now());
    };
    const run = () => {
      clearInterval(timer);
      timer = covered || !anim ? null : setInterval(tick, 100);
    };
    const ready = artFor(spec, window.innerWidth, window.innerHeight).then((art) => {
      if (!el.isConnected) return;
      anim = new Campfire.Campfire(art);
      back.width = anim.W;
      back.height = anim.H;
      place();
      tick();
      run();
    });
    window.addEventListener('resize', place);
    return {
      ready,
      pause: run,
      resume: run,
      destroy() { clearInterval(timer); window.removeEventListener('resize', place); },
    };
  }

  // ---- Video and web ---------------------------------------------------------------------------

  const settle = (target, events, ms) => new Promise((ok) => {
    const done = () => { clearTimeout(t); ok(); };
    const t = setTimeout(ok, ms);
    for (const e of events) target.addEventListener(e, done, { once: true });
  });

  // Timeout and decode errors must never promote an empty layer over the last good frame.
  function loaded(target, event) {
    return new Promise((resolve, reject) => {
      const done = (e) => {
        clearTimeout(timer);
        target.removeEventListener(event, done);
        target.removeEventListener('error', done);
        if (e?.type === event) resolve();
        else reject(new Error('wallpaper load failed'));
      };
      const timer = setTimeout(done, 15000);
      target.addEventListener(event, done);
      target.addEventListener('error', done);
    });
  }

  function videoLayer(spec, el) {
    const v = document.createElement('video');
    v.muted = true;
    v.loop = true;
    v.playsInline = true;
    v.preload = 'auto';
    v.disablePictureInPicture = true;
    const ready = loaded(v, 'loadeddata');
    v.src = spec.url;
    el.append(v);
    const play = () => { if (!covered) v.play().catch(() => {}); };
    play();
    return {
      // The first frame is there before the change-over starts, so it fades in from the picture, not black.
      ready,
      pause: () => v.pause(),
      resume: play,
      destroy() { v.pause(); v.removeAttribute('src'); v.load(); },
    };
  }

  function webLayer(spec, el) {
    const f = document.createElement('iframe');
    // Someone else's page: scripts yes, but no popups, no taking over this window, no forms.
    f.setAttribute('sandbox', 'allow-scripts allow-same-origin');
    f.setAttribute('allow', 'autoplay');
    const origin = new URL(spec.url).origin;
    let finish;
    const painted = new Promise(resolve => { finish = resolve; });
    const onPaint = e => {
      if (e.source === f.contentWindow && e.origin === origin && e.data === 'deskmates-wall-painted') finish();
    };
    window.addEventListener('message', onPaint);
    let timer;
    const ready = loaded(f, 'load').then(() => {
      timer = setTimeout(finish, 5000); // fallback for a page with its own restrictive script policy
      return painted;
    }).finally(() => {
      clearTimeout(timer);
      window.removeEventListener('message', onPaint);
    });
    // Give the iframe its actual viewport before scripts initialise their WebGL buffers.
    el.getBoundingClientRect();
    f.src = spec.url;
    el.append(f);
    return {
      ready,
      // Hidden, Chromium stops drawing it; what it plays stops when told (wallpaper.js THROTTLE). The Mac
      // hides the WKWebView and suspends its media.
      pause: () => { f.style.visibility = 'hidden'; f.contentWindow?.postMessage('deskmates-wall-covered', origin); },
      resume: () => { f.style.visibility = ''; f.contentWindow?.postMessage('deskmates-wall-seen', origin); },
      destroy() { finish(); window.removeEventListener('message', onPaint); f.src = 'about:blank'; },
    };
  }

  // A video with a depth map beside it answers the mouse (live.js). Without WebGL2, or when the depth
  // map or the video won't load into it, it is the plain video.
  function liveOrVideo(spec, el) {
    let inner;
    try {
      inner = window.Live.layer(spec, el, { covered: () => covered });
    } catch {
      return videoLayer(spec, el);
    }
    const outer = {
      ready: inner.ready.catch(() => {
        if (!el.isConnected) return;
        inner.destroy();
        el.replaceChildren();
        inner = videoLayer(spec, el);
        outer.pause = inner.pause;
        outer.resume = inner.resume;
        return inner.ready;
      }),
      pause: () => inner.pause(),
      resume: () => inner.resume(),
      destroy: () => inner.destroy(),
    };
    return outer;
  }

  function makeLayer(spec) {
    const el = document.createElement('div');
    el.className = 'layer';
    const make = spec.kind === 'video' ? (spec.depth && window.Live ? liveOrVideo : videoLayer) : spec.kind === 'web' ? webLayer : pixelLayer;
    stage.prepend(el);
    let layer;
    try { layer = make(spec, el); }
    catch (error) { el.remove(); throw error; }
    layer.el = el;
    return layer;
  }

  let pending = null;
  let outgoing = null;
  function dispose(layer) {
    if (!layer || layer.disposed) return;
    layer.disposed = true;
    layer.el.remove();
    layer.destroy();
  }
  function finishFade() {
    if (!outgoing) return;
    clearTimeout(outgoing.timer);
    dispose(outgoing.layer);
    outgoing = null;
  }
  function cancelPending() {
    if (!pending) return;
    pending.cancel();
    dispose(pending.layer);
    pending = null;
  }

  // Keep the last committed frame above the incoming layer until its decoder and compositor
  // have both produced a frame. An interrupted A -> B -> A never promotes or destroys B twice.
  async function show(spec, opts = {}) {
    if (pending?.spec.key === spec.key) return pending.promise;
    cancelPending();
    if (current?.spec.key === spec.key) return 'same';
    const layer = makeLayer(spec);
    let cancel;
    const cancelled = new Promise(resolve => { cancel = () => resolve(false); });
    const job = { spec, layer, cancel };
    pending = job;
    const ready = layer.ready.then(async () => {
      if (!opts.instant) {
        // WebGL wallpapers start drawing in the animation frame after their load event.
        for (let i = 0; i < 3 && pending === job; i++) {
          await new Promise(resolve => requestAnimationFrame(resolve));
        }
      }
      return true;
    });
    job.promise = Promise.race([ready, cancelled]).then(ok => {
      if (!ok || pending !== job) return 'superseded';
      pending = null;
      finishFade();
      const old = current;
      current = { spec, layer };
      if (covered) layer.pause();
      if (!old || opts.instant || covered) {
        dispose(old?.layer);
        return 'shown';
      }
      // Fade only the top layer. No fullscreen filter, scaling, or gap between frames.
      old.layer.el.animate([{ opacity: 1 }, { opacity: 0 }],
        { duration: FADE, easing: 'ease-in-out', fill: 'forwards' });
      outgoing = { layer: old.layer, timer: setTimeout(finishFade, FADE + 32) };
      return 'faded';
    }, () => {
      if (pending !== job) return 'superseded';
      pending = null;
      dispose(layer);
      return 'failed';
    });
    return job.promise;
  }

  // A window covers this whole display: stop the video, the campfire, the web page.
  function setCovered(on) {
    if (covered === !!on) return;
    covered = !!on;
    if (!current) return;
    if (covered) current.layer.pause();
    else current.layer.resume();
  }

  // ---- Stills: the system wallpaper and the island's thumbnails --------------------------------

  // A still of spec at w x h (JPEG data URL): a video at 3 s (WallpaperPicker: thumbnails and the
  // system wallpaper both take the 3rd second), a web wallpaper's preview picture, or the campfire.
  async function still(spec, w, h, screen) {
    const c = document.createElement('canvas');
    c.width = w;
    c.height = h;
    const g = c.getContext('2d');
    g.fillStyle = '#000';
    g.fillRect(0, 0, w, h);
    const cover = (src, sw, sh, smooth = true) => {
      const s = Math.max(w / sw, h / sh);
      g.imageSmoothingEnabled = smooth;
      g.imageSmoothingQuality = 'high';
      g.drawImage(src, (w - sw * s) / 2, (h - sh * s) / 2, sw * s, sh * s);
    };
    if (spec.kind === 'video') {
      const v = document.createElement('video');
      v.muted = true;
      v.preload = 'auto';
      v.src = spec.url;
      await settle(v, ['loadedmetadata', 'error'], 8000);
      if (!v.videoWidth) throw new Error('video did not load');
      // A seek alone can leave nothing decoded to draw: wait until a frame is actually presented.
      const shown = new Promise((ok) => { v.requestVideoFrameCallback?.(() => ok()); setTimeout(ok, 8000); });
      v.currentTime = Math.min(3, (v.duration || 6) / 2);
      await settle(v, ['seeked', 'error'], 8000);
      await shown;
      cover(v, v.videoWidth, v.videoHeight);
      v.removeAttribute('src');
      v.load();
    } else if (spec.kind === 'web') {
      if (!spec.preview) throw new Error('no preview');
      const img = await loadImage(spec.preview);
      cover(img, img.naturalWidth, img.naturalHeight);
    } else {
      // Painted for the screen it is for (screen = its size in points), then scaled up whole.
      const sw = screen?.width || w;
      const sh = screen?.height || h;
      const art = await artFor(spec, sw, sh);
      const anim = new Campfire.Campfire(art);
      let img = null;
      for (let i = 0; i < 12; i++) img = anim.tick(i / 10); // a few frames in: flames, steam
      const tmp = document.createElement('canvas');
      tmp.width = anim.W;
      tmp.height = anim.H;
      tmp.getContext('2d').putImageData(img, 0, 0);
      cover(tmp, anim.W, anim.H, false);
      const s = Math.max(w / anim.W, h / anim.H);
      const ox = (w - anim.W * s) / 2;
      const oy = (h - anim.H * s) / 2;
      const bun = document.createElement('canvas');
      Campfire.drawBunbun(bun, Math.max(1, Math.round(s / 2)), 0);
      g.imageSmoothingEnabled = false;
      g.drawImage(bun, ox + anim.bunbunAt.x * s - bun.width / 2, oy + anim.bunbunAt.y * s - bun.height);
    }
    return c.toDataURL('image/jpeg', 0.92);
  }

  // ---- The still a depth map is made from (WallpaperImport.medianStill) ------------------------

  // n frames spread over the video (at dur * (i + 0.5) / n), each squeezed to w x h, and per pixel the
  // median of them (snow, particles and fireflies move, so the median leaves them out). RGBA bytes.
  async function frames(url, n = 9, w = 518, h = 392) {
    const v = document.createElement('video');
    v.muted = true;
    v.preload = 'auto';
    v.src = url;
    try {
      await settle(v, ['loadedmetadata', 'error'], 10000);
      const dur = v.duration;
      if (!v.videoWidth || !Number.isFinite(dur) || dur <= 0) throw new Error("can't read the video");
      const c = document.createElement('canvas');
      c.width = w;
      c.height = h;
      const g = c.getContext('2d', { willReadFrequently: true });
      g.imageSmoothingEnabled = true;
      g.imageSmoothingQuality = 'high';
      const got = [];
      for (let i = 0; i < n; i++) {
        const shown = new Promise((ok) => { v.requestVideoFrameCallback?.(() => ok()); setTimeout(ok, 4000); });
        v.currentTime = Math.min(dur * (i + 0.5) / n, Math.max(0, dur - 0.05));
        await settle(v, ['seeked', 'error'], 8000);
        await shown;
        if (v.error) break;
        g.drawImage(v, 0, 0, w, h);
        got.push(g.getImageData(0, 0, w, h).data);
      }
      if (!got.length) throw new Error("couldn't grab frames");
      const out = new Uint8Array(w * h * 4).fill(255);
      const col = new Uint8Array(got.length);
      const mid = got.length >> 1;
      for (let p = 0; p < out.length; p++) {
        if ((p & 3) === 3) continue;
        for (let f = 0; f < got.length; f++) col[f] = got[f][p];
        col.sort();
        out[p] = col[mid];
      }
      return out;
    } finally {
      v.removeAttribute('src');
      v.load();
    }
  }

  window.wall = {
    show,
    covered: setCovered,
    still,
    frames,
    // Where the cursor is on this display (0..1 from the top left; outside when on another one).
    pointer: (x, y, inside) => window.Live?.pointer(x, y, inside),
    // A click on the bare desktop here.
    ripple: (x, y) => window.Live?.ripple(x, y),
    current: () => current?.spec.key || null,
    // Nothing on screen (wallpapers turned off while the window is still fading away).
    clear() {
      cancelPending();
      finishFade();
      dispose(current?.layer);
      current = null;
    },
  };
})();
