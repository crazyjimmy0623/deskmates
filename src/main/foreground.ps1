# Report foreground geometry separately from primary-button changes for click-through hover.
# Only the program name is read — never window titles or contents.
param([int]$ParentPid = 0)
$ErrorActionPreference = 'SilentlyContinue'
Add-Type @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class Fg {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [StructLayout(LayoutKind.Sequential)] public struct MONITORINFO { public int cbSize; public RECT rcMonitor; public RECT rcWork; public uint dwFlags; }
  [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr h);
  [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int key);
  [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern IntPtr MonitorFromWindow(IntPtr h, uint flags);
  [DllImport("user32.dll")] public static extern bool GetMonitorInfo(IntPtr m, ref MONITORINFO mi);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int index);
  [StructLayout(LayoutKind.Sequential)] public struct LASTINPUTINFO { public uint cbSize; public uint dwTime; }
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [DllImport("user32.dll")] public static extern bool GetLastInputInfo(ref LASTINPUTINFO li);
  [DllImport("user32.dll")] public static extern bool GetCursorPos(out POINT p);
}
"@
$last = ''
while ($true) {
  if ($ParentPid -and -not (Get-Process -Id $ParentPid -ErrorAction SilentlyContinue)) { exit }
  [void][Fg]::SetThreadDpiAwarenessContext([IntPtr](-4))
  $h = [Fg]::GetForegroundWindow()
  $procId = [uint32]0
  [void][Fg]::GetWindowThreadProcessId($h, [ref]$procId)
  $name = ''
  try { $name = (Get-Process -Id $procId).ProcessName } catch {}
  $sb = New-Object System.Text.StringBuilder 256
  [void][Fg]::GetClassName($h, $sb, 256)
  $cls = $sb.ToString()
  $r = New-Object Fg+RECT
  [void][Fg]::GetWindowRect($h, [ref]$r)
  $mi = New-Object Fg+MONITORINFO
  $mi.cbSize = [System.Runtime.InteropServices.Marshal]::SizeOf($mi)
  [void][Fg]::GetMonitorInfo([Fg]::MonitorFromWindow($h, 2), [ref]$mi)
  # Layered/click-through overlays (desktop pets, widgets) can span the screen without being "full screen".
  $ex = [Fg]::GetWindowLong($h, -20)
  $overlay = (($ex -band 0x80000) -ne 0) -or (($ex -band 0x20) -ne 0)
  $full = (-not $overlay) -and ($cls -ne 'Progman') -and ($cls -ne 'WorkerW') -and ($cls -ne 'Shell_TrayWnd') -and
    ($r.L -le $mi.rcMonitor.L) -and ($r.T -le $mi.rcMonitor.T) -and ($r.R -ge $mi.rcMonitor.R) -and ($r.B -ge $mi.rcMonitor.B)
  $zoom = (-not $overlay) -and [Fg]::IsZoomed($h)
  # A maximized framed window can overshoot all four monitor edges (auto-hidden taskbar).
  if ($zoom -and (([Fg]::GetWindowLong($h, -16) -band 0xC00000) -ne 0)) { $full = $false }
  $x = [int](($mi.rcMonitor.L + $mi.rcMonitor.R) / 2)
  $y = [int](($mi.rcMonitor.T + $mi.rcMonitor.B) / 2)
  # Include the real window rectangle: a snapped or manually sized app can cover the island too.
  $bounds = ''
  if ($h -ne [IntPtr]::Zero -and ($ex -band 0x20) -eq 0 -and
      $cls -notin 'Progman','WorkerW','Shell_TrayWnd','Shell_SecondaryTrayWnd') {
    $bounds = "$($r.L),$($r.T),$($r.R),$($r.B)"
  }
  $line = "$name|$full||$zoom|$x|$y|$procId|$bounds"
  if ($line -ne $last) {
    $last = $line
    [Console]::Out.WriteLine($line)
    [Console]::Out.Flush()
  }
  for ($i = 0; $i -lt 10; $i++) {
    $down = [Fg]::GetAsyncKeyState(1) -lt 0
    $clicked = $down -ne $lastDown
    if ($clicked) {
      [Console]::Out.WriteLine("button|$down")
      $lastDown = $down
    }
    # A key (or the wheel): the keyboard and mouse were used since the last look, but the cursor did not
    # move and the button did not change. Only that something was pressed, never which.
    $li = New-Object Fg+LASTINPUTINFO
    $li.cbSize = 8
    $pt = New-Object Fg+POINT
    if ([Fg]::GetLastInputInfo([ref]$li) -and [Fg]::GetCursorPos([ref]$pt)) {
      if ($null -ne $lastInput -and $li.dwTime -ne $lastInput -and -not $clicked -and $pt.X -eq $lastX -and $pt.Y -eq $lastY) {
        [Console]::Out.WriteLine('input|key')
      }
      $lastInput = $li.dwTime
      $lastX = $pt.X
      $lastY = $pt.Y
    }
    [Console]::Out.Flush()
    Start-Sleep -Milliseconds 75
  }
}
