# Временная диагностика: при каком пути Add-Type падает в Windows PowerShell 5.1.
param([string]$Work)
[void](New-Item -ItemType Directory -Force $Work); $Work = (Resolve-Path $Work).Path
$inner = @'
param($src, $tmp)
$ErrorActionPreference = 'Stop'
$env:TEMP = $tmp; $env:TMP = $tmp
"  src=$src"; "  tmp=$tmp"; "  GetTempPath=$([IO.Path]::GetTempPath())"
try { Add-Type -LiteralPath $src -IgnoreWarnings; '  RESULT OK ' + [Probe.A]::X() }
catch { '  RESULT FAIL'; $e = $_.Exception; while ($e) { "  $($e.GetType().FullName): $($e.Message)"; $e.StackTrace; $e = $e.InnerException } }
'@
$bom = New-Object Text.UTF8Encoding $true
[IO.File]::WriteAllText("$Work\inner.ps1", $inner, $bom)
$i = 0
foreach ($n in 'plain', 'with space', 'кириллица', 'sq[1]', 'par(1)', 'проверка пакета\ok [1]') {
    $d = "$Work\$n"; [void][IO.Directory]::CreateDirectory("$d\Result\tmp"); [void][IO.Directory]::CreateDirectory("$d\test")
    [IO.File]::WriteAllText("$d\test\a.cs", 'namespace Probe { public static class A { public static string X() { return "yes"; } } }', $bom)
    $slash = $d.Replace("$Work\", "$Work/").Replace('пакета\ok', 'пакета/ok')
    foreach ($v in @(
        @('both back', "$d\test\a.cs", "$d\Result\tmp"),
        @('src slash', "$slash/test\a.cs", "$d\Result\tmp"),
        @('tmp slash', "$d\test\a.cs", "$slash\Result\tmp"),
        @('normal tmp', "$d\test\a.cs", $env:TEMP))) {
        $p = New-Object Diagnostics.ProcessStartInfo 'powershell.exe'
        foreach ($a in '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', "[Console]::OutputEncoding=[Text.Encoding]::UTF8; & '$Work\inner.ps1' '$($v[1])' '$($v[2])'") { $p.ArgumentList.Add($a) }
        [void]$p.Environment.Remove('PSModulePath'); $p.RedirectStandardOutput = $true; $p.UseShellExecute = $false; $p.StandardOutputEncoding = [Text.Encoding]::UTF8
        $x = [Diagnostics.Process]::Start($p); $o = $x.StandardOutput.ReadToEnd(); $x.WaitForExit()
        "[$n] $($v[0])"; $o.TrimEnd()
    }
}
exit 0
