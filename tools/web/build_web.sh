#!/usr/bin/env bash
# Web build for kampus-link.com (Cloudflare Workers Builds). Advisor 19 Dec: the website never ships a .env file.
# - Supabase values come ONLY from build variables passed as --dart-define:
#     SUPABASE_URL       the project address
#     SUPABASE_ANON_KEY  the PUBLISHABLE key (starts with sb_publishable_). A secret key is refused.
#     KL_BRAIN_URL       optional (empty = the web app uploads no brain events)
# - pubspec.yaml lists .env as an asset (phones read it), so an EMPTY placeholder is made when the file is missing.
#   The real .env is never created here.
# - After the build, tools/web/strip_env.mjs deletes build/web/assets/.env and FAILS the build if it is still there
#   (wrangler.jsonc runs it again before every upload).
# Usage (Workers Builds "Build command"): bash tools/web/build_web.sh   (after Flutter is installed)
set -euo pipefail
: "${SUPABASE_URL:?build variable SUPABASE_URL is missing}"
: "${SUPABASE_ANON_KEY:?build variable SUPABASE_ANON_KEY is missing}"
case "$SUPABASE_ANON_KEY" in
  sb_publishable_*) ;;
  sb_secret_*) echo "REFUSED: SUPABASE_ANON_KEY is a SECRET key. Use the sb_publishable_ key." >&2; exit 1 ;;
  *) echo "REFUSED: SUPABASE_ANON_KEY must be the publishable key (sb_publishable_...)." >&2; exit 1 ;;
esac
if [ ! -f .env ]; then
  printf '# web build placeholder: the website gets its values from --dart-define\n' > .env
fi
flutter build web --release \
  --dart-define=SUPABASE_URL="$SUPABASE_URL" \
  --dart-define=SUPABASE_ANON_KEY="$SUPABASE_ANON_KEY" \
  --dart-define=KL_BRAIN_URL="${KL_BRAIN_URL:-}"
node tools/web/strip_env.mjs
