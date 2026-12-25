# ==========================================================================================================
# LifeRP / tools/deploy.ps1
# Package the gamemode with tools/package.ps1 (gmad.exe) and publish the .gma to Steam Workshop (gmpublish.exe).
# Create:  powershell -ExecutionPolicy Bypass -File tools/deploy.ps1 -Icon path\to\icon512x512.jpg
# Update:  powershell -ExecutionPolicy Bypass -File tools/deploy.ps1 -Id 1337 -Changes "fixed something"
# ==========================================================================================================

param(
    [string]$Id,
    [string]$Icon,
    [string]$Changes
)

$ErrorActionPreference = "Stop"

# ==========================================================================================================
# Inputs
# ==========================================================================================================

$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$build = Join-Path $root "build"
$gmodRoot = Split-Path (Split-Path (Split-Path $root -Parent) -Parent) -Parent
$gmpublish = Join-Path $gmodRoot "bin\gmpublish.exe"

if (-not (Test-Path $gmpublish)) { throw "gmpublish not found: $gmpublish" }
if ($Icon -and -not (Test-Path $Icon)) { throw "Icon not found: $Icon" }
if (-not $Id -and -not $Icon) { throw "Create requires -Icon <512x512 jpg>; update requires -Id <workshop id>." }

# ==========================================================================================================
# Deploy
# ==========================================================================================================

$before = @(Get-ChildItem $build -Filter "*.gma" -File -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName)

& (Join-Path $PSScriptRoot "package.ps1")

# shortcut: package.ps1 names each build with a random suffix, so take the .gma it just created; throw instead of publishing a stale one if gmad was missing.
$created = Get-ChildItem $build -Filter "*.gma" -File | Where-Object { $_.FullName -notin $before } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $created) { throw "package.ps1 produced no new .gma (is gmad.exe present?). Nothing published." }

if ($Id) {
    $publishArgs = @("update", "-id", $Id, "-addon", $created.FullName)
    if ($Icon) { $publishArgs += @("-icon", $Icon) }
    if ($Changes) { $publishArgs += @("-changes", $Changes) }
} else {
    $publishArgs = @("create", "-icon", $Icon, "-addon", $created.FullName)
}

& $gmpublish @publishArgs
if ($LASTEXITCODE -ne 0) { throw "gmpublish failed with exit code $LASTEXITCODE." }

Write-Host "Published: $($created.FullName)"
