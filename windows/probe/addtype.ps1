# Temporary. Add-Type in Windows PowerShell 5.1 with a Cyrillic TEMP, under code page 1252 and under 1251.
param([string]$Work)
[void](New-Item -ItemType Directory -Force $Work); $Work = (Resolve-Path $Work).Path
$fw = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319'
$sma = (Get-ChildItem C:\Windows\Microsoft.NET\assembly\GAC_MSIL\System.Management.Automation -Recurse -Filter *.dll)[0].FullName
[IO.File]::WriteAllText("$Work\host.cs", @'
using System; using System.IO; using System.Management.Automation;
class P { static int Main(string[] a) {
  Console.OutputEncoding = System.Text.Encoding.UTF8;
  Console.WriteLine("ACP " + System.Text.Encoding.Default.CodePage);
  using (var ps = PowerShell.Create()) {
    ps.AddScript(File.ReadAllText(a[0])).AddArgument(a[1]).AddArgument(a[2]);
    foreach (var o in ps.Invoke()) Console.WriteLine(o);
    foreach (var e in ps.Streams.Error) Console.WriteLine("ERR " + e);
  } return 0; } }
'@)
[IO.File]::WriteAllText("$Work\inner.ps1", @'
param($d, $way)
$env:TEMP = "$d\Result\tmp"; $env:TMP = $env:TEMP
try {
  if ($way -eq 'old') { Add-Type -LiteralPath "$d\a.cs" -ReferencedAssemblies System -IgnoreWarnings -ErrorAction Stop }
  else {
    $h = New-Object System.CodeDom.Compiler.CompilerParameters; $h.GenerateInMemory = $true
    $h.TempFiles = New-Object System.CodeDom.Compiler.TempFileCollection $env:TEMP
    [void]$h.ReferencedAssemblies.Add('System.dll')
    Add-Type -LiteralPath "$d\a.cs" -CompilerParameters $h -IgnoreWarnings -ErrorAction Stop }
  'RESULT OK ' + [Probe.A]::X()
} catch { 'RESULT FAIL ' + $_.Exception; }
'@, (New-Object Text.UTF8Encoding $true))
foreach ($cp in 'system', 'ru-RU') {
  $m = if ($cp -eq 'system') { '' } else { "<application xmlns=`"urn:schemas-microsoft-com:asm.v3`"><windowsSettings><activeCodePage xmlns=`"http://schemas.microsoft.com/SMI/2019/WindowsSettings`">$cp</activeCodePage></windowsSettings></application>" }
  [IO.File]::WriteAllText("$Work\$cp.manifest", "<?xml version=`"1.0`" encoding=`"UTF-8`" standalone=`"yes`"?><assembly xmlns=`"urn:schemas-microsoft-com:asm.v1`" manifestVersion=`"1.0`"><assemblyIdentity version=`"1.0.0.0`" name=`"probe`"/>$m</assembly>")
  & "$fw\csc.exe" /nologo "/out:$Work\$cp.exe" "/win32manifest:$Work\$cp.manifest" "/r:$sma" "$Work\host.cs"
  foreach ($n in 'plain', 'Загрузки', 'Мои файлы [1]', '日本語') {
    $d = "$Work\$cp\$n"; [void][IO.Directory]::CreateDirectory("$d\Result\tmp")
    [IO.File]::WriteAllText("$d\a.cs", 'namespace Probe { public static class A { public static string X() { return "yes"; } } }', (New-Object Text.UTF8Encoding $true))
    foreach ($way in 'old', 'new') {
      "[$cp] [$n] $way"
      $s = New-Object Diagnostics.ProcessStartInfo "$Work\$cp.exe"
      foreach ($a in "$Work\inner.ps1", $d, $way) { $s.ArgumentList.Add($a) }
      [void]$s.Environment.Remove('PSModulePath'); $s.UseShellExecute = $false; $s.RedirectStandardOutput = $true; $s.StandardOutputEncoding = [Text.Encoding]::UTF8
      $p = [Diagnostics.Process]::Start($s); $p.StandardOutput.ReadToEnd().TrimEnd(); $p.WaitForExit()
    } } }
exit 0
