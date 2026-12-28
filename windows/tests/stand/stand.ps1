# Запускает НЕИЗМЕНЕННЫЙ Test.ps1 из распакованного пакета. Подменены только команды Windows и нативный слой.
param([string]$Root, [string]$Selection = 'all')
$env:USERNAME = 'Anton'; $env:COMPUTERNAME = 'ANTON-PC'
$stub = Join-Path $PSScriptRoot 'Stub.cs'
function global:Get-CimInstance([string]$Name) {
    switch ($Name) {
        Win32_OperatingSystem { [pscustomobject]@{ BuildNumber = '26300'; ProductType = 1; Caption = 'Windows 11 Pro'; TotalVisibleMemorySize = 16GB / 1KB } }
        Win32_Processor { [pscustomobject]@{ Architecture = 9; Name = 'CPU'; NumberOfLogicalProcessors = 8 } }
        Win32_VideoController { [pscustomobject]@{ Name = 'GPU'; DriverVersion = '1' } }
        Win32_ComputerSystem { [pscustomobject]@{ Model = 'PC' } }
    }
}
function global:Get-ItemProperty { [pscustomobject]@{ UBR = 1; DisplayVersion = '26H2' } }
function global:Get-MpComputerStatus { [pscustomobject]@{ RealTimeProtectionEnabled = $true } }
if ($env:STAND_CASE -ne 'nocompiler') {
    function global:Add-Type { param([string[]]$LiteralPath, [string[]]$ReferencedAssemblies, [string[]]$AssemblyName, [switch]$IgnoreWarnings)
        if ($LiteralPath) { Microsoft.PowerShell.Utility\Add-Type -LiteralPath $stub -IgnoreWarnings -WarningAction SilentlyContinue } else { Microsoft.PowerShell.Utility\Add-Type -AssemblyName $AssemblyName } }
}
& (Join-Path $Root 'test/Test.ps1') -Selection $Selection
exit $LASTEXITCODE
