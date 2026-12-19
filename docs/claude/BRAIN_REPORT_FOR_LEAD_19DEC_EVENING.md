# Report for the lead engineer: 19 Dec 2026 (evening)

Replaces the morning report (BRAIN_REPORT_FOR_LEAD_19DEC.md).
- Branch: `feat/phase2-design` @ **da823d7**, everything pushed (`git status`: up to date with origin).
- Claude changed exactly one thing on production: the **website rollback** in section 1, at the founder's explicit
  request.
- Everything else on production was run by the founder himself.

---

## 1. Website incident: fixed

**What happened (from `wrangler deployments list --name kampuslinkapp`):**

| When (UTC) | Version | What |
|---|---|---|
| 16 Dec 13:14 | `f1bcdbee` | Workers Builds from main (d1360fa), build 1.4.1+16. **The correct live version.** |
| 18 Dec 22:39 | `eb9e7aff` | Wrong `npx wrangler deploy` from the kl-brain folder. It picked up the root `wrangler.jsonc` and uploaded the local `build/web` of 9 Dec. |
| 18 Dec 22:47 | `433f7cd0` | Founder's dashboard "Rollback to previous version". It picked a **feature-branch preview** (17 Dec, build 1.4.1+18, the testers' new design). Workers Builds uploads a preview version for every branch push, and they sit in the same list. |
| 19 Dec | `f1bcdbee` | **Claude: `wrangler rollback f1bcdbee-b148-4311-be4f-0b45295da64f --name kampuslinkapp`** (founder: "rollback app yourself"). |

**Checked after the rollback:**
- `kampus-link.com/version.json` = 1.4.1 build **16**;
- the home page answers 200;
- `wrangler versions view f1bcdbee…` shows bindings `env.ASSETS` only, so **no R2 binding**.

**Lessons, also written into the founder steps:**
- Never use "previous version" in the dashboard. Always roll back to an exact version ID.
- Every deploy and secret command uses `--config wrangler.toml` (commit da823d7).
- Branch pushes create previews only, never production. Checked on the efa61ad check-run: it has "Preview URL".

**Sandbox note:** wrangler gets "fetch failed" inside the sandbox. It reaches the Cloudflare API only with the sandbox
off (the founder approves the prompt).

**Still open: every web build ships `assets/.env`.**
- `pubspec.yaml` lists `.env` as an asset. `supabase_bootstrap.dart` and `brain_config.dart` (`KL_BRAIN_URL`) read
  it.
- Live it is 79 bytes: SUPABASE_URL + SUPABASE_ANON_KEY, both public values.
- The advisor says the website must never ship a `.env`. Proposed fix (waits for the advisor's OK; small change on
  main): a web build with `--dart-define`, a build step that deletes `build/web/assets/.env` and fails if it is still
  there, and the app skips dotenv on web when the defines are set.

**PR #1:** an old PR (1 Dec), merged by the founder on 1 Dec. It deleted a broken GitHub Pages workflow that never
deployed anything. Not related to this incident.

---

## 2. What the founder ran on production (his results)

| Step | Result |
|---|---|
| SQL 164 / 165 | ready true / ALL 4 PASSED |
| SQL 167 (coefficients) / 168 | 4 \| 26 \| 0 \| true / ALL 5 PASSED |
| SQL 166 (mode testers) | testers \| 2 \| true. **Run early; the advisor accepted it on 19 Dec.** Only the founder's 2 accounts. From now on: no step out of order. |
| R2 bucket `kl-brain-private` + kl-brain Worker | live. `brain.kampus-link.com/health` = 200; POST without auth = `{"error":"auth"}`. |
| Not confirmed | BRAIN_ID_KEY secret (step 2.5) and the 60-day lifecycle rule (step 2.6). Ask him for `npx wrangler secret list --config wrangler.toml` and `npx wrangler r2 bucket lifecycle list kl-brain-private`. |

---

## 3. Commits today (all pushed)

| Commit | What | Tests |
|---|---|---|
| efa61ad and before | stage 3 SQL 169/170, kl-push brain planner, stage 4 nightly job, workflow, SQL 171/172, notes (helper agents, 18 Dec) | see below |
| a94acbd | **SQL 173/174** `brain_founder_nightly(p_last)`: admin-only read of the nightly runs + counts. Runner blocks for 169/171/173. The shim gets production `is_admin()`. | local: 170 9/9, 172 9/9, 174 4/4. Old functions, 1.4.0 fingerprint and app_config IDENTICAL after run / rollback / re-run. Log `docs/claude/BRAIN_STAGE4_LOCAL_RUN.log` |
| 8bcc747 | kl-push: one 08:00 line about last night's job (`brainNightLine`). Missing function or no fresh run = no line = today's text exactly. | node 91/91; `tools/autopilot/notif_day_sim.mjs` all checks pass |
| 26dea16 | **Nightly daily digest** (advisor: R2 cost), details in section 4 | Python 72 pass (5 new) |
| f4e6cf6 | **App stage 3a** Home order + `/founder/brain` nightly section | `flutter test -j 1 test/brain` **132 pass** |
| ec97463 | `tools/brain/make_advisor_bundle.py` (builds the one bundle from the real files) | n/a |
| da823d7 | docs: `--config wrangler.toml`; nightly R2 key = Object Read & Write | n/a |

**Test details for 3a:**
- `flutter test -j 1 test/features test/fhemt test/data`: 919+ pass, 2 fail. Both failures are **older than today**:
  1. `test/fhemt/home_build15_test.dart` "Home card turns on tonight's reminder (lobby path)": hard-coded game day
     `2026-12-13`, so it fails once that date has passed (test from 9 Dec, clock-dependent).
  2. `test/fhemt/no_hard_coded_colours_test.dart`: 4 skill-level colours in `lib/features/brain/skill_map_page.dart`
     lines 18-21 (brain stage 2) are not palette tokens.
- Screen tests: `home_v2_home` + `home_v2_premium` pass (38).
- `home_daily5_test` 10 fail with ~99 % pixel difference against goldens from **6 Dec** (before the Home redesign):
  stale pictures, not this change. The brain Home order is OFF by default, so it cannot change a screen.
- `flutter analyze` hangs on this laptop (analysis server at 0 CPU for 30 min, twice; killed). The tests compile
  every changed file.
- **Laptop rule:** run ONE Flutter command at a time, and use `-j 1` for folders. Without it, `flutter test
  test/brain` stalled (several test compilers at once on 8 GB).

---

## 4. Stage 4 changes asked by the advisor (19 Dec)

**Undo rule.** Already exactly what was approved: drop > 3 points AND > 2 SE AND ≥ 50 events in both windows
(`tools/brain/nightly/models.py _real_drop`). Only models that went live in the last 7 nights are undone.

**R2 cost: the daily digest (`tools/brain/nightly/digest.py`, `io_live.read_events`).**
- One gzip file per upload day: `brain/events/<day>/digest.json.gz`.
  - It holds only the fields the models read, as compact rows with a table of anonymous ids.
  - It sits in the day's folder, so the existing lifecycle rule `brain-events-60d` deletes it too. The founder has no
    new step.
- A night reads one digest per day, plus the raw files of a day with no digest (normally only yesterday). Then it
  writes that day's digest.
- Safety:
  - a dry run writes nothing;
  - if the key cannot write, the job still works: it reads raw files and counts `digest_write_errors`;
  - raw and digest input give the same night result (test);
  - digest events carry `"_n": 1`, and `run_night` does not normalise them twice.
- The R2 key is now **Object Read & Write, `kl-brain-private` only** (founder STEP 12).
- Measured on generated data: about 236 bytes per raw event line, about 9 bytes per event in the digest. The cost
  file uses 25 bytes to be safe.
- Cost note `docs/claude/BRAIN_R2_COST.md`, per month at 1k / 10k / 50k students:
  - before the free tier: about $0.20 / $1.80 / $9 (old design: about $1 / $9.50 / $47);
  - after the free tier: about $0 / $0 / $4.
  - The biggest cost left is the phones' uploads (Class A).
  - The old design at 50k would read about 3.6 M objects a night: about 5 h, close to GitHub's 6 h limit.

**Hint format.** Checked: the nightly job writes `{m, due, idle, gentle?, w?}`. kl-push `cleanHint()` reads the same
keys, and the variant ids (`study.daily5.01` style) match `VARIANT_ID`.

---

## 5. Still to do, in order

1. **Simulator, stages 3+4.** A helper agent is running it now. Brief:
   `C:\Users\Red Eagel\AppData\Local\Temp\claude\s\985311768222\scratchpad\sim34_brief.md`.
   - 60 days: Home order (Python mirror of the ranker rules, sim only), notifications through the REAL kl-push
     planner (node driver), and nightly tuning through `NightLoop` (all shadow / all auto, one injected bad night).
   - Pass/fail rows: notification rules, Home rules, shadow changes nothing, limits, live after 7 nights, undo,
     calibration, old stage-2 rows.
   - Output: `docs/claude/BRAIN_SIM_REPORT.md` section 11 + a commit under `tools/brain/sim/`. **Not finished yet: no
     results to report.**
2. **Build the bundle:** `python tools/brain/make_advisor_bundle.py` → `docs/claude/ADVISOR_BUNDLE_BRAIN_STAGE34.md`.
   - Head (written): `docs/claude/BUNDLE_HEAD_BRAIN_STAGE34.md`. Add the simulator summary to it first.
   - Contents: SQL 166-174 in full with expected results + the local log, the founder steps verbatim, sim section 11,
     R2 cost, the content team list.
3. **Send the bundle to the advisor. Nothing more runs on production until the advisor has reviewed it.**
4. Not built yet (later, behind switches): the phone reads `brain_get_my_params()` and `v2/brain/calib/*.json`, used
   only when a model is live.
5. Small follow-ups (separate):
   - inject the clock in `home_build15_test`;
   - move the 4 skill-map colours into the palette;
   - remake the `home_daily5` goldens;
   - the website `.env` fix once the advisor agrees.

---

## 6. Founder: may run / must not run

Steps file: `docs/claude/FOUNDER_BRAIN_STEPS.md`. STEP 0 (website) is done by Claude.

- **May now:** STEP 3 (CDN brain help files), STEP 5 (native check of the Arabic/French brain texts).
- **Only after the advisor reviewed the bundle:**
  - STEP 9: SQL 169 + 170;
  - STEP 10: SQL 171 + 172;
  - STEP 11: SQL 173 + 174;
  - STEP 12: R2 token, Object Read & Write, kl-brain-private only;
  - STEP 13: GitHub secrets `BRAIN_R2_ACCESS_KEY_ID`, `BRAIN_R2_SECRET`, `SUPABASE_SECRET_KEY`;
  - STEP 14: first nightly run as a dry run.
- **Only after the advisor's go:** STEP 15 kl-push deploy (`--config wrangler.toml`; it must say kl-push), STEP 16
  app test build.
- **Never:** a ROLLBACK file, a switch change by hand (`home_ranker`, `notif_planner`, `stage4_models`), or the
  dashboard's "Rollback to previous version".

**Production switches now:**
- brain mode = **testers** (2 accounts);
- `home_ranker` / `notif_planner` / `stage4_models` do not exist yet (their SQL has not run), so they read as
  off / rules_v1 / none.
