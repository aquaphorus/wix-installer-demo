#Requires -RunAsAdministrator
# Part 1: installs 1.0.0, upgrades to 1.1.0, patches it to 1.1.1, then uninstalls, showing what changed each time.
# Part 2: installs and uninstalls with the bundle (Install-WixInstallerDemo-<version>.exe), which chains two MSIs.
# -NoPause runs every step without waiting for Enter.
param([switch]$NoPause)

$ErrorActionPreference = 'Stop'

# Where build.ps1 puts its output, and what the installers create.
$artifacts = "$PSScriptRoot\artifacts"
$installDirs = "$env:ProgramFiles\WiX Installer Demo", "$env:ProgramFiles\WiX Installer Demo Shared"
$appExe = "$($installDirs[0])\DemoApp.exe"
$registryKeys = 'HKLM:\Software\WixInstallerDemo', 'HKLM:\Software\WixInstallerDemoShared'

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

# Runs an installer, waits for it, and fails on an error exit code.
function Invoke-Installer($File, $Arguments, $Display) {
    Write-Host "> $Display" -ForegroundColor DarkGray
    $process = Start-Process $File -Wait -PassThru -ArgumentList $Arguments
    # 3010 means success, restart needed.
    if ($process.ExitCode -notin 0, 3010) { throw "$Display failed with $($process.ExitCode). See the log in $artifacts" }
}

# Installs (/i) one MSI version silently, with a verbose log.
function Invoke-Msi($Action, $Version, $LogName) {
    $msi = Get-Artifact "WixInstallerDemo-$Version.msi"
    Invoke-Installer msiexec.exe "$Action `"$msi`" /qn /norestart /l*v `"$artifacts\$LogName.log`"" `
        "msiexec $Action WixInstallerDemo-$Version.msi /qn /l*v $LogName.log"
}

# Uninstalls the product an MSI belongs to by its ProductCode, silently, with a verbose log.
# Passing the .msi itself only works with the exact package that was installed: any other build
# with the same ProductCode, such as the 1.1.1 MSI over a patched 1.1.0, fails with error 1638.
function Invoke-Uninstall($Version, $LogName) {
    $msi = Get-Artifact "WixInstallerDemo-$Version.msi"
    $installer = New-Object -ComObject WindowsInstaller.Installer
    $database = $installer.GetType().InvokeMember('OpenDatabase', 'InvokeMethod', $null, $installer, @($msi, 0))
    $view = $database.GetType().InvokeMember('OpenView', 'InvokeMethod', $null, $database,
        @("SELECT Value FROM Property WHERE Property = 'ProductCode'"))
    $view.GetType().InvokeMember('Execute', 'InvokeMethod', $null, $view, $null)
    $record = $view.GetType().InvokeMember('Fetch', 'InvokeMethod', $null, $view, $null)
    $productCode = $record.GetType().InvokeMember('StringData', 'GetProperty', $null, $record, 1)
    Invoke-Installer msiexec.exe "/x $productCode /qn /norestart /l*v `"$artifacts\$LogName.log`"" `
        "msiexec /x $productCode /qn /l*v $LogName.log"
}

# Applies a patch (.msp) to the installed product silently, with a verbose log.
function Invoke-Patch($Version, $LogName) {
    # build.ps1 puts the patch next to the scripts, not in .\artifacts.
    $msp = "$PSScriptRoot\WixInstallerDemo-$Version-Patch.msp"
    if (-not (Test-Path $msp)) { throw "$msp not found. Run .\build.ps1 first." }
    Invoke-Installer msiexec.exe "/p `"$msp`" /qn /norestart /l*v `"$artifacts\$LogName.log`"" `
        "msiexec /p WixInstallerDemo-$Version-Patch.msp /qn /l*v $LogName.log"
}

# Installs or uninstalls the newest bundle silently.
# Burn writes its own log plus one log per MSI next to it.
function Invoke-Bundle($Action, $LogName) {
    $exe = Get-ChildItem $PSScriptRoot -Filter 'Install-WixInstallerDemo-*.exe' | Select-Object -Last 1
    if (-not $exe) { throw "No Install-WixInstallerDemo-*.exe in $PSScriptRoot. Run .\build.ps1 first." }
    Invoke-Installer $exe.FullName "$Action /quiet /norestart /log `"$artifacts\$LogName.log`"" `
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

# What Settings > Apps lists. Burn hides the MSIs it installs behind the bundle's entry.
function Show-AppsEntries {
    $entries = Get-ItemProperty 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
                               'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*' |
        Where-Object { $_.DisplayName -like 'WiX Installer Demo*' }
    Write-Host "`nInstalled programs:"
    foreach ($entry in $entries | Sort-Object DisplayName) {
        $shown = if ($entry.SystemComponent -eq 1) { 'hidden from Settings > Apps' } else { 'shown in Settings > Apps' }
        Write-Host "  $($entry.DisplayName) $($entry.DisplayVersion) ($shown)"
    }
}

# Runs one step, then shows file and registry changes, Apps entries and the installed app's output.
function Invoke-Step($Title, [scriptblock]$Run) {
    Write-Host "`n=== $Title ===" -ForegroundColor Cyan
    $before = Get-Snapshot
    $registryBefore = Get-RegistrySnapshot
    & $Run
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
    if (-not $NoPause) { Read-Host "`nPress Enter to continue" | Out-Null }
}

# Fails if an uninstall left files or registry keys behind.
function Assert-Clean {
    $leftovers = @($installDirs) + $registryKeys | Where-Object { Test-Path $_ }
    if ($leftovers) { throw "Left behind: $($leftovers -join ', ')" }
    Write-Host "`nClean uninstall: no files or registry keys left behind." -ForegroundColor Green
}

# Part 1: the main MSI on its own.
Invoke-Step 'Install 1.0.0' { Invoke-Msi '/i' '1.0.0' '1-install' }
Invoke-Step 'Major upgrade to 1.1.0 (full MSI)' { Invoke-Msi '/i' '1.1.0' '2-upgrade' }
Invoke-Step 'Minor upgrade to 1.1.1 (patch)' { Invoke-Patch '1.1.1' '3-patch' }
# The patch keeps the ProductCode, so 1.1.1's ProductCode is the installed product's.
Invoke-Step 'Uninstall' { Invoke-Uninstall '1.1.1' '4-uninstall' }
Assert-Clean

# Part 2: the bundle, which installs the shared MSI first, then the main one.
Invoke-Step 'Install with the bundle (two chained MSIs)' { Invoke-Bundle '/install' '5-bundle-install' }
Invoke-Step 'Uninstall the bundle' { Invoke-Bundle '/uninstall' '6-bundle-uninstall' }
Assert-Clean

# Waits for a key so the window stays open, but not when automated with Azure for CI purposes.
if (-not $NoPause -and -not $env:CI -and -not $env:TF_BUILD -and -not [Console]::IsInputRedirected) {
    Write-Host 'Demo complete. Press any key to continue...'
    $null = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown')
}
