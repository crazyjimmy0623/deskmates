// Clicking an AI row on the card jumps to the window that session runs in (Mac: SessionFocus in
// Readers/WindowFocus.swift, which finds the terminal tab by its tty). Windows has no tty, so:
//  1. when a hook's request arrives, its TCP port says which process sent it (the TCP table's owner);
//     a hook run through curl and a shell is followed up to the agent itself (curl exits at once);
//  2. on a click, that process's console host gives the window: a classic console's own window, or a
//     Windows Terminal window (the owner of the ConPTY's hidden PseudoConsoleWindow); else the nearest
//     ancestor with a window of its own (VS Code's terminal, an IDE plugin).
// Windows Terminal can't be told which tab to show, so it comes forward on whatever tab it was on.
// Only process ids, exe names and window classes are read: never titles or contents.

let api;
function load() {
  if (api !== undefined) return api;
  api = null;
  if (process.platform !== 'win32') return api;
  try {
    const koffi = require('koffi');
    const k32 = koffi.load('kernel32.dll');
    const u32 = koffi.load('user32.dll');
    const ip = koffi.load('iphlpapi.dll');
    const nt = koffi.load('ntdll.dll');
    const ENTRY = koffi.struct('DM_PROCESSENTRY32W', {
      dwSize: 'uint32', cntUsage: 'uint32', th32ProcessID: 'uint32', th32DefaultHeapID: 'uintptr_t',
      th32ModuleID: 'uint32', cntThreads: 'uint32', th32ParentProcessID: 'uint32', pcPriClassBase: 'int32',
      dwFlags: 'uint32', szExeFile: koffi.array('char16_t', 260, 'String'),
    });
    const EnumProc = koffi.proto('bool __stdcall DM_EnumProc(uintptr_t hwnd, intptr_t lp)');
    api = {
      koffi, ENTRY, EnumProc,
      tcpTable: ip.func('uint32 __stdcall GetExtendedTcpTable(_Out_ uint8_t *table, _Inout_ uint32_t *size, int order, uint32 af, int cls, uint32 reserved)'),
      snapshot: k32.func('uintptr_t __stdcall CreateToolhelp32Snapshot(uint32 flags, uint32 pid)'),
      first: k32.func('bool __stdcall Process32FirstW(uintptr_t snap, _Inout_ DM_PROCESSENTRY32W *e)'),
      next: k32.func('bool __stdcall Process32NextW(uintptr_t snap, _Inout_ DM_PROCESSENTRY32W *e)'),
      close: k32.func('bool __stdcall CloseHandle(uintptr_t h)'),
      open: k32.func('uintptr_t __stdcall OpenProcess(uint32 access, bool inherit, uint32 pid)'),
      query: nt.func('int32 __stdcall NtQueryInformationProcess(uintptr_t h, int cls, _Out_ uintptr_t *out, uint32 size, _Out_ uint32 *ret)'),
      queryBuf: nt.func('NtQueryInformationProcess', 'int32', ['uintptr_t', 'int', koffi.out(koffi.pointer('uint8_t')), 'uint32', koffi.out(koffi.pointer('uint32'))]),
      enumWindows: u32.func('bool __stdcall EnumWindows(DM_EnumProc *cb, intptr_t lp)'),
      threadPid: u32.func('uint32 __stdcall GetWindowThreadProcessId(uintptr_t hwnd, _Out_ uint32 *pid)'),
      visible: u32.func('bool __stdcall IsWindowVisible(uintptr_t hwnd)'),
      isWindow: u32.func('bool __stdcall IsWindow(uintptr_t hwnd)'),
      owner: u32.func('uintptr_t __stdcall GetWindow(uintptr_t hwnd, uint32 cmd)'),
      className: u32.func('int __stdcall GetClassNameW(uintptr_t hwnd, _Out_ char16_t *buf, int n)'),
      textLength: u32.func('int __stdcall GetWindowTextLengthW(uintptr_t hwnd)'),
      iconic: u32.func('bool __stdcall IsIconic(uintptr_t hwnd)'),
      show: u32.func('bool __stdcall ShowWindow(uintptr_t hwnd, int cmd)'),
      setForeground: u32.func('bool __stdcall SetForegroundWindow(uintptr_t hwnd)'),
      foreground: u32.func('uintptr_t __stdcall GetForegroundWindow()'),
      key: u32.func('void __stdcall keybd_event(uint8_t vk, uint8_t scan, uint32 flags, uintptr_t extra)'),
    };
  } catch {
    api = null;
  }
  return api;
}

// The process on the other end of a request from 127.0.0.1:<port> to our server on <serverPort>.
function pidOfPort(port, serverPort) {
  const a = load();
  if (!a || !port) return 0;
  const size = [0];
  a.tcpTable(null, size, 0, 2 /* AF_INET */, 5 /* TCP_TABLE_OWNER_PID_ALL */, 0);
  for (let tries = 0; tries < 3 && size[0]; tries++) {
    const buf = Buffer.alloc(size[0] + 4096);
    size[0] = buf.length;
    if (a.tcpTable(buf, size, 0, 2, 5, 0) !== 0) continue;
    const n = buf.readUInt32LE(0);
    const net = (v) => ((v & 0xff) << 8) | ((v >> 8) & 0xff); // the ports are in network byte order
    for (let i = 0; i < n; i++) {
      const o = 4 + i * 24;
      if (net(buf.readUInt32LE(o + 8)) === port && net(buf.readUInt32LE(o + 16)) === serverPort) return buf.readUInt32LE(o + 20);
    }
    return 0;
  }
  return 0;
}

function processes() {
  const a = load();
  const out = new Map();
  const snap = a.snapshot(2 /* TH32CS_SNAPPROCESS */, 0);
  if (!snap || snap === -1 || snap === 0xffffffffffffffff) return out;
  try {
    const e = { dwSize: a.koffi.sizeof(a.ENTRY) };
    for (let ok = a.first(snap, e); ok; ok = a.next(snap, e)) {
      out.set(e.th32ProcessID, { ppid: e.th32ParentProcessID, exe: String(e.szExeFile || '').toLowerCase() });
      e.dwSize = a.koffi.sizeof(a.ENTRY);
    }
  } finally {
    a.close(snap);
  }
  return out;
}

// The hook's sender, or for a hook run through curl and a shell, the agent above them.
const RELAY = new Set(['curl.exe', 'cmd.exe', 'powershell.exe', 'pwsh.exe', 'bash.exe', 'sh.exe', 'conhost.exe', 'openconsole.exe']);
function sessionPid(port, serverPort) {
  try {
    let pid = pidOfPort(port, serverPort);
    if (!pid) return 0;
    const all = processes();
    for (let i = 0; i < 8 && RELAY.has(all.get(pid)?.exe); i++) {
      const up = all.get(pid)?.ppid;
      if (!up || !all.has(up)) break;
      pid = up;
    }
    return pid;
  } catch {
    return 0;
  }
}

// Top-level windows, front to back: [hwnd, pid].
function windows() {
  const a = load();
  const list = [];
  const cb = a.koffi.register((h) => {
    const pid = [0];
    a.threadPid(h, pid);
    list.push([h, pid[0]]);
    return true;
  }, a.koffi.pointer(a.EnumProc));
  try { a.enumWindows(cb, 0); } finally { a.koffi.unregister(cb); }
  return list;
}

function classOf(h) {
  const buf = Buffer.alloc(256 * 2);
  const n = load().className(h, buf, 256);
  return buf.toString('utf16le', 0, Math.max(0, n) * 2);
}

function consoleHost(pid) {
  const a = load();
  const h = a.open(0x1000 /* PROCESS_QUERY_LIMITED_INFORMATION */, false, pid);
  if (!h) return 0;
  try {
    const out = [0];
    const ret = [0];
    if (a.query(h, 49 /* ProcessConsoleHostProcess */, out, a.koffi.sizeof('uintptr_t'), ret) !== 0) return 0;
    return Number(BigInt(out[0]) & ~3n); // the low bits are flags
  } finally {
    a.close(h);
  }
}

function windowFor(pid) {
  const a = load();
  const all = windows();
  const host = consoleHost(pid);
  if (host) {
    for (const [h, p] of all) {
      if (p !== host) continue;
      const cls = classOf(h);
      if (cls === 'ConsoleWindowClass' && a.visible(h)) return h;
      if (cls === 'PseudoConsoleWindow') {
        const owner = a.owner(h, 4 /* GW_OWNER */);
        if (owner && a.isWindow(owner)) return owner;
      }
    }
  }
  // An ancestor's own window, front-most first (VS Code, an IDE, a terminal app without ConPTY).
  const tree = processes();
  for (let p = pid, i = 0; p && i < 12; p = tree.get(p)?.ppid, i++) {
    const exe = tree.get(p)?.exe;
    if (!exe || exe === 'explorer.exe' || exe === 'services.exe' || exe === 'svchost.exe') break;
    const hit = all.find(([h, q]) => q === p && a.visible(h) && !a.owner(h, 4) && a.textLength(h) > 0);
    if (hit) return hit[0];
  }
  // A console handed over to Windows Terminal (it is the default terminal): the console host keeps no
  // window and nothing ties the session to one terminal window, so the front-most terminal window.
  if (host) {
    const term = all.find(([h]) => a.visible(h) && classOf(h) === 'CASCADIA_HOSTING_WINDOW_CLASS');
    if (term) return term[0];
  }
  return 0;
}

// Another process's command line (same user), or '' when it can't be read.
function commandLine(pid) {
  const a = load();
  const h = a && a.open(0x1000 /* PROCESS_QUERY_LIMITED_INFORMATION */, false, pid);
  if (!h) return '';
  try {
    const buf = Buffer.alloc(8192);
    const ret = [0];
    // ProcessCommandLineInformation: a UNICODE_STRING whose text follows it in the same buffer.
    if (a.queryBuf(h, 60, buf, buf.length, ret) !== 0) return '';
    const len = buf.readUInt16LE(0);
    const at = a.koffi.sizeof('uintptr_t') * 2;
    return len && at + len <= buf.length ? buf.toString('utf16le', at, at + len) : '';
  } catch {
    return '';
  } finally {
    a.close(h);
  }
}

function raise(h) {
  const a = load();
  if (a.iconic(h)) a.show(h, 9 /* SW_RESTORE */);
  if (a.setForeground(h) && a.foreground() === h) return true;
  // Windows only lets the foreground app hand the foreground over; a tapped Alt counts as input to us.
  a.key(0x12, 0, 0, 0);
  a.key(0x12, 0, 2 /* KEYEUP */, 0);
  return a.setForeground(h);
}

function focusSession(pid) {
  try {
    if (!pid || !load()) return false;
    const h = windowFor(pid);
    return h ? raise(h) : false;
  } catch {
    return false;
  }
}

// processes(), on a worker thread (proc-worker.js), for the reads every few seconds: on the main
// thread they held it (and the drop it moves) 30-45 ms each time. Rejects if the worker can't run.
let worker = null;
const jobs = new Map();
let jobId = 0;
function processesAsync() {
  if (!worker) {
    const { Worker } = require('worker_threads');
    const w = new Worker(require('path').join(__dirname, 'proc-worker.js'));
    worker = w;
    w.unref();
    w.on('message', (m) => {
      const job = jobs.get(m.id);
      jobs.delete(m.id);
      if (!job) return;
      if (m.error) job.reject(new Error(m.error));
      else job.resolve(new Map(m.list.map(([pid, ppid, exe]) => [pid, { ppid, exe }])));
    });
    const fail = (err) => {
      if (worker !== w) return;
      worker = null;
      for (const job of jobs.values()) job.reject(err instanceof Error ? err : new Error('process worker stopped'));
      jobs.clear();
    };
    w.on('error', fail);
    w.on('exit', fail);
  }
  const id = ++jobId;
  return new Promise((resolve, reject) => {
    jobs.set(id, { resolve, reject });
    worker.postMessage(id);
  });
}

// native, windows and raise: for opening a terminal's new window where it was asked for (terminals.js);
// native and classOf: for what lies over the room (cover.js).
module.exports = { sessionPid, focusSession, windowFor, processes, processesAsync, commandLine, available: () => !!load(), native: load, windows, classOf, raise };
