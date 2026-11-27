# v2 R1 check: padding and stack spacing in feature views and components come from the spacing
# scale (`Space.xs/s/m/l/xl/xxl`) or `theme.space` roles, never a bare number, the same way colours
# come from the palette. A line that needs a real exception ends with `// space-ok: <reason>`
# (fixed geometry such as a dial ring). `.padding(0)` and `spacing: 0` are allowed.
# Run from the repo root:  .\scripts\check-spacing.ps1   (exit 1 = a literal was found)
$root = Split-Path -Parent $PSScriptRoot
$dirs = 'App\Features', 'App\Components', 'App\Background' | ForEach-Object { Join-Path $root $_ }
$num = '[1-9]\d*(\.\d+)?'
$patterns = @(
    "\.padding\(\s*$num\s*\)",
    "\.padding\(\s*(\.[A-Za-z]+|\[[^\]]*\])\s*,\s*$num\s*\)",
    "\bspacing:\s*$num\b",
    "TCard\(padding:\s*$num",
    "\.padding\([^)]*\?\s*$num\s*:",
    "\.padding\([^)]*\b[A-Za-z]+\s*[+\-]\s*$num\s*\)"
)
$hits = Get-ChildItem -Path $dirs -Recurse -Filter *.swift |
    Select-String -Pattern $patterns |
    Where-Object { $_.Line -notmatch '^\s*//' -and $_.Line -notmatch 'space-ok' }
if ($hits) {
    $hits | ForEach-Object { Write-Host "$($_.Path):$($_.LineNumber): $($_.Line.Trim())" }
    Write-Host "$(@($hits).Count) spacing literal(s). Use Space.* or theme.space.* (App/Theme/Theme.swift, Extensions/Shared/Space.swift)."
    exit 1
}
Write-Host "Spacing check passed: no bare padding or spacing numbers in App/Features, Components or Background."
exit 0
