-- 76_TEST_DAILY5_DONE.sql - run AFTER 75. Changes nothing (ends with an error on purpose, so every change
-- made by the test is rolled back). Expected last line:
-- "DAILY5 TEST: ALL 6 PASSED (rolled back on purpose)".
do $t$
declare
  v_uid uuid; r jsonb; v_ok int := 0; today date := public.algiers_today();
  xp0 int; xp1 int; st public.study_stats; n int; yday timestamptz;
  op1 uuid := gen_random_uuid();
begin
  select p.id into v_uid from public.profiles p order by p.id limit 1;
  if v_uid is null then raise exception 'DAILY5 TEST: no profile'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);

  -- clean slate for this student inside the test transaction
  delete from public.kl_daily5_results where user_id = v_uid;
  delete from public.study_daily where user_id = v_uid and day >= today - 3;
  insert into public.study_stats (user_id) values (v_uid) on conflict (user_id) do nothing;
  update public.study_stats set current_streak = 0, last_active_date = today - 10 where user_id = v_uid;
  select xp into xp0 from public.study_stats where user_id = v_uid;
  yday := ((today - 1)::timestamp + time '19:00') at time zone 'Africa/Algiers';

  set local role authenticated;
  -- T1: finish today -> applied, one row, +50 XP, today counts for the streak
  r := public.sync_progress(jsonb_build_array(jsonb_build_object('op_id', op1, 'kind', 'daily5_done',
         'payload', jsonb_build_object('stream', 'se', 'score', 4, 'seconds', 210))));
  reset role;
  select xp into xp1 from public.study_stats where user_id = v_uid;
  select * into st from public.study_stats where user_id = v_uid;
  if r -> 0 ->> 'status' <> 'applied'
     or (select count(*) from public.kl_daily5_results where user_id = v_uid and day = today) <> 1
     or xp1 - xp0 <> 50 or st.last_active_date <> today or st.current_streak <> 1 then
    raise exception 'DAILY5 TEST T1 FAILED: % xp +% streak % last %', r, xp1 - xp0, st.current_streak, st.last_active_date;
  end if;
  v_ok := v_ok + 1;

  -- T2: a second finish the same day (new op) -> applied, still one row, no extra XP
  set local role authenticated;
  r := public.sync_progress(jsonb_build_array(jsonb_build_object('op_id', gen_random_uuid(), 'kind', 'daily5_done',
         'payload', jsonb_build_object('stream', 'se', 'score', 5, 'seconds', 100))));
  reset role;
  select count(*) into n from public.kl_daily5_results where user_id = v_uid and day = today;
  if r -> 0 ->> 'status' <> 'applied' or n <> 1
     or (select xp from public.study_stats where user_id = v_uid) <> xp1
     or (select score from public.kl_daily5_results where user_id = v_uid and day = today) <> 4 then
    raise exception 'DAILY5 TEST T2 FAILED: % rows %', r, n;
  end if;
  v_ok := v_ok + 1;

  -- T3: done offline yesterday, synced today -> the row is on YESTERDAY
  set local role authenticated;
  r := public.sync_progress(jsonb_build_array(jsonb_build_object('op_id', gen_random_uuid(), 'kind', 'daily5_done',
         'payload', jsonb_build_object('stream', 'se', 'score', 3, 'seconds', 300, 'at', yday))));
  reset role;
  if r -> 0 ->> 'status' <> 'applied'
     or not exists (select 1 from public.kl_daily5_results where user_id = v_uid and day = today - 1) then
    raise exception 'DAILY5 TEST T3 FAILED: %', r;
  end if;
  v_ok := v_ok + 1;

  -- T4: odd values are clamped (unknown stream -> other, score 9 -> 5, seconds -> 0..3600)
  delete from public.kl_daily5_results where user_id = v_uid and day = today;
  set local role authenticated;
  r := public.sync_progress(jsonb_build_array(jsonb_build_object('op_id', gen_random_uuid(), 'kind', 'daily5_done',
         'payload', jsonb_build_object('stream', 'XYZ', 'score', 9, 'seconds', 99999))));
  reset role;
  if (select stream || '/' || score || '/' || seconds from public.kl_daily5_results where user_id = v_uid and day = today)
     <> 'other/5/3600' then
    raise exception 'DAILY5 TEST T4 FAILED: %', r;
  end if;
  v_ok := v_ok + 1;

  -- T5: the same op sent twice -> duplicate
  set local role authenticated;
  r := public.sync_progress(jsonb_build_array(jsonb_build_object('op_id', op1, 'kind', 'daily5_done',
         'payload', jsonb_build_object('stream', 'se', 'score', 4, 'seconds', 210))));
  reset role;
  if r -> 0 ->> 'status' <> 'duplicate' then raise exception 'DAILY5 TEST T5 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T6: an old op kind still works through the new sync_progress
  set local role authenticated;
  r := public.sync_progress(jsonb_build_array(jsonb_build_object('op_id', gen_random_uuid(), 'kind', 'study_time',
         'payload', jsonb_build_object('seconds', 60))));
  reset role;
  if r -> 0 ->> 'status' <> 'applied' then raise exception 'DAILY5 TEST T6 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  raise exception 'DAILY5 TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
