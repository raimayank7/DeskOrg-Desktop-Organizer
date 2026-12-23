# Real Setup test for DeskOrg, without touching the real install.
# 1. Makes a TEST copy of DeskOrg.iss: own AppId and name "DeskOrg TEST", no admin (PrivilegesRequired=lowest),
#    installs into a scratch folder, shortcuts into scratch "Desktop" / "StartMenu" folders, no certificate
#    import, no scheduled-task removal on uninstall. Same [Files] = the same signed files as the real Setup.
# 2. Runs that Setup and presses its real wizard buttons (UI Automation: Install, then Finish with
#    "Open DeskOrg TEST now" ticked). The program then starts through the real DeskOrgStart.bat
#    (AllSigned), with a scratch profile, and tests\ClickTest.ps1 presses every button (125 % text).
# 3. Starts the installed copy a second time through DeskOrgStart.bat at 150 % and runs the click test again.
# 4. Uninstalls the TEST copy with the real uninstaller (UI Automation: Yes, OK) and checks it is gone.
param(
    [string]$App = (Split-Path -Parent $PSScriptRoot),
    [string]$Out = (Join-Path $env:TEMP ('deskorg-setuptest-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))),
    [string]$Promos = '',
    [int]$Timeout = 1800
)
$ErrorActionPreference = 'Stop'
$appVer = [regex]::Match((Get-Content -Raw (Join-Path $App 'DeskOrgExtras.ps1')), "AppVersion = '([\d.]+)'").Groups[1].Value   # no What's new window at start
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
$fail = New-Object System.Collections.ArrayList
function Say($t) { Write-Host $t; Add-Content -LiteralPath (Join-Path $Out 'setuptest.log') -Value $t }
function Bad($t) { [void]$fail.Add($t); Say ("FAIL: " + $t) }
New-Item -ItemType Directory -Force -Path $Out | Out-Null
$prog = Join-Path $Out 'Program'

# ---- 1. TEST copy of the installer script ----
$iss = Get-Content -Raw (Join-Path $App 'DeskOrg.iss')
$iss = $iss -replace '(?m)^#define SrcDir\s+".*"', ('#define SrcDir        "' + $App + '"')
$iss = $iss -replace '(?m)^#define AppName\s+".*"', '#define AppName       "DeskOrg TEST"'
$iss = $iss -replace '(?m)^AppId=.*$', 'AppId={{6B0E7C41-9D2A-4F3B-8E55-1C7A2D9E4F10}'
$iss = $iss -replace '(?m)^PrivilegesRequired=.*$', 'PrivilegesRequired=lowest'
$iss = $iss -replace '(?m)^DefaultDirName=.*$', ('DefaultDirName=' + $prog)
$iss = $iss -replace '(?m)^OutputDir=.*$', ('OutputDir=' + (Join-Path $Out 'Setup'))
$iss = $iss -replace '(?m)^OutputBaseFilename=.*$', 'OutputBaseFilename=DeskOrgSetup-TEST'
$iss = $iss.Replace('Name: "{group}\', ('Name: "' + (Join-Path $Out 'StartMenu') + '\')).Replace('Name: "{autodesktop}\', ('Name: "' + (Join-Path $Out 'Desktop') + '\'))
# No certificate import (needs admin; this PC already trusts the certificate for this user).
$iss = [regex]::Replace($iss, '(?ms)^; Trust the DeskOrg certificate.*?waituntilterminated\r?\n', '')
# Uninstall must never touch the real scheduled task or certificates: drop [UninstallRun].
$iss = [regex]::Replace($iss, '(?ms)^\[UninstallRun\].*?(?=^\[Code\])', '')
$issTmp = Join-Path $Out 'DeskOrg-TEST.iss'
Set-Content -LiteralPath $issTmp -Value $iss -Encoding UTF8
if ($iss -match 'Import-Certificate|DeskOrgAutomation.ps1"" Uninstall|\{autodesktop\}|\{group\}\\') { throw 'TEST installer script still has a real-PC step.' }
$iscc = @("$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe", "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe", "$env:ProgramFiles\Inno Setup 6\ISCC.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
& $iscc $issTmp | Out-Null
if ($LASTEXITCODE -ne 0) { throw "TEST Setup compile failed ($LASTEXITCODE)" }
$setup = Join-Path $Out 'Setup\DeskOrgSetup-TEST.exe'
Say "TEST Setup built: $setup"

# ---- scratch profile, rules and desk (same as Run-ClickTest) ----
$tmpDir = Join-Path $Out 'temp'; New-Item -ItemType Directory -Force -Path $tmpDir | Out-Null; $prof = Join-Path $Out 'profile'; $data = Join-Path $prof 'DeskOrg'; $desk = Join-Path $Out 'Desk'; $pick = Join-Path $Out 'Pick'
foreach ($d in @($data, $desk, $pick)) { New-Item -ItemType Directory -Force -Path $d | Out-Null }
@{ Language = 'en'; TextScale = 100; HighContrast = $false; FirstRunDone = $true; LastSeenVersion = $appVer; HideSponsor = $false } | ConvertTo-Json | Set-Content (Join-Path $data 'settings.json') -Encoding UTF8
$rules = Get-Content -Raw (Join-Path $App 'DeskOrgRules.json') | ConvertFrom-Json
$rules.SourceFolder = $desk; $rules.SkipRecentMinutes = 0
$rules | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $data 'DeskOrgRules.json') -Encoding UTF8
'invoice' | Set-Content (Join-Path $desk 'invoice.pdf')
$verFile = Join-Path $Out 'version.json'
'{"version":"9.9.0","date":"2026-12-23","download":"https://deskorg.niveshsahayak.in/download/","notes":["Test version"]}' | Set-Content $verFile -Encoding UTF8

# The click test must be signed to run under AllSigned: a signed copy in the scratch folder.
$ct = Join-Path $Out 'ClickTest.ps1'
$txt = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'ClickTest.ps1'))
[IO.File]::WriteAllText($ct, (($txt -replace "`r`n", "`n") -replace "`n", "`r`n").TrimEnd() + "`r`n`r`n", (New-Object Text.UTF8Encoding($true)))
$cert = Get-ChildItem Cert:\CurrentUser\My | Where-Object { $_.Thumbprint -eq 'A0FA0F88EEFC198ECFD98BD1B18A362DA1499E90' -and $_.HasPrivateKey } | Select-Object -First 1
[void](Set-AuthenticodeSignature -FilePath $ct -Certificate $cert -HashAlgorithm SHA256)

function Set-TestEnv($psi, [string]$log, [string]$scale) {
    $e = $psi.EnvironmentVariables
    $e['LOCALAPPDATA'] = $prof; $e['TEMP'] = $tmpDir; $e['TMP'] = $tmpDir; $e['DESKORG_TEST_INSTANCE'] = '-setuptest'
    $e['DESKORG_CLICKTEST'] = $ct; $e['DESKORG_CLICKLOG'] = $log; $e['DESKORG_TEST_ROOT'] = $Out
    $e['DESKORG_DRYRUN'] = (Join-Path $Out 'dryrun.txt'); $e['DESKORG_PICK'] = $pick
    $e['DESKORG_UPDATEURL'] = $verFile; $e['DESKORG_UPDATEMS'] = '86400000'; $e['DESKORG_TESTSCALE'] = $scale; $e['DESKORG_TESTSCREEN'] = '1366x768'
    if ($Promos) { $e['DESKORG_PROMOS'] = $Promos; $e['DESKORG_INDIA'] = '1' }
}
function Find-Window([int[]]$Pids, [int]$Sec = 60) {
    $root = [System.Windows.Automation.AutomationElement]::RootElement
    for ($i = 0; $i -lt $Sec * 4; $i++) {
        foreach ($p in $Pids) {
            $c = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $p)
            $w = $root.FindFirst([System.Windows.Automation.TreeScope]::Children, $c)
            if ($w) { return $w }
        }
        Start-Sleep -Milliseconds 250
    }
}
function Press($win, [string]$name, [int]$Sec = 60) {
    for ($i = 0; $i -lt $Sec * 4; $i++) {
        $c = New-Object System.Windows.Automation.AndCondition(
            (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::Button)),
            (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, $name)))
        $b = $win.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $c)
        if ($b -and $b.Current.IsEnabled) {
            $b.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
            Say "  pressed '$name'"
            return $true
        }
        Start-Sleep -Milliseconds 250
    }
    Bad "button '$name' not found"; return $false
}
function Child-Pids([int]$parent) { @(Get-CimInstance Win32_Process -Filter "ParentProcessId=$parent" | ForEach-Object { $_.ProcessId }) }
function Wait-Log([string]$log, [int]$sec) {
    for ($i = 0; $i -lt $sec; $i++) { if ((Test-Path $log) -and (Select-String -LiteralPath $log -Pattern '^SUMMARY' -Quiet)) { return $true }; Start-Sleep 1 }
    return $false
}
function Check-Log([string]$log, [string]$what) {
    if (-not (Wait-Log $log $Timeout)) { Bad "$what : click test did not finish"; return }
    $sum = Select-String -LiteralPath $log -Pattern '^SUMMARY' | Select-Object -First 1
    Say "$what : $($sum.Line)"
    foreach ($l in (Select-String -LiteralPath $log -Pattern '^PROBLEM-LIST')) { Bad "$what : $($l.Line)" }
    foreach ($l in (Select-String -LiteralPath $log -Pattern 'PowerShell error noted')) {
        if ($l.Line -notmatch "(Cannot find path|cannot access the file) .*(preview|lastrun|progress)\.json|That file is not a DeskOrg rules file") { Bad "$what : $($l.Line)" }
    }
}

# ---- 2. install with the real wizard, finish opens DeskOrg ----
$log1 = Join-Path $Out 'clicktest-125.log'
$psi = New-Object Diagnostics.ProcessStartInfo $setup
$psi.UseShellExecute = $false
Set-TestEnv $psi $log1 '1.25'
$sp = [Diagnostics.Process]::Start($psi)
Say "Setup started (pid $($sp.Id))"
Start-Sleep 2
$wiz = Find-Window (@($sp.Id) + (Child-Pids $sp.Id)) 60
if (-not $wiz) { Bad 'Setup wizard window not found' } else {
    Say ("  wizard: " + $wiz.Current.Name)
    [void](Press $wiz 'Install')
    [void](Press $wiz 'Finish' 180)
}
$sp.WaitForExit(120000) | Out-Null
foreach ($f in @('DeskOrgStart.bat', 'DeskOrgControlCenter.ps1', 'DeskOrgExtras.ps1', 'DeskOrg.ico', 'wa-green.png', 'unins000.exe')) {
    if (-not (Test-Path (Join-Path $prog $f))) { Bad "not installed: $f" }
}
# Installed files = the repository's signed files, byte for byte.
foreach ($f in Get-ChildItem $prog -File | Where-Object { $_.Name -notlike 'unins*' }) {
    $src = Join-Path $App $f.Name
    if ((Get-FileHash $src).Hash -ne (Get-FileHash $f.FullName).Hash) { Bad "installed $($f.Name) differs from the source" }
    if ($f.Extension -eq '.ps1' -and (Get-AuthenticodeSignature $f.FullName).Status -ne 'Valid') { Bad "installed $($f.Name) signature not Valid" }
}
foreach ($l in @('Desktop\DeskOrg TEST.lnk', 'StartMenu\DeskOrg TEST.lnk', 'StartMenu\Uninstall DeskOrg TEST.lnk')) { if (-not (Test-Path (Join-Path $Out $l))) { Bad "shortcut missing: $l" } }
$un = @(Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -eq 'DeskOrg TEST' })
if ($un.Count -ne 1) { Bad "uninstall entry count $($un.Count)" } else { Say "  uninstall entry: $($un[0].DisplayName) $($un[0].DisplayVersion) $($un[0].Publisher)" }
& (Join-Path $PSScriptRoot 'Check-IconAndAppId.ps1') -Program $prog -OutDir (Join-Path $Out 'icons') -Tag '125' -Shortcuts @((Join-Path $Out 'Desktop\DeskOrg TEST.lnk'), (Join-Path $Out 'StartMenu\DeskOrg TEST.lnk')) | ForEach-Object { Say "  icon-check 125: $_"; if ($_ -match 'FAIL|none|appID $|app ID: $') { Bad "icon-check 125: $_" } }
Check-Log $log1 'Installed copy, opened by Setup Finish, 125 %'

# ---- 3. second start through the installed DeskOrgStart.bat, 150 % ----
$log2 = Join-Path $Out 'clicktest-150.log'
$psi2 = New-Object Diagnostics.ProcessStartInfo 'cmd.exe'
$psi2.Arguments = '/c "' + (Join-Path $prog 'DeskOrgStart.bat') + '"'
$psi2.UseShellExecute = $false; $psi2.CreateNoWindow = $true
Set-TestEnv $psi2 $log2 '1.5'
[void][Diagnostics.Process]::Start($psi2)
& (Join-Path $PSScriptRoot 'Check-IconAndAppId.ps1') -Program $prog -OutDir (Join-Path $Out 'icons') -Tag '150' -Shortcuts @((Join-Path $Out 'Desktop\DeskOrg TEST.lnk'), (Join-Path $Out 'StartMenu\DeskOrg TEST.lnk')) | ForEach-Object { Say "  icon-check 150: $_"; if ($_ -match 'FAIL|none|appID $|app ID: $') { Bad "icon-check 150: $_" } }
Check-Log $log2 'Installed copy, opened by DeskOrgStart.bat, 150 %'
Start-Sleep 3
# ---- 100 %: a short start through DeskOrgStart.bat for the icon check only ----
$psi3 = New-Object Diagnostics.ProcessStartInfo 'cmd.exe'
$psi3.Arguments = '/c "' + (Join-Path $prog 'DeskOrgStart.bat') + '"'
$psi3.UseShellExecute = $false; $psi3.CreateNoWindow = $true
Set-TestEnv $psi3 (Join-Path $Out 'none.log') '1.0'
$psi3.EnvironmentVariables.Remove('DESKORG_CLICKTEST')
$psi3.EnvironmentVariables['DESKORG_SHOT'] = (Join-Path $Out 'icons\100-shot.png'); $psi3.EnvironmentVariables['DESKORG_SHOTWAIT'] = '25000'
[void][Diagnostics.Process]::Start($psi3)
& (Join-Path $PSScriptRoot 'Check-IconAndAppId.ps1') -Program $prog -OutDir (Join-Path $Out 'icons') -Tag '100' -Shortcuts @((Join-Path $Out 'Desktop\DeskOrg TEST.lnk'), (Join-Path $Out 'StartMenu\DeskOrg TEST.lnk')) | ForEach-Object { Say "  icon-check 100: $_"; if ($_ -match 'FAIL|none|appID $|app ID: $') { Bad "icon-check 100: $_" } }
Start-Sleep 25
Start-Sleep 3

# ---- 4. uninstall with the real uninstaller ----
$left = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like "*$prog*" })
if ($left.Count) { Bad "DeskOrg TEST still running before uninstall ($($left.Count))"; $left | ForEach-Object { Stop-Process -Id $_.ProcessId -Force } }
$up = Start-Process -FilePath (Join-Path $prog 'unins000.exe') -PassThru
Start-Sleep 2
$uw = Find-Window (@($up.Id) + (Child-Pids $up.Id)) 60
if ($uw) { Say ("  uninstaller: " + $uw.Current.Name); [void](Press $uw 'Yes') }
Start-Sleep 3
for ($k = 0; $k -lt 120; $k++) {
    $pids = @($up.Id) + (Child-Pids $up.Id) + @(Get-Process -Name '_iu*', 'unins*' -ErrorAction SilentlyContinue | ForEach-Object Id)
    $done = Find-Window $pids 1
    if ($done -and $done.Current.Name -match 'Uninstall') {
        $okc = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, 'OK')
        if ($done.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $okc)) { [void](Press $done 'OK' 5); break }
    }
    if (-not (Test-Path (Join-Path $prog 'DeskOrgStart.bat')) -and -not (Get-Process -Id $up.Id -ErrorAction SilentlyContinue)) { break }
}
Start-Sleep 5
if (Test-Path (Join-Path $prog 'DeskOrgControlCenter.ps1')) { Bad 'program files still there after uninstall' }
foreach ($l in @('Desktop\DeskOrg TEST.lnk', 'StartMenu\DeskOrg TEST.lnk')) { if (Test-Path (Join-Path $Out $l)) { Bad "shortcut still there: $l" } }
if (@(Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -eq 'DeskOrg TEST' }).Count) { Bad 'uninstall entry still there' }
Say ("RESULT: " + $(if ($fail.Count) { "$($fail.Count) failure(s)" } else { 'all passed' }))
