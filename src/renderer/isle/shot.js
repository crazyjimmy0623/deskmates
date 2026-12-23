/* global desk */
// The island's screenshot cell (mac/Sources/Deskmates/Card/Screenshot.swift ShotPanel + ShotTool):
// three photo tiles on top (area, window, screen), two recording tiles below (area, screen), and
// how long to wait before a photo in the corner. While recording: the time and a stop button, and
// "● 錄影中 0:12" by the island (isle.js asks shotLine()). The card folds away before each shot so
// it isn't in the picture. Pictures are taken in the main process (main/shot.js); recordings here.
(function () {
  const d = window.desk;
  const S = 'fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round"';
  const ICONS = {
    // rectangle.dashed
    shotArea: `<rect x="3" y="5" width="18" height="14" rx="2.6" ${S} stroke-width="1.9" stroke-dasharray="3.2 2.6"/>`,
    // macwindow
    shotWindow: `<rect x="2.8" y="4.2" width="18.4" height="15.6" rx="2.6" ${S} stroke-width="1.8"/><path d="M2.8 8.6h18.4" ${S} stroke-width="1.6"/><circle cx="5.6" cy="6.4" r=".8"/><circle cx="8" cy="6.4" r=".8"/>`,
    // display
    shotScreen: `<rect x="2.6" y="3.8" width="18.8" height="12.6" rx="2.2" ${S} stroke-width="1.8"/><path d="M12 16.4v3.4M8.2 20h7.6" ${S} stroke-width="1.8"/>`,
    // rectangle.dashed.badge.record
    shotRecArea: `<path d="M20.5 10V7.6A2.6 2.6 0 0 0 17.9 5H6.1a2.6 2.6 0 0 0-2.6 2.6v8.8A2.6 2.6 0 0 0 6.1 19H11" ${S} stroke-width="1.9" stroke-dasharray="3.2 2.6"/><circle cx="17.6" cy="16.6" r="3.9"/>`,
    // menubar.dock.rectangle.badge.record
    shotRecScreen: `<path d="M21 10.4V6.6A2.6 2.6 0 0 0 18.4 4H5.6A2.6 2.6 0 0 0 3 6.6v10.8A2.6 2.6 0 0 0 5.6 20H11" ${S} stroke-width="1.8"/><path d="M3 7.6h18M6.5 16.6h4" ${S} stroke-width="1.6"/><circle cx="17.6" cy="16.6" r="3.9"/>`,
    // stop.fill
    shotStop: '<rect x="6" y="6" width="12" height="12" rx="2.2"/>',
  };

  let K = null;
  let busy = false; // between a tile's click and the shot (folding the card, waiting, picking the box)
  let recording = null; // { since, recorder, stream, stopDraw, chain }
  let said = null; // { text, until }: "截好了，在托盤" for 3 s
  const live = new Set();
  const draw = () => live.forEach((v) => v.draw());
  const L = (zh, en) => (K ? K.L(zh, en) : zh);
  const delay = () => K?.settings()?.island?.shotDelay || 0;
  const elapsed = (since) => {
    const s = Math.max(0, Math.floor((Date.now() - since) / 1000));
    return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
  };
  const say = (text) => {
    said = { text, until: Date.now() + 3000 };
  };
  // Saved (here or by the Snipping Tool): a word by the island, in the island's language.
  d.on('shot', (m) => {
    if (m?.saved || m?.snip) say(m.video ? L('錄好了，在托盤', 'Saved to the tray') : L('截好了，在托盤', 'Saved to the tray'));
  });

  // ---- Taking ----------------------------------------------------------------------------------

  const fold = () => new Promise((r) => {
    K?.close();
    setTimeout(r, 350); // the card folded all the way (the screen shot doesn't catch it half gone)
  });

  async function shoot(mode) {
    if (busy || recording) return;
    busy = true;
    draw();
    try {
      await fold();
      if (mode === 'recArea' || mode === 'recScreen') return await record(mode);
      const r = await d.invoke('shot:take', { mode, delay: delay(), lang: L('zh', 'en') });
      if (r?.error) say(L('拍不起來', "Couldn't take it"));
    } catch (err) {
      console.warn(`[shot] ${err?.stack || err}`);
      say(L('拍不起來', "Couldn't take it"));
    } finally {
      busy = false;
      draw();
    }
  }

  // The kind the recorder writes best here: an MP4 plays everywhere, WebM if that's all there is.
  const kind = () => ['video/mp4;codecs=avc1', 'video/mp4', 'video/webm;codecs=vp9', 'video/webm'].find((t) => window.MediaRecorder?.isTypeSupported(t));

  async function record(mode) {
    const a = await d.invoke('shot:area', { mode, lang: L('zh', 'en') });
    if (!a || a.cancelled) return;
    if (a.error) return say(L('錄不起來', "Couldn't record"));
    const stream = await navigator.mediaDevices.getUserMedia({
      audio: false,
      video: { mandatory: { chromeMediaSource: 'desktop', chromeMediaSourceId: a.sourceId, maxWidth: a.size.width, maxHeight: a.size.height, maxFrameRate: 30 } },
    });
    let out = stream;
    let stopDraw = () => {};
    // (An odd-sized screen goes through the canvas too: the encoder wants even sizes.)
    const whole = a.crop.x === 0 && a.crop.y === 0 && a.crop.width === a.size.width && a.crop.height === a.size.height;
    if (!whole) {
      // The box only: each frame of the screen drawn cut onto a canvas, and the canvas recorded.
      const video = document.createElement('video');
      video.muted = true;
      video.srcObject = stream;
      await video.play();
      const canvas = document.createElement('canvas');
      canvas.width = a.crop.width;
      canvas.height = a.crop.height;
      const g = canvas.getContext('2d');
      let on = true;
      const frame = () => {
        if (!on) return;
        g.drawImage(video, a.crop.x, a.crop.y, a.crop.width, a.crop.height, 0, 0, a.crop.width, a.crop.height);
        video.requestVideoFrameCallback(frame);
      };
      video.requestVideoFrameCallback(frame);
      out = canvas.captureStream(30);
      stopDraw = () => {
        on = false;
        video.pause();
        video.srcObject = null;
        out.getTracks().forEach((t) => t.stop());
      };
    }
    const type = kind();
    const recorder = new MediaRecorder(out, { ...(type ? { mimeType: type } : {}), videoBitsPerSecond: 8000000 });
    await d.invoke('shot:rec', 'begin', { ext: type?.startsWith('video/mp4') ? 'mp4' : 'webm' });
    const rec = { since: Date.now(), recorder, stream, stopDraw, chain: Promise.resolve() };
    // Every second a piece, written in order.
    recorder.ondataavailable = (e) => {
      if (!e.data?.size) return;
      rec.chain = rec.chain.then(() => e.data.arrayBuffer()).then((b) => d.invoke('shot:rec', 'chunk', new Uint8Array(b))).catch(() => {});
    };
    recorder.onstop = () => {
      rec.chain.then(() => d.invoke('shot:rec', 'end')).catch(() => {});
      rec.stopDraw();
      rec.stream.getTracks().forEach((t) => t.stop());
      if (recording === rec) recording = null;
      draw();
    };
    // The screen went away under it (unplugged): stop and keep what there is.
    stream.getVideoTracks()[0]?.addEventListener('ended', () => stop());
    recording = rec;
    recorder.start(1000);
  }

  // Stop recording; the file is finished and goes into the tray.
  function stop() {
    if (!recording || recording.recorder.state === 'inactive') return;
    recording.recorder.stop();
  }

  // ---- The cell -----------------------------------------------------------------------------------

  function make(w, kit) {
    if (!K) kit.addIcons(ICONS);
    K = kit;
    const { ic } = kit;
    const el = kit.plate('shot', w);
    const lay = (n) => { el.classList.toggle('wide', n >= 520); return true; }; // room for all five in one row
    lay(w);
    el.innerHTML = '<div class="shot-pick"><div class="shot-head"><span class="t"></span><span class="sp"></span><span class="shot-delay"></span></div>'
      + '<div class="shot-row"></div><div class="shot-row"></div></div>'
      + `<div class="shot-rec hidden"><div class="rec-dot"><i></i><span></span></div><div class="rec-time"></div><div class="rec-stop" data-stop="1">${ic('shotStop')}<span></span></div></div>`;
    const pick = el.querySelector('.shot-pick');
    const recView = el.querySelector('.shot-rec');
    const [photos, videos] = el.querySelectorAll('.shot-row');
    const tile = (icon, zh, en, mode, tip) => `<div class="shot-tile${mode.startsWith('rec') ? ' video' : ''}" data-mode="${mode}" title="${kit.esc(tip || L(zh, en))}">${ic(icon)}<span>${L(zh, en)}</span></div>`;

    el.addEventListener('click', (e) => {
      if (e.target.closest('[data-stop]')) return kit.live(stop);
      if (e.target.closest('[data-delay]')) {
        const n = delay();
        return kit.live(() => kit.setIsland({ shotDelay: n === 0 ? 3 : n === 3 ? 10 : 0 }));
      }
      const t = e.target.closest('.shot-tile[data-mode]');
      if (t && !busy) kit.live(() => shoot(t.dataset.mode));
    });

    let key = '';
    let timer = 0;
    const view = {
      draw() {
        const n = delay();
        const k = [!!recording, busy, n, kit.L('zh', 'en')].join('|');
        pick.classList.toggle('hidden', !!recording);
        recView.classList.toggle('hidden', !recording);
        if (recording) {
          recView.querySelector('.rec-time').textContent = elapsed(recording.since);
          clearTimeout(timer);
          timer = setTimeout(() => live.has(view) && view.draw(), 1000 - ((Date.now() - recording.since) % 1000) + 5);
        }
        if (k === key) return;
        key = k;
        el.querySelector('.shot-head .t').textContent = L('截圖', 'Screenshot');
        el.querySelector('.shot-delay').innerHTML = kit.chip('timer', n === 0 ? L('計時', 'Timer') : L(`${n} 秒`, `${n}s`), n > 0,
          L('拍照前等幾秒：不等、3 秒、10 秒，按一下換', 'Wait before the shot: none, 3s, 10s. Click to change'), 'data-delay="1"');
        const box = L('拉一個框；Esc 取消', 'Drag a box; Esc cancels');
        photos.innerHTML = tile('shotArea', '範圍', 'Area', 'area', box)
          + tile('shotWindow', '視窗', 'Window', 'window', L('用剪取工具點一個視窗；Esc 取消', 'Click a window with the Snipping Tool; Esc cancels'))
          + tile('shotScreen', '全螢幕', 'Screen', 'screen');
        videos.innerHTML = tile('shotRecArea', '錄範圍', 'Record area', 'recArea', box) + tile('shotRecScreen', '錄全螢幕', 'Record screen', 'recScreen');
        el.querySelectorAll('.shot-tile').forEach((t) => t.classList.toggle('off', busy));
        recView.querySelector('.rec-dot span').textContent = L('錄影中', 'Recording');
        recView.querySelector('.rec-stop span').textContent = L('停止', 'Stop');
      },
    };
    live.add(view);
    view.draw();
    return {
      el,
      resize: lay,
      update() { view.draw(); },
      destroy() {
        clearTimeout(timer);
        live.delete(view);
      },
    };
  }

  (window.IsleElements ||= {}).shot = { make };
  // For the island (isle.js): the line by the mates, and whether the card may open.
  window.IsleShot = {
    recording: () => !!recording,
    picking: () => busy && !recording,
    stop,
    line: () => (recording ? `● ${L('錄影中', 'Recording')} ${elapsed(recording.since)}` : said && said.until > Date.now() ? said.text : null),
  };
})();
