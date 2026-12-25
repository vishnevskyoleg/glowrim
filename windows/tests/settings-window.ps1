# The settings window, the first start window and the battery hint: pictures, names for screen readers, keyboard, values.
# powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File settings-window.ps1 -Exe <Glowrim.exe> -Out <folder>
# Needs a Windows desktop of 1920 x 1080 for the pictures at 150%. Uses its own profile. About a minute.
# -Runner: only for GitHub Actions, switches the screen to 1920 x 1080 (needs Desk.cs next to this file).
# Changes the text size and the app theme of the current user for a moment and puts them back.
param([Parameter(Mandatory)][string]$Exe, [Parameter(Mandatory)][string]$Out, [switch]$Runner)
$ErrorActionPreference = 'Stop'
$Exe = (Resolve-Path -LiteralPath $Exe).ProviderPath
[void](New-Item -ItemType Directory -Force -Path $Out)
$Out = (Resolve-Path -LiteralPath $Out).ProviderPath
Add-Type -AssemblyName System.Windows.Forms, System.Drawing, UIAutomationClient, UIAutomationTypes, WindowsBase
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System; using System.Drawing; using System.Runtime.InteropServices; using System.Text;
public static class Ui {
    delegate bool Proc(IntPtr h, IntPtr l);
    [StructLayout(LayoutKind.Sequential)] public struct Box { public int L, T, R, B; }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowW(string c, string t);
    [DllImport("user32.dll")] static extern bool EnumWindows(Proc p, IntPtr l);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out Box b);
    [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr h, IntPtr dc, uint f);
    [DllImport("user32.dll")] public static extern IntPtr GetDlgItem(IntPtr h, int id);
    [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeoutW(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint ms, out IntPtr r);
    [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr c);
    [DllImport("user32.dll")] public static extern uint GetGuiResources(IntPtr p, uint f);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern void keybd_event(byte k, byte s, uint f, UIntPtr e);
    public static void Key(byte k) { keybd_event(k, 0, 0, UIntPtr.Zero); keybd_event(k, 0, 2, UIntPtr.Zero); }
    public static IntPtr Window(int pid) {
        IntPtr found = IntPtr.Zero;
        EnumWindows(delegate(IntPtr h, IntPtr l) {
            uint p; GetWindowThreadProcessId(h, out p);
            StringBuilder s = new StringBuilder(64); GetClassNameW(h, s, 64);
            if (p != pid || !IsWindowVisible(h) || s.ToString() != "Glowrim.Window") return true;
            found = h; return false;
        }, IntPtr.Zero);
        return found;
    }
    public static int[] Size(IntPtr h) { Box b; GetWindowRect(h, out b); return new int[] { b.R - b.L, b.B - b.T }; }
    public static void Picture(IntPtr h, string file) {
        int[] s = Size(h);
        using (Bitmap b = new Bitmap(s[0], s[1])) {
            using (Graphics g = Graphics.FromImage(b)) { IntPtr dc = g.GetHdc(); PrintWindow(h, dc, 2); g.ReleaseHdc(dc); }
            b.Save(file);
        }
    }
}
'@
if ($Runner) { Add-Type -Path (Join-Path $PSScriptRoot 'Desk.cs') -ReferencedAssemblies System.Drawing, System.Windows.Forms; [void][Desk]::SetMode(1920, 1080); Start-Sleep -Seconds 1 }
[void][Ui]::SetThreadDpiAwarenessContext([IntPtr](-4))
$A = [Windows.Automation.AutomationElement]; $T = [Windows.Automation.ControlType]
$folder = Join-Path $Out 'profile'; [void](New-Item -ItemType Directory -Force -Path $folder)
$file = Join-Path $folder 'settings.json'
$textKey = 'HKCU:\Software\Microsoft\Accessibility'; $themeKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
$rows = @(); $script:failed = 0; $script:main = [IntPtr]::Zero; $script:glow = $null

function Wait-For([scriptblock]$what, [int]$ms = 4000) {
    $end = (Get-Date).AddMilliseconds($ms)
    do { if (& $what) { return $true }; Start-Sleep -Milliseconds 40 } while ((Get-Date) -lt $end)
    return $false
}
function Send([IntPtr]$to, [uint32]$m, [int]$w, [int]$l = 0) {
    $r = [IntPtr]::Zero
    if ([Ui]::SendMessageTimeoutW($to, $m, [IntPtr]$w, [IntPtr]$l, 2, 5000, [ref]$r) -eq [IntPtr]::Zero) { throw 'no answer' }
    return $r.ToInt64()
}
function Ask([int]$status) { Send $script:main 0x8003 $status }   # Model 5, Mode 6, Reason 7
function Step([string]$name, [scriptblock]$body) {
    try { $text = "$(& $body)"; $state = 'passed' } catch { $text = $_.Exception.Message; $state = 'FAILED'; $script:failed++ }
    $script:rows += "| $name | $state | $($text -replace '\|', '/') |"
    Write-Host "[$state] $name. $text"
}
function Start-Glow([int]$language, [bool]$welcomed, [string[]]$more, [string]$fields = '') {
    [IO.File]::WriteAllText($file, "{`"app`":`"Glowrim`",`"format`":1,`"model`":2,`"mode`":3,`"language`":$language,`"dimAtCursor`":false,`"welcomed`":$("$welcomed".ToLower())$fields}")
    $script:glow = Start-Process -FilePath $Exe -ArgumentList (@('--profile', "`"$folder`"") + $more) -PassThru
    if (-not (Wait-For { ($script:main = [Ui]::FindWindowW('Glowrim.Main', "Glowrim test $folder")) -ne [IntPtr]::Zero } 15000)) { throw 'Glowrim has not started' }
}
function Stop-Glow {
    if ($script:glow -and -not $script:glow.HasExited) {
        try { [void](Send $script:main 0x8002 4) } catch {}
        if (-not $script:glow.WaitForExit(4000)) { $script:glow.Kill() }
    }
}
function Get-Window {
    if (-not (Wait-For { ($script:window = [Ui]::Window($script:glow.Id)) -ne [IntPtr]::Zero } 6000)) { throw 'no window' }
    Start-Sleep -Milliseconds 250
    return $script:window
}
function Click([IntPtr]$w, [int]$id) {
    $c = [Ui]::GetDlgItem($w, $id)
    if ($c -eq [IntPtr]::Zero) { throw "no control $id" }
    [void][Ui]::PostMessageW($c, 0xF5, [IntPtr]::Zero, [IntPtr]::Zero); Start-Sleep -Milliseconds 250
}
# Everything the keyboard reaches must have a name.
function Get-Names([IntPtr]$w) {
    $focus = [Windows.Automation.PropertyCondition]::new($A::IsKeyboardFocusableProperty, $true)
    $all = @($A::FromHandle($w).FindAll('Descendants', $focus) | Where-Object { $_.Current.ControlType -notin $T::Window, $T::ListItem, $T::ScrollBar, $T::Thumb })
    $bad = @($all | Where-Object { -not $_.Current.Name.Trim() } | ForEach-Object { "$($_.Current.ControlType.ProgrammaticName) $($_.Current.AutomationId)" })
    if ($bad.Count) { throw "without a name: $($bad -join ', ')" }
    return @($all | ForEach-Object { $_.Current.Name })
}

$oldText = (Get-ItemProperty $textKey -ErrorAction SilentlyContinue).TextScaleFactor
$oldTheme = (Get-ItemProperty $themeKey -ErrorAction SilentlyContinue).AppsUseLightTheme
if (-not (Test-Path $textKey)) { [void](New-Item $textKey -Force) }
if (-not (Test-Path $themeKey)) { [void](New-Item $themeKey -Force) }
try {
    foreach ($look in @(@{n='light-100'; t=100; l=1}, @{n='light-150'; t=150; l=1}, @{n='dark-100'; t=100; l=0})) {
        Set-ItemProperty $textKey TextScaleFactor $look.t -Type DWord
        Set-ItemProperty $themeKey AppsUseLightTheme $look.l -Type DWord
        foreach ($lang in @(@{n='ru'; v=1}, @{n='en'; v=2})) {
            Step "Settings window, $($look.n), $($lang.n)" {
                Start-Glow $lang.v $true @('--settings') ',"displays":2'
                $w = Get-Window; $names = 0
                foreach ($page in 0, 1, 2) {
                    if ($page) { Click $w (100 + $page) }
                    [Ui]::Picture($w, (Join-Path $Out "settings-$($lang.n)-$($look.n)-$($page + 1).png"))
                    $names += (Get-Names $w).Count
                }
                $s = [Ui]::Size($w); "$($s[0]) x $($s[1]), $names named controls on three pages"
            }
            Stop-Glow
            if ($look.t -eq 100) {
                Step "First start, $($look.n), $($lang.n)" {
                    Start-Glow $lang.v $false @()
                    $w = Get-Window
                    [Ui]::Picture($w, (Join-Path $Out "welcome-$($lang.n)-$($look.n).png"))
                    $n = (Get-Names $w).Count
                    Click $w 201; if ((Ask 5) -ne 1) { throw "model $(Ask 5), not 1" }
                    [Ui]::Key(13)
                    if (-not (Wait-For { [Ui]::Window($script:glow.Id) -eq [IntPtr]::Zero })) { throw 'Enter does not press Done' }
                    "$n named controls, a click changes the model, Enter closes"
                }
                Stop-Glow
            }
        }
    }
    Set-ItemProperty $textKey TextScaleFactor 100 -Type DWord
    Set-ItemProperty $themeKey AppsUseLightTheme 1 -Type DWord

    Start-Glow 2 $true @('--settings')
    $w = Get-Window
    Step 'Every model and mode by a click' {
        foreach ($i in 0..5) { Click $w (200 + $i); if ((Ask 5) -ne $i) { throw "model $(Ask 5), not $i" } }
        foreach ($i in 0, 1, 2, 3, 4, 5, 6, 8) { Click $w (300 + $i); if ((Ask 6) -ne $i) { throw "mode $(Ask 6), not $i" } }
        '6 models, 8 modes'
    }
    Step 'Keyboard: arrows choose, Tab walks around and comes back' {
        Click $w 200; [void](Wait-For { [Ui]::GetForegroundWindow() -eq $w } 1000)
        $A::FromHandle([Ui]::GetDlgItem($w, 200)).SetFocus()
        [Ui]::Key(39); if (-not (Wait-For { (Ask 5) -eq 1 })) { throw "right arrow: model $(Ask 5)" }
        $seen = @()
        for ($i = 0; $i -lt 40; $i++) {
            [Ui]::Key(9); Start-Sleep -Milliseconds 60
            $id = $A::FocusedElement.Current.AutomationId
            if ($seen -contains $id) { break }
            $seen += $id
        }
        if ($seen.Count -lt 11 -or $i -ge 40) { throw "Tab stops: $($seen -join ' ')" }
        [Ui]::Picture($w, (Join-Path $Out 'focus.png'))
        "$($seen.Count) stops: $($seen -join ' ')"
    }
    Step 'Every value goes to the file' {
        $read = { Start-Sleep -Milliseconds 900; [IO.File]::ReadAllText($file) | ConvertFrom-Json }
        $pick = { param($id, $line) $c = [Ui]::GetDlgItem($w, $id); if ($c -eq [IntPtr]::Zero) { throw "no list $id" }
                  [void](Send $c 0x14E $line); [void][Ui]::PostMessageW($w, 0x111, [IntPtr](0x10000 + $id), $c); Start-Sleep -Milliseconds 150 }  # CB_SETCURSEL, CBN_SELCHANGE
        Click $w 100
        [void](Send ([Ui]::GetDlgItem($w, 401)) 0x405 1 64)   # TBM_SETPOS
        [void][Ui]::PostMessageW($w, 0x114, [IntPtr]4, [Ui]::GetDlgItem($w, 401))
        & $pick 400 2; & $pick 402 0; & $pick 403 1; & $pick 405 2; & $pick 406 3
        Click $w 101
        & $pick 404 2; Click $w 500          # chosen displays, the first one off
        foreach ($id in 407, 408, 409, 410) { Click $w $id }
        [Ui]::Picture($w, (Join-Path $Out 'behavior-changed.png'))
        $f = & $read
        $want = [ordered]@{ brightness=0.64; thickness=2; speed=0; backdrop=2; sign=3; displays=2; hideInFullScreen=$false; hideOnCalls=$false; calmWhileTyping=$false; dimAtCursor=$true }
        $bad = @($want.Keys | Where-Object { $f.$_ -ne $want[$_] } | ForEach-Object { "$_ is $($f.$_), not $($want[$_])" })
        if (-not "$($f.displaysOff)") { $bad += 'displaysOff is empty' }
        if ($bad) { throw ($bad -join '; ') }
        Click $w 500; & $pick 404 0
        "$($want.Count + 1) values"
    }
    Step 'Calmer for an hour, once more: off' {
        Click $w 100; Click $w 415
        Start-Sleep -Milliseconds 900; $on = ([IO.File]::ReadAllText($file) | ConvertFrom-Json).calmUntil
        [Ui]::Picture($w, (Join-Path $Out 'calm-on.png'))
        Click $w 415; Start-Sleep -Milliseconds 900; $off = ([IO.File]::ReadAllText($file) | ConvertFrom-Json).calmUntil
        if (-not $on -or $off) { throw "calmUntil $on, then $off" }
        'on and off'
    }
    Step 'Hide and show from the window' {
        Click $w 110; if (-not (Wait-For { (Ask 0) -eq 3 } 5000)) { throw "state $(Ask 0) after hiding" }
        Click $w 110; if (-not (Wait-For { (Ask 0) -ne 3 } 5000)) { throw 'still hidden' }
        'both ways'
    }
    Step 'Esc closes the window, the garland stays' {
        [Ui]::Key(27)
        if (-not (Wait-For { [Ui]::Window($script:glow.Id) -eq [IntPtr]::Zero })) { throw 'still open' }
        if ($script:glow.HasExited) { throw 'Glowrim has stopped' }
        'closed'
    }
    Step 'Opened 20 times: no leaks' {
        $open = { [void](Send $script:main 0x8002 6); $h = Get-Window; foreach ($p in 101, 102, 100) { Click $h $p }; [void][Ui]::PostMessageW($h, 0x10, [IntPtr]::Zero, [IntPtr]::Zero)
                  if (-not (Wait-For { [Ui]::Window($script:glow.Id) -eq [IntPtr]::Zero })) { throw 'not closed' } }
        foreach ($i in 1..3) { & $open }
        $gdi = [Ui]::GetGuiResources($script:glow.Handle, 0); $user = [Ui]::GetGuiResources($script:glow.Handle, 1)
        foreach ($i in 1..17) { & $open }
        $gdi2 = [Ui]::GetGuiResources($script:glow.Handle, 0); $user2 = [Ui]::GetGuiResources($script:glow.Handle, 1)
        if ($gdi2 -gt $gdi + 5 -or $user2 -gt $user + 5) { throw "GDI $gdi to $gdi2, USER $user to $user2" }
        "GDI $gdi to $gdi2, USER $user to $user2"
    }
    Step 'Battery hint at 19%' {
        [void](Send $script:main 0x801E 19)   # msg::TestPower
        $h = Get-Window
        [Ui]::Picture($h, (Join-Path $Out 'battery-en.png'))
        if ([Ui]::GetForegroundWindow() -eq $h) { throw 'took the focus' }
        Click $h 423
        if (-not (Wait-For { [Ui]::Window($script:glow.Id) -eq [IntPtr]::Zero })) { throw 'not closed' }
        'shown without the focus, closed by a button'
    }
} finally {
    Stop-Glow
    if ($null -eq $oldText) { Remove-ItemProperty $textKey TextScaleFactor -ErrorAction SilentlyContinue } else { Set-ItemProperty $textKey TextScaleFactor $oldText -Type DWord }
    if ($null -eq $oldTheme) { Remove-ItemProperty $themeKey AppsUseLightTheme -ErrorAction SilentlyContinue } else { Set-ItemProperty $themeKey AppsUseLightTheme $oldTheme -Type DWord }
    $head = '### Settings window on the runner', '', '| Check | Result | Details |', '|---|---|---|'
    [IO.File]::WriteAllLines((Join-Path $Out 'settings.md'), [string[]]($head + $rows))
}
if ($script:failed) { "Failed: $($script:failed)"; exit 1 }
exit 0
