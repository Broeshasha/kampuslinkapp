# Brain V1 stage 4: nightly job, server part (18 Dec 2026)

Design: `BRAIN_STAGE34_DESIGN.md` "Stage 4". Nothing is deployed or run on production. Every model is SHADOW.

## Files
- `tools/brain/nightly/models.py`: the 4 models + safety metrics. Pure, deterministic, stdlib only.
  - Calibration: Rasch fit with priors on the first answers WITHOUT a hint (a hinted first answer is dropped,
    advisor 19 Dec night). Advisor 20 Dec: an item moves only with >= 30 unhinted first answers
    (`CALIB_MIN_MOVE`, not in Rules); step = sign(D) x max(0, |D| - SE), capped 0.15 (D = fitted - live b,
    SE = 1/sqrt(1 + sum p(1-p))); HARD converge block: a night is a win only if >= 100 held-out unhinted first
    answers, tonight's b beats the CONTENT b by >= 0.002 log-loss per answer, and the live b is not worse than the
    content b. A live calibration that fails it goes back to shadow that night.
  - Personal FSRS: bounded coordinate descent on the 21 weights.
  - Bandit: Beta/Thompson with a fixed seed, one group per kind + form (`study.streak`, `study.daily5`, ...).
  - Dropout: logistic regression on 5 features.
- `tools/brain/nightly/night.py`: `run_night(inp)` = one night on in-memory data, plus `NightLoop`.
  - It holds the switch rules, shadow -> live, the limits, the automatic undo and the outputs.
- `tools/brain/nightly/io_live.py`: the real I/O.
  - R2 through a small S3 SigV4 signer (checked against the 2 AWS documented signatures): list + read, and ONE
    PUT per day: the daily digest `brain/events/<day>/digest.json.gz` (`digest.py`, advisor 19 Dec). A night reads
    one digest per day + the raw files of a day that has no digest yet (normally only yesterday). The digest sits
    in the day's folder, so the existing 60-day lifecycle rule `brain-events-60d` deletes it too. If the key cannot
    write, the job still works (it reads raw files, counts `digest_write_errors`).
  - Supabase RPCs, the public CDN, and the anon id (same value as the kl-brain Worker, checked).
- `tools/brain/nightly/run.py`: the CLI. `--dry-run` reads and computes but writes nothing. `--fake` uses
  generated data and makes no network call.
- `tools/brain/nightly/fake.py`: generated data for the tests, `--fake` and the simulator.
- `.github/workflows/brain_nightly.yml`: runs at 02:10 UTC daily, and by hand (dry run ON by default).
- SQL, files only, NOT run: `171_BRAIN_STAGE4.sql`, `171_ROLLBACK_BRAIN_STAGE4.sql`, `172_TEST_BRAIN_STAGE4.sql`
  (expected: `BRAIN STAGE 4 TEST: ALL 9 PASSED`). 171 STOPS if 169 has not run.

## Secrets (GitHub > Settings > Secrets and variables > Actions; the founder types each one)
New:
- `BRAIN_R2_ACCESS_KEY_ID` / `BRAIN_R2_SECRET`: an R2 API token, **Object Read & Write**, for bucket
  `kl-brain-private` ONLY (write = the daily digest only; advisor 19 Dec). The public files are uploaded with the
  existing `CLOUDFLARE_API_TOKEN`.
- `SUPABASE_SECRET_KEY`: the Supabase secret key (`sb_secret_...`). It is the same NAME the Workers use; no
  workflow had a service key before.
- `BRAIN_ID_KEY`: the same value as the kl-brain Worker. `DEPLOY_KL_BRAIN.md` step 3 already saves it with
  `gh secret set`.

Already there: `SUPABASE_URL`, `CLOUDFLARE_ACCOUNT_ID`, `CLOUDFLARE_API_TOKEN`, `TELEGRAM_BOT_TOKEN`,
`FOUNDER_CHAT_ID`.

If any secret is missing, the job prints the missing NAMES and exits 0 without doing anything. It also exits 0
without doing anything if SQL 171 has not run, if 171 was rolled back, if 169 has not run, or if brain mode = off.

## Switches (brain_settings `stage4_models`, written by 171: all "shadow")
- `shadow`: the model computes and is scored every night, and changes nothing. If the row is missing, every
  model is shadow.
- `auto` (advisor only): the model goes live after it beats the current rules on 7 nights in a row. It never
  goes live on a night that shows a success / retention drop.
- `off`: the model is not computed. If it was live, its values go back to the defaults.
- Live -> `shadow`: the values go back to the defaults. Undone + `auto`: the model stays undone. Set it to
  `shadow` once to clear it; it must then win 7 nights again.

Limits per night:
- b: at most 0.15 per night, and at most 1.0 from the content value.
- FSRS: each weight at most 10 % of |w| per night (floor 0.01, as in `models.personal_fsrs`), inside the FSRS-6 bounds.
- Bandit: at most 10 points per night (one convex step, so the weights still add up to 1); every variant keeps
  at least 10 %.
- Gentle flag: never on more than 7 days in a row, then it rests 7 days.

Undo (paired residual, advisor 19 + 20 Dec): residual = observed - PREDICTED success for the same answers
(answer: p(theta, content b0), theta fitted on the student's own 14-day answers, separately with / without a
hint; review: FSRS-6
retrievability with the default weights). Each student is compared with themself on the same weekdays - last 3
days vs the 14 days before, only weekdays present in both windows. The RESIDUAL drop must be more than 3 points
AND more than 2 standard errors AND >= 50 events per window AND >= 30 students in both windows.
Fewer than 30 students = no undo decision that night (`summary.undo.check = too_few_students`). Every model that
went live in the last 7 nights goes back to the defaults and becomes `undone`.

Shadow = no params written, no calibration file, and hints with no `gentle` / `w`. A test checks that these are
identical to the hints with every model OFF.

Hints are written every night for brain-on students: `{m, due, idle}` (m = median over the last 14 days of each
day's FIRST event minute, minus 20 min, clamped to 07:00-21:44; the per-day windows stay in kl-push), plus `gentle` / `w` only when the model
is live. That is the `brain_notif_hints` format from SQL 170. rules_v1 ignores the hints until stage 3
`notif_planner` is switched on.

## Simulator hook
```python
from nightly import run_night, NightLoop          # sys.path must include tools/brain
out = run_night(inp, rules=models.DEFAULT_RULES)  # one night, in memory
# inp = {night 'YYYY-MM-DD', events [raw event + 'anon'], students [{anon, params, cards [{m, mem}]}],
#        notif [{day, kind, form, variant, sent, opened}] (live: SQL 175 brain_nightly_notif; fallback 171 config), switches {model: shadow|auto|off} | None,
#        prev (last out['summary']) | None, calib_prev {module: file}}
# out = {summary, params {anon: dict} (changed only), hints {anon: dict}, calib {module: file}, settings}
loop = NightLoop(rules, switches)                  # keeps prev / calib / params / the 60-day window
out = loop.night('2027-01-10', new_events, cards={anon: [...]}, notif=[...])
```
`fake.FakeWorld(seed, students, ...)` + `fake.nights(world, first_day, n, bad_days=...)` generate the nights.
`models.Rules(...)` lowers the data rules for small simulations; it never changes the limits.

## Tests
`python -m unittest discover -s tools/brain -p "test_*.py"`: **85 pass** (19 Dec night, incl. test_nightly_fixes.py):
- models: determinism, the 30 / 1000 / 200 / 500 data rules, limits, the undo trigger, SigV4, anon id;
- night: shadow changes nothing; live needs `auto` + 7 nights; 60 nights with every limit checked every night
  (calibration, FSRS and bandit really go live); undo on an injected bad night restores the values; no ids in
  the public outputs; dry run writes nothing; missing secrets = nothing done; 500 per write call; logs show
  counts only.

## Open points (for the lead / advisor)
1. Each night reads all 60 days of events again (one R2 GET per uploaded batch). That is fine for testers. At
   about 1,000+ students, switch to a daily private roll-up file (this needs R2 write on `kl-brain-private`).
2. Undo also needs the drop to be larger than 2 standard errors (and at least 50 events per window), paired per
   student on the same weekdays, with >= 30 students (advisor 19 Dec night; simulator section 11).
3. Bandit weights are global per push kind, copied into every hint (the design's hint shape). The hint drops
   `w` if it would go over 1 KB.
4. Card memory is read per student (page 100) only to count `due`. At scale, count `due` on the phone and save
   it with brain_save instead.
5. Calibration files are plain JSON (`max-age=300`), not pre-gzipped. The CDN compresses them.
6. Not built here, and the other stage 4 parts depend on them:
   - kl-push's 08:00 line (`brain_nightly_summary()` returns `line`);
   - `/founder/brain` (an admin read of `brain_nightly_summary(14)` is needed);
   - the phone reading `brain_get_my_params()` and `v2/brain/calib/<m>.json`.
7. When the R2 upload fails after the Supabase writes, the run row says live but the files are old. That is
   safe (phones keep the old b), and the next night rewrites them.
8. `notif` for the bandit: SQL 171 reads only kl_notif_daily_stats (send-log rows older than 90 days), so it was
   always empty. SQL 175 `brain_nightly_notif(p_days)` totals kl_notif_sends (counts only, service role only).
   io_live calls it and falls back to the 171 config when 175 has not run. NOT run on production yet.
9. NightLoop also accepts digest-decoded events (`"_n": 1`).
