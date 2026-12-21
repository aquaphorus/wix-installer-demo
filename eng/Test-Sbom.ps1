<#
.SYNOPSIS
    Checks that the installers in a folder are exactly the ones the SBOM describes.
.DESCRIPTION
    Reads the SPDX SBOM that eng\New-Sbom.ps1 wrote and fails unless every file it lists is in the
    folder with the same SHA-256 hash. The release stage of azure-pipelines.yml runs it, so what is
    released is the build that was tested and approved.

    Each file is looked for where the SBOM records it, relative to Path, as in the repo after
    build.ps1. If it isn't there, it is looked for by name under Path, which covers a folder where
    the files all sit together, such as a downloaded Azure pipeline artifact.
.PARAMETER Path
    The folder holding the installers, searched with its subfolders. Defaults to the repo root.
.PARAMETER Sbom
    The SBOM file. Defaults to _manifest\spdx_2.2\manifest.spdx.json under Path.
#>
param(
    [string]$Path = "$PSScriptRoot\..",
    [string]$Sbom
)
$ErrorActionPreference = 'Stop'
if (-not $Sbom) {
    $Sbom = Get-ChildItem $Path -Recurse -Filter manifest.spdx.json | Select-Object -First 1 -ExpandProperty FullName
    if (-not $Sbom) { throw "No SBOM (manifest.spdx.json) found under $Path." }
}
$listed = (Get-Content $Sbom -Raw | ConvertFrom-Json).files
if (-not $listed) { throw "The SBOM $Sbom lists no files." }

$problems = foreach ($entry in $listed) {
    $name = Split-Path $entry.fileName -Leaf
    $expected = ($entry.checksums | Where-Object algorithm -eq 'SHA256').checksumValue
    # Where the SBOM says the file is (as after build.ps1), or else anywhere under Path (as in a flat download).
    $file = Get-Item (Join-Path $Path $entry.fileName) -ErrorAction SilentlyContinue
    if (-not $file) {
        $file = Get-ChildItem $Path -Recurse -Filter $name | Where-Object { $_.FullName -notlike '*\_manifest\*' } | Select-Object -First 1
    }
    if (-not $file) { "$name is missing" }
    elseif ((Get-FileHash $file.FullName -Algorithm SHA256).Hash -ne $expected) { "$name doesn't match the SBOM's hash" }
    else { Write-Host "  $name matches the SBOM" }
}

if ($problems) { throw "The installers don't match the SBOM:`n  $($problems -join "`n  ")" }
Write-Host "All $(@($listed).Count) files match the SBOM." -ForegroundColor Green
