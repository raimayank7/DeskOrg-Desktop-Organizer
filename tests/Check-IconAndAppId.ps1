# Proves, without any screen capture, that a running DeskOrg shows its own icon and app ID:
#  - window icons through WM_GETICON (big + small), saved as pictures
#  - the window's System.AppUserModel.ID (SHGetPropertyStoreForWindow)
#  - the process' own app ID (GetCurrentProcessExplicitAppUserModelID cannot be read from outside,
#    so the window property and the shortcut property must match it)
#  - PrintWindow picture of DeskOrg's own window (title bar strip)
#  - shortcuts: icon location and System.AppUserModel.ID of the .lnk files
param([string]$Program, [string]$OutDir, [string[]]$Shortcuts = @(), [string]$Tag = 'x', [int]$WaitSec = 90)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class DoProbe {
  [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, int msg, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern IntPtr GetClassLongPtr(IntPtr h, int i);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [DllImport("shell32.dll")] static extern int SHGetPropertyStoreForWindow(IntPtr hwnd, ref Guid iid, [MarshalAs(UnmanagedType.Interface)] out IPropertyStore store);
  [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern int SHGetPropertyStoreFromParsingName(string path, IntPtr bc, int flags, ref Guid iid, [MarshalAs(UnmanagedType.Interface)] out IPropertyStore store);
  [ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IPropertyStore { void GetCount(out uint c); void GetAt(uint i, out PK k); void GetValue(ref PK k, IntPtr v); void SetValue(ref PK k, IntPtr v); void Commit(); }
  [StructLayout(LayoutKind.Sequential, Pack = 4)] public struct PK { public Guid f; public uint p; }
  static string Read(IPropertyStore s) { var k = new PK { f = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3"), p = 5 }; IntPtr v = Marshal.AllocCoTaskMem(24); try { for (int i = 0; i < 24; i++) Marshal.WriteByte(v, i, 0); s.GetValue(ref k, v); return Marshal.ReadInt16(v) == 31 ? Marshal.PtrToStringUni(Marshal.ReadIntPtr(v, 8)) : null; } finally { Marshal.FreeCoTaskMem(v); } }
  public static string WindowAppId(IntPtr h) { Guid g = new Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"); IPropertyStore s; if (SHGetPropertyStoreForWindow(h, ref g, out s) != 0) return null; try { return Read(s); } finally { Marshal.ReleaseComObject(s); } }
  public static string FileAppId(string path) { Guid g = new Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"); IPropertyStore s; if (SHGetPropertyStoreFromParsingName(path, IntPtr.Zero, 0, ref g, out s) != 0) return null; try { return Read(s); } finally { Marshal.ReleaseComObject(s); } }
}
'@
$res = @()
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$hwnd = [IntPtr]::Zero
for ($i = 0; $i -lt $WaitSec -and $hwnd -eq [IntPtr]::Zero; $i++) {
    foreach ($p in @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like "*$Program*DeskOrgControlCenter.ps1*" })) {
        $gp = Get-Process -Id $p.ProcessId -ErrorAction SilentlyContinue
        if ($gp -and $gp.MainWindowHandle -ne [IntPtr]::Zero -and $gp.MainWindowTitle -like '*Control Center*') { $hwnd = $gp.MainWindowHandle; $title = $gp.MainWindowTitle }
    }
    if ($hwnd -eq [IntPtr]::Zero) { Start-Sleep 1 }
}
if ($hwnd -eq [IntPtr]::Zero) { 'FAIL: DeskOrg window not found'; return }
"window: '$title' handle $hwnd"
foreach ($k in @(@(1, 'big'), @(0, 'small'), @(2, 'small2'))) {
    $h = [DoProbe]::SendMessage($hwnd, 0x7F, [IntPtr]$k[0], [IntPtr]::Zero)   # WM_GETICON
    if ($h -eq [IntPtr]::Zero) { "WM_GETICON $($k[1]): none"; continue }
    $ico = [System.Drawing.Icon]::FromHandle($h)
    $png = Join-Path $OutDir "$Tag-window-icon-$($k[1]).png"
    [System.Drawing.Bitmap]::FromHicon($h).Save($png, [System.Drawing.Imaging.ImageFormat]::Png)
    "WM_GETICON $($k[1]): $($ico.Width)x$($ico.Height) -> $png"
}
"window app ID: " + [DoProbe]::WindowAppId($hwnd)
# PrintWindow of DeskOrg's own window (works off the screen too), then the title-bar strip.
$r = New-Object DoProbe+RECT; [void][DoProbe]::GetWindowRect($hwnd, [ref]$r)
$w = $r.R - $r.L; $hgt = $r.B - $r.T
$bmp = New-Object System.Drawing.Bitmap $w, $hgt
$g = [System.Drawing.Graphics]::FromImage($bmp); $hdc = $g.GetHdc()
[void][DoProbe]::PrintWindow($hwnd, $hdc, 2); $g.ReleaseHdc($hdc); $g.Dispose()
$full = Join-Path $OutDir "$Tag-window.png"; $bmp.Save($full)
$strip = $bmp.Clone((New-Object System.Drawing.Rectangle 0, 0, ([Math]::Min($w, 520)), ([Math]::Min($hgt, 48))), $bmp.PixelFormat)
$sp = Join-Path $OutDir "$Tag-titlebar.png"; $strip.Save($sp)
"PrintWindow: $w x $hgt -> $full ; title strip -> $sp"
$sh = New-Object -ComObject WScript.Shell
foreach ($l in $Shortcuts) {
    if (-not (Test-Path $l)) { "shortcut missing: $l"; continue }
    $s = $sh.CreateShortcut($l)
    "shortcut: $(Split-Path -Leaf $l) -> target $($s.TargetPath) icon $($s.IconLocation) appID " + [DoProbe]::FileAppId($l)
}
