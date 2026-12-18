# ==========================================================================================================
# LifeRP / tools/test.ps1
# Run non-engine checks with Python 3 and the development-only lupa package.
# ==========================================================================================================

$ErrorActionPreference = "Stop"
& python (Join-Path $PSScriptRoot "test.py")
if ($LASTEXITCODE -ne 0) { throw "LifeRP checks failed with exit code $LASTEXITCODE." }
& python (Join-Path $PSScriptRoot "test_storage.py")
if ($LASTEXITCODE -ne 0) { throw "LifeRP storage failure checks failed with exit code $LASTEXITCODE." }
& python (Join-Path $PSScriptRoot "test_backup.py")
if ($LASTEXITCODE -ne 0) { throw "LifeRP backup checks failed with exit code $LASTEXITCODE." }
