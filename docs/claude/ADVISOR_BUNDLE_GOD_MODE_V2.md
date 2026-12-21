# ADVISOR BUNDLE v2: God mode SQL (186-190 + read-only 192), 21 Dec 2026 (after your review of v1)

From the lead engineer of Fhemt. The founder pastes this whole file to the advisor in one go.
v1 = ADVISOR_BUNDLE_GOD_MODE.md. **184 and 185 are unchanged** (approved and ALREADY RUN on production) and are not repeated here.
None of these files has run on production. No app build: +20 goes to production first.

## What changed since v1
1. **190 (new)**: `app_seen` now caps each counter before it becomes an int:
   `least(greatest(floor((v #>> '{}')::numeric), 0), 999)::int`. In 184, a number like 1e20 made the function error.
   190 replaces only that function, behind an md5 guard. The guard STOPs unless the function is exactly the 184 text or
   already the 190 text. The 190 rollback puts back the 184 text exactly (md5 checked).
   The 190 test proves:
   - 1e20 becomes 999, and 99999999999999999999999 becomes 999;
   - -5 becomes 0;
   - normal values do not change (2.7 still becomes 2, the bigger daily total still wins, the whitelist is kept);
   - grants do not change.
   Before 190 (and after its rollback) the test fails with "integer out of range".
2. **186 `_god_switch_defs`**: notif_planner can now be `["rules_v1", "shadow", "brain_v1"]`, and the way back is
   `"shadow"`. These are the same 3 values that kl-push accepts (`PLANNER_MODES` in brain_planner.js). The app's switch
   sheet shows "now: shadow" and offers the other two. A widget test covers this.
3. **186 reports**: see the findings below. The daily count and the top-10 list now read ONLY `public.content_reports`,
   ONLY for the 7 content kinds, and the reason ONLY from the app's fixed list (any other value becomes "other").
   The free-text note is never read.
4. **187** now has 12 tests (was 10):
   - T11: "shadow" can be set and is shown (values + back), and "auto" is refused.
   - T12: reports about a user, a post or a chat message, a typed reason and a typed note never appear in
     top_reported or god_days.
   - I ran the new 187 against the OLD 186. T11 fails, and with T11 skipped, T12 fails: the old code listed a report
     about a user (kind "user", the user's id, reason "GODTEST typed reason"). Good that v1 186 never ran.
5. **188: service_role only** (your answer to question 1).
   - `god_journey_public`, `god_decision_propose` and `god_decision_answer` are revoked from public, anon and
     authenticated, and granted only to service_role.
   - The key hash check and the founder chat id check stay inside as a second lock.
   - 188_ROLLBACK also revokes them from service_role.
   - 189 T1 checks, for each of the 3 functions: anon no, authenticated no, service_role yes. The other 9 tests are
     unchanged and pass.
   - The marketing agent calls them with the existing GitHub secret `SUPABASE_SECRET_KEY`. Same names and arguments.
6. **kl_app_seen and account delete**: no change needed, so there is **no 191**. The proof is below.
7. **192 (new, read-only)**: real report kinds and reasons on production (counts only, typed text never printed),
   plus a check that the live delete_my_account is the tested text and that the cascade exists.
8. Privacy page: kampus-site draft PR #5 (not merged). Play Data safety answers: docs/claude/PLAY_DATA_SAFETY_21.md.

## Findings: reports (your point 2b)
There are TWO report tables:
- **`public.reports`** = reports about PEOPLE and CHAT. It comes from 02_V1_SCHEMA.sql.
  - target_type has a CHECK: `user`, `module_message`, `flashcard_comment`, `resource`.
  - reason is sent by the chat report dialog from a fixed list (`spam`, `harassment`, `wrong_information`, `other`),
    but the column has no CHECK. The app inserts into the table directly, so a client could write any text.
  - `details` is free text (max 1000 characters).
  - **v1 186 read this table by mistake.** v2 never reads it.
- **`public.content_reports`** = "Report a mistake" on content, written only by `_apply_content_report`
  (48_B10, service-only, through the sync).
  - target_type is checked in the function: `card`, `question`, `set`, `lesson`, `block`, `practice`, `exam`.
  - reason is NOT checked on the server: it is `coalesce(pl->>'reason', 'other')`. The app only sends `wrong_answer`,
    `typo`, `unclear`, `translation`, `other` (content_reports.dart), but a modified client could send any text.
    So v2 maps anything outside that list to "other".
  - `note` is free text (max 300 characters). It is never read.
- I cannot see whether the live tables have extra CHECK rules: our SQL files do not create these tables. **192** shows
  the live kinds, the reasons (fixed values only), and any CHECK rule on content_reports.

## Findings: delete_my_account (your point 4a)
- The latest text in our files is 03_V1_FUNCTIONS.sql (no later file replaces it). It runs
  `delete from public.profiles where id = target_user` and then deletes the auth user.
- kl_app_seen.user_id `references public.profiles(id) on delete cascade` (184).
- Local proof (`local_test/cascade_app_seen.sql`) uses the 03 function byte for byte (body md5
  a71198d1a3bbb114f96c5cbd639405bf). A student with 2 kl_app_seen rows calls delete_my_account. Result: the profile
  row is gone and kl_app_seen has 0 rows. Output: "CASCADE PROOF PASSED: profile deleted, kl_app_seen rows 2 -> 0".
- 192 checks the same on production: is the live function the 03 text (md5), does it delete the profile row, and is
  the kl_app_seen foreign key "on delete cascade" (only after 184).

## Local runner (backend/sql/local_test/run_184.sh), all in order 184 -> 190
For each of 184, 186, 188 and 190: TEST fails before RUN, RUN x2, TEST x2, ROLLBACK x2, TEST fails, RUN, TEST.
Results: 185 5/5, 187 12/12, 189 10/10, 190 3/3, and all four pass again at the end. After EVERY step, the 1.4.0
fingerprint, the md5 + grants of the 74 old functions and the live switch values are IDENTICAL. 186 without 184 STOPs,
and 190 without 184 STOPs. The demo shim now mirrors production: notif_planner = "shadow", real content_reports, and
reports about users in public.reports.

## Run order (founder, only after your OK; never a rollback)
First, any time (read-only): **192**. Send its result to the lead and the advisor.

**184 and 185 ALREADY RAN on production (founder, 21 Dec).** 184 returned tables=4, rls_on=true, students_can_read=false,
students_can_call_seen=true, anon_can_call_seen=false, ready=true. 185 ended "GOD SCHEMA TEST: ALL 5 PASSED". kl_app_seen
exists and stays empty until build +21: the current app never calls app_seen().
1. 186, then 187 ("GOD FUNCTIONS TEST: ALL 12 PASSED")
2. 188, then 189 ("GOD JOURNEY TEST: ALL 10 PASSED")
3. 190, then 190_TEST ("GOD APP_SEEN CAP TEST: ALL 3 PASSED")
No 191.

Nothing here needs to wait for an app build: +20 does not call any of these functions.


## 192_CHECK_GOD_REPORTS_AND_DELETE.sql (READ ONLY)

```sql
-- 192_CHECK_GOD_REPORTS_AND_DELETE.sql - READ ONLY (changes nothing; safe any time, before or after 184).
-- For the advisor (God mode v2): which report kinds and reasons really exist, and is the live delete_my_account
-- the text we tested (03_V1_FUNCTIONS.sql) so that deleting an account also deletes its kl_app_seen rows.
-- Totals only. A reason that is NOT one of the app's fixed values is never printed: it is counted as "(not in list)".
-- Result: one table with columns what | value | n.
with
cr as (select * from public.content_reports),
rp as (select * from public.reports)
select 'content_reports kind' as what, target_type as value, count(*) as n from cr group by 2
union all
select 'content_reports reason', case when reason in ('wrong_answer', 'typo', 'unclear', 'translation', 'other')
                                      then reason else '(not in list)' end, count(*) from cr group by 2
union all
select 'content_reports with a typed note', null, count(*) from cr where coalesce(note, '') <> ''
union all
select 'reports (people/chat) kind', target_type, count(*) from rp group by 2
union all
select 'reports (people/chat) reason', case when reason in ('spam', 'harassment', 'wrong_information', 'other')
                                            then reason else '(not in list)' end, count(*) from rp group by 2
union all
select 'content_reports reason: check rule in the table', pg_get_constraintdef(c.oid), 1
  from pg_constraint c where c.conrelid = 'public.content_reports'::regclass and c.contype = 'c'
union all
select 'delete_my_account = the tested 03 text',
       (md5(replace(p.prosrc, chr(13), '')) = 'a71198d1a3bbb114f96c5cbd639405bf')::text, 1
  from pg_proc p where p.oid = to_regprocedure('public.delete_my_account()')
union all
select 'delete_my_account deletes the profile row', (p.prosrc ~ 'delete from public\.profiles where id = target_user')::text, 1
  from pg_proc p where p.oid = to_regprocedure('public.delete_my_account()')
union all
select 'kl_app_seen goes with the profile (only after 184)', (c.confdeltype = 'c')::text, 1
  from pg_constraint c where c.conrelid = to_regclass('public.kl_app_seen') and c.contype = 'f'
order by 1, 2;
```

## 186_GOD_MODE_FUNCTIONS.sql

```sql
-- 186_GOD_MODE_FUNCTIONS.sql  (FHEMT GOD MODE phase 1, 21 Dec 2026) - NEW functions only. Needs 184.
-- Changes NO existing function, table, switch or row. The 1.4.0 app never calls any of this.
-- Privacy (users are minors): every function returns TOTALS only. No id, name, username, e-mail or wilaya.
--   A count of students from 1 to 9 is returned as "<10". A percentage is only given when at least 10 students
--   are behind it (else null). 0 stays 0 (it shows a job is broken and names nobody).
-- Who can call:
--   god_today(), god_days(int), god_system(), god_switches(), god_set_switch(text, jsonb, text),
--   god_set_manual(text, jsonb), god_refresh(date): signed-in ADMIN only (profiles.is_admin). Everyone else gets
--   the error "not_admin" (students too). anon cannot call them at all.
--   god_compute_day(date, boolean): the daily job only (service role). Writes one god_daily row.
-- Switches: ONLY the keys and values in _god_switch_defs() can be set. stage4_models "auto" and videos "on" are NOT
--   settable here. brain_mode, content_v2_percent and notif_v2_mode need p_confirm = 'YES'. Every change = one
--   god_switch_audit row (admin id, time, old value, new value). notif_v2_mode does exactly what 157 (on) and
--   157_ROLLBACK (off) do: on = V2 on + old NB server reminder off; off = V2 off + old NB server reminder on.
-- STOPS (changes nothing) if 184 has not run. Safe to run twice.
-- Test: 187_TEST_GOD_MODE_FUNCTIONS.sql. Rollback: 186_ROLLBACK_GOD_MODE_FUNCTIONS.sql (revokes; deletes nothing).
-- Expected result (last select): functions = 15 | students_can_call = false | anon_can_call = false |
--   admin_role_can_call = true | job_can_compute = true | ready = true

begin;

do $chk$
begin
  if to_regclass('public.god_daily') is null or to_regclass('public.god_switch_audit') is null
     or to_regclass('public.god_manual') is null or to_regclass('public.kl_app_seen') is null then
    raise exception 'STOP: run 184_GOD_MODE_SCHEMA.sql first, send this line to Claude. Nothing changed.';
  end if;
end $chk$;

-- ---------------------------------------------------------------------------------------------------- helpers
create or replace function public._god_k(n bigint)
returns jsonb language sql immutable set search_path = public as $$
  select case when n is null then 'null'::jsonb when n between 1 and 9 then '"<10"'::jsonb else to_jsonb(n) end
$$;

create or replace function public._god_pct(num bigint, den bigint)
returns jsonb language sql immutable set search_path = public as $$
  select case when den is null or den < 10 then 'null'::jsonb else to_jsonb(round(100.0 * coalesce(num, 0) / den, 1)) end
$$;

create or replace function public._god_guard()
returns void language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.is_admin(), false) then
    raise exception 'not_admin' using errcode = '42501';
  end if;
end $$;

-- start of an Algiers day as a timestamptz
create or replace function public._god_t0(d date)
returns timestamptz language sql immutable set search_path = public as $$
  select (d::timestamp at time zone 'Africa/Algiers')
$$;

-- (user, day) pairs with at least one learning action: study time or cards (sync), a Daily 5, a quiz answer.
-- Missing tables are skipped. Callers use distinct.
create or replace function public._god_active(p_from date, p_to date)
returns table (user_id uuid, day date)
language plpgsql stable security definer set search_path = public as $$
begin
  if to_regclass('public.study_daily') is not null then
    return query execute 'select s.user_id, s.day from public.study_daily s
      where s.day between $1 and $2 and (s.active_seconds > 0 or s.cards_reviewed > 0)' using p_from, p_to;
  end if;
  if to_regclass('public.kl_daily5_results') is not null then
    return query execute 'select r.user_id, r.day from public.kl_daily5_results r where r.day between $1 and $2'
      using p_from, p_to;
  end if;
  if to_regclass('public.learn_quiz_attempts') is not null then
    return query execute 'select distinct a.user_id, (a.created_at at time zone ''Africa/Algiers'')::date
      from public.learn_quiz_attempts a where a.created_at >= $1 and a.created_at < $2'
      using public._god_t0(p_from), public._god_t0(p_to + 1);
  end if;
end $$;

-- The ONLY switches God mode can set. danger = the founder must type YES. back = the safe value (way back).
create or replace function public._god_switch_defs()
returns jsonb language sql immutable set search_path = public as $$
  select '[
    {"key": "content_v2_percent", "values": [0, 1, 5, 10, 25, 50, 75, 100], "danger": true,  "back": 0},
    {"key": "brain_mode",         "values": ["off", "testers", "on"],        "danger": true,  "back": "off"},
    {"key": "home_ranker",        "values": ["off", "on"],                   "danger": false, "back": "off"},
    {"key": "notif_planner",      "values": ["rules_v1", "shadow", "brain_v1"], "danger": false, "back": "shadow"},
    {"key": "stage4_models",      "values": ["all_shadow"],                  "danger": false, "back": "all_shadow"},
    {"key": "notif_v2_mode",      "values": ["off", "on"],                   "danger": true,  "back": "off"},
    {"key": "play_rollout",       "values": [0, 1, 2, 5, 10, 20, 50, 100],   "danger": false, "back": null}
  ]'::jsonb
$$;

-- current value of one switch (null = not set / table missing)
create or replace function public._god_switch_value(p_key text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v jsonb;
begin
  begin
    case p_key
      when 'content_v2_percent' then
        execute 'select s.value from public.content_v2_settings s where s.key = ''percent''' into v;
      when 'brain_mode' then
        execute 'select s.value from public.brain_settings s where s.key = ''mode''' into v;
      when 'home_ranker' then
        execute 'select s.value from public.brain_settings s where s.key = ''home_ranker''' into v;
      when 'notif_planner' then
        execute 'select s.value from public.brain_settings s where s.key = ''notif_planner''' into v;
      when 'stage4_models' then
        execute 'select s.value from public.brain_settings s where s.key = ''stage4_models''' into v;
      when 'notif_v2_mode' then
        select c.value -> 'mode' into v from public.app_config c where c.key = 'notif_v2';
      when 'nb_server_reminder' then
        select c.value -> 'enabled' into v from public.app_config c where c.key = 'nb_server_reminder';
      when 'play_rollout' then
        select m.value into v from public.god_manual m where m.key = 'play_rollout';
      else v := null;
    end case;
  exception when undefined_table or undefined_column then v := null;
  end;
  return v;
end $$;

-- ---------------------------------------------------------------------------------------------------- reads
-- The 4 live tiles (light; the app keeps them 5 minutes). "before" = the same thing one week earlier.
create or replace function public.god_today()
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  t date := public.algiers_today();
  r jsonb := jsonb_build_object('ok', true, 'v', 1, 'day', t, 'at', now());
  a bigint; b bigint; ca bigint; cb bigint;
begin
  perform public._god_guard();
  -- 1 new students today (so far) vs the same day last week up to the same time
  begin
    execute 'select count(*) filter (where p.created_at >= $1), count(*) filter (where p.created_at >= $2 and p.created_at < $3)
               from public.profiles p where p.created_at >= $2'
      into a, b using public._god_t0(t), public._god_t0(t - 7), now() - interval '7 days';
    r := r || jsonb_build_object('new_today', jsonb_build_object('now', public._god_k(a), 'before', public._god_k(b),
               'trend', case when a >= 10 and b >= 10 then sign(a - b) end));
  exception when others then r := r || jsonb_build_object('new_today', jsonb_build_object('error', 'missing'));
  end;
  -- 2 active today vs the full same weekday last week
  begin
    select count(distinct x.user_id) filter (where x.day = t), count(distinct x.user_id) filter (where x.day = t - 7)
      into a, b from public._god_active(t - 7, t) x where x.day in (t, t - 7);
    r := r || jsonb_build_object('active_today', jsonb_build_object('now', public._god_k(a), 'before', public._god_k(b),
               'trend', case when a >= 10 and b >= 10 then sign(a - b) end));
  exception when others then r := r || jsonb_build_object('active_today', jsonb_build_object('error', 'missing'));
  end;
  -- 3 active in the last 7 days vs the 7 days before
  begin
    select count(distinct x.user_id) filter (where x.day > t - 7), count(distinct x.user_id) filter (where x.day <= t - 7)
      into a, b from public._god_active(t - 13, t) x;
    r := r || jsonb_build_object('active_week', jsonb_build_object('now', public._god_k(a), 'before', public._god_k(b),
               'trend', case when a >= 10 and b >= 10 then sign(a - b) end));
  exception when others then r := r || jsonb_build_object('active_week', jsonb_build_object('error', 'missing'));
  end;
  -- 4 came back after 7 days: of the students who signed up 7-13 days ago, how many learned in the last 7 days
  --   (before = sign-ups 14-20 days ago, active 7-13 days ago)
  begin
    execute 'with c as (select p.id, (p.created_at at time zone ''Africa/Algiers'')::date as d from public.profiles p
                          where p.created_at >= $1 and p.created_at < $2),
                  act as (select distinct x.user_id, x.day from public._god_active($3, $4) x)
             select count(*) filter (where c.d between $4 - 13 and $4 - 7),
                    count(*) filter (where c.d between $4 - 13 and $4 - 7
                                     and exists (select 1 from act where act.user_id = c.id and act.day > $4 - 7)),
                    count(*) filter (where c.d between $4 - 20 and $4 - 14),
                    count(*) filter (where c.d between $4 - 20 and $4 - 14
                                     and exists (select 1 from act where act.user_id = c.id and act.day between $4 - 13 and $4 - 7))
               from c'
      into ca, a, cb, b using public._god_t0(t - 20), public._god_t0(t - 6), t - 13, t;
    r := r || jsonb_build_object('d7', jsonb_build_object('cohort', public._god_k(ca), 'came_back', public._god_k(a),
               'pct', public._god_pct(a, ca), 'before_cohort', public._god_k(cb), 'before_pct', public._god_pct(b, cb),
               'trend', case when ca >= 10 and cb >= 10 then sign(round(100.0 * a / ca) - round(100.0 * b / cb)) end));
  exception when others then r := r || jsonb_build_object('d7', jsonb_build_object('error', 'missing'));
  end;
  return r;
end $$;

-- The saved daily rows (heavy numbers), newest first, + the hand-typed Play numbers + the last 20 switch changes.
create or replace function public.god_days(p_days integer default 90)
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare n int := least(greatest(coalesce(p_days, 90), 1), 400);
begin
  perform public._god_guard();
  return jsonb_build_object('ok', true, 'v', 1, 'today', public.algiers_today(),
    'days', coalesce((select jsonb_agg(jsonb_build_object('day', g.day, 'computed_at', g.computed_at, 'data', g.data) order by g.day desc)
                        from public.god_daily g where g.day > public.algiers_today() - n), '[]'::jsonb),
    'manual', coalesce((select jsonb_object_agg(m.key, m.value) from public.god_manual m), '{}'::jsonb),
    'audit', coalesce((select jsonb_agg(jsonb_build_object('at', a.at, 'key', a.key, 'old', a.old_value, 'new', a.new_value) order by a.at desc)
                         from (select * from public.god_switch_audit order by at desc limit 20) a), '[]'::jsonb));
end $$;

-- System facts the database can see (the app adds the CDN facts: kl-push heartbeat, 09:00 check, Daily 5 and
-- Night Battle horizons, Telegram state, videos switch).
create or replace function public.god_system()
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  t date := public.algiers_today();
  r jsonb := jsonb_build_object('ok', true, 'v', 1, 'day', t, 'at', now());
  v jsonb; ts timestamptz; d date; n bigint; m bigint;
begin
  perform public._god_guard();
  r := r || jsonb_build_object('db_bytes', pg_database_size(current_database()));
  -- the last 20 Telegram alerts kl-push / the jobs tried to send (system text only)
  begin
    execute 'select coalesce(jsonb_agg(jsonb_build_object(''key'', a.key, ''day'', a.day, ''text'', left(a.text, 300),
               ''fixed'', a.fixed, ''at'', a.created_at) order by a.created_at desc), ''[]''::jsonb)
               from (select * from public.kl_autopilot_alerts order by created_at desc limit 20) a' into v;
    r := r || jsonb_build_object('alerts', v);
  exception when others then r := r || jsonb_build_object('alerts', 'null'::jsonb);
  end;
  -- brain nightly: last run + undo flag (counts only)
  begin
    execute 'select ran_at, summary from public.brain_nightly_runs order by id desc limit 1' into ts, v;
    r := r || jsonb_build_object('brain_last_run', ts, 'brain_undo', coalesce((v #>> '{gate,undo}')::int, (v ->> 'undo')::int, 0),
      'brain_mode', public._god_switch_value('brain_mode'));
  exception when others then r := r || jsonb_build_object('brain_last_run', null);
  end;
  -- notifications today: rows per status (counts of pushes, not students)
  begin
    execute 'select coalesce(jsonb_object_agg(status, n), ''{}''::jsonb) from (select status, count(*) n
               from public.kl_notif_sends where day = $1 group by status) x' into v using t;
    r := r || jsonb_build_object('notif_today', v, 'notif_mode', public._god_switch_value('notif_v2_mode'));
  exception when others then r := r || jsonb_build_object('notif_today', null);
  end;
  -- old reminder pushes today (push_batch path)
  begin
    execute 'select count(*) from public.kl_push_log where day = $1' into n using t;
    r := r || jsonb_build_object('old_pushes_today', n);
  exception when others then null;
  end;
  -- Daily 5: last day with a result + results today
  begin
    execute 'select max(day), count(*) filter (where day = $1) from public.kl_daily5_results where day > $1 - 30' into d, n using t;
    r := r || jsonb_build_object('daily5_last_day', d, 'daily5_today', public._god_k(n));
  exception when others then null;
  end;
  -- Night Battle: last finished game (kl-live writes it)
  begin
    execute 'select max(finished_at) from public.kl_live_games' into ts;
    r := r || jsonb_build_object('nb_last_game', ts);
  exception when others then null;
  end;
  -- channel pushes (Telegram-style daily posts in the app)
  begin
    execute 'select max(day) from public.kl_channel_push_log' into d;
    r := r || jsonb_build_object('channel_last_day', d);
  exception when others then null;
  end;
  -- the daily God mode job itself
  select max(g.day), max(g.computed_at) into d, ts from public.god_daily g;
  r := r || jsonb_build_object('god_last_day', d, 'god_last_at', ts);
  -- new app reports today (how many phones run build 21+)
  select count(*), count(*) filter (where s.updated_at > now() - interval '1 hour') into n, m from public.kl_app_seen s where s.day = t;
  r := r || jsonb_build_object('seen_today', public._god_k(n));
  return r;
end $$;

-- Every switch with its current value, the allowed values, danger flag and the way back.
create or replace function public.god_switches()
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d jsonb; res jsonb := '[]'::jsonb;
begin
  perform public._god_guard();
  for d in select * from jsonb_array_elements(public._god_switch_defs()) loop
    res := res || jsonb_build_array(d || jsonb_build_object('value', public._god_switch_value(d ->> 'key')));
  end loop;
  return jsonb_build_object('ok', true, 'v', 1, 'switches', res,
    'nb_server_reminder', public._god_switch_value('nb_server_reminder'));
end $$;

-- ---------------------------------------------------------------------------------------------------- writes
create or replace function public.god_set_switch(p_key text, p_value jsonb, p_confirm text default null)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare
  d jsonb; v_old jsonb; v_new jsonb := p_value; v_nb_old jsonb; uid uuid := auth.uid();
begin
  perform public._god_guard();
  select e.value into d from jsonb_array_elements(public._god_switch_defs()) e where e.value ->> 'key' = p_key;
  if d is null then return jsonb_build_object('ok', false, 'error', 'unknown_key'); end if;
  if p_value is null or not exists (select 1 from jsonb_array_elements(d -> 'values') x where x.value = p_value) then
    return jsonb_build_object('ok', false, 'error', 'bad_value');
  end if;
  if (d ->> 'danger')::boolean and p_confirm is distinct from 'YES' then
    return jsonb_build_object('ok', false, 'error', 'type_yes');
  end if;
  v_old := public._god_switch_value(p_key);

  case p_key
    when 'content_v2_percent' then
      if to_regclass('public.content_v2_settings') is null then return jsonb_build_object('ok', false, 'error', 'missing'); end if;
      execute 'update public.content_v2_settings set value = $1, updated_at = now() where key = ''percent''' using p_value;
      if to_regclass('public.content_v2_log') is not null then
        execute 'insert into public.content_v2_log (file, action, detail) values (''god_mode'', ''percent'', $1)'
          using jsonb_build_object('old', v_old, 'new', p_value);
      end if;
    when 'brain_mode', 'home_ranker', 'notif_planner' then
      if to_regclass('public.brain_settings') is null then return jsonb_build_object('ok', false, 'error', 'missing'); end if;
      execute 'update public.brain_settings set value = $1, updated_at = now() where key = $2'
        using p_value, case p_key when 'brain_mode' then 'mode' else p_key end;
    when 'stage4_models' then
      if to_regclass('public.brain_settings') is null then return jsonb_build_object('ok', false, 'error', 'missing'); end if;
      v_new := '{"calibration": "shadow", "fsrs": "shadow", "bandit": "shadow", "dropout": "shadow"}'::jsonb;
      execute 'update public.brain_settings set value = $1, updated_at = now() where key = ''stage4_models''' using v_new;
    when 'notif_v2_mode' then
      -- exactly 157 (on) / 157_ROLLBACK = the emergency line (off)
      if not exists (select 1 from public.app_config where key = 'notif_v2')
         or not exists (select 1 from public.app_config where key = 'nb_server_reminder') then
        return jsonb_build_object('ok', false, 'error', 'missing');
      end if;
      v_nb_old := public._god_switch_value('nb_server_reminder');
      update public.app_config set value = value || jsonb_build_object('mode', p_value), updated_at = now() where key = 'notif_v2';
      update public.app_config set value = (case when jsonb_typeof(value) = 'object' then value else '{}'::jsonb end)
             || jsonb_build_object('enabled', p_value = '"off"'::jsonb), updated_at = now() where key = 'nb_server_reminder';
      insert into public.god_switch_audit (admin_id, key, old_value, new_value, note)
        values (uid, 'nb_server_reminder', v_nb_old, to_jsonb(p_value = '"off"'::jsonb), 'with notif_v2_mode');
    when 'play_rollout' then
      insert into public.god_manual (key, value) values ('play_rollout', p_value)
        on conflict (key) do update set value = excluded.value, updated_at = now();
  end case;

  insert into public.god_switch_audit (admin_id, key, old_value, new_value) values (uid, p_key, v_old, v_new);
  return jsonb_build_object('ok', true, 'key', p_key, 'old', v_old, 'new', public._god_switch_value(p_key));
end $$;

-- Numbers the founder types: play_installs:<monday YYYY-MM-DD> = whole number 0..10 000 000.
create or replace function public.god_set_manual(p_key text, p_value jsonb)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare v_old jsonb; wk date;
begin
  perform public._god_guard();
  if p_key is null or p_key !~ '^play_installs:\d{4}-\d{2}-\d{2}$' then return jsonb_build_object('ok', false, 'error', 'unknown_key'); end if;
  begin wk := substr(p_key, 15)::date; exception when others then return jsonb_build_object('ok', false, 'error', 'bad_key'); end;
  if extract(isodow from wk) <> 1 or wk > public.algiers_today() then return jsonb_build_object('ok', false, 'error', 'bad_week'); end if;
  if p_value is null or jsonb_typeof(p_value) <> 'number' or (p_value #>> '{}')::numeric <> floor((p_value #>> '{}')::numeric)
     or (p_value #>> '{}')::numeric < 0 or (p_value #>> '{}')::numeric > 10000000 then
    return jsonb_build_object('ok', false, 'error', 'bad_value');
  end if;
  select m.value into v_old from public.god_manual m where m.key = p_key;
  insert into public.god_manual (key, value) values (p_key, p_value)
    on conflict (key) do update set value = excluded.value, updated_at = now();
  insert into public.god_switch_audit (admin_id, key, old_value, new_value) values (auth.uid(), p_key, v_old, p_value);
  return jsonb_build_object('ok', true, 'key', p_key, 'old', v_old, 'new', p_value);
end $$;

-- ---------------------------------------------------------------------------------------------------- the daily job
-- Computes one Algiers day (totals only) into god_daily. p_snapshot = also the "now" lists (retention table, top 10
-- lists, version split, notifications 7 days): the job sets it for yesterday and today only.
create or replace function public.god_compute_day(p_day date default null, p_snapshot boolean default true, p_by text default 'job')
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare
  t date := coalesce(p_day, public.algiers_today() - 1);
  res jsonb := jsonb_build_object('v', 1, 'day', t);
  snap jsonb := '{}'::jsonb;
  v jsonb; n bigint; m bigint; k bigint;
begin
  if t > public.algiers_today() or t < public.algiers_today() - 400 then
    return jsonb_build_object('ok', false, 'error', 'bad_day');
  end if;

  -- sign-ups by stream (bac stream, else track)
  begin
    execute 'select coalesce(jsonb_object_agg(s, public._god_k(n)), ''{}''::jsonb), coalesce(sum(n), 0)
               from (select coalesce(nullif(p.bac_stream, ''''), p.track, ''other'') s, count(*) n from public.profiles p
                      where p.created_at >= $1 and p.created_at < $2 group by 1) x'
      into v, n using public._god_t0(t), public._god_t0(t + 1);
    res := res || jsonb_build_object('signups', public._god_k(n), 'signups_by_stream', v);
  exception when others then res := res || jsonb_build_object('signups', null);
  end;
  -- active that day
  select count(distinct x.user_id) into n from public._god_active(t, t) x;
  res := res || jsonb_build_object('active', public._god_k(n));
  -- Daily 5 done
  begin
    execute 'select count(*) from public.kl_daily5_results where day = $1' into n using t;
    res := res || jsonb_build_object('daily5', public._god_k(n));
  exception when others then null;
  end;
  -- Night Battle players (games that finished that day)
  begin
    execute 'select count(distinct r.user_id) from public.live_results r join public.kl_live_games g on g.game_id = r.game_id
              where g.finished_at >= $1 and g.finished_at < $2' into n using public._god_t0(t), public._god_t0(t + 1);
    res := res || jsonb_build_object('nb_players', public._god_k(n));
  exception when others then null;
  end;
  -- "Report a mistake" that day: CONTENT reports only (public.content_reports, the 7 content kinds). Reports about
  -- people or chat (public.reports) are never read. Reports, not students; reporters are never shown.
  begin
    execute 'select count(*) from public.content_reports where created_at >= $1 and created_at < $2
              and target_type in (''card'', ''question'', ''set'', ''lesson'', ''block'', ''practice'', ''exam'')'
      into n using public._god_t0(t), public._god_t0(t + 1);
    res := res || jsonb_build_object('reports', public._god_k(n));
  exception when others then null;
  end;
  -- quiz answers + success that day (needs 10 students)
  begin
    execute 'select count(*), count(*) filter (where is_correct), count(distinct user_id) from public.learn_quiz_attempts
              where created_at >= $1 and created_at < $2' into n, m, k using public._god_t0(t), public._god_t0(t + 1);
    res := res || jsonb_build_object('answers', public._god_k(n), 'success_pct',
                    case when k >= 10 then public._god_pct(m, n) else 'null'::jsonb end);
  exception when others then null;
  end;
  -- the new app's day counters: students (with the thing > 0) and totals
  select jsonb_build_object(
      'seen', public._god_k(count(*)),
      'plan_start', public._god_k(count(*) filter (where (s.flags ->> 'plan_start')::int > 0)),
      'plan_done', public._god_k(count(*) filter (where (s.flags ->> 'plan_done')::int > 0)),
      'placement', public._god_k(count(*) filter (where (s.flags ->> 'placement')::int > 0)),
      'offline_prep', public._god_k(count(*) filter (where (s.flags ->> 'offline_prep')::int > 0)),
      'solid_students', public._god_k(count(*) filter (where (s.flags ->> 'solid')::int > 0)),
      'solid_total', case when count(*) filter (where (s.flags ->> 'solid')::int > 0) >= 10
                          then to_jsonb(coalesce(sum((s.flags ->> 'solid')::int), 0)) else public._god_k(count(*) filter (where (s.flags ->> 'solid')::int > 0)) end,
      'reels_students', public._god_k(count(*) filter (where (s.flags ->> 'reels')::int > 0)),
      'reels_cards', case when count(*) filter (where (s.flags ->> 'reels')::int > 0) >= 10
                          then to_jsonb(coalesce(sum((s.flags ->> 'reels')::int), 0)) else public._god_k(count(*) filter (where (s.flags ->> 'reels')::int > 0)) end,
      'challenge_sent', public._god_k(count(*) filter (where (s.flags ->> 'challenge_sent')::int > 0)),
      'challenge_played', public._god_k(count(*) filter (where (s.flags ->> 'challenge_played')::int > 0)))
    into v from public.kl_app_seen s where s.day = t;
  res := res || jsonb_build_object('app', v);
  -- notifications that day per kind (pushes, not students)
  begin
    execute 'select coalesce(jsonb_object_agg(kind, jsonb_build_object(''sent'', public._god_k(sent), ''opened'', public._god_k(opened),
               ''studied_2h'', public._god_k(studied), ''failed'', public._god_k(failed))), ''{}''::jsonb)
               from (select kind, sum(n) filter (where status = ''sent'') sent, sum(opened) filter (where status = ''sent'') opened,
                            sum(studied_2h) filter (where status = ''sent'') studied, sum(n) filter (where status = ''failed'') failed
                       from public.kl_notif_daily_stats where day = $1 and not test group by kind) x' into v using t;
    res := res || jsonb_build_object('notif', v);
  exception when others then null;
  end;

  if p_snapshot then
    -- retention by sign-up week (Monday): D1 = learned the next day, D7 = learned on day 7-13, D30 = on day 30-36
    begin
      execute 'with c as (select p.id, (p.created_at at time zone ''Africa/Algiers'')::date d from public.profiles p
                           where p.created_at >= $1 and p.created_at < $2),
                    act as (select distinct x.user_id, x.day from public._god_active($3, $4) x),
                    w as (select date_trunc(''week'', c.d)::date wk, c.id, c.d,
                                 exists (select 1 from act where act.user_id = c.id and act.day = c.d + 1) r1,
                                 exists (select 1 from act where act.user_id = c.id and act.day between c.d + 7 and c.d + 13) r7,
                                 exists (select 1 from act where act.user_id = c.id and act.day between c.d + 30 and c.d + 36) r30
                            from c)
               select coalesce(jsonb_agg(jsonb_build_object(''week'', wk, ''signups'', public._god_k(n),
                        ''d1'', case when last_d + 1 <= $4 then public._god_pct(n1, n) end,
                        ''d7'', case when last_d + 13 <= $4 then public._god_pct(n7, n) end,
                        ''d30'', case when last_d + 36 <= $4 then public._god_pct(n30, n) end) order by wk desc), ''[]''::jsonb)
                 from (select wk, count(*) n, count(*) filter (where r1) n1, count(*) filter (where r7) n7,
                              count(*) filter (where r30) n30, max(d) last_d from w group by wk) g'
        into v using public._god_t0(date_trunc('week', t)::date - 84), public._god_t0(t + 1),
                     date_trunc('week', t)::date - 84, t;
      snap := snap || jsonb_build_object('retention', v);
    exception when others then snap := snap || jsonb_build_object('retention', null);
    end;
    -- app versions over the last 7 days: build reported by the new app; the rest = older app (1.4.0 / +20)
    select coalesce(jsonb_object_agg(y.b, public._god_k(y.cnt)), '{}'::jsonb) into v
      from (select x.b, count(*) cnt from (select s.user_id, max(s.build) b from public.kl_app_seen s
                                          where s.day > t - 7 and s.day <= t group by s.user_id) x group by x.b) y;
    select count(distinct x.user_id) into n from public._god_active(t - 6, t) x
     where not exists (select 1 from public.kl_app_seen s where s.user_id = x.user_id and s.day > t - 7 and s.day <= t);
    snap := snap || jsonb_build_object('versions_7d', v, 'older_app_7d', public._god_k(n));
    -- top 10 chapters where students struggle (last 30 days, >= 10 students each, lowest success)
    begin
      execute 'select coalesce(jsonb_agg(jsonb_build_object(''module'', module, ''chapter'', chapter, ''students'', public._god_k(st),
                 ''success'', public._god_pct(ok, n)) order by ok::numeric / n, n desc), ''[]''::jsonb)
                 from (select m.name module,
                              coalesce(l.unit_title ->> ''fr'', l.unit_title ->> ''ar'', l.chapter_ref, ''lesson '' || l.id) chapter,
                              count(*) n, count(*) filter (where a.is_correct) ok, count(distinct a.user_id) st
                         from public.learn_quiz_attempts a join public.learn_lessons l on l.id = a.lesson_id
                         join public.study_modules m on m.id = l.module_id
                        where a.created_at >= $1 and a.created_at < $2
                        group by 1, 2 having count(distinct a.user_id) >= 10
                        order by count(*) filter (where a.is_correct)::numeric / count(*), count(*) desc limit 10) x'
        into v using public._god_t0(t - 29), public._god_t0(t + 1);
      snap := snap || jsonb_build_object('struggle', v);
    exception when others then snap := snap || jsonb_build_object('struggle', null);
    end;
    -- 10 questions most often answered wrong (first answers, >= 10 students; kl_question_stats)
    begin
      execute 'select coalesce(jsonb_agg(jsonb_build_object(''module'', module, ''question'', question, ''students'', public._god_k(n),
                 ''wrong_pct'', public._god_pct(wrong, n)) order by wrong::numeric / n desc), ''[]''::jsonb)
                 from (select m.name module, left(coalesce((select i.prompt from public.learn_question_i18n i
                                where i.question_id = q.id order by (i.lang = ''fr'') desc, i.lang limit 1), ''question '' || q.id), 120) question,
                              qs.n, qs.wrong
                         from public.kl_question_stats qs join public.learn_questions q on q.id = qs.question_id
                         join public.learn_lessons l on l.id = q.lesson_id join public.study_modules m on m.id = l.module_id
                        where qs.n >= 10 order by qs.wrong::numeric / qs.n desc, qs.n desc limit 10) x' into v;
      snap := snap || jsonb_build_object('wrong_questions', v);
    exception when others then snap := snap || jsonb_build_object('wrong_questions', null);
    end;
    -- 10 most-reported CONTENT items (last 30 days): kind + item number + students who reported + the most common
    -- reason. Only the 7 content kinds (never a user, a post, a comment or anything a student wrote). The reason only
    -- from the app's fixed list (anything else = "other"); the free-text note is never read.
    begin
      execute 'select coalesce(jsonb_agg(jsonb_build_object(''kind'', target_type, ''item'', target_id, ''students'', public._god_k(st),
                 ''reason'', reason) order by st desc, target_id), ''[]''::jsonb)
                 from (select r.target_type, r.target_id::text target_id, count(distinct r.user_id) st,
                              mode() within group (order by case when r.reason in (''wrong_answer'', ''typo'', ''unclear'', ''translation'')
                                                                 then r.reason else ''other'' end) reason
                         from public.content_reports r where r.created_at >= $1
                          and r.target_type in (''card'', ''question'', ''set'', ''lesson'', ''block'', ''practice'', ''exam'')
                        group by 1, 2 order by count(distinct r.user_id) desc, 2 limit 10) x'
        into v using public._god_t0(t - 29);
      snap := snap || jsonb_build_object('top_reported', v);
    exception when others then snap := snap || jsonb_build_object('top_reported', null);
    end;
    -- modules live in V2
    begin
      execute 'select jsonb_build_object(''count'', count(*), ''modules'', coalesce(jsonb_agg(m.name order by m.name), ''[]''::jsonb))
                 from public.content_v2_releases r join public.study_modules m on m.id = r.module_id where r.state = ''live''' into v;
      snap := snap || jsonb_build_object('v2_live', v);
    exception when others then snap := snap || jsonb_build_object('v2_live', null);
    end;
    -- notifications, last 7 days per kind (pushes)
    begin
      execute 'select coalesce(jsonb_object_agg(kind, jsonb_build_object(''sent'', public._god_k(sent), ''opened'', public._god_k(opened),
                 ''studied_2h'', public._god_k(studied), ''failed'', public._god_k(failed),
                 ''open_pct'', public._god_pct(opened, sent), ''studied_pct'', public._god_pct(studied, sent))), ''{}''::jsonb)
                 from (select kind, coalesce(sum(n) filter (where status = ''sent''), 0) sent,
                              coalesce(sum(opened) filter (where status = ''sent''), 0) opened,
                              coalesce(sum(studied_2h) filter (where status = ''sent''), 0) studied,
                              coalesce(sum(n) filter (where status = ''failed''), 0) failed
                         from public.kl_notif_daily_stats where day > $1 - 7 and day <= $1 and not test group by kind) x'
        into v using t;
      snap := snap || jsonb_build_object('notif_7d', v);
    exception when others then snap := snap || jsonb_build_object('notif_7d', null);
    end;
    snap := snap || jsonb_build_object('paused',
      jsonb_build_object('notif_v2_held', (select c.value from public.app_config c where c.key = 'notif_v2_held'),
                         'push_paused_kinds', (select c.value from public.app_config c where c.key = 'push_paused_kinds')));
    res := res || jsonb_build_object('snapshot', snap);
  end if;

  insert into public.god_daily (day, data, computed_at, computed_by)
    values (t, res, now(), case when p_by = 'founder' then 'founder' else 'job' end)
    on conflict (day) do update set data = excluded.data, computed_at = now(), computed_by = excluded.computed_by;
  -- housekeeping: the new app's day rows live 60 days
  delete from public.kl_app_seen where day < public.algiers_today() - 60;
  return jsonb_build_object('ok', true, 'day', t, 'bytes', octet_length(res::text));
end $$;

-- Founder button "Compute now": today + yesterday (with lists), max once every 10 minutes.
create or replace function public.god_refresh(p_day date default null)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare last timestamptz; t date := public.algiers_today();
begin
  perform public._god_guard();
  select max(g.computed_at) into last from public.god_daily g where g.day = t and g.computed_by = 'founder';
  if last > now() - interval '10 minutes' then return jsonb_build_object('ok', false, 'error', 'too_soon'); end if;
  perform public.god_compute_day(t - 1, true, 'founder');
  return public.god_compute_day(t, true, 'founder');
end $$;

-- grants: admin functions to authenticated (the guard inside refuses students); the job function to service_role
do $g$
declare f text;
begin
  foreach f in array array['public._god_k(bigint)', 'public._god_pct(bigint, bigint)', 'public._god_guard()', 'public._god_t0(date)',
                           'public._god_active(date, date)', 'public._god_switch_defs()', 'public._god_switch_value(text)',
                           'public.god_compute_day(date, boolean, text)'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['public.god_today()', 'public.god_days(integer)', 'public.god_system()', 'public.god_switches()',
                           'public.god_set_switch(text, jsonb, text)', 'public.god_set_manual(text, jsonb)',
                           'public.god_refresh(date)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    execute 'grant execute on function public.god_compute_day(date, boolean, text) to service_role';
  end if;
end $g$;

commit;

select (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and (proname like 'god\_%' or proname like '\_god\_%')) as functions,
  has_function_privilege('authenticated', 'public.god_compute_day(date, boolean, text)', 'execute') as students_can_call,
  has_function_privilege('anon', 'public.god_today()', 'execute') or has_function_privilege('anon', 'public.god_set_switch(text, jsonb, text)', 'execute') as anon_can_call,
  has_function_privilege('authenticated', 'public.god_today()', 'execute') as admin_role_can_call,
  (not exists (select 1 from pg_roles where rolname = 'service_role')
   or has_function_privilege('service_role', 'public.god_compute_day(date, boolean, text)', 'execute')) as job_can_compute,
  (to_regprocedure('public.god_set_switch(text, jsonb, text)') is not null
   and not has_function_privilege('anon', 'public.god_today()', 'execute')
   and not has_function_privilege('authenticated', 'public.god_compute_day(date, boolean, text)', 'execute')) as ready;
```

## 187_TEST_GOD_MODE_FUNCTIONS.sql

```sql
-- 187_TEST_GOD_MODE_FUNCTIONS.sql - run AFTER 186 (any time). Changes nothing (ends with an error on purpose, so
-- every change made by the test is rolled back: switch values, audit rows, saved days). Uses one existing admin
-- account and one existing student account for a moment.
-- Expected last line: "GOD FUNCTIONS TEST: ALL 12 PASSED (rolled back on purpose)".
do $t$
declare
  v_kinds text[] := array['card', 'question', 'set', 'lesson', 'block', 'practice', 'exam'];
  v_reasons text[] := array['wrong_answer', 'typo', 'unclear', 'translation', 'other'];
  v_ok int := 0; v_admin uuid; v_student uuid; r jsonb; f text; e text; n int; wk date;
  admin_fns text[] := array['select public.god_today()', 'select public.god_days(30)', 'select public.god_system()',
    'select public.god_switches()', 'select public.god_set_switch(''home_ranker'', ''"off"'')',
    'select public.god_set_manual(''play_installs:2026-12-14'', ''5'')', 'select public.god_refresh()'];
begin
  select p.id into v_admin from public.profiles p where p.is_admin order by p.id limit 1;
  select p.id into v_student from public.profiles p where not coalesce(p.is_admin, false) order by p.id limit 1;
  if v_admin is null or v_student is null then raise exception 'GOD FUNCTIONS TEST FAILED (setup: need one admin and one student)'; end if;

  -- T1: grants: anon can call nothing; the job function is service-only; tables stay closed
  foreach f in array array['public.god_today()', 'public.god_days(integer)', 'public.god_system()', 'public.god_switches()',
      'public.god_set_switch(text, jsonb, text)', 'public.god_set_manual(text, jsonb)', 'public.god_refresh(date)',
      'public.god_compute_day(date, boolean, text)', 'public._god_active(date, date)', 'public._god_switch_value(text)'] loop
    if has_function_privilege('anon', f, 'execute') then raise exception 'GOD FUNCTIONS TEST T1 FAILED: anon can call %', f; end if;
  end loop;
  if has_function_privilege('authenticated', 'public.god_compute_day(date, boolean, text)', 'execute')
     or has_function_privilege('authenticated', 'public._god_active(date, date)', 'execute') then
    raise exception 'GOD FUNCTIONS TEST T1 FAILED: students can call an inner function';
  end if;
  -- (and the signed-in role can reach the admin functions: the guard inside decides; after the rollback it cannot)
  if not has_function_privilege('authenticated', 'public.god_today()', 'execute')
     or not has_function_privilege('authenticated', 'public.god_set_switch(text, jsonb, text)', 'execute') then
    raise exception 'GOD FUNCTIONS TEST T1 FAILED: God mode functions are not callable (186 not run or rolled back)';
  end if;
  v_ok := v_ok + 1;

  -- T2: a student gets "not_admin" from every admin function
  perform set_config('request.jwt.claims', json_build_object('sub', v_student)::text, true);
  foreach f in array admin_fns loop
    e := null;
    begin execute f; exception when others then e := sqlerrm; end;
    if e is distinct from 'not_admin' then raise exception 'GOD FUNCTIONS TEST T2 FAILED: student ran "%" (%)', f, e; end if;
  end loop;
  v_ok := v_ok + 1;

  -- T3: signed out (anon claims) gets "not_admin" too
  perform set_config('request.jwt.claims', '{"role": "anon"}', true);
  foreach f in array admin_fns loop
    e := null;
    begin execute f; exception when others then e := sqlerrm; end;
    if e is distinct from 'not_admin' then raise exception 'GOD FUNCTIONS TEST T3 FAILED: signed out ran "%" (%)', f, e; end if;
  end loop;
  v_ok := v_ok + 1;

  -- T4: the admin reads: today tiles, system, switches (7, each with values + danger + back)
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin)::text, true);
  r := public.god_today();
  if r ->> 'ok' <> 'true' or not (r ? 'new_today' and r ? 'active_today' and r ? 'active_week' and r ? 'd7') then
    raise exception 'GOD FUNCTIONS TEST T4 FAILED (today %)', left(r::text, 200); end if;
  r := public.god_system();
  if r ->> 'ok' <> 'true' or (r ->> 'db_bytes')::bigint <= 0 then raise exception 'GOD FUNCTIONS TEST T4 FAILED (system)'; end if;
  r := public.god_switches();
  if jsonb_array_length(r -> 'switches') <> 7
     or exists (select 1 from jsonb_array_elements(r -> 'switches') s where not (s ? 'values' and s ? 'danger' and s ? 'back')) then
    raise exception 'GOD FUNCTIONS TEST T4 FAILED (switches)'; end if;
  v_ok := v_ok + 1;

  -- T5: the whitelist: unknown keys and values are refused; stage4 "auto" is refused; danger needs exactly YES
  if public.god_set_switch('push_enabled', '"on"') ->> 'error' <> 'unknown_key'
     or public.god_set_switch('videos', '"on"') ->> 'error' <> 'unknown_key'
     or public.god_set_switch('home_ranker', '"maybe"') ->> 'error' <> 'bad_value'
     or public.god_set_switch('stage4_models', '"auto"') ->> 'error' <> 'bad_value'
     or public.god_set_switch('content_v2_percent', '33') ->> 'error' <> 'bad_value'
     or public.god_set_switch('brain_mode', '"on"') ->> 'error' <> 'type_yes'
     or public.god_set_switch('brain_mode', '"on"', 'yes') ->> 'error' <> 'type_yes'
     or public.god_set_switch('notif_v2_mode', '"off"', 'Y') ->> 'error' <> 'type_yes'
     or public.god_set_switch('content_v2_percent', '0') ->> 'error' <> 'type_yes' then
    raise exception 'GOD FUNCTIONS TEST T5 FAILED';
  end if;
  v_ok := v_ok + 1;

  -- T6: a change writes the value + one audit row (admin, old, new)
  n := (select count(*) from public.god_switch_audit);
  r := public.god_set_switch('home_ranker', '"on"');
  if r ->> 'ok' <> 'true' or r -> 'new' <> '"on"'::jsonb
     or (select value from public.brain_settings where key = 'home_ranker') <> '"on"'::jsonb then
    raise exception 'GOD FUNCTIONS TEST T6 FAILED (%)', r; end if;
  if (select count(*) from public.god_switch_audit) <> n + 1
     or not exists (select 1 from public.god_switch_audit a where a.admin_id = v_admin and a.key = 'home_ranker'
                     and a.new_value = '"on"'::jsonb and a.old_value is not distinct from r -> 'old') then
    raise exception 'GOD FUNCTIONS TEST T6 FAILED (audit)'; end if;
  v_ok := v_ok + 1;

  -- T7: notif_v2_mode = the 157 pair: off -> old NB reminder on; on -> old NB reminder off; 2 audit rows each
  n := (select count(*) from public.god_switch_audit);
  r := public.god_set_switch('notif_v2_mode', '"off"', 'YES');
  if r ->> 'ok' <> 'true' or (select value ->> 'mode' from public.app_config where key = 'notif_v2') <> 'off'
     or (select value -> 'enabled' from public.app_config where key = 'nb_server_reminder') <> 'true'::jsonb
     or (select count(*) from public.god_switch_audit) <> n + 2 then
    raise exception 'GOD FUNCTIONS TEST T7 FAILED (off %)', r; end if;
  r := public.god_set_switch('notif_v2_mode', '"on"', 'YES');
  if (select value ->> 'mode' from public.app_config where key = 'notif_v2') <> 'on'
     or (select value -> 'enabled' from public.app_config where key = 'nb_server_reminder') <> 'false'::jsonb then
    raise exception 'GOD FUNCTIONS TEST T7 FAILED (on)'; end if;
  v_ok := v_ok + 1;

  -- T8: the Play installs field: Mondays only, whole numbers 0..10 000 000
  wk := date_trunc('week', public.algiers_today())::date;
  r := public.god_set_manual('play_installs:' || wk, '120');
  if r ->> 'ok' <> 'true' then raise exception 'GOD FUNCTIONS TEST T8 FAILED (%)', r; end if;
  if public.god_set_manual('play_installs:' || (wk + 1), '120') ->> 'error' <> 'bad_week'
     or public.god_set_manual('play_installs:' || wk, '-1') ->> 'error' <> 'bad_value'
     or public.god_set_manual('play_installs:' || wk, '1.5') ->> 'error' <> 'bad_value'
     or public.god_set_manual('notes', '"hi"') ->> 'error' <> 'unknown_key'
     or (public.god_days(7) -> 'manual' -> ('play_installs:' || wk)) <> '120'::jsonb then
    raise exception 'GOD FUNCTIONS TEST T8 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T9: the "<10" rule + no ids anywhere in what the admin reads
  if public._god_k(0) <> '0'::jsonb or public._god_k(1) <> '"<10"'::jsonb or public._god_k(9) <> '"<10"'::jsonb
     or public._god_k(10) <> '10'::jsonb or public._god_pct(5, 9) <> 'null'::jsonb or public._god_pct(5, 10) <> '50.0'::jsonb then
    raise exception 'GOD FUNCTIONS TEST T9 FAILED (rule)'; end if;
  r := public.god_compute_day(public.algiers_today() - 1, true, 'job');
  if r ->> 'ok' <> 'true' then raise exception 'GOD FUNCTIONS TEST T9 FAILED (compute %)', r; end if;
  if (public.god_days(30)::text || public.god_today()::text || public.god_system()::text)
       ~* '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' then
    raise exception 'GOD FUNCTIONS TEST T9 FAILED (an id is visible)'; end if;
  v_ok := v_ok + 1;

  -- T10: "Compute now" works once, then waits 10 minutes
  r := public.god_refresh();
  if r ->> 'ok' <> 'true' then raise exception 'GOD FUNCTIONS TEST T10 FAILED (first %)', r; end if;
  r := public.god_refresh();
  if r ->> 'error' is distinct from 'too_soon'
     or not exists (select 1 from public.god_daily where day = public.algiers_today() and computed_by = 'founder') then
    raise exception 'GOD FUNCTIONS TEST T10 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T11: notif_planner accepts "shadow" (the production value), shows it, and "shadow" is the way back
  r := public.god_set_switch('notif_planner', '"rules_v1"');
  r := public.god_set_switch('notif_planner', '"shadow"');
  if r ->> 'ok' <> 'true' or r -> 'new' <> '"shadow"'::jsonb
     or not exists (select 1 from jsonb_array_elements(public.god_switches() -> 'switches') s
                     where s.value ->> 'key' = 'notif_planner' and s.value -> 'value' = '"shadow"'::jsonb
                       and s.value -> 'back' = '"shadow"'::jsonb and s.value -> 'values' = '["rules_v1", "shadow", "brain_v1"]'::jsonb)
     or public.god_set_switch('notif_planner', '"auto"') ->> 'error' <> 'bad_value' then
    raise exception 'GOD FUNCTIONS TEST T11 FAILED (%)', r; end if;
  v_ok := v_ok + 1;

  -- T12: top reported = CONTENT only. A report about a user / a post / a chat message never appears, a typed reason
  -- never appears (only the fixed list), the free-text note never appears.
  insert into public.reports (reporter_id, target_type, target_id, reason, created_at)
    values (v_admin, 'user', v_student::text, 'GODTEST typed reason', now() - interval '1 day');
  begin
    insert into public.content_reports (user_id, target_type, target_id, reason, note, created_at) values
      (v_admin,   'user', v_student::text, 'GODTEST typed reason', 'GODTEST note', now() - interval '1 day'),
      (v_admin,   'post', '1',             'GODTEST typed reason', 'GODTEST note', now() - interval '1 day'),
      (v_student, 'post', '1',             'GODTEST typed reason', 'GODTEST note', now() - interval '1 day');
  exception when others then null;  -- the live table may refuse these kinds: then they cannot exist at all
  end;
  insert into public.content_reports (user_id, target_type, target_id, reason, note, created_at) values
    (v_admin,   'question', '987654321', 'GODTEST typed reason', 'GODTEST note', now() - interval '1 day'),
    (v_student, 'question', '987654321', 'GODTEST typed reason', 'GODTEST note', now() - interval '1 day')
  on conflict do nothing;
  r := public.god_compute_day(public.algiers_today() - 1, true, 'job');
  r := (select g.data -> 'snapshot' -> 'top_reported' from public.god_daily g where g.day = public.algiers_today() - 1);
  if r is null or jsonb_typeof(r) <> 'array'
     or exists (select 1 from jsonb_array_elements(r) x
                 where not (x.value ->> 'kind' = any (v_kinds)) or not (x.value ->> 'reason' = any (v_reasons)))
     or r::text ~ 'GODTEST' or (public.god_days(30)::text ~ 'GODTEST') then
    raise exception 'GOD FUNCTIONS TEST T12 FAILED (%)', left(r::text, 300); end if;
  v_ok := v_ok + 1;

  raise exception 'GOD FUNCTIONS TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
```

## 188_GOD_JOURNEY.sql

```sql
-- 188_GOD_JOURNEY.sql  (FHEMT GOD MODE phase 1.5, 21 Dec 2026) - NEW tables + NEW functions only. Needs 184 + 186.
-- "Building Fhemt" journey (build in public) + the founder's decision log. Changes NO existing function, table,
-- switch or row. The 1.4.0 app never sees any of this.
-- What leaves God mode: ONLY what the founder ticked "public", and only through god_journey_public(p_key) with the
--   journey key (JOURNEY_KEY, typed by the founder; only its sha256 is stored). Weekly totals, "<10" for 1-9 students,
--   every item dated. No ids, no names, no security details, no internal costs, no brain internals.
-- Off switch: journey "enabled" = false (the default) -> {"ok": false, "error": "off"}.
-- Decisions: the marketing agent proposes 2-3 Monday questions (god_decision_propose); the founder presses a Telegram
--   button; the agent forwards it (god_decision_answer: journey key + the founder's chat id). The answer is only
--   written in the log: it never changes the app.
-- Admin-only (profiles.is_admin; "not_admin" for everybody else): god_journey_admin(), god_journey_set(text, jsonb),
--   god_milestone_save(bigint, text, integer, text), god_decision_save(jsonb).
-- Key-only (anon may call; wrong key / off = {"ok": false}): god_journey_public(text), god_decision_propose(text, date, jsonb),
--   god_decision_answer(text, text, integer, bigint).
-- STOPS (changes nothing) if 184/186 have not run. Safe to run twice.
-- Test: 189_TEST_GOD_JOURNEY.sql. Rollback: 188_ROLLBACK_GOD_JOURNEY.sql (revokes; deletes nothing).
-- Expected result (last select): tables = 5 | enabled = false | public_items = 0 | anon_can_read_tables = false |
--   anon_can_call_public = true | students_can_call_admin_guarded = true | ready = true

begin;

do $chk$
begin
  if to_regprocedure('public._god_guard()') is null or to_regprocedure('public._god_active(date, date)') is null
     or to_regclass('public.god_switch_audit') is null then
    raise exception 'STOP: run 184 and 186 first, send this line to Claude. Nothing changed.';
  end if;
end $chk$;

create table if not exists public.god_journey_settings (
  key        text primary key check (key in ('enabled', 'key_hash', 'founder_chat_id', 'start')),
  value      jsonb not null,
  updated_at timestamptz not null default now()
);
insert into public.god_journey_settings (key, value) values ('enabled', 'false'), ('start', '"2026-12-07"')
on conflict (key) do nothing;

-- what may leave God mode: numbers + sections, each with the founder's tick (all OFF at the start)
create table if not exists public.god_journey_items (
  id         text primary key check (id ~ '^[a-z0-9_]{1,40}$'),
  kind       text not null check (kind in ('number', 'section')),
  label      text not null check (length(label) <= 80),
  unit       text not null default '' check (length(unit) <= 10),
  public     boolean not null default false,
  updated_at timestamptz not null default now()
);
insert into public.god_journey_items (id, kind, label, unit) values
  ('weekly_active',  'number',  'Students active this week', ''),
  ('new_students',   'number',  'New students this week', ''),
  ('came_back_d7',   'number',  'New students who came back after 7 days', '%'),
  ('daily5_done',    'number',  'Daily 5 done this week', ''),
  ('nb_players',     'number',  'Night Battle players this week', ''),
  ('plans_finished', 'number',  'Study plans finished this week', ''),
  ('play_installs',  'number',  'Play installs this week', ''),
  ('modules_v2',     'number',  'Subjects with the new lessons', ''),
  ('milestones',     'section', 'Milestones reached', ''),
  ('decisions',      'section', 'Decisions', ''),
  ('problems_fixed', 'section', 'Problems fixed', ''),
  ('switches_changed', 'section', 'Changes switched on or off', '')
on conflict (id) do nothing;

-- one row per finished week (Monday): the totals of the numbers above (already "<10"-safe)
create table if not exists public.god_journey_weeks (
  week_start  date primary key check (extract(isodow from week_start) = 1),
  numbers     jsonb not null check (jsonb_typeof(numbers) = 'object' and octet_length(numbers::text) <= 4000),
  computed_at timestamptz not null default now()
);

create table if not exists public.god_milestones (
  id         bigint generated always as identity primary key,
  metric     text not null references public.god_journey_items(id),
  threshold  integer not null check (threshold between 1 and 100000000),
  title      text not null check (length(title) between 1 and 120),
  reached_on date,
  created_at timestamptz not null default now()
);

create table if not exists public.god_decisions (
  id          text primary key check (id ~ '^[A-Za-z0-9_-]{1,40}$'),
  week        date,
  source      text not null default 'founder' check (source in ('founder', 'ai')),
  question    text not null check (length(question) between 1 and 300),
  options     jsonb not null check (jsonb_typeof(options) = 'array' and jsonb_array_length(options) between 0 and 3),
  why_asked   text check (why_asked is null or length(why_asked) <= 300),
  choice      smallint check (choice is null or choice between 0 and 2),
  chosen_at   timestamptz,
  why         text check (why is null or length(why) <= 300),
  metric      text references public.god_journey_items(id),
  metric_before jsonb,
  outcome     text check (outcome is null or length(outcome) <= 300),
  outcome_at  timestamptz,
  public      boolean not null default false,
  created_at  timestamptz not null default now()
);
create index if not exists god_decisions_week on public.god_decisions (week);

do $g$
declare t text;
begin
  foreach t in array array['god_journey_settings', 'god_journey_items', 'god_journey_weeks', 'god_milestones', 'god_decisions'] loop
    execute format('alter table public.%I enable row level security', t);       -- no policy: functions only
    execute format('revoke all on table public.%I from public, anon, authenticated', t);
    if exists (select 1 from pg_roles where rolname = 'service_role') then
      execute format('grant all on table public.%I to service_role', t);
    end if;
  end loop;
end $g$;

-- ---------------------------------------------------------------------------------------------------- helpers
create or replace function public._god_jset(k text)
returns jsonb language sql stable security definer set search_path = public as $$
  select s.value from public.god_journey_settings s where s.key = k
$$;

-- the journey key is right (and set). Constant work: sha256 of the given key vs the stored hex.
create or replace function public._god_key_ok(p_key text)
returns boolean language sql stable security definer set search_path = public as $$
  select p_key is not null and length(p_key) between 24 and 200
     and coalesce(public._god_jset('key_hash') #>> '{}', '') = encode(sha256(convert_to(p_key, 'UTF8')), 'hex')
$$;

-- the totals of one finished week (Monday..Sunday). Counts of students go through _god_k ("<10").
create or replace function public._god_week_numbers(w date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r jsonb := '{}'::jsonb; n bigint; c bigint; d jsonb;
begin
  select count(distinct x.user_id) into n from public._god_active(w, w + 6) x;
  r := r || jsonb_build_object('weekly_active', public._god_k(n));
  begin
    execute 'select count(*) from public.profiles p where p.created_at >= $1 and p.created_at < $2'
      into n using public._god_t0(w), public._god_t0(w + 7);
    r := r || jsonb_build_object('new_students', public._god_k(n));
  exception when others then null;
  end;
  -- came back: sign-ups of the week before, learned on day 7-13 after their sign-up
  begin
    execute 'with c as (select p.id, (p.created_at at time zone ''Africa/Algiers'')::date d from public.profiles p
                         where p.created_at >= $1 and p.created_at < $2),
                  act as (select distinct x.user_id, x.day from public._god_active($3, $4) x)
             select count(*), count(*) filter (where exists (select 1 from act where act.user_id = c.id
                                                               and act.day between c.d + 7 and c.d + 13)) from c'
      into c, n using public._god_t0(w - 7), public._god_t0(w), w, w + 6;
    r := r || jsonb_build_object('came_back_d7', public._god_pct(n, c));
  exception when others then null;
  end;
  begin
    execute 'select count(*) from public.kl_daily5_results where day between $1 and $2' into n using w, w + 6;
    r := r || jsonb_build_object('daily5_done', public._god_k(n));
  exception when others then null;
  end;
  begin
    execute 'select count(distinct r.user_id) from public.live_results r join public.kl_live_games g on g.game_id = r.game_id
              where g.finished_at >= $1 and g.finished_at < $2' into n using public._god_t0(w), public._god_t0(w + 7);
    r := r || jsonb_build_object('nb_players', public._god_k(n));
  exception when others then null;
  end;
  select coalesce(sum((s.flags ->> 'plan_done')::int), 0), count(distinct s.user_id) filter (where (s.flags ->> 'plan_done')::int > 0)
    into n, c from public.kl_app_seen s where s.day between w and w + 6;
  r := r || jsonb_build_object('plans_finished', case when c >= 10 then to_jsonb(n) else public._god_k(c) end);
  select m.value into d from public.god_manual m where m.key = 'play_installs:' || w;
  if d is not null then r := r || jsonb_build_object('play_installs', d); end if;
  begin
    execute 'select count(*) from public.content_v2_releases where state = ''live''' into n;
    r := r || jsonb_build_object('modules_v2', n);
  exception when others then null;
  end;
  return r;
end $$;

-- the saved totals of a finished week (computed once; the current week is never published)
create or replace function public._god_week(w date)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare v jsonb; m record;
begin
  if w + 6 >= public.algiers_today() then return null; end if;
  select g.numbers into v from public.god_journey_weeks g where g.week_start = w;
  if v is null then
    v := public._god_week_numbers(w);
    insert into public.god_journey_weeks (week_start, numbers) values (w, v) on conflict (week_start) do nothing;
    -- milestones the week reached (a "<10" never reaches a threshold)
    for m in select * from public.god_milestones where reached_on is null loop
      if jsonb_typeof(v -> m.metric) = 'number' and (v ->> m.metric)::numeric >= m.threshold then
        update public.god_milestones set reached_on = w + 6 where id = m.id;
      end if;
    end loop;
  end if;
  return v;
end $$;

-- safe public titles (never the alert text; unknown kinds are never published)
create or replace function public._god_problem_title(k text)
returns text language sql immutable set search_path = public as $$
  select case
    when k like 'tg\_%' then 'A Telegram post was late; it was retried automatically'
    when k like 'daily5\_%' then 'A Daily 5 file was missing; backup questions were used'
    when k = 'horizon_short' then 'Content preparation fell behind and caught up automatically'
    when k = 'check_failed' then 'A daily content check failed and was fixed'
    when k = 'home_down' then 'The Home service had a short outage; the app showed the saved Home'
    when k = 'pushes_zero' then 'Reminder pushes stopped for a day and were fixed'
  end
$$;

create or replace function public._god_switch_title(k text, v jsonb)
returns text language sql immutable set search_path = public as $$
  select case k
    when 'content_v2_percent' then 'New lessons for ' || (v #>> '{}') || '% of students'
    when 'brain_mode' then 'Study plan: ' || case v #>> '{}' when 'on' then 'on for everybody' when 'testers' then 'test accounts only' else 'off' end
    when 'home_ranker' then 'Personal Home order: ' || (v #>> '{}')
    when 'notif_planner' then 'Smarter reminder times: ' || case v #>> '{}' when 'brain_v1' then 'on' else 'off' end
    when 'notif_v2_mode' then 'New notifications: ' || (v #>> '{}')
  end
$$;

-- automatic "what happened" for a decision with a metric: 14+ days after the choice, before vs the last finished week
create or replace function public._god_decision_auto(p_id text)
returns void language plpgsql volatile security definer set search_path = public as $$
declare d record; w date; v jsonb;
begin
  select * into d from public.god_decisions where id = p_id;
  if d.id is null or d.metric is null or d.chosen_at is null or d.outcome is not null
     or d.chosen_at > now() - interval '14 days' then return; end if;
  w := date_trunc('week', public.algiers_today())::date - 7;
  v := public._god_week(w) -> d.metric;
  if v is null then return; end if;
  update public.god_decisions
     set outcome = (select label from public.god_journey_items where id = d.metric) || ': '
                   || coalesce(d.metric_before #>> '{}', '?') || ' before, ' || (v #>> '{}') || ' in the week of ' || w
                   || ' (automatic check)',
         outcome_at = now()
   where id = p_id;
end $$;

-- ---------------------------------------------------------------------------------------------------- key-only (anon)
create or replace function public.god_journey_public(p_key text)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare
  t date := public.algiers_today();
  w date := date_trunc('week', t)::date - 7;          -- the last finished week
  v_start date := coalesce((public._god_jset('start') #>> '{}')::date, date '2026-12-07');
  cur jsonb; prev jsonb; nums jsonb := '[]'::jsonb; hist jsonb := '[]'::jsonb; it record; i int; v jsonb; h jsonb;
  pub text[];
begin
  if coalesce(public._god_jset('enabled'), 'false'::jsonb) <> 'true'::jsonb then return jsonb_build_object('ok', false, 'error', 'off'); end if;
  if not public._god_key_ok(p_key) then return jsonb_build_object('ok', false); end if;
  select coalesce(array_agg(id), '{}') into pub from public.god_journey_items where public;
  cur := coalesce(public._god_week(w), '{}'::jsonb);
  prev := coalesce(public._god_week(w - 7), '{}'::jsonb);
  for it in select * from public.god_journey_items where public and kind = 'number' order by id loop
    if cur ? it.id then
      nums := nums || jsonb_build_array(jsonb_build_object('id', it.id, 'label', it.label, 'value', cur -> it.id,
                'prev', prev -> it.id, 'unit', it.unit));
    end if;
  end loop;
  for i in 1..12 loop
    h := public._god_week(w - 7 * (i - 1));
    if h is null then continue; end if;
    for it in select * from public.god_journey_items where public and kind = 'number' loop
      if h ? it.id then
        hist := hist || jsonb_build_array(jsonb_build_object('week_start', w - 7 * (i - 1), 'id', it.id, 'value', h -> it.id));
      end if;
    end loop;
  end loop;
  return jsonb_build_object('ok', true, 'week_start', w, 'week_number', greatest(1, (w - date_trunc('week', v_start)::date) / 7 + 1),
    'numbers', nums, 'history', hist,
    'milestones', case when 'milestones' = any (pub) then coalesce((select jsonb_agg(jsonb_build_object('date', m.reached_on, 'title', m.title)
        order by m.reached_on desc) from public.god_milestones m where m.reached_on is not null and m.reached_on > w - 84), '[]') else '[]' end,
    'decisions', case when 'decisions' = any (pub) then coalesce((select jsonb_agg(jsonb_build_object(
        'date', (d.chosen_at at time zone 'Africa/Algiers')::date,
        'title', d.question || ' -> ' || coalesce(d.options ->> d.choice::int, ''),
        'why', coalesce(d.why, ''), 'outcome', coalesce(d.outcome, '')) order by d.chosen_at desc)
        from public.god_decisions d where d.public and d.choice is not null and d.chosen_at > now() - interval '84 days'), '[]') else '[]' end,
    'problems_fixed', case when 'problems_fixed' = any (pub) then coalesce((select jsonb_agg(jsonb_build_object('date', x.day, 'title', x.title)
        order by x.day desc) from (select max(a.day) as day, public._god_problem_title(a.key) as title from public.kl_autopilot_alerts a
         where a.fixed and a.day between w - 77 and w + 6 and public._god_problem_title(a.key) is not null
         group by 2, date_trunc('week', a.day)) x), '[]') else '[]' end,
    'switches_changed', case when 'switches_changed' = any (pub) then coalesce((select jsonb_agg(jsonb_build_object(
        'date', (s.at at time zone 'Africa/Algiers')::date, 'title', public._god_switch_title(s.key, s.new_value)) order by s.at desc)
        from public.god_switch_audit s where s.at > now() - interval '84 days' and public._god_switch_title(s.key, s.new_value) is not null), '[]') else '[]' end);
end $$;

create or replace function public.god_decision_propose(p_key text, p_week date, p_questions jsonb)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare q jsonb; ids jsonb := '[]'::jsonb; v_qid text; o jsonb;
begin
  if coalesce(public._god_jset('enabled'), 'false'::jsonb) <> 'true'::jsonb then return jsonb_build_object('ok', false, 'error', 'off'); end if;
  if not public._god_key_ok(p_key) then return jsonb_build_object('ok', false); end if;
  if p_week is null or extract(isodow from p_week) <> 1 or p_week > public.algiers_today() + 7 or p_week < public.algiers_today() - 14 then
    return jsonb_build_object('ok', false, 'error', 'bad_week');
  end if;
  -- the same week again: the ids already made (idempotent)
  if exists (select 1 from public.god_decisions where week = p_week and source = 'ai') then
    return jsonb_build_object('ok', true, 'ids', (select jsonb_agg(d.id order by d.created_at, d.id) from public.god_decisions d
                                                  where d.week = p_week and d.source = 'ai'));
  end if;
  if p_questions is null or jsonb_typeof(p_questions) <> 'array' or jsonb_array_length(p_questions) not between 1 and 3 then
    return jsonb_build_object('ok', false, 'error', 'bad_questions');
  end if;
  for q in select e.value from jsonb_array_elements(p_questions) with ordinality e order by e.ordinality loop
    o := q -> 'options';
    if jsonb_typeof(q -> 'question') <> 'string' or length(q ->> 'question') not between 1 and 300
       or jsonb_typeof(o) <> 'array' or jsonb_array_length(o) not between 2 and 3
       or exists (select 1 from jsonb_array_elements(o) x where jsonb_typeof(x.value) <> 'string' or length(x.value #>> '{}') not between 1 and 80)
       or length(coalesce(q ->> 'why', '')) > 300 then
      return jsonb_build_object('ok', false, 'error', 'bad_questions');
    end if;
  end loop;
  for q in select e.value from jsonb_array_elements(p_questions) with ordinality e order by e.ordinality loop
    v_qid := 'q_' || substr(md5(random()::text || clock_timestamp()::text), 1, 10);
    insert into public.god_decisions (id, week, source, question, options, why_asked, created_at)
      values (v_qid, p_week, 'ai', q ->> 'question', q -> 'options', nullif(q ->> 'why', ''), clock_timestamp());
    ids := ids || to_jsonb(v_qid);
  end loop;
  return jsonb_build_object('ok', true, 'ids', ids);
end $$;

create or replace function public.god_decision_answer(p_key text, p_id text, p_option integer, p_from_id bigint)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare d record;
begin
  if coalesce(public._god_jset('enabled'), 'false'::jsonb) <> 'true'::jsonb then return jsonb_build_object('ok', false, 'error', 'off'); end if;
  if not public._god_key_ok(p_key) then return jsonb_build_object('ok', false); end if;
  if p_from_id is null or (public._god_jset('founder_chat_id') #>> '{}') is distinct from p_from_id::text then
    return jsonb_build_object('ok', false, 'error', 'not_founder');
  end if;
  select * into d from public.god_decisions where id = p_id;
  if d.id is null then return jsonb_build_object('ok', false, 'error', 'unknown_id'); end if;
  if p_option is null or p_option < 0 or p_option >= jsonb_array_length(d.options) then
    return jsonb_build_object('ok', false, 'error', 'bad_option');
  end if;
  update public.god_decisions set choice = p_option, chosen_at = now(),
         metric_before = case when metric is not null then public._god_week(date_trunc('week', public.algiers_today())::date - 7) -> metric end
   where id = p_id;
  return jsonb_build_object('ok', true, 'id', p_id, 'option', d.options ->> p_option);
end $$;

-- ---------------------------------------------------------------------------------------------------- admin
create or replace function public.god_journey_admin()
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare d record;
begin
  perform public._god_guard();
  for d in select id from public.god_decisions where outcome is null and metric is not null and chosen_at < now() - interval '14 days' loop
    perform public._god_decision_auto(d.id);
  end loop;
  return jsonb_build_object('ok', true,
    'enabled', coalesce(public._god_jset('enabled'), 'false'::jsonb),
    'has_key', public._god_jset('key_hash') is not null,
    'has_chat', public._god_jset('founder_chat_id') is not null,
    'start', public._god_jset('start'),
    'items', (select jsonb_agg(jsonb_build_object('id', i.id, 'kind', i.kind, 'label', i.label, 'unit', i.unit, 'public', i.public)
                order by i.kind, i.id) from public.god_journey_items i),
    'last_week', (select jsonb_build_object('week_start', g.week_start, 'numbers', g.numbers) from public.god_journey_weeks g
                   order by g.week_start desc limit 1),
    'milestones', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'metric', m.metric, 'threshold', m.threshold,
                    'title', m.title, 'reached_on', m.reached_on) order by m.id) from public.god_milestones m), '[]'),
    'decisions', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'week', x.week, 'source', x.source, 'question', x.question,
                    'options', x.options, 'why_asked', x.why_asked, 'choice', x.choice, 'chosen_at', x.chosen_at, 'why', x.why,
                    'metric', x.metric, 'outcome', x.outcome, 'public', x.public, 'created_at', x.created_at) order by x.created_at desc)
                  from (select * from public.god_decisions order by created_at desc limit 60) x), '[]'));
end $$;

-- p_what: enabled (true/false) | key (text, 24-200 chars, only its sha256 is kept) | founder_chat_id (a number) |
--         start (a Monday) | tick:<item id> (true/false)
create or replace function public.god_journey_set(p_what text, p_value jsonb)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare v_old jsonb; v_new jsonb;
begin
  perform public._god_guard();
  if p_what = 'enabled' and jsonb_typeof(p_value) = 'boolean' then
    v_old := public._god_jset('enabled'); v_new := p_value;
    insert into public.god_journey_settings (key, value) values ('enabled', p_value)
      on conflict (key) do update set value = excluded.value, updated_at = now();
  elsif p_what = 'key' and jsonb_typeof(p_value) = 'string' and length(p_value #>> '{}') between 24 and 200 then
    v_old := case when public._god_jset('key_hash') is null then null else '"(set)"'::jsonb end; v_new := '"(new key)"';
    insert into public.god_journey_settings (key, value)
      values ('key_hash', to_jsonb(encode(sha256(convert_to(p_value #>> '{}', 'UTF8')), 'hex')))
      on conflict (key) do update set value = excluded.value, updated_at = now();
  elsif p_what = 'founder_chat_id' and jsonb_typeof(p_value) = 'number' and (p_value #>> '{}') ~ '^-?[0-9]{1,20}$' then
    v_old := case when public._god_jset('founder_chat_id') is null then null else '"(set)"'::jsonb end; v_new := '"(set)"';
    insert into public.god_journey_settings (key, value) values ('founder_chat_id', to_jsonb(p_value #>> '{}'))
      on conflict (key) do update set value = excluded.value, updated_at = now();
  elsif p_what = 'start' and jsonb_typeof(p_value) = 'string' and (p_value #>> '{}') ~ '^\d{4}-\d{2}-\d{2}$'
        and extract(isodow from (p_value #>> '{}')::date) = 1 then
    v_old := public._god_jset('start'); v_new := p_value;
    insert into public.god_journey_settings (key, value) values ('start', p_value)
      on conflict (key) do update set value = excluded.value, updated_at = now();
  elsif p_what like 'tick:%' and jsonb_typeof(p_value) = 'boolean'
        and exists (select 1 from public.god_journey_items where id = substr(p_what, 6)) then
    select to_jsonb(public) into v_old from public.god_journey_items where id = substr(p_what, 6);
    v_new := p_value;
    update public.god_journey_items set public = (p_value = 'true'::jsonb), updated_at = now() where id = substr(p_what, 6);
  else
    return jsonb_build_object('ok', false, 'error', 'bad_value');
  end if;
  insert into public.god_switch_audit (admin_id, key, old_value, new_value, note)
    values (auth.uid(), left('journey:' || p_what, 60), v_old, v_new, 'journey');
  return jsonb_build_object('ok', true);
end $$;

-- add (p_id null) / change / remove (p_threshold null) a milestone
create or replace function public.god_milestone_save(p_id bigint, p_metric text, p_threshold integer, p_title text)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
begin
  perform public._god_guard();
  if p_id is not null and p_threshold is null then
    delete from public.god_milestones where id = p_id;
    return jsonb_build_object('ok', true);
  end if;
  if not exists (select 1 from public.god_journey_items where id = p_metric and kind = 'number')
     or p_threshold is null or p_threshold < 1 or p_threshold > 100000000
     or p_title is null or length(trim(p_title)) not between 1 and 120 then
    return jsonb_build_object('ok', false, 'error', 'bad_value');
  end if;
  if p_id is null then
    insert into public.god_milestones (metric, threshold, title) values (p_metric, p_threshold, trim(p_title));
  else
    update public.god_milestones set metric = p_metric, threshold = p_threshold, title = trim(p_title), reached_on = null where id = p_id;
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- the founder writes / edits a decision: p = {id?, question, options[], choice?, why?, metric?, outcome?, public?}
create or replace function public.god_decision_save(p jsonb)
returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare v_id text := p ->> 'id'; d record; ch int;
begin
  perform public._god_guard();
  if p is null or jsonb_typeof(p) <> 'object' then return jsonb_build_object('ok', false, 'error', 'bad_value'); end if;
  if v_id is not null then
    select * into d from public.god_decisions where id = v_id;
    if d.id is null then return jsonb_build_object('ok', false, 'error', 'unknown_id'); end if;
  end if;
  if (p ? 'question' and (jsonb_typeof(p -> 'question') <> 'string' or length(p ->> 'question') not between 1 and 300))
     or (p ? 'options' and (jsonb_typeof(p -> 'options') <> 'array' or jsonb_array_length(p -> 'options') > 3
         or exists (select 1 from jsonb_array_elements(p -> 'options') x where jsonb_typeof(x.value) <> 'string' or length(x.value #>> '{}') not between 1 and 80)))
     or (p ? 'why' and length(coalesce(p ->> 'why', '')) > 300) or (p ? 'outcome' and length(coalesce(p ->> 'outcome', '')) > 300)
     or (p ? 'metric' and p ->> 'metric' is not null and not exists (select 1 from public.god_journey_items where id = p ->> 'metric' and kind = 'number'))
     or (p ? 'public' and jsonb_typeof(p -> 'public') <> 'boolean') then
    return jsonb_build_object('ok', false, 'error', 'bad_value');
  end if;
  if v_id is null then
    if not (p ? 'question') then return jsonb_build_object('ok', false, 'error', 'bad_value'); end if;
    v_id := 'f_' || substr(md5(random()::text || clock_timestamp()::text), 1, 10);
    insert into public.god_decisions (id, week, source, question, options)
      values (v_id, date_trunc('week', public.algiers_today())::date, 'founder', p ->> 'question', coalesce(p -> 'options', '[]'));
    select * into d from public.god_decisions where id = v_id;
  end if;
  ch := case when p ? 'choice' and jsonb_typeof(p -> 'choice') = 'number' then (p ->> 'choice')::int end;
  if ch is not null and (ch < 0 or ch >= jsonb_array_length(coalesce(p -> 'options', d.options))) then
    return jsonb_build_object('ok', false, 'error', 'bad_option');
  end if;
  update public.god_decisions set
    question = coalesce(p ->> 'question', question),
    options = coalesce(p -> 'options', options),
    choice = case when p ? 'choice' then ch else choice end,
    chosen_at = case when p ? 'choice' and ch is not null and ch is distinct from choice then now()
                     when p ? 'choice' and ch is null then null else chosen_at end,
    why = case when p ? 'why' then nullif(p ->> 'why', '') else why end,
    metric = case when p ? 'metric' then p ->> 'metric' else metric end,
    outcome = case when p ? 'outcome' then nullif(p ->> 'outcome', '') else outcome end,
    outcome_at = case when p ? 'outcome' then now() else outcome_at end,
    public = case when p ? 'public' then (p -> 'public') = 'true'::jsonb else public end
  where id = v_id;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

-- grants
do $g$
declare f text;
begin
  foreach f in array array['public._god_jset(text)', 'public._god_key_ok(text)', 'public._god_week_numbers(date)', 'public._god_week(date)',
                           'public._god_problem_title(text)', 'public._god_switch_title(text, jsonb)', 'public._god_decision_auto(text)'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['public.god_journey_public(text)', 'public.god_decision_propose(text, date, jsonb)',
                           'public.god_decision_answer(text, text, integer, bigint)'] loop
    -- service_role ONLY (advisor, 21 Dec): the marketing job calls them with SUPABASE_SECRET_KEY; the key hash and
    -- the founder chat id inside stay as a second lock
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
  foreach f in array array['public.god_journey_admin()', 'public.god_journey_set(text, jsonb)',
                           'public.god_milestone_save(bigint, text, integer, text)', 'public.god_decision_save(jsonb)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $g$;

commit;

select (select count(*) from pg_tables where schemaname = 'public' and tablename in
         ('god_journey_settings', 'god_journey_items', 'god_journey_weeks', 'god_milestones', 'god_decisions')) as tables,
  public._god_jset('enabled') as enabled,
  (select count(*) from public.god_journey_items where public) as public_items,
  has_table_privilege('anon', 'public.god_decisions', 'select') or has_table_privilege('anon', 'public.god_journey_settings', 'select') as anon_can_read_tables,
  (has_function_privilege('anon', 'public.god_journey_public(text)', 'execute')
   or has_function_privilege('authenticated', 'public.god_journey_public(text)', 'execute')) as apps_can_call_public,
  has_function_privilege('service_role', 'public.god_journey_public(text)', 'execute') as service_can_call_public,
  has_function_privilege('authenticated', 'public.god_journey_admin()', 'execute') as students_can_call_admin_guarded,
  (to_regprocedure('public.god_decision_save(jsonb)') is not null
   and not has_function_privilege('anon', 'public.god_journey_admin()', 'execute')
   and not has_function_privilege('anon', 'public.god_decision_answer(text, text, integer, bigint)', 'execute')
   and not has_function_privilege('authenticated', 'public.god_decision_answer(text, text, integer, bigint)', 'execute')
   and has_function_privilege('service_role', 'public.god_decision_answer(text, text, integer, bigint)', 'execute')
   and not has_function_privilege('anon', 'public._god_week(date)', 'execute')) as ready;
```

## 189_TEST_GOD_JOURNEY.sql

```sql
-- 189_TEST_GOD_JOURNEY.sql - run AFTER 188 (any time). Changes nothing (ends with an error on purpose, so every change
-- made by the test is rolled back: settings, ticks, decisions, milestones). Uses one existing admin and one student
-- account for a moment. Expected last line: "GOD JOURNEY TEST: ALL 10 PASSED (rolled back on purpose)".
do $t$
declare
  v_ok int := 0; v_admin uuid; v_student uuid; r jsonb; e text; f text; ids jsonb; k text := 'test-journey-key-0123456789-abcdef';
  qs jsonb := '[{"question": "Push the Night Battle earlier?", "options": ["21:00", "22:00"], "why": "players leave late"},
               {"question": "Next subject for new lessons?", "options": ["Physics", "Science", "French"]}]';
  monday date := date_trunc('week', public.algiers_today())::date;
begin
  select p.id into v_admin from public.profiles p where p.is_admin order by p.id limit 1;
  select p.id into v_student from public.profiles p where not coalesce(p.is_admin, false) order by p.id limit 1;
  if v_admin is null or v_student is null then raise exception 'GOD JOURNEY TEST FAILED (setup: need one admin and one student)'; end if;

  -- T1 grants: the 3 key functions = service_role ONLY (not anon, not students); admin functions not for anon; tables closed
  foreach f in array array['public.god_journey_public(text)', 'public.god_decision_propose(text, date, jsonb)',
                           'public.god_decision_answer(text, text, integer, bigint)'] loop
    if has_function_privilege('anon', f, 'execute') or has_function_privilege('authenticated', f, 'execute')
       or not has_function_privilege('service_role', f, 'execute') then
      raise exception 'GOD JOURNEY TEST T1 FAILED (grants of %)', f;
    end if;
  end loop;
  if has_function_privilege('anon', 'public.god_journey_admin()', 'execute')
     or has_function_privilege('anon', 'public.god_decision_save(jsonb)', 'execute')
     or has_function_privilege('anon', 'public._god_week(date)', 'execute')
     or has_function_privilege('authenticated', 'public._god_key_ok(text)', 'execute')
     or has_table_privilege('anon', 'public.god_decisions', 'select') or has_table_privilege('authenticated', 'public.god_journey_settings', 'select') then
    raise exception 'GOD JOURNEY TEST T1 FAILED (grants)';
  end if;
  v_ok := v_ok + 1;

  -- T2 a student gets not_admin from every admin function
  perform set_config('request.jwt.claims', json_build_object('sub', v_student)::text, true);
  foreach f in array array['select public.god_journey_admin()', 'select public.god_journey_set(''enabled'', ''true'')',
      'select public.god_milestone_save(null, ''weekly_active'', 100, ''x'')', 'select public.god_decision_save(''{"question": "x"}'')'] loop
    e := null;
    begin execute f; exception when others then e := sqlerrm; end;
    if e is distinct from 'not_admin' then raise exception 'GOD JOURNEY TEST T2 FAILED: student ran "%" (%)', f, e; end if;
  end loop;
  v_ok := v_ok + 1;

  -- T3 off by default (or switched off): every key function says "off"
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin)::text, true);
  perform public.god_journey_set('enabled', 'false');
  if public.god_journey_public(k) ->> 'error' <> 'off' or public.god_decision_propose(k, monday, qs) ->> 'error' <> 'off'
     or public.god_decision_answer(k, 'x', 0, 1) ->> 'error' <> 'off' then
    raise exception 'GOD JOURNEY TEST T3 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T4 the admin sets it up; only a hash of the key is kept; every setting is in the audit
  if public.god_journey_set('key', '"short"') ->> 'error' <> 'bad_value'
     or public.god_journey_set('key', to_jsonb(k)) ->> 'ok' <> 'true'
     or public.god_journey_set('founder_chat_id', '123456789') ->> 'ok' <> 'true'
     or public.god_journey_set('enabled', 'true') ->> 'ok' <> 'true'
     or public.god_journey_set('tick:weekly_active', 'true') ->> 'ok' <> 'true'
     or public.god_journey_set('tick:decisions', 'true') ->> 'ok' <> 'true'
     or public.god_journey_set('tick:nobody', 'true') ->> 'error' <> 'bad_value' then
    raise exception 'GOD JOURNEY TEST T4 FAILED (set)'; end if;
  if (select value #>> '{}' from public.god_journey_settings where key = 'key_hash') !~ '^[0-9a-f]{64}$'
     or exists (select 1 from public.god_journey_settings where value::text like '%' || k || '%')
     or exists (select 1 from public.god_switch_audit where coalesce(new_value::text, '') like '%' || k || '%') then
    raise exception 'GOD JOURNEY TEST T4 FAILED (the key is stored in clear)'; end if;
  v_ok := v_ok + 1;

  -- T5 the public snapshot: wrong key = nothing; right key = ONLY ticked items, no ids, counts number / "<10"
  perform set_config('request.jwt.claims', '{"role": "anon"}', true);
  r := public.god_journey_public('wrong-key-wrong-key-wrong-key');
  if r <> '{"ok": false}'::jsonb then raise exception 'GOD JOURNEY TEST T5 FAILED (wrong key %)', r; end if;
  r := public.god_journey_public(k);
  if r ->> 'ok' <> 'true' or extract(isodow from (r ->> 'week_start')::date) <> 1 or (r ->> 'week_start')::date >= monday then
    raise exception 'GOD JOURNEY TEST T5 FAILED (%)', left(r::text, 200); end if;
  if exists (select 1 from jsonb_array_elements(r -> 'numbers') x where x.value ->> 'id' <> 'weekly_active')
     or exists (select 1 from jsonb_array_elements(r -> 'history') x where x.value ->> 'id' <> 'weekly_active')
     or jsonb_array_length(r -> 'switches_changed') > 0 or jsonb_array_length(r -> 'problems_fixed') > 0
     or jsonb_array_length(r -> 'milestones') > 0 then
    raise exception 'GOD JOURNEY TEST T5 FAILED (an unticked item left God mode)'; end if;
  if exists (select 1 from jsonb_array_elements(r -> 'numbers') x where jsonb_typeof(x.value -> 'value') not in ('number', 'null')
               and x.value -> 'value' <> '"<10"'::jsonb)
     or r::text ~* '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}' then
    raise exception 'GOD JOURNEY TEST T5 FAILED (privacy)'; end if;
  v_ok := v_ok + 1;

  -- T6 Monday questions: only a Monday, 2-3 options, the same week again = the same ids
  if public.god_decision_propose(k, monday + 1, qs) ->> 'error' <> 'bad_week'
     or public.god_decision_propose(k, monday, '[{"question": "x", "options": ["a"]}]') ->> 'error' <> 'bad_questions'
     or public.god_decision_propose(k, monday, '[{"question": "x", "options": ["a","b","c","d"]}]') ->> 'error' <> 'bad_questions'
     or public.god_decision_propose('wrong-key-wrong-key-wrong-key', monday, qs) ->> 'ok' <> 'false' then
    raise exception 'GOD JOURNEY TEST T6 FAILED (checks)'; end if;
  r := public.god_decision_propose(k, monday, qs);
  ids := r -> 'ids';
  if r ->> 'ok' <> 'true' or jsonb_array_length(ids) <> 2 or exists (select 1 from jsonb_array_elements_text(ids) x where x.value !~ '^[A-Za-z0-9_-]{1,40}$')
     or public.god_decision_propose(k, monday, qs) -> 'ids' <> ids then
    raise exception 'GOD JOURNEY TEST T6 FAILED (%)', r; end if;
  v_ok := v_ok + 1;

  -- T7 the answer: only from the founder's chat id, with the key, a real option
  if public.god_decision_answer(k, ids ->> 0, 0, 999) ->> 'error' <> 'not_founder'
     or public.god_decision_answer('wrong-key-wrong-key-wrong-key', ids ->> 0, 0, 123456789) ->> 'ok' <> 'false'
     or public.god_decision_answer(k, ids ->> 0, 2, 123456789) ->> 'error' <> 'bad_option'
     or public.god_decision_answer(k, 'q_nothere', 0, 123456789) ->> 'error' <> 'unknown_id' then
    raise exception 'GOD JOURNEY TEST T7 FAILED (checks)'; end if;
  r := public.god_decision_answer(k, ids ->> 0, 1, 123456789);
  if r ->> 'option' <> '22:00' or (select choice from public.god_decisions where id = ids ->> 0) <> 1 then
    raise exception 'GOD JOURNEY TEST T7 FAILED (%)', r; end if;
  v_ok := v_ok + 1;

  -- T8 the decision log: a chosen decision leaves God mode only when the founder ticks it public
  r := public.god_journey_public(k);
  if jsonb_array_length(r -> 'decisions') <> 0 then raise exception 'GOD JOURNEY TEST T8 FAILED (not public yet)'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin)::text, true);
  if public.god_decision_save(jsonb_build_object('id', ids ->> 0, 'why', 'test', 'public', true, 'outcome', 'more players')) ->> 'ok' <> 'true'
     or public.god_decision_save('{"question": ""}') ->> 'error' <> 'bad_value'
     or public.god_decision_save(jsonb_build_object('id', ids ->> 1, 'choice', 3)) ->> 'error' <> 'bad_option' then
    raise exception 'GOD JOURNEY TEST T8 FAILED (save)'; end if;
  r := public.god_journey_public(k);
  if (r -> 'decisions' -> 0 ->> 'title') <> 'Push the Night Battle earlier? -> 22:00' or (r -> 'decisions' -> 0 ->> 'outcome') <> 'more players' then
    raise exception 'GOD JOURNEY TEST T8 FAILED (%)', r -> 'decisions'; end if;
  r := public.god_decision_save('{"question": "Start a TikTok?", "options": ["yes", "later"], "choice": 1}');
  if r ->> 'ok' <> 'true' or (select source from public.god_decisions where id = r ->> 'id') <> 'founder' then
    raise exception 'GOD JOURNEY TEST T8 FAILED (new)'; end if;
  v_ok := v_ok + 1;

  -- T9 milestones: only number items, threshold 1..100 000 000, a title
  if public.god_milestone_save(null, 'weekly_active', 100, 'First 100 weekly students') ->> 'ok' <> 'true'
     or public.god_milestone_save(null, 'decisions', 100, 'x') ->> 'error' <> 'bad_value'
     or public.god_milestone_save(null, 'weekly_active', 0, 'x') ->> 'error' <> 'bad_value'
     or public.god_milestone_save(null, 'weekly_active', 5, '') ->> 'error' <> 'bad_value'
     or jsonb_array_length(public.god_journey_admin() -> 'milestones') < 1 then
    raise exception 'GOD JOURNEY TEST T9 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T10 the off switch stops everything at once
  perform public.god_journey_set('enabled', 'false');
  if public.god_journey_public(k) ->> 'error' <> 'off' or public.god_decision_answer(k, ids ->> 1, 0, 123456789) ->> 'error' <> 'off' then
    raise exception 'GOD JOURNEY TEST T10 FAILED'; end if;
  v_ok := v_ok + 1;

  raise exception 'GOD JOURNEY TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
```

## 190_GOD_APP_SEEN_CAP.sql

```sql
-- 190_GOD_APP_SEEN_CAP.sql - God mode: app_seen caps a counter BEFORE it becomes an int (advisor, 21 Dec).
-- 184 is unchanged (it may already be live). In 184 a huge number (1e20) made app_seen error (integer out of range);
-- now it is cut to 0..999 first. Only this one function is replaced; nothing else changes. Safe to run twice.
-- md5 guard: STOPs unless app_seen is exactly the 184 text (or already the 190 text).
-- Then run 190_TEST_GOD_APP_SEEN_CAP.sql.
begin;

do $g$
declare m text;
begin
  if to_regprocedure('public.app_seen(integer, jsonb)') is null then
    raise exception 'STOP: app_seen is missing. Run 184 first.';
  end if;
  select md5(replace(p.prosrc, chr(13), '')) into m from pg_proc p where p.oid = 'public.app_seen(integer, jsonb)'::regprocedure;
  if m not in ('6e3db82792cd8c4a545d73ac5cf1b656', '10e144ce10c291c2ca2438e6b4db1c1b') then
    raise exception 'STOP: app_seen is not the 184 or 190 text (md5 %). Tell the engineer.', m;
  end if;
end $g$;

create or replace function public.app_seen(p_build integer, p_flags jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  v_day date := public.algiers_today();
  f jsonb := '{}'::jsonb;
  k text;
  v jsonb;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if p_build is null or p_build < 1 or p_build > 99999 then return jsonb_build_object('ok', false, 'error', 'bad_build'); end if;
  if not exists (select 1 from public.profiles p where p.id = uid) then return jsonb_build_object('ok', false, 'error', 'no_profile'); end if;
  if p_flags is not null and jsonb_typeof(p_flags) = 'object' then
    for k, v in select e.key, e.value from jsonb_each(p_flags) e loop
      if k = any (array['plan_start', 'plan_done', 'placement', 'offline_prep', 'solid', 'reels',
                        'challenge_sent', 'challenge_played']) and jsonb_typeof(v) = 'number' then
        f := f || jsonb_build_object(k, least(greatest(floor((v #>> '{}')::numeric), 0), 999)::int);
      end if;
    end loop;
  end if;
  insert into public.kl_app_seen as s (user_id, day, build, flags) values (uid, v_day, p_build, f)
  on conflict (user_id, day) do update
     set build = greatest(s.build, excluded.build),
         flags = (select coalesce(jsonb_object_agg(x.key, x.n), '{}'::jsonb)
                    from (select e.key, max((e.value #>> '{}')::int) as n
                            from (select * from jsonb_each(s.flags) union all select * from jsonb_each(excluded.flags)) e
                           group by e.key) x),
         updated_at = now();
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.app_seen(integer, jsonb) from public, anon;
grant execute on function public.app_seen(integer, jsonb) to authenticated;

commit;

select md5(replace(p.prosrc, chr(13), '')) = '10e144ce10c291c2ca2438e6b4db1c1b' as is_190_text,
  has_function_privilege('authenticated', 'public.app_seen(integer, jsonb)', 'execute') as students_can_call,
  not has_function_privilege('anon', 'public.app_seen(integer, jsonb)', 'execute') as anon_closed
  from pg_proc p where p.oid = 'public.app_seen(integer, jsonb)'::regprocedure;
```

## 190_TEST_GOD_APP_SEEN_CAP.sql

```sql
-- 190_TEST_GOD_APP_SEEN_CAP.sql - run AFTER 190. Changes nothing (ends with an error on purpose, so every change
-- is rolled back). Uses one existing student account for a moment.
-- Expected last line: "GOD APP_SEEN CAP TEST: ALL 3 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; v_uid uuid; r jsonb; f jsonb;
begin
  select p.id into v_uid from public.profiles p where not coalesce(p.is_admin, false) order by p.id limit 1;
  if v_uid is null then raise exception 'GOD APP_SEEN CAP TEST FAILED (setup: no student account)'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid)::text, true);
  delete from public.kl_app_seen where user_id = v_uid and day = public.algiers_today();

  -- T1: a huge number no longer errors: 1e20 -> 999; a negative one -> 0
  begin
    r := public.app_seen(21, '{"reels": 1e20, "solid": -5, "plan_start": 99999999999999999999999}');
  exception when others then
    raise exception 'GOD APP_SEEN CAP TEST T1 FAILED: error %', sqlerrm;
  end;
  select s.flags into f from public.kl_app_seen s where s.user_id = v_uid and s.day = public.algiers_today();
  if r ->> 'ok' is distinct from 'true' or f is distinct from '{"reels": 999, "solid": 0, "plan_start": 999}'::jsonb then
    raise exception 'GOD APP_SEEN CAP TEST T1 FAILED (%, %)', r, f;
  end if;
  v_ok := v_ok + 1;

  -- T2: normal values are unchanged (2.7 -> 2, like 184), whitelist kept, the larger day total still wins
  delete from public.kl_app_seen where user_id = v_uid and day = public.algiers_today();
  perform public.app_seen(21, '{"plan_start": 2.7, "plan_done": 1, "name": 5, "reels": 40}');
  perform public.app_seen(21, '{"plan_start": 1, "reels": 41, "placement": 1}');
  select s.flags into f from public.kl_app_seen s where s.user_id = v_uid and s.day = public.algiers_today();
  if f is distinct from '{"plan_start": 2, "plan_done": 1, "reels": 41, "placement": 1}'::jsonb then
    raise exception 'GOD APP_SEEN CAP TEST T2 FAILED (%)', f;
  end if;
  v_ok := v_ok + 1;

  -- T3: grants unchanged: students yes, anon no
  if not has_function_privilege('authenticated', 'public.app_seen(integer, jsonb)', 'execute')
     or has_function_privilege('anon', 'public.app_seen(integer, jsonb)', 'execute') then
    raise exception 'GOD APP_SEEN CAP TEST T3 FAILED (grants)';
  end if;
  v_ok := v_ok + 1;

  raise exception 'GOD APP_SEEN CAP TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
```

## 186_ROLLBACK_GOD_MODE_FUNCTIONS.sql (ROLLBACK: advisor only, the founder never runs it)

```sql
-- 186_ROLLBACK_GOD_MODE_FUNCTIONS.sql - undo of 186 WITHOUT deleting anything: nobody (admin, student, job) can call
-- the God mode functions any more; the God mode page then shows "not available". Saved rows and the audit stay.
-- Switch values are NOT touched (a switch changed in God mode is turned back in God mode or with its own rollback).
-- Safe to run twice. Expected result: callable = false
begin;
do $rb$
declare f text;
begin
  foreach f in array array['public.god_today()', 'public.god_days(integer)', 'public.god_system()', 'public.god_switches()',
                           'public.god_set_switch(text, jsonb, text)', 'public.god_set_manual(text, jsonb)',
                           'public.god_refresh(date)', 'public.god_compute_day(date, boolean, text)'] loop
    if to_regprocedure(f) is not null then
      execute format('revoke all on function %s from public, anon, authenticated', f);
      if exists (select 1 from pg_roles where rolname = 'service_role') then
        execute format('revoke all on function %s from service_role', f);
      end if;
    end if;
  end loop;
end $rb$;
commit;
select coalesce(has_function_privilege('authenticated', 'public.god_today()', 'execute'), false)
    or (exists (select 1 from pg_roles where rolname = 'service_role')
        and has_function_privilege('service_role', 'public.god_compute_day(date, boolean, text)', 'execute')) as callable;
```

## 188_ROLLBACK_GOD_JOURNEY.sql (ROLLBACK: advisor only, the founder never runs it)

```sql
-- 188_ROLLBACK_GOD_JOURNEY.sql - undo of 188 WITHOUT deleting anything: the journey is switched off and nobody can
-- call its functions (the marketing agent then skips the journey with a note). Tables + decision log stay.
-- Safe to run twice. Expected result: enabled = false | callable = false
begin;
do $rb$
declare f text;
begin
  if to_regclass('public.god_journey_settings') is not null then
    update public.god_journey_settings set value = 'false', updated_at = now() where key = 'enabled';
  end if;
  foreach f in array array['public.god_journey_public(text)', 'public.god_decision_propose(text, date, jsonb)',
                           'public.god_decision_answer(text, text, integer, bigint)', 'public.god_journey_admin()',
                           'public.god_journey_set(text, jsonb)', 'public.god_milestone_save(bigint, text, integer, text)',
                           'public.god_decision_save(jsonb)'] loop
    if to_regprocedure(f) is not null then
      execute format('revoke all on function %s from public, anon, authenticated, service_role', f);
    end if;
  end loop;
end $rb$;
commit;
select (select value from public.god_journey_settings where key = 'enabled') as enabled,
  has_function_privilege('anon', 'public.god_journey_public(text)', 'execute')
  or has_function_privilege('authenticated', 'public.god_journey_admin()', 'execute')
  or has_function_privilege('service_role', 'public.god_journey_public(text)', 'execute') as callable;
```

## 190_ROLLBACK_GOD_APP_SEEN_CAP.sql (ROLLBACK: advisor only, the founder never runs it)

```sql
-- 190_ROLLBACK_GOD_APP_SEEN_CAP.sql - puts back app_seen EXACTLY as 184 wrote it (advisor only; the founder never
-- runs a rollback). Same md5 guard as 190. Safe to run twice.
begin;

do $g$
declare m text;
begin
  if to_regprocedure('public.app_seen(integer, jsonb)') is null then
    raise exception 'STOP: app_seen is missing. Run 184 first.';
  end if;
  select md5(replace(p.prosrc, chr(13), '')) into m from pg_proc p where p.oid = 'public.app_seen(integer, jsonb)'::regprocedure;
  if m not in ('6e3db82792cd8c4a545d73ac5cf1b656', '10e144ce10c291c2ca2438e6b4db1c1b') then
    raise exception 'STOP: app_seen is not the 184 or 190 text (md5 %). Tell the engineer.', m;
  end if;
end $g$;

create or replace function public.app_seen(p_build integer, p_flags jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  v_day date := public.algiers_today();
  f jsonb := '{}'::jsonb;
  k text;
  v jsonb;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if p_build is null or p_build < 1 or p_build > 99999 then return jsonb_build_object('ok', false, 'error', 'bad_build'); end if;
  if not exists (select 1 from public.profiles p where p.id = uid) then return jsonb_build_object('ok', false, 'error', 'no_profile'); end if;
  if p_flags is not null and jsonb_typeof(p_flags) = 'object' then
    for k, v in select e.key, e.value from jsonb_each(p_flags) e loop
      if k = any (array['plan_start', 'plan_done', 'placement', 'offline_prep', 'solid', 'reels',
                        'challenge_sent', 'challenge_played']) and jsonb_typeof(v) = 'number' then
        f := f || jsonb_build_object(k, least(greatest(floor((v #>> '{}')::numeric)::int, 0), 999));
      end if;
    end loop;
  end if;
  insert into public.kl_app_seen as s (user_id, day, build, flags) values (uid, v_day, p_build, f)
  on conflict (user_id, day) do update
     set build = greatest(s.build, excluded.build),
         flags = (select coalesce(jsonb_object_agg(x.key, x.n), '{}'::jsonb)
                    from (select e.key, max((e.value #>> '{}')::int) as n
                            from (select * from jsonb_each(s.flags) union all select * from jsonb_each(excluded.flags)) e
                           group by e.key) x),
         updated_at = now();
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.app_seen(integer, jsonb) from public, anon;
grant execute on function public.app_seen(integer, jsonb) to authenticated;

commit;

select md5(replace(p.prosrc, chr(13), '')) = '6e3db82792cd8c4a545d73ac5cf1b656' as is_184_text
  from pg_proc p where p.oid = 'public.app_seen(integer, jsonb)'::regprocedure;
```

## local_test/cascade_app_seen.sql (LOCAL proof only, never Supabase)

```sql
-- LOCAL ONLY (never Supabase): proof that delete_my_account removes the student's kl_app_seen rows (advisor point 4a).
-- delete_my_account below = the text of 03_V1_FUNCTIONS.sql byte for byte (md5 of its body a71198d1a3bbb114f96c5cbd639405bf); the stub tables are
-- only what it touches, empty, in the throw-away test database. Run after 184 (+190). Ends with an error on purpose.
create schema if not exists auth;
create table if not exists auth.users (id uuid primary key);
create table if not exists public.study_resource_upvotes (user_id uuid);
create table if not exists public.study_bookmarks (user_id uuid);
create table if not exists public.study_stats (user_id uuid);
alter table public.study_resources add column if not exists uploader_id uuid;
create table if not exists public.blocked_users (blocker_id uuid, blocked_id uuid);
create table if not exists public.kampus_store_orders (student_id uuid, called_by uuid);
create or replace function public.delete_my_account()
returns void language plpgsql security definer set search_path = public as $$
declare target_user uuid := auth.uid();
begin
  if target_user is null then raise exception 'Not authenticated'; end if;

  delete from public.study_resource_upvotes where user_id = target_user;
  delete from public.study_bookmarks         where user_id = target_user;
  delete from public.study_stats             where user_id = target_user;
  update public.study_resources set uploader_id = null where uploader_id = target_user;

  delete from public.blocked_users where blocker_id = target_user or blocked_id = target_user;
  delete from public.reports       where reporter_id = target_user;

  -- Kampus Store: keep the orders for accounting, detach them from the person
  update public.kampus_store_orders set student_id = null where student_id = target_user;
  update public.kampus_store_orders set called_by  = null where called_by  = target_user;

  delete from public.profiles where id = target_user;     -- cascades to the rest
  delete from auth.users      where id = target_user;
end $$;

do $t$
declare v_uid uuid; n int; m text;
begin
  select md5(replace(p.prosrc, chr(13), '')) into m from pg_proc p where p.oid = 'public.delete_my_account()'::regprocedure;
  if m <> 'a71198d1a3bbb114f96c5cbd639405bf' then raise exception 'CASCADE PROOF FAILED (not the 03 text: %)', m; end if;
  select p.id into v_uid from public.profiles p where not coalesce(p.is_admin, false)
     and exists (select 1 from public.study_daily d where d.user_id = p.id) order by p.id limit 1;
  insert into auth.users (id) values (v_uid) on conflict do nothing;
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid)::text, true);
  perform public.app_seen(21, '{"plan_start": 1, "reels": 3}');
  insert into public.kl_app_seen (user_id, day, build, flags) values (v_uid, public.algiers_today() - 5, 21, '{}')
    on conflict do nothing;
  select count(*) into n from public.kl_app_seen where user_id = v_uid;
  if n < 2 then raise exception 'CASCADE PROOF FAILED (setup: % rows)', n; end if;
  perform public.delete_my_account();
  if exists (select 1 from public.profiles where id = v_uid) then raise exception 'CASCADE PROOF FAILED: the profile row is still there'; end if;
  select count(*) into n from public.kl_app_seen where user_id = v_uid;
  if n <> 0 then raise exception 'CASCADE PROOF FAILED: % kl_app_seen rows left', n; end if;
  raise exception 'CASCADE PROOF PASSED: profile deleted, kl_app_seen rows 2 -> 0 (rolled back on purpose)';
end $t$;
```
