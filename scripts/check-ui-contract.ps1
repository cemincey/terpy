# V3 UI contract check (V1).
# Fails on:
# - theme.id == / != in App/Features
# - Font.custom( in app code (App/ and Extensions/)
# - raw Color( / gradients in App/Features where a palette token exists.
# Legacy true-color/device/canvas uses are allowlisted by path until migrated.
# Run from repo root: .\scripts\check-ui-contract.ps1
$root = Split-Path -Parent $PSScriptRoot
$featureSwift = Get-ChildItem -Path (Join-Path $root 'App\Features') -Recurse -Filter *.swift
$appSwift = Get-ChildItem -Path (Join-Path $root 'App'), (Join-Path $root 'Extensions') -Recurse -Filter *.swift

$legacyColorAllow = @(
  'App\Features\Faceoff\FaceoffComponents.swift',
  'App\Features\Heat\HeatComponents.swift',
  'App\Features\House\ScratchOffView.swift',
  'App\Features\Lights\ColorControl.swift',
  'App\Features\Lights\LanternHero.swift',
  'App\Features\Lights\LightingShared.swift',
  'App\Features\Progression\CollectionView.swift',
  'App\Features\Progression\StickerEmblem.swift',
  'App\Features\Stats\SessionShareCard.swift',
  'App\Features\Stats\StatsCharts.swift'
) | ForEach-Object { [System.IO.Path]::GetFullPath((Join-Path $root $_)) }

$hits = @()

$hits += $featureSwift |
    Select-String -Pattern 'theme\.id\s*(==|!=)' |
    Where-Object { $_.Line -notmatch '^\s*//' -and $_.Line -notmatch 'ui-ok' }

$hits += $appSwift |
    Select-String -Pattern 'Font\.custom\(' |
    Where-Object { $_.Line -notmatch '^\s*//' -and $_.Line -notmatch 'ui-ok' }

$hits += $featureSwift |
    Select-String -Pattern '\bColor\(|\.gradient\b|LinearGradient\(|AngularGradient\(|RadialGradient\(' |
    Where-Object {
      $_.Line -notmatch '^\s*//' -and $_.Line -notmatch 'ui-ok' -and
      $legacyColorAllow -notcontains [System.IO.Path]::GetFullPath($_.Path)
    }

if ($hits.Count -gt 0) {
    $hits | ForEach-Object { Write-Host "$($_.Path):$($_.LineNumber): $($_.Line.Trim())" }
    Write-Host "$($hits.Count) UI contract violation(s). Use theme tokens or add ``// ui-ok: <reason>`` for a true exception."
    exit 1
}
Write-Host "UI contract check passed."
exit 0
