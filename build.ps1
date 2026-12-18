# Builds the demo MSIs and the setup.exe bundle into .\artifacts.
$ErrorActionPreference = 'Stop'
$src = "$PSScriptRoot\src"
$artifacts = "$PSScriptRoot\artifacts"
$versions = '1.0.0', '1.1.0'
New-Item -ItemType Directory -Force $artifacts | Out-Null

# Builds one app MSI per version, so demo.ps1 can install one and upgrade to the next.
foreach ($version in $versions) {
    dotnet build "$src\DemoApp.Installer\DemoApp.Installer.wixproj" -c Release "-p:Version=$version"
    if ($LASTEXITCODE -ne 0) { throw "Build of $version failed." }
    Copy-Item "$src\DemoApp.Installer\bin\Release\WixInstallerDemo-$version.msi" $artifacts
}

# The bundle chains the shared MSI and the newest app MSI into one setup.exe.
$latest = $versions[-1]
dotnet build "$src\DemoApp.Bundle\DemoApp.Bundle.wixproj" -c Release "-p:Version=$latest"
if ($LASTEXITCODE -ne 0) { throw "Build of the bundle failed." }
Copy-Item "$src\DemoShared.Installer\bin\Release\WixInstallerDemoShared-*.msi" $artifacts
Copy-Item "$src\DemoApp.Bundle\bin\Release\WixInstallerDemo-Setup-$latest.exe" $artifacts

Get-ChildItem $artifacts -Include *.msi, *.exe -Recurse | Select-Object Name, Length
