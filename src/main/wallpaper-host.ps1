# The desktop wallpaper's Win32 side (src/main/wallpaper.js talks to it over stdin/stdout).
# One command per line in, one JSON line out:
#   attach <hwnd> <x> <y> <w> <h>   put that window behind the desktop icons, at x,y,w,h (physical px)
#   detach <hwnd>                    take it out again, hidden (before the system wallpaper changes)
#   alive <hwnd> ...                 1/0 each: still sitting behind the icons (Explorer restarts drop it)
#   covered <pids> <x,y,w,h;...>     1/0 per display: a window (not ours) covers all of it
#   getwall / setwall <style> <path> the system wallpaper (path, WallpaperStyle, TileWallpaper)
#   clicks 1|0                       watch for clicks on the bare desktop (the live wallpaper's ripples):
#                                    each one is a line of its own, {"ev":"click","x":..,"y":..} (physical px)
# It exits when stdin closes, i.e. when Deskmates goes away. Only window classes and rectangles are
# read, never titles or contents.
$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @"
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Threading;
using Microsoft.Win32;
public static class Wall {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [StructLayout(LayoutKind.Sequential)] public struct MONITORINFO { public int cbSize; public RECT rcMonitor; public RECT rcWork; public uint dwFlags; }
  [DllImport("user32.dll")] static extern IntPtr SetProcessDpiAwarenessContext(IntPtr c);
  [DllImport("user32.dll")] static extern IntPtr FindWindow(string c, string n);
  [DllImport("user32.dll")] static extern IntPtr FindWindowEx(IntPtr p, IntPtr after, string c, string n);
  [DllImport("user32.dll")] static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr l);
  [DllImport("user32.dll")] static extern IntPtr SetParent(IntPtr c, IntPtr p);
  [DllImport("user32.dll")] static extern IntPtr GetParent(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsWindow(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] static extern int MapWindowPoints(IntPtr from, IntPtr to, ref POINT p, int n);
  [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] static extern IntPtr GetLong(IntPtr h, int i);
  [DllImport("user32.dll", EntryPoint = "SetWindowLongPtrW")] static extern IntPtr SetLong(IntPtr h, int i, IntPtr v);
  [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int hh, uint f);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] static extern IntPtr MonitorFromRect(ref RECT r, uint f);
  [DllImport("user32.dll")] static extern bool GetMonitorInfo(IntPtr m, ref MONITORINFO mi);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool SystemParametersInfo(uint a, uint b, string c, uint f);
  [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int a, out int v, int size);
  [DllImport("user32.dll")] static extern short GetAsyncKeyState(int vk);
  [DllImport("user32.dll")] static extern bool GetCursorPos(out POINT p);
  [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(POINT p);
  [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr h, uint flags);
  [DllImport("user32.dll")] static extern int GetSystemMetrics(int i);

  // stdout, shared by the answers and the click thread (one whole line at a time).
  static System.IO.TextWriter Out;
  public static void SetOut(System.IO.TextWriter w) { Out = System.IO.TextWriter.Synchronized(w); }
  public static void Emit(string line) { Out.WriteLine(line); Out.Flush(); }

  public static void Init() { try { SetProcessDpiAwarenessContext(new IntPtr(-4)); } catch { } }
  static string Cls(IntPtr h) { var s = new StringBuilder(256); GetClassName(h, s, 256); return s.ToString(); }

  // The layer between the system wallpaper and the icons. Progman is asked (0x052C) to make one.
  // Windows 11 24H2 and later: a WorkerW inside Progman, behind SHELLDLL_DefView.
  // Before that: a top-level WorkerW right after the one that holds SHELLDLL_DefView.
  public static IntPtr Host() {
    IntPtr pm = FindWindow("Progman", null), r;
    if (pm == IntPtr.Zero) return IntPtr.Zero;
    SendMessageTimeout(pm, 0x052C, IntPtr.Zero, IntPtr.Zero, 0, 1000, out r);
    SendMessageTimeout(pm, 0x052C, new IntPtr(0xD), new IntPtr(1), 0, 1000, out r);
    IntPtr inner = FindWindowEx(pm, IntPtr.Zero, "WorkerW", null);
    if (inner != IntPtr.Zero) return inner;
    IntPtr found = IntPtr.Zero;
    EnumWindows((h, l) => {
      if (FindWindowEx(h, IntPtr.Zero, "SHELLDLL_DefView", null) != IntPtr.Zero) {
        IntPtr w = FindWindowEx(IntPtr.Zero, h, "WorkerW", null);
        if (w != IntPtr.Zero) { found = w; return false; }
      }
      return true;
    }, IntPtr.Zero);
    return found != IntPtr.Zero ? found : pm;
  }

  public static string Attach(long hwnd, int x, int y, int w, int h) {
    IntPtr me = new IntPtr(hwnd), host = Host();
    if (host == IntPtr.Zero || !IsWindow(me)) return "\"no host\"";
    // A child window now: no caption, no taskbar button, never activated.
    long st = GetLong(me, -16).ToInt64();
    st = (st & ~0x80000000L & ~0x00C00000L & ~0x00040000L) | 0x40000000L; // -POPUP -CAPTION -THICKFRAME +CHILD
    SetLong(me, -16, new IntPtr(st));
    long ex = GetLong(me, -20).ToInt64();
    ex = (ex & ~0x00040000L) | 0x08000000L | 0x00000080L; // -APPWINDOW +NOACTIVATE +TOOLWINDOW
    SetLong(me, -20, new IntPtr(ex));
    if (GetParent(me) != host) SetParent(me, host);
    // Snapped to the display it is on (DIP -> px rounding can be a pixel out).
    RECT want = new RECT { L = x, T = y, R = x + w, B = y + h };
    MONITORINFO mi = new MONITORINFO(); mi.cbSize = Marshal.SizeOf(mi);
    if (GetMonitorInfo(MonitorFromRect(ref want, 2), ref mi)) { RECT m = mi.rcMonitor; x = m.L; y = m.T; w = m.R - m.L; h = m.B - m.T; }
    Place(me, host, x, y, w, h);
    return "\"" + Cls(host) + "\"";
  }

  // Out from behind the icons, hidden, a plain top-level window again. Setting the system wallpaper
  // makes Explorer rebuild its WorkerW (24H2), which would take a child window down with it.
  public static string Detach(long hwnd) {
    IntPtr me = new IntPtr(hwnd);
    if (!IsWindow(me)) return "false";
    ShowWindow(me, 0);
    SetParent(me, IntPtr.Zero);
    long st = GetLong(me, -16).ToInt64();
    SetLong(me, -16, new IntPtr((st & ~0x40000000L) | 0x80000000L)); // -CHILD +POPUP
    return "true";
  }

  // Screen coordinates -> the host's, and on top of anything else sitting in it.
  static void Place(IntPtr me, IntPtr host, int x, int y, int w, int h) {
    POINT p = new POINT { X = x, Y = y };
    MapWindowPoints(IntPtr.Zero, host, ref p, 1);
    SetWindowPos(me, IntPtr.Zero, p.X, p.Y, w, h, 0x0010 | 0x0020 | 0x0040); // NOACTIVATE FRAMECHANGED SHOWWINDOW
  }

  public static string Alive(string[] hwnds) {
    IntPtr pm = FindWindow("Progman", null);
    var sb = new StringBuilder("[");
    for (int i = 0; i < hwnds.Length; i++) {
      IntPtr me = new IntPtr(long.Parse(hwnds[i]));
      IntPtr p = IsWindow(me) ? GetParent(me) : IntPtr.Zero;
      bool ok = p != IntPtr.Zero && IsWindow(p) && pm != IntPtr.Zero && (p == pm || GetParent(p) == pm || Cls(p) == "WorkerW");
      sb.Append(i > 0 ? "," : "").Append(ok ? "1" : "0");
    }
    return sb.Append("]").ToString();
  }

  static readonly HashSet<string> Shell = new HashSet<string> { "Progman", "WorkerW", "Shell_TrayWnd", "Shell_SecondaryTrayWnd", "Windows.UI.Core.CoreWindow", "XamlExplorerHostIslandWindow" };

  // Per display: does some ordinary window (visible, not minimised or cloaked, not click-through,
  // not one of ours) cover its whole work area? Maximised and full-screen windows do.
  public static string Covered(string pidList, string rects) {
    var ours = new HashSet<uint>();
    foreach (var s in pidList.Split(',')) { uint v; if (uint.TryParse(s, out v)) ours.Add(v); }
    var works = new List<RECT>();
    foreach (var s in rects.Split(';')) {
      var n = s.Split(',');
      if (n.Length != 4) continue;
      RECT r = new RECT { L = int.Parse(n[0]), T = int.Parse(n[1]) };
      r.R = r.L + int.Parse(n[2]); r.B = r.T + int.Parse(n[3]);
      MONITORINFO mi = new MONITORINFO(); mi.cbSize = Marshal.SizeOf(mi);
      GetMonitorInfo(MonitorFromRect(ref r, 2), ref mi);
      works.Add(mi.rcWork);
    }
    var hit = new bool[works.Count];
    EnumWindows((h, l) => {
      if (!IsWindowVisible(h) || IsIconic(h)) return true;
      int cloaked; if (DwmGetWindowAttribute(h, 14, out cloaked, 4) == 0 && cloaked != 0) return true;
      long ex = GetLong(h, -20).ToInt64();
      if ((ex & 0x20) != 0) return true; // click-through overlays
      uint pid; GetWindowThreadProcessId(h, out pid);
      if (ours.Contains(pid) || Shell.Contains(Cls(h))) return true;
      RECT r; if (!GetWindowRect(h, out r)) return true;
      for (int i = 0; i < works.Count; i++) {
        RECT m = works[i];
        if (r.L <= m.L && r.T <= m.T && r.R >= m.R && r.B >= m.B) hit[i] = true;
      }
      return true;
    }, IntPtr.Zero);
    var sb = new StringBuilder("[");
    for (int i = 0; i < hit.Length; i++) sb.Append(i > 0 ? "," : "").Append(hit[i] ? "1" : "0");
    return sb.Append("]").ToString();
  }

  // Clicks on the desktop itself: the left button going down (the right one when they are swapped)
  // where the top-level window under the cursor is Progman or WorkerW (the icons and the wallpaper,
  // ours included). Not on other windows or the taskbar. Polled ~60 times a second, only while on.
  static volatile bool clicksOn;
  static Thread clickThread;
  public static string Clicks(bool on) {
    clicksOn = on;
    if (on && clickThread == null) {
      clickThread = new Thread(() => {
        bool was = false;
        while (true) {
          if (!clicksOn) { was = false; Thread.Sleep(250); continue; }
          Thread.Sleep(16);
          int vk = GetSystemMetrics(23) != 0 ? 0x02 : 0x01; // SM_SWAPBUTTON
          bool down = (GetAsyncKeyState(vk) & 0x8000) != 0;
          if (down && !was) {
            POINT p;
            if (GetCursorPos(out p)) {
              IntPtr root = GetAncestor(WindowFromPoint(p), 2); // GA_ROOT
              string c = root == IntPtr.Zero ? "" : Cls(root);
              if (c == "Progman" || c == "WorkerW") {
                try { Emit("{\"ev\":\"click\",\"x\":" + p.X + ",\"y\":" + p.Y + "}"); } catch { }
              }
            }
          }
          was = down;
        }
      });
      clickThread.IsBackground = true;
      clickThread.Start();
    }
    return on ? "true" : "false";
  }

  static string Q(string s) { return "\"" + (s ?? "").Replace("\\", "\\\\").Replace("\"", "\\\"") + "\""; }

  public static string GetWall() {
    using (var k = Registry.CurrentUser.OpenSubKey(@"Control Panel\Desktop")) {
      return "{\"path\":" + Q(k.GetValue("WallPaper") as string) + ",\"style\":" + Q(k.GetValue("WallpaperStyle") as string) + ",\"tile\":" + Q(k.GetValue("TileWallpaper") as string) + "}";
    }
  }

  // style: WallpaperStyle ("10" fill, "6" fit, "2" stretch, "0" centre/tile, "22" span); tile "0"/"1".
  public static string SetWall(string style, string tile, string path) {
    using (var k = Registry.CurrentUser.OpenSubKey(@"Control Panel\Desktop", true)) {
      if (style != "-") k.SetValue("WallpaperStyle", style);
      if (tile != "-") k.SetValue("TileWallpaper", tile);
    }
    return SystemParametersInfo(0x0014, 0, path, 0x01 | 0x02) ? "true" : "false";
  }
}
"@
[Wall]::Init()
# UTF-8 both ways (paths can be Chinese); the console's own code page would mangle them.
$utf8 = New-Object System.Text.UTF8Encoding $false
$in = New-Object System.IO.StreamReader ([Console]::OpenStandardInput()), $utf8
$stdout = New-Object System.IO.StreamWriter ([Console]::OpenStandardOutput()), $utf8
[Wall]::SetOut($stdout)
while ($true) {
  $line = $in.ReadLine()
  if ($null -eq $line) { exit }
  $parts = $line.Trim().Split(' ')
  $id = $parts[0]
  $out = 'null'
  $err = $null
  try {
    switch ($parts[1]) {
      'attach' { $out = [Wall]::Attach([long]$parts[2], [int]$parts[3], [int]$parts[4], [int]$parts[5], [int]$parts[6]) }
      'detach' { $out = [Wall]::Detach([long]$parts[2]) }
      'alive' { $out = [Wall]::Alive([string[]]($parts | Select-Object -Skip 2)) }
      'covered' { $out = [Wall]::Covered($parts[2], $parts[3]) }
      'getwall' { $out = [Wall]::GetWall() }
      'clicks' { $out = [Wall]::Clicks($parts[2] -eq '1') }
      # The path may hold spaces: everything after the style and tile.
      'setwall' { $out = [Wall]::SetWall($parts[2], $parts[3], (($parts | Select-Object -Skip 4) -join ' ')) }
      default { $err = 'unknown' }
    }
  } catch { $err = $_.Exception.Message }
  if ($err) { $out = 'null'; $e = ',"error":"' + ($err -replace '["\\\r\n]', ' ') + '"' } else { $e = '' }
  [Wall]::Emit('{"id":' + $id + ',"r":' + $out + $e + '}')
}
