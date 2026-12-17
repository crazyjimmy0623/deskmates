// macOS helper, run with `osascript -l JavaScript`: prints "<app name>|<fullscreen True/False>|<bundle name>"
// whenever the front app changes. The app name is the one shown in the menu bar (localized, e.g.
// 預覽程式); the bundle name is its file name without .app (Preview), which the built-in list knows.
// Only app names and window sizes are read — never window titles or contents, so no Screen
// Recording or Accessibility permission is needed.
ObjC.import('AppKit');
ObjC.import('CoreGraphics');
ObjC.import('unistd');
ObjC.import('stdlib');

const out = $.NSFileHandle.fileHandleWithStandardOutput;
const parent = $.getppid();

// Full screen: one of the front app's normal windows covers a whole display. Window bounds are
// top-left based from the primary display; NSScreen frames are bottom-left based, so flip them.
function fullscreen(pid) {
  const screens = $.NSScreen.screens;
  const primaryH = screens.objectAtIndex(0).frame.size.height;
  const rects = [];
  for (let i = 0; i < screens.count; i++) {
    const f = screens.objectAtIndex(i).frame;
    rects.push({ x: f.origin.x, y: primaryH - f.origin.y - f.size.height, w: f.size.width, h: f.size.height });
  }
  const list = ObjC.castRefToObject($.CGWindowListCopyWindowInfo($.kCGWindowListOptionOnScreenOnly | $.kCGWindowListExcludeDesktopElements, 0));
  for (let i = 0; i < list.count; i++) {
    const w = list.objectAtIndex(i);
    if (ObjC.unwrap(w.objectForKey('kCGWindowOwnerPID')) !== pid) continue;
    if (ObjC.unwrap(w.objectForKey('kCGWindowLayer')) !== 0) continue;
    const b = w.objectForKey('kCGWindowBounds');
    const x = ObjC.unwrap(b.objectForKey('X'));
    const y = ObjC.unwrap(b.objectForKey('Y'));
    const r = x + ObjC.unwrap(b.objectForKey('Width'));
    const bottom = y + ObjC.unwrap(b.objectForKey('Height'));
    if (rects.some((s) => x <= s.x && y <= s.y && r >= s.x + s.w && bottom >= s.y + s.h)) return true;
  }
  return false;
}

// A JXA loop never frees what it reads (about 10 KB a turn), so after half an hour the helper
// exits with 75 and Deskmates starts a fresh one straight away.
const RESTART_EXIT = 75;
let turns = 0;
let last = '';
for (;;) {
  if (++turns > 1800) $.exit(RESTART_EXIT);
  // Deskmates gone (we were handed to launchd): stop.
  if ($.getppid() !== parent) break;
  let line = '|False';
  try {
    const app = $.NSWorkspace.sharedWorkspace.frontmostApplication;
    if (app && !app.isNil()) {
      const name = ObjC.unwrap(app.localizedName) || '';
      const file = app.bundleURL.isNil() ? '' : ObjC.unwrap(app.bundleURL.lastPathComponent).replace(/\.app$/i, '');
      line = `${name}|${fullscreen(app.processIdentifier) ? 'True' : 'False'}|${file === name ? '' : file}`;
    }
  } catch (e) { /* app quitting mid-read */ }
  if (line !== last) {
    last = line;
    out.writeData($.NSString.alloc.initWithUTF8String(line + '\n').dataUsingEncoding($.NSUTF8StringEncoding));
  }
  // Not delay(): AppKit only refreshes frontmostApplication while the run loop turns.
  $.NSRunLoop.currentRunLoop.runModeBeforeDate($.NSDefaultRunLoopMode, $.NSDate.dateWithTimeIntervalSinceNow(1));
}
