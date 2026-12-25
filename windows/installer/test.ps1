# Installer from start to finish on this PC: silent install into a folder with Cyrillic letters, start,
# update over a running copy, removal and a search for leftovers.
# It really installs and removes Glowrim, so run it on a test machine only.
# pwsh windows/installer/test.ps1 -Setup <Glowrim-0.2.0-Setup.exe> -Zip <Glowrim-0.2.0-Portable.zip> -Out <folder>
param([string]$Setup, [string]$Zip, [string]$Out)
$ErrorActionPreference = 'Stop'
$Setup = (Resolve-Path -LiteralPath $Setup).ProviderPath
$Zip = (Resolve-Path -LiteralPath $Zip).ProviderPath
[void](New-Item -ItemType Directory -Force -Path $Out)
$Out = (Resolve-Path -LiteralPath $Out).ProviderPath
$run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$uninstall = 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{6E0B2C1A-93D7-4C55-9A3E-5D0F1B7C4A28}_is1'
$settings = "$env:LOCALAPPDATA\Glowrim"
$link = "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Glowrim.lnk"
$script:bad = 0; $rows = @()
function Check([string]$name, [bool]$ok, [string]$note = '') {
    if (-not $ok) { $script:bad++ }
    $script:rows += "| $name | $(if ($ok) { 'OK' } else { '**FAILED**' }) | $note |"
    "$(if ($ok) { 'OK    ' } else { 'FAILED' }) $name $note"
}
function Start-And-Wait([string]$exe, [string]$arguments, [int]$seconds = 120) {
    $p = Start-Process -FilePath $exe -ArgumentList $arguments -PassThru
    [void]$p.Handle
    if (-not $p.WaitForExit($seconds * 1000)) { $p.Kill($true); return -999 }
    $p.ExitCode
}
# The handle is closed at once: an open one would keep the mutex alive and fool the installer.
function MutexExists {
    $m = $null
    $found = [Threading.Mutex]::TryOpenExisting('Local\Glowrim', [ref]$m)
    if ($m) { $m.Dispose() }
    $found
}
function Running { @(Get-Process Glowrim -ErrorAction SilentlyContinue) }
function Until([scriptblock]$what, [int]$seconds = 15) {
    $end = (Get-Date).AddSeconds($seconds)
    do { if (& $what) { return $true }; Start-Sleep -Milliseconds 200 } while ((Get-Date) -lt $end)
    $false
}
function Autostart { (Get-ItemProperty $run -ErrorAction SilentlyContinue).Glowrim }
function Log([string]$name) { "/LOG=`"$Out\$name.log`"" }
$silent = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART'

if ((Running).Count -or (Test-Path $settings) -or (Test-Path "HKCU:\$uninstall")) { throw 'Glowrim is already on this PC. The test would damage it.' }

$dir = "$env:LOCALAPPDATA\Programs\Гирлянда проверка"
$exe = "$dir\Glowrim.exe"
try {
    $code = Start-And-Wait $Setup "$silent /DIR=`"$dir`" $(Log 'install')"
    Check 'Silent install into a folder with Cyrillic letters and a space' ($code -eq 0 -and (Test-Path -LiteralPath $exe)) "exit code $code"
    Check 'Nothing in HKLM, entry in HKCU' ((Test-Path "HKCU:\$uninstall") -and -not (Test-Path "HKLM:\$uninstall"))
    Check 'Licenses are installed' (@('LICENSE', 'NOTICE', 'LICENSE-ART.md', 'COMMERCIAL.md', 'TRADEMARKS.md' | Where-Object { -not (Test-Path -LiteralPath "$dir\license\$_") }).Count -eq 0)
    Check 'Start menu shortcut' (Test-Path -LiteralPath $link)
    Check 'Autostart is off after installation' ($null -eq (Autostart))
    Check 'A first silent install does not start Glowrim' ((Running).Count -eq 0)

    $first = Start-Process -FilePath $exe -PassThru
    [void]$first.Handle
    Check 'Glowrim starts from that folder' (Until { -not $first.HasExited -and (MutexExists) })
    Start-Sleep 2

    # Settings and autostart that a user would have. The installer must not touch them on update.
    [void](New-Item -ItemType Directory -Force $settings)
    [IO.File]::WriteAllText("$settings\settings.broken-9.json", 'настройки')
    # A fresh Windows may have no Run key at all.
    if (-not (Test-Path $run)) { [void](New-Item $run -Force) }
    Set-ItemProperty $run Glowrim "`"$exe`" --background"
    $code = Start-And-Wait $Setup "$silent $(Log 'update')"
    Check 'Update over a running copy' ($code -eq 0) "exit code $code"
    Check 'The old process exited by itself, so its tray icon is gone too' ($first.WaitForExit(5000) -and $first.ExitCode -eq 0)
    Check 'The update kept the folder' ((Get-ItemProperty "HKCU:\$uninstall").InstallLocation.TrimEnd('\') -eq $dir)
    Check 'After the update Glowrim runs again' (Until { @(Running | Where-Object Path -eq $exe).Count -eq 1 })
    Check 'The update kept settings and autostart' ([IO.File]::ReadAllText("$settings\settings.broken-9.json") -eq 'настройки' -and (Autostart) -eq "`"$exe`" --background")

    $code = Start-And-Wait "$dir\unins000.exe" "$silent $(Log 'remove')"
    Check 'Removal closes the running copy' ($code -eq 0 -and (Until { (Running).Count -eq 0 })) "exit code $code"
    Check 'Folder, shortcut and entry are gone' (Until { -not (Test-Path -LiteralPath $dir) -and -not (Test-Path -LiteralPath $link) -and -not (Test-Path "HKCU:\$uninstall") })
    Check 'Autostart entry is gone' ($null -eq (Autostart))
    Check 'Silent removal keeps the settings' (Test-Path "$settings\settings.broken-9.json")

    # Default folder, someone else's autostart entry, settings deleted on request.
    $code = Start-And-Wait $Setup "$silent $(Log 'install-default')"
    $default = "$env:LOCALAPPDATA\Programs\Glowrim"
    Check 'Install into the default folder without administrator rights' ($code -eq 0 -and (Test-Path "$default\Glowrim.exe")) "exit code $code"
    Set-ItemProperty $run Glowrim '"C:\Portable\Glowrim.exe" --background'
    $code = Start-And-Wait "$default\unins000.exe" "$silent /DELETESETTINGS $(Log 'remove-settings')"
    Check 'Settings are deleted on request' ($code -eq 0 -and (Until { -not (Test-Path $settings) })) "exit code $code"
    Check 'Autostart of a copy in another folder is kept' ((Autostart) -eq '"C:\Portable\Glowrim.exe" --background')
    Check 'Default folder is gone' (Until { -not (Test-Path $default) })

    $portable = "$Out\Без установки"
    Expand-Archive -LiteralPath $Zip -DestinationPath $portable
    $p = Start-Process -FilePath "$portable\Glowrim.exe" -PassThru
    Check 'Portable ZIP starts' (Until { -not $p.HasExited -and (MutexExists) })
    Start-Sleep 2
    $code = Start-And-Wait "$portable\Glowrim.exe" '--exit' 15
    Check 'Portable copy exits' ($code -eq 0 -and $p.WaitForExit(5000)) "exit code $code"
} finally {
    # This machine had no Glowrim before the test, so everything left belongs to the test.
    Running | Stop-Process -Force
    foreach ($d in $dir, "$env:LOCALAPPDATA\Programs\Glowrim") { if (Test-Path -LiteralPath "$d\unins000.exe") { [void](Start-And-Wait "$d\unins000.exe" $silent) } }
    Remove-ItemProperty $run Glowrim -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $settings, "$Out\Без установки" -Recurse -Force -ErrorAction SilentlyContinue
    @('### Installer', '', '| Check | Result | Note |', '|---|---|---|') + $rows | Set-Content "$Out/installer.md" -Encoding utf8
}
if ($bad) { "Failed: $bad"; exit 1 }
exit 0
