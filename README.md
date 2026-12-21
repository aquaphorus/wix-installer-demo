# wix-installer-demo

[![Build and test](https://github.com/aquaphorus/wix-installer-demo/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/aquaphorus/wix-installer-demo/actions/workflows/build.yml)

[![Build Status](https://dev.azure.com/aquaphorus/CICD%20project/_apis/build/status%2Faquaphorus.wix-installer-demo?branchName=main)](https://dev.azure.com/aquaphorus/CICD%20project/_build/latest?definitionId=2&branchName=main)

Recent github run: [build and install tests on `main`](https://github.com/aquaphorus/wix-installer-demo/actions/runs/50833801890) (Dec 21, 2026, after #7 was merged)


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

## What is shown in this project:

| Feature | Where |
| --- | --- |
| Setup wizard with folder selection | `WixUI_InstallDir` in `Package.wxs` |
| Custom wizard page showing disk space | `DiskSpaceDlg.wxs` |
| Custom action running a VBScript | `VBScriptAction.wxs` and `VBScriptAction.vbs` |
| Custom action written in C#, loaded on .NET Framework 4 | `CSharpAction.wxs`, `DemoApp.CustomActions\CustomActions.cs` and `CustomAction.config` |
| Major upgrades that replace the old version | `UpgradeCode` and `MajorUpgrade` in `Package.wxs` |
| Minor upgrades that keep the ProductCode | `ProductCode` in `DemoApp.Installer.wixproj` |
| A patch (`.msp`) built from two MSIs | `DemoApp.Patch\Patch.wxs` |
| Harvesting files with a wildcard | `Files` in `Files.wxs` |
| Start Menu shortcut and registry values | `Files.wxs` |
| Silent install with logging | `demo.ps1` |
| A second, independent MSI with its own UpgradeCode | `DemoShared.Installer\Package.wxs` |
| Chaining both MSIs into one installer exe (Burn bundle) | `DemoApp.Bundle\Bundle.wxs` |
| Bundle that shows the MSI's wizard | `DisplayInternalUICondition` in `Bundle.wxs`, and `Theme.xml` |
| Signing the exe, MSIs, patch and bundle (two-pass engine signing) | `Directory.Build.targets` and `eng\` |
| A SBOM of the shipped files and packages that are checked before release | `eng\New-Sbom.ps1` and `eng\Test-Sbom.ps1` |
| Install tests that fail on wrong versions, missing files or leftover files | `Assert-Installed` in `demo.ps1` |
| Negative tests with a blocked downgrade, removing the patch, and repairing a deleted file | `demo.ps1` |
| 3 stage Azure Pipeline with Build, Test and Release stages, with an approval before Release | `azure-pipelines.yml` |
| Tag-driven GitHub releases, versioned with the build number | `.github\workflows\release.yml` |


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

After each step it also checks the result and stops with an error if anything is wrong: the
installed versions, that each version's files are there, and that files it no longer ships are
gone. It also runs three negative tests: installing 1.0.0 over 1.1.0 must be blocked, removing
the patch must return to 1.1.0, and a repair must restore a deleted file.

To see the setup wizard instead, run `Install-WixInstallerDemo-1.1.1.exe`. 
You can also test the individual MSIs in `.\artifacts`. To try the patch by hand,
install `artifacts\WixInstallerDemo-1.1.0.msi`, then double-click
`WixInstallerDemo-1.1.1-Patch.msp` in this folder.

The full 1.1.1 MSI installs only where no 1.1.x is installed yet: as a minor upgrade
it keeps 1.1.0's ProductCode. Windows will treat 1.1.0 as if the same product is
already there.


## Add a version yourself:

If you'd like to test addinga verison yourself, create `src\DemoApp\content\<version>` and add the version to the list in `build.ps1` and keep the `UpgradeCode` unchanged. Upgrade codes represent 
the program internally and its what windows installer looks for when updating an application. 
A new major or minor number (1.2.0) needs a new `ProductCode` in `DemoApp.Installer.wixproj`.
A new third number (1.1.2) keeps the previous ProductCode and can ship as a patch: 
set `$patchFrom` in `build.ps1` to the version it updates.

The bundle's `Theme.xml` and `Theme.wxl` come from WiX and are under the Microsoft
Reciprocal License, as their headers say.

## Azure pipeline:

`azure-pipelines.yml` runs in three stages on seperate agents:

| Stage | Execution | Publishes |
| --- | --- | --- |
| Build | Checks NuGet packages, builds and signs everything, checks the signatures, writes the SBOM | `installer` |
| Test | Runs `demo.ps1` on the built installers | `test-logs`, also on failure |
| Release | Waits for approval, then checks the installers against the SBOM | `release` |

Release runs only for `main` after Test passes. The approval is set on the `release`
environment in Azure DevOps.

`eng\Test-Sbom.ps1` checks that the files being released have the SBOM's hashes so that they
are the files that were built and tested. There is no release target yet, so the approved
files are published as the `release` artifact.

## GitHub releases:

Pushing a version tag creates a GitHub Release (`.github\workflows\release.yml`):

```powershell
git tag v1.1.1
git push origin v1.1.1
```

The workflow builds and signs the installers, runs `demo.ps1` on them, checks them against the
SBOM, then creates the release. It attaches the bundle, the four MSIs, the patch and the SBOM,
and GitHub generates the release notes from the pull requests merged since the last release.


## Code signing:

The pipelines sign every file the build ships: the app exe, each MSI, the patch and the
installer exe. Then they check every signature before the install tests run.

```powershell
$thumbprint = .\eng\New-TestSigningCertificate.ps1   # self-signed, in CurrentUser\My, valid 30 days
.\build.ps1 -SigningCertThumbprint $thumbprint        # signs, then fails if any file isn't signed
.\eng\New-TestSigningCertificate.ps1 -Remove          # deletes the test certificate when you're done
```


- `Directory.Build.props` turns on WiX's signing targets (`SignOutput`) when a thumbprint is given.
- `Directory.Build.targets` fills in those targets. It signs with PowerShell's
  `Set-AuthenticodeSignature` (`eng\Sign-Files.ps1`)
- The app exe is signed right after it is published, so the MSI picks up the signed copy.
- WiX has no signing hook for patches, so the `.msp` is signed in `AfterSigning`.
- `eng\Test-Signatures.ps1` checks that every shipped file is signed by the expected certificate.

## Vulnerability check and SBOM:

`build.ps1` runs both on every build both locally and in the pipelines.

- **Vulnerability check** (`eng\Test-Vulnerabilities.ps1`): before building, runs
  `dotnet list package --vulnerable --include-transitive` on every project under `src` and fails
  the build if any NuGet package, including the packages other packages pull in, has a known
  vulnerability. It prints each one with its severity and advisory link.
- **SBOM** (`eng\New-Sbom.ps1`): after building, Microsoft's `sbom-tool` writes an SPDX 2.2
  software bill of materials to `artifacts\_manifest\spdx_2.2\manifest.spdx.json`. It lists the
  shipped files (the installer exe, the patch and the MSIs) with their hashes, and the NuGet
  packages the projects use, including the .NET runtime inside the self-contained app. Both pipelines
  publish the SBOM with the installers.

## WiX license

The project accepts the WiX v7 Open Source Maintenance Fee EULA through `AcceptEula`
in `DemoApp.Installer.wixproj`. Check the [terms](https://wixtoolset.org/osmf/) before
reusing this setup, since a fee can apply.
