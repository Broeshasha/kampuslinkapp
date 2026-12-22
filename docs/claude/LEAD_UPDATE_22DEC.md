# Update for the lead engineer: Eagle Eye + marketing agent (22 Dec 2026)

## In one line
- **Eagle Eye:** the database is LIVE on production. The app screens are built and wait for build +21.
- **Marketing agent:** MERGED and active. The first real run waits for the founder to press "Run workflow".

## Eagle Eye (branch feat/phase2-design, NOT on main)
- **Production SQL, all run by the founder on 21 Dec:**
  - 184/185 (5/5)
  - 186 (ready) + 187 (ALL 12 PASSED)
  - 188/189 (10/10)
  - 190/190_TEST (3/3)
  - 192, the read-only check: OK
- **Advisor review v2, all fixed before the run:**
  - notif_planner can be set to "shadow".
  - Reports are content only: `content_reports`, fixed reasons, the typed note never read. **v1 had read `public.reports` (reports about people) by mistake; caught before it ran.**
  - The journey functions are service_role only.
  - 190 caps app_seen before the int cast.
- **187 failed once on production.** The live `content_reports` CHECK refuses a typed reason. I fixed T12 (commit e02579e), and the local shim now has the live CHECK rules.
- **Live delete_my_account** = the 19 Dec version (Store lines removed). md5 != 03 is expected. It still deletes the profile, and `kl_app_seen` goes with it (cascade proven).
- **App:**
  - /founder/god (tiles, growth, learning, content, notifications, features, system, switches with a YES sheet + audit).
  - /founder/god/journey (public ticks, milestones, decision log).
  - Usage counters ship in +21.
  - Tests: Eagle Eye 37/37, screenshots 11/11, older touched tests 125/125, analyze clean.
- **Daily job:** `god_daily.yml` (02:50 UTC) runs only from main, so it starts after the next main merge.
- **Docs:** EAGLE_EYE_GUIDE.md (runbook), GOD_MODE_REPORT.md, ADVISOR_BUNDLE_GOD_MODE_V2.md, PLAY_DATA_SAFETY_21.md, GOD_MODE_AND_MARKETING_REPORT.md (all founder steps).

## Marketing agent (MERGED 22 Dec)
- **Merges:**
  - kampus-site PR #4 (blog foundation), merge `17313f2`: https://github.com/Broeshasha/kampus-site/pull/4
  - kampuslinkapp PR #5 (agent), merge `b0cd29f`: https://github.com/Broeshasha/kampuslinkapp/pull/5
  - Only marketing files were in it; nothing from feat/phase2-design.
- **Checks after the merge:**
  - kampus-link.com/version.json still says 1.4.1 (build 16). The Cloudflare rebuild was OK.
  - site.kampus-link.com/blog/ loads.
  - /packs/, /tools/ and /.assetsignore give 404. The "Drafts never public" CI check is green, including its check of the live site.
- **Secrets set by the founder:** GEMINI_API_KEY, KAMPUS_SITE_TOKEN. The journey calls use the existing SUPABASE_SECRET_KEY; JOURNEY_KEY comes later (step E).
- **Playbook** (founder text) is in `docs/marketing/PLAYBOOK.md`. The checker has 5 new rules: prizes/rewards, countdowns, the founder's face, #إشهار on sponsored posts, "in the style of the bac". 80 tests pass.
- **Competitors:** the advisor's 11 names, with Arabic spellings, are blocked. «الجاد» also means "serious", so it is flagged and redrafted once.
- **Schedule:** Monday 07:00 Algiers (retries 11:00 and 15:00). The decision-button collection runs Monday 18:30 and Tuesday 09:00 and 19:00.

## Open items
1. **First real run:** the founder presses Actions > "Marketing weekly pack" > Run workflow (main, boxes unticked). The marketing session reads the log and fixes it if it fails.
2. **Build order:** +20 goes to production first. Do NOT build +21 before that.
3. **Before +21 goes to Play:**
   - Merge the privacy draft (kampus-site PR #5, NOT merged): https://github.com/Broeshasha/kampus-site/pull/5
   - Update Play Data safety from PLAY_DATA_SAFETY_21.md.
4. **After the +21 phone test passes:** merge feat/phase2-design into main. This starts Eagle Eye on the web and the nightly job.
5. **Journey:** the founder types the key + chat id in Eagle Eye, ticks the public numbers, switches it on, and adds JOURNEY_KEY in GitHub.
6. **Small fix for later:** kampus-site's Cloudflare preview build fails on every PR branch. Main deploys fine.
7. **Phase 2 (not started):** a marketing card in Eagle Eye, a weekly "3 decisions" summary, and a public investor page.
