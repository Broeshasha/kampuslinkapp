# ONE bundle for the advisor: 20 Dec 2026

Built by `python tools/make_bundle_20dec.py` from the real files.
- SQL text, diffs, logs and the sim table are copied, not retyped.
- Branch `feat/phase2-design`, pushed.
- **Nothing in this bundle has run on production.**

| Part | What | Your decision |
|---|---|---|
| a | SQL 175/176 `brain_nightly_notif` (push totals for the bandit) | yes / no (Q3) |
| b | SQL 181/182 `autopilot_alert_release` (fix 6) | OK before the kl-push deploy |
| c | The ONE kl-push deploy (brain planner rules_v1 + fixes 3B, 4, 5, 6 + hint minute) | go / no |
| d | PR #3 brain_nightly.yml on main | merge OK |
| e | PR #4 autopilot fixes 1 + 2 + heartbeat reader (KEPT, your Q4) | merge OK |
| f | kampus-site PR #2 legal pages | merge OK |
| g | Brain re-sim after your Q1 + Q2 | read |
| h | Founder steps, in order | OK |

## Your 20 Dec items
1. **Video fixes 1-5:** the videos session is doing them.
   - The full flutter suite runs after the brain re-sim, so that only one heavy job runs at a time.
   - Video factory on hold: the schema doc stays in this repo for now; it is not copied to the factory.
2. **Brain Q1 + Q2:** coded (commit 86127e4) and re-simulated; Python suite 96 pass. Table in part g.
   - **Q1 calibration:**
     - an item moves only with **≥ 30 unhinted first answers**. This is a fixed constant, outside `Rules`, so tests
       and the sim cannot lower it;
     - **step** = sign(D) × max(0, |D| − SE), capped at 0.15. D = fit b − live b; SE = 1/√(1 + Σp(1−p));
     - **hard block:** a night counts as a win only if the converge test passes. The test needs ≥ 100 held-out
       unhinted answers, tonight's b beating the CONTENT b by ≥ 0.002 log-loss per answer, and a live b not worse
       than the content b. A live calibration that fails goes back to shadow the same night.
     - Result: it never drifts, but in the sim (20 and 40 students) it **stays blocked** (no item reaches 30
       unhinted answers in 60 days). It converges only in the 45-student unit-test world (mean error 0.381 →
       0.275). An 80-student sim was not run (laptop time).
   - **Q2 undo:**
     - the residual (observed − predicted success for the same answers) is paired per student on the same weekdays,
       with ≥ 30 students, and the 3 old conditions apply to it;
     - predictions: Rasch p with each student's own theta (separate for hinted and unhinted answers) and FSRS
       recall for reviews.
     - Result: 0 false "drop" nights with 20 and 40 students. Undo on the bad night with 40 students (residual drop
       0.179, SE 0.011).
     - 20 students always give "no decision" (< 30), by your rule.
   - Q3: SQL 175/176 is in part a.
   - Q4: heartbeat reader kept (PR #4, part e).
3. **Our Workers after the founder deleted the store / DropDZ Workers (20 Dec):**
   - Checked from outside. All of our Workers answer from their own code:

     | Worker | Check | Answer |
     |---|---|---|
     | kl-push | `push.kampus-link.com/health` | 200 |
     | kl-brain | `brain.kampus-link.com/health` | 200 |
     | kl-home | `home.kampus-link.com/` | the Worker's own JSON "not_found" (no root path) |
     | kl-challenge | `challenge.kampus-link.com/` | same |
     | kl-channels | `channels.kampus-link.com/` | same |
     | kl-live | `live.kampus-link.com/` | same |
     | kampuslinkapp | `kampus-link.com` | 200, build 16 (`version.json`) |

   - A deleted Worker would give a Cloudflare error page, not our JSON.
   - **Cron slots:** the account is on the Free plan, which has 5 cron triggers. Ours use **2**, both on kl-push
     (`*/5 * * * *` and `10 23 * * *`). No other Worker of ours has a cron: kl-live's config says "the account
     already has its 5 crons", so the other 3 belonged to the store / DropDZ Workers.
   - **So 3 slots should now be free.**
   - I could not confirm this in the dashboard: wrangler's Cloudflare login on this laptop has expired (not renewed;
     it needs the founder to run `npx wrangler login` himself). The founder can see the number on Cloudflare →
     Workers & Pages → each Worker → Settings → Triggers.
   - Deployment ages per Worker need that login too.
   - XP Shop stays removed (in git history). Dispatch token: covered by the founder.
4. **This bundle.**

## Order (part h has the founder's exact steps)
1. Merge legal → PR #4 → PR #3.
2. Nightly dry run.
3. SQL 175/176 (if yes).
4. SQL 181/182.
5. kl-push deploy.
6. Check the 08:00 summary.

No switch changes. The nightly job stays a dry run until the variable `BRAIN_NIGHTLY_LIVE` is set (your go).


---

# a) SQL 175 / 176: push totals for the nightly bandit

### `175_BRAIN_NOTIF_STATS.sql`
- Who runs it: **founder, only after your OK**
- Expected: Expected result (last select): job_can_call = true | students_can_call = false | ready = true

```sql
-- 175_BRAIN_NOTIF_STATS.sql - Brain stage 4: push totals for the nightly bandit (advisor 19 Dec, simulator 11.6).
-- Why: brain_nightly_config (171) reads kl_notif_daily_stats, which is only filled by notif_retention for send-log
--   rows OLDER than 90 days, so inside the job's 60-day window it is always empty: the bandit never gets data.
-- What it does (only ONE new function; nothing else is changed, app_config is NOT touched, no table):
--   brain_nightly_notif(p_days): anonymous totals of SENT pushes of the last p_days (1..90, default 60) days before
--   today (Algiers), per day x kind x form x variant: {day, kind, form, variant, sent, opened}. From the live send log
--   kl_notif_sends (not test rows, variant set) + kl_notif_daily_stats (archived rows). Counts only, no user id.
--   Service role only (the nightly job). Students / signed out cannot call it.
-- STOPS (changes nothing) if 171 has not run. Safe to run twice. Test: 176_TEST_BRAIN_NOTIF_STATS.sql.
-- Rollback (only if Claude asks): 175_ROLLBACK_BRAIN_NOTIF_STATS.sql.
-- Expected result (last select): job_can_call = true | students_can_call = false | ready = true

begin;

do $chk$
begin
  if to_regprocedure('public.brain_nightly_config()') is null then
    raise exception 'STOP: run 171 first (brain_nightly_config missing). Nothing changed.';
  end if;
end $chk$;

create or replace function public.brain_nightly_notif(p_days int default 60)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_days int := least(greatest(coalesce(p_days, 60), 1), 90);
  v_today date := (now() at time zone 'Africa/Algiers')::date;
  v_rows jsonb := '[]'::jsonb;
  v_src text := 'none';
begin
  if to_regclass('public.kl_notif_sends') is not null then
    v_src := 'kl_notif_sends';
    execute format($q$
      select coalesce(jsonb_agg(jsonb_build_object('day', x.day, 'kind', x.kind, 'form', x.form, 'variant', x.variant_id,
                                                   'sent', x.sent, 'opened', x.opened)
                                order by x.day, x.kind, x.form, x.variant_id), '[]'::jsonb)
        from (select u.day, u.kind, u.form, u.variant_id, sum(u.sent)::int as sent, sum(u.opened)::int as opened
                from (select s.day, s.kind, coalesce(s.form, '') as form, s.variant_id, 1 as sent,
                             case when s.opened_at is not null then 1 else 0 end as opened
                        from public.kl_notif_sends s
                       where s.status = 'sent' and not s.test and coalesce(s.variant_id, '') <> ''
                         and s.day >= $1 - $2 and s.day < $1
                      %s) u
               group by u.day, u.kind, u.form, u.variant_id) x $q$,
      case when to_regclass('public.kl_notif_daily_stats') is not null then
        'union all select d.day, d.kind, d.form, d.variant_id, d.n, d.opened from public.kl_notif_daily_stats d
          where d.status = ''sent'' and not d.test and d.variant_id <> '''' and d.day >= $1 - $2 and d.day < $1'
      else '' end)
      into v_rows using v_today, v_days;
  end if;
  return jsonb_build_object('ok', true, 'v', 1, 'days', v_days, 'source', v_src, 'rows', coalesce(v_rows, '[]'::jsonb));
end $$;

revoke all on function public.brain_nightly_notif(int) from public, anon, authenticated;
grant execute on function public.brain_nightly_notif(int) to service_role;

commit;

select has_function_privilege('service_role', 'public.brain_nightly_notif(int)', 'execute') as job_can_call,
       has_function_privilege('authenticated', 'public.brain_nightly_notif(int)', 'execute') as students_can_call,
       (public.brain_nightly_notif(60) ->> 'ok')::boolean as ready;
```
### `176_TEST_BRAIN_NOTIF_STATS.sql`
- Who runs it: **founder, right after 175**
- Expected: Expected last line: "BRAIN NOTIF STATS TEST: ALL 4 PASSED (rolled back on purpose)".

```sql
-- 176_TEST_BRAIN_NOTIF_STATS.sql - run AFTER 175 (any time). Changes nothing: it ends with an error on purpose, so
-- every test row is rolled back. Nothing deleted.
-- Expected last line: "BRAIN NOTIF STATS TEST: ALL 4 PASSED (rolled back on purpose)".
do $t$
declare u1 uuid; u2 uuid; r jsonb; row1 jsonb; v_ok int := 0; v_app text; v_today date := (now() at time zone 'Africa/Algiers')::date;
begin
  if to_regprocedure('public.brain_nightly_notif(int)') is null
     or not has_function_privilege('service_role', 'public.brain_nightly_notif(int)', 'execute') then
    raise exception 'BRAIN NOTIF STATS TEST: 175 has not run (or was rolled back)'; end if;
  if to_regclass('public.kl_notif_sends') is null then
    raise exception 'BRAIN NOTIF STATS TEST: kl_notif_sends missing (Notifications V2 SQL 151 not run)'; end if;
  v_app := (select md5(string_agg(c.key || '=' || c.value::text, '|' order by c.key)) from public.app_config c);

  -- T1: students and signed-out users cannot call it
  if has_function_privilege('authenticated', 'public.brain_nightly_notif(int)', 'execute')
     or has_function_privilege('anon', 'public.brain_nightly_notif(int)', 'execute') then
    raise exception 'BRAIN NOTIF STATS TEST T1 FAILED: callable by students'; end if;
  v_ok := v_ok + 1;

  -- T2: sent pushes of yesterday are counted per day x kind x form x variant; test rows, skipped rows and today are not
  select p.id into u1 from public.profiles p order by p.id limit 1;
  select p.id into u2 from public.profiles p where p.id <> u1 order by p.id limit 1;
  if u1 is null or u2 is null then raise exception 'BRAIN NOTIF STATS TEST: needs 2 profiles'; end if;
  insert into public.kl_notif_sends (user_id, day, kind, seq, form, status, variant_id, opened_at, test) values
    (u1, v_today - 1, 'study', 1, 'streak', 'sent', 'study.streak.01', now(), false),
    (u2, v_today - 1, 'study', 1, 'streak', 'sent', 'study.streak.01', null, false),
    (u1, v_today - 2, 'study', 1, 'streak', 'skipped', 'study.streak.02', null, false),
    (u2, v_today - 2, 'study', 1, 'daily5', 'sent', 'study.daily5.03', null, true),
    (u1, v_today, 'study', 1, 'streak', 'sent', 'study.streak.01', null, false);
  r := public.brain_nightly_notif(60);
  select x into row1 from jsonb_array_elements(r -> 'rows') x
   where x ->> 'variant' = 'study.streak.01' and x ->> 'day' = (v_today - 1)::text;
  if r ->> 'ok' <> 'true' or row1 is null or (row1 ->> 'sent')::int <> 2 or (row1 ->> 'opened')::int <> 1
     or row1 ->> 'form' <> 'streak' or row1 ->> 'kind' <> 'study'
     or exists (select 1 from jsonb_array_elements(r -> 'rows') x
                 where x ->> 'variant' in ('study.streak.02', 'study.daily5.03') or x ->> 'day' = v_today::text) then
    raise exception 'BRAIN NOTIF STATS TEST T2 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T3: counts only, no user id anywhere in the answer
  if r::text like '%' || u1::text || '%' or r::text like '%' || u2::text || '%' then
    raise exception 'BRAIN NOTIF STATS TEST T3 FAILED: a user id in the answer'; end if;
  v_ok := v_ok + 1;

  -- T4: app_config untouched
  if v_app is distinct from (select md5(string_agg(c.key || '=' || c.value::text, '|' order by c.key)) from public.app_config c) then
    raise exception 'BRAIN NOTIF STATS TEST T4 FAILED: app_config changed'; end if;
  v_ok := v_ok + 1;

  raise exception 'BRAIN NOTIF STATS TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
```
### `175_ROLLBACK_BRAIN_NOTIF_STATS.sql`
- Who runs it: **NO (review only)**
- Expected: Expected result: job_can_call = false

```sql
-- 175_ROLLBACK_BRAIN_NOTIF_STATS.sql - ONLY if Claude asks. The nightly job can no longer call brain_nightly_notif;
-- it then falls back to brain_nightly_config's 'notif' (the bandit gets no data, as before 175). No DROP, nothing
-- deleted. Safe to run twice.
-- Expected result: job_can_call = false
begin;
do $rb$
begin
  if to_regprocedure('public.brain_nightly_notif(int)') is not null then
    revoke all on function public.brain_nightly_notif(int) from public, anon, authenticated, service_role;
  end if;
end $rb$;
commit;
select coalesce(has_function_privilege('service_role', to_regprocedure('public.brain_nightly_notif(int)'), 'execute'), false)
       as job_can_call;
```

### Local run log (throw-away Postgres)
```
NOTICE:  database "tb175" does not exist, skipping
== shim: 2 notif tables
-- 176 before 175 (must FAIL)
ERROR:  BRAIN NOTIF STATS TEST: 175 has not run (or was rolled back)
-- 175
 t            | f                 | t
-- 175 again
 t            | f                 | t
-- 176
TEST_BRAIN_NOTIF_STATS.sql:51: ERROR:  BRAIN NOTIF STATS TEST: ALL 4 PASSED (rolled back on purpose)
-- 176 again
TEST_BRAIN_NOTIF_STATS.sql:51: ERROR:  BRAIN NOTIF STATS TEST: ALL 4 PASSED (rolled back on purpose)
-- 175 rollback x2
 f
 f
-- 176 after rollback (must FAIL)
ERROR:  BRAIN NOTIF STATS TEST: 175 has not run (or was rolled back)
-- 175 after rollback
 t            | f                 | t
-- 176
TEST_BRAIN_NOTIF_STATS.sql:51: ERROR:  BRAIN NOTIF STATS TEST: ALL 4 PASSED (rolled back on purpose)
== send log empty at the end (test rolled back): 0
```


---

# b) SQL 181 / 182: an alert is not lost when Telegram fails

### `181_AUTOPILOT_ALERT_RELEASE.sql`
- Who runs it: **founder, only after your OK (before the kl-push deploy)**
- Expected: Expected result (last select): release_fn = true | students_blocked = true | ready = true

```sql
-- 181_AUTOPILOT_ALERT_RELEASE.sql  (autopilot health check 19 Dec 2026, advisor OK: fix 6)
--
-- Problem: kl-push first marks an alert "sent today" (113 autopilot_alert_once), THEN calls Telegram. When Telegram
-- fails at that moment, the alert is lost for the whole day.
-- What it does (only NEW things; 113 is not changed, no table changed, no DROP):
--   autopilot_alert_release(key): removes TODAY's mark of that one key (Algiers day), so the next kl-push run sends
--   the alert again. Only today's row of that key; older days are never touched. Returns true when a mark was removed.
-- Only the service key (kl-push Worker) can call it. Students cannot see or call it.
-- kl-push calls it only after a failed Telegram send. Before this file runs, kl-push behaves exactly as today.
-- Safe to run twice. Test: 182_TEST_AUTOPILOT_ALERT_RELEASE.sql (changes nothing). Rollback: 181_ROLLBACK_...
-- Expected result (last select): release_fn = true | students_blocked = true | ready = true

begin;

create or replace function public.autopilot_alert_release(p_key text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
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

select to_regprocedure('public.autopilot_alert_release(text)') is not null as release_fn,
       not has_function_privilege('authenticated', 'public.autopilot_alert_release(text)', 'execute')
         and not has_function_privilege('anon', 'public.autopilot_alert_release(text)', 'execute') as students_blocked,
       to_regprocedure('public.autopilot_alert_release(text)') is not null
         and to_regclass('public.kl_autopilot_alerts') is not null as ready;

commit;
```
### `182_TEST_AUTOPILOT_ALERT_RELEASE.sql`
- Who runs it: **founder, right after 181**
- Expected: Expected last line: "ALERT RELEASE TEST: ALL 4 PASSED (rolled back on purpose)".

```sql
-- 182_TEST_AUTOPILOT_ALERT_RELEASE.sql - run AFTER 181 (any time). Changes nothing (ends with an error on purpose,
-- so every change made by the test is rolled back).
-- Expected last line: "ALERT RELEASE TEST: ALL 4 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0;
begin
  -- T1: marked -> released -> can be sent again
  if not public.autopilot_alert_once('test:release', 'x') then raise exception 'ALERT RELEASE TEST T1 FAILED (setup)'; end if;
  if not public.autopilot_alert_release('test:release') then raise exception 'ALERT RELEASE TEST T1 FAILED (release)'; end if;
  if not public.autopilot_alert_once('test:release', 'x') then raise exception 'ALERT RELEASE TEST T1 FAILED (not sendable again)'; end if;
  v_ok := v_ok + 1;

  -- T2: an unknown key releases nothing; other keys of today stay
  perform public.autopilot_alert_once('test:other', 'y');
  if public.autopilot_alert_release('test:nothing-here') then raise exception 'ALERT RELEASE TEST T2 FAILED'; end if;
  if public.autopilot_alert_once('test:other', 'y') then raise exception 'ALERT RELEASE TEST T2 FAILED (other key lost)'; end if;
  v_ok := v_ok + 1;

  -- T3: yesterday's row of the same key is never touched
  insert into public.kl_autopilot_alerts (key, day, text) values ('test:old', public.algiers_today() - 1, 'old');
  perform public.autopilot_alert_release('test:old');
  if not exists (select 1 from public.kl_autopilot_alerts where key = 'test:old' and day = public.algiers_today() - 1) then
    raise exception 'ALERT RELEASE TEST T3 FAILED (old day deleted)'; end if;
  v_ok := v_ok + 1;

  -- T4: students cannot call it
  if has_function_privilege('authenticated', 'public.autopilot_alert_release(text)', 'execute')
     or has_function_privilege('anon', 'public.autopilot_alert_release(text)', 'execute') then
    raise exception 'ALERT RELEASE TEST T4 FAILED: students can call it'; end if;
  v_ok := v_ok + 1;

  raise exception 'ALERT RELEASE TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
```
### `181_ROLLBACK_AUTOPILOT_ALERT_RELEASE.sql`
- Who runs it: **NO (review only)**
- Expected: Safe to run twice. Expected result: release_fn = false

```sql
-- 181_ROLLBACK_AUTOPILOT_ALERT_RELEASE.sql - undo 181. Removes only the new function (the alert rows stay).
-- kl-push keeps working: without the function a failed Telegram alert is simply not retried (behaviour before 181).
-- Safe to run twice. Expected result: release_fn = false
begin;
drop function if exists public.autopilot_alert_release(text);
select to_regprocedure('public.autopilot_alert_release(text)') is not null as release_fn;
commit;
```

### Local run log (throw-away Postgres)
```
# bash backend/sql/local_test/run_181.sh 5577 (from backend/sql) - throw-away local PostgreSQL 18, 20 Dec 2026. Never Supabase.
== shim: 5 tables
-- 113 (expected: alerts_table | functions = 4 | caps | ready)
 t            |         4 | t    | t
-- 113 again
 t            |         4 | t    | t
-- 114
TEST_AUTOPILOT.sql:41: ERROR:  AUTOPILOT TEST: ALL 5 PASSED (rolled back on purpose)
-- 180 (read only) before 181
   section   |          item           |          detail           
-------------+-------------------------+---------------------------
 1 cron      | pg_cron                 | missing (not installed)
 2 alerts    | 08:00 summaries ever    | 0
 3 config    | push_paused_kinds (old) | []
 3 config    | notif_v2_held           | missing
 3 config    | notif_v2 mode           | missing
 4 pushes v2 | kl_notif_sends          | missing
 5 brain     | brain_nightly_runs      | missing (SQL 171 not run)
(7 rows)

-- 182 before 181 (must FAIL)
ERROR:  function public.autopilot_alert_release(unknown) does not exist
-- 181 (expected: release_fn | students_blocked | ready = t | t | t)
 t          | t                | t
-- 181 again
 t          | t                | t
-- 182
TEST_AUTOPILOT_ALERT_RELEASE.sql:33: ERROR:  ALERT RELEASE TEST: ALL 4 PASSED (rolled back on purpose)
-- 182 again
TEST_AUTOPILOT_ALERT_RELEASE.sql:33: ERROR:  ALERT RELEASE TEST: ALL 4 PASSED (rolled back on purpose)
== alert rows left (tests rolled back): 0
-- 181 rollback x2 (expected: f)
 f
 f
-- 182 after rollback (must FAIL)
ERROR:  function public.autopilot_alert_release(unknown) does not exist
-- 113 functions still there after the rollback: 4
-- 181 after rollback
 t          | t                | t
-- 182
TEST_AUTOPILOT_ALERT_RELEASE.sql:33: ERROR:  ALERT RELEASE TEST: ALL 4 PASSED (rolled back on purpose)
-- 114 again (113 unchanged by 181)
TEST_AUTOPILOT.sql:41: ERROR:  AUTOPILOT TEST: ALL 5 PASSED (rolled back on purpose)
-- 180 (read only) at the end
   section   |          item           |          detail           
-------------+-------------------------+---------------------------
 1 cron      | pg_cron                 | missing (not installed)
 2 alerts    | 08:00 summaries ever    | 0
 3 config    | push_paused_kinds (old) | []
 3 config    | notif_v2_held           | missing
 3 config    | notif_v2 mode           | missing
 4 pushes v2 | kl_notif_sends          | missing
 5 brain     | brain_nightly_runs      | missing (SQL 171 not run)
(7 rows)

== alert rows left at the end: 0
```


---

# c) The ONE kl-push deploy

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
   git pull
   cd backend\workers\kl-push
   npx wrangler deploy --config wrangler.toml
   ```
3. The output MUST say `Uploaded kl-push` and `Deployed kl-push triggers` with `*/5 * * * *` and `10 23 * * *`. If
   it names any other Worker, stop and send Claude the output.
4. If wrangler asks to do something "on your behalf" (create or bind something), answer **no**.
5. Undo: Cloudflare → Workers → kl-push → Deployments → the version from 16 Dec, by its **exact version ID**
   (Claude gives it), never "previous version".


## The deploy note written with the fixes (ADVISOR_KLPUSH_DEPLOY.md)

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


## Code diff since the deployed code (tests left out)
The 16 Dec deploy (Cloudflare version 98c6a2a4, GitHub run 49797810912) ran on commit 788da47; the last kl-push change before it is a409fa2, and kl-push is identical between the two.

## Diff a409fa2..HEAD
```
 backend/workers/kl-push/autopilot.js               |  49 ++-
 backend/workers/kl-push/brain_planner.js           | 197 ++++++++++++
 backend/workers/kl-push/planner.js                 |   5 +-
 backend/workers/kl-push/protect.js                 |  11 +
 backend/workers/kl-push/test/autopilot.test.mjs    |  56 ++++
 .../workers/kl-push/test/brain_planner.test.mjs    | 355 +++++++++++++++++++++
 backend/workers/kl-push/test/v2.test.mjs           |  62 ++++
 backend/workers/kl-push/v2.js                      |  97 +++++-
 backend/workers/kl-push/variants.js                |  11 +-
 9 files changed, 823 insertions(+), 20 deletions(-)
```
```diff
diff --git a/backend/workers/kl-push/autopilot.js b/backend/workers/kl-push/autopilot.js
index 36eb577..0e32286 100644
--- a/backend/workers/kl-push/autopilot.js
+++ b/backend/workers/kl-push/autopilot.js
@@ -7,6 +7,9 @@
 //   4) Sunday 09:00 summary.
 // Alerts = private Telegram message from the Fhemt bot to the founder only, at most once a day per problem
 // (SQL 113 autopilot_alert_once). Never throws: the push job must never fail because of the autopilot.
+// Health check 19 Dec (advisor OK): a failed Telegram send gives the "sent today" mark back (SQL 181
+// autopilot_alert_release) so the next run tries again; a failed job start (github 4xx = token dead / workflow
+// missing) is an alert; once an hour a heartbeat file goes to the CDN (the daily GitHub check watches it).
 // Secrets (optional; without them that part does nothing): GH_DISPATCH_TOKEN, TELEGRAM_BOT_TOKEN, FOUNDER_CHAT_ID.
 
 export const REPO = 'Broeshasha/kampuslinkapp';
@@ -186,10 +189,11 @@ export function circuitBreak(batch, caps, paused) {
 }
 
 // ------------------------------------------------------------------ 4) alerts
+/** true = delivered, false = Telegram refused / network, null = no secrets (nothing to retry). */
 export async function sendFounder(env, text) {
   const token = String(env?.TELEGRAM_BOT_TOKEN || '').trim();
   const chat = String(env?.FOUNDER_CHAT_ID || '').trim();
-  if (!token || !chat) return false;
+  if (!token || !chat) return null;
   try {
     const res = await fetch(`https://api.telegram.org/bot${token}/sendMessage`, {
       method: 'POST',
@@ -206,7 +210,43 @@ export async function alertOnce(env, rpc, key, text, fixed = false) {
   let first = false;
   try { first = await rpc(env, 'autopilot_alert_once', { p_key: key, p_text: text, p_fixed: fixed }); } catch { return false; }
   if (first !== true) return false;
-  return sendFounder(env, (fixed ? '✅ Fixed itself: ' : '⚠ ') + text);
+  const ok = await sendFounder(env, (fixed ? '✅ Fixed itself: ' : '⚠ ') + text);
+  if (ok === false) await releaseAlert(env, rpc, key);
+  return ok === true;
+}
+
+/** Telegram failed: give today's mark back so the next run sends it again (SQL 181; missing = as before). */
+export async function releaseAlert(env, rpc, key) {
+  try { await rpc(env, 'autopilot_alert_release', { p_key: key }); } catch { /* before SQL 181: no retry */ }
+}
+
+// ------------------------------------------------------------------ 6) job start failures + heartbeat
+/** A job start that GitHub refused (4xx: token expired / no rights / workflow missing) -> one alert a day. */
+export function dispatchProblem(results) {
+  const bad = (results || []).filter((d) => d && d.started === false && /^github 4\d\d$/.test(String(d.why || '')));
+  if (!bad.length) return null;
+  const codes = [...new Set(bad.map((d) => d.why.slice(7)))].join(', ');
+  const dead = bad.some((d) => d.why === 'github 401' || d.why === 'github 403');
+  return {
+    key: 'dispatch_failed',
+    text: `kl-push could not start GitHub jobs (${bad.map((d) => d.workflow).join(', ')}; GitHub answered ${codes}). `
+      + (dead
+        ? 'The GitHub key GH_DISPATCH_TOKEN has probably expired. Jobs now only run on GitHub\'s own late timer. '
+          + 'Renew it (runbook "Keys": GitHub > Settings > Developer settings > Fine-grained tokens > Regenerate, then '
+          + '`wrangler secret put GH_DISPATCH_TOKEN --config wrangler.toml` in backend/workers/kl-push) and tell Claude.'
+        : 'A job file may be missing on main. Tell Claude.'),
+  };
+}
+
+export const HEARTBEAT_KEY = 'v1/autopilot/heartbeat.json';
+/** Once an hour: a tiny public file with the time only (no data). Never throws. */
+export async function writeHeartbeat(env, now) {
+  if (!env?.FILES?.put) return false;
+  try {
+    await env.FILES.put(HEARTBEAT_KEY, JSON.stringify({ at: now.toISOString(), worker: 'kl-push' }),
+      { httpMetadata: { contentType: 'application/json', cacheControl: 'public, max-age=60' } });
+    return true;
+  } catch { return false; }
 }
 
 export function summaryText(s) {
@@ -238,9 +278,12 @@ export async function autopilotTick(env, rpc, now = new Date()) {
     const { day, dow, minute } = algiers(now);
     const status = await readStatus(day).catch(() => null);
     for (const job of dueDispatches(now, status)) log.dispatched.push(await dispatch(env, job));
+    const dp = dispatchProblem(log.dispatched);
+    if (dp) { log.problems.push(dp); await alertOnce(env, rpc, dp.key, dp.text); }
+    if (firstTickOfHour(minute)) log.heartbeat = await writeHeartbeat(env, now);
     if (minute >= hm(6) && minute < hm(23) && firstTickOfHour(minute)) {
       const facts = await gatherFacts(env, now, rpc);
-      log.problems = findProblems(now, facts);
+      log.problems.push(...findProblems(now, facts));
       for (const p of log.problems) await alertOnce(env, rpc, p.key, p.text);
     }
     const su = await rpc(env, 'autopilot_signup_state', {}).catch(() => null);
diff --git a/backend/workers/kl-push/brain_planner.js b/backend/workers/kl-push/brain_planner.js
new file mode 100644
index 0000000..efedfca
--- /dev/null
+++ b/backend/workers/kl-push/brain_planner.js
@@ -0,0 +1,197 @@
+// Brain V1 stage 3b - NotificationPlanner "brain_v1" (docs/claude/BRAIN_STAGE34_DESIGN.md "Stage 3b").
+// brain_v1 does NOT re-implement the rules. It gives rules_v1 a per-student hint, rules_v1 plans exactly as today,
+// and the result only gets a kinder form (gentle) and variant weights (bandit). So every Notifications V2 rule stays
+// true by construction: max 2 unasked a day, the quiet rule, channel windows, Night Battle timing, one sound, the
+// catalog's word rules. SQL (notif_plan_commit / notif_due) and the Outbox check the hard limits again.
+// PURE: no I/O, no clock, no Math.random. A missing / bad hint = that student gets rules_v1 exactly.
+//
+// Hint (SQL 169 brain_notif_hints, written by the nightly job, <= 1 KB):
+//   m       usual study minute (0..1439): the study push moves toward it (at most MOVE_MAX_MIN a day), only when the
+//           student did NOT choose a time; rules_v1's own nextAllowed / prevAllowed / Night Battle gap then apply
+//   due     cards due tomorrow: the comeback `due` param, only when SQL gave none
+//   idle    days since the last open: logged only (never changes the ladder)
+//   gentle  dropout model: a kinder form (streak -> regular, comeback_q -> comeback), NEVER more pushes
+//   w       {variant id: weight 0..1}: only among the variants rules_v1 allows (chooseVariantBrain), each keeps >= 10 %
+import { planDay as rulesPlanDay, chooseVariant, usableVariants } from './planner.js';
+
+export const BRAIN_PLANNER_ID = 'brain_v1';
+export const PLANNER_MODES = ['rules_v1', 'shadow', 'brain_v1'];
+export const MOVE_MAX_MIN = 30;
+export const VARIANT_FLOOR = 0.1;
+const VARIANT_ID = /^[a-z0-9_]{1,20}\.[a-z0-9_]{1,20}\.[0-9]{2}$/;
+
+/** brain_worker_config() answer -> the planner mode. Anything unknown / missing / an error = rules_v1. */
+export function plannerMode(conf) {
+  const p = conf && typeof conf === 'object' ? conf.notif_planner : null;
+  return PLANNER_MODES.includes(p) ? p : 'rules_v1';
+}
+
+const int = (v, lo, hi) => (Number.isInteger(v) && v >= lo && v <= hi ? v : null);
+
+/** A clean hint, or null (= rules_v1 for this student). */
+export function cleanHint(h) {
+  if (!h || typeof h !== 'object' || Array.isArray(h)) return null;
+  const out = {};
+  const m = int(h.m, 0, 1439);
+  if (m != null) out.m = m;
+  const due = int(h.due, 0, 100000);
+  if (due != null) out.due = due;
+  const idle = int(h.idle, 0, 3650);
+  if (idle != null) out.idle = idle;
+  if (h.gentle === true) out.gentle = true;
+  if (h.w && typeof h.w === 'object' && !Array.isArray(h.w)) {
+    const w = {};
+    for (const [k, v] of Object.entries(h.w).slice(0, 40)) {
+      if (VARIANT_ID.test(k) && typeof v === 'number' && Number.isFinite(v) && v >= 0 && v <= 1) w[k] = Math.round(v * 1000) / 1000;
+    }
+    if (Object.keys(w).length) out.w = w;
+  }
+  return Object.keys(out).length ? out : null;
+}
+
+/** rows of brain_notif_hints_page -> {u: clean hint}. */
+export function hintMap(rows) {
+  const out = {};
+  for (const r of Array.isArray(rows) ? rows : []) {
+    if (!r || typeof r.u !== 'string') continue;
+    const h = cleanHint(r.h);
+    if (h) out[r.u] = h;
+  }
+  return out;
+}
+
+/** The student as rules_v1 sees it with the hint applied (a copy; the input is never changed). */
+export function hintedStudent(s, h) {
+  if (!h) return s;
+  const out = { ...s };
+  const chosen = Number.isInteger(s.study_minute) && s.study_minute >= 0;
+  if (h.m != null && !chosen) {
+    const cur = Number.isInteger(s.study_minute_ema) && s.study_minute_ema >= 0 ? s.study_minute_ema : null;
+    out.study_minute_ema = cur == null ? h.m : cur + Math.max(-MOVE_MAX_MIN, Math.min(MOVE_MAX_MIN, h.m - cur));
+    // advisor 19 Dec night: a brain minute that falls in a blocked time moves EARLIER first (planner.studyMinute)
+    out.study_minute_brain = true;
+  }
+  if (h.due != null && !(Number.isInteger(s.due) && s.due >= 0)) out.due = h.due;
+  return out;
+}
+
+const GENTLE_FORM = { streak: 'regular', comeback_q: 'comeback' };
+
+/**
+ * brain_v1 planDay: same input as rules_v1 + hints {u: hint}. Same output shape, planner 'brain_v1'.
+ * Students without a hint: their rows are exactly rules_v1's.
+ */
+export function planDay(input, hints = {}) {
+  const hs = hints && typeof hints === 'object' ? hints : {};
+  const all = Array.isArray(input?.students) ? input.students : [];
+  const hinted = new Map();
+  const students = all.map((s) => {
+    if (!s || typeof s.u !== 'string' || !hs[s.u]) return s;
+    const x = hintedStudent(s, hs[s.u]);
+    hinted.set(s.u, x);
+    return x;
+  });
+  const out = rulesPlanDay({ ...input, students });
+  // never more pushes than rules_v1: a hinted student keeps only rows rules_v1 would also plan (same kind + seq)
+  const key = (r) => `${r.u}|${r.kind}|${r.seq}`;
+  const base = hinted.size ? new Set(rulesPlanDay(input).rows.map(key)) : null;
+  const skips = [...out.skips];
+  const rows = [];
+  for (const r of out.rows) {
+    const h = hs[r.u];
+    if (!h) { rows.push(r); continue; }
+    if (!base.has(key(r))) { skips.push({ u: r.u, kind: r.kind, reason: 'brain_no_extra' }); continue; }
+    let row = r;
+    if (h.gentle && r.kind === 'study' && GENTLE_FORM[r.form]) {
+      const { params: _drop, ...rest } = r;
+      const due = hinted.get(r.u)?.due;
+      const keep = GENTLE_FORM[r.form] === 'comeback' && Number.isInteger(due) && due > 0 ? { due } : null;
+      row = { ...rest, form: GENTLE_FORM[r.form], ...(keep ? { params: keep } : {}) };
+    }
+    if (h.w && (r.kind === 'study' || r.kind === 'channels')) row = { ...row, params: { ...(row.params || {}), vw: h.w } };
+    rows.push({ ...row, features: { ...(row.features || {}), br: 1, ...(h.gentle ? { gt: 1 } : {}), ...(h.idle != null ? { idle: Math.min(30, h.idle) } : {}) } });
+  }
+  return { ...out, planner: BRAIN_PLANNER_ID, rows, skips };
+}
+
+/** Weights -> shares of the usable variants: every variant keeps >= VARIANT_FLOOR (when <= 10 of them). */
+export function variantShares(list, weights) {
+  const n = list.length;
+  const given = list.map((v) => (typeof weights?.[v.id] === 'number' && weights[v.id] >= 0 ? weights[v.id] : null));
+  const known = given.filter((x) => x != null);
+  if (!known.length || n === 0) return null;
+  const mean = known.reduce((a, b) => a + b, 0) / known.length;
+  const raw = given.map((x) => (x == null ? mean : x));
+  const total = raw.reduce((a, b) => a + b, 0);
+  const norm = total > 0 ? raw.map((x) => x / total) : raw.map(() => 1 / n);
+  if (n * VARIANT_FLOOR >= 1) return list.map(() => 1 / n);
+  return norm.map((x) => VARIANT_FLOOR + (1 - VARIANT_FLOOR * n) * x);
+}
+
+/**
+ * brain_v1 chooseVariant: rules_v1's chooseVariant with the student's weights put on the variants rules_v1 may use
+ * (same recent-variant ban, same seed). No weights = rules_v1 exactly.
+ */
+export function chooseVariantBrain(ctx, catalog, weights) {
+  if (!weights || typeof weights !== 'object') return chooseVariant(ctx, catalog);
+  const list = usableVariants(catalog, ctx.kind, ctx.form, ctx.params || {});
+  const shares = variantShares(list, weights);
+  if (!shares) return chooseVariant(ctx, catalog);
+  const w = new Map(list.map((v, i) => [v.id, Math.max(1, Math.round(shares[i] * 10000))]));
+  return chooseVariant(ctx, (Array.isArray(catalog) ? catalog : []).map((v) => (w.has(v.id) ? { ...v, weight: w.get(v.id) } : v)));
+}
+
+/** Shadow: what brain_v1 would change compared with rules_v1 (counts only, no user ids). */
+export function planDiff(rulesOut, brainOut, hints = {}) {
+  const key = (r) => `${r.u}|${r.kind}|${r.seq}`;
+  const a = new Map(rulesOut.rows.map((r) => [key(r), r]));
+  const b = new Map(brainOut.rows.map((r) => [key(r), r]));
+  const d = { hinted: 0, rows: brainOut.rows.length, same: 0, moved: 0, form: 0, weights: 0, added: 0, removed: 0 };
+  const us = new Set([...rulesOut.rows, ...brainOut.rows].map((r) => r.u));
+  for (const u of us) if (hints[u]) d.hinted++;
+  for (const [k, r] of b) {
+    const o = a.get(k);
+    if (!o) { d.added++; continue; }
+    let same = true;
+    if (o.minute !== r.minute) { d.moved++; same = false; }
+    if (o.form !== r.form) { d.form++; same = false; }
+    if (r.params?.vw) { d.weights++; same = false; }
+    if (same) d.same++;
+  }
+  for (const k of a.keys()) if (!b.has(k)) d.removed++;
+  return d;
+}
+
+/** Adds two diffs (the run keeps one per day). */
+export function addDiff(x, y) {
+  const out = { ...(x || {}) };
+  for (const [k, v] of Object.entries(y || {})) out[k] = (out[k] || 0) + v;
+  return out;
+}
+
+/** The one line of the 08:00 summary (null = nothing to say: rules_v1 all day). */
+export function brainSummaryLine(st) {
+  if (!st || !st.mode || st.mode === 'rules_v1') return null;
+  const d = st.diff || {};
+  const n = (k) => Number(d[k] || 0);
+  return `Brain pushes (${st.mode}): ${n('hinted')} students with a hint; ${n('rows')} planned, ${n('same')} same as rules_v1, `
+    + `${n('moved')} time moved, ${n('form')} kinder form, ${n('weights')} with variant weights, `
+    + `${n('added')} added, ${n('removed')} removed${st.errors ? `; ${st.errors} hint read errors (rules_v1 used)` : ''}`;
+}
+
+/**
+ * Stage 4: one line about last night's brain job (brain_nightly_summary, SQL 171) for the 08:00 summary.
+ * Only a run of `night` (YYYY-MM-DD, today's Algiers date or the day before) gives a line; no run / old run / bad
+ * answer = null (= today's summary text exactly). Counts only, no ids.
+ */
+export function brainNightLine(res, nights) {
+  if (!res || typeof res !== 'object' || res.ok !== true || typeof res.line !== 'string') return null;
+  const ok = Array.isArray(nights) ? nights : [nights];
+  if (!res.night || !ok.includes(String(res.night))) return null;
+  const f = res.fields && typeof res.fields === 'object' ? res.fields : {};
+  const undo = Number(f.undo || 0) > 0 ? ' (automatic undo ran: check /founder/brain)' : '';
+  return `${res.line.slice(0, 160)}${undo}`;
+}
+
+export const brain_v1 = { id: BRAIN_PLANNER_ID, planDay, chooseVariant: chooseVariantBrain };
+export default brain_v1;
diff --git a/backend/workers/kl-push/planner.js b/backend/workers/kl-push/planner.js
index 18fe063..5f2f8a4 100644
--- a/backend/workers/kl-push/planner.js
+++ b/backend/workers/kl-push/planner.js
@@ -193,7 +193,10 @@ export function studyMinute(s, day, w, nb, cfg = DEFAULTS) {
     m0 = base + variedIndex(s.u, day, 'study', 10);
     source = 'default';
   }
-  let m = nextAllowed(allowed, m0, latest);
+  // brain_v1 hint (m = usual first study minute - 20): if blocked, the latest allowed minute in the hour BEFORE it
+  // first, so the push still comes before the student starts. rules_v1 (no flag) is unchanged.
+  let m = source === 'ema' && s.study_minute_brain === true ? prevAllowed(allowed, Math.min(m0, latest), m0 - 60) : null;
+  if (m == null) m = nextAllowed(allowed, m0, latest);
   if (m == null && source !== 'default') {
     // the chosen time is after the last allowed minute: the latest allowed minute before it (same evening)
     m = prevAllowed(allowed, Math.min(m0, latest), Math.max(0, m0 - 180));
diff --git a/backend/workers/kl-push/protect.js b/backend/workers/kl-push/protect.js
index 97fc2ea..d370ce5 100644
--- a/backend/workers/kl-push/protect.js
+++ b/backend/workers/kl-push/protect.js
@@ -93,6 +93,17 @@ export function summaryText(w) {
     + `paused kinds: ${kinds.length ? kinds.join(', ') : 'none'}`;
 }
 
+/** One line under the summary when V2 is not ON (health check 19 Dec): which system sends, and the old system's
+ * reminder numbers (SQL 113 autopilot_watch_state: 7-day average + today so far). mode on -> no line. */
+export function modeLine(mode, legacy) {
+  if (mode === 'on') return null;
+  const what = mode === 'shadow' ? 'Notifications V2 is in SHADOW mode (plans only)' : 'Notifications V2 is OFF';
+  const avg = legacy && legacy.pushes_7d_avg != null ? Number(legacy.pushes_7d_avg) : null;
+  const old = avg == null ? 'old reminder numbers not available'
+    : `old reminder pushes: about ${avg} a day (last 7 days), ${Number(legacy.pushes_today || 0)} so far today`;
+  return `${what}; the old system sends. ${old}.`;
+}
+
 export const DEAD_SPIKE_MIN = 50;
 
 /** Daily checks on notif_watch(yesterday) -> [{key, text}]. prev = notif_watch of the day before (dead-token base). */
diff --git a/backend/workers/kl-push/v2.js b/backend/workers/kl-push/v2.js
index 54dfa50..d327bd8 100644
--- a/backend/workers/kl-push/v2.js
+++ b/backend/workers/kl-push/v2.js
@@ -8,10 +8,11 @@
 import { planDay, algiersOf, addDays, PLANNER_ID } from './planner.js';
 import { pickTexts, LANGS, CATALOG } from './variants.js';
 import { fcmV3Message, fcmLegacyMessage, realKindForm } from './fcm.js';
-import { alertText, summaryText, dailyProblems, isPaused } from './protect.js';
-import { alertOnce, sendFounder } from './autopilot.js';
+import { alertText, summaryText, modeLine, dailyProblems, isPaused } from './protect.js';
+import { alertOnce, sendFounder, releaseAlert } from './autopilot.js';
 import { sbSelect } from './sb.js';
 import { reportArgs } from './outbox.js';
+import { planDay as brainPlanDay, plannerMode, hintMap, planDiff, addDiff, brainSummaryLine, brainNightLine } from './brain_planner.js';
 
 export const MODES = ['off', 'shadow', 'on'];
 export const OUTBOX_NAME = 'outbox-v1';
@@ -185,13 +186,50 @@ async function countError(box, day, what) {
 
 /** The plan step: notif_day_windows + notif_plan_inputs -> planner -> notif_plan_commit. */
 export const PLAN_PAGES_PER_RUN = 6; // 500 students a page (SQL plan_page): 3,000 per run, the rest next runs
+export const HINT_PAGE = 1000;
 
-export async function planStep(env, rpc, box, conf, day, sinceIso, after = null) {
+/** brain_settings notif_planner through brain_worker_config() (SQL 169, service role). Error / missing = rules_v1. */
+export async function readPlannerMode(env, rpc) {
+  try { return plannerMode(await rpc(env, 'brain_worker_config', {})); } catch { return 'rules_v1'; }
+}
+
+/**
+ * Brain hints for the students of the plan pages (SQL 169 brain_notif_hints_page, brain-on students only), read in
+ * user-id order alongside the notif_plan_inputs pages: before a page is planned, hints are read up to its last
+ * student. A read error = no hints for the rest of the run (= rules_v1 exactly) + counted.
+ */
+export function hintReader(env, rpc, after = null) {
+  const st = { cursor: after, done: false, error: false, hints: {} };
+  return {
+    state: st,
+    async upTo(maxU) {
+      while (!st.done && !st.error && (st.cursor == null || st.cursor < maxU)) {
+        try {
+          const r = await rpc(env, 'brain_notif_hints_page', { p_after: st.cursor, p_limit: HINT_PAGE });
+          Object.assign(st.hints, hintMap(r?.rows));
+          const next = typeof r?.next_after === 'string' ? r.next_after : null;
+          if (!next || (st.cursor != null && next <= st.cursor)) st.done = true;
+          st.cursor = next;
+        } catch (e) {
+          console.error('kl-push brain hints', String(e).slice(0, 120));
+          st.error = true;
+          st.hints = {};
+        }
+      }
+      return st.error ? {} : st.hints;
+    },
+  };
+}
+
+export async function planStep(env, rpc, box, conf, day, sinceIso, after = null, brainMode = 'rules_v1') {
   let windows = null;
   const planned = {};
   let rows = 0;
   let skips = 0;
   let cursor = after;
+  const reader = brainMode === 'rules_v1' ? null : hintReader(env, rpc, after);
+  let diff = null;
+  let hinted = 0;
   for (let page = 0; page < PLAN_PAGES_PER_RUN; page++) {
     const inputs = await rpc(env, 'notif_plan_inputs', { p_day: day, p_since: sinceIso, p_after: cursor });
     windows = windows || inputs?.windows || (await rpc(env, 'notif_day_windows', { p_day: day }));
@@ -200,9 +238,21 @@ export async function planStep(env, rpc, box, conf, day, sinceIso, after = null)
       day, day_type: windows?.day_type, ramadan: !!windows?.ramadan, windows: windows || {},
       nb_games: await nbGames(env, day), cfg: { ...conf.cfg, ...(inputs?.cfg || {}) }, students,
     };
-    const out = planDay(input);
+    let out = planDay(input);
+    if (reader && students.length) {
+      const maxU = students.reduce((m, x) => (x && typeof x.u === 'string' && x.u > m ? x.u : m), '');
+      const hints = await reader.upTo(maxU);
+      if (Object.keys(hints).length) {
+        const b = brainPlanDay(input, hints);
+        const d = planDiff(out, b, hints);
+        hinted += d.hinted;
+        diff = addDiff(diff, d);
+        // shadow: rules_v1 is committed (and sends); brain_v1 only when the switch says so and the hints were read
+        if (brainMode === 'brain_v1' && !reader.state.error) out = b;
+      }
+    }
     if (out.rows.length || out.skips.length) {
-      await rpc(env, 'notif_plan_commit', { p_day: day, p_planner: PLANNER_ID, p_rows: { rows: out.rows, skips: out.skips } });
+      await rpc(env, 'notif_plan_commit', { p_day: day, p_planner: out.planner || PLANNER_ID, p_rows: { rows: out.rows, skips: out.skips } });
     }
     if (out.alerts.includes('nb_quiet')) await alertOnce(env, rpc, `notif_nb_quiet:${day}`, alertText('nb_quiet'));
     for (const r of out.rows) planned[r.kind] = (planned[r.kind] || 0) + 1;
@@ -211,6 +261,13 @@ export async function planStep(env, rpc, box, conf, day, sinceIso, after = null)
     cursor = inputs?.next_after || null;
     if (!cursor) break;
   }
+  if (reader) {
+    const st = (box && (await box.get(`brain_plan:${day}`))) || {};
+    const next = { mode: brainMode, diff: addDiff(st.diff, diff || {}), errors: (st.errors || 0) + (reader.state.error ? 1 : 0) };
+    if (box) await box.set(`brain_plan:${day}`, next);
+    console.log('kl-push brain plan', JSON.stringify({ mode: brainMode, hinted, diff: diff || {}, error: reader.state.error }));
+    return { planned, rows, skips, next_after: cursor, brain: { mode: brainMode, hinted, diff: diff || {}, error: reader.state.error } };
+  }
   return { planned, rows, skips, next_after: cursor };
 }
 
@@ -251,7 +308,7 @@ export async function v2Tick(env, conf, deps) {
     if (!pending && last && !(minute % 60 >= 30 && minute % 60 < 35)) return 'done';
     if (!pending && last && Date.parse(last) > nowMs - 30 * 60_000) return 'recent';
     const since = pending ? ((await box.get(`plan_since:${day}`)) ?? null) : (last || null);
-    const r = await planStep(env, rpc, box, conf, day, since, pending || null);
+    const r = await planStep(env, rpc, box, conf, day, since, pending || null, await readPlannerMode(env, rpc));
     await box.set(`plan_after:${day}`, r.next_after || null);
     await box.set(`plan_since:${day}`, since);
     if (!r.next_after) await box.set(`plan:${day}`, new Date(nowMs).toISOString());
@@ -290,20 +347,36 @@ export async function v2Tick(env, conf, deps) {
     return { due: list.length, handed: hand.length, reported: results.length };
   });
 
-  // 08:00 Algiers: the plain-English summary of yesterday + the daily checks (alerts only when wrong)
-  if (!off && minute >= 480 && minute < 485) {
+  // 08:00 Algiers: the plain-English summary of yesterday + the daily checks (alerts only when wrong).
+  // Every mode (health check 19 Dec, advisor OK): in off / shadow the summary says so and adds the old reminder
+  // system's numbers. Window 08:00-08:59: a failed Telegram send is retried at the next run (SQL 181); the Outbox
+  // remembers a finished day so the RPCs run once.
+  if (minute >= 480 && minute < 540 && !(box && await box.get(`summary_done:${day}`).catch(() => null))) {
     await step('summary', async () => {
       const y = addDays(day, -1);
       const s = await rpc(env, 'notif_watch', { p_day: y });
       const prev = await rpc(env, 'notif_watch', { p_day: addDays(day, -2) }).catch(() => null);
-      const text = summaryText(s);
-      if ((await rpc(env, 'autopilot_alert_once', { p_key: `notif_summary:${day}`, p_text: text, p_fixed: false }).catch(() => false)) === true) {
-        await sendFounder(env, text);
+      const legacy = conf.mode === 'on' ? null : await rpc(env, 'autopilot_watch_state', {}).catch(() => null);
+      // stage 3b: one brain line when the brain planner ran yesterday (shadow / brain_v1); none = today's text exactly
+      const brainLine = box ? brainSummaryLine(await box.get(`brain_plan:${y}`)) : null;
+      // stage 4: one line about last night's brain job (SQL 171); missing function / no fresh run = no line
+      const night = brainNightLine(await rpc(env, 'brain_nightly_summary', { p_last: 1 }).catch(() => null), [day, y]);
+      const text = [summaryText(s), modeLine(conf.mode, legacy), brainLine, night].filter(Boolean).join('\n');
+      const key = `notif_summary:${day}`;
+      let result = 'already sent';
+      if ((await rpc(env, 'autopilot_alert_once', { p_key: key, p_text: text, p_fixed: false }).catch(() => false)) === true) {
+        const ok = await sendFounder(env, text);
+        if (ok === false) {
+          await releaseAlert(env, rpc, key);
+          return 'telegram failed, retried next run'; // the daily checks below run on the retry
+        }
+        result = 'sent';
       }
       for (const p of dailyProblems(s, day, prev)) await alertOnce(env, rpc, p.key, p.text);
       const errs = box ? await box.get(`errors:${y}`) : null;
       if (errs && errs.n >= 3) await alertOnce(env, rpc, 'notif_worker_errors', alertText('worker_errors', { n: errs.n, what: errs.what.join(', ') }));
-      return 'sent';
+      if (box) await box.set(`summary_done:${day}`, true);
+      return result;
     });
   }
   return log;
diff --git a/backend/workers/kl-push/variants.js b/backend/workers/kl-push/variants.js
index 30f7161..fdf7d5a 100644
--- a/backend/workers/kl-push/variants.js
+++ b/backend/workers/kl-push/variants.js
@@ -2,6 +2,7 @@
 // Never {name}; only real numbers and usernames as params. A text with a missing param is never sent.
 import CATALOG from './variants.json' with { type: 'json' };
 import { chooseVariant, fillText, hash32, ALLOWED_PARAMS } from './planner.js';
+import { chooseVariantBrain } from './brain_planner.js';
 
 export { CATALOG };
 export const LANGS = ['ar', 'fr', 'en'];
@@ -140,10 +141,12 @@ export function pickTexts(send, langs, catalog = CATALOG.variants) {
   }
   // the params check uses the first language (subjects exist in every language when in one)
   const params0 = textParams(send, langs[0] || 'ar');
-  const pick = (f) => chooseVariant({
-    kind: realKind, form: f, params: params0, recent: send.recent_variants || [],
-    seed: `${send.u || send.sid}|${send.day || ''}`,
-  }, catalog);
+  // brain_v1 rows carry the student's variant weights (params.vw, stage 3b): only among the variants rules_v1 allows
+  const vw = send.params?.vw && typeof send.params.vw === 'object' ? send.params.vw : null;
+  const pick = (f) => {
+    const ctx = { kind: realKind, form: f, params: params0, recent: send.recent_variants || [], seed: `${send.u || send.sid}|${send.day || ''}` };
+    return vw ? chooseVariantBrain(ctx, catalog, vw) : chooseVariant(ctx, catalog);
+  };
   // comeback_q without a real number (n_wrong absent, INTERFACE): the comeback text without a number
   const v = pick(form) || (realKind === 'study' && form === 'comeback_q' ? pick('comeback') : null);
   if (!v) return null;
```


---

# d) PR #3: brain_nightly.yml on main (full diff)

https://github.com/Broeshasha/kampuslinkapp/pull/3

```diff
diff --git a/.github/workflows/brain_nightly.yml b/.github/workflows/brain_nightly.yml
new file mode 100644
index 0000000..ed36ffb
--- /dev/null
+++ b/.github/workflows/brain_nightly.yml
@@ -0,0 +1,82 @@
+name: Brain nightly (stage 4)
+
+# Brain V1 stage 4 (docs/claude/BRAIN_STAGE34_DESIGN.md, notes docs/claude/BRAIN_STAGE4_NOTES.md).
+# 02:10 UTC (03:10 Algiers): reads 60 days of anonymous brain events (R2 kl-brain-private: one small digest per day,
+# raw files only for a day without a digest, then writes that day's digest; key = Object Read & Write, this bucket only)
+# + brain-on students' saved brain rows (Supabase, service key), runs the 4 models (all SHADOW until the advisor
+# sets brain_settings.stage4_models), writes notification hints + one run row (Supabase, 500 per call), and
+# publishes v2/brain/settings.json (+ v2/brain/calib/<module>.json when calibration is live) to the files bucket.
+# Safe: a missing secret, SQL 171 not run, or brain mode = off -> one clear line, nothing read or written.
+# By hand: Actions > Brain nightly > Run workflow (dry run is ON by default: reads + computes, writes nothing).
+# ON MAIN BEFORE THE CODE (advisor 19 Dec night): GitHub runs schedules only from main, but the nightly code is still
+# on the brain branch. So this file checks out the code from repo variable BRAIN_CODE_REF (default
+# feat/phase2-design; set it to main once the branch is merged). The 02:10 run is ALSO a dry run until repo variable
+# BRAIN_NIGHTLY_LIVE = true (only after the advisor's go). Missing secrets / SQL 171 not run -> one line, no-op.
+on:
+  schedule:
+    - cron: '10 2 * * *'
+  workflow_dispatch:
+    inputs:
+      dry_run:
+        description: 'Only read and compute, write nothing'
+        type: boolean
+        default: true
+
+permissions:
+  contents: read
+
+concurrency:
+  group: brain-nightly
+  cancel-in-progress: false
+
+jobs:
+  night:
+    runs-on: ubuntu-latest
+    timeout-minutes: 45
+    steps:
+      - uses: actions/checkout@v4
+        with:
+          ref: ${{ vars.BRAIN_CODE_REF || 'feat/phase2-design' }}
+
+      - uses: actions/setup-python@v5
+        with:
+          python-version: '3.11'
+
+      - name: Brain tests
+        run: python -m unittest discover -s tools/brain -p "test_*.py"
+
+      - name: Run the night
+        id: night
+        env:
+          SUPABASE_URL: ${{ secrets.SUPABASE_URL }}
+          SUPABASE_SECRET_KEY: ${{ secrets.SUPABASE_SECRET_KEY }}
+          CLOUDFLARE_ACCOUNT_ID: ${{ secrets.CLOUDFLARE_ACCOUNT_ID }}
+          BRAIN_R2_ACCESS_KEY_ID: ${{ secrets.BRAIN_R2_ACCESS_KEY_ID }}
+          BRAIN_R2_SECRET: ${{ secrets.BRAIN_R2_SECRET }}
+          BRAIN_ID_KEY: ${{ secrets.BRAIN_ID_KEY }}
+          # by hand: the dry_run box; 02:10: dry until the repo variable BRAIN_NIGHTLY_LIVE is 'true'
+          DRY: ${{ (github.event_name == 'workflow_dispatch' && inputs.dry_run || github.event_name == 'schedule' && vars.BRAIN_NIGHTLY_LIVE != 'true') && '--dry-run' || '' }}
+        run: |
+          set -o pipefail
+          python tools/brain/nightly/run.py $DRY --out _brain_out | tee -a "$GITHUB_STEP_SUMMARY"
+
+      - name: Upload the public brain files (R2, short cache)
+        if: hashFiles('_brain_out/v2/brain/settings.json') != ''
+        env:
+          CLOUDFLARE_API_TOKEN: ${{ secrets.CLOUDFLARE_API_TOKEN }}
+          CLOUDFLARE_ACCOUNT_ID: ${{ secrets.CLOUDFLARE_ACCOUNT_ID }}
+        run: |
+          set -euo pipefail
+          shopt -s nullglob
+          for f in _brain_out/v2/brain/settings.json _brain_out/v2/brain/calib/*.json; do
+            key="${f#_brain_out/}"
+            npx --yes wrangler@4 r2 object put "kampuslink-uploads/$key" --remote \
+              --file "$f" --content-type "application/json; charset=utf-8" --cache-control "public, max-age=300"
+          done
+
+      - name: Tell the founder the night broke
+        if: failure()
+        env:
+          TELEGRAM_BOT_TOKEN: ${{ secrets.TELEGRAM_BOT_TOKEN }}
+          FOUNDER_CHAT_ID: ${{ secrets.FOUNDER_CHAT_ID }}
+        run: python tools/autopilot/alert.py "The brain nightly job failed (${{ github.server_url }}/${{ github.repository }}/actions/runs/${{ github.run_id }}). Students are not affected (every model falls back to today's rules). Nothing to do; Claude looks at it."
```


---

# e) PR #4: autopilot fixes 1 + 2 + heartbeat reader (full diff)

https://github.com/Broeshasha/kampuslinkapp/pull/4

```diff
diff --git a/.github/workflows/autopilot_check.yml b/.github/workflows/autopilot_check.yml
index 6948580..823598d 100644
--- a/.github/workflows/autopilot_check.yml
+++ b/.github/workflows/autopilot_check.yml
@@ -15,7 +15,7 @@ on:
 
 permissions:
   contents: read
-  actions: write  # to start the Daily 5 picker again
+  actions: write  # to start the Daily 5 picker again (also lets alert.py read this job's runs)
 
 concurrency:
   group: autopilot-check
@@ -59,6 +59,7 @@ jobs:
           set -euo pipefail
           shopt -s nullglob
           for f in _check/v1/daily5/*/*.json _check/v1/home/config.json _check/v1/autopilot/check.json; do
+            [ -f "$f" ] || continue  # home/config.json exists only when a backup was made (health check 19 Dec)
             key="${f#_check/}"
             npx --yes wrangler@4 r2 object put "kampuslink-uploads/$key" --remote \
               --file "$f" --content-type "application/json; charset=utf-8" --cache-control "public, max-age=60"
@@ -78,9 +79,17 @@ jobs:
         run: |
           python tools/autopilot/alert.py --fixed "Tomorrow had a problem, backup content is in place: ${{ steps.check.outputs.backups }}. Nothing to do; Claude looks at the cause."
 
+      - name: Is kl-push alive? (heartbeat; quiet until kl-push writes it)
+        if: always()
+        env:
+          TELEGRAM_BOT_TOKEN: ${{ secrets.TELEGRAM_BOT_TOKEN }}
+          FOUNDER_CHAT_ID: ${{ secrets.FOUNDER_CHAT_ID }}
+        run: python tools/autopilot/heartbeat.py | tee -a "$GITHUB_STEP_SUMMARY"
+
       - name: Tell the founder the check itself broke
         if: failure()
         env:
           TELEGRAM_BOT_TOKEN: ${{ secrets.TELEGRAM_BOT_TOKEN }}
           FOUNDER_CHAT_ID: ${{ secrets.FOUNDER_CHAT_ID }}
-        run: python tools/autopilot/alert.py "The daily check job failed (${{ github.server_url }}/${{ github.repository }}/actions/runs/${{ github.run_id }}). It is restarted every hour. Nothing to do unless you get this again tomorrow."
+          GH_TOKEN: ${{ github.token }}  # once-per-day check (reads this job's runs)
+        run: python tools/autopilot/alert.py --once-per-day "The daily check job failed (${{ github.server_url }}/${{ github.repository }}/actions/runs/${{ github.run_id }}). It is restarted every hour. Nothing to do unless you get this again tomorrow."
diff --git a/.github/workflows/daily5.yml b/.github/workflows/daily5.yml
index 899362d..9298886 100644
--- a/.github/workflows/daily5.yml
+++ b/.github/workflows/daily5.yml
@@ -100,4 +100,5 @@ jobs:
         env:
           TELEGRAM_BOT_TOKEN: ${{ secrets.TELEGRAM_BOT_TOKEN }}
           FOUNDER_CHAT_ID: ${{ secrets.FOUNDER_CHAT_ID }}
-        run: python tools/autopilot/alert.py "The weekly preparation job (Daily 5 + channels, 60 days ahead) failed (${{ github.server_url }}/${{ github.repository }}/actions/runs/${{ github.run_id }}). Weeks of content are already prepared and it is restarted every hour; tell Claude if this comes again tomorrow."
+          GH_TOKEN: ${{ github.token }}  # once-per-day check (reads this job's runs)
+        run: python tools/autopilot/alert.py --once-per-day "The weekly preparation job (Daily 5 + channels, 60 days ahead) failed (${{ github.server_url }}/${{ github.repository }}/actions/runs/${{ github.run_id }}). Weeks of content are already prepared and it is restarted every hour; tell Claude if this comes again tomorrow."
diff --git a/.github/workflows/night_battle.yml b/.github/workflows/night_battle.yml
index de69913..570bb70 100644
--- a/.github/workflows/night_battle.yml
+++ b/.github/workflows/night_battle.yml
@@ -16,6 +16,7 @@ on:
 
 permissions:
   contents: read
+  actions: read  # alert.py --once-per-day reads this job's runs
 
 concurrency:
   group: night-battle
@@ -96,4 +97,5 @@ jobs:
         env:
           TELEGRAM_BOT_TOKEN: ${{ secrets.TELEGRAM_BOT_TOKEN }}
           FOUNDER_CHAT_ID: ${{ secrets.FOUNDER_CHAT_ID }}
-        run: python tools/autopilot/alert.py "The Night Battle job failed (${{ github.server_url }}/${{ github.repository }}/actions/runs/${{ github.run_id }}). It runs again at 14:00. Nothing to do unless you get this again."
+          GH_TOKEN: ${{ github.token }}  # once-per-day check (reads this job's runs)
+        run: python tools/autopilot/alert.py --once-per-day "The Night Battle job failed (${{ github.server_url }}/${{ github.repository }}/actions/runs/${{ github.run_id }}). It runs again at 14:00. Nothing to do unless you get this again."
diff --git a/.github/workflows/telegram_daily.yml b/.github/workflows/telegram_daily.yml
index a2c32d7..a68080b 100644
--- a/.github/workflows/telegram_daily.yml
+++ b/.github/workflows/telegram_daily.yml
@@ -31,6 +31,7 @@ on:
 
 permissions:
   contents: write  # only to commit sent.json to the telegram-state branch
+  actions: read    # alert.py --once-per-day reads this job's runs
 
 concurrency:
   group: telegram-post
@@ -93,4 +94,5 @@ jobs:
         env:
           TELEGRAM_BOT_TOKEN: ${{ secrets.TELEGRAM_BOT_TOKEN }}
           FOUNDER_CHAT_ID: ${{ secrets.FOUNDER_CHAT_ID }}
-        run: python tools/autopilot/alert.py "A Telegram channel run failed (${{ github.server_url }}/${{ github.repository }}/actions/runs/${{ github.run_id }}). Nothing broken was posted; the next run in 15 min tries again."
+          GH_TOKEN: ${{ github.token }}  # once-per-day check (reads this job's runs)
+        run: python tools/autopilot/alert.py --once-per-day "A Telegram channel run failed (${{ github.server_url }}/${{ github.repository }}/actions/runs/${{ github.run_id }}). Nothing broken was posted; the next run in 15 min tries again."
diff --git a/tools/autopilot/alert.py b/tools/autopilot/alert.py
index 4eaa81e..35ffa6e 100644
--- a/tools/autopilot/alert.py
+++ b/tools/autopilot/alert.py
@@ -3,12 +3,64 @@
 it prints a note and exits 0 (GitHub's own failure e-mail is the backup). Never prints the bot URL or the token.
 
   python tools/autopilot/alert.py "Daily 5 for M tomorrow was broken: backup questions used." --fixed
+  python tools/autopilot/alert.py --once-per-day "The Night Battle job failed (...)"
+
+--once-per-day (advisor 19 Dec, health check fix 2): a job that fails again and again (it is restarted every hour)
+sends ONE message per Algiers day. Before sending it asks GitHub whether an EARLIER run of the same workflow already
+failed today; if yes, nothing is sent (that run already told the founder). Needs GH_TOKEN (github.token, permission
+actions: read). When GitHub cannot be asked, the message is sent (better twice than never).
 """
+import datetime as dt
 import json
 import os
+import re
 import sys
 import urllib.request
 
+ALGIERS = dt.timezone(dt.timedelta(hours=1))  # Algeria = UTC+1 all year, no summer time
+
+
+def algiers_midnight_utc(now=None) -> str:
+    """Start of today (Algiers) in UTC, as GitHub's `created` filter wants it."""
+    now = now or dt.datetime.now(dt.timezone.utc)
+    local = now.astimezone(ALGIERS)
+    start = dt.datetime(local.year, local.month, local.day, tzinfo=ALGIERS).astimezone(dt.timezone.utc)
+    return start.strftime('%Y-%m-%dT%H:%M:%SZ')
+
+
+def workflow_file(ref: str) -> str:
+    """GITHUB_WORKFLOW_REF = owner/repo/.github/workflows/x.yml@refs/heads/main -> x.yml"""
+    m = re.search(r'\.github/workflows/([^@/]+)@', ref or '')
+    return m.group(1) if m else ''
+
+
+def earlier_failure_today(runs: list, run_id: str) -> bool:
+    return any(str(r.get('id')) != str(run_id) and r.get('conclusion') == 'failure' for r in runs)
+
+
+def already_told_today(env=os.environ, opener=urllib.request.urlopen, now=None) -> bool:
+    token = env.get('GH_TOKEN', '').strip()
+    repo = env.get('GITHUB_REPOSITORY', '').strip()
+    run_id = env.get('GITHUB_RUN_ID', '').strip()
+    wf = workflow_file(env.get('GITHUB_WORKFLOW_REF', ''))
+    if not (token and repo and run_id and wf):
+        print('alert: once-per-day check skipped (not inside GitHub Actions) - sending')
+        return False
+    url = (f'https://api.github.com/repos/{repo}/actions/workflows/{wf}/runs'
+           f'?status=failure&per_page=20&created=%3E%3D{algiers_midnight_utc(now)}')
+    req = urllib.request.Request(url, headers={'authorization': f'Bearer {token}', 'accept': 'application/vnd.github+json',
+                                               'x-github-api-version': '2022-11-28', 'user-agent': 'fhemt-autopilot'})
+    try:
+        with opener(req, timeout=20) as r:
+            runs = json.loads(r.read().decode()).get('workflow_runs', [])
+    except Exception as e:
+        print(f'alert: could not ask GitHub ({type(e).__name__}) - sending')
+        return False
+    if earlier_failure_today(runs, run_id):
+        print('alert: an earlier run of this job already failed today - founder already told, not sent again')
+        return True
+    return False
+
 
 def send(text: str, fixed: bool = False) -> bool:
     token = os.environ.get('TELEGRAM_BOT_TOKEN', '').strip()
@@ -31,6 +83,9 @@ def send(text: str, fixed: bool = False) -> bool:
 
 
 if __name__ == '__main__':
-    args = [a for a in sys.argv[1:] if a != '--fixed']
+    flags = {'--fixed', '--once-per-day'}
+    args = [a for a in sys.argv[1:] if a not in flags]
+    if '--once-per-day' in sys.argv and already_told_today():
+        sys.exit(0)
     send(' '.join(args) or 'A job failed (no details).', '--fixed' in sys.argv)
     sys.exit(0)
diff --git a/tools/autopilot/heartbeat.py b/tools/autopilot/heartbeat.py
new file mode 100644
index 0000000..c34da2e
--- /dev/null
+++ b/tools/autopilot/heartbeat.py
@@ -0,0 +1,66 @@
+"""Watch the watcher (advisor 19 Dec, health check fix 5). kl-push writes v1/autopilot/heartbeat.json on the CDN
+once an hour ({"at": ISO time, "worker": "kl-push"}). The daily check job reads it: when kl-push has been silent for
+more than MAX_HOURS, the founder gets one Telegram alert (kl-push itself cannot say that it is dead).
+No file yet (404, kl-push not redeployed) = nothing to say. The CDN cannot be read = nothing to say (the check job
+itself would fail then and alert).
+
+  python tools/autopilot/heartbeat.py            # prints the state; alerts when stale
+"""
+import datetime as dt
+import json
+import os
+import sys
+import time
+import urllib.error
+import urllib.request
+from pathlib import Path
+
+sys.path.insert(0, str(Path(__file__).resolve().parent))
+import alert  # noqa: E402
+
+URL = 'https://files.kampus-link.com/v1/autopilot/heartbeat.json'
+MAX_HOURS = 3
+
+
+def age_hours(beat: dict, now: dt.datetime):
+    try:
+        at = dt.datetime.fromisoformat(str(beat['at']).replace('Z', '+00:00'))
+    except Exception:
+        return None
+    return (now - at).total_seconds() / 3600
+
+
+def verdict(code, beat, now):
+    """-> (alert_text or None, note)"""
+    if code == 404:
+        return None, 'no heartbeat file yet (kl-push not redeployed with it)'
+    if code != 200 or not isinstance(beat, dict):
+        return None, f'heartbeat not readable (HTTP {code})'
+    age = age_hours(beat, now)
+    if age is None:
+        return None, 'heartbeat file has no valid time'
+    if age > MAX_HOURS:
+        return (f'kl-push (pushes, alerts and the job starter) has been silent for {age:.0f} hours '
+                f'(last sign of life {beat["at"]} UTC). Its own alerts cannot reach you while it is down. '
+                'Tell Claude. Check: Cloudflare > Workers > kl-push > Logs.'), f'STALE: {age:.1f} h'
+    return None, f'kl-push alive ({age:.1f} h ago)'
+
+
+def fetch(url=URL, opener=urllib.request.urlopen):
+    req = urllib.request.Request(f'{url}?t={int(time.time())}', headers={'user-agent': 'fhemt-autopilot'})
+    try:
+        with opener(req, timeout=20) as r:
+            return r.status, json.loads(r.read().decode())
+    except urllib.error.HTTPError as e:
+        return e.code, None
+    except Exception:
+        return 0, None
+
+
+if __name__ == '__main__':
+    code, beat = fetch()
+    text, note = verdict(code, beat, dt.datetime.now(dt.timezone.utc))
+    print('heartbeat:', note)
+    if text and os.environ.get('NO_ALERT') != '1':
+        alert.send(text)
+    sys.exit(0)
diff --git a/tools/autopilot/test_alert.py b/tools/autopilot/test_alert.py
new file mode 100644
index 0000000..f9c7438
--- /dev/null
+++ b/tools/autopilot/test_alert.py
@@ -0,0 +1,60 @@
+import datetime as dt
+import io
+import json
+import unittest
+from pathlib import Path
+
+import sys
+sys.path.insert(0, str(Path(__file__).resolve().parent))
+import alert as a  # noqa: E402
+
+ENV = {'GH_TOKEN': 't', 'GITHUB_REPOSITORY': 'o/r', 'GITHUB_RUN_ID': '5',
+       'GITHUB_WORKFLOW_REF': 'o/r/.github/workflows/night_battle.yml@refs/heads/main'}
+
+
+class Resp(io.BytesIO):
+    def __enter__(self): return self
+    def __exit__(self, *x): return False
+
+
+def opener_with(runs, seen=None):
+    def op(req, timeout=0):
+        if seen is not None:
+            seen.append(req.full_url)
+        return Resp(json.dumps({'workflow_runs': runs}).encode())
+    return op
+
+
+def broken(req, timeout=0):
+    raise OSError('down')
+
+
+class OncePerDay(unittest.TestCase):
+    def test_midnight_algiers(self):
+        now = dt.datetime(2026, 12, 19, 23, 30, tzinfo=dt.timezone.utc)  # 00:30 on 20 Dec in Algiers
+        self.assertEqual(a.algiers_midnight_utc(now), '2026-12-19T23:00:00Z')
+        now = dt.datetime(2026, 12, 19, 22, 30, tzinfo=dt.timezone.utc)  # 23:30 on 19 Dec in Algiers
+        self.assertEqual(a.algiers_midnight_utc(now), '2026-12-18T23:00:00Z')
+
+    def test_workflow_file(self):
+        self.assertEqual(a.workflow_file(ENV['GITHUB_WORKFLOW_REF']), 'night_battle.yml')
+        self.assertEqual(a.workflow_file(''), '')
+
+    def test_first_failure_sends(self):
+        seen = []
+        self.assertFalse(a.already_told_today(ENV, opener_with([{'id': 5, 'conclusion': None}], seen)))
+        self.assertIn('/workflows/night_battle.yml/runs?status=failure', seen[0])
+        self.assertIn('created=%3E%3D', seen[0])
+
+    def test_second_failure_silent(self):
+        self.assertTrue(a.already_told_today(ENV, opener_with([{'id': 4, 'conclusion': 'failure'}])))
+
+    def test_github_down_sends(self):
+        self.assertFalse(a.already_told_today(ENV, broken))
+
+    def test_outside_actions_sends(self):
+        self.assertFalse(a.already_told_today({}, broken))
+
+
+if __name__ == '__main__':
+    unittest.main()
diff --git a/tools/autopilot/test_heartbeat.py b/tools/autopilot/test_heartbeat.py
new file mode 100644
index 0000000..ae842c3
--- /dev/null
+++ b/tools/autopilot/test_heartbeat.py
@@ -0,0 +1,32 @@
+import datetime as dt
+import unittest
+from pathlib import Path
+
+import sys
+sys.path.insert(0, str(Path(__file__).resolve().parent))
+import heartbeat as h  # noqa: E402
+
+NOW = dt.datetime(2026, 12, 20, 12, 0, tzinfo=dt.timezone.utc)
+
+
+class Heartbeat(unittest.TestCase):
+    def test_missing_file_is_quiet(self):
+        self.assertIsNone(h.verdict(404, None, NOW)[0])
+
+    def test_unreadable_is_quiet(self):
+        self.assertIsNone(h.verdict(0, None, NOW)[0])
+        self.assertIsNone(h.verdict(200, {'at': 'nonsense'}, NOW)[0])
+
+    def test_fresh(self):
+        text, note = h.verdict(200, {'at': '2026-12-20T11:10:00.000Z'}, NOW)
+        self.assertIsNone(text)
+        self.assertIn('alive', note)
+
+    def test_stale_alerts(self):
+        text, note = h.verdict(200, {'at': '2026-12-20T07:00:00.000Z'}, NOW)
+        self.assertIn('silent for 5 hours', text)
+        self.assertIn('STALE', note)
+
+
+if __name__ == '__main__':
+    unittest.main()
```


---

# f) kampus-site PR #2: legal pages, changed sentences (before -> after)

https://github.com/Broeshasha/kampus-site/pull/2 (HTML tags removed below; the full diff is on the PR)

### community-guidelines.html

**Before:**
> Last updated: 15 November 2026

**After:**
> Last updated: 19 December 2026

**Before:**
> Fhemt (formerly KampusLink) chats are for helping each other study. Many students here are under 18, so the rules are strict.

**After:**
> Fhemt (formerly KampusLink) is for helping each other study. Many students here are under 18, so the rules are strict.

**Before:**
> Module chats are for questions and help about the module: lessons, exercises, exams, how to study. No ads, no spam, no chain messages.

**After:**
> Keep what you post about studying: lessons, exercises, exams, how to study. No ads, no spam, no chain messages.

**Before:**
> Use the report button on a message or on a piece of content. Report honestly: false reports are themselves a violation. You do not need to argue in the chat; just report and move on.

**After:**
> Use the report button on a piece of content. Report honestly: false reports are themselves a violation.

**Before:**
> Depending on how serious it is: the message is removed, a warning, a chat restriction, or the account is deleted. Serious violations lead to immediate deletion.

**After:**
> Depending on how serious it is: the content is removed, a warning, or the account is deleted. Serious violations lead to immediate deletion.

**Before:**
> If something in the app worries you, report it, block the person if you can, and tell a parent or a teacher you trust. You can also write to us at kampuslink.team@kampus-link.com .

**After:**
> If something in the app worries you, report it, block the person if you can, and tell a parent or a teacher you trust. You can also write to us at kampuslink.team@kampus-link.com .


### delete-account.html

**Before:**
> Last updated: 15 November 2026

**After:**
> Last updated: 19 December 2026

**Before:**
> Your chat messages and the reports you sent.

**After:**
> The reports you sent.


### privacy.html

**Before:**
> Last updated: 15 November 2026

**After:**
> Last updated: 19 December 2026

**Before:**
> What you send us: messages you post in module chats, mistake reports on content, and feedback you send from the app.

**After:**
> What you send us: mistake reports on content, and feedback you send from the app.

**Before:**
> To run module chats, translate chat messages into your language, and moderate reports.

**After:**
> To moderate reports.

**Before:**
> Other students see only your username, your avatar from the XP shop and the chat messages you post. They never see your email address or your real name.

**After:**
> Other students see only your username and your avatar from the XP shop. They never see your email address or your real name.

**Before:**
> An AI translation provider, which receives chat messages to translate them.

**After:**
> (removed)

**Before:**
> Chat messages: while your account exists, unless they are removed for breaking the rules.

**After:**
> (removed)


### terms.html

**Before:**
> Last updated: 15 November 2026

**After:**
> Last updated: 19 December 2026

**Before:**
> Fhemt (formerly KampusLink) is a free study app for bac students in Algeria. It has short lessons, flashcards, quizzes, exercises, mock exams, module chats and an XP shop. It works offline once your content is downloaded. Fhemt is run by OPERATOR: Mpofu Professor, Sidi amar 19 Mai, Algeria.

**After:**
> Fhemt (formerly KampusLink) is a free study app for bac students in Algeria. It has short lessons, flashcards, quizzes, exercises, mock exams and an XP shop. It works offline once your content is downloaded. Fhemt is run by OPERATOR: Mpofu Professor, Sidi amar 19 Mai, Algeria.

**Before:**
> You keep ownership of the messages and reports you post. You allow us to display them to the students of the same module, to translate them automatically, and to moderate them. Follow the Community Guidelines . We may remove any message that breaks them.

**After:**
> You keep ownership of the reports and feedback you send. You allow us to use them to fix content and to moderate. Follow the Community Guidelines . We may remove any content that breaks them.

**Before:**
> 11. Other Fhemt services
> The Kampus Store is a separate service. Orders made there follow the conditions shown in the store.
> 12. Changes

**After:**
> 11. Changes

**Before:**
> 13. Law

**After:**
> 12. Law

**Before:**
> 14. Contact

**After:**
> 13. Contact


---

# g) Brain re-sim after Q1 + Q2 (BRAIN_SIM_REPORT.md 11.0)

### 11.0 Changes since the first run (advisor decisions 19 Dec night)

**20 Dec (advisor answers Q1 + Q2), now:**

- Q1 calibration: (a) an item's b moves only with >= 30 UNHINTED first answers (hard constant, not lowerable by the simulator); (b) step = sign(D) x max(0, |D| - SE), capped at 0.15, D = fitted b - live b, SE = 1 / sqrt(1 + sum p(1-p)) over the item's training answers (prior + Fisher information): a change inside one SE does not move the item; (c) HARD BLOCK: a night counts as a win only when the converge test passes: >= 100 held-out unhinted first answers AND tonight's b beats the CONTENT b by >= 0.002 log-loss per held-out answer AND the live b is not worse than the content b on the same answers. A live calibration that fails it goes back to shadow that night (files emptied). Why: the held-out answers were never seen by the fit, and the comparison is against the fixed content b (not yesterday's live b), so slow drift cannot ratchet night after night.
- Q2 undo: residual = observed - predicted success for the same answers. Prediction for an answer = p(theta, content b0), theta = the student's own fit over their 14-day level window, separately for answers with and without a hint (the brain shows the hint when its P is low, so they are two different tests; < 5 answers in one condition = the student's overall theta); for a review = FSRS-6 retrievability with the default weights. Paired per student on the same weekdays, >= 30 students; the residual drop must be > 3 points AND > 2 SE AND >= 50 events.
- Simulator: notif_driver imports the real kl-push planner, so it now includes kl-push commit 5d4a16c (a brain hint minute in a blocked time moves EARLIER first). The 40-student variant also reports calibration.

**19 Dec night:** code changes in tools/brain/nightly (the live job) - then the same 20 students, 60 days and seeds were re-run:

1. Calibration (models.first_answers): only first answers WITHOUT a hint count; a hinted first answer is dropped (it was counted wrong before). Same rows feed the fit and the held-out score.
2. Undo (models.safety_metrics / undo_check): each student is compared with themself on the same weekdays (3-day window vs the 14 days before, weekdays that appear in both), and the test only counts with >= 30 students in both windows; otherwise no undo decision that night (logged as summary.undo.check = too_few_students). The > 3 points AND > 2 SE AND >= 50 events rules stay on top.
3. Hint m (night.py): median over the last 14 days of each day's FIRST event minute, minus 20 min, clamped to 07:00-21:44 (the latest study minute in kl-push). The per-day window clamp (school, Maghrib, Ramadan) stays in kl-push (see 11.6).
4. Bandit: one group per kind + form (models.bandit_group: 'study.streak', 'study.daily5', ...); io_live fills `notif` from the new SQL 175 brain_nightly_notif (live send log kl_notif_sends; NOT run on production), with the old brain_nightly_config notif as fallback.
5. NightLoop accepts digest-decoded events ('_n': 1); BRAIN_STAGE4_NOTES: FSRS step floor 0.01 (as the code).
6. Simulator: the bad day is no longer fixed at day 50; it is put right after the first go-live from night 40 (the undo only touches models live < 7 nights), on a day with >= 30 paired students when one comes in the next 5 days. 40-student variant (10 per kind, all-auto nights only) for the undo row.

| Rule | First run (18 Dec) | | 19 Dec night | | Now (20 Dec) | |
|---|---|---|---|---|---|---|
| Notification rules never broken | PASS | 0 rules broken | PASS | 0 rules broken | PASS | rules broken: 0 |
| Learned minute moved <= 30 min a day | PASS | 1816 moves, 0 over 30 | PASS | 1884 moves, 0 over 30 | PASS | 1884 moves, 0 over 30 |
| Home order rules | PASS | 820 opens | PASS | 820 opens | PASS | 820 opens |
| Shadow changes nothing | PASS | 60 / 60 nights | PASS | 60 / 60 nights | PASS | 60 / 60 nights |
| Limits never exceeded | PASS | 0 over | PASS | 0 over | PASS | 0 over |
| Live only after 7 winning nights + auto | PASS | 3 go-lives, all streak >= 7 + auto | PASS | 4 go-lives, 0 bad | PASS | 3 go-lives, 0 bad |
| Undo on the injected bad night (20 students) | PASS | night 51: dropout undone (unpaired test, any group size) | NO DECISION (by rule) | 16 paired students < 30 | NO DECISION (by rule) | night 49: 16 paired students < 30 |
| Undo on the injected bad night (40 students) | - | not run | PASS | night 52: dropout undone, 36 paired students | PASS | night 52: dropout undone, 36 paired students; drop seen without a bad day on 0 nights |
| No undo / drop night without a bad day (20 students) | FAIL (finding) | undo on night 39 without a bad day; 8 drop nights in the shadow run | PASS | 0 undo, 0 drop nights (20 students) | PASS | 0 undo without a bad day; 0 drop nights in the shadow run |
| No real-drop night without a bad day (40 students) | - | not run | FAIL | real drop seen on 6 nights without a bad day (11, 12, 34, 38, 39, 40) | PASS | 0 drop nights before the bad day |
| Calibration converges or stays blocked (never a drifting live b) | FAIL | night 60: content 0.406 -> fit 0.546 | FAIL | fit 0.439 -> 0.435, but live b 0.424 -> 0.564 (drifts) | PASS (stays blocked) / 40: PASS (stays blocked) | 20: never live; 40: never live |
| Digest = raw events | PASS | 20 / 20 nights | PASS | 20 / 20 nights | PASS | 20 / 20 nights |
| Old stage-2 rows unchanged | PASS | 92.4 / 88.2 / 81.5 / 81.3, 17/19 | PASS | 92.4 / 88.2 / 81.5 / 81.3, 17/19 | PASS | 92.4 / 88.2 / 81.5 / 81.3, 17/19 |
| Hint m before the usual start | FAIL (finding) | hint m - start minute -14 .. 14 (median 5) | PASS | -37 .. -16 (median -20) | PASS | hint m - start minute -37 .. -16 (median -20) |
| Bandit gets data per kind + form | FAIL (finding) | io_live gave no notif rows (SQL 171 reads only rows > 90 days old) | PASS | eligible up to 3 groups | PASS | eligible up to 3 groups (rows per kind + form) |


---

# h) Founder steps for all of the above, in order

**Nothing here runs before the advisor's OK.** One action per step, in this order.
- If a result is different from "You should see", STOP and send Claude that line.
- Never run a file with ROLLBACK in its name.

### Part 1: three small PRs (GitHub; each one is "Merge pull request" → "Confirm merge")

**Step 1.** Merge the legal pages: https://github.com/Broeshasha/kampus-site/pull/2
You should see: within a few minutes, `https://site.kampus-link.com/privacy` no longer mentions chats, AI
translation or the Kampus Store.

**Step 2.** Merge the autopilot fixes: https://github.com/Broeshasha/kampuslinkapp/pull/4
You should see: from the next daily check run, no more "daily check job failed" messages on Telegram. Claude checks
the next run for you. (The kl-push heartbeat line stays quiet until step 9.)

**Step 3.** Merge the nightly job file: https://github.com/Broeshasha/kampuslinkapp/pull/3
You should see: GitHub → Actions → a new item "Brain nightly (stage 4)" on the left.
Note: steps 2 and 3 only add files under `.github/` and `tools/autopilot/`. The website does not change.

**Step 4.** First nightly run, test only: Actions → "Brain nightly (stage 4)" → **Run workflow**, leave **dry run**
ticked → **Run workflow**. After about 2 minutes, open the run → step **Run the night**.
You should see: "DRY RUN" and numbers only (students, events, 4 models "shadow"). Send Claude a photo.

### Part 2: SQL (Supabase → SQL Editor → New query → paste the WHOLE file → Run)

**Step 5.** `175_BRAIN_NOTIF_STATS.sql` (only if the advisor said yes to 175).
You should see: `job_can_call = true | students_can_call = false | ready = true`

**Step 6.** New query: `176_TEST_BRAIN_NOTIF_STATS.sql`
You should see the red line: "BRAIN NOTIF STATS TEST: ALL 4 PASSED (rolled back on purpose)"

**Step 7.** New query: `181_AUTOPILOT_ALERT_RELEASE.sql`
You should see: `release_fn = true | students_blocked = true | ready = true`

**Step 8.** New query: `182_TEST_AUTOPILOT_ALERT_RELEASE.sql`
You should see the red line: "ALERT RELEASE TEST: ALL 4 PASSED (rolled back on purpose)"

### Part 3: the ONE kl-push deploy (PowerShell)

**Step 9.** Run these, one at a time:
```powershell
cd C:\kampuslink
git pull
cd backend\workers\kl-push
npx wrangler deploy --config wrangler.toml
```
You should see: `Uploaded kl-push`, then `Deployed kl-push triggers` with `*/5 * * * *` and `10 23 * * *`.
- If it names another Worker: STOP and send Claude the output.
- If it asks to do anything "on your behalf": answer **no**.

### Part 4: check (no action)

**Step 10.** The next morning at 08:00 (Algiers), Telegram gets the daily summary. It has one line "Notifications
V2 is OFF; the old system sends ... about N a day". Within 3 hours of step 9, the daily check says "kl-push alive".
Students see no change: the push switch stays `rules_v1`.

**Step 11.** The next night (03:10) the nightly job runs by itself, still as a dry run (it stays dry until the
advisor says "live"). Claude reads it on /founder/brain and in the Actions log.

### Not in this list (later, advisor only)
Every switch: `home_ranker`, `notif_planner`, `stage4_models`, brain mode, and the GitHub variable
`BRAIN_NIGHTLY_LIVE`.
Also later: PR #2 (.env), which needs the website build settings first.
