# Installer from start to finish on this PC: silent install into a folder with Cyrillic letters, start,
# update over a running copy, removal and a search for leftovers.
# It really installs and removes Glowrim, so run it on a test machine only.
# pwsh windows/installer/test.ps1 -Setup <Glowrim-0.2.0-Setup.exe> -Zip <Glowrim-0.2.0-Portable.zip> -Out <folder>
param([string]$Setup, [string]$Zip, [string]$Out)
$ErrorActionPreference = 'Stop'
$Setup = (Resolve-Path -LiteralPath $Setup).ProviderPath
$Zip = (Resolve-Path -LiteralPath $Zip).ProviderPath
[void](New-Item -ItemType Directory -Force -Path $Out)
$Out = (Resolve-Path -LiteralPath $Out).ProviderPath
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Drawing, System.Windows.Forms
Add-Type -TypeDefinition @'
using System; using System.Diagnostics; using System.Runtime.InteropServices; using System.Text;
public static class Win {
    delegate bool Proc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(Proc p, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr h, Proc p, IntPtr l);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsWindow(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsWindowEnabled(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsHungAppWindow(IntPtr h);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr SendMessageTimeoutW(IntPtr h, uint m, IntPtr w, StringBuilder l, uint f, uint ms, out IntPtr r);
    [DllImport("user32.dll")] static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
    static string Text(IntPtr h) { IntPtr r; var s = new StringBuilder(300); SendMessageTimeoutW(h, 13, new IntPtr(300), s, 2, 1000, out r); return s.ToString(); }
    // A visible window of this process with this class and title.
    public static IntPtr Top(int process, string name, string title) {
        IntPtr found = IntPtr.Zero;
        EnumWindows(delegate(IntPtr h, IntPtr l) {
            uint pid; GetWindowThreadProcessId(h, out pid);
            var s = new StringBuilder(64); GetClassNameW(h, s, 64);
            if (pid != process || !IsWindowVisible(h) || s.ToString() != name || Text(h) != title) return true;
            found = h; return false;
        }, IntPtr.Zero);
        return found;
    }
    // Clicks the button with this text. The click also moves the focus there, as with a mouse: a bare WM_COMMAND leaves it
    // on the first tab, and a radio button that gets the focus back after a dialog counts that as a click.
    public static bool Press(IntPtr window, string text) {
        IntPtr found = IntPtr.Zero;
        EnumChildWindows(window, delegate(IntPtr h, IntPtr l) {
            if (!IsWindowVisible(h) || Text(h) != text) return true;
            found = h; return false;
        }, IntPtr.Zero);
        return window != IntPtr.Zero && found != IntPtr.Zero && PostMessageW(found, 0xF5, IntPtr.Zero, IntPtr.Zero);
    }
    // The cross in the title, or a button of a task dialog by its number.
    public static void Close(IntPtr h) { PostMessageW(h, 0x10, IntPtr.Zero, IntPtr.Zero); }
    public static void Click(IntPtr h, int button) { PostMessageW(h, 0x466, new IntPtr(button), IntPtr.Zero); }
    [StructLayout(LayoutKind.Sequential)] public struct Box { public int L, T, R, B; }
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out Box b);
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr dc, uint f);
    static string Plain(string s) { return s.Replace("&", "").Replace(">", "").Trim(); }
    static IntPtr Button(IntPtr window, string text) {
        IntPtr found = IntPtr.Zero;
        EnumChildWindows(window, delegate(IntPtr h, IntPtr l) {
            if (!IsWindowVisible(h) || !IsWindowEnabled(h) || Plain(Text(h)) != text) return true;
            found = h; return false;
        }, IntPtr.Zero);
        return found;
    }
    // The visible window of Setup or of the uninstaller with this button. Both run as a copy with a name of its own.
    // The desktop of the server has other questions with an OK button.
    public static IntPtr Asks(string button) {
        IntPtr found = IntPtr.Zero;
        EnumWindows(delegate(IntPtr h, IntPtr l) {
            uint pid; GetWindowThreadProcessId(h, out pid);
            if (!IsWindowVisible(h) || !IsWindowEnabled(h) || Button(h, button) == IntPtr.Zero) return true;
            string name; try { name = Process.GetProcessById((int)pid).ProcessName; } catch (ArgumentException) { return true; }
            if (!name.StartsWith("Glowrim-") && !name.StartsWith("unins") && !name.StartsWith("_")) return true;
            found = h; return false;
        }, IntPtr.Zero);
        return found;
    }
    public static void Push(IntPtr window, string button) { PostMessageW(Button(window, button), 0xF5, IntPtr.Zero, IntPtr.Zero); }
    // Every visible window with a title: its process and what it shows.
    public static string Seen() {
        var s = new StringBuilder();
        EnumWindows(delegate(IntPtr h, IntPtr l) {
            if (!IsWindowVisible(h) || Text(h) == "") return true;
            uint pid; GetWindowThreadProcessId(h, out pid);
            string name; try { name = Process.GetProcessById((int)pid).ProcessName; } catch (ArgumentException) { name = "gone"; }
            s.Append(name + ": " + State(h) + "; "); return true;
        }, IntPtr.Zero);
        return s.ToString();
    }
    // What is left of a window, for the note of a failed check.
    public static string State(IntPtr h) {
        if (!IsWindow(h)) return "the window is destroyed";
        var s = new StringBuilder("visible " + IsWindowVisible(h) + ", enabled " + IsWindowEnabled(h) + ", hung " + IsHungAppWindow(h) + ", title '" + Text(h) + "', shows:");
        EnumChildWindows(h, delegate(IntPtr c, IntPtr l) { if (IsWindowVisible(c)) s.Append(" [" + Text(c) + "]"); return true; }, IntPtr.Zero);
        return s.ToString();
    }
}
'@
$run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$uninstall = 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{6E0B2C1A-93D7-4C55-9A3E-5D0F1B7C4A28}_is1'
$settings = "$env:LOCALAPPDATA\Glowrim"
$link = "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Glowrim.lnk"
$script:bad = 0; $rows = @()
function Check([string]$name, [bool]$ok, [string]$note = '') {
    if (-not $ok) { $script:bad++ }
    $script:rows += "| $name | $(if ($ok) { 'OK' } else { '**FAILED**' }) | $note |"
    "$(if ($ok) { 'OK    ' } else { 'FAILED' }) $name $note"
}
function Start-And-Wait([string]$exe, [string]$arguments, [int]$seconds = 120) {
    $p = Start-Process -FilePath $exe -ArgumentList $arguments -PassThru
    [void]$p.Handle
    if (-not $p.WaitForExit($seconds * 1000)) { $p.Kill($true); return -999 }
    $p.ExitCode
}
# The handle is closed at once: an open one would keep the mutex alive and fool the installer.
function MutexExists {
    $m = $null
    $found = [Threading.Mutex]::TryOpenExisting('Local\Glowrim', [ref]$m)
    if ($m) { $m.Dispose() }
    $found
}
function Running { @(Get-Process Glowrim -ErrorAction SilentlyContinue) }
function Until([scriptblock]$what, [int]$seconds = 15) {
    $end = (Get-Date).AddSeconds($seconds)
    do { if (& $what) { return $true }; Start-Sleep -Milliseconds 200 } while ((Get-Date) -lt $end)
    $false
}
function Save-Picture([IntPtr]$window, [string]$file) {
    $b = [Win+Box]::new(); [void][Win]::GetWindowRect($window, [ref]$b)
    $image = [Drawing.Bitmap]::new($b.R - $b.L, $b.B - $b.T); $g = [Drawing.Graphics]::FromImage($image)
    try { $dc = $g.GetHdc(); [void][Win]::PrintWindow($window, $dc, 2); $g.ReleaseHdc($dc) } finally { $g.Dispose() }
    $image.Save($file); $image.Dispose()
}
# Goes through the windows of Setup or of the uninstaller as a person does, a picture of each one.
function Walk([string]$name, [string[]]$buttons) {
    $n = 0
    foreach ($button in $buttons) {
        $n++
        if (-not (Until { ($script:form = [Win]::Asks($button)) -ne [IntPtr]::Zero } 15)) {
            $s = [Windows.Forms.SystemInformation]::VirtualScreen
            $image = [Drawing.Bitmap]::new($s.Width, $s.Height); $g = [Drawing.Graphics]::FromImage($image)
            try { $g.CopyFromScreen($s.Location, [Drawing.Point]::Empty, $s.Size); $image.Save("$Out\$name-screen.png") } finally { $g.Dispose(); $image.Dispose() }
            return "no window with the button '$button', step $n. On the screen: $([Win]::Seen())"
        }
        Start-Sleep -Milliseconds 700
        Save-Picture $script:form "$Out\$name-$n.png"
        [Win]::Push($script:form, $button)
        # The next window may have the same button.
        Start-Sleep -Milliseconds 700
    }
}
function Autostart { (Get-ItemProperty $run -ErrorAction SilentlyContinue).Glowrim }
function Log([string]$name) { "/LOG=`"$Out\$name.log`"" }
$silent = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART'

if ((Running).Count -or (Test-Path $settings) -or (Test-Path "HKCU:\$uninstall")) { throw 'Glowrim is already on this PC. The test would damage it.' }

$dir = "$env:LOCALAPPDATA\Programs\Гирлянда проверка"
$exe = "$dir\Glowrim.exe"
try {
    $code = Start-And-Wait $Setup "$silent /DIR=`"$dir`" $(Log 'install')"
    Check 'Silent install into a folder with Cyrillic letters and a space' ($code -eq 0 -and (Test-Path -LiteralPath $exe)) "exit code $code"
    Check 'Nothing in HKLM, entry in HKCU' ((Test-Path "HKCU:\$uninstall") -and -not (Test-Path "HKLM:\$uninstall"))
    Check 'Licenses are installed' (@('LICENSE', 'NOTICE', 'LICENSE-ART.md', 'COMMERCIAL.md', 'TRADEMARKS.md' | Where-Object { -not (Test-Path -LiteralPath "$dir\license\$_") }).Count -eq 0)
    Check 'Start menu shortcut' (Test-Path -LiteralPath $link)
    Check 'Autostart is off after installation' ($null -eq (Autostart))
    Check 'A first silent install does not start Glowrim' ((Running).Count -eq 0)

    $first = Start-Process -FilePath $exe -PassThru
    [void]$first.Handle
    Check 'Glowrim starts from that folder' (Until { -not $first.HasExited -and (MutexExists) })
    Start-Sleep 2

    # Settings and autostart that a user would have. The installer must not touch them on update.
    [void](New-Item -ItemType Directory -Force $settings)
    [IO.File]::WriteAllText("$settings\settings.broken-9.json", 'настройки')
    # A fresh Windows may have no Run key at all.
    if (-not (Test-Path $run)) { [void](New-Item $run -Force) }
    Set-ItemProperty $run Glowrim "`"$exe`" --background"
    $code = Start-And-Wait $Setup "$silent $(Log 'update')"
    Check 'Update over a running copy' ($code -eq 0) "exit code $code"
    Check 'The old process exited by itself, so its tray icon is gone too' ($first.WaitForExit(5000) -and $first.ExitCode -eq 0)
    Check 'The update kept the folder' ((Get-ItemProperty "HKCU:\$uninstall").InstallLocation.TrimEnd('\') -eq $dir)
    Check 'After the update Glowrim runs again' (Until { @(Running | Where-Object Path -eq $exe).Count -eq 1 })
    Check 'The update kept settings and autostart' ([IO.File]::ReadAllText("$settings\settings.broken-9.json") -eq 'настройки' -and (Autostart) -eq "`"$exe`" --background")

    $code = Start-And-Wait "$dir\unins000.exe" "$silent $(Log 'remove')"
    Check 'Removal closes the running copy' ($code -eq 0 -and (Until { (Running).Count -eq 0 })) "exit code $code"
    Check 'Folder, shortcut and entry are gone' (Until { -not (Test-Path -LiteralPath $dir) -and -not (Test-Path -LiteralPath $link) -and -not (Test-Path "HKCU:\$uninstall") })
    Check 'Autostart entry is gone' ($null -eq (Autostart))
    Check 'Silent removal keeps the settings' (Test-Path "$settings\settings.broken-9.json")

    # Default folder, someone else's autostart entry, settings deleted on request.
    $code = Start-And-Wait $Setup "$silent $(Log 'install-default')"
    $default = "$env:LOCALAPPDATA\Programs\Glowrim"
    Check 'Install into the default folder without administrator rights' ($code -eq 0 -and (Test-Path "$default\Glowrim.exe")) "exit code $code"
    Set-ItemProperty $run Glowrim '"C:\Portable\Glowrim.exe" --background'
    $code = Start-And-Wait "$default\unins000.exe" "$silent /DELETESETTINGS $(Log 'remove-settings')"
    Check 'Settings are deleted on request' ($code -eq 0 -and (Until { -not (Test-Path $settings) })) "exit code $code"
    Check 'Autostart of a copy in another folder is kept' ((Autostart) -eq '"C:\Portable\Glowrim.exe" --background')
    Check 'Default folder is gone' (Until { -not (Test-Path $default) })

    # Windows itself names the buttons of the questions during removal, here in English in both languages.
    # The same by hand, in both languages: every window of Setup and of the removal, Glowrim running at the end of Setup.
    foreach ($way in @(@{n='ru'; setup='Далее', 'Установить', 'Завершить'; remove='Yes', 'No', 'OK'; keeps=$true},
                       @{n='en'; setup='Next', 'Install', 'Finish'; remove='Yes', 'Yes', 'OK'; keeps=$false})) {
        $wizard = Start-Process -FilePath $Setup -ArgumentList "/LANG=$($way.n) /NORESTART $(Log "wizard-$($way.n)")" -PassThru
        [void]$wizard.Handle
        $why = Walk "wizard-$($way.n)" $way.setup
        Check "Setup by hand, $($way.n)" (-not $why -and $wizard.WaitForExit(20000) -and $wizard.ExitCode -eq 0 -and (Test-Path "$default\Glowrim.exe")) $why
        Check "Glowrim starts from the last page, $($way.n)" (Until { (Running).Count -eq 1 -and (MutexExists) })
        if ($why) { Get-Process Glowrim-* | Stop-Process -Force; continue }
        [void](New-Item -ItemType Directory -Force $settings)
        [IO.File]::WriteAllText("$settings\settings.broken-9.json", 'настройки')
        $away = Start-Process -FilePath "$default\unins000.exe" -ArgumentList (Log "wizard-remove-$($way.n)") -PassThru
        $why = Walk "remove-$($way.n)" $way.remove
        Check "Removal by hand, $($way.n)" (-not $why -and (Until { (Running).Count -eq 0 -and -not (Test-Path $default) })) $why
        Check "The answer about the settings is obeyed, $($way.n)" ((Test-Path "$settings\settings.broken-9.json") -eq $way.keeps)
    }
    Remove-Item -LiteralPath $settings -Recurse -Force -ErrorAction SilentlyContinue

    $portable = "$Out\Без установки"
    Expand-Archive -LiteralPath $Zip -DestinationPath $portable
    $p = Start-Process -FilePath "$portable\Glowrim.exe" -PassThru
    Check 'Portable ZIP starts' (Until { -not $p.HasExited -and (MutexExists) })
    Start-Sleep 2

    # "Check for updates" from the settings window to the answer, with the real GitHub. The answer is closed by its
    # button, then by the cross, and each time the settings window must stay and the button must work again.
    function Open-About {
        [void](Start-And-Wait "$portable\Glowrim.exe" '--settings' 15)
        [void](Until { ($script:window = [Win]::Top($p.Id, 'Glowrim.Window', 'Glowrim Settings')) -ne [IntPtr]::Zero })
        Until { [Win]::Press($script:window, 'About') }
    }
    $about = Open-About
    foreach ($way in 'button', 'cross', 'button again') {
        $pressed = Until { [Win]::Press($script:window, 'Check for updates') }
        # Up to a minute without a network, see win/update_net.cpp.
        $answered = $pressed -and (Until { ($script:answer = [Win]::Top($p.Id, '#32770', 'Glowrim')) -ne [IntPtr]::Zero } 60)
        $text = ''
        if ($answered) {
            Start-Sleep 1
            $all = [Windows.Automation.AutomationElement]::FromHandle($script:answer).FindAll('Descendants', [Windows.Automation.Condition]::TrueCondition)
            $text = @($all | ForEach-Object { $_.Current.Name } | Where-Object { $_ } | Select-Object -Unique) -join ' / '
            # OK is 1. Next to a link button there is "not now", it is 2.
            if ($way -eq 'cross') { [Win]::Close($script:answer) }
            else { [Win]::Click($script:answer, $(if ($text -match 'You have the latest version') { 1 } else { 2 })) }
        }
        # GitHub limits requests from shared addresses. Then the failure window with its link is the right answer.
        Check "Check for updates, closed by the $way" ($about -and $pressed -and $text -match "You have the latest version|Version available|Couldn't check for updates.*Open GitHub") "button pressed: $pressed. $text"
        Check "The answer closes by the $way" ($answered -and (Until { [Win]::Top($p.Id, '#32770', 'Glowrim') -eq [IntPtr]::Zero }))
        Start-Sleep 1
        $state = [Win]::State($script:window)
        $stays = $state -match '\[Check for updates\]'
        Check "The settings window stays after the $way" $stays $(if (-not $stays) { $state })
        # The next way of closing gets a fresh window, so one failure does not hide the others.
        if (-not $stays) { $about = Open-About }
    }
    $code = Start-And-Wait "$portable\Glowrim.exe" '--exit' 15
    Check 'Portable copy exits' ($code -eq 0 -and $p.WaitForExit(5000)) "exit code $code"
} finally {
    # This machine had no Glowrim before the test, so everything left belongs to the test.
    Running | Stop-Process -Force
    Get-Process Glowrim-*, unins*, _unins*, _iu* -ErrorAction SilentlyContinue | Stop-Process -Force
    foreach ($d in $dir, "$env:LOCALAPPDATA\Programs\Glowrim") { if (Test-Path -LiteralPath "$d\unins000.exe") { [void](Start-And-Wait "$d\unins000.exe" $silent) } }
    Remove-ItemProperty $run Glowrim -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $settings, "$Out\Без установки" -Recurse -Force -ErrorAction SilentlyContinue
    @('### Installer', '', '| Check | Result | Note |', '|---|---|---|') + $rows | Set-Content "$Out/installer.md" -Encoding utf8
}
if ($bad) { "Failed: $bad"; exit 1 }
exit 0
