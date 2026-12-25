# Автотест Glowrim для Windows 11. Запуск: Start-Test.cmd в корне папки.
# Работает во встроенном Windows PowerShell 5.1, без установки программ и прав администратора.
# Ничего не отправляет в сеть. Пишет в папку Result рядом с Start-Test.cmd.
# Если путь к ней не подходит компилятору Windows, на время сборки создает папку GlowrimTest-… во временной и удаляет ее.
param([switch]$Agent, [switch]$CheckFiles)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false } catch { }

$root = Split-Path -Parent $PSScriptRoot
$exe = Join-Path $root 'Glowrim.exe'
$result = Join-Path $root 'Result'
$stamp = Get-Date -Format 'yyyyMMdd-HHmm'
$reportName = "Glowrim-report-$stamp.html"
$progress = Join-Path $result 'progress.txt'
$tmp = Join-Path $result 'tmp'

$PASS = 'прошло'; $FAIL = 'не прошло'; $NONE = 'не проверено'

# Все пункты заведены заранее. Что тест не заполнил, остается непроверенным.
$checks = @()
foreach ($row in @(
    @('files',    'Подготовка', 'Файлы архива целы'),
    @('system',   'Подготовка', 'Windows 11 на процессоре x64'),
    @('render',   'Запуск', 'Самопроверка рисования без окна'),
    @('start',    'Запуск', 'Glowrim запускается и показывает ветку'),
    @('smart',    'Запуск', 'Windows не показывает предупреждений'),
    @('focus0',   'Запуск', 'Запуск не забирает фокус'),
    @('styles',   'Окно', 'Окно лежит поверх остальных и пропускает мышь'),
    @('place',    'Окно', 'Размер и место окна'),
    @('alpha',    'Вид', 'Между иголками виден фон'),
    @('blend',    'Вид', 'Края и тени верно смешиваются с фоном'),
    @('edge',     'Вид', 'По границе окна нет прямоугольника'),
    @('steady',   'Свет', 'Ровный свет не меняется'),
    @('twinkle',  'Свет', 'Мерцание плавное, ветка не пропадает'),
    @('click1',   'Мышь', 'Клики сквозь ветку, ровный свет'),
    @('click2',   'Мышь', 'Клики сквозь ветку, мерцание'),
    @('focus',    'Клавиатура и фокус', 'Фокус остается в окне под веткой'),
    @('alttab',   'Клавиатура и фокус', 'Alt+Tab не видит Glowrim'),
    @('hide',     'Управление', 'Скрыть и показать'),
    @('second',   'Управление', 'Повторный запуск не создает вторую ветку'),
    @('cpu',      'Нагрузка', 'Процессор'),
    @('memory',   'Нагрузка', 'Память'),
    @('gdi',      'Нагрузка', 'Графические объекты Windows не копятся'),
    @('exit',     'Выход', 'Glowrim закрывается полностью'),
    @('eye1',     'Глазами', 'Ветка выглядит чисто'),
    @('eye2',     'Глазами', 'Огоньки мерцают мягко'),
    @('eye3',     'Глазами', 'Значок и меню у часов работают'),
    @('eye4',     'Глазами', 'В списке Alt+Tab нет окна Glowrim'),
    @('eye5',     'Глазами', 'Клик сквозь огоньки в своей программе')
)) { $checks += @{ id = $row[0]; group = $row[1]; title = $row[2]; done = $false; status = $NONE; detail = 'До этого пункта тест не дошел' } }

$build = ''
$run = @{ closed = $false; warning = $false; clickRuns = 0; altRule = $false; mark = 0; memory = 0; w = 0; h = 0; gw = 0; gh = 0; black = $null; system = @(); images = @(); clicks = @(); usage = @(); note = ''; stop = ''; alpha = $null; started = (Get-Date) }

function Set-Check([string]$id, [string]$status, [string]$detail) {
    foreach ($c in $checks) { if ($c.id -eq $id) { $c.status = $status; $c.detail = $detail; $c.done = $true } }
}
function Test-Check([string]$id, [bool]$ok, [string]$detail) {
    if ($ok) { Set-Check $id $PASS $detail } else { Set-Check $id $FAIL $detail }
}
function Format-Number($value, [int]$digits = 1) {
    return ("{0:N$digits}" -f [double]$value).Replace([string][char]0xA0, ' ')
}
function Write-Progress2([string]$text) {
    try { Add-Content -LiteralPath $progress -Encoding UTF8 -Value ((Get-Date -Format 'HH:mm:ss') + ' ' + $text) } catch { }
    if (-not $Agent) { Write-Host $text }
}

# Имя пользователя, имя компьютера и пути в отчет не попадают.
function Protect-Text([string]$text) {
    if (-not $text) { return '' }
    foreach ($p in @($root, $env:USERPROFILE)) { if ($p) { $text = $text.Replace($p, '<папка>') } }
    $text = $text -replace '[A-Za-z]:\\[^"''<>|\r\n]*', '<путь>'
    $text = $text -replace '\\\\[^\s"''<>|]+', '<путь>'
    foreach ($n in @($env:USERNAME, $env:COMPUTERNAME)) { if ($n -and $n.Length -ge 3) { $text = $text.Replace($n, '<имя>') } }
    return $text
}
function Esc([string]$text) {
    return (Protect-Text $text).Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;').Replace('"', '&quot;')
}

function Get-Failure($record) {
    $e = $record.Exception
    while ($e.InnerException) { $e = $e.InnerException }
    $kind = 'error'
    if ("$e" -match '^GlowrimTest\.Stopped') { $kind = 'stop' }
    elseif ("$e" -match '^GlowrimTest\.Lost') { $kind = 'lost' }
    elseif ("$e" -match '^GlowrimTest\.Obstructed') { $kind = 'blocked' }
    elseif ($record.TargetObject -is [string] -and $record.TargetObject -eq $e.Message) { $kind = 'blocked' } # наш throw с пояснением
    $text = $e.Message
    if ($kind -eq 'error') { $text = 'Сбой самого теста, строка ' + $record.InvocationInfo.ScriptLineNumber + ': ' + $e.Message }
    return @{ kind = $kind; text = (Protect-Text $text) }
}

# Шаг либо заполняет свои пункты, либо они остаются непроверенными с причиной.
function Step([string[]]$ids, [scriptblock]$body) {
    try { & $body }
    catch {
        $f = Get-Failure $_
        if ($run.stop) { $f = @{ kind = 'stop'; text = $run.stop } }
        if ($f.kind -eq 'lost') {
            foreach ($id in $ids) { Set-Check $id $FAIL $f.text }
            Write-Progress2 ('Ошибка: ' + $f.text)
            if (-not [GlowrimTest.Harness]::Find()) { $run.stop = $f.text; throw }
            return
        }
        foreach ($c in $checks) { if (($ids -contains $c.id) -and -not $c.done) { $c.detail = $f.text; $c.done = $true } }
        if ($f.kind -eq 'stop') { $run.stop = $f.text; throw }
        Write-Progress2 ('Пункт пропущен: ' + $f.text)
    }
}
function Stop-Test([string]$why) { $run.stop = $why; throw 'STOP' }

# ---------- подготовка ----------

function Get-Files {
    $list = Get-Content -LiteralPath (Join-Path $root 'SHA256SUMS.txt') -Encoding UTF8 | Where-Object { $_ -match '^[0-9a-f]{64}  ' }
    $bad = @()
    foreach ($line in $list) {
        $name = $line.Substring(66)
        $file = $root
        foreach ($part in $name.Split('/')) { $file = Join-Path $file $part }
        if (-not (Test-Path -LiteralPath $file)) { $bad += "$name отсутствует"; continue }
        if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLower() -ne $line.Substring(0, 64)) { $bad += "$name изменен" }
    }
    return @{ count = @($list).Count; bad = $bad }
}

function Add-System([string]$name, [string]$value) { $run.system += , @($name, (Protect-Text $value)) }

function Read-System {
    $arch = -1; $build = 0; $server = $false
    try {
        $os = Get-CimInstance Win32_OperatingSystem
        $build = [int]$os.BuildNumber
        $server = $os.ProductType -ne 1 # у Windows Server 2025 тот же номер сборки, что у Windows 11
        $ubr = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').UBR
        $display = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').DisplayVersion
        Add-System 'Windows' "$($os.Caption) $display, сборка $build.$ubr"
        Add-System 'Память' ((Format-Number ($os.TotalVisibleMemorySize / 1MB) 0) + ' ГБ')
    } catch { Add-System 'Windows' 'не удалось прочитать' }
    try {
        $cpu = @(Get-CimInstance Win32_Processor)[0]
        $arch = [int]$cpu.Architecture
        $name = switch ($arch) { 9 { 'x64' } 12 { 'Arm64' } default { "код $arch" } }
        Add-System 'Процессор' "$($cpu.Name.Trim()), $name, потоков $($cpu.NumberOfLogicalProcessors)"
    } catch { Add-System 'Процессор' 'не удалось прочитать' }
    try { foreach ($g in @(Get-CimInstance Win32_VideoController)) { Add-System 'Видеокарта' "$($g.Name), драйвер $($g.DriverVersion)" } } catch { }
    try {
        $model = (Get-CimInstance Win32_ComputerSystem).Model
        $vm = $model -match 'VMware|VirtualBox|Virtual Machine|Parallels|QEMU|KVM'
        Add-System 'Виртуальная машина' $(if ($vm) { 'да' } else { 'признаков нет' })
    } catch { }
    try {
        $battery = @(Get-CimInstance Win32_Battery)
        if ($battery.Count) { Add-System 'Питание' $(if ($battery[0].BatteryStatus -eq 1) { 'от батареи' } else { 'от сети' }) }
        else { Add-System 'Питание' 'батареи нет' }
    } catch { }
    try {
        $sac = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy').VerifiedAndReputablePolicyState
        Add-System 'Интеллектуальное управление приложениями' $(switch ($sac) { 0 { 'выключено' } 1 { 'включено' } 2 { 'режим оценки' } default { 'неизвестно' } })
    } catch { }
    try { Add-System 'Защита Defender в реальном времени' $(if ((Get-MpComputerStatus).RealTimeProtectionEnabled) { 'включена' } else { 'выключена или работает другая защита' }) } catch { }
    try {
        $run.mark = 0
        $mark = @(Get-Item -LiteralPath $exe -Stream * | Where-Object { $_.Stream -eq 'Zone.Identifier' }).Count
        $run.mark = $mark
        Add-System 'Пометка «файл из интернета»' $(if ($mark) { 'есть' } else { 'нет, SmartScreen мог не проверять файл' })
    } catch { }
    try {
        $id = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
        Add-System 'Права администратора' $(if ($id.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { 'да, для теста они не нужны' } else { 'нет' })
    } catch { }
    Add-System 'PowerShell' "$($PSVersionTable.PSVersion)"

    if ($server) { Set-Check 'system' $NONE "Сборка $build, Windows Server. Это не Windows 11, результат справочный" }
    elseif ($build -ge 22000 -and $arch -eq 9) { Set-Check 'system' $PASS "Сборка $build, x64" }
    elseif ($build -ge 22000 -and $arch -eq 12) { Set-Check 'system' $NONE 'Windows 11 на Arm. Glowrim работает через эмуляцию x64, на обычном ПК нужен отдельный прогон' }
    elseif ($build -gt 0 -and $build -lt 22000) { Set-Check 'system' $NONE "Сборка $build. Это не Windows 11, результат справочный" }
    else { Set-Check 'system' $NONE 'Версию Windows не удалось прочитать' }
}

function Get-LaunchProblem($r) {
    if ($r.TimedOut -and -not $r.Started) { return 'Windows две минуты ждала ответа на предупреждение. Запуск не состоялся' }
    if ($r.Started) { return '' }
    switch ($r.NativeError) {
        1223 { return 'Запуск отменен в окне предупреждения Windows' }
        225 { return 'Защита Windows сочла файл опасным и не дала запустить' }
        226 { return 'Защита Windows удалила файл' }
        1260 { return 'Запуск запрещен политикой этого компьютера' }
        4551 { return 'Интеллектуальное управление приложениями заблокировало файл' }
        2 { return 'Файл Glowrim.exe исчез. Возможно, его забрала в карантин защита' }
        5 { return 'Windows отказала в доступе к файлу' }
        default { return "Windows не запустила файл, код $($r.NativeError)" }
    }
}

# ---------- отчет ----------

function Get-Summary {
    $p = @($checks | Where-Object { $_.status -eq $PASS }).Count
    $f = @($checks | Where-Object { $_.status -eq $FAIL }).Count
    $n = @($checks | Where-Object { $_.status -eq $NONE }).Count
    if ($run.stop) { $line = "Тест не закончен. Прошло $p из $($checks.Count)" }
    elseif ($f) { $line = "Есть ошибки. Не прошло $f из $($checks.Count)" }
    elseif ($n) { $line = "Ошибок нет, но проверено не все. Осталось $n из $($checks.Count)" }
    else { $line = "Прошли все пункты, $p из $($checks.Count)" }
    return @{ pass = $p; fail = $f; none = $n; line = $line }
}

function New-Report {
    $sum = Get-Summary
    $h = @()
    $h += '<!doctype html><html lang="ru"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">'
    $h += '<meta http-equiv="Content-Security-Policy" content="default-src ''none''; img-src data:; style-src ''unsafe-inline''">'
    $h += '<title>Отчет о тесте Glowrim</title><style>'
    $h += 'body{margin:0;background:#f7f6f2;color:#262624;font:16px/1.5 Inter,"Segoe UI",system-ui,sans-serif}main{max-width:920px;margin:auto;padding:40px 24px 64px}'
    $h += 'h1{font-size:30px;line-height:1.2;margin:0 0 8px}h2{font-size:20px;margin:36px 0 10px}p{margin:0 0 10px;max-width:68ch}.quiet{color:#66645d}'
    $h += 'table{border-collapse:collapse;width:100%}td,th{text-align:left;vertical-align:top;padding:9px 12px 9px 0;border-top:1px solid #d9d6cc}th{font-weight:600}'
    $h += 'td.s{white-space:nowrap;font-weight:600}.ok{color:#2c6a3f}.bad{color:#a32d1c}.no{color:#7a5a00}figure{margin:0}figcaption{font-size:14px;color:#66645d;margin-top:4px}'
    $h += '.shots{display:grid;grid-template-columns:repeat(auto-fit,minmax(280px,1fr));gap:18px}.shots img{width:100%;height:auto;display:block;border:1px solid #d9d6cc}</style></head><body><main>'
    $h += '<h1>' + (Esc $sum.line) + '</h1>'
    $h += "<p>Прошло $($sum.pass), не прошло $($sum.fail), не проверено $($sum.none). Проверка от $(Get-Date -Format 'dd.MM.yyyy HH:mm'), длилась $([int]((Get-Date) - $run.started).TotalMinutes) мин.</p>"
    if ($run.stop) { $h += '<p><b>Тест закончился раньше.</b> ' + (Esc $run.stop) + '</p>' }
    $open = @($checks | Where-Object { $_.status -eq $FAIL }) + @($checks | Where-Object { $_.status -eq $NONE })
    if ($open.Count -and -not $run.stop) { $h += '<ul>' + (@($open | ForEach-Object { '<li>' + (Esc $_.title) + ': ' + $_.status + '</li>' }) -join '') + '</ul>' }
    $h += '<p class="quiet">Если хочешь помочь, прикрепи отчет к issue на GitHub: https://github.com/vishnevskyoleg/glowrim/issues. Issue видят все. В отчете есть версия Windows, процессор, память, видеокарта с драйвером, экраны, тип питания, состояние Defender и Smart App Control, права администратора, время теста, снимки окна теста и твой комментарий. Имени пользователя, имени компьютера, путей и списка программ нет.</p>'

    $group = ''
    foreach ($c in $checks) {
        if ($c.group -ne $group) {
            if ($group) { $h += '</table>' }
            $group = $c.group
            $h += '<h2>' + (Esc $group) + '</h2><table>'
        }
        $css = 'no'; if ($c.status -eq $PASS) { $css = 'ok' } elseif ($c.status -eq $FAIL) { $css = 'bad' }
        $h += "<tr><td style=`"width:34%`">$(Esc $c.title)</td><td class=`"s $css`" style=`"width:16%`">$($c.status)</td><td>$(Esc $c.detail)</td></tr>"
    }
    $h += '</table>'
    if ($run.note) { $h += '<h2>Комментарий</h2><p>' + (Esc $run.note) + '</p>' }

    if ($run.clicks.Count) {
        $h += '<h2>Клики подробно</h2><table><tr><th>Свет и действие</th><th>Дошло</th><th>Ветка</th><th>Лампы</th><th>Пустые места</th><th>Первая потеря</th></tr>'
        foreach ($c in $run.clicks) { $h += "<tr><td>$(Esc $c.name)</td><td>$($c.got) из $($c.sent), план $($c.plan)</td><td>$($c.branch)</td><td>$($c.bulb)</td><td>$($c.clear)</td><td>$(Esc $c.miss)</td></tr>" }
        $h += '</table>'
    }
    if ($run.usage.Count) {
        $h += '<h2>Нагрузка подробно</h2><table><tr><th>Режим</th><th>Секунд</th><th>CPU Glowrim</th><th>CPU всей машины</th><th>Память</th><th>GDI</th><th>USER</th><th>Кадров в секунду</th></tr>'
        foreach ($u in $run.usage) { $h += "<tr><td>$($u.name)</td><td>$($u.seconds)</td><td>$($u.cpu)%</td><td>$($u.system)%</td><td>$($u.memory) МБ</td><td>$($u.gdi)</td><td>$($u.user)</td><td>$($u.fps)</td></tr>" }
        $h += '</table>'
    }
    if ($run.images.Count) {
        $h += '<h2>Снимки тестового окна</h2><div class="shots">'
        foreach ($i in $run.images) { $h += '<figure><img alt="' + (Esc $i.name) + '" src="data:image/png;base64,' + $i.data + '"><figcaption>' + (Esc $i.name) + '</figcaption></figure>' }
        $h += '</div>'
    }
    $h += '<h2>Компьютер</h2><table>'
    foreach ($s in $run.system) { $h += "<tr><td style=`"width:34%`">$(Esc $s[0])</td><td>$(Esc $s[1])</td></tr>" }
    $h += '</table><h2>Чего этот тест не проверяет</h2><p>Нагрузку на видеокарту и диспетчер окон Windows, второй монитор, смену масштаба и разрешения на ходу, сон, игры и видео на весь экран, работу больше нескольких минут. Процент CPU относится к процессу Glowrim и считается от всей машины.</p>'
    $data = @{ version = 1; summary = $sum; stop = (Protect-Text $run.stop); checks = @($checks | ForEach-Object { @{ id = $_.id; title = $_.title; status = $_.status; detail = (Protect-Text $_.detail) } }) }
    $h += '<script type="application/json" id="data">' + ((ConvertTo-Json $data -Depth 5 -Compress).Replace('</', '<\/')) + '</script></main></body></html>'
    Set-Content -LiteralPath (Join-Path $result $reportName) -Encoding UTF8 -Value ($h -join "`r`n")
}

# ---------- проверки в окне ----------

function Invoke-Launch {
    $r = [GlowrimTest.Harness]::Launch($exe, '--self-test', 120000, 30000, $false)
    $problem = Get-LaunchProblem $r
    if ($problem) {
        Set-Check 'start' $FAIL $problem
        Set-Check 'smart' $FAIL $problem
        Set-Check 'render' $NONE 'Файл не запустился'
        Stop-Test $problem
    }
    if ($r.TimedOut) { Set-Check 'render' $FAIL 'Самопроверка не закончилась за 30 секунд' }
    else { Test-Check 'render' ($r.ExitCode -eq 0) "Код $($r.ExitCode), ожидается 0" }
    $run.warning = $r.WarningSeen

    [GlowrimTest.Harness]::WatchFocus($true)
    $r = [GlowrimTest.Harness]::Launch($exe, '--steady', 120000, 15000, $true)
    $problem = Get-LaunchProblem $r
    if (-not $problem -and $r.Exited) { $problem = "Glowrim закрылся сразу после запуска, код $($r.ExitCode)" }
    if (-not $problem -and -not [GlowrimTest.Harness]::Find()) { $problem = 'Процесс есть, но окно Glowrim за 15 секунд не появилось' }
    if ($problem) { Set-Check 'start' $FAIL $problem; Stop-Test $problem }
    [GlowrimTest.Harness]::WatchFocus($false)
    Set-Check 'start' $PASS 'Процесс работает, окно ветки создано'
    if ($run.warning -or $r.WarningSeen) { Set-Check 'smart' $FAIL 'Во время запуска вперед вышло другое окно, похоже на предупреждение Windows. Запуск разрешил человек' }
    elseif (-not $run.mark) { Set-Check 'smart' $NONE 'Предупреждений не было, но у файла нет пометки «из интернета», и SmartScreen мог его не проверять' }
    else { Set-Check 'smart' $PASS 'Файл с пометкой «из интернета» запустился без предупреждений' }
    $lost = [GlowrimTest.Harness]::FocusToGlowrim
    if ($lost) { Set-Check 'focus0' $FAIL 'После запуска активным стало окно Glowrim' }
    elseif ([GlowrimTest.Harness]::FocusToOther) { Set-Check 'focus0' $NONE 'Во время запуска вперед вышла другая программа' }
    else { Set-Check 'focus0' $PASS 'Активным осталось тестовое окно' }
    Start-Sleep -Milliseconds 500
}

function Test-Window {
    $i = [GlowrimTest.Harness]::Find()
    $run.w = $i.Width; $run.h = $i.Height
    $need = @{ 'поверх остальных' = 0x8; 'пропуск мыши' = 0x20; 'без кнопки на панели' = 0x80; 'прозрачный слой' = 0x80000; 'без активации' = 0x8000000 }
    $miss = @($need.Keys | Where-Object { -not ($i.Style -band $need[$_]) })
    if (-not $i.AbovePad) { $miss += 'лежит ниже тестового окна' }
    if (-not $i.Visible) { $miss += 'не видно' }
    if ($miss.Count) { Set-Check 'styles' $FAIL ('Нет свойств: ' + ($miss -join ', ')) }
    else { Set-Check 'styles' $PASS ('Стили 0x{0:X8}, окно выше тестового' -f $i.Style) }
    $ok = $i.Width -eq 512 -and $i.Height -eq 224 -and $i.X -eq $i.WorkX -and $i.Y -eq $i.WorkY
    Test-Check 'place' $ok "$($i.Width)x$($i.Height) в точке $($i.X);$($i.Y), рабочая область с $($i.WorkX);$($i.WorkY), масштаб $([int]($i.Dpi * 100 / 96))%"
    $run.altRule = -not $i.InAltTab
}

function Test-Picture {
    $w = $run.w + 32; $h = $run.h + 24
    $grounds = @(@('белом', -1, $false), @('черном', -16777216, $false), @('синем', -15189808, $false), @('клетчатом', -1, $true))
    [void][GlowrimTest.Harness]::Command(3)
    $ideal = New-Object 'int[][]' 4; $empty = New-Object 'int[][]' 4; $shot = New-Object 'int[][]' 4
    for ($n = 0; $n -lt 4; $n++) {
        [GlowrimTest.Harness]::Ground($grounds[$n][1], $grounds[$n][2])
        $ideal[$n] = [GlowrimTest.Harness]::Ideal($w, $h, $grounds[$n][1], $grounds[$n][2])
        $empty[$n] = [GlowrimTest.Harness]::Grab($w, $h)
        # Пустое тестовое окно должно сниматься ровно таким, каким нарисовано.
        if ([GlowrimTest.Pixels]::CountDifferent($empty[$n], $ideal[$n], 8)) {
            throw 'На снимке пустого тестового окна есть посторонний слой или цветокоррекция. Снимок не сохранен'
        }
    }
    [void][GlowrimTest.Harness]::Command(1)
    [GlowrimTest.Harness]::Require(1)
    for ($n = 0; $n -lt 4; $n++) {
        [GlowrimTest.Harness]::Ground($grounds[$n][1], $grounds[$n][2])
        $shot[$n] = [GlowrimTest.Harness]::Grab($w, $h)
    }
    [GlowrimTest.Harness]::Require(1)
    $others = New-Object 'int[][]' 2; $others[0] = $shot[2]; $others[1] = $shot[3]
    $back = New-Object 'int[][]' 2; $back[0] = $empty[2]; $back[1] = $empty[3]
    $a = [GlowrimTest.Pixels]::Analyze($w, $h, $shot[0], $shot[1], $empty[0], $empty[1], $others, $back)
    $run.alpha = $a.Alpha; $run.black = $shot[1]; $run.gw = $w; $run.gh = $h
    # Поле вокруг ветки должно остаться чистым. Иначе в кадр попало чужое, и снимки в отчет не идут.
    if ($a.EdgeAlpha -le 3 -and (-not [GlowrimTest.Harness]::ForeignLayer -or $a.BlendShare -ge 0.995)) { for ($n = 0; $n -lt 4; $n++) {
        $run.images += @{ name = "Ровный свет на $($grounds[$n][0]) фоне"; data = [GlowrimTest.Harness]::Png($shot[$n], $w, $h) }
    } }
    $visible = 0; if ($a.Gaps) { $visible = 100.0 * $a.GapsVisible / $a.Gaps }
    $ok = $a.Opaque -ge 5000 -and $a.Clear -ge 5000 -and $a.Gaps -ge 500 -and $visible -ge 90
    Test-Check 'alpha' $ok "Просветов между иголками $($a.Gaps) пикселей, фон виден в $(Format-Number $visible)%. Плотных пикселей $($a.Opaque), полностью прозрачных $($a.Clear)"
    $share = 100.0 * $a.BlendShare; $bad = 100.0 * $a.BadAlpha / $a.Total
    Test-Check 'blend' ($share -ge 99.5 -and $bad -le 0.5) "На синем и клетчатом фоне с расчетом совпало $(Format-Number $share 2)% пикселей, допуск 3 единицы из 255. Самое большое отличие $($a.BlendMax). Белый и черный снимки расходятся в $(Format-Number $bad 2)% пикселей"
    $inside = [GlowrimTest.Pixels]::Border($a.Alpha, $w, $run.w, $run.h)
    Test-Check 'edge' ($a.EdgeAlpha -le 3 -and $inside -le 26) "Непрозрачность на правой и нижней границе окна до $(Format-Number ($inside / 2.55))%, допустимо 10%. За границей окна следов $(if ($a.EdgeAlpha -gt 3) { 'есть' } else { 'нет' })"
}

function Test-Light {
    [GlowrimTest.Harness]::Ground(-16777216, $false)
    if ($null -eq $run.alpha) { throw 'Нет снимка ветки, сравнить свет не с чем' }
    $w = $run.gw; $h = $run.gh
    $solid = [GlowrimTest.Pixels]::Solid($run.alpha)
    $bulbs = [GlowrimTest.Pixels]::Bulbs($run.alpha, $run.black)
    if ($bulbs.Count -lt 20) { throw 'На снимке не нашлись лампы' }

    [void][GlowrimTest.Harness]::Command(1)
    [GlowrimTest.Harness]::Require(1)
    $before = [GlowrimTest.Harness]::Frames()
    $frames = [GlowrimTest.Harness]::Series($w, $h, 12, 250)
    $drawn = [GlowrimTest.Harness]::Frames() - $before
    [GlowrimTest.Harness]::Require(1)
    $r = [GlowrimTest.Pixels]::Light($frames, $run.black, $solid, $bulbs)
    Test-Check 'steady' ($r.Changed -eq 0 -and $drawn -eq 0 -and $r.Missing -eq 0) "Снимков $($r.Frames), изменившихся $($r.Changed). Лишних кадров нарисовано $drawn"

    [void][GlowrimTest.Harness]::Command(2)
    [GlowrimTest.Harness]::Require(2)
    $before = [GlowrimTest.Harness]::Frames(); $from = Get-Date
    $frames = [GlowrimTest.Harness]::Series($w, $h, 80, 30)
    $seconds = ((Get-Date) - $from).TotalSeconds
    $drawn = [GlowrimTest.Harness]::Frames() - $before
    $fps = $drawn / $seconds
    $r = [GlowrimTest.Pixels]::Light($frames, $run.black, $solid, $bulbs)
    $gap = $seconds / 80
    [GlowrimTest.Harness]::Require(2)
    $ground = [GlowrimTest.Harness]::Ideal($w, $h, -16777216, $false)
    foreach ($p in @(@('Мерцание, первый кадр', 0), @('Мерцание, кадр через полторы секунды', [int][Math]::Min(79, 1.5 / $gap)))) {
        if (-not [GlowrimTest.Harness]::ForeignLayer -and [GlowrimTest.Pixels]::MarginClean($frames[$p[1]], $ground, $w, $run.w, $run.h)) {
            $run.images += @{ name = $p[0]; data = [GlowrimTest.Harness]::Png($frames[$p[1]], $w, $h) }
        }
    }
    $text = "Яркость ламп от $(Format-Number (100 * $r.Min) 0)% до $(Format-Number (100 * $r.Max) 0)% от ровного света, самый резкий шаг $(Format-Number (100 * $r.Step) 0)% за $(Format-Number (1000 * $gap) 0) мс. Кадров в секунду $(Format-Number $fps), ветка пропала в $($r.Missing) из $($r.Frames) снимков"
    if ($gap -gt 0.2) { Set-Check 'twinkle' $NONE "Снимки шли слишком медленно, плавность не оценить. $text" }
    else { Test-Check 'twinkle' ($r.Missing -eq 0 -and $r.Changed -ge 20 -and ($r.Max - $r.Min) -ge 0.1 -and $r.Step -le 0.3 -and $fps -ge 11 -and $fps -le 18) $text }
}

function Test-Clicks([int]$mode, [string]$id, [string]$label) {
    [void][GlowrimTest.Harness]::Command($mode)
    [GlowrimTest.Harness]::Require($mode)
    if ($null -ne $run.alpha) {
        $b = [GlowrimTest.Pixels]::Spread([GlowrimTest.Pixels]::Solid($run.alpha), 40, $run.gw, $run.gh, 4, 10)
        $l = [GlowrimTest.Pixels]::Spread([GlowrimTest.Pixels]::Bulbs($run.alpha, $run.black), 30, $run.gw, $run.gh, 4, 10)
        $c = [GlowrimTest.Pixels]::Spread([GlowrimTest.Pixels]::Empty([GlowrimTest.Pixels]::Crop($run.alpha, $run.gw, $run.w, $run.h)), 30, $run.gw, $run.gh, 4, 10)
        $points = [int[]](@($b) + @($l) + @($c))
        $where = [int[]](@(0) * @($b).Count + @(1) * @($l).Count + @(2) * @($c).Count)
    } else {
        # Снимок не получился. Кликам он не нужен, берем равномерную сетку.
        $run.gw = 512
        $points = [int[]](0..99 | ForEach-Object { $k = $_ * 37 % 100; (10 + 22 * [int][Math]::Floor($k / 10)) * 512 + 20 + 50 * ($k % 10) })
        $where = [int[]](@(3) * 100)
    }
    [GlowrimTest.Harness]::Say("Проверяю клики, $label", 'Не трогай мышь и клавиатуру. Esc останавливает тест.')
    [GlowrimTest.Harness]::WatchFocus($true)
    $lost = 0; $sent = 0; $short = $false
    try {
        foreach ($k in @(@('left', 'левая кнопка'), @('right', 'правая кнопка'), @('double', 'двойной клик'), @('wheel', 'колесо'), @('drag', 'перетаскивание'))) {
            $r = [GlowrimTest.Harness]::Click($k[0], $points, $where, $run.gw, $k[1])
            $run.clicks += @{ name = "$label, $($k[1])"; got = $r.Received; sent = $r.Sent; plan = $r.Planned; branch = $r.OnBranch; bulb = $r.OnBulb; clear = $r.OnClear; miss = $r.FirstMiss }
            $lost += $r.Sent - $r.Received; $sent += $r.Sent
            if ($r.Sent -lt 100) { $short = $true }
        }
    } catch {
        $f = Get-Failure $_
        if ($lost -and $f.kind -ne 'lost') { Set-Check $id $FAIL "Потеряно $lost из $sent действий, потом серия прервалась. $($f.text)" }
        throw
    } finally { [GlowrimTest.Harness]::WatchFocus($false) }
    if ($lost) { Set-Check $id $FAIL "Потеряно $lost из $sent действий" }
    elseif ($short) { Set-Check $id $NONE "Отправлено только $sent из 500 действий" }
    else { Set-Check $id $PASS "Дошли все $sent, по 100 на левую кнопку, правую, двойной клик, колесо и перетаскивание" }
    $run.clickRuns = [int]$run.clickRuns + 1
}

function Test-Focus {
    $g = [GlowrimTest.Harness]::FocusToGlowrim; $o = [GlowrimTest.Harness]::FocusToOther
    if ($g) { Set-Check 'focus' $FAIL "Glowrim забрал фокус, раз: $g" }
    elseif ([int]$run.clickRuns -lt 2) { Set-Check 'focus' $NONE 'Серии кликов прошли не полностью' }
    elseif ($o) { Set-Check 'focus' $NONE "Glowrim фокус не забирал, но вперед выходила другая программа, раз: $o" }
    else { Set-Check 'focus' $PASS 'За 1000 действий тестовое окно не потеряло фокус' }
}

function Test-AltTab {
    $r = [GlowrimTest.Harness]::AltTab()
    if ($r -eq 'glowrim' -or -not $run.altRule) { Set-Check 'alttab' $FAIL 'Glowrim попадает в переключение окон' }
    elseif ($r -eq 'ok') { Set-Check 'alttab' $PASS 'Alt+Tab переключил два тестовых окна, у Glowrim нет признаков окна из списка' }
    else { Set-Check 'alttab' $NONE 'У Glowrim нет признаков окна из списка, но Alt+Tab ушел в другую программу или не сработал' }
}

function Invoke-Command2([string]$name) {
    $r = [GlowrimTest.Harness]::Launch($exe, $name, 30000, 15000, $false)
    $problem = Get-LaunchProblem $r
    if ($problem) { throw $problem }
    if ($r.TimedOut) { return -1 }
    return $r.ExitCode
}

function Test-Commands {
    $bad = @()
    $code = Invoke-Command2 '--hide'
    if ($code -ne 0 -or [GlowrimTest.Harness]::State() -ne 3 -or [GlowrimTest.Harness]::Find().Visible) { $bad += "скрыть, код $code" }
    $before = [GlowrimTest.Harness]::Frames()
    Start-Sleep -Seconds 2
    if ([GlowrimTest.Harness]::Frames() -ne $before) { $bad += 'в скрытом режиме идут кадры' }
    $code = Invoke-Command2 '--show'
    if ($code -ne 0 -or [GlowrimTest.Harness]::State() -ne 2 -or -not [GlowrimTest.Harness]::Find().Visible) { $bad += "показать, код $code" }
    foreach ($m in @(@('--steady', 1), @('--twinkle', 2))) {
        $code = Invoke-Command2 $m[0]
        if ($code -ne 0 -or [GlowrimTest.Harness]::State() -ne $m[1]) { $bad += "$($m[0]), код $code" }
    }
    if ($bad.Count) { Set-Check 'hide' $FAIL ('Не сработало: ' + ($bad -join '; ')) }
    else { Set-Check 'hide' $PASS 'Скрытие, показ и смена света работают, в скрытом режиме кадров нет' }

    $code = Invoke-Command2 ''
    $count = @(Get-Process -Name 'Glowrim' -ErrorAction SilentlyContinue).Count
    Test-Check 'second' ($code -eq 0 -and $count -eq 1) "Второй запуск завершился с кодом $code, процессов Glowrim $count"
}

function Test-Usage {
    $cores = [Environment]::ProcessorCount
    $rows = @()
    foreach ($m in @(@('Скрыто', 3, 45, 0.5), @('Ровно', 1, 45, 0.5), @('Мерцание', 2, 120, 2.0))) {
        [void][GlowrimTest.Harness]::Command($m[1])
        Start-Sleep -Seconds 2
        $f0 = [GlowrimTest.Harness]::Frames(); $a = [GlowrimTest.Harness]::Measure()
        [GlowrimTest.Harness]::Wait($m[2], "Измеряю нагрузку, режим «$($m[0])»", 'Не запускай программы, иначе цифры собьются.')
        $b = [GlowrimTest.Harness]::Measure(); $f1 = [GlowrimTest.Harness]::Frames()
        $sec = ($b.At - $a.At).TotalSeconds
        $cpu = 100.0 * ($b.CpuSeconds - $a.CpuSeconds) / $sec / $cores
        [GlowrimTest.Harness]::Require($m[1])
        $all = 0; if ($b.SystemTotal -gt $a.SystemTotal) { $all = 100.0 * ($b.SystemBusy - $a.SystemBusy) / ($b.SystemTotal - $a.SystemTotal) }
        $rows += @{ limit = $m[3]; value = $cpu; core = $cpu * $cores; private0 = $a.PrivateMb; private1 = $b.PrivateMb }
        $run.usage += @{ name = $m[0]; seconds = [int]$sec; cpu = (Format-Number $cpu 2); system = (Format-Number $all); memory = (Format-Number $b.WorkingSetMb); gdi = $b.Gdi; user = $b.User; fps = (Format-Number (($f1 - $f0) / $sec)) }
        $run.memory = $b.WorkingSetMb
    }
    $over = @($rows | Where-Object { $_.value -gt $_.limit }).Count
    Test-Check 'cpu' ($over -eq 0) "Скрыто $(Format-Number $rows[0].value 2)%, ровно $(Format-Number $rows[1].value 2)%, мерцание $(Format-Number $rows[2].value 2)% всей машины. Мерцание занимает $(Format-Number $rows[2].core)% одного потока из $cores. Пороги 0,5, 0,5 и 2%. Диспетчер окон сюда не входит"
    $grow = $rows[2].private1 - $rows[2].private0
    Test-Check 'memory' ($grow -le 5 -and $run.memory -le 150) "Рабочий набор $(Format-Number $run.memory) МБ, рост собственной памяти за 2 минуты мерцания $(Format-Number $grow) МБ. Пороги 150 и 5 МБ"

    [GlowrimTest.Harness]::Say('Переключаю режимы', '30 кругов подряд. Esc останавливает тест.')
    $first = $null
    for ($n = 0; $n -lt 30; $n++) {
        foreach ($m in 1, 2, 3, 5) { [void][GlowrimTest.Harness]::Command($m) }
        if ($n -eq 4) { $first = [GlowrimTest.Harness]::Measure() }
        [GlowrimTest.Harness]::Checkpoint()
    }
    [GlowrimTest.Harness]::Require(2)
    $last = [GlowrimTest.Harness]::Measure()
    $skipped = [GlowrimTest.Harness]::Skipped()
    if ($first.Gdi -le 0) { Set-Check 'gdi' $NONE 'Windows не отдала число объектов'; return }
    Test-Check 'gdi' ($last.Gdi - $first.Gdi -le 2 -and $last.User - $first.User -le 2) "После 5 кругов GDI $($first.Gdi) и USER $($first.User), после 30 кругов $($last.Gdi) и $($last.User). Отказов Windows обновить окно $skipped"
}

function Test-Eyes {
    $yes = @('Да', 'Нет', 'Не знаю')
    [GlowrimTest.Harness]::EscStops($false)
    [void][GlowrimTest.Harness]::Command(2)
    [GlowrimTest.Harness]::Ground(-1, $true)
    $list = @(
        @('eye1', 'Ветка выглядит чисто?', 'Посмотри на ветку вверху этого окна. Вокруг нее не должно быть прямоугольника, темной или синей каймы.', 'Да', $false, $false),
        @('eye2', 'Огоньки мерцают мягко?', 'Последи за ними секунд десять. Резких вспышек и пропаданий быть не должно.', 'Да', $false, $false),
        @('eye3', 'Меню у часов работает?', 'Найди внизу справа красный значок Glowrim. Если его не видно, нажми стрелку рядом с часами. Нажми на значок, выбери Steady, потом Twinkle. Свет должен стать ровным и снова замерцать. Exit пока не нажимай.', 'Да', $true, $false),
        @('eye4', 'В списке Alt+Tab есть отдельное окно Glowrim?', 'Зажми Alt и нажми Tab. «Окно теста» там будет, это нормально.', 'Нет', $true, $false),
        @('eye5', 'Клик прошел сквозь огоньки?', 'Подвинь любое свое окно под ветку в левом верхнем углу экрана. Нажми сквозь огоньки на вкладку или кнопку. Если что-то пошло не так, напиши ниже в двух словах.', 'Да', $true, $true)
    )
    $n = 0
    [GlowrimTest.Harness]::Require(2)
    foreach ($q in $list) {
        $n++
        if (-not [GlowrimTest.Harness]::Find()) { throw 'Glowrim закрыт. Возможно, человек выбрал Exit в меню' }
        [void][GlowrimTest.Harness]::Command(2)
        [GlowrimTest.Harness]::MoveAside($q[4])
        $note = ''
        Write-Progress2 "Жду ответа человека в окне теста, вопрос $n из $($list.Count)"
        $a = [GlowrimTest.Harness]::Ask("$n из $($list.Count). $($q[1])", $q[2], [string[]]$yes, $q[5], 300, [ref]$note)
        if ($note) { $run.note = $note }
        if (-not $a) { Set-Check $q[0] $NONE 'Ответа не было 5 минут'; break }
        elseif ($a -eq 'Не знаю') { Set-Check $q[0] $NONE 'Человек ответил «Не знаю»' }
        else { Test-Check $q[0] ($a -eq $q[3]) "Человек ответил «$a»" }
    }
    [GlowrimTest.Harness]::MoveAside($false)
    [GlowrimTest.Harness]::EscStops($true)
}

function Test-Exit {
    if (-not [GlowrimTest.Harness]::Find()) { $run.closed = $true; throw 'Glowrim закрыли до этой проверки' }
    $code = Invoke-Command2 '--exit'
    $gone = [GlowrimTest.Harness]::EnsureGone(5000)
    $run.closed = $true
    $left = @(Get-Process -Name 'Glowrim' -ErrorAction SilentlyContinue).Count
    if (-not $gone) { Set-Check 'exit' $FAIL "Код $code. За 5 секунд процесс не закрылся, тест завершил его сам" }
    else { Test-Check 'exit' ($code -eq 0 -and $left -eq 0) "Код $code, процессов Glowrim осталось $left" }
}

# Компилятор .NET Framework пишет через кодовую страницу Windows. Если в пути к папке есть буквы не из нее,
# например кириллица в английской Windows, сборка падает. Тогда берем другую папку и потом удаляем ее.
function Get-BuildFolder {
    $name = 'GlowrimTest-' + [Guid]::NewGuid().ToString('N')
    foreach ($path in @($tmp, (Join-Path ([IO.Path]::GetTempPath()) $name), "$env:ProgramData\$name")) {
        $ansi = [Text.Encoding]::Default
        if ($ansi.GetString($ansi.GetBytes($path)) -ceq $path) { return $path }
    }
    return $tmp
}

# Сразу после сборки файлы бывают заняты, например антивирусом. Одной попытки мало.
function Remove-Build {
    for ($n = 0; $n -lt 40 -and (Test-Path -LiteralPath $build); $n++) {
        if ($n) { Start-Sleep -Milliseconds 250 }
        try { Remove-Item -LiteralPath $build -Recurse -Force } catch { }
    }
}

# ---------- порядок ----------

if ($CheckFiles) {
    $files = Get-Files
    foreach ($f in $files.bad) { Write-Host "Не совпал: $f" }
    if ($files.bad.Count -or $files.count -le 5) { Write-Host 'Glowrim не запускай'; exit 1 }
    Write-Host "OK, SHA-256 совпал у $($files.count) файлов"
    exit 0
}

$exitCode = 3
$opened = $false
try {
    if (-not (Test-Path -LiteralPath $result)) { [void](New-Item -ItemType Directory -Path $result) }
    Set-Content -LiteralPath $progress -Encoding UTF8 -Value 'Тест начат'
} catch {
    Write-Host 'Не могу записать в папку теста. Распакуй архив в обычную папку на этом компьютере и запусти еще раз.'
    exit 3
}

try {
    # Первым: в таком режиме не работает и подсчет SHA-256.
    if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') {
        Stop-Test 'Политика компьютера ограничивает PowerShell. Glowrim не запускался, нужен ручной путь из README.html'
    }
    $files = Get-Files
    if ($files.bad.Count) { Set-Check 'files' $FAIL ($files.bad -join '; ') } else { Test-Check 'files' ($files.count -gt 5) "SHA-256 совпал у $($files.count) файлов" }
    Write-Progress2 'Читаю сведения о системе'
    Read-System
    if ($files.bad.Count -or $files.count -le 5) { Stop-Test 'Файлы архива не совпали с контрольными суммами. Glowrim не запускался' }

    $run.oldTemp = $env:TEMP, $env:TMP
    $build = Get-BuildFolder
    [void](New-Item -ItemType Directory -Path $build -Force)
    $code = @((Join-Path $PSScriptRoot 'Pixels.cs'), (Join-Path $PSScriptRoot 'Harness.cs'))
    $refs = 'System', 'System.Drawing', 'System.Windows.Forms'
    Write-Progress2 'Собираю тестовое окно'
    try {
        try { $env:TEMP = $build; $env:TMP = $build; Add-Type -LiteralPath $code -ReferencedAssemblies $refs -IgnoreWarnings }
        finally { $env:TEMP, $env:TMP = $run.oldTemp }
    } catch {
        Stop-Test ('Windows не дала собрать тестовое окно. ' + (Get-Failure $_).text)
    }
    [GlowrimTest.Harness]::ProgressFile = $progress
    [GlowrimTest.Harness]::Dpi()
    $n = 0
    foreach ($m in [GlowrimTest.Harness]::Monitors()) { $n++; Add-System "Экран $n" $m }
    if ([GlowrimTest.Harness]::RemoteSession()) { Add-System 'Удаленный рабочий стол' 'да, цвет и частота кадров могут отличаться' }
    if (-not [Environment]::UserInteractive -or $n -eq 0) { Stop-Test 'Нет рабочего стола. Запусти тест из обычного сеанса Windows, не через SSH и не из службы' }
    if ([GlowrimTest.Harness]::AlreadyRunning()) { Stop-Test 'Glowrim уже запущен. Закрой его через красный значок у часов, Exit Glowrim, и начни тест снова' }

    [GlowrimTest.Harness]::Open(); $opened = $true
    $note = ''
    Write-Progress2 'Жду, пока человек нажмет «Начать» в окне теста'
    $a = [GlowrimTest.Harness]::Ask('Можно начинать тест Glowrim?',
        "Около двух минут курсор будет двигаться сам и нажимать только внутри этого окна. Потом 4 минуты замеров и 5 коротких вопросов.`r`n`r`nСохрани открытые файлы. Не трогай мышь и клавиатуру, пока не появятся вопросы. Остановить тест можно клавишей Esc.`r`n`r`nЕсли Windows покажет предупреждение о неизвестном издателе, выбери «Не выполнять». Тест запишет это как результат.",
        [string[]]@('Начать', 'Отменить'), $false, 900, [ref]$note)
    if ($a -ne 'Начать') { Stop-Test $(if ($a) { 'Человек отменил тест. Glowrim не запускался' } else { 'Кнопку «Начать» не нажали за 15 минут. Glowrim не запускался' }) }
    [GlowrimTest.Harness]::Begin()
    [GlowrimTest.Harness]::Say('Запускаю Glowrim', 'Esc останавливает тест.')

    Step @('render', 'start', 'smart', 'focus0') { Invoke-Launch }
    Step @('styles', 'place') { Test-Window }
    if (-not $run.w) { $run.w = 512; $run.h = 224 }
    [GlowrimTest.Harness]::Say('Проверяю прозрачность и свет', 'Не трогай мышь и клавиатуру. Esc останавливает тест.')
    Step @('alpha', 'blend', 'edge') { Test-Picture }
    Step @('steady', 'twinkle') { Test-Light }
    Step @('click1') { Test-Clicks 1 'click1' 'ровный свет' }
    Step @('click2') { Test-Clicks 2 'click2' 'мерцание' }
    Step @('focus') { Test-Focus }
    Step @('alttab') { Test-AltTab }
    Step @('hide', 'second') { Test-Commands }
    Step @('cpu', 'memory', 'gdi') { Test-Usage }
    Step @('eye1', 'eye2', 'eye3', 'eye4', 'eye5') { Test-Eyes }
    Step @('exit') { Test-Exit }
} catch {
    if (-not $run.stop) { $run.stop = (Get-Failure $_).text }
} finally {
    if ($opened -and -not $run.closed) {
        try { [void][GlowrimTest.Harness]::Command(4) } catch { }
        try { [void][GlowrimTest.Harness]::EnsureGone(5000) } catch { }
        try {
            if (-not [GlowrimTest.Harness]::Cleanup(60) -and $run.stop) { $run.stop += '. Предупреждение Windows осталось открытым, выбери в нем «Не выполнять»' }
        } catch { }
    }
    if ($build) { Remove-Build }
    try {
        New-Report
        $sum = Get-Summary
        $exitCode = if ($run.stop) { 2 } elseif ($sum.fail) { 1 } elseif ($sum.none) { 4 } else { 0 }
        Write-Host ''
        Write-Host $sum.line
        if ($run.stop) { Write-Host ('Тест закончился раньше. ' + (Protect-Text $run.stop)) }
        foreach ($c in $checks) { Write-Host ("[{0}] {1}. {2}" -f $c.status, $c.title, (Protect-Text $c.detail)) }
        Write-Host "Отчет: Result\$reportName"
        Write-Progress2 "Готово. Отчет: Result\$reportName"
    } catch {
        Write-Host ('Отчет не записан. ' + (Get-Failure $_).text)
    }
    if ($opened) {
        $answer = ''
        try {
            [GlowrimTest.Harness]::Finish('Тест закончен', "Отчет $reportName лежит в папке Result и никуда не отправлен. Если хочешь помочь, прикрепи его к issue на GitHub. Внутри сведения о компьютере и снимки окна теста, issue видят все.", [string[]]@('Показать файл', 'Закрыть'), $(if ($Agent) { 60 } else { 600 }), [ref]$answer)
            if ($answer -eq 'Показать файл') { Start-Process explorer.exe -ArgumentList ('/select,"' + (Join-Path $result $reportName) + '"') }
        } catch { }
        [GlowrimTest.Harness]::Close()
    }
}
exit $exitCode
