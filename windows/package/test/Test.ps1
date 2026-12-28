# Автотест Glowrim для Windows 11. Запуск: Start-Test.cmd в корне папки, вопросов не задает.
# Работает во встроенном Windows PowerShell 5.1, без установки программ и прав администратора.
# Ничего не отправляет в сеть. Пишет в папку Result рядом с Start-Test.cmd, итог это один ZIP.
# Если путь к ней не подходит компилятору Windows, на время сборки создает папку GlowrimTest-… во временной и удаляет ее.
# Настройки Windows не меняет. Настройки Glowrim, который уже стоит на компьютере, не читает и не меняет.
param([switch]$Agent, [switch]$CheckFiles, [switch]$Video, [ValidateSet('all','finish','load','video')][string]$Selection = 'all')

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false } catch { }

$root = Split-Path -Parent $PSScriptRoot
$exe = Join-Path $root 'Glowrim.exe'
$setup = Join-Path $root 'Glowrim-Setup.exe'
$result = Join-Path $root 'Result'
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$zipName = "Glowrim-result-$stamp.zip"
$progress = Join-Path $result 'progress.txt'
$tmp = Join-Path $result 'tmp'       # сборка и тестовый профиль, удаляется
$Out = Join-Path $result ('files-' + [Guid]::NewGuid().ToString('N'))     # то, что войдет в ZIP, потом удаляется
$Strict = $false
$started = Get-Date
$minutes = 13                        # после этого оставшиеся проверки помечаются «не проверено»
$system = @(); $sys = 'не проверено', 'Версию Windows не удалось прочитать'; $mark = 0; $stop = ''; $previous = $null; $warned = $false

function Write-Progress2([string]$text) {
    try { Add-Content -LiteralPath $progress -Encoding UTF8 -Value ((Get-Date -Format 'HH:mm:ss') + ' ' + (Protect-Text $text)) } catch { }
    if (-not $Agent) { Write-Host $text }
}

# Имя пользователя, имя компьютера и пути в отчет не попадают.
# Регистр не важен. Имя до трех букв ищем только целым словом, иначе Li испортит каждое Limit.
function Protect-Text([string]$text) {
    if (-not $text) { return '' }
    foreach ($p in @($root, $env:USERPROFILE)) { if ($p) { $text = $text -replace [regex]::Escape($p), '<папка>' } }
    $text = $text -replace '(file:/+)?(?<![\p{L}\p{N}])[A-Za-z]:[\\/][^"''<>|\r\n]*', '<путь>'
    $text = $text -replace '\\\\[^\s"''<>|]+', '<путь>'
    $names = @($env:USERNAME, $env:COMPUTERNAME, $env:USERDOMAIN)
    if ($env:USERPROFILE) { $names += ($env:USERPROFILE -split '[\\/]')[-1] }
    foreach ($n in @($names | Where-Object { $_ } | Sort-Object Length -Descending)) {
        $find = [regex]::Escape($n)
        if ($n.Length -le 3) { $find = "(?<![\p{L}\p{N}])$find(?![\p{L}\p{N}])" }
        $text = $text -replace $find, '<имя>'
    }
    return $text
}
function Esc([string]$text) {
    return (Protect-Text $text).Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;').Replace('"', '&quot;')
}

function Get-Reason($record) {
    $e = $record.Exception; while ($e.InnerException) { $e = $e.InnerException }
    return Protect-Text $e.Message
}
function Stop-Test([string]$why) { $script:stop = $why; throw 'STOP' }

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

function Add-System([string]$name, [string]$value) { $script:system += , @($name, (Protect-Text $value)) }

function Read-System {
    $arch = -1; $build = 0; $server = $false
    try {
        $os = Get-CimInstance Win32_OperatingSystem
        $build = [int]$os.BuildNumber
        $server = $os.ProductType -ne 1 # у Windows Server 2025 тот же номер сборки, что у Windows 11
        $ubr = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').UBR
        $display = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').DisplayVersion
        Add-System 'Windows' "$($os.Caption) $display, сборка $build.$ubr"
        Add-System 'Память' ('{0:N0} ГБ' -f ($os.TotalVisibleMemorySize / 1MB))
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
        $mark = [int][bool](Get-Content -LiteralPath $exe -Stream Zone.Identifier -ErrorAction SilentlyContinue | Where-Object { $_ -match '^ZoneId=[34]$' })
        $script:mark = $mark
        Add-System 'Пометка «файл из интернета»' $(if ($mark) { 'есть' } else { 'нет, SmartScreen мог не проверять файл' })
    } catch { }
    try {
        $id = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
        Add-System 'Права администратора' $(if ($id.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { 'да, для теста они не нужны' } else { 'нет' })
    } catch { }
    Add-System 'PowerShell' "$($PSVersionTable.PSVersion)"

    if ($server) { $script:sys = $NONE, "Сборка $build, Windows Server. Это не Windows 11, результат справочный" }
    elseif ($build -ge 22000 -and $arch -eq 9) { $script:sys = $PASS, "Сборка $build, x64" }
    elseif ($build -ge 22000 -and $arch -eq 12) { $script:sys = $NONE, 'Windows 11 на Arm. Glowrim работает через эмуляцию x64, на обычном ПК нужен отдельный прогон' }
    elseif ($build -gt 0 -and $build -lt 22000) { $script:sys = $NONE, "Сборка $build. Это не Windows 11, результат справочный" }
    else { $script:sys = $NONE, 'Версию Windows не удалось прочитать' }
}

function Get-LaunchProblem($r) {
    if ($r.TimedOut -and -not $r.Started) { return 'Windows показала предупреждение или долго проверяла файл. Запуск не состоялся' }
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

# ---------- запуск программы ----------

function Test-Start {
    $r = $H::Launch($exe, '--self-test', 60000, 30000, $false)
    $script:warned = $r.WarningSeen
    $problem = Get-LaunchProblem $r
    if ($problem) { Add-Row 'Запуск' $FAIL $problem; Stop-Test $problem }
    Step 'Самопроверка рисования без окна' { Need ($r.Exited -and $r.ExitCode -eq 0) "код $($r.ExitCode)"; 'код 0' }
    $H::WatchFocus($true)
    Step 'Запуск' { [void](Start-Glowrim 'model=2;mode=3'); $g = $H::Geometry(0); if ($g) { throw $g }; "полос $($H::Find().Shown), ламп $($H::Status(4)), экранов $($H::Status(8))" }
    $H::WatchFocus($false)
    if (-not $H::Find()) { Stop-Test 'Glowrim не показал гирлянду' }
    Step 'Запуск не забирает фокус' {
        Need ($H::FocusToGlowrim -eq 0) 'после запуска активным стало окно Glowrim'
        if ($H::FocusToOther) { return '- во время запуска вперед вышла другая программа' }
        'активным осталось окно теста'
    }
    Step 'Предупреждения Windows' {
        Need (-not $script:warned) 'при запуске вперед вышло другое окно, похоже на предупреждение Windows'
        if (-not $script:mark) { return '- предупреждений не было, но у файла нет пометки «из интернета», SmartScreen мог его не проверять' }
        'файл с пометкой «из интернета» запустился без предупреждений'
    }
}

# ---------- отчет ----------

function Get-Summary {
    $p = @($rows | Where-Object { $_.status -eq $PASS }).Count; $f = @($rows | Where-Object { $_.status -eq $FAIL }).Count; $n = @($rows | Where-Object { $_.status -eq $NONE }).Count
    $all = $rows.Count
    $line = if ($stop) { "Тест не закончен. Прошло $p из $all" } elseif ($f) { "Есть ошибки. Не прошло $f из $all" } elseif ($n) { "Ошибок нет, но проверено не все. Осталось $n из $all" } else { "Прошли все проверки, $all" }
    return @{ pass = $p; fail = $f; none = $n; line = $line }
}
function New-Report([string]$video, [string]$stop = $script:stop) {
    $sum = Get-Summary; $took = [int][Math]::Ceiling(((Get-Date) - $started).TotalMinutes)
    $h = @('<!doctype html><html lang="ru"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">')
    $h += '<title>Отчет о тесте Glowrim</title><style>'
    $h += 'body{margin:0;background:#f7f6f2;color:#262624;font:16px/1.5 Inter,"Segoe UI",system-ui,sans-serif}main{max-width:920px;margin:auto;padding:40px 24px 64px}'
    $h += 'h1{font-size:30px;line-height:1.2;margin:0 0 8px}h2{font-size:20px;margin:36px 0 10px}p{margin:0 0 10px;max-width:68ch}.quiet{color:#66645d}video{width:100%;height:auto;display:block}'
    $h += 'table{border-collapse:collapse;width:100%}td,th{text-align:left;vertical-align:top;padding:9px 12px 9px 0;border-top:1px solid #d9d6cc}th{font-weight:600}td{overflow-wrap:anywhere}'
    $h += 'td.s{white-space:nowrap;font-weight:600}.ok{color:#2c6a3f}.bad{color:#a32d1c}.no{color:#7a5a00}figure{margin:0}figcaption{font-size:14px;color:#66645d;margin-top:4px}'
    $h += '.shots{display:grid;grid-template-columns:repeat(auto-fit,minmax(280px,1fr));gap:18px}.shots img{width:100%;height:auto;display:block;border:1px solid #d9d6cc}</style></head><body><main>'
    $h += "<h1>$(Esc $sum.line)</h1><p>Glowrim $(Esc $version). Прошло $($sum.pass), не прошло $($sum.fail), не проверено $($sum.none). $(Get-Date -Format 'dd.MM.yyyy HH:mm'), тест шел $took мин.</p>"
    if ($stop) { $h += "<p><b>Тест закончился раньше.</b> $(Esc $stop)</p>" }
    $open = @($rows | Where-Object { $_.status -eq $FAIL }) + @($rows | Where-Object { $_.status -eq $NONE })
    if ($open.Count) { $h += '<ul>' + (@($open | ForEach-Object { "<li>$(Esc $_.name): $($_.status). $(Esc $_.detail)</li>" }) -join '') + '</ul>' }
    if ($video) { $h += "<h2>Видео</h2><video controls src=`"$video`"></video>" }
    $last = ''
    foreach ($r in $rows) {
        if ($r.group -ne $last) { if ($last) { $h += '</table>' }; $last = $r.group; $h += "<h2>$(Esc $last)</h2><table>" }
        $css = if ($r.status -eq $PASS) { 'ok' } elseif ($r.status -eq $FAIL) { 'bad' } else { 'no' }
        $h += "<tr><td style=`"width:30%`">$(Esc $r.name)</td><td class=`"s $css`" style=`"width:15%`">$($r.status)</td><td>$(Esc $r.detail)</td></tr>"
    }
    if ($last) { $h += '</table>' }
    if ($shots.Count) {
        $h += '<h2>Снимки окна теста</h2><div class="shots">'
        foreach ($s in $shots) { $h += "<figure><a href=`"$($s.file)`"><img loading=`"lazy`" alt=`"$(Esc $s.title)`" src=`"$($s.file)`"></a><figcaption>$(Esc $s.title)</figcaption></figure>" }
        $h += '</div>'
    }
    $h += '<h2>Компьютер</h2><table>'
    foreach ($s in $system) { $h += "<tr><td style=`"width:30%`">$(Esc $s[0])</td><td>$(Esc $s[1])</td></tr>" }
    $h += '</table><h2>Чего этот тест не проверяет</h2><p>Установку, обновление и удаление: их запускают отдельной командой finish. Zoom и Teams, смену масштаба и разрешения, сон, перезапуск Проводника и запрос обновлений: для этого пришлось бы менять систему или выходить в сеть. Заряд батареи подставной, само питание тест не трогает. Имени пользователя, имени компьютера, путей и серийных номеров в отчете нет.</p></main></body></html>'
    [IO.File]::WriteAllText((Join-Path $Out 'report.html'), ($h -join "`r`n"), (New-Object Text.UTF8Encoding $true))
    $data = @{ version = 2; app = $version; summary = $sum; stop = (Protect-Text $stop); minutes = $took; system = @($system | ForEach-Object { @{ name = $_[0]; value = $_[1] } }); checks = @($rows | ForEach-Object { @{ group = $_.group; name = $_.name; status = $_.status; detail = (Protect-Text $_.detail) } }) }
    [IO.File]::WriteAllText((Join-Path $Out 'report.json'), (ConvertTo-Json $data -Depth 5), (New-Object Text.UTF8Encoding $false))
}
# 45 МБ: предел, с которым файл проходит в обычные мессенджеры. Лишние снимки уходят первыми.
function New-Zip {
    $limit = 45MB
    $files = @(Get-ChildItem -LiteralPath $Out -File | Where-Object { $_.Name -notmatch '^Glowrim-video\.mp4\.[a-f0-9]{32}\.mp4$' } | Sort-Object { switch -Regex ($_.Name) { '^report' { 0 } 'txt$' { 1 } 'mp4$' { 2 } default { 3 } } }, Length)
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    $final = Join-Path $result $zipName
    $path = Join-Path $tmp 'result.part' # целый прежний архив меняем только на целый новый
    [void][IO.Directory]::CreateDirectory($tmp)
    if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
    $size = 0; $lost = 0
    $zip = [IO.Compression.ZipFile]::Open($path, 'Create')
    try {
        foreach ($f in $files) {
            if ($size + $f.Length -gt $limit) { $lost++; continue }
            $size += $f.Length
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $f.FullName, $f.Name, 'Optimal')
        }
    } finally { $zip.Dispose() }
    if ($lost) { Write-Progress2 "В архив не поместилось файлов: $lost" }
    Move-Item -LiteralPath $path -Destination $final -Force
    return $final
}
function Write-Journal {
    $log = @($rows | ForEach-Object { "[$($_.status)] $($_.group) / $($_.name). $($_.detail)" })
    $text = @(Get-Content -LiteralPath $progress -Encoding UTF8) + '' + $log | ForEach-Object { Protect-Text $_ }
    [IO.File]::WriteAllLines((Join-Path $Out 'journal.txt'), [string[]]$text, (New-Object Text.UTF8Encoding $true))
    return $log
}
# После каждой части. Если тест закроют снаружи или он зависнет, архив с пройденным уже лежит в Result.
function Save-Partial([string]$after) {
    try {
        New-Report '' "Тест оборвался после части «$after»"
        [void](Write-Journal)
        [void](New-Zip)
    } catch { Write-Progress2 ('Промежуточный отчет не записан. ' + (Get-Reason $_)) }
}
# Сторож в отдельном потоке: основной может застрять внутри вызова Windows, где срок между шагами не проверяется.
# Закрывает весь процесс, вместе с ним Windows закрывает запущенные тестом программы. Архив последней части остается.
function Start-Guard([double]$seconds) {
    $shell = [PowerShell]::Create()
    [void]$shell.AddScript({
        param($seconds, $progress, $id)
        Start-Sleep -Milliseconds ([int]($seconds * 1000))
        try { [IO.File]::AppendAllText($progress, "Время вышло, тест завис и закрыт сторожем. Архив с пройденными частями в папке Result`r`n", (New-Object Text.UTF8Encoding $false)) } catch { }
        [Diagnostics.Process]::GetProcessById($id).Kill()
    }).AddArgument($seconds).AddArgument($progress).AddArgument($PID)
    [void]$shell.BeginInvoke()
    return $shell
}

# ---------- порядок ----------

if ($CheckFiles) {
    $files = Get-Files
    foreach ($f in $files.bad) { Write-Host "Не совпал: $f" }
    if ($files.bad.Count -or $files.count -le 5) { Write-Host 'Glowrim не запускай'; exit 1 }
    Write-Host "OK, SHA-256 совпал у $($files.count) файлов"
    exit 0
}

$guardSeconds = ($minutes + 5) * 60
if ($env:GLOWRIM_TEST_GUARD) { $guardSeconds = [double]$env:GLOWRIM_TEST_GUARD } # для проверки самого сторожа
$exitCode = 3; $opened = $false; $guard = $null; $build = ''; $rows = @(); $shots = @()
$PASS = 'прошло'; $FAIL = 'не прошло'; $NONE = 'не проверено'
try {
    foreach ($d in $result, $Out, $tmp) { [void][IO.Directory]::CreateDirectory($d) }
    Set-Content -LiteralPath $progress -Encoding UTF8 -Value 'Тест начат'
} catch {
    Write-Host 'Не могу записать в папку теста. Распакуй архив в обычную папку на этом компьютере и запусти еще раз.'
    exit 3
}
try {
    # Первым: в таком режиме не работает и подсчет SHA-256.
    if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') { Stop-Test 'Политика компьютера ограничивает PowerShell. Glowrim не запускался' }
    $guard = Start-Guard $guardSeconds
    Write-Progress2 'Проверяю файлы и читаю сведения о системе'
    $files = Get-Files
    $version = [string](Get-Item -LiteralPath $exe -ErrorAction SilentlyContinue).VersionInfo.FileVersion
    Read-System
    $oldTemp = $env:TEMP, $env:TMP
    $build = Get-BuildFolder
    [void](New-Item -ItemType Directory -Path $build -Force)
    if ($files.bad.Count -or $files.count -le 5) { Stop-Test "Файлы архива не совпали с контрольными суммами: $($files.bad -join '; '). Glowrim не запускался" }
    Write-Progress2 'Собираю тестовое окно'
    $code = @('Pixels', 'Harness', 'Window', 'Video' | ForEach-Object { Join-Path $PSScriptRoot "$_.cs" })
    try {
        try { $env:TEMP = $build; $env:TMP = $build; Add-Type -LiteralPath $code -ReferencedAssemblies 'System', 'System.Drawing', 'System.Windows.Forms' -IgnoreWarnings }
        finally { $env:TEMP, $env:TMP = $oldTemp }
    } catch { Stop-Test ('Windows не дала собрать тестовое окно. ' + (Get-Reason $_)) }
    . (Join-Path $PSScriptRoot 'Checks.ps1')
    $group = 'Подготовка'
    Add-Row 'Файлы архива целы' $PASS "SHA-256 совпал у $($files.count) файлов"
    Add-Row 'Windows 11 на процессоре x64' $sys[0] $sys[1]
    $H::ProgressFile = $progress
    $H::Profile = Join-Path $tmp 'profile'
    $H::Dpi()
    Add-System 'Экономия энергии до теста' ($H::PowerSaver())
    $n = 0; foreach ($m in $H::Monitors()) { $n++; Add-System "Экран $n" $m }
    if ($H::RemoteSession()) { Add-System 'Удаленный рабочий стол' 'да, цвет и частота кадров могут отличаться' }
    if (-not [Environment]::UserInteractive -or $n -eq 0) { Stop-Test 'Нет рабочего стола. Тест запускают из обычного сеанса Windows, не через SSH и не из службы' }

    $H::Open(); $opened = $true
    Add-System 'Часть теста' $Selection
    Add-System 'Питание при запуске' ([System.Windows.Forms.SystemInformation]::PowerStatus.PowerLineStatus.ToString())
    $label = @{ all = 'Все проверки'; finish = 'Новогодний свет, выход и установка'; video = 'Запись видео'; load = 'Нагрузка' }[$Selection]
    $H::Wait(5, 'Начинаю тест Glowrim', "$label. Не трогай мышь и клавиатуру: курсор двигается сам и нажимает только в этом окне. Если включено видео, записывается только это окно, без звука.")
    $previous = $H::CloseRunning()
    if ($previous) { Write-Progress2 'Закрыл работавший Glowrim, после теста запущу его снова' }
    $deadline = $started.AddMinutes($minutes)
    $H::Begin()
    $H::Say('Запускаю Glowrim', 'Esc останавливает тест.')

    $group = 'Подготовка'; Test-Layers
    $group = 'Запуск'; Test-Start
    Save-Partial 'Запуск'
    foreach ($part in @(
        @('Шесть моделей', 'Проверяю шесть моделей', { Test-Look }),
        @('Экран, надпись, клавиши и батарея', 'Проверяю надпись, края и клавиши', { Test-Parity }),
        @('Окно настроек', 'Проверяю настройки', { Test-Settings }),
        @('Меню у часов', 'Проверяю меню', { Test-Menu }),
        @('Полный экран и скрытие', 'Проверяю полный экран', { Test-Hide }),
        @('Клики сквозь гирлянду', 'Проверяю клики', { [void]$H::Configure('model=2;mode=3;sign=0;edges=15;enabled=true'); Test-Input }),
        @('Модели, свет и память', 'Проверяю смену моделей', { Test-Models -FestiveOnly:($Selection -eq "finish") }),
        @('Нагрузка', 'Измеряю нагрузку', { Test-Load 12 1 }))) {
        if ($Selection -eq 'finish' -and $part[0] -ne 'Модели, свет и память') { continue }
        if ($Selection -eq 'load' -and $part[0] -ne 'Нагрузка') { continue }
        if ($Selection -eq 'video') { continue }
        if ($H::Stopped -or $halt) { if ($H::Stopped) { Add-Row $part[0] $NONE $H::StopReason }; continue }
        $group = $part[0]
        if (-not $halt) { $H::Say($part[1], 'Не трогай мышь и клавиатуру. Esc останавливает тест.') }
        # Сбой одной части не мешает остальным.
        try { & $part[2] } catch { if ($H::Stopped) { $halt = $H::StopReason; Add-Row $part[0] $NONE $halt } else { Add-Row $part[0] $NONE ('сбой самого теста: ' + (Get-Reason $_)) } }
        if (-not $H::Stopped) { Save-Partial $part[0] }
    }
    if (($Video -or $Selection -eq "video") -and -not $H::Stopped -and -not $halt) {
        $group = 'Видео'
        try { Save-Video (Join-Path $Out 'Glowrim-video.mp4') 28 }
        catch { if ($H::Stopped) { $halt = $H::StopReason } else { Add-Row 'Видео' $NONE ('сбой записи: ' + (Get-Reason $_)) } }
    }
    $deadline = $started.AddMinutes($minutes + 2)
    if ($H::Stopped) { $halt = $H::StopReason }
    $group = 'Запуск'
    Step 'Выход' {
        $code = Invoke-Glowrim '--exit'; $gone = $H::EnsureGone(5000)
        Need ($code -eq 0 -and $gone) "код $code, закрылся сам: $gone"
        'процесс закрылся'
    }
    $group = 'Установка'
    if ($H::ProcessAlive()) { [void]$H::Command(4); [void]$H::EnsureGone(5000) }
    # Установка и удаление меняют компьютер, поэтому только отдельной командой finish.
    if ($Selection -eq 'finish') {
    if (-not $halt -and -not $H::Stopped) { $H::Say('Проверяю установку и удаление', 'Esc останавливает тест.') }
    if ($previous) { Add-Row 'Установка' $NONE 'На компьютере уже работал Glowrim, его не трогаем' }
    elseif (-not (Test-Path -LiteralPath $setup)) { Add-Row 'Установка' $NONE 'в этом архиве нет установщика' }
    else { Test-Setup $setup }
    }
    if ($H::Stopped) { $stop = $H::StopReason }
} catch {
    if (-not $stop) { $stop = Get-Reason $_ }
} finally {
    if ($opened) {
        try { if ($H::ProcessAlive()) { [void]$H::Command(4) } } catch { }
        try { [void]$H::EnsureGone(5000) } catch { }
        try { [void]$H::Cleanup(20) } catch { }
    }
    if ($build) { Remove-Build }
    # Прежний Glowrim возвращаем так, как он работал. До 0.2 ключа для запуска в фоне не было.
    if ($previous -and (Test-Path -LiteralPath $previous)) {
        try {
            $new = [version](Get-Item -LiteralPath $previous).VersionInfo.FileVersion -ge [version]'0.2.0'
            if ($new) { Start-Process -FilePath $previous -ArgumentList '--background' } else { Start-Process -FilePath $previous }
        } catch { Write-Progress2 'Прежний Glowrim не запустился, запусти его сам' }
    }
    $path = ''
    try {
        $sum = Get-Summary
        $exitCode = if ($stop) { 2 } elseif ($sum.fail) { 1 } elseif ($sum.none) { 4 } else { 0 }
        New-Report $(if (Test-Path -LiteralPath (Join-Path $Out 'Glowrim-video.mp4')) { 'Glowrim-video.mp4' } else { '' })
        $log = Write-Journal
        $path = New-Zip
        if ($guard) { $guard.Stop(); $guard = $null }
        foreach ($d in $Out, $tmp) { Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue }
        Write-Host ''
        Write-Host $sum.line
        if ($stop) { Write-Host ('Тест закончился раньше. ' + (Protect-Text $stop)) }
        foreach ($l in $log) { Write-Host (Protect-Text $l) }
        Write-Host ('Итог: Result\{0}, {1:N1} МБ' -f $zipName, ((Get-Item -LiteralPath $path).Length / 1MB))
        Write-Progress2 "Готово. Итог: Result\$zipName"
    } catch {
        $exitCode = 3
        Write-Host ('Итоговый файл не записан. ' + (Get-Reason $_))
        if (Test-Path -LiteralPath (Join-Path $result $zipName)) { Write-Host "Есть промежуточный: Result\$zipName" }
    }
    if ($opened) {
        $answer = ''
        try {
            $last = if ($path) { "Итог: файл $zipName в папке Result. Сам он никуда не отправляется, перешли его тому, кто прислал тест." } else { 'Итоговый файл не записался. Причина в окне с командой.' }
            $H::Finish('Тест закончен', $last, [string[]]@('Показать файл', 'Закрыть'), $(if ($Agent) { 8 } else { 300 }), [ref]$answer)
            if ($answer -eq 'Показать файл') { Start-Process explorer.exe -ArgumentList ('/select,"' + $path + '"') }
        } catch { }
        $H::Close()
    }
}
exit $exitCode
