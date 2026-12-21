<#
.SYNOPSIS
    Writes a software bill of materials (SBOM) for the installers that build.ps1 produced.
.DESCRIPTION
    Uses Microsoft's sbom-tool, pinned in dotnet-tools.json, to write an SPDX 2.2 SBOM to
    artifacts\_manifest\spdx_2.2\manifest.spdx.json. It lists:
      - the shipped files with their hashes: the installer exe, the patch and the MSIs
      - the NuGet packages the projects under src use, found from their restore output

    Run it after build.ps1 has built the installers; build.ps1 calls it at the end.
.PARAMETER Version
    The product version the installers were built as, which is in their file names.
.PARAMETER PackageVersion
    The version the SBOM gives the product, such as 1.1.1+build.42 for a release. Defaults to Version.
#>
param(
    [Parameter(Mandatory)][string]$Version,
    [string]$PackageVersion = $Version
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot\..").Path
$artifacts = "$root\artifacts"

# Only the files a user gets go in the SBOM, not everything else in the repo root.
$shipped = Get-ChildItem "$root\Install-WixInstallerDemo-$Version.exe", "$root\WixInstallerDemo-$Version-Patch.msp", "$artifacts\*.msi"
if (-not $shipped) { throw 'No installers found. Run build.ps1 first.' }
$fileList = "$artifacts\sbom-files.txt"
$shipped.FullName | Set-Content $fileList -Encoding ascii

dotnet tool restore | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Restoring sbom-tool (dotnet tool restore) failed.' }

# sbom-tool is built for .NET 8, but the repo only requires the .NET 10 SDK, and the Azure
# pipeline's UseDotNet task leaves only .NET 10 available. LatestMajor runs it on the newest
# .NET installed, so it works without .NET 8 and runs the same way on every machine.
$previousRollForward = $env:DOTNET_ROLL_FORWARD
$env:DOTNET_ROLL_FORWARD = 'LatestMajor'
try {
    dotnet sbom-tool generate `
        -b $root -bl $fileList -bc "$root\src" -m $artifacts -D true `
        -pn WixInstallerDemo -pv $PackageVersion -ps 'WiX Installer Demo' `
        -nsb 'https://github.com/aquaphorus/wix-installer-demo' -V Warning
    if ($LASTEXITCODE -ne 0) { throw 'SBOM generation failed.' }
}
finally {
    $env:DOTNET_ROLL_FORWARD = $previousRollForward
    Remove-Item $fileList -ErrorAction SilentlyContinue
}
Write-Host "SBOM written to $artifacts\_manifest\spdx_2.2\manifest.spdx.json" -ForegroundColor Green
