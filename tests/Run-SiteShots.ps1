# Makes the pictures for the website guide (site\img\guide-*.png) from the real DeskOrg windows.
# Scratch profile and a scratch "Desk" folder with made-up sample files; nothing of the real PC is used.
param(
    [string]$App = (Split-Path -Parent $PSScriptRoot),
    [string]$Out = 'E:\ClaudeWork\scratch\deskorg-site-shots',
    [string]$Promos = '',
    [string]$PromoCache = ''
)
$ErrorActionPreference = 'Stop'
$appVer = [regex]::Match((Get-Content -Raw (Join-Path $App 'DeskOrgExtras.ps1')), "AppVersion = '([\d.]+)'").Groups[1].Value   # no What's new window at start
if (Test-Path $Out) { Remove-Item -Recurse -Force $Out }
$prof = Join-Path $Out 'profile'; $data = Join-Path $prof 'DeskOrg'; $desk = Join-Path $Out 'Desk'; $shots = Join-Path $Out 'shots'
foreach ($d in @($data, $desk, $shots)) { New-Item -ItemType Directory -Force -Path $d | Out-Null }
@{ Language = 'en'; TextScale = 100; HighContrast = $false; FirstRunDone = $true; LastSeenVersion = $appVer; HideSponsor = $false } | ConvertTo-Json | Set-Content (Join-Path $data 'settings.json') -Encoding UTF8
$rules = Get-Content -Raw (Join-Path $App 'DeskOrgRules.json') | ConvertFrom-Json
$rules.SourceFolder = $desk; $rules.SkipRecentMinutes = 0
$rules | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $data 'DeskOrgRules.json') -Encoding UTF8
$old = (Get-Date).AddDays(-3)
foreach ($f in @('Electricity bill October.pdf', 'Holiday photo 01.jpg', 'Holiday photo 02.jpg', 'Budget 2026.xlsx', 'Meeting notes.docx', 'Setup tool.zip', 'Song demo.mp3', 'Screenshot 2026-12-20.png')) {
    $p = Join-Path $desk $f; [IO.File]::WriteAllText($p, 'sample ' + $f); (Get-Item -LiteralPath $p).LastWriteTime = $old
}
if ($PromoCache -and (Test-Path $PromoCache)) { Copy-Item -Recurse $PromoCache (Join-Path $data 'promos') }   # sponsor pictures already downloaded once
$ver = Join-Path $Out 'version.json'
'{"version":"1.4.0","date":"2027-02-01","download":"https://deskorg.niveshsahayak.in/download/","notes":["Example of a newer version"]}' | Set-Content $ver -Encoding UTF8
$psi = New-Object Diagnostics.ProcessStartInfo 'powershell.exe'
$psi.Arguments = "-NoProfile -STA -ExecutionPolicy Bypass -File `"$App\DeskOrgControlCenter.ps1`""
$psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
$e = $psi.EnvironmentVariables
$tmpDir = Join-Path $Out 'temp'; New-Item -ItemType Directory -Force -Path $tmpDir | Out-Null; $e['TEMP'] = $tmpDir; $e['TMP'] = $tmpDir; $e['LOCALAPPDATA'] = $prof; $e['DESKORG_TEST_INSTANCE'] = '-siteshots'
$e['DESKORG_CLICKTEST'] = (Join-Path $PSScriptRoot 'SiteShots.ps1'); $e['DESKORG_SHOTDIR'] = $shots
$e['DESKORG_TEST_ROOT'] = $Out; $e['DESKORG_DRYRUN'] = (Join-Path $Out 'dryrun.txt')
$e['DESKORG_UPDATEURL'] = $ver; $e['DESKORG_UPDATEMS'] = '86400000'
if ($Promos) { $e['DESKORG_PROMOS'] = $Promos; $e['DESKORG_INDIA'] = '1' }
$p = [Diagnostics.Process]::Start($psi)
if (-not $p.WaitForExit(300000)) { $p.Kill(); Write-Host 'TIMEOUT' }
Get-Content (Join-Path $shots 'shots.log')
