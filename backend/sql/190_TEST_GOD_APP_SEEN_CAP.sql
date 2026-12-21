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
