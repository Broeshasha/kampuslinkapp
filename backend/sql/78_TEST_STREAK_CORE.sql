-- 78_TEST_STREAK_CORE.sql - run AFTER 77. Changes nothing (ends with an error on purpose, so every change made
-- by the test, including switching the new rule on for a moment, is rolled back). Expected last line:
-- "STREAK TEST: ALL 16 PASSED (rolled back on purpose)".
do $t$
declare
  today date := public.algiers_today();
  v_uid uuid; v_q bigint; v_lesson bigint; v_mod bigint; r jsonb; v_ok int := 0;
  st public.study_stats; ks public.kl_user_streak; n int; b boolean;
begin
  -- a student + a published question they can answer (real data; everything is rolled back)
  for v_uid, v_q, v_lesson, v_mod in
    select a.user_id, q.id, l.id, l.module_id from public.learn_quiz_attempts a
      join public.learn_questions q on q.lesson_id = a.lesson_id
      join public.learn_lessons l on l.id = q.lesson_id and l.status = 'published'
     where not exists (select 1 from public.learn_quiz_attempts a2 where a2.user_id = a.user_id and a2.question_id = q.id
                        and a2.created_at >= (today::timestamp at time zone 'Africa/Algiers'))
     order by a.created_at desc limit 50
  loop
    perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
    exit when public.user_in_module(v_mod);
    v_uid := null;
  end loop;
  if v_uid is null then raise exception 'STREAK TEST: no student with a question found'; end if;

  -- clean slate for this student (inside the test transaction only)
  delete from public.study_daily where user_id = v_uid and day >= today - 20;
  delete from public.kl_daily5_results where user_id = v_uid and day >= today - 20;
  delete from public.kl_freeze_ledger where user_id = v_uid;
  delete from public.kl_streak_milestones where user_id = v_uid;
  delete from public.kl_user_streak where user_id = v_uid;
  delete from public.kl_streak_pause_days where day >= today - 20;
  insert into public.study_stats (user_id) values (v_uid) on conflict (user_id) do nothing;
  update public.study_stats set current_streak = 0, last_active_date = today - 10 where user_id = v_uid;

  -- T1: switch OFF (as after 77): today's rule is unchanged (any activity = streak day)
  update public.app_config set value = '"any"'::jsonb where key = 'streak_rule';
  perform public._touch_activity(v_uid, 0, today - 7);
  select * into st from public.study_stats where user_id = v_uid;
  if st.current_streak <> 1 or st.last_active_date <> today - 7 then
    raise exception 'STREAK TEST T1 FAILED: % %', st.current_streak, st.last_active_date; end if;
  if (select public.streak_close_day(today - 1)) ->> 'skipped' is null then
    raise exception 'STREAK TEST T1 FAILED: close ran with the switch off'; end if;
  v_ok := v_ok + 1;

  -- switch ON for the rest of the test
  update public.app_config set value = '"qualify"'::jsonb where key = 'streak_rule';
  update public.study_stats set current_streak = 0, last_active_date = null where user_id = v_uid;

  -- T2: 4 answers = not a streak day
  insert into public.study_daily (user_id, day, answers) values (v_uid, today - 6, 4);
  perform public._touch_activity(v_uid, 0, today - 6);
  select * into st from public.study_stats where user_id = v_uid;
  if st.current_streak <> 0 or st.last_active_date is not null then
    raise exception 'STREAK TEST T2 FAILED: % %', st.current_streak, st.last_active_date; end if;
  v_ok := v_ok + 1;

  -- T3: the 5th answer = streak day 1 + the 2 gift freezes
  update public.study_daily set answers = 5 where user_id = v_uid and day = today - 6;
  perform public._touch_activity(v_uid, 0, today - 6);
  select * into st from public.study_stats where user_id = v_uid;
  select * into ks from public.kl_user_streak where user_id = v_uid;
  if st.current_streak <> 1 or st.last_active_date <> today - 6 or ks.freezes <> 2 or not ks.signup_given
     or (select streak_state from public.study_daily where user_id = v_uid and day = today - 6) <> 'done' then
    raise exception 'STREAK TEST T3 FAILED: % % fz %', st.current_streak, st.last_active_date, ks.freezes; end if;
  v_ok := v_ok + 1;

  -- T4: next day, 1 lesson = streak 2
  insert into public.study_daily (user_id, day, episodes) values (v_uid, today - 5, 1);
  perform public._touch_activity(v_uid, 0, today - 5);
  if (select current_streak from public.study_stats where user_id = v_uid) <> 2 then
    raise exception 'STREAK TEST T4 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T5: next day, «تحدي اليوم» done = streak 3 -> milestone 3 + 1 freeze (3 held = the cap)
  insert into public.kl_daily5_results (user_id, day, stream, score, seconds, done_at)
  values (v_uid, today - 4, 'se', 5, 100, now());
  perform public._touch_activity(v_uid, 0, today - 4);
  if (select current_streak from public.study_stats where user_id = v_uid) <> 3
     or (select freezes from public.kl_user_streak where user_id = v_uid) <> 3
     or not exists (select 1 from public.kl_streak_milestones where user_id = v_uid and milestone = 3) then
    raise exception 'STREAK TEST T5 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T6: missed day -> the nightly close uses a freeze (twice = no change)
  r := public.streak_close_day(today - 3);
  r := public.streak_close_day(today - 3);
  select * into st from public.study_stats where user_id = v_uid;
  if st.current_streak <> 3 or st.last_active_date <> today - 3
     or (select freezes from public.kl_user_streak where user_id = v_uid) <> 2
     or (select streak_state from public.study_daily where user_id = v_uid and day = today - 3) <> 'freeze' then
    raise exception 'STREAK TEST T6 FAILED: % % %', r, st.current_streak, st.last_active_date; end if;
  v_ok := v_ok + 1;

  -- T7: the frozen day really was done (offline, synced late) -> freeze back, day counted
  insert into public.study_daily (user_id, day, answers) values (v_uid, today - 3, 5)
  on conflict (user_id, day) do update set answers = 5;
  perform public._touch_activity(v_uid, 0, today - 3);
  if (select current_streak from public.study_stats where user_id = v_uid) <> 4
     or (select freezes from public.kl_user_streak where user_id = v_uid) <> 3
     or (select streak_state from public.study_daily where user_id = v_uid and day = today - 3) <> 'done' then
    raise exception 'STREAK TEST T7 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T8: missed day and no freeze -> the streak breaks, the 48 h repair window opens
  update public.kl_user_streak set freezes = 0 where user_id = v_uid;
  r := public.streak_close_day(today - 2);
  select * into ks from public.kl_user_streak where user_id = v_uid;
  if (select current_streak from public.study_stats where user_id = v_uid) <> 0
     or ks.repair_streak <> 4 or ks.broken_at <> today - 2 or ks.repair_until <= now() then
    raise exception 'STREAK TEST T8 FAILED: % %', r, to_jsonb(ks); end if;
  v_ok := v_ok + 1;

  -- T9: back the next day with 5 answers = streak 1 (repair still open)
  insert into public.study_daily (user_id, day, answers) values (v_uid, today - 1, 5);
  perform public._touch_activity(v_uid, 0, today - 1);
  if (select current_streak from public.study_stats where user_id = v_uid) <> 1
     or (select repair_streak from public.kl_user_streak where user_id = v_uid) <> 4 then
    raise exception 'STREAK TEST T9 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T10: same day reaches 10 answers = repair (4 + 1 = 5) + the "10 answers" freeze
  update public.study_daily set answers = 10 where user_id = v_uid and day = today - 1;
  perform public._touch_activity(v_uid, 0, today - 1);
  select * into ks from public.kl_user_streak where user_id = v_uid;
  if (select current_streak from public.study_stats where user_id = v_uid) <> 5
     or ks.repair_streak is not null or ks.last_repair_on <> today - 1 or ks.freezes <> 1 then
    raise exception 'STREAK TEST T10 FAILED: %', to_jsonb(ks); end if;
  v_ok := v_ok + 1;

  -- T11: "10 answers" freeze only once a week
  if public._earn_freeze(v_uid, 'answers10', today - 1) then raise exception 'STREAK TEST T11 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T12: late op for the day the close BROKE the streak -> the break never happened (7 + that day = 8)
  update public.study_stats set current_streak = 0, last_active_date = today - 3 where user_id = v_uid;
  update public.kl_user_streak set repair_streak = 7, broken_at = today - 2, repair_until = now() + interval '1 day'
   where user_id = v_uid;
  insert into public.study_daily (user_id, day, answers) values (v_uid, today - 2, 5)
  on conflict (user_id, day) do update set answers = 5, streak_state = null;
  perform public._touch_activity(v_uid, 0, today - 2);
  select * into st from public.study_stats where user_id = v_uid;
  if st.current_streak <> 8 or st.last_active_date <> today - 2
     or (select repair_streak from public.kl_user_streak where user_id = v_uid) is not null
     or not exists (select 1 from public.kl_streak_milestones where user_id = v_uid and milestone = 7) then
    raise exception 'STREAK TEST T12 FAILED: % %', st.current_streak, st.last_active_date; end if;
  v_ok := v_ok + 1;

  -- T13: a pause day (bac) neither counts nor breaks
  insert into public.kl_streak_pause_days (day, reason) values (today - 1, 'bac_exam');
  select freezes into n from public.kl_user_streak where user_id = v_uid;
  r := public.streak_close_day(today - 1);
  select * into st from public.study_stats where user_id = v_uid;
  if st.current_streak <> 8 or st.last_active_date <> today - 1
     or (select freezes from public.kl_user_streak where user_id = v_uid) <> n then
    raise exception 'STREAK TEST T13 FAILED: % %', r, st.current_streak; end if;
  v_ok := v_ok + 1;

  -- T14: get_streak + celebrate once (as the student)
  set local role authenticated;
  r := public.get_streak();
  b := public.celebrate_milestone(3);
  if not b or public.celebrate_milestone(3) then reset role; raise exception 'STREAK TEST T14 FAILED: celebrate'; end if;
  reset role;
  if (r ->> 'current')::int <> 8 or (r ->> 'rule') <> 'qualify' or r -> 'to_celebrate' <> '[3, 7]'::jsonb
     or (r ->> 'next_milestone')::int <> 14 then
    raise exception 'STREAK TEST T14 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T15: the app's answer / lesson ops fill the day counters (same question twice = 1 answer)
  delete from public.study_daily where user_id = v_uid and day = today;
  set local role authenticated;
  r := public.sync_progress(jsonb_build_array(
         jsonb_build_object('op_id', gen_random_uuid(), 'kind', 'answer', 'payload', jsonb_build_object('question_id', v_q, 'choice', 0)),
         jsonb_build_object('op_id', gen_random_uuid(), 'kind', 'answer', 'payload', jsonb_build_object('question_id', v_q, 'choice', 1)),
         jsonb_build_object('op_id', gen_random_uuid(), 'kind', 'lesson_done', 'payload', jsonb_build_object('lesson_id', v_lesson))));
  reset role;
  if r -> 0 ->> 'status' <> 'applied' or r -> 2 ->> 'status' <> 'applied'
     or (select answers || '/' || episodes from public.study_daily where user_id = v_uid and day = today) <> '1/1'
     or (select streak_state from public.study_daily where user_id = v_uid and day = today) <> 'done' then
    raise exception 'STREAK TEST T15 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T16: students cannot run the nightly close; the server key can
  if has_function_privilege('authenticated', 'public.streak_close_day(date)', 'execute')
     or has_function_privilege('anon', 'public.get_streak()', 'execute')
     or not has_function_privilege('service_role', 'public.streak_close_day(date)', 'execute')
     or not has_function_privilege('authenticated', 'public.get_streak()', 'execute') then
    raise exception 'STREAK TEST T16 FAILED: grants'; end if;
  v_ok := v_ok + 1;

  raise exception 'STREAK TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
