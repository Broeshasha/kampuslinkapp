-- 185_TEST_GOD_MODE_SCHEMA.sql - run AFTER 184 (any time). Changes nothing (ends with an error on purpose, so
-- every change made by the test is rolled back). Uses one existing student account (not an admin) for a moment.
-- Expected last line: "GOD SCHEMA TEST: ALL 5 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; v_uid uuid; r jsonb; f jsonb; b int;
begin
  -- T1: the 4 tables are closed to students and anon (RLS on, no grants)
  if has_table_privilege('authenticated', 'public.god_daily', 'select') or has_table_privilege('anon', 'public.god_daily', 'select')
     or has_table_privilege('authenticated', 'public.god_switch_audit', 'select') or has_table_privilege('authenticated', 'public.god_manual', 'select')
     or has_table_privilege('authenticated', 'public.kl_app_seen', 'select') or has_table_privilege('authenticated', 'public.kl_app_seen', 'insert')
     or not (select bool_and(relrowsecurity) from pg_class where oid in ('public.god_daily'::regclass, 'public.god_switch_audit'::regclass,
              'public.god_manual'::regclass, 'public.kl_app_seen'::regclass)) then
    raise exception 'GOD SCHEMA TEST T1 FAILED: a table is open';
  end if;
  v_ok := v_ok + 1;

  -- T2: app_seen: students yes, anon no; signed out -> signed_out
  if not has_function_privilege('authenticated', 'public.app_seen(integer, jsonb)', 'execute')
     or has_function_privilege('anon', 'public.app_seen(integer, jsonb)', 'execute') then
    raise exception 'GOD SCHEMA TEST T2 FAILED (grants)';
  end if;
  perform set_config('request.jwt.claims', '{}', true);
  if public.app_seen(21, '{}') ->> 'error' is distinct from 'signed_out' then raise exception 'GOD SCHEMA TEST T2 FAILED (signed out)'; end if;
  v_ok := v_ok + 1;

  -- T3: a student's own row: only whitelisted counters, capped 0..999, bad build refused
  select p.id into v_uid from public.profiles p where not coalesce(p.is_admin, false) order by p.id limit 1;
  if v_uid is null then raise exception 'GOD SCHEMA TEST T3 FAILED (setup: no student account)'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid)::text, true);
  if public.app_seen(0, '{}') ->> 'error' is distinct from 'bad_build' then raise exception 'GOD SCHEMA TEST T3 FAILED (bad build)'; end if;
  delete from public.kl_app_seen where user_id = v_uid and day = public.algiers_today();
  r := public.app_seen(21, '{"plan_start": 2, "name": 5, "reels": 5000, "solid": -3, "user_id": 1}');
  if r ->> 'ok' is distinct from 'true' then raise exception 'GOD SCHEMA TEST T3 FAILED: %', r; end if;
  select s.flags, s.build into f, b from public.kl_app_seen s where s.user_id = v_uid and s.day = public.algiers_today();
  if f is distinct from '{"plan_start": 2, "reels": 999, "solid": 0}'::jsonb or b <> 21 then
    raise exception 'GOD SCHEMA TEST T3 FAILED (row %, %)', f, b;
  end if;
  v_ok := v_ok + 1;

  -- T4: a resend never double counts (the larger day total wins), the build never goes down
  perform public.app_seen(20, '{"plan_start": 1, "plan_done": 1}');
  select s.flags, s.build into f, b from public.kl_app_seen s where s.user_id = v_uid and s.day = public.algiers_today();
  if f is distinct from '{"plan_start": 2, "plan_done": 1, "reels": 999, "solid": 0}'::jsonb or b <> 21 then
    raise exception 'GOD SCHEMA TEST T4 FAILED (row %, %)', f, b;
  end if;
  if (select count(*) from public.kl_app_seen s where s.user_id = v_uid and s.day = public.algiers_today()) <> 1 then
    raise exception 'GOD SCHEMA TEST T4 FAILED (two rows)';
  end if;
  v_ok := v_ok + 1;

  -- T5: nothing else in the row (no name, no wilaya, no device): exactly these columns
  if (select string_agg(column_name::text, ',' order by ordinal_position) from information_schema.columns
       where table_schema = 'public' and table_name = 'kl_app_seen') <> 'user_id,day,build,flags,updated_at' then
    raise exception 'GOD SCHEMA TEST T5 FAILED (columns)';
  end if;
  v_ok := v_ok + 1;

  raise exception 'GOD SCHEMA TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
