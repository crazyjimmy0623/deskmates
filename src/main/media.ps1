# The system's "now playing" for the island's music card: the media session Windows itself shows by
# the volume flyout (GlobalSystemMediaTransportControlsSessionManager), so Spotify, browsers and most
# players all work. The Mac reads MediaRemote the same way (Watchers.swift MediaControl).
# Prints one JSON line whenever what plays changes (and about once a second while a player updates its
# position); the cover only rides along when it changed. Reads commands from stdin, one a line:
#   play | pause | toggle | next | prev | seek <seconds> | volume <step> | focus
# stdin closing (Deskmates gone) ends it. media.js sends this very script down stdin first (a short
# loader reads it up to a line '#END' and runs it, with $in the reader it used), so it needs no file
# outside app.asar and no param().
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager, Windows.Media.Control, ContentType = WindowsRuntime]
$null = [Windows.Storage.Streams.IRandomAccessStreamWithContentType, Windows.Storage.Streams, ContentType = WindowsRuntime]

# WinRT's IAsyncOperation<T> -> a .NET Task we can wait on (PowerShell 5.1 has no await).
$asTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
  $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
} | Select-Object -First 1
function Await($op, [Type]$type) {
  $task = $asTask.MakeGenericMethod($type).Invoke($null, @($op))
  if (-not $task.Wait(3000)) { throw 'timed out' }
  $task.Result
}

# The system volume (what the Mac's `set volume output volume` does) and bringing the player forward.
Add-Type @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class DeskMedia {
  [ComImport, Guid("5CDF2C82-841E-4546-9722-0CF74078229A"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IAudioEndpointVolume {
    int RegisterControlChangeNotify(IntPtr p); int UnregisterControlChangeNotify(IntPtr p); int GetChannelCount(out uint n);
    int SetMasterVolumeLevel(float db, ref Guid ctx); int SetMasterVolumeLevelScalar(float level, ref Guid ctx);
    int GetMasterVolumeLevel(out float db); int GetMasterVolumeLevelScalar(out float level);
    int SetChannelVolumeLevel(uint ch, float db, ref Guid ctx); int SetChannelVolumeLevelScalar(uint ch, float level, ref Guid ctx);
    int GetChannelVolumeLevel(uint ch, out float db); int GetChannelVolumeLevelScalar(uint ch, out float level);
    int SetMute([MarshalAs(UnmanagedType.Bool)] bool mute, ref Guid ctx); int GetMute([MarshalAs(UnmanagedType.Bool)] out bool mute);
  }
  [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IMMDevice { int Activate(ref Guid iid, int ctx, IntPtr p, [MarshalAs(UnmanagedType.IUnknown)] out object o); }
  [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IMMDeviceEnumerator { int EnumAudioEndpoints(int flow, int mask, out IntPtr list); int GetDefaultAudioEndpoint(int flow, int role, out IMMDevice dev); }
  [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class MMDeviceEnumerator { }

  // step in percent, like the Mac's +-6; going up also unmutes (as the volume keys do).
  public static void Nudge(int step) {
    var en = (IMMDeviceEnumerator)new MMDeviceEnumerator();
    IMMDevice dev;
    Marshal.ThrowExceptionForHR(en.GetDefaultAudioEndpoint(0, 1, out dev));
    Guid iid = typeof(IAudioEndpointVolume).GUID, ctx = Guid.Empty;
    object o;
    Marshal.ThrowExceptionForHR(dev.Activate(ref iid, 23, IntPtr.Zero, out o));
    var v = (IAudioEndpointVolume)o;
    float level;
    v.GetMasterVolumeLevelScalar(out level);
    level = Math.Max(0f, Math.Min(1f, level + step / 100f));
    v.SetMasterVolumeLevelScalar(level, ref ctx);
    if (step > 0) v.SetMute(false, ref ctx);
  }

  delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr l);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint cmd);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);

  [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int index);
  [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int attr, out int value, int size);

  // A window's AppUserModelID (PKEY_AppUserModel_ID): a browser's installed web app has its own
  // ("Chrome._crx_..."), the same the media session names, though it runs in the browser's processes.
  [StructLayout(LayoutKind.Sequential)] struct PropKey { public Guid fmt; public uint pid; }
  [StructLayout(LayoutKind.Sequential)] struct PropVar { public ushort vt, r1, r2, r3; public IntPtr p, p2; }
  [ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IPropertyStore {
    int GetCount(out uint n);
    int GetAt(uint i, out PropKey k);
    int GetValue(ref PropKey k, out PropVar v);
  }
  [DllImport("shell32.dll")] static extern int SHGetPropertyStoreForWindow(IntPtr h, ref Guid iid, [MarshalAs(UnmanagedType.Interface)] out IPropertyStore store);
  [DllImport("ole32.dll")] static extern int PropVariantClear(ref PropVar v);
  static string AppId(IntPtr h) {
    try {
      var iid = new Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99");
      IPropertyStore store;
      if (SHGetPropertyStoreForWindow(h, ref iid, out store) != 0 || store == null) return "";
      var key = new PropKey { fmt = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3"), pid = 5 };
      PropVar v;
      string id = "";
      if (store.GetValue(ref key, out v) == 0) {
        if (v.vt == 31 && v.p != IntPtr.Zero) id = Marshal.PtrToStringUni(v.p);
        PropVariantClear(ref v);
      }
      Marshal.ReleaseComObject(store);
      return id ?? "";
    } catch { return ""; }
  }

  // A window of one of these processes that has a taskbar button (not a tool window, not a hidden
  // Store-app shell), the one whose title holds the song if there is one (a browser's window showing
  // the playing tab: the Mac goes as far as switching tabs).
  public static bool Focus(int[] pids, string title, string app) {
    IntPtr best = IntPtr.Zero;
    bool titled = false, own = false;
    EnumWindows((h, l) => {
      if (!IsWindowVisible(h) || GetWindow(h, 4) != IntPtr.Zero) return true;
      int ex = GetWindowLong(h, -20);
      if ((ex & 0x80) != 0 && (ex & 0x40000) == 0) return true;
      int cloaked;
      if (DwmGetWindowAttribute(h, 14, out cloaked, 4) == 0 && cloaked != 0) return true;
      uint pid;
      GetWindowThreadProcessId(h, out pid);
      if (Array.IndexOf(pids, (int)pid) < 0) return true;
      var sb = new StringBuilder(512);
      if (GetWindowText(h, sb, 512) == 0) return true;
      // The app's own window (an installed web app) first, then one showing the song in its title.
      if (own) return true;
      if (app.Contains("_crx_") && string.Equals(AppId(h), app, StringComparison.OrdinalIgnoreCase)) { best = h; own = true; return true; }
      bool t = title.Length > 0 && sb.ToString().IndexOf(title, StringComparison.OrdinalIgnoreCase) >= 0;
      if (best == IntPtr.Zero || (t && !titled)) { best = h; titled = t; }
      return true;
    }, IntPtr.Zero);
    if (best == IntPtr.Zero) return false;
    if (IsIconic(best)) ShowWindow(best, 9);
    // Windows only lets the foreground app hand the foreground on; holding Alt lifts that lock.
    keybd_event(0x12, 0, 0, UIntPtr.Zero);
    SetForegroundWindow(best);
    keybd_event(0x12, 0, 2, UIntPtr.Zero);
    return true;
  }
}
"@

$mgr = Await ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager]::RequestAsync()) ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager])
$propsType = [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionMediaProperties]
$streamType = [Windows.Storage.Streams.IRandomAccessStreamWithContentType]

# The app behind a session id (AppUserModelID): its process name, exe and friendly name. Desktop apps
# give their exe ("Spotify.exe") or a short name ("Chrome", "MSEdge"); Store apps "Family!App".
$apps = @{}
# A Store app's tile picture (its exe often carries only a blank one): the file for the manifest's
# Square44x44Logo nearest 64 px, on a dark taskbar ("unplated", not the light one).
function Find-Logo($dir, $rel) {
  if (-not $rel) { return '' }
  $base = [IO.Path]::GetFileNameWithoutExtension($rel)
  $ext = [IO.Path]::GetExtension($rel)
  $best = ''
  $top = -1000
  foreach ($f in Get-ChildItem -LiteralPath (Join-Path $dir (Split-Path $rel)) -Filter "$base*$ext" -ErrorAction SilentlyContinue) {
    $n = $f.Name
    $score = if ($n -match 'targetsize-(\d+)') { 100 - [Math]::Abs([int]$Matches[1] - 64) }
      elseif ($n -match 'scale-(\d+)') { 50 - [Math]::Abs(44 * [int]$Matches[1] / 100 - 64) }
      else { 0 }
    if ($n -match 'altform-unplated') { $score += 5 }
    if ($n -match 'light') { $score -= 10 }
    if ($score -gt $top) { $top = $score; $best = $f.FullName }
  }
  return $best
}
$KNOWN = @{ 'chrome' = 'chrome'; 'msedge' = 'msedge'; '308046B0AF4A39CB' = 'firefox'; '6F193CCC56814779' = 'firefox' }
function Resolve-App([string]$id) {
  if ($apps.ContainsKey($id)) { return $apps[$id] }
  $info = @{ proc = ''; exe = ''; name = ''; logo = '' }
  try {
    if ($id.Contains('!')) {
      $family, $appId = $id.Split('!', 2)
      $pkg = Get-AppxPackage | Where-Object { $_.PackageFamilyName -eq $family } | Select-Object -First 1
      if ($pkg) {
        [xml]$m = Get-Content -LiteralPath (Join-Path $pkg.InstallLocation 'AppxManifest.xml') -Raw
        $a = @($m.Package.Applications.Application) | Where-Object { $_.Id -eq $appId } | Select-Object -First 1
        if ($a -and $a.Executable) {
          $info.exe = Join-Path $pkg.InstallLocation $a.Executable
          $info.proc = [IO.Path]::GetFileNameWithoutExtension($a.Executable)
        }
        if ($a) { $info.logo = Find-Logo $pkg.InstallLocation $a.VisualElements.Square44x44Logo }
      }
    } else {
      # A web app installed from the browser (YouTube Music as an app): "Chrome._crx_<id>", the browser's.
      $base = $id -replace '\._crx_.*$', ''
      $name = if ($KNOWN.ContainsKey($base)) { $KNOWN[$base] } else { $base -replace '\.exe$', '' }
      $p = Get-Process -Name $name -ErrorAction SilentlyContinue | Where-Object { $_.Path } | Select-Object -First 1
      if ($p) { $info.proc = $p.ProcessName; $info.exe = $p.Path }
    }
    if ($info.exe) { $info.name = [Diagnostics.FileVersionInfo]::GetVersionInfo($info.exe).FileDescription }
  } catch {}
  $apps[$id] = $info
  return $info
}

# Every non-ASCII character as \uXXXX: the line stays plain ASCII whatever the console code page is.
function Write-Line($obj) {
  $json = ConvertTo-Json $obj -Compress
  $json = [regex]::Replace($json, '[^\x00-\x7F]', { param($c) '\u{0:x4}' -f [int][char]$c.Value })
  [Console]::Out.WriteLine($json)
  [Console]::Out.Flush()
}

# The session to show: the system's current one, unless it is paused and another one plays.
# Recording the showreel (showreel.ps1 sets DESKMATES_MEDIA_APP): only the player whose id holds that,
# whatever else on this computer has a session (a paused video in a browser would be picked instead).
$only = $env:DESKMATES_MEDIA_APP
function Get-Session {
  if ($only) {
    foreach ($s in $mgr.GetSessions()) { if ($s.SourceAppUserModelId -like "*$only*") { return $s } }
    return $null
  }
  $cur = $mgr.GetCurrentSession()
  $playing = 4 # GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing
  if ($cur -and [int]$cur.GetPlaybackInfo().PlaybackStatus -eq $playing) { return $cur }
  foreach ($s in $mgr.GetSessions()) { if ([int]$s.GetPlaybackInfo().PlaybackStatus -eq $playing) { return $s } }
  return $cur
}

# The stream comes back as a bare COM object PowerShell can't see into: going through reflection makes
# .NET cast it to the interface it needs.
$asStream = [System.IO.WindowsRuntimeStreamExtensions].GetMethod('AsStreamForRead', [type[]]@([Windows.Storage.Streams.IInputStream]))
$contentType = [Windows.Storage.Streams.IContentTypeProvider].GetProperty('ContentType')
function Read-Art($props) {
  if (-not $props.Thumbnail) { return '' }
  $stream = Await ($props.Thumbnail.OpenReadAsync()) $streamType
  $net = $asStream.Invoke($null, @($stream))
  try {
    $mem = New-Object IO.MemoryStream
    $net.CopyTo($mem)
    if ($mem.Length -eq 0) { return '' }
    $type = $contentType.GetValue($stream)
    if (-not $type) { $type = 'image/png' }
    return "data:$type;base64," + [Convert]::ToBase64String($mem.ToArray())
  } finally { $net.Dispose() }
}

$last = ''
$trackKey = $null
$artTries = 0
$artSent = $null
function Read-State {
  $s = Get-Session
  $props = if ($s) { Await ($s.TryGetMediaPropertiesAsync()) $propsType } else { $null }
  if (-not $props -or -not $props.Title) {
    # Nothing playing (no session, or one without a title: the Mac shows nothing then either).
    if ($last -ne 'none') { $script:last = 'none'; $script:trackKey = $null; $script:artSent = $null; Write-Line @{ title = '' } }
    return
  }
  $info = $s.GetPlaybackInfo()
  $tl = $s.GetTimelineProperties()
  $app = Resolve-App $s.SourceAppUserModelId
  $duration = ($tl.EndTime - $tl.StartTime).TotalSeconds
  $elapsed = ($tl.Position - $tl.StartTime).TotalSeconds
  # When the player said where it was (some leave it unset: then it is now).
  $stamp = if ($tl.LastUpdatedTime.Year -gt 2000) { $tl.LastUpdatedTime.ToUnixTimeMilliseconds() } else { [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() }
  $state = [ordered]@{
    title = $props.Title; artist = $props.Artist; album = $props.AlbumTitle
    app = $s.SourceAppUserModelId; name = $app.name; exe = $app.exe; logo = $app.logo
    playing = ([int]$info.PlaybackStatus -eq 4)
    elapsed = [Math]::Round([Math]::Max(0, $elapsed), 2); duration = [Math]::Round([Math]::Max(0, $duration), 2)
    stamp = $stamp; rate = if ($info.PlaybackRate) { [double]$info.PlaybackRate } else { 0 }
    # What the player says it is: 0 unknown, 1 music, 2 video, 3 image. (A browser says music for
    # everything, a video too: music.js isMusic goes by more than this.)
    type = [int]$info.PlaybackType
  }
  # A new song: read its cover over the next few seconds (the picture often comes a moment after the
  # title); send it only when it is different from the one already sent.
  $key = "$($state.app)|$($state.title)|$($state.artist)|$($state.duration)"
  if ($key -ne $trackKey) { $script:trackKey = $key; $script:artTries = 4 }
  if ($artTries -gt 0) {
    $script:artTries--
    $art = ''
    try { $art = Read-Art $props } catch {}
    if ($art -ne $artSent) { $state.art = $art; $script:artSent = $art }
  }
  $line = ConvertTo-Json $state -Compress
  if ($line -ne $last -or $state.Contains('art')) { $script:last = $line; Write-Line $state }
}

function Send-Command([string]$line) {
  $cmd, $arg = $line.Trim().Split(' ', 2)
  if ($cmd -eq 'volume') { [DeskMedia]::Nudge([int]$arg); return }
  $s = Get-Session
  if (-not $s) { return }
  switch ($cmd) {
    'play' { $op = $s.TryPlayAsync() }
    'pause' { $op = $s.TryPauseAsync() }
    'toggle' { $op = $s.TryTogglePlayPauseAsync() }
    'next' { $op = $s.TrySkipNextAsync() }
    'prev' { $op = $s.TrySkipPreviousAsync() }
    'seek' {
      $tl = $s.GetTimelineProperties()
      $op = $s.TryChangePlaybackPositionAsync($tl.StartTime.Ticks + [long]([double]$arg * 10000000))
    }
    'focus' {
      $app = Resolve-App $s.SourceAppUserModelId
      if (-not $app.proc) { return }
      # Never Deskmates' own windows (run from source it is an electron.exe too).
      $self = [int]$env:DESKMATES_PID
      $pids = [int[]]@(Get-Process -Name $app.proc -ErrorAction SilentlyContinue | Where-Object { $_.Id -ne $self } | ForEach-Object { $_.Id })
      $title = (Await ($s.TryGetMediaPropertiesAsync()) $propsType).Title
      if ($pids.Count) { [void][DeskMedia]::Focus($pids, [string]$title, [string]$s.SourceAppUserModelId) }
      return
    }
    default { return }
  }
  [void](Await $op ([bool]))
}

if (-not $in) { $in = New-Object IO.StreamReader([Console]::OpenStandardInput(), (New-Object Text.UTF8Encoding($false))) }
$pending = $in.ReadLineAsync()
$next = [DateTime]::UtcNow
while ($true) {
  $wait = [Math]::Max(0, [int]($next - [DateTime]::UtcNow).TotalMilliseconds)
  if ($pending.Wait($wait)) {
    $line = $pending.Result
    if ($null -eq $line) { break } # Deskmates is gone
    try { Send-Command $line } catch {}
    $pending = $in.ReadLineAsync()
    # Look again shortly: the player takes a moment to say it skipped or paused.
    $next = [DateTime]::UtcNow.AddMilliseconds(300)
    continue
  }
  try { Read-State } catch { Write-Line @{ error = "$_" } }
  $next = [DateTime]::UtcNow.AddMilliseconds(1000)
}
