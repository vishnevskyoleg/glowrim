# Настоящий автотест из папок с разными именами. Запускает Start-Test.cmd, как человек,
# и мышью нажимает кнопки в окне теста. Нужны Windows, рабочий стол и PowerShell 7.
# pwsh windows/tests/paths.ps1 -Package <распакованный архив> -Work <папка> [-Full]
# По умолчанию доходит до вопроса «Можно начинать» и отменяет тест. С -Full проходит его целиком
# в одной папке и на вопросы для глаз честно отвечает «Не знаю».
param([string]$Package, [string]$Work, [string[]]$Folders, [switch]$Full)
$ErrorActionPreference = 'Stop'
[void](New-Item -ItemType Directory -Force -Path $Work)
$Package = (Resolve-Path -LiteralPath $Package).ProviderPath
$Work = (Resolve-Path -LiteralPath $Work).ProviderPath
Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices; using System.Text; using System.Threading;
public static class Press {
    delegate bool Proc(IntPtr h, IntPtr l);
    struct Box { public int L, T, R, B; }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindowW(string c, string t);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr h, Proc p, IntPtr l);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr SendMessageTimeoutW(IntPtr h, uint m, IntPtr w, StringBuilder l, uint f, uint ms, out IntPtr r);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out Box b);
    [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr c);
    [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] static extern void mouse_event(uint f, uint x, uint y, uint d, UIntPtr e);
    // Нажимает первую видимую кнопку с таким текстом. Возвращает ее текст или null.
    public static string Button(string[] names) {
        IntPtr old = SetThreadDpiAwarenessContext(new IntPtr(-4));
        try {
            IntPtr main = FindWindowW(null, "Окно теста"), found = IntPtr.Zero; string text = null;
            if (main == IntPtr.Zero) return null;
            EnumChildWindows(main, delegate(IntPtr h, IntPtr l) {
                IntPtr r; StringBuilder s = new StringBuilder(200);
                SendMessageTimeoutW(h, 13, new IntPtr(200), s, 2, 1000, out r);
                if (!IsWindowVisible(h) || Array.IndexOf(names, s.ToString()) < 0) return true;
                found = h; text = s.ToString(); return false;
            }, IntPtr.Zero);
            Box b;
            if (found == IntPtr.Zero || !GetWindowRect(found, out b)) return null;
            SetCursorPos((b.L + b.R) / 2, (b.T + b.B) / 2); Thread.Sleep(100);
            mouse_event(2, 0, 0, 0, UIntPtr.Zero); mouse_event(4, 0, 0, 0, UIntPtr.Zero);
            return text;
        } finally { SetThreadDpiAwarenessContext(old); }
    }
}
'@

if (-not $Folders) { $Folders = if ($Full) { , 'Полный прогон [1]' } else { 'plain', 'with space', 'copy [1]', 'copy (1)', 'Загрузки', 'Мои файлы/тест [1] (2)', '日本語' } }
$bad = 0
foreach ($name in $Folders) {
    $dir = [IO.Path]::GetFullPath((Join-Path $Work $name))
    [void][IO.Directory]::CreateDirectory($dir)
    foreach ($item in Get-ChildItem -LiteralPath $Package) { Copy-Item -LiteralPath $item.FullName -Destination $dir -Recurse -Force }
    $i = New-Object Diagnostics.ProcessStartInfo 'cmd.exe'
    $i.Arguments = '/d /c ""' + (Join-Path $dir 'Start-Test.cmd') + '" agent"'
    $i.UseShellExecute = $false; $i.RedirectStandardOutput = $true; $i.RedirectStandardError = $true
    # Самый плохой случай: и временная папка пользователя с буквами не из кодовой страницы.
    if ($name -match '日') { $t = Join-Path $dir 'temp'; [void][IO.Directory]::CreateDirectory($t); $i.Environment['TEMP'] = $i.Environment['TMP'] = $t }
    $i.StandardOutputEncoding = $i.StandardErrorEncoding = [Text.Encoding]::UTF8
    # У человека тест стартует из Проводника, без настроек PowerShell 7.
    [void]$i.Environment.Remove('PSModulePath')
    $p = [Diagnostics.Process]::Start($i)
    $out = $p.StandardOutput.ReadToEndAsync(); $err = $p.StandardError.ReadToEndAsync()
    $pressed = @(); $end = (Get-Date).AddSeconds($(if ($Full) { 900 } else { 90 }))
    $names = if ($Full) { 'Начать', 'Не знаю', 'Продолжить', 'Закрыть' } else { 'Отменить', 'Закрыть' }
    while (-not $p.WaitForExit(700)) {
        if ((Get-Date) -gt $end) { $p.Kill($true); break }
        $b = [Press]::Button([string[]]$names)
        if ($b) { $pressed += $b }
    }
    $p.WaitForExit()
    $text = $out.Result + $err.Result
    $report = @(Get-ChildItem -LiteralPath (Join-Path $dir 'Result') -Filter 'Glowrim-report-*.html' -ErrorAction SilentlyContinue)
    $ok = $report.Count -eq 1 -and $(if ($Full) { $p.ExitCode -in 0, 4 } else { $p.ExitCode -eq 2 -and $pressed -contains 'Отменить' -and $text -match 'Человек отменил тест' })
    if (Test-Path -LiteralPath (Join-Path $dir 'Result/tmp')) { $ok = $false; $text += ' осталась папка Result/tmp' }
    if (-not $ok) { $bad++ }
    "$(if ($ok) { 'OK' } else { 'ОШИБКА' }) «$name»: код $($p.ExitCode), нажато: $($pressed -join ', ')"
    if ($Full -or -not $ok) { $text.Trim() }
}
$left = @([IO.Path]::GetTempPath(), $env:ProgramData | ForEach-Object { [IO.Directory]::GetDirectories($_, 'GlowrimTest-*') })
if ($left.Count) { $bad++; "ОШИБКА: осталось временных папок $($left.Count)"; Get-ChildItem -LiteralPath $left -Recurse -Force | ForEach-Object { $_.Name } }
if ($bad) { "Папок с ошибкой: $bad"; exit 1 }
exit 0
