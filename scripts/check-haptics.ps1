# N1 U3 close-out check: haptic generators may only be created in App/Components/Haptics.swift,
# so the owner's Haptics setting (Off / Subtle / Full) is honoured everywhere.
# Run from the repo root:  .\scripts\check-haptics.ps1   (exit 1 = a direct generator call was found)
$root = Split-Path -Parent $PSScriptRoot
$hits = Get-ChildItem -Path (Join-Path $root 'App'), (Join-Path $root 'Extensions') -Recurse -Filter *.swift |
    Where-Object { -not ($_.Name -eq 'Haptics.swift' -and $_.Directory.Name -eq 'Components') } |
    Select-String -Pattern 'UI(Impact|Notification|Selection)FeedbackGenerator\(' |
    Where-Object { $_.Line -notmatch '^\s*//' }
if ($hits) {
    $hits | ForEach-Object { Write-Host "$($_.Path):$($_.LineNumber): $($_.Line.Trim())" }
    Write-Host "Direct haptic generator calls found. Route them through Haptics (App/Components/Haptics.swift)."
    exit 1
}
Write-Host "Haptics check passed: every haptic goes through App/Components/Haptics.swift."
exit 0
