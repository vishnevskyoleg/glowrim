# Isolated interactive Windows runner only. Exercise the packaged Windows PowerShell 5.1 path.
param([string]$Package, [string]$Work)
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted') { throw 'Requires a disposable GitHub-hosted desktop' }
Add-Type @'
using System.Runtime.InteropServices;
public static class StopKey {
    [DllImport("user32.dll")] public static extern void keybd_event(byte key, byte scan, uint flags, System.UIntPtr extra);
    public static void Escape() {
        keybd_event(27, 1, 0, System.UIntPtr.Zero);
        System.Threading.Thread.Sleep(45);
        keybd_event(27, 1, 2, System.UIntPtr.Zero);
    }
}
'@
Expand-Archive -LiteralPath $Package -DestinationPath $Work
$info = [Diagnostics.ProcessStartInfo]::new("$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe", '-NoProfile -STA -ExecutionPolicy Bypass -File test\Test.ps1 -Agent -Selection load')
$info.WorkingDirectory = $Work
$info.UseShellExecute = $false
[void]$info.Environment.Remove('PSModulePath')
$p = [Diagnostics.Process]::Start($info)
$progress = Join-Path $Work 'Result/progress.txt'
function Seen([string]$needle) {
    return (Test-Path $progress) -and ((Get-Content -LiteralPath $progress -Raw -ErrorAction SilentlyContinue) -match $needle)
}
try {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while (-not (Seen 'Измеряю нагрузку\. Скрыто')) {
        if ($p.HasExited -or $clock.Elapsed.TotalSeconds -gt 120) { throw 'Load did not start' }
        Start-Sleep -Milliseconds 100
    }
    $clock.Restart()
    [StopKey]::Escape()
    while (-not (Seen 'Остановка показана')) {
        if ($clock.ElapsedMilliseconds -gt 1000) { throw 'No visible response to Esc within 1 s' }
        Start-Sleep -Milliseconds 15
    }
    "Esc to visible stop: $($clock.ElapsedMilliseconds) ms"
    if ($clock.ElapsedMilliseconds -gt 1000 -or -not $p.WaitForExit(30000) -or $p.ExitCode -ne 2) { throw 'Stop or cleanup failed' }
    Expand-Archive -LiteralPath (Get-Item "$Work/Result/Glowrim-result-*.zip").FullName -DestinationPath "$Work/inspect"
    $data = Get-Content "$Work/inspect/report.json" -Raw | ConvertFrom-Json
    if ($data.stop -notmatch 'Esc' -or (Seen 'Готовлю замер\. Ровно') -or (Get-Process Glowrim -ErrorAction SilentlyContinue)) { throw 'Cancellation did not stick' }
} finally {
    if (Test-Path $progress) { Get-Content $progress }
    if (-not $p.HasExited) { $p.Kill($true) }
}
