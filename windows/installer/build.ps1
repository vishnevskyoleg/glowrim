# Builds the installer and the portable ZIP. Needs Inno Setup 6.7 and PowerShell 7.
# pwsh windows/installer/build.ps1 -Exe <Glowrim.exe> -Icon <Glowrim.ico> -Out <folder> [-Version 0.2.0]
# Signing is on only when GLOWRIM_SIGN_PFX (Base64 of a .pfx file) is set, with the password in
# GLOWRIM_SIGN_PASSWORD. Without them the files are unsigned and the script says so.
param([Parameter(Mandatory)][string]$Exe, [Parameter(Mandatory)][string]$Icon, [Parameter(Mandatory)][string]$Out, [string]$Version)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$windows = Split-Path $here
$Exe = (Resolve-Path -LiteralPath $Exe).ProviderPath
$Icon = (Resolve-Path -LiteralPath $Icon).ProviderPath
$Out = [IO.Directory]::CreateDirectory([IO.Path]::GetFullPath($Out, (Get-Location).ProviderPath)).FullName
$fileVersion = (Get-Item -LiteralPath $Exe).VersionInfo.FileVersion
if (-not $Version) { $Version = $fileVersion }
if ($Version -notmatch '^\d+\.\d+\.\d+$' -or $Version -ne $fileVersion) { throw "Version '$Version' does not match the EXE: '$fileVersion'" }
$iscc = @((Get-Command iscc.exe -ErrorAction SilentlyContinue).Source, "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe", "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe") |
    Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
if (-not $iscc) { throw 'Inno Setup 6 not found: https://jrsoftware.org/isdl.php' }

$stage = Join-Path ([IO.Path]::GetTempPath()) "glowrim-$([guid]::NewGuid().ToString('N'))"
$cert = $null
try {
    [void][IO.Directory]::CreateDirectory("$stage/license")
    Copy-Item -LiteralPath $Exe "$stage/Glowrim.exe"
    Copy-Item "$windows/package/license/*" "$stage/license"

    $signArgs = $null
    if ($env:GLOWRIM_SIGN_PFX) {
        $signtool = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\bin\*\x64\signtool.exe" | Sort-Object { [version]$_.Directory.Parent.Name } | Select-Object -Last 1
        if (-not $signtool) { throw 'signtool.exe not found, install the Windows SDK' }
        # The password goes to the certificate store call, not to a command line others can read.
        [IO.File]::WriteAllBytes("$stage.pfx", [Convert]::FromBase64String($env:GLOWRIM_SIGN_PFX))
        $password = if ($env:GLOWRIM_SIGN_PASSWORD) { ConvertTo-SecureString $env:GLOWRIM_SIGN_PASSWORD -AsPlainText -Force } else { [securestring]::new() }
        $cert = Import-PfxCertificate -FilePath "$stage.pfx" -CertStoreLocation Cert:\CurrentUser\My -Password $password | Where-Object HasPrivateKey | Select-Object -First 1
        if (-not $cert) { throw 'The .pfx file has no private key' }
        $signArgs = "sign /sha1 $($cert.Thumbprint) /fd sha256 /tr http://timestamp.digicert.com /td sha256"
        & $signtool.FullName @($signArgs -split ' ') "$stage/Glowrim.exe"
        if ($LASTEXITCODE) { throw 'signtool could not sign Glowrim.exe' }
    }

    $a = @("/DAppVersion=$Version", "/DSourceDir=$stage", "/DOutputDir=$Out", "/DIconFile=$Icon", '/Qp')
    if ($signArgs) { $a += '/DSign', "/Sglowrim=`$q$($signtool.FullName)`$q $signArgs `$f" }
    & $iscc @a "$here/glowrim.iss"
    if ($LASTEXITCODE) { throw "Inno Setup returned $LASTEXITCODE" }
    $setup = "$Out/Glowrim-$Version-Setup.exe"

    # The same EXE without installation.
    Copy-Item -LiteralPath "$here/README.txt" "$stage/README.txt"
    $zip = "$Out/Glowrim-$Version-Portable.zip"
    if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip }
    Compress-Archive -Path "$stage/*" -DestinationPath $zip -CompressionLevel Optimal

    if ($signArgs) {
        foreach ($f in "$stage/Glowrim.exe", $setup) {
            & $signtool.FullName verify /pa /v $f
            if ($LASTEXITCODE) { throw "The signature of $f is not trusted" }
        }
    } else { 'No certificate: Glowrim.exe, the installer and the uninstaller are not signed.' }
    $sums = foreach ($f in $setup, $zip) { "$((Get-FileHash -LiteralPath $f).Hash.ToLower())  $(Split-Path $f -Leaf)" }
    [IO.File]::WriteAllText("$Out/SHA256SUMS.txt", ($sums -join "`n") + "`n")
    $sums
} finally {
    if ($cert) { Remove-Item "Cert:\CurrentUser\My\$($cert.Thumbprint)" -DeleteKey -ErrorAction SilentlyContinue }
    Remove-Item -LiteralPath $stage, "$stage.pfx" -Recurse -Force -ErrorAction SilentlyContinue
}
