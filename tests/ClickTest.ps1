# DeskOrg click test: runs INSIDE the real Control Center (dot-sourced when DESKORG_CLICKTEST is set).
# It opens every page, types into empty text boxes, presses every real button, check box, link and
# menu item of every window that appears (also windows opened from windows), the tray menu items
# and the keyboard shortcuts. Every click goes through the control's own OnClick (the same code a
# mouse click runs). Unhandled exceptions, PowerShell errors and warning-looking messages are logged.
# Start it with tests\Run-ClickTest.ps1 (scratch profile and scratch folders only).

$global:CT = @{
    Log = $env:DESKORG_CLICKLOG
    Queue = New-Object System.Collections.ArrayList
    Done = @{}          # window id | control key -> explored
    Order = @{}         # window hash -> first-seen number
    Seq = 0
    Path = $null; Step = 0; Phase = 'next'; Wait = 0; Settle = 0
    Clicks = 0; Paths = 0; Problems = New-Object System.Collections.ArrayList; Skipped = @()
    ErrBase = $global:Error.Count
    Windows = @{}       # window id -> list of control labels seen
    Extra = New-Object System.Collections.ArrayList   # keys, tray items
    Started = Get-Date
}
if (-not $CT.Log) { $CT.Log = Join-Path $env:TEMP 'deskorg-clicktest.log' }
[IO.File]::WriteAllText($CT.Log, "DeskOrg click test $(Get-Date -Format s)`r`n")
# Pictures of DeskOrg's own tray icon and window icon (the icon objects themselves, no screen capture).
try { [System.Drawing.Bitmap]::FromHicon($script:Tray.Icon.Handle).Save([IO.Path]::ChangeExtension($CT.Log, '.tray-icon.png')) } catch { }
try { [IO.File]::AppendAllText($CT.Log, "tray icon $($script:Tray.Icon.Width)x$($script:Tray.Icon.Height), tooltip '$($script:Tray.Text)', window icon $($script:Window.Icon.PixelWidth)px`r`n") } catch { }

function global:CT-Log([string]$t) { [IO.File]::AppendAllText($global:CT.Log, $t + "`r`n") }
function global:CT-Problem([string]$t) { [void]$global:CT.Problems.Add($t); CT-Log ("PROBLEM: " + $t) }

[System.Windows.Threading.Dispatcher]::CurrentDispatcher.add_UnhandledException({
    param($s, $e)
    CT-Problem ("Unhandled exception: " + $e.Exception.ToString().Split("`n")[0..3] -join ' | ')
    $e.Handled = $true
})

function global:CT-Windows {
    $list = @()
    foreach ($src in [System.Windows.PresentationSource]::CurrentSources) {
        $w = $src.RootVisual
        if ($w -is [System.Windows.Window] -and $w.IsVisible) {
            $h = $w.GetHashCode()
            if (-not $global:CT.Order.ContainsKey($h)) {
                $global:CT.Seq++; $global:CT.Order[$h] = $global:CT.Seq
                if ($w -ne $script:Window -and $w.Left -gt -20000) { $w.Left = -30000; $w.Top = -30000 }   # keep test windows off the screen
            }
            $list += $w
        }
    }
    return @($list | Sort-Object { $global:CT.Order[$_.GetHashCode()] })
}
function global:CT-Top { $all = @(CT-Windows); if ($all.Count) { $all[$all.Count - 1] } }

function global:CT-Children($o) {
    $out = @()
    if ($o -is [System.Windows.Media.Visual] -or $o -is [System.Windows.Media.Media3D.Visual3D]) {
        $n = [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($o)
        for ($i = 0; $i -lt $n; $i++) { $out += [System.Windows.Media.VisualTreeHelper]::GetChild($o, $i) }
    }
    return $out
}
function global:CT-Text($o) {
    if ($o -is [System.Windows.Controls.TextBlock]) { return $o.Text }
    if ($o -is [System.Windows.Controls.ContentControl] -and $o.Content -is [string]) { return $o.Content }
    $parts = @(); foreach ($c in (CT-Children $o)) { $t = CT-Text $c; if ($t) { $parts += $t } }
    return ($parts -join ' ').Trim()
}
function global:CT-Collect($root, [ref]$items, [ref]$texts, [ref]$boxes) {
    $stack = New-Object System.Collections.Stack; $stack.Push($root)
    while ($stack.Count) {
        $o = $stack.Pop()
        if ($o -is [System.Windows.UIElement] -and -not $o.IsVisible) { continue }
        $tn = $o.GetType().Name
        if ($o -is [System.Windows.Controls.Primitives.ButtonBase] -and $tn -notmatch 'DataGrid|RepeatButton|ScrollBar' -and -not ($o.TemplatedParent -is [System.Windows.Controls.ComboBox])) {
            if ($o.IsEnabled) { $items.Value += , @($o, ($tn + ':' + (CT-Text $o))) }
            if ($o.ContextMenu) { foreach ($mi in $o.ContextMenu.Items) { if ($mi -is [System.Windows.Controls.MenuItem]) { $items.Value += , @($mi, ('Menu:' + $mi.Header)) } } }
            continue
        }
        # A clickable area that is not a button (the sponsor card): a hand cursor and a mouse-up handler.
        if ($o -is [System.Windows.Controls.Border] -and $o.Cursor -eq [System.Windows.Input.Cursors]::Hand -and $o.IsEnabled) {
            $items.Value += , @($o, ('Area:' + (CT-Text $o)))
        }
        if ($o -is [System.Windows.FrameworkElement] -and $o.ContextMenu) {
            foreach ($mi in $o.ContextMenu.Items) { if ($mi -is [System.Windows.Controls.MenuItem]) { $items.Value += , @($mi, ('Menu:' + $mi.Header)) } }
        }
        if ($o -is [System.Windows.Controls.TextBlock]) {
            if ($o.Text) { $texts.Value += $o.Text }
            $inl = New-Object System.Collections.Stack; foreach ($x in $o.Inlines) { $inl.Push($x) }
            while ($inl.Count) {
                $x = $inl.Pop()
                if ($x -is [System.Windows.Documents.Hyperlink]) { $items.Value += , @($x, ('Link:' + (New-Object System.Windows.Documents.TextRange($x.ContentStart, $x.ContentEnd)).Text)) }
                if ($x -is [System.Windows.Documents.Span]) { foreach ($y in $x.Inlines) { $inl.Push($y) } }
            }
        }
        if ($o -is [System.Windows.Controls.TextBox] -and $o.IsEnabled -and -not $o.IsReadOnly) { $boxes.Value += $o }
        $kids = @(CT-Children $o)
        for ($i = $kids.Count - 1; $i -ge 0; $i--) { $stack.Push($kids[$i]) }
    }
}
function global:CT-Scan($w) {
    $items = @(); $texts = @(); $boxes = @()
    CT-Collect $w ([ref]$items) ([ref]$texts) ([ref]$boxes)
    # Same label twice in one window: number them.
    $seen = @{}; $keyed = @()
    foreach ($it in $items) {
        $l = $it[1]; if (-not $seen.ContainsKey($l)) { $seen[$l] = 0 }; $seen[$l]++
        $keyed += , @($it[0], ($l + '#' + $seen[$l]))
    }
    return @{ Items = $keyed; Texts = $texts; Boxes = $boxes }
}
function global:CT-WinId($w) {
    if ($w -eq $script:Window) { return 'Main' }
    $s = CT-Scan $w
    $first = ''; foreach ($t in $s.Texts) { if ($t -and $t.Trim().Length -gt 3) { $first = $t.Trim(); break } }
    $first = $first -replace '\d+', 'N'
    if ($first.Length -gt 40) { $first = $first.Substring(0, 40) }
    return ($w.Title + ' / ' + $first)
}
function global:CT-Press($el) {
    # The control's own OnClick: what a real mouse click runs (Click event, check box toggle, link, menu item).
    $global:CT.Clicks++
    $global:CT.Target = $el
    [void]$el.Dispatcher.BeginInvoke([Action]{
        $t = $global:CT.Target
        try {
            if ($t -is [System.Windows.Controls.Border]) {
                # Same events a real left click sends: button down, then button up.
                foreach ($evName in @('MouseLeftButtonDownEvent', 'MouseLeftButtonUpEvent')) {
                    $ev = New-Object System.Windows.Input.MouseButtonEventArgs([System.Windows.Input.Mouse]::PrimaryDevice, 0, [System.Windows.Input.MouseButton]::Left)
                    $ev.RoutedEvent = [System.Windows.UIElement]::$evName
                    $t.RaiseEvent($ev)
                }
                return
            }
            $m = $t.GetType().GetMethod('OnClick', [Reflection.BindingFlags]'Instance,NonPublic,Public', $null, [Type[]]@(), $null)
            [void]$m.Invoke($t, @())
        } catch { CT-Problem ("Click failed on '" + $global:CT.CurKey + "': " + $_.Exception.InnerException.Message) }
    })
}
function global:CT-Type($w) {
    $s = CT-Scan $w
    foreach ($b in $s.Boxes) {
        if ([string]::IsNullOrEmpty($b.Text)) {
            [void]$b.Focus()
            [System.Windows.Input.TextCompositionManager]::StartComposition((New-Object System.Windows.Input.TextComposition([System.Windows.Input.InputManager]::Current, $b, 'Test 123')))
            CT-Log ("  typed into an empty box in " + $w.Title)
        }
    }
}
function global:CT-Busy { return ($script:JobProc -and -not $script:JobProc.HasExited) -or ($script:UpdWeb -and $script:UpdWeb.IsBusy) }
function global:CT-CheckErrors {
    $n = $global:Error.Count - $global:CT.ErrBase
    if ($n -gt 0) {
        for ($i = $n - 1; $i -ge 0; $i--) {
            $e = $global:Error[$i]
            $msg = [string]$e
            # Errors DeskOrg catches on purpose (no WhatsApp app installed, file not there yet) are only noted.
            CT-Log ("  PowerShell error noted: " + $msg.Split("`n")[0])
        }
        $global:Error.Clear(); $global:CT.ErrBase = 0
    }
}
function global:CT-Reset {
    # Back to English, normal text size, no high contrast, main window only.
    if ($script:Lang -ne 'en') { Set-Language 'en' }
    if ([int]$script:Settings.TextScale -ne 100) { Set-TextScale 100 }
    if ($script:Settings.HighContrast) { Update-Setting 'HighContrast' $false }
    if ($script:Settings.HideSponsor) { Set-SponsorHidden $false }
    if (-not $script:Window.IsVisible) { Show-ControlCenter }
    # The same sample files in the scratch folder before every path (only inside DESKORG_TEST_ROOT).
    $desk = Join-Path $env:DESKORG_TEST_ROOT 'Desk'
    if ($env:DESKORG_TEST_ROOT -and (Test-Path -LiteralPath $desk)) {
        Get-ChildItem -LiteralPath $desk -Force | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
        $old = (Get-Date).AddYears(-2)
        foreach ($f in @(@('invoice.pdf', 'invoice'), @('notes.txt', 'notes'), @('photo.jpg', 'same'), @('photo copy.jpg', 'same'), @('budget.xlsx', 'sheet'), @('thing.zzq', 'odd'))) {
            $fp = Join-Path $desk $f[0]; [IO.File]::WriteAllText($fp, $f[1]); (Get-Item -LiteralPath $fp).LastWriteTime = $old
        }
    }
}
# ---- icon check: every DeskOrg window must show DeskOrg.ico (read back with WM_GETICON) ----
if (-not ('CtIcon' -as [type])) {
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System; using System.Drawing; using System.Runtime.InteropServices;
public static class CtIcon {
  [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, int msg, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
  [StructLayout(LayoutKind.Sequential)] struct RECT { public int L, T, R, B; }
  // Mean difference per colour channel (0-255) between two icons drawn on the same background.
  public static double Diff(IntPtr a, IntPtr b) {
    using (Icon ia = Icon.FromHandle(a), ib = Icon.FromHandle(b)) {
      int w = ia.Width, h = ia.Height; if (ib.Width != w || ib.Height != h) return 999;
      using (var ba = new Bitmap(w, h)) using (var bb = new Bitmap(w, h)) {
        using (var g = Graphics.FromImage(ba)) { g.Clear(Color.Magenta); g.DrawIcon(ia, new Rectangle(0, 0, w, h)); }
        using (var g = Graphics.FromImage(bb)) { g.Clear(Color.Magenta); g.DrawIcon(ib, new Rectangle(0, 0, w, h)); }
        double s = 0; for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { Color p = ba.GetPixel(x, y), q = bb.GetPixel(x, y); s += Math.Abs(p.R - q.R) + Math.Abs(p.G - q.G) + Math.Abs(p.B - q.B); }
        return s / (w * h * 3);
      }
    }
  }
  public static void TitleBar(IntPtr h, string path) {
    RECT r; GetWindowRect(h, out r); int w = r.R - r.L, hh = r.B - r.T;
    using (var b = new Bitmap(w, hh)) { using (var g = Graphics.FromImage(b)) { IntPtr dc = g.GetHdc(); PrintWindow(h, dc, 2); g.ReleaseHdc(dc); }
      using (var t = b.Clone(new Rectangle(0, 0, Math.Min(w, 520), Math.Min(hh, 46)), b.PixelFormat)) t.Save(path); }
  }
}
'@
}
$CT.IconN = 0
function global:CT-IconCheck($w, [string]$id) {
    $h = (New-Object System.Windows.Interop.WindowInteropHelper($w)).Handle
    $ok = $true
    foreach ($k in @(@(1, 'big'), @(0, 'small'))) {
        $hi = [CtIcon]::SendMessage($h, 0x7F, [IntPtr]$k[0], [IntPtr]::Zero)
        if ($hi -eq [IntPtr]::Zero) { CT-Problem ("No $($k[1]) icon on window '" + $id + "'"); $ok = $false; continue }
        $sz = [System.Drawing.Icon]::FromHandle($hi).Width
        $ref = New-Object System.Drawing.Icon($global:DeskOrgIconFile, $sz, $sz)
        $d = [CtIcon]::Diff($hi, $ref.Handle)
        if ($d -gt 12) { CT-Problem ("Window '" + $id + "' $($k[1]) icon ($($sz)px) is not DeskOrg.ico (difference $([int]$d))"); $ok = $false }
    }
    $global:CT.IconN++
    $dir = [IO.Path]::ChangeExtension($global:CT.Log, '.titlebars'); [void](New-Item -ItemType Directory -Force -Path $dir)
    try { [CtIcon]::TitleBar($h, (Join-Path $dir ('{0:D2}.png' -f $global:CT.IconN))) } catch { }
    CT-Log ("  ICON " + $(if ($ok) { 'ok' } else { 'WRONG' }) + " (DeskOrg.ico) on window '" + $id + "' -> titlebar " + ('{0:D2}.png' -f $global:CT.IconN))
}
$CT.CloseWords = '^(Close|Cancel|No|Later|Not now|OK|Skip|Done|Skip for now|बंद करें|ठीक है|ਬੰਦ ਕਰੋ|ਠੀਕ ਹੈ)$'

# First paths: every page.
foreach ($p in @('Home', 'Organize', 'Automation', 'Settings', 'Activity')) { [void]$CT.Queue.Add(@{ Page = $p; Clicks = @() }) }
[void]$CT.Queue.Add(@{ Page = 'Home'; Open = 'Show-FirstRun'; Clicks = @() })

$CT.Timer = New-Object System.Windows.Threading.DispatcherTimer
$CT.Timer.Interval = [TimeSpan]::FromMilliseconds(250)
$CT.Timer.Add_Tick({
    $ct = $global:CT
    try {
        $ct.Wait++
        switch ($ct.Phase) {
            'next' {
                if ($ct.Queue.Count -eq 0 -and -not $ct.Again) {
                    # Second visit after DeskOrg has tidied: History rows (Details, Undo, Put back) and Undo now exist.
                    $ct.Again = $true
                    foreach ($p in @('Activity', 'Home', 'Organize')) { [void]$ct.Queue.Add(@{ Page = $p; Clicks = @() }) }
                }
                if ($ct.Queue.Count -eq 0) { $ct.Phase = 'extra'; $ct.Wait = 0; return }
                $ct.Path = $ct.Queue[0]; $ct.Queue.RemoveAt(0); $ct.Step = 0; $ct.Paths++
                CT-Reset
                Navigate-To $ct.Path.Page
                if ($ct.Path.Open) {
                    # A window that only opens at certain times (first start): open it the way DeskOrg does.
                    $global:CT.OpenFn = $ct.Path.Open
                    [void]$script:Window.Dispatcher.BeginInvoke([Action]{ & (Get-Command $global:CT.OpenFn) })
                }
                CT-Log ("PATH " + $ct.Path.Page + ' > ' + (($ct.Path.Clicks | ForEach-Object { $_.Win + ' :: ' + $_.Key }) -join ' > '))
                $ct.Phase = 'click'; $ct.Wait = 0
            }
            'click' {
                if (CT-Busy) { $ct.Wait = 0; return }        # wait until DeskOrg has finished working
                if ($ct.Wait -lt 3) { return }
                if ($ct.Step -ge $ct.Path.Clicks.Count) { $ct.Phase = 'settle'; $ct.Wait = 0; return }
                $want = $ct.Path.Clicks[$ct.Step]
                $top = CT-Top
                $id = CT-WinId $top
                if ($id -ne $want.Win) {
                    if ($ct.Wait -lt 16) { return }
                    CT-Problem ("Expected window '" + $want.Win + "' but '" + $id + "' is on top")
                    $ct.Phase = 'cleanup'; $ct.Wait = 0; return
                }
                CT-Type $top
                $s = CT-Scan $top
                $hit = $null; foreach ($it in $s.Items) { if ($it[1] -eq $want.Key) { $hit = $it[0] } }
                if (-not $hit) { $ct.Skipped += , ($id + ' :: ' + $want.Key); CT-Log ("  SKIPPED (not shown now): " + $want.Key); $ct.Phase = 'cleanup'; $ct.Wait = 0; return }
                $ct.CurKey = $want.Key
                CT-Log ("  press " + $want.Key + "  in " + $id)
                CT-Press $hit
                $ct.Step++; $ct.Wait = 0
            }
            'settle' {
                if ($ct.Wait -lt 6 -or (CT-Busy)) { if ($ct.Wait -lt 240) { return } }
                CT-CheckErrors
                $top = CT-Top
                $id = CT-WinId $top
                $s = CT-Scan $top
                if (-not $ct.Windows.ContainsKey($id)) {
                    $ct.Windows[$id] = @($s.Items | ForEach-Object { $_[1] })
                    CT-IconCheck $top $id
                    CT-Log ("  WINDOW " + $id + "  text: " + (($s.Texts | Select-Object -First 6) -join ' | '))
                    $all = ($s.Texts -join ' ')
                    if ($top -ne $script:Window -and $all -match 'Unable|could not|Could not|error|Error|not found|Exception|failed|went wrong') {
                        CT-Log ("  NOTE: message may be a warning: " + $all.Substring(0, [Math]::Min(200, $all.Length)))
                    }
                }
                # New controls in this window become new paths, but only where the window has just
                # appeared (a button that changes its own window, like Copy -> Copied, adds nothing).
                $n = $ct.Path.Clicks.Count
                $fresh = ($n -eq 0) -or ($ct.Path.Clicks[$n - 1].Win -ne $id)
                $explore = @(); if ($fresh) { $explore = $s.Items }
                foreach ($it in $explore) {
                    $k = $id + '|' + $it[1]
                    if ($ct.Done.ContainsKey($k)) { continue }
                    if ($id -eq 'Main' -and $it[1] -match '^Button:0\d ') { $ct.Done[$k] = 1; continue }   # page buttons: every page is opened anyway
                    if ($id -eq 'Main' -and $it[1] -match '^Button:Exit#') { $ct.Done[$k] = 1; continue }      # Exit is pressed last, it ends the test
                    $ct.Done[$k] = 1
                    $clicks = @($ct.Path.Clicks) + , @{ Win = $id; Key = $it[1] }
                    [void]$ct.Queue.Add(@{ Page = $ct.Path.Page; Open = $ct.Path.Open; Clicks = $clicks })
                }
                $ct.Phase = 'cleanup'; $ct.Wait = 0
            }
            'cleanup' {
                if ((CT-Busy) -and $ct.Wait -lt 240) { return }
                $top = CT-Top
                if ($top -eq $script:Window -or $null -eq $top) {
                    if ($ct.Wait -lt 3) { return }
                    CT-CheckErrors
                    $ct.Phase = 'next'; $ct.Wait = 0; return
                }
                if ($ct.Wait -lt 2) { return }
                $s = CT-Scan $top
                $btn = $null
                foreach ($it in $s.Items) { if ($it[0] -is [System.Windows.Controls.Button] -and ((CT-Text $it[0]) -match $ct.CloseWords)) { $btn = $it[0] } }
                if ($btn -and $ct.Wait -lt 12) { CT-Press $btn } else { $top.Close() }
                $ct.Wait = 0
            }
            'extra' {
                if ($ct.Wait -lt 3) { return }
                if (-not $ct.ExtraMade) {
                    $ct.ExtraMade = $true
                    $ct.ExtraList = New-Object System.Collections.ArrayList
                    if ($script:Tray) { foreach ($mi in $script:Tray.ContextMenuStrip.Items) { if ($mi -is [System.Windows.Forms.ToolStripMenuItem] -and $mi.Text -notmatch 'Exit|बंद|ਬੰਦ') { [void]$ct.ExtraList.Add(@{ Tray = $mi }) } } }
                    foreach ($k in @(@('F1', 0), @('F1', 'Shift'), @('P', 'Control'), @('D', 'Control'), @('Z', 'Control'), @('O', 'Control'), @('D2', 'Control'), @('D5', 'Control'), @('D1', 'Control'))) { [void]$ct.ExtraList.Add(@{ Key = $k[0]; Mods = $k[1] }) }
                    [void]$ct.ExtraList.Add(@{ CloseX = $true })
                }
                if ((CT-Top) -ne $script:Window -and $script:Window.IsVisible) {
                    $top = CT-Top; CT-Log ("  WINDOW " + (CT-WinId $top)); $s = CT-Scan $top
                    $btn = $null; foreach ($it in $s.Items) { if ($it[0] -is [System.Windows.Controls.Button] -and ((CT-Text $it[0]) -match $ct.CloseWords)) { $btn = $it[0] } }
                    if ($btn) { CT-Press $btn } else { $top.Close() }
                    $ct.Wait = 0; return
                }
                if (CT-Busy) { return }
                CT-CheckErrors
                if ($ct.ExtraList.Count -eq 0) { $ct.Phase = 'end'; $ct.Wait = 0; return }
                $x = $ct.ExtraList[0]; $ct.ExtraList.RemoveAt(0)
                if (-not $x.ReOpen) { CT-Reset }
                if ($x.Tray) {
                    CT-Log ("TRAY " + $x.Tray.Text); $ct.Clicks++
                    $global:CT.TrayItem = $x.Tray
                    [void]$script:Window.Dispatcher.BeginInvoke([Action]{ $global:CT.TrayItem.PerformClick() })
                }
                elseif ($x.Key) {
                    CT-Log ("KEY " + $x.Mods + ' ' + $x.Key); $ct.Clicks++
                    $global:CT.KeyX = $x
                    [void]$script:Window.Dispatcher.BeginInvoke([Action]{
                        $x = $global:CT.KeyX
                        $global:CTMods = $(if ($x.Mods) { [System.Windows.Input.ModifierKeys]$x.Mods } else { [System.Windows.Input.ModifierKeys]0 })
                        $src = [System.Windows.PresentationSource]::FromVisual($script:Window)
                        $ev = New-Object System.Windows.Input.KeyEventArgs([System.Windows.Input.Keyboard]::PrimaryDevice, $src, 0, [System.Windows.Input.Key]$x.Key)
                        $ev.RoutedEvent = [System.Windows.Input.Keyboard]::PreviewKeyDownEvent
                        $script:Window.RaiseEvent($ev)
                        $global:CTMods = $null
                    })
                }
                elseif ($x.ReOpen) {
                    # Still running after X? Open it again from the tray menu like a person would.
                    CT-Log 'TRAY Open DeskOrg (after X)'
                    $script:Tray.ContextMenuStrip.Items[0].PerformClick()
                    if ($script:Window.IsVisible) { CT-Log '  window is back: ok' } else { CT-Problem 'Window did not come back from the tray' }
                }
                elseif ($x.CloseX) {
                    CT-Log "CLOSE the window with X (should hide to the tray)"
                    $script:Window.Close()
                    if ($script:Window.IsVisible) { CT-Problem 'X did not hide the window' } else { CT-Log '  hidden to the tray: ok' }
                    [void]$ct.ExtraList.Add(@{ ReOpen = $true })
                }
                $ct.Wait = 0
            }
            'end' {
                if ($ct.Wait -lt 4) { return }
                $this.Stop()
                CT-CheckErrors
                CT-Log ("SUMMARY paths=" + $ct.Paths + " clicks=" + $ct.Clicks + " windows=" + $ct.Windows.Count + " problems=" + $ct.Problems.Count + " seconds=" + [int]((Get-Date) - $ct.Started).TotalSeconds)
                foreach ($w in ($ct.Windows.Keys | Sort-Object)) { CT-Log ("WINDOW-LIST " + $w + " :: " + ($ct.Windows[$w] -join ' ; ')) }
                foreach ($p in $ct.Problems) { CT-Log ("PROBLEM-LIST " + $p) }
                foreach ($p in $ct.Skipped) { CT-Log ("SKIPPED-LIST " + $p) }
                # Last: the real Exit button of the sidebar.
                CT-Reset; Navigate-To 'Home'
                $s = CT-Scan $script:Window
                $ex = $null; foreach ($it in $s.Items) { if ($it[1] -match '^Button:Exit#') { $ex = $it[0] } }
                if ($ex) { CT-Log 'press Exit (ends the test)'; CT-Press $ex } else { CT-Log 'PROBLEM-LIST Exit button not found'; $script:RealExit = $true; $script:Window.Close() }
                $ct.ExitTimer = New-Object System.Windows.Threading.DispatcherTimer
                $ct.ExitTimer.Interval = [TimeSpan]::FromSeconds(8)
                $ct.ExitTimer.Add_Tick({ CT-Log 'PROBLEM-LIST Exit did not close DeskOrg'; $script:RealExit = $true; $script:Window.Close() })
                $ct.ExitTimer.Start()
            }
        }
    } catch {
        CT-Problem ("Test step failed (" + $ct.Phase + "): " + $_.Exception.Message + ' @' + $_.InvocationInfo.ScriptLineNumber)
        $ct.Phase = 'cleanup'; $ct.Wait = 0
    }
})
$CT.Timer.Start()
