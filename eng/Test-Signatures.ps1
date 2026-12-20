<#
.SYNOPSIS
    Fails if any installer file the build ships isn't signed by the expected certificate.
.DESCRIPTION
    Checks the MSIs in .\artifacts, the patch and the installer exe in the repo root, and the
    app exe inside the published output of the newest version.
.PARAMETER Thumbprint
    The certificate the files must be signed with.
.PARAMETER RequireTrusted
    Also require Windows to trust the signature (status Valid). Use it where the test certificate
    was trusted with New-TestSigningCertificate.ps1 -Trust, as the pipelines do.
#>
param(
    [Parameter(Mandatory)][string]$Thumbprint,
    [switch]$RequireTrusted
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$Thumbprint = $Thumbprint -replace '\s', ''

$files = @(
    Get-ChildItem "$root\artifacts\*.msi"
    Get-ChildItem "$root\WixInstallerDemo-*-Patch.msp"
    Get-ChildItem "$root\Install-WixInstallerDemo-*.exe"
    Get-ChildItem "$root\src\DemoApp.Installer\obj\publish\*\DemoApp.exe"
)
if (-not $files) { throw 'No installer files found. Run .\build.ps1 first.' }

$failures = foreach ($file in $files) {
    $signature = Get-AuthenticodeSignature $file.FullName
    $signer = $signature.SignerCertificate
    $problem =
        if (-not $signer) { 'not signed' }
        elseif ($signer.Thumbprint -ne $Thumbprint) { "signed by $($signer.Subject), not the expected certificate" }
        elseif ($RequireTrusted -and $signature.Status -ne 'Valid') { "signature not trusted: $($signature.StatusMessage)" }

    $name = $file.FullName.Substring($root.Length + 1)
    if ($problem) {
        Write-Host "  FAIL  $name - $problem" -ForegroundColor Red
        $name
    }
    else {
        Write-Host "  OK    $name ($($signature.Status))" -ForegroundColor Green
    }
}

if ($failures) { throw "$(@($failures).Count) file(s) failed the signature check." }
Write-Host "All $($files.Count) files are signed by $Thumbprint." -ForegroundColor Green
