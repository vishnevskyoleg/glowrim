# Архив для людей проходит тем же путем, каким пойдет агент: распаковать, прочитать AGENT.md, выполнить его команды, забрать ZIP.
# Нужны Windows, рабочий стол и PowerShell 7. pwsh windows/tests/package.ps1 -Package <архив.zip> -Work <папка> -Out <папка>
param([Parameter(Mandatory)][string]$Package, [Parameter(Mandatory)][string]$Work, [Parameter(Mandatory)][string]$Out)
$ErrorActionPreference = 'Stop'
$Package = (Resolve-Path -LiteralPath $Package).ProviderPath
foreach ($d in $Work, $Out) { [void](New-Item -ItemType Directory -Force -Path $d) }
$Work = (Resolve-Path -LiteralPath $Work).ProviderPath; $Out = (Resolve-Path -LiteralPath $Out).ProviderPath
Add-Type -Path (Join-Path $PSScriptRoot 'Desk.cs')
[void][Desk]::SetMode(1920, 1080); Start-Sleep -Seconds 2
$shell = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$problems = @()

# Папка с кириллицей, пробелом и скобками: так ее называет браузер у человека.
$home2 = Join-Path $Work 'Мои загрузки (1)'
[void][IO.Directory]::CreateDirectory($home2)
Copy-Item -LiteralPath $Package -Destination $home2
$name = [IO.Path]::GetFileNameWithoutExtension($Package)

$zip = [IO.Compression.ZipFile]::OpenRead($Package)
try { $reader = [IO.StreamReader]::new($zip.GetEntry('AGENT.md').Open()); $guide = $reader.ReadToEnd().Replace("`r", ''); $reader.Dispose() } finally { $zip.Dispose() }
$commands = @([regex]::Matches($guide, '(?s)```(?:powershell)?\n(.*?)\n```') | ForEach-Object { $_.Groups[1].Value.Trim() })
if ($commands.Count -ne 3) { throw "в AGENT.md команд $($commands.Count) вместо 3" }

function Invoke-Guide([string]$command, [string]$folder, [int]$minutes) {
    $i = [Diagnostics.ProcessStartInfo]::new($shell)
    foreach ($a in '-NoProfile', '-Command', "$command; exit `$LASTEXITCODE") { $i.ArgumentList.Add($a) }
    $i.WorkingDirectory = $folder; $i.UseShellExecute = $false; $i.RedirectStandardOutput = $i.RedirectStandardError = $true
    $i.StandardOutputEncoding = $i.StandardErrorEncoding = [Text.Encoding]::UTF8
    [void]$i.Environment.Remove('PSModulePath') # иначе 5.1 возьмет модули PowerShell 7
    $p = [Diagnostics.Process]::Start($i)
    $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($minutes * 60000)) { $p.Kill($true); $script:problems += "команда не закончилась за $minutes мин: $command" }
    $p.WaitForExit()
    return @{ code = $p.ExitCode; text = $o.Result + $e.Result }
}
$r = Invoke-Guide $commands[0] $home2 2; $r.text
$folder = Join-Path $home2 $name
if (-not (Test-Path -LiteralPath $folder)) { throw 'команда из AGENT.md не распаковала архив' }
$r = Invoke-Guide $commands[1] $folder 2; $r.text
if ($r.code -or $r.text -notmatch 'OK') { throw 'проверка файлов не прошла' }
$clock = [Diagnostics.Stopwatch]::StartNew()
$r = Invoke-Guide $commands[2] $folder 25; $r.text
$took = $clock.Elapsed.TotalMinutes
$progress = Join-Path $folder 'Result/progress.txt'
if (Test-Path -LiteralPath $progress) { Copy-Item -LiteralPath $progress -Destination $Out }

if ($r.code -notin 0, 4) { $problems += "код выхода $($r.code)" }
if ($took -gt 15.5) { $problems += 'тест шел {0:N1} мин, обещано до 15' -f $took }
$left = @(Get-ChildItem -LiteralPath (Join-Path $folder 'Result') | ForEach-Object { $_.Name })
$done = @($left | Where-Object { $_ -like 'Glowrim-result-*.zip' })
if ($done.Count -ne 1) { $problems += "итоговых архивов $($done.Count)" }
$extra = @($left | Where-Object { $_ -notlike 'Glowrim-result-*.zip' -and $_ -ne 'progress.txt' }); if ($extra.Count) { $problems += "в Result лишнее: $($extra -join ', ')" }
$summary = "Весь прогон {0:N1} мин, код {1}" -f $took, $r.code
if ($done.Count) {
    $file = Join-Path $folder "Result/$($done[0])"
    Copy-Item -LiteralPath $file -Destination $Out
    $size = (Get-Item -LiteralPath $file).Length / 1MB
    if ($size -gt 45) { $problems += 'итоговый архив {0:N1} МБ' -f $size }
    $inside = Join-Path $Out 'inside'; Expand-Archive -LiteralPath $file -DestinationPath $inside -Force
    foreach ($need in 'report.html', 'report.json', 'journal.txt') { if (-not (Test-Path -LiteralPath "$inside/$need")) { $problems += "в архиве нет $need" } }
    foreach ($f in Get-ChildItem -LiteralPath $inside -Include '*.html', '*.json', '*.txt' -Recurse) {
        $t = [IO.File]::ReadAllText($f.FullName)
        foreach ($secret in $env:USERNAME, $env:COMPUTERNAME, 'Мои загрузки') { if ($secret -and $t.Contains($secret, [StringComparison]::OrdinalIgnoreCase)) { $problems += "$($f.Name): попало личное" } }
        if ($t -match '[A-Za-z]:\\+\w') { $problems += "$($f.Name): попал путь $($Matches[0])" }
    }
    # Окно настроек на снимках разное: три страницы, два языка. Одинаковые файлы значат, что снято не оно.
    $pages = @(Get-ChildItem -Path "$inside/settings-*.png" | Get-FileHash | ForEach-Object { $_.Hash } | Sort-Object -Unique)
    if ($pages.Count -ne 6) { $problems += "разных снимков настроек $($pages.Count) вместо 6" }
    $summary += ', архив {0:N1} МБ' -f $size
    $data = [IO.File]::ReadAllText("$inside/report.json") | ConvertFrom-Json
    if (Test-Path -LiteralPath "$inside/Glowrim-video.mp4") { $problems += 'Видео записалось без запроса' }
    # Установка идет только с -Selection finish, здесь ее нет. Установщик проверяет installer/test.ps1.
    foreach ($check in 'Режим festive','Питание от батареи','Выход') {
        if (@($data.checks | Where-Object { $_.name -eq $check -and $_.status -eq 'прошло' }).Count -ne 1) { $problems += "Нет успешной проверки: $check" }
    }
    $rows = @($data.checks | ForEach-Object { "| $($_.group) | $($_.name) | $($_.status) | $($_.detail -replace '\|', '/') |" })
}
if (@(Get-Process Glowrim -ErrorAction SilentlyContinue).Count) { $problems += 'Glowrim остался запущен' }
foreach ($p in "$env:LOCALAPPDATA\Glowrim", "$env:LOCALAPPDATA\Programs\Glowrim") { if (Test-Path -LiteralPath $p) { $problems += "осталась папка $(Split-Path $p -Leaf)" } }
if ((Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction SilentlyContinue).Glowrim) { $problems += 'остался автозапуск' }
$temp = @([IO.Path]::GetTempPath(), $env:ProgramData | ForEach-Object { [IO.Directory]::GetDirectories($_, 'GlowrimTest-*') })
if ($temp.Count) { $problems += "осталось временных папок $($temp.Count)" }

$text = @('### Архив для людей, путь из AGENT.md', '', $summary, '') + @($problems | ForEach-Object { "- **Ошибка:** $_" }) + '' + '| Часть | Проверка | Итог | Подробности |' + '|---|---|---|---|' + $rows
[IO.File]::WriteAllLines((Join-Path $Out 'package.md'), [string[]]$text)
$summary; $problems
exit [int]($problems.Count -gt 0)
