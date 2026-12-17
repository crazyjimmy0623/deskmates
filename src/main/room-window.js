// Our own island's room window (Windows): the page draws the Mac's window chrome itself (traffic
// lights, edge handles) and asks for the window to hug the picture; windows.js roomWin() does it.
//   'room:win' ('hug', { w, h, keepTop }) -> { w, h } the frame it came out
//   'room:win' ('min') | ('zoom') | ('resize', { edge, on })
function setup({ handle, windows }) {
  // (Called with no arg, `arg` is the IPC event: handle() passes it last.)
  handle('room:win', (op, arg) => windows.roomWin(String(op || ''), arg && typeof arg === 'object' && !arg.sender ? arg : {}));
  return {};
}

module.exports = { setup };
