# Короткий прогон настоящего Harness.cs без человека: окно, снимок, клики, команды, выход.
# Нужен рабочий стол Windows. Только Windows PowerShell 5.1, как на обычном ПК:
# powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File windows/tests/desktop.ps1 -Package <распакованный архив> -Out <папка>
# -CompileOnly собирает Harness и выходит. Сервер GitHub не заменяет обычный ПК: результат справочный.
param([string]$Package, [string]$Out, [switch]$CompileOnly)
$ErrorActionPreference = 'Stop'
$Package = (Resolve-Path -LiteralPath $Package).ProviderPath
[void](New-Item -ItemType Directory -Force -Path $Out)
$Out = (Resolve-Path -LiteralPath $Out).ProviderPath
$exe = Join-Path $Package 'Glowrim.exe'

Add-Type -LiteralPath (Join-Path $Package 'test\Pixels.cs'), (Join-Path $Package 'test\Harness.cs') -ReferencedAssemblies 'System', 'System.Drawing', 'System.Windows.Forms' -IgnoreWarnings
Write-Host "Harness.cs собран, PowerShell $($PSVersionTable.PSVersion)"
if ($CompileOnly) { exit 0 }
Add-Type -Namespace GlowrimTest -Name Front -MemberDefinition '[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow(); [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);'

$rows = @(); $script:failed = 0
function Add-Row([string]$name, [string]$status, [string]$detail) {
    $script:rows += "| $name | $status | $($detail -replace '\|', '/' -replace '\s+', ' ') |"
    Write-Host "[$status] $name. $detail"
    if ($status -eq 'не прошло') { $script:failed++ }
}
# Шаг возвращает текст при успехе, бросает исключение при ошибке, начинает текст с «-» если проверить нельзя.
function Step([string]$name, [scriptblock]$body) {
    try {
        $text = "$(& $body)"
        if ($text.StartsWith('-')) { Add-Row $name 'не проверено' $text.Substring(1).Trim() } else { Add-Row $name 'прошло' $text }
    } catch {
        $e = $_.Exception; while ($e.InnerException) { $e = $e.InnerException }
        if ($e.GetType().Name -in 'ObstructedException', 'StoppedException') { Add-Row $name 'не проверено' $e.Message }
        else { Add-Row $name 'не прошло' "$($e.GetType().Name): $($e.Message)" }
    }
}
function Save-Shot([int[]]$data, [string]$file) {
    [IO.File]::WriteAllBytes((Join-Path $Out $file), [Convert]::FromBase64String([GlowrimTest.Harness]::Png($data, 544, 248)))
}
function Invoke-Glowrim([string]$arguments) {
    $r = [GlowrimTest.Harness]::Launch($exe, $arguments, 20000, 10000, $false)
    if (-not $r.Exited) { throw "«$arguments»: процесс не закончился" }
    return $r.ExitCode
}

$opened = $false
try {
    [GlowrimTest.Harness]::Dpi()
    Step 'Среда' {
        "$((Get-CimInstance Win32_OperatingSystem).Caption), экран $([GlowrimTest.Harness]::Monitors() -join '; '), сеанс $((Get-Process -Id $PID).SessionId), Explorer запущен: $([bool](Get-Process explorer -ErrorAction SilentlyContinue))"
    }
    Step 'Тестовое окно' { [GlowrimTest.Harness]::Open(); $script:opened = $true; [GlowrimTest.Harness]::Begin(); 'открылось' }
    if ($opened) {
        Step 'Запуск' {
            $r = [GlowrimTest.Harness]::Launch($exe, '--steady', 20000, 15000, $true)
            if (-not $r.Started) { throw "не запустился, код Windows $($r.NativeError)" }
            if ($r.Exited) { throw "сразу закрылся, код $($r.ExitCode)" }
            $i = [GlowrimTest.Harness]::Find()
            if (-not $i) { throw 'окна нет' }
            if ($i.Width -ne 512 -or $i.Height -ne 224 -or -not $i.Visible -or -not $i.AbovePad) { throw "$($i.Width)x$($i.Height), видно $($i.Visible), выше тестового окна $($i.AbovePad)" }
            '{0}x{1} в точке {2};{3}, стили 0x{4:X8}' -f $i.Width, $i.Height, $i.X, $i.Y, $i.Style
        }
        Step 'Прозрачность на экране' {
            $colors = -1, -16777216, -15189808
            $empty = New-Object 'int[][]' 3; $shot = New-Object 'int[][]' 3
            [void][GlowrimTest.Harness]::Command(3)
            for ($n = 0; $n -lt 3; $n++) { [GlowrimTest.Harness]::Ground($colors[$n], $false); $empty[$n] = [GlowrimTest.Harness]::Grab(544, 248) }
            [void][GlowrimTest.Harness]::Command(1)
            for ($n = 0; $n -lt 3; $n++) {
                [GlowrimTest.Harness]::Ground($colors[$n], $false); $shot[$n] = [GlowrimTest.Harness]::Grab(544, 248)
                Save-Shot $shot[$n] ('desktop-{0}.png' -f ('white', 'black', 'blue')[$n])
            }
            $others = New-Object 'int[][]' 1; $others[0] = $shot[2]
            $back = New-Object 'int[][]' 1; $back[0] = $empty[2]
            $a = [GlowrimTest.Pixels]::Analyze(544, 248, $shot[0], $shot[1], $empty[0], $empty[1], $others, $back)
            $text = 'с расчетом совпало {0:N2}% пикселей, плотных {1}, прозрачных {2}' -f (100 * $a.BlendShare), $a.Opaque, $a.Clear
            if ($a.BlendShare -lt 0.995 -or $a.Opaque -lt 5000 -or $a.Clear -lt 5000) { throw $text }
            $text
        }
        Step 'Частота мерцания' {
            [void][GlowrimTest.Harness]::Command(2)
            $from = Get-Date; $f = [GlowrimTest.Harness]::Frames(); Start-Sleep -Seconds 6
            $fps = ([GlowrimTest.Harness]::Frames() - $f) / ((Get-Date) - $from).TotalSeconds
            $text = '{0:N1} кадра в секунду, отказов {1}' -f $fps, [GlowrimTest.Harness]::Skipped()
            if ($fps -lt 11 -or $fps -gt 18) { throw $text }
            $text
        }
        # Guard ждет человека, если тестовое окно не активно, поэтому сначала смотрим сами.
        [uint32]$front = 0
        [void][GlowrimTest.Front]::GetWindowThreadProcessId([GlowrimTest.Front]::GetForegroundWindow(), [ref]$front)
        $points = [int[]](0..99 | ForEach-Object { $k = $_ * 37 % 100; (10 + 22 * [int][Math]::Floor($k / 10)) * 512 + 20 + 50 * ($k % 10) })
        $where = [int[]](@(3) * 100)
        foreach ($kind in 'left', 'right', 'double', 'wheel', 'drag') {
            Step "Сквозь ветку, $kind" {
                if ($front -ne $PID) { return '- тестовое окно не активно, ввод отправлять нельзя' }
                $r = [GlowrimTest.Harness]::Click($kind, $points, $where, 512, $kind)
                $text = "$($r.Received) из $($r.Sent)"
                if ($r.Received -ne $r.Planned) { throw "$text, первая потеря $($r.FirstMiss)" }
                $text
            }
        }
        Step 'GDI и USER' {
            $first = $null
            for ($n = 0; $n -lt 30; $n++) {
                foreach ($m in 1, 2, 3, 5) { [void][GlowrimTest.Harness]::Command($m) }
                if ($n -eq 4) { $first = [GlowrimTest.Harness]::Measure() }
            }
            $last = [GlowrimTest.Harness]::Measure()
            $text = "GDI $($first.Gdi) и $($last.Gdi), USER $($first.User) и $($last.User)"
            if ($first.Gdi -le 0) { return "- Windows не отдала число объектов" }
            if ($last.Gdi - $first.Gdi -gt 2 -or $last.User - $first.User -gt 2) { throw $text }
            $text
        }
        Step 'Команды и вторая копия' {
            $codes = foreach ($c in '--hide', '--show', '--steady', '--twinkle', '') { Invoke-Glowrim $c }
            $count = @(Get-Process -Name Glowrim -ErrorAction SilentlyContinue).Count
            $text = "коды $($codes -join ' '), процессов $count"
            if (@($codes | Where-Object { $_ -ne 0 }).Count -or $count -ne 1) { throw $text }
            $text
        }
        Step 'Выход' {
            $code = Invoke-Glowrim '--exit'
            $gone = [GlowrimTest.Harness]::EnsureGone(5000)
            if ($code -ne 0 -or -not $gone) { throw "код $code, закрылся сам: $gone" }
            'код 0, процесс закрылся'
        }
    }
} finally {
    if ($opened) {
        try { [void][GlowrimTest.Harness]::EnsureGone(1000) } catch { Write-Host $_ }
        [GlowrimTest.Harness]::Close()
    }
    $head = '### Рабочий стол раннера, справочно', '', '| Проверка | Итог | Подробности |', '|---|---|---|'
    [IO.File]::WriteAllLines((Join-Path $Out 'desktop.md'), [string[]]($head + $rows), (New-Object Text.UTF8Encoding $false))
}
if ($failed) { exit 1 }
