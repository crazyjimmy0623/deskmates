/* global desk */
// The screenshot cell's area picker (main/shot.js): drag a box; let go and it is sent. Esc or a
// right-click cancels. Photos are picked on a still copy of the screen, recordings on the live one.
(function () {
  const q = new URLSearchParams(location.search);
  const photo = q.get('mode') === 'photo';
  const en = q.get('lang') === 'en';
  const box = document.getElementById('box');
  const size = document.getElementById('size');
  document.body.classList.toggle('photo', photo);
  if (photo && q.get('bg')) document.getElementById('bg').src = `file:///${q.get('bg').split('\\').join('/')}`;
  document.getElementById('hint').textContent = photo
    ? (en ? 'Drag a box · Esc cancels' : '拉一個框 · Esc 取消')
    : (en ? 'Drag a box to record · Esc cancels' : '拉一個框開始錄 · Esc 取消');

  let start = null;
  let rect = null;
  const send = (r) => window.desk.send('shot:picked', r);
  const draw = (x, y) => {
    rect = { x: Math.min(start.x, x), y: Math.min(start.y, y), width: Math.abs(x - start.x), height: Math.abs(y - start.y) };
    Object.assign(box.style, { left: `${rect.x}px`, top: `${rect.y}px`, width: `${rect.width}px`, height: `${rect.height}px` });
    const k = window.devicePixelRatio || 1;
    size.textContent = `${Math.round(rect.width * k)} × ${Math.round(rect.height * k)}`;
  };
  window.addEventListener('pointerdown', (e) => {
    if (e.button === 2) return send(null);
    if (e.button !== 0) return;
    start = { x: e.clientX, y: e.clientY };
    document.body.setPointerCapture?.(e.pointerId);
    document.body.classList.add('dragging');
    box.classList.remove('hidden');
    draw(e.clientX, e.clientY);
  });
  window.addEventListener('pointermove', (e) => { if (start) draw(e.clientX, e.clientY); });
  window.addEventListener('pointerup', (e) => {
    if (!start || e.button !== 0) return;
    draw(e.clientX, e.clientY);
    start = null;
    // A click with no box: nothing picked yet, try again.
    if (rect.width < 4 || rect.height < 4) {
      box.classList.add('hidden');
      document.body.classList.remove('dragging');
      return;
    }
    box.style.outline = 'none';
    send(rect);
  });
  window.addEventListener('keydown', (e) => { if (e.key === 'Escape') send(null); });
  window.addEventListener('contextmenu', (e) => e.preventDefault());
})();
