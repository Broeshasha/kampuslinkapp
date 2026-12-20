# Report for the lead engineer: 20 Dec 2026, evening

Follows REPORT_FOR_LEAD_20DEC.md (morning). Branch `feat/phase2-design`, pushed (head 62dc293 + this file).
Everything the advisor approved in "ALL APPROVED, 20 Dec" (items 1-5) is DONE. Item 6 (the ONE build) waits for
the founder's "build".

---

## 1. What changed on production today

| What | Who | Result |
|---|---|---|
| SQL 175 + 176 (brain notif stats for the bandit) | founder | `job_can_call` true, `students_can_call` false, ready; TEST: ALL 4 PASSED (rolled back on purpose) |
| SQL 181 + 182 (alert release; approved exception to "no row deletes") | founder | `release_fn` true, `students_blocked` true, ready; TEST: ALL 4 PASSED |
| kl-push deploy (fixes 3B/4/5/6 9611e00 + brain hint minute earlier 5d4a16c) | founder (git branch check = feat/phase2-design) | Version **b7a9b5bd** (previous 98c6a2a4). Crons `*/5 * * * *` + `10 23 * * *`. /health 200 |
| kampus-site PR #2 (legal pages: no chat, no AI translation, no Kampus Store) | Claude, founder yes | merged (bb91e41). Live /privacy checked: only "stored" remains, no chat/translation/store |
| kampuslinkapp PR #4 (autopilot fix 1+2 + heartbeat reader) | Claude, founder yes | merged to main |
| kampuslinkapp PR #3 (brain_nightly.yml on main + upload guard) | Claude, after fix pushed (828925d) and checks green | merged to main |
| Brain nightly dry run on main (`gh workflow run`, dry_run=true) | Claude | run 50648308188 green: "Brain night 2026-12-20 (DRY RUN: nothing written): 4 shadow, 0 live, 0 undone, 0 off", numbers only, upload step **SKIPPED**, alert step skipped |
| CDN `v2/video/config.json` = `{"videos":"off"}` | founder (NOTIF_RUNBOOK A7b) | checked: 200, body `{"videos":"off"}` |

Merge notes (founder decided to merge despite 2 red checks):
- kampus-site PR #2: the branch-preview build failed (same as PR #1). The **main** build after the merge = success.
- PR #4: the Flutter "test" check was red on 2 OLD date tests that already fail on main (night_battle "reminder
  choice", home_build15 "lobby path"). PR #4 did not touch them. They are fixed on feat/phase2-design only, so main
  stays red on them until the branch is merged after the phone test.
- No force-push, no branch deleted, nothing else on main.

Autopilot after the merge: `autopilot_check.yml` scheduled run 20 Dec 17:59 UTC = **success** (the 13:59/14:00
runs before the merge failed, as known). Telegram daily posts: green every 15 min.

## 2. Videos: OFF for launch (founder 20 Dec)

Reason: the Arabic reader says the pronunciation in the videos is off.
- The video code stays in the app. **No catalog is published**: `v2/video/<module>.json` = 404 (checked).
  TEST1 was never uploaded to production paths.
- **Bug found and fixed (ecfde0b):** on a fresh install the switch starts "on" (never read), and the catalog
  reads started BEFORE the first switch read came back, so 3 catalog requests (404) went out even with config
  "off". Now `VideoSwitch.firstCheck` completes after the first read, and `VideoLibraryController` waits for it;
  if the switch is off, no catalog is read. Result with "off": the only video network call = config.json
  (every 6 h, retry 30 min).
- **New test** `test/video/video_off_test.dart` (4 tests; config "off" and config missing, no catalog):
  no tile on Home (`HomeVideoCard`), Study chapter (`ChapterVideoCard`), brain session (`WatchWhyButton`);
  Reels tab = `ReelsPage` swipe cards (no `VideoFeedView`, no "cards" chip); the player factory is never called;
  no .mp4/.vtt reads; with "off" the read list is exactly `[v2/video/config.json]`.
- The build must NOT use `--dart-define=FHEMT_VIDEO_PATH` (default `v2/video` = nothing there).
- To turn videos on later: catalogs from the factory (after a new Arabic voice check) + config "on" (A7b).

## 3. Tests

- Full suite (`flutter test -j 1`): **1432 pass, 1 skipped, 1 fail** -> docs/claude/FULL_SUITE_20DEC.log.
  The fail = old `test/onboarding_test.dart` "sign-in link ... Back returns" (local checkout only, NAV_V2.md).
- Video + Reels tests: 64 pass. Brain Python: 96 pass (86127e4). kl-push node: 98 pass + notif_day_sim OK.

## 4. Privacy: "Learning activity" (advisor item 4)

Draft for the advisor: docs/claude/PRIVACY_LEARNING_ACTIVITY_DRAFT.md (no PR yet). Covers answers, right/wrong,
time, hints, lessons opened, videos watched, study plan; only to personalise studying; anonymous id; detailed
records deleted after 60 days; never sold, no ads; reminder settings. Every sentence is mapped to the code.
Also flags 2 lines on the live page that are now out of date: the "XP shop" mentions (XP Shop removed in the next
build) and "Reminders are scheduled on your phone" (kl-push now sends some from the server).
Needed before PRODUCTION, not for testers.

## 5. Where things stand

| Area | State |
|---|---|
| Brain | mode testers; home_ranker off; notif_planner rules_v1; 4 models shadow; nightly job on main, scheduled 02:10 runs are DRY until repo variable `BRAIN_NIGHTLY_LIVE` = 'true' |
| kl-push | b7a9b5bd live with fixes 3B/4/5/6 + brain minute earlier (only in brain_v1 mode) |
| Autopilot | check green after the merge; alerts released by SQL 181 |
| Website | kampus-link.com = Fhemt web app (main); site.kampus-link.com legal pages clean |
| Videos | OFF (config off, no catalog), code shipped dark |
| App | everything on feat/phase2-design; main gets it only after the founder's phone test |

## 6. What is left

1. **The ONE test build** (brain + Content V2 + new nav + XP Shop removed + videos off). Only when the founder
   says "build". versionCode after the last one (+18 was used; check Play Console). No FHEMT_VIDEO_PATH.
2. Founder phone test of that build, then the branch to main (that also fixes the 2 old red tests on main).
3. Advisor OK on the privacy text -> small kampus-site PR (+ the 2 out-of-date lines if the advisor agrees).
4. Then, separately: `BRAIN_NIGHTLY_LIVE` = 'true' only with the advisor's yes (calibration stays blocked by the
   hard rule until there are enough answers).
5. Open follow-ups: PR #2 (.env on web) waits for the founder's Workers Builds command + variables; home_daily5
   goldens after the phone check; local onboarding test; `npx wrangler login` on the laptop also lets Claude read
   the cron-slot count (3 should be free).
