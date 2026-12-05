-- 98_TEST_STREAK_WEEK.sql - run AFTER 97 (any time). Changes nothing (ends with an error on purpose, so every
-- change made by the test is rolled back). Nothing is deleted. Expected last line:
-- "STREAK WEEK TEST: ALL 4 PASSED (rolled back on purpose)".
do $t$
declare
  v_uid uuid; r jsonb; w jsonb; v_ok int := 0; today date := public.algiers_today();
  mon date := date_trunc('week', public.algiers_today()::timestamp)::date; v_state text;
begin
  select p.id into v_uid from public.profiles p order by p.id limit 1;
  if v_uid is null then raise exception 'STREAK WEEK TEST: no profile'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);

  -- T1: 7 days, Monday first, each with a known state
  set local role authenticated;
  w := public.get_streak() -> 'week';
  reset role;
  if jsonb_array_length(w) <> 7 or (w -> 0 ->> 'day')::date <> mon
     or exists (select 1 from jsonb_array_elements(w) e
                 where e ->> 'state' not in ('done', 'freeze', 'pause', 'today', 'missed', 'future')) then
    raise exception 'STREAK WEEK TEST T1 FAILED: %', w; end if;
  v_ok := v_ok + 1;

  -- T2: days after today are "future"
  if exists (select 1 from jsonb_array_elements(w) e where (e ->> 'day')::date > today and e ->> 'state' <> 'future') then
    raise exception 'STREAK WEEK TEST T2 FAILED: %', w; end if;
  v_ok := v_ok + 1;

  -- T3: old rule ("any"): a studied day is "done"
  update public.app_config set value = '"any"'::jsonb where key = 'streak_rule';
  insert into public.study_daily (user_id, day) values (v_uid, today) on conflict (user_id, day) do nothing;
  set local role authenticated;
  w := public.get_streak() -> 'week';
  reset role;
  select e ->> 'state' into v_state from jsonb_array_elements(w) e where (e ->> 'day')::date = today;
  if v_state <> 'done' then raise exception 'STREAK WEEK TEST T3 FAILED: %', w; end if;
  v_ok := v_ok + 1;

  -- T4: new rule ("qualify"): a frozen day shows the ice
  update public.app_config set value = '"qualify"'::jsonb where key = 'streak_rule';
  if today > mon then
    insert into public.study_daily (user_id, day, streak_state) values (v_uid, mon, 'freeze')
    on conflict (user_id, day) do update set streak_state = 'freeze';
    set local role authenticated;
    w := public.get_streak() -> 'week';
    reset role;
    if w -> 0 ->> 'state' <> 'freeze' then raise exception 'STREAK WEEK TEST T4 FAILED: %', w; end if;
  end if;
  v_ok := v_ok + 1;

  raise exception 'STREAK WEEK TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
