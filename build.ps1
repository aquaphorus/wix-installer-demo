# Builds both demo MSIs into .\artifacts.
$ErrorActionPreference = 'Stop'
$project = "$PSScriptRoot\src\DemoApp.Installer\DemoApp.Installer.wixproj"
$artifacts = "$PSScriptRoot\artifacts"

foreach ($version in '1.0.0', '1.1.0') {
    dotnet build $project -c Release "-p:Version=$version"
    if ($LASTEXITCODE -ne 0) { throw "Build of $version failed." }

    New-Item -ItemType Directory -Force $artifacts | Out-Null
    Copy-Item "$PSScriptRoot\src\DemoApp.Installer\bin\Release\WixInstallerDemo-$version.msi" $artifacts
}

Get-ChildItem $artifacts -Filter *.msi | Select-Object Name, Length
