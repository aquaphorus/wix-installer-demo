# wix-installer-demo
Proof-of-concept Windows Installer (MSI) and bootstrapper built with the WiX Toolset, tested and verified in an Azure Devops pipeline.

A small console app is packaged as three MSIs, 1.0.0, 1.1.0 and 1.1.1. Each version
ships different files. You can watch an upgrade change, add, and get removed in
the provided demo.ps1 script which shows file and registry changes at each step.
1.0.0 to 1.1.0 is a "major upgrade". A newer MSI replaces the previous version.
1.1.0 to 1.1.1 is a "minor upgrade". A patch (.msp) file that updates the previous version.

A second, separate MSI (Shared Components) stands in for something the app depends
on such as a runtime or redistributable or driver. `Install-WixInstallerDemo-1.1.1.exe`,
a bundler, chains it with the MSI with the demo app so that both install and uninstall
as one single product. Both MSIs contain a setup wizard that steps the user through
different example dialog pages that one might expect in a typical installer.

## Running the demo:

Requires the .NET 10 SDK (10.0.400 or later). WiX itself comes from NuGet.

```powershell
.\build.ps1    # builds the installer executable and the patch .msp. Generated MSI file go in \artifacts.
.\demo.ps1     # run as administrator
```

`demo.ps1` installs, upgrades, patches and uninstalls the test app.
Then it does it all again with the bundler, which installs both MSIs at once. After
each step it lists the file changes, registry changes, and installed programs. It also shows 
the output of the installed app. The logs go to `.\artifacts`.

To see the setup wizard instead, run `Install-WixInstallerDemo-1.1.1.exe`. 
You can also test the individual MSIs in `.\artifacts`. To try the patch by hand,
install `artifacts\WixInstallerDemo-1.1.0.msi`, then double-click
`WixInstallerDemo-1.1.1-Patch.msp` in this folder.

The full 1.1.1 MSI installs only where no 1.1.x is installed yet: as a minor upgrade
it keeps 1.1.0's ProductCode. Windows will treat 1.1.0 as if the same product is
already there. The installers are unsigned, so Windows shows an "Unknown publisher"
warning.

## What is shown in this project:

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

## Add a version yourself:

Create `src\DemoApp\content\<version>` and add the version to the list in `build.ps1`
and keep the `UpgradeCode` unchanged. Upgrade codes represent the program internally
and its what windows installer looks for when updating an application. A new major or
minor number (1.2.0) needs a new `ProductCode` in `DemoApp.Installer.wixproj`.
A new third number (1.1.2) keeps the previous ProductCode and can ship as a patch: 
set `$patchFrom` in `build.ps1` to the version it updates.

The bundle's `Theme.xml` and `Theme.wxl` come from WiX and are under the Microsoft
Reciprocal License, as their headers say.

## WiX license

The project accepts the WiX v7 Open Source Maintenance Fee EULA through `AcceptEula`
in `DemoApp.Installer.wixproj`. Check the [terms](https://wixtoolset.org/osmf/) before
reusing this setup, since a fee can apply.
