# STATE (read this + CLAUDE.md to continue; keep it short, update after every finished item)

## 27 Dec 06:40 (newest)
- Backup of the night: OK, started 04:15 by kl-push (GitHub's clock late). Database autopilot night: started by hand 06:34, clean, 1 of 7 nights; from now kl-push may start it at 06:15 (it needs one good "(night)" run first).
- V2 big update, Brain nightly, Night watch: run on GitHub's late clock, no helper needed.
- GH_DISPATCH_TOKEN: works (04:15). End date not read: wrangler tail gives nothing on this PC. The founder reads it on GitHub (KEYS_RENEW.md, part 2). kl-push warns on Telegram at 04:15 when 7 days or fewer are left.

## 27 Dec 03:00
- 23 is in Production (founder 02:05); Play's public page shows 1.4.3. latest_build still 6: the founder confirms 100 % first (RELEASE_CHECKLIST.md).
- social_notes = false since 02:13 (founder's order; done with the server key). social_buddy still true: its text is only in kampus-site PR 8 (not live).
- kampus-site PR 8 joined with main (1b0f22c), mergeable, still draft. Needs: social_file_delete ON (advisor), advisor + native reading.
- PR 29 (feat/night-27dec): tools/watch (keys + release steps, 08:20), queue of 10 (auto_post fill()), connect_accounts.ps1 -YouTube. Tests 48 + 15 + 7. Real run OK: 10 of 10 keys work, step = card.
- kl-push LIVE c1d77179-f80d-46e0-a2df-73d3c32b6657 (a9cf7a0; undo ONLY to c361f8ee-a2f1-496c-9ca8-1a9f55ecd612): key warning every day of the last week.
- SLIM_CODE_REF = 1ac1085 (watch.py: account keys of Cloudflare were called dead by mistake). Autopilot code unchanged.
- Domain kampus-link.com ends 6 Feb 2027 (GoDaddy, RDAP). KEYS_RENEW.md.
- Quran font DONE in branch feat/quran-font (f666166, from e1c015b, GitHub tests green, no PR): Scheherazade New 4.500, OFL, +324 KB, verse words only.
  Before 3028 opens: display() in _warsh.py must give the official signs back + rebuild content; only builds with the font; teacher; licence of the text. docs/claude/QURAN_FONT.md there.
- PR 29 MERGED 3e5169a. Social videos: 61 new (44 SC, 17 SA) uploaded to fhemt-video-masters social/v4, manifest now 170 (old one: social/manifest_before_27dec.json). Order one new, one old: PR 30 (feat/new-videos).
  The founder: run social videos without asking (27 Dec 04:10). PR 30 MERGED ef68257a. 43 science videos (SS-*) fixed and uploaded, locked until /science-ok (SCIENCE_VIDEOS_FOR_TEACHER.md). 21 chases SC-101..121: PR 31 MERGED f2aca02b. Manifest 234, 118 can go out. First post 28 Dec = SC-101.
  1 January: 119 more scripts render by themselves in the video factory; adding them is a developer step (check, upload social/v4, manifest, drafts.json order).

## 27 Dec 02:00
- Daily Instagram ON: PR 28 merged (0be7c7e4), AUTO_POST_INSTAGRAM + AUTO_POST_LIVE = true, captions fr+ar, AI label yes; dry run on main OK. First automatic post 28 Dec. Order mixed (T-A, FH, FH).
- FOUND: app_config social_buddy, social_notes, review_prompt_on = true for ALL builds 22+. Privacy page does not cover note photos. Nothing changed; founder + advisor decide (LEAD_UPDATE_27DEC.md point 1).
- v2_big_update still off.

## 27 Dec 01:50
- Instagram: system user token (Page key in FB_PAGE_TOKEN), test post FH-A04 public https://www.instagram.com/reel/Dhbp_-wuecC/ . PR 28 (feat/meta-system-user) must be merged before the daily job works with it; then AUTO_POST_INSTAGRAM + AUTO_POST_LIVE = true. AUTO_POST_FACEBOOK=false (no pages_manage_posts). PR 27 closed, not used.
- V2 big update: PR 26 merged, files + 9 packages sent, check = yes (run 52021762519), V2_UPDATE_LIVE=true, switch still off: founder runs select public.v2_update_arm(). Active students 282, 7 on build 22+.
- Waiting for the founder: READ_ONLY_FUNCTIONS_QUERY answer (then 250/251), SQL 276, phone test +23.

## 26 Dec 21:55
- +23 is uploaded to Internal testing (founder). Phone test next.
- LP: six modules `live` (founder ran set_state), 6 of 6 on the CDN (cdn_rev = rev, 3028 no path). Daily 5 pools of 3009, 3025-3027, 3029-3031 online. PR 25 merged (3b1e2eb7), daily5.yml ran: 60 LP days + starter online. LP stays closed.
- ADVISOR: approved to run now 248, 249, 260, 261, 280, 281, 276 (approved copies now in backend/sql of this branch; the 248/249 in C:\kampuslink-v2auto are OLD). 250/251 only after READ_ONLY_FUNCTIONS_QUERY.sql was read. NOT 252/253. NOT 272-275 yet.
- 3028: Warsh text with the source named = OK. Missing Quran signs = NOT accepted: hidden until an app build has a proper Quran font for verses (not built).
- Coefficients: article already cites decision 186 (2006) and 36 (9 Sept 2026). TikTok by hand or Buffer (FOUNDER_RUNBOOK section 10).
- 248, 249, 260, 261, 280, 281 RAN, all passed (26 Dec 22:10). Autopilot counts: 1 of 7 clean nights. V2 update: send.py --files then --packages running; PR 26 = job file only; then V2_UPDATE_CODE_REF=4ff0b57 (full sha), mode check, V2_UPDATE_LIVE=true + select public.v2_update_arm(). 276 not run yet.

## 26 Dec 19:45
- **+23 BUILT**: build/releases/kampuslink-1.4.3+23.aab, sha256 feb745f9...835cbb2, code e1c015b (app code = f61c053, tests green), all script checks OK. NEXT: founder uploads to Internal testing, phone test (RELEASE_FOR_FOUNDER.md parts 2-3).
- Release script proven end to end (-MinFreeGb 1.2, Claude open, about 80 min).
- LIVE today: website (PR 18, 12), privacy text (13), blog + 9 articles + weekly job BLOG_LIVE=true (22, 23, 24, 14), posting code off (21), autopilot workflow (20), SLIM_LIVE=true report only, SLIM_CODE_REF a05ccb5.
- LP: 6 modules imported as DRAFT; founder must run the set_state block; watcher lprel.py then exports + uploads. 3028 imported as DRAFT 26 Dec 19:59 (rev 21, 61 lessons, no cdn_path), Warsh text, LP repo 64b1f7e pushed; lp_check.py alone fails on 3028: use tools/check_islamic/gate.py.
- SQL waiting for the advisor: 248/249, 260/261, 272-276, 280/281. 250/251 after the last tests; 252 must be rebuilt on the live get_module_bundle text (query given to founder).
- Runbook: docs/claude/FOUNDER_RUNBOOK.md.
Updated: 25 Dec 2026 evening. Branch: feat/phase2-design (local commits not pushed). Older detail: ENGINEER_STATE.md (history only).

## 26 Dec 2026, 13:15 - Daily 5, content, database (newest)
- +22 is on Internal testing. App fixes below need a NEW build 1.4.x+23 (only when the founder asks).
- Empty "your map will fill" text = 3 Brain screens (skill map, session, level check), only lessons already on the phone. Fixed on feat/social-phase1 d27a41f (1726 tests), with Daily 5 fallback chain and mtm-<option> files. Not in +22.
- Daily 5: 60 days online for se, m, mtm, ge, mtm-3016..3019 (+ starters); every main subject except French. Days from 3 Jan rewritten. Branch fix/daily5-all-subjects = PR 16 (also carries db_backup.yml); pools v1/daily5/pools/<module>. Tool: tools/daily5/make_v2_pools.py.
- V1 content: 3012 v1531, 3013 v1507, 3002 + 3011 summaries published (tool kampuslink-content/tools/v1_changes_only.py: only real differences, refuses deletes and moved right answers; moved answers go through reorder_live.py first).
- V2 on the CDN: 19 modules, content_v2_rollout(100), build 22+ only. Off = content_v2_rollout(0). Tool: v2_cdn_publish.py --dir <saved export>. After any V2 revision change: export + publish again.
- STILL TO DO after the new build is on Play: ONE V2 publish for 3001 3002 3003 3005 3007 3011 3012 3014 3020 (order + texts + summaries of 3002/3012) then v2_cdn_publish.
- V2-only modules (3009, 3015-3020) show no practice / exams in the app (assessment running).
- PR 16 merged. +23 also has (feat/social-phase1 cf39ac6, 1738 tests): BrainCdn retry, fewer writes, version card closes for 7 days.
- "New version" card for builds 13-22 = app_config latest_build = versionCode (number), ONLY when that build is live on Play for everybody. Never min_supported_build (blocking screen).
- V2-only practice (826) + exam papers (124) for 3009, 3015-3020: BUILT for +23, feat/social-phase1 4a27587, tests + screen checks green, no phone yet. Phone-only progress (negative ids, never sent). 9 papers of 3016-3018 skipped (points do not reach 20: complete the content). Phone test: 3018 papers on mobile data, then airplane mode. Native check of 3 Arabic strings. Plan B (server progress) later. Advisor text: docs/claude/ADVISOR_UPDATE_26DEC.md.
- 26 Dec 13:40 (advisor + founder): SQL 237-241 RAN, all passed. Sizes: 203.5 MB total, lessons 157, students 15.6 (267 studied in 7 days, 608 accounts) = 0.058 MB per active student.
  Decisions: raw answers 90 days, 35 above 350 MB. Big V2 publish only when MOST ACTIVE students are on build 22+. Archive with a random number, link dies with the account. No new auto-delete without written OK: SQL 242-245 in work (infra agent).
  Waiting: founder types the backup secrets (setup_secrets.py); then plan, backup, restore-test, BACKUP_LIVE=true. Phone test +22 = RELEASE_1.4.2_22.md part 3.
- NEW ORDER: autopilot, docs/claude/AUTOPILOT_ORDER_26DEC.md (two agents). Backup secrets are in; dry run (plan) passed 26 Dec 14:25 (182 tables, 251.5 MB first read); FIRST BACKUP + REAL RESTORE TEST PASSED (153,598 rows, 105 tables, 0 different). BACKUP_LIVE=true, code pinned by repo variable BACKUP_CODE_REF = 3c9013f (move only after a new restore-test). Runs 01:40 UTC, Sunday also restore test. SQL 242-245 at the advisor (ADVISOR_SQL_242_245.md).
- PLAN ENDS 27 DEC. Last-day order: +23 release-ready (NO build before his word) + release script; 246/247 with server key; dry run; V2 auto update at 90 %; LP; social videos with sound; SEO; FOUNDER_RUNBOOK.md; handover. Agents: app a7b2, part1 ac79, part2 ada2, LP content ad9f, 3028 a780, LP SQL a7cd, SEO a32e, videos aa2e, V2 auto a6dd.
- DONE 26 Dec: 242, 244, 245 ran OK; 243 corrected (a2e32de on feat/db-health, uses delete_my_account); founder OK for the two old deletes = auto_delete_logs true (he runs it); privacy text live (site.kampus-link.com/privacy, kampus-site PR 11). SQL 270/271 to the advisor (ADVISOR_SQL_270_271_LP.md).
- 26 Dec 17:05: kl-push c361f8ee-a2f1-496c-9ca8-1a9f55ecd612 LIVE (commit e7de29f; undo ONLY to e5dfd862-0c7a-49ef-954e-238eae5b59a0): re-enables GitHub jobs. Use the global wrangler (npm root -g), npx downloads it each time. PR 19 (sound under social videos) merged e9e56877.
- LP ready: content 0 errors, repo kampuslink-content-lp 8b0ed75, plan _cdn_out/lp_plan.json; steps LP_IMPORT_STEPS.md; Daily 5 branch feat/daily5-lp (pools first, then merge). Waits for 270/271. 3028 checked (ISLAMIC_CHECKS_26DEC.md), 44 points for a teacher, HIDDEN.
- Advisor update sent: ADVISOR_UPDATE_26DEC_PART1.md (243, 270/271, 246/247) and PART2 (272-276, 280/281, 248/249, 260/261). Website PRs 18 then 12 wait for the founder; then close kampus-site PR 7.
- LP ORDER (26 Dec 15:30): import 3025-3031, 3028 Islamic sciences UNSEEN everywhere until the founder opens it. LP folder C:/kampuslink-content-lp now in git (baseline 267785b, private repo Broeshasha/kampuslink-content-lp; page PNGs not in git, extract_bac.py makes them). Three agents: content fixes; 3028 checks (docs/ISLAMIC_CHECKS_26DEC.md there); SQL 270-279 + importer + LP_IMPORT_STEPS.md. Import is INSERT-ONLY: fix first, import once. LP adds an estimated 40-55 MB to the database.
- REHEARSAL ON THE REAL BACKUP PASSED (run 51960263719): 99 units removed and undone, 194 tables compared, 0 different. Repeat after SQL 260 and after part 2.
- Lead update sent: LEAD_UPDATE_26DEC_EVENING.md. PR 17 merged; rehearsal run 51960263719 on the real backup (code 3c6b39d). Part 2 design: C:/kampuslink-slim docs/claude/SLIM_LESSONS_DESIGN.md (no app change needed, leftovers: nothing qualifies).
- Autopilot part 1 pushed (feat/db-health 3c6b39d), all off, nothing on production. Order: SQL 244,245,242,243,246,247 (advisor texts ADVISOR_SQL_242_245.md, ADVISOR_SQL_246_247.md). 248/249 WAIT for 260/261: removing raw answers would distort kl_question_stats (first answers) and re-ask answered questions. PR from ci/autopilot-workflow = workflow file only; after merge: set SLIM_CODE_REF to a tested commit, run mode rehearsal, then report. Then deploy kl-push, SLIM_LIVE=true, 7 nights of reports. Undo of raw/logs only ~14 days (nightly backup). For "forever": protected tag autopilot-v1 for BACKUP_CODE_REF and SLIM_CODE_REF.
- Database: C:\kampuslink-infra, branch feat/db-health. SQL 237 (size, read only) given to founder. SQL 238-241 (backup user, db_health) to advisor. Bucket kl-db-backup made (private). kl-push live e5dfd862-0c7a-49ef-954e-238eae5b59a0 (rollback only to 8d87db0a-f273-4db4-95cc-d0dc4b1fdc2a). Next: secrets (tools/backup/setup_secrets.py), workflow plan -> backup -> restore-test, then repo variable BACKUP_LIVE=true. Archive plan: docs/claude/DB_HOT_COLD_PLAN.md there.

## 26 Dec 01:15: 1.4.2+22 IS BUILT (not uploaded yet)
- File: build/releases/kampuslink-1.4.2+22.aab, 92.3 MB, sha256 26af4804013c3004..., from commit 023382b (branch release/1.4.2-22, worktree C:/kampuslink-build22, local).
- Checked: signature AF:0A:47...59:86, versionCode 22, only new permission CAMERA against +21, production settings same as +21, no secret, no video inside.
- Tests: Flutter 1683 passed / 3 skipped on 1033852; clips phone test 28/28 and screen checks on 3406a0d. No real phone yet.
- Clips: SQL 235_CLIPS_ON.sql written, tested locally, NOT run (live lesson_clips = false at 00:10). Build 22+ only.
- Buddy, notes, rating are OFF. NEXT: a small SQL that opens them for the founder's test accounts (phone checks 10-13).
- Build took 54 minutes: 8 GB laptop. Close Chrome before a build (the first try with 1.6 GB free never finished).

## Production now
- **25 Dec 21:20, order of 21:05:**
  - 231 (corrected) + 232 (8/8), 233 + 234 (9/9) RAN. kl-push DEPLOYED: live 8d87db0a-f273-4db4-95cc-d0dc4b1fdc2a, before 6bf16b05-fad5-4b20-9226-f56c82be634a
    (rollback ONLY to that ID; 22fa6efc is older and has no cost line). stream_open_due answers, 5 waits (GE LP LE), 0 sends while closed.
  - LESSON FIXES DONE: V2 49 + V1 55 texts live, published, every new text found in the phone files; version = cdn_version everywhere (3009 has no V1 files).
    LEFT: M SVT ozone lesson (sec_6_2_002): the lesson SUMMARY (ar, en) still has the old sentence (90 %, 20-50 km); content_fix_blocks has no "summary" field,
    add it in the next content SQL.
  - Texts of 225 for V1 3004 3005 3006 3007 3008 3014: DONE and published.
  - +22: RELEASE_1.4.2_22.md (build steps, phone test). GREEN: Flutter tests on 306a843; clips on a 2 GB emulator on 4855d42 (all checks pass: +13 MB after 10 lessons,
    1 player, p90 raster +6 ms, 0 video bytes on mobile data; 306a843 changed clip loading after that run). kl-media DEPLOYED 6cc3c784-1b77-4a8d-a4c1-da914146c34d (first ever),
    CAUTION: slowest 1 % of frames 299 ms with clips / 63 without = a short freeze when a clip starts; agent fixes it (start only when scrolling stopped) BEFORE the build.
    bucket private. Secret in (key:true). Address = https://photos.kampus-link.com (LIVE, version f56bf3af-b3dc-48b7-a3ea-e094b4d1271c); media.kampus-link.com left alone (old record).
    A real photo round trip = phone test.
    The .env in C:/kampuslink-social is a TEST copy: copy the real one before a build. Version still 1.4.1+21 in pubspec.
- **25 Dec 21:30, order of 20:40 (advisor + founder):**
  - 227 + 228 RAN + passed: technology visible for TM. 231 ran; 232 stopped at T6: production HAS a version trigger on learn_practice (trg_bump_sets_version,
    also slides + exam papers), version +2. 231 corrected (raises only if no trigger did): ADVISOR_SQL_231_232_CORRECTED.md, 8/8 with and without the trigger. NOT run yet.
  - Until the new 231 runs: blocks / questions / cards only. V1 run in the background: content _cdn_out/_fix/run_v1.sh (3001 3002 3003 3011 3012 3013).
    Practice fixes wait in _cdn_out/_fix/pay_items_3003.json + pay_items_3013.json.
  - STREAM BUTTONS FROM THE SERVER: SQL 233/234 (ADVISOR_SQL_233_234_STREAMS.md: icon, kl_stream_waits, one push when a stream opens), 9/9 locally, NOT run.
    kl-push part = social babfd96, tested, deploy AFTER 233. App part: agent on feat/social-phase1. Codes: SE M MTM GE LP LE.
  - Clip phone test: GitHub run 51837941015 (earlier runs failed on the test itself, nothing measured).
- **25 Dec 20:30, order of 18:45 (advisor + founder):**
  - SQL: 218, 225, 226 RAN + passed. 227/228 approved, founder told to run (pupil's name checked live: gone). 231/232 (correct lesson blocks) + fixed 229
    = ADVISOR_SQL_231_232_229_25DEC.md, tested locally, NOT run. 229/230 only on the day build 22 is on Play.
  - LESSON MISTAKES: LESSON_FIXES_25DEC.md (fixed / rejected). Sources done (content d412573). AFTER 231: in C:/kampuslink-content
    `python tools/fix_blocks_live.py --write v1 3001 3002 3003 3011 3012 3013`, then `TEXTS=1 bash tools/reorder_run_next.sh <same ids>` (texts of 225 + CDN).
    V2: `--write v2 <same ids>` together with reorder_run_v2.sh (on hold: Free plan).
  - V1 texts of 225 for 3004 3005 3006 3007 3008 3014: running/ran by itself (see _cdn_out/_reorder/run.log, must end with RUN FINISHED).
  - PHONES GET V1 CORRECTIONS: yes. Triggers raise module_content_versions on lessons, cards, questions; all 12 modules version = cdn_version.
    Practice, slides and exam papers have one too in production (seen 25 Dec, test 232).
  - GE imported (old type, published, stream closed): 3021-3024 = 196 lessons, 1,020 questions, 1,200 cards; CDN log _cdn_out/_import/cdn_302x.log.
  - CLIPS: tools/publish_clips.py (content repo): 480 files with 30-day cache, slim public manifest.json, placements.json for +22. Full manifest private.
    +22 agent works on posters first / 100 MB cap / posters-only offline / 2 GB emulator test in GitHub Actions.
- **25 Dec 18:00 "EVERYTHING LIVE" ORDER (no more teacher sign-offs). State:**
  - percent = 100: builds 18-21 ALREADY get all 15 V2 modules from Supabase. Stays ON. (Old line "V2 only with +22" was wrong.) 218 test still to run.
  - RE-ORDER of live options (content repo: tools/reorder_live.py, reorder_run.sh = V1 + CDN, reorder_run_v2.sh = V2 + brain ladder.json, reorder_brain.py).
    Logs + sent payloads: C:/kampuslink-content/_cdn_out/_reorder (run.log, run_v2.log, sent/ = needed to undo). V2 done: 3004 3006 3008 3009 3013 3015.
    V2 left (they have reworded texts, one revision bump each): 3001 3002 3003 3005 3007 3011 3012 3014 3020, after SQL 225:
    `TEXTS=1 bash tools/reorder_run_v2.sh <ids>`; V1 the same with `TEXTS=1 bash tools/reorder_run_next.sh <ids>`. Env KAMPUS_SUPABASE_URL needed.
    11 V1 M chemistry questions stay in the old order (live text differs from our file). Then run daily5.yml.
  - TECHNOLOGY 3016-3019 uploaded + live state; hidden until SQL 227. Pupil's name removed.
  - GE 3021-3024 = OLD format, normal importer (tools/import_run.py ge ...), log _cdn_out/_import/write_ge.log; then cdn_publish. Opens with +22 (SQL 229).
  - SQL 225-230 written, tested, NOT run: ADVISOR_SQL_225_230_25DEC.md (225 texts, 227 technology + names, 229 GE only on +22 day).
  - M maths: only sec_5_8_003 is a note; sec_8_1_003 / sec_9_3_005 are official definitions there: never delete.
  - COST: kl-push 6bf16b05 live (before 22fa6efc; rollback: `wrangler rollback 22fa6efc-eeb7-41c4-b793-326a57dc0c23` in C:/kampuslink-social/backend/workers/kl-push).
    Hourly server network counter -> line in the 08:00 Telegram report from 27 Dec, alert above 70 % of SUPABASE_EGRESS_GB (default 5 = Free plan).
    First look: 5.2 GB in 32 days, about 163 MB a day (all traffic, a little more than the bill). Plan = FREE (founder, 25 Dec): 5 GB per billing month for the whole organisation; over it = email, grace period, then API answers 402 (app stops). HOLD the 9 V2 re-orders (each phone downloads them again, worst case about 10 MB per active student) until the founder reads the usage page.
  - Laptop -> Cloudflare: NODE_OPTIONS="--dns-result-order=ipv4first --network-family-autoselection-attempt-timeout=5000" makes wrangler work (not tail).
  - +22 app: shuffle, clips, V2 CDN, technology option, Play review, GE button = committed + pushed (cf19fc8). TM and GE have no brain files yet.
- 25 Dec 15:00: **+21 IS LIVE** (founder uploaded + tested). PRs may go to main one by one. Next order: +22 = shuffle -> lesson clips -> Buddy + private notes.
- 25 Dec evening: SQL 213-222 WRITTEN + tested locally, RAN 25 Dec 17:00 (218 open): docs/claude/ADVISOR_SQL_ALL_25DEC.md (a-g: 212, 210/211, TM tech 213/214, GE hidden 215/216,
  V2 CDN 217/218, option order 219/220, build 22 counters 221/222). Test script backend/sql/local_test/run_213.sh. Older builds read V2 from Supabase, +22 from the CDN. Option re-order of LIVE questions only after 219 (server grades by option number).
- +22 also: Google Play in-app review after a win (switch review_prompt_on OFF, SQL 223/224 RAN; part h of the advisor file).
- Clips: +20/+21 show a 'needs a newer app' card for unknown blocks -> clips are NOT in lesson files; separate lesson-clips/placements.json read by +22 only.
- GE reform cancelled: decision 36 of 9 Sept 2026, signed scan on education.gov.dz (recorded in GE_STATE.md). Ids 3021-3024 confirmed.
- 25 Dec 09:00 FOUNDER ORDER: +22 = Buddy + PRIVATE notes ON; public notes, following, desk PARKED (OFF). SQL 204, 205, 208, 209 RAN + passed.
  Social session does it: SQL 210/211, app switch social_notes_public, legal PR 8 trimmed. 206/207 text confirmed unchanged (founder may run them).
  DONE 25 Dec (6086107, PR 15 draft): app switch social_notes_public OFF; SQL 210/211 written, NOT run (ADVISOR_SOCIAL_4_PRIVATE_NOTES_210_211.md).
  Legal: site PR 8 = Buddy + private notes only; site PR 10 = the full text for later. Both drafts.
  Before +22 opens: advisor OK + run 210, 211 -> deploy kl-media (founder types the secret) + media.kampus-link.com -> build +22 -> phone test ->
  written OK for social_file_delete -> legal PR 8 live + Data safety -> SOCIAL_SWITCH_ON.sql (advisor reviews it). After 210 never run 205 / 209 again.
- 25 Dec: CONTENT: 19 modules dry-run 0 errors. TM technology 3016-3019 finished, never uploaded; (15 V2 modules: live for all since percent = 100.)
  Report ADVISOR_CONTENT_UPLOAD_25DEC.md, NO upload before the advisor's OK. BRAIN_HEALTH_25DEC.md. Both wait for SQL 212 (read only, tested).
  Found: Brain session, placement, Challenge, video question do not shuffle options (fix for +22); nightly job starts 6 h 30 late (GitHub).
- 25 Dec 03:50: SOCIAL CODE COMPLETE for +22 (563898e, PR 15 draft). Photo check on the server (kl-media, not deployed): about 1,370 photos/day free.
  Two photo packages gone from the app. Full suite on 03798fe: 1,586 pass, 1 old onboarding fail (test fixed after). SQL 204-209 NOT run: advisor files
  part 2 (Notes, question 10 = what to do with nude photos) then part 3 (Desk). Legal site PR 8 = EN/FR/AR done, draft, waits for the 2 deletion OKs + Arabic reader.
  After SQL: deploy kl-media, media.kampus-link.com. No Android build or phone test of social yet. Details: HANDOVER_SOCIAL.md in C:\kampuslink-social.
- 25 Dec 02:00: SQL 200-203 RAN (ALL 20 + ALL 14 PASSED). **Social kl-push DEPLOYED** (5127f58): live
  22fa6efc-eeb7-41c4-b793-326a57dc0c23, before d9b62ef2-48e7-427b-bced-5886de8f2080 (rollback only to that exact ID, from
  C:\kampuslink-social\backend\workers\kl-push). All social switches OFF. App PR 14 + site PR 9 MERGED (founder OK).
  NEW DECISION: photo checks move from the phone to kl-media (Workers AI, max ~9,000 neurons/day, never publish unchecked); both
  detection packages leave the app; social_min_build = 22. The Social session does it with SQL 204-209, legal PR 8 (FR + AR) and
  the red checks of PR 15. Plan + dates: PLAN_22.md. New Arabic of +21 for checking: ARABIC_1.4.1_21.md. +21 notes: FR + EN only.
- 24 Dec 22:52: **1.4.1+21 BUILT** (hotfix, 88bb98e on hotfix/1.4.1-21, PUSHED): build/releases/kampuslink-1.4.1+21.aab, 92,190,113
  bytes, upload key SHA1 AF:0A...59:86 OK, versionCode 21, 3 ABIs, no secret inside, same flags as +20. NOT uploaded yet.
  NEXT (founder): RELEASE_1.4.1_21.md = Internal testing, 5-minute phone test, production 20 %, 100 % after one quiet day.
  Crash 2 (install from Google Play screen) compiles; it was never seen on a real device, follow it in Crashlytics.
  Arabic release notes need a native check before production. Merge nothing to main until +21 is in production.
- 24 Dec 21:21: **kl-push DEPLOYED** (69640de), live d9b62ef2-48e7-427b-bced-5886de8f2080, before b7a9b5bd-57ad-419e-8b0a-196d062cdb45.
  Rollback only to that exact ID. Its test "broadcast mirror" fails between :00 and :14 of a real hour (test flaw, to fix).
- SQL 196, 194, 195, 197, 198 RAN on production (198 ALL 10 PASSED). Details: HOTFIX_REPORT_24DEC.md.
- SOCIAL = the NEXT build, **+22**, on top of the hotfix (Eagle Eye waits: +23 or later; also show prompt_totals there).
  Worktree C:\kampuslink-social, feat/social-phase1, flags OFF. SQL to the advisor phase by phase: 200-203, then 204-205
  (+208-209), then 206-207. Photos open for everyone, in the existing private bucket kl-live-private under social/ (checked:
  no public address). Claude deploys kl-push (social) + kl-media after their SQL; the founder types the kl-media secret.
  Before the switches go ON: legal kampus-site PR 8, Play Data safety, his written OKs for the 2 deletions. Two deletions stay OFF.
  24 Dec 23:55: draft PR kampuslinkapp/pull/15 (5127f58, base hotfix branch), full suite 1581 pass, 3 skip, 1 old known fail. NEXT: founder
  sends ADVISOR_SOCIAL_1_BUDDY_200_203.md to the advisor. Online checks red: "test" stops at analyze (17 warnings/infos, 0
  errors, so the online tests never ran); Cloudflare build of the branch fails, reason not known, look before any merge to main.
  pubspec there still says +21: set +22 at build time, and social_min_build with it.
- MARKETING: own session + worktree (daily drafts, LinkedIn, SEO, MARKETING_STATE.md). Telegram is a CHANNEL (app_config.telegram_url).
- 24 Dec: POSTING ASSISTANT ON. PR #12 + #13 merged, keys OK, TEST video + caption sent to Telegram, POSTING_LIVE = true.
  All 109 videos are still "not ready": founder sends /ready after the native check. Never posts by itself. #9 conflicts, refresh it.
- 24 Dec: POSTING ASSISTANT simplified (PR #12, 118 tests). Videos: fhemt-video-masters, one new READ-ONLY
  key (VIDEO_R2_KEY_ID/SECRET, not in GitHub yet). State: kl-brain-private/social_state/ with the existing BRAIN_R2 key (no
  new bucket, no SQL). Reads the factory's real manifest (109 videos already in R2). New /week, /week 2, test message.
  After the founder merges + adds the key: Claude runs the test message, then sets POSTING_LIVE. #9 then needs a refresh
  (conflicts with #12). Founder approves videos with /ready after the native check.
- 22 Dec: GOD MODE RENAMED "EAGLE EYE" for humans (SQL names god_* and routes /founder/god unchanged; no SQL).
  Branch commit 073a5dd: app title + Me menu "Eagle Eye (founder)", guide EAGLE_EYE_GUIDE.md, reports; test/god 37/37,
  screens_god 11/11 redone. Open PRs to main, NOT merged, each waits for the founder's OK:
  #8 ops/eagle-eye-nightly = ONLY god_daily.yml + tools/god: MERGED 22 Dec (founder OK) + YAML fix #11 MERGED;
  dry run OK on main (secrets work, 0 days saved, first night computes 33 days). Runs 02:50 UTC. #9 marketing texts (Eagle Eye);
  #10 feat/eagle-eye-web = standalone eagle/ page for eagle.kampus-link.com (Cloudflare Pages fhemt-eagle, deploy.py,
  tests 8/8 + UI 13/13, screens_eagle/). Worktree C:\kampuslink-eagle. NOT deployed yet: founder does wrangler login,
  Supabase redirect URL, custom domain, Zero Trust Access (eagle/README.md).
- 21 Dec (evening): GOD MODE Phase 1 + 1.5 built (side session), NOTHING live. App: /founder/god (+ /founder/god/journey),
  lib/data/god, lib/features/god, app_seen counters (ship in +21). SQL 184-189 tested locally (1.4.0 + 74 old functions
  identical), NOT run: advisor bundle docs/claude/ADVISOR_BUNDLE_GOD_MODE.md. Daily job tools/god + god_daily.yml (main only).
  Report: GOD_MODE_REPORT.md. Runbook: EAGLE_EYE_GUIDE.md. Journey/decision RPCs = the marketing agent's step E contract.
  21 Dec late: advisor review fixed -> ADVISOR_BUNDLE_GOD_MODE_V2.md (190 app_seen cap, 186 content-only reports +
  notif_planner shadow, 188 service_role only, 192 read-only check). Privacy draft kampus-site PR #5 (not merged),
  PLAY_DATA_SAFETY_21.md. Do NOT build +21 before +20 is in production.
  PRODUCTION: 184 + 185 RAN (founder 21 Dec; 185 ALL 5 PASSED). kl_app_seen exists, empty until +21; app_seen() callable
  by signed-in students but unused by the current app.
  21 Dec night, PRODUCTION: 192 OK, 186 ran (ready), 188 ran + 189 ALL 10 PASSED, 190 ran (is_190_text) + 190_TEST ALL 3
  PASSED. 187 failed at T12 only (live content_reports CHECK refuses a typed reason; everything rolled back), so it was
  fixed: T12 uses 'typo' rows + each refusable insert in its own block; the shim now has the live CHECK rules; local
  runner 184-190 all pass (187 12/12), 27x IDENTICAL. New 187 ran on production: ALL 12 PASSED (founder 21 Dec). God mode SQL 184-190 all live. Live delete_my_account = the
  19 Dec version (Store lines removed), md5 != 03 is expected; it still deletes the profile, and the cascade exists.
- 21 Dec (evening): MARKETING AGENT built, NOTHING live: app PR https://github.com/Broeshasha/kampuslinkapp/pull/5
  (tools/marketing, docs/marketing, .github/workflows/marketing_weekly.yml; 48 Python tests) + kampus-site PR
  https://github.com/Broeshasha/kampus-site/pull/4 (blog foundation, site.kampus-link.com/blog). Report:
  docs/claude/MARKETING_AGENT_REPORT.md (on the PR branch). Waiting: advisor review, then founder secrets GEMINI_API_KEY +
  KAMPUS_SITE_TOKEN (docs/marketing/FOUNDER_STEPS.md), Search Console, ONE real run on go. kampus-site clone: C:\kampus-site.
- 21 Dec (afternoon): Play listing pictures for "Fhemt – Bac 2027" (founder): store_listing/<ar|fr|en>/01..08 (1080x1920,
  plain, no captions yet) + feature_graphic_<lang>.png + icon_512.png, list + honesty notes in store_listing/LIST.md.
  Made by test_store/listing_shots_test.dart + tools/store/finish_listing.py (pictures not in git). Captions: advisor.
- 21 Dec 03:30-05:30: LAUNCH POLISH PACK (founder's go). Items 1-12 done (13 skipped), one commit each + tests,
  NOTHING to production. Report + phone test for +20: docs/claude/POLISH_PACK_REPORT.md. Server ideas (advisor only):
  PROPOSALS_SERVER_21DEC.md. pubspec 1.4.1+20 (27e1c48). BUILD +20 DONE 06:40: build/releases/kampuslink-1.4.1+20.aab (87.8 MB, vc 20, upload key SHA1 AF:0A...59:86 OK), same flags as +19, NOT uploaded. Full suite 1481 pass, 1 skip, 1 old known fail (onboarding sign-in Back).
  New: NetHealth (no-data probe), LeaveGuard, LessonImageCache cap/Clear, brain eid + unsent kept + outbox set-aside,
  LoadingView everywhere (no endless spinner), lite finishing, OfflinePrep ("Get ready for offline"), Data saver
  (data_saver.dart, default on lite), fresh copies (Home 3 min, art 10 min, Daily 5 5 min), one motion style
  (FhemtPageTransitionsBuilder), WinMoment/CountUp, speed (art cacheWidth, compute for big brain files, at_ms index).
  Left: prefs->DB big copies, fully lazy lesson list, item 13 restyle. p2_* already ON (nothing to switch for +20).
- 21 Dec 01:2x: founder RAN 157 (mode on, nb_server_reminder_off true, ready) + 158 (NOTIF V2 ON TEST: ALL 5 PASSED).
  NOTIF V2 IS ON. Old SQL 129 NB push off. Plan is built at the first run from 06:30.
  wrangler tail from the laptop FAILS (ETIMEDOUT 188.114.97.7, twice). Check instead: read-only 183_CHECK_NOTIF_V2_TODAY.sql
  (counts per kind/status today; tested locally) after 07:00, or Cloudflare > Workers > kl-push > Logs.
  01:50 founder ran 183: mode on, nb false, 0 rows (expected before 06:30). Lead report: REPORT_FOR_LEAD_21DEC_NIGHT.md
  (incl. offline answer: mostly yes after one online start; gap = lesson pictures by link not saved to disk).
- 20 Dec night: BUILD 1.4.1+19 DONE: build/releases/kampuslink-1.4.1+19.aab (87.6 MB, upload key SHA1 AF:0A:47...59:86 OK),
  flags FHEMT_CONTENT_V2_RELEASE=true + KL_BRAIN_URL=https://brain.kampus-link.com, NO FHEMT_VIDEO_PATH. Not uploaded yet.
  Morning (founder): upload to Internal testing (steps in FOUNDER_PHONE_TEST.md), run 157 + 158 (advisor approved),
  then I tail kl-push 2-3 runs (plan counts, sent/failed, no push_batch). Emergency OFF line: ADVISOR_20DEC_EVENING.md.
  Privacy page: kampus-site PR #3 MERGED 1b68524 + live (Learning activity, 20 December 2026). Flag: terms.html still
  says XP shop. Phone checks: FOUNDER_PHONE_TEST.md (20). Production switches: PRODUCTION_SWITCHES.md (only on go).
- 20 Dec: VIDEOS PHASE D built (side session, NOT released, nothing uploaded, no SQL): lib/data/video + lib/features/video,
  Reels tab = videos when a catalog exists (else cards), chapter tile in Study, Home tile, "Watch why" after a mix-up,
  "Practice this", break after 10, rest line after 23:00, LRU cache 200/100 MB via 127.0.0.1 proxy, max 2 players.
  Brake = CDN v2/video/config.json (runbook A7b). XP Shop screen /shop removed (wallet kept). Test catalog tool
  tools/video/make_test_catalog.py (TEST1, needs 9 mp4). Report + founder phone list: ADVISOR_VIDEOS_PHASE_D.md.
- 19 Dec (evening): AUTOPILOT HEALTH check (diagnosis only, nothing changed): docs/claude/AUTOPILOT_HEALTH.md -> advisor.
  RED: autopilot_check.yml fails every run since 4 Dec (upload of missing home/config.json) = ~7 false alerts/day;
  08:00 summary never sent while notif_v2 mode = off. Founder read-only SQL: backend/sql/180_CHECK_AUTOPILOT_HEALTH.sql.
  Advisor OK -> fixes 1+2 (+ heartbeat reader) = PR https://github.com/Broeshasha/kampuslinkapp/pull/4 (to main, NOT merged;
  worktree C:\kampuslink-autopilot). Fixes 3-6 in kl-push 9611e00 (NOT deployed; SQL 181/182 NOT run; node 97/97;
  ADVISOR_KLPUSH_DEPLOY.md). NOTIF_RUNBOOK part 2 (whole autopilot) b7b59ec. Not pushed.
- MAIN MERGED 9 Dec: c41044f (was 46731ff) = feat/phase2-design @ b7fb9d8. Website kampus-link.com = new Fhemt web app (Workers Builds).
  Deployed with it: kl-challenge + kl-home (1.4.0 never calls them: no kl-home/kl-challenge in origin/main lib). kl-push = by hand
  only now (79b0d84, no push trigger). Website texts: Fhemt, /en/ /ar/ old university pages -> redirect to /, sitemap / only
  (b71ec28); app texts KampusLink -> Fhemt/فهمت (b7fb9d8, ar+fr NEEDS NATIVE CHECK). Full suite 1156 pass, web build OK.
  Rollback website: Cloudflare > Workers > kampuslinkapp > Deployments > previous version > Rollback (or git revert -m 1 c41044f).
  Flag: legal pages live on site.kampus-link.com (privacy/terms/delete-account, all 200) but still say KampusLink: not in this repo.
- SQL 137 run by founder 9 Dec: all 6 checks = 0 (no cron/pg_net/vault/function/webhook uses a key). No rewrite needed.
- MAIN 39ef901 (10 Dec, founder yes): responsive pass + Back-never-to-onboarding LIVE on kampus-link.com (Workers
  Builds success; no Worker deploys triggered). Checked live at 1366x768: rail + Home OK; /#/onboarding -> /#/home.
  Rollback: Cloudflare kampuslinkapp Deployments -> previous, or git revert -m 1 39ef901.
- RESPONSIVE PASS merged into feat/phase2-design 97d736c: lib/ui/responsive.dart (SizeClass, MaxWidthBox,
  ResponsivePage(+alignment), SliverMaxWidth, PhoneFrame, showFSheet, gridColumns), rail on wide screens, all main screens;
  phones unchanged. Full suite 1166 pass; 16 responsive goldens (test_screens/goldens/responsive). Pictures:
  docs/claude/responsive/{before,after}_*. Notes: RESPONSIVE_PASS.md. v16_screens_test goldens are the OLD 6 Dec dark/gold
  design (outdated before this pass; not in the suite). Website gets it only after the founder's yes (merge to main).
- SQL 138 RUN by founder 9 Dec: baseline in docs/claude/BASELINE_138.md (3015 FREE; lesson status check has no v2 value;
  question kind only mcq/true_false). Advisor approved Q1-Q6 (see BASELINE_138.md). Next: 139 to the advisor.
- 16 Dec: CONTENT V2 built (NOT run / uploaded / committed by the builder): SQL 139-146 (+ROLLBACK+TEST; local run
  `bash backend/sql/local_test/run_content_v2.sh <port>`: all tests pass, 1.4.0 fingerprint + V1 progress probe identical
  after every step/rollback), content repo tools/import_v2.py (+9 tests) and tools/art_v2.py (510 WebP in _cdn_out/v2/art),
  app debug-only preview (/content-v2, V2 WebP art; test/data/content_v2_test.dart). Advisor: ADVISOR_BUNDLE_CONTENT_V2.md.
  Details, run order, open questions: CONTENT_V2_BUILD.md.
- 20 Dec: advisor Q1-Q4 answered; Q1+Q2 coded 86127e4 (Py 96): calibration never drifts, stays BLOCKED in sim
  (needs >= 30 unhinted answers/item + converge test), undo = residual vs predicted, 0 false drops. Founder deleted
  store/DropDZ Workers; our 7 answer (checked by HTTP; wrangler login expired); crons 2/5 used. ONE advisor bundle
  ADVISOR_BUNDLE_20DEC.md (a-h, builder tools/make_bundle_20dec.py). Videos fixes 1-4 8f23722, full suite running
  (videos session). Next SQL number: 183. Nothing on production until the advisor reviews.
- 20 Dec (later): MERGED to main (founder yes): kampus-site PR #2 (privacy page clean: no chat/translation/store),
  app PR #4 (autopilot fixes) and PR #3 (brain nightly yml). Brain nightly dry run on main: green, "DRY RUN: nothing
  written", 4 shadow / 0 live, upload SKIPPED (run 50648308188). Founder deployed kl-push: version b7a9b5bd (prev 98c6a2a4).
- 20 Dec: VIDEOS OFF FOR LAUNCH (founder: Arabic pronunciation off). Video code stays; NO catalog published (CDN
  v2/video/<module>.json = 404 checked); founder uploads config.json "off" with NOTIF_RUNBOOK A7b (2 lines). ecfde0b:
  catalogs now wait for the first switch read (off = only config.json is read); test/video/video_off_test.dart (4).
  CDN config.json = {"videos":"off"} UPLOADED by the founder 20 Dec (checked: 200). Build WITHOUT --dart-define=FHEMT_VIDEO_PATH. TEST1 never to production paths.
- 20 Dec: full suite 1432 pass, 1 skip, 1 old local-only fail (onboarding sign-in Back): FULL_SUITE_20DEC.log.
  Privacy "Learning activity" text: PRIVACY_LEARNING_ACTIVITY_DRAFT.md -> advisor (no PR yet).
  NEXT: ONE test build (brain + Content V2 + new nav + XP Shop removed, videos off) ONLY when the founder says "build".
- 20 Dec: founder RAN 175/176 (ready; TEST ALL 4 PASSED) and 181/182 (ready; TEST ALL 4 PASSED) on production.
  Left: PR merges (founder answer pending: 2 old red checks), brain dry run, kl-push deploy (founder, wrangler login).
- 19 Dec late: founder RAN 169/170, 171/172, 173/174 on production: all expected results (switches off/shadow/rules_v1).
- 19 Dec late: all advisor-night items built, nothing on production: PR #3 (nightly yml on main), PR #4 (autopilot
  fix 1+2 + heartbeat reader), kl-push 9611e00 + 5d4a16c (fix 3B/4/5/6, brain minute earlier; SQL 181/182 NOT run;
  NOT deployed; ADVISOR_KLPUSH_DEPLOY.md), runbook b7b59ec, kampus-site PR #2 (legal). Brain fixes 03c3354 (Py 85):
  re-sim: calibration still FAILS (stays shadow), undo needs >=30 students (40-student run PASS), new SQL 175/176
  (notif counts for the bandit, NOT run). Advisor reply file: ADVISOR_19DEC_NIGHT_RESULTS.md (Q1-Q4).
- 19 Dec night ADVISOR: SQL 169-174 APPROVED (founder runs 9/10/11; switches stay off/shadow/rules_v1). PR #3 =
  brain_nightly.yml only on main (code from BRAIN_CODE_REF, 02:10 dry until BRAIN_NIGHTLY_LIVE) -> step 14 after merge.
  In progress: sim agent = 4 nightly fixes (no-hint calibration, paired same-weekday undo >=30 students, m = first
  minute -20, bandit per kind+form + io_live notif) + re-sim; autopilot session = PR to main (fix 1+2), kl-push
  bundle (fix 3B/4/5/6 + SQL 113 change, NOT deployed), runbook; website session = kampus-site legal PR. PR #2 waits.
- 19 Dec evening: advisor approved .env fix -> PR #2 (fix/web-no-env from main, NOT merged; needs founder's Workers
  Builds build command + build variables SUPABASE_URL / sb_publishable_ key first). Sim stages 3+4 done (cf9cdd5):
  9/10 pass, calibration FAILS (hinted first answers count as wrong) + 3 more design problems -> advisor. Follow-ups
  5670deb: skill-map colours in palette, NB remind clock + test permission (468 tests pass). ONE bundle
  ADVISOR_BUNDLE_BRAIN_STAGE34.md committed 6e6e8e2 -> advisor. Autopilot health (side session): AUTOPILOT_HEALTH.md,
  SQL 180 read-only; reds: autopilot_check.yml fails every run since 4 Dec, 08:00 summary never runs (V2 off).
  home_daily5 goldens: remake AFTER founder's phone check. Nothing on production until the advisor reviews.
- 19 Dec: WEBSITE FIXED by Claude (founder asked): kampuslinkapp was serving 433f7cd0 = feature-branch PREVIEW build 1.4.1+18
  (dashboard "Rollback to previous version" picked it after the wrong 18 Dec deploy eb9e7aff). `wrangler rollback` to
  f1bcdbee (main d1360fa, 16 Dec): live = build 16, bindings ASSETS only (no R2). Never use "previous version": branch
  previews are in the list. Wrangler reaches the Cloudflare API only outside the sandbox. Open (advisor OK needed): every
  web build ships assets/.env (pubspec asset; public values) -> fix proposed in the bundle.
- 19 Dec: founder RAN 167 (4|26|0|true), 168 ALL 5 PASSED, 166 (testers|2|true, early, advisor accepted). kl-brain live
  (brain.kampus-link.com/health 200). Brain stages 3+4 built + pushed: SQL 169/170, 171/172, 173/174 (local all pass,
  NOT run), kl-push brain planner + 08:00 night line (node 91/91, NOT deployed), nightly job + daily digest (Py 72),
  app 3a Home order + founder nightly view (brain tests 132). Older failing tests (not 3a): home_build15 NB reminder
  (fixed date 13 Dec), no_hard_coded_colours (skill_map_page 4 colours), stale 6 Dec home_daily5 goldens.
  Founder steps: FOUNDER_BRAIN_STEPS.md (0 done, 9-16 after advisor). Bundle: tools/brain/make_advisor_bundle.py ->
  ADVISOR_BUNDLE_BRAIN_STAGE34.md (head BUNDLE_HEAD_BRAIN_STAGE34.md). Cost: BRAIN_R2_COST.md. Sim stages 3+4: agent running.
- 18 Dec (later): founder RAN 164 (ready true) + 165 ALL 4 PASSED on production. SQL 167/168 coefficients (advisor values, decision 186/2006) committed 7b2ad04, local OK, waiting advisor final OK. FOUNDER_BRAIN_STEPS.md = his ordered steps (kl-brain deploy, CDN upload loop, 167/168, native check, build, 166, phone test). Stage 3 + stage 4 agents running (design BRAIN_STAGE34_DESIGN.md).
- 18 Dec: ADVISOR_BRAIN_REPORT_18DEC.md written (status, evening answers, sim round 3, asks for advisor, founder 9 steps, content team, ALL brain SQL 160-166 full text). SQL 166 brain mode=testers (+rollback) written, tested locally, committed 4255c2d, NOT run. Stage 3 SQL now 167+. Waiting: advisor OK 164/165/166 + official coefficients + K floor decision.
- 17 Dec (evening 2): ADVISOR evening answers built. SQL 164 (+165 test) brain_config returns brain_settings bac_subjects/bac_date (never app_config); local runner: 165 4/4, 1.4.0 fingerprint IDENTICAL with rows set, negative control OK; NOT run (advisor first: ADVISOR_BRAIN_164.md). Python 337690f (bac-3 cap, bac mode last 14 d, 2 focus >= 30 min, default weight 1, review 0.50 > 10 due, backlog valve + forgotten order); sim round 3: weak (b)/(c) and K floor NOT adopted (report section 10). Dart 997e7e8 + e8084f4 (brain config override, dayModules, history new, bac mode line + past paper button). Tests: brain 123, Py 44, screens 53. Spec section 18. bac_date already in app_config (SQL 61): no founder step for it. Stage 3 SQL moves to 166+.
- 17 Dec (night): lead report written: docs/claude/BRAIN_REPORT_FOR_LEAD_17DEC.md (done, tests, founder 8 steps, content team 4 asks, advisor 8 questions, gaps, stages 3-4). Copy in the shared notes folder.
- 17 Dec (night): BRAIN stages 1+2 COMPLETE on feat/phase2-design (pushed, 7da938a + NB test fix): Dart synced to advisor rules (full-day planner across subjects, bac cap -14 d + spread via app_config bac_date, backlog-first, longer offer weekly, calm done line). Tests: test/brain + migration 104 pass, Python 42 pass, screen tests (home/games/NB/challenge/module) pass. Switch brain_settings mode = off. Founder TODO before testers: deploy kl-brain (DEPLOY_KL_BRAIN.md), publish CDN brain files (tools/brain/make_brain_cdn.py + upload v2/brain), set app_config bac_date, native check brain_strings, then test build + mode testers. Advisor: report section 8 (8 questions). Next stages 3-4.
- 17 Dec (late): BRAIN stage 2 APP merged (284e6b0: plan card on Home, BrainSessionPage + struggle ladder, placement, skill map icon on subject page, personal Daily 5, game order, NB/challenge recap, inspector picks; strings in lib/features/brain/brain_strings.dart NEEDS NATIVE CHECK ar+fr). Advisor 17 Dec answers merged 2710118 (bac cap -14 d + spread, Again next session, longer offer weekly, backlog-first, full-day planner; sims maths 3014 + philo 3006 + full M day; CONTENT_REQUESTS_BRAIN.md). Dart sync agent running (2 planner vectors fail until then; merge NOT pushed). CDN brain files not published: tools/brain/make_brain_cdn.py + upload (founder yes).
- 17 Dec: BRAIN stage 2 maths + simulator merged c322b62: tools/brain/brain_plan.py + vectors, 32 Py tests; sim on real chem 3013. Spec BRAIN_V1_SPEC.md (8-17), report BRAIN_SIM_REPORT.md (+ brain_sim/ charts) for the advisor. FAILs: strong 92 % (content ceiling, few level-3 items), weak <75 % on single short days (63/300). Stage 2 app agent running.
- 17 Dec: BRAIN stage 1 app wiring merged 2934c11 (pushed): lib/data/brain (switch brain_config cached daily, collector brain_events, Elo per answer, FSRS replaces Leitner only when on, missed-skill rule, uploader to KL_BRAIN_URL, backup brain_save + restore), drift schema v3 (2 new tables), /founder/brain inspector. Off = Leitner unchanged. test/brain 36 + migration 4 pass. Open: NB answers have no item/module so kl-brain skips them; card reviews feed FSRS only. Stage 2 spec + simulator agent running.
- 17 Dec: kl-brain Worker merged (ec2c609 + 8dcde1c), 19 tests pass, NOT deployed. Private bucket kl-brain-private (founder creates). Founder steps: DEPLOY_KL_BRAIN.md (deploy only after founder yes). App stage 1 wiring agent running.
- 17 Dec: SQL 160 + 161 RUN on production (founder), 162 ALL 6 PASSED, 163 ALL 10 PASSED. (Founder also ran both rollbacks by mistake; 161 re-run fixed it; 160 rollback had no effect.) Brain mode = off. sync_progress untouched.
- 17 Dec: BRAIN stage 1 engines merged (8da1a3b): lib/brain (Elo, levels, FSRS-6, box move, packed card memory, skill state), tools/brain Python twin + vectors; Py 15 + Dart 14 pass. Spec BRAIN_V1_SPEC.md. Not wired to screens. Next: collector (drift brain_events), kl-brain Worker, inspector, wiring behind brain switch.
- 17 Dec: BRAIN stage 1 SQL 160-163 written + tested locally (all pass, sync_progress + 1.4.0 fingerprint identical), committed, NOT run. Bundle: ADVISOR_BRAIN_160_163.md (2 changes from design: own RPCs not sync_progress ops; switch in brain_settings not app_config). Next: advisor OK -> founder runs 160+162, 161+163; meanwhile app stage 1 (Elo, FSRS, collector, inspector) + kl-brain Worker.
- 17 Dec (midday): 3013 WRITTEN (1159 rows) + set_state(3013) -> ALL 15 modules V2 for testers (rollout 0%). Build +18 UPLOADED by founder to Internal testing. Next: founder phone test of +18; then brain stages 1-2 (SQL 160+ bundle to the advisor).
- 17 Dec (morning): set_state('v2') run for the 13 modules, DB 156 MB. 3013 second dry run: 0 unmapped, 47 by position (sim 0.74-0.99, formatting only). Waiting advisor OK -> write 3013 -> set_state(3013). Report: CONTENT_V2_IMPORT_REPORT.md.
- 17 Dec (02:25): TEST BUILD 1.4.1+18 built (signed AF:0A:47...59:86, 82 MB): build/releases/kampuslink-1.4.1+18.aab, with
  FHEMT_CONTENT_V2_RELEASE=true. = fbf5751: V2 inside Study for testers (e2475b5) + subject pictures everywhere (b9f9822) + Nav V2 +
  notif V2 + founder page. Supersedes +17 (do not upload +17). Next: founder uploads +18 to Internal testing + morning steps
  in CONTENT_V2_IMPORT_REPORT.md (set_state 13 modules, 3013 second dry run). Open: home_build15 NB-reminder test fails also on base (pre-existing).
- 17 Dec (night): 13 modules WRITTEN (39,967 V2 rows total incl. 3003; 0 errors, 0 unmapped). set_state for the 13 NOT run yet. 3013: 27 edited items in chapter_02 map by position (sim 0.74-0.99, formatting only), 20 in chapter_04 still unmapped -> second dry run. Report + founder morning steps: CONTENT_V2_IMPORT_REPORT.md. Pictures everywhere merged (2ccfc57). V2-in-Study agent running.
- 16 Dec (night): SQL 147 RUN + 148 ALL 3 PASSED (TM English). BRAIN_V1_DESIGN.md APPROVED (answers in its section 10). Order: V2 in Study + pictures + build +18, then brain stages 1-2 (SQL 160+ bundle), 3-4; simulator before students. 14-module import + 3013 by-position dry run: lines given, waiting.
- 16 Dec (evening): Home pictures fix (manifest names chapter_ref too, live). Lead update: LEAD_UPDATE_CONTENT_16DEC.md. Subject pictures (Study/Play/Home, rotating, Daily 5 too) in a worktree agent; build +18 only on go.
- 16 Dec (17:17): TEST BUILD 1.4.1+17 built (signed AF:0A:47...59:86): build/releases/kampuslink-1.4.1+17.aab, built with
  --dart-define=FHEMT_CONTENT_V2_RELEASE=true (V2 for testers). Contains Nav V2 c438e2f, notif V2, founder page, Content V2 9e71b71.
  Content V2 on production: SQL 139-146 RUN OK; 3003 pilot WRITTEN (771 rows, 239 mapped); art 511 files live (v2/art + manifest);
  content_v2_set_state(3003,'v2') asked (founder to confirm). DB 106 MB. 147/148 (TM English) written+tested, NOT run (advisor).
  Next: founder uploads +17 to Internal testing, checks 3003 + pictures; advisor OK -> remaining 14 modules; shadow day; phone proof.
- 16 Dec: website kampus-link.com now carries the PUBLISHABLE key (checked kind only; Supabase auth answers 200).
  Legacy keys still ON (founder deactivates at the very end, after the advisor). Legal pages live. SQL 139 RUN OK.
- 16 Dec (evening): see LEAD_UPDATE_16DEC.md (all open items). main d1360fa = Home+CORS+landing; legal PR fixed, not merged;
  Content V2 bundle approved by advisor (founder runs 139-146, 143_PRECHECK first).
- 16 Dec (late): SQL 150 RUN by founder -> BASELINE_150.md (all 7 guard md5 match; calendar PK day, kind holiday ok;
  pg_cron present; 51 tokens / 238 profiles). Advisor approved the notif bundle in principle; founder told "run 151".
  2232394 founder id 83c13571-... in 155 (+155_PRECHECK) and app fingerprint. Content V2 081da47 (SQL 139-146 + debug
  preview; local tests pass, 1.4.0 identical) + kampuslink-content 210261d (import_v2.py, art_v2.py; NOT pushed);
  bundle ADVISOR_BUNDLE_CONTENT_V2.md (141 has the founder id). 788da47 founder page /founder/notifs (server-gated; 23 tests pass). Founder ran 151+152 OK; told to run 153-156 (not 157/158).
  16 Dec 12:35 UTC: 153-156 run OK (founder admin abx2billion); kl-push DEPLOYED from feat/phase2-design (run 49797810912,
  79 tests, version 98c6a2a4, mode off). Laptop cannot reach the Cloudflare API (wrangler tail timeout) -> founder checks Logs.
  Was: after 155 -> deploy kl-push (mode off, founder yes) -> test build -> shadow day -> phone proof -> 157 ON.
- 16 Dec: NOTIF V2 complete on branch (not deployed, nothing run): SQL 150-158 ba12c0f; kl-push v2 7c43131+a409fa2;
  app 988b765 (sound C final = res/raw/fhemt_chime; 45 tests). e155284 repaired shelf_views.dart (zeroed by the 10 Dec
  crash inside 3eb9015). Advisor: ADVISOR_BUNDLE_NOTIF.md + ADVISOR_REPORT_16DEC.md. Founder: FOUNDER_STEPS.md.
  TM factory STOPPED (founder 16 Dec). Next: Content V2 (139-146, import_v2.py, art WebP, 3015/3020) running as the
  one heavy job; then founder page /founder/notifs (needed before the shadow/proof day).
- 15 Dec: 7c43131 NOTIF V2 server side (kl-push planner/outbox/variants/protect/events, kl-challenge result event,
  kl-home broadcast card, week sim; NOT deployed). MERGE RULE: Home+CORS yes -> merge main only up to adc7fda
  (kl-challenge after 7c43131 needs kl-push PushEvents deployed first: deploy order SQL 151/153/155 -> kl-push ->
  kl-challenge -> kl-home). Season time set 10 May-15 Aug 21:15 (check caught 14 May) - founder to confirm.
  Calendar: CALENDAR_2026_2027.md (summer_break 9 Jul-31 Aug confirmed; June start date needs founder).
- 10 Dec: 3eb9015 Home on laptops (wide plan card art beside text, HeroPlanCard.wideFrom 720; streak+bell at the end;
  phones unchanged; goldens without tonight's NB). adc7fda CORS cors.js in kl-home/kl-channels/kl-challenge (only
  kampus-link.com, www, localhost; fixes web "Couldn't refresh"; tests 17/10/13). NOT on main: waits founder yes
  (merge deploys the 3 Workers via path filters). Git note: a crash zeroed .git/refs/heads/feat/phase2-design and the
  index; restored to 97d736c (= origin + reflog) with update + read-tree; fsck clean.
- 10 Dec: NOTIFICATION_MAP.md (16 notifications, read-only). NOTIF_V2 redesign: NOTIF_V2_DESIGN.md DONE (SQL 150-164 planned;
  1.4.0 = comeback only via push_tokens.notif_v; 15 advisor questions) + ADVISOR_NOTIF_V2.md -> advisor first, then SQL one at a time, kl-push, app, dashboard. Chime candidates docs/claude/sounds/ (A/B/C, synthesized).
  Founder checklist: FOUNDER_CHECKLIST_10DEC.md (merge Home+CORS, publishable key, legal PR 3a/3b/3c, landing draft
  docs/claude/landing/, phone notification setting, sound pick). Flag: module chat still in app incl. 1.4.0 vs CLAUDE.md rule 6.
- 9 Dec night: 78e518d Back never returns to onboarding (router redirect when finished on this device; test).
  63ae4da SQL 138 READ ONLY (Content V2 facts) -> ADVISOR_138.md + ADVISOR_CONTENT_V2_QUESTIONS.md (NOT run).
  kampuslink-content 0f1f411: import_content.py REFUSES v2/, tm/, --v2 (factory's uncommitted --v2 work left as is).
  kampus-site PR https://github.com/Broeshasha/kampus-site/pull/1 legal pages -> Fhemt (NOT merged; founder checks chat lines + hello@ mailbox).
  Founder key steps for the website build variable: docs/claude/KEY_STEP_WEBSITE.md.
  Queued (heavy, after the responsive agent): light landing at / + Flutter at /app; art SVG -> WebP pre-render.
- Content V2 readiness report: docs/claude/CONTENT_V2_READINESS.md (read-only; do NOT run import_content.py on v2/tm).
- Play: production 1.4.0 (13); build 1.4.1+16 uploaded to Internal testing (signed AAB build/releases/kampuslink-1.4.1+16.aab).
- Founder phone (Villaon V30, Android 13, 2 GB, flaky USB) runs a DEBUG build (uid 10261). Back to Play: see MORNING_TODO.md.
- SQL run on prod: 119-125, 127 (step cap), 129 (NB server reminder, 8 Dec), 131 (channel reads, 8 Dec, test 132 ALL 7 PASSED), 133 (signup watch, 9 Dec, test 134 ALL 4 PASSED); tests 120/122/124/126*/128/130 passed
  (*126 failed -> found 127 bug). Founder rule: EVERY SQL file goes to the advisor BEFORE he runs it (127/128 skipped that).
- kl-push deployed 9 Dec @ 7f3acce (version 3e237ed6, + sign-up spike alert); before: 8 Dec @ 87d8a86 (kind 'nb', version ea055247; `wrangler deploy --config ./wrangler.toml`,
  the root wrangler.jsonc confuses wrangler otherwise). kl-live redeploy still waiting for founder yes (branch feat/live-backend).
- Next build = 1.4.1+17. Build ONLY on founder "GO" after "READY FOR FULL TEST".

## Done since build 16 (merged in feat/phase2-design, not yet on a phone except the debug build)
- Icon/splash/label Fhemt (vector adaptive icon, animated splash "Bac 2027": tools/brand/build_brand.py, SPLASH_BAC_YEAR.md).
- Crash fix (ref after await) + ANR fix (notification ledger: only changed notifications touched, after first frame).
- University frozen (bac-only onboarding; 1.4.0 university accounts read-only + note).
- UI polish list (button style, Home compact, subject tabs, game result, NB lobby button, onboarding legal, channels look).
- Debug red error banner + NET call log (debug only); warnings/errors to logcat in release.
- Sync crash loop fixed (353a8db); 10 analytics events registered.
- Founder bugs (fix/founder-c-bugs, 975 tests pass): offline check (own domains only), Home (cached first, no stuck
  workers.dev, 401 refresh), Reels whole-card tap, per-module Download with progress/error, Turnstile pre-warm + 25 s +
  retry + Google fallback, "Remind me" asks notification permission (NB channel night_battle_v2 HIGH).
- Notes of the live debug sessions: docs/claude/debug/SESSION_6DEC_NOTES.md.

## Done 8 Dec (after build 16)
- Founder diagnostics page /diag (Me > settings > "Diagnostics (founder)", founder account or debug only): app version, online
  + each own host status, push token saved (yes/no, never the token), notification/exact alarm/battery/last pushes
  (remindDiagnostics), last 50 warnings/errors, last 60 network calls, refresh + "Copy report". Tests test/features/founder_diag_test.dart.

- Home v2 part 1 merged (5dcbcff): nav Home/Study/Play/Me (Play amber pill), tab list app_config nav_tabs (default
  home,study,play,me; 'reels' = rollback), Play tab hub (NB card, labelled bot match, worlds, challenge, real division),
  Reels = full-screen /reels (Study 'Swipe cards', 'Lock it in' after game/lesson, resume bar), resume bar on tab roots.
  Screens docs/claude/screens_home_v2/ (play_tab, resume_bar; ar+fr; 1.0+1.3). Strings NEED NATIVE CHECK.

- Home v2 part 2 merged (89164a5): shelf Home (FhemtHomePage). lib/data/home/shelves/* : ShelfRanker interface +
  SimpleRulesRanker (brain = override shelfRankerProvider), ShelfContext, server+local merge, ChannelUnreadSource
  (LocalChannelUnreadSource now; channels job overrides channelUnreadSourceProvider), item ... sheet, HomeTint (lite =
  flat), chapter art (v1/art/manifest.json, fallback tile), skeleton. Contract docs/claude/ART_MANIFEST.md.
  kl-home shelves_v 2 (today_plan, bac_papers, v2Shelf cleaning) NOT deployed: founder yes first.
  Leftovers: mistakes/ready/review/bac papers/seasonal shelves are server-only; unread re-read on every Home build
  (check on V30); responsive_test home screens not re-run.
- Home v2 part 3 merged: motion kit lib/ui/fhemt/motion.dart (Pressable 0.96, springs, stagger, map expand route,
  stretch overscroll), Haptics helper + Me > Vibration switch (p2_haptics; game sounds choice now read at start: bug
  fix), ف pull-to-refresh, empty/error state widget, plan-done confetti once a day, streak flame pop, Study skeleton.
  Frame bench test/perf/home_scroll_bench_test.dart (PC debug: avg 5.2 ms, 5/150 frames >16.7 ms when a shelf is
  first built); phone numbers in /diag (last 5 Home scrolls). Not done: hero transition into lesson/Reels.
- Channels like WhatsApp merged (09543c3): lib/data/channels/channel_reads.dart ChannelReadStore (phone mark forward
  only + outbox, batches <=50, debounce 3 s, flush on close/pause/network/sign-in, back-off; pull get_channel_reads at
  start; before SQL 131: local only, one info line, retry 30 min). Feeds channelUnreadSourceProvider (Home, bell,
  list, badges). Feed opens at first unread + "New messages" line (reversed anchored list), >=50% visible = read,
  ↓N button, unread-first list, Study header icon with badge. Pinned posts kept after 7 days.
- SQL 131/132 channel read position (e67152d, + no_profile case): local test ALL 7 PASSED. NOT run.
  Advisor pack docs/claude/ADVISOR_131_132.md -> founder sends to the advisor BEFORE running RUN 131 + TEST 132.
- Store folder done (a539741, 6eef74e): store-play-listing merged; 8 screenshots x ar/fr/en of the NEW app (Home,
  Play, NB demo, lesson offline, Reels, channel at New messages, Me streak sample, mock exam) + feature graphic with
  the Fhemt logo, in store/play/screenshots + feature_graphic (gitignored; remake: tools\store\make_screenshots.ps1).
  store/play/README.md = click by click. offline_cases tests moved to the shelf Home.
- OPEN: ~10 app texts still say "KampusLink" (appTitle, shareMessage, bacConsent, remindersBatteryTip... in
  lib/l10n/app_*.arb) -> rename job, founder decision.
## KEY MIGRATION (founder 9 Dec, deadline mid-Jan 2027): audit approved -> docs/claude/KEY_MIGRATION.md.
1.4.0 PROVEN sb_publishable (founder's Play file, kind only; copy deleted). Done (NOT deployed): cb895b8 Bearer only
for eyJ keys (kl-challenge modulePaths, pick_daily5.py, build_nb.py; tests both kinds); 4d8afad kl-push + kl-live
read SUPABASE_SECRET_KEY ?? SB_SECRET (sb_key.js; tests); 89d8eb5 calm update texts (NEEDS NATIVE CHECK);
6db7124 SQL 137 read-only key check (ADVISOR_137.md). Video factory + Telegram code: no Supabase key (Telegram post
uses pick_daily5, fixed). C:\kampuslink-tg = old clone (fix/telegram-kick, 3 Dec), never deploy from it.
kl-challenge DEPLOYED 9 Dec (founder yes): branch feat/phase2-design pushed (6db7124, not main), dry run 48286011493
green, deploy run 48286177058, version d9ae3c54. Smoke: no login 401, unknown code 404. 20/30/40 still OFF (SQL 135 not
run). Undo = run the workflow on main. Next: founder phone test 1.4.0 challenge; SQL 137; dashboard last-used dates.

## READY FOR PHONE TEST 2 (9 Dec): branch feat/phase2-design (local, not pushed). Full suite 1154: 1151 + 3 fixed
(test-only: fixed date, 2 colour goldens) -> all pass; flutter analyze whole repo no issues; Workers kl-home 11,
kl-push 33, kl-challenge 6 pass. Waiting: founder phone test (debug build) or GO for 1.4.1+17; kl-challenge deploy
(check Cloudflare plan) then SQL 135; kl-home deploy; KampusLink texts.

## In progress (9 Dec, after the live debug session 8 Dec 23:52-00:14)
- Session report: docs/claude/debug/SESSION_REPORT.md. Fixes MERGED 469e101 (fix/debug-session-8dec): sync loop
  (serverStatsStoredProvider), bac never sends set_study_level, modulesChanged() after set_bac_profile + not_in_module
  = empty (info), analytics registry test (home_item, play_quick_match), guest_captcha app_config switch (default OFF:
  no Turnstile, no captcha text). Phone check: new bac onboarding = no set_study_level / no 400; Start = instant guest.
- Content audit DONE: docs/claude/GAMES_CONTENT_AUDIT.md. All 12 published subjects have game pools (94/94 chapters
  -> worlds). "No games" = APP BUG: gameModuleProvider (games_providers.dart:171) built once from half-downloaded
  lessons and never rebuilt; 20 s pool cap leaves empty pools; one failed chapter file drops all pools
  (duel_pool.dart:206-223); possibly cdn_version <> version for M/TM (needs a read-only SQL check). Fix job = (3b)
  below. Pipeline: duel_pool.py makes 492 card questions with 2 identical options (compare first line) -> fix +
  republish (founder). Not published: French 3009 (import stopped on set kind "story"), TM-only subjects empty.
  No real bac boss items: 3005 HG, 3007 EN, 3013 M chem, 3011 (1/6), 3008 (3/12), 3004 (4/10).
- Founder feedback 9 Dec (to do, in order after the fixes): (1) Night Battle card on Home compact + same quality on all
  game screens (Play tab, world map, level, result, lobby, live board); (3) build worlds for subjects that have
  questions; list subjects needing content; (4) Challenge a friend setup redesign: subject or Mixed -> topic chips
  (multi, "All topics") -> 5/10/20/30/40 questions; Send button fixed at the bottom; max 3 steps; ar/fr/en.
  (5) Swiping cards feels heavy (Reels, flash cards, episode cards): velocity-based flick, 1:1 follow from the first
  pixel, snappy spring, preload next 2-3 cards (images decoded at display size), no heavy work during the swipe
  (save/sync after the animation), smooth in lite; measure swipe frame times on the phone before/after.
- (6) COLOUR PASS (founder 9 Dec, do BEFORE the game-screen polish so it uses the new tokens): calm tinted palette
  (YT Music / Spotify / M3): surfaces = soft neutrals + 5-12% subject/brand tint; dark = #121212-#1A1A1A, never pure
  black/neon; strong colour only on main button, current tab, progress, amber #FFB703 (~90% calm / 10% colour);
  hero + subject pages: long multi-stop fade, no banding; ONE tonal token system (M3 tonal / fromSeed), no hex in
  widgets, light+dark from same tokens; AA contrast (4.5:1 body, 3:1 large/icons), no pure white on black, no
  flashing, red only for real errors; wrong answer = muted coral + shake, correct = calm green; lite = flat.
  Deliver docs/claude/COLOURS.md (token table light/dark), before/after screens (Home, subject page, game, cards,
  channels), list of every hard-coded colour moved to tokens.
- (3b) Games fix MERGED (fix/games-rebuild-9dec): worlds rebuilt on download/sync end, 8 s wait then "getting games
  ready" + auto update, per-chapter pool errors (retry 1 min / Retry), 3 files at a time, reason states; "coming soon" only
  for no game questions / not published. Not re-run: test_screens/v16_screens_test.dart.
- Game question count 2/10 always shown again (founder 9 Dec).
- Colour pass MERGED daca55e: lib/core/theme/palette.dart FPalette = only file with colour codes (fc + kc built
  from it); dark page #131417, text #E3E5EA; tints 12%; wrong = soft coral fc.wrong + WrongShake, red only real
  errors; Home fade 17 steps; subject page header flat 10% tint; lite flat. 222/224 literals moved (2 in Kampus Store
  untouched, allow-listed); test/fhemt/no_hard_coded_colours_test.dart. 9 lesson-render goldens updated.
  docs/claude/COLOURS.md (tokens + contrast), screens docs/claude/screens_colours/ (18 before / 18 after).
- Game screens polish MERGED: Night Battle card = one compact row (~72 dp; Remind me / 20:20 ✓ / Open / Play; live
  dot), full width on Play; map pill calm, map skeleton; answers outline only after answering; one main + soft
  secondary button; NB lobby/live/results calmer, LiveDot in motion.dart; bot label soft fill (shared, 8 places).
  Screens docs/claude/screens_games_polish/ (before_/after_). Left: NB reveal share bars faint; episode cards spinner.
- Challenge a friend redesign MERGED c21eef6: one screen, 3 steps (subject or Mixed / topic chips + All topics /
  5 10 [20 30 40 behind p2_challenge_40]), Play fixed at the bottom, capping line; title chips removed (auto title);
  arabic/french/islamic/tamazight sent as 'general' until the Worker update. Screens docs/claude/screens_challenge/.
  kl-challenge 5..40 + new subjects + one CDN read per file: d23997a NOT deployed (founder yes). Then SQL 135
  (p2_challenge_40 on; advisor pack docs/claude/ADVISOR_135_136.md). Risk: Mixed 40 from 40 different lessons = ~50
  subrequests (Workers Free limit 50; Paid 1000) - check plan before deploy.
  Not re-run: test_screens/responsive_test.dart challenge_new (may need challengeSizeOptionsProvider override).
- Light swipes MERGED (feat/light-swipes): lib/ui/fhemt/swipe.dart (FSwipePhysics: flick >= 200 px/s or 30% drag,
  FSpring.swipe ~0.35 s no bounce, follows finger from first pixel; SwipePager keeps 2 cards built each side;
  saves/resume/progress after settle). PC bench test/perf/swipe_bench_test.dart: Reels settle 880 -> 352 ms, heavy
  frames 24 -> 10 (lite 25 -> 1); episode 24 -> 0. Phone: /diag "Card swipes (last 5)". Left: Reels page spinner.
- Order now: -> NB card + game screens -> challenge redesign -> swiping.
- Sign-up spike alert: SQL 133 RUN on prod 9 Dec (134 passed). kl-push DEPLOYED 9 Dec (founder yes) from 7f3acce,
  version 3e237ed6 (only autopilot.js changed since ea055247; 33 Worker tests pass).

## Next (in order, one heavy job at a time; laptop 8 GB)
2. Home v2 + Play tab + premium feel (founder brief 8 Dec, full text: docs/claude/HOME_V2_BRIEF.md):
   a) navbar Home·Study·Play·Me (Play amber pill), tab list from server; Play tab = worlds, quick bot match, NB, challenge,
      league; Reels not a tab, opened from Home shelf / Study "Swipe cards" / after game-lesson / resume bar.
   b) server-driven Home shelves (kl-home; cached; local rules fallback behind a ranking interface), chips filter, hero
      "Today's plan", shelves list, resume bar above navbar, ⋯ menu per item. kl-home deploy only after founder yes.
   c) top tint from today's subject, smooth fade into background, AA text, animated; lite = flat fade.
   d) art contract ART_MANIFEST.md (chapter id -> square/wide/tall SVG + tint), fallback tile, fade-in, offline cache.
   e) premium feel app-wide: stretch overscroll, springs, hero transitions, staggered lists, shimmer, press scale 0.96,
      haptics (+setting), type/icon/radius families, celebrations, ف pull-to-refresh, illustrated empty/error states,
      frame-time measurement of Home scroll.
   Screens: docs/claude/screens_home_v2/ (Home top/middle/bottom, Play, Reels from shelf, resume bar; ar+fr, 360x800).
2b. Channels like WhatsApp (founder brief 8 Dec, docs/claude/CHANNELS_WA_BRIEF.md): open at first unread + "New
   messages" divider, read position local+server, "↓ N" button, read-on-screen, unread badges everywhere, "Your channels"
   Home shelf near top behind the shelf ranking interface. Read-position SQL -> advisor first; kl-channels change -> ask.
3. Store folder job (branch store-play-listing: listing texts done; screenshots script + feature graphics NOT done).
4. Full tests, then tell founder "READY FOR FULL TEST"; wait for GO; build 1.4.1+17 (signed AAB, same upload key).

## Post-launch
- Play Integrity check for guest creation (invisible, no puzzle) via a Worker (verify the integrity token, then
  create the guest), to replace captcha. Plan before building; founder yes for the Worker.

## Open founder decisions
- kl-live redeploy yes/no; FCM_SA secret name check. Telegram 20:00 post in Ramadan -> 22:00? Ramadan dates estimated.
- Google sign-in on debug build needs debug SHA-1 in Firebase (MORNING_TODO.md) - only if wanted.

## Commands that matter
- Analyze: `flutter analyze <files>` (whole repo takes ~10 min here). Tests: targeted `flutter test <files>`; one full run at the end.
- Screens: `flutter test test_screens/<file> --update-goldens` (pictures in docs/claude/screens*, never committed).
- Local SQL test: throw-away Postgres (initdb -A trust in scratch, pg_ctl -o "-p 5533"), `bash backend/sql/local_test/run_127.sh 5533`.
- SQL hand-off: numbered file + rollback + test; advisor pack via script that embeds files byte-for-byte; founder runs RUN + TEST only.
- Release build: `flutter build appbundle --release` (~16 min; pause 360 Total Security); cert SHA-1 must be AF:0A:47:...:59:86.
- Debug build for phone: `flutter build apk --debug --target-platform android-arm`, then `cd android && ./gradlew --stop`.
- Phone log: adb logcat --uid=<uid> to docs/claude/debug/ (auto-restart loop; USB drops often).
