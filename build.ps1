# Builds the demo MSIs into .\artifacts. The two files a user runs, the installer exe and the
# patch, go next to this script so they are easy to find.
$ErrorActionPreference = 'Stop'
$src = "$PSScriptRoot\src"
$artifacts = "$PSScriptRoot\artifacts"
# 1.0.0 to 1.1.0 is a major upgrade (a full MSI). 1.1.0 to 1.1.1 is a minor upgrade, shipped as a patch.
$versions = '1.0.0', '1.1.0', '1.1.1'
$patchFrom = '1.1.0'
$latest = $versions[-1]
New-Item -ItemType Directory -Force $artifacts | Out-Null
# Clears installers from earlier builds, so only this build's files are left. Logs stay.
Remove-Item "$artifacts\*" -Include *.msi, *.msp, *.exe
Remove-Item "$PSScriptRoot\Install-WixInstallerDemo-*.exe", "$PSScriptRoot\WixInstallerDemo-*-Patch.msp"

# Builds one app MSI per version, so demo.ps1 can install one and upgrade to the next.
foreach ($version in $versions) {
    dotnet build "$src\DemoApp.Installer\DemoApp.Installer.wixproj" -c Release "-p:Version=$version"
    if ($LASTEXITCODE -ne 0) { throw "Build of $version failed." }
    Copy-Item "$src\DemoApp.Installer\bin\Release\$version\WixInstallerDemo-$version.msi" $artifacts
}

# The patch holds the differences between the 1.1.0 and 1.1.1 MSIs built above.
dotnet build "$src\DemoApp.Patch\DemoApp.Patch.wixproj" -c Release "-p:Version=$latest" "-p:BaselineVersion=$patchFrom"
if ($LASTEXITCODE -ne 0) { throw "Build of the patch failed." }
Copy-Item "$src\DemoApp.Patch\bin\Release\WixInstallerDemo-$latest-Patch.msp" $PSScriptRoot

# The bundle chains the shared MSI and the newest app MSI into one installer exe.
dotnet build "$src\DemoApp.Bundle\DemoApp.Bundle.wixproj" -c Release "-p:Version=$latest"
if ($LASTEXITCODE -ne 0) { throw "Build of the bundle failed." }
Copy-Item "$src\DemoShared.Installer\bin\Release\WixInstallerDemoShared-*.msi" $artifacts
Copy-Item "$src\DemoApp.Bundle\bin\Release\Install-WixInstallerDemo-$latest.exe" $PSScriptRoot

Get-ChildItem "$PSScriptRoot\Install-WixInstallerDemo-*.exe", "$PSScriptRoot\WixInstallerDemo-*-Patch.msp", "$artifacts\*.msi" |
    Select-Object @{ n = 'Folder'; e = { $_.Directory.Name } }, Name, Length | Out-Host

# Waits for a key so the window stays open, but not when automated with Azure for CI purposes.
if (-not $env:CI -and -not $env:TF_BUILD -and -not [Console]::IsInputRedirected) {
    Write-Host 'Press any key to continue...'
    $null = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown')
}
