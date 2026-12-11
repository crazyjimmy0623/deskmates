// In the demo, a page of the app gets this in place of Electron's preload (src/preload.js): the same
// `desk` object, talking to hub.js instead of the main process. The hub is the page around this frame
// when there is one (the site's home page), or this page's own when it is opened by itself.
(() => {
  const lang = new URLSearchParams(location.search).get('lang') === 'zh' ? 'zh' : 'en';
  let hub = null;
  const ready = new Promise((resolve) => {
    const go = () => {
      try { hub = window.parent !== window && window.parent.__deskHub?.get(); } catch { /* a page from somewhere else is around us */ }
      hub ||= window.__deskHub.start(lang);
      resolve();
    };
    if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', go);
    else go();
  });

  const mine = {}; // this page's listeners, to hand it the messages only a window gets
  const offs = [];
  let opened = false;
  window.desk = {
    invoke: async (channel, ...args) => {
      await ready;
      const out = await hub.invoke(channel, JSON.stringify(args));
      if (channel === 'init' && !opened) { opened = true; setTimeout(openRoom, 0); }
      return out === undefined ? undefined : JSON.parse(out);
    },
    send: (channel, ...args) => { ready.then(() => hub.send(channel, JSON.stringify(args))); },
    on: (channel, cb) => {
      (mine[channel] ??= []).push(cb);
      ready.then(() => offs.push(hub.on(channel, (text) => cb(JSON.parse(text)))));
    },
    pathFor: () => '',
    pathForFile: () => '',
  };
  addEventListener('pagehide', () => offs.forEach((off) => off()));

  // In the app the wheel over the room zooms it: the room is a window of its own. In a frame on a page
  // the wheel belongs to the page, so the room only gets it with Ctrl or ⌘ held (a touchpad pinch
  // arrives that way too) or over the building bar. The room's own buttons still zoom.
  if (window.parent !== window) {
    addEventListener('wheel', (e) => {
      if (e.ctrlKey || e.metaKey || e.target.closest?.('.rw-edit')) return;
      e.stopImmediatePropagation();
    }, { capture: true, passive: true });
  }

  // The room page as the island's room window (windows.js tells it so): its own glass, the Edit
  // button, the building bar. The frame is the window; the mouse over it is the mouse inside.
  const tell = (m) => (mine.island || []).forEach((cb) => cb({ win: m }));
  function openRoom() {
    if (!window.RoomWin) return;
    tell({ own: true, margin: 0 });
    tell({ open: true, show: true });
    tell({ fade: 'now' });
    if (matchMedia('(hover: none)').matches) return tell({ inside: true }); // no mouse to come and go: the buttons stay
    document.documentElement.addEventListener('mouseenter', () => tell({ inside: true }));
    document.documentElement.addEventListener('mouseleave', () => tell({ inside: false }));
  }
})();
