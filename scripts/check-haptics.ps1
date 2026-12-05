# N1 U3 / R10 close-out check: feedback may only be produced in the one place.
#
# 1. Haptic generators may only be created in App/Components/Haptics.swift, so the owner's
#    Haptics setting (Off / Subtle / Full) is honoured everywhere.
# 2. Raw `Haptics.*` calls may only exist in App/Components/Haptics.swift (the service),
#    App/Components/FeedbackCenter.swift (the event → plan applier) and
#    App/Features/Moments/MomentFeedback.swift (the theme's celebration layer).
#    Every other screen and store must send a `FeedbackEvent` through `FeedbackCenter`.
#
# Run from the repo root:  .\scripts\check-haptics.ps1   (exit 1 = a direct call was found)
$root = Split-Path -Parent $PSScriptRoot
$swift = Get-ChildItem -Path (Join-Path $root 'App'), (Join-Path $root 'Extensions') -Recurse -Filter *.swift

$generators = $swift |
    Where-Object { -not ($_.Name -eq 'Haptics.swift' -and $_.Directory.Name -eq 'Components') } |
    Select-String -Pattern 'UI(Impact|Notification|Selection)FeedbackGenerator\(' |
    Where-Object { $_.Line -notmatch '^\s*//' }

$allowed = @(
    (Join-Path $root 'App\Components\Haptics.swift'),
    (Join-Path $root 'App\Components\FeedbackCenter.swift'),
    (Join-Path $root 'App\Features\Moments\MomentFeedback.swift')
) | ForEach-Object { [System.IO.Path]::GetFullPath($_) }

$raw = $swift |
    Select-String -Pattern 'Haptics\.(selection|tick|impact|notify|play)\(' |
    Where-Object { $_.Line -notmatch '^\s*//' } |
    Where-Object { $allowed -notcontains [System.IO.Path]::GetFullPath($_.Path) }

$hits = @($generators) + @($raw)
if ($hits.Count -gt 0) {
    $hits | ForEach-Object { Write-Host "$($_.Path):$($_.LineNumber): $($_.Line.Trim())" }
    Write-Host "Direct haptic calls found. Send a FeedbackEvent through App/Components/FeedbackCenter.swift."
    exit 1
}
Write-Host "Haptics check passed: every haptic goes through FeedbackCenter (or the theme moment layer)."
exit 0
