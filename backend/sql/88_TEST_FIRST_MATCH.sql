-- 88_TEST_FIRST_MATCH.sql - run AFTER 87 (any time of day). Changes nothing (ends with an error on purpose, so every
-- change made by the test is rolled back). Expected last line: "FIRST MATCH TEST: ALL 6 PASSED (rolled back on purpose)".
do $t$
declare
  v_uid uuid; r jsonb; v_ok int := 0; today date := public.algiers_today();
  xp0 int; xp1 int; op1 uuid := gen_random_uuid();
begin
  select p.id into v_uid from public.profiles p order by p.id limit 1;
  if v_uid is null then raise exception 'FIRST MATCH TEST: no profile'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);

  delete from public.kl_first_match where user_id = v_uid;
  delete from public.study_daily where user_id = v_uid and day >= today - 3;
  insert into public.study_stats (user_id) values (v_uid) on conflict (user_id) do nothing;
  select xp into xp0 from public.study_stats where user_id = v_uid;

  -- T1: first match finished -> applied, one row, +30 XP
  set local role authenticated;
  r := public.sync_progress(jsonb_build_array(jsonb_build_object('op_id', op1, 'kind', 'first_match_done',
         'payload', jsonb_build_object('stream', 'se', 'score', 4, 'bot_score', 3, 'seconds', 95))));
  reset role;
  select xp into xp1 from public.study_stats where user_id = v_uid;
  if r -> 0 ->> 'status' <> 'applied' or xp1 - xp0 <> 30
     or (select stream || '/' || score || '/' || bot_score from public.kl_first_match where user_id = v_uid) <> 'se/4/3' then
    raise exception 'FIRST MATCH TEST T1 FAILED: % xp +%', r, xp1 - xp0; end if;
  v_ok := v_ok + 1;

  -- T2: a second first match (new op) -> applied but nothing more (one row ever, no XP)
  set local role authenticated;
  r := public.sync_progress(jsonb_build_array(jsonb_build_object('op_id', gen_random_uuid(), 'kind', 'first_match_done',
         'payload', jsonb_build_object('stream', 'm', 'score', 5, 'seconds', 60))));
  reset role;
  if r -> 0 ->> 'status' <> 'applied' or (select xp from public.study_stats where user_id = v_uid) <> xp1
     or (select score from public.kl_first_match where user_id = v_uid) <> 4 then
    raise exception 'FIRST MATCH TEST T2 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T3: get_first_match (as the student)
  set local role authenticated;
  r := public.get_first_match();
  reset role;
  if not (r ->> 'done')::boolean or (r ->> 'score')::int <> 4 then raise exception 'FIRST MATCH TEST T3 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T4: with the new streak rule the first-match day counts (5 questions)
  update public.app_config set value = '"qualify"'::jsonb where key = 'streak_rule';
  if not public._streak_qualifies(v_uid, today) then raise exception 'FIRST MATCH TEST T4 FAILED'; end if;
  update public.app_config set value = '"any"'::jsonb where key = 'streak_rule';
  v_ok := v_ok + 1;

  -- T5: odd values are clamped; the same op twice = duplicate; daily5_done still works
  delete from public.kl_first_match where user_id = v_uid;
  set local role authenticated;
  r := public.sync_progress(jsonb_build_array(
         jsonb_build_object('op_id', gen_random_uuid(), 'kind', 'first_match_done',
           'payload', jsonb_build_object('stream', 'XYZ', 'score', 9, 'bot_score', -2, 'seconds', 99999)),
         jsonb_build_object('op_id', op1, 'kind', 'first_match_done', 'payload', '{}'::jsonb),
         jsonb_build_object('op_id', gen_random_uuid(), 'kind', 'daily5_done',
           'payload', jsonb_build_object('stream', 'se', 'score', 3, 'seconds', 100))));
  reset role;
  if (select stream || '/' || score || '/' || bot_score || '/' || seconds from public.kl_first_match where user_id = v_uid)
       <> 'other/5/0/3600'
     or r -> 1 ->> 'status' <> 'duplicate' or r -> 2 ->> 'status' <> 'applied' then
    raise exception 'FIRST MATCH TEST T5 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T6: grants
  if has_function_privilege('anon', 'public.get_first_match()', 'execute')
     or has_function_privilege('authenticated', 'public._apply_first_match_done(uuid, jsonb)', 'execute')
     or has_table_privilege('authenticated', 'public.kl_first_match', 'select') then
    raise exception 'FIRST MATCH TEST T6 FAILED: grants'; end if;
  v_ok := v_ok + 1;

  raise exception 'FIRST MATCH TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
