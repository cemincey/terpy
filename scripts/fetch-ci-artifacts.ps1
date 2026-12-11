# Download a CI run's artifacts to .ci\<run-id>\ for inspection on Windows.
# Requires the GitHub CLI (`gh auth login`) and a created remote.
# IPA artifacts are AES-256 encrypted (the IPA holds the unlock key and the repo is public). The passphrase is the
# IPA_PASSPHRASE Actions secret; its twin lives in %USERPROFILE%\.terpy\ipa-passphrase.txt and never enters git or chat.
# Usage:
#   .\scripts\fetch-ci-artifacts.ps1                         # latest CI run, all artifacts
#   .\scripts\fetch-ci-artifacts.ps1 -Workflow ipa.yml -Name Terpy-unsigned-ipa-encrypted
param(
    [string]$Workflow = "ci.yml",
    [string]$Name
)
$ErrorActionPreference = "Stop"

$runId = gh run list --workflow $Workflow --limit 1 --json databaseId --jq ".[0].databaseId"
if (-not $runId) { throw "No runs found for workflow '$Workflow'." }

$dest = Join-Path ".ci" $runId
New-Item -ItemType Directory -Force -Path $dest | Out-Null

if ($Name) {
    gh run download $runId --name $Name --dir $dest
} else {
    gh run download $runId --dir $dest
}

# Decrypt any *.ipa.enc next to the download (OpenSSL 3 from Git for Windows is enough).
$enc = Get-ChildItem -Path $dest -Recurse -Filter "*.ipa.enc" -ErrorAction SilentlyContinue
if ($enc) {
    $pass = Join-Path $env:USERPROFILE ".terpy\ipa-passphrase.txt"
    if (-not (Test-Path $pass)) { throw "Missing $pass (the IPA_PASSPHRASE value). Cannot decrypt." }
    $ssl = (Get-Command openssl -ErrorAction SilentlyContinue).Source
    if (-not $ssl) { $ssl = "C:\Program Files\Git\usr\bin\openssl.exe" }
    if (-not (Test-Path $ssl)) { throw "openssl not found; install Git for Windows." }
    foreach ($f in $enc) {
        $out = $f.FullName -replace '\.enc$', ''
        & $ssl enc -d -aes-256-cbc -pbkdf2 -iter 200000 -md sha256 -in $f.FullName -out $out -pass "file:$pass"
        if ($LASTEXITCODE -ne 0) { throw "Decrypt failed for $($f.Name) (wrong passphrase?)." }
        Remove-Item $f.FullName
        Write-Host "Decrypted -> $out"
    }
}
Write-Host "Artifacts for run $runId downloaded to $dest"
