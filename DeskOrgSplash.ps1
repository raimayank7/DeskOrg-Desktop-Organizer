
# DeskOrgSplash.ps1
# Five-second credits splash, followed by the permanent Control Center.

$ErrorActionPreference = 'Stop'

$AppFolder = $PSScriptRoot
$LogoFile = Join-Path $AppFolder 'DeskOrgLogo.png'
$ControlCenter = Join-Path $AppFolder 'DeskOrgControlCenter.ps1'

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

$window = New-Object System.Windows.Window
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
# KX7zUQIBAAIBAAIBAAIBAAIBADAxMA0GCWCGSAFlAwQCAQUABCBkq2QM5Gu77ctm
# AEUxzG+ygm2PieqcMv68gpX9/CFjG6CCF9QwggSWMIIC/qADAgECAhBnkhO6lC+U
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
# BAGCNwIBCzEOMAwGCisGAQQBgjcCARUwLwYJKoZIhvcNAQkEMSIEIJmuX5XJcEB8
# x/aD9KGACAg93Nj/7IiQIGIF1ho2X2PKMA0GCSqGSIb3DQEBAQUABIIBgH6gyEo/
# uTnjJRh71clWMld7oupPu+LJv2+tjqOa1mYEpC8O+oh2BjenywU3EneYA/KTD4/X
# adKkhv+tRKG8OcxT+FSoTaBvXLFCXTUHCHI/He/fcOrBzBN4zG0RyUCQoPRBN2pu
# Cgi1UqzgQbNAciLr9bnADVT9jN1yyc3+gYMy6OpRD/E36ZGkMD/CN50oI7Iyjo6s
# sMMlMhx/9NLyiWNHS1WqHPCP3OF8sAQATDuTBc3e2X2uGwEQI4sGbIzsjrbqPxAF
# NW7Xs/XubsPjIPRFIZIGXP4exaBHlEoAW7ZcnFZ31EmYmssE/t6+2ClW+p5+aRpu
# ZUsrRI7WJofCFfA/HOHwLwF9oDXNRt1+x3Fk4vu7Bp2veW0ozUQoVHE9Ppv25y5Q
# EvDlnxAnbwbn0RPyC8HRgxKSVpPV0m/zMuu4YZWnMPdveZhYcoAqgn4DwRwFeNe1
# NJ/oJ3aZuCmQ7xPyMW7zKjmx/uRAXmt2tzxBZb8SYu0KVn8Y2JQcwc3d56GCAyYw
# ggMiBgkqhkiG9w0BCQYxggMTMIIDDwIBATB9MGkxCzAJBgNVBAYTAlVTMRcwFQYD
# VQQKEw5EaWdpQ2VydCwgSW5jLjFBMD8GA1UEAxM4RGlnaUNlcnQgVHJ1c3RlZCBH
# NCBUaW1lU3RhbXBpbmcgUlNBNDA5NiBTSEEyNTYgMjAyNSBDQTECEAhP3DNPfkVO
# 28MPj/mSGDUwDQYJYIZIAWUDBAIBBQCgaTAYBgkqhkiG9w0BCQMxCwYJKoZIhvcN
# AQcBMBwGCSqGSIb3DQEJBTEPFw0yNjExMjIxNTE4MDNaMC8GCSqGSIb3DQEJBDEi
# BCBfxqujfXqwTVBzxgA4EDXemTmuX50NvfHvKbTiV8h/nTANBgkqhkiG9w0BAQEF
# AASCAgBtLb8OokZM3/FnjqBfSgB0CV++uMhYG5TtD1L1FbDhM11dV+ypoIKhijEe
# y/7YmwfySVHVtaYVLivh4fWMVmyhWCU/nfBG3rOKmrKF6KJ2NM7wg/xCCug61vnE
# tLtOkq9KZ97tqyeSBiHqShl4Dj4PFOTXAVtCmK68kox6qjR5kR6isoZzzhTOn1f1
# /RwlDVnNXm97gRVAaaP7knnHNP1GT0x7Jh/KzAsuHvxLq/pg39/oJc77hnYCt3wH
# Xs8toNTYjkL8zSXXTUN7hKSt1vD71mUtjkM1BeuDRVEkzm+ayZDMHOiSktfgbYEy
# 3nmKZmNO7CGoPc9d6qBAN2877dw7bQgww1QsbvIbdXjnG+sV6pLsh/nNTIUhbgst
# +gcln75cn0Vm3QoR9sWdEtW9tp2teOPG4NSxWPXjwgIvUxhscLL4sfkisqnhWxlt
# Afg6hxAeaa9KIyW0CLveHuNzWejSwB0myKO/KeAilWTmiF/b5bB/U+4VwE1F6kyp
# XHJDYjj0myCt6WIxlS/ooIt3dIXnI6DRNCfOQPF/6cT/bUn24u52znvLzoD5ErG8
# kwjwciQJJMwoAGs8VXQqUGlYs+AZ4OWTsh7XdNJLi285V05sDr5kCx9IszNNwtWd
# lrUrH3IpTk2jGydhuEmrEc8uBPkgoEgMKmTUTdc86BQCiAUPTQ==
# SIG # End signature block
