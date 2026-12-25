# Настоящая программа на рабочем столе раннера, без человека. Проверки общие с архивом для людей: package/test/Checks.ps1.
# powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File windows/tests/desktop.ps1 -Exe <Glowrim.exe> -Out <папка> -Scenario look
# Сценарии: look (шесть моделей на разных фонах), input (1000 действий мышью по четырем краям), screens (разрешение и масштаб),
# hide (полный экран, развернутое окно, скрытие), load (CPU, память, кадры), models (30 смен модели, все режимы),
# load4k (шесть моделей на 3840x2160, две скорости),
# parity (окно настроек, меню, надпись, клавиши и остальное из версии для Mac), video (запись, как в архиве).
# layer (чужое прозрачное окно поверх: его не должно быть ни в снимках, ни в записи).
# Раннер это Windows Server без видеокарты: обычный ПК он не заменяет. -CompileOnly собирает стенд и выходит.
param([string]$Exe, [string]$Out, [ValidateSet('look', 'input', 'screens', 'hide', 'load', 'models', 'parity', 'video', 'load4k', 'layer')][string]$Scenario = 'look', [switch]$CompileOnly, [int]$Seconds = 30)
$ErrorActionPreference = 'Stop'
$Strict = $true
# В репозитории файлы без BOM, а Windows PowerShell и компилятор .NET Framework без него портят кириллицу. В архив BOM добавляет build.py.
function Copy-WithBom([string]$from) {
    $to = Join-Path ([IO.Path]::GetTempPath()) ('glowrim-' + $Scenario + '-' + [IO.Path]::GetFileName($from))
    [IO.File]::WriteAllText($to, [IO.File]::ReadAllText((Join-Path $PSScriptRoot $from)), (New-Object Text.UTF8Encoding $true)); return $to
}
$code = foreach ($f in 'Pixels', 'Harness', 'Window', 'Video') { Copy-WithBom "../package/test/$f.cs" }
$code += Copy-WithBom 'Desk.cs'
Add-Type -LiteralPath $code -ReferencedAssemblies 'System', 'System.Drawing', 'System.Windows.Forms' -IgnoreWarnings
. (Copy-WithBom '../package/test/Checks.ps1')
Write-Host "Стенд собран, PowerShell $($PSVersionTable.PSVersion)"
if ($CompileOnly) { exit 0 }
[void](New-Item -ItemType Directory -Force -Path $Out)
$Out = (Resolve-Path -LiteralPath $Out).ProviderPath
$Exe = (Resolve-Path -LiteralPath $Exe).ProviderPath
$H::Profile = Join-Path $Out "профиль $Scenario"

# ---------- экраны, только на раннере ----------

function Test-Place([string]$what) {
    # Окно теста прежнего размера на меньшем экране закрыло бы его целиком, и Glowrim верно спрятался бы.
    Start-Sleep -Milliseconds 800; $H::MoveTo(0)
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

# ---------- нагрузка шести моделей на 4K ----------

function Test-Load4k {
    $cores = [Environment]::ProcessorCount; $code = [Desk]::SetMode(3840, 2160); Start-Sleep -Seconds 3
    try {
        $m = $H::Screens()[0]
        Step 'Экран 4K' {
            if (-not $code) { Need ($m.Width -eq 3840) "$($m.Width)x$($m.Height)"; return "$($m.Width)x$($m.Height)" }
            # Окна гирлянды полного размера уходят за край экрана: программа считает весь кадр, диспетчер окон показывает часть.
            if (-not $H::Displays(4)) { return "- у сервера нет режима 3840x2160, замеры ниже сделаны на $($m.Width)x$($m.Height)" }
            Start-Sleep -Seconds 4
            $wide = ($H::Find().Strips | ForEach-Object { $_.Width } | Measure-Object -Maximum).Maximum
            Need ($wide -gt 3400) "самая длинная полоса $wide"
            "подставной экран 3840x2160, масштаб 200%, самая длинная полоса $wide. Настоящего 4K у сервера нет, доля DWM занижена"
        }
        $H::MoveTo(0); $H::Say('Измеряю нагрузку', '4K')
        for ($n = 0; $n -lt 6; $n++) {
            foreach ($speed in @(1, 'Мерцание'), @(2, 'Мерцание, быстро')) {
                Step "$($models[$n]), $($speed[1])" {
                    [void]$H::Configure("model=$n;mode=3;speed=$($speed[0]);dimAtCursor=false"); Start-Sleep -Seconds 5
                    $r = Measure-Mode 'x' 20
                    $text = '{0:N1}% одного ядра, {1:N2}% машины, DWM {2:N2}% машины, кадров {3:N1} в секунду, собственная память {4:N1} МБ, рабочий набор {5:N1} МБ' -f ($r.cpu * $cores), $r.cpu, $r.dwm, $r.fps, $r.mb, $r.ws
                    Need ($r.cpu * $cores -le 10 -and $r.fps -ge 13.5) $text
                    $text
                }
            }
        }
        # Без порога: в этом режиме меняются сразу все лампы, работы больше всего.
        Step 'fir, Новогодняя, для сведения' {
            [void]$H::Configure('model=0;mode=8;speed=1;dimAtCursor=false'); Start-Sleep -Seconds 5; $r = Measure-Mode 'x' 40
            '{0:N1}% одного ядра, {1:N2}% машины, кадров {2:N1} в секунду, собственная память {3:N1} МБ' -f ($r.cpu * $cores), $r.cpu, $r.fps, $r.mb
        }
    } finally { [void]$H::Displays(0); [void][Desk]::SetMode(1920, 1080); Start-Sleep -Seconds 1 }
}

# ---------- чужое прозрачное окно ----------

# Окно другого процесса поверх всех, мышь проходит насквозь, как панель видеокарты.
# Пустое, пока нет файла-команды; с файлом показывает строку текста.
function Start-Layer([string]$flag) {
    $code = @'
param($flag, $w, $h)
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -ReferencedAssemblies System.Windows.Forms -TypeDefinition 'public class Veil : System.Windows.Forms.Form { protected override bool ShowWithoutActivation { get { return true; } } protected override System.Windows.Forms.CreateParams CreateParams { get { var p = base.CreateParams; p.ExStyle |= 0x080800A8; return p; } } }'
$f = New-Object Veil; $f.FormBorderStyle = 'None'; $f.StartPosition = 'Manual'; $f.TopMost = $true; $f.ShowInTaskbar = $false
$f.BackColor = 'Magenta'; $f.TransparencyKey = 'Magenta'; $f.SetBounds(0, 0, $w, $h)
$l = New-Object System.Windows.Forms.Label; $l.AutoSize = $true; $l.Font = New-Object System.Drawing.Font 'Segoe UI', 40; $l.ForeColor = 'Lime'; $l.BackColor = 'Black'; $l.Text = 'PRIVATE'; $l.Visible = $false; $f.Controls.Add($l)
$t = New-Object System.Windows.Forms.Timer; $t.Interval = 100
$t.Add_Tick({ $on = Test-Path -LiteralPath $flag; if ($on) { $l.Left = 300; $l.Top = 250 }; $l.Visible = $on; $f.TopMost = $true })
$f.Add_Shown({ [IO.File]::WriteAllText("$flag.up", '1') })
$t.Start(); [System.Windows.Forms.Application]::Run($f)
'@
    $file = Join-Path ([IO.Path]::GetTempPath()) 'glowrim-veil.ps1'; [IO.File]::WriteAllText($file, $code)
    Remove-Item -LiteralPath "$flag.up" -ErrorAction SilentlyContinue
    $p = Start-Process powershell.exe -ArgumentList '-NoProfile', '-STA', '-WindowStyle', 'Hidden', '-ExecutionPolicy', 'Bypass', '-File', "`"$file`"", "`"$flag`"", $H::WorkWidth, $H::WorkHeight -PassThru
    # Окно само сообщает, что оно на экране. MainWindowHandle не годится: без кнопки на панели задач он всегда ноль.
    for ($i = 0; $i -lt 120 -and -not (Test-Path -LiteralPath "$flag.up") -and -not $p.HasExited; $i++) { Start-Sleep -Milliseconds 500 }
    Start-Sleep -Seconds 1; return $p
}
function Test-Shot([string]$name, [bool]$want) {
    Remove-Item -LiteralPath (Join-Path $Out $name) -ErrorAction SilentlyContinue
    $H::Clean($true); $H::Ground(-15189808, $false); Save-Shot ($H::Grab()) $name; $H::Clean($false)
    Need ((Test-Path -LiteralPath (Join-Path $Out $name)) -eq $want) "снимок $(if ($want) { 'не сохранен' } else { 'сохранен' })"
}
function Test-Scene([bool]$want) {
    [GlowrimTest.Video]::Begin(); Start-Sleep -Seconds 2; $why = [GlowrimTest.Video]::End()
    Need (($null -eq $why) -eq $want) "запись: $(if ($why) { $why } else { 'принята' })"
}
function Test-Layer {
    $flag = Join-Path ([IO.Path]::GetTempPath()) 'glowrim-veil.flag'; Remove-Item -LiteralPath $flag -ErrorAction SilentlyContinue
    $H::Ground(-15189808, $false)
    Step 'Без чужого окна' { Test-Shot 'layer-none.png' $true; Test-Scene $true; 'снимок и запись есть' }
    $veil = $null
    try {
        $veil = Start-Layer $flag
        Step 'Новое чужое окно посреди теста' { Need (Test-Path -LiteralPath "$flag.up") 'чужое окно так и не появилось, проверять нечего'; Test-Shot 'layer-new.png' $false; Test-Scene $false; 'не проверено на пустоту: снимка и записи нет' }
        [void]$H::Command(3); Start-Sleep -Seconds 1
        Step 'Пустое чужое окно, проверено заранее' {
            $n = $H::Layers(); Need ($n -eq 0) "рисует окон: $n"; [void]$H::Command(5); Start-Sleep -Seconds 3; $H::Ground(-15189808, $false)
            Test-Shot 'layer-empty.png' $true; Test-Scene $true; 'снимок и запись есть'
        }
        [IO.File]::WriteAllText($flag, '1'); Start-Sleep -Seconds 1
        Step 'Оно начало показывать текст' { Test-Shot 'layer-text.png' $false; Test-Scene $false; 'снимка и записи нет' }
        Step 'Текст был до начала теста' {
            [void]$H::Command(3); Start-Sleep -Seconds 1; $n = $H::Layers(); [void]$H::Command(5); Start-Sleep -Seconds 3
            Need ($n -gt 0) 'проверка перед тестом не заметила текст'; "рисует окон: $n"
        }
    } finally { if ($veil) { Stop-Process -Id $veil.Id -Force -ErrorAction SilentlyContinue }; Remove-Item -LiteralPath $flag, "$flag.up" -ErrorAction SilentlyContinue }
    Start-Sleep -Seconds 1; $H::Ground(-15189808, $false)
    Step 'Чужое окно закрыто' { Test-Shot 'layer-gone.png' $true; Test-Scene $true; 'снимок и запись снова есть' }
}

# ---------- порядок ----------

$opened = $false
try {
    $H::Dpi()
    Step 'Среда' {
        if ($Scenario -ne 'screens') { [void][Desk]::SetMode(1920, 1080); Start-Sleep -Seconds 1 }
        "$((Get-CimInstance Win32_OperatingSystem).Caption), экран $($H::Monitors() -join '; '), процессор $((Get-CimInstance Win32_Processor | Select-Object -First 1).Name.Trim()), потоков $([Environment]::ProcessorCount), Explorer запущен: $([bool](Get-Process explorer -ErrorAction SilentlyContinue))"
    }
    Step 'Окно теста' { $H::Open(); $script:opened = $true; $H::Begin(); "$($H::WorkWidth)x$($H::WorkHeight)" }
    if ($opened) {
        Test-Layers
        Step 'Запуск' { [void](Start-Glowrim 'model=2;mode=3'); $g = $H::Geometry(0); if ($g) { throw $g }; "полос $($H::Find().Shown), ламп $($H::Status(4)), экранов $($H::Status(8))" }
        if ($H::Find()) {
            switch ($Scenario) {
                'load' { Test-Load $Seconds 3 }
                'parity' { Test-Settings; Test-Menu; Test-Parity }
                'video' { Save-Video (Join-Path $Out 'Glowrim-video.mp4') 28 }
                default { & "Test-$Scenario" }
            }
            Step 'Выход' {
                $code = Invoke-Glowrim '--exit'; $gone = $H::EnsureGone(5000)
                Need ($code -eq 0 -and $gone) "код $code, закрылся сам: $gone"
                'код 0, процесс закрылся'
            }
        }
    }
} catch {
    Add-Row 'Сценарий' $FAIL "$($_.Exception.Message) (строка $($_.InvocationInfo.ScriptLineNumber))"
} finally {
    if ($opened) {
        try { [void]$H::EnsureGone(1000) } catch { Write-Host $_ }
        $H::Close()
    }
    $text = @("### $Scenario, рабочий стол раннера", '', '| Проверка | Итог | Подробности |', '|---|---|---|') + @($rows | ForEach-Object { "| $($_.name) | $($_.status) | $($_.detail -replace '\|', '/') |" })
    [IO.File]::WriteAllLines((Join-Path $Out "$Scenario.md"), [string[]]$text, (New-Object Text.UTF8Encoding $false))
}
if ($failed) { exit 1 }
exit 0
