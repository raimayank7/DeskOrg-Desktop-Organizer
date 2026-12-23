
# DeskOrgSplash.ps1
# Five-second credits splash, followed by the permanent Control Center.

$ErrorActionPreference = 'Stop'

$AppFolder = $PSScriptRoot
$LogoFile = Join-Path $AppFolder 'DeskOrgLogo.png'
$ControlCenter = Join-Path $AppFolder 'DeskOrgControlCenter.ps1'

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

# One taskbar button with the DeskOrg icon (not PowerShell's or conhost's): the process and each
# window carry DeskOrg's own app ID, the same ID as the Start menu and desktop shortcuts.
$AppUserModelId = 'NiveshSahayak.DeskOrg'
try {
    if (-not ('DeskOrgNative.AppId' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace DeskOrgNative {
  public static class AppId {
    [DllImport("shell32.dll")] public static extern int SetCurrentProcessExplicitAppUserModelID([MarshalAs(UnmanagedType.LPWStr)] string id);
    [DllImport("shell32.dll")] static extern int SHGetPropertyStoreForWindow(IntPtr hwnd, ref Guid iid, [MarshalAs(UnmanagedType.Interface)] out IPropertyStore store);
    [ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IPropertyStore { void GetCount(out uint c); void GetAt(uint i, out PropertyKey k); void GetValue(ref PropertyKey k, IntPtr v); void SetValue(ref PropertyKey k, IntPtr v); void Commit(); }
    [StructLayout(LayoutKind.Sequential, Pack = 4)] public struct PropertyKey { public Guid fmtid; public uint pid; }
    // System.AppUserModel.* : pid 5 = ID, 3 = RelaunchIconResource. A PROPVARIANT is passed as a 24-byte buffer (vt at 0, value at 8).
    static PropertyKey Key(uint pid) { return new PropertyKey { fmtid = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3"), pid = pid }; }
    public static void SetForWindow(IntPtr hwnd, string id, string icon, string command, string name) {
      Guid iid = new Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"); IPropertyStore s;
      if (SHGetPropertyStoreForWindow(hwnd, ref iid, out s) != 0) return;
      try { if (!string.IsNullOrEmpty(icon)) Put(s, 3, icon); Put(s, 5, id); s.Commit(); } finally { Marshal.ReleaseComObject(s); }
    }
    static void Put(IPropertyStore s, uint pid, string val) {
      var k = Key(pid); IntPtr v = Marshal.AllocCoTaskMem(24); IntPtr str = Marshal.StringToCoTaskMemUni(val);
      try { for (int i = 0; i < 24; i++) Marshal.WriteByte(v, i, 0); Marshal.WriteInt16(v, 0, 31); Marshal.WriteIntPtr(v, 8, str); s.SetValue(ref k, v); }
      finally { Marshal.FreeCoTaskMem(str); Marshal.FreeCoTaskMem(v); }
    }
    public static string GetForWindow(IntPtr hwnd) {
      Guid iid = new Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"); IPropertyStore s;
      if (SHGetPropertyStoreForWindow(hwnd, ref iid, out s) != 0) return null;
      IntPtr v = Marshal.AllocCoTaskMem(24);
      try { for (int i = 0; i < 24; i++) Marshal.WriteByte(v, i, 0); var k = Key(5); s.GetValue(ref k, v); return Marshal.ReadInt16(v) == 31 ? Marshal.PtrToStringUni(Marshal.ReadIntPtr(v, 8)) : null; }
      finally { Marshal.FreeCoTaskMem(v); Marshal.ReleaseComObject(s); }
    }
  }
}
'@
    }
    [void][DeskOrgNative.AppId]::SetCurrentProcessExplicitAppUserModelID($AppUserModelId)
} catch { }

$window = New-Object System.Windows.Window
try { $window.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create((New-Object Uri((Join-Path $AppFolder 'DeskOrg.ico')))) } catch { }
$window.Add_SourceInitialized({ try { [DeskOrgNative.AppId]::SetForWindow((New-Object System.Windows.Interop.WindowInteropHelper($window)).Handle, $AppUserModelId, ((Join-Path $AppFolder 'DeskOrg.ico') + ',0'), $null, $null) } catch { } })
$window.Title = 'DeskOrg'
$window.Width = 540
$window.Height = 350
$window.WindowStartupLocation = 'CenterScreen'
$window.WindowStyle = 'None'
$window.ResizeMode = 'NoResize'
$window.ShowInTaskbar = $true
$window.Topmost = $true
$window.Background = '#101827'
# Apply the bundled Unbounded font to the whole splash (cascades to every TextBlock).
try {
    $window.FontFamily = New-Object System.Windows.Media.FontFamily(
        ('file:///' + ($AppFolder -replace '\\', '/') + '/#Unbounded'))
} catch {
    $window.FontFamily = New-Object System.Windows.Media.FontFamily('Segoe UI')
}

$panel = New-Object System.Windows.Controls.StackPanel
$panel.Margin = '30'
$panel.HorizontalAlignment = 'Center'
$panel.VerticalAlignment = 'Center'

if (Test-Path -LiteralPath $LogoFile) {
    try {
        $image = New-Object System.Windows.Controls.Image
        $bitmap = New-Object System.Windows.Media.Imaging.BitmapImage
        $bitmap.BeginInit()
        $bitmap.UriSource = [Uri]::new($LogoFile)
        $bitmap.CacheOption = 'OnLoad'
        $bitmap.EndInit()
        $image.Source = $bitmap
        $image.Width = 90
        $image.Height = 90
        $image.Margin = '0,0,0,12'
        [void]$panel.Children.Add($image)
    } catch {
        # Continue displaying credits if the logo cannot be loaded.
    }
}

$name = New-Object System.Windows.Controls.TextBlock
$name.Text = 'DeskOrg'
$name.FontSize = 36
$name.FontWeight = 'Bold'
$name.Foreground = '#62D6C8'
$name.HorizontalAlignment = 'Center'
$name.Margin = '0,0,0,8'
[void]$panel.Children.Add($name)

$tagline = New-Object System.Windows.Controls.TextBlock
$tagline.Text = 'Organize your desktop. Simplify your workflow.'
$tagline.FontSize = 14
$tagline.Foreground = 'White'
$tagline.HorizontalAlignment = 'Center'
$tagline.Margin = '0,0,0,20'
[void]$panel.Children.Add($tagline)

$credits = New-Object System.Windows.Controls.TextBlock
$credits.Text = "Designed & Developed by: Nivesh Sahayak`nhttps://www.niveshsahayak.in`n8054009300"
$credits.FontSize = 12
$credits.Foreground = '#B8C5D6'
$credits.TextAlignment = 'Center'
$credits.LineHeight = 22
$credits.Margin = '0,0,0,18'
[void]$panel.Children.Add($credits)

$countdown = New-Object System.Windows.Controls.TextBlock
$countdown.Text = 'Opening DeskOrg Control Center...'
$countdown.FontSize = 11
$countdown.Foreground = '#62D6C8'
$countdown.HorizontalAlignment = 'Center'
[void]$panel.Children.Add($countdown)

$window.Content = $panel

$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromSeconds(5)
$timer.Add_Tick({
    $timer.Stop()
    $window.Close()
})
$window.Add_Closed({ $timer.Stop() })

$timer.Start()
[void]$window.ShowDialog()

# Upgrade an older Smart Automation task (it launched the watcher with a visible
# console window) to the hidden launch. Only when the task already exists.
try {
    $oldTask = Get-ScheduledTask -TaskName 'DeskOrg Smart Automation' -ErrorAction SilentlyContinue
    $automation = Join-Path $AppFolder 'DeskOrgAutomation.ps1'
    # Only a task that belongs to THIS folder is touched (never one of another install,
    # and never from a development copy of DeskOrg).
    $sameFolder = $oldTask -and ([string]$oldTask.Actions[0].WorkingDirectory).TrimEnd('\') -eq ([string]$AppFolder).TrimEnd('\')
    if ($oldTask -and $sameFolder -and $oldTask.State -ne 'Disabled' -and
        $oldTask.Actions[0].Execute -notmatch 'conhost' -and
        (Test-Path -LiteralPath $automation)) {
        & $automation Install | Out-Null
    }
} catch { }

# Continue to the persistent Control Center after the splash closes.
if (Test-Path -LiteralPath $ControlCenter) {
    # conhost --headless: no console window at all (a plain powershell.exe
    # shows an empty Windows Terminal window on Windows 11).
    Start-Process -FilePath 'conhost.exe' -ArgumentList @(
        '--headless',
        'powershell.exe',
        '-NoLogo', '-NoProfile', '-STA',
        '-ExecutionPolicy', 'AllSigned',
        '-File',
        "`"$ControlCenter`""
    ) -WorkingDirectory $AppFolder
} else {
    [System.Windows.MessageBox]::Show(
        "DeskOrg Control Center was not found:`n$ControlCenter",
        'DeskOrg',
        'OK',
        'Error'
    ) | Out-Null
}


# SIG # Begin signature block
# MIIeUQYJKoZIhvcNAQcCoIIeQjCCHj4CAQExDzANBglghkgBZQMEAgEFADB5Bgor
# BgEEAYI3AgEEoGswaTA0BgorBgEEAYI3AgEeMCYCAwEAAAQQH8w7YFlLCE63JNLG
# KX7zUQIBAAIBAAIBAAIBAAIBADAxMA0GCWCGSAFlAwQCAQUABCBrGzWvxKGFf/So
# /mhpQWgh8dZV3X6xONB5sPHDxDn6c6CCF9QwggSWMIIC/qADAgECAhBnkhO6lC+U
# i0pJgo+wUQOKMA0GCSqGSIb3DQEBCwUAMGMxCzAJBgNVBAYTAklOMQ8wDQYDVQQI
# DAZQdW5qYWIxETAPBgNVBAcMCEx1ZGhpYW5hMRcwFQYDVQQKDA5OaXZlc2ggU2Fo
# YXlhazEXMBUGA1UEAwwOTml2ZXNoIFNhaGF5YWswHhcNMjYxMTIyMTUwNDA3WhcN
# MzYxMTIyMTUxNDA2WjBjMQswCQYDVQQGEwJJTjEPMA0GA1UECAwGUHVuamFiMREw
# DwYDVQQHDAhMdWRoaWFuYTEXMBUGA1UECgwOTml2ZXNoIFNhaGF5YWsxFzAVBgNV
# BAMMDk5pdmVzaCBTYWhheWFrMIIBojANBgkqhkiG9w0BAQEFAAOCAY8AMIIBigKC
# AYEArm5fSFiMPPnSvHD0w0J+i0h9mu3JcKQvJdAcTQ07iv/HgNHlLDh7xFTYLvFi
# Ez2pNeSitRkoOB+fulvQoYDhQMAUaeqvpM1wtb3DRDg1uY6JHm/h6vxO0m0tZKfM
# sBR4/GsBHcovSp+hC0/+14e9n2Z/L6Fitwu/WQ2ikZ/29S2cBGDdEUm5+lWOjBWd
# Pt/Ec+THNISSeXMLGP7wxKmH1wa5hOYLa4c+m1F1K5bFrVnbLt5L0zBDh3p6X72+
# thed4JhFYYV6lLt0BPvo1Z1ciFpim9qlNRP/xZSABgIHdgRcj49PrkZOc0a68uPW
# jFZyUGikB3JRNh5zqOpDr7xgvxWStSNVzEJNb5tEko7zScjoYivNkAgUuQXU4IJX
# sl/2eF+QhZgmloUG69o3Q4f9UzEkwDBKI9dwaqCNd9yZp9GXVU8SELE5KzAfjcoy
# 1C6CrQVPe+VK6/pFQssFkNLq+YCThe1kOMIgAeg0f2wTjewxMPhgSemp7YdIhWev
# wRo1AgMBAAGjRjBEMA4GA1UdDwEB/wQEAwIHgDATBgNVHSUEDDAKBggrBgEFBQcD
# AzAdBgNVHQ4EFgQUf9CHyYyUkbS60dN5734rVdpm6CwwDQYJKoZIhvcNAQELBQAD
# ggGBADlD6y+TuTvI5vUKns1OU7x1X3PvVZi4uT2KHL0Yt7DDK5hXoPl9R+EIVffC
# 1G0fgW1JfcfCeoB2RNEVvSRbDeZrCZzfyJVIVjbFmGabyPup+z7JnBcBbHkfxYMW
# 68MOL7FnJ/VQDgf61IzGWiE4uHLfqAYgLQ6xmZOK5R2Ik3e9jqpWqvETzudbT7Mm
# f0tkYOfKoAeUx0zAbBmf2o23ZSnFwGGggATE8EggTwUTNUPbmYaSUZQib+XzBJNV
# ZOli/Dxvk9PSxitTH2Ss0QEzd66u9XZvjGNjb+gDdrYzJGo8BH9GhMy7qdVpz+YI
# iCmUe8ZJfygxBldqglQi4N3XFMdz5DvlsnMD5TREpsTgB1KPpClPxmm8sbJkr0kk
# NsV36I84rh1VFlnBd9NF7g3rUxd1OfxzeJpvIljeGhVtEN9aJtkdBuytNhz1YlpS
# Ps1VBeMdwvVK2BYGxQvYQCra0WDlZ/TSEMYU9oTNKhFNXiW0OO8wwyDBmL1rtBCR
# jDM3lTCCBY0wggR1oAMCAQICEA6bGI750C3n79tQ4ghAGFowDQYJKoZIhvcNAQEM
# BQAwZTELMAkGA1UEBhMCVVMxFTATBgNVBAoTDERpZ2lDZXJ0IEluYzEZMBcGA1UE
# CxMQd3d3LmRpZ2ljZXJ0LmNvbTEkMCIGA1UEAxMbRGlnaUNlcnQgQXNzdXJlZCBJ
# RCBSb290IENBMB4XDTIyMDgwMTAwMDAwMFoXDTMxMTEwOTIzNTk1OVowYjELMAkG
# A1UEBhMCVVMxFTATBgNVBAoTDERpZ2lDZXJ0IEluYzEZMBcGA1UECxMQd3d3LmRp
# Z2ljZXJ0LmNvbTEhMB8GA1UEAxMYRGlnaUNlcnQgVHJ1c3RlZCBSb290IEc0MIIC
# IjANBgkqhkiG9w0BAQEFAAOCAg8AMIICCgKCAgEAv+aQc2jeu+RdSjwwIjBpM+zC
# pyUuySE98orYWcLhKac9WKt2ms2uexuEDcQwH/MbpDgW61bGl20dq7J58soR0uRf
# 1gU8Ug9SH8aeFaV+vp+pVxZZVXKvaJNwwrK6dZlqczKU0RBEEC7fgvMHhOZ0O21x
# 4i0MG+4g1ckgHWMpLc7sXk7Ik/ghYZs06wXGXuxbGrzryc/NrDRAX7F6Zu53yEio
# ZldXn1RYjgwrt0+nMNlW7sp7XeOtyU9e5TXnMcvak17cjo+A2raRmECQecN4x7ax
# xLVqGDgDEI3Y1DekLgV9iPWCPhCRcKtVgkEy19sEcypukQF8IUzUvK4bA3VdeGbZ
# OjFEmjNAvwjXWkmkwuapoGfdpCe8oU85tRFYF/ckXEaPZPfBaYh2mHY9WV1CdoeJ
# l2l6SPDgohIbZpp0yt5LHucOY67m1O+SkjqePdwA5EUlibaaRBkrfsCUtNJhbesz
# 2cXfSwQAzH0clcOP9yGyshG3u3/y1YxwLEFgqrFjGESVGnZifvaAsPvoZKYz0YkH
# 4b235kOkGLimdwHhD5QMIR2yVCkliWzlDlJRR3S+Jqy2QXXeeqxfjT/JvNNBERJb
# 5RBQ6zHFynIWIgnffEx1P2PsIV/EIFFrb7GrhotPwtZFX50g/KEexcCPorF+CiaZ
# 9eRpL5gdLfXZqbId5RsCAwEAAaOCATowggE2MA8GA1UdEwEB/wQFMAMBAf8wHQYD
# VR0OBBYEFOzX44LScV1kTN8uZz/nupiuHA9PMB8GA1UdIwQYMBaAFEXroq/0ksuC
# MS1Ri6enIZ3zbcgPMA4GA1UdDwEB/wQEAwIBhjB5BggrBgEFBQcBAQRtMGswJAYI
# KwYBBQUHMAGGGGh0dHA6Ly9vY3NwLmRpZ2ljZXJ0LmNvbTBDBggrBgEFBQcwAoY3
# aHR0cDovL2NhY2VydHMuZGlnaWNlcnQuY29tL0RpZ2lDZXJ0QXNzdXJlZElEUm9v
# dENBLmNydDBFBgNVHR8EPjA8MDqgOKA2hjRodHRwOi8vY3JsMy5kaWdpY2VydC5j
# b20vRGlnaUNlcnRBc3N1cmVkSURSb290Q0EuY3JsMBEGA1UdIAQKMAgwBgYEVR0g
# ADANBgkqhkiG9w0BAQwFAAOCAQEAcKC/Q1xV5zhfoKN0Gz22Ftf3v1cHvZqsoYcs
# 7IVeqRq7IviHGmlUIu2kiHdtvRoU9BNKei8ttzjv9P+Aufih9/Jy3iS8UgPITtAq
# 3votVs/59PesMHqai7Je1M/RQ0SbQyHrlnKhSLSZy51PpwYDE3cnRNTnf+hZqPC/
# Lwum6fI0POz3A8eHqNJMQBk1RmppVLC4oVaO7KTVPeix3P0c2PR3WlxUjG/voVA9
# /HYJaISfb8rbII01YBwCA8sgsKxYoA5AY8WYIsGyWfVVa88nq2x2zm8jLfR+cWoj
# ayL/ErhULSd+2DrZ8LaHlv1b0VysGMNNn3O3AamfV6peKOK5lDCCBrQwggScoAMC
# AQICEA3HrFcF/yGZLkBDIgw6SYYwDQYJKoZIhvcNAQELBQAwYjELMAkGA1UEBhMC
# VVMxFTATBgNVBAoTDERpZ2lDZXJ0IEluYzEZMBcGA1UECxMQd3d3LmRpZ2ljZXJ0
# LmNvbTEhMB8GA1UEAxMYRGlnaUNlcnQgVHJ1c3RlZCBSb290IEc0MB4XDTI1MDUw
# NzAwMDAwMFoXDTM4MDExNDIzNTk1OVowaTELMAkGA1UEBhMCVVMxFzAVBgNVBAoT
# DkRpZ2lDZXJ0LCBJbmMuMUEwPwYDVQQDEzhEaWdpQ2VydCBUcnVzdGVkIEc0IFRp
# bWVTdGFtcGluZyBSU0E0MDk2IFNIQTI1NiAyMDI1IENBMTCCAiIwDQYJKoZIhvcN
# AQEBBQADggIPADCCAgoCggIBALR4MdMKmEFyvjxGwBysddujRmh0tFEXnU2tjQ2U
# tZmWgyxU7UNqEY81FzJsQqr5G7A6c+Gh/qm8Xi4aPCOo2N8S9SLrC6Kbltqn7SWC
# WgzbNfiR+2fkHUiljNOqnIVD/gG3SYDEAd4dg2dDGpeZGKe+42DFUF0mR/vtLa4+
# gKPsYfwEu7EEbkC9+0F2w4QJLVSTEG8yAR2CQWIM1iI5PHg62IVwxKSpO0XaF9DP
# fNBKS7Zazch8NF5vp7eaZ2CVNxpqumzTCNSOxm+SAWSuIr21Qomb+zzQWKhxKTVV
# gtmUPAW35xUUFREmDrMxSNlr/NsJyUXzdtFUUt4aS4CEeIY8y9IaaGBpPNXKFifi
# nT7zL2gdFpBP9qh8SdLnEut/GcalNeJQ55IuwnKCgs+nrpuQNfVmUB5KlCX3ZA4x
# 5HHKS+rqBvKWxdCyQEEGcbLe1b8Aw4wJkhU1JrPsFfxW1gaou30yZ46t4Y9F20HH
# fIY4/6vHespYMQmUiote8ladjS/nJ0+k6MvqzfpzPDOy5y6gqztiT96Fv/9bH7mQ
# yogxG9QEPHrPV6/7umw052AkyiLA6tQbZl1KhBtTasySkuJDpsZGKdlsjg4u70Ew
# gWbVRSX1Wd4+zoFpp4Ra+MlKM2baoD6x0VR4RjSpWM8o5a6D8bpfm4CLKczsG7Zr
# IGNTAgMBAAGjggFdMIIBWTASBgNVHRMBAf8ECDAGAQH/AgEAMB0GA1UdDgQWBBTv
# b1NK6eQGfHrK4pBW9i/USezLTjAfBgNVHSMEGDAWgBTs1+OC0nFdZEzfLmc/57qY
# rhwPTzAOBgNVHQ8BAf8EBAMCAYYwEwYDVR0lBAwwCgYIKwYBBQUHAwgwdwYIKwYB
# BQUHAQEEazBpMCQGCCsGAQUFBzABhhhodHRwOi8vb2NzcC5kaWdpY2VydC5jb20w
# QQYIKwYBBQUHMAKGNWh0dHA6Ly9jYWNlcnRzLmRpZ2ljZXJ0LmNvbS9EaWdpQ2Vy
# dFRydXN0ZWRSb290RzQuY3J0MEMGA1UdHwQ8MDowOKA2oDSGMmh0dHA6Ly9jcmwz
# LmRpZ2ljZXJ0LmNvbS9EaWdpQ2VydFRydXN0ZWRSb290RzQuY3JsMCAGA1UdIAQZ
# MBcwCAYGZ4EMAQQCMAsGCWCGSAGG/WwHATANBgkqhkiG9w0BAQsFAAOCAgEAF877
# FoAc/gc9EXZxML2+C8i1NKZ/zdCHxYgaMH9Pw5tcBnPw6O6FTGNpoV2V4wzSUGvI
# 9NAzaoQk97frPBtIj+ZLzdp+yXdhOP4hCFATuNT+ReOPK0mCefSG+tXqGpYZ3ess
# BS3q8nL2UwM+NMvEuBd/2vmdYxDCvwzJv2sRUoKEfJ+nN57mQfQXwcAEGCvRR2qK
# tntujB71WPYAgwPyWLKu6RnaID/B0ba2H3LUiwDRAXx1Neq9ydOal95CHfmTnM4I
# +ZI2rVQfjXQA1WSjjf4J2a7jLzWGNqNX+DF0SQzHU0pTi4dBwp9nEC8EAqoxW6q1
# 7r0z0noDjs6+BFo+z7bKSBwZXTRNivYuve3L2oiKNqetRHdqfMTCW/NmKLJ9M+Mt
# ucVGyOxiDf06VXxyKkOirv6o02OoXN4bFzK0vlNMsvhlqgF2puE6FndlENSmE+9J
# GYxOGLS/D284NHNboDGcmWXfwXRy4kbu4QFhOm0xJuF2EZAOk5eCkhSxZON3rGlH
# qhpB/8MluDezooIs8CVnrpHMiD2wL40mm53+/j7tFaxYKIqL0Q4ssd8xHZnIn/7G
# ELH3IdvG2XlM9q7WP/UwgOkw/HQtyRN62JK4S1C8uw3PdBunvAZapsiI5YKdvlar
# Evf8EA+8hcpSM9LHJmyrxaFtoza2zNaQ9k+5t1wwggbtMIIE1aADAgECAhAIT9wz
# T35FTtvDD4/5khg1MA0GCSqGSIb3DQEBCwUAMGkxCzAJBgNVBAYTAlVTMRcwFQYD
# VQQKEw5EaWdpQ2VydCwgSW5jLjFBMD8GA1UEAxM4RGlnaUNlcnQgVHJ1c3RlZCBH
# NCBUaW1lU3RhbXBpbmcgUlNBNDA5NiBTSEEyNTYgMjAyNSBDQTEwHhcNMjYwODA1
# MDAwMDAwWhcNMzcxMTA0MjM1OTU5WjBjMQswCQYDVQQGEwJVUzEXMBUGA1UEChMO
# RGlnaUNlcnQsIEluYy4xOzA5BgNVBAMTMkRpZ2lDZXJ0IFNIQTI1NiBSU0E0MDk2
# IFRpbWVzdGFtcCBSZXNwb25kZXIgMjAyNiAxMIICIjANBgkqhkiG9w0BAQEFAAOC
# Ag8AMIICCgKCAgEAtnum8sn+zUr41JtMZbP9OMYw+HwJDpG5xkIu/lqcfNYmMX81
# YmsUiHLbh9ykpeWBGKTLhYBrAN9Tdg/QEzG32XcObmgIblnr0CoQ3WSAeDZ6nH6X
# 6VkFyYkJw3QBJREwvm4UhLzSxmwPA7cFKRTEOMsmEEj6qJk/dqLEAL+oQYuOwE2U
# uiX1Vnul8YReIyWd4kgLn9gq6LNXM0UplkR6jL/QHxmb6fMoGBJYbnaUI7XD6cKD
# pekK2SVMld4iDbzeHDtOaaxldH5IxuNusQ69nd8/ZXEiB5Hbxj3RlK13cX1W4DlF
# XKdv/CEhM8Cj1vvlmvhNroyPdRGbbpBlgyf8Wdu5N6ByhFwURn0U6ozlPoxN22v+
# fviUhP+6DR547OZnpBMWDfei1f5sVGwiiW/KQTWOK97g+4RJpPzPNV4VYMAwO2jM
# 2Aty2QYPVmOQTJm0msuXnJrSbl2gf9JylpkJlWXqk1Q4LJsxz+TELoQCZIljbgvT
# JgoPU2R12ydv8i1UqL/adelA0y7U9Pmmtbze9Xx3rtajC5SzQd1jgfwAwsa90v9Y
# cSPdmeoyoBBA/27cCL237l5DTYYPDLQ4ON3OLTGWnvRb6jDrf/T75gMRfUzSLCBQ
# fBusm9+mSWRlC/Df6S/e9Q8i13CuhzOT2Jx+V/nlbXM4QoBwlUAhelwwJT0CAwEA
# AaOCAZUwggGRMAwGA1UdEwEB/wQCMAAwHQYDVR0OBBYEFBTJY4owLtRK+26U8+bj
# QH717M3iMB8GA1UdIwQYMBaAFO9vU0rp5AZ8esrikFb2L9RJ7MtOMA4GA1UdDwEB
# /wQEAwIHgDAWBgNVHSUBAf8EDDAKBggrBgEFBQcDCDCBlQYIKwYBBQUHAQEEgYgw
# gYUwJAYIKwYBBQUHMAGGGGh0dHA6Ly9vY3NwLmRpZ2ljZXJ0LmNvbTBdBggrBgEF
# BQcwAoZRaHR0cDovL2NhY2VydHMuZGlnaWNlcnQuY29tL0RpZ2lDZXJ0VHJ1c3Rl
# ZEc0VGltZVN0YW1waW5nUlNBNDA5NlNIQTI1NjIwMjVDQTEuY3J0MF8GA1UdHwRY
# MFYwVKBSoFCGTmh0dHA6Ly9jcmwzLmRpZ2ljZXJ0LmNvbS9EaWdpQ2VydFRydXN0
# ZWRHNFRpbWVTdGFtcGluZ1JTQTQwOTZTSEEyNTYyMDI1Q0ExLmNybDAgBgNVHSAE
# GTAXMAgGBmeBDAEEAjALBglghkgBhv1sBwEwDQYJKoZIhvcNAQELBQADggIBAI3F
# OmEenVIK35msCYB+fShAsWvSYvLBItoNdAgQ2jIqrGsVsluXMJU/+mRebBc52s6l
# bKAvOVPXaizmKkMLLflEEKDZQx4CkS2t8aHPjkXha3hYZ010htFa3dhNgmalH5vu
# Wvh3tTCf4frTS7gPtGc4Z/xaPhQ2AB1mR8eEe/WbH0RWHvVIl6VwQ3+g5FKNfN2N
# /DWJkf13w2H+2GfqEfbd35Ww8CvoYBjLNIDTadcPWdgsjsiOaK/7EsKJgLjUNIVg
# vcaFOLLQ/GlrA+0ZHJoFUbOr5SJN8zykPspXIXlpDJY/gqFUZRROeab9GVgmhbdO
# JcD/63RhxPahFUGbckRONqMe6DYAv6/mOG0pWd3cPStsdcS7buj5DyniwRY8yooM
# H6ptx5vpP/pZzBPBeZD2U4IsthyxB5Jaa8qrOkB5z160TXiM5ADMspZ0TfD9MJoq
# 0tFpFPssKRFhWeEDYPvcUuN7U7lvcdHl4ezQ3NT/7Ffs1sR1yh/LRbdZ3B3Vc6q2
# WmD8mDC0p9kzl2o73iVtS946IkEj7FkRsZGww1teYxERROC745xrtjvcw9ZyyUjH
# ZWGRIpJeMNsPquCDf0fkyHtB+J4AiNZqCQk23rxh+KbpyMTNVKItJ5l92Svl20U9
# NbqMBOVYl1h54NEYLJq1/xHWFKPNK903zJZA9P2DMYIF0zCCBc8CAQEwdzBjMQsw
# CQYDVQQGEwJJTjEPMA0GA1UECAwGUHVuamFiMREwDwYDVQQHDAhMdWRoaWFuYTEX
# MBUGA1UECgwOTml2ZXNoIFNhaGF5YWsxFzAVBgNVBAMMDk5pdmVzaCBTYWhheWFr
# AhBnkhO6lC+Ui0pJgo+wUQOKMA0GCWCGSAFlAwQCAQUAoIGEMBgGCisGAQQBgjcC
# AQwxCjAIoAKAAKECgAAwGQYJKoZIhvcNAQkDMQwGCisGAQQBgjcCAQQwHAYKKwYB
# BAGCNwIBCzEOMAwGCisGAQQBgjcCARUwLwYJKoZIhvcNAQkEMSIEICfZTUxTNCSv
# YTkfFPsfPEYjjOtbe29fq+VzN8oLLDv9MA0GCSqGSIb3DQEBAQUABIIBgJKdETA+
# oUQjwRmP5qnrldn0nr+WprjqgHfHFN+g30qnH04S+uMmY2nWRaKR6nIK8/jb9aGn
# BchtYtaaxEnWcjciN5/lQ/a5qrxd1u1Kn7P8oHqoCwPyxJhi3MEYU9ptVA4bY0Zq
# sU5166M53WFGf5s/HQ6O71svy29sa85CgjzO4flsJQ4/mY1dGVUhsCQ/zu8oM9+R
# FLOi92lAgipul1RVwvVc9fAJdLnZiFLIS1QHYdgRz7chpC6/9U3bV3gG986fICvn
# 3wI3nvvsoLauogJO8lZ43yvo8ZmyCqtE71/PdWX7QAVm5kn1Juf5oPtZq8n123Cp
# e7DvTVbjrqUTjAyLWHQhtL9ZBx0Koi2yko5mC/NqleRWvxnvI9yVpfkxK/XkXkKG
# ybRVoaW3bJOH3LsGjITTbJSXNYrCCKCIzyXiUWypBLsf+cmoqHqlD81FtJzPdtAe
# bbUf4s9TQ1Cp7ljXBFG/wEV16c8N7i+l99NMleBSvgADUWrV+M2sWZk6aqGCAyYw
# ggMiBgkqhkiG9w0BCQYxggMTMIIDDwIBATB9MGkxCzAJBgNVBAYTAlVTMRcwFQYD
# VQQKEw5EaWdpQ2VydCwgSW5jLjFBMD8GA1UEAxM4RGlnaUNlcnQgVHJ1c3RlZCBH
# NCBUaW1lU3RhbXBpbmcgUlNBNDA5NiBTSEEyNTYgMjAyNSBDQTECEAhP3DNPfkVO
# 28MPj/mSGDUwDQYJYIZIAWUDBAIBBQCgaTAYBgkqhkiG9w0BCQMxCwYJKoZIhvcN
# AQcBMBwGCSqGSIb3DQEJBTEPFw0yNjEyMjMxMjI1MTlaMC8GCSqGSIb3DQEJBDEi
# BCBJifTA2jpyI3nwowLMBrLhrCwVnMs/GrMqTGoCCVyX/DANBgkqhkiG9w0BAQEF
# AASCAgCxjj2IpL/yyIfzHIRU7pRzziL4TcDA+kUG0zzOBYi5lsCC+oHTSkO32RAB
# 7l8IJs4Z7I1jVnPezPY2I5p7X64K/CKM1h8ijv5hrcsjPUa67YCC9iAi6pjlSdmZ
# tvUzXPcIAldFP2m36rR2pFfWcja5jO7pH8UFKS4JUXHHaiaeaiGWPaH48YV1NR+1
# S+YknQpywbOtYqBKLj4iOU+kAAp9Bg+aKRF7aa7ZRyY0nQKKNf9eKB6Fe/BFmMWa
# 4rGphMzy0Sussbyc+TGaN81wyS+TIIASgy5heH9S9bHy5wk5oZO4yaEp9GYW+TZs
# Qnl4dqIdaZMRaVPBSBpTdr6l0z6AuVWqLIPr260B7imlBeRHP43bFehkMhP33t9u
# ehfmkfD0+ppH0ITGM3yLnMtyCpEN+sq9Lg38oSMb5rX8vZ/FrsP4hkBGszcyBkED
# peIRAvN+tzoBLRqH8rS7G1axr6JWfhlNewqossWFFQS6h8GImKuSfArv6/V7XhOA
# +61kdxomo38ynDwNIpEHY2iHyjByqZbOV68gm01bLMQaulyUCJHHydZ6cFoeNmA6
# 0+SoWSHQu6ldkQ7rZsDdF7z1escHnkYjz4w8vHs/zc7GXNXiIRU9tXG8G2OYZS1F
# ytXi8rJ0G3945qihDEXAHCXqXkv0IOKtU188Mgt+pI8KytZBfQ==
# SIG # End signature block
