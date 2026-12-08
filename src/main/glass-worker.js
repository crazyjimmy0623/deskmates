// The orb card's glass, taken off the main thread: a piece of the screen (physical pixels), shrunk
// on the way by GDI's halftone stretch, back as BGRA rows. desktopCapturer grabbed the whole screen
// on the main thread and held it for 300-400 ms, and the card stood still on hover and on leave.
// Our own windows are left out of it by content protection (WDA_EXCLUDEFROMCAPTURE), set by main.
// No CAPTUREBLT: the composed screen already holds layered windows, and that flag makes the grab
// slow and can hold up the screen for other programs taking pictures of it.
const { parentPort } = require('worker_threads');
const koffi = require('koffi');

const user32 = koffi.load('user32.dll');
const gdi32 = koffi.load('gdi32.dll');
const BITMAPINFOHEADER = koffi.struct('BITMAPINFOHEADER', {
  biSize: 'uint32', biWidth: 'int32', biHeight: 'int32', biPlanes: 'uint16', biBitCount: 'uint16',
  biCompression: 'uint32', biSizeImage: 'uint32', biXPelsPerMeter: 'int32', biYPelsPerMeter: 'int32',
  biClrUsed: 'uint32', biClrImportant: 'uint32',
});
const GetDC = user32.func('void* __stdcall GetDC(void* hwnd)');
const ReleaseDC = user32.func('int __stdcall ReleaseDC(void* hwnd, void* dc)');
const CreateCompatibleDC = gdi32.func('void* __stdcall CreateCompatibleDC(void* dc)');
const CreateCompatibleBitmap = gdi32.func('void* __stdcall CreateCompatibleBitmap(void* dc, int w, int h)');
const SelectObject = gdi32.func('void* __stdcall SelectObject(void* dc, void* obj)');
const DeleteObject = gdi32.func('bool __stdcall DeleteObject(void* obj)');
const DeleteDC = gdi32.func('bool __stdcall DeleteDC(void* dc)');
const SetStretchBltMode = gdi32.func('int __stdcall SetStretchBltMode(void* dc, int mode)');
const SetBrushOrgEx = gdi32.func('bool __stdcall SetBrushOrgEx(void* dc, int x, int y, void* old)');
const StretchBlt = gdi32.func('bool __stdcall StretchBlt(void* dst, int x, int y, int w, int h, void* src, int sx, int sy, int sw, int sh, uint32 rop)');
const GetDIBits = gdi32.func('int __stdcall GetDIBits(void* dc, void* bmp, uint32 start, uint32 lines, _Out_ uint8_t* bits, BITMAPINFOHEADER* info, uint32 usage)');

const SRCCOPY = 0x00cc0020, HALFTONE = 4;

function grab({ x, y, width, height, outW, outH }) {
  const screen = GetDC(null);
  const mem = CreateCompatibleDC(screen);
  const bmp = CreateCompatibleBitmap(screen, outW, outH);
  const old = SelectObject(mem, bmp);
  try {
    SetStretchBltMode(mem, HALFTONE);
    SetBrushOrgEx(mem, 0, 0, null);
    if (!StretchBlt(mem, 0, 0, outW, outH, screen, x, y, width, height, SRCCOPY)) throw new Error('StretchBlt failed');
    SelectObject(mem, old);
    const bits = Buffer.alloc(outW * outH * 4);
    const info = { biSize: 40, biWidth: outW, biHeight: -outH, biPlanes: 1, biBitCount: 32, biCompression: 0,
      biSizeImage: 0, biXPelsPerMeter: 0, biYPelsPerMeter: 0, biClrUsed: 0, biClrImportant: 0 };
    if (!GetDIBits(mem, bmp, 0, outH, bits, info, 0)) throw new Error('GetDIBits failed');
    // GDI leaves the alpha byte at 0: opaque, for nativeImage.
    for (let i = 3; i < bits.length; i += 4) bits[i] = 255;
    return bits;
  } finally {
    DeleteObject(bmp);
    DeleteDC(mem);
    ReleaseDC(null, screen);
  }
}

parentPort.on('message', (job) => {
  try {
    const bits = grab(job);
    parentPort.postMessage({ id: job.id, bits, width: job.outW, height: job.outH }, [bits.buffer]);
  } catch (err) {
    parentPort.postMessage({ id: job.id, error: String(err?.message || err) });
  }
});
