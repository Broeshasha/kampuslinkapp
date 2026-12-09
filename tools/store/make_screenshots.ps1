# Regenerates ALL Google Play pictures from the real app screens (Windows PowerShell).
#   powershell -ExecutionPolicy Bypass -File tools\store\make_screenshots.ps1
# Writes store\play\screenshots\{ar,fr,en}\*.png (8 each, 1080x1920) and store\play\feature_graphic\*.png
# (3, 1024x500), then removes the alpha channel and checks the sizes. Takes about 5 minutes.
# The feature graphic draws the Fhemt mark from lib\ui\fhemt\fhemt_logo.dart (same drawing as the app icon).

$ErrorActionPreference = 'Stop'
$root = Resolve-Path (Join-Path $PSScriptRoot '..\..')
Set-Location $root

# the app lists .env as an asset: an empty one is enough for the tests (never committed)
if (-not (Test-Path '.env')) { New-Item -ItemType File '.env' | Out-Null }

# old pictures go first (file names change when the screens change)
Remove-Item -Recurse -Force 'build\store_raw', 'store\play\screenshots', 'store\play\feature_graphic' -ErrorAction SilentlyContinue
flutter test test_store/store_screens_test.dart --update-goldens
if ($LASTEXITCODE -ne 0) { throw 'flutter test failed' }

python tools/store/finish_images.py
if ($LASTEXITCODE -ne 0) { throw 'picture check failed' }

python tools/store/count_listing.py
if ($LASTEXITCODE -ne 0) { throw 'listing text too long' }
