# kl-push deploy for the advisor: autopilot health fixes 3-6 (19 Dec 2026)

Built on feat/phase2-design. **Not deployed, and SQL 181 has not been run.** This builds on the kl-push already on
the branch (brain planner, `rules_v1` by default, plus the 08:00 brain night line). Those were committed earlier and
were not deployed either. So this ONE deploy carries the brain planner AND these fixes. Diagnosis:
AUTOPILOT_HEALTH.md.

Fixes 1, 2 and the reader side of fix 5 are in a separate PR to main:
https://github.com/Broeshasha/kampuslinkapp/pull/4 (workflow and tools/autopilot files only).

## What changes (backend/workers/kl-push only)

| Fix | File | Change |
|---|---|---|
| 3 (option B) | v2.js, protect.js | The 08:00 summary and the daily checks run in **every** mode. Before, they did not run at all in mode off. In off or shadow mode, one extra line says so and gives the old system's reminder numbers (`autopilot_watch_state`: 7-day average + today so far). In mode on, the text is exactly as before. The window is 08:00-08:59 instead of 08:00-08:04, so a failed send is retried at the next 5-min run. The Outbox remembers `summary_done:<day>`, so the RPCs run only until the day is done. |
| 4 | autopilot.js | `dispatchProblem`: when GitHub refuses to start a job with a 4xx answer, the founder gets one alert a day (`dispatch_failed`). A 401 or 403 says "GH_DISPATCH_TOKEN has probably expired" and gives the renewal steps. A 422 or 404 says "job file missing". Network errors, 5xx and "no token" stay quiet, so a blip is not an alarm. |
| 5 (writer) | autopilot.js | `writeHeartbeat`: on the first quarter-tick of every hour (24 writes a day to R2 FILES), `v1/autopilot/heartbeat.json` = `{"at": ISO, "worker": "kl-push"}`. Public CDN, time only, no data, `max-age=60`. It never throws. The reader is in PR 4 (`tools/autopilot/heartbeat.py`, which alerts after 3 h of silence). |
| 6 | autopilot.js, v2.js | `sendFounder` now returns `true` (delivered), `false` (Telegram refused or network) or `null` (no secrets). On `false`, `alertOnce` and the 08:00 summary call `autopilot_alert_release(key)` (SQL 181), which removes today's mark so the next run sends again. With `null` nothing is released, so there are no writes every 15 min when the secrets are missing. Before SQL 181 runs, the release call fails quietly and the behaviour is as today. |

Not changed: push planning, sending, quiet times, budget, auto-pause, the brain planner, and the push texts.

**Cost**
- Supabase: at most one extra RPC on a failed Telegram send. At 08:00 the summary adds one `autopilot_watch_state` call per day (off and shadow mode only).
- R2: 24 small writes a day.

**Known behaviour (worth saying)**
- If `notif_watch` errors at 08:00 (not a 404), the step is retried every 5 min until 08:59. Each failure counts as a Worker error, so the next day's "Worker had N errors" alert would show it. That is wanted: it is a real problem.
- In mode off, the V2 part of the summary shows 0 sent, because V2 sends nothing in that mode. The mode line explains this.

## SQL 181 (new numbered file; SQL 113 itself is unchanged)

Files: `backend/sql/181_AUTOPILOT_ALERT_RELEASE.sql`, `181_ROLLBACK_AUTOPILOT_ALERT_RELEASE.sql`,
`182_TEST_AUTOPILOT_ALERT_RELEASE.sql`.

```sql
create or replace function public.autopilot_alert_release(p_key text)
returns boolean language plpgsql security definer set search_path = public as $$
declare n int;
begin
  delete from public.kl_autopilot_alerts
   where key = left(coalesce(p_key, 'unknown'), 120)
     and day = public.algiers_today();
  get diagnostics n = row_count;
  return n > 0;
end $$;
revoke all on function public.autopilot_alert_release(text) from public, anon, authenticated;
grant execute on function public.autopilot_alert_release(text) to service_role;
```

- It touches only today's row of one key in `kl_autopilot_alerts`, which is the alert log. Older days are never touched.
- Rollback: `drop function if exists public.autopilot_alert_release(text)`. The rows stay.
- Expected result of 181: `release_fn = true | students_blocked = true | ready = true`.
- Expected result of 182: `ALERT RELEASE TEST: ALL 4 PASSED (rolled back on purpose)`.

## Tests (all on this laptop; nothing on production)

- kl-push: `node --test test/*.test.mjs` = **97 pass** (91 before + 6 new):
  - alert release on a Telegram failure;
  - dispatchProblem;
  - token-dead alert + hourly heartbeat;
  - summary in mode off (sent once, no RPCs again);
  - Telegram failure → released → sent at the next run;
  - mode on text unchanged.
- `node tools/autopilot/notif_day_sim.mjs`: CHECKS all passed. NOTIF_DAY_SIM.txt is unchanged (the planner is untouched).
- SQL on a throw-away local Postgres 18, with 113 plus stub tables:
  - 114 = ALL 5 PASSED;
  - 182 fails before 181 (as it should);
  - 181 run twice: OK;
  - 182 = ALL 4 PASSED, and 0 rows left;
  - rollback run twice: OK;
  - 182 fails after the rollback (as it should);
  - 181, 182 and 114 again: all pass;
  - 180 (read-only health check) still runs.

## Deploy order (only after the advisor's OK and the founder's yes)

1. Founder runs `181_AUTOPILOT_ALERT_RELEASE.sql`, then `182_TEST_AUTOPILOT_ALERT_RELEASE.sql`.
2. kl-push deploy from feat/phase2-design (workflow `kl-push-deploy.yml`, dry run first, as on 16 Dec).
3. Next morning: the founder gets the 08:00 summary with the line "Notifications V2 is OFF; the old system sends..."
   (if the mode is still off). After PR 4 is merged, the daily check shows "kl-push alive".

Rollback: redeploy the previous kl-push version (16 Dec, 98c6a2a4) and run 181_ROLLBACK if wanted. Both are
independent: the Worker works with or without 181.

## Added 19 Dec night (lead): brain hint minute moves EARLIER when blocked (advisor decision 2(3))
- `brain_planner.hintedStudent` marks `study_minute_brain: true` when the brain hint set the minute.
- `planner.studyMinute`: for that case only, the latest allowed minute in the hour BEFORE the hint first; else the
  old forward snap. Students without a brain hint (all of rules_v1, the default mode) are unchanged.
- Test: `brain hint in a blocked time` (kl-push node tests 98 pass); `tools/autopilot/notif_day_sim.mjs` all checks pass.
