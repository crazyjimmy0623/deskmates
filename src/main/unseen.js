// Nobody can see the screen: locked, asleep, or switched off after a while with nobody there (Mac:
// IslandController screensAsleep, IslandSpace hidden). What the island has to say waits meanwhile
// (windows.js tellUnseen, isle.js sayNext).

// powerMonitor: Electron's. tell(on): when that changes.
function watchScreen({ powerMonitor, tell, now = Date.now }) {
  const why = new Set(); // 'locked', 'asleep', 'off'
  let changedAt = 0;
  const set = (kind, on) => {
    if (why.has(kind) === on) return;
    const was = why.size > 0;
    if (on) why.add(kind); else why.delete(kind);
    changedAt = now();
    if (was !== why.size > 0) tell(!was);
  };
  powerMonitor.on('lock-screen', () => set('locked', true));
  powerMonitor.on('unlock-screen', () => set('locked', false));
  powerMonitor.on('suspend', () => set('asleep', true));
  powerMonitor.on('resume', () => set('asleep', false));
  return {
    set,
    // Every few seconds, with how long the keyboard and mouse have been still: a notice that never came is
    // made up for, or the island would stay silent for good. (Not right after one: Windows may say it is
    // locking a moment before it is.)
    check(idleSeconds) {
      if (now() - changedAt < 5000) return;
      set('locked', powerMonitor.getSystemIdleState(60) === 'locked');
      if (idleSeconds * 1000 < now() - changedAt - 1000) { set('asleep', false); set('off', false); } // used since
    },
  };
}

// The screen switching off and on: Electron has no event for it, Windows tells a window that asks for it.
const WM_POWERBROADCAST = 0x0218;
const PBT_POWERSETTINGCHANGE = 0x8013;
// GUID_CONSOLE_DISPLAY_STATE, {6fe69556-704a-47a0-8f24-c28d936fda47}: 0 off, 1 on, 2 dimmed.
const DISPLAY_STATE = Buffer.from('5695e66f4a70a0478f24c28d936fda47', 'hex');

// The message's POWERBROADCAST_SETTING (a GUID, the length of what follows, the value): whether the screen
// is off, or null when it is about something else.
function screenOff(bytes) {
  const b = Buffer.from(bytes);
  if (b.length < 24 || !b.subarray(0, 16).equals(DISPLAY_STATE)) return null;
  return b.readUInt32LE(20) === 0;
}

// win: the island's window. tell(off): now, and each time it changes.
function watchDisplay(win, tell) {
  const koffi = require('koffi');
  const at = (b) => b.readBigUInt64LE(0);
  win.hookWindowMessage(WM_POWERBROADCAST, (w, l) => {
    if (w.readUInt32LE(0) !== PBT_POWERSETTINGCHANGE || !at(l)) return;
    const off = screenOff(koffi.decode(at(l), koffi.array('uint8_t', 24)));
    if (off !== null) tell(off);
  });
  const ask = koffi.load('user32.dll').func('uintptr_t __stdcall RegisterPowerSettingNotification(uintptr_t window, const uint8_t *setting, uint32 flags)');
  ask(at(win.getNativeWindowHandle()), DISPLAY_STATE, 0 /* DEVICE_NOTIFY_WINDOW_HANDLE */);
}

module.exports = { watchScreen, watchDisplay, screenOff };
