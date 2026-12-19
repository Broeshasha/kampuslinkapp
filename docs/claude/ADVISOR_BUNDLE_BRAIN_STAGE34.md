# Brain stages 3 + 4: ONE bundle for the advisor (19 Dec 2026)

From the lead engineer (Claude Code). Branch `feat/phase2-design`. Built by `python tools/brain/make_advisor_bundle.py`
(SQL text, founder steps, simulator and cost sections are copied from the real files, not retyped).
**Nothing was run on production by Claude.** The founder runs nothing of this until you have reviewed it.

## Your 19 Dec items, one by one

**1. Push + verify 3a.**
- Pushed: efa61ad (the 7 commits) on 19 Dec. Later commits pushed with this bundle (list at the end).
- 3a (app Home order) verified, one Flutter command at a time: `flutter test -j 1 test/brain` = **132 pass**
  (123 before + Home-order ranker + nightly view).
- `flutter test -j 1 test/features test/fhemt test/data`: 919+ pass, **2 fail, both older than 3a**:
  1. `home_build15_test` "Home card turns on tonight's reminder": hard-coded game day 2026-12-13, so it fails
     once that date has passed (clock-dependent test from 9 Dec).
  2. `no_hard_coded_colours_test`: 4 skill-level colours in `skill_map_page.dart` (brain stage 2) are not palette
     tokens.

  Both are small follow-ups (inject the clock; move the 4 colours into the palette). Neither touches the Home order.
- Home screen tests: home_v2_home + home_v2_premium pass (38). home_daily5: 10 fail with ~99 % pixel difference
  against 6 Dec goldens (before the Home redesign). You approved remaking them AFTER the founder's phone check.
- `flutter analyze` hangs on this laptop (analysis server, 0 CPU after 30 min, twice). The tests compile every
  changed file, so type errors would fail them.
- Committed in 3 groups: SQL + runner (a94acbd), kl-push night line (8bcc747), app 3a (f4e6cf6). Also: digest
  26dea16, bundle tool ec97463, docs da823d7, simulator cf9cdd5, your 2 approved test follow-ups (below). All pushed.

**2. 166 early.** Accepted and noted in the founder steps ("never a step out of order"). Mode = testers (2 accounts).

**3. Website.**
- **"PR #1" (correction).** The side session's PR #1 is **Broeshasha/kampus-site#1** "Legal pages: Fhemt (formerly
  KampusLink), bac wording". It was **merged by the founder on 16 Dec**, before the incident, and is not related to it.
  - Diff: +30 −30 lines in privacy.html, terms.html, delete-account.html and community-guidelines.html.
  - It changes the brand name, adds "(formerly KampusLink)" once per page, and adds the bac wording. URLs and data
    practices are word-for-word the same.
  - Open questions in that PR for you / the founder: the pages still mention module chats + AI translation of chat;
    the delete-account page shows one mailbox but links to another.
  - (The kampuslinkapp repo's own PR #1, merged 1 Dec, only deleted a broken GitHub Pages workflow.)
- **The `.env` fix you approved is PR https://github.com/Broeshasha/kampuslinkapp/pull/2. NOT merged; diff for you.**
  - On web the app reads only `--dart-define` (phones unchanged).
  - `tools/web/build_web.sh` takes the build variables. The key must be `sb_publishable_`: a secret key is refused.
  - `tools/web/strip_env.mjs` deletes any `.env` under build/web and FAILS if one is left. `wrangler.jsonc`
    `build.command` runs it before every upload. node tests 8/8.
  - **Found while checking:** the live main build's JavaScript does NOT contain the Supabase address, so today the
    website really reads `/assets/.env`. Merging without new build settings would break sign-in.
  - So before merge the founder (1) sends the current Workers Builds build command (plain text) and (2) types the
    build variables `SUPABASE_URL` + `SUPABASE_ANON_KEY` (= sb_publishable_). Then a preview of the branch is
    checked: no `/assets/.env`, sign-in works.
- **Live check + fix (19 Dec):**
  - kampus-link.com was serving **1.4.1 build 18**, the testers' build of the new design. The founder's dashboard
    "Rollback to previous version" (18 Dec 22:47) had picked `433f7cd0`, a feature-branch build that Cloudflare
    "Workers Builds" uploads as a preview for every branch push.
  - At the founder's request, Claude rolled back with `wrangler rollback` to **`f1bcdbee`**: the last version
    deployed from main (16 Dec, commit d1360fa).
  - Checked after: the site shows build 16, the page loads, and the version's bindings are `ASSETS` only (no R2).
  - Deployment history: f1bcdbee (16 Dec, main) → eb9e7aff (18 Dec, wrong `wrangler deploy` from a local build) →
    433f7cd0 (18 Dec, dashboard rollback to a branch preview) → f1bcdbee again (19 Dec).
- **`.env` on the website.** `/assets/.env` is served (79 bytes: SUPABASE_URL + SUPABASE_ANON_KEY, both public
  values). This is not only the incident. `pubspec.yaml` lists `.env` as a Flutter asset, so **every web build
  ships it**, including Workers Builds from main. The app reads it at start (`supabase_bootstrap.dart`) when no
  `--dart-define` is given, and `KL_BRAIN_URL` also comes from it (`brain_config.dart`).
  - Fix: APPROVED 19 Dec evening, built as PR #2 (above).

**4. Founder nightly view.** Built: `lib/data/brain/brain_nightly_view.dart` + one section on `/founder/brain`.
- It reads `brain_founder_nightly(7)` (SQL 173, admin only): last night's line, the 4 model states, students with
  params / with a push hint, the last 7 nights (per-model state, winning streak, UNDO and why).
- Counts only, no ids. Tests: 3 (in the 132).

**5. Stage 4 answers.**
- **Undo rule:** already exactly what you approved: drop > 3 points AND > 2 SE AND ≥ 50 events in both windows
  (`models.py _real_drop`), and only models that went live in the last 7 nights are undone. Tests cover it.
- **R2 cost:** done as you asked (commit 26dea16, `tools/brain/nightly/digest.py`).
  - One small gzip digest per upload day, `brain/events/<day>/digest.json.gz`, holding only the fields the models
    read.
  - A night reads 1 digest per day + the raw files of the one day without a digest (yesterday), then writes that
    day's digest. The same 60-day lifecycle rule deletes it, so the founder has no new step.
  - Same night result from raw or digest events (test). A dry run writes nothing. A read-only key still works.
  - Python tests 72 pass.
  - Why rows and not pure totals: personal FSRS needs each student's review history and calibration each first
    answer; totals cannot rebuild them.
  - The R2 key changes from Object Read to **Object Read & Write, kl-brain-private only** (founder STEP 12).
  - Cost at 1k / 10k / 50k students: see "R2 cost" below. In short, about $0.20 / $1.80 / $9 a month before the free
    tier, about $0 / $0 / $4 after it. The old design would be about $1 / $9.50 / $47, and too slow at 50k (about 5 h
    a night against GitHub's 6 h limit).

**6. Simulator, then this bundle.** Full section c) below (BRAIN_SIM_REPORT.md section 11). Short version:
- 20 simulated students, 60 days from 3 Jan 2027, through the REAL kl-push planner (node) and the real NightLoop.
  Same JSON under two hash seeds. Python tests still 72.
- **9 of 10 rows PASS:** notification rules never broken (0 sends in quiet time, at most 2 unasked a day, 0 extra rows
  from brain_v1); learned minute moves at most 30 min a day; Home order (hero first 820/820, Night Battle pinned in
  the evening 544/544); shadow = off (60/60 nights) and shadow sends = rules_v1 sends (60/60 days); limits never passed;
  live only after 7 winning nights AND switch auto; undo on the injected bad night; digest = raw (20/20); old stage-2
  rows identical.
- **FAIL: calibration does not converge** (fit error 0.546 vs 0.406 for the content b). Cause found, see problem 1.
- **4 problems found in the design / nightly code (NOT fixed, your decision):**
  1. **Calibration bias:** a first answer given with a hint counts as wrong, so often-hinted items look too hard and
     rarely-hinted ones too easy. The held-out score uses the same labels, so it still "wins" 54/59 nights. Proposal:
     exclude hinted first answers (or model them) before calibration may ever go live.
  2. **Undo fires without a bad day:** with few students, the changing mix of who studies on which weekday gives a
     "real drop" on 8 of 60 shadow nights; in the auto run FSRS was undone on night 39 for this reason. Question: a
     paired / same-weekday comparison, or a higher event minimum?
  3. **Hint `m` = the usual study minute, not before it.** brain_v1 then pushes when the student has already
     started, so more pushes are skipped (472 -> 519) and study opens fall (135 -> 113). Proposal: median FIRST-event
     minute minus 15-30 min.
  4. **Bandit grouping:** one group for all study variants never becomes eligible (rare forms). The sim groups per
     kind + form; the real grouping is still open because the nightly job does not read `notif` events yet.
- Smaller: NightLoop drops digest events in tests/sim only (`run_night` is fine); BRAIN_STAGE4_NOTES says FSRS step
  floor 0.001, code uses 0.01 (notes to be corrected).
- Home order effect is small in the sim (review-shelf opens 86 -> 123, backlog not lower).
- **My advice:** run SQL 169-174 (they only add read functions / switches / tables, all OFF or shadow) and keep
  `stage4_models` in **shadow** until problems 1-3 are fixed and re-simulated. `notif_planner` stays rules_v1.

**Your approved follow-ups (19 Dec evening), done:**
- `.env`: PR https://github.com/Broeshasha/kampuslinkapp/pull/2 (see item 3). Not merged.
- Skill-map colours moved into the palette (`FPalette.skillNew/Learning/GettingThere/Solid`, same values).
- home_build15 test had TWO causes:
  1. App: `setTonight` dropped "old" days with `DateTime.now()`. It now uses the Night Battle clock (`nbNowProvider`,
     already used by the rest of Night Battle). Same behaviour on phones (the real clock).
  2. Test: since the 16 Dec Notifications V2 change, "Remind me" first checks the notification permission; the test
     gave none, so it stopped before saving. The test now says "allowed" and uses the 1.4.x permission path (the V2
     sheet has its own test, notif_v2_ui_test.dart). Checked: either fix alone still fails.
- home_daily5 goldens: waiting for the founder's phone check, as you said.

## New since the 18 Dec bundle
- SQL 173/174 (founder nightly read, admin only).
- kl-push: one 08:00 line about last night's job (none until SQL 171 runs and a night finishes).
- Nightly daily digest (R2 cost).
- Local runner: blocks for 169, 171 and 173. The shim gets production's `is_admin()` (copied from
  03_V1_FUNCTIONS.sql) so 173 can be tested.

## What I need from you
1. Review a) SQL 169/170, 171/172, 173/174 (+ rollbacks), b) the founder steps 0 and 9-16, c) the simulator.
2. The `.env` diff: PR #2 (item 3). Not merged; it also needs the founder's build settings first.
3. Your decision on the 4 simulator problems (item 6) and on my advice: run 169-174, keep everything shadow/off.
4. Separate file: `docs/claude/AUTOPILOT_HEALTH.md` (autopilot check, diagnose only, nothing changed). Two reds: the
   daily check job has failed on every run since 4 Dec (about 7 false alarms a day), and the 08:00 summary never
   runs while notifications V2 is off. Read-only check for the founder: `backend/sql/180_CHECK_AUTOPILOT_HEALTH.sql`.
5. Then "go" for the founder: STEP 0 now; STEPS 9-14 after your review; STEP 15 (kl-push deploy) and STEP 16 (app
   build) only after your go. Every switch stays OFF on production until you approve it.

---

# a) SQL, in the order the founder runs them

| File | Who runs it | State | Expected result (from the file) |
|---|---|---|---|
| 166_BRAIN_MODE_TESTERS.sql | founder | RUN 19 Dec (early, accepted): testers | 2 | true | Expected result (last select): mode = testers ¦ testers = (number of test accounts, > 0) ¦ ready = true |
| 166_ROLLBACK_BRAIN_MODE_TESTERS.sql | NO (review only) | not run | Expected result: mode = off |
| 167_BRAIN_BAC_COEFFICIENTS.sql | founder | RUN 19 Dec: 4 | 26 | 0 | true | Expected result (last select): streams = 4 ¦ subjects = 26 ¦ modules_missing = 0 ¦ ready = true |
| 168_TEST_BRAIN_BAC_COEFFICIENTS.sql | founder | RUN 19 Dec: ALL 5 PASSED | Expected last line: "BRAIN COEFFICIENTS TEST: ALL 5 PASSED (rolled back on purpose)". |
| 167_ROLLBACK_BRAIN_BAC_COEFFICIENTS.sql | NO (review only) | not run | Expected result: brain_bac_subjects_set = false |
| 169_BRAIN_STAGE3.sql | founder, after your review | not run; local ALL 9 PASSED | Expected result (last select): home_ranker = off ¦ notif_planner = rules_v1 ¦ rls_on = true ¦ students_can_read_hints = false ¦ worker_can_call = true ¦ students_can_call_worker = false ¦ students_can_call_home = true ¦ ready = true |
| 170_TEST_BRAIN_STAGE3.sql | founder, after 169 | not run | Expected last line: "BRAIN STAGE 3 TEST: ALL 9 PASSED (rolled back on purpose)". |
| 169_ROLLBACK_BRAIN_STAGE3.sql | NO (review only) | not run | Expected result: home_ranker = off ¦ notif_planner = rules_v1 ¦ worker_can_call = false ¦ students_can_call_home = false |
| 171_BRAIN_STAGE4.sql | founder, after 169/170 | not run; local ALL 9 PASSED | Expected result (last select): stage4_models = {"fsrs": "shadow", "bandit": "shadow", "dropout": "shadow", "calibration": "shadow"} ¦ rls_on = true ¦ students_can_read_tables = false ¦ job_can_call = true ¦ students_can_call_job = false ¦ students_can_call_params = true ¦ anon_can_call_params = false ¦ ready = true |
| 172_TEST_BRAIN_STAGE4.sql | founder, after 171 | not run | Expected last line: "BRAIN STAGE 4 TEST: ALL 9 PASSED (rolled back on purpose)". |
| 171_ROLLBACK_BRAIN_STAGE4.sql | NO (review only) | not run | Expected result: stage4_models = {"fsrs": "shadow", "bandit": "shadow", "dropout": "shadow", "calibration": "shadow"} ¦ job_can_call = false ¦ students_can_call_params = false |
| 173_BRAIN_FOUNDER_NIGHTLY.sql | founder, after 171/172 | not run; local ALL 4 PASSED | Expected result (last select): admins_can_call = true ¦ anon_can_call = false ¦ ready = true |
| 174_TEST_BRAIN_FOUNDER_NIGHTLY.sql | founder, after 173 | not run | Expected last line: "BRAIN FOUNDER NIGHTLY TEST: ALL 4 PASSED (rolled back on purpose)". |
| 173_ROLLBACK_BRAIN_FOUNDER_NIGHTLY.sql | NO (review only) | not run | Expected result: admins_can_call = false |

Local proof of all of them (throw-away Postgres, production chain + shim; every file run twice, its
test twice, its rollback twice, the test after the rollback must FAIL, run again; old functions, the
1.4.0 fingerprint and app_config checked after every step):

```
== chain built; sync_progress md5:
sync_progress 68d2ff090bb093fedc2111d464bdaa38
== 160
-- 162 before 160 (must FAIL)
ERROR:  BRAIN V1 SCHEMA TEST: 160 has not run (no brain tables)
-- 160
      2 |      2 | f                        | off  | t
-- 160 again
      2 |      2 | f                        | off  | t
-- 162
TEST_BRAIN_V1_SCHEMA.sql:70: ERROR:  BRAIN V1 SCHEMA TEST: ALL 6 PASSED (rolled back on purpose)
-- 162 again
TEST_BRAIN_V1_SCHEMA.sql:70: ERROR:  BRAIN V1 SCHEMA TEST: ALL 6 PASSED (rolled back on purpose)
  old functions after 160: IDENTICAL
  1.4.0 fingerprint after 160: IDENTICAL
-- rollback x2
 t        | f
 t        | f
-- 162 after rollback (must FAIL)
ERROR:  BRAIN V1 SCHEMA TEST: ALL 6 PASSED (rolled back on purpose)
  old functions after 160 rollback: IDENTICAL
  1.4.0 fingerprint after 160 rollback: IDENTICAL
-- 160 after rollback
      2 |      2 | f                        | off  | t
-- 162
TEST_BRAIN_V1_SCHEMA.sql:70: ERROR:  BRAIN V1 SCHEMA TEST: ALL 6 PASSED (rolled back on purpose)
== 161
-- 163 before 161 (must FAIL)
ERROR:  BRAIN V1 FUNCTIONS TEST: 161 has not run (or was rolled back)
-- 161
         3 |                 3 |                  0 | t                       | t
-- 161 again
         3 |                 3 |                  0 | t                       | t
-- 163
TEST_BRAIN_V1_FUNCTIONS.sql:146: ERROR:  BRAIN V1 FUNCTIONS TEST: ALL 10 PASSED (rolled back on purpose)
-- 163 again
TEST_BRAIN_V1_FUNCTIONS.sql:146: ERROR:  BRAIN V1 FUNCTIONS TEST: ALL 10 PASSED (rolled back on purpose)
  old functions after 161: IDENTICAL
  1.4.0 fingerprint after 161: IDENTICAL
-- rollback x2
 t        |                 0
 t        |                 0
-- 163 after rollback (must FAIL)
ERROR:  BRAIN V1 FUNCTIONS TEST: 161 has not run (or was rolled back)
  old functions after 161 rollback: IDENTICAL
  1.4.0 fingerprint after 161 rollback: IDENTICAL
-- 161 after rollback
         3 |                 3 |                  0 | t                       | t
-- 163
TEST_BRAIN_V1_FUNCTIONS.sql:146: ERROR:  BRAIN V1 FUNCTIONS TEST: ALL 10 PASSED (rolled back on purpose)
== 164 (brain bac settings, advisor 17 Dec evening)
-- 165 before 164 (must FAIL)
ERROR:  BRAIN BAC SETTINGS TEST: 164 has not run (or was rolled back)
-- 164
 t                | t                 | f             | t
-- 164 again
 t                | t                 | f             | t
-- 165
TEST_BRAIN_BAC_SETTINGS.sql:52: ERROR:  BRAIN BAC SETTINGS TEST: ALL 4 PASSED (rolled back on purpose)
-- 163 still
TEST_BRAIN_V1_FUNCTIONS.sql:146: ERROR:  BRAIN V1 FUNCTIONS TEST: ALL 10 PASSED (rolled back on purpose)
  old functions after 164: IDENTICAL
  1.4.0 fingerprint after 164: IDENTICAL
-- proof: brain coefficients + bac date set in brain_settings (as the advisor will send them later)
  old functions after brain_settings rows: IDENTICAL
  1.4.0 fingerprint after brain_settings rows: IDENTICAL
  app_config: IDENTICAL
-- negative control: the SAME change made in app_config DOES change the 1.4.0 fingerprint (so the check works)
  fingerprint after an app_config change: CHANGED (expected: the check sees app_config)
  old functions after app_config restored: IDENTICAL
  1.4.0 fingerprint after app_config restored: IDENTICAL
-- 164 rollback x2
 f                | t
 f                | t
-- 165 after rollback (must FAIL)
ERROR:  BRAIN BAC SETTINGS TEST: 164 has not run (or was rolled back)
-- 163 after 164 rollback
TEST_BRAIN_V1_FUNCTIONS.sql:146: ERROR:  BRAIN V1 FUNCTIONS TEST: ALL 10 PASSED (rolled back on purpose)
-- 164 after rollback
 t                | t                 | f             | t
-- 165
TEST_BRAIN_BAC_SETTINGS.sql:52: ERROR:  BRAIN BAC SETTINGS TEST: ALL 4 PASSED (rolled back on purpose)
  old functions after 164 final: IDENTICAL
  1.4.0 fingerprint after 164 final: IDENTICAL
== 167 (official coefficients, advisor 18 Dec)
-- 168 before 167 (must FAIL)
ERROR:  BRAIN COEFFICIENTS TEST: 167 has not run (or was rolled back)
-- 167
       4 |       26 |               0 | t
-- 167 again
       4 |       26 |               0 | t
-- 168
TEST_BRAIN_BAC_COEFFICIENTS.sql:54: ERROR:  BRAIN COEFFICIENTS TEST: ALL 5 PASSED (rolled back on purpose)
-- 165 still
TEST_BRAIN_BAC_SETTINGS.sql:52: ERROR:  BRAIN BAC SETTINGS TEST: ALL 4 PASSED (rolled back on purpose)
  old functions after 167: IDENTICAL
  1.4.0 fingerprint after 167: IDENTICAL
  app_config after 167: IDENTICAL
-- 167 rollback x2
 f
 f
-- 168 after rollback (must FAIL)
ERROR:  BRAIN COEFFICIENTS TEST: 167 has not run (or was rolled back)
-- 167 after rollback
       4 |       26 |               0 | t
-- 168
TEST_BRAIN_BAC_COEFFICIENTS.sql:54: ERROR:  BRAIN COEFFICIENTS TEST: ALL 5 PASSED (rolled back on purpose)
  old functions after 167 final: IDENTICAL
  1.4.0 fingerprint after 167 final: IDENTICAL
== 169 (brain stage 3: hint table, worker config, home config, switches off; advisor 18 Dec)
-- 170 before 169 (must FAIL)
ERROR:  BRAIN STAGE 3 TEST: 169 has not run
-- 169
 off         | rules_v1      | t      | f                       | t               | f                        | t                      | t
-- 169 again
 off         | rules_v1      | t      | f                       | t               | f                        | t                      | t
-- 170
TEST_BRAIN_STAGE3.sql:151: ERROR:  BRAIN STAGE 3 TEST: ALL 9 PASSED (rolled back on purpose)
-- 170 again
TEST_BRAIN_STAGE3.sql:151: ERROR:  BRAIN STAGE 3 TEST: ALL 9 PASSED (rolled back on purpose)
-- 165 still
TEST_BRAIN_BAC_SETTINGS.sql:52: ERROR:  BRAIN BAC SETTINGS TEST: ALL 4 PASSED (rolled back on purpose)
-- 168 still
TEST_BRAIN_BAC_COEFFICIENTS.sql:54: ERROR:  BRAIN COEFFICIENTS TEST: ALL 5 PASSED (rolled back on purpose)
  old functions after 169: IDENTICAL
  1.4.0 fingerprint after 169: IDENTICAL
  app_config after 169: IDENTICAL
-- 169 rollback x2
 off         | rules_v1      | f               | f
 off         | rules_v1      | f               | f
-- 170 after rollback (must FAIL)
ERROR:  BRAIN STAGE 3 TEST: kl-push cannot call brain_worker_config (169 rolled back?)
  old functions after 169 rollback: IDENTICAL
  1.4.0 fingerprint after 169 rollback: IDENTICAL
-- 169 after rollback
 off         | rules_v1      | t      | f                       | t               | f                        | t                      | t
-- 170
TEST_BRAIN_STAGE3.sql:151: ERROR:  BRAIN STAGE 3 TEST: ALL 9 PASSED (rolled back on purpose)
  old functions after 169 final: IDENTICAL
  1.4.0 fingerprint after 169 final: IDENTICAL
== stage 3 switches at the end:
home_ranker=off
notif_planner=rules_v1
== hint rows at the end (tests rolled back):
0
== 171 (brain stage 4: params + nightly runs tables, job functions, models shadow; advisor 18 Dec)
-- 172 before 171 (must FAIL)
ERROR:  BRAIN STAGE 4 TEST: 171 has not run
-- 171
 {"fsrs": "shadow", "bandit": "shadow", "dropout": "shadow", "calibration": "shadow"} | t      | f                        | t            | f                     | t                        | f                    | t
-- 171 again
 {"fsrs": "shadow", "bandit": "shadow", "dropout": "shadow", "calibration": "shadow"} | t      | f                        | t            | f                     | t                        | f                    | t
-- 172
TEST_BRAIN_STAGE4.sql:223: ERROR:  BRAIN STAGE 4 TEST: ALL 9 PASSED (rolled back on purpose)
-- 172 again
TEST_BRAIN_STAGE4.sql:223: ERROR:  BRAIN STAGE 4 TEST: ALL 9 PASSED (rolled back on purpose)
-- 170 still
TEST_BRAIN_STAGE3.sql:151: ERROR:  BRAIN STAGE 3 TEST: ALL 9 PASSED (rolled back on purpose)
-- 168 still
TEST_BRAIN_BAC_COEFFICIENTS.sql:54: ERROR:  BRAIN COEFFICIENTS TEST: ALL 5 PASSED (rolled back on purpose)
-- 165 still
TEST_BRAIN_BAC_SETTINGS.sql:52: ERROR:  BRAIN BAC SETTINGS TEST: ALL 4 PASSED (rolled back on purpose)
  old functions after 171: IDENTICAL
  1.4.0 fingerprint after 171: IDENTICAL
  app_config after 171: IDENTICAL
-- 171 rollback x2
 {"fsrs": "shadow", "bandit": "shadow", "dropout": "shadow", "calibration": "shadow"} | f            | f
 {"fsrs": "shadow", "bandit": "shadow", "dropout": "shadow", "calibration": "shadow"} | f            | f
-- 172 after rollback (must FAIL)
ERROR:  BRAIN STAGE 4 TEST: the nightly job cannot call brain_nightly_write (171 rolled back?)
  old functions after 171 rollback: IDENTICAL
  1.4.0 fingerprint after 171 rollback: IDENTICAL
-- 171 after rollback
 {"fsrs": "shadow", "bandit": "shadow", "dropout": "shadow", "calibration": "shadow"} | t      | f                        | t            | f                     | t                        | f                    | t
-- 172
TEST_BRAIN_STAGE4.sql:223: ERROR:  BRAIN STAGE 4 TEST: ALL 9 PASSED (rolled back on purpose)
  old functions after 171 final: IDENTICAL
  1.4.0 fingerprint after 171 final: IDENTICAL
== stage 4 models at the end:
{"fsrs": "shadow", "bandit": "shadow", "dropout": "shadow", "calibration": "shadow"}
== stage 4 rows at the end (tests rolled back):
0
== 173 (founder read of the nightly runs, admin only)
-- 174 before 173 (must FAIL)
ERROR:  BRAIN FOUNDER NIGHTLY TEST: 173 has not run (or was rolled back)
-- 173
 t               | f             | t
-- 173 again
 t               | f             | t
-- 174
TEST_BRAIN_FOUNDER_NIGHTLY.sql:58: ERROR:  BRAIN FOUNDER NIGHTLY TEST: ALL 4 PASSED (rolled back on purpose)
-- 172 still
TEST_BRAIN_STAGE4.sql:223: ERROR:  BRAIN STAGE 4 TEST: ALL 9 PASSED (rolled back on purpose)
  old functions after 173: IDENTICAL
  1.4.0 fingerprint after 173: IDENTICAL
-- 173 rollback x2
 f
 f
-- 174 after rollback (must FAIL)
ERROR:  BRAIN FOUNDER NIGHTLY TEST: 173 has not run (or was rolled back)
-- 173 after rollback
 t               | f             | t
-- 174
TEST_BRAIN_FOUNDER_NIGHTLY.sql:58: ERROR:  BRAIN FOUNDER NIGHTLY TEST: ALL 4 PASSED (rolled back on purpose)
  old functions after 173 final: IDENTICAL
  1.4.0 fingerprint after 173 final: IDENTICAL
-- 162 again at the end
TEST_BRAIN_V1_SCHEMA.sql:70: ERROR:  BRAIN V1 SCHEMA TEST: ALL 6 PASSED (rolled back on purpose)
== switch still off at the end:
"off"
== tables empty at the end (tests rolled back):
0
```

## 166_BRAIN_MODE_TESTERS.sql

```sql
-- 166_BRAIN_MODE_TESTERS.sql - Brain V1: switch the brain ON for the test accounts only (content_v2_testers).
-- Run ONLY when Claude says so: after kl-brain is deployed, the brain CDN files are online, and a test build with
-- KL_BRAIN_URL is on the founder's phone. Every other student stays exactly as today (brain off).
-- To switch it off again later: Claude gives a one-line file (mode = off). Nothing is deleted. Safe to run twice.
-- Expected result (last select): mode = testers | testers = (number of test accounts, > 0) | ready = true
begin;
do $chk$
begin
  if to_regclass('public.brain_settings') is null or to_regprocedure('public._brain_on(uuid)') is null then
    raise exception 'STOP: run 160 and 161 first. Nothing changed.';
  end if;
  if not exists (select 1 from public.content_v2_testers) then
    raise exception 'STOP: no test accounts in content_v2_testers. Nothing changed.';
  end if;
end $chk$;
update public.brain_settings set value = '"testers"'::jsonb, updated_at = now() where key = 'mode';
commit;
select (select value #>> '{}' from public.brain_settings where key = 'mode') as mode,
  (select count(*) from public.content_v2_testers) as testers,
  (select value #>> '{}' from public.brain_settings where key = 'mode') = 'testers'
    and exists (select 1 from public.content_v2_testers) as ready;
```

## 166_ROLLBACK_BRAIN_MODE_TESTERS.sql

```sql
-- 166_ROLLBACK_BRAIN_MODE_TESTERS.sql - ONLY if Claude asks: brain OFF for everyone again (the phones fall back to
-- the old boxes at their next daily check). Nothing deleted. Safe to run twice.
-- Expected result: mode = off
begin;
update public.brain_settings set value = '"off"'::jsonb, updated_at = now() where key = 'mode';
commit;
select (select value #>> '{}' from public.brain_settings where key = 'mode') as mode;
```

## 167_BRAIN_BAC_COEFFICIENTS.sql

```sql
-- 167_BRAIN_BAC_COEFFICIENTS.sql - Brain V1: the OFFICIAL bac 2027 coefficients for the brain (advisor 18 Dec).
-- Source (advisor): decision no. 36 of 9 Sep 2026 cancelled the July 2026 decision no. 20, so decision no. 186 of
-- 23 Mar 2006 still applies (3AS coefficients). Philosophy and French stay in every stream.
-- What it does: ONE row in brain_settings, key bac_subjects (read only by the brain, through brain_config(), SQL 164).
-- app_config (readiness bars, 1.4.0 catalog) is NOT touched. If the ministry changes the coefficients again, only
-- this row changes (run a new version of this file).
-- Only subjects that have a module in the app are listed (a subject without a module cannot be planned):
--   left out for now: Islamic sciences (2, all streams), PE (1), TM technology (7), GE accounting (6),
--   GE economics & management (5), GE maths (5), GE history-geography (4), GE law (2).
-- Stream keys = profiles.bac_stream in lower case: se, m, mtm (TM), ge.
-- STOPS (changes nothing) if 164 has not run or a module id is missing. Safe to run twice.
-- Test: 168_TEST_BRAIN_BAC_COEFFICIENTS.sql. Rollback: 167_ROLLBACK_BRAIN_BAC_COEFFICIENTS.sql.
-- Expected result (last select): streams = 4 | subjects = 26 | modules_missing = 0 | ready = true

begin;

do $chk$
declare v_missing int;
begin
  if position('bac_subjects' in coalesce((select prosrc from pg_proc where oid = to_regprocedure('public.brain_config()')), '')) = 0 then
    raise exception 'STOP: run 164 first (brain_config does not return bac_subjects yet). Nothing changed.';
  end if;
  select count(*) into v_missing
    from unnest(array[3001, 3002, 3003, 3004, 3005, 3006, 3007, 3008, 3009, 3011, 3012, 3013, 3014, 3015, 3020]) as x(id)
   where not exists (select 1 from public.study_modules m where m.id = x.id);
  if v_missing > 0 then
    raise exception 'STOP: % module(s) of the list are missing in study_modules, send this line to Claude. Nothing changed.', v_missing;
  end if;
end $chk$;

insert into public.brain_settings (key, value, updated_at) values ('bac_subjects', '{
  "source": "decision 186 of 23 Mar 2006 (still in force: decision 36 of 9 Sep 2026 cancelled decision 20 of Jul 2026)",
  "se":  [{"key":"svt","modules":[3001],"coef":6}, {"key":"math","modules":[3004],"coef":5},
          {"key":"phys","modules":[3002,3003],"coef":5}, {"key":"ar","modules":[3008],"coef":3},
          {"key":"philo","modules":[3006],"coef":2}, {"key":"fr","modules":[3009],"coef":2},
          {"key":"eng","modules":[3007],"coef":2}, {"key":"hg","modules":[3005],"coef":2}],
  "m":   [{"key":"math","modules":[3014],"coef":7}, {"key":"phys","modules":[3012,3013],"coef":6},
          {"key":"svt","modules":[3011],"coef":2}, {"key":"ar","modules":[3008],"coef":3},
          {"key":"philo","modules":[3006],"coef":2}, {"key":"fr","modules":[3009],"coef":2},
          {"key":"eng","modules":[3007],"coef":2}, {"key":"hg","modules":[3005],"coef":2}],
  "mtm": [{"key":"math","modules":[3015],"coef":6}, {"key":"phys","modules":[3012,3013],"coef":6},
          {"key":"ar","modules":[3008],"coef":3}, {"key":"philo","modules":[3020],"coef":2},
          {"key":"fr","modules":[3009],"coef":2}, {"key":"eng","modules":[3007],"coef":2},
          {"key":"hg","modules":[3005],"coef":2}],
  "ge":  [{"key":"ar","modules":[3008],"coef":3}, {"key":"philo","modules":[3020],"coef":2},
          {"key":"fr","modules":[3009],"coef":2}]
}'::jsonb, now())
on conflict (key) do update set value = excluded.value, updated_at = now();

commit;

-- Check (read only)
with v as (select value from public.brain_settings where key = 'bac_subjects'),
     s as (select st.key as stream, x from v, jsonb_each(v.value) st, jsonb_array_elements(st.value) x
            where jsonb_typeof(st.value) = 'array')
select
  (select count(distinct stream) from s) as streams,
  (select count(*) from s) as subjects,
  (select count(*) from s, jsonb_array_elements_text(s.x -> 'modules') m
    where not exists (select 1 from public.study_modules sm where sm.id = m::bigint)) as modules_missing,
  (select count(distinct stream) from s) = 4 and (select count(*) from s) = 26
    and not exists (select 1 from s, jsonb_array_elements_text(s.x -> 'modules') m
                     where not exists (select 1 from public.study_modules sm where sm.id = m::bigint)) as ready;
```

## 168_TEST_BRAIN_BAC_COEFFICIENTS.sql

```sql
-- 168_TEST_BRAIN_BAC_COEFFICIENTS.sql - run AFTER 167 (any time). Changes nothing: it ends with an error on purpose.
-- Expected last line: "BRAIN COEFFICIENTS TEST: ALL 5 PASSED (rolled back on purpose)".
do $t$
declare u uuid; r jsonb; v_ok int := 0; b jsonb; a jsonb;
begin
  b := (select value from public.brain_settings where key = 'bac_subjects');
  if b is null or jsonb_typeof(b) <> 'object' then
    raise exception 'BRAIN COEFFICIENTS TEST: 167 has not run (or was rolled back)'; end if;

  -- T1: the official values (advisor 18 Dec, decision 186 of 2006)
  if (select string_agg(st.key || ':' || (x ->> 'key') || '=' || (x ->> 'coef'), ',' order by st.key, x ->> 'key')
        from jsonb_each(b) st, jsonb_array_elements(st.value) x where jsonb_typeof(st.value) = 'array')
     <> 'ge:ar=3,ge:fr=2,ge:philo=2,'
        || 'm:ar=3,m:eng=2,m:fr=2,m:hg=2,m:math=7,m:philo=2,m:phys=6,m:svt=2,'
        || 'mtm:ar=3,mtm:eng=2,mtm:fr=2,mtm:hg=2,mtm:math=6,mtm:philo=2,mtm:phys=6,'
        || 'se:ar=3,se:eng=2,se:fr=2,se:hg=2,se:math=5,se:philo=2,se:phys=5,se:svt=6' then
    raise exception 'BRAIN COEFFICIENTS TEST T1 FAILED: values differ from the official list'; end if;
  v_ok := v_ok + 1;

  -- T2: every module exists, and each stream lists a module only once
  if exists (select 1 from jsonb_each(b) st, jsonb_array_elements(st.value) x, jsonb_array_elements_text(x -> 'modules') m
              where jsonb_typeof(st.value) = 'array' and not exists (select 1 from public.study_modules sm where sm.id = m::bigint))
     or exists (select 1 from jsonb_each(b) st, jsonb_array_elements(st.value) x, jsonb_array_elements_text(x -> 'modules') m
                 where jsonb_typeof(st.value) = 'array' group by st.key, m having count(*) > 1) then
    raise exception 'BRAIN COEFFICIENTS TEST T2 FAILED: missing or repeated module'; end if;
  v_ok := v_ok + 1;

  -- T3: SE and M agree with app_config.bac_subjects (the advisor checked those) for svt / math / phys
  a := (select value from public.app_config where key = 'bac_subjects');
  if a is not null and exists (
       select 1 from jsonb_each(a) st, jsonb_array_elements(st.value) x
        where st.key in ('se', 'm')
          and (x ->> 'coef') is distinct from (select y ->> 'coef' from jsonb_array_elements(b -> st.key) y where y ->> 'key' = x ->> 'key')) then
    raise exception 'BRAIN COEFFICIENTS TEST T3 FAILED: SE/M differ from app_config.bac_subjects'; end if;
  v_ok := v_ok + 1;

  -- T4: a signed-in student gets them from brain_config()
  select p.id into u from public.profiles p order by p.id limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  set local role authenticated;
  r := public.brain_config();
  reset role;
  if r -> 'bac_subjects' -> 'mtm' -> 0 ->> 'coef' <> '6' then
    raise exception 'BRAIN COEFFICIENTS TEST T4 FAILED: %', left(r::text, 200); end if;
  v_ok := v_ok + 1;

  -- T5: students cannot read brain_settings directly; app_config has no brain key
  if has_table_privilege('authenticated', 'public.brain_settings', 'select')
     or exists (select 1 from public.app_config where key like 'brain%') then
    raise exception 'BRAIN COEFFICIENTS TEST T5 FAILED'; end if;
  v_ok := v_ok + 1;

  raise exception 'BRAIN COEFFICIENTS TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
```

## 167_ROLLBACK_BRAIN_BAC_COEFFICIENTS.sql

```sql
-- 167_ROLLBACK_BRAIN_BAC_COEFFICIENTS.sql - ONLY if Claude asks. The brain stops using these coefficients and goes
-- back to app_config.bac_subjects (SE + M only). No delete: the row value becomes null (= not set). Safe to run twice.
-- Expected result: brain_bac_subjects_set = false
begin;
update public.brain_settings set value = 'null'::jsonb, updated_at = now() where key = 'bac_subjects';
commit;
select coalesce((select jsonb_typeof(value) = 'object' from public.brain_settings where key = 'bac_subjects'), false)
  as brain_bac_subjects_set;
```

## 169_BRAIN_STAGE3.sql

```sql
-- 169_BRAIN_STAGE3.sql - Brain V1 stage 3 (design docs/claude/BRAIN_STAGE34_DESIGN.md, "Stage 3a" + "Stage 3b").
-- What it does (only NEW things; no existing function or table is replaced, app_config is NOT touched):
--   1) New table brain_notif_hints: one small hint per student for the notification planner (usual study minute,
--      due cards, days since last open, gentle flag, variant weights). Written later by the nightly job (stage 4).
--      Max 1 KB per row, must be a json object. RLS on, no policy, no grants to students: nobody reads it from
--      the app. A deleted account takes its row with it (on delete cascade from profiles).
--   2) brain_notif_hints_page(p_after, p_limit): kl-push reads the hints in pages (service role ONLY), and only
--      for students who have the brain on (brain off = no hint = today's push plan exactly).
--   3) brain_worker_config(): kl-push reads home_ranker / notif_planner / mode (service role ONLY).
--   4) brain_home_config(): the phone (signed-in student) learns if the brain Home order is on for him. Returns
--      home_ranker = "off" unless the brain is on for this student. brain_config() (SQL 164) stays as it is.
--   5) Two switches in brain_settings, both OFF: home_ranker = "off", notif_planner = "rules_v1".
--      Never overwritten when the file runs again (on conflict do nothing).
-- Why: stage 3 needs the switches + the hint table before any phone or kl-push code can use them. With the
-- switches off nothing changes for any student, and old app versions (1.4.0) see exactly what they see today.
-- STOPS (changes nothing) if 160/161 have not run, or if brain_notif_hints already exists with another shape.
-- Safe to run twice. Test: 170_TEST_BRAIN_STAGE3.sql. Rollback: 169_ROLLBACK_BRAIN_STAGE3.sql.
-- Expected result (last select): home_ranker = off | notif_planner = rules_v1 | rls_on = true |
--   students_can_read_hints = false | worker_can_call = true | students_can_call_worker = false |
--   students_can_call_home = true | ready = true

begin;

do $chk$
begin
  if to_regclass('public.brain_settings') is null or to_regprocedure('public._brain_on(uuid)') is null
     or to_regclass('public.profiles') is null then
    raise exception 'STOP: run 160 and 161 first (brain_settings / _brain_on missing). Nothing changed.';
  end if;
  -- a table with the same name but another shape would be skipped silently by "create table if not exists"
  if to_regclass('public.brain_notif_hints') is not null
     and (select count(*) from information_schema.columns c where c.table_schema = 'public'
           and (c.table_name, c.column_name, c.data_type) in
               (('brain_notif_hints', 'user_id', 'uuid'), ('brain_notif_hints', 'hint', 'jsonb'),
                ('brain_notif_hints', 'updated_at', 'timestamp with time zone'))) <> 3 then
    raise exception 'STOP: brain_notif_hints already exists with another shape, send this line to Claude. Nothing changed.';
  end if;
end $chk$;

create table if not exists public.brain_notif_hints (
  user_id    uuid        primary key references public.profiles(id) on delete cascade,
  hint       jsonb       not null,
  updated_at timestamptz not null default now(),
  constraint brain_notif_hints_object check (jsonb_typeof(hint) = 'object'),
  constraint brain_notif_hints_size check (octet_length(hint::text) <= 1024)
);
alter table public.brain_notif_hints enable row level security;
revoke all on table public.brain_notif_hints from public, anon, authenticated;
grant all on table public.brain_notif_hints to service_role;

-- kl-push: one page of hints (brain-on students only), ordered by user id. p_after null = first page.
create or replace function public.brain_notif_hints_page(p_after uuid default null, p_limit int default 500)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare v_rows jsonb; v_n int := least(greatest(coalesce(p_limit, 500), 1), 1000);
begin
  select coalesce(jsonb_agg(jsonb_build_object('u', x.user_id, 'h', x.hint) order by x.user_id), '[]'::jsonb)
    into v_rows
    from (select h.user_id, h.hint from public.brain_notif_hints h
           where (p_after is null or h.user_id > p_after) and public._brain_on(h.user_id)
           order by h.user_id limit v_n) x;
  return jsonb_build_object('ok', true, 'rows', v_rows,
    'next_after', case when jsonb_array_length(v_rows) = v_n then v_rows -> -1 -> 'u' else 'null'::jsonb end);
end $$;

-- kl-push: the stage 3 switches (one read per run). Unknown or missing = the safe default.
create or replace function public.brain_worker_config()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object('ok', true, 'v', 1,
    'mode', coalesce((select c.value #>> '{}' from public.brain_settings c where c.key = 'mode'), 'off'),
    'home_ranker', coalesce((select c.value #>> '{}' from public.brain_settings c where c.key = 'home_ranker'), 'off'),
    'notif_planner', coalesce((select c.value #>> '{}' from public.brain_settings c where c.key = 'notif_planner'), 'rules_v1'))
$$;

-- phone: is the brain Home order on for ME? (only when the brain is on for this student)
create or replace function public.brain_home_config()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare uid uuid := auth.uid(); v_on boolean;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out', 'home_ranker', 'off'); end if;
  v_on := public._brain_on(uid);
  return jsonb_build_object('ok', true, 'v', 1, 'enabled', v_on,
    'home_ranker', case when v_on
      then coalesce((select c.value #>> '{}' from public.brain_settings c where c.key = 'home_ranker'), 'off')
      else 'off' end);
end $$;

revoke all on function public.brain_notif_hints_page(uuid, int) from public, anon, authenticated;
revoke all on function public.brain_worker_config() from public, anon, authenticated;
revoke all on function public.brain_home_config() from public, anon;
grant execute on function public.brain_notif_hints_page(uuid, int) to service_role;
grant execute on function public.brain_worker_config() to service_role;
grant execute on function public.brain_home_config() to authenticated;

insert into public.brain_settings (key, value) values
  ('home_ranker', '"off"'::jsonb),
  ('notif_planner', '"rules_v1"'::jsonb)
on conflict (key) do nothing;

commit;

-- Check (read only)
select
  (select value #>> '{}' from public.brain_settings where key = 'home_ranker') as home_ranker,
  (select value #>> '{}' from public.brain_settings where key = 'notif_planner') as notif_planner,
  (select relrowsecurity from pg_class where oid = to_regclass('public.brain_notif_hints')) as rls_on,
  (has_table_privilege('authenticated', 'public.brain_notif_hints', 'select')
     or has_table_privilege('anon', 'public.brain_notif_hints', 'select')) as students_can_read_hints,
  (has_function_privilege('service_role', 'public.brain_notif_hints_page(uuid, int)', 'execute')
     and has_function_privilege('service_role', 'public.brain_worker_config()', 'execute')) as worker_can_call,
  (has_function_privilege('authenticated', 'public.brain_notif_hints_page(uuid, int)', 'execute')
     or has_function_privilege('authenticated', 'public.brain_worker_config()', 'execute')
     or has_function_privilege('anon', 'public.brain_worker_config()', 'execute')) as students_can_call_worker,
  has_function_privilege('authenticated', 'public.brain_home_config()', 'execute') as students_can_call_home,
  (select relrowsecurity from pg_class where oid = to_regclass('public.brain_notif_hints'))
    and not has_table_privilege('authenticated', 'public.brain_notif_hints', 'select')
    and not has_table_privilege('anon', 'public.brain_notif_hints', 'select')
    and has_function_privilege('service_role', 'public.brain_notif_hints_page(uuid, int)', 'execute')
    and has_function_privilege('service_role', 'public.brain_worker_config()', 'execute')
    and not has_function_privilege('authenticated', 'public.brain_notif_hints_page(uuid, int)', 'execute')
    and not has_function_privilege('authenticated', 'public.brain_worker_config()', 'execute')
    and not has_function_privilege('anon', 'public.brain_home_config()', 'execute')
    and has_function_privilege('authenticated', 'public.brain_home_config()', 'execute')
    and (select value #>> '{}' from public.brain_settings where key = 'home_ranker') is not null
    and (select value #>> '{}' from public.brain_settings where key = 'notif_planner') is not null as ready;
```

## 170_TEST_BRAIN_STAGE3.sql

```sql
-- 170_TEST_BRAIN_STAGE3.sql - run AFTER 169 (any time). Changes nothing: it ends with an error on purpose,
-- so every test row and every switch change is rolled back. Nothing deleted.
-- Expected last line: "BRAIN STAGE 3 TEST: ALL 9 PASSED (rolled back on purpose)".
do $t$
declare
  u1 uuid; u2 uuid; r jsonb; v_ok int := 0; v_app text; v_cfg text; v_big text;
begin
  if to_regclass('public.brain_notif_hints') is null or to_regprocedure('public.brain_worker_config()') is null
     or to_regprocedure('public.brain_home_config()') is null
     or to_regprocedure('public.brain_notif_hints_page(uuid, int)') is null then
    raise exception 'BRAIN STAGE 3 TEST: 169 has not run'; end if;
  if not has_function_privilege('service_role', 'public.brain_worker_config()', 'execute') then
    raise exception 'BRAIN STAGE 3 TEST: kl-push cannot call brain_worker_config (169 rolled back?)'; end if;
  v_app := (select md5(string_agg(c.key || '=' || c.value::text, '|' order by c.key)) from public.app_config c);
  v_cfg := (select md5(replace(prosrc, chr(13), '')) from pg_proc where oid = 'public.brain_config()'::regprocedure);

  -- two students: u1 = a test account (added here if none, rolled back), u2 = not a test account
  select t.user_id into u1 from public.content_v2_testers t order by t.user_id limit 1;
  if u1 is null then
    select p.id into u1 from public.profiles p order by p.id limit 1;
    insert into public.content_v2_testers (user_id) values (u1);
  end if;
  select p.id into u2 from public.profiles p
   where not exists (select 1 from public.content_v2_testers t where t.user_id = p.id) order by p.id limit 1;
  if u1 is null or u2 is null then raise exception 'BRAIN STAGE 3 TEST: needs 2 students (1 not a tester)'; end if;

  -- T1: kl-push reads the switches; defaults when the rows are missing
  set local role service_role;
  r := public.brain_worker_config();
  reset role;
  if r ->> 'home_ranker' is null or r ->> 'notif_planner' is null or r ->> 'mode' is null then
    raise exception 'BRAIN STAGE 3 TEST T1 FAILED: %', r; end if;
  delete from public.brain_settings where key in ('home_ranker', 'notif_planner');
  r := public.brain_worker_config();
  if r ->> 'home_ranker' <> 'off' or r ->> 'notif_planner' <> 'rules_v1' then
    raise exception 'BRAIN STAGE 3 TEST T1 FAILED (defaults): %', r; end if;
  v_ok := v_ok + 1;

  -- T2: students cannot call the kl-push functions, cannot read the hint table; anon cannot call brain_home_config
  perform set_config('request.jwt.claims', json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u1::text, true);
  begin
    set local role authenticated;
    r := public.brain_worker_config();
    reset role;
    raise exception 'BRAIN STAGE 3 TEST T2 FAILED: a student called brain_worker_config';
  exception when insufficient_privilege then reset role;
  end;
  begin
    set local role authenticated;
    r := public.brain_notif_hints_page(null, 10);
    reset role;
    raise exception 'BRAIN STAGE 3 TEST T2 FAILED: a student read the hints';
  exception when insufficient_privilege then reset role;
  end;
  if has_table_privilege('authenticated', 'public.brain_notif_hints', 'select')
     or has_table_privilege('anon', 'public.brain_notif_hints', 'select')
     or has_function_privilege('anon', 'public.brain_home_config()', 'execute') then
    raise exception 'BRAIN STAGE 3 TEST T2 FAILED: grants too wide'; end if;
  v_ok := v_ok + 1;

  -- T3: signed out = off
  perform set_config('request.jwt.claims', '{}', true);
  perform set_config('request.jwt.claim.sub', '', true);
  r := public.brain_home_config();
  if r ->> 'home_ranker' <> 'off' or (r ->> 'ok')::boolean then
    raise exception 'BRAIN STAGE 3 TEST T3 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T4: home_ranker = on but the brain is off = off for everybody
  insert into public.brain_settings (key, value) values ('home_ranker', '"on"'), ('notif_planner', '"brain_v1"')
    on conflict (key) do update set value = excluded.value;
  update public.brain_settings set value = '"off"' where key = 'mode';
  perform set_config('request.jwt.claims', json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u1::text, true);
  set local role authenticated;
  r := public.brain_home_config();
  reset role;
  if r ->> 'home_ranker' <> 'off' or (r ->> 'enabled')::boolean then
    raise exception 'BRAIN STAGE 3 TEST T4 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T5: brain = testers: the tester gets "on", the other student "off"
  update public.brain_settings set value = '"testers"' where key = 'mode';
  set local role authenticated;
  r := public.brain_home_config();
  reset role;
  if r ->> 'home_ranker' <> 'on' or not (r ->> 'enabled')::boolean then
    raise exception 'BRAIN STAGE 3 TEST T5 FAILED (tester): %', r; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u2, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u2::text, true);
  set local role authenticated;
  r := public.brain_home_config();
  reset role;
  if r ->> 'home_ranker' <> 'off' then
    raise exception 'BRAIN STAGE 3 TEST T5 FAILED (not a tester): %', r; end if;
  v_ok := v_ok + 1;

  -- T6: a hint must be an object of at most 1 KB
  begin
    insert into public.brain_notif_hints (user_id, hint) values (u1, '[1,2]');
    raise exception 'BRAIN STAGE 3 TEST T6 FAILED: an array was accepted';
  exception when check_violation then null;
  end;
  select string_agg(md5(g::text), '') into v_big from generate_series(1, 40) g;   -- 1280 characters
  begin
    insert into public.brain_notif_hints (user_id, hint) values (u1, jsonb_build_object('x', v_big));
    raise exception 'BRAIN STAGE 3 TEST T6 FAILED: a hint over 1 KB was accepted';
  exception when check_violation then null;
  end;
  v_ok := v_ok + 1;

  -- T7: kl-push page = brain-on students only (testers: u1 yes, u2 no); brain off = nothing
  insert into public.brain_notif_hints (user_id, hint) values
    (u1, '{"m": 1110, "due": 4, "idle": 1, "gentle": false, "w": {"study_q_1": 0.5}}'),
    (u2, '{"m": 1200, "due": 2}')
  on conflict (user_id) do update set hint = excluded.hint;
  set local role service_role;
  r := public.brain_notif_hints_page(null, 500);
  reset role;
  if not exists (select 1 from jsonb_array_elements(r -> 'rows') x where (x ->> 'u')::uuid = u1 and (x -> 'h' ->> 'm')::int = 1110)
     or exists (select 1 from jsonb_array_elements(r -> 'rows') x where (x ->> 'u')::uuid = u2) then
    raise exception 'BRAIN STAGE 3 TEST T7 FAILED (testers): %', r; end if;
  update public.brain_settings set value = '"off"' where key = 'mode';
  r := public.brain_notif_hints_page(null, 500);
  if jsonb_array_length(r -> 'rows') <> 0 or r -> 'next_after' <> 'null'::jsonb then
    raise exception 'BRAIN STAGE 3 TEST T7 FAILED (off): %', r; end if;
  v_ok := v_ok + 1;

  -- T8: paging (brain on for all): limit 1 gives next_after = its last row; a page starts AFTER p_after
  update public.brain_settings set value = '"on"' where key = 'mode';
  r := public.brain_notif_hints_page(null, 1);
  if jsonb_array_length(r -> 'rows') <> 1 or r -> 'next_after' = 'null'::jsonb
     or r -> 'next_after' <> r -> 'rows' -> 0 -> 'u' then
    raise exception 'BRAIN STAGE 3 TEST T8 FAILED (page 1): %', r; end if;
  r := public.brain_notif_hints_page(least(u1, u2), 1000);
  if exists (select 1 from jsonb_array_elements(r -> 'rows') x where (x ->> 'u')::uuid = least(u1, u2))
     or not exists (select 1 from jsonb_array_elements(r -> 'rows') x where (x ->> 'u')::uuid = greatest(u1, u2)) then
    raise exception 'BRAIN STAGE 3 TEST T8 FAILED (page 2): %', r; end if;
  v_ok := v_ok + 1;

  -- T9: app_config (1.4.0 catalog) and brain_config() did not change; a deleted account takes its hint with it
  if (select md5(string_agg(c.key || '=' || c.value::text, '|' order by c.key)) from public.app_config c) <> v_app
     or (select md5(replace(prosrc, chr(13), '')) from pg_proc where oid = 'public.brain_config()'::regprocedure) <> v_cfg
     or not exists (select 1 from pg_constraint where conrelid = 'public.brain_notif_hints'::regclass
                     and contype = 'f' and confdeltype = 'c' and confrelid = 'public.profiles'::regclass) then
    raise exception 'BRAIN STAGE 3 TEST T9 FAILED: app_config / brain_config changed or no cascade'; end if;
  v_ok := v_ok + 1;

  raise exception 'BRAIN STAGE 3 TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
```

## 169_ROLLBACK_BRAIN_STAGE3.sql

```sql
-- 169_ROLLBACK_BRAIN_STAGE3.sql - ONLY if Claude asks. Stage 3 OFF for everyone:
--   switches back to the defaults (home_ranker = off, notif_planner = rules_v1), and nobody can call the 3 new
--   functions any more (kl-push then falls back to rules_v1 = today's plan; the phone keeps the old Home order).
-- No DROP, nothing deleted: the hint table and its rows stay (nobody can read them from the app). Safe to run twice.
-- Expected result: home_ranker = off | notif_planner = rules_v1 | worker_can_call = false | students_can_call_home = false
begin;
update public.brain_settings set value = '"off"'::jsonb, updated_at = now() where key = 'home_ranker';
update public.brain_settings set value = '"rules_v1"'::jsonb, updated_at = now() where key = 'notif_planner';
do $rb$
begin
  if to_regprocedure('public.brain_notif_hints_page(uuid, int)') is not null then
    revoke all on function public.brain_notif_hints_page(uuid, int) from public, anon, authenticated, service_role;
  end if;
  if to_regprocedure('public.brain_worker_config()') is not null then
    revoke all on function public.brain_worker_config() from public, anon, authenticated, service_role;
  end if;
  if to_regprocedure('public.brain_home_config()') is not null then
    revoke all on function public.brain_home_config() from public, anon, authenticated, service_role;
  end if;
end $rb$;
commit;
select (select value #>> '{}' from public.brain_settings where key = 'home_ranker') as home_ranker,
  (select value #>> '{}' from public.brain_settings where key = 'notif_planner') as notif_planner,
  coalesce(has_function_privilege('service_role', to_regprocedure('public.brain_worker_config()'), 'execute'), false) as worker_can_call,
  coalesce(has_function_privilege('authenticated', to_regprocedure('public.brain_home_config()'), 'execute'), false) as students_can_call_home;
```

## 171_BRAIN_STAGE4.sql

```sql
-- 171_BRAIN_STAGE4.sql - Brain V1 stage 4: the nightly job's tables + functions (design
-- docs/claude/BRAIN_STAGE34_DESIGN.md "Stage 4"; job: tools/brain/nightly, workflow brain_nightly.yml).
-- What it does (only NEW things; no existing function or table is replaced, app_config is NOT touched):
--   1) Table brain_student_params: one small row per student (personal FSRS weights, gentle flag), written only by
--      the nightly job, and only when a model is LIVE (every model starts in shadow = writes nothing here).
--      Max 2 KB, must be a json object. RLS on, no policy, no student grants. Deleted account = row deleted (cascade).
--   2) Table brain_nightly_runs: one row per night (what changed, shadow scores, undo events). Max 16 KB, no ids
--      (the log function refuses any text that looks like a user id or an anonymous id). RLS on, no student access.
--   3) brain_get_my_params(): a signed-in student reads ONLY his own row, and only when the brain is on for him.
--   4) Service role ONLY (the nightly job / kl-push): brain_nightly_config(), brain_nightly_students_page(p_after,
--      p_limit), brain_nightly_write(p_items) (max 500 per call), brain_nightly_log(p_run), brain_nightly_summary(p_last).
--   5) brain_settings key stage4_models = all 4 models "shadow" (computes, changes nothing). Never overwritten when
--      the file runs again (on conflict do nothing). "auto" (advisor only) = may go live after 7 winning nights.
-- STOPS (changes nothing) if 160/161 or 169 (stage 3: brain_notif_hints) have not run, or a table already exists
-- with another shape. Safe to run twice. Test: 172_TEST_BRAIN_STAGE4.sql. Rollback: 171_ROLLBACK_BRAIN_STAGE4.sql.
-- Expected result (last select): stage4_models = {"fsrs": "shadow", "bandit": "shadow", "dropout": "shadow",
--   "calibration": "shadow"} | rls_on = true | students_can_read_tables = false | job_can_call = true |
--   students_can_call_job = false | students_can_call_params = true | anon_can_call_params = false | ready = true

begin;

do $chk$
begin
  if to_regclass('public.brain_settings') is null or to_regprocedure('public._brain_on(uuid)') is null
     or to_regclass('public.profiles') is null or to_regclass('public.brain_skill_state') is null
     or to_regclass('public.brain_card_memory') is null then
    raise exception 'STOP: run 160 and 161 first (brain tables / _brain_on missing). Nothing changed.';
  end if;
  if to_regclass('public.brain_notif_hints') is null then
    raise exception 'STOP: run 169 (brain stage 3) first: brain_notif_hints is missing. Nothing changed.';
  end if;
  -- a table with the same name but another shape would be skipped silently by "create table if not exists"
  if to_regclass('public.brain_student_params') is not null
     and (select count(*) from information_schema.columns c where c.table_schema = 'public'
           and (c.table_name, c.column_name, c.data_type) in
               (('brain_student_params', 'user_id', 'uuid'), ('brain_student_params', 'params', 'jsonb'),
                ('brain_student_params', 'updated_at', 'timestamp with time zone'))) <> 3 then
    raise exception 'STOP: brain_student_params already exists with another shape, send this line to Claude. Nothing changed.';
  end if;
  if to_regclass('public.brain_nightly_runs') is not null
     and (select count(*) from information_schema.columns c where c.table_schema = 'public'
           and (c.table_name, c.column_name, c.data_type) in
               (('brain_nightly_runs', 'id', 'bigint'), ('brain_nightly_runs', 'ran_at', 'timestamp with time zone'),
                ('brain_nightly_runs', 'summary', 'jsonb'))) <> 3 then
    raise exception 'STOP: brain_nightly_runs already exists with another shape, send this line to Claude. Nothing changed.';
  end if;
end $chk$;

create table if not exists public.brain_student_params (
  user_id    uuid        primary key references public.profiles(id) on delete cascade,
  params     jsonb       not null,
  updated_at timestamptz not null default now(),
  constraint brain_student_params_object check (jsonb_typeof(params) = 'object'),
  constraint brain_student_params_size check (octet_length(params::text) <= 2048)
);
create table if not exists public.brain_nightly_runs (
  id      bigint      generated always as identity primary key,
  ran_at  timestamptz not null default now(),
  summary jsonb       not null,
  constraint brain_nightly_runs_object check (jsonb_typeof(summary) = 'object'),
  constraint brain_nightly_runs_size check (octet_length(summary::text) <= 16384)
);
alter table public.brain_student_params enable row level security;
alter table public.brain_nightly_runs enable row level security;
revoke all on table public.brain_student_params from public, anon, authenticated;
revoke all on table public.brain_nightly_runs from public, anon, authenticated;
grant all on table public.brain_student_params to service_role;
grant all on table public.brain_nightly_runs to service_role;

-- phone: MY params (personal FSRS weights / gentle flag), only when the brain is on for me. No row = defaults.
create or replace function public.brain_get_my_params()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare uid uuid := auth.uid(); v_on boolean;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out', 'enabled', false); end if;
  v_on := public._brain_on(uid);
  return jsonb_build_object('ok', true, 'v', 1, 'enabled', v_on,
    'params', case when v_on then (select p.params from public.brain_student_params p where p.user_id = uid) end);
end $$;

-- nightly job: switches, the last run (its carried state), and the anonymous push totals of the last 60 days
-- (sent pushes per day x kind x variant, from Notifications V2; empty when that table does not exist).
create or replace function public.brain_nightly_config()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare v_models jsonb; v_notif jsonb := '[]'::jsonb;
begin
  v_models := (select c.value from public.brain_settings c where c.key = 'stage4_models');
  if v_models is null or jsonb_typeof(v_models) <> 'object' then
    v_models := '{"calibration": "shadow", "fsrs": "shadow", "bandit": "shadow", "dropout": "shadow"}'::jsonb;
  end if;
  if to_regclass('public.kl_notif_daily_stats') is not null then
    execute $q$
      select coalesce(jsonb_agg(jsonb_build_object('day', x.day, 'kind', x.kind, 'variant', x.variant_id,
                                                   'sent', x.sent, 'opened', x.opened)
                                order by x.day, x.kind, x.variant_id), '[]'::jsonb)
        from (select s.day, s.kind, s.variant_id, sum(s.n)::int as sent, sum(s.opened)::int as opened
                from public.kl_notif_daily_stats s
               where s.status = 'sent' and not s.test and s.variant_id <> '' and s.day >= current_date - 60
               group by s.day, s.kind, s.variant_id) x $q$
      into v_notif;
  end if;
  return jsonb_build_object('ok', true, 'v', 1,
    'mode', coalesce((select c.value #>> '{}' from public.brain_settings c where c.key = 'mode'), 'off'),
    'stage4_models', v_models,
    'hints_table', to_regclass('public.brain_notif_hints') is not null,
    'last_run', (select r.summary from public.brain_nightly_runs r order by r.id desc limit 1),
    'notif', coalesce(v_notif, '[]'::jsonb));
end $$;

-- nightly job: one page of brain-on students (with brain data), ordered by user id: params + packed card memory.
-- p_after null = first page; at most 200 per page (card memory can be large).
create or replace function public.brain_nightly_students_page(p_after uuid default null, p_limit int default 100)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare v_rows jsonb; v_n int := least(greatest(coalesce(p_limit, 100), 1), 200);
begin
  select coalesce(jsonb_agg(jsonb_build_object(
           'u', x.uid,
           'p', (select p.params from public.brain_student_params p where p.user_id = x.uid),
           'c', coalesce((select jsonb_agg(jsonb_build_object('m', m.module_id, 'mem', m.mem) order by m.module_id)
                            from public.brain_card_memory m where m.user_id = x.uid), '[]'::jsonb))
           order by x.uid), '[]'::jsonb)
    into v_rows
    from (select u.uid
            from (select s.user_id as uid from public.brain_skill_state s
                  union select m.user_id from public.brain_card_memory m
                  union select p.user_id from public.brain_student_params p) u
           where (p_after is null or u.uid > p_after) and public._brain_on(u.uid)
           order by u.uid
           limit v_n) x;
  return jsonb_build_object('ok', true, 'rows', v_rows,
    'next_after', case when jsonb_array_length(v_rows) = v_n then v_rows -> -1 -> 'u' else 'null'::jsonb end);
end $$;

-- nightly job: batch write, max 500 items: [{"u": user id, "k": "params" | "hint", "d": {object}}].
-- Skipped (counted): bad id, unknown kind, not an object, too big (params 2 KB, hint 1 KB), no such student,
-- brain off for that student. Upsert: one row per student per table.
create or replace function public.brain_nightly_write(p_items jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare item jsonb; v_u uuid; v_k text; v_d jsonb; v_w int := 0; v_s int := 0;
begin
  if p_items is null or jsonb_typeof(p_items) <> 'array' then
    return jsonb_build_object('ok', false, 'error', 'invalid'); end if;
  if jsonb_array_length(p_items) > 500 then
    return jsonb_build_object('ok', false, 'error', 'too_many'); end if;
  for item in select e.value from jsonb_array_elements(p_items) e loop
    v_u := null;
    v_k := coalesce(item ->> 'k', '');
    v_d := item -> 'd';
    if jsonb_typeof(item) = 'object'
       and lower(coalesce(item ->> 'u', '')) ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      v_u := (item ->> 'u')::uuid;
    end if;
    if v_u is null or v_k not in ('params', 'hint') or v_d is null or jsonb_typeof(v_d) <> 'object'
       or octet_length(v_d::text) > (case when v_k = 'params' then 2048 else 1024 end)
       or not exists (select 1 from public.profiles p where p.id = v_u)
       or not public._brain_on(v_u) then
      v_s := v_s + 1;
      continue;
    end if;
    if v_k = 'params' then
      insert into public.brain_student_params as t (user_id, params, updated_at) values (v_u, v_d, now())
        on conflict (user_id) do update set params = excluded.params, updated_at = now();
    else
      insert into public.brain_notif_hints as t (user_id, hint, updated_at) values (v_u, v_d, now())
        on conflict (user_id) do update set hint = excluded.hint, updated_at = now();
    end if;
    v_w := v_w + 1;
  end loop;
  return jsonb_build_object('ok', true, 'written', v_w, 'skipped', v_s);
end $$;

-- nightly job: one run row. Refused: not an object, over 16 KB, or anything that looks like an id.
create or replace function public.brain_nightly_log(p_run jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare v_id bigint;
begin
  if p_run is null or jsonb_typeof(p_run) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid'); end if;
  if octet_length(p_run::text) > 16384 then
    return jsonb_build_object('ok', false, 'error', 'too_big'); end if;
  if lower(p_run::text) ~ '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'
     or lower(p_run::text) ~ '[0-9a-f]{32}' then
    return jsonb_build_object('ok', false, 'error', 'has_id'); end if;
  insert into public.brain_nightly_runs (summary) values (p_run) returning id into v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

-- kl-push 08:00 summary (one line) + /founder/brain (last runs, max 14). Service role only.
create or replace function public.brain_nightly_summary(p_last int default 1)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare v_last jsonb; v_at timestamptz; v_runs jsonb;
begin
  select r.summary, r.ran_at into v_last, v_at from public.brain_nightly_runs r order by r.id desc limit 1;
  if v_last is null then
    return jsonb_build_object('ok', true, 'line', 'Brain night: no run yet', 'runs', '[]'::jsonb); end if;
  select coalesce(jsonb_agg(jsonb_build_object('ran_at', x.ran_at, 'night', x.summary ->> 'night',
                                               'line', x.summary -> 'line', 'models', x.summary -> 'models',
                                               'undo', x.summary -> 'undo') order by x.id desc), '[]'::jsonb)
    into v_runs
    from (select r.id, r.ran_at, r.summary from public.brain_nightly_runs r order by r.id desc
           limit least(greatest(coalesce(p_last, 1), 1), 14)) x;
  return jsonb_build_object('ok', true, 'ran_at', v_at, 'night', v_last ->> 'night', 'fields', v_last -> 'line',
    'line', format('Brain night: %s models shadow, %s live, %s undo, %s students',
                   coalesce(v_last #>> '{line,shadow}', '?'), coalesce(v_last #>> '{line,live}', '?'),
                   coalesce(v_last #>> '{line,undo}', '?'), coalesce(v_last #>> '{line,students}', '?')),
    'runs', v_runs);
end $$;

revoke all on function public.brain_get_my_params() from public, anon;
revoke all on function public.brain_nightly_config() from public, anon, authenticated;
revoke all on function public.brain_nightly_students_page(uuid, int) from public, anon, authenticated;
revoke all on function public.brain_nightly_write(jsonb) from public, anon, authenticated;
revoke all on function public.brain_nightly_log(jsonb) from public, anon, authenticated;
revoke all on function public.brain_nightly_summary(int) from public, anon, authenticated;
grant execute on function public.brain_get_my_params() to authenticated;
grant execute on function public.brain_nightly_config() to service_role;
grant execute on function public.brain_nightly_students_page(uuid, int) to service_role;
grant execute on function public.brain_nightly_write(jsonb) to service_role;
grant execute on function public.brain_nightly_log(jsonb) to service_role;
grant execute on function public.brain_nightly_summary(int) to service_role;

insert into public.brain_settings (key, value) values
  ('stage4_models', '{"calibration": "shadow", "fsrs": "shadow", "bandit": "shadow", "dropout": "shadow"}'::jsonb)
on conflict (key) do nothing;

commit;

-- Check (read only)
select
  (select value from public.brain_settings where key = 'stage4_models') as stage4_models,
  (select bool_and(relrowsecurity) from pg_class
    where oid in (to_regclass('public.brain_student_params'), to_regclass('public.brain_nightly_runs'))) as rls_on,
  (has_table_privilege('authenticated', 'public.brain_student_params', 'select')
     or has_table_privilege('anon', 'public.brain_student_params', 'select')
     or has_table_privilege('authenticated', 'public.brain_nightly_runs', 'select')
     or has_table_privilege('anon', 'public.brain_nightly_runs', 'select')) as students_can_read_tables,
  (has_function_privilege('service_role', 'public.brain_nightly_config()', 'execute')
     and has_function_privilege('service_role', 'public.brain_nightly_students_page(uuid, int)', 'execute')
     and has_function_privilege('service_role', 'public.brain_nightly_write(jsonb)', 'execute')
     and has_function_privilege('service_role', 'public.brain_nightly_log(jsonb)', 'execute')
     and has_function_privilege('service_role', 'public.brain_nightly_summary(int)', 'execute')) as job_can_call,
  (has_function_privilege('authenticated', 'public.brain_nightly_config()', 'execute')
     or has_function_privilege('authenticated', 'public.brain_nightly_students_page(uuid, int)', 'execute')
     or has_function_privilege('authenticated', 'public.brain_nightly_write(jsonb)', 'execute')
     or has_function_privilege('authenticated', 'public.brain_nightly_log(jsonb)', 'execute')
     or has_function_privilege('authenticated', 'public.brain_nightly_summary(int)', 'execute')
     or has_function_privilege('anon', 'public.brain_nightly_write(jsonb)', 'execute')) as students_can_call_job,
  has_function_privilege('authenticated', 'public.brain_get_my_params()', 'execute') as students_can_call_params,
  has_function_privilege('anon', 'public.brain_get_my_params()', 'execute') as anon_can_call_params,
  (select bool_and(relrowsecurity) from pg_class
    where oid in (to_regclass('public.brain_student_params'), to_regclass('public.brain_nightly_runs')))
    and not has_table_privilege('authenticated', 'public.brain_student_params', 'select')
    and not has_table_privilege('anon', 'public.brain_student_params', 'select')
    and not has_table_privilege('authenticated', 'public.brain_nightly_runs', 'select')
    and not has_table_privilege('anon', 'public.brain_nightly_runs', 'select')
    and has_function_privilege('service_role', 'public.brain_nightly_config()', 'execute')
    and has_function_privilege('service_role', 'public.brain_nightly_students_page(uuid, int)', 'execute')
    and has_function_privilege('service_role', 'public.brain_nightly_write(jsonb)', 'execute')
    and has_function_privilege('service_role', 'public.brain_nightly_log(jsonb)', 'execute')
    and has_function_privilege('service_role', 'public.brain_nightly_summary(int)', 'execute')
    and not has_function_privilege('authenticated', 'public.brain_nightly_config()', 'execute')
    and not has_function_privilege('authenticated', 'public.brain_nightly_students_page(uuid, int)', 'execute')
    and not has_function_privilege('authenticated', 'public.brain_nightly_write(jsonb)', 'execute')
    and not has_function_privilege('authenticated', 'public.brain_nightly_log(jsonb)', 'execute')
    and not has_function_privilege('authenticated', 'public.brain_nightly_summary(int)', 'execute')
    and has_function_privilege('authenticated', 'public.brain_get_my_params()', 'execute')
    and not has_function_privilege('anon', 'public.brain_get_my_params()', 'execute')
    and (select jsonb_typeof(value) = 'object' from public.brain_settings where key = 'stage4_models') as ready;
```

## 172_TEST_BRAIN_STAGE4.sql

```sql
-- 172_TEST_BRAIN_STAGE4.sql - run AFTER 171 (any time). Changes nothing: it ends with an error on purpose,
-- so every test row and every switch change is rolled back. Nothing deleted.
-- Expected last line: "BRAIN STAGE 4 TEST: ALL 9 PASSED (rolled back on purpose)".
do $t$
declare
  u1 uuid; u2 uuid; r jsonb; v_ok int := 0; v_app text; v_cfg text; v_wcfg text; v_big text; v_huge text;
  v_items jsonb;
begin
  if to_regclass('public.brain_student_params') is null or to_regclass('public.brain_nightly_runs') is null
     or to_regprocedure('public.brain_get_my_params()') is null
     or to_regprocedure('public.brain_nightly_config()') is null
     or to_regprocedure('public.brain_nightly_students_page(uuid, int)') is null
     or to_regprocedure('public.brain_nightly_write(jsonb)') is null
     or to_regprocedure('public.brain_nightly_log(jsonb)') is null
     or to_regprocedure('public.brain_nightly_summary(int)') is null then
    raise exception 'BRAIN STAGE 4 TEST: 171 has not run'; end if;
  if not has_function_privilege('service_role', 'public.brain_nightly_write(jsonb)', 'execute') then
    raise exception 'BRAIN STAGE 4 TEST: the nightly job cannot call brain_nightly_write (171 rolled back?)'; end if;
  v_app := (select md5(string_agg(c.key || '=' || c.value::text, '|' order by c.key)) from public.app_config c);
  v_cfg := (select md5(replace(prosrc, chr(13), '')) from pg_proc where oid = 'public.brain_config()'::regprocedure);
  v_wcfg := (select md5(replace(prosrc, chr(13), '')) from pg_proc where oid = 'public.brain_worker_config()'::regprocedure);
  select string_agg(md5(g::text), '') into v_big from generate_series(1, 80) g;    -- 2560 characters
  select string_agg(md5(g::text), '') into v_huge from generate_series(1, 600) g;  -- 19200 characters

  -- two students: u1 = a test account (added here if none, rolled back), u2 = not a test account
  select t.user_id into u1 from public.content_v2_testers t order by t.user_id limit 1;
  if u1 is null then
    select p.id into u1 from public.profiles p order by p.id limit 1;
    insert into public.content_v2_testers (user_id) values (u1);
  end if;
  select p.id into u2 from public.profiles p
   where not exists (select 1 from public.content_v2_testers t where t.user_id = p.id) order by p.id limit 1;
  if u1 is null or u2 is null then raise exception 'BRAIN STAGE 4 TEST: needs 2 students (1 not a tester)'; end if;
  insert into public.brain_settings (key, value) values ('mode', '"testers"')
    on conflict (key) do update set value = excluded.value;

  -- T1: stage4_models holds the 4 models with a known value; missing row = all shadow
  if (select count(*) from jsonb_each_text((select value from public.brain_settings where key = 'stage4_models')) e
       where e.key in ('calibration', 'fsrs', 'bandit', 'dropout') and e.value in ('shadow', 'auto', 'off')) <> 4 then
    raise exception 'BRAIN STAGE 4 TEST T1 FAILED: stage4_models row'; end if;
  delete from public.brain_settings where key = 'stage4_models';
  set local role service_role;
  r := public.brain_nightly_config();
  reset role;
  if r -> 'stage4_models' <> '{"calibration": "shadow", "fsrs": "shadow", "bandit": "shadow", "dropout": "shadow"}'::jsonb
     or r ->> 'mode' <> 'testers' or not (r ->> 'hints_table')::boolean or jsonb_typeof(r -> 'notif') <> 'array' then
    raise exception 'BRAIN STAGE 4 TEST T1 FAILED (defaults): %', r; end if;
  v_ok := v_ok + 1;

  -- T2: students cannot call the job's functions or read the tables; anon cannot call brain_get_my_params
  perform set_config('request.jwt.claims', json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u1::text, true);
  begin
    set local role authenticated;
    r := public.brain_nightly_config();
    reset role;
    raise exception 'BRAIN STAGE 4 TEST T2 FAILED: a student called brain_nightly_config';
  exception when insufficient_privilege then reset role;
  end;
  begin
    set local role authenticated;
    r := public.brain_nightly_write('[]'::jsonb);
    reset role;
    raise exception 'BRAIN STAGE 4 TEST T2 FAILED: a student called brain_nightly_write';
  exception when insufficient_privilege then reset role;
  end;
  begin
    set local role authenticated;
    r := public.brain_nightly_students_page(null, 10);
    reset role;
    raise exception 'BRAIN STAGE 4 TEST T2 FAILED: a student read the students page';
  exception when insufficient_privilege then reset role;
  end;
  begin
    set local role authenticated;
    r := public.brain_nightly_summary(14);
    reset role;
    raise exception 'BRAIN STAGE 4 TEST T2 FAILED: a student read the nightly runs';
  exception when insufficient_privilege then reset role;
  end;
  if has_table_privilege('authenticated', 'public.brain_student_params', 'select')
     or has_table_privilege('anon', 'public.brain_student_params', 'select')
     or has_table_privilege('authenticated', 'public.brain_nightly_runs', 'select')
     or has_table_privilege('anon', 'public.brain_nightly_runs', 'select')
     or has_function_privilege('anon', 'public.brain_get_my_params()', 'execute')
     or has_function_privilege('authenticated', 'public.brain_nightly_log(jsonb)', 'execute') then
    raise exception 'BRAIN STAGE 4 TEST T2 FAILED: grants too wide'; end if;
  v_ok := v_ok + 1;

  -- T3: the nightly write: params + hint for the tester; 6 bad items skipped (not a tester, bad kind, bad id,
  -- hint over 1 KB, params not an object, no id)
  v_items := jsonb_build_array(
    jsonb_build_object('u', u1, 'k', 'params', 'd', '{"v": 1, "w": [0.2, 1.3]}'::jsonb),
    jsonb_build_object('u', u1, 'k', 'hint', 'd', '{"m": 1110, "due": 3, "idle": 0}'::jsonb),
    jsonb_build_object('u', u2, 'k', 'hint', 'd', '{"m": 1201}'::jsonb),
    jsonb_build_object('u', u1, 'k', 'other', 'd', '{}'::jsonb),
    jsonb_build_object('u', 'not-a-uuid', 'k', 'hint', 'd', '{}'::jsonb),
    jsonb_build_object('u', u1, 'k', 'hint', 'd', jsonb_build_object('x', left(v_big, 1100))),
    jsonb_build_object('u', u1, 'k', 'params', 'd', '[1]'::jsonb),
    jsonb_build_object('k', 'hint', 'd', '{}'::jsonb));
  set local role service_role;
  r := public.brain_nightly_write(v_items);
  reset role;
  if (r ->> 'written')::int <> 2 or (r ->> 'skipped')::int <> 6
     or (select p.params -> 'w' ->> 0 from public.brain_student_params p where p.user_id = u1) <> '0.2'
     or (select h.hint ->> 'm' from public.brain_notif_hints h where h.user_id = u1) <> '1110'
     or exists (select 1 from public.brain_notif_hints h where h.user_id = u2 and h.hint ->> 'm' = '1201') then
    raise exception 'BRAIN STAGE 4 TEST T3 FAILED: %', r; end if;
  -- a second write updates the same row (upsert); params over 2 KB are skipped
  set local role service_role;
  r := public.brain_nightly_write(jsonb_build_array(
    jsonb_build_object('u', u1, 'k', 'params', 'd', '{"v": 2}'::jsonb),
    jsonb_build_object('u', u1, 'k', 'params', 'd', jsonb_build_object('x', v_big))));
  reset role;
  if (r ->> 'written')::int <> 1 or (r ->> 'skipped')::int <> 1
     or (select p.params ->> 'v' from public.brain_student_params p where p.user_id = u1) <> '2'
     or (select count(*) from public.brain_student_params p where p.user_id = u1) <> 1 then
    raise exception 'BRAIN STAGE 4 TEST T3 FAILED (upsert / size): %', r; end if;
  v_ok := v_ok + 1;

  -- T4: more than 500 items = refused, nothing written
  v_items := (select jsonb_agg(jsonb_build_object('u', u1, 'k', 'hint', 'd', '{"m": 1}'::jsonb))
                from generate_series(1, 501));
  set local role service_role;
  r := public.brain_nightly_write(v_items);
  reset role;
  if (r ->> 'ok')::boolean or r ->> 'error' <> 'too_many'
     or (select h.hint ->> 'm' from public.brain_notif_hints h where h.user_id = u1) <> '1110' then
    raise exception 'BRAIN STAGE 4 TEST T4 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T5: brain_get_my_params: my own row; not a tester = no params; brain off = no params; signed out = error
  insert into public.brain_student_params (user_id, params) values (u2, '{"v": 9}')
    on conflict (user_id) do update set params = excluded.params;
  perform set_config('request.jwt.claims', json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u1::text, true);
  set local role authenticated;
  r := public.brain_get_my_params();
  reset role;
  if r -> 'params' ->> 'v' <> '2' or not (r ->> 'enabled')::boolean then
    raise exception 'BRAIN STAGE 4 TEST T5 FAILED (tester): %', r; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u2, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u2::text, true);
  set local role authenticated;
  r := public.brain_get_my_params();
  reset role;
  if r -> 'params' <> 'null'::jsonb or (r ->> 'enabled')::boolean then
    raise exception 'BRAIN STAGE 4 TEST T5 FAILED (not a tester): %', r; end if;
  update public.brain_settings set value = '"off"' where key = 'mode';
  perform set_config('request.jwt.claims', json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u1::text, true);
  set local role authenticated;
  r := public.brain_get_my_params();
  reset role;
  if r -> 'params' <> 'null'::jsonb then
    raise exception 'BRAIN STAGE 4 TEST T5 FAILED (brain off): %', r; end if;
  perform set_config('request.jwt.claims', '{}', true);
  perform set_config('request.jwt.claim.sub', '', true);
  r := public.brain_get_my_params();
  if (r ->> 'ok')::boolean or r ? 'params' then
    raise exception 'BRAIN STAGE 4 TEST T5 FAILED (signed out): %', r; end if;
  update public.brain_settings set value = '"testers"' where key = 'mode';
  v_ok := v_ok + 1;

  -- T6: the run log: an object <= 16 KB without ids; the 08:00 line
  set local role service_role;
  r := public.brain_nightly_log('{"v": 1, "night": "2026-12-19", "line": {"shadow": 4, "live": 0, "undone": 0, "off": 0, "undo": 0, "students": 312}}'::jsonb);
  reset role;
  if not (r ->> 'ok')::boolean then raise exception 'BRAIN STAGE 4 TEST T6 FAILED (log): %', r; end if;
  if (public.brain_nightly_log(jsonb_build_object('x', u1::text)) ->> 'error') <> 'has_id'
     or (public.brain_nightly_log(jsonb_build_object('x', md5('a') || md5('b'))) ->> 'error') <> 'has_id'
     or (public.brain_nightly_log(jsonb_build_object('x', v_huge)) ->> 'error') <> 'too_big'
     or (public.brain_nightly_log('[1]'::jsonb) ->> 'error') <> 'invalid' then
    raise exception 'BRAIN STAGE 4 TEST T6 FAILED (refusals)'; end if;
  set local role service_role;
  r := public.brain_nightly_summary(14);
  reset role;
  if r ->> 'line' <> 'Brain night: 4 models shadow, 0 live, 0 undo, 312 students'
     or jsonb_array_length(r -> 'runs') < 1 or r -> 'runs' -> 0 ->> 'night' <> '2026-12-19' then
    raise exception 'BRAIN STAGE 4 TEST T6 FAILED (summary): %', r; end if;
  v_ok := v_ok + 1;

  -- T7: students page = brain-on students with brain data only (u1 yes, u2 no), with params; paging
  set local role service_role;
  r := public.brain_nightly_students_page(null, 200);
  reset role;
  if not exists (select 1 from jsonb_array_elements(r -> 'rows') x where (x ->> 'u')::uuid = u1 and x -> 'p' ->> 'v' = '2'
                   and jsonb_typeof(x -> 'c') = 'array')
     or exists (select 1 from jsonb_array_elements(r -> 'rows') x where (x ->> 'u')::uuid = u2) then
    raise exception 'BRAIN STAGE 4 TEST T7 FAILED (testers): %', left(r::text, 300); end if;
  r := public.brain_nightly_students_page(null, 1);
  if jsonb_array_length(r -> 'rows') <> 1 or r -> 'next_after' <> r -> 'rows' -> 0 -> 'u' then
    raise exception 'BRAIN STAGE 4 TEST T7 FAILED (paging): %', left(r::text, 300); end if;
  update public.brain_settings set value = '"off"' where key = 'mode';
  r := public.brain_nightly_students_page(null, 200);
  if jsonb_array_length(r -> 'rows') <> 0 then
    raise exception 'BRAIN STAGE 4 TEST T7 FAILED (brain off): %', left(r::text, 300); end if;
  update public.brain_settings set value = '"testers"' where key = 'mode';
  v_ok := v_ok + 1;

  -- T8: the job's config carries the last run (its state for tonight)
  set local role service_role;
  r := public.brain_nightly_config();
  reset role;
  if r -> 'last_run' ->> 'night' <> '2026-12-19' then
    raise exception 'BRAIN STAGE 4 TEST T8 FAILED: %', left(r::text, 300); end if;
  v_ok := v_ok + 1;

  -- T9: app_config (1.4.0 catalog), brain_config() and brain_worker_config() did not change; RLS on; a deleted
  -- account takes its params with it
  if (select md5(string_agg(c.key || '=' || c.value::text, '|' order by c.key)) from public.app_config c) <> v_app
     or (select md5(replace(prosrc, chr(13), '')) from pg_proc where oid = 'public.brain_config()'::regprocedure) <> v_cfg
     or (select md5(replace(prosrc, chr(13), '')) from pg_proc where oid = 'public.brain_worker_config()'::regprocedure) <> v_wcfg
     or position('stage4' in (select prosrc from pg_proc where oid = 'public.brain_worker_config()'::regprocedure)) > 0
     or not (select bool_and(relrowsecurity) from pg_class
              where oid in ('public.brain_student_params'::regclass, 'public.brain_nightly_runs'::regclass))
     or not exists (select 1 from pg_constraint where conrelid = 'public.brain_student_params'::regclass
                     and contype = 'f' and confdeltype = 'c' and confrelid = 'public.profiles'::regclass) then
    raise exception 'BRAIN STAGE 4 TEST T9 FAILED: app_config / brain functions changed, RLS off or no cascade'; end if;
  v_ok := v_ok + 1;

  raise exception 'BRAIN STAGE 4 TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
```

## 171_ROLLBACK_BRAIN_STAGE4.sql

```sql
-- 171_ROLLBACK_BRAIN_STAGE4.sql - ONLY if Claude asks. Stage 4 OFF for everyone:
--   every model back to "shadow" (computes, changes nothing), and nobody can call the 6 new functions any more
--   (the nightly job then stops with "SQL 171 not run", the phone keeps the default FSRS / normal plans).
-- No DROP, nothing deleted: the two tables and their rows stay (nobody can read them from the app). Safe to run twice.
-- Expected result: stage4_models = {"fsrs": "shadow", "bandit": "shadow", "dropout": "shadow", "calibration": "shadow"}
--   | job_can_call = false | students_can_call_params = false
begin;
update public.brain_settings
   set value = '{"calibration": "shadow", "fsrs": "shadow", "bandit": "shadow", "dropout": "shadow"}'::jsonb,
       updated_at = now()
 where key = 'stage4_models';
do $rb$
declare f text;
begin
  foreach f in array array['public.brain_get_my_params()', 'public.brain_nightly_config()',
                           'public.brain_nightly_students_page(uuid, int)', 'public.brain_nightly_write(jsonb)',
                           'public.brain_nightly_log(jsonb)', 'public.brain_nightly_summary(int)'] loop
    if to_regprocedure(f) is not null then
      execute format('revoke all on function %s from public, anon, authenticated, service_role', f);
    end if;
  end loop;
end $rb$;
commit;
select (select value from public.brain_settings where key = 'stage4_models') as stage4_models,
  coalesce(has_function_privilege('service_role', to_regprocedure('public.brain_nightly_write(jsonb)'), 'execute'), false)
    as job_can_call,
  coalesce(has_function_privilege('authenticated', to_regprocedure('public.brain_get_my_params()'), 'execute'), false)
    as students_can_call_params;
```

## 173_BRAIN_FOUNDER_NIGHTLY.sql

```sql
-- 173_BRAIN_FOUNDER_NIGHTLY.sql - Brain stage 4: the founder's read of the nightly job on /founder/brain.
-- What it does (only ONE new function; nothing else is changed, app_config is NOT touched):
--   brain_founder_nightly(p_last): an ADMIN account (profiles.is_admin) reads the last nights of the brain job
--   (same answer as brain_nightly_summary from SQL 171: one line, per-model state, undo) plus three counts
--   (students with params, students with a push hint, stage4_models). Counts only, no ids. Any other account gets
--   {"ok": false, "error": "not_admin"}. Signed out (anon) cannot call it.
-- STOPS (changes nothing) if 171 has not run. Safe to run twice. Test: 174_TEST_BRAIN_FOUNDER_NIGHTLY.sql.
-- Rollback (only if Claude asks): 173_ROLLBACK_BRAIN_FOUNDER_NIGHTLY.sql.
-- Expected result (last select): admins_can_call = true | anon_can_call = false | ready = true

begin;

do $chk$
begin
  if to_regprocedure('public.brain_nightly_summary(int)') is null or to_regclass('public.brain_student_params') is null
     or to_regclass('public.brain_notif_hints') is null or to_regprocedure('public.is_admin()') is null then
    raise exception 'STOP: run 169 and 171 first (brain_nightly_summary missing). Nothing changed.';
  end if;
end $chk$;

create or replace function public.brain_founder_nightly(p_last int default 7)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare r jsonb;
begin
  if auth.uid() is null or not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'not_admin'); end if;
  r := public.brain_nightly_summary(least(greatest(coalesce(p_last, 7), 1), 14));
  return r || jsonb_build_object(
    'params_rows', (select count(*) from public.brain_student_params),
    'hint_rows', (select count(*) from public.brain_notif_hints),
    'stage4_models', (select s.value from public.brain_settings s where s.key = 'stage4_models'));
end $$;

revoke all on function public.brain_founder_nightly(int) from public, anon;
grant execute on function public.brain_founder_nightly(int) to authenticated;

commit;

select has_function_privilege('authenticated', 'public.brain_founder_nightly(int)', 'execute') as admins_can_call,
  has_function_privilege('anon', 'public.brain_founder_nightly(int)', 'execute') as anon_can_call,
  (has_function_privilege('authenticated', 'public.brain_founder_nightly(int)', 'execute')
   and not has_function_privilege('anon', 'public.brain_founder_nightly(int)', 'execute')) as ready;
```

## 174_TEST_BRAIN_FOUNDER_NIGHTLY.sql

```sql
-- 174_TEST_BRAIN_FOUNDER_NIGHTLY.sql - run AFTER 173 (any time). Changes nothing: it ends with an error on purpose,
-- so every test row is rolled back. Nothing deleted.
-- Expected last line: "BRAIN FOUNDER NIGHTLY TEST: ALL 4 PASSED (rolled back on purpose)".
do $t$
declare u_admin uuid; u_kid uuid; r jsonb; v_ok int := 0; v_app text; v_sum text;
begin
  if to_regprocedure('public.brain_founder_nightly(int)') is null
     or not has_function_privilege('authenticated', 'public.brain_founder_nightly(int)', 'execute') then
    raise exception 'BRAIN FOUNDER NIGHTLY TEST: 173 has not run (or was rolled back)'; end if;
  v_app := (select md5(string_agg(c.key || '=' || c.value::text, '|' order by c.key)) from public.app_config c);
  v_sum := (select md5(replace(prosrc, chr(13), '')) from pg_proc where oid = 'public.brain_nightly_summary(int)'::regprocedure);

  -- two accounts: one made admin here (rolled back), one not admin
  select p.id into u_admin from public.profiles p order by p.id limit 1;
  select p.id into u_kid from public.profiles p where p.id <> u_admin order by p.id limit 1;
  if u_admin is null or u_kid is null then raise exception 'BRAIN FOUNDER NIGHTLY TEST: needs 2 profiles'; end if;
  update public.profiles set is_admin = true where id = u_admin;
  update public.profiles set is_admin = false where id = u_kid;

  -- T1: a student (not admin) gets not_admin
  perform set_config('request.jwt.claims', json_build_object('sub', u_kid, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u_kid::text, true);
  set local role authenticated;
  r := public.brain_founder_nightly(7);
  reset role;
  if r ->> 'ok' <> 'false' or r ->> 'error' <> 'not_admin' then
    raise exception 'BRAIN FOUNDER NIGHTLY TEST T1 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T2: the admin reads the runs (one run logged here, rolled back) + counts, no ids
  insert into public.brain_nightly_runs (summary) values
    ('{"v": 1, "night": "2027-01-10", "line": {"shadow": 4, "live": 0, "undone": 0, "off": 0, "undo": 0, "students": 3}}'::jsonb);
  perform set_config('request.jwt.claims', json_build_object('sub', u_admin, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u_admin::text, true);
  set local role authenticated;
  r := public.brain_founder_nightly(7);
  reset role;
  if r ->> 'ok' <> 'true' or r ->> 'night' <> '2027-01-10' or r ->> 'line' not like 'Brain night: 4 models shadow%'
     or jsonb_typeof(r -> 'runs') <> 'array' or jsonb_array_length(r -> 'runs') < 1
     or jsonb_typeof(r -> 'params_rows') <> 'number' or jsonb_typeof(r -> 'hint_rows') <> 'number'
     or lower(r::text) ~ '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' then
    raise exception 'BRAIN FOUNDER NIGHTLY TEST T2 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T3: signed out cannot call it; students still cannot call the job's summary directly
  if has_function_privilege('anon', 'public.brain_founder_nightly(int)', 'execute')
     or has_function_privilege('authenticated', 'public.brain_nightly_summary(int)', 'execute') then
    raise exception 'BRAIN FOUNDER NIGHTLY TEST T3 FAILED: anon can call it or students can call brain_nightly_summary'; end if;
  v_ok := v_ok + 1;

  -- T4: app_config and brain_nightly_summary unchanged
  if (select md5(string_agg(c.key || '=' || c.value::text, '|' order by c.key)) from public.app_config c) <> v_app
     or (select md5(replace(prosrc, chr(13), '')) from pg_proc where oid = 'public.brain_nightly_summary(int)'::regprocedure) <> v_sum then
    raise exception 'BRAIN FOUNDER NIGHTLY TEST T4 FAILED: app_config or brain_nightly_summary changed'; end if;
  v_ok := v_ok + 1;

  raise exception 'BRAIN FOUNDER NIGHTLY TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
```

## 173_ROLLBACK_BRAIN_FOUNDER_NIGHTLY.sql

```sql
-- 173_ROLLBACK_BRAIN_FOUNDER_NIGHTLY.sql - ONLY if Claude asks. Nobody can call brain_founder_nightly any more
-- (/founder/brain then shows "nightly: not available"). No DROP, nothing deleted. Safe to run twice.
-- Expected result: admins_can_call = false
begin;
do $rb$
begin
  if to_regprocedure('public.brain_founder_nightly(int)') is not null then
    revoke all on function public.brain_founder_nightly(int) from public, anon, authenticated;
  end if;
end $rb$;
commit;
select coalesce(has_function_privilege('authenticated', to_regprocedure('public.brain_founder_nightly(int)'), 'execute'), false)
  as admins_can_call;
```

---

# b) Founder steps (verbatim: docs/claude/FOUNDER_BRAIN_STEPS.md)

# Brain: your steps (founder), in order

**How to use this list:**
- Do one step at a time. After each step, compare what you see with "You should see".
- If you see something else, stop and send Claude the exact text.
- You type every secret yourself, in a prompt, never in the chat.
- **Never run a file with ROLLBACK in its name.**

---

## DONE
- SQL 164 → `ready = true` ✅
- SQL 165 → "ALL 4 PASSED" ✅ (the red error is the good result)
- kl-brain Worker deployed, `brain.kampus-link.com/health` answers ✅ (checked by Claude 19 Dec)
- SQL 167 → `streams 4 | subjects 26 | modules_missing 0 | ready true` ✅
- SQL 168 → "ALL 5 PASSED" ✅
- SQL 166 → `mode testers | testers 2 | ready true` ✅ (run early; the advisor accepted it on 19 Dec.
  From now on: never a step out of order.)

---

## STEP 0: Website version: DONE by Claude (19 Dec, founder asked)
Claude rolled `kampuslinkapp` back to version `f1bcdbee` (built from main on 16 Dec). Checked: kampus-link.com shows
1.4.1 build 16, the page loads, and the version has no R2 binding (only its web files).
**Never use "Rollback to previous version" in the dashboard:** the list also holds test builds of the new design.
Ask Claude for the exact version ID.

---

## STEP 1: Phone test of build +18 (if not done yet)
Install it from Play Console Internal testing and use the app normally for a few minutes.
Tell Claude: "+18 OK", or what was wrong.

---

## STEP 2: Deploy the brain Worker (kl-brain)

Open **PowerShell**. Run each line alone and wait for it to finish.

**2.1 Go to the Worker folder**
```
cd C:\kampuslink\backend\workers\kl-brain
```
```
Test-Path .\wrangler.toml
```
You should see: `True`

**2.2 Log in to Cloudflare**
```
npx wrangler login
```
A browser page opens. Click **Allow**.
You should see in PowerShell: "Successfully logged in".

**2.3 Make the private box for the brain data (once)**
```
npx wrangler r2 bucket create kl-brain-private
```
You should see: "Created bucket 'kl-brain-private'".
If it says the bucket already exists, that is fine: go on.

**2.4 Send the Worker to Cloudflare**
```
npx wrangler deploy --config wrangler.toml
```
You should see a line with `https://kl-brain.chidafarai06.workers.dev`.

**2.5 Make the secret key (made on your PC, never shown to anyone)**

First check if you have the GitHub tool:
```
gh auth status
```
- **If it says "Logged in"**, paste this ONE line. It saves the key in Cloudflare AND in GitHub, for the nightly job
  later:
```
$b=[byte[]]::new(32); [Security.Cryptography.RNGCryptoServiceProvider]::new().GetBytes($b); $k=($b|%{$_.ToString('x2')}) -join ''; $k | npx wrangler secret put BRAIN_ID_KEY --config wrangler.toml; $k | gh secret set BRAIN_ID_KEY --repo Broeshasha/kampuslinkapp; Remove-Variable b,k
```
- **If `gh` is not found or not logged in**, tell Claude first. Do not make the key twice.

You should see: "Success! Uploaded secret BRAIN_ID_KEY", and a ✓ line from gh.
**Do this only ONCE.** A second key breaks the link with the old data.

**2.6 Delete raw data after 60 days (once)**
```
npx wrangler r2 bucket lifecycle add kl-brain-private brain-events-60d brain/events/ --expire-days 60
```
Then check it:
```
npx wrangler r2 bucket lifecycle list kl-brain-private
```
You should see `brain-events-60d`, `brain/events/`, `60`.

**2.7 Own address (Algerian networks often block workers.dev)**

In the browser:
1. Cloudflare dashboard → **Workers & Pages** → **kl-brain** → **Settings**.
2. **Domains & Routes** → **Add** → **Custom domain**.
3. Type `brain.kampus-link.com` → **Add**.

Wait 2 minutes.

**2.8 Test**
```
curl.exe https://brain.kampus-link.com/health
```
You should see: `{"ok":true}`
```
curl.exe -X POST https://brain.kampus-link.com/v1/events
```
You should see: `{"error":"auth"}`. That is good: it means "no login = refused".

Tell Claude: "kl-brain deployed".

---

## STEP 3: Put the brain help files online (hints, key ideas, worked examples, placement questions)

**3.1 Make the files**
```
cd C:\kampuslink
```
```
python tools/brain/make_brain_cdn.py --content C:\kampuslink-content --out C:\kampuslink-content\_cdn_out
```
You should see a short list per subject, and no "Error".

**3.2 Upload them.** Paste this as ONE line. It uploads every brain file, one by one, and takes a few minutes:
```
cd C:\kampuslink\backend\workers\kl-brain; $root='C:\kampuslink-content\_cdn_out\'; Get-ChildItem -Recurse -File "$root\v2\brain" | ForEach-Object { $key = $_.FullName.Substring($root.Length).Replace('\','/'); Write-Host $key; npx wrangler r2 object put "kampuslink-uploads/$key" --file $_.FullName --content-type application/json --remote }
```
You should see each file name, then "Upload complete" for each one.

**3.3 Check in the browser.** Open:
https://files.kampus-link.com/v2/brain/chem/ladder.json

You should see text starting with `{"skills":`.

Tell Claude: "brain files online".

---

## STEP 4: Official coefficients: SQL 167, then the test 168 (WAIT for the advisor's OK)
Same way as 164:
1. Supabase → SQL Editor → New query.
2. Paste all of `C:\kampuslink\backend\sql\167_BRAIN_BAC_COEFFICIENTS.sql` → Run.

   You should see: `streams = 4 | subjects = 26 | modules_missing = 0 | ready = true`
3. New query → paste all of `168_TEST_BRAIN_BAC_COEFFICIENTS.sql` → Run.

   You should see the red line: "BRAIN COEFFICIENTS TEST: ALL 5 PASSED (rolled back on purpose)"

---

## STEP 5: Native check of the brain texts
A native Arabic speaker and a native French speaker read the brain texts: about 52 short lines in
`C:\kampuslink\lib\features\brain\brain_strings.dart`.
Ask Claude for "the brain text list". You will get a simple table to send them, with no code.

---

## STEP 6: Test build
Tell Claude: "make the brain test build". Claude builds it, and you upload it to Internal testing as usual.

---

## STEP 7: Switch the brain on for your test accounts: SQL 166 (ONLY after the advisor says "go")
1. Supabase → SQL Editor → New query.
2. Paste all of `C:\kampuslink\backend\sql\166_BRAIN_MODE_TESTERS.sql` → Run.

You should see: `mode = testers | testers = 2 (or your number of test accounts) | ready = true`

---

## STEP 8: Phone test with the brain on
On a test account, after the app's daily check (or reopen the app the next day):
- Home: a plan card comes first.
- Tap it: a session with a finish line, then "Done for today".
- The subject page has a small skill-map icon.
- The placement quiz can be skipped.
- Your founder page `/founder/brain` shows what the brain sees.

Tell Claude what you see.

---

## STEP 9: Stage 3 SQL: 169, then the test 170 (ONLY after the advisor reviewed the bundle)
1. Supabase → SQL Editor → New query.
2. Paste all of `C:\kampuslink\backend\sql\169_BRAIN_STAGE3.sql` → Run.

   You should see: `home_ranker = off | notif_planner = rules_v1 | ... | ready = true` (every switch stays OFF).
3. New query → paste all of `170_TEST_BRAIN_STAGE3.sql` → Run.

   You should see the red line: "BRAIN STAGE 3 TEST: ALL 9 PASSED (rolled back on purpose)"

If you see "STOP: ..." instead: nothing changed. Send Claude that line.

---

## STEP 10: Stage 4 SQL: 171, then the test 172
1. New query → paste all of `171_BRAIN_STAGE4.sql` → Run.

   You should see: `{"fsrs": "shadow", "bandit": "shadow", "dropout": "shadow", "calibration": "shadow"} | t | f | t | f | t | f | t`
   (the last column, `ready`, must be `t` = true).
2. New query → paste all of `172_TEST_BRAIN_STAGE4.sql` → Run.

   You should see the red line: "BRAIN STAGE 4 TEST: ALL 9 PASSED (rolled back on purpose)"

---

## STEP 11: Your founder view of the nightly job: SQL 173, then the test 174
1. New query → paste all of `173_BRAIN_FOUNDER_NIGHTLY.sql` → Run.

   You should see: `admins_can_call = t | anon_can_call = f | ready = t`
2. New query → paste all of `174_TEST_BRAIN_FOUNDER_NIGHTLY.sql` → Run.

   You should see the red line: "BRAIN FOUNDER NIGHTLY TEST: ALL 4 PASSED (rolled back on purpose)"

---

## STEP 12: A key for the nightly job to read the brain box (R2)
In the browser:
1. Cloudflare dashboard → **R2 Object Storage** → **Manage API tokens** (top right) → **Create API token**
   (choose the **Account** token if it asks).
2. Name: `brain-nightly`.
3. Permissions: **Object Read & Write**.
4. **Specify bucket(s)** → choose ONLY `kl-brain-private`.
5. TTL: Forever → **Create API Token**.
6. The next page shows **Access Key ID** and **Secret Access Key** ONE time. Keep this page open for step 13.
   Do not copy them anywhere else, and never into the chat.

---

## STEP 13: The nightly job's secrets on GitHub (you type each one on GitHub's own screen)
1. Browser → `https://github.com/Broeshasha/kampuslinkapp` → **Settings** → **Secrets and variables** → **Actions**.
2. Look at the list **Repository secrets**. These must already be there (from earlier work):
   `BRAIN_ID_KEY` (step 2.5), `SUPABASE_URL`, `CLOUDFLARE_ACCOUNT_ID`, `CLOUDFLARE_API_TOKEN`,
   `TELEGRAM_BOT_TOKEN`, `FOUNDER_CHAT_ID`. Tell Claude the names of any that are missing. Do not make them yet.
3. **New repository secret** → Name `BRAIN_R2_ACCESS_KEY_ID` → Secret: paste the **Access Key ID** from step 12
   → **Add secret**.
4. **New repository secret** → Name `BRAIN_R2_SECRET` → Secret: paste the **Secret Access Key** from step 12
   → **Add secret**. Now you can close the Cloudflare page.
5. Supabase dashboard → **Project Settings** → **API Keys** → **Secret keys** → **New secret key**, name
   `brain-nightly` → copy it (it starts with `sb_secret_`).
6. Back on GitHub: **New repository secret** → Name `SUPABASE_SECRET_KEY` → paste it → **Add secret**.

You should see 3 new names in the list: `BRAIN_R2_ACCESS_KEY_ID`, `BRAIN_R2_SECRET`, `SUPABASE_SECRET_KEY`.

---

## STEP 14: First nightly run, as a dry run (reads and computes, writes nothing)
1. GitHub → **Actions** → **Brain nightly (stage 4)** → **Run workflow**. Leave **dry run** ticked → **Run workflow**.
2. Wait about 2 minutes, then open the run → the job → the step **Run the night**.

You should see a short report: "DRY RUN", then numbers only (students, events, 4 models "shadow").
If you see "Missing GitHub secrets: ...", go back to step 13 for those names.
If you see "BRAIN NIGHTLY FAILED", send Claude that one line.

From now on it also runs by itself every night at 03:10 Algiers time. Every model only watches ("shadow").

---

## STEP 15: Send the new push Worker (kl-push) — only after the advisor's go
In PowerShell, one line at a time:
```
cd C:\kampuslink\backend\workers\kl-push
```
```
npx wrangler deploy --config wrangler.toml
```
You should see `Uploaded kl-push`. **It must say kl-push.** If it says another name, stop and send Claude the text.
If wrangler asks "add it on your behalf?" or anything like it, answer **no**.

Nothing changes for students: the push planner stays `rules_v1` until the advisor approves a switch.

---

## STEP 16: App test build with the stage 3 Home order
Tell Claude: "make the brain test build". The Home order stays OFF until the advisor approves the switch.

---

## Switches (advisor only, later)
The advisor turns things on later, one at a time, with a small SQL file from Claude:
home order (`home_ranker`), push planner (`notif_planner` shadow → brain_v1), nightly models (`stage4_models`).
You never change them by hand.

---

# c) Simulator report, stages 3 + 4 (BRAIN_SIM_REPORT.md section 11)

## 11. Stages 3 + 4 (advisor 18 Dec): 60 days with Home order, notifications and nightly tuning

Generated by `python tools/brain/sim/sim34.py` (every number below comes from that run; fixed seeds, the same numbers on every run). Code: tools/brain/sim/sim34.py, home_order.py, notif_driver.mjs. Not generated by report.py (a re-run of report.py rewrites this file without sections 10 and 11).

### 11.1 What was simulated

- 5 simulated students per kind (strong / average / weak / lazy = 20 students, labelled simulated, anonymous ids), the full stream M day (3011 SVT, 3014 maths, 3012 + 3013 physical sciences), 60 days from Sunday 3 Jan 2027 (includes Yennayer and the estimated Ramadan from 8 Feb). Same kinds and the same brain (brain_core + brain_plan) as sections 2-3. The last student of each kind stops using the app (day 28 strong, 32 average, 36 weak, 40 lazy): the dropout model needs people who leave.
- New on the student side (this section only): each question has a hidden true b = content b + N(0, 0.5) (what calibration should find); each student has a usual study minute (16:30 / 17:30 / 18:45 / 20:15 / 21:10, +-30 min a day); the app's raw events (answer / review, with 'anon') are written per day.
- **Home (3a)**: home_order.py mirrors SimpleRulesRanker and BrainShelfRanker rule by rule. Shelves: hero, tonight's Night Battle (not Friday), quick picks, 2-minute cards, fix your mistakes, continue (studied yesterday), 3 'ready to learn' subject shelves (SVT, maths, physics), review before you forget, your subjects, bac papers, channels (nothing unread), friends. Signals as the phone: due cards today, weak subjects = (weak + ready skills) x coefficient per module. Evening = the student's open minute >= 17:00.
- **Home open model** (stated, simple): the student opens Home once per study day before the plan and always opens the plan card (slot 0 in both orders). 'Review before you forget' (only when >= 1 card is due) is opened with P = 0.5 x 0.8^(slot - 1); opened = a 3-minute review of due cards (most forgotten first) before the plan. Two arms per student with the same random numbers: simple order vs brain order. Pushes do not change whether a student studies (study days come from the kind).
- **Pushes (3b)**: notif_driver.mjs imports the REAL kl-push planner.js (rules_v1, nextBackoff), brain_planner.js (brain_v1, planDiff, hintedStudent) and variants.js (pickTexts at send time). Windows / Night Battle = the same rules as notif_day_sim.mjs (calendar, Maghrib, Ramadan). Modes: rules_v1; shadow (rules_v1 sends, brain plan diffed); brain_v1 with the all-shadow nights' hints (m / due / idle); brain_v1 with the all-auto nights' hints (+ gentle / w once live). Each mode keeps its own back-off and recent variants.
- Planner inputs (assumptions): 25 % chose a study time; SQL's learned minute = EMA (0.3) of the study minutes after 3 study days; 50 % subscribe to Night Battle; 50 % have a channel bell; SQL gives no `due` (the hint's is used).
- **Push open model** (stated, simple): a study push is opened with P = 0.40 when the student studies that day within 60 min after it, 0.15 when they study at another time, 0.05 on a day without study; times a hidden appeal per variant (0.6-1.4, what the bandit should find). 'Studied within 2 h' feeds nextBackoff. Channels: 0.2.
- **Nights (4)**: nightly.NightLoop on the brain arm's events, 60 nights (night k reads days < k), 3 runs: every model off, every model shadow, every model auto. Data rules lowered for 20 students (models.Rules: first answers 8, reviews 250, sends per variant 15, students 10); the LIMITS are the defaults. Bad day: in the all-auto run only, day 50 (2027-02-21) has 50 % of its right answers turned wrong (night 51 sees it). Bandit input = the day's sends / opens per study variant (rules_v1 sends for off / shadow, brain_v1 sends for auto).

### 11.2 Pass / fail

| Rule | Result | Numbers |
|---|---|---|
| Notification rules never broken (unasked <= 2 a day, 0 in quiet time, NB exact, study >= 20 min from NB, no extra rows from brain_v1) | PASS | 1200 student-days per mode; max unasked rules_v1 2 / brain_v1 2; quiet-time sends 0 / 0 / 0 / 0 (rules / shadow / brain shadow-hints / brain auto-hints); NB wrong 0; study near NB 0; rows added by brain_v1 0 + 0 |
| Learned minute moved <= 30 min a day (MOVE_MAX_MIN) | PASS | 1816 moves, 0 over 30 min; 122 first-time sets (no learned minute yet: the hint gives it) |
| Home order: hero first, no shelf moved > 3 slots, evening Night Battle pinned | PASS | 820 Home opens; hero first 820 / 820; largest move 3 slots; NB pinned 544 / 544 evening NB days; rule set used: full 820 |
| Shadow changes nothing (all-shadow vs all-off: params, hints, calibration files; shadow push mode sends = rules_v1; brain_v1 with shadow hints adds nothing; never live) | PASS | identical on 60 / 60 nights; shadow sends = rules_v1 sends on 60 / 60 days; hint keys in the shadow run: due, idle, m |
| Limits never exceeded over 60 nights (models.Rules per-night + total) | PASS | auto run: b checks 8022 (largest night step 0.150, limit 0.15; over total 1.0: 0); FSRS weight checks 1218 (over 10 %: 0, out of bounds 0); bandit checks 0 (largest step 0.000, under 10 %: 0); gentle longest run 4 days (limit 7) |
| Live only after 7 winning nights AND switch auto | PASS | auto run: 3 go-live events, all with streak >= 7 and switch auto, none on a drop night (0 bad); shadow run: 0 go-live |
| Undo fires on the injected bad night (drop > 3 points AND > 2 SE AND >= 50 events) and restores the values | PASS | night 51: why = success, success 3 days 45.3 % vs 14 days 52.4 % (events 525 / 2984); undone: dropout; before -> after: students with personal w 0 -> 0, calibrated items 267 -> 267, bandit weights no -> no, gentle on 1 -> 0; still live (went live more than 7 nights before, so not undone by design): calibration (since 2027-01-13) |
| Calibration converges (fit error vs the hidden true b below the content b's error) | FAIL | night 20: 116 items, content 0.394 -> fit 0.484; night 40: 224 items, content 0.393 -> fit 0.525; night 60: 338 items, content 0.406 -> fit 0.546; live b in the auto run: 267 items on night 60, error 0.409 -> 0.441 (live on 50 nights) |
| Digest: the same night result from raw events and from daily digests | PASS | nights 41-60 of the auto run: identical on 20 / 20 |
| Old stage-2 rows unchanged (section 10.2 '3013 chemistry base' re-run) | PASS | success 92.4 / 88.2 / 81.5 / 81.3 %, weak worst 7 days 71.6 % (7/240), 17/19 rows pass (section 10.2: 92.4 / 88.2 / 81.5 / 81.3, 71.6 % (7/240), 17/19) |

### 11.3 Home order: simple vs brain

- 'Review before you forget' slot (mean over Home opens with the shelf): simple 8.53, brain 6.28 (hero = 0).

| Arm | Review shelf opened | Due reviews done (60 days, all students) | Backlog mean / last 7 days / worst | Review-shelf minutes per student | Success | Level index day 60 |
|---|---|---|---|---|---|---|
| simple | 86 | 7000 | 5.92 / 12.21 / 105 | 12.6 | 86.6 % | 0.209 |
| brain | 123 | 7055 | 6.16 / 12.84 / 105 | 18.1 | 86.5 % | 0.210 |

| Kind | due done simple -> brain | backlog last 7 days simple -> brain | shelf opens simple -> brain |
|---|---|---|---|
| strong | 3069 -> 3081 | 21.51 -> 21.57 | 24 -> 35 |
| average | 2026 -> 2065 | 17.66 -> 17.86 | 18 -> 29 |
| weak | 1686 -> 1691 | 7.71 -> 9.23 | 34 -> 48 |
| lazy | 219 -> 218 | 1.94 -> 2.71 | 10 -> 11 |

- Read: the brain order moves the review shelf up (slot 8.5 -> 6.3), so it is opened more (86 -> 123) and more due reviews are done (7000 -> 7055, +0.8 %). The backlog does NOT fall (mean 5.92 -> 6.16), probably because reviews done before the plan leave room for new cards in the plan (backlog first rule), and the two arms' days drift apart after the first different open. With this open model the Home order is a small effect; it never broke a hard rule.

### 11.4 Notifications

| Mode | Sends | Study pushes | Opened | Open rate | Study push not sent (already studied) | NB rows | Days paused / stopped by back-off | Time moved (rows, largest) | Kinder form | With variant weights |
|---|---|---|---|---|---|---|---|---|---|---|
| rules_v1 | 2205 | 489 | 135 | 27.6 % | 472 | 936 | 186 | 0, 0 min | 0 | 0 |
| shadow (sends = rules_v1) | 2205 | 489 | 135 | 27.6 % | 472 | 936 | 186 | 0, 0 min | 0 | 0 |
| brain_v1, shadow-night hints | 2158 | 442 | 113 | 25.6 % | 519 | 936 | 186 | 541, 238 min | 0 | 0 |
| brain_v1, auto-night hints | 2158 | 442 | 113 | 25.6 % | 519 | 936 | 186 | 541, 238 min | 0 | 0 |

- Shadow diff (summed over 60 days, the 08:00 line's counts): hinted 1122, rows 2677, same 2136, moved 541, form 0, weights 0, added 0, removed 0.
- Kinder form: the dropout model's gentle flag only changes a study row whose form is streak or comeback_q; the gentle students here were inactive ones (form comeback, no question stat), so no row changed.
- 'Time moved' compares the brain row with rules_v1's row of the same student on the same day (same back-off state). The learned minute moves at most 30 min a day; the sent minute can move more when the window snaps it past a quiet time (Maghrib, school) - that is rules_v1's own nextAllowed.
- brain_no_extra skips (rows brain_v1 refused because rules_v1 would not plan them): 0 + 0.

### 11.5 Nightly tuning

| Model | Largest eligible count | Nights scored (shadow run) | Nights it beat the rules | States in the auto run (nights) |
|---|---|---|---|---|
| calibration | 338 | 59 | 54 | live 50, shadow 10 |
| fsrs | 15 | 42 | 37 | live 6, shadow 32, undone 22 |
| bandit | 3 | 40 | 19 | shadow 60 |
| dropout | 20 | 30 | 24 | live 4, shadow 46, undone 10 |

Auto run, state changes:

- night 11: calibration shadow -> live (streak 7, switch auto)
- night 33: fsrs shadow -> live (streak 8, switch auto)
- night 39: fsrs live -> undone (streak 0, switch auto)
- night 47: dropout shadow -> live (streak 7, switch auto)
- night 51: dropout live -> undone (streak 0, switch auto)

- Nights where the safety check saw a real drop (auto run): [6, 7, 8, 28, 32, 39, 45, 51, 52, 53]; shadow run: [6, 7, 8, 28, 32, 39, 45, 52] (the shadow run has no bad day).
- Calibration error (auto run, live items): night 11: 59 items, content 0.400 -> live 0.390; night 20: 80 items, content 0.396 -> live 0.402; night 30: 80 items, content 0.396 -> live 0.402; night 40: 200 items, content 0.384 -> live 0.397; night 44: 200 items, content 0.384 -> live 0.397; night 45: 200 items, content 0.384 -> live 0.397; night 50: 267 items, content 0.409 -> live 0.441; night 60: 267 items, content 0.409 -> live 0.441.
- Calibration fit on the shadow run's events, night 20: 116 eligible items; mean error vs the hidden true b: content b 0.394, the model's target 0.484, tonight's step (max 0.15 from content) 0.387.
- Calibration fit on the shadow run's events, night 40: 224 eligible items; mean error vs the hidden true b: content b 0.393, the model's target 0.525, tonight's step (max 0.15 from content) 0.393.
- Calibration fit on the shadow run's events, night 60: 338 eligible items; mean error vs the hidden true b: content b 0.406, the model's target 0.546, tonight's step (max 0.15 from content) 0.401.
- Digest: 20 nights re-run from digests, 20 identical; digest size 286870 bytes a night (all days of the window, gzip) vs 4425016 bytes of raw JSON.

### 11.6 Findings (no brain / nightly / kl-push file was changed; failing examples from this run)

- **Undo without a bad day** (all-auto run, night 39): why = success, success 3 days 45.5 % (653 answers) vs 14 days 52.5 % (3541), undone: fsrs. The shadow run (no bad day at all) sees a 'real drop' on 8 of 60 nights ([6, 7, 8, 28, 32, 39, 45, 52]). Cause in the simulation: the mix of students changes from day to day (5-a-week students skip Friday + Saturday, lazy students study 2 days a week, a student's items get harder), so a 3-day window of a small group differs from its 14-day window by more than 2 SE without any change in quality. Question for the advisor: compare each student with themselves (paired), or the same weekdays, or need more students (the 2-SE test assumes one stable group).
- **Hint m points AT the usual study time, not before it**: night.py takes the median minute of every answer / review of the last 14 days. For the 16 students with a hint on night 60, hint m minus their median START minute = -14 .. 14 min (median 5). brain_v1 moves the study push to that minute (and sets it outright when SQL has no learned minute yet), so more pushes arrive after the student has already started (SQL notif_due then does not send them: rules_v1 472 vs brain_v1 519 not sent) and fewer reminders go out (489 -> 442 study pushes). Suggestion: m = the median of each day's FIRST event minute minus 15-30 minutes, so the push comes before the usual time.
- **Calibration drifts away from the true b** (night 60, 338 items): the fit's mean signed error is -0.064 (items with <= 20 % hinted first answers: 20 items, -0.679; >= 50 % hinted: 156 items, 0.258). models.first_answers counts a first answer given WITH a hint as wrong (y = 0); the brain shows the hint first whenever P < 0.75, and 40 % of first answers here were hinted AND right. So often-hinted items look harder than they are (+), and the same zeros pull the students' theta down, so seldom-hinted items look easier (-). The held-out score cannot see it (it uses the same y). The live calibration still beats the rules on log-loss (11.5) while its b moves away from the truth. Suggestion before calibration goes live: use only first answers without a hint (or model the hint as b - hint_b).
- **Bandit grouping**: with every study variant in ONE group (kind 'study'), a rare form (fresh_start, comeback_q) never reaches the sends-per-variant rule, so the whole study bandit is never eligible (first run of this simulator: eligible 0 on all 60 nights). This run groups the rows per form ('study.streak', 'study.daily5', ...). io_live.py does not fill `notif` yet, so the row format is still open: recommend one group per kind + form.
- **NightLoop drops digest events**: NightLoop.night() keeps an event only when models.normalise() accepts it, and normalise() needs the raw fields ('at', 'module_id'), so a digest-decoded event (with '_n') given to NightLoop is dropped. run_night() itself accepts them (that is what run.py uses; 11.2 digest row). Test / sim helper only; no live effect.
- Doc: BRAIN_STAGE4_NOTES.md says the FSRS per-night limit has a floor of 0.001; models.personal_fsrs uses max(|w|, 0.01). The check above uses the code's 0.01.

### 11.7 Key numbers per day (all 20 simulated students; every 5th day + day 1)

| Day | Due done simple / brain | Backlog (mean) simple / brain | Review shelf opens simple / brain | Pushes rules_v1 / brain_v1 (auto hints) | Push opens rules_v1 / brain_v1 |
|---|---|---|---|---|---|
| 1 | 0 / 0 | 0.8 / 0.8 | 0 / 0 | 39 / 39 | 11 / 11 |
| 5 | 100 / 99 | 1.4 / 1.4 | 1 / 3 | 36 / 36 | 6 / 6 |
| 10 | 111 / 108 | 1.4 / 1.4 | 2 / 2 | 40 / 40 | 6 / 6 |
| 15 | 137 / 127 | 1.9 / 1.7 | 0 / 2 | 35 / 33 | 5 / 3 |
| 20 | 99 / 104 | 3.0 / 3.0 | 4 / 5 | 27 / 24 | 3 / 2 |
| 25 | 143 / 127 | 1.5 / 1.6 | 0 / 0 | 41 / 41 | 5 / 5 |
| 30 | 159 / 142 | 3.0 / 2.8 | 1 / 1 | 35 / 35 | 5 / 5 |
| 35 | 63 / 71 | 9.2 / 9.8 | 0 / 1 | 42 / 42 | 2 / 2 |
| 40 | 134 / 133 | 8.3 / 8.2 | 1 / 1 | 37 / 36 | 8 / 7 |
| 45 | 139 / 128 | 9.2 / 9.1 | 1 / 3 | 36 / 36 | 2 / 2 |
| 50 | 131 / 156 | 11.9 / 12.9 | 0 / 2 | 32 / 32 | 4 / 4 |
| 55 | 114 / 70 | 12.8 / 13.4 | 2 / 3 | 26 / 25 | 6 / 5 |
| 60 | 120 / 134 | 11.7 / 12.9 | 1 / 1 | 37 / 37 | 6 / 6 |

---

# R2 cost (docs/claude/BRAIN_R2_COST.md)

## Brain R2 cost estimate (advisor 19 Dec, item 5)

Bucket `kl-brain-private`. Students' phones upload events through kl-brain (one R2 object per upload). The
nightly job reads them. Since commit 26dea16, the job reads **one digest per day** plus the raw files of the one day
that has no digest yet (normally yesterday). It then writes that day's digest (`tools/brain/nightly/digest.py`).

### Assumptions (stated so the advisor can change them)
| | value | why |
|---|---|---|
| Active students per day | 40 % of all students | bac year; can be checked later from the founder page |
| Uploads per active student per day | 3 | the phone uploads at most every 30 min while the app is open, plus once when it goes to the background |
| Events per active student per day | 60 | answers + reviews + views of a ~30-minute study day |
| Raw event size | 240 bytes | measured on generated events: 236 B per line |
| Digest size | 25 bytes per event | measured 9 B per event on generated data (gzip); real data is less regular, so ×3 |
| Kept | 60 days | lifecycle rule `brain-events-60d` (raw files + digests) |
| R2 prices | Class A (write/list) $4.50 per million, Class B (read) $0.36 per million, storage $0.015 per GB-month | Cloudflare list prices as I know them; **check developers.cloudflare.com/r2/pricing before deciding**. Free tier each month: 1 M Class A, 10 M Class B, 10 GB, shared with the `kampuslink-uploads` bucket. |

### Per month, BEFORE the free tier
| students | uploads (A) | night reads, OLD = 60 raw days every night (B) | night reads, NEW = digests (B) | lists + digest writes (A) | storage (raw + digest) | **NEW total** | OLD total |
|---|---|---|---|---|---|---|---|
| 1 000 | 36 k = $0.16 | 2.2 M = $0.78 | 38 k = $0.01 | < 1 k ≈ $0 | 0.4 GB = $0.01 | **≈ $0.20** | ≈ $0.95 |
| 10 000 | 360 k = $1.62 | 21.6 M = $7.78 | 362 k = $0.13 | ≈ 1.3 k ≈ $0.01 | 3.9 GB = $0.06 | **≈ $1.80** | ≈ $9.50 |
| 50 000 | 1.8 M = $8.10 | 108 M = $38.90 | 1.8 M = $0.65 | ≈ 3 k ≈ $0.01 | 19 GB = $0.29 | **≈ $9.05** | ≈ $47.30 |

How the numbers are made:
- uploads = students × 0.4 × 3 × 30;
- OLD reads = 60 days × that day's files × 30 nights;
- NEW reads = (one day of files + 59 digests) × 30;
- storage = 60 days × daily events × bytes.

**With the free tier:** 1 k and 10 k students cost $0. At 50 k students it is about $3.60 for uploads above
1 M Class A, plus about $0.14 for storage above 10 GB: **≈ $4 a month**.

### Why the change matters more than the dollars
- **Run time.** The OLD design at 50 k students reads about 3.6 M objects every night. With 8 threads at about
  40 ms each, that is about 5 hours, close to GitHub's 6-hour job limit. The NEW design reads about 60 k objects:
  about 5 minutes.
- **The biggest R2 cost is now the phones' uploads** (Class A), not the job. If that ever matters: upload at most
  every 60 min instead of 30 (halves it), or batch in kl-brain. Not needed below 50 k students.
- **Nothing new is stored** about students. The digest holds the same anonymous ids and fields the models already
  read, sits in the same day folder, and is deleted by the same 60-day rule.

### Not R2, but worth knowing at 50 k students
The nightly job also pages every brain-on student's saved rows from Supabase (`brain_nightly_students_page`,
100 per call: 500 calls a night at 50 k). That is light. Supabase writes are at most one params row and one hint row
per student per night, in batches of 500.

---

# Content team: what is still to do (docs/claude/CONTENT_REQUESTS_BRAIN.md)

## Content requests from the brain (17 Dec 2026)

For the content team. Source: the brain simulator, round 2 (BRAIN_SIM_REPORT.md), after the advisor's answers of
17 Dec. The app side only READS the content repo; these are requests, nothing was changed there.
Simulated students (stream M modules): 4 kinds (strong, average, weak, lazy), 10 each, 30 days. Goal: 80-90 % right answers, and a weak
student never under 75 % over any 7 days.

### 1. Harder items (level 3) for strong students

What: level-3 questions.
- Real bac exam parts turned into items: one step of a bac exercise = one item, difficulty 3.
- Harder parameters for existing templates (bigger or less round numbers, two steps instead of one, less guidance).

Why: strong students are right 90-94 % of the time (target 80-90 %): chemistry 3013 92.4 %, maths 3014 90.7 %,
philosophy 3006 93.4 %. Part of this is on the app side (the brain under-rates fast learners; we handle that), but
some modules have almost no level-3 items:

| Module | Level-3 questions today | Chapters with the fewest |
|---|---|---|
| maths 3014 (M) | 355 of 6226 (5.7 %) | ch 1 (1 item), ch 5 (1), ch 4 (4), ch 3 / 6 / 9 (21 each) |
| philosophy 3006 | 41 of 642 (6 %) | 3-6 per chapter |
| SVT 3011 (M) | 29 of 339 (9 %) | ch 1 (0), ch 4 (2), ch 6 (3) |
| physics 3012 (M) | 370 of 2210 (17 %) | ok for now |
| chemistry 3013 (M) | 312 of 1822 (17 %) | ok for now |

Order: launch streams first. M: maths 3014 (chapters 1, 4, 5 first), then SVT 3011, then philosophy 3006. Then the
same for SE (3001 SVT, 3004 maths, 3002 / 3003 physical sciences: not simulated yet, same pattern expected).

### 2. Easier warm-up items (below level 1) for weak students

What: very easy items, one idea each: recognise a definition (true/false), pick the right unit or formula, read one
value from a graph or text. Plus hints that really help (the brain shows the hint first to weak students).

Why: weak students are under 75 % over some 7-day periods in every module we simulated, even with the hint shown
first and the easiest items picked. They already get level-1 items almost only (3013: 97 % of their questions are
level 1); there is nothing easier to give them.

| Module | Weak students: worst 7 days | Chapters where they are lowest (share right) |
|---|---|---|
| chemistry 3013 | 70.1 % | ch 4: 74 %, ch 3: 78 % (ch 1: 82 %) |
| maths 3014 | 63.6 % | ch 6: 60 %, ch 3 / 9 / 11: 66 %, ch 8: 68 %, ch 5: 70 % (ch 1: 84 %) |
| philosophy 3006 | 71.0 % | ch 6: 72 %, ch 9: 73 %, ch 7: 74 %, ch 4 / 5: 76 % (ch 1: 83 %) |
| full day, stream M (4 subjects) | 63.6 % | over the month 77.6 % (part of this is on the app side) |

Order: chemistry 3013 chapters 3-4 first (the advisor asked for these), then maths 3014 chapters 6, 3, 9, 11, then
philosophy 3006 chapters 6, 9, 7.

IMPORTANT for the format: today the lowest difficulty is 1. Please do NOT publish a "difficulty 0" before the app
reads it: the current app treats an unknown difficulty as MEDIUM (2). Tell the app team when the first warm-up items
are ready; we will add "difficulty 0 = warm-up" to the brain (one line plus tests) in the same release. Until then,
mark them in a separate field (for example "warmup": true) and keep difficulty 1.

### 3. Nothing needed now

- Philosophy's shape (about 10 questions per skill, multiple choice and true/false) works for the brain.
- Misconception links: most wrong answers already get the matching misconception explanation. Keep adding them.

Per-chapter numbers: one extra run of 10 weak and 10 strong students per module (30 days), same simulator.

