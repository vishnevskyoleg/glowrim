# Логика Test.ps1 на подставном Harness, без окон. Сам этот файл запускает PowerShell 7.
# pwsh windows/tests/script.ps1 -Frames <файл кадров> -Work <папка сборки>
# На Windows с -Shell powershell.exe сценарии идут в настоящем Windows PowerShell 5.1.
param([string]$Frames, [string]$Work, [string]$Shell = (Get-Process -Id $PID).Path)
Set-StrictMode -Version 2
$package = Join-Path $PSScriptRoot '../package'
$Frames = (Resolve-Path -LiteralPath $Frames).Path
$Work = (Resolve-Path -LiteralPath $Work).Path
$cases = [ordered]@{
    ok = @{ code = 4; pass = 26; none = 'system smart' }
    cancel = @{ code = 2; pass = 1; stop = 'отменил' }
    noconsent = @{ code = 2; pass = 1; stop = '15 минут' }
    running = @{ code = 2; pass = 1; stop = 'уже запущен' }
    nodesktop = @{ code = 2; pass = 1; stop = 'Нет рабочего стола' }
    smartscreen = @{ code = 2; fail = 'start smart'; stop = 'предупреждения' }
    defender = @{ code = 2; fail = 'start smart'; stop = 'опасным' }
    waiting = @{ code = 2; fail = 'start smart'; stop = 'ждала' }
    dies = @{ code = 2; fail = 'start'; stop = 'сразу после запуска' }
    render = @{ code = 1; fail = 'render' }
    nopass = @{ code = 1; fail = 'styles' }
    covered = @{ code = 4; none = 'system smart alpha blend edge steady twinkle' }
    foreign = @{ code = 4; none = 'system smart alpha blend edge steady twinkle' }
    box = @{ code = 1; fail = 'edge' }
    frozen = @{ code = 1; fail = 'twinkle' }
    blink = @{ code = 1; fail = 'twinkle' }
    eats = @{ code = 1; fail = 'click1 click2' }
    focus = @{ code = 1; fail = 'focus' }
    alttab = @{ code = 4; none = 'system smart alttab' }
    hot = @{ code = 1; fail = 'cpu' }
    stuck = @{ code = 1; fail = 'exit' }
    crash = @{ code = 2; fail = 'click2'; stop = 'закрылся сам' }
    sinks = @{ code = 1; fail = 'click1 click2 cpu memory gdi eye1 eye2 eye3 eye4 eye5' }
    userexit = @{ code = 4; none = 'system smart exit eye4 eye5' }
    deaf = @{ code = 1; fail = 'alpha blend edge click1 cpu memory gdi' }
    esc = @{ code = 2; stop = 'Esc' }
    silent = @{ code = 4; none = 'system smart eye1 eye2 eye3 eye4 eye5' }
    tampered = @{ code = 2; fail = 'files'; stop = 'контрольными суммами' }
    limited = @{ code = 2; stop = 'ограничивает PowerShell' }
}
$jobs = foreach ($name in $cases.Keys) {
    Start-ThreadJob -ThrottleLimit 6 -ArgumentList $name, $package, $Shell, $Frames, $Work, $PSScriptRoot {
        param($name, $package, $shell, $frames, $work, $tests)
        $old = [IO.Path]::GetFileNameWithoutExtension($shell) -eq 'powershell'
        $bom = New-Object Text.UTF8Encoding $true # без BOM PowerShell 5.1 испортит кириллицу, архив тоже идет с BOM
        $dir = Join-Path $work "проверка пакета/$name [1]"
        if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force }
        [void][IO.Directory]::CreateDirectory("$dir/test")
        [IO.File]::WriteAllText("$dir/test/Pixels.cs", [IO.File]::ReadAllText("$package/test/Pixels.cs"), $bom)
        [IO.File]::WriteAllText("$dir/test/Harness.cs", [IO.File]::ReadAllText("$tests/FakeHarness.cs"), $bom)
        $t = [IO.File]::ReadAllText("$package/test/Test.ps1").Replace('-ReferencedAssemblies $refs ', '').Replace('Start-Sleep -Seconds 2', '').Replace("Get-Process -Name 'Glowrim' -ErrorAction SilentlyContinue", '[GlowrimTest.Harness]::Processes()').Replace("`r`n", "`n")
        if ($name -eq 'limited') { $t = $t.Replace('try { [Console]', '$ExecutionContext.SessionState.LanguageMode = "ConstrainedLanguage"; try { [Console]') }
        [IO.File]::WriteAllText("$dir/test/Test.ps1", $t, $bom)
        foreach ($f in 'Glowrim.exe', 'README.html', 'CLAUDE.md') { [IO.File]::WriteAllText("$dir/$f", $f) }
        $sums = foreach ($f in 'Glowrim.exe', 'README.html', 'CLAUDE.md', 'test/Test.ps1', 'test/Harness.cs', 'test/Pixels.cs') { (Get-FileHash -LiteralPath "$dir/$f").Hash.ToLower() + '  ' + $f }
        [IO.File]::WriteAllLines("$dir/SHA256SUMS.txt", [string[]]$sums)
        if ($name -eq 'tampered') { [IO.File]::WriteAllText("$dir/Glowrim.exe", 'x') }
        $quoted = "$dir/test/Test.ps1".Replace("'", "''")
        # В 5.1 строгий режим ругается на .Count у одиночных объектов, в самом Test.ps1 его нет.
        $strict = if ($old) { '' } else { 'Set-StrictMode -Version 2; ' }
        $i = New-Object Diagnostics.ProcessStartInfo $shell
        foreach ($a in '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', "$strict& '$quoted' -Agent; exit `$LASTEXITCODE") { $i.ArgumentList.Add($a) }
        $i.Environment['GLOWRIM_FAKE'] = $name; $i.Environment['GLOWRIM_FRAMES'] = $frames
        # Иначе 5.1 возьмет модули PowerShell 7 от родителя и не найдет Get-FileHash.
        if ($old) { [void]$i.Environment.Remove('PSModulePath') }
        $i.RedirectStandardOutput = $i.RedirectStandardError = $true; $i.UseShellExecute = $false
        $i.StandardOutputEncoding = $i.StandardErrorEncoding = [Text.Encoding]::UTF8
        $p = [Diagnostics.Process]::Start($i)
        $err = $p.StandardError.ReadToEndAsync(); $out = $p.StandardOutput.ReadToEnd(); $p.WaitForExit()
        @{ name = $name; code = $p.ExitCode; dir = $dir; out = $out + $err.Result }
    }
}
$bad = 0
foreach ($r in ($jobs | Receive-Job -Wait -AutoRemoveJob)) {
    $want = $cases[$r.name]; $errors = @()
    $report = @([IO.Directory]::GetFiles("$($r.dir)/Result", 'Glowrim-report-*.html'))
    if ($report.Count -ne 1) { $errors += 'отчета нет' } else {
        $html = [IO.File]::ReadAllText($report[0])
        $data = [regex]::Match($html, '(?s)id="data">(.*?)</script>').Groups[1].Value | ConvertFrom-Json
        $failed = @($data.checks | Where-Object status -eq 'не прошло' | ForEach-Object { $_.id }) -join ' '
        $none = @($data.checks | Where-Object status -eq 'не проверено' | ForEach-Object { $_.id }) -join ' '
        if ($r.code -ne $want.code) { $errors += "код $($r.code)" }
        if ($want.ContainsKey('pass') -and $data.summary.pass -ne $want.pass) { $errors += "прошло $($data.summary.pass)" }
        $wantFail = if ($want.ContainsKey('fail')) { $want.fail } else { '' }
        if ($failed -ne $wantFail) { $errors += "не прошло: $failed" }
        if ($want.ContainsKey('none') -and $none -ne $want.none) { $errors += "не проверено: $none" }
        if ($want.ContainsKey('stop') -and $data.stop -notmatch $want.stop) { $errors += "остановка: $($data.stop)" }
        if ($html -match 'Users|Ivan|[\\/]проверка пакета[\\/]|<b>\s*&') { $errors += 'в отчете путь или имя' }
        if ($html -match '[ёЁ]') { $errors += 'буква е с точками' }
        if ($r.name -in 'covered', 'foreign' -and $html -match '<img') { $errors += 'в отчете чужой снимок' }
        if ("$($r.out) $html" -match 'Сбой самого теста') { $errors += 'сбой: ' + [regex]::Match("$($r.out)", 'Сбой самого теста[^\n]*').Value }
        if (Test-Path -LiteralPath "$($r.dir)/Result/tmp") { $errors += 'осталась папка tmp' }
    }
    if ($errors.Count) { $bad++; "ОШИБКА $($r.name): $($errors -join '; ')"; if (-not $report.Count) { $r.out } } else { "OK $($r.name)" }
}
$left = @([IO.Path]::GetTempPath(), $env:ProgramData | Where-Object { $_ } | ForEach-Object { [IO.Directory]::GetDirectories($_, 'GlowrimTest-*') })
if ($left.Count) { $bad++; "ОШИБКА: осталось временных папок $($left.Count)" }
if ($bad) { "Сценариев с ошибками: $bad"; exit 1 }
"OK: $($cases.Count) сценариев, $([IO.Path]::GetFileName($Shell))"
