#Requires -RunAsAdministrator
# Part 1: installs 1.0.0, upgrades to 1.1.0, then uninstalls, showing what changed each time.
# Part 2: installs and uninstalls with the setup.exe bundle, which chains two MSIs.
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

# Installs (/i) or uninstalls (/x) one MSI version silently, with a verbose log.
function Invoke-Msi($Action, $Version, $LogName) {
    $msi = Get-Artifact "WixInstallerDemo-$Version.msi"
    Invoke-Installer msiexec.exe "$Action `"$msi`" /qn /norestart /l*v `"$artifacts\$LogName.log`"" `
        "msiexec $Action WixInstallerDemo-$Version.msi /qn /l*v $LogName.log"
}

# Installs or uninstalls the newest setup.exe bundle silently.
# Burn writes its own log plus one log per MSI next to it.
function Invoke-Bundle($Action, $LogName) {
    $exe = Get-ChildItem $artifacts -Filter 'WixInstallerDemo-Setup-*.exe' | Select-Object -Last 1
    if (-not $exe) { throw "No setup.exe in $artifacts. Run .\build.ps1 first." }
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

# Runs one step, then shows file changes, Apps entries and the installed app's output.
function Invoke-Step($Title, [scriptblock]$Run) {
    Write-Host "`n=== $Title ===" -ForegroundColor Cyan
    $before = Get-Snapshot
    & $Run
    Show-Changes $before (Get-Snapshot)
    Show-AppsEntries

    if (Test-Path $appExe) {
        Write-Host "`nOutput of the installed app:"
        & $appExe | ForEach-Object { "  | $_" } | Out-Host

        Write-Host "`nMessage from the VBScript custom action:"
        Write-Host "  | $((Get-ItemProperty 'HKLM:\Software\WixInstallerDemo').DemoMessage)"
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
Invoke-Step 'Upgrade to 1.1.0' { Invoke-Msi '/i' '1.1.0' '2-upgrade' }
Invoke-Step 'Uninstall' { Invoke-Msi '/x' '1.1.0' '3-uninstall' }
Assert-Clean

# Part 2: the bundle, which installs the shared MSI first, then the main one.
Invoke-Step 'Install with the bundle (two chained MSIs)' { Invoke-Bundle '/install' '4-bundle-install' }
Invoke-Step 'Uninstall the bundle' { Invoke-Bundle '/uninstall' '5-bundle-uninstall' }
Assert-Clean
