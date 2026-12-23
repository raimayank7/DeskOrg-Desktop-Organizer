param(
    [switch]$Preview,         # work out what would move, move nothing
    [switch]$Undo,            # put back files moved earlier (the last run, or -Run / -File)
    [switch]$Auto,            # started by the background watcher (pause, quiet hours, notification)
    [switch]$FindDuplicates,  # look for identical files; writes duplicates.json, changes nothing
    [string]$Run = '',        # with -Undo: the run record to undo (file name in the Runs folder)
    [string]$File = ''        # with -Undo and -Run: put back just this one file (its current path)
)

# ==========================================================
# DeskOrg - Dynamic Desktop Organizer
# Credits: Nivesh Sahayak
# https://niveshsahayak.in
# ==========================================================

$ErrorActionPreference = 'Stop'
$LogFile = Join-Path $env:TEMP 'DeskOrg.log'
# Editable rules live in a per-user folder so the app works from a read-only
# install location (e.g. C:\Program Files). Seed from the shipped default.
$DataFolder = Join-Path $env:LOCALAPPDATA 'DeskOrg'
$RulesFile  = Join-Path $DataFolder 'DeskOrgRules.json'
$RunsFolder = Join-Path $DataFolder 'Runs'
$PauseFile  = Join-Path $DataFolder 'paused.flag'
$PreviewFile = Join-Path $DataFolder 'preview.json'
$LastRunFile = Join-Path $DataFolder 'lastrun.json'
$ProgressFile = Join-Path $DataFolder 'progress.json'
$DupFile = Join-Path $DataFolder 'duplicates.json'
$SettingsFile = Join-Path $DataFolder 'settings.json'
if (-not (Test-Path -LiteralPath $DataFolder)) {
    try { New-Item -ItemType Directory -Path $DataFolder -Force | Out-Null } catch { }
}
if (-not (Test-Path -LiteralPath $RulesFile)) {
    try {
        $DefaultRules = Join-Path $PSScriptRoot 'DeskOrgRules.json'
        if (Test-Path -LiteralPath $DefaultRules) {
            Copy-Item -LiteralPath $DefaultRules -Destination $RulesFile -Force
        }
    } catch { }
}

function Add-LogText {
    # The log is shared: the watcher and a tidy-up you start yourself can write at the same moment.
    # Try a few times and never let the log stop the tidy-up itself.
    param([string]$Text)
    for ($i = 0; $i -lt 10; $i++) {
        try { Add-Content -LiteralPath $LogFile -Encoding UTF8 -Value $Text -ErrorAction Stop; return } catch { Start-Sleep -Milliseconds 60 }
    }
}

function Write-DeskOrgLog {
    param([string]$Message)
    Add-LogText "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] $Message"
}

function Set-Progress {
    # Lets the Control Center show "3 of 12" while a run is going.
    param([string]$Phase, [int]$Done, [int]$Total, [string]$Current = '')
    try {
        (@{ Phase = $Phase; Done = $Done; Total = $Total; Current = $Current } | ConvertTo-Json) |
            Set-Content -LiteralPath $ProgressFile -Encoding UTF8
    } catch { }
}

function Clear-Progress { Remove-Item -LiteralPath $ProgressFile -Force -ErrorAction SilentlyContinue }

function Get-KnownFolder {
    # Resolves 'Desktop' or 'Downloads' from the user's own Windows settings.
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
    catch {
        Write-DeskOrgLog "WARNING: $Name registry lookup: $($_.Exception.Message)"
    }
    finally {
        if ($null -ne $key) { $key.Dispose() }
    }

    if ($Name -eq 'Desktop') {
        $path = [Environment]::GetFolderPath('DesktopDirectory')
    }
    else {
        $path = Join-Path ([Environment]::GetFolderPath('UserProfile')) $Name
    }
    if ($path -and (Test-Path -LiteralPath $path -PathType Container)) {
        return (Get-Item -LiteralPath $path).FullName
    }
    return $null
}

function Resolve-SourcePath {
    param([string]$Setting)
    if ($Setting -in @('Desktop', 'Downloads')) {
        $p = Get-KnownFolder -Name $Setting
        if (-not $p) { throw "Could not locate the Windows $Setting folder." }
        Assert-TestRoot $p
        return $p
    }
    $p = [Environment]::ExpandEnvironmentVariables($Setting)
    if (-not (Test-Path -LiteralPath $p -PathType Container)) {
        throw "Configured folder does not exist: $p"
    }
    $full = (Get-Item -LiteralPath $p).FullName
    Assert-TestRoot $full
    return $full
}

function Assert-TestRoot {
    # Tests set DESKORG_TEST_ROOT: then DeskOrg refuses to touch any folder outside it.
    param([string]$Path)
    if ($env:DESKORG_TEST_ROOT -and -not ($Path.TrimEnd('\') + '\').StartsWith(($env:DESKORG_TEST_ROOT.TrimEnd('\') + '\'), [StringComparison]::OrdinalIgnoreCase)) {
        throw "Test mode: $Path is outside the test folder."
    }
}

function Test-FolderName {
    param([string]$Name)
    return -not ([string]::IsNullOrWhiteSpace($Name) -or
        $Name -match '[\\/:*?"<>|]' -or
        $Name -in @('.', '..') -or
        [IO.Path]::IsPathRooted($Name))
}

function Get-Language {
    try {
        if (Test-Path -LiteralPath $SettingsFile) {
            $s = Get-Content -LiteralPath $SettingsFile -Raw | ConvertFrom-Json
            if ($s.Language -in @('hi', 'pa')) { return [string]$s.Language }
        }
    } catch { }
    return 'en'
}

function Get-DefaultRules {
    $map = @{}
    $groups = @{
        'PDFs' = @('.pdf')
        'Documents' = @('.doc','.docx','.txt','.rtf','.odt')
        'Spreadsheets' = @('.xls','.xlsx','.xlsm','.xlsb','.csv','.ods')
        'Presentations' = @('.ppt','.pptx','.pptm','.odp')
        'Images' = @('.jpg','.jpeg','.png','.gif','.bmp','.webp','.tif','.tiff','.svg','.heic','.avif')
        'Videos' = @('.mp4','.mkv','.avi','.mov','.wmv','.webm','.mpeg','.mpg','.m4v')
        'Audio' = @('.mp3','.wav','.aac','.flac','.m4a','.ogg','.wma')
        'Archives' = @('.zip','.rar','.7z','.tar','.gz','.bz2')
    }
    foreach ($category in $groups.Keys) {
        foreach ($ext in $groups[$category]) { $map[$ext] = $category }
    }
    return @{
        SourceFolder = 'Desktop'
        UnknownFileBehavior = 'Other Files'
        ProtectedExtensions = @(
            '.lnk','.url','.exe','.com','.scr','.msi','.msp',
            '.bat','.cmd','.ps1','.vbs','.js','.wsf','.hta',
            '.reg','.dll','.sys','.ocx','.drv','.sed'
        )
        Extensions = $map
        SkipRecentMinutes = 1
        SkipFiles = @()
        DatedFolders = 'None'
        Duplicates = 'Rename'
        ExtraFolders = @()
        NameRules = @()
        SizeRules = @()
        OldFiles = @{ Enabled = $false; Days = 90; Folder = 'Old' }
        QuietHours = @{ Enabled = $false; From = '09:00'; To = '18:00' }
    }
}

function ConvertTo-ExtMap {
    param($Obj)
    $map = @{}
    foreach ($property in $Obj.PSObject.Properties) {
        $ext = ([string]$property.Name).ToLowerInvariant()
        $category = [string]$property.Value
        if ($ext -notmatch '^\.[a-z0-9_-]+$') { throw "Invalid extension: $ext" }
        if (-not (Test-FolderName $category)) { throw "Invalid folder name for $ext" }
        $map[$ext] = $category
    }
    return $map
}

function Get-Rules {
    $defaults = Get-DefaultRules
    if (-not (Test-Path -LiteralPath $RulesFile -PathType Leaf)) {
        Write-DeskOrgLog 'Rules file missing; using built-in defaults.'
        return $defaults
    }

    try {
        $json = Get-Content -LiteralPath $RulesFile -Raw | ConvertFrom-Json
        if (-not $json.SourceFolder -or -not $json.Extensions -or
            $null -eq $json.ProtectedExtensions) {
            throw 'Required properties are missing.'
        }

        $map = ConvertTo-ExtMap $json.Extensions

        $unknown = [string]$json.UnknownFileBehavior
        if ([string]::IsNullOrWhiteSpace($unknown)) { $unknown = 'Other Files' }
        if ($unknown -ne 'Leave' -and -not (Test-FolderName $unknown)) {
            throw 'UnknownFileBehavior must be Leave or a folder name.'
        }

        # Optional settings (older rule files do not have them).
        $recent = 1
        if ($null -ne $json.SkipRecentMinutes) {
            $recent = [int]$json.SkipRecentMinutes
            if ($recent -lt 0 -or $recent -gt 1440) { throw 'SkipRecentMinutes must be 0 to 1440.' }
        }
        $dated = 'None'
        if ($json.DatedFolders) {
            $dated = [string]$json.DatedFolders
            if ($dated -notin @('None', 'Month', 'Year')) { throw 'DatedFolders must be None, Month or Year.' }
        }
        $dup = 'Rename'
        if ($json.Duplicates) {
            $dup = [string]$json.Duplicates
            if ($dup -notin @('Rename', 'Skip')) { throw 'Duplicates must be Rename or Skip.' }
        }
        $skipFiles = @()
        if ($json.SkipFiles) { $skipFiles = @($json.SkipFiles | ForEach-Object { [string]$_ }) }

        $extra = @()
        if ($json.ExtraFolders) {
            foreach ($e in @($json.ExtraFolders)) {
                $p = [string]$e.Path
                if ([string]::IsNullOrWhiteSpace($p)) { throw 'An extra folder has no Path.' }
                $u = 'Leave'
                if ($e.UnknownFileBehavior) { $u = [string]$e.UnknownFileBehavior }
                if ($u -ne 'Leave' -and -not (Test-FolderName $u)) { throw "Invalid UnknownFileBehavior for $p" }
                $ed = $dated
                if ($e.DatedFolders) {
                    $ed = [string]$e.DatedFolders
                    if ($ed -notin @('None', 'Month', 'Year')) { throw "Invalid DatedFolders for $p" }
                }
                $edup = $dup
                if ($e.Duplicates) {
                    $edup = [string]$e.Duplicates
                    if ($edup -notin @('Rename', 'Skip')) { throw "Invalid Duplicates for $p" }
                }
                $emap = $null
                if ($e.Extensions) { $emap = ConvertTo-ExtMap $e.Extensions }
                $extra += @{ Path = $p; UnknownFileBehavior = $u; DatedFolders = $ed; Duplicates = $edup; Extensions = $emap }
            }
        }

        $nameRules = @()
        foreach ($n in @($json.NameRules)) {
            if (-not $n) { continue }
            $m = [string]$n.Match; $f = [string]$n.Folder
            if ([string]::IsNullOrWhiteSpace($m)) { throw 'A name rule has no pattern.' }
            if (-not (Test-FolderName $f)) { throw "Invalid folder name for name rule '$m'" }
            $nameRules += @{ Match = $m; Folder = $f }
        }

        $sizeRules = @()
        foreach ($s in @($json.SizeRules)) {
            if (-not $s) { continue }
            $mb = [double]$s.MinMB; $f = [string]$s.Folder
            if ($mb -le 0) { throw 'A size rule needs MinMB above 0.' }
            if (-not (Test-FolderName $f)) { throw "Invalid folder name for size rule ($mb MB)" }
            $types = @()
            if ($s.Extensions) { $types = @($s.Extensions | ForEach-Object { ([string]$_).ToLowerInvariant() }) }
            $sizeRules += @{ MinMB = $mb; Folder = $f; Extensions = $types }
        }
        $sizeRules = @($sizeRules | Sort-Object { $_.MinMB } -Descending)

        $old = @{ Enabled = $false; Days = 90; Folder = 'Old' }
        if ($json.OldFiles) {
            $old.Enabled = [bool]$json.OldFiles.Enabled
            if ($null -ne $json.OldFiles.Days) { $old.Days = [int]$json.OldFiles.Days }
            if ($json.OldFiles.Folder) { $old.Folder = [string]$json.OldFiles.Folder }
            if ($old.Days -lt 1 -or $old.Days -gt 3650) { throw 'OldFiles.Days must be 1 to 3650.' }
            if (-not (Test-FolderName $old.Folder)) { throw 'Invalid OldFiles.Folder.' }
        }

        $quiet = @{ Enabled = $false; From = '09:00'; To = '18:00' }
        if ($json.QuietHours) {
            $quiet.Enabled = [bool]$json.QuietHours.Enabled
            if ($json.QuietHours.From) { $quiet.From = [string]$json.QuietHours.From }
            if ($json.QuietHours.To) { $quiet.To = [string]$json.QuietHours.To }
            $tmp = [TimeSpan]::Zero
            if (-not [TimeSpan]::TryParse($quiet.From, [ref]$tmp) -or -not [TimeSpan]::TryParse($quiet.To, [ref]$tmp)) {
                throw 'QuietHours times must look like 09:00.'
            }
        }

        return @{
            SourceFolder = [string]$json.SourceFolder
            UnknownFileBehavior = $unknown
            ProtectedExtensions = @(
                $json.ProtectedExtensions |
                    ForEach-Object { ([string]$_).ToLowerInvariant() }
            )
            Extensions = $map
            SkipRecentMinutes = $recent
            SkipFiles = $skipFiles
            DatedFolders = $dated
            Duplicates = $dup
            ExtraFolders = $extra
            NameRules = $nameRules
            SizeRules = $sizeRules
            OldFiles = $old
            QuietHours = $quiet
        }
    }
    catch {
        Write-DeskOrgLog "INVALID RULES: $($_.Exception.Message)"
        Write-DeskOrgLog 'Using built-in default rules.'
        return $defaults
    }
}

function Test-QuietNow {
    param($Rules)
    if (-not $Rules.QuietHours.Enabled) { return $false }
    $from = [TimeSpan]::Parse($Rules.QuietHours.From)
    $to = [TimeSpan]::Parse($Rules.QuietHours.To)
    $now = (Get-Date).TimeOfDay
    if ($from -le $to) { return ($now -ge $from -and $now -lt $to) }
    return ($now -ge $from -or $now -lt $to)   # overnight, e.g. 22:00 to 06:00
}

function Test-StableFile {
    param([System.IO.FileInfo]$File)

    # Require identical length and last-write time across three observations.
    # This reduces the chance of moving a file while it is being copied/saved.
    try {
        $previous = Get-Item -LiteralPath $File.FullName -ErrorAction Stop
        for ($i = 0; $i -lt 2; $i++) {
            Start-Sleep -Seconds 2
            $current = Get-Item -LiteralPath $File.FullName -ErrorAction Stop
            if ($current.Length -ne $previous.Length -or
                $current.LastWriteTimeUtc -ne $previous.LastWriteTimeUtc) {
                return $false
            }
            $previous = $current
        }

        # Skip files currently held open with restrictive sharing.
        $stream = [System.IO.File]::Open(
            $File.FullName,
            [System.IO.FileMode]::Open,
            [System.IO.FileAccess]::Read,
            [System.IO.FileShare]::None
        )
        $stream.Dispose()
        return $true
    }
    catch {
        return $false
    }
}

function Get-UniqueDestination {
    param([string]$Directory, [string]$FileName, $Planned)

    $target = Join-Path $Directory $FileName
    if (-not (Test-Path -LiteralPath $target) -and
        -not ($Planned -and $Planned.ContainsKey($target.ToLowerInvariant()))) { return $target }

    $base = [IO.Path]::GetFileNameWithoutExtension($FileName)
    $ext = [IO.Path]::GetExtension($FileName)
    $n = 1
    do {
        $target = Join-Path $Directory ("{0} ({1}){2}" -f $base, $n, $ext)
        $n++
    } while ((Test-Path -LiteralPath $target) -or
             ($Planned -and $Planned.ContainsKey($target.ToLowerInvariant())))

    return $target
}

function Save-LastRun {
    param([hashtable]$Info)
    try {
        $Info.Time = (Get-Date).ToString('s')
        ($Info | ConvertTo-Json -Depth 4) |
            Set-Content -LiteralPath $LastRunFile -Encoding UTF8
    } catch { }
}

function Show-Toast {
    param([string]$Title, [string]$Text)
    try {
        [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
        [void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
        $xml = New-Object Windows.Data.Xml.Dom.XmlDocument
        $esc = { param($s) [System.Security.SecurityElement]::Escape($s) }
        $xml.LoadXml(
            "<toast><visual><binding template='ToastGeneric'><text>$(& $esc $Title)</text>" +
            "<text>$(& $esc $Text)</text></binding></visual></toast>")
        $toast = New-Object Windows.UI.Notifications.ToastNotification $xml
        $appId = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
        [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($appId).Show($toast)
    }
    catch { Write-DeskOrgLog "Notification not shown: $($_.Exception.Message)" }
}

function Get-Plan {
    # Works out which files would move where, and why. Moves nothing.
    param($Rules, $Spec, [hashtable]$Planned, [bool]$CheckStable)

    $plan = @()
    $skipped = 0
    $now = Get-Date
    $internal = @(
        'DeskOrg.bat','DeskOrgOrganizer.ps1','DeskOrgWatcher.ps1',
        'DeskOrgAutomation.ps1','DeskOrgRules.json','desktop.ini','thumbs.db'
    )

    # Only scan files directly in the folder, never recursively.
    $files = @(Get-ChildItem -LiteralPath $Spec.Path -File -Force)
    $total = $files.Count
    $seen = 0
    foreach ($file in $files) {
        $seen++
        if ($CheckStable -and ($seen % 3 -eq 0 -or $total -le 12)) { Set-Progress 'Checking' $seen $total $file.Name }
        if ($file.Name -in $internal -or
            ($file.Attributes -band ([IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System))) {
            $skipped++; continue
        }
        $name = $file.Name
        if (@($Rules.SkipFiles | Where-Object { $name -like $_ }).Count -gt 0) {
            $skipped++; continue
        }
        $ext = $file.Extension.ToLowerInvariant()
        if ($Rules.ProtectedExtensions -contains $ext) { $skipped++; continue }

        # Which folder does this file go to, and why? First match wins.
        $category = $null; $why = ''; $yearOnly = $false
        $ageDays = ($now - $file.LastWriteTime).TotalDays
        if ($Rules.OldFiles.Enabled -and $ageDays -ge $Rules.OldFiles.Days) {
            $category = $Rules.OldFiles.Folder
            $why = "Not touched for $([int]$Rules.OldFiles.Days)+ days"
            $yearOnly = $true
        }
        if (-not $category) {
            foreach ($nr in $Rules.NameRules) {
                if ($name -like $nr.Match) { $category = $nr.Folder; $why = "Name matches '$($nr.Match)'"; break }
            }
        }
        if (-not $category) {
            $mb = $file.Length / 1MB
            foreach ($sr in $Rules.SizeRules) {
                if ($mb -ge $sr.MinMB -and ($sr.Extensions.Count -eq 0 -or $sr.Extensions -contains $ext)) {
                    $category = $sr.Folder; $why = "Bigger than $($sr.MinMB) MB"; break
                }
            }
        }
        if (-not $category) {
            if ($Spec.Ext.ContainsKey($ext)) { $category = $Spec.Ext[$ext]; $why = "File type $ext" }
            elseif ($Spec.Unknown -eq 'Leave') { $skipped++; continue }
            else {
                $category = $Spec.Unknown
                $why = if ($ext) { "Type $ext has no rule" } else { 'File has no type' }
            }
        }

        if ($Rules.SkipRecentMinutes -gt 0 -and
            ($now - $file.LastWriteTime).TotalMinutes -lt $Rules.SkipRecentMinutes) {
            Write-DeskOrgLog "DEFERRED: Changed in the last $($Rules.SkipRecentMinutes) minute(s): $($file.FullName)"
            $skipped++; continue
        }

        if ($CheckStable -and -not (Test-StableFile -File $file)) {
            Write-DeskOrgLog "DEFERRED: File changing or busy: $($file.FullName)"
            $skipped++; continue
        }

        $folder = Join-Path $Spec.Path $category
        if ($yearOnly) { $folder = Join-Path $folder $file.LastWriteTime.ToString('yyyy') }
        elseif ($Spec.Dated -eq 'Month') { $folder = Join-Path $folder $file.LastWriteTime.ToString('yyyy-MM') }
        elseif ($Spec.Dated -eq 'Year') { $folder = Join-Path $folder $file.LastWriteTime.ToString('yyyy') }

        $plain = Join-Path $folder $name
        $exists = (Test-Path -LiteralPath $plain) -or $Planned.ContainsKey($plain.ToLowerInvariant())
        if ($exists -and $Spec.Dup -eq 'Skip') {
            Write-DeskOrgLog "SKIPPED (same name already there): $($file.FullName)"
            $skipped++; continue
        }

        $target = Get-UniqueDestination -Directory $folder -FileName $name -Planned $Planned
        $Planned[$target.ToLowerInvariant()] = $true
        $plan += [pscustomobject]@{
            From = $file.FullName; To = $target; Folder = $folder
            Renamed = ($target -ne $plain); Why = $why
        }
    }
    return @{ Plan = $plan; Skipped = $skipped }
}

function Invoke-DeskOrg {
    # A named mutex prevents overlapping scans by the watcher and manual run.
    $mutex = New-Object System.Threading.Mutex($false, 'Local\DeskOrgOrganizer')
    $locked = $false
    try {
        try { $locked = $mutex.WaitOne(0) }
        catch [System.Threading.AbandonedMutexException] { $locked = $true }

        if (-not $locked) {
            Write-DeskOrgLog 'Scan skipped: another DeskOrg scan is already running.'
            return
        }

        if ($Auto -and (Test-Path -LiteralPath $PauseFile)) {
            Write-DeskOrgLog 'Scan skipped: DeskOrg is paused.'
            return
        }

        $rules = Get-Rules
        if ($Auto -and (Test-QuietNow $rules)) {
            Write-DeskOrgLog 'Scan skipped: quiet hours.'
            return
        }

        # Folders to look at: the main one, then any extra folders.
        $folders = @()
        $folders += @{
            Path = (Resolve-SourcePath $rules.SourceFolder); Unknown = $rules.UnknownFileBehavior
            Dated = $rules.DatedFolders; Dup = $rules.Duplicates; Ext = $rules.Extensions
        }
        foreach ($e in $rules.ExtraFolders) {
            try {
                $p = Resolve-SourcePath $e.Path
                if (-not ($folders | Where-Object { $_.Path -eq $p })) {
                    $ext = if ($e.Extensions) { $e.Extensions } else { $rules.Extensions }
                    $folders += @{
                        Path = $p; Unknown = $e.UnknownFileBehavior
                        Dated = $e.DatedFolders; Dup = $e.Duplicates; Ext = $ext
                    }
                }
            }
            catch { Write-DeskOrgLog "WARNING: Extra folder skipped: $($_.Exception.Message)" }
        }

        $mode = if ($Preview) { 'Preview' } else { 'Scan' }
        Write-DeskOrgLog "$mode started. Folders: $(($folders | ForEach-Object { $_.Path }) -join '; ')"

        $planned = @{}
        $all = @()
        $skipped = 0
        foreach ($f in $folders) {
            $r = Get-Plan -Rules $rules -Spec $f -Planned $planned -CheckStable (-not $Preview)
            $all += $r.Plan
            $skipped += $r.Skipped
        }

        if ($Preview) {
            $items = @($all | ForEach-Object {
                @{ From = $_.From; To = $_.To; Renamed = $_.Renamed; Why = $_.Why }
            })
            (@{ Time = (Get-Date).ToString('s'); Skipped = $skipped; Items = $items } |
                ConvertTo-Json -Depth 4) |
                Set-Content -LiteralPath $PreviewFile -Encoding UTF8
            Write-DeskOrgLog "Preview finished. WouldMove=$($all.Count) Skipped=$skipped"
            Write-Host "Preview: $($all.Count) file(s) would move, $skipped left alone."
            foreach ($i in $all) { Write-Host "  $($i.From)  ->  $($i.To)   [$($i.Why)]" }
            return
        }

        $moves = @()
        $failed = 0
        $created = @()
        $done = 0
        foreach ($i in $all) {
            $done++
            Set-Progress 'Moving' $done $all.Count ([IO.Path]::GetFileName($i.From))
            try {
                # Re-check just before moving: the file may have gone or the name been taken.
                if (-not (Test-Path -LiteralPath $i.From -PathType Leaf)) { continue }
                if (-not (Test-Path -LiteralPath $i.Folder -PathType Container)) {
                    # Remember every folder we have to create (category and dated sub-folder).
                    $walk = $i.Folder
                    while ($walk -and -not (Test-Path -LiteralPath $walk -PathType Container)) {
                        if ($created -notcontains $walk) { $created += $walk }
                        $walk = Split-Path -Parent $walk
                    }
                    New-Item -ItemType Directory -Path $i.Folder -Force -ErrorAction Stop | Out-Null
                }
                $target = $i.To
                if (Test-Path -LiteralPath $target) {
                    $target = Get-UniqueDestination -Directory $i.Folder -FileName ([IO.Path]::GetFileName($i.From)) -Planned $null
                }
                # File.Move does not overwrite an existing target.
                [System.IO.File]::Move($i.From, $target)
                Write-DeskOrgLog "MOVED: $($i.From) -> $target"
                $moves += @{ From = $i.From; To = $target; Why = $i.Why }
            }
            catch {
                Write-DeskOrgLog "ERROR: '$($i.From)': $($_.Exception.Message)"
                $failed++
            }
        }
        Clear-Progress

        # Keep a record of this run so it can be undone.
        if ($moves.Count -gt 0) {
            if (-not (Test-Path -LiteralPath $RunsFolder)) {
                New-Item -ItemType Directory -Path $RunsFolder -Force | Out-Null
            }
            $runFile = Join-Path $RunsFolder ('run-{0}.json' -f (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
            (@{ Time = (Get-Date).ToString('s'); Auto = [bool]$Auto; Created = $created; Moves = $moves } |
                ConvertTo-Json -Depth 5) |
                Set-Content -LiteralPath $runFile -Encoding UTF8
            # Keep the newest 60 records.
            Get-ChildItem -LiteralPath $RunsFolder -Filter 'run-*.json' |
                Sort-Object Name -Descending | Select-Object -Skip 60 |
                Remove-Item -Force -ErrorAction SilentlyContinue
        }

        Write-DeskOrgLog "Scan finished. Moved=$($moves.Count) Skipped=$skipped Failed=$failed"
        Save-LastRun @{ Action = 'organize'; Moved = $moves.Count; Skipped = $skipped; Failed = $failed }
        if ($Auto -and $moves.Count -gt 0) {
            $msg = switch (Get-Language) {
                'hi' { "{0} फ़ाइलें व्यवस्थित की गईं। पूर्ववत करने के लिए DeskOrg खोलें।" }
                'pa' { "{0} ਫ਼ਾਈਲਾਂ ਸੰਭਾਲੀਆਂ ਗਈਆਂ। ਵਾਪਸ ਕਰਨ ਲਈ DeskOrg ਖੋਲ੍ਹੋ।" }
                default { "{0} file(s) tidied. Open DeskOrg to undo." }
            }
            Show-Toast 'DeskOrg' ($msg -f $moves.Count)
        }
    }
    finally {
        Clear-Progress
        if ($locked) { $mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
}

function Invoke-Undo {
    $mutex = New-Object System.Threading.Mutex($false, 'Local\DeskOrgOrganizer')
    $locked = $false
    try {
        try { $locked = $mutex.WaitOne(0) }
        catch [System.Threading.AbandonedMutexException] { $locked = $true }
        if (-not $locked) { throw 'A scan is running right now. Try again in a moment.' }

        $run = $null
        if ($Run) {
            $candidate = Join-Path $RunsFolder ([IO.Path]::GetFileName($Run))
            if (Test-Path -LiteralPath $candidate -PathType Leaf) { $run = Get-Item -LiteralPath $candidate }
        }
        elseif (Test-Path -LiteralPath $RunsFolder) {
            $run = Get-ChildItem -LiteralPath $RunsFolder -Filter 'run-*.json' |
                Where-Object { $_.Name -notlike '*.undone.json' } |
                Sort-Object Name -Descending | Select-Object -First 1
        }
        if (-not $run -or $run.Name -like '*.undone.json') {
            Write-Host 'There is nothing to undo.'
            Write-DeskOrgLog 'Undo: nothing to undo.'
            Save-LastRun @{ Action = 'undo'; Restored = 0; Missing = 0; Failed = 0; Nothing = $true }
            return
        }

        $data = Get-Content -LiteralPath $run.FullName -Raw | ConvertFrom-Json
        $all = @($data.Moves)
        $todo = if ($File) { @($all | Where-Object { $_.To -eq $File }) } else { $all }
        $restored = 0; $missing = 0; $failed = 0
        $handled = @()
        foreach ($m in $todo) {
            try {
                if (-not (Test-Path -LiteralPath $m.To -PathType Leaf)) { $missing++; $handled += $m.To; continue }
                $dir = Split-Path -Parent $m.From
                if (-not (Test-Path -LiteralPath $dir -PathType Container)) { $missing++; continue }
                $back = $m.From
                if (Test-Path -LiteralPath $back) {
                    $back = Get-UniqueDestination -Directory $dir -FileName ([IO.Path]::GetFileName($m.From)) -Planned $null
                }
                [System.IO.File]::Move($m.To, $back)
                Write-DeskOrgLog "UNDONE: $($m.To) -> $back"
                $restored++
                $handled += $m.To
            }
            catch {
                Write-DeskOrgLog "UNDO ERROR: '$($m.To)': $($_.Exception.Message)"
                $failed++
            }
        }

        # Remove folders this run created, only if they are now empty.
        foreach ($c in @($data.Created) | Sort-Object { $_.Length } -Descending) {
            try {
                if ($c -and (Test-Path -LiteralPath $c -PathType Container) -and
                    -not (Get-ChildItem -LiteralPath $c -Force)) {
                    Remove-Item -LiteralPath $c -Force
                }
            } catch { }
        }

        if ($File) {
            # One file put back: take it out of the record; the run is "undone" when none is left.
            $left = @($all | Where-Object { $_.To -notin $handled })
            if ($left.Count -eq 0) {
                Rename-Item -LiteralPath $run.FullName -NewName ($run.BaseName + '.undone.json') -Force
            }
            else {
                (@{ Time = $data.Time; Auto = $data.Auto; Created = @($data.Created); Moves = $left } |
                    ConvertTo-Json -Depth 5) | Set-Content -LiteralPath $run.FullName -Encoding UTF8
            }
        }
        else {
            # Mark the record as used so the next undo goes one run further back.
            Rename-Item -LiteralPath $run.FullName -NewName ($run.BaseName + '.undone.json') -Force
        }
        Write-DeskOrgLog "Undo finished. Restored=$restored Missing=$missing Failed=$failed"
        Write-Host "Undo: $restored file(s) put back, $missing could not be found, $failed failed."
        Save-LastRun @{ Action = 'undo'; Restored = $restored; Missing = $missing; Failed = $failed }
    }
    finally {
        if ($locked) { $mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
}

function Invoke-FindDuplicates {
    # Groups identical files (same size, then same SHA-256). Changes nothing.
    $rules = Get-Rules
    $roots = @(Resolve-SourcePath $rules.SourceFolder)
    foreach ($e in $rules.ExtraFolders) {
        try { $roots += (Resolve-SourcePath $e.Path) } catch { }
    }
    $roots = @($roots | Select-Object -Unique)
    Write-DeskOrgLog "Duplicate search started: $($roots -join '; ')"

    $files = @()
    foreach ($r in $roots) {
        $files += @(Get-ChildItem -LiteralPath $r -File -Recurse -Force -ErrorAction SilentlyContinue |
            Where-Object { $_.Length -gt 0 -and
                -not ($_.Attributes -band ([IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System)) })
        if ($files.Count -gt 50000) { break }
    }
    $bySize = $files | Group-Object Length | Where-Object { $_.Count -gt 1 }
    $candidates = @($bySize | ForEach-Object { $_.Group })
    $groups = @()
    $n = 0
    $hashes = @{}
    foreach ($f in $candidates) {
        $n++
        if ($n % 5 -eq 0) { Set-Progress 'Comparing' $n $candidates.Count $f.Name }
        try {
            $h = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256 -ErrorAction Stop).Hash
            $key = "$($f.Length)|$h"
            if (-not $hashes.ContainsKey($key)) { $hashes[$key] = @() }
            $hashes[$key] += $f
        } catch { }
    }
    foreach ($key in $hashes.Keys) {
        $g = @($hashes[$key])
        if ($g.Count -gt 1) {
            $groups += @{
                Size = $g[0].Length
                Files = @($g | Sort-Object LastWriteTime | ForEach-Object {
                    @{ Path = $_.FullName; Modified = $_.LastWriteTime.ToString('s') }
                })
            }
        }
    }
    $groups = @($groups | Sort-Object { $_.Size * ($_.Files.Count - 1) } -Descending)
    (@{ Time = (Get-Date).ToString('s'); Scanned = $files.Count; Groups = $groups } |
        ConvertTo-Json -Depth 6) | Set-Content -LiteralPath $DupFile -Encoding UTF8
    Clear-Progress
    Write-DeskOrgLog "Duplicate search finished. Files=$($files.Count) Groups=$($groups.Count)"
    Write-Host "Found $($groups.Count) group(s) of identical files among $($files.Count) file(s)."
}

try {
    Add-LogText (
        "`r`n==========================================`r`n" +
        "DeskOrg run requested: $(Get-Date)`r`n" +
        'Designed & Developed by: Nivesh Sahayak - https://www.niveshsahayak.in'
    )
    if ($FindDuplicates) { Invoke-FindDuplicates }
    elseif ($Undo) { Invoke-Undo }
    else { Invoke-DeskOrg }
    exit 0
}
catch {
    try { Write-DeskOrgLog "FATAL ERROR: $($_.Exception.Message)" } catch {}
    try { Save-LastRun @{ Action = 'error'; Error = $_.Exception.Message } } catch {}
    try { Clear-Progress } catch {}
    Write-Error $_
    exit 1
}


# SIG # Begin signature block
# MIIeUQYJKoZIhvcNAQcCoIIeQjCCHj4CAQExDzANBglghkgBZQMEAgEFADB5Bgor
# BgEEAYI3AgEEoGswaTA0BgorBgEEAYI3AgEeMCYCAwEAAAQQH8w7YFlLCE63JNLG
# KX7zUQIBAAIBAAIBAAIBAAIBADAxMA0GCWCGSAFlAwQCAQUABCAor/TaRiczjdlI
# zntRPc2gyc/+IslbYWzWpVw8xIefOaCCF9QwggSWMIIC/qADAgECAhBnkhO6lC+U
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
# BAGCNwIBCzEOMAwGCisGAQQBgjcCARUwLwYJKoZIhvcNAQkEMSIEINW7XXI42dUg
# FggXunvlmQcBr4K+e6oJEFg/bqIdnllnMA0GCSqGSIb3DQEBAQUABIIBgJj0vKKP
# BIlo4iiUVkeg+qJN24a/PcQm21jKoSKqCjWhcwAlV7V5uO/PZb3IQhv6nTHd2mHu
# HCr7qDikux2iaQowhIa+w1QtLFdUQQa/rn/aJqwdDCq4zF2EV3HgvqS+emio6Dc0
# 7ZRV3FuxhOo29g2OPU5VFnmtP3iHv9ZDypkspZpf+AP8URNtM2aDWvtejxS66AcO
# tJg55qMdeyudUEU4tssqVKuO/0lM+msTpt8Cj1emm6XNXZ9nd0ZBTQcn0wJ3ym2V
# iuUC4x8b2yREUPTYkOHWngtIKqox35C+ws4XGrB82zSUfai3aNvyX9CG/AlJgmD1
# 3rXqAsZzNmrgN9I8vLBa/W/o7cY2B5gcnLLVRyPxqgVXtpDXFmpUdrPZXwTZ6x4R
# pzvhmBoc1T0N3x30KcsnWvNNLiYArDbkK50EuOQmA59EsJaZflkaQNKMOsH72NBO
# RqiM+OJYoW55JIr3uwlt6SwRNcCzbVzTeEz4xQjpyToR4azW82XYHcEjPaGCAyYw
# ggMiBgkqhkiG9w0BCQYxggMTMIIDDwIBATB9MGkxCzAJBgNVBAYTAlVTMRcwFQYD
# VQQKEw5EaWdpQ2VydCwgSW5jLjFBMD8GA1UEAxM4RGlnaUNlcnQgVHJ1c3RlZCBH
# NCBUaW1lU3RhbXBpbmcgUlNBNDA5NiBTSEEyNTYgMjAyNSBDQTECEAhP3DNPfkVO
# 28MPj/mSGDUwDQYJYIZIAWUDBAIBBQCgaTAYBgkqhkiG9w0BCQMxCwYJKoZIhvcN
# AQcBMBwGCSqGSIb3DQEJBTEPFw0yNjEyMjMxMjI1MTlaMC8GCSqGSIb3DQEJBDEi
# BCBbUsBUD3NUapqznmTTzQ1ONHf0lYdZSsCpPUExBHoM/jANBgkqhkiG9w0BAQEF
# AASCAgCNRd180raMdHTXJhMyFRmARP4F0jwXy2WPDUeg98fB8Ww8nMIPT9wznI9L
# 0TEUM74UmZMN7QuXuexijvWucpD1wQqZni5otbaND6aDEmemKYxHbwvaq+dkW06G
# pPgI45X/pPzwmwBUHIIFV+liycvN7ANmZMz/09OEa6VwsI2TapBZL2y94zOkeZwP
# B6Uf+motHFJEuS2GLfVE9CuMmjNvg4t89wDa26+p2q9VvRSj4tnzHjRr1qT9Iaoq
# VSfGUjNKzn8HISLTmE4CBjE3mbq3We0jdzjGaU/EzNBAvCU9hZxa0dOt6V5p5wlI
# xWv8qm+5V1FhSGiWNkVkPErKSXvI3LkeB9BBpzz3I7llgbgjAbbAqzENHqWef0FL
# O1Sn1gwR0tjq1Rs3euwtNKaaptWMDjlSVSNUzW+La312QPWtGquwfU1N/jpqUUty
# Zq4FWOz3TY4QC3I4R4vSqZ8PrPZRxAr06TKStz8bOe4NTD2s/1jsaYn2+6C4Y7GY
# +OCjk0XoZQV2KlnCB1IbC0zaGL7dUmTHsdmihJhNFmhOJ+4crmCFlPZ07VBQfmTy
# ZORfw51Sc54zOFe9EP41bW7p1yVL8qpwyxu0mJjnbCt7DvbRovm3bPYEngjYtspK
# Ltx6+OMdPWLC+jREEdTmXiqeGkhLoUknzDjE5cUgE82nYrx9Eg==
# SIG # End signature block
