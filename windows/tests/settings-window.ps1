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
Add-Type -AssemblyName System.Windows.Forms, System.Drawing, Accessibility
Add-Type -ReferencedAssemblies System.Core, System.Drawing, Accessibility -TypeDefinition @'
using System; using System.Collections.Generic; using System.Drawing; using System.Runtime.InteropServices; using System.Text;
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
    [DllImport("ntdll.dll")] public static extern int NtSuspendProcess(IntPtr p);
    [DllImport("ntdll.dll")] public static extern int NtResumeProcess(IntPtr p);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int how);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr h);
    public static string Place(IntPtr h) { Box b; GetWindowRect(h, out b); return b.L + " " + b.T + " " + b.R + " " + b.B; }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct Contrast { public int Size, Flags; public IntPtr Scheme; }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool SystemParametersInfoW(uint what, int n, ref Contrast c, uint how);
    [DllImport("user32.dll")] static extern uint GetSysColor(int i);
    public static bool IsContrast() { Contrast c = new Contrast(); c.Size = Marshal.SizeOf(typeof(Contrast)); return SystemParametersInfoW(0x42, c.Size, ref c, 0) && (c.Flags & 1) != 0; }
    public static bool SetContrast(bool on) {
        Contrast c = new Contrast(); c.Size = Marshal.SizeOf(typeof(Contrast));
        if (!SystemParametersInfoW(0x42, c.Size, ref c, 0)) return false;
        c.Flags = on ? c.Flags | 1 : c.Flags & ~1;
        return SystemParametersInfoW(0x43, c.Size, ref c, 2);
    }
    // The window color of Windows and the color the program really drew, near the lower left corner.
    public static string Backs(string file) {
        uint c = GetSysColor(5);
        using (Bitmap b = new Bitmap(file)) {
            Color p = b.GetPixel(16, b.Height - 16);
            return String.Format("{0:X2}{1:X2}{2:X2} {3:X2}{4:X2}{5:X2}", c & 255, (c >> 8) & 255, (c >> 16) & 255, p.R, p.G, p.B);
        }
    }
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
    [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] static extern void mouse_event(uint f, int x, int y, uint d, UIntPtr e);
    public static void Point(IntPtr h) {
        Box b; GetWindowRect(h, out b);
        SetCursorPos((b.L + b.R) / 2, (b.T + b.B) / 2); mouse_event(1, 1, 0, 0, UIntPtr.Zero);
    }
    [StructLayout(LayoutKind.Sequential)] struct Gui { public int Size, Flags; public IntPtr Active, Focus, Capture, Menu, Move, Caret; public Box Box; }
    [DllImport("user32.dll")] static extern bool GetGUIThreadInfo(uint thread, ref Gui g);
    [DllImport("user32.dll")] static extern int GetDlgCtrlID(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint c);
    [DllImport("oleacc.dll")] static extern int AccessibleObjectFromWindow(IntPtr h, uint part, ref Guid id, [MarshalAs(UnmanagedType.Interface)] out object found);
    public static int Focused(IntPtr h) {
        uint pid; Gui g = new Gui(); g.Size = Marshal.SizeOf(typeof(Gui));
        return GetGUIThreadInfo(GetWindowThreadProcessId(h, out pid), ref g) && g.Focus != IntPtr.Zero ? GetDlgCtrlID(g.Focus) : 0;
    }
    // "number role name" of every control that is not a plain text, as a screen reader gets it.
    public static string[] Names(IntPtr h) {
        List<string> all = new List<string>();
        for (IntPtr c = GetWindow(h, 5); c != IntPtr.Zero; c = GetWindow(c, 2)) {
            StringBuilder s = new StringBuilder(64); GetClassNameW(c, s, 64);
            if (s.ToString() == "Static" || !IsWindowVisible(c)) continue;
            Guid id = new Guid("618736E0-3C3D-11CF-810C-00AA00389B71"); object found;
            if (AccessibleObjectFromWindow(c, 0xFFFFFFFC, ref id, out found) != 0) { all.Add(GetDlgCtrlID(c) + " 0 "); continue; }
            Accessibility.IAccessible a = (Accessibility.IAccessible)found;
            all.Add(GetDlgCtrlID(c) + " " + a.get_accRole(0) + " " + a.get_accName(0));
        }
        return all.ToArray();
    }
    // Different colors inside a control on a picture of its window. A control that is not drawn has one.
    public static int Colors(IntPtr h, IntPtr control, string file) {
        Box w, c; GetWindowRect(h, out w); GetWindowRect(control, out c);
        HashSet<int> seen = new HashSet<int>();
        using (Bitmap b = new Bitmap(file))
            for (int y = c.T - w.T; y < c.B - w.T; y += 2) for (int x = c.L - w.L; x < c.R - w.L; x += 2)
                if (x >= 0 && y >= 0 && x < b.Width && y < b.Height) seen.Add(b.GetPixel(x, y).ToArgb());
        return seen.Count;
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
# The numbers of the controls come from the program itself.
$id = @{}; $next = 0
$list = [regex]::Match([IO.File]::ReadAllText((Join-Path $PSScriptRoot '../core/form.hpp')), 'enum : int \{([^}]*)\}').Groups[1].Value
foreach ($part in $list -split ',') { $n, $v = $part.Trim() -split '\s*=\s*'; if ($v) { $next = [int]$v }; $id[$n] = $next; $next++ }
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
function Find-Control([IntPtr]$w, [int]$number) {
    if (-not (Wait-For { ($script:found = [Ui]::GetDlgItem($w, $number)) -ne [IntPtr]::Zero } 3000)) { throw "no control $number" }
    return $script:found
}
function Click([IntPtr]$w, [int]$number) {
    [void][Ui]::PostMessageW((Find-Control $w $number), 0xF5, [IntPtr]::Zero, [IntPtr]::Zero); Start-Sleep -Milliseconds 250
}
function Expect([int]$status, [int]$want) {
    $script:last = $null
    if (-not (Wait-For { ($script:last = Ask $status) -eq $want } 5000)) { throw "status ${status}: $($script:last), not $want" }
}
function Click-Model([int]$model) { [void](Send $script:main 0x8002 11 $model); Expect 5 $model }   # Command::SetModel
function Save-Picture([IntPtr]$w, [string]$name, [int[]]$drawn) {
    $path = Join-Path $Out "$name.png"; [Ui]::Picture($w, $path)
    foreach ($number in $drawn) {
        $colors = [Ui]::Colors($w, (Find-Control $w $number), $path)
        if ($colors -lt 8) { throw "control $number is not drawn, $colors colors, $name.png" }
    }
}
function Read-File { Start-Sleep -Milliseconds 900; [IO.File]::ReadAllText($file) | ConvertFrom-Json }
# Everything a person can use must have a name.
function Get-Names([IntPtr]$w) {
    $all = @([Ui]::Names($w)); $bad = @($all | Where-Object { $_ -notmatch '^\d+ \d+ \S' })
    if (-not $all.Count) { throw 'no controls' }
    if ($bad.Count) { throw "without a name: $($bad -join ', ')" }
    return $all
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
                Start-Glow $lang.v $true @('--settings')
                $w = Get-Window; $names = 0
                foreach ($page in 0, 1, 2) {
                    if ($page) { Click $w ($id.Tab + $page) }
                    $drawn = @(@($id.Tab, ($id.Model + 2), ($id.Mode + 3), $id.CalmHour), @($id.Tab, $id.FullScreen, $id.Autostart), @($id.Tab))[$page]
                    [void](Find-Control $w $drawn[-1]); Start-Sleep -Milliseconds 150
                    Save-Picture $w "settings-$($lang.n)-$($look.n)-$($page + 1)" $drawn
                    $names += @(Get-Names $w).Count
                }
                $s = [Ui]::Size($w); "$($s[0]) x $($s[1]), $names named controls on three pages"
            }
            Stop-Glow
            if ($look.t -eq 100) {
                Step "First start, $($look.n), $($lang.n)" {
                    Start-Glow $lang.v $false @()
                    $w = Get-Window
                    Save-Picture $w "welcome-$($lang.n)-$($look.n)" ($id.Model + 2), $id.Autostart
                    $n = @(Get-Names $w).Count
                    Click $w ($id.Model + 1); Expect 5 1
                    [Ui]::Key(13)
                    if (-not (Wait-For { [Ui]::Window($script:glow.Id) -eq [IntPtr]::Zero })) { throw 'Enter does not press Done' }
                    if (-not (Read-File).autostart) { throw 'the ticked box did nothing after Done' }
                    "$n named controls, a click changes the model, Enter closes, start at sign-in is on"
                }
                Stop-Glow
            }
        }
    }
    Set-ItemProperty $textKey TextScaleFactor 100 -Type DWord
    Set-ItemProperty $themeKey AppsUseLightTheme 1 -Type DWord

    # A test profile keeps the choice in its file and leaves the Run key alone.
    foreach ($way in @(@{n='closed without Done'; tick=$false; key=27}, @{n='the box cleared, then Done'; tick=$true; key=13})) {
        Step "First start, $($way.n): start at sign-in stays off" {
            Start-Glow 2 $false @()
            $w = Get-Window; $box = Find-Control $w $id.Autostart
            if ((Send $box 0xF0) -ne 1) { throw 'the box is not ticked at first' }   # BM_GETCHECK
            if ($way.tick) { Click $w $id.Autostart; if ((Send $box 0xF0) -ne 0) { throw 'a click does not clear the box' } }
            if ((Read-File).autostart) { throw 'written before Done' }
            [Ui]::Key($way.key)
            if (-not (Wait-For { [Ui]::Window($script:glow.Id) -eq [IntPtr]::Zero })) { throw 'not closed' }
            if ((Read-File).autostart) { throw 'start at sign-in is on' }
            'off'
        }
        Stop-Glow
    }

    Start-Glow 2 $true @('--settings')
    $w = Get-Window
    Step 'Names and roles for a screen reader' {
        $said = @(foreach ($page in 0, 1, 2) { Click $w ($id.Tab + $page); Get-Names $w })
        [IO.File]::WriteAllLines((Join-Path $Out 'names.txt'), [string[]]$said)
        Click $w $id.Tab; "$($said.Count) controls, the list is in names.txt"
    }
    Step 'Every model and mode by a click' {
        foreach ($i in 0..5) { Click $w ($id.Model + $i); Expect 5 $i }
        foreach ($i in 0, 1, 2, 3, 4, 5, 6, 8) { Click $w ($id.Mode + $i); Expect 6 $i }
        '6 models, 8 modes'
    }
    Step 'Under the pointer: shown at once, not chosen, back when it leaves' {
        Click $w ($id.Mode + 3); Expect 6 3
        [Ui]::Point((Find-Control $w ($id.Mode + 4))); Expect 10 4
        if ((Ask 6) -ne 3) { throw "chosen $(Ask 6)" }
        [Ui]::Point((Find-Control $w $id.Size)); Expect 10 3
        [Ui]::Point((Find-Control $w ($id.Mode + 5))); Expect 10 5
        $front = [Ui]::GetForegroundWindow() -eq $w
        "the pointer shows, leaving brings back; window in front: $front"
    }
    Step 'Another page while the pointer rests on a mode: nothing stays shown but not chosen' {
        # A click by message leaves the pointer where it is, like the arrow keys do.
        [Ui]::Point((Find-Control $w ($id.Mode + 4))); Expect 10 4
        Click $w ($id.Tab + 1); [void](Find-Control $w $id.FullScreen)
        try { Expect 10 3 } finally { [Ui]::Point((Find-Control $w $id.Tab)); Click $w $id.Tab }
        'the chosen mode is back'
    }
    Step 'Keyboard: arrows choose, Tab walks around and comes back' {
        Click $w $id.Model; Expect 5 0
        if ([Ui]::GetForegroundWindow() -ne $w) { throw 'the window is not in front' }
        if (-not (Wait-For { [Ui]::Focused($w) -eq $id.Model })) { throw "focus on $([Ui]::Focused($w))" }
        [Ui]::Key(39); Expect 5 1
        $seen = @()
        for ($i = 0; $i -lt 40; $i++) {
            [Ui]::Key(9); Start-Sleep -Milliseconds 80
            $at = [Ui]::Focused($w)
            if ($seen -contains $at) { break }
            $seen += $at
        }
        Save-Picture $w 'focus'
        if ($seen.Count -lt 11 -or $i -ge 40) { throw "Tab stops: $($seen -join ' ')" }
        "$($seen.Count) stops: $($seen -join ' ')"
    }
    Step 'Every value goes to the file' {
        # A repaint after the previous change may put the old line back before the program hears of the new one, so look and repeat.
        $pick = { param($number, $line) $c = Find-Control $w $number
                  for ($try = 0; $try -lt 5; $try++) {
                      [void](Send $c 0x14E $line); [void][Ui]::PostMessageW($w, 0x111, [IntPtr](0x10000 + $number), $c); Start-Sleep -Milliseconds 400
                      if ((Send $c 0x147) -eq $line) { return }
                  }
                  throw "list $number does not keep line $line" }  # CB_SETCURSEL, CBN_SELCHANGE, CB_GETCURSEL
        Click $w $id.Tab
        $slider = Find-Control $w $id.Brightness
        [void](Send $slider 0x405 1 64); [void][Ui]::PostMessageW($w, 0x114, [IntPtr]4, $slider)   # TBM_SETPOS
        & $pick $id.Size 2; & $pick $id.Speed 0; & $pick $id.Edges 2; & $pick $id.Backdrop 2; & $pick $id.Sign 3
        Save-Picture $w 'garland-changed'
        Click $w ($id.Tab + 1)
        foreach ($n in 'FullScreen', 'Calls', 'CalmTyping', 'DimAtCursor') { Click $w $id[$n] }
        Save-Picture $w 'behavior-changed'
        $f = Read-File
        $want = [ordered]@{ brightness=0.64; thickness=2; speed=0; backdrop=2; sign=3; hideInFullScreen=$false; hideOnCalls=$false; calmWhileTyping=$false; dimAtCursor=$true }
        $bad = @($want.Keys | Where-Object { $f.$_ -ne $want[$_] } | ForEach-Object { "$_ is $($f.$_), not $($want[$_])" })
        if ($f.edges -band 1) { $bad += "edges is $($f.edges), the top is still there" }
        if ($bad) { throw ($bad -join '; ') }
        "$($want.Count + 1) values"
    }
    Step 'Calmer for an hour, once more: off' {
        Click $w $id.Tab; Click $w $id.CalmHour; $on = (Read-File).calmUntil
        Save-Picture $w 'calm-on'
        Click $w $id.CalmHour; $off = (Read-File).calmUntil
        if (-not $on -or $off) { throw "calmUntil $on, then $off" }
        'on and off'
    }
    Step 'Hide and show from the window' {
        Click $w $id.Toggle; if (-not (Wait-For { (Ask 0) -eq 3 } 5000)) { throw "state $(Ask 0) after hiding" }
        Click $w $id.Toggle; if (-not (Wait-For { (Ask 0) -ne 3 } 5000)) { throw 'still hidden' }
        'both ways'
    }
    Step 'Esc closes the window, the garland stays' {
        [Ui]::Key(27)
        if (-not (Wait-For { [Ui]::Window($script:glow.Id) -eq [IntPtr]::Zero })) { throw 'still open' }
        if ($script:glow.HasExited) { throw 'Glowrim has stopped' }
        'closed'
    }
    Step 'Opened 20 times: no leaks' {
        $open = { [void](Send $script:main 0x8002 6); $h = Get-Window; foreach ($p in 1, 2, 0) { Click $h ($id.Tab + $p) }; [void][Ui]::PostMessageW($h, 0x10, [IntPtr]::Zero, [IntPtr]::Zero)
                  if (-not (Wait-For { [Ui]::Window($script:glow.Id) -eq [IntPtr]::Zero })) { throw 'not closed' } }
        # A window is out of sight a moment before its controls are gone, so count when the numbers stand still.
        $count = {
            $now = ''; $same = 0
            for ($i = 0; $i -lt 40 -and $same -lt 4; $i++) {
                Start-Sleep -Milliseconds 150
                $was = $now; $now = "$([Ui]::GetGuiResources($script:glow.Handle, 0)) $([Ui]::GetGuiResources($script:glow.Handle, 1))"
                if ($now -eq $was) { $same++ } else { $same = 0 }
            }
            [int[]]($now -split ' ')
        }
        foreach ($i in 1..3) { & $open }
        $gdi, $user = & $count
        foreach ($i in 1..17) { & $open }
        $gdi2, $user2 = & $count
        if ($gdi2 -gt $gdi + 5 -or $user2 -gt $user + 5) { throw "GDI $gdi to $gdi2, USER $user to $user2" }
        "GDI $gdi to $gdi2, USER $user to $user2"
    }
    Step 'Minimized: a change leaves it alone, restored it shows the new choice' {
        Click-Model 0
        [void](Send $script:main 0x8002 6); $h = Get-Window; $size = [Ui]::Place($h)
        [void][Ui]::ShowWindow($h, 6)
        if (-not (Wait-For { [Ui]::IsIconic($h) })) { throw 'not minimized' }
        $before = [Ui]::Place($h)
        Click-Model 4; Start-Sleep -Milliseconds 500
        $after = [Ui]::Place($h)
        [void][Ui]::ShowWindow($h, 9)
        $chosen = Wait-For { -not [Ui]::IsIconic($h) -and (Send (Find-Control $h ($id.Model + 4)) 0xF0) -eq 1 }
        $restored = [Ui]::Place($h)
        [void][Ui]::PostMessageW($h, 0x10, [IntPtr]::Zero, [IntPtr]::Zero)
        [void](Wait-For { [Ui]::Window($script:glow.Id) -eq [IntPtr]::Zero })
        if ($after -ne $before) { throw "the minimized window moved from $before to $after" }
        if (-not $chosen) { throw 'the restored window shows the old model' }
        if ($restored -ne $size) { throw "restored at $restored, was at $size" }
        "stays at $before, comes back at $restored"
    }
    Step 'Battery hint at 19%' {
        [void](Send $script:main 0x801E 19)   # msg::TestPower
        $h = Get-Window
        Save-Picture $h 'battery-en'
        if ([Ui]::GetForegroundWindow() -eq $h) { throw 'took the focus' }
        Click $h $id.CalmNo
        if (-not (Wait-For { [Ui]::Window($script:glow.Id) -eq [IntPtr]::Zero })) { throw 'not closed' }
        'shown without the focus, closed by a button'
    }
    Stop-Glow
    foreach ($off in @(@{n='switched off'; f=',"enabled":false'}, @{n='hidden for a while'; f=',"hiddenUntil":' + [DateTimeOffset]::UtcNow.AddHours(1).ToUnixTimeSeconds()})) {
        Step "Started by a person while the garland is $($off.n): the window explains" {
            Start-Glow 2 $true @() $off.f
            $h = Get-Window; [void](Find-Control $h $id.Toggle)
            Click $h $id.Toggle; if (-not (Wait-For { (Ask 0) -ne 3 } 5000)) { throw 'the button does not show the garland' }
            'settings are open, the button lights the garland'
        }
        Stop-Glow
    }
    Step 'Started with Windows while the garland is switched off: no window' {
        Start-Glow 2 $true @('--background') ',"enabled":false'
        if (Wait-For { [Ui]::Window($script:glow.Id) -ne [IntPtr]::Zero } 2500) { throw 'a window appeared' }
        'quiet'
    }
    Stop-Glow
    if ($Runner) {
        # Explorer is busy after sign-in. Until it answers, Glowrim may leave a second start without an answer, but it has to go on.
        Step 'Started and asked for the settings while Explorer hangs' {
            $shell = @(Get-Process explorer)
            foreach ($p in $shell) { [void][Ui]::NtSuspendProcess($p.Handle) }
            try { Start-Glow 2 $true @('--background'); try { [void](Send $script:main 0x8002 6); $reply = 'answered' } catch { $reply = 'no answer until Explorer is back' } }
            finally { foreach ($p in $shell) { [void][Ui]::NtResumeProcess($p.Handle) } }
            Start-Sleep -Milliseconds 500
            if ($script:glow.HasExited) { throw "Glowrim has stopped, code $($script:glow.ExitCode)" }
            Expect 0 2
            [void](Send $script:main 0x8002 6); [void](Get-Window)
            "$reply, then the garland is lit and the settings open"
        }
    }
    Stop-Glow
    if ($Runner) {
        Start-Glow 1 $true @('--settings')
        $first = [Ui]::Size((Get-Window))
        try {
            foreach ($scale in 125, 150, 175, 200) {
                Step "Screen scale $scale%, switched while the window is open" {
                    $h = Get-Window
                    if ($why = [Desk]::SetScale($scale)) { return "NOT CHECKED: $why" }
                    if (-not (Wait-For { [Ui]::GetDpiForWindow($h) -eq 96 * $scale / 100 } 8000)) { throw "the window stays at $([Ui]::GetDpiForWindow($h)) dpi" }
                    Start-Sleep -Milliseconds 700
                    $area = [Desk]::WorkArea()
                    foreach ($page in 0, 1, 2) {
                        Click $h ($id.Tab + $page)
                        $drawn = @(@($id.Tab, ($id.Model + 2)), @($id.Tab, $id.FullScreen), @($id.Tab))[$page]
                        [void](Find-Control $h $drawn[-1]); Start-Sleep -Milliseconds 300
                        Save-Picture $h "scale-$scale-$($page + 1)" $drawn
                        $l, $t, $r, $b = [int[]]([Ui]::Place($h) -split ' ')
                        if ($l -lt $area.L -or $t -lt $area.T -or $r -gt $area.R -or $b -gt $area.B) { throw "page $($page + 1) at $l $t $r $b sticks out of $($area.L) $($area.T) $($area.R) $($area.B)" }
                    }
                    Click $h $id.Tab; Start-Sleep -Milliseconds 300
                    $live = [Ui]::Size($h) -join ' x '
                    # A window opened at this scale must be the same as the one that lived through the switch.
                    [void][Ui]::PostMessageW($h, 0x10, [IntPtr]::Zero, [IntPtr]::Zero)
                    if (-not (Wait-For { [Ui]::Window($script:glow.Id) -eq [IntPtr]::Zero })) { throw 'not closed' }
                    [void](Send $script:main 0x8002 6)
                    $fresh = [Ui]::Size((Get-Window)) -join ' x '
                    if ($live -ne $fresh) { throw "$live after the switch, $fresh when opened again" }
                    "$live, the same when opened again"
                }
            }
        } finally { [void][Desk]::SetScale(100) }
        Step 'Screen scale back to 100%' {
            $h = Get-Window
            if (-not (Wait-For { [Ui]::GetDpiForWindow($h) -eq 96 } 8000)) { throw "the window stays at $([Ui]::GetDpiForWindow($h)) dpi" }
            Start-Sleep -Milliseconds 700
            $now = [Ui]::Size($h) -join ' x '
            if ($now -ne ($first -join ' x ')) { throw "$now, was $($first -join ' x ')" }
            $now
        }
        Stop-Glow
    }
    Step 'High contrast, switched while the window is open' {
        if ([Ui]::IsContrast()) { throw 'it is on already' }
        Start-Glow 2 $true @('--settings')
        $h = Get-Window
        try {
            if (-not [Ui]::SetContrast($true) -or -not (Wait-For { [Ui]::IsContrast() } 8000)) { return 'NOT CHECKED: Windows did not switch' }
            Start-Sleep -Seconds 3
            foreach ($page in 0, 1, 2) {
                Click $h ($id.Tab + $page)
                Save-Picture $h "contrast-en-$($page + 1)" (@(@($id.Tab, ($id.Mode + 3), $id.CalmHour), @($id.FullScreen, $id.Autostart), @($id.Tab + 2))[$page])
                $asked, $drawn = [Ui]::Backs((Join-Path $Out "contrast-en-$($page + 1).png")) -split ' '
                if ($asked -ne $drawn) { throw "page $($page + 1): the background is $drawn, Windows asks for $asked" }
            }
            "three pages on the color of Windows, $asked"
        } finally { [void][Ui]::SetContrast($false); [void](Wait-For { -not [Ui]::IsContrast() } 8000) }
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
