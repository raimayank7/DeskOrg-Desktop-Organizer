
# ==========================================================
# DeskOrg Smart Automation - Background Watcher
# Credits: Nivesh Sahayak
# https://niveshsahayak.in
# ==========================================================

$ErrorActionPreference = 'Stop'
$LogFile = Join-Path $env:TEMP 'DeskOrg.log'
# Editable rules live in a per-user folder so the app works from a read-only
# install location (e.g. C:\Program Files). Seed from the shipped default.
$DataFolder = Join-Path $env:LOCALAPPDATA 'DeskOrg'
$RulesFile  = Join-Path $DataFolder 'DeskOrgRules.json'
if (-not (Test-Path -LiteralPath $RulesFile)) {
    try {
        if (-not (Test-Path -LiteralPath $DataFolder)) {
            New-Item -ItemType Directory -Path $DataFolder -Force | Out-Null
        }
        $DefaultRules = Join-Path $PSScriptRoot 'DeskOrgRules.json'
        if (Test-Path -LiteralPath $DefaultRules) {
            Copy-Item -LiteralPath $DefaultRules -Destination $RulesFile -Force
        }
    } catch { }
}
$Organizer = Join-Path $PSScriptRoot 'DeskOrgOrganizer.ps1'
$StopFile = Join-Path $env:TEMP 'DeskOrgWatcher.stop'
$Mutex = $null
$OwnsMutex = $false
$Watchers = @()
$Sources = @()

function Write-Log {
    param([string]$Message)
    Add-Content -LiteralPath $LogFile -Encoding UTF8 -Value (
        "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] WATCHER: $Message"
    )
}

function Get-KnownFolderPath {
    # 'Desktop' or 'Downloads' as set in the user's Windows profile.
    param([string]$Name)
    $guid = @{ Desktop = 'Desktop'; Downloads = '{374DE290-123F-4565-9164-39C4925E467B}' }[$Name]
    $key = $null
    try {
        $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey(
            'Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
        )
        if ($null -ne $key) {
            $value = $key.GetValue(
                $guid, $null,
                [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames
            )
            if ($value) {
                $path = [Environment]::ExpandEnvironmentVariables([string]$value)
                if (Test-Path -LiteralPath $path -PathType Container) {
                    return (Get-Item -LiteralPath $path).FullName
                }
            }
        }
    }
    finally {
        if ($null -ne $key) { $key.Dispose() }
    }
    if ($Name -eq 'Desktop') { return [Environment]::GetFolderPath('DesktopDirectory') }
    $p = Join-Path ([Environment]::GetFolderPath('UserProfile')) $Name
    if (Test-Path -LiteralPath $p -PathType Container) { return $p }
    return $null
}

function Resolve-WatchPath {
    param([string]$Setting)
    if ($Setting -in @('Desktop', 'Downloads')) { return (Get-KnownFolderPath $Setting) }
    $p = [Environment]::ExpandEnvironmentVariables($Setting)
    if (Test-Path -LiteralPath $p -PathType Container) { return (Get-Item -LiteralPath $p).FullName }
    return $null
}

function Get-WatchFolders {
    # The main folder plus any extra folders from the rules file.
    $list = @()
    $main = 'Desktop'
    $extra = @()
    if (Test-Path -LiteralPath $RulesFile -PathType Leaf) {
        try {
            $config = Get-Content -LiteralPath $RulesFile -Raw | ConvertFrom-Json
            if ($config.SourceFolder) { $main = [string]$config.SourceFolder }
            foreach ($e in @($config.ExtraFolders)) { if ($e -and $e.Path) { $extra += [string]$e.Path } }
        }
        catch {
            Write-Log 'Rules file could not be read. Watching the Desktop fallback.'
        }
    }
    $p = Resolve-WatchPath $main
    if (-not $p) { throw "Configured watch folder does not exist: $main" }
    $list += $p
    foreach ($e in $extra) {
        $q = Resolve-WatchPath $e
        if ($q -and ($list -notcontains $q)) { $list += $q }
        elseif (-not $q) { Write-Log "Extra folder not found, not watched: $e" }
    }
    return $list
}

function Invoke-Organizer {
    if (Test-Path -LiteralPath $StopFile) { return }

    Write-Log 'Starting organizer scan.'
    & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" `
        -NoLogo -NoProfile -ExecutionPolicy AllSigned `
        -File $Organizer -Auto

    Write-Log "Organizer exit code: $LASTEXITCODE"
}

try {
    # A mutex prevents multiple watcher instances for this Windows user.
    $Mutex = New-Object System.Threading.Mutex(
        $false, 'Local\DeskOrgSmartWatcher'
    )
    try {
        $OwnsMutex = $Mutex.WaitOne(0)
    }
    catch [System.Threading.AbandonedMutexException] {
        $OwnsMutex = $true
    }

    if (-not $OwnsMutex) {
        Write-Log 'Another watcher is already running; exiting.'
        exit 0
    }

    if (Test-Path -LiteralPath $StopFile) {
        Remove-Item -LiteralPath $StopFile -Force -ErrorAction SilentlyContinue
    }

    if (-not (Test-Path -LiteralPath $Organizer -PathType Leaf)) {
        throw "Organizer script not found: $Organizer"
    }

    $folders = @(Get-WatchFolders)
    $index = 0
    foreach ($folder in $folders) {
        $index++
        Write-Log "Monitoring: $folder"
        $w = New-Object System.IO.FileSystemWatcher
        $w.Path = $folder
        $w.Filter = '*'
        $w.IncludeSubdirectories = $false
        $w.NotifyFilter = [IO.NotifyFilters]'FileName, LastWrite, Size, CreationTime'
        foreach ($evt in 'Created', 'Changed', 'Renamed') {
            $id = "DeskOrg.$evt.$index"
            Register-ObjectEvent -InputObject $w -EventName $evt -SourceIdentifier $id | Out-Null
            $Sources += $id
        }
        $w.EnableRaisingEvents = $true
        $Watchers += $w
    }

    # Run once when the watcher starts.
    Invoke-Organizer
    $nextScan = (Get-Date).AddMinutes(5)

    while (-not (Test-Path -LiteralPath $StopFile)) {
        # Short waits allow a disable request to be noticed promptly.
        $event = Wait-Event -Timeout 5

        if (Test-Path -LiteralPath $StopFile) { break }

        if ($null -ne $event) {
            if ($event.SourceIdentifier -in $Sources) {
                Remove-Event -EventIdentifier $event.EventIdentifier `
                    -ErrorAction SilentlyContinue

                # Debounce event bursts. The organizer then independently
                # checks that each file is stable and not locked.
                Start-Sleep -Seconds 8

                Get-Event |
                    Where-Object { $_.SourceIdentifier -in $Sources } |
                    Remove-Event -ErrorAction SilentlyContinue

                if (-not (Test-Path -LiteralPath $StopFile)) {
                    Invoke-Organizer
                }
            }
            else {
                Remove-Event -EventIdentifier $event.EventIdentifier `
                    -ErrorAction SilentlyContinue
            }
        }

        if ((Get-Date) -ge $nextScan) {
            if (-not (Test-Path -LiteralPath $StopFile)) {
                Write-Log 'Five-minute reconciliation scan.'
                Invoke-Organizer
            }
            $nextScan = (Get-Date).AddMinutes(5)
        }
    }

    Write-Log 'Stop requested. Watcher shutting down.'
}
catch {
    Write-Log "FATAL ERROR: $($_.Exception.Message)"
}
finally {
    foreach ($w in $Watchers) {
        try { $w.EnableRaisingEvents = $false; $w.Dispose() } catch { }
    }

    foreach ($sourceId in $Sources) {
        Unregister-Event -SourceIdentifier $sourceId `
            -ErrorAction SilentlyContinue
        Get-Event -SourceIdentifier $sourceId -ErrorAction SilentlyContinue |
            Remove-Event -ErrorAction SilentlyContinue
    }

    if ($OwnsMutex -and $null -ne $Mutex) {
        $Mutex.ReleaseMutex()
    }
    if ($null -ne $Mutex) { $Mutex.Dispose() }
}


# SIG # Begin signature block
# MIIeUQYJKoZIhvcNAQcCoIIeQjCCHj4CAQExDzANBglghkgBZQMEAgEFADB5Bgor
# BgEEAYI3AgEEoGswaTA0BgorBgEEAYI3AgEeMCYCAwEAAAQQH8w7YFlLCE63JNLG
# KX7zUQIBAAIBAAIBAAIBAAIBADAxMA0GCWCGSAFlAwQCAQUABCChWBPIK8weFQyi
# 7SeE6rQwIHyNkbQjWiJsj/8FYkwK9aCCF9QwggSWMIIC/qADAgECAhBnkhO6lC+U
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
# BAGCNwIBCzEOMAwGCisGAQQBgjcCARUwLwYJKoZIhvcNAQkEMSIEIEOp5KUqFgGB
# 7HA5tbu12LTWhfaA7I4SU1pTNlUqrzFKMA0GCSqGSIb3DQEBAQUABIIBgDi3fuYB
# XjZrIUn68nyaJl5E9YYwJqDJJQlFx37QryiRH2AFrIEbramRZPdEGU1CEvu8nYZo
# n08VZDwMNeFs5sl9C0Uqs1T8wmqDpkrVkwpxV2uvjFneJuE5iyLpdoBXYMlR1Wgn
# XuNry1BQN0aD846aiTiEcbTtuytIdRA7QaY8OluLz2lwVENm9aUvNNEoRyOKzceF
# Tw6H5Y+AtBVkMtm27A33PcS61JFVfcJlAn2DhWeDYA1OVF4z4O29UHWuCxQpOCre
# DYseT/Z5UBZf9ubLfCHkLNx4zdTeXPg4RSfQJfsTiEOJuAIqUx7HWgJaZ6QtHB1r
# l4gjG2qxr/B/6wJIhe/GTumwQgXYIFiY6GOYXBhjEtCLhehfbCa6+akuHr7VL+51
# 4JZ1YbYMQRlT5ckyzHW5VVJklLFtOS1jyuHmqvunVAaW8Rv4ibTLDuF81MtFQjsp
# sX7o6eMkt84htT7/6OPHk+1vEvtQ/IQdI6MEL3KOpl6YkQZVHpaJ8gzgsaGCAyYw
# ggMiBgkqhkiG9w0BCQYxggMTMIIDDwIBATB9MGkxCzAJBgNVBAYTAlVTMRcwFQYD
# VQQKEw5EaWdpQ2VydCwgSW5jLjFBMD8GA1UEAxM4RGlnaUNlcnQgVHJ1c3RlZCBH
# NCBUaW1lU3RhbXBpbmcgUlNBNDA5NiBTSEEyNTYgMjAyNSBDQTECEAhP3DNPfkVO
# 28MPj/mSGDUwDQYJYIZIAWUDBAIBBQCgaTAYBgkqhkiG9w0BCQMxCwYJKoZIhvcN
# AQcBMBwGCSqGSIb3DQEJBTEPFw0yNjEyMDgxNTQ0NDdaMC8GCSqGSIb3DQEJBDEi
# BCAO/gyI/tAuZkIMEhrOQOPGIbGpcmgyWfJKbjiLp92DajANBgkqhkiG9w0BAQEF
# AASCAgCpLy4OzU1M/11nRqSaZ23CgU1yoF/YfghLehqrd2TZmGsTgL+YHBevicxF
# OZBjJuza5iEE1ixFmH4hRPmzH6hVGJABLGYw//RGzQqyRHnMkQHFc25xbli0Vv0h
# uT73h1AWejF1pHWs2HAAmRbJg2g/c7QoWBQI/3/MBR36/z4GftFhHFxbhEmQ03W7
# Xzo/MF9nv/bjkwMGkwC70fj3ycVDDbuW6QxYHIw+1apun6pWuYAP1aojxGwVVIu3
# izRLScgYEIv5DQre9wHl0ZpoHGehB21kL1D6+f+/AMbBzIUekw4L+J+awoM3rOVP
# /2sNARJ9V1Yti2uMc/72ks/LzhomaelMLlN4wWEaVG0ReIyqiUTS0LCzHaAJpdjc
# X8BayftUNSaqUNoZbtJEFQsI6iJJq75hcF818/HfFPmiqS9Yo8EO7OLIsBEF9ClT
# PqdTOusTmRwkB+UbUhmc2az/sXZIa+7iF+xtWh0V0seh6smGtsLsUKBJLe8mQ/Y2
# HFPsDy/5juPg4DK3U7zF2Wr9MgB2z/o3pbNkgRGy5E2vbph/1UGkhI5rfKkHDEwy
# EfSKcLG+TC4SNEDNxZ8QiZ4fvNk0ZJnLI9phP/Hk51UCE7SykRJdcvzKu0tXPMy8
# ApPcX3RWxHPwtv9cmw9ZxzDYIx8eUAjF9F5xwDxZ5n1DBxT79g==
# SIG # End signature block
