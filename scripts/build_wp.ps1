# Builds the two LoliSnatcher WP variants (profile = optimised, same app id + signing as debug):
#   build\wp\LoliSnatcherWP-ai.apk    live wallpaper + optional AI filter (bundles ONNX Runtime, arm64)
#   build\wp\LoliSnatcherWP-lite.apk  live wallpaper only, no AI code or engine
# Both use the app id com.noaisu.loliSnatcher.wallpaper, so installing one over the other keeps your data.
#
# usage: powershell -File scripts\build_wp.ps1 [-Only ai|lite]
param([ValidateSet('ai', 'lite', 'both')] [string]$Only = 'both')

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$flutter = if ($env:FLUTTER) { $env:FLUTTER } else { 'flutter' }
$out = Join-Path $root 'build\wp'
New-Item -ItemType Directory -Force $out | Out-Null

$variants = if ($Only -eq 'both') { @('lite', 'ai') } else { @($Only) }
foreach ($v in $variants) {
    $ai = if ($v -eq 'ai') { 'true' } else { 'false' }
    Write-Host "=== building $v (LS_AI=$ai)"
    Push-Location $root
    try {
        & $flutter build apk --profile "--dart-define=LS_AI=$ai"
        if ($LASTEXITCODE -ne 0) { throw "flutter build failed for $v" }
    } finally {
        Pop-Location
    }
    $apk = Join-Path $out "LoliSnatcherWP-$v.apk"
    Copy-Item (Join-Path $root 'build\app\outputs\flutter-apk\app-profile.apk') $apk -Force
    Write-Host ("=== {0}: {1:N1} MB" -f $apk, ((Get-Item $apk).Length / 1MB))
}
