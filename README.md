# wix-installer-demo
Proof-of-concept Windows Installer (MSI) built with the WiX Toolset

A small console app is packaged as two MSIs, 1.0.0 and 1.1.0. Each version ships
different files, so you can watch an upgrade change, add and remove them.

## Run the demo

Requires the .NET 10 SDK (10.0.400 or later). WiX itself comes from NuGet.

```powershell
.\build.ps1    # builds both MSIs into .\artifacts
.\demo.ps1     # run as administrator
```

`demo.ps1` really installs the app, upgrades it and uninstalls it again. After each
step it lists the file changes and shows the output of the installed app. The
`msiexec` logs go to `.\artifacts`.

To see the setup wizard instead, double-click an MSI in `.\artifacts`. The MSIs are
unsigned, so Windows shows an "Unknown publisher" warning.

## What it shows

| WiX feature | Where |
| --- | --- |
| Setup wizard with folder selection | `WixUI_InstallDir` in `Package.wxs` |
| Upgrades that replace the old version | `UpgradeCode` and `MajorUpgrade` in `Package.wxs` |
| Harvesting files with a wildcard | `Files` in `Files.wxs` |
| Start Menu shortcut and registry values | `Files.wxs` |
| Silent install with logging | `demo.ps1` |

## Add a version

Create `src\DemoApp\content\<version>`, add the version to the list in `build.ps1`,
and keep the `UpgradeCode` unchanged.

## WiX license

The project accepts the WiX v7 Open Source Maintenance Fee EULA through `AcceptEula`
in `DemoApp.Installer.wixproj`. Check the [terms](https://wixtoolset.org/osmf/) before
reusing this setup, since a fee can apply.
