# Advisor, 20 Dec evening: Notifications V2 ON (157/158) + privacy text

From the lead engineer (Claude). Founder decision 20 Dec: notifications V2 goes ON now, no shadow day.
Nothing is run yet. Part A = 157/158 re-check + full text. Part B = the privacy text. The production switch list is a
separate file: docs/claude/PRODUCTION_SWITCHES.md.

---

## A. Notifications V2 ON

### A1. Re-check of 157/158 against today (kl-push b7a9b5bd, database after SQL 175/176 + 181/182)

| Check | Result |
|---|---|
| 157/158 text | unchanged since ba12c0f (16 Dec). Local Postgres then: 158 = 5/5 |
| Functions 157 guards by md5 (push_batch, _push_batch_at, register_push_token, _push_quiet_reason) | no SQL since 157 replaces any of them (160-182 only add brain_*, autopilot_alert_release). If production differs, 157 STOPS and changes nothing |
| 151/153/155 live | founder ran 151/152 and 153-156 on 16 Dec (all OK); 157 checks it again (STOP if not) |
| kl-push b7a9b5bd, mode "on" | reads app_config notif_v2.mode every 5-min run; "on" = V2 sends and push_batch is NOT called (worker.js); the commits since 157 (a409fa2, 2b14131, 8bcc747, 9611e00, 5d4a16c) do not change that. notif_planner = rules_v1 (brain off for push) |
| 08:00 summary | with mode on: same text as before, no "V2 is OFF" line (modeLine returns nothing for "on") |
| Changes needed | **none**. Only the comment "after ONE shadow day" in 157 no longer matches the founder's decision |

What changes for students when 157 runs:
- New app (+17/+18/+19, `notif_v` = 3 tokens): all V2 pushes (study, streak, Night Battle nb_before + nb_start, ...),
  with quiet hours, the daily budget and the founder's limits from 153/155.
- **Play 1.4.0 (production, `notif_v` null): ONLY the study "comeback" push** on ladder days, now sent by V2 in the
  old format, as designed (NOTIF_V2_DESIGN.md point 8: the same simple push they get today). Their own on-phone
  reminder (local) is not affected.
- The SQL 129 Night Battle server reminder is switched off in the same transaction (no double NB push).
- The first V2 plan for today is made at the next 5-min run (from 06:30 on; minutes already gone are not sent;
  quiet hours stop late sends).

### A2. Emergency OFF (founder keeps it ready): ONE line

```sql
update public.app_config set value = value || '{"mode": "off"}'::jsonb, updated_at = now() where key = 'notif_v2'; update public.app_config set value = (case when jsonb_typeof(value) = 'object' then value else '{}'::jsonb end) || '{"enabled": true}'::jsonb, updated_at = now() where key = 'nb_server_reminder';
```

- Effect within 5 minutes (next kl-push run): V2 stops sending; push_batch (the old system) sends again.
- **Night Battle:** the old SQL 129 NB push comes back ONLY because of the second statement. If only
  `mode = off` is run, the old system sends again but with NO Night Battle server reminder (157 left it off).
  That is why the one line has both. (It is the same as 157_ROLLBACK_NOTIF_V2_ON.sql.)
- Pushes already handed to Google cannot be pulled back. Nothing is deleted.

### A3. After 157: what Claude checks (founder asked)
- `wrangler tail kl-push` (Claude is logged in) for 2-3 runs: `kl-push v2` log line = mode on, plan counts by kind,
  due/sent/failed/held; no `error` steps; no push_batch call.
- Tomorrow 08:00 summary (Telegram): "Notifications - Yesterday: N sent, N failed, N opened, N studied within 2 h;
  tokens: N new-app / N old-app; paused kinds: none". Yesterday = 20 Dec = mostly old system, so V2 numbers are small;
  the first full V2 day is in the 22 Dec summary.
- Watch: failed > 10 % of sent, any "paused kind", dead-token spike alert, a student with more than the daily budget.

### A4. 157_NOTIF_V2_ON.sql (full text)

```sql
-- 157_NOTIF_V2_ON.sql  (Notifications V2 ON; NOTIF_V2_DECISIONS.md "Proof before ON") - run ONLY with the founder's
-- yes, after: kl-push v2 deployed with mode off, ONE shadow day, the lead's check of the plan log, the phone proof.
--
-- In ONE transaction:
--   1) app_config notif_v2 mode = 'on'  -> kl-push v2 sends; it stops calling the old push_batch path.
--   2) app_config nb_server_reminder enabled = false -> the SQL 129 Night Battle reminder stops, so a student never
--      gets two Night Battle pushes (V2 sends nb_before + nb_start instead).
-- Nothing else changes; the old functions stay as they are (rollback = 157_ROLLBACK, the old path sends again).
-- STOPS (changes nothing) if push_batch / _push_batch_at are not the 129 texts or 151 / 153 / 155 did not run.
-- Test: 158_TEST_NOTIF_V2_ON.sql. Expected result: mode = on | nb_server_reminder_off = true | ready = true
--
-- Runbook one-liner for the SHADOW day (plan + log, sends nothing; the old system keeps sending), founder yes first:
--   update public.app_config set value = value || '{"mode": "shadow"}'::jsonb, updated_at = now() where key = 'notif_v2';
-- and back to off:
--   update public.app_config set value = value || '{"mode": "off"}'::jsonb, updated_at = now() where key = 'notif_v2';

begin;

do $chk$
declare h text; f text; want text;
begin
  for f, want in select * from (values
      ('push_batch',          '261dba98b9d2e6957ddfa6529c7b649a'),
      ('_push_batch_at',      '4b76802e5a94f993906583a2a0975ad4'),
      ('register_push_token', 'ee2d74da3aa5f254820707b94fe2881e'),
      ('_push_quiet_reason',  '71c1cac8eea7c35f3e4bd2aa7865310b')) v(a, b)
  loop
    select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname = f;
    if h is distinct from want then
      raise exception 'STOP: % changed (md5 %), send this line to Claude. Nothing changed.', f, h;
    end if;
  end loop;
  if (select value ->> 'mode' from public.app_config where key = 'notif_v2') is null
     or to_regprocedure('public.notif_due(timestamptz, jsonb)') is null
     or to_regprocedure('public.notif_admin_whoami()') is null
     or not has_function_privilege('authenticated', 'public.register_push_token_v2(text, text, smallint, integer, text, boolean, text[])', 'execute')
     or (exists (select 1 from pg_roles where rolname = 'service_role')
         and not has_function_privilege('service_role', 'public.notif_due(timestamptz, jsonb)', 'execute')) then
    raise exception 'STOP: 151, 153 and 155 must be live first, send this line to Claude. Nothing changed.';
  end if;
  if not exists (select 1 from public.app_config where key = 'nb_server_reminder') then
    raise exception 'STOP: app_config nb_server_reminder (SQL 129) missing, send this line to Claude. Nothing changed.';
  end if;
end $chk$;

update public.app_config set value = value || '{"mode": "on"}'::jsonb, updated_at = now() where key = 'notif_v2';
update public.app_config set value = (case when jsonb_typeof(value) = 'object' then value else '{}'::jsonb end)
       || '{"enabled": false}'::jsonb, updated_at = now() where key = 'nb_server_reminder';

commit;

select (select value ->> 'mode' from public.app_config where key = 'notif_v2') as mode,
  (select value -> 'enabled' from public.app_config where key = 'nb_server_reminder') = 'false'::jsonb as nb_server_reminder_off,
  (select value ->> 'mode' from public.app_config where key = 'notif_v2') = 'on'
    and public._nb_server_cfg((now() at time zone 'Africa/Algiers')::date) is null as ready;
```

### A5. 158_TEST_NOTIF_V2_ON.sql (full text)

```sql
-- 158_TEST_NOTIF_V2_ON.sql - run AFTER 157 (any time). Changes nothing: it ends with an error on purpose.
-- Expected last line: "NOTIF V2 ON TEST: ALL 5 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; r jsonb; u uuid; d date := (now() at time zone 'Africa/Algiers')::date + 1;
begin
  -- T1: V2 is on
  if (select value ->> 'mode' from public.app_config where key = 'notif_v2') is distinct from 'on' then
    raise exception 'NOTIF V2 ON TEST T1 FAILED: mode is not on'; end if;
  v_ok := v_ok + 1;

  -- T2: the SQL 129 Night Battle server reminder is off: no game night for it, so the old path sends no NB push
  if (select value -> 'enabled' from public.app_config where key = 'nb_server_reminder') is distinct from 'false'::jsonb
     or public._nb_server_cfg('2026-12-14') is not null or public._nb_server_cfg(d) is not null then
    raise exception 'NOTIF V2 ON TEST T2 FAILED: NB server reminder still on'; end if;
  v_ok := v_ok + 1;

  -- T3: the old path is intact (rollback = it sends again): push_batch / _push_batch_at / register_push_token unchanged
  if (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'push_batch') <> '261dba98b9d2e6957ddfa6529c7b649a'
     or (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = '_push_batch_at') <> '4b76802e5a94f993906583a2a0975ad4'
     or (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'register_push_token') <> 'ee2d74da3aa5f254820707b94fe2881e' then
    raise exception 'NOTIF V2 ON TEST T3 FAILED: an old function changed'; end if;
  v_ok := v_ok + 1;

  -- T4: the engine accepts a plan now (mode on), and still refuses a quiet minute (23:40)
  select p.id into u from public.profiles p order by p.id limit 1;
  insert into public.push_tokens (token, user_id, platform, updated_at, notif_v, notif_perm)
  values ('zz-test-158-v3-aaaaaaaaaaaaaaa', u, 'android', now(), 3, true) on conflict (token) do nothing;
  r := public.notif_plan_commit(d, 'rules_v1', jsonb_build_array(jsonb_build_object('u', u, 'kind', 'study', 'form', 'regular', 'minute', 23 * 60 + 40)));
  if r ->> 'mode' <> 'on' or (r -> 'reasons' ->> 'quiet')::int is distinct from 1 then
    raise exception 'NOTIF V2 ON TEST T4 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T5: the Worker functions are callable by the service key only, the app ones by students
  if exists (select 1 from pg_roles where rolname = 'service_role')
     and not has_function_privilege('service_role', 'public.notif_due(timestamptz, jsonb)', 'execute') then
    raise exception 'NOTIF V2 ON TEST T5 FAILED: Worker cannot call notif_due'; end if;
  if has_function_privilege('authenticated', 'public.notif_due(timestamptz, jsonb)', 'execute')
     or not has_function_privilege('authenticated', 'public.set_notif_prefs(jsonb)', 'execute') then
    raise exception 'NOTIF V2 ON TEST T5 FAILED: grants'; end if;
  v_ok := v_ok + 1;

  raise exception 'NOTIF V2 ON TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
```

### A6. 157_ROLLBACK_NOTIF_V2_ON.sql (full text, = the emergency line)

```sql
-- 157_ROLLBACK_NOTIF_V2_ON.sql - the "notifications V2 OFF" switch (runbook). In ONE transaction:
-- notif_v2 mode = off (kl-push goes back to the old push_batch path) AND the SQL 129 Night Battle server reminder
-- back on. Nothing deleted. Safe to run twice. Expected result: mode = off | nb_server_reminder_on = true
begin;
update public.app_config set value = value || '{"mode": "off"}'::jsonb, updated_at = now() where key = 'notif_v2';
update public.app_config set value = (case when jsonb_typeof(value) = 'object' then value else '{}'::jsonb end)
       || '{"enabled": true}'::jsonb, updated_at = now() where key = 'nb_server_reminder';
commit;
select (select value ->> 'mode' from public.app_config where key = 'notif_v2') as mode,
  (select value -> 'enabled' from public.app_config where key = 'nb_server_reminder') = 'true'::jsonb as nb_server_reminder_on;
```

---

## B. Privacy page: "Learning activity"

Advisor 20 Dec item 4: needed before PRODUCTION (testers are fine without it). "Send me the text first."
No PR yet. After the advisor's OK: one small PR to kampus-site (privacy page, English; FR/AR pages if they exist:
NEEDS NATIVE CHECK).

## Where it goes

Section 2 "What we collect", right after "Your study activity". One line in section 7 "How long we keep data".

## Text (English)

**Learning activity (to personalise your studying):** when you study, the app records what you do with each
question and lesson: your answer and whether it was right, how long you took, whether you used a hint, which
lessons you opened, the videos you watched, and your study plan for the day. We use this only to choose what you
should study next, when to review, and when to remind you. It is linked to an anonymous ID, not to your name or
email. The detailed records are deleted after 60 days; only the summary the app needs (for example "this skill is
solid") is kept while your account exists. We never sell it and never use it for ads. You can turn study
reminders off, or choose when they come, in the app's notification settings.

Section 7, new line:

- Detailed learning-activity records: 60 days. Then only the summary of your progress is kept.

## Facts behind each sentence (checked in the code)

| Sentence | Where |
|---|---|
| answer, right/wrong, time, hint, lessons opened | brain events in the app (`brain_events` table, kinds answer / view), sent in batches to kl-brain |
| videos watched | `VideoHistoryController` events (kind 'video'), only when the brain is on. Videos are OFF for launch, so none today |
| study plan | brain plan (`brain_plan_service.dart`) |
| anonymous ID | kl-brain keys events with a hashed id (BRAIN_ID_KEY secret), not the user id or email |
| deleted after 60 days | R2 lifecycle rule `brain-events-60d` on `kl-brain-private/brain/events/` (README of kl-brain; founder set it 19 Dec) |
| not sold, no ads | already in the short version and section 4 |
| notification settings | the app's reminder settings (on/off and times; exact screen name to match the build) |

## Two other lines on the page that are now out of date (advisor to decide; same PR?)

1. Section 2 and 4 mention the **XP shop** ("items you unlock in the XP shop", "your avatar from the XP shop").
   The XP Shop is removed in the next build (founder yes 20 Dec). Old app versions still have it, so maybe keep
   the words until most phones update, or change to "your avatar".
2. Section 3: "Reminders are scheduled on your phone." Since notif v2 (kl-push), some reminders are sent by our
   server (Cloudflare) at a time chosen from your study habits. Suggested: "Some reminders are scheduled on your
   phone, others are sent by our server at the time you study best. You can turn them off."
