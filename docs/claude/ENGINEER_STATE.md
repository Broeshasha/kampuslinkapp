# ENGINEER_STATE - 27 Nov 2026 (Claude Code, lead engineer). Read this first.

The previous file of this name was missing from the repo. The newest older copy is `Downloads\engineer state.txt`
(14 Nov). This file restarts it.

## 25 Dec 2026 evening: lesson mistakes, SQL 231/232, GE imported, slim clip manifest (see STATE.md, LESSON_FIXES_25DEC.md)

## 25 Dec 2026: social SQL part 1 live, server photo checks decided (see STATE.md, PLAN_22.md)
- SQL 200-203 ran, social kl-push deployed, app PR 14 + site PR 9 merged. Nothing visible for students, no phone test for this step.

## 24 Dec 2026: stability hotfix (see STATE.md and HOTFIX_REPORT_24DEC.md)
- Branch hotfix/1.4.1-21 from +20. Fixed: start-up push crash, incomplete shared copy, slow Firebase, closed pages, full
  storage, dead Back buttons, links, channel feed stutter. Phone test: step 8 of the report. Not built, not deployed.
- Evening: added the reminder sheet after a win + Home card and the Telegram sheet (SQL 197/198 ran). 1.4.1+21 BUILT 22:52
  (88bb98e), kl-push deployed 21:21. Phone test and Play steps: RELEASE_1.4.1_21.md. Not uploaded yet.

## Now: PHASE 1 (PHASE1_PROMPT.txt), Step 1 AUDIT - report written, waiting for the founder
- Report: docs/claude/STATUS_PHASE1.md. Read-only SQL for the founder: docs/claude/AUDIT_PHASE1.sql.
- Nothing changed in app / database / Cloudflare.
- Supabase audit DONE 27 Nov (all SQL 46-64 applied; 44/222 students have a token; push_batch picked 84 pushes
  in 7 days = kl-push cron runs).
- Cloudflare audit BLOCKED: node.exe cannot connect to Cloudflare or npm on this PC (also in the founder's own
  terminal) -> wrangler cannot log in. Likely 360 Total Security. Founder to allow node.exe, then
  `wrangler login` + `docs/claude/audit_cf.ps1` (read only; writes audit_cf.log = may hold the account email,
  never commit it).
- 27 Nov later: founder logged in with `wrangler login` in HIS OWN PowerShell window (works there). Node in the
  Claude app shells (sandbox and terminal panel) still times out to Cloudflare -> wrangler commands must be run
  by the founder in his own window. audit_cf.ps1 no longer runs whoami (email) and tails one kl-push cron (16 min).
- Founder: Cloudflare = FREE plan. Build +14 unknown; do not build now.
- Cloudflare audit DONE (audit_cf.log, do not commit): kl-push exists, cron */15 Ok, no errors; kl-live absent;
  R2 only kampuslink-uploads; no KV, no D1. Node -> Cloudflare is flaky on this PC (some calls "fetch failed").
- STEP 1 COMPLETE. Waiting for the founder's go for Step 2 (plan at the end of STATUS_PHASE1.md).
- Cloudflare agent setup (developers.cloudflare.com/agent-setup): Cloudflare skills (wrangler, durable-objects,
  workers-best-practices...) are already available in this Claude session; `claude` CLI is not installed, so the
  plugin commands were not run. Optional `cf` CLI not installed (npm blocked; project uses wrangler anyway).

## Facts found
- Play 1.4.0+13 = main cb61b1d (16 Nov). feat/push = main + 10 LOCAL-ONLY commits (not pushed), never phone-tested.
- Push: phone token only when reminders ON; push_batch only for students inactive 1/3/6/13 days; kl-push has no
  wrangler.toml / cron in repo and hides errors; INVALID_ARGUMENT deletes tokens (risk).
- Live worker only in Downloads\kl-live-wip.zip.
- Local Postgres 18 runs on the PC but needs a password (ask the founder to type it into a prompt, never in chat).

## STEP 2 FIX PUSH (started 27 Nov, branch fix/push-test from feat/push, NOT pushed)
- Commit f5e716c (server): SQL 66 kl_push_testers / kl_push_test_log / push_test_targets (service_role only),
  rollback without DROP, test 67 (7 checks, rolls back), local runner backend/sql/local_test/run_66.ps1.
  kl-push: POST /test (student JWT, checked with /auth/v1/user) + POST /admin-test (x-admin-token = ADMIN_TOKEN);
  token deleted only on 404/UNREGISTERED/"registration token"; cron throws on errors; wrangler.toml
  (keep_vars, */15 cron, observability). 4 unit tests pass (npm test in the worker folder).
  Founder scripts: tools/push/push_setup.ps1 (deploy + ADMIN_TOKEN), tools/push/push_test.ps1 -Url ...
- App (not committed yet): token also for "never chose + permission on"; test push shown while app open;
  Profile > long press on version = test push (pushTestUrl placeholder REPLACE_SUBDOMAIN until deploy).
  App part needs a build to reach the phone -> founder said no build now: prove with the PC script first.
- 29 Nov: founder ran SQL 66 + 67 on PRODUCTION: "67 ALL 7 PASSED (rolled back)". Local test NOT done (local
  postgres password lost) -> fix the local Postgres login later (house rule 4). Founder thinks his phone has no
  token -> docs/claude/CHECK_MY_PUSH.sql (read only, by his email). Steps 3-5 (tester row, deploy, PC test) open.
- 29 Nov CHECK_MY_PUSH: founder = tester (step 3 done), 0 tokens, server reminders ON, 2 comeback pushes logged
  (so he HAD a token before; it was removed: app unregister when local reminders OFF, sign-out, or dead-token
  cleanup). Last active 26 Nov.
- 29 Nov: founder finds PowerShell too hard -> NO-POWERSHELL path: SQL 69 (push_test_now in the SQL editor,
  cron picks it up, result in kl_push_test_requests.result) + test 70; worker deployed by pasting worker.js into
  the Cloudflare dashboard (Edit code). Commits 0973417 (SQL 69 + worker), 5b3a862 (app). Worker tests 6/6.
- LOCAL SQL TESTS: Claude's own throw-away Postgres (initdb, trust, port 5499, data in the session scratchpad;
  re-create with initdb + pg_ctl if gone). 66/69 twice, 67 = 7/7, 70 = 6/6, rollbacks OK. No founder password needed.
- 29 Nov 20:10 UTC: PUSH PROVEN. Founder deployed worker.js by dashboard paste, ran SQL 69 + test 70 on
  production (6/6), re-armed his token (reminders OFF/ON + Home), push_test_now() -> "sent 1, failed 0, removed 0".
  STEP 2 DONE for the server. App part (button, wider token rule) waits for the next build.
- 29 Nov: feat/push (9293342) and fix/push-test (5b3a862) pushed to GitHub as backup (founder OK). main untouched
  (cb61b1d). No PR, no merge. docs/claude/, CLAUDE.md, PHASE1_PROMPT.txt still NOT committed (repo is public).
## 29 Nov - FOUNDER DECISIONS A/B/C/D (approved Phase 1 report)
- A: backup confirmed (feat/push 9293342, fix/push-test 5b3a862 = GitHub).
- D: keep max 2 pushes a day; no new push types yet.
- B (Live backend, free plan, NO app UI, deploy from the repo): branch feat/live-backend (from fix/push-test),
  commit 74c335d, NOT pushed yet. kl-live from the zip (14 tests pass). Changes: wrangler.toml real values
  (SB_URL, CONTENT = kampuslink-uploads = only bucket, PRIVATE = kl-live-private), KV removed (free = 1,000 KV
  writes/day; player cards cached in memory, KV optional), load test works with Node's own WebSocket.
  SQL 68 (+ rollback no DROP, test 8/8 local). LOCAL REHEARSAL (wrangler dev, compat date 2026-06-16 because the
  local workerd is older): 300 bots PASS, 0 lost, p95 63 ms; BUT 5% of "q" messages ~2 s late (check on deploy).
  Deploy = GitHub Actions .github/workflows/kl-live.yml on push to feat/live-backend; [loadtest] in the commit
  message runs 300 bots + usage.mjs (GraphQL). gh CLI is logged in (can read Actions logs).
  Waiting on founder: SQL 68 + test, bucket kl-live-private, (after first deploy) 3 Worker secrets in the
  dashboard, 2 GitHub secrets KL_LIVE_ADMIN_TOKEN / KL_LIVE_LOADTEST_KEY.
- C: background code audit running (login deps, screens, offline); docs/claude/AUDIT_PHASE2.sql (read only,
  tested locally) for sizes, server funnel, XP shop, study goal. App has NO Kampus Store screen. Play 1.4.0 has
  only onboarding_start/complete events (step funnel events are in the unreleased commits).
- 29 Nov 21:15 UTC: founder ran SQL 68 + test on production (8/8) and created kl-live-private. Branch
  feat/live-backend pushed. kl-live DEPLOYED by GitHub Actions: https://kl-live.chidafarai06.workers.dev
  (/live/next answers). First deploy failed: account already has the Free limit of 5 cron triggers (other
  Workers; not touched) -> kl-live has NO cron; weekly rollover runs on the first request of the week.
  Load test trigger = commit message starting with LOADTEST (the word [loadtest] in an old message ran it early,
  harmless). Waiting: 3 Worker secrets (dashboard) + 2 GitHub secrets.
- 29 Nov 21:27: founder added secrets + freed one cron slot (kept spare; lazy rollover stays). LOADTEST run
  46312058668: admin call "forbidden" (ADMIN_TOKEN on the Worker missing or != GitHub KL_LIVE_ADMIN_TOKEN;
  maybe added as Text and wiped by the next deploy). Usage query works now. keep_vars added (commit, not pushed).
- 29 Nov 21:49: founder fixed the secrets. LOADTEST run 46313499218 PASS on Cloudflare: 300/300 joined + ended,
  4,500 answers, 0 lost, p95 29.5 ms (q max 542 ms; the local 2 s q delay did not happen). Usage 24 h: DO requests
  9,697 (9.7% of 100k), duration 51.7 GB-s (0.4%), Worker requests 384. STEP B DONE. Results in AUDIT_PHASE2.md.
- STOP point reached (founder: stop after C). Open: Firebase onboarding counts + Play versionCode (founder).
  Branches on GitHub: feat/push, fix/push-test, feat/live-backend (no PR, no merge). No app build.
## 29-30 Nov - ROUND 3 (founder decisions 1-6 after AUDIT_PHASE2)
1. Version: Play = 1.4.0 / versionCode 13 -> next 14. CLAUDE.md updated (CLAUDE.md itself is untracked).
2. Live-only functions: docs/claude/SAVE_LIVE_FUNCTIONS.sql (read only; also prints handle_new_user + auth.users
   triggers). DONE 30 Nov: backend/sql/live/LIVE_ONLY_FUNCTIONS_2026-11-30.sql (commit 9606dda on release/1.4.1,
   record only). handle_new_user = insert profiles(id, onboarding_complete=false) only -> guest-safe.
   set_bac_profile requires a wilaya (invalid_wilaya) -> 1.5.0 SQL must make it optional.
3. Release 1.4.1: branch release/1.4.1 from fix/push-test (contains feat/push). pushTestUrl =
   https://kl-push.chidafarai06.workers.dev/test (POST without login answers signed_out = deployed code OK).
   pubspec 1.4.1+14. Full flutter analyze: clean (734 s). flutter test: 373 pass, 1 FAIL
   "exam correction fits 320 wide at 1.5x in Arabic" (RenderLine overflow 87 px; regression from 1580f7a
   "never shrink formulas"). Fix: scrollMath option (math_text/rich_block_text), used only by AssessText:
   every inline formula in exams/practice can scroll sideways; lessons unchanged. TEST_1.4.1.md written.
   NO BUILD until the founder says "build". Never publish.
   After the fix: assess + render tests 109/109 pass, analyze clean. Commits a43b735 (version + URL), cddb649
   (formula fix) on release/1.4.1, NOT pushed (ask the founder).
4. C9 DONE (AUDIT_PHASE2.md): median study day 1.7 min (bac 1.0, univ 3.4); 68% of days < 5 min; 88 active
   students, 2.3 days each; returners studied 2.5x longer on day 1 and answered/reviewed 2-3x more; exams and
   practice almost unused; peak 18-20h + real late-night use 22-01h; Thursday busiest, Sunday lowest.
5. docs/claude/PLAN_1.5.0.md (plan only): 2-screen onboarding, guest (anonymous + Turnstile; no strict IP limit
   because of CGNAT), link Google same id, merge ticket for existing Google accounts, guest sign-out warning,
   Bac M needs content (3012/3013 have problems) + SQL offers/modules/bac_subjects.m; ~11-12 days.
6. Live backend kept as is on feat/live-backend.
## 30 Nov - PLAN 1.5.0 APPROVED WITH CHANGES (PLAN_1.5.0.md section 7). STOPPED after the plan update.
- release/1.4.1 pushed to GitHub (9606dda) as backup. 1.4.1 = internal testing ONLY, never production; founder
  is running TEST_1.4.1.md now. No build until he says "build".
- Merge built LAST (fallback "already exists -> explain + stay guest" always). Save-streak = quiet Profile card.
  Wilaya asked at the first wilaya battle only. Anonymous sign-ins OFF until 1.5.0 is tested.
- Bac M: study_modules 3011-3014 + kl_module_meta ALREADY exist (speciality 75) -> never insert again. To do:
  kl_offers, kl_bac_streams M open, bac_subjects.m. Coefs old system: maths 7, phys 6, SN 2 (founder); other
  subjects in the plan are UNVERIFIED -> official source + founder OK before applying.
- Shared subjects (HG 3005, PHILO 3006, ENG 3007, speciality 74): kl_module_links already used by live
  my_module_ids() -> link rows, no copied content. First a read-only check of kl_module_links + all membership
  functions; content team must confirm HG/Philo programmes per stream.
- 30 Nov (later): PLAN_1.5.0 updated again, STOPPED. Added: set_bac_profile wilaya optional (trigger unchanged);
  "first match" 5 questions after the username; check questions inside lessons; measurement in 1.5.0 (NOT 1.4.1:
  in test + needs SQL on live progress functions): session_start/end, screen in study_time
  (kl_study_screen_daily), client_ops.done_at; key metrics for every report (first-session answers 5+, median
  min/day 10+, day-1/day-7 return, phone vs UI language); schedule note (18-20 h, Thursday, nothing after 22:00);
  language plan (UI follows phone + "ع · Fr · En" switch on screen A, bac content Arabic default + "show in
  English" -> downloads must carry en, content RTL by content language, Darija only in Arabic UI; phone language
  = GA4 built-in Language dimension, UI = ui_lang). New estimate ~15.5 days (+2.5 merge).
- 30 Nov: DOWNLOADS section added to PLAN_1.5.0 (high priority). Measured: SE modules 24.4 MB raw / ~6.4 MB gzip
  (SVT 13.5/4.3, PHY 3.1/0.6, CHEM 1.8/0.2, MATH 6.0/1.3); starter pack (first lesson x4) ~110 KB gzip / 288 KB
  raw. CDN sends gzip + Cache-Control immutable but cf-cache-status DYNAMIC (Cloudflare does not cache .json) ->
  founder Cache Rule /v1/ "Eligible for cache" proposed (not done). module_download_complete has no duration/
  bytes -> download_start/complete/fail events planned. Onboarding step 5 (DownloadStep) blocks by default ->
  removed in 1.5.0. Estimate now ~18.5 days (+2.5 merge).
- 30 Nov: docs/claude/PLAN_COMEBACK.md (Phase 2, plan only): XP shop hidden (data kept), qualifying streak day
  (5 answers / 1 episode / 1 Live), milestones, freezes (2 at signup, max 3, ledger), 48 h repair, pause calendar,
  save-streak + comeback pushes (2/4/7/14/30) with quiet/school/Maghrib windows, friends by code/QR (max 5,
  preset reactions), comeback challenge, metrics; ~22.5 days. 5 founder decisions listed in section 9.
- 30 Nov: COMEBACK PLAN APPROVED (PLAN_COMEBACK.md sections 8-9). School hours Sun-Thu 08:00-17:00 (Tue free
  from 12:00); restore half after 3 qualifying days in 5; share card no username; 1 server push + phone reminder
  for now, design open for subscribed pushes (cap ~6/day, merge close pushes); friend removal = the one delete
  exception. Build AFTER 1.5.0: Part A (~12 d) with the big update, Part B (~10.5 d) right after. STOPPED.
- 30 Nov STREAK BASELINE + "stale streak" check (read only): get_me ALREADY returns current_streak = 0 when
  last_active_date < yesterday (file 50 / live) -> students online see the right number; no 1.4.1 fix needed.
  Real gaps (fix in 1.5.0 / Part A): offline shows the cached get_me copy; local reminders scheduled days ahead
  use the cached streak in their text. Also flagged: local reminder templates can fill {name} with the Google
  first name (lock screen; minors) - founder to decide. Baseline + exclusion plan in PLAN_COMEBACK.md section 5;
  docs/claude/METRICS_EXCLUDE_CANDIDATES.sql (read only, tested locally). STOPPED.
- C draft written: docs/claude/AUDIT_PHASE2.md (C1, C3, C5, C7 done from code; C2, C4, C6, C8 WAITING for
  AUDIT_PHASE2.sql result + Firebase counts + Play Console versionCode).
- Brief for the founder + advisor: docs/claude/LEAD_BRIEF_PHASE1.md. Next: Step 3 (Live) after their review.
- Order for the founder (old PowerShell path, kept): local test run_66.ps1 -> SQL 66 + 67 on production -> add himself as tester ->
  push_setup.ps1 -> push_test.ps1.
## 1 Dec - PHASE 2 DESIGN session (design system, nav bar, new Home, Channels, streak look): READ-ONLY start
- Read CLAUDE.md, "Fhemt Phase 2 Full App Plan.md" (= the PHASE2_PLAN; no file with that exact name), STATUS_PHASE1,
  AUDIT_PHASE2, PLAN_1.5.0, PLAN_COMEBACK, TEST_1.4.1. Nothing changed in code.
- No other session or branch works on 1.5.0 yet (sessions: only content-factory ones in C:\kampuslink-content).
- Existing design base: lib/core/theme/tokens.dart (spacing, radius, motion, 12 module accents, Cairo font),
  app_theme.dart, app_shell.dart (3 tabs). Plan: branch feat/phase2-design from release/1.4.1, all new UI behind
  app_config flags. Step 1 = docs/claude/DESIGN_SPEC.md + debug-only design gallery, then STOP with screenshots.
- Waiting for the founder's go.
## 1 Dec - PHASE 2 DESIGN, STEP 1 (branch feat/phase2-design from release/1.4.1). STOPPED for the founder.
- docs/claude/DESIGN_SPEC.md (tokens, components, every screen with loading/empty/offline/error/RTL, perf budget,
  honesty checklist, switches, build order).
- Code (all NEW, nothing in today's screens changes): lib/ui/fhemt/ (tokens.dart FhemtColors ThemeExtension +
  FSubject colours + chapter accents + FType; look.dart lite/reduce-motion + GlassSurface; theme.dart; nav_bar.dart
  4-tab pill + LiveSignal; streak.dart; skeleton.dart states; models.dart home.json + channels; home/home_view.dart;
  channels/*; fhemt_strings.dart ar/fr/en; gallery/ debug gallery + mock data). lib/core/config/phase2_flags.dart
  (app_config p2_* = true or a LIST OF USER IDS -> founder-only possible). Profile debug button + /design route
  (kDebugMode only). lib/design_gallery_main.dart = standalone mock-only web gallery.
- Bug found + fixed in the new theme: button/chip text styles replace the inherited style -> must name Cairo
  (fFont / _font). Old theme untouched.
- Tests: test/fhemt (design_system 35 + flags 4) pass; full suite 409 pass (before the last fixes; re-run in the
  final chain). Screenshots: test_screens/screens_test.dart -> docs/claude/screens/*.png (ar + fr, 360x780) + INDEX.md
  (tools/design/make_screens_index.py). Web preview: tools/design/open_gallery.ps1 (python http.server 8765).
- Arabic: Fusha first; web research 1 Dec (subagent): 17/20 terms confirmed Algerian; NOT confirmed: فهمتها؟ (kept,
  also Fusha), عاودلي الشرح (-> أعد الشرح), مافهمتش (-> لم أفهم بعد). ديالي reads Moroccan -> اختياراتي (founder may
  choose تاعي). onec.dz unreachable; no ministry page confirms terms directly. docs/claude/ARABIC_GLOSSARY.md
  (tools/design/make_glossary.py) = file for the native reviewer.
- Subject names now official: العلوم الفيزيائية, علوم الطبيعة والحياة (not الفيزياء / العلوم الطبيعية).
- docs/claude/ stays untracked (public repo) -> spec, glossary, screens are NOT in git; code + tools are.
- Next (after founder OK): build screen by screen behind p2_* flags: tokens+theme in app, nav bar, Home from mock,
  channels, join screen (after 1.5.0 onboarding), streak look. Phone test on a 2-3 GB Android after each.
## 1 Dec (later) - NEW BRIEF "build the full app" (replaces earlier scope blocks). STOP (1) = core loop screens.
- docs/claude/PHASE2_PLAN.md = export of the live plan doc (rev 23). The brief (Daily 5, unlock stages, priorities
  1-3, events) is NOT in that doc yet -> the brief is the source; DESIGN_SPEC 6.0 holds the core loop.
- Order per feature: a) screens on mock data + screenshots + web preview; b) backend (SQL files in backend/sql, never
  run by me; Workers via GitHub Actions); c) wire up + widget tests + internal-testing phone test. Stops: (1) core
  loop, (2) Home + unlocks, (3) Study/Reels/Me, (4) channels + challenge a friend + rooms.
- Done in this round (screens only, gallery + screenshots): Study tab (subjects, subject, unit with download states,
  lesson reader = REAL renderer + check questions via new optional LessonView.afterBlock, mock exams incl. «أجب على
  ورقة الإجابة» self-check), Home spotlight carousel (rules in orderSpotlight, counts from 10 up, max 1 personal,
  live first within 60 min, offline = needs internet), CORE LOOP: onboarding look, first match vs labelled bot
  (answers fixed before the game), Daily 5 with solutions + review lesson + combo, done screen (flame +1, XP,
  milestone bar, surprise freeze), reminder prompt (17:30/20:30/21:30), Home Daily 5 card, push text previews.
  lib/ui/fhemt/events.dart = the brief's analytics events (not wired yet).
- Arabic research round 2 (Study terms): الوحدة, تمارين, الموضوع الأول/الثاني, التمرين, نقاط, المدة: 03 سا و 30 د,
  ورقة الإجابة, تحميل (not تنزيل), الإجابة النموذجية - all confirmed on official papers (dzexams). «متقنة» not
  confirmed (reviewer). Founder decisions: homeMine = اختياراتي; poll = «إجابات التلاميذ».
- Renderer fixes (figures full width/zoom, RTL tables, long formulas) NOT done yet: next slice of Study (stop 3).
- NEXT after the founder's look at stop (1): core loop backend (SQL: daily5 queue + progress + qualifying day hook,
  reminder slot, push templates; kl-push changes) then wiring + phone test; then stop (2) Home + unlocks.
## 1 Dec (evening) - founder review applied; backend step 1 written (NOT run)
- This session now OWNS 1.5.0 (guest mode, username flow, onboarding -> first match): do it inside the core-loop backend.
- Home: «تحدي اليوم» card right under the spotlight. Card title «5 أسئلة بمستوى البكالوريا» ("5 bac-level questions").
- Reminder slots: after_school 18:30 (Maghrib), after_dinner 20:30, late_evening 21:30. Comeback % from 30 answers.
  Surprise = max one bonus freeze a week.
- Daily 5 source = AUTOMATIC PICKER (no factory queue): weekly GitHub Action writes /v1/daily5/<stream>/<day>.json
  for 60 days from the duel pools (recall/short_calc/concept/boss) in module manifests; rules + checks in the status
  doc step 2 (https://claude.ai/artifact/TsgsUZaF8EABV8pesnFSCu).
- Game sounds: own synthesized WAVs (assets/sounds, 76 KB, tools/design/make_sounds.py), audioplayers 6.8.1
  (respectSilence), switch in Profile behind p2_new_look, off in tests.
- Switches: app_config reaches EVERY phone -> p2_* values are lists of "sha256:<hex(lower(user id))>" fingerprints,
  never raw ids. SQL 71_P2_SWITCHES (+71_ROLLBACK sets false, 72_TEST read-only 5 checks) passed on local Postgres
  (scratchpad pgdata, port 5499): run twice, test 5/5, rollback twice, 5/5, PG hash == file. Founder runs 71 then 72.
- Branch feat/phase2-design PUSHED to GitHub (e36abaa + CI fix). docs/claude not in git.
- CI: .github/workflows/flutter-tests.yml (analyze + full tests on feat/fix/release pushes; windows-latest because
  the existing goldens were made on Windows - on Linux 11 goldens fail by font rendering only).
- Local workflow from now on: run only touched tests while working; full suite (CI) + screenshots before each report.
- 1 Dec evening: FOUNDER RAN SQL 71 + 72 ON PRODUCTION: all PASS. p2_* switches live, on only for the founder
  (fingerprint). Next: Reels screens, Me screens, backend step 2 (Daily 5 picker).
## 1 Dec (night) - Reels + Me screens; backend step 2 (Daily 5 picker) written
- Reels (lib/ui/fhemt/reels): works with ZERO videos; buildReelFeed (<=3 videos in a row, important video -> its
  quiz, offline = cached only, empty -> fallback); decidePlay (Wi-Fi auto, mobile = cover+size until one tap,
  cached auto, silent = full captions); predict pause, read-it-instead after 4 s stall. Look only (no video_player).
- Me (lib/ui/fhemt/me): avatar picker (12 drawn), flame/freezes, calm save card (guests), week, road to the bac,
  badges, league (الرابطة), friends (link/code/QR), settings incl. sounds, no wilaya (tested).
- Arabic research round 3 (Reels/Me): mobile data = «إنترنت الهاتف النقال» (not بيانات/الجوال), captions «النص
  المكتوب», league «الرابطة» (not الدوري), badges «الأوسمة», bac journey «طريقي إلى البكالوريا» (not مسار),
  show all «اعرض الكل», code «الرمز». Note: an ooredoo.dz page carried hidden AI-directed text; ignored.
- Daily 5 picker: tools/daily5/pick_daily5.py (+tests 9/9, make_local_sources.py), .github/workflows/daily5.yml
  (Sunday 03:00 UTC + by hand, dry_run input), SQL 73_DAILY5_SOURCES (+rollback revokes, 74 test) PASSED locally.
  Pools hold ids only; text from lesson blobs (quiz/cards) / extras (sets); card option = first line of the back.
  Figures skipped (game screen has none yet); tatweel/zero-width stripped; bad items never retried; options
  shuffled with the day seed (right answer was 'A' 51% before). Dry run on local CDN copy: 60 days, pools svt 595 /
  math 680 / phys 409, 58 swaps, repeats >= 45 days apart, re-run identical. Uses existing GitHub secrets
  SUPABASE_URL/ANON_KEY + CLOUDFLARE_API_TOKEN/ACCOUNT_ID (R2 write permission of that token NOT verified).
  App: daily5FromJson in core_loop.dart (fr -> ar). M stream: no bac_subjects.m yet -> SE only until 1.5.0 opens M.
- WAITING FOR THE FOUNDER: run SQL 73 + 74. Then a first manual run of the "Daily 5 picker" workflow (dry run, then
  real) to see whether the Cloudflare token can write R2.
## 1 Dec (night) - Telegram channel auto-posting (urgent founder task)
- Founder ran SQL 73 + 74 on production: 5/5 PASS (daily5_sources live).
- tools/social/telegram_post.py (+7 tests, in CI) + .github/workflows/telegram_daily.yml: 12:00 UTC quiz poll
  «سؤال اليوم» (stand-alone lesson quiz questions only from the duel pools: SE pool 297 after checks), 19:00 UTC
  message «حصة المراجعة الآن · 5 أسئلة جديدة في التطبيق» + Play link; nothing 22:00-07:00; build+check before the
  single API call; token trimmed, never printed (errors never carry the URL).
- Test runs via push to branch telegram-test: run 1 = TELEGRAM_BOT_TOKEN secret had a trailing newline (fixed by
  strip); runs 2-3 = Telegram "chat not found" for TELEGRAM_CHANNEL (even after accepting @name / name / t.me
  link). NOTHING POSTED. Waiting on the founder: the channel's public link and that the bot is an ADMIN there.
- Scheduled runs + the "Run workflow" button need the workflow files on the DEFAULT branch (main). Same for
  daily5.yml. Pushing to main also re-deploys the website (deploy.yml). Asked the founder.
- 1 Dec 18:50 UTC: TELEGRAM TEST POSTED (message 10, poll q:5596 physics) after the founder fixed the channel.
- Founder OK -> main commit 10747ad = ONLY .github/workflows/{telegram_daily,daily5}.yml + tools/social + tools/daily5
  (no app code). Schedules active: Telegram 12:00/19:00 UTC daily, Daily 5 picker Sundays 03:00 UTC.
- Daily 5 picker: dry run then REAL run 46720626881 on live data (pools svt 595 / math 680 / phys 409, 72 swaps):
  60 days 2026-12-01..2027-01-29 uploaded to R2; files.kampus-link.com/v1/daily5/se/2026-12-01.json = 200.
  CLOUDFLARE_API_TOKEN can write R2.
- FOUND (not fixed): deploy.yml (website, on push to main) FAILS: "Project not found [8000007]" for Pages project
  kampuslink-app; also failed for 1.4.0+13 on 16 Nov. The audit says the site is the Worker "kampuslinkapp".
  Website = older deploy, still up. Needs its own fix (founder informed).
- 1 Dec 19:10 UTC: 21:30 solution reply built (commit 6ce9b07 on feat/phase2-design): cron 20:30 UTC, reply to the
  day's poll (id in Actions cache key tg-poll-<day>), reviewed solution unchanged + «أسئلة أخرى مثل هذا في التطبيق 👇»
  + Play link; poll pop-up says «الحل الكامل على الساعة 21:30» when the solution > 200 chars; solution run stops
  before fetching when no saved poll; 10 tests. NOT yet on main (auto-mode blocked the second push to main; asking
  the founder). Today's poll (msg 10) came from the test branch -> no cache -> tonight's solution needs a manual run
  with reply_to=10 after the main update.
- 1 Dec night: next backend step = daily5_done op. It must add a branch to the LIVE sync_progress (every progress
  op goes through it). Repo copies: 59_B09 (16 Nov) is the newest known; to avoid undoing live-only changes, asked
  the founder to run docs/claude/SAVE_CORE_LOOP_FUNCTIONS.sql (READ ONLY: live text of sync_progress,
  _touch_activity, get_me, push_batch, reminder functions... + columns/constraints of study_daily, study_stats,
  kl_user_streak, user_reminder_state, kl_push_log, client_ops...). One export covers steps 3-10. Waiting.
- 1 Dec: founder ran SAVE_CORE_LOOP_FUNCTIONS.sql (pasted JSON): live sync_progress/_touch_activity/get_me = file 59
  texts with CRLF; push token table is push_tokens; kl_push_log has no step/kind columns beyond (id,user_id,day,
  step,tokens,sent_at). SQL 75_DAILY5_DONE (+75_ROLLBACK, 76_TEST, generator tools/sqlgen/make_75.py): table
  kl_daily5_results (pk user_id+day, RLS on, no policy), _apply_daily5_done (+50 XP capped, _touch_activity on the
  op's day), sync_progress = live text + 1 branch, md5 guard (live 2493ec3d..., new f39c0699...). LOCAL: 75 x2,
  76 = 6/6 rolled back, rollback x2 restores md5, guard stops on a different live function. SENT TO FOUNDER for
  advisor review; NOT run yet.

### 1 Dec 2026 (evening)
- Founder ran 75 + test 76 on Supabase: "DAILY5 TEST: ALL 6 PASSED". He then ALSO ran 75_ROLLBACK (result
  sync_progress_is_back_to_1_dec = true), so daily5_done is OFF again. Table kl_daily5_results stays (empty).
  Asked him to run 75 once more (only 75). Expected: helper 1, sync_progress_knows_it true.
- Telegram: 21:30 full solution posted as a reply to the poll (message 11). Day 1 of the channel loop works end to end.
- 75 re-run by the founder: "75 daily5_done ready", helper 1, sync_progress_knows_it true. daily5_done is LIVE.
  Live sync_progress md5 is now the "new" one of make_75.py (f39c0699a49992333cd11d11959a77bc). Next: streak core.
- SQL 77 STREAK CORE (+ rollback, test 78) built: tools/sqlgen/make_77.py + streak_core_body.sql. OFF by default
  (app_config streak_rule "any" = old rule runs unchanged; "qualify" = new rule). Patches _touch_activity (one early
  branch), submit_answer (answers counter, distinct questions/day), complete_lesson (episodes counter), md5-guarded.
  New: study_daily answers/episodes/live_sessions/streak_state; kl_user_streak repair_until/repair_streak/broken_at/
  signup_given; kl_freeze_ledger, kl_streak_milestones, kl_streak_pause_days; _touch_streak_v2, streak_close_day
  (service_role, nightly), get_streak, celebrate_milestone. Local: 77 x2, 78 = 16/16 x2, rollback x2 restores 3 md5s,
  guard stops on a changed _touch_activity. NOT yet sent to/run by the founder at time of writing -> sent 1 Dec.
  Not in 77 (later steps): surprise reward, save-streak push, chapter/group/challenge freezes, Live counter writer,
  nightly close cron (kl-push step), pause-day dates (founder fills kl_streak_pause_days when the bac date is final).
- Founder ran 77 (ready, 8, false) + 78 (16/16 PASSED) on Supabase, then ALSO ran 77_ROLLBACK (three_functions_back
  _to_1_dec true): 3 functions back to 1 Dec, new functions not callable; tables/columns stay. Asked him to run 77 once
  more (only 77). Lesson: tell him plainly at each step "do NOT run the rollback".
- 77 re-run by the founder: ready / 8 / false. Streak core LIVE (switch off = 'any'). Next: surprise reward.
- SQL 79 SURPRISE FREEZE (+ rollback, test 80) built: tools/sqlgen/make_79.py. Rule: the 3rd «تحدي اليوم» of a
  Monday-Sunday week gives +1 freeze (reason 'surprise', unique per week, under the cap), only with streak_rule
  "qualify". Deterministic (no chance) so the phone can show "Surprise! A bonus freeze" offline. get_streak +
  surprise_week, daily5_week. Patches _apply_daily5_done (75), _earn_freeze + get_streak (77), md5-guarded.
  Local: 79 x2, 80 = 6/6 x2, 78 still 16/16, rollback x2, guard stops. Sent to founder 1 Dec.
- 79 first try on Supabase STOPPED by its guard (live _apply_daily5_done stored with CRLF: the SQL editor turned the file's LF into CRLF, md5 22573443...). Nothing changed. Fixed: 79 guard + rollback compare md5(replace(prosrc, chr(13), '')). Local test with the function made CRLF (same md5 as production): 79 x2, 80 6/6, rollback ok. LESSON: guards on our own functions must ignore CR.
- 79 ran OK on Supabase (ready/true/false), then the founder ran 79_ROLLBACK again (three_functions_back_to_77 true) -> 79 undone; 80 result not sent. 3rd time he runs the rollback: FROM NOW ON do not send the rollback file with the run files; send it only to the advisor pack / on request.
- 79 LIVE (ready/true/false) + test 80 = 6/6 PASSED on Supabase, 1 Dec. Next: reminder slots.
- SQL 81 REMINDER SLOTS (+ rollback, test 82): app_config reminder_slots {after_school 18:30, after_dinner 20:30,
  late_evening 21:30}; user_reminder_state.study_slot; get_reminder_slots(), set_reminder_slot(p_slot) (calls the live
  set_reminder_settings(true, time, null), null = not now), apply_reminder_slots() (service_role; after a config change,
  e.g. Ramadan). No live function changed. Local: 81 x2, 82 = 5/5 x2, rollback x2. Sent 1 Dec (run files only).
- 81 LIVE + test 82 5/5 PASSED on Supabase, 1 Dec. Next: daily push (push_batch kind daily5).
- Saved the founder's 1 Dec export as single files: docs/claude/live_export/<fn>.sql (private) and
  backend/sql/live/push_batch_2026-12-01.sql (public repo, function text only).
- SQL 83 DAILY PUSH (+ rollback, test 84): tools/sqlgen/make_83.py. push_batch = live text + a second loop after
  comeback: kind daily5 / streak_save (streak>=2) for new-app students (>=1 kl_daily5_results ever), step 0, today's
  challenge not done and day not 'done', time = study_time+60 (cap 21:30, none = 20:00), not school hours (Sun-Thu
  <17:00, Tue <12:00), max 1 server push/day (kl_push_log unique), switch push_daily5_enabled. kl_push_log + kind
  column; template kinds daily5/streak_save (constraint widened) + 6 rows (title "Fhemt"). md5 guard (CR-stripped).
  Local: 83 x2, 84 x2 (22:17 = partial), 84 with the clock shifted to 18:17 = full check 6/6, rollback x2, guard ok.
  NOT DONE: Maghrib window (kl_prayer_times) - fine in Dec/Jan (Maghrib ~17:30), needed before spring.
- 83 LIVE on Supabase 1 Dec (ready/true/6/false). Test 84 run at night = partial 6/6; founder to rerun 84 between 17:00-21:59 for the full check.
- SQL 85 COMEBACK PUSH (+ rollback, test 86): tools/sqlgen/make_85.py, built on the 83 push_batch (md5 guard).
  push_missed_days [1,3,6,13] -> [2,4,7,14,30] (only if still the old value); step < jsonb_array_length(steps).
  New-app students (>=1 kl_daily5_results) get "N of 10 students got this wrong. Do you know the answer?" from
  kl_question_stats (first answer per student per question; used only when n >= push_pct_min_answers 30 and N 3..9;
  a question of a module they studied, never answered by them), else "A bac question for you. 30 seconds?". Output
  carries question_id. Stats rebuilt by push_batch itself at most every 20 h (_refresh_question_stats, one batch).
  Old apps: unchanged texts. Local: 85 x2, 86 = 6/6 (partial now, full with the clock shifted -4h, twice), 84 still ok,
  rollback x2 restores 83 + days. TODO kl-push step: put data.question_id into the FCM message; app opens it.
- 85 LIVE on Supabase 1 Dec (ready/[2,4,7,14,30]/true/false). 86 at night = partial 6/6; founder reruns 84 (17-22h) and 86 (7-22h) tomorrow for the full check. Next: first_match op.
- SQL 87 FIRST MATCH (+ rollback, test 88): tools/sqlgen/make_87.py. Op first_match_done {stream, score, bot_score,
  seconds, at} -> kl_first_match (one row per student ever), +30 XP once (first_match_xp), the day qualifies for the new
  streak rule (_streak_qualifies + 1 line), get_first_match() for the app. sync_progress = 75 version + 1 branch.
  Guards CR-insensitive. Local: 87 x2, 88 6/6 x2, 76/78/80 still pass, rollback x2.
- 87 LIVE + 88 6/6 PASSED on Supabase 1 Dec. Next: kl-push (question_id in data, nightly streak_close_day, deploy via GitHub Actions).
- kl-push (branch only, NOT deployed): fcmMessage data.question_id (string) when push_batch gives one (SQL 85);
  second cron "10 23 * * *" (00:10 Algiers) -> rpc streak_close_day only (no pushes on that tick). node tests 10/10
  (+4 new). New workflow .github/workflows/kl-push-deploy.yml: tests -> wrangler@4 deploy (dispatch with dry_run
  default true, or push to main touching the Worker). Needs repo secret CLOUDFLARE_API_TOKEN with Workers Scripts:Edit
  (unknown if the R2 token has it). Waiting for founder OK to put ONLY the workflow file on main (dispatch needs it there).
- kl-push deploy workflow on main (2 workflow-only commits, founder OK). Dry run from feat/phase2-design: tests OK, build OK (fix: --config wrangler.toml, the root wrangler.jsonc of the website was picked). Real deploy NOT run: needs the founder's explicit go (live push sender).
- kl-push DEPLOYED 1 Dec 21:4x UTC from feat/phase2-design (founder: 'Yes, deploy kl-push'), run 46750466440, version 1760431f. Crons */15 + 10 23. Wrangler warned preview URLs on -> set preview_urls = false in wrangler.toml (takes effect at the next deploy). ALL backend steps of the founder's order are done.
- 1.5.0 started. SQL 89 ONBOARDING USERNAMES (+ rollback, test 90): tools/sqlgen/make_89.py + username_words.sql.
  set_bac_profile (file-50 text, CR-insensitive md5 guard; live text never exported -> if 89 stops, ask an export):
  wilaya optional (null keeps the old one), username filter (_username_blocked: contains/token lists, raw + leet,
  arabizi digits kept). kl_bad_words (94 rows, server only), kl_username_words (66), check_username(p_name)
  {ok, reason: format/not_allowed/taken}, suggest_usernames() 3 names adj_noun## (free + allowed). Bac M NOT in 89
  (coefficients to verify). Local: 89 x2, 90 7/7 x2, rollback x2, guard ok.
- 89 LIVE + test 90 7/7 PASSED on Supabase 1 Dec (94 bad words, 66 name words). set_bac_profile live = file 50 text (guard passed).
- 1.5.0 app, onboarding (in progress, branch): flag p2_onboarding (Phase2Flags.onboarding). OnboardingPage: signed in +
  flag -> FhemtOnboardingFlow (lib/features/onboarding/fhemt_onboarding.dart): StreamPickView (language switch, streams
  not offered = "Soon") -> UsernameView (suggest_usernames, reroll, set_bac_profile wilaya null, error reasons) ->
  first match (CoreLoopRepository.loadFirstMatch: v1/starter/<stream>.json else today's daily5 file; none = Home) ->
  QuizGameView vs bot (beginner 0.5, fixed before) -> answer ops (quiz items, choice mapped back via option_order) +
  first_match_done (once) -> MatchResultView (continue / play again) -> markOnboardingDone + /home. University -> old
  studies form. Picker now writes v1/starter/<stream>.json + question_id + option_order (tests 11/11); daily5.yml
  uploads starter (needs the picker on main to run on R2).
  Analytics events added: username_set, username_reroll, first_match_started/finished/skipped.
- CI flutter-tests on ce99063+ (run 46758642900): SUCCESS (analyze + full suite). Status doc updated with the 'Update 1 Dec night' section.
## 2 Dec - founder review + LAUNCH BRIEF (docs/claude/LAUNCH_BRIEF.md, 7 jobs, code complete 9-10 Dec)
- Rules added: SQL hand-off = run file + test only, "RUN THIS", never rollbacks (founder pastes to his advisor).
  Evening one-liner "Launch list: X of 7 done - today - blocked on". Status doc: today's state on top, private.
- Picker change on main (a8185b5, founder YES): tools/daily5 + daily5.yml (YAML line continuations fixed, also on
  branch 54349ea). Workflow run 46932922891 success: v1/starter/se.json LIVE (5 q: svt, math, phys, svt, math).
  Starter items are cards/sets (c:/s:) -> no question_id -> no answer ops (by design); first_match_done still sent.
- BUG FIXED (f2cb8f3): new onboarding sent stream 'se' but kl_bac_streams codes are 'SE'/'M' -> set_bac_profile
  invalid_stream -> username save failed; "Soon" matching also compared 'SE' with 'se'. Now serverStreamCode() /
  soonStreams() (test/features/fhemt_onboarding_streams_test.dart 3/3). The 89 local shim used 'se' (why tests missed
  it) -> fixed to 'SE'. CI 46934154272 success.
- SQL 91_BAC_M_OPEN (+rollback, test 92, local t91 db: 5/5 PASSED, 90 still 7/7): checks M stream + 3011-3014 in
  stream M + published on CDN (else STOP), kl_offers M 3AS enabled, bac_subjects.m = svt 3011 coef 2, math 3014
  coef 7, phys 3012+3013 coef 6. Opens M in today's 1.4.0 too (said in the file). NOT RUN YET.
- Coefficients of the other M subjects: NO official page reachable. Secondary sources: 2026 reform cancelled,
  back to ministerial decision 186 (2006) via decision 36 (bac-story.com, shihabpresse.dz, sujetbacdz.com). Still
  unverified; not needed now (only subjects with content are in bac_subjects).
- Onboarding: reminder step after the result (ReminderPromptView -> set_reminder_slot best effort + reminder
  controller updateSettings(slot time, every day) + permission; "not now" -> slot null). Skipped if reminders on.
  Event reminder_prompt. KampusApi.setReminderSlot. reminderSlotTimes const in core_loop.dart.
- Offline: CoreLoopRepository cache (PrefsCoreLoopCache, shared prefs, by CDN path); good files kept; prefetch of
  v1/starter/se+m at onboarding start; offline -> kept copy. Tests 10/10.
- Screens: test_screens/onboarding_flow_test.dart drives the REAL flow (fake api/CDN, live starter fixture) ->
  docs/claude/screens/flow_<n-step>_<lang>.png. Gallery StreamPickView M open.
- 64571fa: reminder step, offline cache, contentDirection() (Arabic question/options RTL in fr/en UI; bug seen in the
  flow screenshots: «الرامزة المضادة لـ ARNt» was reordered LTR), test/ui/content_direction_test.dart,
  test_screens/onboarding_flow_test.dart (+fixtures/starter_se.json = public CDN copy; studyLevel stubbed in test).
  Status doc restructured: "Today's state (2 Dec)" on top, 1 Dec update moved under "Older notes" (rev 20).
- Leftover: an empty folder tree C:\c\Users\... was created by a bad worktree path (MSYS); the safety check blocked
  rm -rf /c/c -> founder can delete C:\c by hand (empty folders only).
- Solution panel (_SolutionPanel) not yet RTL-wrapped for Arabic solutions in fr UI -> Job 3 (Daily 5 wiring).
- 2 Dec evening: CI 46935828456 on cb4ce6c (analyzer fix after 64571fa): No issues, 487 passed ~2. Flow screenshots
  re-made after the RTL fix (flow_*_ar/fr.png + docs/claude/flow_strip_ar/fr.png sent to the founder).
  Launch list: 0 of 7 done; Job 1 waits on SQL 91/92 (founder) -> rerun daily5 workflow for v1/starter/m.json ->
  phone build when he asks.
- 2 Dec: founder RAN 91 (t/3/4) + 92 (ALL 5 PASSED). Bac M OPEN on production (also 1.4.0). Daily5 workflow
  46939703323 success: v1/starter/m.json LIVE (math, phys, svt, math, phys; level 2) + m daily files 2026-12-02 ..
  2027-01-30. 58 M cards skipped as options_invalid (+ some "figure") -> CONTENT PIPELINE issue (3012/3013 known),
  flagged to founder; files still full. SE: 0 new files (already 60 ahead).
- Founder brief "after the 7": «أسبوعي» recaps -> docs/claude/LAUNCH_BRIEF.md (end).
## 2 Dec - JOB 2 guest mode started
- Supabase CAPTCHA (Turnstile) scope, from the auth server source (github supabase/auth internal/api/api.go +
  middleware.go isIgnoreCaptchaRoute): captcha on /signup (= signInAnonymously), /token password+web3, /otp,
  /magiclink, /recover, /resend, SSO. EXEMPT: /token grant_type id_token (our Android Google sign-in,
  signInWithIdToken, auth_repository.dart:55), pkce + refresh_token (web OAuth redirect, session refresh). So turning
  captcha ON does not break 1.4.0. To check with founder: any OTHER client (kampus-site, admin tools) using
  password / OTP sign-in would break.
- Read-only audit of guest access (RPCs/RLS/storage/Store/email assumptions) running in a subagent.
- Audit (subagent): nothing on the server checked is_anonymous. Writes visible to others: post_chat_message
  (module_chat_messages), add_card_comment (learn_card_comments), add_module_resource/_register_file
  (study_resources, NOT covered by the bac trigger), report_post (kl_story_post_reports, 3 reports hide),
  complete_onboarding (university username NOT bad-word filtered - for ALL users; follow-up needs its live text).
  Upload Worker upload.kampus-link.com accepts any Bearer token (source not in repo) -> must refuse is_anonymous
  tokens before guests go on. Store objects listed only (not touched).
  App: local_data.dart:43 wipes on uid change (linkIdentity keeps the uid -> OK); sign-out wipes the phone.
- SQL 93_GUEST_GUARDS (+rollback = functions return new, no DROP; test 94 6/6 local t93; 90/92 still pass), 0e489bb.
  Uses create or replace trigger (no DROP). Guards: trg_guest_block on the 4 tables + trg_guest_username (profiles,
  guests only). NOT RUN YET.
- Supabase /auth/v1/settings -> external.anonymous_users = the app's "guest available" switch (the dashboard toggle
  is the launch switch). gotrue 2.27.2 has signInAnonymously(captchaToken), linkIdentityWithIdToken, user.isAnonymous.
- Turnstile in the app: own small widget on webview_flutter (official) instead of cloudflare_turnstile (pulls
  flutter_inappwebview). HTML loaded with baseUrl https://kampus-link.com (widget hostname).
- docs/claude/GUEST_SETUP_STEPS.md: founder steps A (create widget now), B captcha, C anonymous + manual linking
  (only at guest test time).
- 2 Dec: Telegram fixed (main a119200). Cause: late/skipped GitHub cron + the post was chosen by which cron fired.
  Now every 15 min 06:02-21:47 Algiers, sends only what is due and not yet sent; state = sent.json on branch
  telegram-state (NEVER merge); one red run if no poll by 18:00; link only Sun solution + Wed session (5 lines in
  the glossary). Test: session msg 13 at 20:01. Handover note: origin/fix/telegram-reliable
  docs/claude/TELEGRAM_HANDOVER.md (d66d33b, not on main: founder's call).
- kl_story_post_reports does NOT exist on production (founder query): 3 guest guards is right.
- upload.kampus-link.com does not resolve and the app never calls it: NO upload path exists. Advice to founder: do
  not create one (not needed for the 7 jobs; minors).
- Guest app side (b68149b, a44d3f4, CI 46953870616 SUCCESS 494 passed): webview_flutter dep (minSdk 24 = Flutter
  default); lib/core/auth/guest_auth.dart (turnstileSiteKey public const, origin https://kampus-link.com/,
  guestAvailableProvider = GET /auth/v1/settings external.anonymous_users, askTurnstileToken sheet, 40 s timeout);
  AuthRepository.signInAsGuest / linkGoogle (LinkResult linked/googleTaken/canceled; isGoogleTaken);
  AuthView.isGuest (+ auth_last_guest pref), isGuestProvider; GuestStartButton under Google on the sign-in step;
  Profile GuestSaveCard + signOutWithGuestCheck sheet (save with Google / sign out anyway); events guest_created,
  guest_linked, guest_link_taken, guest_signout_warned; 9 strings in glossary. test/features/guest_mode_test.dart.
- Job 2 left: phone test build (founder does B + C at test time), Turnstile inside WebView must be proven on a
  real phone (origin trick), Phase 2 Me save card wiring, merge for "Google taken" (built LAST), abandoned-guest
  clean-up PROPOSAL only, complete_onboarding username filter for all users (needs live text).
- 2 Dec: Telegram 20:00 = «بطاقة اليوم» card of the day (no adverts); Play link only on Sunday's solution (branch fix/telegram-reliable, not on main: founder OK needed).
## 2 Dec - JOB 3 started (founder: test everything at once 10-12 Dec, no early guest build)
- Founder told: no upload Worker needed (none exists, app never uploads).
- SQL 95_LAUNCH_STREAK_QUALIFY (launch morning only) + rollback (back to "any") + 96 rehearsal (5/5 local t95,
  needs a study_stats row; nothing deleted). Checklist docs/claude/LAUNCH_DAY_STREAK.md. 0 bac pause days in
  kl_streak_pause_days -> add when bac dates are official.
- SQL 97_STREAK_WEEK (make_97.py; get_streak + 'week' Mon-Sun states; md5 guard old 52dd70245e564a1407dc827be60f1da3
  / new 2d83543b2b3e5c4a5ef7c031a5bf18e1) + rollback + test 98 (4/4 local t97; 80 still 6/6). NOT RUN YET.
- App (0ed9f7c, CI 46964879866 SUCCESS 498 passed): /home -> FhemtHomePage when p2_home_v2 (else old HomePage);
  FhemtHomeView(feed null = no spotlight/shelves until job 4, showDaily5 only for bac stream); streakProvider
  (get_streak, prefs cache streak_cache, refresh, celebrated()); StreakSheetPreview fed real data, week labels
  Mon-first; MilestoneCelebration dialog once then celebrate_milestone for each to_celebrate; Daily5Page (/daily5,
  top-level route): loadDaily5 (cache), progress per answer (prefs daily5_progress, resumes, new day clean),
  finish -> answer ops + daily5_done + syncNow + streak refresh; surprise shown once per week
  (daily5_surprise_shown_week); done view -> reminder sheet (askReminderSlot) / back home. prefetchDaily5Ahead
  (7 days) on Home open. Push taps: pushTarget daily5/streak_save -> pendingPushRoute -> router.push('/daily5');
  comeback (question_id) -> Home for now. QuizGameView.onAnswer, Daily5Card.onStart, Daily5DoneView.onHome/onReminder.
- Job 3 left: SQL 97/98 run by founder; comeback push -> single question view; sounds already there (70 KB wav,
  respectSilence, toggle GameSoundsTile under p2 newLook); real-flow screenshots of Home/Daily 5; XP shown = 50
  (server constant, can be less when the daily XP cap is hit - check).
- Founder ran 97 + 98 (4/4). Comeback push -> /question/:id (QuestionPage, QuizRepository.questionById; not on the
  phone -> Home) 31c7e09. Screenshot test test_screens/home_daily5_test.dart (job3_*; KaTeX fonts loaded) found 3
  bugs, fixed 81ad534/99e83c7: raw LaTeX in the game (now MathText for question/options/solution), done screen
  streak 0 before get_streak loaded (now from streakProvider: todayDone ? current-1 : current), sheet text style
  (FhemtFrame DefaultTextStyle); '1 jour/day' singular. CI 499 pass. Strips sent to founder.
- JOB 1 add (founder 2 Dec): shared subjects for M. English: SE/M/TM/GE share ONE bac paper (eddirasa 2024
  ?p=208555, dzexams eng_as_2023.pdf, eddirasa 2022 ?p=91008) -> linked too. SQL 99 (make_99.py; md5 old
  cb7f59dd95230b5cfc94b97bc44cd98c / new c9e347f81889d4695c2d82c6aa41f8cd): kl_module_links (3005,3006,3007 -> M),
  app_config daily5_mix_subjects {m: hg/philo/eng coef 2, UNVERIFIED -> mix only, not bac_subjects}, daily5_sources
  union + 'mix_only'. Test 100 4/4 local t99 (my_module_ids live text in shim_shared.sql); 92 updated to ignore
  mix_only. Picker: mix_only out of the first match (test 12/12) - NOT ON MAIN yet (founder OK needed; else
  Sunday's run may put philosophy in the M first match). App maps hg/philo/eng. 128e285, CI green. NOT RUN YET.
- Founder ran 99 + 100 (3/7/4, 4/4): M students now have HG/Philo/English. Picker mix_only change NOT on main yet.
## 2 Dec late - JOB 4 home.json built (not deployed)
- JWKS of the project: ES256 P-256 key -> the Worker verifies login tokens with the PUBLIC key (no secret). HS256
  tokens (if any) are verified by Supabase during the RPC, just not cached.
- SQL 101 get_home_state (stream, new_student, first_match_done, daily5_today, streak, bac{date,confirmed,days_left},
  lang; no name/wilaya) + test 102 (4/4 local t101). NOT RUN YET.
- backend/workers/kl-home (worker.js, tests 7/7 node --test): GET /v1/home?lang=, ES256 verify, cache per uid 900 s
  (caches.default), ONE rpc get_home_state, R2 binding FILES (kampuslink-uploads) v1/home/config.json (5 min memory
  cache), buildHome: first_match for !first_match_done, join_channels only if config.channels_enabled + new_student,
  bac countdown slide + banner ONLY when bac_date_confirmed, streak personal slide from 3, config items by streams +
  time window, realCounts drops counts < 10. URL https://kl-home.chidafarai06.workers.dev/v1/home. wrangler.toml has
  NO SB values (passed --var from repo secrets at deploy). .github/workflows/kl-home-deploy.yml (needs main to be
  dispatchable; images upload; config upload only with input upload_config).
- 6 images tools/home/spotlight/*.webp (4-17 KB, original drawn shapes: zellige, sea, oasis, dunes, arches,
  mountains) -> R2 v1/home/img/. Slide shows image (Image.network, fallback colour art).
- App: lib/data/home/home_repository.dart homeProvider (prefs home_json_cache + saved_at, offline/error states,
  homeFetchProvider/homeTokenProvider seams), HomeFeed.newStudent, FhemtHomeView onSpotAction/onRetry, FhemtHomePage
  wired (actions only '/daily5'). Tests test/data/home_repository_test.dart. CI 501 pass (0a76e7a).
- Job 4 left: founder runs 101/102; founder OK to put kl-home + workflow (+ picker mix_only) on main and deploy;
  first deploy with upload_config = true; then edit config on R2 -> Home changes without an app update (phone test).
- Founder ran 101 + 102 (ready, 4/4) and said "yes deploy". main a736c6d: kl-home Worker + workflow + images +
  config + picker mix_only. Push deploy run 46985527682 success: https://kl-home.chidafarai06.workers.dev. Dispatch
  run 46985893722 (upload_config=true): v1/home/config.json (617 B) + v1/home/img/*.webp live on files.kampus-link.com.
  Check: GET /v1/home without login -> 401 (built-in browser). This PC cannot reach *.workers.dev with curl (kl-push
  too): network/360, not the Worker.
- 3 Dec: Telegram merged to main (founder OK, other session). My a736c6d (mix_only subjects in picker.pool) would
  have let Telegram post philosophy / HG items without a subject label; fixed on the Telegram side:
  tools/social/telegram_post.py keeps only subjects in SUBJECT_AR (maths, physics, SVT), 19 tests OK. RULE: a new
  science subject key in the pools needs its official Arabic name in SUBJECT_AR or it never reaches Telegram.
  Remember for Job 5 (channels): filter by subject key too; HG items include OPEC+/Francophonie cards - check tone
  before any public channel post.
- 3 Dec: founder asked for the Daily 5 skip list of 3012/3013 -> C:\kampuslink-content\fix\daily5_skips_3012_3013.csv
  (99 cards: 69 options_invalid = duplicate answer choices, 30 figure = not broken, figures not shown in Daily 5).
## 3 Dec night - OVERNIGHT MODE (founder asleep; queue in docs/claude/MORNING_TODO.md; no prod SQL / deploy / main)
- Skip list 3012/3013 done earlier (C:\kampuslink-content\fix\daily5_skips_3012_3013.csv).
- SQL 107 university username filter (make_107.py, md5 50 f2da6bb31e7b6db6c268275dd29be1ad -> e6342b33117db79eb3a83666885287c9)
  + test 108: local t107 (complete_onboarding from file 50): before 107 a bad name passed the filter, after 3/3.
- Job 5 code: SQL 103/104 (members) + 105/106 (channel pushes, push_channels_enabled OFF; test full with clock -6h),
  channel builder + weekly workflow step, kl-channels Worker (DO per channel), app pages + repo + onboarding join step
  + Channels-for-you card + push tap; CI c67059a green 506. Screenshot test test_screens/channels_test.dart.
- The app was quit mid-night: local Postgres restarted (pg_ctl -D <old scratchpad>/pgdata -o "-p 5499"), long fsync.
- Job 6: kl-challenge Worker (9a36e92): DO per challenge 48 h, items = ids only, Worker reads question text from CDN
  lesson files (daily5_sources for manifest paths), preset titles, get_me for username, preview public. Tests 4/4.
- Job 5 finished: screenshots job5_* (list, feed, poll with real %, sample counts in the test only); fixes from
  them: content keeps its own direction per text (ContentText), report button font, poll % gap. Analyzer + 509 CI.
- Job 6 app (ea503ca..7c995ae, CI green 509): /challenge/new, /c/:code (web = ChallengeLandingPage + Play referrer
  link, app = ChallengePlayPage), App Links intent filter (autoVerify; needs assetlinks.json with the Play app
  signing SHA-256 -> morning list), pendingLink kept through onboarding, play_install_referrer read once at start,
  share_plus 13 share card (RepaintBoundary PNG) + link, p2_challenge flag (Home button, lesson end, Daily 5 done),
  answers -> answer ops. Screenshots job6_*. Worker decodes UTF-8 always (repos too).
- Job 7 (b30318c..715c5b4, CI 514 green): lib/data/unlock/unlock_stages.dart (UnlockRules byAction/byTime, config
  app_config unlock_stages {streak_for_4, streak_for_5, study_days_for_3, fallback_days{2,3,4,5}}, prefs unlock_v1,
  initUnlock(prefs) in main BEFORE sign-in: auth_last_uid present = existing student = everything), studied() on
  lesson done / challenge played / Daily 5 (daily5Done), stage only up, stage_reached event, one "New" snackbar per
  session, Settings switch (existing showEverything string), debug "+1 day" in Profile debug. Gating: channels icon +
  card stage 2, challenge entries stage 3, stage-1 Home max 2 spotlight slides. Stages 4/5 features (board, leagues,
  groups) do not exist yet: nothing to gate.
- Home fixes found by job7 screenshots: no token / failed home provider -> error state, never endless skeletons.
  (job7 screenshots still show placeholders in the test setup; the stage difference is what they show.)
- Overnight done: everything in docs/claude/MORNING_TODO.md (SQL A 103/104, B 105/106, C 107/108; deploy yes/no
  kl-channels + kl-challenge + kl-push + kl-home + daily5 workflow; Play SHA-256 for assetlinks.json).
- 3 Dec: founder sent the Play app-signing SHA-256 (classical + hybrid_classical): web/.well-known/assetlinks.json
  committed (9e103dc). Live only with the main merge after the phone test. CHECK after deploy that
  https://kampus-link.com/.well-known/assetlinks.json is served (Workers static assets + dot-folder in build/web).
- 3 Dec: founder ran 103 + 104 (ready, 5/5) on production.
- 3 Dec: founder ran 105 (ready, switch false) + 106 (ALL 5 PASSED, full check) on production.
- 3 Dec: Telegram kick (fix/telegram-kick 8a6780c: telegram_kick.js + test + 3 lines in scheduled) copied into kl-push on this branch; 17/17. Any kl-push deploy from here keeps it.
- 3 Dec: founder ran 107 (ready) + 108 (ALL 3 PASSED) on production. All morning SQL (A, B, C) done.

## 3 Dec - responsive check (commit db34e33, CI green)
- New test_screens/responsive_test.dart: 13 Phase 2 screens x small 320x568 / phone 360x780 / big 412x915 /
  tablet 800x1280 x text 1.0/1.3 x ar/fr. Fails on any overflow. `--update-goldens` writes
  docs/claude/screens/resp_*_{small,tablet}_{lang}.png (text x1.3).
- Found + fixed: stream pick overflowed on a small phone with large text (now scrolls) and broke words
  ("expérimentale/s"); new WholeWordsText shrinks the name a little instead of breaking a word.
- Tablet: everything fits but simply stretches full width (no tablet design). Fine for launch; option later:
  cap content width ~600 dp on wide screens.
- Phone test: Android Settings > Display > Font size to the largest, open onboarding: names whole, page scrolls.

## 4 Dec - responsive v2 + upload prep 3008/3009 + TM + other streams (branch feat/phase2-design, CI green b9c3190)
- Responsive test v2 (test_screens/responsive_test.dart): 21 screens (pages with fake servers) x 9 sizes (360x640,
  320x568 display-large, 390x844, 430x932, fold 344x882 / 673x841, tablet 800x1280 + landscape, phone landscape) x
  text 1.0/1.3/1.6 x ar/fr/en. Reports OVERFLOW, CUT ("..."), TAP (<48dp at 360x640 x1.0). Now: none/none/none.
  Fixed: milestone + username scroll; channel names wrap (list, suggested card, feed header); reactions 48dp tap
  area; challenge link 48dp. Not covered: old 1.4 screens (lesson reader, modules, profile, store).
- SQL 109/110 (RUN THIS given): modules 3008 ARAB / 3009 FRAN, owner SE, links M + TM(76), kl_module_meta names.
  Local test t109 (shim local_test/shim_langmods.sql): 4/4, twice-safe, stops if ids used.
- SQL 111/112 (TM open, NOT handed over yet): links 3005/3012/3013 -> 76, kl_offers 76 3AS. English 3007 not
  linked (TM paper check pending). No TM coefficients (no official source found: MESRS circulaire 2025 has none;
  secondary sites disagree). TM sees M's physics readiness bar (coef 6) because bac_subjects is read across streams.
  TM has no Daily 5 (bacStreamProvider = se/m only).
- App: TM tile in the stream picker (open when the server offers MTM); "Other streams · soon" sheet for GE/LP/LE
  with Notify me (join_waitlist + local entry); waitlist daily check also fires when a bac stream becomes active.
- BUG FOUND + FIXED (new app only): bac downloads kept only 'ar' (+en) -> French lessons (fr+en) arrived EMPTY.
  withLessonLanguages() adds a lesson's own language. 1.4.0 phones still have the bug -> 3009 must wait for the new
  build or be hidden (founder decision).
- Importer + cdn_publish write UTF-8 themselves (kampuslink-content d39f495).
- Later: renderer underline style (bac "underlined words").
- Housekeeping: a `dart format lib` touched 33 unrelated files incl. shop_page.dart (format only); reverted in
  f808ef6. Never format the whole lib again.

- 4 Dec: founder ran 109 (2|2|4|t) and 110 (ALL 4 PASSED) on production. 3008 upload unblocked; 3009 held (1.4.0 empty-French bug).

## 4 Dec - 3008 upload stopped ('story' sets)
- learn_card_sets_kind_check allows only mystery / explainer / quiz_chain. The app (1.4.0 too) knows slide roles
  hook, clue, step, commit, reveal, quiz, takeaway. A quiz slide needs a nested question {prompt, options,
  correct_index, explanation}.
- The 3008/3009 sets used kind 'story' + role 'question' with options at the top of the slide: wrong in DB AND app.
  Decision: no SQL. Content session regenerates sets as kind 'explainer', last slide role 'quiz' (same shape as
  mining 841 sets). Works in 1.4.0.
- import_content.py (content repo 094b057) now refuses unknown kinds/roles in the dry-run check, before any write.
- Re-run is safe: lessons found by module_id + position (chapter*100+episode) and PATCHed (920-922 reused, stay
  draft); sets upserted on module_id,ref; cards/questions patched by position.
- 3009 lessons 923-925 stay draft until launch day.

## 4 Dec evening - FOUNDER: build everything before his one phone test (AUTOPILOT_NB_BRIEF.md, BUILD_PLAN_10DEC.md)
- Merged origin/main into the branch (fdd5c6a): reliable Telegram (theirs), deploy.yml removed (as on main), our
  daily5.yml (channels) + kl-home kept. Telegram tests 19/19, Daily 5 12/12.
- SQL 113 AUTOPILOT + test 114 (local t113 5/5 twice, rollback ok): kl_autopilot_alerts, autopilot_alert_once,
  autopilot_watch_state, autopilot_weekly_summary, autopilot_pause_push_kind, app_config push_kind_caps /
  push_paused_kinds. NOT handed over yet.
- INCIDENT 4 Dec: Telegram posted nothing today (poll missed). GitHub cron: last scheduled run 10:21 UTC. The kl-push
  Telegram kick is on the branch only (deployed kl-push = 1 Dec version) -> deploy kl-push + GH_DISPATCH_TOKEN.
- Subagents (worktrees): responsive test of the older screens; Maghrib table + school calendar 2026-27.
- kl_daily5_results.stream: TM ('mtm') is stored as 'other' (75 maps unknown streams) - fine, stats only.
- kl-push watcher (8472276, 0f935f4): autopilot.js replaces telegram_kick.js. dispatch telegram 06-22 / daily5.yml
  (Sun 04:00 or horizon < today+50, hourly) / autopilot_check.yml (09-13 + 15h hourly until check.json ok today);
  hourly watch 06:00-22:59 (Daily 5 files, Telegram sent.json on telegram-state, pushes 0 at 21h vs 7-day avg,
  kl-home via service binding HOME, check.json); circuit breaker per kind (push_kind_caps); alerts once/day via
  autopilot_alert_once (no 113 = no alert); Sunday 09:00 summary. 26 node tests (npm test hangs on this PC: run
  node --test --test-reporter=tap per file).
- tools/autopilot: check_days.py (D+1/D+2: Daily 5 per stream, Home, channels when on, Telegram build, NB when on;
  --backup: tomorrow's broken Daily 5 = newest good file of the last 14 days marked backup, Home default),
  alert.py (TELEGRAM_BOT_TOKEN + FOUNDER_CHAT_ID), autopilot_check.yml (09:00 + 15:00, re-runs picker for D+2,
  uploads check.json max-age 60). Alert steps added to daily5.yml + telegram_daily.yml. Real CDN run: ALL READY.
- Subagent merged (b7d6d51): Maghrib table 2026-27 (NOAA +3 min, round up; marw.gov.dz 17/19 exact, 2 x 1 min),
  calendar_2026_27.json (term-1 exams 6-10 Dec, winter break 18 Dec-2 Jan, spring 19 Mar-3 Apr, 3AS term-3 9-13 May,
  Ramadan 8 Feb-9 Mar unconfirmed, BAC/BEM null). Term-2 exams conflict (El Bilad 2-8 Mar used, Awras 7-11 alt).
- SQL 115/116 (make_115.py; md5 105 e38718b9... -> 1bc312ab...): kl_prayer_times (365), kl_calendar_days (49),
  _push_quiet_reason(ts) night/school/maghrib; push_batch +1 line. Local t115 OK (x2, 4/4 x2, rollback, guard).
- day_sim.py + day_plan.json + nb_schedule.json (rotation, shared_epoch 2026-12-14). crosscheck_sql.py: 105,120
  moments, 0 different. Printout docs/claude/DAY_SIM_5_DAYS.txt. Findings: (1) 20:30 Daily 5 phone reminder rings at
  the Night Battle start; (2) from ~May (Maghrib ~19:56) the 20:20 NB reminder is in the Maghrib window -> season time.
- NOT handed over yet: 111/112, 113/114, 115/116 (founder reviews first). Workflows + tools/autopilot must go to main
  (workflow-only commit, founder OK); kl-push deploy needs founder go.

## 4 Dec late - secrets + responsive fixes
- Founder set secrets: kl-push GH_DISPATCH_TOKEN, TELEGRAM_BOT_TOKEN, FOUNDER_CHAT_ID (GitHub token label "kl-push dispatch2");
  GitHub FOUNDER_CHAT_ID (checked: present in `gh secret list`). Live kl-push is still the 1 Dec code, so nothing uses
  them until kl-push is deployed from feat/phase2-design (needs founder OK). First alert test = after that deploy.
- Merged worktree-agent-a0d77d99635067af4 (responsive test of 9 older screens, 5 fixes): math_text InlineScroll
  (short inline formula scrolls when wider than the line, keeps baseline; LTR so Arabic opens at formula start - the
  exam-paper part is a LIVE-app bug), exam_step_page 320px x1.6, profile stat labels 2 lines, chapter titles 6 lines.
  Flagged not changed: Arabic lesson heading 37dp long-press target; FilledButton text has no font (system font, not Cairo).
  analyze clean; responsive + render tests re-run after merge (see next entry for result).
- Re-run after merge: responsive + render tests 192/192 pass; merge pushed.

## 4 Dec night - Night Battle part 1 (commit dba44df, pushed)
- Founder says all 4 secrets are set (kl-push GH_DISPATCH_TOKEN/TELEGRAM_BOT_TOKEN/FOUNDER_CHAT_ID via dashboard; GitHub
  FOUNDER_CHAT_ID seen). wrangler from this PC (and his) cannot reach the Cloudflare API (fetch failed / connect
  timeout); `wrangler secret list` printed [] = same network problem. Deploys from this PC will fail until fixed
  (360 Total Security / network) -> deploy kl-push / kl-live via GitHub Actions instead.
- Merged origin/feat/live-backend (kl-live engine; SQL 68 already live since 29 Nov). kl-live.yml deploys only on
  pushes to feat/live-backend: our /live/next?stream= change is NOT deployed yet.
- tools/nb/build_nb.py: games for 60 days -> private live/games/<id>.json (answers), private live/schedule.json,
  public v1/nb/<day>.json (no questions/answers: id, streams, subject, n, rounds, starts_at, replay_until),
  v1/nb/index.json (ids, 60-day no-repeat), v1/nb/schedule.json. Ids nb-<day>-<stream> / nb-<day>-all (shared Tue).
  nb_schedule.json now has "subjects" (physics = modules 3002/3012, chemistry = 3003/3013) and "rounds".
  Only 4-option questions (kl-live needs 4; many quiz questions have 3 -> skipped). Middle round named 'bac' only
  when every question has a real bac year, else 'core' (app must handle 'core'). Dry run on the real CDN
  (5-18 Dec): 12 nights built se+m; mtm none until SQL 111 + TM content; shared nights fall back to hg (no
  arabic/french content; eng exists). Exam week 6-10 Dec -> 10 questions.
- arm_nb.py arms games of the next 36 h (skips already-armed, never within 15 min of start) ONLY when enabled.
  night_battle.yml: tests, build, upload private first then public, empty kl-live schedule while switched off, arm.
  kl-push autopilot dispatches it 05:00 + 13:00 Algiers (GitHub cron backup 05:40/14:00). Workflows run from main:
  nothing runs until the founder OKs the main commit.
- Unknown: whether the GitHub CLOUDFLARE_API_TOKEN can write to bucket kl-live-private (first run will tell; alert).
- check_days nb_problems now reads 'n' from the public file.
- Next: app Night Battle screens (lobby/game/results/replay), reminders (local 20:20 + FCM topics), DO usage alert.

## 4 Dec late night - FOUNDER ANSWERS (via lead) + jobs on main
1. YES workflows + tools on main -> done: main 340dd26 + YAML fix (autopilot_check.yml had ': ' in a plain value;
   GitHub showed it by path with a 0 s push failure). On main now: autopilot_check.yml, night_battle.yml, daily5.yml
   (channel feeds + alert), telegram_daily.yml (alert), tools/autopilot, tools/nb, tools/channels. Temp worktree
   branch ops/autopilot-nb-jobs (local only). Trial run of night_battle.yml dispatched (switch off).
   night_battle.yml: while switched OFF it does NOT upload v1/nb/index.json, so days are rebuilt every run until launch.
2. YES deploy kl-push via kl-push-deploy.yml, but ONLY AFTER the founder ran 113/114 and 115/116.
3. Telegram catch-up 4 Dec: NO (skip). Closed.
4. 20:30 clash: APPROVED default - on Night Battle nights the phone skips the 20:30 Daily 5 reminder for students who
   set the NB reminder; the 20:20 NB reminder text mentions the Daily 5. (app work, exact-time notifications)
5. Maghrib near 20:00 from ~May: seasonal NB time (e.g. 21:00 late spring) in PART 2, not now.
6. Testing: every switch ON for the founder's account ONLY (app_config p2_* accepts a list of user ids), never true
   for everyone; TEST_ALL.md lists each switch.
- Trial run night_battle.yml on main (run 47401099778): SUCCESS incl. writing kl-live-private (GitHub CF token can).
  CDN v1/nb/2026-12-13.json = se+m physics 15 q, no answers; v1/nb/index.json 404 (correct, switch off). It took
  ~15 min (180 single wrangler uploads) -> main dc60d59: switch off = no private game files, public day files only
  when changed vs CDN (tools/nb/changed_days.py). nb tests 13.
- Founder given 113 -> 114 -> 115 -> 116 run steps; waiting for "SQL done", then deploy kl-push via kl-push-deploy.yml.
- 4 Dec ~19:55 Algiers: founder ran 113 (t|4|t|t), 114 (ALL 5 PASSED), 115 (365|49|t|t), 116 (ALL 4 PASSED) on
  production. push_batch is now the 115 version (quiet times live).
- kl-push deployed from feat/phase2-design via kl-push-deploy.yml: dry run 47403345052 ok, deploy 47403512161 ok at
  18:59 UTC (binding HOME = kl-home). Autopilot live from the 20:00 tick. Expected first alerts tonight: Telegram poll
  not posted today (4 Dec incident) and probably "status missing" (first 09:00 check is tomorrow).
- 20:00 tick: kl-push dispatched telegram_daily (run 47403759429, 20:00:43): card SENT (message 15, m maths c:6396); run red once on purpose (health: 13:00 poll not sent) -> alert step ran (founder DM). GH_DISPATCH_TOKEN + FOUNDER_CHAT_ID + bot token confirmed working.

## 4 Dec ~21:00 - FOUNDER: build the remaining app parts (via lead)
Order: 1 Night Battle screens (lobby/game/results/replay, reactions + mute, core/bac rounds, Bac Night badge, real
games), 2 exact-time reminders (local 20:20 NB + Daily 5 slot, quiet/school/Maghrib on the phone, FCM topics
nb_se/nb_m/nb_mtm/nb_shared from the game alarm as backup, no double alerts, Settings toggles), 3 Games A-G (H only
if time, else January). Before "READY TO TEST": real content everywhere (Daily 5 SE/M/TM, channel posts, NB armed for
test nights, worlds with real questions, 3008 published by the founder), every switch ON for the founder only
(fingerprint list), ONE internal-testing build + TEST_ALL.md (2 sittings, what/when), full CI + screenshots ar/fr +
responsive + day simulator + launch regression green. Then ONE message "READY TO TEST". Target 10 Dec evening; say on
9 Dec what will not make it (stays off).
- 3 worktree subagents started 4 Dec ~21:00 from feat/phase2-design 3d65de7: Night Battle screens (+ maybe kl-live
  /replay endpoint), exact reminders (+ kl-live FCM topic send at the lobby alarm, needs secret FCM_SA on kl-live),
  Games A-G (worlds built in the app from cached duel pools). New strings files nb_strings / reminder_strings /
  games_strings. Shared file nb_reminder_pref.dart API fixed in both briefs. Merge order: reminders, NB, games.
- Alert fixes: main 3d65de7 (Telegram no double alert); kl-push poll wording fix waits for the next kl-push deploy.
- 4 Dec ~21:15: founder ran 111 (t|5|2|t) + 112 (ALL 5 PASSED). TM OPEN in production (pickable in 1.4.0 too). daily5.yml dispatched (dry_run=false) to write the mtm files.
- daily5 run 47408563760 OK: v1/daily5/mtm 60 days (2026-12-04..2027-02-01), 5 q/day, subjects phys + hg only (no TM maths module linked; Arabic/French join when published). Channel feeds rebuilt too.
- Session restart: the 3 helpers stopped mid-work (nb-app 2ef3192 + uncommitted; reminders-exact 58ed2c7, cbeac34 + uncommitted; games-ag uncommitted only). All 3 resumed with 'commit first, then finish'.

## 5 Dec - founder additions + reminders merged
- Founder added: (1) Home spotlight game slides (play_bot, new_world, night_battle moves to front 60 min before 20:30,
  challenge_friend, bac_night; ORIGINAL illustrations, no text baked in, WebP ~40 KB on R2, max 5, real numbers only,
  counts < 10 hidden, slide gone once acted on, only for unlocked features) -> LEAD does it after the merges.
  (2) Figures allowed in games/NB/challenges if readable at 360x640 (figure on top, pinch zoom, +5 s, NB preloads
  figures in the lobby); kl-live 3-option questions. (3) NB live board after each question (own rank big "#12 of 340
  up 5", top 10, neighbours, friends, streak, speed bonus), podium + personal best + league points + Bac Night badges.
  (4) Seasons/divisions if time, else January. -> NB helper got 2-4 + kl-live; games helper got the figure rule.
- b04744c builder: figures.py readability rule (text >= 10 dp, height <= 300 dp at 328 dp; inline SVG only),
  3-4 options, game file `fig` (inline asset) + `figs` (indexes). Daily 5 unchanged. nb tests 15.
- Merged reminders-exact (commits 58ed2c7..e8cc158): quiet_rule.dart (= day_sim, 2,743 cases), exact_plan,
  nb_alarms, nb_reminder_runner, exact_reminders, settings rows on the reminders page, "Messages from Fhemt" switch
  (off = removes the phone's server push token), kl-live src/nb_push.js (data message per topic at lobby open,
  secret FCM_SA on kl-live NEEDED - founder). Switches p2_exact_reminders, p2_night_battle.
  OPEN FOUNDER DECISION: dede0ac adds SCHEDULE_EXACT_ALARM (previous engineer had removed it: "Play policy: never
  exact alarms"). Never USE_EXACT_ALARM. Android 14+: user must allow it; fallback inexact. Revert dede0ac if NO.
  Other open: summer Maghrib vs 20:20 (part 2, already decided); Settings text "20:20" fixed.
- FOUNDER 5 Dec: exact alarms YES with conditions: SCHEDULE_EXACT_ALARM only (never USE_EXACT_ALARM); ask only in
  context (Remind me / setting a Daily 5 time) with one line why, never at first launch, never repeatedly; not allowed
  -> inexact + Settings button; check canScheduleExactAlarms before scheduling + react to permission change; BEFORE
  the Play submission check the Play Console declaration for this permission and tell the founder what to fill in.
  Done: lib/features/reminders/exact_ask.dart askExactInContext (once, key exact_alarm_asked_v1), hooked after the
  Daily 5 time picker and the slot prompt; NB "Remind me" must call it (told the NB helper); app resume ->
  recheckExact() replans when the permission changed (no native broadcast receiver: resume covers "allow in settings
  then come back").
- Merged games-ag (10 commits) -> 7e690d7 (phase2_flags conflict: kept both sets). DuelPoolStore downloads chapter
  pools from the CDN (sha256, cached in the phone DB). Worlds today: SE 3001-3004, shared 3005-3007, M 3011-3014;
  TM none. Figure rule (lib/data/games/figure_check.dart = tools/nb/figures.py): 0 of 49 SVT pool figures pass
  (fonts ~4-8 dp at 360) -> CONTENT PIPELINE: bigger SVG fonts needed before figures appear in games/NB.
  Not done in games: templates, "new world" notes, mastery/seasons, nightly timer job, Daily 5 no-timer, raster figs.

## 5 Dec (later) - spotlight game slides + Night Battle merged
- 5f43546 spotlight game slides: lib/ui/fhemt/home/game_spots.dart (gameSpotSlides: play_bot = labelled bot at the
  suggested level, only after a first game; new_world = first open-but-unplayed world of the last module played;
  night_battle / bac_night = tonight's game (bac_night flag from the day file, else Thursday), shown all day,
  FIRST from 60 min before with a live countdown, gone 30 min after start; challenge_friend = ONCE (id g_duel), the
  Home button stays). No counts on any game slide. Acted-on ids kept on the phone (lib/data/home/spot_acted.dart,
  pref spot_acted_v1, last 100); server slides use it too now. Pictures: tools/home/make_spotlight_images.py --games
  -> tools/home/spotlight/game_{robot,world,night,bacnight,duel}.webp (7-12 KB, original robot + cartoon students,
  no text). Uploaded to R2 v1/home/img by kl-home-deploy.yml ONLY when pushed to main (tools-only commit, pending).
  Until then slides show the drawn colour + icon art. Pictures cached on disk (spot_image_cache.dart, refresh daily).
- Merged nb-app (agent): lobby, game (live board, reactions, figures, 3-4 options), results podium, report,
  labelled replay, routes /nb..., notification nb:<id> -> /nb. kl-live: /replay, board data, +5 s figure, sol/fig in
  report. NEEDS kl-live deploy (only from feat/live-backend via kl-live.yml).
- Home: Night Battle card hidden while tonight's game is a spotlight slide (no double); card still shows replay days
  and after the slide was tapped.
- Open (agent notes): seasons not built (January); league = one shared league named 'se' (host.js g.stream is
  unset for NB) - decide per-stream vs one league with seasons; division names in league.js (bronze..platinum..
  legend) vs founder's (Bronze, Silver, Gold, Diamond, Bac Legend) - founder to choose; friends highlight skipped
  (app has no friends list).
- test_screens/home_daily5_test.dart job3 goldens were ALREADY failing before today (home stays on skeleton: no
  homeFetch override in that test); job7 goldens updated for the new challenge slide.

## 5 Dec (night) - founder answers + switches
- FOUNDER 4+5 Dec: ALL 13 app-side p2_* switches ON for EVERYONE (true). 1.4.0 reads no p2_* key (checked
  origin/main lib/), no server job reads them. SQL 117 (run) / 118 (test, 5 checks) / 117_ROLLBACK (founder-only
  lists; never hand out). Local Postgres: 117 twice, 118 5/5 PASS, other keys untouched, rollback OK.
  p2_lite_default untouched. p2_live_duel: not built, no key. KEEP OFF until launch day: French 3009 publish,
  SQL 95 streak "qualify", Supabase anonymous sign-ins.
- Also OK now (founder): NB armed on the server (nb_schedule.json enabled -> needs a main commit + kl-live deployed
  first so 3-option/figure games are understood), channel pushes, TM open (111 already run).
- c7e92e2 on main: 5 spotlight pictures + script; kl-home deploy OK; all 5 on files.kampus-link.com/v1/home/img (200).
- Arabic 3008 already published (CDN version 4136). French 3009 stays draft.
- Divisions (founder): Bronze, Silver, Gold, Diamond, Bac Legend. a8d0e13 kl-live league.js DIVS = 5 (platinum
  dropped; stored 'platinum' counts as gold). One shared league kept; per-stream decided with seasons (January).
- Figures: launch without figures. docs/claude/FIGURES_FIX.md written for the content factory.
- FCM_SA on kl-live: steps sent to the founder (dashboard, same Firebase service-account JSON as kl-push).

## 5 Dec - deploys, Night Battle ON, own-domain servers
- kl-live deployed from feat/live-backend (122700d = our kl-live folder; 35 tests). FCM_SA set by the founder.
- SQL 117 run by the founder: all 13 p2_* = true, 118 5/5 PASS.
- Night Battle ON: main 2b3281b (nb_schedule enabled + builder with figure rule / 3-4 options) + 46ee52f (test fix).
  night_battle.yml run OK: 60 days built, nb-2026-12-05-se + -m (maths 20:30) ARMED. Public day files: no answers.
  TM: no game on maths/physics-only nights where TM has no content (Dec 5).
- FOUND: kl-challenge + kl-channels had NEVER been deployed (workflows only on our branch). Founder OK -> main
  268925b, both deploy jobs green.
- FOUND: *.workers.dev mostly unreachable from the founder's PC (Algeria) while kampus-link.com always answers.
  Founder added custom domains: live / home / channels / challenge / push .kampus-link.com (all answer).
  App (feat/phase2-design): lib/core/net/host_fallback.dart, every server call goes to our domain first and to
  workers.dev once on no answer; NB WebSocket too. Old addresses kept (old app + fallback). TEST_ALL must include
  mobile data AND Wi-Fi checks for Home / channels / challenge / Night Battle.
- Watch: after the next deploy of each Worker, check its custom domain is still attached (wrangler.toml has no routes;
  dashboard domains should survive a deploy).

## 5 Dec - content check + channels
- Content check: Daily 5 SE/M/TM real through Feb (5 q/day). Subject channels SE/M maths/physics/svt 152 posts to
  3 Jan. NB: game every night but Friday, TM skips maths Saturdays. Worlds: SE/M/shared; TM via 3012 + 3005.
  GAPS found: official + countdown channels empty; no TM channels.
- 89f9dfb (branch only): TM physics channel (build_channels STREAMS += mtm); new post type 'note' (NoteCard, no
  replies); founder posts from tools/channels/data/manual.json (repo, default; CDN manual.json as before if absent);
  "pinned" founder posts stay past the 7-day window. make_founder_posts.py: Official 3 pinned notes, Countdown
  27 Sunday notes "about N weeks" + "date not announced" line (provisional bac 2027-06-13, app_config bac_date).
  Review sheet docs/claude/CHANNEL_POSTS_REVIEW.md sent to the founder. ON HIS OK: commit tools/channels (+data) to
  main -> next daily5.yml run publishes. NOTE: 1.4.0 never shows channels; the new app shows 'note' posts.
- PUBLISHED (founder OK): main 46731ff + daily5.yml run 47451010311 OK. CDN: 9 channels incl. mtm-physics (152 posts); official 3 notes; countdown 5 notes in window (Sundays, from 6 Dec 09:00).
- 5 Dec night: SIGNED AAB 1.4.1+15 (founder asked). build/releases/kampuslink-1.4.1+15.aab, commit 6a09ae2. Upload cert = 1.4.0 release cert (SHA-256 4E:2B:E2...CD:97). key.properties BOM removed. Root .gitignore: **/*.jks, **/*.keystore, **/key.properties. Founder uploads to Internal testing himself.

## 6 Dec - founder order: TEST_ALL, checks, MORNING_TODO
- TEST_ALL.md written (2 sittings: afternoon 1-9, evening Night Battle 10 + next-day replay; data AND Wi-Fi).
- CI was red since 4 Dec on ONE step: tools/social telegram_post --dry-run printed Arabic to the Windows runner's
  cp1252 console (UnicodeEncodeError). Fix 3477412: stdout.reconfigure(utf-8) in main(). Flutter tests were green.
- Day sim (6,7,8,10,11 Dec + 24 Dec holiday + 20 Feb Ramadan): as planned. Known CHECK: the after_dinner 20:30
  Daily 5 reminder rings at the NB start (student's own choice; left as is, told founder). Ramadan 20:30 = tarawih
  (founder decides, part 2). Sim prints "MTM: maths" on Saturdays; the builder skips it (live 2026-12-12.json: se+m only).
- Custom domains: live/home/channels/challenge/push all answered by the Workers (6 Dec).
- kl-push: live = 140033c (deploy run 47403512161, 4 Dec). Branch differs only by 23b168a (founder alert wording).
  Re-deploy = founder yes/no in MORNING_TODO.
- MORNING_TODO.md rewritten: READY TO TEST line + only current founder actions.
- SQL 111-116: all already run 4 Dec, nothing pending for the advisor.

## 6 Dec - founder phone test of 15 (20 items) + 5 Dec night orders
- 20 items done by 4 worktree agents, merged (b78f17c): 700 tests pass, analyze clean. Details: LEAD_UPDATE_6DEC.md.
- Debug APK for a 360x800 emulator (AVD fhemt360, 720x1600 @320) stalled 2 h: disk-bound, 8 GB RAM. Stopped. Likely 360 Total Security.
- Founder 5 Dec night: Turnstile hostname added; kl-push REDEPLOY yes -> run 47567932609 from b78f17c, 25 tests,
  version 81d74fd0, crons */15 + 10 23, push.kampus-link.com still 200. NO build until the founder says.
- New jobs (worktree agents): NB reminders did not arrive (cause + battery opt + founder test button); low-end
  crashes/ANR (Crashlytics, isolates, lite auto, startup); Reels cards + new Me + live dot; games replay + Arabic
  games + report a mistake everywhere. Ramadan time + subject colours/theme.json: January.

## 6 Dec - founder late orders (5 Dec late list), job A merged (aeffe74)
- Channels joined in onboarding not on Home. Real cause: MyChannelsController.build() started refresh() (get_my_channels) at the same time as the set_channel joins; the stale server list replaced the phone list (lib/data/channels/channels_repository.dart). Also Home hid channels before unlock stage 2. Fix d58cb56: local-first joins + own small queue (newest tap wins, outbox back-off, survives restart, stale answers ignored), Home "My channels" row at every stage. Tests test/data/my_channels_test.dart (5).
- Offline 6775b94: one OfflineFrame strip in app.dart (every page); NB game "Connecting" 5 s rule + message; Daily 5 never-downloaded and challenge link pages follow the 5 s rule. Tests test/features/offline_cases_test.dart (5). Founder sheet: docs/claude/OFFLINE_TEST.md.
- Job C merged (1ea687b): subject palette light/dark in lib/ui/fhemt/tokens.dart (context.fc.subject), contrast test test/fhemt/subject_palette_test.dart (52); one colour per subject on Study list, subject page, lesson, Play map, game, result, episode, Reels chips, Me, NB; NavSubjectScope tints pill/rail (phones: pill hidden on pushed pages, so only tablets see it); Home Continue row = 2 lines; title styles; NB top-10 Arabic score glued to name fixed; screenshots now ar/fr/en + x1.3 + NB board (105). Review: docs/claude/UI_REVIEW_6DEC.md.
- Job B merged: SQL 119 (channel push ON) + 120 test; 121 (Ramadan quiet rule, app_config 'ramadan' 8 Feb-9 Mar 2027 ESTIMATED, push_batch -> _push_batch_at(p_now), channel_push_test_me RPC + kl_channel_push_tests, NB 21:45, slots 21:15/22:15/22:45, night quiet 23:30) + 122 test. Local PG all pass. Generator tools/sqlgen/make_121.py. kl-push autopilot.js: no "no push today" alert on Ramadan days (deploy after 121). App: lib/data/reminders/ramadan.dart, quiet_rule, exact_plan, remind_doctor "Test channel push". Day sim: docs/claude/DAY_SIM_RAMADAN.txt.
- c474084: reminder times SHOWN as they ring on Ramadan days (slot sheet, Home, exact ask).
- kl-live: 19c44ca (NB push retry/label) + 66b3426 (armStatus starts_at) cherry-picked onto feat/live-backend in $TEMP/kl_live_wt (df11778, 0af7b78), 39 tests pass. NOT pushed: a push to feat/live-backend = deploy. Needs founder yes.
- 6 Dec final: HEAD 17a00eb pushed. Full suite 853 pass / 1 skip; analyze clean; screenshots 72 tests, 105 files. Update: docs/claude/LEAD_UPDATE_6DEC_NIGHT.md; MORNING_TODO + TEST_ALL (NEW IN 16) updated. Waiting: founder GO for build 16, SQL 119-122 via advisor, kl-push + kl-live deploy yes/no, Play vitals screenshot, Telegram 20:00-in-Ramadan decision.

## 6 Dec (night) - 119-123 live, kl-push redeployed
- Founder ran 119/120 and 121/122 (all passed) and 123 (check row all true). 73c35ce merged and pushed.
- 124 failed in the founder's SQL editor with "too many parameters specified for RAISE" because of a typo in MY chat
  paste only (line 277 'ALL 10 PASSED' instead of 'ALL % PASSED'). The repo file is correct and the rest of the paste
  was identical to the files (checked by diff). Nothing ran, because the block failed to compile. Founder to re-run with % fixed.
  Lesson: paste files byte for byte; never hand-edit a RAISE line.
- kl-push redeployed from feat/phase2-design (run 47586188510, success), with the founder's yes.
- 125/126 (advisor notes: Fhemt fallback title, safe study_time, channel push spacing 1 per run / 60 min / Ramadan
  combined, helper-grant confirmation) are being written in a worktree job. Do NOT build 17.
- 6 Dec 01:15 founder: BUILD NOW. Founder re-ran 124 with the fix: ALL 10 PASSED. 125/126 done on branch
  worktree-agent-aae3b733e349142da (82601cd SQL, af43025 day_sim + founder panel 'spaced'); NOT merged, NOT in 16.
  After 125 the old tests 120 T4 / 122 T7 / 124 T7 fail by design (they expect 3 channel pushes in one run).
- Pre-build: analyze clean; flutter test 854 pass; test_screens: 208 golden diffs were stale pictures + clock times
  (NB "now+3h"), refreshed with --update-goldens; channels_test needed connectivityProvider faked (591e833). All green.
- SIGNED AAB 1.4.1+16 built (Gradle 16 min), commit 591e833: build/releases/kampuslink-1.4.1+16.aab. Manifest checked:
  versionCode 16, versionName 1.4.1, package com.kampuslink.kampuslink. Cert SHA-1 AF:0A:47:...:59:86 (upload key, same as 15).
  Founder uploads to Internal testing (steps in MORNING_TODO.md). Next build = 17 (+125 app part).

## 6 Dec (day) - founder list A-G while he tests 16
- 125/126 merged (1ff58a8); advisor pack docs/claude/ADVISOR_125_126.md (full SQL copied by script, checked identical). Not run.
- Icon approved by founder ("oky") -> feat/fhemt-brand-icon merged (01914e9): vector adaptive icon + monochrome,
  notification icon (same res name ic_stat_kampuslink), animated Android 12 splash + "Bac 2027" branding,
  launcher label @string/app_name (Fhemt / ar فهمت), FhemtLogo in app. pubspec launcher_icons/native_splash
  config removed on purpose (would overwrite vectors). Bac year: tools/brand/build_brand.py (SPLASH_BAC_YEAR.md).
  web/ favicon untouched (live site). Not verified on a phone yet.
- Jobs on branches (session restart cut them; resumed): fix/crash-anr, feat/university-frozen, store-play-listing,
  polish-weaker-6dec. Merge after each reports + full tests. Build 17 only on founder GO after his bug list.
- 6 Dec night: founder ran 125 (ready true). 126 FAILED on prod: 23514 user_reminder_state_step_check (step 0..4) vs
  prod push_missed_days with 5 entries -> a student at step 4 makes the WHOLE push run fail (live from ~22 Dec).
  127 (cap step at 4) + 128 test written, local run_127.sh reproduces + passes; advisor pack ADVISOR_127_128.md.
  Local shims lacked the step check: run_127.sh adds production facts. Commit 8f5ce78.
- Live debug sessions 6 Dec: docs/claude/debug/SESSION_6DEC_NOTES.md. Fixed in app: sync crash loop (0439c17 regression),
  10 analytics events missing from allow-list; debug banner + NET log (2f7258b). Phone now has a DEBUG build (uid 10261).
- Fix job running on fix/founder-c-bugs (offline check, Home, Reels tap, per-module download, Turnstile pre-warm,
  notification permission). Next: server-driven NB reminder (SQL), founder diagnostics, kl-push Ramadan test.
- 8 Dec: founder ran 127 (step_cap true, ready true) and 128 (ALL 9 PASSED). Live _push_batch_at = 127 text (md5 6f7d7352...). The 22 Dec push-run failure is prevented.
- 8 Dec (branch feat/nb-server-reminder from e02346b, NOT pushed): server Night Battle reminder (D12-D18).
  SQL 129 (+rollback, 130 test, tools/sqlgen/make_129.py, local_test/run_129.sh) WRITTEN, NOT RUN: advisor pack
  docs/claude/ADVISOR_129_130.md. Expected: 129 -> nb_tables | switch_on | step_cap | ready = t; 130 -> "NB SERVER
  REMINDER TEST: ALL 10 PASSED". 129's _push_batch_at = 127 text + NB part (md5 4b76802e...); rollback -> 127.
  kl-push worker: kind nb on night_battle_v2 + combined channel tag fix; 31 tests; NOT deployed (founder yes first).
  App: NbServerSync (set/get_nb_reminder, queued), server nb push drops tonight's local alarm, no FCM topic calls on
  start path, token upload after Firebase ready / sign-in, founder server tests of every kind, last-push log.
  Phone test after 129 + kl-push deploy + new build: Reminders > founder panel > "Night Battle" server test (arrives
  within 15 min, opens lobby); "Remind me tonight" -> 20:15 one notification only.

- 16 Dec: SQL 150/151/152 run on production OK. Content V2 committed (081da47, not run). Founder page /founder/notifs 788da47. Next: 153-156, then kl-push deploy (mode off).

- 17 Dec 02:25: test build 1.4.1+18 (fbf5751, V2 release define on) at build/releases/kampuslink-1.4.1+18.aab, signed with the release key. Supersedes +17. Details: STATE.md.
- 17 Dec: 3013 written + set_state; all 15 modules V2 for testers. +18 uploaded to Internal testing.
- 17 Dec: brain SQL 160-163 (advisor bundle ADVISOR_BRAIN_160_163.md), local test all pass.
- 17 Dec: brain engines merged 8da1a3b (FSRS-6, Elo, vectors).
- 17 Dec: SQL 160/161 run on production, 162 + 163 passed, brain mode off.
- 17 Dec: brain stage 1 app wiring merged 2934c11; stage 2 sim started.
- 17 Dec night: brain stages 1+2 complete and pushed; 104 Dart + 42 Py tests pass.

- 17 Dec evening: advisor answers on brain sim report implemented (SQL 164/165 not run; Python 337690f; Dart 997e7e8, e8084f4). Details STATE.md + BRAIN_V1_SPEC.md section 18 + BRAIN_SIM_REPORT.md section 10.

- 19 Dec: website rolled back to f1bcdbee (main, build 16) after a branch preview went live; brain stages 3+4 built,
  tested locally and pushed (SQL 169-174 not run, kl-push not deployed); nightly daily digest for R2 cost; advisor
  bundle generator. Details STATE.md.
- 19 Dec evening: PR #2 web .env fix (not merged), sim 3+4 (9/10, calibration fail), test follow-ups, ONE advisor bundle, autopilot health report. Details STATE.md.

## 20 Dec (evening)
- Merged to main: kampus-site PR #2, app PR #4, PR #3. Brain nightly dry run OK (4 shadow, upload skipped).
- kl-push deployed by the founder (b7a9b5bd). SQL 175/176 + 181/182 run, all tests passed.
- Videos OFF for launch: ecfde0b (catalogs wait for the switch) + video_off_test.dart. Config "off" upload = NOTIF_RUNBOOK A7b.
- Full suite 1432/1 skip/1 old local fail. Privacy draft for the advisor. Next: build on the founder's "build".

## 20 Dec (night)
- Build 1.4.1+19 signed AAB (87.6 MB, key AF:0A:47...59:86) in build/releases; Internal testing upload steps in FOUNDER_PHONE_TEST.md.
- kampus-site PR #3 (privacy, advisor fix) merged 1b68524, live. 157/158 approved: founder runs them in the morning.
- 21 Dec 01:25: founder ran 157/158 (notif V2 ON, test 5/5); 183 at 01:50 = 0 rows (plan from 06:30). wrangler tail blocked from laptop. Report: REPORT_FOR_LEAD_21DEC_NIGHT.md.

## 21 Dec - LAUNCH POLISH PACK (history)
Items 1-12 of the audit fixed on feat/phase2-design (commits c070961..84a6c50), 13 skipped. Version 1.4.1+20.
Details, tests, phone test: POLISH_PACK_REPORT.md. Server proposals: PROPOSALS_SERVER_21DEC.md. No production change.

## 21 Dec (evening) - GOD MODE Phase 1 + 1.5 (history)
Founder dashboard /founder/god + journey/decision log page. SQL 184-189 (+rollbacks, local runner run_184.sh) NOT run,
waiting for the advisor (ADVISOR_BUNDLE_GOD_MODE.md). Daily job god_daily.yml. Details: GOD_MODE_REPORT.md. No production change.
21 Dec late: advisor fixes (190 new, 186/187/188/189 changed, 192 read-only) -> ADVISOR_BUNDLE_GOD_MODE_V2.md. v1 186 read
public.reports (people/chat) by mistake: fixed before any run. Privacy draft kampus-site PR #5. No production change.

## 22 Dec - God mode renamed Eagle Eye + standalone page (history)
Human texts renamed (god_* SQL/routes kept). PRs to main: #8 nightly job alone, #9 marketing texts, #10 eagle/ static
dashboard for eagle.kampus-link.com (Cloudflare Pages + Access). No SQL, no deploy, no build.

## 24 Dec - Posting assistant with one new key (history)
- 24 Dec: POSTING ASSISTANT simplified (PR #12, b4ee6d8, OPEN, 118 tests). Videos: fhemt-video-masters, one new READ-ONLY
  key (VIDEO_R2_KEY_ID/SECRET, not in GitHub yet). State: kl-brain-private/social_state/ with the existing BRAIN_R2 key (no
  new bucket, no SQL). Reads the factory's real manifest (109 videos already in R2). New /week, /week 2, test message.
  After the founder merges + adds the key: Claude runs the test message, then sets POSTING_LIVE. #9 then needs a refresh
  (conflicts with #12). Founder approves videos with /ready after the native check.

## 25 Dec (evening) - Everything live order (history)
Answer order changed on live questions (V1 + 6 V2 modules), technology uploaded (hidden until 227), GE upload, brain mistake table moved,
Supabase cost line in kl-push (6bf16b05), SQL 225-230 written, GE button in +22. Details: STATE.md. Phone test: open a Physics SE quiz on +21
after a sync: the right answer is no longer mostly the first ones.

## 25 Dec (night) - Technology visible, 231 corrected, streams from the server
227/228 passed on production. 232 found a trigger our files do not have (learn_practice); 231 corrected. SQL 233/234 + kl-push step for "every stream button
from the server". Phone test: TM account on +21, Study shows technology; after +22: Settings > change my stream lists all 6, closed ones "Bientot".

## 26 Dec 01:15: 1.4.2+22 IS BUILT (not uploaded yet)
- File: build/releases/kampuslink-1.4.2+22.aab, 92.3 MB, sha256 26af4804013c3004..., from commit 023382b (branch release/1.4.2-22, worktree C:/kampuslink-build22, local).
- Checked: signature AF:0A:47...59:86, versionCode 22, only new permission CAMERA against +21, production settings same as +21, no secret, no video inside.
- Tests: Flutter 1683 passed / 3 skipped on 1033852; clips phone test 28/28 and screen checks on 3406a0d. No real phone yet.
- Clips: SQL 235_CLIPS_ON.sql written, tested locally, NOT run (live lesson_clips = false at 00:10). Build 22+ only.
- Buddy, notes, rating are OFF. NEXT: a small SQL that opens them for the founder's test accounts (phone checks 10-13).
- Build took 54 minutes: 8 GB laptop. Close Chrome before a build (the first try with 1.6 GB free never finished).

## 26 Dec 2026, 13:15 - Daily 5, content, database
- +22 is on Internal testing. App fixes below need a NEW build 1.4.x+23 (only when the founder asks).
- Empty "your map will fill" text = 3 Brain screens (skill map, session, level check), only lessons already on the phone. Fixed on feat/social-phase1 d27a41f (1726 tests), with Daily 5 fallback chain and mtm-<option> files. Not in +22.
- Daily 5: 60 days online for se, m, mtm, ge, mtm-3016..3019 (+ starters); every main subject except French. Days from 3 Jan rewritten. Branch fix/daily5-all-subjects = PR 16 (also carries db_backup.yml); pools v1/daily5/pools/<module>. Tool: tools/daily5/make_v2_pools.py.
- V1 content: 3012 v1531, 3013 v1507, 3002 + 3011 summaries published (tool kampuslink-content/tools/v1_changes_only.py: only real differences, refuses deletes and moved right answers; moved answers go through reorder_live.py first).
- V2 on the CDN: 19 modules, content_v2_rollout(100), build 22+ only. Off = content_v2_rollout(0). Tool: v2_cdn_publish.py --dir <saved export>. After any V2 revision change: export + publish again.
- STILL TO DO after the new build is on Play: ONE V2 publish for 3001 3002 3003 3005 3007 3011 3012 3014 3020 (order + texts + summaries of 3002/3012) then v2_cdn_publish.
- V2-only modules (3009, 3015-3020) show no practice / exams in the app (assessment running).
- Database: C:\kampuslink-infra, branch feat/db-health. SQL 237 (size, read only) given to founder. SQL 238-241 (backup user, db_health) to advisor. Bucket kl-db-backup made (private). kl-push live e5dfd862-0c7a-49ef-954e-238eae5b59a0 (rollback only to 8d87db0a-f273-4db4-95cc-d0dc4b1fdc2a). Next: secrets (tools/backup/setup_secrets.py), workflow plan -> backup -> restore-test, then repo variable BACKUP_LIVE=true. Archive plan: docs/claude/DB_HOT_COLD_PLAN.md there.

## 27 December 2026, night
What changed: private notes off; keys and release job (tools/watch, 08:20); queue of 10 ready videos; YouTube step; 125 new social videos (82 can go out, 43 science locked); Quran font in branch feat/quran-font; kl-push key warning; runbooks KEYS_RENEW, RELEASE_CHECKLIST.
How to test on the phone: Telegram at 08:20 shows the release step; Instagram gets one video after 16:00 on 28 December; in version 23, the private notes are not visible after the app is opened again.
