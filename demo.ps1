#Requires -RunAsAdministrator
# Part 1: installs 1.0.0, upgrades to 1.1.0, patches it to 1.1.1, then uninstalls, showing what changed each time.
#   Along the way it checks that a downgrade to 1.0.0 is blocked, that removing the patch returns
#   to 1.1.0, and that a repair restores a deleted file.
# Part 2: installs and uninstalls with the bundle (Install-WixInstallerDemo-<version>.exe), which chains two MSIs.
# After each step it checks what should be installed (versions, files, registry) and fails if anything is wrong.
# -NoPause runs every step without waiting for Enter.
param([switch]$NoPause)

$ErrorActionPreference = 'Stop'

# Where build.ps1 puts its output, and what the installers create.
$artifacts = "$PSScriptRoot\artifacts"
$installDirs = "$env:ProgramFiles\WiX Installer Demo", "$env:ProgramFiles\WiX Installer Demo Shared"
$appExe = "$($installDirs[0])\DemoApp.exe"
$registryKeys = 'HKLM:\Software\WixInstallerDemo', 'HKLM:\Software\WixInstallerDemoShared'
# Each version's content files, which the checks compare the installed ones against.
$contentSource = "$PSScriptRoot\src\DemoApp\content"
$allContentNames = Get-ChildItem $contentSource -Recurse -File | Select-Object -ExpandProperty Name -Unique

# An existing install would skew the before/after comparison.
if ($registryKeys | Where-Object { Test-Path $_ }) {
    throw 'The demo is already installed. Uninstall it in Settings > Apps first.'
}

Write-Host 'This demo runs in two parts. Part 1 installs version 1.0.0 of the app MSI, upgrades it to 1.1.0 (a major upgrade),'
Write-Host 'patches it to 1.1.1 (a minor upgrade), and then uninstalls it. Part 2 installs and uninstalls the bundle, which also'
Write-Host 'installs the shared components MSI. After each step it shows what has changed.'
if (-not $NoPause) { Read-Host "`nPress Enter to start" | Out-Null }

# Returns the path of a build output, or fails if it hasn't been built.
function Get-Artifact($Name) {
    $path = "$artifacts\$Name"
    if (-not (Test-Path $path)) { throw "$path not found. Run .\build.ps1 first." }
    $path
}

# Runs an installer and waits for it. Fails on an error exit code, or, with -ExpectFailure, when it
# succeeds. Returns the exit code.
function Invoke-Installer($File, $Arguments, $Display, [switch]$ExpectFailure) {
    Write-Host "> $Display" -ForegroundColor DarkGray
    $process = Start-Process $File -Wait -PassThru -ArgumentList $Arguments
    # 3010 means success, restart needed.
    $succeeded = $process.ExitCode -in 0, 3010
    if ($ExpectFailure -and $succeeded) { throw "$Display succeeded, but it should have been blocked." }
    if (-not $ExpectFailure -and -not $succeeded) { throw "$Display failed with $($process.ExitCode). See the log in $artifacts" }
    $process.ExitCode
}

# Installs (/i) one MSI version silently, with a verbose log. -ExpectFailure: see Invoke-Installer.
function Invoke-Msi($Action, $Version, $LogName, [switch]$ExpectFailure) {
    $msi = Get-Artifact "WixInstallerDemo-$Version.msi"
    Invoke-Installer msiexec.exe "$Action `"$msi`" /qn /norestart /l*v `"$artifacts\$LogName.log`"" `
        "msiexec $Action WixInstallerDemo-$Version.msi /qn /l*v $LogName.log" -ExpectFailure:$ExpectFailure
}

# Reads a value from an MSI's Property table, such as its ProductCode.
function Get-MsiProperty($Msi, $Property) {
    $installer = New-Object -ComObject WindowsInstaller.Installer
    $database = $installer.GetType().InvokeMember('OpenDatabase', 'InvokeMethod', $null, $installer, @($Msi, 0))
    $view = $database.GetType().InvokeMember('OpenView', 'InvokeMethod', $null, $database,
        @("SELECT Value FROM Property WHERE Property = '$Property'"))
    $view.GetType().InvokeMember('Execute', 'InvokeMethod', $null, $view, $null)
    $record = $view.GetType().InvokeMember('Fetch', 'InvokeMethod', $null, $view, $null)
    $record.GetType().InvokeMember('StringData', 'GetProperty', $null, $record, 1)
}

# Uninstalls the product an MSI belongs to by its ProductCode, silently, with a verbose log.
# Passing the .msi itself only works with the exact package that was installed: any other build
# with the same ProductCode, such as the 1.1.1 MSI over a patched 1.1.0, fails with error 1638.
function Invoke-Uninstall($Version, $LogName) {
    $productCode = Get-MsiProperty (Get-Artifact "WixInstallerDemo-$Version.msi") ProductCode
    $null = Invoke-Installer msiexec.exe "/x $productCode /qn /norestart /l*v `"$artifacts\$LogName.log`"" `
        "msiexec /x $productCode /qn /l*v $LogName.log"
}

# Repairs the installed product the way Settings > Apps does (REINSTALLMODE omus): reinstalls
# missing or older files and rewrites the product's registry values.
function Invoke-Repair($Version, $LogName) {
    $productCode = Get-MsiProperty (Get-Artifact "WixInstallerDemo-$Version.msi") ProductCode
    $null = Invoke-Installer msiexec.exe "/fomus $productCode /qn /norestart /l*v `"$artifacts\$LogName.log`"" `
        "msiexec /fomus $productCode /qn /l*v $LogName.log"
}

# The patch file, which build.ps1 puts next to the scripts, not in .\artifacts.
function Get-PatchFile($Version) {
    $msp = "$PSScriptRoot\WixInstallerDemo-$Version-Patch.msp"
    if (-not (Test-Path $msp)) { throw "$msp not found. Run .\build.ps1 first." }
    $msp
}

# Applies a patch (.msp) to the installed product silently, with a verbose log.
function Invoke-Patch($Version, $LogName) {
    $msp = Get-PatchFile $Version
    $null = Invoke-Installer msiexec.exe "/p `"$msp`" /qn /norestart /l*v `"$artifacts\$LogName.log`"" `
        "msiexec /p WixInstallerDemo-$Version-Patch.msp /qn /l*v $LogName.log"
}

# Removes a patch, which returns the product to the version it patched, silently, with a verbose log.
# The patch's code is the first GUID in the .msp's summary information (its revision number).
function Invoke-PatchRemoval($Version, $ProductVersion, $LogName) {
    $installer = New-Object -ComObject WindowsInstaller.Installer
    $summary = $installer.GetType().InvokeMember('SummaryInformation', 'GetProperty', $null, $installer, @((Get-PatchFile $Version), 0))
    $patchCode = $summary.GetType().InvokeMember('Property', 'GetProperty', $null, $summary, 9).Substring(0, 38)
    $productCode = Get-MsiProperty (Get-Artifact "WixInstallerDemo-$ProductVersion.msi") ProductCode
    $null = Invoke-Installer msiexec.exe "/i $productCode MSIPATCHREMOVE=$patchCode /qn /norestart /l*v `"$artifacts\$LogName.log`"" `
        "msiexec /i $productCode MSIPATCHREMOVE=$patchCode /qn /l*v $LogName.log"
}

# Installs or uninstalls the newest bundle silently.
# Burn writes its own log plus one log per MSI next to it.
function Invoke-Bundle($Action, $LogName) {
    $exe = Get-ChildItem $PSScriptRoot -Filter 'Install-WixInstallerDemo-*.exe' | Select-Object -Last 1
    if (-not $exe) { throw "No Install-WixInstallerDemo-*.exe in $PSScriptRoot. Run .\build.ps1 first." }
    $null = Invoke-Installer $exe.FullName "$Action /quiet /norestart /log `"$artifacts\$LogName.log`"" `
        "$($exe.Name) $Action /quiet /log $LogName.log"
}

# Maps each installed file (path under Program Files) to its hash.
function Get-Snapshot {
    $files = @{}
    foreach ($dir in $installDirs | Where-Object { Test-Path $_ }) {
        foreach ($file in Get-ChildItem $dir -Recurse -File) {
            $files[$file.FullName.Substring($env:ProgramFiles.Length + 1)] = (Get-FileHash $file.FullName).Hash
        }
    }
    $files
}

# Compares two snapshots and lists each file as added, removed, changed or same.
function Show-Changes($Before, $After) {
    Write-Host "`nFile changes in ${env:ProgramFiles}:"
    foreach ($name in @($Before.Keys) + @($After.Keys) | Sort-Object -Unique) {
        if (-not $Before.ContainsKey($name)) { Write-Host "  + added    $name" -ForegroundColor Green }
        elseif (-not $After.ContainsKey($name)) { Write-Host "  - removed  $name" -ForegroundColor Red }
        elseif ($Before[$name] -ne $After[$name]) { Write-Host "  ~ changed  $name" -ForegroundColor Yellow }
        else { Write-Host "    same     $name" }
    }
}

# Maps each registry key the installers create, and each value under it, to its data.
# A key maps to $null, so that a key that comes or goes shows up even without values.
function Get-RegistrySnapshot {
    $entries = @{}
    foreach ($key in $registryKeys | Where-Object { Test-Path $_ }) {
        $entries[$key] = $null
        $item = Get-Item $key
        foreach ($name in $item.GetValueNames()) { $entries["$key\$name"] = [string]$item.GetValue($name) }
    }
    $entries
}

# Compares two registry snapshots and lists each key and value as added, removed, changed or same.
function Show-RegistryChanges($Before, $After) {
    Write-Host "`nRegistry changes:"
    $names = @($Before.Keys) + @($After.Keys) | Sort-Object -Unique
    if (-not $names) { Write-Host '    (none of the demo''s keys exist)' }
    foreach ($name in $names) {
        $isKey = $name -in $registryKeys
        $label = if ($isKey) { "$name (key)" } else { $name }
        if (-not $Before.ContainsKey($name)) {
            Write-Host "  + added    $label$(if (-not $isKey) { " = $($After[$name])" })" -ForegroundColor Green
        }
        elseif (-not $After.ContainsKey($name)) {
            Write-Host "  - removed  $label$(if (-not $isKey) { " (was $($Before[$name]))" })" -ForegroundColor Red
        }
        elseif ($Before[$name] -ne $After[$name]) {
            Write-Host "  ~ changed  $label" -ForegroundColor Yellow
            Write-Host "               was: $($Before[$name])" -ForegroundColor Yellow
            Write-Host "               now: $($After[$name])" -ForegroundColor Yellow
        }
        else {
            Write-Host "    same     $label$(if (-not $isKey) { " = $($After[$name])" })"
        }
    }
}

# The demo's entries in the uninstall registry: the MSIs and the bundle.
function Get-UninstallEntries {
    Get-ItemProperty 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
                     'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*' |
        Where-Object { $_.DisplayName -like 'WiX Installer Demo*' }
}

# What Settings > Apps lists. Burn hides the MSIs it installs behind the bundle's entry.
function Show-AppsEntries {
    $entries = Get-UninstallEntries
    Write-Host "`nInstalled programs:"
    foreach ($entry in $entries | Sort-Object DisplayName) {
        $shown = if ($entry.SystemComponent -eq 1) { 'hidden from Settings > Apps' } else { 'shown in Settings > Apps' }
        Write-Host "  $($entry.DisplayName) $($entry.DisplayVersion) ($shown)"
    }
}

# Checks that what is installed is what a step should leave: the app, the shared components and
# the bundle each at the given version, or not installed at all when it is $null.
# Prints every check, then fails the step if any of them failed.
function Assert-Installed($Title, $App, $Shared, $Bundle) {
    $failures = [System.Collections.Generic.List[string]]::new()
    function Test-That([bool]$Ok, $What) {
        if ($Ok) { Write-Host "  ok    $What" -ForegroundColor Green }
        else { Write-Host "  FAIL  $What" -ForegroundColor Red; $failures.Add($What) }
    }

    $entries = @(Get-UninstallEntries)
    # MSIs register with WindowsInstaller = 1. The bundle's entry has the same name as the app MSI's,
    # so it is told apart by its BundleUpgradeCode.
    $appMsi = @($entries | Where-Object { $_.WindowsInstaller -eq 1 -and $_.DisplayName -eq 'WiX Installer Demo' })
    $sharedMsi = @($entries | Where-Object { $_.WindowsInstaller -eq 1 -and $_.DisplayName -eq 'WiX Installer Demo Shared Components' })
    $bundles = @($entries | Where-Object { $_.BundleUpgradeCode })
    Write-Host "`nChecks:"

    if ($App) {
        Test-That ($appMsi.Count -eq 1 -and $appMsi[0].DisplayVersion -eq $App) `
            "app MSI $App is installed, once (found: $(($appMsi.DisplayVersion -join ', ')))"
        $values = Get-ItemProperty $registryKeys[0] -ErrorAction SilentlyContinue
        Test-That ($values.Version -eq $App) "registry Version is $App (found: $($values.Version))"
        # The exe's version can carry build metadata, such as 1.1.1+build.42.
        $exeVersion = if (Test-Path $appExe) { ((Get-Item $appExe).VersionInfo.ProductVersion -split '\+')[0] }
        Test-That ($exeVersion -eq $App) "DemoApp.exe is version $App (found: $exeVersion)"

        # Every file this version ships is there with its contents, and every file only other versions ship is gone.
        $shipped = @(Get-ChildItem "$contentSource\$App" -File)
        foreach ($file in $shipped) {
            $installed = "$($installDirs[0])\content\$($file.Name)"
            Test-That ((Test-Path $installed) -and (Get-FileHash $installed).Hash -eq (Get-FileHash $file.FullName).Hash) `
                "content\$($file.Name) is there, as $App ships it"
        }
        foreach ($name in $allContentNames | Where-Object { $_ -notin $shipped.Name }) {
            Test-That (-not (Test-Path "$($installDirs[0])\content\$name")) "content\$name is gone ($App doesn't ship it)"
        }

        # VBScript isn't checked: that action may not run where VBScript has been removed, by design.
        Test-That ($values.CSharpMessage -like "*$App*") "the C# custom action recorded $App"
    }
    else {
        Test-That ($appMsi.Count -eq 0) "app MSI is not installed (found: $(($appMsi.DisplayVersion -join ', ')))"
        Test-That (-not (Test-Path $installDirs[0])) "app folder is gone"
        Test-That (-not (Test-Path $registryKeys[0])) "app registry key is gone"
    }

    if ($Shared) {
        Test-That ($sharedMsi.Count -eq 1 -and $sharedMsi[0].DisplayVersion -eq $Shared) `
            "shared components MSI $Shared is installed, once (found: $(($sharedMsi.DisplayVersion -join ', ')))"
        Test-That ((Get-ItemProperty $registryKeys[1] -ErrorAction SilentlyContinue).Version -eq $Shared) "shared registry Version is $Shared"
        Test-That (Test-Path "$($installDirs[1])\shared.txt") "shared.txt is there"
    }
    else {
        Test-That ($sharedMsi.Count -eq 0) "shared components MSI is not installed"
        Test-That (-not (Test-Path $installDirs[1])) "shared components folder is gone"
        Test-That (-not (Test-Path $registryKeys[1])) "shared components registry key is gone"
    }

    if ($Bundle) {
        Test-That ($bundles.Count -eq 1 -and $bundles[0].DisplayVersion -eq $Bundle) `
            "bundle $Bundle is installed, once (found: $(($bundles.DisplayVersion -join ', ')))"
    }
    else {
        Test-That ($bundles.Count -eq 0) "bundle is not installed"
    }

    if ($failures.Count) {
        throw "$($failures.Count) check(s) failed after '$Title':`n  $($failures -join "`n  ")"
    }
}

# Runs one step, then shows file and registry changes, Apps entries and the installed app's output,
# and checks that the app, shared components and bundle are at the versions the step should leave.
function Invoke-Step($Title, [hashtable]$Expect, [scriptblock]$Run) {
    Write-Host "`n=== $Title ===" -ForegroundColor Cyan
    $before = Get-Snapshot
    $registryBefore = Get-RegistrySnapshot
    # Discards what the step returns, such as an exit code; its messages go straight to the host.
    $null = & $Run
    Show-Changes $before (Get-Snapshot)
    Show-RegistryChanges $registryBefore (Get-RegistrySnapshot)
    Show-AppsEntries

    if (Test-Path $appExe) {
        Write-Host "`nOutput of the installed app:"
        & $appExe | ForEach-Object { "  | $_" } | Out-Host

        $messages = Get-ItemProperty 'HKLM:\Software\WixInstallerDemo'
        Write-Host "`nMessage from the VBScript custom action:"
        Write-Host "  | $($messages.VBScriptMessage)"
        Write-Host "`nMessage from the C# custom action:"
        Write-Host "  | $($messages.CSharpMessage)"
    }
    Assert-Installed $Title $Expect.App $Expect.Shared $Expect.Bundle
    if (-not $NoPause) { Read-Host "`nPress Enter to continue" | Out-Null }
}

# Fails if an uninstall left files or registry keys behind.
function Assert-Clean {
    $leftovers = @($installDirs) + $registryKeys | Where-Object { Test-Path $_ }
    if ($leftovers) { throw "Left behind: $($leftovers -join ', ')" }
    Write-Host "`nClean uninstall: no files or registry keys left behind." -ForegroundColor Green
}

# Part 1: the main MSI on its own.
# Each step lists what it should leave installed; anything left out should not be installed.
Invoke-Step 'Install 1.0.0' @{ App = '1.0.0' } { Invoke-Msi '/i' '1.0.0' '01-install' }
# The upgrade removes retired.txt, which only 1.0.0 ships, and adds whats-new.txt.
Invoke-Step 'Major upgrade to 1.1.0 (full MSI)' @{ App = '1.1.0' } { Invoke-Msi '/i' '1.1.0' '02-upgrade' }

# Negative test: MajorUpgrade's DowngradeErrorMessage must stop an older version from installing
# over a newer one. It has to fail for that reason, not another, and leave 1.1.0 as it was.
Invoke-Step 'Downgrade to 1.0.0 is blocked' @{ App = '1.1.0' } {
    $code = Invoke-Msi '/i' '1.0.0' '03-downgrade-blocked' -ExpectFailure
    if ((Get-Content "$artifacts\03-downgrade-blocked.log" -Raw) -notmatch 'A newer version of .+ is already installed') {
        throw "Installing 1.0.0 over 1.1.0 failed with $code, but not with the downgrade message. See 03-downgrade-blocked.log."
    }
    Write-Host "Blocked as expected (exit code $code): a newer version is already installed." -ForegroundColor Green
}

Invoke-Step 'Minor upgrade to 1.1.1 (patch)' @{ App = '1.1.1' } { Invoke-Patch '1.1.1' '04-patch' }
# Removing the patch must put back exactly what 1.1.0 installed, then the patch is applied again.
Invoke-Step 'Remove the patch (back to 1.1.0)' @{ App = '1.1.0' } { Invoke-PatchRemoval '1.1.1' '1.1.0' '05-patch-removal' }
Invoke-Step 'Apply the patch again' @{ App = '1.1.1' } { Invoke-Patch '1.1.1' '06-patch-again' }

# A repair must put back a file that was deleted, as the patched version ships it.
Invoke-Step 'Repair restores a deleted file' @{ App = '1.1.1' } {
    $deleted = "$($installDirs[0])\content\message.txt"
    Remove-Item $deleted
    if (Test-Path $deleted) { throw "Could not delete $deleted for the repair test." }
    Write-Host "Deleted content\message.txt; the repair has to put it back."
    # The patch keeps the ProductCode, so 1.1.1's ProductCode is the installed product's.
    Invoke-Repair '1.1.1' '07-repair'
}

Invoke-Step 'Uninstall' @{} { Invoke-Uninstall '1.1.1' '08-uninstall' }
Assert-Clean

# Part 2: the bundle, which installs the shared MSI first, then the main one.
Invoke-Step 'Install with the bundle (two chained MSIs)' @{ App = '1.1.1'; Shared = '1.0.0'; Bundle = '1.1.1' } {
    Invoke-Bundle '/install' '09-bundle-install'
}
Invoke-Step 'Uninstall the bundle' @{} { Invoke-Bundle '/uninstall' '10-bundle-uninstall' }
Assert-Clean

# Waits for a key so the window stays open, but not when automated with Azure for CI purposes.
if (-not $NoPause -and -not $env:CI -and -not $env:TF_BUILD -and -not [Console]::IsInputRedirected) {
    Write-Host 'Demo complete. Press any key to continue...'
    $null = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown')
}
