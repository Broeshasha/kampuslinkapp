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
