<#
.SYNOPSIS
    Creates a self-signed code-signing certificate for test builds and prints its thumbprint.
.DESCRIPTION
    The certificate goes in CurrentUser\My and expires after 30 days. It is for this demo only:
    Windows doesn't trust it, so SmartScreen and UAC still show the publisher as unverified.
    A real release is signed with a certificate from a trusted certificate authority, kept in a
    secret store or an HSM, never in the repo.

    If a matching test certificate already exists and has more than a day left, it is reused.

    In a pipeline the thumbprint is also handed to later steps as SIGNING_CERT_THUMBPRINT:
    in Azure Pipelines through a pipeline variable, in GitHub Actions through GITHUB_ENV.
.PARAMETER Trust
    Also adds the certificate to LocalMachine\Root and LocalMachine\TrustedPublisher, so signatures
    verify as fully trusted. Needs administrator rights. Meant for throwaway build agents: on your
    own machine, remove it afterwards with -Remove.
.PARAMETER Remove
    Deletes the test certificate from every store this script adds it to.
.EXAMPLE
    $thumbprint = .\eng\New-TestSigningCertificate.ps1
    .\build.ps1 -SigningCertThumbprint $thumbprint
#>
param(
    [switch]$Trust,
    [switch]$Remove
)
$ErrorActionPreference = 'Stop'
$subject = 'CN=WiX Installer Demo Test Signing'
$trustStores = 'Cert:\LocalMachine\Root', 'Cert:\LocalMachine\TrustedPublisher'

if ($Remove) {
    foreach ($store in @('Cert:\CurrentUser\My') + $trustStores) {
        Get-ChildItem $store -ErrorAction SilentlyContinue | Where-Object Subject -eq $subject | ForEach-Object {
            Remove-Item $_.PSPath
            Write-Host "Removed test certificate $($_.Thumbprint) from $store"
        }
    }
    return
}

$cert = Get-ChildItem Cert:\CurrentUser\My |
    Where-Object { $_.Subject -eq $subject -and $_.HasPrivateKey -and $_.NotAfter -gt (Get-Date).AddDays(1) } |
    Sort-Object NotAfter -Descending | Select-Object -First 1
if (-not $cert) {
    $cert = New-SelfSignedCertificate -Type CodeSigningCert -Subject $subject `
        -CertStoreLocation Cert:\CurrentUser\My -KeyAlgorithm RSA -KeyLength 3072 -HashAlgorithm SHA256 `
        -NotAfter (Get-Date).AddDays(30)
    Write-Host "Created test certificate $($cert.Thumbprint), valid until $($cert.NotAfter.ToString('yyyy-MM-dd'))" -ForegroundColor Green
}
else {
    Write-Host "Reusing test certificate $($cert.Thumbprint), valid until $($cert.NotAfter.ToString('yyyy-MM-dd'))"
}

if ($Trust) {
    # Only the public certificate goes into the trust stores, never the private key.
    $publicCert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2 (, $cert.RawData)
    foreach ($storePath in $trustStores) {
        $store = Get-Item $storePath
        $store.Open('ReadWrite')
        try { $store.Add($publicCert) } finally { $store.Close() }
        Write-Host "Trusted the test certificate in $storePath"
    }
}

if ($env:TF_BUILD) { Write-Host "##vso[task.setvariable variable=SIGNING_CERT_THUMBPRINT]$($cert.Thumbprint)" }
# Written without a byte order mark: Windows PowerShell's Out-File -Encoding utf8 adds one, which breaks GITHUB_ENV.
if ($env:GITHUB_ENV) { [IO.File]::AppendAllText($env:GITHUB_ENV, "SIGNING_CERT_THUMBPRINT=$($cert.Thumbprint)`n") }

$cert.Thumbprint
