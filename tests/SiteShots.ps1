# Pictures of DeskOrg's own windows for the website guide. Runs INSIDE the real Control Center
# (dot-sourced through DESKORG_CLICKTEST by tests\Run-SiteShots.ps1). Every picture is taken with
# PrintWindow of DeskOrg's own window handle (no screen capture); the tray menu is drawn by the
# menu itself (DrawToBitmap). The scratch profile holds only made-up sample files.
Add-Type -AssemblyName System.Drawing
if (-not ('DoShot' -as [type])) {
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System; using System.Drawing; using System.Runtime.InteropServices;
public static class DoShot {
  [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
  [StructLayout(LayoutKind.Sequential)] struct RECT { public int L, T, R, B; }
  public static void Save(IntPtr h, string path) {
    RECT r; GetWindowRect(h, out r);
    using (var b = new Bitmap(r.R - r.L, r.B - r.T)) {
      using (var g = Graphics.FromImage(b)) { IntPtr dc = g.GetHdc(); PrintWindow(h, dc, 2); g.ReleaseHdc(dc); }
      b.Save(path, System.Drawing.Imaging.ImageFormat.Png);
    }
  }
}
'@
}
$global:SS = @{ Dir = $env:DESKORG_SHOTDIR; Step = 0; Wait = 0; Done = $false; Log = (Join-Path $env:DESKORG_SHOTDIR 'shots.log') }
function global:SS-Log($t) { [IO.File]::AppendAllText($global:SS.Log, $t + "`r`n") }
function global:SS-Windows {
    $l = @(); foreach ($s in [System.Windows.PresentationSource]::CurrentSources) { if ($s.RootVisual -is [System.Windows.Window] -and $s.RootVisual.IsVisible) { $l += $s.RootVisual } }
    return $l
}
function global:SS-Top { $w = @(SS-Windows | Where-Object { $_ -ne $script:Window }); if ($w.Count) { $w[$w.Count - 1] } else { $script:Window } }
function global:SS-Text($o) {
    if ($o -is [System.Windows.Controls.TextBlock]) { return $o.Text }
    $p = @(); $n = [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($o)
    for ($i = 0; $i -lt $n; $i++) { $t = SS-Text ([System.Windows.Media.VisualTreeHelper]::GetChild($o, $i)); if ($t) { $p += $t } }
    return ($p -join ' ')
}
function global:SS-Find($root, [string]$label) {
    $st = New-Object System.Collections.Stack; $st.Push($root)
    while ($st.Count) {
        $o = $st.Pop()
        if ($o -is [System.Windows.Controls.Primitives.ButtonBase] -and $o.IsVisible -and (SS-Text $o).Trim().StartsWith($label)) { return $o }
        if ($o -is [System.Windows.Media.Visual]) { $n = [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($o); for ($i = $n - 1; $i -ge 0; $i--) { $st.Push([System.Windows.Media.VisualTreeHelper]::GetChild($o, $i)) } }
    }
}
function global:SS-Press($root, [string]$label) {
    $b = SS-Find $root $label
    if (-not $b) { SS-Log "NOT FOUND: $label"; return }
    $global:SS.Target = $b
    [void]$b.Dispatcher.BeginInvoke([Action]{ $t = $global:SS.Target; $t.GetType().GetMethod('OnClick', [Reflection.BindingFlags]'Instance,NonPublic,Public', $null, [Type[]]@(), $null).Invoke($t, @()) })
}
function global:SS-Anon($root) {
    # The Windows user name in the header card becomes a made-up name for the pictures.
    $me = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name.Split('\')[-1]
    $st = New-Object System.Collections.Stack; $st.Push($root)
    while ($st.Count) {
        $o = $st.Pop()
        if ($o -is [System.Windows.Controls.TextBlock] -and $o.Text -eq $me) { $o.Text = 'Asha' }
        if ($o -is [System.Windows.Media.Visual]) { $n = [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($o); for ($i = 0; $i -lt $n; $i++) { $st.Push([System.Windows.Media.VisualTreeHelper]::GetChild($o, $i)) } }
    }
}
function global:SS-Shot([string]$name, $win) {
    if (-not $win) { $win = SS-Top }
    SS-Anon $win
    $win.UpdateLayout()
    $h = (New-Object System.Windows.Interop.WindowInteropHelper($win)).Handle
    $p = Join-Path $global:SS.Dir ($name + '.png')
    [DoShot]::Save($h, $p)
    SS-Log "shot $name ($($win.Title))"
}
function global:SS-CloseTop { $t = SS-Top; if ($t -ne $script:Window) { $t.Close() } }
function global:SS-Scroll([string]$where) { $script:Window.UpdateLayout(); if ($where -eq 'end') { $script:PageScroll.ScrollToEnd() } else { $script:PageScroll.ScrollToTop() } }

$script:Window.Width = 1180; $script:Window.Height = 760
$SS.Steps = @(
    @{ Do = { Navigate-To 'Home'; SS-Scroll 'top' }; Shot = 'home' },
    @{ Do = { SS-Scroll 'end' }; Shot = 'home-card' },
    @{ Do = { Navigate-To 'Organize'; SS-Scroll 'top' }; Shot = 'tidy' },
    @{ Do = { SS-Press $script:Window 'Preview first' }; Wait = 16; Shot = 'preview'; Close = $true },
    @{ Do = { SS-Press $script:Window 'Organize now' }; Wait = 16; Popup = $true; Shot = 'organized'; Close = $true },
    @{ Do = { Navigate-To 'Activity'; SS-Scroll 'top' }; Shot = 'history' },
    @{ Do = { SS-Press $script:Window 'Details' }; Wait = 8; Shot = 'details'; Close = $true },
    @{ Do = { Navigate-To 'Automation'; SS-Scroll 'top' }; Shot = 'automatic' },
    @{ Do = { Navigate-To 'Settings'; SS-Scroll 'top' }; Shot = 'settings' },
    @{ Do = { SS-Scroll 'end' }; Shot = 'about' },
    @{ Do = { SS-Press $script:Window 'Open rules editor' }; Wait = 10; Shot = 'rules'; Close = $true },
    @{ Do = { Show-Report }; Async = $true; Wait = 6; Before = { $t = SS-Top; foreach ($b in @($t)) { } }; Type = 'The preview list stayed empty after I pressed Preview first.'; Shot = 'report'; Close = $true },
    @{ Do = { Start-UpdateCheck -Manual }; Async = $true; Wait = 8; Shot = 'update'; Close = $true },
    @{ Do = { Show-WhatsNew }; Async = $true; Wait = 6; Shot = 'whatsnew'; Close = $true },
    @{ Do = { Show-FirstRun }; Async = $true; Wait = 6; Shot = 'welcome'; Close = $true },
    @{ Tray = $true }
)
$SS.Timer = New-Object System.Windows.Threading.DispatcherTimer
$SS.Timer.Interval = [TimeSpan]::FromMilliseconds(250)
$SS.Timer.Add_Tick({
    $s = $global:SS
    try {
        $s.Wait++
        if ($s.Phase -eq 'shoot') {
            foreach ($w in @(SS-Windows)) { SS-Anon $w }
            $need = $(if ($s.Cur.Wait) { $s.Cur.Wait } else { 6 })
            if ($s.Wait -lt $need -or ($script:JobProc -and -not $script:JobProc.HasExited)) { return }
            if ($s.Cur.Popup -and (SS-Top) -eq $script:Window -and $s.Wait -lt 120) { return }   # wait for the summary message
            if ($s.Cur.Type) {
                $t = SS-Top
                $st = New-Object System.Collections.Stack; $st.Push($t)
                while ($st.Count) { $o = $st.Pop(); if ($o -is [System.Windows.Controls.TextBox] -and -not $o.IsReadOnly -and -not $s.Typed) { [void]$o.Focus(); [System.Windows.Input.TextCompositionManager]::StartComposition((New-Object System.Windows.Input.TextComposition([System.Windows.Input.InputManager]::Current, $o, $s.Cur.Type))); $s.Typed = $true }; if ($o -is [System.Windows.Media.Visual]) { $n = [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($o); for ($i = $n - 1; $i -ge 0; $i--) { $st.Push([System.Windows.Media.VisualTreeHelper]::GetChild($o, $i)) } } }
                if ($s.Wait -lt $need + 3) { return }
            }
            SS-Shot $s.Cur.Shot
            $s.Phase = $(if ($s.Cur.Close) { 'close' } else { 'next' }); $s.Wait = 0; return
        }
        if ($s.Phase -eq 'close') {
            if ($s.Wait -lt 2) { return }
            if ((SS-Top) -ne $script:Window) { SS-CloseTop; $s.Wait = 0; return }
            $s.Phase = 'next'; $s.Wait = 0; return
        }
        if ($s.Wait -lt 3) { return }
        if ($s.Step -ge $s.Steps.Count) {
            $this.Stop(); SS-Log 'done'; $script:RealExit = $true; $script:Window.Close(); return
        }
        $s.Cur = $s.Steps[$s.Step]; $s.Step++; $s.Typed = $false
        if ($s.Cur.Tray) {
            $m = $script:Tray.ContextMenuStrip
            $m.PerformLayout(); $sz = $m.GetPreferredSize([System.Drawing.Size]::Empty)
            $m.Size = $sz
            $bmp = New-Object System.Drawing.Bitmap $sz.Width, $sz.Height
            $m.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle 0, 0, $sz.Width, $sz.Height))
            $bmp.Save((Join-Path $s.Dir 'tray.png')); SS-Log 'shot tray (menu drawn by itself)'
            $s.Phase = 'next'; $s.Wait = 0; return
        }
        if ($s.Cur.Async) { $global:SS.Fn = $s.Cur.Do; [void]$script:Window.Dispatcher.BeginInvoke([Action]{ & $global:SS.Fn }) } else { & $s.Cur.Do }
        $s.Phase = 'shoot'; $s.Wait = 0
    } catch { SS-Log ("ERROR step $($s.Step): " + $_.Exception.Message); $s.Phase = 'close'; $s.Wait = 0 }
})
$SS.Timer.Start()
