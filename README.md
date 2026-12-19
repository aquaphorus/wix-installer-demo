# wix-installer-demo
Proof-of-concept Windows Installer (MSI) built with the WiX Toolset

A small console app is packaged as three MSIs, 1.0.0, 1.1.0 and 1.1.1. Each version
ships different files, so you can watch an upgrade change, add and remove them.
1.0.0 to 1.1.0 is a major upgrade, a full MSI that replaces the old version.
1.1.0 to 1.1.1 is a minor upgrade, also shipped as a patch (`.msp`) that changes
the installed 1.1.0 in place.

A second, separate MSI (Shared Components) stands in for something the app depends
on. A bundle, `Install-WixInstallerDemo-1.1.1.exe`, chains it with the app MSI, so
both install and uninstall as one product. It shows the same setup wizard as the
app MSI.

## Run the demo

Requires the .NET 10 SDK (10.0.400 or later). WiX itself comes from NuGet.

```powershell
.\build.ps1    # builds the installer exe and the patch into this folder, the MSIs into .\artifacts
.\demo.ps1     # run as administrator
```

`demo.ps1` really installs the app, upgrades it, patches it and uninstalls it again.
Then it installs and uninstalls the bundle, which installs both MSIs in one go. After
each step it lists the file changes and installed programs, and shows the output of
the installed app. The logs go to `.\artifacts`.

To see the setup wizard instead, run `Install-WixInstallerDemo-1.1.1.exe` in this
folder, or double-click one of the MSIs in `.\artifacts`. To try the patch by hand,
install `artifacts\WixInstallerDemo-1.1.0.msi`, then double-click
`WixInstallerDemo-1.1.1-Patch.msp` in this folder.
The full 1.1.1 MSI installs only where no 1.1.x is installed yet: as a minor upgrade
it keeps 1.1.0's ProductCode, so Windows treats 1.1.0 as the same product already
being there. The installers are unsigned, so Windows shows an "Unknown publisher"
warning.

## What it shows

| WiX feature | Where |
| --- | --- |
| Setup wizard with folder selection | `WixUI_InstallDir` in `Package.wxs` |
| Custom wizard page showing disk space | `DiskSpaceDlg.wxs` |
| Custom action running a VBScript | `DemoAction.wxs` and `DemoAction.vbs` |
| Major upgrades that replace the old version | `UpgradeCode` and `MajorUpgrade` in `Package.wxs` |
| Minor upgrades that keep the ProductCode | `ProductCode` in `DemoApp.Installer.wixproj` |
| A patch (`.msp`) built from two MSIs | `DemoApp.Patch\Patch.wxs` |
| Harvesting files with a wildcard | `Files` in `Files.wxs` |
| Start Menu shortcut and registry values | `Files.wxs` |
| Silent install with logging | `demo.ps1` |
| A second, independent MSI with its own UpgradeCode | `DemoShared.Installer\Package.wxs` |
| Chaining both MSIs into one installer exe (Burn bundle) | `DemoApp.Bundle\Bundle.wxs` |
| Bundle that shows the MSI's own wizard | `DisplayInternalUICondition` in `Bundle.wxs`, and `Theme.xml` |

## Add a version

Create `src\DemoApp\content\<version>`, add the version to the list in `build.ps1`,
and keep the `UpgradeCode` unchanged. A new major or minor number (1.2.0) needs a new
`ProductCode` in `DemoApp.Installer.wixproj`. A new third number (1.1.2) keeps the
ProductCode and can ship as a patch: set `$patchFrom` in `build.ps1` to the version
it updates.

The bundle's `Theme.xml` and `Theme.wxl` come from WiX and are under the Microsoft
Reciprocal License, as their headers say.

## WiX license

The project accepts the WiX v7 Open Source Maintenance Fee EULA through `AcceptEula`
in `DemoApp.Installer.wixproj`. Check the [terms](https://wixtoolset.org/osmf/) before
reusing this setup, since a fee can apply.
