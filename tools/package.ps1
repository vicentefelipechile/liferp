# ==========================================================================================================
# LifeRP / tools/package.ps1
# Build an allowlisted gamemode addon without local data or credentials.
# ==========================================================================================================

$ErrorActionPreference = "Stop"

# ==========================================================================================================
# Inputs
# ==========================================================================================================

$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$source = Join-Path $root "gamemodes\liferp"
$build = Join-Path $root "build"
# shortcut: builds are kept to avoid deleting user artifacts; prune build/ manually when it grows.
$name = "liferp-" + [guid]::NewGuid().ToString("N").Substring(0, 8)
$package = Join-Path $build $name
$gamemode = Join-Path $package "gamemodes\liferp"

if (-not (Test-Path (Join-Path $source "liferp.txt"))) {
    throw "Missing LifeRP gamemode descriptor."
}

# ==========================================================================================================
# Package
# ==========================================================================================================

New-Item -ItemType Directory -Path $gamemode -Force | Out-Null
Copy-Item (Join-Path $source "liferp.txt") $gamemode
if (Test-Path (Join-Path $source "icon24.png")) {
    Copy-Item (Join-Path $source "icon24.png") $gamemode
}

foreach ($folder in @("gamemode", "entities")) {
    $from = Join-Path $source $folder
    if (-not (Test-Path $from)) { throw "Missing gamemode folder: $folder" }
    Get-ChildItem $from -Recurse -File -Filter "*.lua" | ForEach-Object {
        $relative = $_.FullName.Substring($source.Length + 1)
        $target = Join-Path $gamemode $relative
        New-Item -ItemType Directory -Path (Split-Path $target) -Force | Out-Null
        Copy-Item $_.FullName $target
    }
}

$metadata = @{ title = "LifeRP"; type = "gamemode"; tags = @("roleplay") }
[System.IO.File]::WriteAllText((Join-Path $package "addon.json"),
    ($metadata | ConvertTo-Json -Compress), [System.Text.UTF8Encoding]::new($false))

$gmodRoot = Split-Path (Split-Path (Split-Path $root -Parent) -Parent) -Parent
$gmad = Join-Path $gmodRoot "bin\gmad.exe"
if (Test-Path $gmad) {
    $archive = Join-Path $build ($name + ".gma")
    & $gmad create -folder $package -out $archive
    if ($LASTEXITCODE -ne 0) { throw "gmad failed with exit code $LASTEXITCODE." }
    Write-Host "Archive: $archive"
} else {
    Write-Host "gmad not found; packaged folder only."
}

Write-Host "Addon: $package"
