-- 80_TEST_SURPRISE_FREEZE.sql - run AFTER 79. Changes nothing (ends with an error on purpose, so every change made
-- by the test, including switching the new streak rule on for a moment, is rolled back). Expected last line:
-- "SURPRISE TEST: ALL 6 PASSED (rolled back on purpose)".
do $t$
declare
  today date := public.algiers_today();
  mon date := date_trunc('week', today::timestamp)::date - 7;     -- Monday of LAST week (always 7-13 days ago)
  v_uid uuid; r jsonb; v_ok int := 0; n int;
begin
  select p.id into v_uid from public.profiles p order by p.id limit 1;
  if v_uid is null then raise exception 'SURPRISE TEST: no profile'; end if;

  -- clean slate for this student (inside the test transaction only); new rule ON for the test
  update public.app_config set value = '"qualify"'::jsonb where key = 'streak_rule';
  delete from public.kl_daily5_results where user_id = v_uid and day >= mon - 7;
  delete from public.study_daily where user_id = v_uid and day >= mon - 7;
  delete from public.kl_freeze_ledger where user_id = v_uid;
  delete from public.kl_streak_milestones where user_id = v_uid;
  insert into public.kl_user_streak (user_id) values (v_uid) on conflict (user_id) do nothing;
  update public.kl_user_streak set freezes = 0, signup_given = true, repair_streak = null, repair_until = null,
         broken_at = null where user_id = v_uid;
  insert into public.study_stats (user_id) values (v_uid) on conflict (user_id) do nothing;
  update public.study_stats set current_streak = 0, last_active_date = null where user_id = v_uid;
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);

  -- T1: 1st and 2nd challenge of the week: no surprise
  set local role authenticated;
  r := public.sync_progress(jsonb_build_array(
    jsonb_build_object('op_id', gen_random_uuid(), 'kind', 'daily5_done', 'payload', jsonb_build_object('stream', 'se',
      'score', 4, 'seconds', 200, 'at', to_char(mon, 'YYYY-MM-DD') || 'T12:00:00+01:00')),
    jsonb_build_object('op_id', gen_random_uuid(), 'kind', 'daily5_done', 'payload', jsonb_build_object('stream', 'se',
      'score', 4, 'seconds', 200, 'at', to_char(mon + 2, 'YYYY-MM-DD') || 'T12:00:00+01:00'))));
  reset role;
  if (select freezes from public.kl_user_streak where user_id = v_uid) <> 0
     or (select count(*) from public.kl_daily5_results where user_id = v_uid and day in (mon, mon + 2)) <> 2 then
    raise exception 'SURPRISE TEST T1 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T2: the 3rd of the week = +1 freeze, reason surprise
  set local role authenticated;
  r := public.sync_progress(jsonb_build_array(
    jsonb_build_object('op_id', gen_random_uuid(), 'kind', 'daily5_done', 'payload', jsonb_build_object('stream', 'se',
      'score', 3, 'seconds', 200, 'at', to_char(mon + 4, 'YYYY-MM-DD') || 'T12:00:00+01:00'))));
  reset role;
  if (select freezes from public.kl_user_streak where user_id = v_uid) <> 1
     or (select count(*) from public.kl_freeze_ledger where user_id = v_uid and reason = 'surprise' and week = mon) <> 1 then
    raise exception 'SURPRISE TEST T2 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T3: the 4th of the same week: nothing more (max 1 a week)
  set local role authenticated;
  r := public.sync_progress(jsonb_build_array(
    jsonb_build_object('op_id', gen_random_uuid(), 'kind', 'daily5_done', 'payload', jsonb_build_object('stream', 'se',
      'score', 5, 'seconds', 200, 'at', to_char(mon + 6, 'YYYY-MM-DD') || 'T12:00:00+01:00'))));
  reset role;
  -- (the freeze itself may be used to cover the missed day before: count the surprise rows, not the stock)
  if (select count(*) from public.kl_freeze_ledger where user_id = v_uid and reason = 'surprise') <> 1
     or public._earn_freeze(v_uid, 'surprise', mon + 1) then
    raise exception 'SURPRISE TEST T3 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T4: holding 3 already (the cap): no surprise, no ledger row
  delete from public.kl_daily5_results where user_id = v_uid;
  delete from public.kl_freeze_ledger where user_id = v_uid;
  update public.kl_user_streak set freezes = 3 where user_id = v_uid;
  insert into public.kl_daily5_results (user_id, day, stream, score, seconds, done_at)
  values (v_uid, mon, 'se', 4, 100, now()), (v_uid, mon + 2, 'se', 4, 100, now());
  set local role authenticated;
  r := public.sync_progress(jsonb_build_array(
    jsonb_build_object('op_id', gen_random_uuid(), 'kind', 'daily5_done', 'payload', jsonb_build_object('stream', 'se',
      'score', 4, 'seconds', 200, 'at', to_char(mon + 4, 'YYYY-MM-DD') || 'T12:00:00+01:00'))));
  reset role;
  if (select freezes from public.kl_user_streak where user_id = v_uid) <> 3
     or exists (select 1 from public.kl_freeze_ledger where user_id = v_uid and reason = 'surprise') then
    raise exception 'SURPRISE TEST T4 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T5: switch OFF: the 3rd challenge gives nothing
  update public.app_config set value = '"any"'::jsonb where key = 'streak_rule';
  delete from public.kl_daily5_results where user_id = v_uid;
  update public.kl_user_streak set freezes = 0 where user_id = v_uid;
  insert into public.kl_daily5_results (user_id, day, stream, score, seconds, done_at)
  values (v_uid, mon, 'se', 4, 100, now()), (v_uid, mon + 2, 'se', 4, 100, now());
  set local role authenticated;
  r := public.sync_progress(jsonb_build_array(
    jsonb_build_object('op_id', gen_random_uuid(), 'kind', 'daily5_done', 'payload', jsonb_build_object('stream', 'se',
      'score', 4, 'seconds', 200, 'at', to_char(mon + 4, 'YYYY-MM-DD') || 'T12:00:00+01:00'))));
  reset role;
  if (select freezes from public.kl_user_streak where user_id = v_uid) <> 0 then
    raise exception 'SURPRISE TEST T5 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T6: get_streak shows the new fields; students cannot give themselves freezes
  set local role authenticated;
  r := public.get_streak();
  reset role;
  if not (r ? 'surprise_week') or not (r ? 'daily5_week')
     or has_function_privilege('authenticated', 'public._earn_freeze(uuid, text, date)', 'execute') then
    raise exception 'SURPRISE TEST T6 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  raise exception 'SURPRISE TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
