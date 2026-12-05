-- 96_TEST_LAUNCH_STREAK_QUALIFY.sql - run any day BEFORE 95 (dress rehearsal). Changes nothing: it switches the
-- new rule on, runs one nightly close and reads a streak, then ends with an error on purpose so ALL of it is
-- rolled back. Nothing is deleted. Expected last line:
-- "STREAK LAUNCH TEST: ALL 5 PASSED (rolled back on purpose)".
do $t$
declare
  v_uid uuid; r jsonb; v_ok int := 0; v_today date := public.algiers_today(); n_left int;
begin
  select s.user_id into v_uid from public.study_stats s join public.profiles p on p.id = s.user_id
   order by s.current_streak desc, s.user_id limit 1;
  if v_uid is null then raise exception 'STREAK LAUNCH TEST: no student'; end if;

  -- T1: everything the launch needs is there, and the rule is still the old one
  if to_regprocedure('public.streak_close_day(date)') is null or to_regprocedure('public.get_streak()') is null
     or to_regprocedure('public.celebrate_milestone(integer)') is null then
    raise exception 'STREAK LAUNCH TEST T1 FAILED: files 77/79 missing'; end if;
  if public._streak_rule() <> 'any' then raise exception 'STREAK LAUNCH TEST T1 FAILED: rule is %', public._streak_rule(); end if;
  v_ok := v_ok + 1;

  -- T2: the switch (same update as file 95)
  update public.app_config set value = '"qualify"'::jsonb, updated_at = now() where key = 'streak_rule';
  if public._streak_rule() <> 'qualify' then raise exception 'STREAK LAUNCH TEST T2 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T3: the first nightly close runs and gives every student with a streak the switch-day gift
  r := public.streak_close_day(v_today - 1);
  if r ? 'skipped' then raise exception 'STREAK LAUNCH TEST T3 FAILED: %', r; end if;
  select count(*) into n_left from public.study_stats s
   where s.current_streak > 0
     and not exists (select 1 from public.kl_user_streak u where u.user_id = s.user_id and u.signup_given);
  if n_left > 0 then raise exception 'STREAK LAUNCH TEST T3 FAILED: % students without the gift', n_left; end if;
  v_ok := v_ok + 1;

  -- T4: 5 answers today = a streak day
  insert into public.study_daily (user_id, day, answers) values (v_uid, v_today, 5)
  on conflict (user_id, day) do update set answers = greatest(public.study_daily.answers, 5);
  if not public._streak_qualifies(v_uid, v_today) then raise exception 'STREAK LAUNCH TEST T4 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T5: the app's streak sheet data says "qualify" and carries freezes + next milestone
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
  set local role authenticated;
  r := public.get_streak();
  reset role;
  if r ->> 'rule' <> 'qualify' or not (r ? 'freezes') or not (r ? 'next_milestone') then
    raise exception 'STREAK LAUNCH TEST T5 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  raise exception 'STREAK LAUNCH TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
