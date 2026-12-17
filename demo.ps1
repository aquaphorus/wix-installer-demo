#Requires -RunAsAdministrator
# Installs 1.0.0, upgrades to 1.1.0, then uninstalls, showing what changed each time.
param([switch]$NoPause)

$ErrorActionPreference = 'Stop'
$artifacts = "$PSScriptRoot\artifacts"
$installDir = "$env:ProgramFiles\WiX Installer Demo"

if (Test-Path 'HKLM:\Software\WixInstallerDemo') {
    throw 'The demo app is already installed. Uninstall it in Settings > Apps first.'
}

function Invoke-Msi($Action, $Version, $LogName) {
    $msi = "$artifacts\WixInstallerDemo-$Version.msi"
    if (-not (Test-Path $msi)) { throw "$msi not found. Run .\build.ps1 first." }
    $log = "$artifacts\$LogName.log"
    Write-Host "> msiexec $Action WixInstallerDemo-$Version.msi /qn /l*v $LogName.log" -ForegroundColor DarkGray
    $process = Start-Process msiexec.exe -Wait -PassThru -ArgumentList "$Action `"$msi`" /qn /norestart /l*v `"$log`""
    # 3010 means success, restart needed.
    if ($process.ExitCode -notin 0, 3010) { throw "msiexec failed with $($process.ExitCode). See $log" }
}

function Get-Snapshot {
    $files = @{}
    if (Test-Path $installDir) {
        foreach ($file in Get-ChildItem $installDir -Recurse -File) {
            $files[$file.FullName.Substring($installDir.Length + 1)] = (Get-FileHash $file.FullName).Hash
        }
    }
    $files
}

function Show-Changes($Before, $After) {
    Write-Host "`nFile changes in ${installDir}:"
    foreach ($name in @($Before.Keys) + @($After.Keys) | Sort-Object -Unique) {
        if (-not $Before.ContainsKey($name)) { Write-Host "  + added    $name" -ForegroundColor Green }
        elseif (-not $After.ContainsKey($name)) { Write-Host "  - removed  $name" -ForegroundColor Red }
        elseif ($Before[$name] -ne $After[$name]) { Write-Host "  ~ changed  $name" -ForegroundColor Yellow }
        else { Write-Host "    same     $name" }
    }
}

function Invoke-Step($Title, $Action, $Version, $LogName) {
    Write-Host "`n=== $Title ===" -ForegroundColor Cyan
    $before = Get-Snapshot
    Invoke-Msi $Action $Version $LogName
    Show-Changes $before (Get-Snapshot)

    if (Test-Path "$installDir\DemoApp.exe") {
        Write-Host "`nOutput of the installed app:"
        & "$installDir\DemoApp.exe" | ForEach-Object { "  | $_" } | Out-Host
    }
    if (-not $NoPause) { Read-Host "`nPress Enter to continue" | Out-Null }
}

Invoke-Step 'Install 1.0.0' '/i' '1.0.0' '1-install'
Invoke-Step 'Upgrade to 1.1.0' '/i' '1.1.0' '2-upgrade'
Invoke-Step 'Uninstall' '/x' '1.1.0' '3-uninstall'

$leftovers = @($installDir, 'HKLM:\Software\WixInstallerDemo') | Where-Object { Test-Path $_ }
if ($leftovers) { throw "Left behind: $($leftovers -join ', ')" }
Write-Host "`nClean uninstall: no files or registry keys left behind." -ForegroundColor Green
