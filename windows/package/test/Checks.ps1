# Проверки Glowrim, общие для архива людям (Test.ps1) и для раннера GitHub (windows/tests/desktop.ps1).
# Подключается через точку. До этого должны быть заданы $Exe, $Out и загружены Harness.cs, Pixels.cs, Window.cs.
# $Strict: на раннере помеха это ошибка стенда. На ПК человека помеха значит «не проверено».
$H = [GlowrimTest.Harness]; $P = [GlowrimTest.Pixels]; $W = [GlowrimTest.Panel]
$PASS = 'прошло'; $FAIL = 'не прошло'; $NONE = 'не проверено'
$models = 'fir', 'cedar', 'spruce', 'snowsilver', 'whitesnow', 'sprucecluster'
$modes = @(@(3, 'twinkle'), @(0, 'steady'), @(6, 'candle'), @(1, 'breathe'), @(4, 'wave'), @(5, 'sparks'), @(2, 'chase'), @(8, 'festive'))
# Номера элементов окна из core/form.hpp. build.py сверяет их с этим файлом при сборке архива.
$ids = @{ Tab = 100; Toggle = 110; Status = 111; Model = 200; Mode = 300; Size = 400; Brightness = 401; Speed = 402; Edges = 403; Backdrop = 405; Sign = 406; FullScreen = 407; Calls = 408; CalmTyping = 409; DimAtCursor = 410; Autostart = 411; Hotkey = 412; SettingsHotkey = 413; Language = 414; CalmHour = 415; Updates = 416; Releases = 417; Source = 418; License = 419; Reset = 420; Done = 421; CalmYes = 422; CalmNo = 423 }

$rows = @(); $shots = @(); $failed = 0; $deadline = $null; $halt = ''; $revived = $false; $group = ''; $lastIdea = 0; $withheld = 0
function Add-Row([string]$name, [string]$status, [string]$detail) {
    $script:rows += @{ group = $script:group; name = $name; status = $status; detail = ($detail -replace '\s+', ' ') }
    Write-Host "[$status] $name. $detail"
    if ($status -eq $FAIL) { $script:failed++ }
}
# Шаг возвращает текст при успехе, бросает исключение при ошибке, начинает текст с «-», если проверить нельзя.
function Step([string]$name, [scriptblock]$body) {
    if ($script:halt) { Add-Row $name $NONE $script:halt; return }
    if ($script:deadline -and (Get-Date) -gt $script:deadline) { Add-Row $name $NONE 'время теста вышло'; return }
    try {
        $H::Checkpoint()
        $text = "$(& $body)"
        $H::Checkpoint()
        if ($text.StartsWith('-')) { Add-Row $name $NONE $text.Substring(1).Trim() } else { Add-Row $name $PASS $text }
    } catch {
        $e = $_.Exception; while ($e.InnerException) { $e = $e.InnerException }
        $kind = $e.GetType().Name
        if ($kind -eq 'StoppedException') { $script:halt = $e.Message; Add-Row $name $NONE $e.Message }
        elseif ($kind -eq 'ObstructedException' -and -not $Strict) { Add-Row $name $NONE $e.Message }
        else { Add-Row $name $FAIL $e.Message }
        if ($kind -eq 'LostException' -and -not $H::ProcessAlive()) { Resume-Glowrim }
    }
}
# Падение уже записано ошибкой. Один раз запускаем программу снова, чтобы остальные части не пропали.
function Resume-Glowrim {
    if ($Strict -or $script:revived) { $script:halt = 'Glowrim закрылся сам посреди теста'; return }
    $script:revived = $true
    try {
        [void](Start-Glowrim 'enabled=true')
        Add-Row 'Повторный запуск после сбоя' $PASS 'Glowrim закрылся сам, остальные проверки идут на новой копии'
    } catch {
        $script:halt = 'Glowrim закрылся сам посреди теста и второй раз не запустился'
        Add-Row 'Повторный запуск после сбоя' $FAIL $script:halt
    }
}
# Без анимации Windows огни стоят, так и задумано. Проверить движение тогда нельзя.
function Need-Motion { if ($H::RemoteSession() -or -not $H::AnimationsOn()) { throw (New-Object GlowrimTest.ObstructedException 'в Windows выключена анимация или это удаленный стол, огни стоят намеренно') } }
function Need([bool]$ok, [string]$text) { if (-not $ok) { throw $text } }
# Снимок окна теста целиком или его части. Подпись попадает в отчет.
function Save-Shot([int[]]$data, [string]$file, [string]$title = '', [int]$width = 0) {
    if ($H::Stained($data)) {
        if (-not $script:withheld) { Add-Row 'Снимки' $NONE 'поверх окна теста стоит чужое прозрачное окно, снимки с ним в отчет не попадают' }
        $script:withheld++; return
    }
    if (-not $width) { $width = $H::WorkWidth }
    $height = [int]($data.Length / $width)
    if (-not $Strict -and $width -eq $H::WorkWidth) {
        $file = $file -replace 'png$', 'jpg'
        [IO.File]::WriteAllBytes((Join-Path $Out $file), $H::Jpeg($data, $width, $height, 1600))
    } else { [IO.File]::WriteAllBytes((Join-Path $Out $file), [Convert]::FromBase64String($H::Png($data, $width, $height))) }
    if ($title) { $script:shots += @{ file = $file; title = $title } }
}
function Save-Part([string]$class, [string]$file, [string]$title) {
    Need ($W::OnTop($class)) 'окно не видно целиком, снимать нечего'
    $box = $W::Bounds($class); Need ($null -ne $box) 'окно не найдено'
    $width = 0; $data = $H::Cut($H::Grab(), [int[]]$box, [ref]$width)
    Save-Shot $data $file $title $width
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
    $H::Pause(3200) # огни зажигаются по кругу 2,6 с
    return $r
}
# До запуска Glowrim: рисует ли что-нибудь поверх окна теста чужая прозрачная панель.
function Test-Layers {
    Step 'Чужие прозрачные окна' {
        $n = $H::Layers()
        if ($n) { return '- поверх окна теста что-то рисует чужая программа, снимков и видео не будет' }
        'поверх окна теста ничего чужого не видно'
    }
}
function Get-Middle([double[]]$v) { return @($v | Sort-Object)[[int][Math]::Floor($v.Count / 2)] }

# ---------- вид ----------

function Test-Look {
    $H::Clean($true)
    $colors = -1, -16777216, -15189808
    $names = 'white', 'black', 'blue'
    # Эту настройку Windows и Win+D на ПК человека не трогаем.
    if ($Strict) { Step 'Свет неподвижен без анимации Windows' {
        # Свет переходит к ровному плавно, поэтому сначала ждем, пока встанет таймер кадров.
        [void][Desk]::Animations($false); $still = Wait-Status 9 0 6000; $H::Pause(300)
        $H::Ground(-16777216, $false)
        $a = $H::Grab(); $H::Pause(2000); $b = $H::Grab()
        $n = $P::CountDifferent($a, $b, 0); $tick = $H::Status(9)
        [void][Desk]::Animations($true); $H::Pause(1000)
        Need ($still -and $n -eq 0 -and $tick -eq 0) "изменилось пикселей $n, таймер кадров $tick"
        'за 2 с ни один пиксель не изменился, таймер кадров стоит'
    } }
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
                if ($n -eq 2 -or $Strict) { Save-Shot $shot[$n] "$($models[$m])-$($names[$n]).png" "Модель $($models[$m]) на $(@('белом', 'черном', 'синем')[$n]) фоне" }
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
    # У людей снег включен сразу, а его окно закрывает весь экран.
    Step 'Сквозь снег, left' {
        Need-Motion
        try {
            [void]$H::Configure('snow=true;calmWhileTyping=false'); $H::Pause(1500)
            Need ($H::Status(14) -gt 0) 'снег не пошел'
            $r = $H::Click('left', $points, $where, $H::WorkWidth, 'left')
            Need ($r.Received -eq $r.Planned) "дошло $($r.Received) из $($r.Sent), первая потеря $($r.FirstMiss)"
            "дошли все $($r.Received)"
        } finally { if (-not $H::Stopped) { [void]$H::Configure('snow=false') } }
    }
    Step 'Alt+Tab' { $a = $H::AltTab(); if ($a -eq 'other') { return '- на сервере Alt+Tab переключил не окна теста' }; Need ($a -eq 'ok') 'фокус ушел в Glowrim'; 'переключил два окна теста' }
}

# ---------- скрытие ----------

function Test-Hide {
    $FULL = 3 # Reason::FullScreen
    Step 'Полный экран прячет гирлянду' {
        $H::FullScreen(0, $true)
        $gone = $H::WaitShown(0, $false, 4000); $why = $H::Status(7)
        $a = $H::Status(1); $H::Pause(2000); $drawn = $H::Status(1) - $a; $tick = $H::Status(9)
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
        $H::Maximized(0, $true); $H::Pause(2000)
        $n = $H::ShownOn(0); $H::Maximized(0, $false)
        Need ($n -gt 0) 'гирлянда пропала'
        "полос видно $n"
    }
    Step 'Развернутое окно освобождает верх' {
        # Ветка уезжает вверх, остаются кончики. Сравниваем полосу под ними с гирляндой и без нее.
        $scale = $H::Screens()[0].Dpi / 96; $x = [int]($H::WorkWidth * 0.35)
        [void]$H::Configure('sign=0;mode=0;edges=1'); $H::Maximized(0, $true); $H::Pause(2500)
        $on = $H::Grab(); [void]$H::Command(3); $H::Pause(500); $off = $H::Grab()
        [void]$H::Command(5); $H::Maximized(0, $false); [void]$H::Configure('mode=3;edges=15'); $H::Pause(1500)
        $n = foreach ($band in @(0, 16), @(24, 40)) {
            $w0 = 0; $box = [int[]]($x, [int]($band[0] * $scale), [int]($H::WorkWidth * 0.3), [int]($band[1] * $scale))
            $P::CountDifferent($H::Cut($on, $box, [ref]$w0), $H::Cut($off, $box, [ref]$w0), 12)
        }
        Need ($n[0] -gt 200 -and $n[1] -lt $n[0] / 4) "у самого края пикселей гирлянды $($n[0]), ниже 24 точек $($n[1])"
        "у края остались кончики, $($n[0]) пикселей, ниже 24 точек $($n[1])"
    }
    Step 'Огни зажигаются и гаснут волной' {
        Need-Motion
        [void]$H::Configure('mode=0'); $H::Clean($true); $H::Ground(-16777216, $false)
        [void]$H::Command(3); [void]$H::WaitShown(0, $false, 4000)
        [void]$H::Command(5, 1); $f = $H::Series([int]($H::WorkHeight * 0.12), 12, 250)
        $light = @($f | ForEach-Object { $P::Brightness($_) }); $top = ($light | Measure-Object -Maximum).Maximum
        $between = @($light | Where-Object { $_ -gt $top * 0.3 -and $_ -lt $top * 0.95 }).Count
        [void]$H::Command(3, 1); $H::Pause(400); $still = $H::ShownOn(0) -gt 0; $gone = $H::WaitShown(0, $false, 4000)
        [void]$H::Command(5); $H::Clean($false); [void]$H::Configure('mode=3')
        Need ($between -ge 1 -and $light[0] -lt $top * 0.95 -and $still -and $gone) ('яркость верха {0}, через 0,4 с видна {1}, погасла {2}' -f (@($light | ForEach-Object { '{0:N2}' -f $_ }) -join ' '), $still, $gone)
        'яркость растет от {0:N2} до {1:N2}, гаснет постепенно' -f $light[0], $top
    }
    if ($Strict) { Step 'Рабочий стол не считается полным экраном' {
        [Desk]::ShowDesktop(); $H::Pause(2000)
        $n = $H::ShownOn(0); [Desk]::ShowDesktop(); $H::Pause(1000)
        Need ($n -gt 0) 'гирлянда пропала'
        "полос видно $n"
    } }
    Step 'Отключенная настройка оставляет гирлянду' {
        Need ($H::Configure('hideInFullScreen=false')) 'Glowrim не ответил'
        $H::FullScreen(0, $true); $H::Pause(2000)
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
# Загрузка видеокарты по счетчикам Windows: процесс Glowrim и диспетчер окон. -1, если счетчиков нет.
function Get-Gpu {
    try {
        $all = @(Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine -OperationTimeoutSec 3 -ErrorAction Stop | Where-Object { $_.Name -match 'engtype_3D' })
        if (-not $all.Count) { return @(-1, -1) }
        foreach ($name in 'Glowrim', 'dwm') {
            $sum = 0
            foreach ($q in @(Get-Process $name -ErrorAction SilentlyContinue)) { $sum += [double]($all | Where-Object { $_.Name -like "pid_$($q.Id)_*" } | Measure-Object -Property UtilizationPercentage -Sum).Sum }
            $sum
        }
    } catch { return @(-1, -1) }
}
# CIM drivers can stall even when OperationTimeoutSec is set. Bound the whole query.
function Read-GpuSamples {
    $program = "function Get-Gpu { ${function:Get-Gpu} }; 1..3 | ForEach-Object { Get-Gpu }"
    $info = New-Object Diagnostics.ProcessStartInfo
    $info.FileName = Join-Path $PSHOME 'powershell.exe'
    $info.Arguments = '-NoProfile -NonInteractive -EncodedCommand ' + [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($program))
    $info.UseShellExecute = $false; $info.CreateNoWindow = $true; $info.RedirectStandardOutput = $true
    $proc = [Diagnostics.Process]::Start($info)
    try {
        $clock = [Diagnostics.Stopwatch]::StartNew()
        while (-not $proc.WaitForExit(80)) {
            $H::Checkpoint()
            if ($clock.Elapsed.TotalSeconds -ge 10) { return }
        }
        $values = @($proc.StandardOutput.ReadToEnd() -split '\s+' | Where-Object { $_ -match '^-?[0-9]+$' })
        if ($proc.ExitCode -eq 0 -and $values.Count -eq 6) {
            foreach ($i in 0,2,4) { , @([double]$values[$i], [double]$values[$i+1]) }
        }
    } finally {
        if (-not $proc.HasExited) { try { $proc.Kill() } catch {} }
        $proc.Dispose()
    }
}
function Measure-Mode([string]$name, [int]$sec) {
    # Три замера видеокарты до счета CPU: сам запрос нагружает процессор.
    $gpu = @()
    if ($name -in 'Скрыто','Мерцание') {
        $H::Say("Видеокарта. $name", 'Жду счетчики Windows до 10 с. Esc останавливает тест.')
        $gpu = @(Read-GpuSamples)
    }
    if (-not $gpu.Count) { $gpu = , @(-1, -1) }
    $f = $H::Status(1); $a = $H::Measure(); $d = Get-Dwm
    $H::Wait($sec, "Измеряю нагрузку. $name", 'Не запускай другие программы.')
    $b = $H::Measure(); $e = Get-Dwm; $frames = $H::Status(1) - $f
    $s = ($b.At - $a.At).TotalSeconds; $all = [Environment]::ProcessorCount * $s
    return @{ name = $name; cpu = 100 * ($b.CpuSeconds - $a.CpuSeconds) / $all; dwm = $(if ($d -ge 0 -and $e -ge 0) { 100 * ($e - $d) / $all } else { -1 }); fps = $frames / $s; mb = $b.PrivateMb; ws = $b.WorkingSetMb; grow = $b.PrivateMb - $a.PrivateMb; skipped = $H::Status(2); gpu = (Get-Middle ([double[]]@($gpu | ForEach-Object { $_[0] }))); gpuDwm = (Get-Middle ([double[]]@($gpu | ForEach-Object { $_[1] }))) }
}
function Test-Load([int]$Seconds, [int]$Rounds) {
    try {
        Need ($H::Battery(101)) "не удалось включить режим питания от сети для проверки"
        $m = $H::Screens()[0]; $cores = [Environment]::ProcessorCount
        # Пороги плана: один экран Full HD 2%, вместе с 4K 4%.
        $pixels = 0; foreach ($q in $H::Screens()) { $pixels += $q.Width * $q.Height }
        $top = $(if ($pixels -gt 3000000) { 4 } else { 2 })
        # Последним стоит случай из жизни: ровный свет и приглушение у курсора вместе.
        $plan = @(@('Скрыто', 3, 'dimAtCursor=false', 0.5, 0, 0.1), @('Ровно', 1, 'dimAtCursor=false', 0.5, 0, 16), @('Мерцание', 2, 'dimAtCursor=false', $top, 13.5, 16.5), @('Мерцание, приглушение у курсора', 2, 'dimAtCursor=true', $top, 13.5, 16.5),
            @('Мерцание и снег, как у людей', 2, 'dimAtCursor=true;snow=true', ($top + 2), 13.5, 16.5))
        $H::Say('Измеряю нагрузку', 'Не запускай программы, иначе цифры собьются. Esc останавливает тест.')
        [void]$H::Command(2)
        $H::Wait([Math]::Min(5, $Seconds), 'Измеряю нагрузку', 'Жду, пока частота кадров станет стабильной.')
        $runs = @()
        for ($round = 0; $round -lt $Rounds; $round++) {
            foreach ($p in $plan) {
                $H::Say("Готовлю замер. $($p[0])", 'Esc останавливает тест.')
                [void]$H::Configure("snow=false;$($p[2])"); [void]$H::Command($p[1]); $H::Pause(2000)
                $r = Measure-Mode $p[0] $Seconds; $runs += $r
                Write-Host ('  круг {0}, {1}: CPU {2:N2}%, DWM {3:N2}%, кадров {4:N1} в секунду, {5:N1} МБ' -f ($round + 1), $r.name, $r.cpu, $r.dwm, $r.fps, $r.mb)
            }
        }
        foreach ($p in $plan) {
            Step "Нагрузка: $($p[0])" {
                if ($p[4] -gt 0) { Need-Motion }
                $mine = @($runs | Where-Object { $_.name -eq $p[0] })
                $cpu = Get-Middle ([double[]]@($mine | ForEach-Object { $_.cpu })); $dwm = Get-Middle ([double[]]@($mine | ForEach-Object { $_.dwm }))
                $fps = Get-Middle ([double[]]@($mine | ForEach-Object { $_.fps }))
                # На сервере 4 потока, порог плана задан в процентах всей машины. Доля одного потока показывает, что будет на другом ПК.
                $text = 'CPU {0:N2}% всей машины ({1:N1}% одного потока из {2}), DWM {3:N2}%, кадров {4:N1} в секунду, порог {5}%. Экран {6}x{7}, замеров {9} по {8} с, взят средний' -f $cpu, ($cpu * $cores), $cores, $dwm, $fps, $p[3], $m.Width, $m.Height, $Seconds, $Rounds
                Need ($cpu -le $p[3] -and $fps -ge $p[4] -and $fps -le $p[5]) $text
                $text
            }
        }
        Step 'Видеокарта' {
            $a = @($runs | Where-Object { $_.name -eq 'Скрыто' })[0]; $b = @($runs | Where-Object { $_.name -eq 'Мерцание' })[0]
            if ($a.gpu -lt 0 -or $b.gpu -lt 0) { return '- Windows не отдала счетчики видеокарты' }
            $text = 'Glowrim {0:N1}%, диспетчер окон {1:N1}% в мерцании и {2:N1}% без гирлянды. Порог прироста 5 пунктов' -f $b.gpu, $b.gpuDwm, $a.gpuDwm
            # Без настоящей видеокарты счетчик показывает работу процессора вместо нее, порог плана к этому не относится.
            $cards = if ($Strict) { @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | ForEach-Object { $_.Name }) } else { @($system | Where-Object { $_[0] -eq 'Видеокарта' } | ForEach-Object { $_[1] }) }
            if (-not @($cards | Where-Object { $_ -notmatch 'Basic|Hyper-V|Remote|Virtual' }).Count) { return "- настоящей видеокарты нет ($($cards -join ', ')). $text" }
            Need ($b.gpu + $b.gpuDwm - $a.gpuDwm -le 5) $text
            $text
        }
        Step 'Память в мерцании' {
            $first = @($runs | Where-Object { $_.name -eq 'Мерцание' })[0]; $last = @($runs | Where-Object { $_.name -like 'Мерцание*' })[-1]
            $text = 'собственная память {0:N1} и {1:N1} МБ в начале и в конце, рабочий набор {2:N1} МБ, отказов нарисовать {3}' -f $first.mb, $last.mb, $last.ws, $last.skipped
            # Снег держит один кадр на весь экран, это не рост. Рост ищем между кругами одного и того же режима.
            $frame = if ($last.name -like '*снег*') { $m.Width * $m.Height * 4 / 1MB } else { 0 }; $grow = 0.0
            foreach ($g in @($runs | Where-Object { $_.name -like 'Мерцание*' } | Group-Object { $_.name })) { $grow = [Math]::Max($grow, $g.Group[-1].mb - $g.Group[0].mb) }
            $text += ', рост между кругами {0:N1} МБ, кадр снега {1:N1} МБ' -f $grow, $frame
            Need ($grow -le 5 -and $last.mb - $first.mb -le 5 + $frame -and $last.ws -le 250) $text
            $text
        }
    } finally { [void]$H::Battery(255); if (-not $H::Stopped) { [void]$H::Configure('snow=false') } }
}

# ---------- модели и режимы ----------

function Test-Models([switch]$FestiveOnly) {
    try {
        Need ($H::Battery(101)) "не удалось включить режим питания от сети для проверки"
        if (-not $FestiveOnly) { Step '30 смен модели, память и GDI' {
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
        Step '12 включений снега, память и GDI' {
            Need-Motion
            $log = @()
            for ($n = 0; $n -lt 12; $n++) {
                [void]$H::Configure("snow=true;snowfall=$($n % 3)"); $H::Pause(700); $on = $H::Status(14)
                [void]$H::Configure('snow=false'); $H::Pause(900); $log += $H::Measure()
                Need ($on -gt 0 -and $H::Status(14) -eq 0) "круг ${n}: снег при включении $on, после выключения $($H::Status(14))"
            }
            $a = $log[2]; $b = $log[11]
            $text = 'за 9 включений после первых трех: память {0:+0.0;-0.0;0} МБ, GDI {1:+0;-0;0}, USER {2:+0;-0;0}' -f ($b.PrivateMb - $a.PrivateMb), ($b.Gdi - $a.Gdi), ($b.User - $a.User)
            Need ($b.PrivateMb - $a.PrivateMb -le 8 -and $b.Gdi - $a.Gdi -le 2 -and $b.User - $a.User -le 2) $text
            $text
        }
        }
        $H::Ground(-16777216, $false); [void]$H::Model(2)
        foreach ($m in $modes) {
            if ($FestiveOnly -and $m[1] -ne 'festive') { continue }
            $H::Say("Проверяю свет. $($m[1])", 'Снимаю 40 кадров верхнего края. Esc останавливает тест.')
            Step "Режим $($m[1])" {
                Need-Motion
                Need ($H::Mode($m[0])) "режим $($H::Status(6))"
                $H::Pause(600)
                $from = $H::Status(1); $clock = [Diagnostics.Stopwatch]::StartNew()
                $f = $H::Series([int]($H::WorkHeight * 0.12), 40, 60)
                $fps = ($H::Status(1) - $from) / $clock.Elapsed.TotalSeconds
                $changed = 0; for ($n = 1; $n -lt 40; $n++) { if ($P::CountDifferent($f[$n], $f[$n - 1], 0)) { $changed++ } }
                if ($Strict) { Save-Shot $f[0] "mode-$($m[1]).png" }
                $text = 'кадров в секунду {0:N1}, сменились {1} из 39 снимков верхнего края' -f $fps, $changed
                $least = $(if ($m[0] -eq 0) { 2.5 } else { 12 }) # ровному свету хватает трех кадров
                Need ($fps -ge $least -and $fps -le 17 -and $changed -ge 5 -and $H::Status(2) -eq 0) "$text, отказов $($H::Status(2))"
                $text
            }
        }
    } finally { [void]$H::Battery(255) }
}

# ---------- паритет с Mac: окно настроек, меню, клавиши ----------

# Что Glowrim записал в тестовый профиль. Запись идет через 0,4 с после смены.
function Read-Settings { $H::Pause(700); return [IO.File]::ReadAllText((Join-Path $H::Profile 'settings.json')) | ConvertFrom-Json }
function Get-Clock { return [int64]([DateTime]::UtcNow - [DateTime]'1970-01-01').TotalSeconds }
function Open-Settings { [void]$H::Command(6); Need ($W::Wait($true, 4000)) 'окно настроек не открылось'; Need ($W::OnTop('Glowrim.Window')) 'окно настроек открылось под другим окном' }
function Wait-Status([int]$what, [int]$value, [int]$ms = 4000) {
    $end = (Get-Date).AddMilliseconds($ms)
    while ($H::Status($what) -ne $value) { $H::Checkpoint(); if ((Get-Date) -gt $end) { return $false }; $H::Pause(100) }
    return $true
}

function Test-Settings {
    $names = 'ru', 'en'
    for ($n = 0; $n -lt 2; $n++) {
        Step "Окно настроек, язык $($names[$n])" {
            Need ($H::Configure("language=$($n + 1)")) 'Glowrim не ответил'
            Open-Settings
            $bad = ''; $slow = 0
            $pages = @(
                @(0, 'Гирлянда', @(@(0..5 | ForEach-Object { $ids.Model + $_ }) + @($modes | ForEach-Object { $ids.Mode + $_[0] }) + $ids.Size, $ids.Brightness, $ids.Speed, $ids.Edges, $ids.Backdrop, $ids.Sign, $ids.CalmHour)),
                @(1, 'Поведение', @($ids.FullScreen, $ids.Calls, $ids.CalmTyping, $ids.DimAtCursor, $ids.Autostart, $ids.Hotkey, $ids.SettingsHotkey, $ids.Language)),
                @(2, 'О программе', @($ids.Updates, $ids.Releases, $ids.Source, $ids.License, $ids.Reset)))
            foreach ($page in $pages) {
                $took = $W::Turn($ids.Tab + $page[0], $page[2][-1]); if ($took -lt 0) { $bad += " $($page[1]): не открылась за 4 с" }
                $slow = [Math]::Max($slow, $took)
                $b = $W::Broken([int[]]$page[2]); if ($b) { $bad += " $($page[1]): $b" }
                Save-Part 'Glowrim.Window' "settings-$($names[$n])-$($page[0]).png" "Настройки, $($page[1]), язык $($names[$n])"
            }
            $W::Close()
            Need (-not $bad) $bad
            "три страницы, все элементы на месте, самая долгая открылась за $slow мс"
        }
    }
    [void]$H::Configure('language=1;model=2;mode=3')
    Step 'Настройки применяются сразу и сохраняются' {
        Open-Settings
        $W::Press($ids.Tab)
        $bad = @()
        # Номер элемента, выбранная строка, поле файла, ожидаемое значение.
        foreach ($c in @(@('Size', 2, 'thickness', 2), @('Speed', 0, 'speed', 0), @('Edges', 1, 'edges', 11), @('Backdrop', 2, 'backdrop', 2), @('Sign', 3, 'sign', 3))) {
            $W::Choose($ids[$c[0]], $c[1]); $now = (Read-Settings).($c[2])
            if ($now -ne $c[3]) { $bad += "$($c[2]) = $now вместо $($c[3])" }
        }
        $W::Slide($ids.Brightness, 40); $now = (Read-Settings).brightness; if ([Math]::Abs($now - 0.4) -gt 0.001) { $bad += "brightness = $now" }
        $W::Press($ids.Model + 4); if ($H::Status(5) -ne 4) { $bad += "модель $($H::Status(5))" }
        $W::Press($ids.Mode + 4); if ($H::Status(6) -ne 4) { $bad += "режим $($H::Status(6))" }
        $W::Press($ids.Tab + 1)
        foreach ($c in @(@('FullScreen', 'hideInFullScreen'), @('Calls', 'hideOnCalls'), @('CalmTyping', 'calmWhileTyping'), @('DimAtCursor', 'dimAtCursor'))) {
            $was = (Read-Settings).($c[1]); $W::Press($ids[$c[0]]); $now = (Read-Settings).($c[1])
            if ($now -eq $was) { $bad += "$($c[1]) не меняется" }
            $W::Press($ids[$c[0]])
        }
        $W::Close()
        Need (-not $bad.Count) ($bad -join '; ')
        'размер, скорость, края, фон, надпись, яркость, модель, режим и четыре галочки: все в файле и на экране'
    }
    Step 'Настройки остаются после перезапуска' {
        Need ((Invoke-Glowrim '--exit') -eq 0 -and $H::EnsureGone(5000)) 'не закрылся'
        $r = $H::Launch($Exe, $H::Arguments('--background'), 20000, 15000, $true)
        Need ($r.Started -and -not $r.Exited) "не запустился, код $($r.ExitCode)"
        $H::Pause(3200)
        $s = Read-Settings
        Need ($H::Status(5) -eq 4 -and $H::Status(6) -eq 4 -and $s.sign -eq 3 -and $s.thickness -eq 2) "модель $($H::Status(5)), режим $($H::Status(6)), надпись $($s.sign), размер $($s.thickness)"
        'модель, режим, надпись и размер прежние'
    }
    [void]$H::Configure('model=2;mode=3;sign=0;thickness=1;speed=1;edges=15;backdrop=1;brightness=1;hideInFullScreen=true;hideOnCalls=true;calmWhileTyping=false;dimAtCursor=false')
    Step 'Предпросмотр при наведении' {
        Open-Settings
        $W::Press($ids.Tab)
        # 10: режим на экране, 6: выбранный. Модель сверяем по картинке, свет для этого стоит.
        $W::Front(); $W::Hover($ids.Mode + 4); $H::Pause(900)
        $seen = $H::Status(10); $front = $W::IsFront(); $kept = $H::Status(6)
        $H::Rest2(); $H::Pause(900); $back = $H::Status(10)
        [void]$H::Freeze($true); $H::Pause(300); $a = $H::Grab()
        $W::Hover($ids.Model + 3); $H::Pause(900); $b = $H::Grab(); $model = $H::Status(5)
        [void]$H::Freeze($false); $H::Rest2(); $W::Close()
        $diff = $P::CountDifferent($a, $b, 8)
        Need ($seen -eq 4 -and $kept -eq 3 -and $back -eq 3 -and $model -eq 2 -and $diff -gt 20000) "окно впереди: $front; режим под курсором $seen, выбран $kept, потом $back; модель выбрана $model, на экране изменилось пикселей $diff"
        'режим и модель под курсором показаны, выбор не сменился, после ухода курсора вернулся прежний'
    }
    Step 'Сброс спрашивает подтверждение' {
        [void]$H::Configure('model=4;mode=4;thickness=2')
        Open-Settings; $W::Press($ids.Tab + 2); $W::Press($ids.Reset)
        Need ($W::Asked(3000)) 'вопрос не появился'
        Save-Part '#32770' 'reset.png' 'Вопрос перед сбросом настроек'
        $W::Answer(2); $kept = $H::Status(5)
        $W::Press($ids.Reset); Need ($W::Asked(3000)) 'вопрос не появился второй раз'
        $W::Answer(100); $s = Read-Settings; $W::Close()
        $text = "после отмены модель $kept, после сброса модель $($s.model), режим $($s.mode), размер $($s.thickness)"
        Need ($kept -eq 4 -and $s.model -eq 2 -and $s.mode -eq 3 -and $s.thickness -eq 1) $text
        $text
    }
    if ($Strict) { Step 'Проверка обновлений' {
        [void]$H::Configure('language=1'); Open-Settings; $W::Press($ids.Tab + 2); $W::Press($ids.Updates)
        $answered = $W::Asked(45000)
        if ($answered) { Save-Part '#32770' 'updates.png' 'Ответ на проверку обновлений'; $W::Answer(2) }
        $W::Close(); Need $answered 'ответа не было 45 с'
        'после нажатия пришел ответ, снимок updates.png'
    } }
    Step 'Первое приветствие' {
        Need ((Invoke-Glowrim '--exit') -eq 0 -and $H::EnsureGone(5000)) 'не закрылся'
        $H::Store('welcomed=false')
        $r = $H::Launch($Exe, $H::Arguments(''), 20000, 15000, $true)
        Need ($r.Started -and -not $r.Exited) "не запустился, код $($r.ExitCode)"
        Need ($W::Wait($true, 6000)) 'окно не появилось'
        $H::Pause(800)
        Save-Part 'Glowrim.Window' 'welcome.png' 'Первый запуск'
        $bad = $W::Broken([int[]](@(0..5 | ForEach-Object { $ids.Model + $_ }) + $ids.Autostart, $ids.Done))
        $W::Press($ids.Done); $closed = $W::Wait($false, 3000)
        Need (-not $bad -and $closed -and (Read-Settings).welcomed) "элементы: $bad, закрылось: $closed"
        $H::Store('welcomed=true')
        'шесть моделей, автозапуск и кнопка на месте, второй раз не появится'
    }
}

function Test-Menu {
    $x = $H::WorkX + [int]($H::WorkWidth / 2) - 160; $y = $H::WorkY + [int]($H::WorkHeight * 0.75)
    [void]$H::Configure('language=2;model=2;mode=3;enabled=true;hiddenUntil=0;calmUntil=0')
    Step 'Значок у часов' {
        for ($n = 0; $n -lt 40 -and $W::IconCode() -ne 0; $n++) { $H::Pause(250) }
        Need ($W::IconCode() -eq 0) ('Windows не знает значка, код 0x{0:X8}' -f $W::IconCode())
        'Windows показывает значок'
    }
    Step 'Меню у часов' {
        Need ($W::OpenMenu($x, $y)) 'меню не открылось'
        $m = @($W::Menu())
        Save-Shot ($H::Grab()) 'menu.png' 'Меню у часов, открыто внутри окна теста'
        $text = @($m | Where-Object { -not $_.Line } | ForEach-Object { $_.Text }) -join ', '
        $need = 'Hide', 'Settings', 'Exit', 'Pattern', 'Check for updates'
        $lost = @($need | Where-Object { $text -notmatch $_ })
        $W::CloseMenu()
        Need ($m.Count -ge 10 -and -not $lost.Count) "нет пунктов: $($lost -join ', '). Есть: $text"
        "пунктов $(@($m | Where-Object { -not $_.Line }).Count): $text"
    }
    # Номера команд из win/host.hpp: 3 скрыть, 5 показать, 8 спрятать на час, 9 до утра.
    function Select-Line([int]$id) {
        Need ($W::OpenMenu($x, $y)) 'меню не открылось'
        $line = @($W::Menu() | Where-Object { $_.Id -eq $id })
        if (-not $line.Count) { $W::CloseMenu(); throw "в меню нет команды $id" }
        $W::Pick($line[0])
    }
    Step 'Скрыть и показать из меню' {
        Select-Line 3; Need ($H::WaitShown(0, $false, 4000)) 'не спряталась'
        Select-Line 5; Need ($H::WaitShown(0, $true, 4000)) 'не вернулась'
        'спряталась и вернулась'
    }
    Step 'Спрятать на час и до утра' {
        Select-Line 8; Need ($H::WaitShown(0, $false, 4000)) 'на час: не спряталась'
        $left = (Read-Settings).hiddenUntil - (Get-Clock); $why = $H::Status(7)
        Select-Line 5; Need ($H::WaitShown(0, $true, 4000)) 'не вернулась'
        Select-Line 9; Need ($H::WaitShown(0, $false, 4000)) 'до утра: не спряталась'
        $until = ([DateTime]'1970-01-01').AddSeconds((Read-Settings).hiddenUntil).ToLocalTime()
        Select-Line 5
        Need ([Math]::Abs($left - 3600) -le 20 -and $why -eq 2 -and $until.Hour -eq 9 -and $until.Minute -eq 0 -and $until -gt (Get-Date) -and $until -lt (Get-Date).AddHours(25)) "на час: осталось $left с, причина $why; до утра: час $($until.Hour)"
        'на час 3600 секунд, до утра до ближайших 9:00, показ раньше срока работает'
    }
    Step 'Потише на час' {
        Select-Line $ids.CalmHour
        $left = (Read-Settings).calmUntil - (Get-Clock); $calm = Wait-Status 10 1
        Select-Line $ids.CalmHour
        $after = (Read-Settings).calmUntil; $back = Wait-Status 10 3
        Need ([Math]::Abs($left - 3600) -le 20 -and $calm -and $after -eq 0 -and $back) "осталось $left с, спокойный свет $calm, повтор отменил: $($after -eq 0), прежний свет $back"
        'свет дышит час, повторное нажатие возвращает прежний'
    }
    Step 'Выбор модели и режима из меню' {
        Need ($W::OpenMenu($x, $y)) 'меню не открылось'
        $sub = @($W::Menu() | Where-Object { $_.Sub })
        if ($sub.Count -lt 2) { $W::CloseMenu(); throw "подменю $($sub.Count)" }
        $W::Pick($sub[0]); $line = @($W::Menu() | Where-Object { $_.Id -eq $ids.Model + 1 })
        Save-Shot ($H::Grab()) 'menu-models.png' 'Подменю с моделями'
        if (-not $line.Count) { $W::CloseMenu(); throw 'в подменю нет моделей' }
        $W::Pick($line[0])
        Need ($H::Status(5) -eq 1) "модель $($H::Status(5))"
        Need ($W::OpenMenu($x, $y)) 'меню не открылось второй раз'
        $W::Pick(@($W::Menu() | Where-Object { $_.Sub })[1]); $line = @($W::Menu() | Where-Object { $_.Id -eq $ids.Mode + 5 })
        if (-not $line.Count) { $W::CloseMenu(); throw 'в подменю нет режимов' }
        $W::Pick($line[0])
        Need ($H::Status(6) -eq 5) "режим $($H::Status(6))"
        'модель и режим меняются'
    }
    [void]$H::Configure('model=2;mode=3;language=1')
}

function Test-Parity {
    $calm = 1 # режим «Дыхание»
    Step 'Горячие клавиши' {
        # Сочетания с Shift, чтобы не задеть программы человека: Ctrl+Alt+Shift+G и Ctrl+Alt+Shift+F10.
        Need ($H::Configure('hotkeyModifiers=7;hotkeyKey=71;settingsHotkeyModifiers=7;settingsHotkeyKey=121')) 'Glowrim не ответил'
        $H::Rest(); $H::Chord(7, 71); $a = $H::WaitShown(0, $false, 3000)
        $H::Chord(7, 71); $b = $H::WaitShown(0, $true, 3000)
        $H::Chord(7, 121); $c = $W::Wait($true, 3000); if ($c) { $W::Close() }
        [void]$H::Configure('hotkeyKey=0;settingsHotkeyKey=0')
        Need ($a -and $b -and $c) "спрятать $a, показать $b, настройки $c"
        'спрятать, показать и открыть настройки'
    }
    Step 'Надпись' {
        $m = $H::Screens()[0]; $before = $H::Find().Shown; $bad = @()
        $title = '', 'Буквы-лампочки', 'Неон', 'Проволока'
        $H::Clean($true); $H::Ground(-15189808, $false)
        foreach ($n in 1..3) {
            [void]$H::Configure("sign=$n"); $H::Pause(700)
            $i = $H::Find()
            # Окно надписи одно, стоит по середине и шириной около 26% экрана.
            $sign = @($i.Strips | Where-Object { $_.Visible -and $_.Monitor -eq 0 -and [Math]::Abs($_.X + $_.Width / 2 - $m.WorkX - $m.WorkWidth / 2) -le 3 -and $_.Width -gt $m.WorkWidth * 0.2 -and $_.Width -lt $m.WorkWidth * 0.4 })
            if ($sign.Count -ne 1) { $bad += "$($title[$n]): окон надписи $($sign.Count)"; continue }
            if (-not ($sign[0].Style -band 0x20)) { $bad += "$($title[$n]): не пропускает мышь" }
            Save-Shot ($H::Grab()) "sign-$n.png" "Надпись, $($title[$n])"
        }
        [void]$H::Configure('sign=0;edges=15'); $H::Pause(600); $after = $H::Find().Shown
        $H::Clean($false)
        if ($after -ne $before) { $bad += "после выключения окон $after вместо $before" }
        Need (-not $bad.Count) ($bad -join '; ')
        'три вида по середине верхнего края, мышь проходит насквозь, выключается'
    }
    Step 'Размер, края и фон' {
        $bad = @(); $tall = $H::WorkHeight
        $thick = foreach ($n in 0..2) { [void]$H::Configure("thickness=$n;edges=1"); $H::Pause(500); ($H::Zones() | ForEach-Object { $_[3] } | Measure-Object -Maximum).Maximum }
        if (-not ($thick[0] -lt $thick[1] -and $thick[1] -lt $thick[2])) { $bad += "высота полос $($thick -join ', ')" }
        foreach ($e in @(1, 2, 4, 8)) {
            [void]$H::Configure("thickness=1;edges=$e"); $H::Pause(500)
            $z = @($H::Zones()); $left = ($z | ForEach-Object { $_[0] } | Measure-Object -Minimum).Minimum; $top = ($z | ForEach-Object { $_[1] } | Measure-Object -Minimum).Minimum
            $right = ($z | ForEach-Object { $_[0] + $_[2] } | Measure-Object -Maximum).Maximum; $bottom = ($z | ForEach-Object { $_[1] + $_[3] } | Measure-Object -Maximum).Maximum
            $ok = switch ($e) { 1 { $bottom -lt $tall / 2 } 2 { $left -gt $H::WorkWidth / 2 } 4 { $top -gt $tall / 2 } 8 { $right -lt $H::WorkWidth / 2 } }
            if (-not $z.Count -or -not $ok) { $bad += "край ${e}: $left;$top;$right;$bottom" }
        }
        [void]$H::Configure('edges=15'); [void]$H::Freeze($true); $H::Clean($true); $H::Ground(-1, $false)
        $back = foreach ($n in 1, 2) { [void]$H::Configure("backdrop=$n"); $H::Pause(500); , $H::Grab() }
        $diff = $P::CountDifferent($back[0], $back[1], 8)
        Save-Shot $back[1] 'backdrop-light.png' 'Вид для светлого фона'
        [void]$H::Freeze($false); $H::Clean($false); [void]$H::Configure('backdrop=1')
        if ($diff -lt 2000) { $bad += "светлый фон почти не отличается: пикселей $diff" }
        Need (-not $bad.Count) ($bad -join '; ')
        "высота $($thick -join ', '), каждый край отдельно, светлый вид отличается в $diff пикселях"
    }
    Step 'Скорость и яркость' {
        Need-Motion
        [void]$H::Freeze($true); $H::Clean($true); $H::Ground(-16777216, $false)
        [void]$H::Configure('mode=0;brightness=1'); $H::Pause(700); $a = $H::Grab()
        [void]$H::Configure('brightness=0.3'); $H::Pause(700); $b = $H::Grab()
        [void]$H::Freeze($false); $H::Clean($false)
        $sum = foreach ($d in $a, $b) { $P::Brightness($d) }
        [void]$H::Configure('brightness=1;mode=3;speed=2'); $fast = $H::Status(9); [void]$H::Configure('speed=1')
        Need ($sum[1] -lt $sum[0] * 0.9 -and $fast -eq 1) ('яркость {0:N2} и {1:N2}, таймер {2}' -f $sum[0], $sum[1], $fast)
        'средняя яркость кадра {0:N2} при 100% и {1:N2} при 30%' -f $sum[0], $sum[1]
    }
    Step 'Потише, пока печатаю' {
        Need-Motion
        [void]$H::Configure('calmWhileTyping=true;mode=3;calmUntil=0'); $H::Rest()
        if ($H::Status(10) -ne 3) { throw "режим на экране $($H::Status(10))" }
        $H::Say('Проверяю «Потише, пока печатаю»', 'Тест сам нажимает пробел в этом окне. Esc останавливает тест.')
        $H::Type(6); $a = Wait-Status 10 $calm 2500
        $b = Wait-Status 10 3 15000
        [void]$H::Configure('calmWhileTyping=false')
        Need ($a -and $b) "после 6 с набора спокойный свет: $a, через 10 с тишины прежний: $b"
        'после 6 с набора свет спокойный, после паузы прежний'
    }
    Step 'Питание от батареи' {
        Need-Motion
        # Glowrim получает сообщение с выдуманным зарядом. Настоящее питание не меняется.
        try {
        [void]$H::Configure('batteryHintShown=false;mode=3')
        $rate = foreach ($c in 101, 50) { Need ($H::Battery($c)) "команда питания $c не принята"; $H::Pause(800); Need ($H::Status(12) -eq [int]($c -le 100)) "профиль питания $c не применился"; $f = $H::Status(1); $t = [Diagnostics.Stopwatch]::StartNew(); $H::Pause(4000); ($H::Status(1) - $f) / $t.Elapsed.TotalSeconds }
        [void]$H::Battery(19); $hint = $W::Wait($true, 4000); $yes = $hint -and $W::Has($ids.CalmYes)
        if ($hint) { Save-Part 'Glowrim.Window' 'battery.png' 'Подсказка при заряде 19%' }
        if ($yes) { $W::Press($ids.CalmYes); $left = (Read-Settings).calmUntil - (Get-Clock) } else { $left = 0 }
        } finally { [void]$H::Battery(255); if (-not $H::Stopped) { [void]$H::Configure('calmUntil=0;batteryHintShown=true') } }
        $text = 'имитация питания, кадров в секунду от сети {0:N1}, от батареи {1:N1}, подсказка {2}, спокойный свет на {3} с' -f $rate[0], $rate[1], $yes, $left
        Need ($rate[0] -ge 12 -and $rate[0] -le 17 -and $rate[1] -ge 8 -and $rate[1] -le 11.5 -and $yes -and [Math]::Abs($left - 10800) -le 20) $text
        $text
    }
    Step 'Одна гирлянда на всех экранах' {
        # Старый выбор «только главный» не должен гасить остальные экраны.
        $all = $H::Screens(); $bad = @()
        [void]$H::Configure('displays=1;sign=1'); $H::Pause(1000)
        for ($n = 0; $n -lt $all.Count; $n++) {
            if (-not $H::ShownOn($n)) { $bad += "экран $($n + 1) пуст" }
            $m = $all[$n]; $sign = @($H::Find().Strips | Where-Object { $_.Visible -and $_.Monitor -eq $n -and $_.Width -lt $m.WorkWidth * 0.4 -and [Math]::Abs($_.X + $_.Width / 2 - $m.WorkX - $m.WorkWidth / 2) -le 3 })
            if (-not $sign.Count) { $bad += "на экране $($n + 1) нет надписи" }
        }
        [void]$H::Configure('displays=0;sign=0;edges=1'); $H::Pause(1000)
        $few = @(for ($n = 0; $n -lt $all.Count; $n++) { $H::ShownOn($n) })
        [void]$H::Configure('edges=15'); $H::Pause(1000)
        for ($n = 0; $n -lt $all.Count; $n++) { if ($H::ShownOn($n) -le $few[$n]) { $bad += "края не изменились на экране $($n + 1)" }; $g = $H::Geometry($n); if ($g) { $bad += "экран $($n + 1): $g" } }
        Need (-not $bad.Count) ($bad -join '; ')
        if ($all.Count -lt 2) { return '- второго экрана нет. На этом гирлянда и надпись есть, старый выбор экранов не мешает' }
        "экранов $($all.Count), гирлянда и надпись на каждом, края меняются на всех сразу"
    }
    if ($all = $H::Screens() | Select-Object -Skip 1) {
        Step 'Полный экран гасит только свой экран' {
            $H::FullScreen(0, $true); $a = $H::WaitShown(0, $false, 4000); $b = $H::ShownOn(1) -gt 0
            $H::FullScreen(0, $false); $c = $H::WaitShown(0, $true, 4000)
            Need ($a -and $b -and $c) "главный спрятан $a, второй горит $b, главный вернулся $c"
            'второй экран продолжает гореть'
        }
    }
}

# ---------- установка ----------

$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$uninstallKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{6E0B2C1A-93D7-4C55-9A3E-5D0F1B7C4A28}_is1'
$realSettings = Join-Path $env:LOCALAPPDATA 'Glowrim'
$programs = Join-Path $env:LOCALAPPDATA 'Programs\Glowrim'
$link = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Glowrim.lnk'
function Get-Autostart { return (Get-ItemProperty $runKey -ErrorAction SilentlyContinue).Glowrim }
function Get-Installed { return @(Get-Process Glowrim -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq (Join-Path $programs 'Glowrim.exe') }) }
function Wait-Until([scriptblock]$what, [int]$seconds = 20) {
    $end = (Get-Date).AddSeconds($seconds)
    while (-not (& $what)) { $H::Checkpoint(); if ((Get-Date) -gt $end) { return $false }; $H::Pause(200) }
    return $true
}
# Ждет процессы не дольше срока, потом закрывает их.
function Close-After([scriptblock]$find, [double]$seconds) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while (@(& $find).Count -and $clock.Elapsed.TotalSeconds -lt $seconds) { Start-Sleep -Milliseconds 100 }
    $late = @(& $find)
    $late | Stop-Process -Force -ErrorAction SilentlyContinue
    return -not $late.Count
}
# Вместе с дочерними. В .NET Framework у Kill нет такого параметра, там это делает taskkill.
function Stop-Tree($p) { try { $p.Kill($true) } catch { try { & "$env:SystemRoot\System32\taskkill.exe" /PID $p.Id /T /F | Out-Null } catch { } } }
# Уборка после установки, в том числе прерванной на любом шаге. До теста здесь ничего не было, поэтому все оставшееся наше.
# Каждое ожидание с пределом: молчащий деинсталлятор не должен держать отчет.
function Remove-Setup([string]$setup, [string]$silent) {
    $base = [IO.Path]::GetFileNameWithoutExtension($setup)
    # Установщик пишет файлы и после Esc. Пока он жив, убирать рано.
    [void](Close-After { Get-Process $base, "$base.tmp" -ErrorAction SilentlyContinue } 4)
    if (Test-Path "$programs\unins000.exe") {
        Get-Installed | Stop-Process -Force -ErrorAction SilentlyContinue
        try {
            $p = Start-Process "$programs\unins000.exe" -ArgumentList "$silent /DELETESETTINGS" -PassThru
            if (-not $p.WaitForExit(5000)) { Stop-Tree $p; Add-Row 'Уборка' $NONE 'деинсталлятор не ответил за 5 с, файлы убрал сам тест' }
        } catch { }
        # Деинсталлятор передает работу своей копии во временной папке.
        [void](Close-After { Get-Process '_iu*', 'unins000' -ErrorAction SilentlyContinue | Where-Object { $_.StartTime -gt $started } } 5)
    }
    Get-Installed | Stop-Process -Force -ErrorAction SilentlyContinue
    for ($n = 0; $n -lt 15; $n++) {
        $left = @($programs, $realSettings, $link, $uninstallKey | Where-Object { Test-Path $_ })
        if (-not $left.Count) { break }
        if ($n) { Start-Sleep -Milliseconds 200 }
        $left | ForEach-Object { Remove-Item $_ -Recurse -Force -ErrorAction SilentlyContinue }
    }
    if ((Get-Autostart) -like "*$programs*") { Remove-ItemProperty $runKey Glowrim -ErrorAction SilentlyContinue }
    if (@($programs, $realSettings, $link, $uninstallKey | Where-Object { Test-Path $_ }).Count) { Add-Row 'Уборка' $FAIL 'после проверки установки остались файлы Glowrim' }
}
# Ставит, обновляет и удаляет по-настоящему, поэтому работает только там, где Glowrim не стоит.
function Test-Setup([string]$setup) {
    $silent = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART'
    if ((Test-Path $uninstallKey) -or (Test-Path $realSettings) -or (Test-Path $programs) -or (Get-Autostart)) {
        foreach ($n in 'Установка', 'Автозапуск', 'Обновление поверх работающей', 'Удаление') { Add-Row $n $NONE 'Glowrim на этом компьютере уже стоит, его файлы и настройки не трогаем' }
        return
    }
    try {
        Step 'Установка' {
            $r = $H::Launch($setup, $silent, 120000, 120000, $false)
            Need $r.Started "Windows не запустила установщик, код $($r.NativeError)"
            Need ($r.Exited -and $r.ExitCode -eq 0) "код $($r.ExitCode)"
            Need ((Test-Path "$programs\Glowrim.exe") -and (Test-Path $uninstallKey) -and (Test-Path $link) -and -not (Get-Autostart)) 'нет программы, записи об удалении или ярлыка, либо автозапуск включился сам'
            "без прав администратора, ярлык в меню «Пуск» есть, автозапуск выключен, предупреждений Windows: $(if ($r.WarningSeen) { 'было' } else { 'нет' })"
        }
        Step 'Автозапуск' {
            $r = $H::Launch("$programs\Glowrim.exe", '--background', 20000, 15000, $true)
            Need ($r.Started -and -not $r.Exited) "установленная программа не запустилась, код $($r.ExitCode)"
            $H::Pause(2000)
            Open-Settings
            $W::Press($ids.Tab + 1); $W::Press($ids.Autostart); $a = Get-Autostart
            $W::Press($ids.Autostart); $b = Get-Autostart; $W::Press($ids.Autostart); $W::Close()
            Need ($a -eq "`"$programs\Glowrim.exe`" --background" -and -not $b) 'галочка не меняет автозапуск Windows'
            'галочка включает и выключает запуск при входе'
        }
        Step 'Обновление поверх работающей' {
            $old = @(Get-Installed); Need ($old.Count -eq 1) "программ запущено $($old.Count)"
            $r = $H::Launch($setup, $silent, 120000, 120000, $false)
            Need ($r.Exited -and $r.ExitCode -eq 0) "код $($r.ExitCode)"
            $new = Wait-Until { @(Get-Installed | Where-Object { $_.Id -ne $old[0].Id }).Count -eq 1 }
            Need ($new -and $old[0].HasExited -and (Test-Path "$realSettings\settings.json") -and (Get-Autostart)) 'новая копия не запустилась или настройки пропали'
            'старая копия закрылась, новая запустилась, настройки и автозапуск целы'
        }
        Step 'Удаление' {
            $r = $H::Launch("$programs\unins000.exe", "$silent /DELETESETTINGS", 60000, 60000, $false)
            Need $r.Started "код $($r.NativeError)"
            $gone = Wait-Until { -not (Test-Path $programs) -and -not (Test-Path $uninstallKey) -and -not (Test-Path $link) -and -not (Test-Path $realSettings) -and -not (Get-Autostart) -and -not @(Get-Installed).Count }
            Need $gone "осталось: папка $(Test-Path $programs), запись $(Test-Path $uninstallKey), ярлык $(Test-Path $link), настройки $(Test-Path $realSettings), автозапуск $([bool](Get-Autostart))"
            'программа, ярлык, настройки и автозапуск удалены'
        }
    } finally {
        Remove-Setup $setup $silent
    }
}

# ---------- видео ----------

# Каждый кусок пишется отдельно. Если поверх встало чужое окно, кусок выброшен и записывается еще раз.
$scenes = @{ good = 0; lost = @() }
function Record-Scene([string]$title, [string]$settings, [double]$seconds, [scriptblock]$body = $null) {
    for ($try = 0; $try -lt 2; $try++) {
        $H::Say($title, 'Идет запись только этого окна, без звука. Esc останавливает.')
        [void]$H::Configure($settings); $H::Pause(700)
        [GlowrimTest.Video]::Begin()
        try {
            if ($body) { & $body }
            else { $end = (Get-Date).AddSeconds($seconds); while ((Get-Date) -lt $end) { $H::Pause(100); $H::Checkpoint() } }
        } finally { $why = [GlowrimTest.Video]::End() }
        if (-not $why) { $script:scenes.good++; return }
        Write-Host "  запись «$title»: $why"
        $H::Pause(2000)
    }
    $script:scenes.lost += "$title ($why)"
}
function Save-Video([string]$path, [int]$megabytes) {
    $ru = 'Пихта', 'Кедр и эвкалипт', 'Ель в медной росе', 'Заснеженная ель с серебром', 'Белая снежная', 'Ель и кластер'
    $light = @{ twinkle = 'Мерцание'; steady = 'Ровный свет'; candle = 'Свеча'; breathe = 'Дыхание'; wave = 'Волна'; sparks = 'Искры'; chase = 'Бегущий огонь'; festive = 'Новогодняя' }
    Step 'Видео' {
        $H::Ground(-15189808, $false); $H::Rest()
        $usual = 'enabled=true;hiddenUntil=0;calmUntil=0;sign=0;edges=15;thickness=1;speed=1;backdrop=1;brightness=1'
        Record-Scene 'Glowrim вокруг экрана' "$usual;model=2;mode=3" 6
        for ($n = 0; $n -lt 6; $n++) { Record-Scene "Модель. $($ru[$n])" "model=$n;mode=3" 3.5 }
        foreach ($m in $modes | Where-Object { $_[1] -ne 'twinkle' }) { Record-Scene "Свет. $($light[$m[1]])" "model=2;mode=$($m[0])" 4 }
        foreach ($n in 1..3) { Record-Scene "Надпись. $(@('', 'Буквы-лампочки', 'Неон', 'Проволока')[$n])" "mode=3;sign=$n" 3.5 }
        if ($Strict) { Record-Scene 'Полный экран прячет гирлянду' 'sign=0' 0 {
            $H::Pause(1200); $H::FullScreen(0, $true); $H::Pause(2500); $H::FullScreen(0, $false); $H::Pause(2300)
        }
        } else {
            $script:scenes.lost += 'Полный экран. При смене окна нельзя гарантировать, что в кадре только тест. Само скрытие проверяется отдельно'
        }
        Record-Scene 'Настройки' 'sign=0;language=1' 0 { Open-Settings; $H::Pause(2000); $W::Press($ids.Tab + 1); $H::Pause(1000); $W::Close() }
        $H::Say('Собираю видео', 'До 4 минут. Esc отменяет запись.')
        $problem = [GlowrimTest.Video]::Save($path, $megabytes)
        if ($problem) { return "- $problem" }
        $size = (Get-Item -LiteralPath $path).Length
        $text = '{0:N0} с, {1}x{2}, кадров {3}, {4:N1} МБ, кусков {5}' -f [GlowrimTest.Video]::Seconds, [GlowrimTest.Video]::Width, [GlowrimTest.Video]::Height, [GlowrimTest.Video]::Frames, ($size / 1MB), $script:scenes.good
        if ($script:scenes.lost.Count) { return "- записано не все. $text. Выброшены: $($script:scenes.lost -join '; ')" }
        Need ($size -gt 100000 -and [GlowrimTest.Video]::Seconds -le 95) $text
        $text
    }
}
