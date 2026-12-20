## What changes, in plain words
The kl-push code on `feat/phase2-design` compared with the code deployed on 16 Dec:

1. **Brain planner (stage 3b)**, `brain_planner.js` (new) + small hooks in `v2.js` and `variants.js`.
   - kl-push reads the switch `notif_planner` through `brain_worker_config()` (SQL 169, live: **rules_v1**).
   - **rules_v1** (live now): the brain code does not run at all; the plan is today's plan.
   - **shadow**: rules_v1 still plans and sends. The brain plan is only computed and counted (one line in the 08:00
     summary).
   - **brain_v1** (later, your switch): rules_v1 plans with a per-student hint:
     - the usual study minute (moves ≤ 30 min a day);
     - the due count;
     - variant weights, only among the variants rules_v1 allows.
   - A brain minute in a blocked time moves earlier first (the latest allowed minute in the hour before), else
     forward as today.
   - Any error reading the switch or the hints → rules_v1.
2. **One 08:00 line about last night's brain job** (`brainNightLine`). It appears only when a nightly run of today or
   yesterday exists; until then, no line.
3. **Fix 3B:** the 08:00 summary and the daily V2 checks run in every mode.
   - In off / shadow mode, one extra line says which system sends, with the old system's push numbers.
   - In mode on the text is unchanged.
4. **Fix 4:** one alert a day when GitHub refuses to start a job (4xx). For a 401/403 the alert says the dispatch
   token is probably dead and gives the renewal steps.
5. **Fix 5:** kl-push writes `v1/autopilot/heartbeat.json` (only the time) once an hour. The reader is in PR #4.
6. **Fix 6:** when Telegram fails, the "sent today" mark is released (`autopilot_alert_release`, SQL 181), so the next
   run retries. Before 181 runs, the call fails quietly and the behaviour is as today.

## Proof that students see no change (rules_v1 is the live switch)
- **Switch:** `notif_planner` = `rules_v1` (the founder's SQL 169 result, 19 Dec), and every error falls back to
  rules_v1 (`v2.js` line ~193).
- **Code:** in rules_v1 and shadow mode, the rows that are committed and sent are rules_v1's rows (`v2.js` line ~250:
  brain rows are used only when the mode is `brain_v1` AND the hints were read without error).
- **Tests:**
  - `brain_planner.test.mjs` "no hint = rules_v1 exactly (rows, skips, alerts), for every kind of student and day";
  - "students without a hint keep exactly their rules_v1 rows when others have hints";
  - "brain hint in a blocked time ... rules_v1 unchanged" (the forward snap is kept for every non-brain minute).
- **Day simulation:** `node tools/autopilot/notif_day_sim.mjs` → "CHECKS: all passed (unasked <= 2, nothing in quiet
  time, NB exact, study 20+ min from NB, total <= 2 + chosen)".
- **What does change in rules_v1 mode:** only founder-facing things (08:00 summary in every mode, the new alerts, the
  heartbeat file). Nothing a student receives.

## Tests
- `cd backend/workers/kl-push && node --test test/*.test.mjs` → **98 pass, 0 fail** (20 Dec).
- `node tools/autopilot/notif_day_sim.mjs` → all checks pass.

## Founder deploy steps (see part h for the full order)
1. Only after SQL 181 + 182 (part b).
2. PowerShell:
   ```powershell
   cd C:\kampuslink
   git branch --show-current
   git pull
   cd backend\workers\kl-push
   npx wrangler deploy --config wrangler.toml
   ```
3. `git branch --show-current` MUST print `feat/phase2-design`; anything else: STOP. The deploy output MUST say `Uploaded kl-push` and `Deployed kl-push triggers` with `*/5 * * * *` and `10 23 * * *`. If
   it names any other Worker, stop and send Claude the output.
4. If wrangler asks to do something "on your behalf" (create or bind something), answer **no**.
5. Undo: Cloudflare → Workers → kl-push → Deployments → the version from 16 Dec, by its **exact version ID**
   (Claude gives it), never "previous version".
