# For the advisor: SQL 197 + 198 (24 Dec 2026, hotfix 1.4.1+21)

> **RAN on production 24 Dec 2026:** 197 `ready = true`, 198 ALL 10 PASSED. Nothing left to run here.

**What it is for.** Addition A (reminder sheet after a win + Home card "Active les rappels") and addition B (Telegram sheet).
The counters live on the server, so a reinstall does not start again from zero.

**What it changes on production.** 2 new tables, 3 new functions, 2 new `app_config` rows (`telegram_prompt_on` = true,
`telegram_url`). No existing table, function or row changes. Build +20 never calls any of it, so it can run before +21 is out.

**Order for the founder after your OK.** 197, then 198. Expected: `ready = true`, then
`198 TEST: ALL 10 PASSED (rolled back on purpose)`. Both must run before +21 reaches students: without them the Telegram sheet
never shows, and the reminder sheet uses the phone's own counters.

**Local results.** Before 197 the test fails. After 197: 10 of 10, twice. 197 run twice: same. Rollback run twice, then the test
fails, then 197 again: 10 of 10. The functions that existed before are identical (md5). The test leaves no row behind.

**Choices to confirm**
1. The founder gave no limit for the reminder *sheet*. I used: at most every 3 days, 5 times in all (same as the card).
2. The rule "never the same day" works in both directions, and also counts the older notification sheets (Night Battle, study time).
3. "First day" = the Algiers day the account was created.
4. Totals per day hold no student id. `prompt_totals` is for the admin only. The Eagle Eye page will read it in +22.
5. The rollback deletes nothing. It closes the functions and sets `telegram_prompt_on` to false.

## 197_PROMPTS.sql (RUN)
```sql
-- 197_PROMPTS.sql (hotfix 1.4.1+21, 24 Dec 2026) - the "remind me tomorrow?" sheet and the Telegram channel sheet.
-- NEW things only. No existing table, function, switch or row is changed. Builds up to +20 never call any of this.
-- Adds:
--   1) kl_prompts        one row per student and prompt kind (max 3 rows each): how often it was shown, the last day, joined or
--                        not. On the server, so a reinstall does not start again from zero.
--   2) kl_prompt_daily   totals per day and kind (shown / accepted / refused). No student id, no personal data.
--   3) prompt_claim(kind)          the app asks "may I show this now?". Says yes only inside the rules and counts it at once.
--   4) prompt_answer(kind, answer) accepted | refused, at most one answer per time shown.
--   5) prompt_totals(days)         admin only: the totals, for Eagle Eye.
--   6) app_config telegram_prompt_on (true) and telegram_url. Only added if missing: a value you changed is kept.
-- Rules:
--   notif_sheet  max 5 times, 3+ days apart, not on a day the Telegram sheet was shown
--   notif_card   max 5 times, 3+ days apart (stays visible that whole day), Home card for a student who blocked notifications
--   telegram     never on the student's first day, max 3 times in a lifetime, 14+ days apart, never after "Rejoindre", never on
--                a day the notification sheet was shown, only while telegram_prompt_on = true
-- Safe to run twice. Test: 198_TEST_PROMPTS.sql. Rollback: 197_ROLLBACK_PROMPTS.sql (deletes nothing).
-- Expected result (last select): tables = 2 | rls_on = true | students_can_read = false | students_can_call = true |
--   anon_can_call = false | telegram_on = true | ready = true

begin;

do $chk$
begin
  if to_regprocedure('public.is_admin()') is null or to_regprocedure('public.algiers_today()') is null
     or to_regclass('public.profiles') is null or to_regclass('public.app_config') is null then
    raise exception 'STOP: is_admin(), algiers_today(), profiles or app_config is missing. Nothing changed.';
  end if;
  if (to_regclass('public.kl_prompts') is not null and not exists (select 1 from information_schema.columns
        where table_schema = 'public' and table_name = 'kl_prompts' and column_name = 'last_day'))
     or (to_regclass('public.kl_prompt_daily') is not null and not exists (select 1 from information_schema.columns
        where table_schema = 'public' and table_name = 'kl_prompt_daily' and column_name = 'refused')) then
    raise exception 'STOP: a prompt table already exists with another shape. Nothing changed.';
  end if;
end $chk$;

create table if not exists public.kl_prompts (
  user_id  uuid not null references public.profiles(id) on delete cascade,
  kind     text not null check (kind in ('notif_sheet', 'notif_card', 'telegram')),
  shown    smallint not null default 0 check (shown between 0 and 1000),
  answered smallint not null default 0 check (answered between 0 and shown),
  last_day date,
  accepted boolean not null default false,
  primary key (user_id, kind)
);

create table if not exists public.kl_prompt_daily (
  day      date not null,
  kind     text not null check (kind in ('notif_sheet', 'notif_card', 'telegram')),
  shown    integer not null default 0,
  accepted integer not null default 0,
  refused  integer not null default 0,
  primary key (day, kind)
);

do $g$
declare t text;
begin
  foreach t in array array['kl_prompts', 'kl_prompt_daily'] loop
    execute format('alter table public.%I enable row level security', t);       -- no policy: functions only
    execute format('revoke all on table public.%I from public, anon, authenticated', t);
    if exists (select 1 from pg_roles where rolname = 'service_role') then
      execute format('grant all on table public.%I to service_role', t);
    end if;
  end loop;
end $g$;

insert into public.app_config (key, value) values
  ('telegram_prompt_on', 'true'::jsonb),
  ('telegram_url', to_jsonb('https://t.me/+UoUea0pHfGA3ZTM0'::text))
on conflict (key) do nothing;

create or replace function public.prompt_claim(p_kind text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $f$
-- 197: may this prompt be shown now? show = true is counted at once (two phones, a double tap: only one yes).
declare
  uid uuid := auth.uid();
  v_today date := public.algiers_today();
  v_first date;
  v_max int;
  v_gap int;
  v_url text;
  r public.kl_prompts;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if p_kind is null or p_kind not in ('notif_sheet', 'notif_card', 'telegram') then
    return jsonb_build_object('ok', false, 'error', 'bad_kind');
  end if;
  -- one claim at a time per student (the lock also makes the same-day rule between the two sheets safe)
  select (p.created_at at time zone 'Africa/Algiers')::date into v_first from public.profiles p where p.id = uid;
  if not found then return jsonb_build_object('ok', false, 'error', 'no_profile'); end if;
  perform pg_advisory_xact_lock(hashtextextended('kl_prompts:' || uid::text, 0));

  if p_kind = 'telegram' then
    v_max := 3; v_gap := 14;
    if not exists (select 1 from public.app_config c where c.key = 'telegram_prompt_on' and c.value = 'true'::jsonb) then
      return jsonb_build_object('ok', true, 'show', false, 'why', 'off');
    end if;
    select c.value #>> '{}' into v_url from public.app_config c where c.key = 'telegram_url';
    if v_url is null or v_url !~ '^https://t\.me/[A-Za-z0-9_+/-]{3,80}$' then
      return jsonb_build_object('ok', true, 'show', false, 'why', 'no_url');
    end if;
    if v_first is null or v_first >= v_today then
      return jsonb_build_object('ok', true, 'show', false, 'why', 'first_day');
    end if;
  else
    v_max := 5; v_gap := 3;
  end if;

  select * into r from public.kl_prompts k where k.user_id = uid and k.kind = p_kind;
  if found then
    if p_kind = 'telegram' and r.accepted then
      return jsonb_build_object('ok', true, 'show', false, 'why', 'joined');
    end if;
    if p_kind = 'notif_card' and r.last_day = v_today and r.answered < r.shown then
      return jsonb_build_object('ok', true, 'show', true);        -- the same card, still on Home today: not counted again
    end if;
    if r.shown >= v_max then return jsonb_build_object('ok', true, 'show', false, 'why', 'max'); end if;
    if r.last_day > v_today - v_gap then return jsonb_build_object('ok', true, 'show', false, 'why', 'too_soon'); end if;
  end if;
  -- never the two sheets on the same day
  if p_kind <> 'notif_card' and exists (select 1 from public.kl_prompts k where k.user_id = uid and k.last_day = v_today
       and k.kind = case p_kind when 'telegram' then 'notif_sheet' else 'telegram' end) then
    return jsonb_build_object('ok', true, 'show', false, 'why', 'other_today');
  end if;

  insert into public.kl_prompts as k (user_id, kind, shown, last_day) values (uid, p_kind, 1, v_today)
  on conflict (user_id, kind) do update set shown = k.shown + 1, last_day = v_today;
  insert into public.kl_prompt_daily as d (day, kind, shown) values (v_today, p_kind, 1)
  on conflict (day, kind) do update set shown = d.shown + 1;
  return jsonb_strip_nulls(jsonb_build_object('ok', true, 'show', true, 'url', v_url));
end
$f$;

create or replace function public.prompt_answer(p_kind text, p_answer text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $f$
-- 197: the student's answer; at most one per time shown, so the totals cannot be inflated.
declare
  uid uuid := auth.uid();
  v_yes boolean := p_answer = 'accepted';
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if p_answer is null or p_answer not in ('accepted', 'refused') then
    return jsonb_build_object('ok', false, 'error', 'bad_answer');
  end if;
  update public.kl_prompts k set answered = k.answered + 1, accepted = k.accepted or v_yes
   where k.user_id = uid and k.kind = p_kind and k.answered < k.shown;
  if not found then return jsonb_build_object('ok', false, 'error', 'not_shown'); end if;
  insert into public.kl_prompt_daily as d (day, kind, accepted, refused)
  values (public.algiers_today(), p_kind, v_yes::int, (not v_yes)::int)
  on conflict (day, kind) do update set accepted = d.accepted + excluded.accepted, refused = d.refused + excluded.refused;
  return jsonb_build_object('ok', true);
end
$f$;

create or replace function public.prompt_totals(p_days integer default 14)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $f$
-- 197: admin only (Eagle Eye). Totals per day and kind, newest first.
begin
  if not coalesce(public.is_admin(), false) then return jsonb_build_object('ok', false, 'error', 'not_admin'); end if;
  return jsonb_build_object('ok', true, 'days', coalesce((
    select jsonb_agg(jsonb_build_object('day', d.day, 'kind', d.kind, 'shown', d.shown, 'accepted', d.accepted,
                                        'refused', d.refused) order by d.day desc, d.kind)
      from public.kl_prompt_daily d
     where d.day > public.algiers_today() - least(greatest(coalesce(p_days, 14), 1), 90)), '[]'::jsonb));
end
$f$;

revoke all on function public.prompt_claim(text), public.prompt_answer(text, text), public.prompt_totals(integer) from public, anon;
grant execute on function public.prompt_claim(text), public.prompt_answer(text, text), public.prompt_totals(integer) to authenticated;

commit;

select x.*, (x.tables = 2 and x.rls_on and not x.students_can_read and x.students_can_call and not x.anon_can_call) as ready
  from (select
    (select count(*) from pg_tables where schemaname = 'public' and tablename in ('kl_prompts', 'kl_prompt_daily')) as tables,
    (select bool_and(relrowsecurity) from pg_class where oid in ('public.kl_prompts'::regclass, 'public.kl_prompt_daily'::regclass)) as rls_on,
    (has_table_privilege('authenticated', 'public.kl_prompts', 'select')
      or has_table_privilege('authenticated', 'public.kl_prompt_daily', 'select')) as students_can_read,
    (has_function_privilege('authenticated', 'public.prompt_claim(text)', 'execute')
      and has_function_privilege('authenticated', 'public.prompt_answer(text, text)', 'execute')) as students_can_call,
    (has_function_privilege('anon', 'public.prompt_claim(text)', 'execute')
      or has_function_privilege('anon', 'public.prompt_answer(text, text)', 'execute')
      or has_function_privilege('anon', 'public.prompt_totals(integer)', 'execute')) as anon_can_call,
    (select value = 'true'::jsonb from public.app_config where key = 'telegram_prompt_on') as telegram_on) x;
```

## 198_TEST_PROMPTS.sql (TEST)
```sql
-- 198_TEST_PROMPTS.sql - run AFTER 197. Changes nothing: it ends with an error on purpose, so everything is rolled back.
-- Uses one existing student account for a moment. Expected last line: "198 TEST: ALL 10 PASSED (rolled back on purpose)".
do $t$
declare n int := 0; u uuid; adm uuid; r jsonb; a jsonb; t0 date := public.algiers_today(); c0 int; c1 int;
begin
  select p.id into u from public.profiles p where not coalesce(p.is_admin, false) order by p.id limit 1;
  select p.id into adm from public.profiles p where coalesce(p.is_admin, false) order by p.id limit 1;
  if u is null then raise exception '198 TEST FAILED (setup: no student account)'; end if;
  delete from public.kl_prompts where user_id = u;                                   -- rolled back at the end
  update public.app_config set value = 'true'::jsonb where key = 'telegram_prompt_on';
  update public.profiles set created_at = now() - interval '30 days' where id = u;

  -- T1: signed out and unknown kinds are refused
  perform set_config('request.jwt.claims', '{}', true);
  perform set_config('request.jwt.claim.sub', '', true);
  if public.prompt_claim('telegram') ->> 'error' is distinct from 'signed_out' then raise exception 'T1 FAILED (signed out)'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u)::text, true);
  if public.prompt_claim('x') ->> 'error' is distinct from 'bad_kind' then raise exception 'T1 FAILED (kind)'; end if;
  n := n + 1;

  -- T2: an answer without a sheet counts nothing
  if public.prompt_answer('telegram', 'accepted') ->> 'error' is distinct from 'not_shown' then raise exception 'T2 FAILED'; end if;
  n := n + 1;

  -- T3: notification sheet: yes once, then not again for 3 days, then yes; never more than 5
  r := public.prompt_claim('notif_sheet');
  if r is distinct from '{"ok": true, "show": true}'::jsonb then raise exception 'T3 FAILED (first %)', r; end if;
  if public.prompt_claim('notif_sheet') ->> 'why' is distinct from 'too_soon' then raise exception 'T3 FAILED (same day)'; end if;
  update public.kl_prompts set last_day = t0 - 2 where user_id = u;
  if public.prompt_claim('notif_sheet') ->> 'why' is distinct from 'too_soon' then raise exception 'T3 FAILED (2 days)'; end if;
  update public.kl_prompts set last_day = t0 - 3 where user_id = u;
  if (public.prompt_claim('notif_sheet') ->> 'show')::boolean is not true then raise exception 'T3 FAILED (3 days)'; end if;
  update public.kl_prompts set shown = 5, last_day = t0 - 90 where user_id = u;
  if public.prompt_claim('notif_sheet') ->> 'why' is distinct from 'max' then raise exception 'T3 FAILED (max)'; end if;
  n := n + 1;

  -- T4: never the two sheets on the same day, in both directions
  update public.kl_prompts set shown = 1, last_day = t0 where user_id = u and kind = 'notif_sheet';
  if public.prompt_claim('telegram') ->> 'why' is distinct from 'other_today' then raise exception 'T4 FAILED (telegram)'; end if;
  update public.kl_prompts set last_day = t0 - 5 where user_id = u;
  r := public.prompt_claim('telegram');
  if (r ->> 'show')::boolean is not true or r ->> 'url' not like 'https://t.me/%' then raise exception 'T4 FAILED (%)', r; end if;
  if public.prompt_claim('notif_sheet') ->> 'why' is distinct from 'other_today' then raise exception 'T4 FAILED (notif)'; end if;
  n := n + 1;

  -- T5: Telegram: 14 days apart, 3 in a lifetime
  update public.kl_prompts set last_day = t0 - 13 where user_id = u and kind = 'telegram';
  if public.prompt_claim('telegram') ->> 'why' is distinct from 'too_soon' then raise exception 'T5 FAILED (13 days)'; end if;
  update public.kl_prompts set last_day = t0 - 14 where user_id = u and kind = 'telegram';
  if (public.prompt_claim('telegram') ->> 'show')::boolean is not true then raise exception 'T5 FAILED (14 days)'; end if;
  update public.kl_prompts set shown = 3, last_day = t0 - 200 where user_id = u and kind = 'telegram';
  if public.prompt_claim('telegram') ->> 'why' is distinct from 'max' then raise exception 'T5 FAILED (max)'; end if;
  n := n + 1;

  -- T6: "Rejoindre" = never again
  update public.kl_prompts set shown = 1, answered = 0, last_day = t0 - 60 where user_id = u and kind = 'telegram';
  if public.prompt_answer('telegram', 'accepted') ->> 'ok' is distinct from 'true' then raise exception 'T6 FAILED (answer)'; end if;
  if public.prompt_claim('telegram') ->> 'why' is distinct from 'joined' then raise exception 'T6 FAILED (joined)'; end if;
  n := n + 1;

  -- T7: never on the first day; the switch and a bad link turn it off
  delete from public.kl_prompts where user_id = u;
  update public.profiles set created_at = now() where id = u;
  if public.prompt_claim('telegram') ->> 'why' is distinct from 'first_day' then raise exception 'T7 FAILED (first day)'; end if;
  update public.profiles set created_at = now() - interval '30 days' where id = u;
  update public.app_config set value = 'false'::jsonb where key = 'telegram_prompt_on';
  if public.prompt_claim('telegram') ->> 'why' is distinct from 'off' then raise exception 'T7 FAILED (switch)'; end if;
  update public.app_config set value = 'true'::jsonb where key = 'telegram_prompt_on';
  update public.app_config set value = '"https://evil.example/x"'::jsonb where key = 'telegram_url';
  if public.prompt_claim('telegram') ->> 'why' is distinct from 'no_url' then raise exception 'T7 FAILED (link)'; end if;
  n := n + 1;

  -- T8: Home card: counted once that day, gone after an answer, back 3 days later, max 5
  r := public.prompt_claim('notif_card'); a := public.prompt_claim('notif_card');
  if (r ->> 'show')::boolean is not true or (a ->> 'show')::boolean is not true
     or (select shown from public.kl_prompts where user_id = u and kind = 'notif_card') <> 1 then raise exception 'T8 FAILED (once)'; end if;
  perform public.prompt_answer('notif_card', 'refused');
  if public.prompt_claim('notif_card') ->> 'why' is distinct from 'too_soon' then raise exception 'T8 FAILED (closed)'; end if;
  update public.kl_prompts set last_day = t0 - 3 where user_id = u;
  if (public.prompt_claim('notif_card') ->> 'show')::boolean is not true then raise exception 'T8 FAILED (3 days)'; end if;
  update public.kl_prompts set shown = 5, answered = 5, last_day = t0 - 30 where user_id = u;
  if public.prompt_claim('notif_card') ->> 'why' is distinct from 'max' then raise exception 'T8 FAILED (max)'; end if;
  n := n + 1;

  -- T9: totals: one answer per time shown; no student id in the totals table; only the admin reads them
  delete from public.kl_prompts where user_id = u;
  select coalesce(sum(accepted), 0) into c0 from public.kl_prompt_daily where day = t0 and kind = 'notif_sheet';
  perform public.prompt_claim('notif_sheet');
  perform public.prompt_answer('notif_sheet', 'accepted');
  perform public.prompt_answer('notif_sheet', 'accepted');
  select sum(accepted) into c1 from public.kl_prompt_daily where day = t0 and kind = 'notif_sheet';
  if c1 - c0 <> 1 then raise exception 'T9 FAILED (counted %)', c1 - c0; end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'kl_prompt_daily'
              and data_type = 'uuid') then raise exception 'T9 FAILED (id in totals)'; end if;
  if public.prompt_totals(7) ->> 'error' is distinct from 'not_admin' then raise exception 'T9 FAILED (student reads totals)'; end if;
  if adm is not null then
    perform set_config('request.jwt.claims', json_build_object('sub', adm)::text, true);
    if jsonb_array_length(public.prompt_totals(7) -> 'days') < 1 then raise exception 'T9 FAILED (admin)'; end if;
  end if;
  n := n + 1;

  -- T10: no direct access for students, nothing for anon
  if has_table_privilege('authenticated', 'public.kl_prompts', 'select, insert, update, delete')
     or has_table_privilege('authenticated', 'public.kl_prompt_daily', 'select, insert, update, delete')
     or has_function_privilege('anon', 'public.prompt_claim(text)', 'execute')
     or not has_function_privilege('authenticated', 'public.prompt_claim(text)', 'execute') then
    raise exception 'T10 FAILED (rights)'; end if;
  n := n + 1;

  raise exception '198 TEST: ALL % PASSED (rolled back on purpose)', n;
end $t$;
```

## 197_ROLLBACK_PROMPTS.sql (ROLLBACK, only if you ask for it)
```sql
-- 197_ROLLBACK_PROMPTS.sql - undo of 197 WITHOUT deleting anything. Only if the advisor asks.
-- The app can no longer call the three functions: it then shows no Telegram sheet, and uses the phone's own counters for the
-- notification sheet and card. Tables and rows stay. If 197 is run again later, the
-- switch stays false: set telegram_prompt_on to true by hand. Safe to run twice. Expected: students_can_call = false | telegram_on = false
begin;
do $rb$
begin
  if to_regprocedure('public.prompt_claim(text)') is not null then
    revoke all on function public.prompt_claim(text) from public, anon, authenticated;
  end if;
  if to_regprocedure('public.prompt_answer(text, text)') is not null then
    revoke all on function public.prompt_answer(text, text) from public, anon, authenticated;
  end if;
  if to_regprocedure('public.prompt_totals(integer)') is not null then
    revoke all on function public.prompt_totals(integer) from public, anon, authenticated;
  end if;
end $rb$;
update public.app_config set value = 'false'::jsonb where key = 'telegram_prompt_on';
commit;
select coalesce((select bool_or(has_function_privilege('authenticated', p.oid, 'execute')) from pg_proc p
         where p.pronamespace = 'public'::regnamespace and p.proname in ('prompt_claim', 'prompt_answer', 'prompt_totals')), false) as students_can_call,
  coalesce((select value = 'true'::jsonb from public.app_config where key = 'telegram_prompt_on'), false) as telegram_on;
```
