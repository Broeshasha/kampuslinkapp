#!/usr/bin/env sh
# Regenerates ALL Google Play pictures from the real app screens (Git Bash / Linux / macOS).
#   sh tools/store/make_screenshots.sh
# Same steps as make_screenshots.ps1.
set -e
cd "$(dirname "$0")/../.."
[ -f .env ] || : > .env
# old pictures go first (file names change when the screens change)
rm -rf build/store_raw store/play/screenshots store/play/feature_graphic
flutter test test_store/store_screens_test.dart --update-goldens
python tools/store/finish_images.py
python tools/store/count_listing.py
