-- 114_TEST_AUTOPILOT.sql - run AFTER 113 (any time). Changes nothing (ends with an error on purpose, so every change
-- made by the test is rolled back). Expected last line: "AUTOPILOT TEST: ALL 5 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; j jsonb;
begin
  -- T1: the same alert twice on one day -> sent once
  if not public.autopilot_alert_once('test:once', 'first') or public.autopilot_alert_once('test:once', 'again') then
    raise exception 'AUTOPILOT TEST T1 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T2: watch state has today's numbers and the switches
  j := public.autopilot_watch_state();
  if (j ->> 'today')::date <> public.algiers_today() or not (j ? 'pushes_by_kind') or not (j -> 'config' ? 'push_kind_caps') then
    raise exception 'AUTOPILOT TEST T2 FAILED: %', j; end if;
  v_ok := v_ok + 1;

  -- T3: weekly summary counts the fixed alert and not the summary itself
  perform public.autopilot_alert_once('test:fixed', 'fixed itself', true);
  perform public.autopilot_alert_once('summary:test', 'sunday');
  j := public.autopilot_weekly_summary();
  if (j ->> 'fixed_7d')::int < 1 or (j ->> 'problems_7d')::int < 1 or (j ->> 'students_3plus_days') is null then
    raise exception 'AUTOPILOT TEST T3 FAILED: %', j; end if;
  v_ok := v_ok + 1;

  -- T4: students cannot call the functions or read the table
  if has_function_privilege('authenticated', 'public.autopilot_alert_once(text, text, boolean)', 'execute')
     or has_function_privilege('anon', 'public.autopilot_weekly_summary()', 'execute')
     or has_function_privilege('authenticated', 'public.autopilot_pause_push_kind(text)', 'execute')
     or has_table_privilege('authenticated', 'public.kl_autopilot_alerts', 'select') then
    raise exception 'AUTOPILOT TEST T4 FAILED: students can reach autopilot'; end if;
  v_ok := v_ok + 1;

  -- T5: circuit breaker pauses one kind, twice = still one entry
  perform public.autopilot_pause_push_kind('daily5');
  if (select value from public.app_config where key = 'push_paused_kinds') <> '["daily5"]'::jsonb
     or public.autopilot_pause_push_kind('daily5') <> '["daily5"]'::jsonb then
    raise exception 'AUTOPILOT TEST T5 FAILED'; end if;
  v_ok := v_ok + 1;

  raise exception 'AUTOPILOT TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
