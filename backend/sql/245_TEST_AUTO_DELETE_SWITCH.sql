-- 245_TEST_AUTO_DELETE_SWITCH.sql - run AFTER 244. Changes nothing: it ends with an error on purpose (all rolled back).
-- It uses one made-up account that exists only inside this test. No real row is changed.
-- Expected last line: "AUTO DELETE SWITCH TEST: ALL 5 PASSED (rolled back on purpose)"
do $t$
declare v_ok int := 0; u uuid := gen_random_uuid(); d date := (now() at time zone 'Africa/Algiers')::date - 400; r jsonb;
begin
  -- T1: both functions carry the condition; the switch is there and off
  if (select count(*) from pg_proc p where (p.oid = to_regprocedure('public.notif_retention(integer)') and md5(replace(p.prosrc, chr(13), '')) = '8ea306cdcbdd63bf88f4e161a41127ee')
       or (p.oid = to_regprocedure('public.god_compute_day(date, boolean, text)') and md5(replace(p.prosrc, chr(13), '')) = 'dd3e3e4617be7f6f76b2899188847782')) <> 2
     or (select value from public.app_config where key = 'auto_delete_logs') is distinct from 'false'::jsonb then raise exception 'AUTO DELETE SWITCH TEST T1 FAILED: 244 has not run, or the switch is on'; end if;
  v_ok := v_ok + 1;
  insert into auth.users (id) values (u);
  insert into public.profiles (id) values (u) on conflict (id) do nothing;
  insert into public.kl_notif_sends (user_id, day, kind, form, status) values (u, d, 'study', 'zz_245', 'expired');
  insert into public.kl_app_seen (user_id, day, build) values (u, d, 21);
  -- T2: switch off: both run, nothing goes
  r := public.notif_retention(90);
  if (r ->> 'removed')::int <> 0 or not exists (select 1 from public.kl_notif_sends where user_id = u and form = 'zz_245') then raise exception 'AUTO DELETE SWITCH TEST T2 FAILED: %', r; end if;
  r := public.god_compute_day(null, false, 'job');
  if not (r ->> 'ok')::boolean or not exists (select 1 from public.kl_app_seen where user_id = u) then raise exception 'AUTO DELETE SWITCH TEST T2 FAILED: %', r; end if;
  v_ok := v_ok + 1;
  -- T3: a missing line or an odd value also means off
  update public.app_config set value = '"true"'::jsonb where key = 'auto_delete_logs';
  if public._auto_delete_on() then raise exception 'AUTO DELETE SWITCH TEST T3 FAILED'; end if;
  delete from public.app_config where key = 'auto_delete_logs';
  if public._auto_delete_on() is distinct from false then raise exception 'AUTO DELETE SWITCH TEST T3 FAILED'; end if;
  v_ok := v_ok + 1;
  -- T4: switch on (only inside this test): both work as before
  insert into public.app_config (key, value) values ('auto_delete_logs', 'true'::jsonb);
  perform public.notif_retention(90); perform public.god_compute_day(null, false, 'job');
  if exists (select 1 from public.kl_notif_sends where user_id = u) or exists (select 1 from public.kl_app_seen where user_id = u)
     or not exists (select 1 from public.kl_notif_daily_stats where form = 'zz_245') then raise exception 'AUTO DELETE SWITCH TEST T4 FAILED'; end if;
  v_ok := v_ok + 1;
  -- T5: students can call none of them
  if has_function_privilege('authenticated', 'public._auto_delete_on()', 'execute') or has_function_privilege('authenticated', 'public.notif_retention(integer)', 'execute')
     or has_function_privilege('authenticated', 'public.god_compute_day(date, boolean, text)', 'execute')
     or not has_function_privilege('service_role', 'public.notif_retention(integer)', 'execute') then raise exception 'AUTO DELETE SWITCH TEST T5 FAILED'; end if;
  v_ok := v_ok + 1;
  raise exception 'AUTO DELETE SWITCH TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
