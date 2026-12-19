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
