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
