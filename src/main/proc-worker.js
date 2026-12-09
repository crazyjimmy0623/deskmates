// The process list, read off the main thread (session-window.js processesAsync). Read every 2 s for
// the GPT / Gemini reviews and Unity, it held the main process 30-45 ms each time, and the drop
// pulled off the bar, which main moves, stood still for those frames.
const { parentPort } = require('worker_threads');
const koffi = require('koffi');

const k32 = koffi.load('kernel32.dll');
const ENTRY = koffi.struct('DM_PROCESSENTRY32W_W', {
  dwSize: 'uint32', cntUsage: 'uint32', th32ProcessID: 'uint32', th32DefaultHeapID: 'uintptr_t',
  th32ModuleID: 'uint32', cntThreads: 'uint32', th32ParentProcessID: 'uint32', pcPriClassBase: 'int32',
  dwFlags: 'uint32', szExeFile: koffi.array('char16_t', 260, 'String'),
});
const snapshot = k32.func('uintptr_t __stdcall CreateToolhelp32Snapshot(uint32 flags, uint32 pid)');
const first = k32.func('bool __stdcall Process32FirstW(uintptr_t snap, _Inout_ DM_PROCESSENTRY32W_W *e)');
const next = k32.func('bool __stdcall Process32NextW(uintptr_t snap, _Inout_ DM_PROCESSENTRY32W_W *e)');
const close = k32.func('bool __stdcall CloseHandle(uintptr_t h)');

// [pid, ppid, exe (lower case)] for every process.
function list() {
  const out = [];
  const snap = snapshot(2 /* TH32CS_SNAPPROCESS */, 0);
  if (!snap || snap === -1 || snap === 0xffffffffffffffff) return out;
  try {
    const e = { dwSize: koffi.sizeof(ENTRY) };
    for (let ok = first(snap, e); ok; ok = next(snap, e)) {
      out.push([e.th32ProcessID, e.th32ParentProcessID, String(e.szExeFile || '').toLowerCase()]);
      e.dwSize = koffi.sizeof(ENTRY);
    }
  } finally {
    close(snap);
  }
  return out;
}

parentPort.on('message', (id) => {
  try { parentPort.postMessage({ id, list: list() }); } catch (err) { parentPort.postMessage({ id, error: String(err?.message || err) }); }
});
