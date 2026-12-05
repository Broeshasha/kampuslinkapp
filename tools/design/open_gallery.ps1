# Opens the Fhemt design gallery (mock data only, no Supabase, no login)
# in your browser. Run from any folder:
#   powershell -ExecutionPolicy Bypass -File C:\kampuslink\tools\design\open_gallery.ps1
# Close this window to stop it.
# Add -Build to rebuild first (slow: 5-15 minutes on this PC).
param([switch]$Build)

$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$site = Join-Path $repo 'build\design_gallery'
Set-Location $repo

if ($Build -or -not (Test-Path (Join-Path $site 'index.html'))) {
  Write-Host 'Building the gallery (this takes a while)...'
  flutter build web -t lib/design_gallery_main.dart --release --output build/design_gallery --no-web-resources-cdn
  if ($LASTEXITCODE -ne 0) { Write-Host 'Build failed.'; exit 1 }
}

$port = 8765
Start-Process "http://127.0.0.1:$port/?section=home&lang=ar"
Write-Host "Gallery on http://127.0.0.1:$port  (close this window to stop)"
python -m http.server $port --bind 127.0.0.1 --directory $site
