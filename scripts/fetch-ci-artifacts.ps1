# Download a CI run's artifacts to .ci\<run-id>\ for inspection on Windows.
# Requires the GitHub CLI (`gh auth login`) and a created remote.
# Usage:
#   .\scripts\fetch-ci-artifacts.ps1                         # latest CI run, all artifacts
#   .\scripts\fetch-ci-artifacts.ps1 -Workflow ipa.yml -Name Terpy-unsigned-ipa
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
Write-Host "Artifacts for run $runId downloaded to $dest"
