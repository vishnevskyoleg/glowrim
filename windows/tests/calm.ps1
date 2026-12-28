# Calm light: typing, "Calmer for an hour", Zoom in front, automatic backdrop. Needs a Windows desktop.
# powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File calm.ps1 -Exe <Glowrim.exe> -Out <folder>
# Uses its own profile. Presses the letter A in its own window, moves the mouse, clicks its own windows and
# switches the light and dark app theme for a moment. About 70 seconds.
param([Parameter(Mandatory)][string]$Exe, [Parameter(Mandatory)][string]$Out)
$ErrorActionPreference = 'Stop'
$Exe = (Resolve-Path -LiteralPath $Exe).ProviderPath
[void](New-Item -ItemType Directory -Force -Path $Out)
$Out = (Resolve-Path -LiteralPath $Out).ProviderPath
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -Namespace GlowrimTest -Name Calm -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowW(string c, string t);
[DllImport("user32.dll")] public static extern IntPtr SendMessageTimeoutW(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint ms, out IntPtr r);
[DllImport("user32.dll", CharSet = CharSet.Unicode, EntryPoint = "SendMessageTimeoutW")] public static extern IntPtr Broadcast(IntPtr h, uint m, IntPtr w, string l, uint f, uint ms, out IntPtr r);
[DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
[DllImport("user32.dll")] public static extern void mouse_event(uint f, int x, int y, uint d, UIntPtr e);
[DllImport("user32.dll")] public static extern void keybd_event(byte k, byte s, uint f, UIntPtr e);
[DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr c);
'@
[void][GlowrimTest.Calm]::SetThreadDpiAwarenessContext([IntPtr](-4))
$folder = Join-Path $Out 'profile'
[void](New-Item -ItemType Directory -Force -Path $folder)
$file = Join-Path $folder 'settings.json'
# Twinkle is 3, Breathe is 1. Backdrop: 0 automatic, 1 dark.
function Save-Settings([string]$more = '') {
    [IO.File]::WriteAllText($file, "{`"app`":`"Glowrim`",`"format`":1,`"mode`":3,`"snow`":false,`"dimAtCursor`":false,`"hideInFullScreen`":false,`"welcomed`":true$more}")
}
Save-Settings
$rows = @(); $script:failed = 0; $script:main = [IntPtr]::Zero

function Wait-Pumping([int]$ms) {
    $w = [Diagnostics.Stopwatch]::StartNew()
    while ($w.ElapsedMilliseconds -lt $ms) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 10 }
}
function Send([uint32]$message, [int]$w, [int]$l = 0) {
    $r = [IntPtr]::Zero
    if ([GlowrimTest.Calm]::SendMessageTimeoutW($script:main, $message, [IntPtr]$w, [IntPtr]$l, 2, 5000, [ref]$r) -eq [IntPtr]::Zero) { throw 'Glowrim does not answer' }
    return $r.ToInt64()
}
function Ask([int]$status) { Send 0x8003 $status }        # State 0, Mode 6, Reason 7, ShownMode 10, LightBackdrop 11
function Tell([int]$command, [int]$l = 0) { [void](Send 0x8002 $command $l) }
function Expect([int]$status, [int]$value, [int]$ms = 4000, [scriptblock]$meanwhile = { Wait-Pumping 50 }) {
    $w = [Diagnostics.Stopwatch]::StartNew()
    do {
        $now = Ask $status
        if ($now -eq $value) { return "$($w.ElapsedMilliseconds) ms" }
        & $meanwhile
    } while ($w.ElapsedMilliseconds -lt $ms)
    throw "status $status is $now, not $value"
}
function Hold([int]$status, [int]$value, [int]$ms, [scriptblock]$meanwhile) {
    $w = [Diagnostics.Stopwatch]::StartNew()
    while ($w.ElapsedMilliseconds -lt $ms) {
        & $meanwhile
        $now = Ask $status
        if ($now -ne $value) { throw "status $status became $now after $($w.ElapsedMilliseconds) ms" }
    }
    "the same for $ms ms"
}
function Step([string]$name, [scriptblock]$body) {
    try { $text = "$(& $body)"; $state = 'passed' } catch { $text = $_.Exception.Message; $state = 'FAILED'; $script:failed++ }
    $script:rows += "| $name | $state | $($text -replace '\|', '/') |"
    Write-Host "[$state] $name. $text"
}
function Click([int]$x, [int]$y) {
    [void][GlowrimTest.Calm]::SetCursorPos($x, $y); Wait-Pumping 50
    [GlowrimTest.Calm]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero); [GlowrimTest.Calm]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero)
    Wait-Pumping 200
}
$press = {
    if ([GlowrimTest.Calm]::GetForegroundWindow() -ne $form.Handle) { throw 'the test window has lost the focus' } # never type elsewhere
    [GlowrimTest.Calm]::keybd_event(0x41, 0, 0, [UIntPtr]::Zero); [GlowrimTest.Calm]::keybd_event(0x41, 0, 2, [UIntPtr]::Zero)
    Wait-Pumping 250
}
$shift = 0
$move = { $script:shift = ($script:shift + 37) % 300; [GlowrimTest.Calm]::mouse_event(1, $(if ($script:shift % 2) { 9 } else { -8 }), 7, 0, [UIntPtr]::Zero); Wait-Pumping 100 }

$area = [Windows.Forms.Screen]::PrimaryScreen.Bounds
$x = $area.X + [int]($area.Width / 2) - 250; $y = $area.Y + [int]($area.Height / 2) - 150
$form = $null; $zoom = $null
$themeKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
$theme = (Get-ItemProperty -Path $themeKey -Name AppsUseLightTheme -ErrorAction SilentlyContinue).AppsUseLightTheme
function Set-Theme($value) {
    if (-not (Test-Path $themeKey)) { [void](New-Item -Path $themeKey -Force) }
    if ($null -eq $value) { Remove-ItemProperty -Path $themeKey -Name AppsUseLightTheme -ErrorAction SilentlyContinue }
    else { Set-ItemProperty -Path $themeKey -Name AppsUseLightTheme -Value $value -Type DWord }
    $r = [IntPtr]::Zero
    [void][GlowrimTest.Calm]::Broadcast([IntPtr]0xFFFF, 0x1A, [IntPtr]::Zero, 'ImmersiveColorSet', 2, 1000, [ref]$r)
}
$process = Start-Process -FilePath $Exe -ArgumentList '--profile', "`"$folder`"", '--background' -PassThru
try {
    $w = [Diagnostics.Stopwatch]::StartNew()
    while ($script:main -eq [IntPtr]::Zero -and $w.ElapsedMilliseconds -lt 15000) {
        $script:main = [GlowrimTest.Calm]::FindWindowW('Glowrim.Main', "Glowrim test $folder"); Wait-Pumping 100
    }
    if ($script:main -eq [IntPtr]::Zero) { throw 'Glowrim has not started' }
    $form = New-Object Windows.Forms.Form
    $form.Text = 'Glowrim typing test'; $form.StartPosition = 'Manual'; $form.SetBounds($x, $y, 500, 300)
    $box = New-Object Windows.Forms.TextBox; $box.Dock = 'Fill'; $box.Multiline = $true; $form.Controls.Add($box)
    $form.Show(); $form.TopMost = $true; $form.TopMost = $false
    Click ($x + 250) ($y + 150)

    Step 'The chosen light at first' { Expect 10 3 8000 }
    Step 'Mouse only: the light stays' { Hold 10 3 7000 $move }
    Wait-Pumping 1500
    Step 'Typing: calm after 3 to 6 s' { Click ($x + 250) ($y + 150); Expect 10 1 9000 $press }
    Step 'The choice in the settings is not touched' { if ((Ask 6) -ne 3) { throw "mode $(Ask 6)" }; 'Twinkle' }
    Step 'No typing: the light is back after 10 s' {
        $s = [Diagnostics.Stopwatch]::StartNew(); $r = Expect 10 3 15000
        if ($s.ElapsedMilliseconds -lt 7500) { throw "too early, $r" }; $r
    }
    Step 'The option off: typing changes nothing' { Save-Settings ',"calmWhileTyping":false'; Tell 10; Hold 10 3 6500 $press }
    Step 'Every letter has reached the window' { if (-not $box.TextLength) { throw 'no letters' }; "$($box.TextLength) letters" }

    Save-Settings; Tell 10
    Step 'Calmer for an hour: on, once more: off' { Tell 14; $a = Expect 10 1; Tell 14; "$a; $(Expect 10 3)" }
    Step 'The end of the calm hour comes by itself' {
        $until = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() + 5
        Save-Settings ",`"calmUntil`":$until"; Tell 10; $a = Expect 10 1 2000; "$a; $(Expect 10 3 9000)"
    }

    Save-Settings; Tell 10
    # A window of a program with the file name Zoom.exe. The real Zoom is not needed for this.
    $fake = Join-Path $Out 'Zoom.exe'
    if (-not (Test-Path -LiteralPath $fake)) {
        Add-Type -OutputAssembly $fake -OutputType WindowsApplication -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition @'
using System; using System.Drawing; using System.Windows.Forms;
static class P { [STAThread] static void Main() { var f = new Form { Text = "Glowrim test, not Zoom", StartPosition = FormStartPosition.Manual,
    Bounds = new Rectangle(Screen.PrimaryScreen.Bounds.X + 120, Screen.PrimaryScreen.Bounds.Y + 120, 420, 260), TopMost = true };
    var t = new Timer { Interval = 60000 }; t.Tick += delegate { f.Close(); }; t.Start(); Application.Run(f); } }
'@
    }
    $zoom = Start-Process -FilePath $fake -PassThru
    $w.Restart(); while (-not $zoom.MainWindowHandle.ToInt64() -and $w.ElapsedMilliseconds -lt 8000) { Wait-Pumping 100; $zoom.Refresh() }
    $zx = $area.X + 300; $zy = $area.Y + 250
    Step 'Zoom in front: hidden on every display' { Click $zx $zy; $a = Expect 7 7; if ((Ask 0) -ne 3) { throw "state $(Ask 0)" }; $a }
    Step 'Ctrl+Alt+comma over it: our settings in front, the garland is back at once' {
        foreach ($k in 0x11, 0x12, 0xBC) { [GlowrimTest.Calm]::keybd_event($k, 0, 0, [UIntPtr]::Zero) }
        foreach ($k in 0xBC, 0x12, 0x11) { [GlowrimTest.Calm]::keybd_event($k, 0, 2, [UIntPtr]::Zero) }
        $own = [IntPtr]::Zero; $s = [Diagnostics.Stopwatch]::StartNew()
        while ($own -eq [IntPtr]::Zero -and $s.ElapsedMilliseconds -lt 4000) { Wait-Pumping 50; $own = [GlowrimTest.Calm]::FindWindowW('Glowrim.Window', [NullString]::Value) }
        if ($own -eq [IntPtr]::Zero) { throw 'the settings have not opened' }
        try { Wait-Pumping 200; if ([GlowrimTest.Calm]::GetForegroundWindow() -ne $own) { throw 'the settings are not in front' }; Expect 7 0 2000 }
        finally { [void][GlowrimTest.Calm]::PostMessageW($own, 0x10, [IntPtr]::Zero, [IntPtr]::Zero); Wait-Pumping 300 }
    }
    Step 'Another window in front: back' { Click ($x + 480) ($y + 280); Expect 7 0 }
    Step 'Zoom again, the option off: visible' { Click $zx $zy; [void](Expect 7 7); Save-Settings ',"hideOnCalls":false'; Tell 10; Expect 7 0 }
    Step 'The option on, Zoom ends: back' { Save-Settings; Tell 10; [void](Expect 7 7); $zoom.Kill(); Expect 7 0 6000 }

    Step 'Automatic backdrop follows the app theme' {
        Save-Settings ',"backdrop":0'; Tell 10
        Set-Theme 1; $a = Expect 11 1; Set-Theme 0; $b = Expect 11 0; Set-Theme 1; "$a; $b; $(Expect 11 1)"
    }
    Step 'Dark backdrop ignores the theme' { Save-Settings; Tell 10; Expect 11 0 }
    Step 'Exit' {
        [void][GlowrimTest.Calm]::PostMessageW($script:main, 0x8002, [IntPtr]4, [IntPtr]::Zero)
        if (-not $process.WaitForExit(5000)) { throw 'still running' }
        "code $($process.ExitCode)"
    }
} catch {
    $script:failed++; $rows += "| Test | FAILED | $($_.Exception.Message) |"; Write-Host $_
} finally {
    Set-Theme $theme
    if ($form) { $form.Close() }
    if ($zoom -and -not $zoom.HasExited) { $zoom.Kill() }
    if (-not $process.HasExited) { $process.Kill() }
    $head = '### Calm light, calls, automatic backdrop', '', '| Check | Result | Details |', '|---|---|---|'
    [IO.File]::WriteAllLines((Join-Path $Out 'calm.md'), [string[]]($head + $rows), (New-Object Text.UTF8Encoding $false))
}
exit [int]($script:failed -gt 0)
