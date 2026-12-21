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
already there.

## Azure pipeline:

`azure-pipelines.yml` runs in three stages, each on a fresh agent:

| Stage | What it does | Publishes |
| --- | --- | --- |
| Build | Checks NuGet packages, builds and signs everything, checks the signatures, writes the SBOM | `installer` |
| Test | Runs `demo.ps1` on the built installers | `test-logs`, also on failure |
| Release | Waits for approval, then checks the installers against the SBOM | `release` |

Release runs only for `main`, after Test passes. The approval is set on the `release`
environment in Azure DevOps, not in the YAML: in **Pipelines > Environments**, open `release`
(create it if it doesn't exist yet), then **Approvals and checks > Approvals** and add the
approvers. Without that, an environment that the first run creates has no approval and Release runs straight away.
`eng\Test-Sbom.ps1` checks that the files being released have the SBOM's hashes, so they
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

The tag must match the newest demo version in `build.ps1`, so only `v1.1.1` works now; any other
tag fails before anything is built. The run number is added as build metadata, so the release,
the app's displayed version and the SBOM read `1.1.1+build.42`. The MSIs keep their three-part
versions (1.0.0, 1.1.0 and 1.1.1), because Windows Installer compares those for upgrades and
the patch. To try it locally: `.\build.ps1 -ReleaseVersion 1.1.1 -BuildNumber 42`.

## Code signing:

The pipelines sign every file the build ships: the app exe, each MSI, the patch and the
installer exe. Then they check every signature before the install tests run.

```powershell
$thumbprint = .\eng\New-TestSigningCertificate.ps1   # self-signed, in CurrentUser\My, valid 30 days
.\build.ps1 -SigningCertThumbprint $thumbprint        # signs, then fails if any file isn't signed
.\eng\New-TestSigningCertificate.ps1 -Remove          # deletes the test certificate when you're done
```

Without a thumbprint (or `SIGNING_CERT_THUMBPRINT`), `build.ps1` builds unsigned installers.
Windows doesn't trust the self-signed certificate, so the publisher still shows as unverified.
In CI, `-Trust` adds it to the agent's trusted stores, so `-RequireTrustedSignatures` can
require fully valid signatures. A real release would use a certificate from a trusted
certificate authority, kept in Azure Key Vault or a pipeline secure file, plus a timestamp
server (`-p:SigningTimestampUrl=...`) so signatures stay valid after the certificate expires.

How it works:

- `Directory.Build.props` turns on WiX's signing targets (`SignOutput`) when a thumbprint is given.
- `Directory.Build.targets` fills in those targets. It signs with PowerShell's
  `Set-AuthenticodeSignature` (`eng\Sign-Files.ps1`), so the Windows SDK's signtool isn't needed.
- The app exe is signed right after it is published, so the MSI picks up the signed copy.
- WiX has no signing hook for patches, so the `.msp` is signed in `AfterSigning`.
- The bundle is signed in two passes. WiX detaches Burn's engine so it can be signed on its own,
  then reattaches the container that holds the MSIs, and the whole exe is signed again. Signing
  the exe in one pass would break it, because Burn finds its attached container through the
  engine's signature.
- `eng\Test-Signatures.ps1` checks that every shipped file is signed by the expected certificate.

## Vulnerability check and SBOM:

`build.ps1` runs both on every build, locally and in the pipelines.

- **Vulnerability check** (`eng\Test-Vulnerabilities.ps1`): before building, runs
  `dotnet list package --vulnerable --include-transitive` on every project under `src` and fails
  the build if any NuGet package, including the packages other packages pull in, has a known
  vulnerability. It prints each one with its severity and advisory link.
- **SBOM** (`eng\New-Sbom.ps1`): after building, Microsoft's `sbom-tool` writes an SPDX 2.2
  software bill of materials to `artifacts\_manifest\spdx_2.2\manifest.spdx.json`. It lists the
  shipped files (the installer exe, the patch and the MSIs) with their hashes, and the NuGet
  packages the projects use, including the .NET runtime inside the self-contained app. The tool's
  version is pinned in `dotnet-tools.json`, and `dotnet tool restore` installs it. Both pipelines
  publish the SBOM with the installers.

## What is shown in this project:

| WiX feature | Where |
| --- | --- |
| Setup wizard with folder selection | `WixUI_InstallDir` in `Package.wxs` |
| Custom wizard page showing disk space | `DiskSpaceDlg.wxs` |
| Custom action running a VBScript | `VBScriptAction.wxs` and `VBScriptAction.vbs` |
| Custom action written in C# | `CSharpAction.wxs` and `DemoApp.CustomActions\CustomActions.cs` |
| Major upgrades that replace the old version | `UpgradeCode` and `MajorUpgrade` in `Package.wxs` |
| Minor upgrades that keep the ProductCode | `ProductCode` in `DemoApp.Installer.wixproj` |
| A patch (`.msp`) built from two MSIs | `DemoApp.Patch\Patch.wxs` |
| Harvesting files with a wildcard | `Files` in `Files.wxs` |
| Start Menu shortcut and registry values | `Files.wxs` |
| Silent install with logging | `demo.ps1` |
| A second, independent MSI with its own UpgradeCode | `DemoShared.Installer\Package.wxs` |
| Chaining both MSIs into one installer exe (Burn bundle) | `DemoApp.Bundle\Bundle.wxs` |
| Bundle that shows the MSI's own wizard | `DisplayInternalUICondition` in `Bundle.wxs`, and `Theme.xml` |
| Signing the exe, MSIs, patch and bundle (two-pass engine signing) | `Directory.Build.targets` and `eng\` |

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
