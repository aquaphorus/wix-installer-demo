<#
.SYNOPSIS
    Signs files with an Authenticode code-signing certificate from the Windows certificate store.
.DESCRIPTION
    Called by the signing targets in Directory.Build.targets during the build. Works for .exe, .dll,
    .msi, .msp and .cab files, using Set-AuthenticodeSignature, so signtool.exe is not needed.
    Fails if the certificate isn't found or if a file doesn't end up signed by it.
.PARAMETER Files
    The files to sign, separated by semicolons (how MSBuild passes an item list).
.PARAMETER Thumbprint
    The certificate's thumbprint. It must be in CurrentUser\My or LocalMachine\My with its private key.
.PARAMETER TimestampUrl
    Optional RFC 3161 timestamp server. A timestamp keeps the signature valid after the certificate
    expires. Use one for real releases; the demo's test certificate doesn't need it.
#>
param(
    [Parameter(Mandatory)][string]$Files,
    [Parameter(Mandatory)][string]$Thumbprint,
    [string]$TimestampUrl
)
$ErrorActionPreference = 'Stop'

$Thumbprint = $Thumbprint -replace '\s', ''
$cert = Get-ChildItem Cert:\CurrentUser\My, Cert:\LocalMachine\My |
    Where-Object { $_.Thumbprint -eq $Thumbprint -and $_.HasPrivateKey } |
    Select-Object -First 1
if (-not $cert) { throw "No certificate with thumbprint $Thumbprint and a private key in CurrentUser\My or LocalMachine\My." }

foreach ($file in $Files -split ';' | Where-Object { $_.Trim() }) {
    $file = $file.Trim()
    if (-not (Test-Path $file)) { throw "File to sign not found: $file" }

    $arguments = @{ FilePath = $file; Certificate = $cert; HashAlgorithm = 'SHA256' }
    if ($TimestampUrl) { $arguments.TimestampServer = $TimestampUrl }
    $null = Set-AuthenticodeSignature @arguments

    # A self-signed test certificate reports an untrusted root here unless it has been trusted on this
    # machine, so check that the file is signed by this certificate rather than that the chain is trusted.
    # eng\Test-Signatures.ps1 checks trust after the build.
    $signature = Get-AuthenticodeSignature $file
    if ($signature.SignerCertificate.Thumbprint -ne $cert.Thumbprint) {
        throw "Signing $file failed: $($signature.StatusMessage)"
    }
    Write-Host "Signed $file"
}
