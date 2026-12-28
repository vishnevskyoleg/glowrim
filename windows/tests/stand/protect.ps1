# Берет Protect-Text из неизмененного Test.ps1 и дает ей тексты, какие бывают в сообщениях Windows.
param([string]$File)
$ast = [Management.Automation.Language.Parser]::ParseFile($File, [ref]$null, [ref]$null)
$f = $ast.Find({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Protect-Text' }, $true)
. ([scriptblock]::Create($f.Extent.Text))
$root = 'D:\Тест Glowrim'; $env:USERPROFILE = 'C:\Users\Anton'
foreach ($t in @(@('Anton', 'ANTON-PC', 'Отказ для Anton на ANTON-PC', 'Anton'), @('Anton', 'ANTON-PC', 'файл C:\Users\Anton\x.txt занят', 'Anton'), @('Anton', 'ANTON-PC', 'сеть \\ANTON-PC\share', 'ANTON'),
        @('Anton', 'ANTON-PC', 'Отказ для anton-pc\anton', 'anton'), @('Anton', 'ANTON-PC', 'file:///C:/Users/Anton/x.txt', 'Anton'), @('Li', 'LI-PC', 'Отказ для LI-PC\Li', '\\Li'))) {
    $env:USERNAME = $t[0]; $env:COMPUTERNAME = $t[1]; $out = Protect-Text $t[2]
    "$(if ($out -cmatch $t[3]) { 'УТЕЧКА' } else { 'скрыто' }): «$($t[2])» → «$out»"
}
