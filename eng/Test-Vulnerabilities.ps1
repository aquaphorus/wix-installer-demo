<#
.SYNOPSIS
    Fails if any project uses a NuGet package with a known vulnerability.
.DESCRIPTION
    Runs dotnet list package --vulnerable --include-transitive on every project under src, so
    packages pulled in by other packages are checked too. The advisories come from the package
    sources in use (nuget.org's comes from the GitHub Advisory Database).

    dotnet list package reports vulnerable packages but still exits with 0, so this script reads
    its JSON output and fails if anything is listed.

    Each project is checked on its own because WixInstallerDemo.slnx doesn't include every project
    (DemoApp.Patch isn't in it).
#>
$ErrorActionPreference = 'Stop'
$projects = Get-ChildItem "$PSScriptRoot\..\src\*\*.*proj" | Where-Object Extension -in '.csproj', '.wixproj'
if (-not $projects) { throw 'No projects found under src.' }
$found = @()

foreach ($project in $projects) {
    # dotnet list package reads the restore output, so restore first.
    dotnet restore $project.FullName --verbosity quiet
    if ($LASTEXITCODE -ne 0) { throw "Restore of $($project.Name) failed." }

    $json = dotnet list $project.FullName package --vulnerable --include-transitive --format json
    if ($LASTEXITCODE -ne 0) { throw "Vulnerability check of $($project.Name) failed:`n$($json -join "`n")" }
    $result = ($json -join "`n") | ConvertFrom-Json

    foreach ($framework in $result.projects.frameworks) {
        foreach ($package in @($framework.topLevelPackages) + @($framework.transitivePackages) | Where-Object { $_ }) {
            foreach ($vulnerability in $package.vulnerabilities) {
                $found += [pscustomobject]@{
                    Project  = $project.Name
                    Package  = "$($package.id) $($package.resolvedVersion)"
                    Severity = $vulnerability.severity
                    Advisory = $vulnerability.advisoryurl
                }
            }
        }
    }
}

if ($found) {
    $found | Format-Table -AutoSize | Out-Host
    throw "Found $($found.Count) known vulnerabilities in NuGet packages (listed above). Update those packages."
}
Write-Host "No known vulnerabilities in the NuGet packages of $($projects.Count) projects." -ForegroundColor Green
