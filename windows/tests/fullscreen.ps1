# Hides and comes back: full screen, sleep, lock, pause. Needs a Windows desktop.
# powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File fullscreen.ps1 -Exe <Glowrim.exe> -Out <folder> [-Explorer]
# Uses its own profile. About 50 seconds. -Explorer also restarts Explorer, only for a build server.
param([Parameter(Mandatory)][string]$Exe, [Parameter(Mandatory)][string]$Out, [switch]$Explorer)
$ErrorActionPreference = 'Stop'
$Exe = (Resolve-Path -LiteralPath $Exe).ProviderPath
[void](New-Item -ItemType Directory -Force -Path $Out)
$Out = (Resolve-Path -LiteralPath $Out).ProviderPath
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -Namespace GlowrimTest -Name Win -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowW(string c, string t);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowExW(IntPtr p, IntPtr after, string c, string t);
[DllImport("user32.dll")] public static extern IntPtr SendMessageTimeoutW(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint ms, out IntPtr r);
[DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
[DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int t, uint f);
[DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr c);
'@
[void][GlowrimTest.Win]::SetThreadDpiAwarenessContext([IntPtr](-4))
$folder = Join-Path $Out 'profile'
[void](New-Item -ItemType Directory -Force -Path $folder)
$file = Join-Path $folder 'settings.json'
function Save-Settings([string]$hide) {
    [IO.File]::WriteAllText($file, "{`"app`":`"Glowrim`",`"format`":1,`"model`":2,`"mode`":3,`"snow`":false,`"dimAtCursor`":false,`"hideInFullScreen`":$hide,`"welcomed`":true}")
}
Save-Settings 'true'
$rows = @(); $script:failed = 0; $script:main = [IntPtr]::Zero

function Wait-Pumping([int]$ms) {
    $w = [Diagnostics.Stopwatch]::StartNew()
    while ($w.ElapsedMilliseconds -lt $ms) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 10 }
}
function Send([uint32]$message, [int]$w, [int]$l = 0) {
    $r = [IntPtr]::Zero
    if ([GlowrimTest.Win]::SendMessageTimeoutW($script:main, $message, [IntPtr]$w, [IntPtr]$l, 2, 5000, [ref]$r) -eq [IntPtr]::Zero) { throw 'Glowrim does not answer' }
    return $r.ToInt64()
}
function Ask([int]$status) { Send 0x8003 $status }        # State 0, Frames 1, Reason 7, Ticking 9
function Tell([int]$command, [int]$l = 0) { [void](Send 0x8002 $command $l) }
function Strips {
    $n = 0; $h = [IntPtr]::Zero
    while (($h = [GlowrimTest.Win]::FindWindowExW([IntPtr]::Zero, $h, 'Glowrim.Overlay', $null)) -ne [IntPtr]::Zero) { if ([GlowrimTest.Win]::IsWindowVisible($h)) { $n++ } }
    return $n
}
# Reason: 0 none, 1 off, 2 paused, 3 full screen, 4 locked, 5 display off, 6 asleep.
function Expect([int]$reason, [int]$ms = 4000) {
    $w = [Diagnostics.Stopwatch]::StartNew()
    do {
        $now = Ask 7; $strips = Strips
        if ($now -eq $reason -and (($reason -eq 0) -eq ($strips -gt 0))) { return "$($w.ElapsedMilliseconds) ms, windows $strips" }
        Wait-Pumping 30
    } while ($w.ElapsedMilliseconds -lt $ms)
    throw "reason $now, not $reason, visible windows $strips"
}
function Expect-Silence {
    Wait-Pumping 500
    $before = Ask 1; Wait-Pumping 6000; $drawn = (Ask 1) - $before
    if ($drawn -ne 0 -or (Ask 9) -ne 0) { throw "frames in 6 s: $drawn, timer $(Ask 9)" }
    'no frames in 6 s, the frame timer sleeps'
}
function Step([string]$name, [scriptblock]$body) {
    try { $text = "$(& $body)"; $state = 'passed' } catch { $text = $_.Exception.Message; $state = 'FAILED'; $script:failed++ }
    $script:rows += "| $name | $state | $($text -replace '\|', '/') |"
    Write-Host "[$state] $name. $text"
}
# Above every ordinary window, without the topmost flag and without asking for focus.
function Raise($form) {
    foreach ($after in -1, -2) { [void][GlowrimTest.Win]::SetWindowPos($form.Handle, [IntPtr]$after, 0, 0, 0, 0, 0x13) }
    Wait-Pumping 50
}
function New-Form([string]$border, [Drawing.Rectangle]$bounds) {
    $f = New-Object Windows.Forms.Form
    $f.FormBorderStyle = $border; $f.StartPosition = 'Manual'; $f.Bounds = $bounds; $f.BackColor = 'DimGray'; $f.Text = 'Glowrim test window'
    $f.Show(); $f.Bounds = $bounds
    Raise $f
    return $f
}

$screens = [Windows.Forms.Screen]::AllScreens
$first = [Windows.Forms.Screen]::PrimaryScreen
$full = $null; $small = $null; $script:more = @()
$process = Start-Process -FilePath $Exe -ArgumentList '--profile', "`"$folder`"", '--background' -PassThru
try {
    $w = [Diagnostics.Stopwatch]::StartNew()
    while ($script:main -eq [IntPtr]::Zero -and $w.ElapsedMilliseconds -lt 15000) {
        $script:main = [GlowrimTest.Win]::FindWindowW('Glowrim.Main', "Glowrim test $folder"); Wait-Pumping 100
    }
    if ($script:main -eq [IntPtr]::Zero) { throw 'Glowrim has not started' }

    $small = New-Form 'Sizable' (New-Object Drawing.Rectangle ($first.Bounds.X + 200), ($first.Bounds.Y + 150), 700, 450)
    Step 'Ordinary window: the garland is visible' { Expect 0 8000 }
    Step 'Maximized ordinary window: still visible' {
        $small.WindowState = 'Maximized'; Raise $small; Wait-Pumping 1500
        $r = Expect 0; $small.WindowState = 'Normal'; $r
    }
    $full = New-Form 'None' $first.Bounds
    $only = $screens.Count -eq 1
    if ($only) {
        Step 'Full screen: hidden' { Expect 3 }
        Step 'Hidden: no frames' { Expect-Silence }
        Step 'A small window over it, as after Alt+Tab: back' { Raise $small; Expect 0 }
        Step 'Full screen again: hidden' { Raise $full; Expect 3 }
        Step 'The option switched off: visible over full screen' { Save-Settings 'false'; Tell 10; Expect 0 }
        Step 'The option switched on: hidden' { Save-Settings 'true'; Tell 10; Expect 3 }
        Step 'Full screen left by the same window (F11): back' { $full.Bounds = New-Object Drawing.Rectangle 100, 100, 640, 400; Expect 0 }
        Step 'Full screen entered by the same window: hidden' { $full.Bounds = $first.Bounds; Expect 3 }
    } else {
        Step 'Two displays, full screen on one: the other stays lit' {
            $all = Strips; Wait-Pumping 2500
            if ((Ask 7) -ne 0) { throw "reason $(Ask 7)" }
            "windows now $(Strips), $all just before"
        }
        Step 'Full screen on every display: hidden' {
            $script:more = @($screens | Where-Object { -not $_.Primary } | ForEach-Object { New-Form 'None' $_.Bounds })
            Expect 3
        }
        foreach ($f in $script:more) { $f.Close() }
    }
    Step 'Full-screen window closed: back' { $full.Close(); Expect 0 }

    Step 'Switched off: hidden' { Tell 3; Expect 1 }
    Step 'Switched off: no frames' { Expect-Silence }
    Step 'Switched on: back' { Tell 5; Expect 0 }
    Step 'Pause for an hour, then shown by hand' { Tell 8; $a = Expect 2; Tell 5; "$a; $(Expect 0)" }
    Step 'Pause until morning, then shown by hand' { Tell 9; $a = Expect 2; Tell 5; "$a; $(Expect 0)" }

    # 0x801E replaces the battery of this PC: percent without a charger, 101 a charger, 255 the real one.
    Step 'On battery fewer frames, with a charger as before' {
        function Rate { Wait-Pumping 700; $w = [Diagnostics.Stopwatch]::StartNew(); $n = Ask 1; Wait-Pumping 4000; ((Ask 1) - $n) / $w.Elapsed.TotalSeconds }
        [void](Send 0x801E 101); $usual = Rate
        [void](Send 0x801E 50); $battery = Rate
        [void](Send 0x801E 255)
        $text = '{0:N1} and {1:N1} frames a second' -f $usual, $battery
        if ($usual -lt 12 -or $usual -gt 17 -or $battery -lt 8 -or $battery -gt 11.5) { throw $text }
        $text
    }

    # The messages Windows sends. This checks the reaction, not a real sleep or lock.
    Step 'Message about sleep and waking up' {
        [void](Send 0x218 4); $a = Expect 6; [void](Send 0x218 0x12); "$a; $(Expect 0)"
    }
    Step 'Message about the lock screen and unlocking' {
        [void](Send 0x2B1 7); $a = Expect 4; [void](Send 0x2B1 8); "$a; $(Expect 0)"
    }
    Step 'Message about a closed and opened remote session' {
        [void](Send 0x2B1 4); $a = Expect 4; [void](Send 0x2B1 3); "$a; $(Expect 0)"
    }
    if ($Explorer) {
        Step 'Explorer restarts: Glowrim stays and is visible' {
            Get-Process explorer -ErrorAction SilentlyContinue | Stop-Process -Force
            Wait-Pumping 3000
            if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }
            Wait-Pumping 5000
            if ($process.HasExited) { throw 'Glowrim has exited' }
            Expect 0
        }
    }
    Step 'Exit' {
        [void][GlowrimTest.Win]::PostMessageW($script:main, 0x8002, [IntPtr]4, [IntPtr]::Zero)
        if (-not $process.WaitForExit(5000)) { throw 'still running' }
        "code $($process.ExitCode)"
    }
} catch {
    $script:failed++; $rows += "| Test | FAILED | $($_.Exception.Message) |"; Write-Host $_
} finally {
    foreach ($f in @($full, $small) + @($script:more)) { if ($f) { $f.Close() } }
    if (-not $process.HasExited) { $process.Kill() }
    $head = "### Hiding: full screen, sleep, lock, pause", '', "Displays: $($screens.Count).", '', '| Check | Result | Details |', '|---|---|---|'
    [IO.File]::WriteAllLines((Join-Path $Out 'fullscreen.md'), [string[]]($head + $rows), (New-Object Text.UTF8Encoding $false))
}
if ($script:failed) { exit 1 }
