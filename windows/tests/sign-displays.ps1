# The sign, one garland on every display and the top branch over a maximized window. Needs a Windows desktop.
# powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File sign-displays.ps1 -Exe <Glowrim.exe> -Out <folder>
# Uses its own profile. About 40 seconds. Saves pictures of the screen, so only for a build server.
param([Parameter(Mandatory)][string]$Exe, [Parameter(Mandatory)][string]$Out)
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
[DllImport("user32.dll")] public static extern bool SystemParametersInfoW(uint action, uint param, out int value, uint flags);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
[DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int t, uint f);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, System.Text.StringBuilder s, int n);
[StructLayout(LayoutKind.Sequential)] public struct Box { public int L, T, R, B; }
[DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out Box b);
[DllImport("user32.dll")] public static extern int GetWindowLongW(IntPtr h, int i);
[DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(Drawing_Point p);
[StructLayout(LayoutKind.Sequential)] public struct Drawing_Point { public int X, Y; }
[DllImport("user32.dll")] public static extern IntPtr GetTopWindow(IntPtr h);
[DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr h, uint what);
[DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr c);
'@
[void][GlowrimTest.Win]::SetThreadDpiAwarenessContext([IntPtr](-4))
$folder = Join-Path $Out 'profile'
[void](New-Item -ItemType Directory -Force -Path $folder)
$file = Join-Path $folder 'settings.json'
function Save-Settings([int]$sign = 0, [string]$language = 'en', [int]$displays = 0, [int]$edges = 15, [string]$hide = 'true', [string]$more = '', [string]$snow = 'false') {
    [IO.File]::WriteAllText($file, "{`"app`":`"Glowrim`",`"format`":1,$(if ($more -notlike '*"model"*') { '"model":2,' })$(if ($more -notlike '*"mode"*') { '"mode":1,' })`"snow`":$snow,`"dimAtCursor`":false,`"hideInFullScreen`":$hide,`"sign`":$sign,`"language`":$(if ($language -eq 'ru') { 1 } else { 2 }),`"displays`":$displays,`"displaysOff`":`"SOMETHING-ELSE`",`"edges`":$edges,`"welcomed`":true$more}")
}
Save-Settings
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
# Visible windows of the garland on one display.
function On-Display([Drawing.Rectangle]$b) { return ,@(Windows-Now | Where-Object { $b.Contains([int]($_.X + $_.W / 2), [int]($_.Y + $_.H / 2)) }) }
# Visible windows of the garland from the top one down.
function Windows-Now {
    $list = @()
    for ($h = [GlowrimTest.Win]::GetTopWindow([IntPtr]::Zero); $h -ne [IntPtr]::Zero; $h = [GlowrimTest.Win]::GetWindow($h, 2)) {
        if (-not [GlowrimTest.Win]::IsWindowVisible($h)) { continue }
        $name = New-Object Text.StringBuilder 64
        [void][GlowrimTest.Win]::GetClassNameW($h, $name, 64)
        if ("$name" -ne 'Glowrim.Overlay') { continue }
        $b = New-Object GlowrimTest.Win+Box
        [void][GlowrimTest.Win]::GetWindowRect($h, [ref]$b)
        $list += [pscustomobject]@{ Handle = $h; X = $b.L; Y = $b.T; W = $b.R - $b.L; H = $b.B - $b.T }
    }
    return $list
}
function Set-Garland([hashtable]$values) { Save-Settings @values; Tell 10; Wait-Pumping 1200 }
function Shot([string]$name, [Drawing.Rectangle]$r) {
    $bitmap = New-Object Drawing.Bitmap $r.Width, $r.Height
    $g = [Drawing.Graphics]::FromImage($bitmap); $g.CopyFromScreen($r.Location, [Drawing.Point]::Empty, $r.Size); $g.Dispose()
    $bitmap.Save((Join-Path $Out "$name.png"))
    return $bitmap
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
function Get-Look([Drawing.Rectangle]$b) { return (@(Windows-Now | Where-Object { $b.Contains([int]($_.X + $_.W / 2), [int]($_.Y + $_.H / 2)) }) | ForEach-Object { "$($_.X);$($_.Y);$($_.W);$($_.H)" }) -join ' ' }
function Wait-Count([int]$n) {
    $w = [Diagnostics.Stopwatch]::StartNew()
    while ((Ask 8) -ne $n) { if ($w.ElapsedMilliseconds -gt 6000) { return $false }; Wait-Pumping 100 }
    Wait-Pumping 1200; return $true
}
# The same parts of the display as in msg::TestDisplays.
function Get-Parts([int]$n) {
    $b = $first.Bounds; $x = [int]($b.Width * 5 / 8); $y = [int]($b.Height * 5 / 9)
    $all = (New-Object Drawing.Rectangle $b.X, $b.Y, $x, $b.Height), (New-Object Drawing.Rectangle ($b.X + $x), $b.Y, ($b.Width - $x), $y), (New-Object Drawing.Rectangle ($b.X + $x), ($b.Y + $y), ($b.Width - $x), ($b.Height - $y))
    $k = 0; return ,@($all[0..($n - 1)] | ForEach-Object { $k++; [pscustomobject]@{ DeviceName = "part $k"; Bounds = $_; WorkingArea = $_ } })
}
function Test-Displays($list, [string]$label) {
    foreach ($old in 0, 1, 2) {
        Step "$label, saved choice ${old}: a garland and a sign on each" {
            Set-Garland @{ displays = $old; sign = 1 }
            $n = Ask 8; if ($n -ne $list.Count) { throw "garlands $n, displays $($list.Count)" }
            foreach ($s in $list) {
                $here = On-Display $s.Bounds
                foreach ($side in @('top', { $_.W -gt $_.H -and $_.Y -lt $s.Bounds.Y + $s.Bounds.Height / 4 }), @('bottom', { $_.W -gt $_.H -and $_.Y -gt $s.Bounds.Y + $s.Bounds.Height / 2 }), @('left', { $_.H -gt $_.W -and $_.X -lt $s.Bounds.X + $s.Bounds.Width / 4 }), @('right', { $_.H -gt $_.W -and $_.X -gt $s.Bounds.X + $s.Bounds.Width / 2 })) {
                    if (-not @($here | Where-Object $side[1]).Count) { throw "no $($side[0]) branch on $($s.DeviceName)" }
                }
                $middle = $s.WorkingArea.X + $s.WorkingArea.Width / 2
                if (-not @($here | Where-Object { [Math]::Abs($_.X + $_.W / 2 - $middle) -le 2 -and $_.W -lt $s.WorkingArea.Width * .4 }).Count) { throw "no sign on $($s.DeviceName)" }
            }
            "displays $n"
        }
    }
    Step "${label}: every setting changes each" {
        foreach ($c in @(@('edges', @{ edges = 1 }), @('thickness', @{ more = ',"thickness":2' }), @('sign', @{ sign = 2 }))) {
            Set-Garland @{}; $before = @($list | ForEach-Object { Get-Look $_.Bounds })
            $v = $c[1]; Set-Garland $v
            $after = @($list | ForEach-Object { Get-Look $_.Bounds })
            for ($i = 0; $i -lt $list.Count; $i++) { if ($before[$i] -eq $after[$i]) { throw "$($c[0]) does not change $($list[$i].DeviceName)" } }
        }
        # Model, light, brightness and backdrop change the picture, not the windows. The light stands still for this.
        foreach ($c in @(@('model', ',"model":4'), @('mode', ',"mode":0'), @('brightness', ',"brightness":0.3'), @('backdrop', ',"backdrop":2'))) {
            Tell 13 1; Set-Garland @{}; $before = @($list | ForEach-Object { Get-Print $_.Bounds })
            Set-Garland @{ more = $c[1] }; $after = @($list | ForEach-Object { Get-Print $_.Bounds }); Tell 13 0
            for ($i = 0; $i -lt $list.Count; $i++) { if ($before[$i] -eq $after[$i]) { throw "$($c[0]) does not change $($list[$i].DeviceName)" } }
        }
        Tell 3; Wait-Pumping 600; if (Strips) { throw 'the switch leaves a display lit' }
        Tell 5; Wait-Pumping 2500; Set-Garland @{}
        foreach ($s in $list) { if (-not (On-Display $s.Bounds).Count) { throw "dark after the switch: $($s.DeviceName)" } }
        "edges, thickness, sign, model, light, brightness, backdrop and the switch, displays $($list.Count)"
    }
    [void](Shot "displays-$($list.Count)-$(if ($label -like 'real*') { 'real' } else { 'parts' })" $first.Bounds)
}
# The colors along the left edge of a display, where the branch is.
function Get-Print([Drawing.Rectangle]$b) {
    $r = New-Object Drawing.Rectangle ($b.X + 4), ($b.Y + 120), 30, ($b.Height - 240)
    $bitmap = New-Object Drawing.Bitmap $r.Width, $r.Height; $g = [Drawing.Graphics]::FromImage($bitmap)
    $g.CopyFromScreen($r.Location, [Drawing.Point]::Empty, $r.Size); $g.Dispose()
    $text = New-Object Text.StringBuilder
    for ($y = 0; $y -lt $r.Height; $y += 5) { for ($x = 0; $x -lt $r.Width; $x += 5) { [void]$text.Append($bitmap.GetPixel($x, $y).ToArgb()) } }
    $bitmap.Dispose(); return $text.ToString()
}
$screens = [Windows.Forms.Screen]::AllScreens
$first = [Windows.Forms.Screen]::PrimaryScreen
$work = $first.WorkingArea
$form = $null
$process = Start-Process -FilePath $Exe -ArgumentList '--profile', "`"$folder`"", '--background' -PassThru
try {
    $w = [Diagnostics.Stopwatch]::StartNew()
    while ($script:main -eq [IntPtr]::Zero -and $w.ElapsedMilliseconds -lt 15000) {
        $script:main = [GlowrimTest.Win]::FindWindowW('Glowrim.Main', "Glowrim test $folder"); Wait-Pumping 100
    }
    if ($script:main -eq [IntPtr]::Zero) { throw 'Glowrim has not started' }
    Wait-Pumping 2500
    $plain = @(Windows-Now).Count
    $form = New-Object Windows.Forms.Form
    $form.FormBorderStyle = 'None'; $form.StartPosition = 'Manual'; $form.BackColor = 'DimGray'; $form.Text = 'Glowrim test window'
    $low = New-Object Drawing.Rectangle $work.X, ($work.Y + 80), $work.Width, ($work.Height - 80)
    $form.Bounds = $low; $form.Show(); $form.Bounds = $low; Raise $form

    Step 'Snow follows the motion preference, ignores clicks and releases its windows' {
        function Snow-Windows {
            $h = [IntPtr]::Zero
            while (($h = [GlowrimTest.Win]::FindWindowExW([IntPtr]::Zero, $h, 'Glowrim.Snow', $null)) -ne [IntPtr]::Zero) {
                if ([GlowrimTest.Win]::GetWindow($h, 4) -eq $script:main) { $h }
            }
        }
        $motion = 1
        if (-not [GlowrimTest.Win]::SystemParametersInfoW(0x1042, 0, [ref]$motion, 0)) { throw 'Cannot read motion preference' }
        $expected = if ($motion -and -not [Windows.Forms.SystemInformation]::TerminalServerSession) { $screens.Count } else { 0 }
        if ($env:GITHUB_ACTIONS -eq 'true' -and $expected -lt 1) { throw 'Snow needs an animated local runner desktop' }
        function Expect-Snow([int]$count) {
            $wait = [Diagnostics.Stopwatch]::StartNew()
            do {
                Wait-Pumping 100
                $fields = @(Snow-Windows)
                if ($fields.Count -eq $count -and -not @($fields | Where-Object { -not [GlowrimTest.Win]::IsWindowVisible($_) }).Count) { return }
            } while ($wait.ElapsedMilliseconds -lt 6000)
            throw "Expected $count visible snow windows, found $($fields.Count) handles"
        }
        try {
            Set-Garland @{ snow = 'true'; hide = 'false'; more = ',"calmWhileTyping":false' }
            $fields = @(Snow-Windows)
            if ($fields.Count -ne $expected) { throw "Snow windows: $($fields.Count), expected $expected" }
            foreach ($h in $fields) {
                $style = [GlowrimTest.Win]::GetWindowLongW($h, -20)
                if (($style -band 0x080800A8) -ne 0x080800A8 -or -not [GlowrimTest.Win]::IsWindowVisible($h)) { throw 'Bad snow window style or visibility' }
            }
            $p = New-Object GlowrimTest.Win+Drawing_Point
            $p.X = $low.X + $low.Width / 2; $p.Y = $low.Y + $low.Height / 2
            if ([GlowrimTest.Win]::WindowFromPoint($p) -ne $form.Handle) { throw 'Snow blocked a click' }
            if ($expected) {
                try {
                    foreach ($power in 65, 101) {
                        if ((Send 0x801E $power) -ne 1) { throw 'Power simulation unavailable' }
                        Expect-Snow $expected
                        if ((Ask 12) -ne [int]($power -le 100)) { throw "Wrong power state $power" }
                        if (@(Snow-Windows | Where-Object { $fields -notcontains $_ }).Count) { throw 'Power switch replaced the snow window' }
                    }
                } finally { [void](Send 0x801E 255) }
                Tell 3
                Expect-Snow 0
                Wait-Pumping 1200
                if (Ask 9) { throw 'Animation timer still running while hidden' }
                Tell 5
                Expect-Snow $expected
                # Send simulated sleep and session notifications only to this test instance.
                foreach ($pair in @(0x218, 4, 18), @(0x2B1, 7, 8)) {
                    [void](Send $pair[0] $pair[1])
                    try { Expect-Snow 0 } finally { [void](Send $pair[0] $pair[2]) }
                    Expect-Snow $expected
                }
                try {
                    foreach ($n in 2, 3, 1) {
                        if ((Send 0x801F $n) -ne 1 -or -not (Wait-Count $n)) { throw "Display count $n" }
                        Expect-Snow $n
                    }
                } finally {
                    [void](Send 0x801F 0)
                    if (-not (Wait-Count $screens.Count)) { throw 'Display restore failed' }
                }
                Expect-Snow $expected
            }
        } finally { Set-Garland @{} }
        if (@(Snow-Windows).Count) { throw 'Snow window left behind' }
        "Snow windows: $expected, then zero"
    }

    # Width of the letters without the border is 26% of the free area, the window is a little wider.
    foreach ($case in @(@('marquee', 1, 'en'), @('neon', 2, 'en'), @('wire-en', 3, 'en'), @('wire-ru', 3, 'ru'))) {
        Step "Sign $($case[0]): a window of its own, in the middle, on top, clicks go through" {
            Set-Garland @{ sign = $case[1]; language = $case[2] }
            $all = @(Windows-Now)
            if ($all.Count -ne $plain + $screens.Count) { throw "windows $($all.Count), without the sign $plain" }
            $s = @($all | Where-Object { $first.Bounds.Contains([int]($_.X + $_.W / 2), [int]($_.Y + $_.H / 2)) })[0]
            $part = $s.W / $work.Width
            if ($part -lt .26 -or $part -gt .34) { throw "the first window is $($s.W) x $($s.H), $part of the width" }
            if ([Math]::Abs($s.X + $s.W / 2 - $work.X - $work.Width / 2) -gt 2) { throw "not in the middle, x $($s.X)" }
            $style = [GlowrimTest.Win]::GetWindowLongW($s.Handle, -20)
            if (($style -band 0x080800A8) -ne 0x080800A8) { throw ('styles {0:X}' -f $style) }
            $p = New-Object GlowrimTest.Win+Drawing_Point; $p.X = $s.X + $s.W / 2; $p.Y = $s.Y + $s.H * 2 / 3
            if ([GlowrimTest.Win]::WindowFromPoint($p) -ne $form.Handle) { throw 'a click does not reach the window below' }
            $picture = Shot "sign-$($case[0])" (New-Object Drawing.Rectangle ($s.X - 100), $work.Y, ($s.W + 200), ($s.Y + $s.H + 60 - $work.Y))
            # Columns with a letter in them, below the edge of the plain window. Script letters are thin and of different height.
            $low1 = [Math]::Max($s.Y + [int]($s.H * .3), $low.Y + 2) - $work.Y; $low2 = $s.Y + [int]($s.H * .9) - $work.Y
            $lit = 0
            for ($x = 100; $x -lt $picture.Width - 100; $x += 2) { for ($y = $low1; $y -lt $low2; $y += 2) {
                $c = $picture.GetPixel($x, $y); if ([Math]::Abs($c.R - 105) + [Math]::Abs($c.B - 105) -gt 40) { $lit++; break }
            } }
            $picture.Dispose()
            if ($lit -lt 40) { throw "letters are not seen, $lit columns" }
            '{0} x {1}, {2:P0} of the width' -f $s.W, $s.H, $part
        }
    }
    Step 'No top branch: no sign' {
        Set-Garland @{ sign = 1; edges = 4 }
        $bottom = @(Windows-Now).Count; Set-Garland @{ sign = 0; edges = 4 }
        if ($bottom -ne @(Windows-Now).Count) { throw "windows $bottom" }
        "windows $bottom"
    }
    # Version 0.2 has no choice of displays. A choice saved by an earlier build must not darken anything.
    Test-Displays $screens 'real display'

    # The runner has one display. A test message cuts it into two or three rectangles and Glowrim takes them for
    # displays. The windows are real, but different scales and a real cable are not checked by this.
    foreach ($n in 2, 3) {
        $script:parts = @()
        Step "Stand-in displays: $n" {
            if ((Send 0x801F $n) -ne 1) { throw 'the test message is not known' }
            if (-not (Wait-Count $n)) { throw "garlands $(Ask 8), not $n" }
            $script:parts = Get-Parts $n; "garlands $n"
        }
        if ($script:parts.Count) { Test-Displays $script:parts "$n stand-in displays" }
    }
    if ($script:parts.Count) {
        Step 'A display goes away and comes back: no windows are left behind' {
            Set-Garland @{ sign = 1 }; $full = @(Windows-Now); $handles = @((On-Display $script:parts[0].Bounds) | ForEach-Object { $_.Handle })
            foreach ($round in 1..5) {
                foreach ($n in 2, 1, 3) {
                    [void](Send 0x801F $n); if (-not (Wait-Count $n)) { throw "garlands $(Ask 8), not $n" }; Wait-Pumping 700
                    $areas = Get-Parts $n; $now = @(Windows-Now)
                    $lost = @($now | Where-Object { $w1 = $_; -not @($areas | Where-Object { $_.Bounds.Contains([int]($w1.X + $w1.W / 2), [int]($w1.Y + $w1.H / 2)) }).Count })
                    if ($lost.Count) { throw "windows on a display that is away: $($lost.Count), displays $n" }
                    if ((Ask 3) -ne $now.Count) { throw "windows $($now.Count), Glowrim counts $(Ask 3)" }
                }
            }
            $end = @(Windows-Now); $same = @((On-Display $script:parts[0].Bounds) | Where-Object { $handles -contains $_.Handle }).Count
            if ($end.Count -ne $full.Count) { throw "windows $($end.Count), at first $($full.Count)" }
            if ($same -ne $handles.Count) { throw "the display that stayed was built again, the same windows $same of $($handles.Count)" }
            "15 changes, windows $($end.Count), the first display kept its $same"
        }
        Step 'Back to the real display' {
            [void](Send 0x801F 0); if (-not (Wait-Count $screens.Count)) { throw "garlands $(Ask 8)" }
            Set-Garland @{}; $n = @(Windows-Now).Count; if ($n -ne $plain) { throw "windows $n, at first $plain" }
            "windows $n"
        }
    }

    # The strip left of the middle, 45 pixels and more below the edge. The scale of the server is 100%.
    function Covered([string]$name) {
        $picture = Shot $name (New-Object Drawing.Rectangle ($work.X + [int]($work.Width * .15)), $work.Y, 300, 160)
        $n = 0
        for ($y = 45; $y -lt 78; $y += 3) { for ($x = 0; $x -lt 300; $x += 3) {
            $a = $picture.GetPixel($x, $y)
            if ($script:up) { if ([Math]::Abs($a.R - 105) + [Math]::Abs($a.G - 105) + [Math]::Abs($a.B - 105) -gt 40) { $n++ } }
            elseif ($a.G -gt $a.B + 8) { $n++ } # needles
        } }
        $picture.Dispose()
        return $n
    }
    foreach ($hide in 'true', 'false') {
        Step "The top branch goes up over a maximized window and comes back (full screen option: $hide)" {
            $form.Bounds = $low; Raise $form
            Set-Garland @{ hide = $hide }
            Wait-Pumping 2500
            $script:up = $false; $rest = Covered "branch-rest-$hide"
            $form.Bounds = $work; Raise $form; Wait-Pumping 3300
            if ((Ask 7) -ne 0) { throw "hidden, reason $(Ask 7)" }
            $script:up = $true; $over = Covered "branch-up-$hide"
            $form.Bounds = $low; Wait-Pumping 3300
            $script:up = $false; $back = Covered "branch-back-$hide"
            $text = "points with needles: at rest $rest, up $over, back $back"
            if ($rest -lt 100 -or $over -gt 5 -or $back -lt 100) { throw $text }
            $text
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
    if ($form) { $form.Close() }
    if (-not $process.HasExited) { $process.Kill() }
    $head = '### Sign, displays, the top branch over a maximized window', '', '| Check | Result | Details |', '|---|---|---|'
    [IO.File]::WriteAllLines((Join-Path $Out 'sign-displays.md'), [string[]]($head + $rows), (New-Object Text.UTF8Encoding $false))
}
if ($script:failed) { exit 1 }
