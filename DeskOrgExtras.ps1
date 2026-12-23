
# ==========================================================
# DeskOrg Control Center - extra features
# Preview, undo, history, rules editor, duplicates, tray icon,
# first-run welcome, languages, appearance, update check.
# Loaded (dot-sourced) by DeskOrgControlCenter.ps1.
# Credits: Nivesh Sahayak | https://www.niveshsahayak.in
# ==========================================================

$script:AppVersion = '1.3.1'
# Version file (owner rule 10): { "version", "date", "notes": [..] or "text", "download" (or "url") }.
$script:UpdateUrl = $(if ($env:DESKORG_UPDATEURL) { $env:DESKORG_UPDATEURL } else { 'https://deskorg.niveshsahayak.in/version.json' })
# Test switches (only for testing on scratch folders; normal use sets none of them):
#   DESKORG_TEST_INSTANCE = own name for the one-copy lock (so a test never talks to a real running DeskOrg)
#   DESKORG_UPDATEURL     = a version file (path or address) instead of the real one;  DESKORG_UPDATEMS = first check after N ms
#   DESKORG_PROMOS        = a sponsor list (path or address);  DESKORG_INDIA = 1 shows India-only cards;  DESKORG_CARDMS = rotate time
#   DESKORG_DRYRUN        = a text file: links that would open (WhatsApp, e-mail, cards, download) are written there instead
#   DESKORG_SHOT          = picture of the main window (png), then DeskOrg closes;  DESKORG_PAGE = page to show first
#   DESKORG_CLICKTEST     = test script run inside the window (presses every real button); DESKORG_TEST_ROOT = only folders inside it may be tidied
#   DESKORG_PICK          = test folder used instead of Windows file/folder pickers ('cancel' = Cancel)
#   DESKORG_OPEN          = report | update | news | about: opens that window;  DESKORG_DIALOGSHOT = picture of it (png)
#   DESKORG_PRESS         = button to press in that window (wa, mail, copy / download, later, skip)
#   DESKORG_TESTSCALE     = 1.25 / 1.5 (picture at that Windows scaling);  DESKORG_TESTSCREEN = 1366x768 (screen size in pixels)
$script:OrganizerScript = Join-Path $AppFolder 'DeskOrgOrganizer.ps1'
$script:PauseFile = Join-Path $DataFolder 'paused.flag'
$script:PreviewFile = Join-Path $DataFolder 'preview.json'
$script:LastRunFile = Join-Path $DataFolder 'lastrun.json'
$script:ProgressFile = Join-Path $DataFolder 'progress.json'
$script:DupFile = Join-Path $DataFolder 'duplicates.json'
$script:SettingsFile = Join-Path $DataFolder 'settings.json'
$script:RunsFolder = Join-Path $DataFolder 'Runs'
$script:RealExit = $false
$script:JobProc = $null
$script:JobTimer = $null
$script:JobDone = $null
$script:ProgressBar = $null

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Data
Add-Type -AssemblyName Microsoft.VisualBasic

# One taskbar button with the DeskOrg icon (not PowerShell's or conhost's): the process and each
# window carry DeskOrg's own app ID, the same ID as the Start menu and desktop shortcuts.
$script:AppUserModelId = 'NiveshSahayak.DeskOrg'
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
    [void][DeskOrgNative.AppId]::SetCurrentProcessExplicitAppUserModelID($script:AppUserModelId)
} catch { }

# Every DeskOrg window (message boxes, Preview, Details, Rules, Report a problem, New version,
# What's new, welcome screen) gets the DeskOrg icon and DeskOrg's app ID when it opens.
$global:DeskOrgIconFile = Join-Path $AppFolder 'DeskOrg.ico'
$global:DeskOrgAppId = $script:AppUserModelId
try {
    [System.Windows.EventManager]::RegisterClassHandler([System.Windows.Window], [System.Windows.FrameworkElement]::LoadedEvent, [System.Windows.RoutedEventHandler]{
        param($sender, $e)
        try {
            if ($null -eq $sender.Icon -and (Test-Path -LiteralPath $global:DeskOrgIconFile)) {
                $sender.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create((New-Object Uri($global:DeskOrgIconFile)))
            }
            $h = (New-Object System.Windows.Interop.WindowInteropHelper($sender)).Handle
            if ($h -ne [IntPtr]::Zero) { [DeskOrgNative.AppId]::SetForWindow($h, $global:DeskOrgAppId, ($global:DeskOrgIconFile + ',0'), $null, $null) }
        } catch { }
    })
} catch { }

function Read-JsonSafe {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    # -ErrorAction Stop: a file being written by the organizer at this moment is just skipped.
    try { return (Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop) } catch { return $null }
}

# ---------------- SETTINGS ----------------

function Get-Settings {
    $d = @{ Language = 'en'; TextScale = 100; HighContrast = $false; FirstRunDone = $false; LastSeenVersion = ''; HideSponsor = $false }
    $j = Read-JsonSafe $script:SettingsFile
    if ($j) { foreach ($k in @($d.Keys)) { if ($null -ne $j.$k) { $d[$k] = $j.$k } } }
    return $d
}

function Update-Setting {
    param([string]$Key, $Value)
    $script:Settings[$Key] = $Value
    try { ($script:Settings | ConvertTo-Json) | Set-Content -LiteralPath $script:SettingsFile -Encoding UTF8 } catch { }
}

$script:Settings = Get-Settings
$script:Lang = [string]$script:Settings.Language

# ---------------- WORDS (English, Hindi, Punjabi) ----------------

$script:Str = @{
    'yes' = @('Yes', 'हाँ', 'ਹਾਂ')
    'no' = @('No', 'नहीं', 'ਨਹੀਂ')
    'ok' = @('OK', 'ठीक है', 'ਠੀਕ ਹੈ')
    'cancel' = @('Cancel', 'रद्द करें', 'ਰੱਦ ਕਰੋ')
    'close' = @('Close', 'बंद करें', 'ਬੰਦ ਕਰੋ')
    'nav.Home' = @('Home', 'होम', 'ਹੋਮ')
    'nav.Organize' = @('Tidy up now', 'अभी व्यवस्थित करें', 'ਹੁਣ ਸੰਭਾਲੋ')
    'nav.Automation' = @('Keep it tidy automatically', 'अपने-आप व्यवस्थित रखें', 'ਆਪਣੇ-ਆਪ ਸੰਭਾਲ ਰੱਖੋ')
    'nav.Settings' = @('Where files go', 'फ़ाइलें कहाँ जाएँ', 'ਫ਼ਾਈਲਾਂ ਕਿੱਥੇ ਜਾਣ')
    'nav.Activity' = @('History', 'इतिहास', 'ਇਤਿਹਾਸ')
    'home.org.d' = @('Preview, tidy and undo.', 'पहले देखें, व्यवस्थित करें, वापस करें।', 'ਪਹਿਲਾਂ ਵੇਖੋ, ਸੰਭਾਲੋ, ਵਾਪਸ ਕਰੋ।')
    'home.auto.d' = @('Watch your folders and tidy them for you.', 'आपके फ़ोल्डर देखें और अपने-आप व्यवस्थित करें।', 'ਤੁਹਾਡੇ ਫ਼ੋਲਡਰ ਵੇਖੋ ਅਤੇ ਆਪਣੇ-ਆਪ ਸੰਭਾਲੋ।')
    'home.set.d' = @('Folders, file types, language and text size.', 'फ़ोल्डर, फ़ाइल प्रकार, भाषा और लिखावट का आकार।', 'ਫ਼ੋਲਡਰ, ਫ਼ਾਈਲ ਕਿਸਮਾਂ, ਭਾਸ਼ਾ ਅਤੇ ਲਿਖਤ ਦਾ ਆਕਾਰ।')
    'home.hist.d' = @('See what was tidied and put anything back.', 'देखें क्या व्यवस्थित हुआ और कुछ भी वापस रखें।', 'ਵੇਖੋ ਕੀ ਸੰਭਾਲਿਆ ਗਿਆ ਅਤੇ ਕੁਝ ਵੀ ਵਾਪਸ ਰੱਖੋ।')
    'title.Home' = @('Welcome back.', 'वापसी पर स्वागत है।', 'ਜੀ ਆਇਆਂ ਨੂੰ।')
    'sub.Home' = @('Your desktop. Your flow. Everything in its place.', 'आपका डेस्कटॉप। आपका तरीका। हर चीज़ अपनी जगह।', 'ਤੁਹਾਡਾ ਡੈਸਕਟਾਪ। ਤੁਹਾਡਾ ਤਰੀਕਾ। ਹਰ ਚੀਜ਼ ਆਪਣੀ ਥਾਂ।')
    'title.Organize' = @('Tidy up now', 'अभी व्यवस्थित करें', 'ਹੁਣ ਸੰਭਾਲੋ')
    'sub.Organize' = @('Preview, tidy and undo, all in one place.', 'पहले देखें, व्यवस्थित करें और वापस भी करें।', 'ਪਹਿਲਾਂ ਵੇਖੋ, ਸੰਭਾਲੋ ਅਤੇ ਵਾਪਸ ਵੀ ਕਰੋ।')
    'title.Automation' = @('Keep it tidy automatically', 'अपने-आप व्यवस्थित रखें', 'ਆਪਣੇ-ਆਪ ਸੰਭਾਲ ਰੱਖੋ')
    'sub.Automation' = @('Choose how DeskOrg watches and maintains your folders.', 'चुनें कि DeskOrg आपके फ़ोल्डर कैसे देखे और सँभाले।', 'ਚੁਣੋ ਕਿ DeskOrg ਤੁਹਾਡੇ ਫ਼ੋਲਡਰ ਕਿਵੇਂ ਵੇਖੇ ਅਤੇ ਸੰਭਾਲੇ।')
    'title.Settings' = @('Where files go', 'फ़ाइलें कहाँ जाएँ', 'ਫ਼ਾਈਲਾਂ ਕਿੱਥੇ ਜਾਣ')
    'sub.Settings' = @('Your rules, language and appearance.', 'आपके नियम, भाषा और रूप-रंग।', 'ਤੁਹਾਡੇ ਨਿਯਮ, ਭਾਸ਼ਾ ਅਤੇ ਦਿੱਖ।')
    'title.Activity' = @('History', 'इतिहास', 'ਇਤਿਹਾਸ')
    'sub.Activity' = @('See what was tidied, and put anything back.', 'देखें क्या व्यवस्थित हुआ, और कुछ भी वापस रखें।', 'ਵੇਖੋ ਕੀ ਸੰਭਾਲਿਆ ਗਿਆ, ਅਤੇ ਕੁਝ ਵੀ ਵਾਪਸ ਰੱਖੋ।')
    'org.card' = @('Tidy your folders', 'अपने फ़ोल्डर व्यवस्थित करें', 'ਆਪਣੇ ਫ਼ੋਲਡਰ ਸੰਭਾਲੋ')
    'org.card.desc' = @('Look first, then tidy. Everything can be undone.', 'पहले देखें, फिर व्यवस्थित करें। सब कुछ वापस हो सकता है।', 'ਪਹਿਲਾਂ ਵੇਖੋ, ਫਿਰ ਸੰਭਾਲੋ। ਸਭ ਕੁਝ ਵਾਪਸ ਹੋ ਸਕਦਾ ਹੈ।')
    'org.preview' = @('Preview first', 'पहले पूर्वावलोकन', 'ਪਹਿਲਾਂ ਝਲਕ ਵੇਖੋ')
    'org.preview.d' = @('See which files would move and where. Nothing is moved.', 'देखें कौन-सी फ़ाइलें कहाँ जाएँगी। कुछ भी नहीं हिलता।', 'ਵੇਖੋ ਕਿਹੜੀਆਂ ਫ਼ਾਈਲਾਂ ਕਿੱਥੇ ਜਾਣਗੀਆਂ। ਕੁਝ ਵੀ ਨਹੀਂ ਹਿੱਲਦਾ।')
    'org.now' = @('Organize now', 'अभी व्यवस्थित करें', 'ਹੁਣੇ ਸੰਭਾਲੋ')
    'org.now.d' = @('Tidy your folders using your rules. You can undo it.', 'आपके नियमों से फ़ोल्डर व्यवस्थित करें। इसे वापस किया जा सकता है।', 'ਤੁਹਾਡੇ ਨਿਯਮਾਂ ਨਾਲ ਫ਼ੋਲਡਰ ਸੰਭਾਲੋ। ਇਹ ਵਾਪਸ ਹੋ ਸਕਦਾ ਹੈ।')
    'org.undo' = @('Undo last organize', 'पिछला व्यवस्थित करना वापस करें', 'ਪਿਛਲਾ ਸੰਭਾਲਣਾ ਵਾਪਸ ਕਰੋ')
    'org.undo.d' = @('Put the files from the last organize back where they were.', 'पिछली बार की फ़ाइलें वहीं वापस रखें जहाँ से आई थीं।', 'ਪਿਛਲੀ ਵਾਰ ਦੀਆਂ ਫ਼ਾਈਲਾਂ ਉਥੇ ਹੀ ਵਾਪਸ ਰੱਖੋ ਜਿੱਥੋਂ ਆਈਆਂ ਸਨ।')
    'org.dups' = @('Find duplicate files', 'एक जैसी फ़ाइलें खोजें', 'ਇੱਕ ਵਰਗੀਆਂ ਫ਼ਾਈਲਾਂ ਲੱਭੋ')
    'org.dups.d' = @('Find identical copies and move the extras to the Recycle Bin. Nothing is deleted without your choice.', 'एक जैसी प्रतियाँ खोजें और अतिरिक्त को रीसायकल बिन में भेजें। आपकी पसंद के बिना कुछ नहीं हटता।', 'ਇੱਕੋ ਜਿਹੀਆਂ ਕਾਪੀਆਂ ਲੱਭੋ ਅਤੇ ਵਾਧੂ ਰੀਸਾਈਕਲ ਬਿਨ ਵਿੱਚ ਭੇਜੋ। ਤੁਹਾਡੀ ਚੋਣ ਬਿਨਾਂ ਕੁਝ ਨਹੀਂ ਹਟਦਾ।')
    'tray.open' = @('Open DeskOrg', 'DeskOrg खोलें', 'DeskOrg ਖੋਲ੍ਹੋ')
    'tray.now' = @('Organize now', 'अभी व्यवस्थित करें', 'ਹੁਣੇ ਸੰਭਾਲੋ')
    'tray.undo' = @('Undo last organize', 'पिछला वापस करें', 'ਪਿਛਲਾ ਵਾਪਸ ਕਰੋ')
    'tray.pause' = @('Pause automatic tidying', 'अपने-आप व्यवस्थित करना रोकें', 'ਆਪਣੇ-ਆਪ ਸੰਭਾਲਣਾ ਰੋਕੋ')
    'tray.resume' = @('Resume automatic tidying', 'अपने-आप व्यवस्थित करना फिर शुरू करें', 'ਆਪਣੇ-ਆਪ ਸੰਭਾਲਣਾ ਫਿਰ ਚਾਲੂ ਕਰੋ')
    'tray.exit' = @('Exit DeskOrg', 'DeskOrg बंद करें', 'DeskOrg ਬੰਦ ਕਰੋ')
    'run.none' = @('Nothing needed moving. {0} file(s) were left where they are.', 'कुछ भी हिलाने की ज़रूरत नहीं थी। {0} फ़ाइलें वहीं रहीं।', 'ਕੁਝ ਵੀ ਹਿਲਾਉਣ ਦੀ ਲੋੜ ਨਹੀਂ ਸੀ। {0} ਫ਼ਾਈਲਾਂ ਉਥੇ ਹੀ ਰਹੀਆਂ।')
    'run.done' = @('{0} file(s) tidied. {1} left where they are.', '{0} फ़ाइलें व्यवस्थित हुईं। {1} वहीं रहीं।', '{0} ਫ਼ਾਈਲਾਂ ਸੰਭਾਲੀਆਂ ਗਈਆਂ। {1} ਉਥੇ ਹੀ ਰਹੀਆਂ।')
    'run.undohint' = @('Changed your mind? Use Undo last organize.', 'मन बदल गया? "पिछला व्यवस्थित करना वापस करें" दबाएँ।', 'ਮਨ ਬਦਲ ਗਿਆ? "ਪਿਛਲਾ ਸੰਭਾਲਣਾ ਵਾਪਸ ਕਰੋ" ਦਬਾਓ।')
    'run.undone' = @('{0} file(s) put back.', '{0} फ़ाइलें वापस रखी गईं।', '{0} ਫ਼ਾਈਲਾਂ ਵਾਪਸ ਰੱਖੀਆਂ ਗਈਆਂ।')
    'run.nothing' = @('There is nothing to undo.', 'वापस करने के लिए कुछ नहीं है।', 'ਵਾਪਸ ਕਰਨ ਲਈ ਕੁਝ ਨਹੀਂ ਹੈ।')
    'undo.ask' = @("Put back the files moved by the last organize?`n`nThey go back to the folder they came from.", "पिछली बार हटाई गई फ़ाइलें वापस रखें?`n`nवे उसी फ़ोल्डर में लौटेंगी जहाँ से आई थीं।", "ਪਿਛਲੀ ਵਾਰ ਹਟਾਈਆਂ ਫ਼ਾਈਲਾਂ ਵਾਪਸ ਰੱਖੀਆਂ ਜਾਣ?`n`nਉਹ ਉਸੇ ਫ਼ੋਲਡਰ ਵਿੱਚ ਮੁੜਨਗੀਆਂ ਜਿੱਥੋਂ ਆਈਆਂ ਸਨ।")
    'prog.Checking' = @('Checking', 'जाँच', 'ਜਾਂਚ')
    'prog.Moving' = @('Organizing', 'व्यवस्थित हो रहा है', 'ਸੰਭਾਲਿਆ ਜਾ ਰਿਹਾ ਹੈ')
    'prog.Comparing' = @('Comparing', 'तुलना', 'ਤੁਲਨਾ')
    'hist.title' = @('Recent tidy-ups', 'हाल की व्यवस्थाएँ', 'ਹਾਲੀਆ ਸੰਭਾਲਾਂ')
    'hist.desc' = @('Every time DeskOrg tidies, it is listed here. Open one to see each file and why it moved.', 'हर बार DeskOrg के व्यवस्थित करने पर यहाँ सूची बनती है। खोलकर देखें हर फ़ाइल क्यों हिली।', 'ਹਰ ਵਾਰ DeskOrg ਸੰਭਾਲਦਾ ਹੈ ਤਾਂ ਇੱਥੇ ਸੂਚੀ ਬਣਦੀ ਹੈ। ਖੋਲ੍ਹ ਕੇ ਵੇਖੋ ਹਰ ਫ਼ਾਈਲ ਕਿਉਂ ਹਿੱਲੀ।')
    'hist.empty' = @("Nothing has been tidied yet.`nPress Preview first to see what DeskOrg would do. Your files never move until you say so.", "अभी तक कुछ व्यवस्थित नहीं हुआ।`nDeskOrg क्या करेगा यह देखने के लिए पहले पूर्वावलोकन दबाएँ। आपके कहे बिना फ़ाइलें नहीं हिलतीं।", "ਹੁਣ ਤੱਕ ਕੁਝ ਨਹੀਂ ਸੰਭਾਲਿਆ ਗਿਆ।`nDeskOrg ਕੀ ਕਰੇਗਾ ਇਹ ਵੇਖਣ ਲਈ ਪਹਿਲਾਂ ਝਲਕ ਦਬਾਓ। ਤੁਹਾਡੇ ਕਹੇ ਬਿਨਾਂ ਫ਼ਾਈਲਾਂ ਨਹੀਂ ਹਿੱਲਦੀਆਂ।")
    'hist.details' = @('Details', 'ब्योरा', 'ਵੇਰਵਾ')
    'hist.undo' = @('Undo', 'वापस', 'ਵਾਪਸ')
    'hist.putback' = @('Put back', 'वापस रखें', 'ਵਾਪਸ ਰੱਖੋ')
    'hist.undone' = @('undone', 'वापस किया गया', 'ਵਾਪਸ ਕੀਤਾ')
    'hist.auto' = @('automatic', 'अपने-आप', 'ਆਪਣੇ-ਆਪ')
    'hist.files' = @('{0} file(s) tidied', '{0} फ़ाइलें व्यवस्थित', '{0} ਫ਼ਾਈਲਾਂ ਸੰਭਾਲੀਆਂ')
    'hist.whatsnew' = @("What's new", 'नया क्या है', 'ਨਵਾਂ ਕੀ ਹੈ')
    'set.lang' = @('Language', 'भाषा', 'ਭਾਸ਼ਾ')
    'set.lang.d' = @('Choose the language of the DeskOrg window. Hindi and Punjabi cover the main screens.', 'DeskOrg विंडो की भाषा चुनें। हिंदी और पंजाबी मुख्य स्क्रीन को कवर करती हैं।', 'DeskOrg ਵਿੰਡੋ ਦੀ ਭਾਸ਼ਾ ਚੁਣੋ। ਹਿੰਦੀ ਅਤੇ ਪੰਜਾਬੀ ਮੁੱਖ ਸਕਰੀਨਾਂ ਨੂੰ ਕਵਰ ਕਰਦੀਆਂ ਹਨ।')
    'set.look' = @('Appearance', 'रूप-रंग', 'ਦਿੱਖ')
    'set.look.d' = @('Make the text bigger or easier to read. Contrast applies fully after you restart DeskOrg.', 'लिखावट बड़ी या पढ़ने में आसान करें। कंट्रास्ट पूरी तरह DeskOrg दोबारा चालू करने पर लागू होता है।', 'ਲਿਖਤ ਵੱਡੀ ਜਾਂ ਪੜ੍ਹਨ ਵਿੱਚ ਸੌਖੀ ਕਰੋ। ਕੰਟ੍ਰਾਸਟ ਪੂਰੀ ਤਰ੍ਹਾਂ DeskOrg ਦੁਬਾਰਾ ਚਾਲੂ ਕਰਨ ਤੇ ਲਾਗੂ ਹੁੰਦਾ ਹੈ।')
    'set.size' = @('Text size', 'लिखावट का आकार', 'ਲਿਖਤ ਦਾ ਆਕਾਰ')
    'set.contrast' = @('High contrast text', 'ज़्यादा कंट्रास्ट वाली लिखावट', 'ਵੱਧ ਕੰਟ੍ਰਾਸਟ ਵਾਲੀ ਲਿਖਤ')
    'priv.title' = @('Private by design', 'डिज़ाइन से ही निजी', 'ਡਿਜ਼ਾਈਨ ਤੋਂ ਹੀ ਨਿੱਜੀ')
    'priv.text' = @('DeskOrg works only on this PC. It never uploads your files or their names. It uses the internet for two things only: to ask once a day whether a newer version exists, and to download the list of sponsor cards and their pictures from share.groupchaton.com. Nothing about you or your PC is sent.', 'DeskOrg केवल इसी पीसी पर काम करता है। यह आपकी फ़ाइलें या उनके नाम कभी अपलोड नहीं करता। यह इंटरनेट का उपयोग केवल दो कामों के लिए करता है: दिन में एक बार यह पूछना कि नया संस्करण है या नहीं, और share.groupchaton.com से स्पॉन्सर कार्ड की सूची और उनकी तस्वीरें डाउनलोड करना। आपके या आपके पीसी के बारे में कुछ भी नहीं भेजा जाता।', 'DeskOrg ਸਿਰਫ਼ ਇਸੇ ਪੀਸੀ ਤੇ ਕੰਮ ਕਰਦਾ ਹੈ। ਇਹ ਤੁਹਾਡੀਆਂ ਫ਼ਾਈਲਾਂ ਜਾਂ ਉਨ੍ਹਾਂ ਦੇ ਨਾਂ ਕਦੇ ਅਪਲੋਡ ਨਹੀਂ ਕਰਦਾ। ਇਹ ਇੰਟਰਨੈੱਟ ਸਿਰਫ਼ ਦੋ ਕੰਮਾਂ ਲਈ ਵਰਤਦਾ ਹੈ: ਦਿਨ ਵਿੱਚ ਇੱਕ ਵਾਰ ਇਹ ਪੁੱਛਣਾ ਕਿ ਨਵਾਂ ਵਰਜਨ ਹੈ ਜਾਂ ਨਹੀਂ, ਅਤੇ share.groupchaton.com ਤੋਂ ਸਪਾਂਸਰ ਕਾਰਡਾਂ ਦੀ ਸੂਚੀ ਅਤੇ ਉਨ੍ਹਾਂ ਦੀਆਂ ਤਸਵੀਰਾਂ ਡਾਊਨਲੋਡ ਕਰਨਾ। ਤੁਹਾਡੇ ਜਾਂ ਤੁਹਾਡੇ ਪੀਸੀ ਬਾਰੇ ਕੁਝ ਵੀ ਨਹੀਂ ਭੇਜਿਆ ਜਾਂਦਾ।')
    'rep.menu' = @('Report a problem', 'समस्या बताएँ', 'ਸਮੱਸਿਆ ਦੱਸੋ')
    'rep.menu.d' = @('Tell us what went wrong. You send it yourself on WhatsApp or by e-mail.', 'बताएँ क्या गलत हुआ। आप इसे खुद WhatsApp या ई-मेल से भेजते हैं।', 'ਦੱਸੋ ਕੀ ਗ਼ਲਤ ਹੋਇਆ। ਤੁਸੀਂ ਇਸਨੂੰ ਆਪ WhatsApp ਜਾਂ ਈ-ਮੇਲ ਨਾਲ ਭੇਜਦੇ ਹੋ।')
    'upd.menu' = @('Check for a new version', 'नया संस्करण देखें', 'ਨਵਾਂ ਵਰਜਨ ਵੇਖੋ')
    'upd.menu.d' = @('DeskOrg also checks once a day by itself. It never installs anything by itself.', 'DeskOrg दिन में एक बार खुद भी देखता है। यह खुद कुछ भी इंस्टॉल नहीं करता।', 'DeskOrg ਦਿਨ ਵਿੱਚ ਇੱਕ ਵਾਰ ਆਪ ਵੀ ਵੇਖਦਾ ਹੈ। ਇਹ ਆਪ ਕੁਝ ਵੀ ਇੰਸਟਾਲ ਨਹੀਂ ਕਰਦਾ।')
    'about.title' = @('About DeskOrg', 'DeskOrg के बारे में', 'DeskOrg ਬਾਰੇ')
    'about.sponsor' = @('Promote your business', 'Promote your business', 'Promote your business')   # owner rule: exactly these words, every language
    'about.sponsor.d' = @('Show your business on the DeskOrg sponsor card. Opens promo.niveshsahayak.in.', 'अपना व्यवसाय DeskOrg के स्पॉन्सर कार्ड पर दिखाएँ। promo.niveshsahayak.in खुलेगा।', 'ਆਪਣਾ ਕਾਰੋਬਾਰ DeskOrg ਦੇ ਸਪਾਂਸਰ ਕਾਰਡ ਉੱਤੇ ਵਿਖਾਓ। promo.niveshsahayak.in ਖੁੱਲ੍ਹੇਗਾ।')
    'about.cards' = @('Show sponsor cards', 'स्पॉन्सर कार्ड दिखाएँ', 'ਸਪਾਂਸਰ ਕਾਰਡ ਵਿਖਾਓ')
    'card.tag' = @('Sponsored', 'प्रायोजित', 'ਸਪਾਂਸਰਡ')
    'card.hide' = @('Hide sponsor cards', 'स्पॉन्सर कार्ड छिपाएँ', 'ਸਪਾਂਸਰ ਕਾਰਡ ਲੁਕਾਓ')
    'first.title' = @('Welcome to DeskOrg', 'DeskOrg में आपका स्वागत है', 'DeskOrg ਵਿੱਚ ਜੀ ਆਇਆਂ ਨੂੰ')
    'first.text' = @("DeskOrg keeps your folders tidy. Nothing moves until you press a button, and every tidy-up can be undone.`n`nWhich folders should it look after?", "DeskOrg आपके फ़ोल्डर व्यवस्थित रखता है। जब तक आप बटन नहीं दबाते कुछ नहीं हिलता, और हर व्यवस्था वापस की जा सकती है।`n`nयह कौन-से फ़ोल्डर सँभाले?", "DeskOrg ਤੁਹਾਡੇ ਫ਼ੋਲਡਰ ਸੰਭਾਲ ਕੇ ਰੱਖਦਾ ਹੈ। ਜਦੋਂ ਤੱਕ ਤੁਸੀਂ ਬਟਨ ਨਹੀਂ ਦਬਾਉਂਦੇ ਕੁਝ ਨਹੀਂ ਹਿੱਲਦਾ, ਅਤੇ ਹਰ ਸੰਭਾਲ ਵਾਪਸ ਹੋ ਸਕਦੀ ਹੈ।`n`nਇਹ ਕਿਹੜੇ ਫ਼ੋਲਡਰ ਸੰਭਾਲੇ?")
    'first.desktop' = @('My Desktop', 'मेरा डेस्कटॉप', 'ਮੇਰਾ ਡੈਸਕਟਾਪ')
    'first.downloads' = @('My Downloads folder too', 'मेरा डाउनलोड फ़ोल्डर भी', 'ਮੇਰਾ ਡਾਊਨਲੋਡ ਫ਼ੋਲਡਰ ਵੀ')
    'first.lang' = @('Language', 'भाषा', 'ਭਾਸ਼ਾ')
    'first.preview' = @('Preview what would move', 'देखें क्या हिलेगा', 'ਵੇਖੋ ਕੀ ਹਿੱਲੇਗਾ')
    'first.skip' = @('Start with the defaults', 'डिफ़ॉल्ट से शुरू करें', 'ਡਿਫ਼ਾਲਟ ਨਾਲ ਸ਼ੁਰੂ ਕਰੋ')
}

function T {
    param([string]$Key)
    $i = switch ($script:Lang) { 'hi' { 1 } 'pa' { 2 } default { 0 } }
    $row = $script:Str[$Key]
    if ($null -eq $row) { return $Key }
    $v = $row[$i]
    if ([string]::IsNullOrEmpty($v)) { $v = $row[0] }
    return $v
}

# ---------------- WHAT'S NEW ----------------

$script:Changes = @(
    @{ Version = '1.3.1'; Items = @(
        'Every DeskOrg window (messages, Preview, Details, Rules, Report a problem, New version, What''s new, the welcome screen) now shows the DeskOrg icon in its title bar instead of the PowerShell icon.',
        'Every sponsor link now reads "Promote your business" and opens promo.niveshsahayak.in (under the sponsor card, its right-click menu and About DeskOrg).',
        'Fixed: a preview or tidy-up could stop with "could not be made" when an automatic tidy-up wrote to the log at the same moment.') },
    @{ Version = '1.3.0'; Items = @(
        'New DeskOrg icon: the Nivesh Sahayak emblem with a gold DESK label, also on the taskbar button, the tray and the Setup.',
        'One-click Setup: it opens straight on Install, makes the shortcuts and offers to open DeskOrg at the end.',
        'Report a problem: write what went wrong and send it yourself on WhatsApp or by e-mail (Settings page, History page, tray menu, Shift+F1).',
        'Check for a new version: once a day, quietly, a minute after start. When there is one you choose Download, Later or Skip this version. DeskOrg never installs anything by itself.',
        'A small sponsor card at the bottom of the pages keeps DeskOrg free. It never shows while DeskOrg is working and can be hidden on the Settings page.',
        'The window now fits small screens and larger Windows text sizes.',
        'Fixed: closing the window with X quit DeskOrg; now it keeps running near the clock as intended.',
        'Uninstalling DeskOrg keeps the Nivesh Sahayak certificate when other Nivesh Sahayak programs still need it.') },
    @{ Version = '1.2.0'; Items = @(
        'First-run welcome: choose Desktop and/or Downloads and see a preview before anything moves.',
        'History page: every tidy-up listed, with Undo for a whole run or for one single file, and the reason each file moved.',
        'Rules by file name (for example Screenshot*), by size, and for files not touched for many days.',
        'Quiet hours: no automatic tidying between the times you choose.',
        'Downloads and other folders are now watched live, each with its own options.',
        'Find duplicate files and send the extra copies to the Recycle Bin.',
        'Drag files onto the rules editor to add their types. Import and export your rules.',
        'Hindi and Punjabi screens, bigger text, high contrast, keyboard shortcuts (press F1).',
        'Progress while tidying, friendlier dark message boxes, plain-language menu names.') },
    @{ Version = '1.1.0'; Items = @(
        'Preview, Undo, rules editor, Downloads folder, tray icon, update check, no .exe.') }
)

# ---------------- ONLY ONE CONTROL CENTER ----------------

function Enter-SingleInstance {
    # Returns $false (after asking the running one to come forward) when DeskOrg is already open.
    $created = $false
    $script:InstanceMutex = New-Object System.Threading.Mutex($true, ('Local\DeskOrgControlCenter' + [string]$env:DESKORG_TEST_INSTANCE), [ref]$created)
    $script:ShowEvent = New-Object System.Threading.EventWaitHandle($false, [System.Threading.EventResetMode]::AutoReset, ('Local\DeskOrgShowWindow' + [string]$env:DESKORG_TEST_INSTANCE))
    if (-not $created) {
        [void]$script:ShowEvent.Set()
        return $false
    }
    return $true
}

# ---------------- APPEARANCE ----------------

function Apply-Appearance {
    # Called once, right after the colour table exists (before the window is built).
    if ($script:Settings.HighContrast) {
        $script:C.Muted = '#CDD5EE'
        $script:C.Border = '#3C4D70'
    }
}

function Set-TextScale {
    param([int]$Percent)
    Update-Setting 'TextScale' $Percent
    if ($script:Window -and $script:Window.Content) {
        $s = $Percent / 100.0
        $script:Window.Content.LayoutTransform = New-Object System.Windows.Media.ScaleTransform($s, $s)
    }
}

# ---------------- DARK DIALOGS ----------------

function Show-Dialog {
    # A message box in DeskOrg's own look. Returns the text of the button pressed.
    param([string]$Message, [string]$Title = 'DeskOrg', [string[]]$Buttons = @(), [switch]$Warn)
    if ($Buttons.Count -eq 0) { $Buttons = @((T 'ok')) }
    $w = New-Object System.Windows.Window
    $w.Title = $Title
    $w.Width = 480
    $w.SizeToContent = 'Height'
    $w.ResizeMode = 'NoResize'
    $w.ShowInTaskbar = $false
    $w.Background = $script:C.Panel
    $w.Foreground = $script:C.Text
    $w.FontFamily = New-Object System.Windows.Media.FontFamily('Segoe UI')
    if ($script:Window -and $script:Window.IsVisible) { $w.Owner = $script:Window; $w.WindowStartupLocation = 'CenterOwner' }
    else { $w.WindowStartupLocation = 'CenterScreen' }

    $outer = New-Object System.Windows.Controls.Border
    $outer.BorderThickness = '1'
    $outer.BorderBrush = if ($Warn) { $script:C.Amber } else { $script:C.Teal }
    $outer.Padding = '22'
    $s = New-Stack
    $head = New-Text $Title 15 ($(if ($Warn) { $script:C.Amber } else { $script:C.Teal })) -Bold
    $head.Margin = '0,0,0,10'
    [void]$s.Children.Add($head)
    $msg = New-Text $Message 13 $script:C.Text -Wrap
    $msg.Margin = '0,0,0,20'
    [void]$s.Children.Add($msg)
    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'
    $row.HorizontalAlignment = 'Right'
    # Note: code inside .GetNewClosure() blocks cannot see $script: variables, so shared
    # state goes in a local hashtable that the closures capture.
    $state = @{ Result = $Buttons[$Buttons.Count - 1] }
    foreach ($label in $Buttons) {
        $b = New-Object System.Windows.Controls.Button
        $b.Content = $label
        $b.Padding = '20,8'
        $b.Margin = '10,0,0,0'
        $b.MinWidth = 84
        Set-DeskOrgButtonStyle -Button $b -NormalBackground $script:C.Panel2 -NormalBorder $script:C.Border
        $text = $label
        $b.Add_Click({ $state.Result = $text; $w.Close() }.GetNewClosure())
        [void]$row.Children.Add($b)
    }
    [void]$s.Children.Add($row)
    $outer.Child = $s
    $w.Content = $outer
    Register-DialogShot $w
    [void]$w.ShowDialog()
    return $state.Result
}

function Confirm-Dialog {
    param([string]$Message, [string]$Title = 'DeskOrg')
    $yes = T 'yes'
    return ((Show-Dialog -Message $Message -Title $Title -Buttons @($yes, (T 'no'))) -eq $yes)
}

# ---------------- RUN THE ORGANIZER IN THE BACKGROUND ----------------

function Update-ProgressDisplay {
    $p = Read-JsonSafe $script:ProgressFile
    if ($p -and [int]$p.Total -gt 0) {
        $pct = [int](100 * [int]$p.Done / [int]$p.Total)
        Set-Status ("{0}: {1} / {2} ({3}%)  {4}" -f (T ('prog.' + [string]$p.Phase)), $p.Done, $p.Total, $pct, $p.Current)
        if ($script:ProgressBar) { $script:ProgressBar.Visibility = 'Visible'; $script:ProgressBar.Value = $pct }
    }
}

function Start-OrganizerJob {
    param([string[]]$Switches = @(), [scriptblock]$OnDone)

    if ($script:JobProc -and -not $script:JobProc.HasExited) {
        [void](Show-Dialog 'DeskOrg is already working. Please wait a moment.')
        return
    }
    foreach ($f in @($script:PreviewFile, $script:LastRunFile, $script:ProgressFile)) {
        Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
    }

    $argList = @(
        '--headless', 'powershell.exe', '-NoLogo', '-NoProfile',
        '-ExecutionPolicy', $(if ($env:DESKORG_TEST_ROOT) { 'Bypass' } else { 'AllSigned' }),   # tests run unsigned copies
        '-File', "`"$script:OrganizerScript`""
    ) + $Switches

    if ($script:CardBorder) { $script:CardBorder.Visibility = 'Collapsed' }   # no sponsor card while DeskOrg works
    $script:JobProc = Start-Process -FilePath 'conhost.exe' -ArgumentList $argList `
        -WorkingDirectory $AppFolder -PassThru -ErrorAction Stop
    $script:JobDone = $OnDone

    if ($null -eq $script:JobTimer) {
        $script:JobTimer = New-Object System.Windows.Threading.DispatcherTimer
        $script:JobTimer.Interval = [TimeSpan]::FromMilliseconds(400)
        $script:JobTimer.Add_Tick({
            if ($script:JobProc -and $script:JobProc.HasExited) {
                $script:JobTimer.Stop()
                if ($script:ProgressBar) { $script:ProgressBar.Visibility = 'Collapsed' }
                if ($script:CardBorder -and $script:CardList.Count -and -not $script:Settings.HideSponsor) { $script:CardBorder.Visibility = 'Visible' }
                $cb = $script:JobDone
                $script:JobDone = $null
                if ($cb) { & $cb }
            }
            else { Update-ProgressDisplay }
        })
    }
    $script:JobTimer.Start()
}

function Show-RunSummary {
    # Tells the user in plain words what the last run did.
    $r = Read-JsonSafe $script:LastRunFile
    if ($null -eq $r) {
        [void](Show-Dialog 'DeskOrg finished, but no summary was written. Open the log for details.' 'DeskOrg' -Warn)
        return
    }
    switch ([string]$r.Action) {
        'organize' {
            if ([int]$r.Moved -eq 0) { $msg = (T 'run.none') -f $r.Skipped }
            else {
                $msg = (T 'run.done') -f $r.Moved, $r.Skipped
                if ([int]$r.Failed -gt 0) { $msg += " ($($r.Failed) could not be moved - see the log)" }
                $msg += "`n`n" + (T 'run.undohint')
            }
            [void](Show-Dialog $msg 'DeskOrg')
            Set-Status ((T 'run.done') -f $r.Moved, $r.Skipped)
        }
        'undo' {
            if ($r.Nothing) { [void](Show-Dialog (T 'run.nothing') 'DeskOrg'); return }
            $msg = (T 'run.undone') -f $r.Restored
            if ([int]$r.Missing -gt 0) { $msg += " $($r.Missing) could not be found (moved or deleted since)." }
            if ([int]$r.Failed -gt 0) { $msg += " $($r.Failed) failed (see the log)." }
            [void](Show-Dialog $msg 'DeskOrg')
            Set-Status ((T 'run.undone') -f $r.Restored)
        }
        'error' {
            [void](Show-Dialog ("DeskOrg could not finish:`n" + $r.Error) 'DeskOrg' -Warn)
        }
        default { [void](Show-Dialog 'Done.' 'DeskOrg') }
    }
    if ($script:CurrentPage -eq 'Activity') { Navigate-To 'Activity' }
}

function Invoke-OrganizeNow {
    try {
        Set-Status '...'
        Start-OrganizerJob -Switches @() -OnDone { Show-RunSummary }
    }
    catch {
        [void](Show-Dialog ("Unable to start the organizer.`n" + $_.Exception.Message) 'DeskOrg' -Warn)
    }
}

function Invoke-UndoLast {
    if (-not (Confirm-Dialog (T 'undo.ask'))) { return }
    try {
        Set-Status '...'
        Start-OrganizerJob -Switches @('-Undo') -OnDone { Show-RunSummary }
    }
    catch {
        [void](Show-Dialog ("Unable to start the undo.`n" + $_.Exception.Message) 'DeskOrg' -Warn)
    }
}

function New-DarkWindow {
    param([string]$Title, [int]$Width = 760, [int]$Height = 560)
    $w = New-Object System.Windows.Window
    $w.Title = $Title
    $w.Width = $Width; $w.Height = $Height
    $w.MinWidth = 520; $w.MinHeight = 320
    $w.Background = $script:C.Background
    $w.Foreground = $script:C.Text
    $w.FontFamily = New-Object System.Windows.Media.FontFamily('Segoe UI')
    if ($script:Window -and $script:Window.IsVisible) { $w.Owner = $script:Window; $w.WindowStartupLocation = 'CenterOwner' }
    else { $w.WindowStartupLocation = 'CenterScreen' }
    return $w
}

function New-SmallButton {
    param([string]$Text, [scriptblock]$OnClick, [switch]$Primary)
    $b = New-Object System.Windows.Controls.Button
    $b.Content = $Text
    $b.Padding = '14,6'
    $b.Margin = '8,0,0,0'
    Set-DeskOrgButtonStyle -Button $b -NormalBackground $(if ($Primary) { '#10332E' } else { $script:C.Panel2 }) -NormalBorder $(if ($Primary) { $script:C.Teal } else { $script:C.Border })
    if ($OnClick) { $b.Add_Click($OnClick) }
    return $b
}

function Show-PreviewWindow {
    try {
        Set-Status '...'
        Start-OrganizerJob -Switches @('-Preview') -OnDone {
            $p = Read-JsonSafe $script:PreviewFile
            if ($null -eq $p) {
                [void](Show-Dialog 'The preview could not be made. DeskOrg may be busy with another tidy-up (for example an automatic one): try again in a moment. The log on the History page has the details.' 'DeskOrg' -Warn)
                return
            }
            $items = @($p.Items)
            if ($items.Count -eq 0) {
                [void](Show-Dialog ("Your folders are already tidy. $($p.Skipped) file(s) are left alone on purpose (programs, shortcuts, new files and anything you protected).") 'DeskOrg')
                return
            }

            $w = New-DarkWindow 'DeskOrg | Preview' 820 560
            $g = New-Object System.Windows.Controls.Grid
            $g.Margin = '18'
            foreach ($h in @('Auto', '*', 'Auto')) {
                $rd = New-Object System.Windows.Controls.RowDefinition
                $rd.Height = $h
                [void]$g.RowDefinitions.Add($rd)
            }
            $head = New-Text "$($items.Count) file(s) would move; $($p.Skipped) left alone. Nothing has been moved yet." 14 $script:C.Text -Bold -Wrap
            $head.Margin = '0,0,0,10'
            [System.Windows.Controls.Grid]::SetRow($head, 0)
            [void]$g.Children.Add($head)

            $box = New-Object System.Windows.Controls.TextBox
            $box.IsReadOnly = $true
            $box.Background = $script:C.Panel
            $box.Foreground = $script:C.Text
            $box.BorderBrush = $script:C.Border
            $box.Padding = '10'
            $box.FontFamily = New-Object System.Windows.Media.FontFamily('Consolas')
            $box.FontSize = 12
            $box.VerticalScrollBarVisibility = 'Auto'
            $box.HorizontalScrollBarVisibility = 'Auto'
            $lines = foreach ($i in $items) {
                $dir = Split-Path -Parent ([string]$i.From)
                $rel = ([string]$i.To)
                if ($rel.StartsWith($dir, [StringComparison]::OrdinalIgnoreCase)) { $rel = $rel.Substring($dir.Length).TrimStart('\') }
                $note = if ($i.Renamed) { ' (renamed: same name already there)' } else { '' }
                "{0}   ->   {1}{2}`r`n      why: {3}" -f ([IO.Path]::GetFileName([string]$i.From)), $rel, $note, $i.Why
            }
            $box.Text = ($lines -join "`r`n")
            [System.Windows.Controls.Grid]::SetRow($box, 1)
            [void]$g.Children.Add($box)

            $bar = New-Object System.Windows.Controls.StackPanel
            $bar.Orientation = 'Horizontal'
            $bar.HorizontalAlignment = 'Right'
            $bar.Margin = '0,12,0,0'
            $go = @{ Now = $false }
            [void]$bar.Children.Add((New-SmallButton (T 'close') { $w.Close() }.GetNewClosure()))
            [void]$bar.Children.Add((New-SmallButton (T 'org.now') { $go.Now = $true; $w.Close() }.GetNewClosure() -Primary))
            [System.Windows.Controls.Grid]::SetRow($bar, 2)
            [void]$g.Children.Add($bar)

            $w.Content = $g
            [void]$w.ShowDialog()
            if ($go.Now) { Invoke-OrganizeNow }
        }
    }
    catch {
        [void](Show-Dialog ("Unable to start the preview.`n" + $_.Exception.Message) 'DeskOrg' -Warn)
    }
}

# ---------------- HISTORY ----------------

function Get-RunHistory {
    $out = @()
    if (Test-Path -LiteralPath $script:RunsFolder) {
        $files = Get-ChildItem -LiteralPath $script:RunsFolder -Filter 'run-*.json' |
            Sort-Object Name -Descending | Select-Object -First 30
        foreach ($f in $files) {
            $d = Read-JsonSafe $f.FullName
            if (-not $d) { continue }
            $out += [pscustomobject]@{
                Name = $f.Name; Time = [datetime]$d.Time; Auto = [bool]$d.Auto
                Count = @($d.Moves).Count; Undone = ($f.Name -like '*.undone.json'); Data = $d
            }
        }
    }
    return $out
}

function Format-RunTime {
    param([datetime]$When)
    $days = ((Get-Date).Date - $When.Date).Days
    $hm = $When.ToString('HH:mm')
    if ($days -eq 0) { return "Today $hm" }
    if ($days -eq 1) { return "Yesterday $hm" }
    return $When.ToString('dd MMM') + " $hm"
}

function Add-HistoryCard {
    param($Root)
    $card = New-Card (T 'hist.title') (T 'hist.desc') $script:C.Blue
    $runs = @(Get-RunHistory)

    if ($runs.Count -eq 0) {
        $e = New-Text (T 'hist.empty') 13 $script:C.Muted -Wrap
        $e.Margin = '0,6,0,8'
        [void]$card.Body.Children.Add($e)
        Add-Action $card (T 'org.preview') (T 'org.preview.d') { Show-PreviewWindow } $script:C.Blue -Primary
    }
    else {
        foreach ($run in ($runs | Select-Object -First 12)) {
            $rowBorder = New-Object System.Windows.Controls.Border
            $rowBorder.Background = $script:C.Panel2
            $rowBorder.BorderBrush = $script:C.Border
            $rowBorder.BorderThickness = '1'
            $rowBorder.CornerRadius = '10'
            $rowBorder.Padding = '12,9'
            $rowBorder.Margin = '0,0,0,8'
            $dock = New-Object System.Windows.Controls.DockPanel

            $name = $run.Name
            $btns = New-Object System.Windows.Controls.StackPanel
            $btns.Orientation = 'Horizontal'
            [System.Windows.Controls.DockPanel]::SetDock($btns, 'Right')
            [void]$btns.Children.Add((New-SmallButton (T 'hist.details') { Show-RunDetails $name }.GetNewClosure()))
            if (-not $run.Undone) {
                [void]$btns.Children.Add((New-SmallButton (T 'hist.undo') {
                    if (Confirm-Dialog (T 'undo.ask')) {
                        Start-OrganizerJob -Switches @('-Undo', '-Run', $name) -OnDone { Show-RunSummary }
                    }
                }.GetNewClosure()))
            }
            [void]$dock.Children.Add($btns)

            $text = New-Stack
            $line = (Format-RunTime $run.Time) + '  -  ' + ((T 'hist.files') -f $run.Count)
            if ($run.Auto) { $line += '  ·  ' + (T 'hist.auto') }
            if ($run.Undone) { $line += '  ·  ' + (T 'hist.undone') }
            [void]$text.Children.Add((New-Text $line 12 $(if ($run.Undone) { $script:C.Muted } else { $script:C.Text }) -Bold))
            $dest = @(@($run.Data.Moves) | ForEach-Object { Split-Path (Split-Path ([string]$_.To) -Parent) -Leaf } | Select-Object -Unique | Select-Object -First 4)
            $sub = New-Text ($dest -join ', ') 10 $script:C.Muted -Wrap
            $sub.Margin = '0,2,0,0'
            [void]$text.Children.Add($sub)
            [void]$dock.Children.Add($text)

            $rowBorder.Child = $dock
            [void]$card.Body.Children.Add($rowBorder)
        }
    }
    [void]$Root.Children.Add($card.Border)
}

function Show-RunDetails {
    param([string]$Name)
    # Code inside .GetNewClosure() cannot see $script: variables: colours go in $C, state in $st.
    $C = $script:C
    $st = @{ Path = (Join-Path $script:RunsFolder $Name) }
    $w = New-DarkWindow 'DeskOrg | Details' 820 560
    $scroll = New-Object System.Windows.Controls.ScrollViewer
    $scroll.VerticalScrollBarVisibility = 'Auto'
    $list = New-Stack
    $list.Margin = '18'
    $scroll.Content = $list
    $w.Content = $scroll

    $holder = @{ Fill = $null }
    $holder.Fill = {
        $list.Children.Clear()
        if (-not (Test-Path -LiteralPath $st.Path)) {
            $alt = $st.Path -replace '\.json$', '.undone.json'
            if (Test-Path -LiteralPath $alt) { $st.Path = $alt } else { $w.Close(); return }
        }
        $undone = ($st.Path -like '*.undone.json')
        $d = Read-JsonSafe $st.Path
        $moves = @($d.Moves)
        $h = New-Text ("{0}  -  {1}" -f (Format-RunTime ([datetime]$d.Time)), ((T 'hist.files') -f $moves.Count)) 15 $C.Teal -Bold
        $h.Margin = '0,0,0,12'
        [void]$list.Children.Add($h)
        foreach ($m in $moves) {
            $b = New-Object System.Windows.Controls.Border
            $b.Background = $C.Panel
            $b.BorderBrush = $C.Border
            $b.BorderThickness = '1'
            $b.CornerRadius = '10'
            $b.Padding = '12,9'
            $b.Margin = '0,0,0,8'
            $dock = New-Object System.Windows.Controls.DockPanel
            $to = [string]$m.To
            if (-not $undone) {
                # A closure made inside another closure only sees variables of its own
                # immediate scope, so everything the button needs is copied to locals here.
                $runName = [IO.Path]::GetFileName($st.Path)
                $refill = $holder.Fill
                $btn = New-SmallButton (T 'hist.putback') {
                    Start-OrganizerJob -Switches @('-Undo', '-Run', $runName, '-File', $to) -OnDone {
                        Show-RunSummary
                        & $refill
                    }
                }.GetNewClosure()
                [System.Windows.Controls.DockPanel]::SetDock($btn, 'Right')
                [void]$dock.Children.Add($btn)
            }
            $t = New-Stack
            [void]$t.Children.Add((New-Text ([IO.Path]::GetFileName($to)) 12 $C.Text -Bold))
            $fromDir = Split-Path -Parent ([string]$m.From)
            $toDir = Split-Path -Parent $to
            $s1 = New-Text ("$fromDir  ->  $toDir") 10 $C.Muted -Wrap
            $s1.Margin = '0,2,0,0'
            [void]$t.Children.Add($s1)
            if ($m.Why) { [void]$t.Children.Add((New-Text ("Why: " + $m.Why) 10 $C.Teal -Wrap)) }
            [void]$dock.Children.Add($t)
            $b.Child = $dock
            [void]$list.Children.Add($b)
        }
    }.GetNewClosure()
    & $holder.Fill
    [void]$w.ShowDialog()
    if ($script:CurrentPage -eq 'Activity') { Navigate-To 'Activity' }
}

# ---------------- DUPLICATE FINDER ----------------

function Show-DuplicateFinder {
    try {
        Set-Status '...'
        Start-OrganizerJob -Switches @('-FindDuplicates') -OnDone {
            $d = Read-JsonSafe $script:DupFile
            if ($null -eq $d) {
                [void](Show-Dialog 'The search could not finish. Open the log on the History page for details.' 'DeskOrg' -Warn)
                return
            }
            $groups = @($d.Groups)
            if ($groups.Count -eq 0) {
                [void](Show-Dialog ("No identical files found among $($d.Scanned) file(s). Nice and clean.") 'DeskOrg')
                return
            }
            $C = $script:C
            $w = New-DarkWindow 'DeskOrg | Duplicate files' 860 620
            $g = New-Object System.Windows.Controls.Grid
            $g.Margin = '18'
            foreach ($h in @('Auto', '*', 'Auto')) {
                $rd = New-Object System.Windows.Controls.RowDefinition
                $rd.Height = $h
                [void]$g.RowDefinitions.Add($rd)
            }
            $head = New-Text ("$($groups.Count) group(s) of identical files. The oldest copy of each is kept; the ticked extras go to the Recycle Bin when you press the button.") 13 $C.Text -Wrap
            $head.Margin = '0,0,0,10'
            [System.Windows.Controls.Grid]::SetRow($head, 0)
            [void]$g.Children.Add($head)

            $scroll = New-Object System.Windows.Controls.ScrollViewer
            $scroll.VerticalScrollBarVisibility = 'Auto'
            $list = New-Stack
            $scroll.Content = $list
            [System.Windows.Controls.Grid]::SetRow($scroll, 1)
            [void]$g.Children.Add($scroll)

            $st = @{ Boxes = New-Object System.Collections.ArrayList; Summary = (New-Text '' 12 $C.Muted) }
            $holder = @{ Refresh = $null }
            $holder.Refresh = {
                $n = 0; $bytes = 0
                foreach ($x in $st.Boxes) { if ($x.Box.IsChecked) { $n++; $bytes += $x.Size } }
                $st.Summary.Text = ("{0} file(s) ticked, {1:N1} MB to free" -f $n, ($bytes / 1MB))
            }.GetNewClosure()

            $shown = 0
            foreach ($grp in ($groups | Select-Object -First 200)) {
                $shown++
                $gb = New-Object System.Windows.Controls.Border
                $gb.Background = $C.Panel
                $gb.BorderBrush = $C.Border
                $gb.BorderThickness = '1'
                $gb.CornerRadius = '10'
                $gb.Padding = '12,9'
                $gb.Margin = '0,0,0,8'
                $gs = New-Stack
                $files = @($grp.Files)
                $sizeText = if ($grp.Size -ge 1MB) { '{0:N1} MB' -f ($grp.Size / 1MB) } else { '{0:N0} KB' -f ([Math]::Max(1, $grp.Size / 1KB)) }
                $gh = New-Text ("{0} copies, {1} each" -f $files.Count, $sizeText) 12 $C.Teal -Bold
                $gh.Margin = '0,0,0,4'
                [void]$gs.Children.Add($gh)
                $groupBoxes = New-Object System.Collections.ArrayList
                $first = $true
                foreach ($f in $files) {
                    $cb = New-Object System.Windows.Controls.CheckBox
                    $cb.Foreground = $C.Text
                    $cb.Margin = '0,2,0,2'
                    $cb.Content = ("{0}   ({1})" -f $f.Path, ([datetime]$f.Modified).ToString('dd MMM yyyy'))
                    $cb.IsChecked = (-not $first)
                    $first = $false
                    $entry = @{ Box = $cb; Path = [string]$f.Path; Size = [long]$grp.Size }
                    [void]$groupBoxes.Add($entry)
                    [void]$st.Boxes.Add($entry)
                    [void]$gs.Children.Add($cb)
                }
                foreach ($entry in $groupBoxes) {
                    $mine = $entry.Box
                    $mates = $groupBoxes
                    $mine.Add_Click({
                        # Never let every copy of a file be ticked.
                        $unticked = 0
                        foreach ($mate in $mates) { if (-not $mate.Box.IsChecked) { $unticked++ } }
                        if ($unticked -eq 0) { $mine.IsChecked = $false }
                        & $holder.Refresh
                    }.GetNewClosure())
                }
                $gb.Child = $gs
                [void]$list.Children.Add($gb)
            }
            if ($groups.Count -gt $shown) {
                [void]$list.Children.Add((New-Text "...and $($groups.Count - $shown) more group(s). Run this again after cleaning these." 11 $C.Muted -Wrap))
            }
            & $holder.Refresh

            $bar = New-Object System.Windows.Controls.DockPanel
            $bar.Margin = '0,12,0,0'
            $btns = New-Object System.Windows.Controls.StackPanel
            $btns.Orientation = 'Horizontal'
            [System.Windows.Controls.DockPanel]::SetDock($btns, 'Right')
            [void]$btns.Children.Add((New-SmallButton (T 'close') { $w.Close() }.GetNewClosure()))
            [void]$btns.Children.Add((New-SmallButton 'Move ticked files to the Recycle Bin' {
                $sel = @($st.Boxes | Where-Object { $_.Box.IsChecked })
                if ($sel.Count -eq 0) { [void](Show-Dialog 'Nothing is ticked.'); return }
                if (-not (Confirm-Dialog "Move $($sel.Count) file(s) to the Recycle Bin?`n`nYou can restore them from the Recycle Bin.")) { return }
                $ok = 0; $bad = 0
                foreach ($s in $sel) {
                    try {
                        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($s.Path, 'OnlyErrorDialogs', 'SendToRecycleBin')
                        $ok++; $s.Box.IsEnabled = $false; $s.Box.IsChecked = $false
                    } catch { $bad++ }
                }
                [void](Show-Dialog "$ok file(s) moved to the Recycle Bin. $bad could not be moved.")
                & $holder.Refresh
            }.GetNewClosure() -Primary))
            [void]$bar.Children.Add($btns)
            [void]$bar.Children.Add($st.Summary)
            [System.Windows.Controls.Grid]::SetRow($bar, 2)
            [void]$g.Children.Add($bar)

            $w.Content = $g
            [void]$w.ShowDialog()
        }
    }
    catch {
        [void](Show-Dialog ("Unable to start the search.`n" + $_.Exception.Message) 'DeskOrg' -Warn)
    }
}

# ---------------- RULES EDITOR ----------------

function Show-RulesEditor {
    $xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="DeskOrg | Rules" Width="800" Height="800" MinHeight="560"
        WindowStartupLocation="CenterOwner" Background="#F4F6FB">
  <Grid Margin="18">
    <Grid.RowDefinitions>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <ScrollViewer VerticalScrollBarVisibility="Auto">
      <StackPanel Margin="0,0,10,0">
        <TextBlock Text="Rules" FontSize="22" FontWeight="Bold" Foreground="#1A2238"/>
        <TextBlock Text="Choose what DeskOrg tidies and where files go. Changes apply from the next run." Foreground="#55607A" TextWrapping="Wrap" Margin="0,2,0,14"/>

        <TextBlock Text="Main folder to tidy" FontWeight="SemiBold" Foreground="#1A2238"/>
        <TextBox x:Name="txtSource" Margin="0,4,0,2" Padding="6"/>
        <TextBlock Text="Type Desktop, Downloads, or a full folder path." Foreground="#6B7690" FontSize="11"/>

        <TextBlock Text="Other folders to tidy, each with its own options" FontWeight="SemiBold" Foreground="#1A2238" Margin="0,16,0,0"/>
        <TextBlock Text="Unknown files: Leave, or a folder name such as Other Files. Dates: None, Month or Year." Foreground="#6B7690" FontSize="11"/>
        <DataGrid x:Name="gridFolders" Height="110" Margin="0,6,0,0" AutoGenerateColumns="True" CanUserAddRows="True" CanUserDeleteRows="True" HeadersVisibility="Column"/>
        <StackPanel Orientation="Horizontal" Margin="0,6,0,0">
          <Button x:Name="btnAddDownloads" Content="Add my Downloads" Padding="10,4" Margin="0,0,8,0"/>
          <Button x:Name="btnAddFolder" Content="Add a folder..." Padding="10,4"/>
        </StackPanel>

        <TextBlock Text="Files DeskOrg does not know" FontWeight="SemiBold" Foreground="#1A2238" Margin="0,16,0,0"/>
        <ComboBox x:Name="cmbUnknown" Margin="0,4,0,0" Padding="6">
          <ComboBoxItem Content="Move them into a folder called Other Files"/>
          <ComboBoxItem Content="Leave them where they are"/>
        </ComboBox>

        <TextBlock Text="Folders by date" FontWeight="SemiBold" Foreground="#1A2238" Margin="0,16,0,0"/>
        <ComboBox x:Name="cmbDated" Margin="0,4,0,0" Padding="6">
          <ComboBoxItem Content="No dates (Images)"/>
          <ComboBoxItem Content="By month (Images\2026-11)"/>
          <ComboBoxItem Content="By year (Images\2026)"/>
        </ComboBox>

        <TextBlock Text="If a file with the same name is already there" FontWeight="SemiBold" Foreground="#1A2238" Margin="0,16,0,0"/>
        <ComboBox x:Name="cmbDup" Margin="0,4,0,0" Padding="6">
          <ComboBoxItem Content="Keep both (the new one becomes name (1))"/>
          <ComboBoxItem Content="Leave the new file where it is"/>
        </ComboBox>

        <TextBlock Text="Do not touch files changed in the last (minutes)" FontWeight="SemiBold" Foreground="#1A2238" Margin="0,16,0,0"/>
        <TextBox x:Name="txtRecent" Width="80" HorizontalAlignment="Left" Margin="0,4,0,0" Padding="6"/>

        <TextBlock Text="Quiet hours (no automatic tidying)" FontWeight="SemiBold" Foreground="#1A2238" Margin="0,16,0,0"/>
        <StackPanel Orientation="Horizontal" Margin="0,4,0,0">
          <CheckBox x:Name="chkQuiet" Content="Stay quiet from" VerticalAlignment="Center"/>
          <TextBox x:Name="txtQuietFrom" Width="64" Margin="8,0,0,0" Padding="4"/>
          <TextBlock Text="to" Margin="8,0,0,0" VerticalAlignment="Center"/>
          <TextBox x:Name="txtQuietTo" Width="64" Margin="8,0,0,0" Padding="4"/>
          <TextBlock Text="(24-hour, like 09:00 and 18:00)" Foreground="#6B7690" FontSize="11" Margin="8,0,0,0" VerticalAlignment="Center"/>
        </StackPanel>

        <TextBlock Text="Old files" FontWeight="SemiBold" Foreground="#1A2238" Margin="0,16,0,0"/>
        <StackPanel Orientation="Horizontal" Margin="0,4,0,0">
          <CheckBox x:Name="chkOld" Content="Move files not touched for" VerticalAlignment="Center"/>
          <TextBox x:Name="txtOldDays" Width="56" Margin="8,0,0,0" Padding="4"/>
          <TextBlock Text="days into the folder" Margin="8,0,0,0" VerticalAlignment="Center"/>
          <TextBox x:Name="txtOldFolder" Width="120" Margin="8,0,0,0" Padding="4"/>
        </StackPanel>

        <TextBlock Text="Never move these files (one name per line, * works: invoice-*.pdf)" FontWeight="SemiBold" Foreground="#1A2238" Margin="0,16,0,0"/>
        <TextBox x:Name="txtSkip" Height="64" AcceptsReturn="True" VerticalScrollBarVisibility="Auto" Margin="0,4,0,0" Padding="6"/>

        <TextBlock Text="Never move these file types (programs and scripts, comma separated)" FontWeight="SemiBold" Foreground="#1A2238" Margin="0,16,0,0"/>
        <TextBox x:Name="txtProt" Height="56" AcceptsReturn="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" Margin="0,4,0,0" Padding="6"/>

        <TextBlock Text="Rules by file name" FontWeight="SemiBold" Foreground="#1A2238" Margin="0,16,0,0"/>
        <TextBlock Text="Pattern: * means anything, for example Screenshot*. These win over file types." Foreground="#6B7690" FontSize="11"/>
        <DataGrid x:Name="gridNames" Height="110" Margin="0,6,0,0" AutoGenerateColumns="True" CanUserAddRows="True" CanUserDeleteRows="True" HeadersVisibility="Column"/>

        <TextBlock Text="Rules by size" FontWeight="SemiBold" Foreground="#1A2238" Margin="0,16,0,0"/>
        <TextBlock Text="Files bigger than the MB value go to the folder. Types (optional): .mp4, .mkv" Foreground="#6B7690" FontSize="11"/>
        <DataGrid x:Name="gridSizes" Height="100" Margin="0,6,0,0" AutoGenerateColumns="True" CanUserAddRows="True" CanUserDeleteRows="True" HeadersVisibility="Column"/>

        <TextBlock Text="Which folder each file type goes to" FontWeight="SemiBold" Foreground="#1A2238" Margin="0,16,0,0"/>
        <TextBlock x:Name="lblDrop" Text="Tip: drag files from Explorer onto this table to add their types. Select a row and press Delete to remove it." Foreground="#6B7690" FontSize="11" TextWrapping="Wrap"/>
        <DataGrid x:Name="grid" Height="240" Margin="0,6,0,0" AutoGenerateColumns="True" CanUserAddRows="True" CanUserDeleteRows="True" HeadersVisibility="Column" AllowDrop="True"/>
      </StackPanel>
    </ScrollViewer>
    <StackPanel Grid.Row="1" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,12,0,0">
      <Button x:Name="btnImport" Content="Import rules..." Width="120" Height="32" Margin="0,0,8,0"/>
      <Button x:Name="btnExport" Content="Export rules..." Width="120" Height="32" Margin="0,0,8,0"/>
      <Button x:Name="btnReset" Content="Reset to defaults" Width="130" Height="32" Margin="0,0,16,0"/>
      <Button x:Name="btnSave" Content="Save" Width="100" Height="32" Margin="0,0,10,0" IsDefault="True"/>
      <Button x:Name="btnCancel" Content="Cancel" Width="90" Height="32" IsCancel="True"/>
    </StackPanel>
  </Grid>
</Window>
'@
    $w = [Windows.Markup.XamlReader]::Parse($xaml)
    if ($script:Window -and $script:Window.IsVisible) { $w.Owner = $script:Window }
    $c = @{}
    foreach ($n in 'txtSource','gridFolders','btnAddDownloads','btnAddFolder','cmbUnknown','cmbDated','cmbDup','txtRecent','chkQuiet','txtQuietFrom','txtQuietTo','chkOld','txtOldDays','txtOldFolder','txtSkip','txtProt','gridNames','gridSizes','lblDrop','grid','btnImport','btnExport','btnReset','btnSave','btnCancel') {
        $c[$n] = $w.FindName($n)
    }

    $dtExt = New-Object System.Data.DataTable
    [void]$dtExt.Columns.Add('Extension'); [void]$dtExt.Columns.Add('Folder')
    $dtFolders = New-Object System.Data.DataTable
    [void]$dtFolders.Columns.Add('Folder'); [void]$dtFolders.Columns.Add('Unknown files'); [void]$dtFolders.Columns.Add('Dates')
    $dtNames = New-Object System.Data.DataTable
    [void]$dtNames.Columns.Add('Pattern'); [void]$dtNames.Columns.Add('Folder')
    $dtSizes = New-Object System.Data.DataTable
    [void]$dtSizes.Columns.Add('Bigger than (MB)'); [void]$dtSizes.Columns.Add('Folder'); [void]$dtSizes.Columns.Add('Only these types (optional)')

    $oldExtra = @{}   # per-folder settings the editor does not show are kept when saving

    $load = {
        param($rulesPath)
        $r = Read-JsonSafe $rulesPath
        if ($null -eq $r -or -not $r.Extensions) { $r = Read-JsonSafe (Join-Path $AppFolder 'DeskOrgRules.json') }
        $c.txtSource.Text = if ($r.SourceFolder) { [string]$r.SourceFolder } else { 'Desktop' }
        $c.cmbUnknown.SelectedIndex = if ([string]$r.UnknownFileBehavior -eq 'Leave') { 1 } else { 0 }
        $c.cmbDated.SelectedIndex = switch ([string]$r.DatedFolders) { 'Month' { 1 } 'Year' { 2 } default { 0 } }
        $c.cmbDup.SelectedIndex = if ([string]$r.Duplicates -eq 'Skip') { 1 } else { 0 }
        $c.txtRecent.Text = if ($null -ne $r.SkipRecentMinutes) { [string]$r.SkipRecentMinutes } else { '1' }
        $c.txtSkip.Text = (@($r.SkipFiles | Where-Object { $_ }) -join "`r`n")
        $c.txtProt.Text = (@($r.ProtectedExtensions) -join ', ')

        $dtFolders.Rows.Clear(); $oldExtra.Clear()
        foreach ($e in @($r.ExtraFolders)) {
            if (-not $e -or -not $e.Path) { continue }
            $oldExtra[[string]$e.Path] = $e
            [void]$dtFolders.Rows.Add([string]$e.Path, $(if ($e.UnknownFileBehavior) { [string]$e.UnknownFileBehavior } else { 'Leave' }), $(if ($e.DatedFolders) { [string]$e.DatedFolders } else { 'None' }))
        }
        $dtNames.Rows.Clear()
        foreach ($n in @($r.NameRules)) { if ($n) { [void]$dtNames.Rows.Add([string]$n.Match, [string]$n.Folder) } }
        $dtSizes.Rows.Clear()
        foreach ($s in @($r.SizeRules)) { if ($s) { [void]$dtSizes.Rows.Add([string]$s.MinMB, [string]$s.Folder, (@($s.Extensions) -join ', ')) } }

        $c.chkOld.IsChecked = [bool]$r.OldFiles.Enabled
        $c.txtOldDays.Text = if ($r.OldFiles.Days) { [string]$r.OldFiles.Days } else { '90' }
        $c.txtOldFolder.Text = if ($r.OldFiles.Folder) { [string]$r.OldFiles.Folder } else { 'Old' }
        $c.chkQuiet.IsChecked = [bool]$r.QuietHours.Enabled
        $c.txtQuietFrom.Text = if ($r.QuietHours.From) { [string]$r.QuietHours.From } else { '09:00' }
        $c.txtQuietTo.Text = if ($r.QuietHours.To) { [string]$r.QuietHours.To } else { '18:00' }

        $dtExt.Rows.Clear()
        $rows = foreach ($p in $r.Extensions.PSObject.Properties) { [pscustomobject]@{ E = $p.Name; F = [string]$p.Value } }
        foreach ($row in ($rows | Sort-Object F, E)) { [void]$dtExt.Rows.Add($row.E, $row.F) }
    }
    & $load $RulesFile
    $c.grid.ItemsSource = $dtExt.DefaultView
    $c.gridFolders.ItemsSource = $dtFolders.DefaultView
    $c.gridNames.ItemsSource = $dtNames.DefaultView
    $c.gridSizes.ItemsSource = $dtSizes.DefaultView

    # Drag files onto the type table to add their types.
    $c.grid.Add_PreviewDragOver({
        param($s, $e)
        if ($e.Data.GetDataPresent([Windows.DataFormats]::FileDrop)) { $e.Effects = 'Copy' } else { $e.Effects = 'None' }
        $e.Handled = $true
    })
    $c.grid.Add_Drop({
        param($s, $e)
        $added = @()
        if ($e.Data.GetDataPresent([Windows.DataFormats]::FileDrop)) {
            foreach ($path in @($e.Data.GetData([Windows.DataFormats]::FileDrop))) {
                $ext = [IO.Path]::GetExtension([string]$path).ToLowerInvariant()
                if (-not $ext -or $ext -notmatch '^\.[a-z0-9_-]+$') { continue }
                $exists = $false
                foreach ($row in $dtExt.Rows) { if (([string]$row['Extension']).ToLowerInvariant() -eq $ext) { $exists = $true } }
                if (-not $exists -and ($added -notcontains $ext)) {
                    [void]$dtExt.Rows.Add($ext, ($ext.TrimStart('.').ToUpper() + ' Files'))
                    $added += $ext
                }
            }
        }
        $c.lblDrop.Text = if ($added.Count) { "Added: $($added -join ', '). Change the folder names in the table if you like, then press Save." } else { 'Those types are already in the table (or the files have no type).' }
        $e.Handled = $true
    }.GetNewClosure())

    $c.btnAddDownloads.Add_Click({
        foreach ($row in $dtFolders.Rows) { if ([string]$row['Folder'] -eq 'Downloads') { return } }
        [void]$dtFolders.Rows.Add('Downloads', 'Leave', 'None')
    }.GetNewClosure())
    $c.btnAddFolder.Add_Click({
        $fb = New-Object System.Windows.Forms.FolderBrowserDialog
        $fb.Description = 'Choose a folder for DeskOrg to tidy'
        $picked = Get-PickedPath $fb
        if ($picked) { [void]$dtFolders.Rows.Add($picked, 'Leave', 'None') }
    }.GetNewClosure())

    # Reads the editor, checks everything, and returns the rules object (or throws a plain message).
    $collect = {
        [void]$c.grid.CommitEdit([System.Windows.Controls.DataGridEditingUnit]::Row, $true)
        [void]$c.gridFolders.CommitEdit([System.Windows.Controls.DataGridEditingUnit]::Row, $true)
        [void]$c.gridNames.CommitEdit([System.Windows.Controls.DataGridEditingUnit]::Row, $true)
        [void]$c.gridSizes.CommitEdit([System.Windows.Controls.DataGridEditingUnit]::Row, $true)

        $badName = { param($n) ([string]::IsNullOrWhiteSpace($n) -or $n -match '[\\/:*?"<>|]' -or $n -in @('.', '..') -or [IO.Path]::IsPathRooted($n)) }
        $folderOk = { param($p) ($p -in @('Desktop', 'Downloads')) -or (Test-Path -LiteralPath ([Environment]::ExpandEnvironmentVariables($p)) -PathType Container) }

        $source = $c.txtSource.Text.Trim()
        if (-not $source) { throw 'Type the main folder to tidy (for example Desktop).' }
        if (-not (& $folderOk $source)) { throw "That folder does not exist:`n$source" }

        $extra = @()
        foreach ($row in $dtFolders.Rows) {
            $p = ([string]$row['Folder']).Trim()
            if (-not $p) { continue }
            if (-not (& $folderOk $p)) { throw "That folder does not exist:`n$p" }
            $u = ([string]$row['Unknown files']).Trim(); if (-not $u) { $u = 'Leave' }
            if ($u -ne 'Leave' -and (& $badName $u)) { throw "For $p, 'Unknown files' must be Leave or a simple folder name." }
            $dd = ([string]$row['Dates']).Trim(); if (-not $dd) { $dd = 'None' }
            if ($dd -notin @('None', 'Month', 'Year')) { throw "For $p, Dates must be None, Month or Year." }
            $entry = [ordered]@{ Path = $p; UnknownFileBehavior = $u; DatedFolders = $dd }
            if ($oldExtra.ContainsKey($p)) {
                if ($oldExtra[$p].Duplicates) { $entry['Duplicates'] = [string]$oldExtra[$p].Duplicates }
                if ($oldExtra[$p].Extensions) { $entry['Extensions'] = $oldExtra[$p].Extensions }
            }
            $extra += $entry
        }

        $recent = 0
        if (-not [int]::TryParse($c.txtRecent.Text.Trim(), [ref]$recent) -or $recent -lt 0 -or $recent -gt 1440) {
            throw 'Minutes must be a number from 0 to 1440.'
        }

        $tmp = [TimeSpan]::Zero
        $qf = $c.txtQuietFrom.Text.Trim(); $qt = $c.txtQuietTo.Text.Trim()
        if (-not [TimeSpan]::TryParse($qf, [ref]$tmp) -or -not [TimeSpan]::TryParse($qt, [ref]$tmp)) {
            throw 'Quiet hours must be times like 09:00 and 18:00.'
        }

        $oldDays = 90
        if (-not [int]::TryParse($c.txtOldDays.Text.Trim(), [ref]$oldDays) -or $oldDays -lt 1 -or $oldDays -gt 3650) {
            throw 'Old files: days must be a number from 1 to 3650.'
        }
        $oldFolder = $c.txtOldFolder.Text.Trim()
        if (& $badName $oldFolder) { throw 'Old files: choose a simple folder name (no \ / : * ? " < > |).' }

        $prot = @()
        foreach ($t in ($c.txtProt.Text -split '[,\s]+')) {
            $t = $t.Trim().ToLowerInvariant()
            if (-not $t) { continue }
            if (-not $t.StartsWith('.')) { $t = '.' + $t }
            if ($t -notmatch '^\.[a-z0-9_-]+$') { throw "Not a file type: $t" }
            $prot += $t
        }

        $map = [ordered]@{}
        foreach ($row in $dtExt.Rows) {
            $e = ([string]$row['Extension']).Trim().ToLowerInvariant()
            $f = ([string]$row['Folder']).Trim()
            if (-not $e -and -not $f) { continue }
            if (-not $e.StartsWith('.')) { $e = '.' + $e }
            if ($e -notmatch '^\.[a-z0-9_-]+$') { throw "Not a file type: $e" }
            if (& $badName $f) { throw "Choose a simple folder name for $e (no \ / : * ? `" < > |)." }
            if ($prot -contains $e) { throw "$e is in the never-move list, so it cannot also have a folder." }
            $map[$e] = $f
        }
        if ($map.Count -eq 0) { throw 'Add at least one file type.' }

        $names = @()
        foreach ($row in $dtNames.Rows) {
            $m = ([string]$row['Pattern']).Trim(); $f = ([string]$row['Folder']).Trim()
            if (-not $m -and -not $f) { continue }
            if (-not $m) { throw 'A name rule has a folder but no pattern.' }
            if (& $badName $f) { throw "Choose a simple folder name for the name rule '$m'." }
            $names += [ordered]@{ Match = $m; Folder = $f }
        }

        $sizes = @()
        foreach ($row in $dtSizes.Rows) {
            $mbText = ([string]$row['Bigger than (MB)']).Trim(); $f = ([string]$row['Folder']).Trim()
            if (-not $mbText -and -not $f) { continue }
            $mb = 0.0
            if (-not [double]::TryParse($mbText, [ref]$mb) -or $mb -le 0) { throw 'A size rule needs a size in MB above 0.' }
            if (& $badName $f) { throw "Choose a simple folder name for the $mbText MB size rule." }
            $types = @()
            foreach ($t in (([string]$row['Only these types (optional)']) -split '[,\s]+')) {
                $t = $t.Trim().ToLowerInvariant(); if (-not $t) { continue }
                if (-not $t.StartsWith('.')) { $t = '.' + $t }
                if ($t -notmatch '^\.[a-z0-9_-]+$') { throw "Not a file type: $t" }
                $types += $t
            }
            $sizes += [ordered]@{ MinMB = $mb; Folder = $f; Extensions = $types }
        }

        return [ordered]@{
            SourceFolder = $source
            UnknownFileBehavior = $(if ($c.cmbUnknown.SelectedIndex -eq 1) { 'Leave' } else { 'Other Files' })
            SkipRecentMinutes = $recent
            DatedFolders = @('None', 'Month', 'Year')[[Math]::Max(0, $c.cmbDated.SelectedIndex)]
            Duplicates = $(if ($c.cmbDup.SelectedIndex -eq 1) { 'Skip' } else { 'Rename' })
            SkipFiles = @(($c.txtSkip.Text -split "\r?\n") | ForEach-Object { $_.Trim() } | Where-Object { $_ })
            ExtraFolders = $extra
            NameRules = $names
            SizeRules = $sizes
            OldFiles = [ordered]@{ Enabled = [bool]$c.chkOld.IsChecked; Days = $oldDays; Folder = $oldFolder }
            QuietHours = [ordered]@{ Enabled = [bool]$c.chkQuiet.IsChecked; From = $qf; To = $qt }
            ProtectedExtensions = $prot
            Extensions = $map
        }
    }

    $c.btnReset.Add_Click({
        if (Confirm-Dialog 'Put every rule back to the DeskOrg defaults? (Nothing is saved until you press Save.)') { & $load (Join-Path $AppFolder 'DeskOrgRules.json') }
    }.GetNewClosure())
    $c.btnCancel.Add_Click({ $w.Close() }.GetNewClosure())

    $c.btnExport.Add_Click({
        try {
            $out = & $collect
            $dlg = New-Object Microsoft.Win32.SaveFileDialog
            $dlg.Filter = 'DeskOrg rules (*.json)|*.json'
            $dlg.FileName = 'DeskOrg rules.json'
            $picked = Get-PickedPath $dlg
            if ($picked) {
                ($out | ConvertTo-Json -Depth 8) | Set-Content -LiteralPath $picked -Encoding UTF8
                [void](Show-Dialog "Rules exported to:`n$picked")
            }
        }
        catch { [void](Show-Dialog $_.Exception.Message 'DeskOrg' -Warn) }
    }.GetNewClosure())

    $c.btnImport.Add_Click({
        try {
            $dlg = New-Object Microsoft.Win32.OpenFileDialog
            $dlg.Filter = 'DeskOrg rules (*.json)|*.json'
            $picked = Get-PickedPath $dlg
            if ($picked) {
                $r = Read-JsonSafe $picked
                if ($null -eq $r -or -not $r.Extensions -or -not $r.SourceFolder) { throw 'That file is not a DeskOrg rules file.' }
                & $load $picked
                [void](Show-Dialog 'Rules loaded into the editor. Press Save to use them.')
            }
        }
        catch { [void](Show-Dialog $_.Exception.Message 'DeskOrg' -Warn) }
    }.GetNewClosure())

    $c.btnSave.Add_Click({
        try {
            $out = & $collect
            if (Test-Path -LiteralPath $RulesFile) {
                Copy-Item -LiteralPath $RulesFile -Destination ($RulesFile + '.bak') -Force
            }
            ($out | ConvertTo-Json -Depth 8) | Set-Content -LiteralPath $RulesFile -Encoding UTF8
            Set-Status 'Rules saved.'
            $w.Close()
            [void](Show-Dialog 'Rules saved. They apply from the next run. The old rules are kept as DeskOrgRules.json.bak.')
        }
        catch {
            [void](Show-Dialog $_.Exception.Message 'DeskOrg' -Warn)
        }
    }.GetNewClosure())

    $script:RulesWindow = $w      # kept so automated tests can reach the editor
    $script:RulesControls = $c
    [void]$w.ShowDialog()
}

# ---------------- PAUSE / RESUME ----------------

function Test-Paused { return (Test-Path -LiteralPath $script:PauseFile) }

function Set-Paused {
    param([bool]$Paused)
    try {
        if ($Paused) { Set-Content -LiteralPath $script:PauseFile -Value 'paused' -Encoding ASCII }
        else { Remove-Item -LiteralPath $script:PauseFile -Force -ErrorAction SilentlyContinue }
    } catch { }
    if ($script:TrayPause) { $script:TrayPause.Text = if (Test-Paused) { T 'tray.resume' } else { T 'tray.pause' } }
    Set-Status $(if (Test-Paused) { 'Automatic tidying is paused.' } else { 'Automatic tidying is on.' })
}

# ---------------- FIRST RUN AND WHAT'S NEW ----------------

function Show-WhatsNew {
    $lines = @()
    foreach ($c in $script:Changes) {
        $lines += ("Version " + $c.Version)
        foreach ($i in $c.Items) { $lines += ("   - " + $i) }
        $lines += ''
    }
    [void](Show-Dialog (($lines -join "`n").Trim()) (T 'hist.whatsnew'))
}

function Show-FirstRun {
    $w = New-DarkWindow 'DeskOrg' 560 520
    $w.SizeToContent = 'Height'
    $w.ResizeMode = 'NoResize'
    $s = New-Stack
    $s.Margin = '26'
    $h = New-Text (T 'first.title') 22 $script:C.Teal -Display -Wrap
    $h.Margin = '0,0,0,10'
    [void]$s.Children.Add($h)
    $t = New-Text (T 'first.text') 13 $script:C.Text -Wrap
    $t.Margin = '0,0,0,12'
    [void]$s.Children.Add($t)

    $cbDesk = New-Object System.Windows.Controls.CheckBox
    $cbDesk.Content = T 'first.desktop'; $cbDesk.IsChecked = $true; $cbDesk.IsEnabled = $false
    $cbDesk.Foreground = $script:C.Text; $cbDesk.Margin = '0,0,0,6'
    [void]$s.Children.Add($cbDesk)
    $cbDl = New-Object System.Windows.Controls.CheckBox
    $cbDl.Content = T 'first.downloads'; $cbDl.IsChecked = $false
    $cbDl.Foreground = $script:C.Text; $cbDl.Margin = '0,0,0,14'
    [void]$s.Children.Add($cbDl)

    $lg = New-Text (T 'first.lang') 12 $script:C.Muted -Bold
    [void]$s.Children.Add($lg)
    $cmb = New-Object System.Windows.Controls.ComboBox
    foreach ($n in @('English', 'हिन्दी', 'ਪੰਜਾਬੀ')) { [void]$cmb.Items.Add($n) }
    $cmb.SelectedIndex = switch ($script:Lang) { 'hi' { 1 } 'pa' { 2 } default { 0 } }
    $cmb.Margin = '0,4,0,18'; $cmb.Padding = '6'
    [void]$s.Children.Add($cmb)

    $choice = @{ V = 'skip' }
    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Right'
    [void]$row.Children.Add((New-SmallButton (T 'first.skip') { $choice.V = 'skip'; $w.Close() }.GetNewClosure()))
    [void]$row.Children.Add((New-SmallButton (T 'first.preview') { $choice.V = 'preview'; $w.Close() }.GetNewClosure() -Primary))
    [void]$s.Children.Add($row)
    $w.Content = $s
    [void]$w.ShowDialog()

    # Save the choices.
    $lang = @('en', 'hi', 'pa')[[Math]::Max(0, $cmb.SelectedIndex)]
    if ($lang -ne $script:Lang) {
        $script:Lang = $lang; Update-Setting 'Language' $lang
        if ($script:Window) { Apply-Language }
    }
    if ($cbDl.IsChecked) {
        $r = Read-JsonSafe $RulesFile
        if ($r) {
            $has = $false
            foreach ($e in @($r.ExtraFolders)) { if ($e -and [string]$e.Path -eq 'Downloads') { $has = $true } }
            if (-not $has) {
                $list = @(@($r.ExtraFolders) | Where-Object { $_ }) + @([pscustomobject]@{ Path = 'Downloads'; UnknownFileBehavior = 'Leave'; DatedFolders = 'None' })
                $r | Add-Member -NotePropertyName ExtraFolders -NotePropertyValue $list -Force
                try { ($r | ConvertTo-Json -Depth 8) | Set-Content -LiteralPath $RulesFile -Encoding UTF8 } catch { }
            }
        }
    }
    Update-Setting 'FirstRunDone' $true
    Update-Setting 'LastSeenVersion' $script:AppVersion
    if ($choice.V -eq 'preview') { Show-PreviewWindow }
}

# ---------------- LANGUAGE ----------------

function Apply-Language {
    # Updates the sidebar and the current page after a language change.
    $labels = @{ Home = '01'; Organize = '02'; Automation = '03'; Settings = '04'; Activity = '05' }
    foreach ($k in $labels.Keys) {
        if ($script:NavButtons.ContainsKey($k)) { $script:NavButtons[$k].Content.Text = ($labels[$k] + '   ' + (T ('nav.' + $k))) }
    }
    if ($script:Tray) {
        $items = $script:Tray.ContextMenuStrip.Items
        $items[0].Text = T 'tray.open'; $items[1].Text = T 'tray.now'; $items[2].Text = T 'tray.undo'
        $script:TrayPause.Text = if (Test-Paused) { T 'tray.resume' } else { T 'tray.pause' }
        $items[$items.Count - 1].Text = T 'tray.exit'
        if ($script:TrayReport) { $script:TrayReport.Text = T 'rep.menu'; $script:TrayUpdate.Text = T 'upd.menu'; $script:TrayNews.Text = T 'hist.whatsnew' }
    }
    Navigate-To $script:CurrentPage
}

function Update-CurrentPage { Navigate-To $script:CurrentPage }

function Set-Language {
    param([string]$Code)
    $script:Lang = $Code
    Update-Setting 'Language' $Code
    Apply-Language
}

function Add-LanguageAndLookCards {
    param($Root)
    $card = New-Card (T 'set.lang') (T 'set.lang.d') $script:C.Purple
    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'
    foreach ($pair in @(@('en', 'English'), @('hi', 'हिन्दी'), @('pa', 'ਪੰਜਾਬੀ'))) {
        $code = $pair[0]
        $b = New-SmallButton $pair[1] { Set-Language $code }.GetNewClosure() -Primary:($script:Lang -eq $code)
        $b.Margin = '0,0,8,0'
        [void]$row.Children.Add($b)
    }
    [void]$card.Body.Children.Add($row)
    [void]$Root.Children.Add($card.Border)

    $look = New-Card (T 'set.look') (T 'set.look.d') $script:C.Blue
    $lab = New-Text (T 'set.size') 12 $script:C.Muted -Bold
    [void]$look.Body.Children.Add($lab)
    $row2 = New-Object System.Windows.Controls.StackPanel
    $row2.Orientation = 'Horizontal'
    $row2.Margin = '0,6,0,12'
    foreach ($pair in @(@(100, 'A'), @(115, 'A+'), @(130, 'A++'))) {
        $pct = $pair[0]
        $b = New-SmallButton $pair[1] { Set-TextScale $pct; Update-CurrentPage }.GetNewClosure() -Primary:([int]$script:Settings.TextScale -eq $pct)
        $b.Margin = '0,0,8,0'
        [void]$row2.Children.Add($b)
    }
    [void]$look.Body.Children.Add($row2)
    $cb = New-Object System.Windows.Controls.CheckBox
    $cb.Content = T 'set.contrast'
    $cb.Foreground = $script:C.Text
    $cb.IsChecked = [bool]$script:Settings.HighContrast
    $cb.Add_Click({ Update-Setting 'HighContrast' ([bool]$cb.IsChecked) }.GetNewClosure())
    [void]$look.Body.Children.Add($cb)
    [void]$Root.Children.Add($look.Border)
}

function Add-PrivacyCard {
    param($Root)
    $card = New-Card (T 'priv.title') (T 'priv.text') $script:C.Teal
    [void]$Root.Children.Add($card.Border)
}

# ---------------- TRAY ICON ----------------

function Show-ControlCenter {
    $script:Window.Visibility = 'Visible'
    if ($script:Window.WindowState -eq 'Minimized') { $script:Window.WindowState = 'Normal' }
    [void]$script:Window.Activate()
}

function Initialize-Tray {
    try {
        $icon = Join-Path $AppFolder 'DeskOrg.ico'
        $ni = New-Object System.Windows.Forms.NotifyIcon
        # The tray size of the icon (16 px at 100 %, 20 px at 125 %...), drawn on its own in DeskOrg.ico.
        $ni.Icon = if (Test-Path -LiteralPath $icon) { New-Object System.Drawing.Icon($icon, [System.Windows.Forms.SystemInformation]::SmallIconSize) } else { [System.Drawing.SystemIcons]::Application }
        $ni.Text = 'DeskOrg'
        $menu = New-Object System.Windows.Forms.ContextMenuStrip

        $open = $menu.Items.Add((T 'tray.open'))
        $open.Font = New-Object System.Drawing.Font($open.Font, [System.Drawing.FontStyle]::Bold)
        $open.Add_Click({ Show-ControlCenter })

        $now = $menu.Items.Add((T 'tray.now'))
        $now.Add_Click({ Invoke-OrganizeNow })

        $undo = $menu.Items.Add((T 'tray.undo'))
        $undo.Add_Click({ Show-ControlCenter; Invoke-UndoLast })

        [void]$menu.Items.Add('-')
        $script:TrayPause = $menu.Items.Add($(if (Test-Paused) { T 'tray.resume' } else { T 'tray.pause' }))
        $script:TrayPause.Add_Click({ Set-Paused (-not (Test-Paused)) })

        [void]$menu.Items.Add('-')
        $script:TrayReport = $menu.Items.Add((T 'rep.menu'))
        $script:TrayReport.Image = Get-WaBitmap
        $script:TrayReport.Add_Click({ Show-ControlCenter; Show-Report })
        $script:TrayUpdate = $menu.Items.Add((T 'upd.menu'))
        $script:TrayUpdate.Add_Click({ Show-ControlCenter; Start-UpdateCheck -Manual })
        $script:TrayNews = $menu.Items.Add((T 'hist.whatsnew'))
        $script:TrayNews.Add_Click({ Show-ControlCenter; Show-WhatsNew })

        [void]$menu.Items.Add('-')
        $quit = $menu.Items.Add((T 'tray.exit'))
        $quit.Add_Click({ $script:RealExit = $true; $script:Window.Close() })

        $ni.ContextMenuStrip = $menu
        $ni.Add_DoubleClick({ Show-ControlCenter })
        $ni.Visible = $true
        $script:Tray = $ni
        return $true
    }
    catch { return $false }
}

function Initialize-WindowBehaviour {
    # Closing the window with X hides it to the tray; Exit really quits.
    $trayOk = Initialize-Tray
    if (-not $trayOk) { $script:RealExit = $true }
    try {
        $ico = Join-Path $AppFolder 'DeskOrg.ico'
        if (Test-Path -LiteralPath $ico) {
            $script:Window.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create((New-Object Uri($ico)))
        }
    } catch { }
    $script:Window.Add_SourceInitialized({
        try {
            $h = (New-Object System.Windows.Interop.WindowInteropHelper($script:Window)).Handle
            [DeskOrgNative.AppId]::SetForWindow($h, $script:AppUserModelId, ((Join-Path $AppFolder 'DeskOrg.ico') + ',0'), $null, $null)
        } catch { }
    })
    if ([int]$script:Settings.TextScale -ne 100) { Set-TextScale ([int]$script:Settings.TextScale) }

    $script:Window.Add_Closing({
        param($sender, $e)
        if (-not $script:RealExit) {
            $e.Cancel = $true
            $script:Window.Visibility = 'Hidden'
            if (-not $script:TrayTipShown -and $script:Tray) {
                $script:TrayTipShown = $true
                $script:Tray.ShowBalloonTip(3000, 'DeskOrg is still running', 'Right-click the DeskOrg icon near the clock for options, or choose Exit to quit.', [System.Windows.Forms.ToolTipIcon]::Info)
            }
        }
    })
    $script:Window.Add_Closed({
        if ($script:Tray) { $script:Tray.Visible = $false; $script:Tray.Dispose() }
        if ($script:ShowTimer) { $script:ShowTimer.Stop() }
        try { $script:InstanceMutex.ReleaseMutex() } catch { }
    })

    # Keyboard shortcuts.
    $script:Window.Add_PreviewKeyDown({
        param($sender, $e)
        $mods = [System.Windows.Input.Keyboard]::Modifiers
        if ($env:DESKORG_CLICKTEST -and $null -ne $global:CTMods) { $mods = $global:CTMods }   # tests: Ctrl/Shift held by the test
        $ctrl = ($mods -band [System.Windows.Input.ModifierKeys]::Control) -ne 0
        $k = [string]$e.Key
        $shift = ($mods -band [System.Windows.Input.ModifierKeys]::Shift) -ne 0
        if ($k -eq 'F1' -and $shift) { Show-Report; $e.Handled = $true }
        elseif ($k -eq 'F1') { Open-FileSafely (Join-Path $AppFolder 'DeskOrg-Guide.html') 'the guide'; $e.Handled = $true }
        elseif ($ctrl -and $k -eq 'P') { Show-PreviewWindow; $e.Handled = $true }
        elseif ($ctrl -and $k -eq 'O') { Invoke-OrganizeNow; $e.Handled = $true }
        elseif ($ctrl -and $k -eq 'Z') { Invoke-UndoLast; $e.Handled = $true }
        elseif ($ctrl -and $k -eq 'D') { Show-DuplicateFinder; $e.Handled = $true }
        elseif ($ctrl -and $k -in @('D1', 'D2', 'D3', 'D4', 'D5')) {
            Navigate-To @('Home', 'Organize', 'Automation', 'Settings', 'Activity')[[int]$k.Substring(1) - 1]
            $e.Handled = $true
        }
    })

    # A second start of DeskOrg asks this window to come forward.
    $script:ShowTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:ShowTimer.Interval = [TimeSpan]::FromMilliseconds(700)
    $script:ShowTimer.Add_Tick({
        if ($script:ShowEvent -and $script:ShowEvent.WaitOne(0)) { Show-ControlCenter }
    })
    $script:ShowTimer.Start()

    # First start: welcome. After an update: what's new.
    $script:Window.Add_ContentRendered({
        if ($script:WelcomeDone) { return }
        $script:WelcomeDone = $true
        # Tests only: a script that presses every real button of the real windows.
        if ($env:DESKORG_CLICKTEST) { . $env:DESKORG_CLICKTEST }
        if (-not $script:Settings.FirstRunDone) { Show-FirstRun }
        elseif ([string]$script:Settings.LastSeenVersion -ne $script:AppVersion) {
            Show-WhatsNew
            Update-Setting 'LastSeenVersion' $script:AppVersion
        }
        Invoke-TestHooks
    })
    $script:Window.Add_SourceInitialized({ Fit-WindowToScreen })
}

# ---------------- SMALL SCREENS AND TEST PICTURES ----------------

function Get-TestScale { $k = 1.0; if ($env:DESKORG_TESTSCALE) { try { $k = [double]::Parse($env:DESKORG_TESTSCALE, [Globalization.CultureInfo]::InvariantCulture) } catch { } }; return $k }

function Get-WorkSize {
    # Usable screen size in WPF units (tests: DESKORG_TESTSCREEN + DESKORG_TESTSCALE stand for a smaller screen / larger text).
    $wa = [System.Windows.SystemParameters]::WorkArea
    $aw = $wa.Width; $ah = $wa.Height
    if ($env:DESKORG_TESTSCREEN -match '^(\d+)x(\d+)$') {
        $k = Get-TestScale
        $aw = [double]$Matches[1] / $k; $ah = ([double]$Matches[2] - 40) / $k   # 40 px taskbar
    }
    return @{ W = $aw; H = $ah; Area = $wa }
}

function Set-DialogFit {
    # A dialog never grows past the screen: its content scrolls instead.
    param($Win, $Content)
    $sv = New-Object System.Windows.Controls.ScrollViewer
    $sv.VerticalScrollBarVisibility = 'Auto'
    $sv.HorizontalScrollBarVisibility = 'Disabled'
    $sv.Content = $Content
    $ws = Get-WorkSize
    $Win.MaxHeight = $ws.H
    if ($Win.Width -gt $ws.W) { $Win.Width = $ws.W }
    $Win.Content = $sv
}

function Fit-WindowToScreen {
    # The window must fit the screen: 1366x768 laptops and 125 %/150 % Windows text sizes leave far less room.
    $ws = Get-WorkSize
    $wa = $ws.Area; $aw = $ws.W; $ah = $ws.H
    $win = $script:Window
    if ($win.MinWidth -gt $aw) { $win.MinWidth = [Math]::Max(600, $aw) }
    if ($win.MinHeight -gt $ah) { $win.MinHeight = [Math]::Max(420, $ah) }
    if ($win.Width -gt $aw) { $win.Width = $aw }
    if ($win.Height -gt $ah) { $win.Height = $ah }
    if (-not ($env:DESKORG_SHOT -or $env:DESKORG_DIALOGSHOT -or $env:DESKORG_CLICKTEST)) {
        $win.Left = $wa.Left + [Math]::Max(0, ($wa.Width - $win.Width) / 2)
        $win.Top = $wa.Top + [Math]::Max(0, ($wa.Height - $win.Height) / 2)
    }
}

function Save-VisualPicture {
    # Picture of one of DeskOrg's own windows (its content, drawn by WPF itself: never the screen).
    param($Win, [string]$Path)
    try {
        $k = Get-TestScale
        $root = $Win.Content
        if ($root -is [System.Windows.Controls.ScrollViewer] -and $root.Content -and -not $env:DESKORG_SHOTVIEW) { $root = $root.Content }
        $mg = $root.Margin
        $cw = [Math]::Max(1, $root.ActualWidth); $ch = [Math]::Max(1, $root.ActualHeight)
        $wd = $cw + $mg.Left + $mg.Right; $ht = $ch + $mg.Top + $mg.Bottom
        $dv = New-Object System.Windows.Media.DrawingVisual
        $dc = $dv.RenderOpen()
        $dc.DrawRectangle($Win.Background, $null, (New-Object System.Windows.Rect(0, 0, $wd, $ht)))
        $vb = New-Object System.Windows.Media.VisualBrush($root)
        $dc.DrawRectangle($vb, $null, (New-Object System.Windows.Rect($mg.Left, $mg.Top, $cw, $ch)))
        $dc.Close()
        $bmp = New-Object System.Windows.Media.Imaging.RenderTargetBitmap([int][Math]::Ceiling($wd * $k), [int][Math]::Ceiling($ht * $k), (96 * $k), (96 * $k), [System.Windows.Media.PixelFormats]::Pbgra32)
        $bmp.Render($dv)
        $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
        $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bmp))
        $fs = [IO.File]::Create($Path); $enc.Save($fs); $fs.Close()
    } catch { Write-Host ('picture failed: ' + $_.Exception.Message) }
}

function Register-DialogShot {
    # Tests only (DESKORG_DIALOGSHOT): picture of this window, optional button press, then it closes.
    param($Win, [scriptblock]$BeforeShot, [scriptblock]$Press)
    if (-not $env:DESKORG_DIALOGSHOT) { return }
    $script:ShotWin = $Win; $script:ShotBefore = $BeforeShot; $script:ShotPress = $Press
    $Win.Add_ContentRendered({
        $t = New-Object System.Windows.Threading.DispatcherTimer
        $t.Interval = [TimeSpan]::FromMilliseconds(700)
        $t.Add_Tick({
            $this.Stop()
            if ($script:ShotBefore) { & $script:ShotBefore }
            $script:ShotWin.UpdateLayout()
            Save-VisualPicture $script:ShotWin $env:DESKORG_DIALOGSHOT
            if ($script:ShotPress) { & $script:ShotPress }
            if ($script:ShotWin.IsVisible) { $script:ShotWin.Close() }
        })
        $t.Start()
    })
}

function Set-ClipText {
    # Puts text on the clipboard. Tests: written to DESKORG_DRYRUN instead (the owner's clipboard is left alone).
    param([string]$Text)
    if ($env:DESKORG_DRYRUN) { [IO.File]::AppendAllText($env:DESKORG_DRYRUN, "clipboard $($Text.Length) letters`r`n"); return }
    [System.Windows.Clipboard]::SetText($Text)
}

function Get-PickedPath {
    # Shows a Windows file or folder picker. Tests: DESKORG_PICK gives the answer instead ('cancel' = Cancel).
    param($Dialog)
    if ($env:DESKORG_PICK) {
        if ($env:DESKORG_PICK -eq 'cancel') { return $null }
        if ($Dialog -is [System.Windows.Forms.FolderBrowserDialog]) { $f = Join-Path $env:DESKORG_PICK 'Picked folder'; [void](New-Item -ItemType Directory -Force -Path $f); return $f }
        return (Join-Path $env:DESKORG_PICK 'DeskOrg rules.json')
    }
    if ($Dialog -is [System.Windows.Forms.FolderBrowserDialog]) { if ($Dialog.ShowDialog() -eq 'OK') { return $Dialog.SelectedPath }; return $null }
    if ($Dialog.ShowDialog()) { return $Dialog.FileName }
    return $null
}

function Start-Outside {
    # Starts another program (Explorer, Notepad, a file). Tests: written to DESKORG_DRYRUN instead.
    param([string]$File, [string]$Arguments = '')
    if ($env:DESKORG_DRYRUN) { [IO.File]::AppendAllText($env:DESKORG_DRYRUN, "start $File $Arguments`r`n"); return }
    if ($Arguments) { Start-Process -FilePath $File -ArgumentList $Arguments -ErrorAction Stop } else { Start-Process -FilePath $File -ErrorAction Stop }
}

function Open-Link {
    # Opens an address in the normal browser / WhatsApp / e-mail program (tests: written to DESKORG_DRYRUN instead).
    param([string]$Url, [string]$What = 'link')
    if ($env:DESKORG_DRYRUN) { [IO.File]::AppendAllText($env:DESKORG_DRYRUN, "$What $Url`r`n"); return $true }
    try { Start-Process $Url; return $true } catch { return $false }
}

function Test-Busy { return [bool]($script:JobProc -and -not $script:JobProc.HasExited) }

# ---------------- WHATSAPP LOGO ----------------

$script:WaFile = Join-Path $AppFolder 'wa-green.png'

function New-WaImage {
    param([int]$Size = 18)
    if (-not (Test-Path -LiteralPath $script:WaFile)) { return $null }
    try {
        $bi = New-Object System.Windows.Media.Imaging.BitmapImage
        $bi.BeginInit(); $bi.UriSource = [Uri]::new($script:WaFile); $bi.CacheOption = 'OnLoad'; $bi.EndInit(); $bi.Freeze()
        $img = New-Object System.Windows.Controls.Image
        $img.Source = $bi; $img.Width = $Size; $img.Height = $Size; $img.Margin = '0,0,8,0'; $img.VerticalAlignment = 'Center'
        [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($img, 'HighQuality')
        return $img
    } catch { return $null }
}

function Get-WaBitmap {
    # Small WhatsApp logo for the tray menu (Windows Forms).
    if ($script:WaBmp) { return $script:WaBmp }
    try {
        if (Test-Path -LiteralPath $script:WaFile) {
            $src = [System.Drawing.Image]::FromStream((New-Object IO.MemoryStream(, [IO.File]::ReadAllBytes($script:WaFile))))
            $script:WaBmp = New-Object System.Drawing.Bitmap($src, 16, 16)
        }
    } catch { }
    return $script:WaBmp
}

function New-DialogButton {
    param([string]$Text, [switch]$Primary, [switch]$Wa)
    $b = New-Object System.Windows.Controls.Button
    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'
    if ($Wa) { $img = New-WaImage 18; if ($img) { [void]$row.Children.Add($img) } }
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = $Text; $tb.VerticalAlignment = 'Center'
    [void]$row.Children.Add($tb)
    $b.Content = $row
    $b.Padding = '16,8'
    $b.Margin = '0,0,8,0'
    $b.MinWidth = 84
    Set-DeskOrgButtonStyle -Button $b -NormalBackground $(if ($Primary) { '#123A35' } else { $script:C.Panel2 }) -NormalBorder $(if ($Primary) { $script:C.Teal } else { $script:C.Border })
    return $b
}

function New-DarkBox {
    param([switch]$Multi, [int]$Height = 0, [switch]$ReadOnly)
    $tb = New-Object System.Windows.Controls.TextBox
    $tb.Background = $script:C.Panel2
    $tb.Foreground = $script:C.Text
    $tb.BorderBrush = $script:C.Border
    $tb.CaretBrush = $script:C.Teal
    $tb.Padding = '8,6'
    $tb.FontSize = 13
    if ($Multi) { $tb.AcceptsReturn = $true; $tb.TextWrapping = 'Wrap'; $tb.VerticalScrollBarVisibility = 'Auto' }
    if ($Height -gt 0) { $tb.Height = $Height }
    if ($ReadOnly) { $tb.IsReadOnly = $true; $tb.Background = $script:C.Panel; $tb.Foreground = $script:C.Muted; $tb.FontSize = 12 }
    return $tb
}

# ---------------- REPORT A PROBLEM (owner rule 2) ----------------
# The user writes what went wrong; DeskOrg shows the exact text and opens WhatsApp or the e-mail program.
# The user presses Send there. Never any file names, paths or contents: only DeskOrg's version and Windows.

$script:Contact = @{ Name = 'Nivesh Sahayak (Love Rai)'; WhatsApp = '918054009300'; Email = 'loveraimfd@gmail.com' }

function Get-ReportText {
    param([string]$What, [string]$Who)
    $os = ''
    try { $o = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop; $os = "$($o.Caption) (build $($o.BuildNumber), $($o.OSArchitecture))" } catch { $os = [Environment]::OSVersion.VersionString }
    $lines = @("Problem report: DeskOrg $($script:AppVersion)", "Windows: $os", "Language: $($script:Lang)", "Date: $((Get-Date).ToString('dd MMM yyyy HH:mm'))")
    if ($Who) { $lines += "From: $Who" }
    $lines += ''
    $lines += 'What happened:'
    $lines += $(if ($What) { $What } else { '(not written yet)' })
    return ($lines -join "`r`n")
}

function Show-Report {
    $w = New-DarkWindow 'DeskOrg | Report a problem' 620 640
    $w.SizeToContent = 'Height'
    $w.ResizeMode = 'NoResize'
    $s = New-Stack
    $s.Margin = '22'
    $h = New-Text (T 'rep.menu') 20 $script:C.Teal -Display
    [void]$s.Children.Add($h)
    $to = New-Text ("To: " + $script:Contact.Name + "`nWhatsApp +91 80540 09300   ·   E-mail " + $script:Contact.Email) 12 $script:C.Muted -Wrap
    $to.Margin = '0,6,0,14'
    [void]$s.Children.Add($to)
    $l1 = New-Text 'What went wrong? What did you do just before?' 13 $script:C.Text -Bold
    $l1.Margin = '0,0,0,4'
    [void]$s.Children.Add($l1)
    $tx = New-DarkBox -Multi -Height 96
    [void]$s.Children.Add($tx)
    $l2 = New-Text 'Your name and phone (optional, so we can reply)' 13 $script:C.Text -Bold
    $l2.Margin = '0,12,0,4'
    [void]$s.Children.Add($l2)
    $nm = New-DarkBox
    [void]$s.Children.Add($nm)
    $l3 = New-Text 'This is exactly what will be sent. You press Send in WhatsApp or in your e-mail:' 12 $script:C.Muted -Wrap
    $l3.Margin = '0,12,0,4'
    [void]$s.Children.Add($l3)
    $pv = New-DarkBox -Multi -Height 120 -ReadOnly
    [void]$s.Children.Add($pv)
    $note = New-Text 'Only the text above is sent: no files, no file names, nothing from your folders.' 11 $script:C.Muted -Wrap
    $note.Margin = '0,6,0,16'
    [void]$s.Children.Add($note)

    $row = New-Object System.Windows.Controls.WrapPanel
    $bw = New-DialogButton 'Send on WhatsApp' -Primary -Wa
    $be = New-DialogButton 'Send by e-mail'
    $bc = New-DialogButton 'Copy'
    $bx = New-DialogButton 'Close'
    $bx.IsCancel = $true
    foreach ($b in @($bw, $be, $bc, $bx)) { $b.Margin = '0,0,8,8'; [void]$row.Children.Add($b) }
    [void]$s.Children.Add($row)
    Set-DialogFit $w $s

    $script:Rep = @{ Text = $tx; Name = $nm; Prev = $pv; Copy = $bc; Win = $w }
    $upd = { $r = $script:Rep; $r.Prev.Text = Get-ReportText $r.Text.Text.Trim() $r.Name.Text.Trim() }
    $tx.Add_TextChanged($upd); $nm.Add_TextChanged($upd); & $upd

    $bw.Add_Click({
        $q = [Uri]::EscapeDataString($script:Rep.Prev.Text)
        $app = $false
        try { $app = [bool](Get-Item -LiteralPath 'Registry::HKEY_CLASSES_ROOT\whatsapp' -ErrorAction Stop) } catch { }
        $u = $(if ($app) { "whatsapp://send?phone=$($script:Contact.WhatsApp)&text=$q" } else { "https://wa.me/$($script:Contact.WhatsApp)?text=$q" })
        if (-not (Open-Link $u 'whatsapp')) { [void](Show-Dialog 'WhatsApp could not be opened. Press Copy and paste the text in WhatsApp to +91 80540 09300.' 'DeskOrg' -Warn) }
    })
    $be.Add_Click({
        $u = 'mailto:' + $script:Contact.Email + '?subject=' + [Uri]::EscapeDataString('Problem in DeskOrg ' + $script:AppVersion) + '&body=' + [Uri]::EscapeDataString($script:Rep.Prev.Text)
        if (-not (Open-Link $u 'mail')) {
            try { Set-ClipText $script:Rep.Prev.Text } catch { }
            [void](Show-Dialog ("No e-mail program is set up on this PC. The report is copied: paste it in an e-mail to " + $script:Contact.Email + '.') 'DeskOrg')
        }
    })
    $bc.Add_Click({ try { Set-ClipText $script:Rep.Prev.Text; $script:Rep.Copy.Content.Children[$script:Rep.Copy.Content.Children.Count - 1].Text = 'Copied' } catch { } })
    $script:RepButtons = @{ wa = $bw; mail = $be; copy = $bc }
    Register-DialogShot $w { $script:Rep.Text.Text = 'Sample: the preview list stayed empty after I pressed Preview first.' } {
        foreach ($p in ([string]$env:DESKORG_PRESS -split ',')) { if ($script:RepButtons[$p]) { $script:RepButtons[$p].RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Button]::ClickEvent))) } }
    }
    $tx.Focus() | Out-Null
    [void]$w.ShowDialog()
}

# ---------------- CHECK FOR A NEW VERSION (owner rule 10) ----------------
# Quietly once a day, a minute after start, never while DeskOrg is working. If newer: Download / Later / Skip this version.
# DeskOrg never installs anything by itself. A failed quiet check says nothing; only a manual check says "Could not check right now".

$script:UpdateStateFile = Join-Path $DataFolder 'update-check.json'

function Get-UpdateState {
    $st = @{ last = ''; skip = '' }
    $j = Read-JsonSafe $script:UpdateStateFile
    if ($j) { $st.last = [string]$j.last; $st.skip = [string]$j.skip }
    return $st
}

function Save-UpdateState {
    param($St)
    try { [IO.File]::WriteAllText($script:UpdateStateFile, ($St | ConvertTo-Json)) } catch { }
}

function Read-UpdateInfo {
    # Turns the version file text into an object, or throws when it is not a usable version file.
    param([string]$Text)
    $j = $Text | ConvertFrom-Json
    $v = [string]$j.version
    if ($v -notmatch '^\d+(\.\d+){1,3}$') { throw 'not a version file' }
    $dl = [string]$j.download
    if (-not $dl) { $dl = [string]$j.url }
    $notes = @()
    foreach ($n in @($j.notes)) { if ($n) { $notes += [string]$n } }
    return [pscustomobject]@{ Version = $v; Date = [string]$j.date; Notes = $notes; Download = $dl }
}

function Start-UpdateCheck {
    param([switch]$Manual)
    $st = Get-UpdateState
    if (-not $Manual -and $st.last -eq (Get-Date).ToString('yyyy-MM-dd')) { return }   # once a day
    if ($script:UpdTask) { if ($Manual) { $script:UpdManual = $true }; return }        # one check at a time
    $script:UpdManual = [bool]$Manual
    try {
        if ($script:UpdateUrl -notmatch '^https?://') {
            # Tests: a local version file.
            $txt = [IO.File]::ReadAllText($script:UpdateUrl)
            Complete-UpdateCheck $txt $null
            return
        }
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $wc = New-Object System.Net.WebClient
        $wc.Encoding = [Text.Encoding]::UTF8
        $wc.Headers['User-Agent'] = 'DeskOrg/' + $script:AppVersion
        $script:UpdClient = $wc
        $script:UpdTask = $wc.DownloadStringTaskAsync($script:UpdateUrl)
        if ($Manual) { Set-Status 'Checking for a new version...' }
        $script:UpdPoll = New-Object System.Windows.Threading.DispatcherTimer
        $script:UpdPoll.Interval = [TimeSpan]::FromMilliseconds(500)
        $script:UpdTries = 0
        $script:UpdPoll.Add_Tick({
            $script:UpdTries++
            $task = $script:UpdTask
            if (-not $task.IsCompleted -and $script:UpdTries -lt 40) { return }
            $script:UpdPoll.Stop()
            $txt = $null; $err = 'no answer'
            if ($task.IsCompleted -and -not $task.IsFaulted -and -not $task.IsCanceled) { $txt = $task.Result; $err = $null }
            elseif ($task.Exception) { $err = $task.Exception.GetBaseException().Message }
            try { $script:UpdClient.CancelAsync(); $script:UpdClient.Dispose() } catch { }
            $script:UpdTask = $null
            Complete-UpdateCheck $txt $err
        })
        $script:UpdPoll.Start()
    }
    catch { $script:UpdTask = $null; Complete-UpdateCheck $null $_.Exception.Message }
}

function Complete-UpdateCheck {
    param([string]$Text, [string]$Err)
    $manual = $script:UpdManual
    $script:UpdManual = $false
    $info = $null
    if ($Text -and -not $Err) { try { $info = Read-UpdateInfo $Text } catch { $Err = $_.Exception.Message } }
    if (-not $info) {
        if ($manual) { [void](Show-Dialog 'Could not check right now. Check your internet connection and try again later.' 'DeskOrg') }
        Set-Status 'DeskOrg is ready.'
        return
    }
    $st = Get-UpdateState
    $st.last = (Get-Date).ToString('yyyy-MM-dd')
    Save-UpdateState $st
    $newer = $false
    try { $newer = ([version]$info.Version -gt [version]$script:AppVersion) } catch { }
    if (-not $newer) {
        if ($manual) { [void](Show-Dialog ("You have the newest version ($($script:AppVersion)).") 'DeskOrg') }
        Set-Status 'DeskOrg is ready.'
        return
    }
    if (-not $manual -and $st.skip -eq $info.Version) { return }   # the user chose "Skip this version"
    Show-UpdateDialog $info
}

function Show-UpdateDialog {
    param($Info)
    $w = New-DarkWindow 'DeskOrg | New version' 560 420
    $w.SizeToContent = 'Height'
    $w.ResizeMode = 'NoResize'
    $s = New-Stack
    $s.Margin = '22'
    [void]$s.Children.Add((New-Text ("Version $($Info.Version) is available") 20 $script:C.Teal -Display -Wrap))
    $sub = New-Text ("You have version $($script:AppVersion)" + $(if ($Info.Date) { ". New version from $($Info.Date)." } else { '.' })) 12 $script:C.Muted -Wrap
    $sub.Margin = '0,6,0,12'
    [void]$s.Children.Add($sub)
    $notes = New-DarkBox -Multi -Height 150 -ReadOnly
    $notes.Foreground = $script:C.Text
    $notes.Text = $(if ($Info.Notes.Count) { ($Info.Notes | ForEach-Object { [string][char]0x2022 + ' ' + $_ }) -join "`r`n" } else { 'No notes.' })
    [void]$s.Children.Add($notes)
    $hint = New-Text 'Download opens the download page in your browser. Run the new Setup when you are ready: your rules and history stay.' 11 $script:C.Muted -Wrap
    $hint.Margin = '0,8,0,16'
    [void]$s.Children.Add($hint)
    $row = New-Object System.Windows.Controls.WrapPanel
    $bd = New-DialogButton 'Download' -Primary
    $bl = New-DialogButton 'Later'
    $bs = New-DialogButton 'Skip this version'
    $bl.IsCancel = $true
    foreach ($b in @($bd, $bl, $bs)) { $b.Margin = '0,0,8,8'; [void]$row.Children.Add($b) }
    [void]$s.Children.Add($row)
    Set-DialogFit $w $s
    $script:UpdChoice = @{ V = 'later'; Win = $w }
    $bd.Add_Click({ $script:UpdChoice.V = 'download'; $script:UpdChoice.Win.Close() })
    $bl.Add_Click({ $script:UpdChoice.V = 'later'; $script:UpdChoice.Win.Close() })
    $bs.Add_Click({ $script:UpdChoice.V = 'skip'; $script:UpdChoice.Win.Close() })
    Register-DialogShot $w $null { if ($env:DESKORG_PRESS) { $script:UpdChoice.V = $env:DESKORG_PRESS } }
    [void]$w.ShowDialog()

    $choice = $script:UpdChoice.V
    if ($env:DESKORG_DRYRUN) { [IO.File]::AppendAllText($env:DESKORG_DRYRUN, "update $($Info.Version): $choice`r`n") }
    switch ($choice) {
        'download' {
            if ($Info.Download -match '^https://') { [void](Open-Link $Info.Download 'download') }
            $script:UpdateInfo = $Info
        }
        'skip' {
            $st = Get-UpdateState; $st.skip = $Info.Version; Save-UpdateState $st
            $script:UpdateInfo = $null
        }
        default { $script:UpdateInfo = $Info }   # Later: a small note stays at the top of the pages until DeskOrg closes
    }
    if ($script:CurrentPage) { Navigate-To $script:CurrentPage }
}

function Start-QuietUpdateTimer {
    $script:UpdTimer = New-Object System.Windows.Threading.DispatcherTimer
    $ms = 60000
    if ($env:DESKORG_UPDATEMS) { $ms = [int]$env:DESKORG_UPDATEMS }
    $script:UpdTimer.Interval = [TimeSpan]::FromMilliseconds($ms)
    $script:UpdTimer.Add_Tick({
        if (Test-Busy) { return }   # never while DeskOrg works: try again on the next tick
        $script:UpdTimer.Interval = [TimeSpan]::FromHours(1)   # stays quiet; the once-a-day rule decides
        Start-UpdateCheck
    })
    if (-not $env:DESKORG_SHOT -or $env:DESKORG_UPDATEMS) { $script:UpdTimer.Start() }
}

function Add-UpdateBanner {
    # After "Later": a calm reminder at the top of the pages.
    if ($null -eq $script:UpdateInfo -or $null -eq $script:PageHost) { return }
    $b = New-Object System.Windows.Controls.Border
    $b.Background = '#10332E'
    $b.BorderBrush = $script:C.Teal
    $b.BorderThickness = '1'
    $b.CornerRadius = '12'
    $b.Padding = '14,10'
    $b.Margin = '0,0,12,14'
    $s = New-Stack
    [void]$s.Children.Add((New-Text ("DeskOrg $($script:UpdateInfo.Version) is available.") 12 $script:C.Teal -Bold))
    $btn = New-SmallButton 'Download' { if ($script:UpdateInfo.Download -match '^https://') { [void](Open-Link $script:UpdateInfo.Download 'download') } } -Primary
    $btn.HorizontalAlignment = 'Left'
    $btn.Margin = '0,8,0,0'
    [void]$s.Children.Add($btn)
    $b.Child = $s
    $script:PageHost.Children.Insert(0, $b)
}

# ---------------- SPONSOR CARDS (owner rule 7: they keep DeskOrg free) ----------------
# List: https://share.groupchaton.com/promos.json (same list as the Nivesh Sahayak websites). Entries marked own or family
# are skipped; india = true only on India time; only https links. List and pictures are kept in %LOCALAPPDATA%\DeskOrg\promos
# (refreshed at most once a day), so the card also shows offline; nothing kept = no card. Nothing is sent about the user.
# One card, at the bottom of the pages of the main window only; never in dialogs, never while DeskOrg works.

$script:PromoDir = Join-Path $DataFolder 'promos'
$script:PromoUrl = $(if ($env:DESKORG_PROMOS) { $env:DESKORG_PROMOS } else { 'https://share.groupchaton.com/promos.json' })
$script:CardList = @()
$script:CardIdx = -1

function Get-PicName {
    param([string]$Url)
    $h = [BitConverter]::ToString((New-Object Security.Cryptography.SHA1Managed).ComputeHash([Text.Encoding]::UTF8.GetBytes($Url))).Replace('-', '').Substring(0, 16)
    return "pic-$h.png"
}

function Get-PromoCards {
    $f = Join-Path $script:PromoDir 'promos.json'
    if (-not (Test-Path -LiteralPath $f)) { return @() }
    try { $j = [IO.File]::ReadAllText($f, [Text.Encoding]::UTF8) | ConvertFrom-Json } catch { return @() }
    $india = ([TimeZoneInfo]::Local.Id -eq 'India Standard Time') -or ($env:DESKORG_INDIA -eq '1')
    $out = @()
    foreach ($p in @($j.promos)) {
        if (-not $p -or $p.own -or $p.family -or -not $p.href -or -not $p.title) { continue }
        if ($p.india -and -not $india) { continue }
        if ([string]$p.href -notmatch '^https://') { continue }
        $pics = @()
        foreach ($u in @($p.imgs)) { if ($u) { $pf = Join-Path $script:PromoDir (Get-PicName ([string]$u)); if (Test-Path -LiteralPath $pf) { $pics += $pf } } }
        $out += [pscustomobject]@{ Title = [string]$p.title; Line = [string]$p.line; Cta = [string]$p.cta; Small = [string]$p.small; Href = [string]$p.href; Pics = $pics }
    }
    return $out
}

function Start-PromoRefresh {
    # Background download of the list and its pictures (once a day). Pictures (WebP/JPG) become PNG with Windows' own codecs.
    try { New-Item -ItemType Directory -Force -Path $script:PromoDir | Out-Null } catch { return }
    $stamp = Join-Path $script:PromoDir 'promos.json'
    if ((Test-Path -LiteralPath $stamp) -and ((Get-Date) - (Get-Item -LiteralPath $stamp).LastWriteTime).TotalHours -lt 20 -and -not $env:DESKORG_PROMOS) { return }
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript({
        param($url, $dir, $ver)
        try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }
        Add-Type -AssemblyName PresentationCore, WindowsBase
        $wc = New-Object Net.WebClient
        $wc.Encoding = [Text.Encoding]::UTF8
        $wc.Headers['User-Agent'] = 'DeskOrg/' + $ver
        if ($url -match '^https?://') { $txt = $wc.DownloadString($url) } else { $txt = [IO.File]::ReadAllText($url) }
        $j = $txt | ConvertFrom-Json
        if (-not $j.promos) { return 'bad list' }
        [IO.File]::WriteAllText((Join-Path $dir 'promos.json'), $txt, (New-Object Text.UTF8Encoding $false))
        foreach ($p in @($j.promos)) {
            if ($p.own -or $p.family) { continue }
            foreach ($u in @($p.imgs)) {
                if (-not $u -or $u -notmatch '^https://') { continue }
                $h = [BitConverter]::ToString((New-Object Security.Cryptography.SHA1Managed).ComputeHash([Text.Encoding]::UTF8.GetBytes($u))).Replace('-', '').Substring(0, 16)
                $out = Join-Path $dir "pic-$h.png"
                if (Test-Path $out) { continue }
                try {
                    $bytes = $wc.DownloadData($u)
                    if ($bytes.Length -gt 3MB) { continue }
                    $ms = New-Object IO.MemoryStream(, $bytes)
                    $dec = [Windows.Media.Imaging.BitmapDecoder]::Create($ms, 'None', 'OnLoad')
                    $fr = $dec.Frames[0]
                    $k = [Math]::Min(1.0, 360.0 / [Math]::Max(1, $fr.PixelWidth))
                    $sc = New-Object Windows.Media.Imaging.TransformedBitmap($fr, (New-Object Windows.Media.ScaleTransform($k, $k)))
                    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
                    $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($sc))
                    $fs = [IO.File]::Create($out + '.part'); $enc.Save($fs); $fs.Close()
                    Move-Item -LiteralPath ($out + '.part') -Destination $out -Force
                } catch { }
            }
        }
        return 'ok'
    }).AddArgument($script:PromoUrl).AddArgument($script:PromoDir).AddArgument($script:AppVersion)
    $script:PromoJob = @{ PS = $ps; H = $ps.BeginInvoke() }
    $script:PromoPoll = New-Object System.Windows.Threading.DispatcherTimer
    $script:PromoPoll.Interval = [TimeSpan]::FromSeconds(1)
    $script:PromoTicks = 0
    $script:PromoPoll.Add_Tick({
        $script:PromoTicks++
        if (-not $script:PromoJob.H.IsCompleted -and $script:PromoTicks -lt 120) { return }
        $script:PromoPoll.Stop()
        try { $script:PromoJob.PS.Dispose() } catch { }
        $had = $script:CardList.Count
        $script:CardList = @(Get-PromoCards | Sort-Object { Get-Random })
        if (-not $had -and $script:CardList.Count -and $script:CurrentPage) { Add-SponsorCard }   # first list arrived: show it now
    })
    $script:PromoPoll.Start()
}

function Show-CardItem {
    $u = $script:CardUi
    if (-not $u -or -not $script:CardList.Count) { return }
    $script:CardIdx = ($script:CardIdx + 1) % $script:CardList.Count
    $it = $script:CardList[$script:CardIdx]
    $u.Pic.Source = $null
    if ($it.Pics.Count) {
        try {
            $pf = $it.Pics[(Get-Random -Maximum $it.Pics.Count)]
            $bi = New-Object System.Windows.Media.Imaging.BitmapImage
            $bi.BeginInit(); $bi.StreamSource = New-Object IO.MemoryStream(, [IO.File]::ReadAllBytes($pf)); $bi.CacheOption = 'OnLoad'; $bi.EndInit(); $bi.Freeze()
            $u.Pic.Source = $bi
        } catch { }
    }
    $u.PicBox.Visibility = $(if ($u.Pic.Source) { 'Visible' } else { 'Collapsed' })
    $u.Title.Text = $it.Title
    $u.Line.Text = $it.Line + $(if ($it.Small) { '  (' + $it.Small + ')' } else { '' })
    $u.Cta.Text = $(if ($it.Cta) { $it.Cta } else { 'Open' }) + '  ' + [string][char]0x203A
    $u.Href = $it.Href
    $script:CardShownAt = Get-Date
}

function New-SponsorCard {
    $b = New-Object System.Windows.Controls.Border
    $b.Background = $script:C.Panel
    $b.BorderBrush = $script:C.Border
    $b.BorderThickness = '1'
    $b.CornerRadius = '12'
    $b.Padding = '10'
    $b.Margin = '0,4,12,14'
    $b.Cursor = [System.Windows.Input.Cursors]::Hand
    $g = New-Object System.Windows.Controls.Grid
    foreach ($wdt in @('Auto', '*')) { $cd = New-Object System.Windows.Controls.ColumnDefinition; $cd.Width = $wdt; [void]$g.ColumnDefinitions.Add($cd) }

    $picBox = New-Object System.Windows.Controls.Border
    $picBox.Width = 120; $picBox.Height = 64; $picBox.CornerRadius = '8'; $picBox.Margin = '0,0,12,0'; $picBox.ClipToBounds = $true
    $picBox.Background = $script:C.Panel2; $picBox.VerticalAlignment = 'Top'
    $pic = New-Object System.Windows.Controls.Image
    $pic.Stretch = 'Uniform'
    [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($pic, 'HighQuality')
    $picBox.Child = $pic
    [System.Windows.Controls.Grid]::SetColumn($picBox, 0)
    [void]$g.Children.Add($picBox)

    $txt = New-Stack
    [System.Windows.Controls.Grid]::SetColumn($txt, 1)
    $top = New-Object System.Windows.Controls.DockPanel
    $tag = New-Text (T 'card.tag') 9 $script:C.Muted -Bold
    $tag.Margin = '8,1,0,0'
    [System.Windows.Controls.DockPanel]::SetDock($tag, 'Right')
    [void]$top.Children.Add($tag)
    $title = New-Text '' 13 $script:C.Text -Bold
    $title.TextTrimming = 'CharacterEllipsis'
    [void]$top.Children.Add($title)
    [void]$txt.Children.Add($top)
    $line = New-Text '' 11 $script:C.Muted
    $line.TextTrimming = 'CharacterEllipsis'; $line.Margin = '0,3,0,0'
    [void]$txt.Children.Add($line)
    $bottom = New-Object System.Windows.Controls.DockPanel
    $bottom.Margin = '0,5,0,0'
    $promo = New-Object System.Windows.Controls.TextBlock
    $promo.FontSize = 10
    $promo.Foreground = $script:C.Muted
    $promo.Margin = '10,0,0,0'
    $lk = New-Object System.Windows.Documents.Hyperlink
    [void]$lk.Inlines.Add((New-Object System.Windows.Documents.Run((T 'about.sponsor'))))
    $lk.Foreground = $script:C.Teal
    $lk.Add_Click({ [void](Open-Link 'https://promo.niveshsahayak.in/' 'promote'); $script:PromoClick = $true })
    [void]$promo.Inlines.Add($lk)
    [System.Windows.Controls.DockPanel]::SetDock($promo, 'Right')
    [void]$bottom.Children.Add($promo)
    $cta = New-Text '' 11 $script:C.Teal -Bold
    $cta.TextTrimming = 'CharacterEllipsis'
    [void]$bottom.Children.Add($cta)
    [void]$txt.Children.Add($bottom)
    [void]$g.Children.Add($txt)
    $b.Child = $g

    $b.Add_MouseLeftButtonUp({
        if ($script:PromoClick) { $script:PromoClick = $false; return }
        if ($script:CardUi.Href -match '^https://') { [void](Open-Link $script:CardUi.Href 'card') }
    })
    $m = New-Object System.Windows.Controls.ContextMenu
    $mi1 = New-Object System.Windows.Controls.MenuItem; $mi1.Header = T 'card.hide'
    $mi1.Add_Click({ Set-SponsorHidden $true })
    $mi2 = New-Object System.Windows.Controls.MenuItem; $mi2.Header = T 'about.sponsor'
    $mi2.Add_Click({ [void](Open-Link 'https://promo.niveshsahayak.in/' 'promote') })
    [void]$m.Items.Add($mi1); [void]$m.Items.Add($mi2)
    $b.ContextMenu = $m
    $b.ToolTip = 'Sponsored. Right-click to hide sponsor cards.'

    $script:CardUi = @{ Pic = $pic; PicBox = $picBox; Title = $title; Line = $line; Cta = $cta; Href = '' }
    $script:CardBorder = $b

    $rt = New-Object System.Windows.Threading.DispatcherTimer
    $rt.Interval = [TimeSpan]::FromMilliseconds($(if ($env:DESKORG_CARDMS) { [int]$env:DESKORG_CARDMS } else { 300000 }))
    $rt.Add_Tick({
        if (-not (Test-Busy) -and $script:CardBorder.IsVisible -and $script:Window.IsActive) { Show-CardItem }
    })
    $rt.Start()
    $script:CardTimer = $rt
    Show-CardItem
}

function Add-SponsorCard {
    # Called after every page is drawn: the card goes at the very bottom of the page, below the work.
    if ($script:Settings.HideSponsor -or -not $script:CardList.Count -or $null -eq $script:PageHost) { return }
    if ($env:DESKORG_SHOT -and -not $env:DESKORG_PROMOS) { return }   # guide pictures: no live adverts in them
    if (-not $script:CardBorder) { New-SponsorCard }
    $parent = $script:CardBorder.Parent
    if ($parent) { [void]$parent.Children.Remove($script:CardBorder) }
    $script:CardBorder.Visibility = $(if (Test-Busy) { 'Collapsed' } else { 'Visible' })
    [void]$script:PageHost.Children.Add($script:CardBorder)
}

function Set-SponsorHidden {
    param([bool]$Hide)
    Update-Setting 'HideSponsor' $Hide
    if ($Hide -and $script:CardBorder) {
        $parent = $script:CardBorder.Parent
        if ($parent) { [void]$parent.Children.Remove($script:CardBorder) }
    }
    if ($script:CurrentPage) { Navigate-To $script:CurrentPage }
}

# ---------------- ABOUT (Settings page) ----------------

function Add-AboutCard {
    param($Root)
    $card = New-Card (T 'about.title') ("Version $($script:AppVersion)   ·   Designed & Developed by: Nivesh Sahayak   ·   niveshsahayak.in") $script:C.Teal
    Add-Action $card (T 'upd.menu') (T 'upd.menu.d') { Start-UpdateCheck -Manual } $script:C.Teal
    $rb = New-ActionButton -Title (T 'rep.menu') -Description (T 'rep.menu.d') -Action { Show-Report }
    $img = New-WaImage 20
    if ($img) {
        $old = $rb.Content; $rb.Content = $null
        $row = New-Object System.Windows.Controls.DockPanel
        [System.Windows.Controls.DockPanel]::SetDock($img, 'Left')
        $img.VerticalAlignment = 'Top'; $img.Margin = '0,1,10,0'
        [void]$row.Children.Add($img); [void]$row.Children.Add($old)
        $rb.Content = $row
    }
    [void]$card.Body.Children.Add($rb)
    Add-Action $card (T 'hist.whatsnew') "See what changed in each version." { Show-WhatsNew } $script:C.Teal
    Add-Action $card (T 'about.sponsor') (T 'about.sponsor.d') { [void](Open-Link 'https://promo.niveshsahayak.in/' 'promote') } $script:C.Teal
    $cb = New-Object System.Windows.Controls.CheckBox
    $cb.Content = T 'about.cards'
    $cb.Foreground = $script:C.Text
    $cb.Margin = '2,6,0,4'
    $cb.IsChecked = -not [bool]$script:Settings.HideSponsor
    $cb.Add_Click({ Set-SponsorHidden (-not [bool]$this.IsChecked) })
    [void]$card.Body.Children.Add($cb)
    $pv = New-Text (T 'priv.text') 11 $script:C.Muted -Wrap
    $pv.Margin = '2,8,0,0'
    [void]$card.Body.Children.Add($pv)
    [void]$Root.Children.Add($card.Border)
}

# ---------------- TEST HOOKS ----------------

function Invoke-TestHooks {
    if ($env:DESKORG_PAGE) { Navigate-To $env:DESKORG_PAGE }
    switch ($env:DESKORG_OPEN) {
        'report' { Show-Report }
        'news' { Show-WhatsNew }
        'update' { Start-UpdateCheck -Manual }
        'quiet' { Start-UpdateCheck }
    }
    if ($env:DESKORG_SCROLL -and $script:PageScroll) { $script:Window.UpdateLayout(); $script:PageScroll.ScrollToEnd() }
    if ($env:DESKORG_SHOT) {
        $t = New-Object System.Windows.Threading.DispatcherTimer
        $t.Interval = [TimeSpan]::FromMilliseconds($(if ($env:DESKORG_SHOTWAIT) { [int]$env:DESKORG_SHOTWAIT } else { 2500 }))
        $t.Add_Tick({
            $this.Stop()
            Save-VisualPicture $script:Window $env:DESKORG_SHOT
            $script:RealExit = $true
            $script:Window.Close()
        })
        $t.Start()
    }
    elseif ($env:DESKORG_OPEN) { $script:RealExit = $true; $script:Window.Close() }
}


# SIG # Begin signature block
# MIIeUQYJKoZIhvcNAQcCoIIeQjCCHj4CAQExDzANBglghkgBZQMEAgEFADB5Bgor
# BgEEAYI3AgEEoGswaTA0BgorBgEEAYI3AgEeMCYCAwEAAAQQH8w7YFlLCE63JNLG
# KX7zUQIBAAIBAAIBAAIBAAIBADAxMA0GCWCGSAFlAwQCAQUABCCAKcwWDf6lzdOy
# ry2rTRLUGp0MVXfBc159Kv6Oub+sTKCCF9QwggSWMIIC/qADAgECAhBnkhO6lC+U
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
# BAGCNwIBCzEOMAwGCisGAQQBgjcCARUwLwYJKoZIhvcNAQkEMSIEIOEvRHQ/Vgo/
# z4pTSVV/lFF0/ecSb0hAHPP883UZg1c5MA0GCSqGSIb3DQEBAQUABIIBgGjmxPhg
# 21A8FyswgpjYZ2ir/1U6mrZQhQ5xWEkGI7X/vVHrQmav1na2QL5I34QaTFET3Tyq
# wDN40AHu2Jpq6NhTi8k8b7F+oS7/mbMbX8lyb2XEbA1KFkPOmijP+C6H6vkwnNrO
# NP0K5/d8c7QLFAFpuPZ0P3re9nFi3ZpQ9XFhjOhdgsOxQRXlc2Qjud9fvLV6Gs8T
# udaUkF+0VC6CzdqKclBznnvULGIaChSq/ZJCIIHH30T/cldruLj5SfOeY/Bz72w3
# WxVgggtrgnlN/9HDFCzqUmomydvLSGhdzXSX4VC89f1kCZdfHBA9LRFaCgDL9TUy
# YeNxeRqG1HS4AMYY5bnCMdSkLXD8c+Au7oAl1LcVIKAnFrrBSOFYrPKBBXElMNdD
# fvSRwKeQzckLxO2m39mtAgqQJC1nEvo8Qas7oKdOofiWEoLw2O+bqWXAEppznnSd
# EBa/JPFdD/gfYtSvRzOXIRmLVgGS7wyeQRMiUbr9oRlGjnNdyp8/TP8M2aGCAyYw
# ggMiBgkqhkiG9w0BCQYxggMTMIIDDwIBATB9MGkxCzAJBgNVBAYTAlVTMRcwFQYD
# VQQKEw5EaWdpQ2VydCwgSW5jLjFBMD8GA1UEAxM4RGlnaUNlcnQgVHJ1c3RlZCBH
# NCBUaW1lU3RhbXBpbmcgUlNBNDA5NiBTSEEyNTYgMjAyNSBDQTECEAhP3DNPfkVO
# 28MPj/mSGDUwDQYJYIZIAWUDBAIBBQCgaTAYBgkqhkiG9w0BCQMxCwYJKoZIhvcN
# AQcBMBwGCSqGSIb3DQEJBTEPFw0yNjEyMjMxMjI1MThaMC8GCSqGSIb3DQEJBDEi
# BCAnk58Wp1Oe/wBRmI7URC0NUzouxtMPk5ZFl3b+WpxzHzANBgkqhkiG9w0BAQEF
# AASCAgA6p9JUT1Qxi7EOBv0TaRcRKvUyVD9UCXBqi/gKyNR3DbODWeHu6MPceUWr
# dLgbrxnU+njrM3fKjAdC8cw4x2cJpBgq7lyLAWYj9K+mp52CwEc0TIeBCkgon2Lt
# PPPj5qFjkZhY3lDKN+aMS4s9hx8dsgfxRHuSXPo309zsKRZS0H1DcyRIYODATGbo
# gaZcquQYaHfG3wO2Yw1R6wehwG1HjmpZHmtNIcPJPcg2OxtyzWmYXilI+497SU3r
# KINC3itg6W10MQ4y3kXyEFOjPKY+v/oXFo3aanYUBLInsJPTptPL9qDcl9D7AIN4
# 4E+9wshAPnGxM7EGzxusvbWlWYppEWc6SNRJQ5+amqszA8OsXmhc5wOITuM/UmVg
# 8yhhqvZPF5e8S2oHdl7+nnbhn7MlK2IVVQtHrPmO4pE+N4iMimkVTQtNu7cFHNrx
# EFRGaJMOiWWmDGuCJ/zbuH422OyOP8L9IBtA+m9pky1WxySKwEDR9ZwUR+d6bBGQ
# QsvlED7Ix7lGeM8I5+AGz/U8IVqMwDlBjfAeVVT6AoNIRg9cGIKID++thmMtE6wg
# tpZvV/AS8ZNGfQh+a2HmmZfOaHfOuO5M4muQUCA851BsaPi8JTLmyonMDkTHZusl
# GI8UboYOX5JMF9imywo6I55It4+Y/V2t1ElTBqh8Nmj9O0s2eg==
# SIG # End signature block
