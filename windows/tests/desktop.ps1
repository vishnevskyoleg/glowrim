# Настоящая программа на рабочем столе раннера, без человека. Стенд Harness.cs тот же, что в архиве для людей.
# powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File windows/tests/desktop.ps1 -Exe <Glowrim.exe> -Out <папка> -Scenario look
# Сценарии: look (шесть моделей на разных фонах), input (1000 действий мышью по четырем краям), screens (разрешение и масштаб),
# hide (полный экран, развернутое окно, скрытие), load (CPU, память, кадры), models (30 смен модели, все режимы).
# Раннер это Windows Server без видеокарты: обычный ПК он не заменяет. -CompileOnly собирает стенд и выходит.
param([string]$Exe, [string]$Out, [ValidateSet('look', 'input', 'screens', 'hide', 'load', 'models')][string]$Scenario = 'look', [switch]$CompileOnly, [int]$Seconds = 60)
$ErrorActionPreference = 'Stop'
# В репозитории файлы без BOM, а компилятор .NET Framework без него портит кириллицу. В архив BOM добавляет build.py.
$code = foreach ($f in '../package/test/Pixels.cs', '../package/test/Harness.cs', 'Desk.cs') {
    $to = Join-Path ([IO.Path]::GetTempPath()) ('glowrim-' + $Scenario + '-' + [IO.Path]::GetFileName($f))
    [IO.File]::WriteAllText($to, [IO.File]::ReadAllText((Join-Path $PSScriptRoot $f)), (New-Object Text.UTF8Encoding $true)); $to
}
Add-Type -LiteralPath $code -ReferencedAssemblies 'System', 'System.Drawing', 'System.Windows.Forms' -IgnoreWarnings
Write-Host "Стенд собран, PowerShell $($PSVersionTable.PSVersion)"
if ($CompileOnly) { exit 0 }
$H = [GlowrimTest.Harness]; $P = [GlowrimTest.Pixels]
[void](New-Item -ItemType Directory -Force -Path $Out)
$Out = (Resolve-Path -LiteralPath $Out).ProviderPath
$Exe = (Resolve-Path -LiteralPath $Exe).ProviderPath
$H::Profile = Join-Path $Out "профиль $Scenario"
$models = 'fir', 'cedar', 'spruce', 'snowsilver', 'whitesnow', 'sprucecluster'
$modes = @(@(3, 'twinkle'), @(0, 'steady'), @(6, 'candle'), @(1, 'breathe'), @(4, 'wave'), @(5, 'sparks'), @(2, 'chase'), @(8, 'festive'))

$rows = @(); $failed = 0
function Add-Row([string]$name, [string]$status, [string]$detail) {
    $script:rows += "| $name | $status | $($detail -replace '\|', '/' -replace '\s+', ' ') |"
    Write-Host "[$status] $name. $detail"
    if ($status -eq 'не прошло') { $script:failed++ }
}
# Шаг возвращает текст при успехе, бросает исключение при ошибке, начинает текст с «-», если проверить нельзя.
function Step([string]$name, [scriptblock]$body) {
    try {
        $text = "$(& $body)"
        if ($text.StartsWith('-')) { Add-Row $name 'не проверено' $text.Substring(1).Trim() } else { Add-Row $name 'прошло' $text }
    } catch {
        $e = $_.Exception; while ($e.InnerException) { $e = $e.InnerException }
        # Стенд должен работать на раннере всегда, поэтому помеха тоже останавливает сборку: иначе проверка тихо исчезнет.
        Add-Row $name 'не прошло' "$($e.Message) (строка $($_.InvocationInfo.ScriptLineNumber))"
    }
}
function Need([bool]$ok, [string]$text) { if (-not $ok) { throw $text } }
function Save-Shot([int[]]$data, [string]$file) {
    [IO.File]::WriteAllBytes((Join-Path $Out $file), [Convert]::FromBase64String($H::Png($data, $H::WorkWidth, [int]($data.Length / $H::WorkWidth))))
}
function Invoke-Glowrim([string]$option) {
    $r = $H::Launch($Exe, $H::Arguments($option), 20000, 10000, $false)
    if (-not $r.Exited) { throw "«$option»: процесс не закончился" }
    return $r.ExitCode
}
function Start-Glowrim([string]$settings) {
    $H::Store($settings)
    $r = $H::Launch($Exe, $H::Arguments('--background'), 20000, 15000, $true)
    Need $r.Started "не запустился, код Windows $($r.NativeError)"
    Need (-not $r.Exited) "сразу закрылся, код $($r.ExitCode)"
    Start-Sleep -Milliseconds 3200 # огни зажигаются по кругу 2,6 с
}
function Get-Middle([double[]]$v) { return @($v | Sort-Object)[[int][Math]::Floor($v.Count / 2)] }

# ---------- вид ----------

function Test-Look {
    $H::Clean($true)
    $colors = -1, -16777216, -15189808
    $names = 'white', 'black', 'blue'
    Step 'Свет неподвижен без анимации Windows' {
        [void][Desk]::Animations($false); Start-Sleep -Seconds 1
        $H::Ground(-16777216, $false)
        $a = $H::Grab(); Start-Sleep -Seconds 2; $b = $H::Grab()
        $n = $P::CountDifferent($a, $b, 0); $tick = $H::Status(9)
        [void][Desk]::Animations($true); Start-Sleep -Seconds 1
        Need ($n -eq 0 -and $tick -eq 0) "изменилось пикселей $n, таймер кадров $tick"
        'за 2 с ни один пиксель не изменился, таймер кадров стоит'
    }
    # Дальше свет стоит на одном мгновении мерцания: снимки на трех фонах сравниваются точно.
    [void]$H::Freeze($true)
    [void]$H::Command(3)
    $empty = New-Object 'int[][]' 3
    for ($n = 0; $n -lt 3; $n++) { $H::Ground($colors[$n], $false); $empty[$n] = $H::Grab() }
    [void]$H::Command(5)
    for ($m = 0; $m -lt 6; $m++) {
        Step "Модель $($models[$m]), весь периметр" {
            Need ($H::Model($m)) 'модель не сменилась'
            $H::Require(0)
            $g = $H::Geometry(0); if ($g) { throw $g }
            $shot = New-Object 'int[][]' 3
            for ($n = 0; $n -lt 3; $n++) {
                $H::Ground($colors[$n], $false); $shot[$n] = $H::Grab()
                if ($n -lt 2 -or $m -eq 2) { Save-Shot $shot[$n] "$($models[$m])-$($names[$n]).png" }
            }
            $others = New-Object 'int[][]' 1; $others[0] = $shot[2]
            $back = New-Object 'int[][]' 1; $back[0] = $empty[2]
            $a = $P::Analyze($H::WorkWidth, $H::WorkHeight, $shot[0], $shot[1], $empty[0], $empty[1], $others, $back)
            $zones = $H::Zones(); $where = ''
            $depth = [int]($H::WorkHeight * 0.095)
            $weak = $P::Weakest($a.Alpha, $H::WorkWidth, $depth, [ref]$where)
            $edge = $P::Border($a.Alpha, $H::WorkWidth, $zones); $outside = $P::Outside($a.Alpha, $H::WorkWidth, $zones)
            $text = 'смешивание совпало у {0:N2}% пикселей, плотных {1}, самое редкое место {2:N0}% ({3}), граница окна до {4} из 255, следов вне окон {5}' -f (100 * $a.BlendShare), $a.Opaque, (100 * $weak), $where, $edge, $outside
            Need ($a.BlendShare -ge 0.995 -and $a.Opaque -ge 20000 -and $weak -ge 0.12 -and $edge -le 26 -and $outside -eq 0) $text
            $text
        }
    }
    [void]$H::Freeze($false)
    $H::Clean($false)
}

# ---------- мышь ----------

function Test-Input {
    $kinds = 'left', 'right', 'double', 'wheel', 'drag'
    Step 'Окна' {
        $i = $H::Find(); $g = $H::Geometry(0); if ($g) { throw $g }
        Need (($i.Style -band 0x080800A8) -eq 0x080800A8) ('стили 0x{0:X8}' -f $i.Style)
        Need ($i.AbovePad -and -not $i.InAltTab) "выше окна теста: $($i.AbovePad), в Alt+Tab: $($i.InAltTab)"
        "полос $($i.Shown), все поверх окна теста, пропускают мышь, в Alt+Tab не попадают"
    }
    # Точки берем со снимка: половина в хвое и лампах, половина в просветах внутри окон Glowrim.
    [void]$H::Freeze($true); $H::Clean($true)
    [void]$H::Command(3)
    $H::Ground(-1, $false); $w0 = $H::Grab(); $H::Ground(-16777216, $false); $b0 = $H::Grab()
    [void]$H::Command(5)
    $b1 = $H::Grab(); $H::Ground(-1, $false); $w1 = $H::Grab()
    $none = New-Object 'int[][]' 0
    $a = $P::Analyze($H::WorkWidth, $H::WorkHeight, $w1, $b1, $w0, $b0, $none, $none)
    [void]$H::Freeze($false); $H::Clean($false)
    $solid = $H::ByEdge($P::Solid($a.Alpha), 25); $clear = $H::ByEdge($P::Empty($a.Alpha), 25)
    $points = [int[]](@($solid) + @($clear)); $where = [int[]](@(0) * @($solid).Count + @(2) * @($clear).Count)
    $H::Begin()
    $H::WatchFocus($true)
    $script:total = 0
    foreach ($kind in $kinds) {
        Step "Сквозь гирлянду, $kind" {
            Need ($points.Count -eq 200) "точек $($points.Count) вместо 200"
            $r = $H::Click($kind, $points, $where, $H::WorkWidth, $kind)
            $text = "$($r.Received) из $($r.Sent), верх $($r.Edges[0]), право $($r.Edges[1]), низ $($r.Edges[2]), лево $($r.Edges[3]); в хвое $($r.OnBranch), в просветах $($r.OnClear)"
            $script:total += $r.Received
            Need ($r.Received -eq $r.Planned -and @($r.Edges | Where-Object { $_ -ne 50 }).Count -eq 0) "$text, первая потеря $($r.FirstMiss)"
            $text
        }
    }
    $H::WatchFocus($false)
    Step 'Всего действий и фокус' {
        Need ($script:total -eq 1000 -and $H::FocusToGlowrim -eq 0) "дошло $($script:total) из 1000, Glowrim забирал фокус $($H::FocusToGlowrim) раз"
        'дошли все 1000, Glowrim фокус не забирал'
    }
    Step 'Alt+Tab' { $a = $H::AltTab(); if ($a -eq 'other') { return '- на сервере Alt+Tab переключил не окна теста' }; Need ($a -eq 'ok') 'фокус ушел в Glowrim'; 'переключил два окна теста' }
}

# ---------- экраны ----------

function Test-Place([string]$what) {
    $end = (Get-Date).AddSeconds(12)
    do { Start-Sleep -Milliseconds 400; $g = $H::Geometry(0) } while ($g -and (Get-Date) -lt $end)
    if ($g) { throw "$what`: $g" }
    $i = $H::Find(); $m = $H::Screens()[0]
    Need ($i.Strips.Count -eq $H::Status(3)) "$what`: окон $($i.Strips.Count), Glowrim считает $($H::Status(3)). Остались старые"
    return "$($m.Width)x$($m.Height), $([int]($m.Dpi * 100 / 96))%, полос $($i.Shown)"
}
function Test-Screens {
    $start = [Desk]::Mode()
    Write-Host "Режимы экрана: $([Desk]::Modes() -join ', '). Сейчас $start"
    $sizes = @('1920x1080', '2560x1440', '3840x2160', '1280x720', '1024x768' | Where-Object { [Desk]::Modes() -contains $_ })
    try {
        foreach ($s in $sizes) {
            Step "Разрешение $s" {
                $wh = $s.Split('x'); $code = [Desk]::SetMode([int]$wh[0], [int]$wh[1])
                if ($code) { return "- Windows не переключила режим, код $code" }
                $text = Test-Place $s
                $H::MoveTo(0); $H::Clean($true); $H::Ground(-16777216, $false); Save-Shot ($H::Grab()) "screen-$s.png"; $H::Clean($false)
                $text
            }
        }
        foreach ($scale in 125, 150, 200, 100) {
            Step "Масштаб $scale%" {
                [void][Desk]::SetMode(1920, 1080); Start-Sleep -Seconds 1
                $e = [Desk]::SetScale($scale)
                if ($e) { return "- $e" }
                Start-Sleep -Seconds 2
                $dpi = $H::Screens()[0].Dpi
                if ($dpi -ne $scale * 96 / 100) { return "- Windows оставила $([int]($dpi * 100 / 96))%" }
                $text = Test-Place "$scale%"
                $H::MoveTo(0); $H::Clean($true); $H::Ground(-16777216, $false); Save-Shot ($H::Grab()) "scale-$scale.png"; $H::Clean($false)
                $text
            }
        }
        Step 'Панель задач с автоскрытием' {
            [Desk]::AutoHide($true); Start-Sleep -Seconds 2
            $m = $H::Screens()[0]
            if ($m.WorkHeight -ne $m.Height) { [Desk]::AutoHide($false); return '- раннер не спрятал панель задач' }
            try { $a = Test-Place 'панель спрятана'; $order = [Desk]::TaskbarOrder(); if ($order) { throw $order } } finally { [Desk]::AutoHide($false) }
            "$a; панель вернулась: $(Test-Place 'панель на месте')"
        }
        Step 'Чужой сдвиг полосы' {
            $strips = @($H::Find().Strips)
            $moved = @($strips | Where-Object { -not [Desk]::StaysPut($_.Handle) }).Count
            Need ($strips.Count -gt 0 -and $moved -eq 0) "сдвинулись $moved из $($strips.Count)"
            "все $($strips.Count) остались на месте"
        }
        Step 'Рабочая область меньше экрана' {
            $was = [Desk]::WorkArea(); $new = [Desk]::WorkArea()
            $new.L += 60; $new.T += 60; $new.R -= 60
            try {
                if (-not [Desk]::SetWorkArea($new)) { return '- Windows не изменила рабочую область' }
                Start-Sleep -Seconds 3
                $now = [Desk]::WorkArea()
                if ($now.L -ne $new.L -or $now.T -ne $new.T) { return '- Проводник вернул свою рабочую область' }
                $out = @($H::Find().Strips | Where-Object { $_.Visible -and ($_.X -lt $new.L -or $_.Y -lt $new.T -or $_.X + $_.Width -gt $new.R -or $_.Y + $_.Height -gt $new.B) }).Count
                Need ($out -eq 0) "за пределами новой области полос $out"
                'с отступом 60 точек слева, сверху и справа все полосы внутри'
            } finally { [void][Desk]::SetWorkArea($was); Start-Sleep -Seconds 3 }
        }
        Step '20 смен разрешения, окна и GDI' {
            $pair = @($sizes | Select-Object -First 2)
            if ($pair.Count -lt 2) { return '- второго разрешения нет' }
            for ($n = 0; $n -lt 20; $n++) {
                $wh = $pair[$n % 2].Split('x'); [void][Desk]::SetMode([int]$wh[0], [int]$wh[1])
                [void](Test-Place "смена $n")
                if ($n -eq 5) { $first = $H::Measure() } elseif ($n -eq 19) { $last = $H::Measure() }
            }
            $text = 'GDI {0} и {1}, USER {2} и {3}, память {4:N1} и {5:N1} МБ' -f $first.Gdi, $last.Gdi, $first.User, $last.User, $first.PrivateMb, $last.PrivateMb
            Need ($last.Gdi - $first.Gdi -le 2 -and $last.User - $first.User -le 2 -and $last.PrivateMb - $first.PrivateMb -le 8) $text
            $text
        }
    } finally {
        [void][Desk]::SetScale(100)
        $wh = $start.Split('x'); [void][Desk]::SetMode([int]$wh[0], [int]$wh[1])
    }
}

# ---------- скрытие ----------

function Test-Hide {
    $FULL = 3 # Reason::FullScreen
    Step 'Полный экран прячет гирлянду' {
        $H::FullScreen(0, $true)
        $gone = $H::WaitShown(0, $false, 4000); $why = $H::Status(7)
        $a = $H::Status(1); Start-Sleep -Seconds 2; $drawn = $H::Status(1) - $a; $tick = $H::Status(9)
        $H::FullScreen(0, $false)
        $back = $H::WaitShown(0, $true, 4000)
        Need ($gone -and $why -eq $FULL -and $drawn -eq 0 -and $tick -eq 0 -and $back) "спряталась: $gone, причина $why, кадров за 2 с $drawn, таймер $tick, вернулась: $back"
        'спряталась, кадров нет, таймер стоит, после закрытия вернулась'
    }
    Step 'Alt+Tab из полноэкранного окна и обратно' {
        $H::FullScreen(0, $true); $a = $H::WaitShown(0, $false, 4000)
        $H::FrontPad(); $b = $H::WaitShown(0, $true, 4000)
        $H::FrontBig(); $c = $H::WaitShown(0, $false, 4000)
        $H::FullScreen(0, $false); $d = $H::WaitShown(0, $true, 4000)
        Need ($a -and $b -and $c -and $d) "спряталась $a, вернулась по Alt+Tab $b, снова спряталась $c, вернулась $d"
        'прячется и возвращается вместе с окном'
    }
    Step 'Развернутое обычное окно не прячет' {
        $H::Maximized(0, $true); Start-Sleep -Seconds 2
        $n = $H::ShownOn(0); $H::Maximized(0, $false)
        Need ($n -gt 0) 'гирлянда пропала'
        "полос видно $n"
    }
    Step 'Рабочий стол не считается полным экраном' {
        [Desk]::ShowDesktop(); Start-Sleep -Seconds 2
        $n = $H::ShownOn(0); [Desk]::ShowDesktop(); Start-Sleep -Seconds 1
        Need ($n -gt 0) 'гирлянда пропала'
        "полос видно $n"
    }
    Step 'Отключенная настройка оставляет гирлянду' {
        Need ($H::Configure('hideInFullScreen=false')) 'Glowrim не ответил'
        $H::FullScreen(0, $true); Start-Sleep -Seconds 2
        $n = $H::ShownOn(0); $H::FullScreen(0, $false); [void]$H::Configure('hideInFullScreen=true')
        Need ($n -gt 0) 'гирлянда спряталась'
        "полос видно $n"
    }
    Step 'Команды и вторая копия' {
        $codes = foreach ($c in '--hide', '--show', '--steady', '--twinkle', '--background') { Invoke-Glowrim $c }
        $count = @(Get-Process -Name Glowrim -ErrorAction SilentlyContinue).Count
        $text = "коды $($codes -join ' '), процессов $count, режим $($H::State())"
        Need (@($codes | Where-Object { $_ -ne 0 }).Count -eq 0 -and $count -eq 1 -and $H::State() -eq 2) $text
        $text
    }
    Step '20 скрытий подряд, GDI' {
        for ($n = 0; $n -lt 20; $n++) {
            [void]$H::Command(3); Need ($H::WaitShown(0, $false, 3000)) "скрытие $n не сработало"
            [void]$H::Command(5); Need ($H::WaitShown(0, $true, 3000)) "показ $n не сработал"
            if ($n -eq 3) { $first = $H::Measure() }
        }
        $last = $H::Measure(); $text = "GDI $($first.Gdi) и $($last.Gdi), USER $($first.User) и $($last.User)"
        Need ($last.Gdi - $first.Gdi -le 2 -and $last.User - $first.User -le 2) $text
        $text
    }
}

# ---------- нагрузка ----------

function Get-Dwm { try { return (Get-Process dwm -ErrorAction Stop | Measure-Object -Property CPU -Sum).Sum } catch { return -1 } }
function Measure-Mode([string]$name, [int]$sec) {
    $f = $H::Status(1); $a = $H::Measure(); $d = Get-Dwm
    Start-Sleep -Seconds $sec
    $b = $H::Measure(); $e = Get-Dwm; $frames = $H::Status(1) - $f
    $s = ($b.At - $a.At).TotalSeconds; $all = [Environment]::ProcessorCount * $s
    return @{ name = $name; cpu = 100 * ($b.CpuSeconds - $a.CpuSeconds) / $all; dwm = $(if ($d -ge 0 -and $e -ge 0) { 100 * ($e - $d) / $all } else { -1 }); fps = $frames / $s; mb = $b.PrivateMb; ws = $b.WorkingSetMb; grow = $b.PrivateMb - $a.PrivateMb; skipped = $H::Status(2) }
}
function Test-Load {
    [void][Desk]::SetMode(1920, 1080)
    [void](Test-Place 'Full HD')
    $m = $H::Screens()[0]; $cores = [Environment]::ProcessorCount
    # Последним стоит случай из жизни: ровный свет и приглушение у курсора вместе.
    $plan = @(@('Скрыто', 3, 'dimAtCursor=false', 0.5, 0, 0.1), @('Ровно', 1, 'dimAtCursor=false', 0.5, 0, 16), @('Мерцание', 2, 'dimAtCursor=false', 2, 13.5, 16.5), @('Мерцание, приглушение у курсора', 2, 'dimAtCursor=true', 2, 13.5, 16.5))
    $H::Say('Прогрев', ''); [void]$H::Command(2); Start-Sleep -Seconds $Seconds
    $runs = @()
    for ($round = 0; $round -lt 3; $round++) {
        foreach ($p in $plan) {
            [void]$H::Configure($p[2]); [void]$H::Command($p[1]); Start-Sleep -Seconds 2
            $r = Measure-Mode $p[0] $Seconds; $runs += $r
            Write-Host ('  круг {0}, {1}: CPU {2:N2}%, DWM {3:N2}%, кадров {4:N1} в секунду, {5:N1} МБ' -f ($round + 1), $r.name, $r.cpu, $r.dwm, $r.fps, $r.mb)
        }
    }
    foreach ($p in $plan) {
        Step "Нагрузка: $($p[0])" {
            $mine = @($runs | Where-Object { $_.name -eq $p[0] })
            $cpu = Get-Middle ([double[]]@($mine | ForEach-Object { $_.cpu })); $dwm = Get-Middle ([double[]]@($mine | ForEach-Object { $_.dwm }))
            $fps = Get-Middle ([double[]]@($mine | ForEach-Object { $_.fps }))
            # На сервере 4 потока, порог плана задан в процентах всей машины. Доля одного потока показывает, что будет на другом ПК.
            $text = 'CPU {0:N2}% всей машины ({1:N1}% одного потока из {2}), DWM {3:N2}%, кадров {4:N1} в секунду, порог {5}%. Экран {6}x{7}, медиана трех замеров по {8} с' -f $cpu, ($cpu * $cores), $cores, $dwm, $fps, $p[3], $m.Width, $m.Height, $Seconds
            Need ($cpu -le $p[3] -and $fps -ge $p[4] -and $fps -le $p[5]) $text
            $text
        }
    }
    Step 'Память в мерцании' {
        $first = @($runs | Where-Object { $_.name -eq 'Мерцание' })[0]; $last = @($runs | Where-Object { $_.name -eq 'Мерцание' })[2]
        $text = 'собственная память {0:N1} и {1:N1} МБ через два круга, рабочий набор {2:N1} МБ, отказов нарисовать {3}' -f $first.mb, $last.mb, $last.ws, $last.skipped
        Need ($last.mb - $first.mb -le 5 -and $last.ws -le 250) $text
        $text
    }
}

# ---------- модели и режимы ----------

function Test-Models {
    Step '30 смен модели, память и GDI' {
        $log = @()
        for ($n = 0; $n -lt 30; $n++) {
            Need ($H::Model($n % 6)) "смена ${n}: модель $($H::Status(5))"
            $u = $H::Measure(); $log += $u
            Write-Host ('  {0,2} {1,-14} GDI {2}, USER {3}, дескрипторов {4}, память {5:N1} МБ' -f $n, $models[$n % 6], $u.Gdi, $u.User, $u.Handles, $u.PrivateMb)
        }
        # Одинаковые модели сравниваем между собой: шестерки 2 и 5.
        $grow = -1000; $gdi = 0; $user = 0; $handles = 0
        for ($k = 0; $k -lt 6; $k++) {
            $a = $log[6 + $k]; $b = $log[24 + $k]
            $grow = [Math]::Max($grow, $b.PrivateMb - $a.PrivateMb); $gdi = [Math]::Max($gdi, $b.Gdi - $a.Gdi); $user = [Math]::Max($user, $b.User - $a.User); $handles = [Math]::Max($handles, $b.Handles - $a.Handles)
        }
        $peak = ($log | Measure-Object -Property PrivateMb -Maximum).Maximum
        $text = 'за 18 смен после первых двух кругов: память {0:+0.0;-0.0;0} МБ, GDI +{1}, USER +{2}, дескрипторов +{3}. Больше всего {4:N1} МБ' -f $grow, $gdi, $user, $handles, $peak
        Need ($grow -le 8 -and $gdi -le 2 -and $user -le 2 -and $handles -le 4) $text
        $text
    }
    $H::Clean($true); $H::Ground(-16777216, $false); [void]$H::Model(2)
    foreach ($m in $modes) {
        Step "Режим $($m[1])" {
            Need ($H::Mode($m[0])) "режим $($H::Status(6))"
            Start-Sleep -Milliseconds 600
            $from = $H::Status(1); $clock = [Diagnostics.Stopwatch]::StartNew()
            $f = $H::Series([int]($H::WorkHeight * 0.12), 40, 60)
            $fps = ($H::Status(1) - $from) / $clock.Elapsed.TotalSeconds
            $changed = 0; for ($n = 1; $n -lt 40; $n++) { if ($P::CountDifferent($f[$n], $f[$n - 1], 0)) { $changed++ } }
            Save-Shot $f[0] "mode-$($m[1]).png"
            $text = 'кадров в секунду {0:N1}, сменились {1} из 39 снимков верхнего края' -f $fps, $changed
            Need ($fps -ge 12 -and $fps -le 17 -and $changed -ge 5 -and $H::Status(2) -eq 0) "$text, отказов $($H::Status(2))"
            $text
        }
    }
    $H::Clean($false)
}

# ---------- порядок ----------

$opened = $false
try {
    $H::Dpi()
    Step 'Среда' {
        if ($Scenario -ne 'screens') { [void][Desk]::SetMode(1920, 1080); Start-Sleep -Seconds 1 }
        "$((Get-CimInstance Win32_OperatingSystem).Caption), экран $($H::Monitors() -join '; '), потоков $([Environment]::ProcessorCount), Explorer запущен: $([bool](Get-Process explorer -ErrorAction SilentlyContinue))"
    }
    Step 'Окно теста' { $H::Open(); $script:opened = $true; $H::Begin(); "$($H::WorkWidth)x$($H::WorkHeight)" }
    if ($opened) {
        Step 'Запуск' { Start-Glowrim 'model=2;mode=3'; $g = $H::Geometry(0); if ($g) { throw $g }; "полос $($H::Find().Shown), ламп $($H::Status(4)), экранов $($H::Status(8))" }
        if ($H::Find()) {
            & "Test-$Scenario"
            Step 'Выход' {
                $code = Invoke-Glowrim '--exit'; $gone = $H::EnsureGone(5000)
                Need ($code -eq 0 -and $gone) "код $code, закрылся сам: $gone"
                'код 0, процесс закрылся'
            }
        }
    }
} catch {
    Add-Row 'Сценарий' 'не прошло' "$($_.Exception.Message) (строка $($_.InvocationInfo.ScriptLineNumber))"
} finally {
    if ($opened) {
        try { [void]$H::EnsureGone(1000) } catch { Write-Host $_ }
        $H::Close()
    }
    $head = "### $Scenario, рабочий стол раннера", '', '| Проверка | Итог | Подробности |', '|---|---|---|'
    [IO.File]::WriteAllLines((Join-Path $Out "$Scenario.md"), [string[]]($head + $rows), (New-Object Text.UTF8Encoding $false))
}
if ($failed) { exit 1 }
exit 0
