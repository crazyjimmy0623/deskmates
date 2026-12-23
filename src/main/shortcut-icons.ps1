# The shortcuts block's pictures, sharp at any size: Electron only gives a program's icon at 32 px. Asks the
# shell for the icon Explorer shows (IShellItemImageFactory), or takes the one a shortcut names out of its
# file (SHDefExtractIcon). In a process of its own, so a picture that can't be read harms nothing.
# What to do comes in DESKMATES_ICONS, as JSON: [{ key, icon: { file, index } or null, from: [path, ...],
# app: path or null }]. Out, a line of JSON for each: { key, png (base64) or null, name (the program's own) }.
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$todo = $env:DESKMATES_ICONS | ConvertFrom-Json
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @"
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
public static class ShortcutIcon {
  const int Side = 128;
  [StructLayout(LayoutKind.Sequential)] struct SIZE { public int cx, cy; }
  [StructLayout(LayoutKind.Sequential)] struct BITMAP { public int type, width, height, widthBytes; public ushort planes, bitsPixel; public IntPtr bits; }
  [StructLayout(LayoutKind.Sequential)] struct INFO { public uint size; public int width, height; public ushort planes, bitCount; public uint compression, sizeImage; public int xPels, yPels; public uint used, important, color; }
  [ComImport, Guid("bcc18b79-ba16-442f-80c4-8a59c30c463b"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IShellItemImageFactory { [PreserveSig] int GetImage(SIZE size, int flags, out IntPtr bitmap); }
  [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
  static extern void SHCreateItemFromParsingName(string name, IntPtr bind, [MarshalAs(UnmanagedType.LPStruct)] Guid id, [MarshalAs(UnmanagedType.Interface)] out IShellItemImageFactory item);
  [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern int SHDefExtractIconW(string file, int index, uint flags, out IntPtr large, IntPtr small, uint size);
  [DllImport("gdi32.dll")] static extern int GetObjectW(IntPtr o, int size, out BITMAP info);
  [DllImport("gdi32.dll")] static extern int GetDIBits(IntPtr dc, IntPtr bitmap, uint start, uint lines, byte[] bits, ref INFO info, uint usage);
  [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr o);
  [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr window);
  [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr window, IntPtr dc);
  [DllImport("user32.dll")] static extern bool DestroyIcon(IntPtr icon);

  static string Png(Bitmap picture) {
    using (var to = new MemoryStream()) { picture.Save(to, ImageFormat.Png); return Convert.ToBase64String(to.ToArray()); }
  }

  // The icon Explorer shows for a path (or a Store app, shell:AppsFolder\...).
  public static string Item(string name) {
    IShellItemImageFactory item;
    SHCreateItemFromParsingName(name, IntPtr.Zero, typeof(IShellItemImageFactory).GUID, out item);
    IntPtr bitmap;
    var size = new SIZE(); size.cx = Side; size.cy = Side;
    if (item.GetImage(size, 4 /* SIIGBF_ICONONLY */, out bitmap) != 0) return null;
    try {
      BITMAP b;
      if (GetObjectW(bitmap, Marshal.SizeOf(typeof(BITMAP)), out b) == 0 || b.width <= 0 || b.height <= 0) return null;
      var info = new INFO();
      info.size = 40; info.width = b.width; info.height = -b.height; info.planes = 1; info.bitCount = 32; // top row first
      var bits = new byte[b.width * b.height * 4];
      IntPtr dc = GetDC(IntPtr.Zero);
      try { if (GetDIBits(dc, bitmap, 0, (uint)b.height, bits, ref info, 0) == 0) return null; } finally { ReleaseDC(IntPtr.Zero, dc); }
      // An old icon has no see-through part of its own: every pixel says 0, and would not be seen at all.
      bool clear = true;
      for (int i = 3; i < bits.Length && clear; i += 4) clear = bits[i] == 0;
      if (clear) for (int i = 3; i < bits.Length; i += 4) bits[i] = 255;
      using (var picture = new Bitmap(b.width, b.height, PixelFormat.Format32bppPArgb)) {
        BitmapData to = picture.LockBits(new Rectangle(0, 0, b.width, b.height), ImageLockMode.WriteOnly, PixelFormat.Format32bppPArgb);
        Marshal.Copy(bits, 0, to.Scan0, bits.Length);
        picture.UnlockBits(to);
        return Png(picture);
      }
    } finally { DeleteObject(bitmap); }
  }

  // Icon number index of a file (.ico, .exe, .dll), as a shortcut names it.
  public static string Icon(string file, int index) {
    IntPtr icon;
    if (SHDefExtractIconW(file, index, 0, out icon, IntPtr.Zero, Side) != 0 || icon == IntPtr.Zero) return null;
    try { using (var i = System.Drawing.Icon.FromHandle(icon)) using (var picture = i.ToBitmap()) return Png(picture); } finally { DestroyIcon(icon); }
  }
}
"@
foreach ($t in $todo) {
  $png = $null
  $name = ''
  if ($t.icon) { try { $png = [ShortcutIcon]::Icon([string]$t.icon.file, [int]$t.icon.index) } catch {} }
  foreach ($f in $t.from) {
    if ($png) { break }
    try { $png = [ShortcutIcon]::Item([string]$f) } catch {}
  }
  if ($t.app) { try { $name = "$([Diagnostics.FileVersionInfo]::GetVersionInfo([string]$t.app).FileDescription)".Trim() } catch {} }
  [Console]::Out.WriteLine((ConvertTo-Json -Compress @{ key = $t.key; png = $png; name = $name }))
  [Console]::Out.Flush()
}
