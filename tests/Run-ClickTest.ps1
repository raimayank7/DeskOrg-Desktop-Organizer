# Runs the real DeskOrg Control Center with a scratch profile and scratch folders, and lets
# tests\ClickTest.ps1 press every button, link, check box and menu item of every window.
# Nothing of the real PC is touched: settings, rules and run records go to the scratch profile,
# DeskOrg may only tidy folders inside the scratch folder (DESKORG_TEST_ROOT), and links,
# Explorer, Notepad, the clipboard and the scheduled task are only written to dryrun.txt.
param(
    [string]$App = (Split-Path -Parent $PSScriptRoot),
    [string]$Out = (Join-Path $env:TEMP ('deskorg-clicktest-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))),
    [string]$UpdateFile = '',          # version.json to offer (default: a made-up newer version)
    [string]$Promos = '',              # promos.json for sponsor cards (default: none)
    [string]$Scale = '', [string]$Screen = '',
    [switch]$FirstRun,
    [int]$Timeout = 1800
)
$ErrorActionPreference = 'Stop'
$appVer = [regex]::Match((Get-Content -Raw (Join-Path $App 'DeskOrgExtras.ps1')), "AppVersion = '([\d.]+)'").Groups[1].Value   # no What's new window at start
$prof = Join-Path $Out 'profile'
$data = Join-Path $prof 'DeskOrg'
$desk = Join-Path $Out 'Desk'
$pick = Join-Path $Out 'Pick'
foreach ($d in @($data, $desk, $pick)) { New-Item -ItemType Directory -Force -Path $d | Out-Null }

@{ Language = 'en'; TextScale = 100; HighContrast = $false; FirstRunDone = (-not $FirstRun); LastSeenVersion = $appVer; HideSponsor = $false } |
    ConvertTo-Json | Set-Content (Join-Path $data 'settings.json') -Encoding UTF8

# Rules = DeskOrg's defaults, but the folder to tidy is the scratch Desk folder.
$rules = Get-Content -Raw (Join-Path $App 'DeskOrgRules.json') | ConvertFrom-Json
$rules.SourceFolder = $desk
$rules.SkipRecentMinutes = 0
$rules | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $data 'DeskOrgRules.json') -Encoding UTF8

# Sample files: a few types, two copies of one file (duplicate finder), an old file.
$old = (Get-Date).AddYears(-2)
'invoice' | Set-Content (Join-Path $desk 'invoice.pdf')
'notes' | Set-Content (Join-Path $desk 'notes.txt')
'same' | Set-Content (Join-Path $desk 'photo.jpg')
'same' | Set-Content (Join-Path $desk 'photo copy.jpg')
'sheet' | Set-Content (Join-Path $desk 'budget.xlsx')
'odd' | Set-Content (Join-Path $desk 'thing.zzq')
foreach ($f in Get-ChildItem $desk) { $f.LastWriteTime = $old; $f.CreationTime = $old }

if (-not $UpdateFile) {
    $UpdateFile = Join-Path $Out 'version.json'
    '{"version":"9.9.0","date":"2026-12-23","download":"https://deskorg.niveshsahayak.in/download/","notes":["Test version"]}' | Set-Content $UpdateFile -Encoding UTF8
}

$log = Join-Path $Out 'clicktest.log'
$psi = New-Object Diagnostics.ProcessStartInfo 'powershell.exe'
$psi.Arguments = "-NoProfile -STA -ExecutionPolicy Bypass -File `"$App\DeskOrgControlCenter.ps1`""
$psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
$psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
$psi.EnvironmentVariables['LOCALAPPDATA'] = $prof
$tmp = Join-Path $Out 'temp'; New-Item -ItemType Directory -Force -Path $tmp | Out-Null; $psi.EnvironmentVariables['TEMP'] = $tmp; $psi.EnvironmentVariables['TMP'] = $tmp   # DeskOrg.log of the test stays in the test folder
$psi.EnvironmentVariables['DESKORG_TEST_INSTANCE'] = '-clicktest'
$psi.EnvironmentVariables['DESKORG_CLICKTEST'] = (Join-Path $PSScriptRoot 'ClickTest.ps1')
$psi.EnvironmentVariables['DESKORG_CLICKLOG'] = $log
$psi.EnvironmentVariables['DESKORG_TEST_ROOT'] = $Out
$psi.EnvironmentVariables['DESKORG_DRYRUN'] = (Join-Path $Out 'dryrun.txt')
$psi.EnvironmentVariables['DESKORG_PICK'] = $pick
$psi.EnvironmentVariables['DESKORG_UPDATEURL'] = $UpdateFile
$psi.EnvironmentVariables['DESKORG_UPDATEMS'] = '86400000'   # no quiet check during the click test (the menu button checks)
if ($Promos) { $psi.EnvironmentVariables['DESKORG_PROMOS'] = $Promos; $psi.EnvironmentVariables['DESKORG_INDIA'] = '1' }
if ($Scale) { $psi.EnvironmentVariables['DESKORG_TESTSCALE'] = $Scale }
if ($Screen) { $psi.EnvironmentVariables['DESKORG_TESTSCREEN'] = $Screen }
$p = [Diagnostics.Process]::Start($psi)
$so = $p.StandardOutput.ReadToEndAsync(); $se = $p.StandardError.ReadToEndAsync()
if (-not $p.WaitForExit($Timeout * 1000)) { $p.Kill(); Write-Host 'TIMEOUT' }
Write-Host "exit $($p.ExitCode)  log: $log"
if ($so.Result.Trim()) { Write-Host ('OUT: ' + $so.Result.Trim()) }
if ($se.Result.Trim()) { Write-Host ('ERR: ' + $se.Result.Trim()) }
if (Test-Path $log) { Get-Content $log | Where-Object { $_ -match '^(SUMMARY|PROBLEM)' } }
