# Builds the demo MSIs into .\artifacts. The two files a user runs, the installer exe and the
# patch, go next to this script so they are easy to find.
#
# Before building, fails if any NuGet package has a known vulnerability (eng\Test-Vulnerabilities.ps1).
# After building, writes an SBOM of the installers to artifacts\_manifest (eng\New-Sbom.ps1).
#
# Signing: pass a code-signing certificate's thumbprint, or set SIGNING_CERT_THUMBPRINT, and every
# file is signed and then checked. Without one, the build is unsigned. For a test certificate:
#   .\build.ps1 -SigningCertThumbprint (.\eng\New-TestSigningCertificate.ps1)
#
# Releases: .github\workflows\release.yml passes -ReleaseVersion from the pushed tag and -BuildNumber
# from the run. The build number is added to the app's displayed version and the SBOM as build
# metadata (1.1.1+build.42). The MSIs keep their three-part versions, which Windows Installer
# compares for upgrades and the patch.
param(
    [string]$SigningCertThumbprint = $env:SIGNING_CERT_THUMBPRINT,
    # Also require the signatures to be trusted by Windows (the pipelines trust the test certificate first).
    [switch]$RequireTrustedSignatures,
    # The version being released, such as 1.1.1 from the tag v1.1.1. It must be the newest demo version.
    [string]$ReleaseVersion,
    # Added to the version as build metadata.
    [string]$BuildNumber
)
$ErrorActionPreference = 'Stop'
$src = "$PSScriptRoot\src"
$artifacts = "$PSScriptRoot\artifacts"
# 1.0.0 to 1.1.0 is a major upgrade (a full MSI). 1.1.0 to 1.1.1 is a minor upgrade, shipped as a patch.
$versions = '1.0.0', '1.1.0', '1.1.1'
$patchFrom = '1.1.0'
$latest = $versions[-1]

# A release ships the newest version, so a tag for any other version is a mistake.
if ($ReleaseVersion -and $ReleaseVersion -ne $latest) {
    throw "Release version $ReleaseVersion doesn't match the newest demo version, $latest. Tag v$latest, or add $ReleaseVersion to `$versions in build.ps1."
}

# The app's displayed version (InformationalVersion): the version, plus the build number if there is one.
function Get-VersionArgs($Version) {
    if ($BuildNumber) { "-p:InformationalVersion=$Version+build.$BuildNumber" }
}

# Extra arguments for every dotnet build. Setting SigningCertThumbprint turns on signing (Directory.Build.props).
$signArgs = @()
if ($SigningCertThumbprint) {
    $SigningCertThumbprint = $SigningCertThumbprint -replace '\s', ''
    $signArgs = @("-p:SigningCertThumbprint=$SigningCertThumbprint")
    Write-Host "Signing with certificate $SigningCertThumbprint" -ForegroundColor Cyan
}
else {
    Write-Host 'No signing certificate given: building unsigned installers.' -ForegroundColor Yellow
}

# Stops before building anything if a package has a known vulnerability.
Write-Host 'Checking NuGet packages for known vulnerabilities:'
& "$PSScriptRoot\eng\Test-Vulnerabilities.ps1"

New-Item -ItemType Directory -Force $artifacts | Out-Null
# Clears installers and the SBOM from earlier builds, so only this build's files are left. Logs stay.
Remove-Item "$artifacts\*" -Include *.msi, *.msp, *.exe
Remove-Item "$artifacts\_manifest" -Recurse -ErrorAction SilentlyContinue
Remove-Item "$PSScriptRoot\Install-WixInstallerDemo-*.exe", "$PSScriptRoot\WixInstallerDemo-*-Patch.msp"

# Builds one app MSI per version, so demo.ps1 can install one and upgrade to the next.
foreach ($version in $versions) {
    $versionArgs = @(Get-VersionArgs $version)
    dotnet build "$src\DemoApp.Installer\DemoApp.Installer.wixproj" -c Release "-p:Version=$version" @versionArgs @signArgs
    if ($LASTEXITCODE -ne 0) { throw "Build of $version failed." }
    Copy-Item "$src\DemoApp.Installer\bin\Release\$version\WixInstallerDemo-$version.msi" $artifacts
}

# The patch holds the differences between the 1.1.0 and 1.1.1 MSIs built above.
dotnet build "$src\DemoApp.Patch\DemoApp.Patch.wixproj" -c Release "-p:Version=$latest" "-p:BaselineVersion=$patchFrom" @signArgs
if ($LASTEXITCODE -ne 0) { throw "Build of the patch failed." }
Copy-Item "$src\DemoApp.Patch\bin\Release\WixInstallerDemo-$latest-Patch.msp" $PSScriptRoot

# The shared components MSI, which only the bundle installs.
dotnet build "$src\DemoShared.Installer\DemoShared.Installer.wixproj" -c Release @signArgs
if ($LASTEXITCODE -ne 0) { throw "Build of the shared components MSI failed." }
Copy-Item "$src\DemoShared.Installer\bin\Release\WixInstallerDemoShared-*.msi" $artifacts

# The bundle chains the shared MSI and the newest app MSI into one installer exe.
# BuildProjectReferences=false makes it use the MSIs built above instead of rebuilding them: every
# MSI build gets a new package code, so a rebuilt one wouldn't be identical to the one shipped on its own.
dotnet build "$src\DemoApp.Bundle\DemoApp.Bundle.wixproj" -c Release "-p:Version=$latest" -p:BuildProjectReferences=false @signArgs
if ($LASTEXITCODE -ne 0) { throw "Build of the bundle failed." }
Copy-Item "$src\DemoApp.Bundle\bin\Release\Install-WixInstallerDemo-$latest.exe" $PSScriptRoot

# The MSIs in the bundle must be the ones in artifacts. If the bundle build rebuilt one, it fails here.
foreach ($msi in "DemoApp.Installer\bin\Release\$latest\WixInstallerDemo-$latest.msi", 'DemoShared.Installer\bin\Release\WixInstallerDemoShared-*.msi') {
    $built = Get-Item "$src\$msi"
    if ((Get-FileHash $built.FullName).Hash -ne (Get-FileHash "$artifacts\$($built.Name)").Hash) {
        throw "$($built.Name) was rebuilt by the bundle build, so the bundle's copy differs from the one in artifacts."
    }
}

Get-ChildItem "$PSScriptRoot\Install-WixInstallerDemo-*.exe", "$PSScriptRoot\WixInstallerDemo-*-Patch.msp", "$artifacts\*.msi" |
    Select-Object @{ n = 'Folder'; e = { $_.Directory.Name } }, Name, Length | Out-Host

# Fails the build if any shipped file isn't signed by the certificate.
if ($SigningCertThumbprint) {
    Write-Host 'Checking signatures:'
    & "$PSScriptRoot\eng\Test-Signatures.ps1" -Thumbprint $SigningCertThumbprint -RequireTrusted:$RequireTrustedSignatures
}

# The SBOM records the hashes of the final, signed files, so it is made last.
Write-Host 'Writing the SBOM:'
$sbomVersion = if ($BuildNumber) { "$latest+build.$BuildNumber" } else { $latest }
& "$PSScriptRoot\eng\New-Sbom.ps1" -Version $latest -PackageVersion $sbomVersion

# Waits for a key so the window stays open, but not when automated with Azure for CI purposes.
if (-not $env:CI -and -not $env:TF_BUILD -and -not [Console]::IsInputRedirected) {
    Write-Host 'Press any key to continue...'
    $null = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown')
}
