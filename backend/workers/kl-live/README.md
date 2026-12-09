# kl-live - KampusLink Live (Cloudflare Worker + SQLite Durable Objects, Workers FREE plan)

Design: docs/claude/LIVE_DESIGN.md (local). Supabase side: backend/sql/68_LIVE.sql.

- Address: https://kl-live.chidafarai06.workers.dev  (`GET /live/next` answers `{"next":null}` when nothing is scheduled)
- Deploy: push to branch `feat/live-backend` touching this folder -> GitHub Actions `.github/workflows/kl-live.yml`
  (unit tests, then `wrangler deploy --config wrangler.toml`). Never by dashboard paste.
- Load test: a commit message that STARTS with `LOADTEST` also runs 300 labelled bots ("bot..." names, game id
  `test-...`, never written to Supabase) and prints the free-plan usage.
- Secrets (Cloudflare dashboard, typed by the founder): SUPABASE_SECRET_KEY (new sb_secret_ key; old name SB_SECRET still read until removed), ADMIN_TOKEN, LOADTEST_KEY.
  GitHub secrets for the load test: KL_LIVE_ADMIN_TOKEN, KL_LIVE_LOADTEST_KEY (same values).
- No cron: the weekly division rollover runs on the first request of each Algiers week (src/index.js).
- keep_vars = true: a deploy never removes values set in the dashboard.
- No KV: player cards are cached in memory (free plan = 1,000 KV writes a day).
- Local: `npm test` (14 unit tests). Local run: `wrangler dev --local` with a `.dev.vars` file (never committed).
