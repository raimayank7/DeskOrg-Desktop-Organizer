
#requires -Version 5.1
# ==========================================================
# DeskOrg Control Center | Modern WPF UI
# Credits: Nivesh Sahayak
# https://niveshsahayak.in | 8054009300
# ==========================================================

$ErrorActionPreference = 'Stop'

$AppFolder = $PSScriptRoot
$OrganizerFile = Join-Path $AppFolder 'DeskOrg.bat'
$AutomationFile = Join-Path $AppFolder 'DeskOrgAutomation.ps1'
# Editable rules live in a per-user folder so the app works from a read-only
# install location (e.g. C:\Program Files). Seed from the shipped default.
$DataFolder = Join-Path $env:LOCALAPPDATA 'DeskOrg'
$RulesFile = Join-Path $DataFolder 'DeskOrgRules.json'
if (-not (Test-Path -LiteralPath $RulesFile)) {
    try {
        if (-not (Test-Path -LiteralPath $DataFolder)) {
            New-Item -ItemType Directory -Path $DataFolder -Force | Out-Null
        }
        $DefaultRules = Join-Path $AppFolder 'DeskOrgRules.json'
        if (Test-Path -LiteralPath $DefaultRules) {
            Copy-Item -LiteralPath $DefaultRules -Destination $RulesFile -Force
        }
    } catch { }
}
$LogoFile = Join-Path $AppFolder 'DeskOrgLogo.png'
$LogFile = Join-Path $env:TEMP 'DeskOrg.log'

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

# Extra features: preview, undo, rules editor, tray icon, update check.
. (Join-Path $AppFolder 'DeskOrgExtras.ps1')
# Only one Control Center at a time: a second start brings the open one forward.
if (-not (Enter-SingleInstance)) { exit 0 }

# ---------------- THEME ----------------

$script:C = @{
    Background = '#07090F'
    Sidebar    = '#0A0E1A'
    Panel      = '#0E1424'
    Panel2     = '#151D32'
    Border     = '#243049'
    Text       = '#EAF0FF'
    Muted      = '#8A93B2'
    Teal       = '#2FE6C8'
    Purple     = '#8C7BFF'
    Amber      = '#FFB44D'
    Blue       = '#49A6FF'
    Red        = '#FF5C9A'
}

# High-contrast option (setting from the Where files go page)
Apply-Appearance

# Bundled display font (Unbounded) with graceful fallback to Segoe UI
try {
    $script:DisplayFont = New-Object System.Windows.Media.FontFamily(
        ('file:///' + ($AppFolder -replace '\\', '/') + '/#Unbounded'))
} catch {
    $script:DisplayFont = New-Object System.Windows.Media.FontFamily('Segoe UI')
}

# Build a left-to-right linear-gradient brush from hex stops
function New-Grad {
    param([string[]]$Hex, [double[]]$Pos, [string]$Start = '0,0', [string]$End = '1,0')
    $g = New-Object System.Windows.Media.LinearGradientBrush
    $g.StartPoint = $Start; $g.EndPoint = $End
    for ($k = 0; $k -lt $Hex.Count; $k++) {
        [void]$g.GradientStops.Add((New-Object System.Windows.Media.GradientStop (
            [System.Windows.Media.ColorConverter]::ConvertFromString($Hex[$k]), $Pos[$k])))
    }
    return $g
}

$script:CurrentPage = 'Home'
$script:Window = $null
$script:PageHost = $null
$script:PageTitle = $null
$script:PageSubtitle = $null
$script:NavButtons = @{}
$script:StatusLine = $null

# ---------------- HELPERS ----------------

function New-Text {
    param(
        [string]$Text,
        [int]$Size = 13,
        [string]$Color = $script:C.Text,
        [switch]$Bold,
        [switch]$Wrap,
        [switch]$Display
    )

    $t = New-Object System.Windows.Controls.TextBlock
    $t.Text = $Text
    $t.FontSize = $Size
    $t.Foreground = $Color
    if ($Display) {
        $t.FontFamily = $script:DisplayFont
        $t.FontWeight = [System.Windows.FontWeights]::Bold
    } elseif ($Bold) {
        $t.FontWeight = [System.Windows.FontWeights]::SemiBold
    }
    if ($Wrap) {
        $t.TextWrapping = 'Wrap'
    }
    return $t
}

function New-Stack {
    $s = New-Object System.Windows.Controls.StackPanel
    return $s
}

function New-Card {
    param(
        [string]$Title,
        [string]$Description = '',
        [string]$Accent = '#65E4D4'
    )

    $border = New-Object System.Windows.Controls.Border
    $border.Background = $script:C.Panel
    $border.BorderBrush = $script:C.Border
    $border.BorderThickness = '1'
    $border.CornerRadius = '15'
    $border.Padding = '18'
    $border.Margin = '0,0,0,14'

    $body = New-Stack

    [void]$body.Children.Add((New-Text $Title 16 $Accent -Display))

    if ($Description) {
        $desc = New-Text $Description 11 $script:C.Muted -Wrap
        $desc.Margin = '0,5,0,12'
        [void]$body.Children.Add($desc)
    }

    $border.Child = $body

    return @{
        Border = $border
        Body = $body
    }
}

function Set-DeskOrgButtonStyle {
    param(
        [System.Windows.Controls.Button]$Button,
        [string]$NormalBackground = '#101A2E',
        [string]$NormalBorder = '#263A53',
        [switch]$KeepBackground
    )

    $Button.Background = $NormalBackground
    $Button.BorderBrush = $NormalBorder
    $Button.Foreground = $script:C.Text
    $Button.BorderThickness = '1'
    $Button.Cursor = [System.Windows.Input.Cursors]::Hand

    # Primary (gradient) buttons keep their background on hover; others shift tone.
    $bgHover = if ($KeepBackground) { '' } else { '<Setter TargetName="CardBorder" Property="Background" Value="#15203A"/>' }
    $bgPress = if ($KeepBackground) { '' } else { '<Setter TargetName="CardBorder" Property="Background" Value="#10332E"/>' }

    $template = @"
<ControlTemplate
    xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
    xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
    TargetType="{x:Type Button}">
    <Border x:Name="CardBorder"
            Background="{TemplateBinding Background}"
            BorderBrush="{TemplateBinding BorderBrush}"
            BorderThickness="{TemplateBinding BorderThickness}"
            CornerRadius="13"
            SnapsToDevicePixels="True">
        <ContentPresenter
            Margin="{TemplateBinding Padding}"
            HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}"
            VerticalAlignment="{TemplateBinding VerticalContentAlignment}"
            RecognizesAccessKey="True"/>
    </Border>
    <ControlTemplate.Triggers>
        <Trigger Property="IsMouseOver" Value="True">
            $bgHover
            <Setter TargetName="CardBorder" Property="BorderBrush" Value="#2FE6C8"/>
        </Trigger>
        <Trigger Property="IsPressed" Value="True">
            $bgPress
            <Setter TargetName="CardBorder" Property="BorderBrush" Value="#2FE6C8"/>
        </Trigger>
        <Trigger Property="IsEnabled" Value="False">
            <Setter TargetName="CardBorder" Property="Opacity" Value="0.55"/>
        </Trigger>
    </ControlTemplate.Triggers>
</ControlTemplate>
"@

    $Button.Template =
        [System.Windows.Markup.XamlReader]::Parse($template)
}

function New-ActionButton {
    param(
        [string]$Title,
        [string]$Description = '',
        [scriptblock]$Action,
        [string]$Accent = '#65E4D4',
        [switch]$Primary
    )

    $b = New-Object System.Windows.Controls.Button
    $b.Padding = '13,11'
    $b.Margin = '0,0,0,9'
    $b.HorizontalContentAlignment = 'Stretch'
    $b.Background = if ($Primary) { '#123A35' } else { $script:C.Panel2 }
    $b.Foreground = if ($Primary) { '#FFFFFF' } else { $script:C.Text }
    $b.BorderBrush = if ($Primary) { $script:C.Teal } else { $script:C.Border }
    $b.BorderThickness = '1'
    $b.Cursor = [System.Windows.Input.Cursors]::Hand
    # Smooth-looking hover effect without hiding text
# Code inside .GetNewClosure() cannot see $script: variables: copy the colours first.
$hoverC = $script:C
$b.Add_MouseEnter({
    if ($Primary) {
        $this.Background = '#18504A'
    } else {
        $this.Background = '#15463E'
        $this.BorderBrush = $hoverC.Teal
    }
}.GetNewClosure())

$b.Add_MouseLeave({
    if ($Primary) {
        $this.Background = '#123A35'
    }
    else {
        $this.Background = $hoverC.Panel2
        $this.BorderBrush = $hoverC.Border
    }
}.GetNewClosure())
    $b.HorizontalAlignment = 'Stretch'

    $titleColor = if ($Primary) { '#FFFFFF' } else { $script:C.Text }
    $descColor  = if ($Primary) { '#E6ECFB' } else { $script:C.Muted }

    $s = New-Stack
    [void]$s.Children.Add((New-Text $Title 13 $titleColor -Bold))

    if ($Description) {
        $d = New-Text $Description 10 $descColor -Wrap
        $d.Margin = '0,3,0,0'
        [void]$s.Children.Add($d)
    }

    $b.Content = $s
if ($Primary) {
    # Calm main button: dark teal with a teal outline (the old bright gradient was tiring to look at).
    Set-DeskOrgButtonStyle -Button $b -NormalBackground '#123A35' -NormalBorder $script:C.Teal
} else {
    Set-DeskOrgButtonStyle -Button $b -NormalBackground $script:C.Panel2 -NormalBorder $script:C.Border
}
    if ($Action) {
        $b.Add_Click($Action)
    }

    return $b
}

function Add-Action {
    param(
        $Card,
        [string]$Title,
        [string]$Description,
        [scriptblock]$Action,
        [string]$Accent = '#65E4D4',
        [switch]$Primary
    )

    $button = New-ActionButton `
        -Title $Title `
        -Description $Description `
        -Action $Action `
        -Accent $Accent `
        -Primary:$Primary

    [void]$Card.Body.Children.Add($button)
}

function Show-Message {
    # Messages now use DeskOrg's own dark dialog (see DeskOrgExtras.ps1).
    param([string]$Message, [string]$Title = 'DeskOrg', $Icon = $null)
    $warn = ($Icon -eq [System.Windows.MessageBoxImage]::Warning -or $Icon -eq [System.Windows.MessageBoxImage]::Error)
    [void](Show-Dialog -Message $Message -Title $Title -Warn:$warn)
}

function Show-MessageOld {
    param(
        [string]$Message,
        [string]$Title = 'DeskOrg',
        [System.Windows.MessageBoxImage]$Icon =
            [System.Windows.MessageBoxImage]::Information
    )

    $MessageBox = New-Object System.Windows.Window
    $MessageBox.Title = $Title
    $MessageBox.Width = 440
    $MessageBox.SizeToContent = 'Height'
    $MessageBox.WindowStartupLocation = 'CenterScreen'
    $MessageBox.ResizeMode = 'NoResize'
    $MessageBox.ShowInTaskbar = $false
    $MessageBox.Background = [System.Windows.Media.Brushes]::White
    $MessageBox.Padding = '20'

    $Panel = New-Object System.Windows.Controls.StackPanel

    $Text = New-Object System.Windows.Controls.TextBlock
    $Text.Text = $Message
    $Text.TextWrapping = 'Wrap'
    $Text.Margin = '0,0,0,20'
    $Text.FontSize = 14

    $Button = New-Object System.Windows.Controls.Button
    $Button.Content = 'OK'
    $Button.Width = 90
    $Button.Height = 32
    $Button.HorizontalAlignment = 'Right'
    $Button.IsDefault = $true

    $Button.Add_Click({
        $MessageBox.Close()
    })

    $Panel.Children.Add($Text) | Out-Null
    $Panel.Children.Add($Button) | Out-Null

    $MessageBox.Content = $Panel

    # Enter closes the window through the default OK button.
    $MessageBox.ShowDialog() | Out-Null
}

function Set-Status {
    param([string]$Message)

    if ($script:StatusLine) {
        $script:StatusLine.Text = $Message
    }
}

function Open-FileSafely {
    param(
        [string]$Path,
        [string]$Description
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        Show-Message (
            "$Description was not found." +
            [Environment]::NewLine +
            $Path
        ) 'DeskOrg' ([System.Windows.MessageBoxImage]::Warning)
        return
    }

    try {
        Start-Outside $Path
        Set-Status "Opened $Description."
    }
    catch {
        Show-Message (
            "Unable to open $Description." +
            [Environment]::NewLine +
            $_.Exception.Message
        ) 'DeskOrg' ([System.Windows.MessageBoxImage]::Error)
    }
}

function Invoke-Organizer {
    if (-not (Test-Path -LiteralPath $OrganizerFile -PathType Leaf)) {
        Show-Message (
            "The organizer launcher was not found." +
            [Environment]::NewLine +
            $OrganizerFile
        ) 'DeskOrg' ([System.Windows.MessageBoxImage]::Warning)
        return
    }

    try {
        # Runs hidden in the background and tells the user what happened.
        Invoke-OrganizeNow
    }
    catch {
        Show-Message (
            "Unable to launch DeskOrg Organizer." +
            [Environment]::NewLine +
            $_.Exception.Message
        ) 'DeskOrg' ([System.Windows.MessageBoxImage]::Error)
    }
}

function Invoke-Automation {
    param(
        [ValidateSet('Install', 'Status', 'Disable', 'Uninstall', 'Test')]
        [string]$Action
    )

    if (-not (Test-Path -LiteralPath $AutomationFile -PathType Leaf)) {
        Show-Message (
            "The automation script was not found." +
            [Environment]::NewLine +
            $AutomationFile
        ) 'DeskOrg Automation' ([System.Windows.MessageBoxImage]::Warning)
        return
    }

    if ($env:DESKORG_DRYRUN) {
        # Tests never install, change or remove the real scheduled task.
        [IO.File]::AppendAllText($env:DESKORG_DRYRUN, "automation $Action`r`n")
        Set-Status "Automation command started: $Action"
        return
    }
    try {
        # Run the automation command and keep its console open.
$command = '& "' + $AutomationFile + '" ' + $Action +
    '; Write-Host ""; [void](Read-Host "Press Enter to close this window"); exit'

        $encodedCommand = [Convert]::ToBase64String(
            [System.Text.Encoding]::Unicode.GetBytes($command)
        )

        Start-Process `
            -FilePath 'powershell.exe' `
            -ArgumentList @(
                '-NoProfile',
                '-ExecutionPolicy', 'AllSigned',
                '-NoExit',
                '-EncodedCommand', $encodedCommand
            ) `
            -WorkingDirectory $AppFolder `
            -ErrorAction Stop

        Set-Status "Automation command started: $Action"
    }
    catch {
        Show-Message (
            "Unable to start the automation command." +
            [Environment]::NewLine +
            $_.Exception.Message
        ) 'DeskOrg Automation' ([System.Windows.MessageBoxImage]::Error)
    }
}

function Get-StatusSummary {
    $rulesState = if (Test-Path -LiteralPath $RulesFile -PathType Leaf) {
        'Available'
    } else {
        'Missing'
    }

    $automationState = if (
        Test-Path -LiteralPath $AutomationFile -PathType Leaf
    ) {
        'Available'
    } else {
        'Missing'
    }

    $logState = if (Test-Path -LiteralPath $LogFile -PathType Leaf) {
        'Log created'
    } else {
        'No log yet'
    }

    return [PSCustomObject]@{
        Rules = $rulesState
        Automation = $automationState
        Log = $logState
    }
}

function Navigate-To {
    param([string]$Page)

    $script:CurrentPage = $Page

    foreach ($key in $script:NavButtons.Keys) {
        $btn = $script:NavButtons[$key]
        if ($key -eq $Page) {
            $btn.Background = '#10332E'
            $btn.BorderBrush = $script:C.Teal
            $btn.Foreground = $script:C.Teal
        } else {
            $btn.Background = $script:C.Sidebar
            $btn.BorderBrush = $script:C.Sidebar
            $btn.Foreground = $script:C.Muted
        }
    }

    $script:PageHost.Children.Clear()

    switch ($Page) {
        'Home' {
            $script:PageTitle.Text = T 'title.Home'
            $script:PageSubtitle.Text = T 'sub.Home'
            Build-HomePage
            # The privacy note goes at the bottom of the home page.
            if ($script:PageHost.Children.Count -gt 0) { Add-PrivacyCard $script:PageHost.Children[$script:PageHost.Children.Count - 1] }
        }
        'Organize' {
            $script:PageTitle.Text = T 'title.Organize'
            $script:PageSubtitle.Text = T 'sub.Organize'
            Build-OrganizePage
        }
        'Automation' {
            $script:PageTitle.Text = T 'title.Automation'
            $script:PageSubtitle.Text = T 'sub.Automation'
            Build-AutomationPage
        }
        'Settings' {
            $script:PageTitle.Text = T 'title.Settings'
            $script:PageSubtitle.Text = T 'sub.Settings'
            Build-SettingsPage
        }
        'Activity' {
            $script:PageTitle.Text = T 'title.Activity'
            $script:PageSubtitle.Text = T 'sub.Activity'
            Build-ActivityPage
        }
    }

    Add-UpdateBanner
    Add-SponsorCard
}

# ---------------- PAGE LAYOUT HELPERS ----------------

function New-PageStack {
    $stack = New-Stack
    $stack.Margin = '0,0,12,0'
    return $stack
}

function Add-PageCard {
    param($Target, $Card)
    [void]$Target.Children.Add($Card.Border)
}

function Build-HomePage {
    $root = New-PageStack

    $welcome = New-Object System.Windows.Controls.Border
    $welcome.Background = New-Grad @('#0E1A2E','#15132B','#201033') @(0.0,0.55,1.0) '0,0' '1,1'
    $welcome.BorderBrush = '#2A2550'
    $welcome.BorderThickness = '1'
    $welcome.CornerRadius = '18'
    $welcome.Padding = '22'
    $welcome.Margin = '0,0,0,18'

    $welcomeStack = New-Stack
    [void]$welcomeStack.Children.Add(
        (New-Text 'MAKE SPACE FOR WHAT MATTERS.' 10 $script:C.Teal -Bold)
    )

    $welcomeTitle = New-Text 'Your desktop, sorted.' 30 $script:C.Text -Display -Wrap
    $welcomeTitle.Margin = '0,8,0,7'
    [void]$welcomeStack.Children.Add($welcomeTitle)

    [void]$welcomeStack.Children.Add(
        (New-Text 'Organize files, manage automation, and keep your workflow simple.' 12 $script:C.Muted -Wrap)
    )

    $welcome.Child = $welcomeStack
    [void]$root.Children.Add($welcome)

    $section = New-Text 'YOUR WORKSPACE' 10 $script:C.Muted -Bold
    $section.Margin = '2,0,0,10'
    [void]$root.Children.Add($section)

    $cardsGrid = New-Object System.Windows.Controls.Grid
    $cardsGrid.Margin = '0,0,0,15'

    foreach ($i in 1..2) {
        $col = New-Object System.Windows.Controls.ColumnDefinition
        $col.Width = New-Object System.Windows.GridLength(
            1, [System.Windows.GridUnitType]::Star
        )
        [void]$cardsGrid.ColumnDefinitions.Add($col)
    }

    foreach ($i in 1..2) {
        $row = New-Object System.Windows.Controls.RowDefinition
        $row.Height = [System.Windows.GridLength]::Auto
        [void]$cardsGrid.RowDefinitions.Add($row)
    }

    $items = @(
        @{
            Title = (T 'nav.Organize')
            Desc = (T 'home.org.d')
            Accent = $script:C.Teal
            Page = 'Organize'
            Icon = '01'
        },
        @{
            Title = (T 'nav.Automation')
            Desc = (T 'home.auto.d')
            Accent = $script:C.Purple
            Page = 'Automation'
            Icon = '02'
        },
        @{
            Title = (T 'nav.Settings')
            Desc = (T 'home.set.d')
            Accent = $script:C.Amber
            Page = 'Settings'
            Icon = '03'
        },
        @{
            Title = (T 'nav.Activity')
            Desc = (T 'home.hist.d')
            Accent = $script:C.Blue
            Page = 'Activity'
            Icon = '04'
        }
    )

    for ($i = 0; $i -lt $items.Count; $i++) {
        $item = $items[$i]
        $card = New-Object System.Windows.Controls.Button
        $card.Background = $script:C.Panel
        $card.BorderBrush = $script:C.Border
        $card.BorderThickness = '1'

# Custom dark-theme template: prevents the default pale-blue hover
$card.Template = [System.Windows.Markup.XamlReader]::Parse(@'
<ControlTemplate
    xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
    xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
    TargetType="{x:Type Button}">
    <Border
        x:Name="CardBorder"
        Background="{TemplateBinding Background}"
        BorderBrush="{TemplateBinding BorderBrush}"
        BorderThickness="{TemplateBinding BorderThickness}"
        SnapsToDevicePixels="True">
        <ContentPresenter
            Margin="{TemplateBinding Padding}"
            HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}"
            VerticalAlignment="{TemplateBinding VerticalContentAlignment}"
            RecognizesAccessKey="True"
            SnapsToDevicePixels="{TemplateBinding SnapsToDevicePixels}"/>
    </Border>
    <ControlTemplate.Triggers>
        <Trigger Property="IsMouseOver" Value="True">
            <Setter TargetName="CardBorder"
                    Property="Background"
                    Value="#1B2A40"/>
            <Setter TargetName="CardBorder"
                    Property="BorderBrush"
                    Value="#65E4D4"/>
        </Trigger>
        <Trigger Property="IsPressed" Value="True">
            <Setter TargetName="CardBorder"
                    Property="Background"
                    Value="#1C3D43"/>
            <Setter TargetName="CardBorder"
                    Property="BorderBrush"
                    Value="#65E4D4"/>
        </Trigger>
        <Trigger Property="IsEnabled" Value="False">
            <Setter TargetName="CardBorder"
                    Property="Opacity"
                    Value="0.55"/>
        </Trigger>
    </ControlTemplate.Triggers>
</ControlTemplate>
'@)

        $card.Padding = '17'
        $card.Margin = '0,0,10,10'
        $card.HorizontalContentAlignment = 'Stretch'
        $card.VerticalContentAlignment = 'Stretch'
        $card.Cursor = [System.Windows.Input.Cursors]::Hand

Set-DeskOrgButtonStyle -Button $card `
    -NormalBackground $script:C.Panel `
    -NormalBorder $script:C.Border


        $body = New-Stack
        [void]$body.Children.Add(
            (New-Text $item.Icon 10 $item.Accent -Bold)
        )

        $title = New-Text $item.Title 16 $script:C.Text -Display -Wrap
        $title.Margin = '0,9,0,5'
        [void]$body.Children.Add($title)

        [void]$body.Children.Add(
            (New-Text $item.Desc 11 $script:C.Muted -Wrap)
        )

        $open = New-Text 'OPEN SECTION  >' 9 $item.Accent -Bold
        $open.Margin = '0,14,0,0'
        [void]$body.Children.Add($open)

        $card.Content = $body
        $pageName = $item.Page

        $card.Add_Click({
            Navigate-To $pageName
        }.GetNewClosure())

        $rowIndex = [math]::Floor($i / 2)
        $colIndex = $i % 2
        [System.Windows.Controls.Grid]::SetRow($card, [int]$rowIndex)
        [System.Windows.Controls.Grid]::SetColumn($card, [int]$colIndex)
        [void]$cardsGrid.Children.Add($card)
    }

    [void]$root.Children.Add($cardsGrid)

    $summary = Get-StatusSummary
    $statusCard = New-Card 'System overview' 'A quick look at the files DeskOrg uses.' $script:C.Blue

    foreach ($entry in @(
        @{ Name = 'Saved rules'; Value = $summary.Rules },
        @{ Name = 'Automation script'; Value = $summary.Automation },
        @{ Name = 'Activity log'; Value = $summary.Log }
    )) {
        $line = New-Object System.Windows.Controls.DockPanel
        $line.Margin = '0,4,0,4'

        $left = New-Text $entry.Name 12 $script:C.Muted
        [System.Windows.Controls.DockPanel]::SetDock(
            $left, [System.Windows.Controls.Dock]::Left
        )
        [void]$line.Children.Add($left)

        $right = New-Text $entry.Value 12 $script:C.Text -Bold
        $right.HorizontalAlignment = 'Right'
        [void]$line.Children.Add($right)

        [void]$statusCard.Body.Children.Add($line)
    }

    Add-PageCard $root $statusCard
    [void]$script:PageHost.Children.Add($root)
}

function Build-OrganizePage {
    $root = New-PageStack

    $intro = New-Card (T 'org.card') (T 'org.card.desc') $script:C.Teal

    Add-Action $intro `
        (T 'org.preview') `
        (T 'org.preview.d') `
        { Show-PreviewWindow } `
        $script:C.Teal -Primary

    Add-Action $intro `
        (T 'org.now') `
        (T 'org.now.d') `
        { Invoke-Organizer } `
        $script:C.Teal

    Add-Action $intro `
        (T 'org.undo') `
        (T 'org.undo.d') `
        { Invoke-UndoLast } `
        $script:C.Teal

    Add-Action $intro `
        (T 'org.dups') `
        (T 'org.dups.d') `
        { Show-DuplicateFinder } `
        $script:C.Teal

    Add-Action $intro `
        'Open desktop folder' `
        'Open the Windows Desktop folder.' `
        {
            try {
                $desktop = [Environment]::GetFolderPath('Desktop')
                if (-not (Test-Path -LiteralPath $desktop -PathType Container)) {
                    throw "Desktop folder not found: $desktop"
                }
                Start-Outside 'explorer.exe' "`"$desktop`""
                Set-Status 'Opened Desktop folder.'
            }
            catch {
                Show-Message $_.Exception.Message 'DeskOrg' ([System.Windows.MessageBoxImage]::Error)
            }
        } `
        $script:C.Teal

    Add-Action $intro `
        'Open DeskOrg application folder' `
        'Browse the launcher, scripts, logo, and rules.' `
        {
            try {
                Start-Outside 'explorer.exe' "`"$AppFolder`""
                Set-Status 'Opened DeskOrg application folder.'
            }
            catch {
                Show-Message $_.Exception.Message 'DeskOrg' ([System.Windows.MessageBoxImage]::Error)
            }
        } `
        $script:C.Teal

    Add-PageCard $root $intro

    $note = New-Card 'Before you organize' 'DeskOrg uses your saved rules to classify files. Protected extensions are handled by your organizer script.' $script:C.Amber
    [void]$root.Children.Add($note.Border)

    [void]$script:PageHost.Children.Add($root)
}

function Build-AutomationPage {
    $root = New-PageStack

    $card = New-Card 'Smart automation controls' 'Manage the background watcher and scheduled automation.' $script:C.Purple

    Add-Action $card `
        'Install / Enable automation' `
        'Enable automation using the existing management script.' `
        { Invoke-Automation 'Install' } `
        $script:C.Purple -Primary

    Add-Action $card `
        'Pause / resume tidying' `
        'Stop automatic tidying for now without turning automation off. Press again to resume.' `
        { Set-Paused (-not (Test-Paused)) } `
        $script:C.Purple

    Add-Action $card `
        'View automation status' `
        'Inspect the current automation setup.' `
        { Invoke-Automation 'Status' } `
        $script:C.Purple

    Add-Action $card `
        'Disable automation' `
        'Disable automatic watching.' `
        { Invoke-Automation 'Disable' } `
        $script:C.Purple

    Add-Action $card `
        'Uninstall automation' `
        'Remove automation configuration through the management script.' `
        { Invoke-Automation 'Uninstall' } `
        $script:C.Purple

    Add-Action $card `
        'Configuration check' `
        'Run the automation configuration test.' `
        { Invoke-Automation 'Test' } `
        $script:C.Purple

    Add-PageCard $root $card
    [void]$script:PageHost.Children.Add($root)
}

function Build-SettingsPage {
    $root = New-PageStack

    $card = New-Card 'Rules & configuration' 'Change saved rules carefully. Keep a backup before making major edits.' $script:C.Amber

    Add-Action $card `
        'Open rules editor' `
        'Choose folders, file types, dated folders and files to never move.' `
        { Show-RulesEditor } `
        $script:C.Amber -Primary

    Add-Action $card `
        'Edit rules file in Notepad (advanced)' `
        'Open DeskOrgRules.json as plain text.' `
        {
            if (-not (Test-Path -LiteralPath $RulesFile -PathType Leaf)) {
                Show-Message (
                    "Rules file not found:" +
                    [Environment]::NewLine +
                    $RulesFile
                ) 'DeskOrg' ([System.Windows.MessageBoxImage]::Warning)
                return
            }

            Start-Outside 'notepad.exe' "`"$RulesFile`""
            Set-Status 'Opened saved rules.'
        } `
        $script:C.Amber

    Add-Action $card `
        'Open application folder' `
        'View the DeskOrg scripts and configuration files.' `
        {
            Start-Outside 'explorer.exe' "`"$AppFolder`""
        } `
        $script:C.Amber

    Add-Action $card `
        'Refresh configuration status' `
        'Refresh the information shown on the home screen.' `
        {
            $summary = Get-StatusSummary
            Show-Message (
                "Saved rules: " + $summary.Rules +
                [Environment]::NewLine +
                "Automation: " + $summary.Automation +
                [Environment]::NewLine +
                "Activity log: " + $summary.Log
            ) 'DeskOrg Configuration'
            Set-Status 'Configuration status refreshed.'
        } `
        $script:C.Amber

    Add-PageCard $root $card
    Add-LanguageAndLookCards $root
    Add-AboutCard $root

    $keys = New-Card 'Keyboard shortcuts' "F1 help   -   Shift+F1 report a problem   -   Ctrl+P preview   -   Ctrl+O organize now   -   Ctrl+Z undo last   -   Ctrl+D duplicates   -   Ctrl+1 to Ctrl+5 switch pages" $script:C.Muted
    [void]$root.Children.Add($keys.Border)
    [void]$script:PageHost.Children.Add($root)
}

function Build-ActivityPage {
    $root = New-PageStack

    # Readable history first: every tidy-up, with Undo and Details.
    Add-HistoryCard $root

    $card = New-Card 'Diagnostics' 'Open the log, check the supporting files, and see what changed in each version.' $script:C.Blue

    Add-Action $card `
        (T 'hist.whatsnew') `
        "See what is new in DeskOrg $($script:AppVersion) and earlier versions." `
        { Show-WhatsNew } `
        $script:C.Blue

    Add-Action $card `
        (T 'rep.menu') `
        (T 'rep.menu.d') `
        { Show-Report } `
        $script:C.Blue

    Add-Action $card `
        'View DeskOrg log' `
        'Open the log file stored in the Windows temporary folder.' `
        {
            Open-FileSafely $LogFile 'DeskOrg log'
        } `
        $script:C.Blue -Primary

    Add-Action $card `
        'Check organizer file' `
        'Confirm that the organizer launcher is present.' `
        {
            if (Test-Path -LiteralPath $OrganizerFile -PathType Leaf) {
                Show-Message "Organizer launcher found.`n$OrganizerFile" 'DeskOrg'
            } else {
                Show-Message "Organizer launcher is missing.`n$OrganizerFile" 'DeskOrg' ([System.Windows.MessageBoxImage]::Warning)
            }
        } `
        $script:C.Blue

    Add-Action $card `
        'Check automation file' `
        'Confirm that the automation management script is present.' `
        {
            if (Test-Path -LiteralPath $AutomationFile -PathType Leaf) {
                Show-Message "Automation script found.`n$AutomationFile" 'DeskOrg'
            } else {
                Show-Message "Automation script is missing.`n$AutomationFile" 'DeskOrg' ([System.Windows.MessageBoxImage]::Warning)
            }
        } `
        $script:C.Blue

    Add-PageCard $root $card
    [void]$script:PageHost.Children.Add($root)
}

# ---------------- MAIN WINDOW ----------------

$Window = New-Object System.Windows.Window
$script:Window = $Window
$Window.Title = 'DeskOrg | Control Center'
$Window.Width = 1120
$Window.Height = 790
$Window.MinWidth = 820
$Window.MinHeight = 560
$Window.WindowStartupLocation = 'CenterScreen'
if ($env:DESKORG_SHOT -or $env:DESKORG_DIALOGSHOT -or $env:DESKORG_CLICKTEST) { $Window.WindowStartupLocation = 'Manual'; $Window.Left = -32000; $Window.Top = -32000; $Window.ShowActivated = $false }
$Window.Background = $script:C.Background
$Window.Foreground = $script:C.Text
# Body/labels use Cambria; headings opt into Unbounded via New-Text -Display.
$Window.FontFamily = New-Object System.Windows.Media.FontFamily('Cambria')
$Window.UseLayoutRounding = $true

$main = New-Object System.Windows.Controls.Grid

$sidebarCol = New-Object System.Windows.Controls.ColumnDefinition
$sidebarCol.Width = '230'

$contentCol = New-Object System.Windows.Controls.ColumnDefinition
$contentCol.Width = New-Object System.Windows.GridLength(
    1, [System.Windows.GridUnitType]::Star
)

[void]$main.ColumnDefinitions.Add($sidebarCol)
[void]$main.ColumnDefinitions.Add($contentCol)

# ---------------- SIDEBAR ----------------

$sidebar = New-Object System.Windows.Controls.DockPanel
$sidebar.Background = $script:C.Sidebar
$sidebar.LastChildFill = $true
$sidebar.Margin = '0'
[System.Windows.Controls.Grid]::SetColumn($sidebar, 0)
[void]$main.Children.Add($sidebar)

$sideRoot = New-Stack
$sideRoot.Margin = '17,20,17,18'
$sideScroll = New-Object System.Windows.Controls.ScrollViewer
$sideScroll.VerticalScrollBarVisibility = 'Auto'
$sideScroll.HorizontalScrollBarVisibility = 'Disabled'
$sideScroll.Content = $sideRoot
[void]$sidebar.Children.Add($sideScroll)


$brandStack = New-Stack
$brandStack.Orientation = 'Horizontal'
$brandStack.VerticalAlignment = 'Center'
$brandStack.Margin = '5,4,5,27'

# Keep the logo at its existing sidebar position
if (Test-Path -LiteralPath $LogoFile -PathType Leaf) {
    try {
        $img = New-Object System.Windows.Controls.Image
        $bmp = New-Object System.Windows.Media.Imaging.BitmapImage

        $bmp.BeginInit()
        $bmp.UriSource = [System.Uri]::new($LogoFile)
        $bmp.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $bmp.EndInit()
        $bmp.Freeze()

        $img.Source = $bmp
        $img.Width = 48
        $img.Height = 48
        $img.HorizontalAlignment = 'Left'
        $img.VerticalAlignment = 'Center'
        $img.Margin = '0,0,10,0'

        [void]$brandStack.Children.Add($img)
    }
    catch {
        # Logo is optional.
    }
}

# Place DeskOrg beside the logo
$brandText = New-Stack
$brandText.VerticalAlignment = 'Center'

[void]$brandText.Children.Add(
    (New-Text 'DeskOrg' 24 $script:C.Teal -Display)
)

[void]$brandText.Children.Add(
    (New-Text 'DESKTOP WORKSPACE' 8 $script:C.Muted -Bold)
)

# Shrink the name and logo together when the sidebar is narrow (big Windows text sizes).
[void]$brandStack.Children.Add($brandText)
$brandFit = New-Object System.Windows.Controls.Viewbox
$brandFit.StretchDirection = 'DownOnly'
$brandFit.HorizontalAlignment = 'Left'
$brandFit.Child = $brandStack
[void]$sideRoot.Children.Add($brandFit)


$navLabel = New-Text 'WORKSPACE' 9 '#71839D' -Bold
$navLabel.Margin = '7,0,0,9'
[void]$sideRoot.Children.Add($navLabel)

$navItems = @(
    @{ Key = 'Home';       Label = ('01   ' + (T 'nav.Home')) },
    @{ Key = 'Organize';   Label = ('02   ' + (T 'nav.Organize')) },
    @{ Key = 'Automation'; Label = ('03   ' + (T 'nav.Automation')) },
    @{ Key = 'Settings';   Label = ('04   ' + (T 'nav.Settings')) },
    @{ Key = 'Activity';   Label = ('05   ' + (T 'nav.Activity')) }
)

foreach ($item in $navItems) {

    $b = New-Object System.Windows.Controls.Button

    # A wrapping TextBlock so longer (translated) names fit the sidebar.
    $navText = New-Object System.Windows.Controls.TextBlock
    $navText.Text = $item.Label
    $navText.TextWrapping = 'Wrap'
    $b.Content = $navText
    $b.HorizontalContentAlignment = 'Left'
    $b.Padding = '12,12'
    $b.Margin = '0,0,0,6'
    $b.Background = $script:C.Sidebar
    $b.Foreground = $script:C.Muted
    $b.BorderBrush = $script:C.Sidebar
    $b.BorderThickness = '1'
    $b.FontSize = 12
    $b.Cursor = [System.Windows.Input.Cursors]::Hand

    Set-DeskOrgButtonStyle -Button $b `
        -NormalBackground $script:C.Sidebar `
        -NormalBorder $script:C.Sidebar

    $pageKey = $item.Key
    $b.Add_Click({
        Navigate-To $pageKey
    }.GetNewClosure())

    $script:NavButtons[$item.Key] = $b
    [void]$sideRoot.Children.Add($b)
}

$sideSpacer = New-Object System.Windows.Controls.Border
$sideSpacer.Height = 1
$sideSpacer.Background = $script:C.Border
$sideSpacer.Margin = '0,15,0,15'
[void]$sideRoot.Children.Add($sideSpacer)

# ---------------- SIDEBAR CREDITS ----------------

$sideBottom = New-Object System.Windows.Controls.Border
$sideBottom.Background = '#172A39'
$sideBottom.BorderBrush = '#28565A'
$sideBottom.BorderThickness = '1'
$sideBottom.CornerRadius = '10'
$sideBottom.Padding = '12'
$sideBottom.Margin = '0,5,0,0'

$creditPanel = New-Stack

$creditHeading = New-Text 'MADE FOR YOUR FLOW' 9 $script:C.Teal -Bold
$creditHeading.Margin = '0,0,0,7'
[void]$creditPanel.Children.Add($creditHeading)

$creditBrand = New-Text 'Designed & Developed by:' 10 $script:C.Muted
[void]$creditPanel.Children.Add($creditBrand)

$creditName = New-Text 'Nivesh Sahayak' 14 $script:C.Text -Bold
$creditName.Margin = '0,2,0,5'
[void]$creditPanel.Children.Add($creditName)

# Clickable website link with a native globe icon
$siteLink = New-Object System.Windows.Documents.Hyperlink

$globeIcon = New-Object System.Windows.Controls.TextBlock
$globeIcon.Text = '[WEB]'
$globeIcon.FontSize = 9
$globeIcon.FontWeight = 'Bold'
$globeIcon.Margin = '0,0,6,0'
$globeIcon.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString($script:C.Teal)

$siteText = New-Object System.Windows.Controls.TextBlock
$siteText.FontSize = 10
$siteText.Margin = '0,0,0,5'

[void]$siteLink.Inlines.Add(
    (New-Object System.Windows.Documents.Run('Visit niveshsahayak.in'))
)

$siteLink.NavigateUri = [Uri]'https://www.niveshsahayak.in/'
$siteLink.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString($script:C.Teal)
$siteLink.TextDecorations = $null
$siteLink.ToolTip = 'Open the Nivesh Sahayak website'

$siteLink.Add_RequestNavigate({
    param($sender, $e)
    Start-Outside $e.Uri.AbsoluteUri
    $e.Handled = $true
})

[void]$siteText.Inlines.Add($siteLink)
[void]$creditPanel.Children.Add($siteText)

$phoneText = New-Text 'Contact: 8054009300' 10 $script:C.Muted
[void]$creditPanel.Children.Add($phoneText)

$repLine = New-Object System.Windows.Controls.StackPanel
$repLine.Orientation = 'Horizontal'
$repLine.Margin = '0,8,0,0'
$repImg = New-WaImage 14
if ($repImg) { $repImg.Margin = '0,0,6,0'; [void]$repLine.Children.Add($repImg) }
$repText = New-Object System.Windows.Controls.TextBlock
$repText.FontSize = 10
$repText.VerticalAlignment = 'Center'
$repLink = New-Object System.Windows.Documents.Hyperlink
[void]$repLink.Inlines.Add((New-Object System.Windows.Documents.Run((T 'rep.menu'))))
$repLink.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString($script:C.Teal)
$repLink.TextDecorations = $null
$repLink.Add_Click({ Show-Report })
[void]$repText.Inlines.Add($repLink)
[void]$repLine.Children.Add($repText)
[void]$creditPanel.Children.Add($repLine)

$sideBottom.Child = $creditPanel
[void]$sideRoot.Children.Add($sideBottom)

# ---------------- MAIN CONTENT ----------------

$content = New-Object System.Windows.Controls.DockPanel
$content.LastChildFill = $true
$content.Margin = '26,23,18,17'
[System.Windows.Controls.Grid]::SetColumn($content, 1)
[void]$main.Children.Add($content)

# Footer
$footer = New-Object System.Windows.Controls.DockPanel
$footer.Margin = '0,12,0,0'
[System.Windows.Controls.DockPanel]::SetDock(
    $footer, [System.Windows.Controls.Dock]::Bottom
)
[void]$content.Children.Add($footer)

$script:StatusLine = New-Text 'DeskOrg is ready.' 10 $script:C.Muted -Wrap
$script:StatusLine.VerticalAlignment = 'Center'
[void]$footer.Children.Add($script:StatusLine)

$exit = New-Object System.Windows.Controls.Button
$exit.Content = 'Exit'
$exit.Padding = '16,8'
$exit.Margin = '12,0,0,0'
$exit.Background = '#482433'
$exit.Foreground = '#FFDCE5'
$exit.BorderBrush = '#774054'
$exit.BorderThickness = '1'
$exit.Cursor = [System.Windows.Input.Cursors]::Hand

# Custom hover template for the Exit button
$exit.Template = [System.Windows.Markup.XamlReader]::Parse(@'
<ControlTemplate
    xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
    xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
    TargetType="{x:Type Button}">
    <Border x:Name="ExitBorder"
            Background="{TemplateBinding Background}"
            BorderBrush="{TemplateBinding BorderBrush}"
            BorderThickness="{TemplateBinding BorderThickness}"
            SnapsToDevicePixels="True">
        <ContentPresenter
            Margin="{TemplateBinding Padding}"
            HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}"
            VerticalAlignment="{TemplateBinding VerticalContentAlignment}"
            RecognizesAccessKey="True"/>
    </Border>
    <ControlTemplate.Triggers>
        <Trigger Property="IsMouseOver" Value="True">
            <Setter TargetName="ExitBorder"
                    Property="Background" Value="#653044"/>
            <Setter TargetName="ExitBorder"
                    Property="BorderBrush" Value="#FF899F"/>
        </Trigger>
        <Trigger Property="IsPressed" Value="True">
            <Setter TargetName="ExitBorder"
                    Property="Background" Value="#7A3049"/>
            <Setter TargetName="ExitBorder"
                    Property="BorderBrush" Value="#FF899F"/>
        </Trigger>
        <Trigger Property="IsEnabled" Value="False">
            <Setter TargetName="ExitBorder"
                    Property="Opacity" Value="0.55"/>
        </Trigger>
    </ControlTemplate.Triggers>
</ControlTemplate>
'@)

$exit.HorizontalAlignment = 'Right'
$exit.Add_Click({ $script:RealExit = $true; $Window.Close() })

[System.Windows.Controls.DockPanel]::SetDock(
    $exit, [System.Windows.Controls.Dock]::Right
)
[void]$footer.Children.Add($exit)

$footerRule = New-Object System.Windows.Controls.Border
$footerRule.Height = 1
$footerRule.Background = $script:C.Border
$footerRule.Margin = '0,0,0,12'
[System.Windows.Controls.DockPanel]::SetDock(
    $footerRule, [System.Windows.Controls.Dock]::Bottom
)
[void]$content.Children.Add($footerRule)

# ---------------- HEADER ----------------

$header = New-Object System.Windows.Controls.DockPanel
$header.LastChildFill = $true
$header.Margin = '0,0,0,18'

[System.Windows.Controls.DockPanel]::SetDock(
    $header, [System.Windows.Controls.Dock]::Top
)
[void]$content.Children.Add($header)

# RIGHT SIDE: USER, DATE AND LIVE CLOCK
$userCard = New-Object System.Windows.Controls.Border
$userCard.Background = '#172A39'
$userCard.BorderBrush = '#28565A'
$userCard.BorderThickness = '1'
$userCard.CornerRadius = '10'
$userCard.Padding = '13,9'
$userCard.Margin = '15,0,22,0'
$userCard.VerticalAlignment = 'Top'
$userCard.MinWidth = 205

[System.Windows.Controls.DockPanel]::SetDock(
    $userCard, [System.Windows.Controls.Dock]::Right
)

$userPanel = New-Stack

$userGreeting = New-Text (
    [System.Security.Principal.WindowsIdentity]::GetCurrent().Name.Split('\')[-1]
) 12 $script:C.Teal -Bold

$userDate = New-Text '' 10 $script:C.Muted
$userDate.Margin = '0,4,0,0'

$userClock = New-Text '' 15 $script:C.Text -Bold
$userClock.Margin = '0,3,0,0'

[void]$userPanel.Children.Add($userGreeting)
[void]$userPanel.Children.Add($userDate)
[void]$userPanel.Children.Add($userClock)

$userCard.Child = $userPanel
[void]$header.Children.Add($userCard)

# LEFT SIDE: KEEP THE EXISTING WELCOME TITLE AND SUBTITLE
$headerLeft = New-Stack
$headerLeft.VerticalAlignment = 'Top'

$script:PageTitle = New-Text 'Welcome back.' 28 $script:C.Text -Display
[void]$headerLeft.Children.Add($script:PageTitle)

$script:PageSubtitle = New-Text 'Your desktop. Your flow. Everything in its place.' 12 $script:C.Muted -Wrap
$script:PageSubtitle.Margin = '0,5,0,0'
[void]$headerLeft.Children.Add($script:PageSubtitle)

[void]$header.Children.Add($headerLeft)

# UPDATE THE DATE AND TIME EVERY SECOND
$script:HeaderClockTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:HeaderClockTimer.Interval = [TimeSpan]::FromSeconds(1)

$script:UpdateHeaderClock = {
    $now = Get-Date
    $userDate.Text = $now.ToString('dddd, dd MMM yyyy')
    $userClock.Text = $now.ToString('hh:mm:ss tt')
}

& $script:UpdateHeaderClock

$script:HeaderClockTimer.Add_Tick({
    & $script:UpdateHeaderClock
})

$script:HeaderClockTimer.Start()

$Window.Add_Closed({
    if ($script:HeaderClockTimer) {
        $script:HeaderClockTimer.Stop()
    }
})
# ---------------- PAGE HOST ----------------

# Create the container used by all DeskOrg pages.
$pageScroll = New-Object System.Windows.Controls.ScrollViewer
$pageScroll.VerticalScrollBarVisibility = 'Auto'
$pageScroll.HorizontalScrollBarVisibility = 'Disabled'
$pageScroll.Margin = '0'

# Navigate-To and all Build-*Page functions use this StackPanel.
$script:PageHost = New-Stack
$script:PageHost.Margin = '0'

# Allow the pages to scroll when the window is not tall enough.
$pageScroll.Content = $script:PageHost
$script:PageScroll = $pageScroll

# Add the page area after the header and footer.
# DockPanel fills the remaining space with its last child.
# A thin progress bar under the header, shown while DeskOrg is tidying.
$script:ProgressBar = New-Object System.Windows.Controls.ProgressBar
$script:ProgressBar.Height = 5
$script:ProgressBar.Minimum = 0
$script:ProgressBar.Maximum = 100
$script:ProgressBar.Foreground = $script:C.Teal
$script:ProgressBar.Background = $script:C.Panel2
$script:ProgressBar.BorderThickness = '0'
$script:ProgressBar.Margin = '0,0,12,8'
$script:ProgressBar.Visibility = 'Collapsed'
[System.Windows.Controls.DockPanel]::SetDock($script:ProgressBar, 'Top')
[void]$content.Children.Add($script:ProgressBar)

[void]$content.Children.Add($pageScroll)

# ---------------- START ----------------

# Click handlers made with .GetNewClosure() find functions through the global scope.
# Give every DeskOrg function a global name too, so a handler can always reach it,
# however this script was started. (The function keeps its own script scope.)
foreach ($fn in @(Get-ChildItem function: | Where-Object { $_.ScriptBlock.File -and ([string]$_.ScriptBlock.File).StartsWith($AppFolder, [StringComparison]::OrdinalIgnoreCase) })) {
    Set-Item -Path ("function:global:" + $fn.Name) -Value $fn.ScriptBlock
}

# Attach the complete interface to the window.
$Window.Content = $main

# Sponsor cards kept on this PC (shown at once, also offline); a fresh list is fetched in the background.
$script:CardList = @(Get-PromoCards | Sort-Object { Get-Random })
Start-PromoRefresh

# Build the home page.
Navigate-To 'Home'

# Tray icon, close-to-tray, and a quiet once-a-day check for a newer version (a minute after start).
Initialize-WindowBehaviour
Start-QuietUpdateTimer

# Display DeskOrg Control Center.
# Not ShowDialog(): hiding a ShowDialog window ends it, so closing to the tray used to quit DeskOrg.
# The window is shown normally and DeskOrg runs until the window really closes (Exit).
$Window.Add_Closed({ [System.Windows.Threading.Dispatcher]::CurrentDispatcher.InvokeShutdown() })
$Window.Show()
[System.Windows.Threading.Dispatcher]::Run()


# SIG # Begin signature block
# MIIeUQYJKoZIhvcNAQcCoIIeQjCCHj4CAQExDzANBglghkgBZQMEAgEFADB5Bgor
# BgEEAYI3AgEEoGswaTA0BgorBgEEAYI3AgEeMCYCAwEAAAQQH8w7YFlLCE63JNLG
# KX7zUQIBAAIBAAIBAAIBAAIBADAxMA0GCWCGSAFlAwQCAQUABCBy4itlrdd3GqOI
# hgMPtjr95bUm/4KSFF391eQUOVmHb6CCF9QwggSWMIIC/qADAgECAhBnkhO6lC+U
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
# BAGCNwIBCzEOMAwGCisGAQQBgjcCARUwLwYJKoZIhvcNAQkEMSIEIIDuDZkvgMtK
# 2N0vLaE48UwXJ8zmB0GsPi5xSZznNqcNMA0GCSqGSIb3DQEBAQUABIIBgFEhcKqC
# VbhCu9H8S/rESJuHqPHu1FC/xnIzn1HAYTJ6AZx1yXHvkf8yOZFmnM8WZk7OLHCD
# 0Cs/ARrbUTUYdFiVwJavFZFOWPA31RwP72MFIY7UPtsoNDyxrtHnwMFOYMzxpDDj
# 9YZOZaY3ShBnBaaPLzTfYCTdCVjCpfuKIEb4Bqa1aW2X/AMMPHZ1sVK4M/M1qnrh
# 3+NgH7IzC/xlN6f8SaELicT0m/kZm/PI5Kf1ycKysu8KAEBgVooR6YTidCEhMfTz
# f9beXresDE4FdOryHkpci4KzQNTdB4Fc0AVt+2CIuuqfNlw1d4gjEYCvVIpcqt0V
# UlSe9BYDNeR3xiFl2PPUDP0aGg7CH8CJ4wkHvRpaMCcJr3bcqo5rAHQIqkIjyMnW
# AE+EHVBvS1o+lUZuVQOVje2NtCF0Mkp5Gp07FkFnsVFc49FHx0zHFy65XL9uMt9n
# ygQrhv/Dtx+xg4Kgm2ZzM5fisgjV0zFK81P1uQtDdPSrS+iXD3WQzjzSM6GCAyYw
# ggMiBgkqhkiG9w0BCQYxggMTMIIDDwIBATB9MGkxCzAJBgNVBAYTAlVTMRcwFQYD
# VQQKEw5EaWdpQ2VydCwgSW5jLjFBMD8GA1UEAxM4RGlnaUNlcnQgVHJ1c3RlZCBH
# NCBUaW1lU3RhbXBpbmcgUlNBNDA5NiBTSEEyNTYgMjAyNSBDQTECEAhP3DNPfkVO
# 28MPj/mSGDUwDQYJYIZIAWUDBAIBBQCgaTAYBgkqhkiG9w0BCQMxCwYJKoZIhvcN
# AQcBMBwGCSqGSIb3DQEJBTEPFw0yNjEyMjMxMjI1MThaMC8GCSqGSIb3DQEJBDEi
# BCCMZ1RxyKTJQ5KBYAmra6MCqaN1VaXKz/S4LN23YG4M1zANBgkqhkiG9w0BAQEF
# AASCAgCYVlHEif8e4NqO2vZfDTtX8P9Y2KBUqsReuAiYeQ730aA9Ovx6hqgYFM2Q
# CbBjTQahSlVy+lJcssC8VdCh1+s9Apwjt6Y8Ekd6BdTNxHT2qDq8yju82CrTJReE
# Rmn7y/aYScxRIgHa8FRLrkCoqA3gHjUgmqIXH8PSUv9NbEaZF353aq0pIMNhWX8g
# XnJNYNFb0qgtemgV3bxpPhVHS5v49M45jtqlHAswMyKGFzGLl+JHsznGSyteokMv
# z9hk31EDHDCdl+eamu6D3pYhwZ36ACuxqBFHSaWBo9u5aK7/v31In3ld6NIl6W6u
# X/HC7cfo44IU7SS72anBNPkgGY75QpWfUuOoUy6RDX3eSgYrIfU5wafe3DCZc4j7
# +V4rWObnH2/uZKBZ0E2EAbhzcfFd1vTFra7ozS2hjBU0yNfVV7AZ/XcbXkl6qmZH
# mbYs0cx7ZqHs78r33xaPIQx8ZpslDV+wIUj9iHtAcOrJDyxfPJrOtp4EGESxT0yZ
# GXnnrblE1crUg9i0pDSvheIi2r/fqiu5NZlQQFEig85ph3vs6J2TIb3AYA8Br06T
# mT1ya6kNpwDep2O7StlEUZEr7inAI0pkFnQDnYR3abzFLve6vdRiRXPTvZpJW1Lz
# Lod6fghcEudtNkBq2t3Q3XI4BndArFYpPweQAynOdUnBkNvCQw==
# SIG # End signature block
