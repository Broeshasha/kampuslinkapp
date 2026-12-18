-- 172_TEST_BRAIN_STAGE4.sql - run AFTER 171 (any time). Changes nothing: it ends with an error on purpose,
-- so every test row and every switch change is rolled back. Nothing deleted.
-- Expected last line: "BRAIN STAGE 4 TEST: ALL 9 PASSED (rolled back on purpose)".
do $t$
declare
  u1 uuid; u2 uuid; r jsonb; v_ok int := 0; v_app text; v_cfg text; v_wcfg text; v_big text; v_huge text;
  v_items jsonb;
begin
  if to_regclass('public.brain_student_params') is null or to_regclass('public.brain_nightly_runs') is null
     or to_regprocedure('public.brain_get_my_params()') is null
     or to_regprocedure('public.brain_nightly_config()') is null
     or to_regprocedure('public.brain_nightly_students_page(uuid, int)') is null
     or to_regprocedure('public.brain_nightly_write(jsonb)') is null
     or to_regprocedure('public.brain_nightly_log(jsonb)') is null
     or to_regprocedure('public.brain_nightly_summary(int)') is null then
    raise exception 'BRAIN STAGE 4 TEST: 171 has not run'; end if;
  if not has_function_privilege('service_role', 'public.brain_nightly_write(jsonb)', 'execute') then
    raise exception 'BRAIN STAGE 4 TEST: the nightly job cannot call brain_nightly_write (171 rolled back?)'; end if;
  v_app := (select md5(string_agg(c.key || '=' || c.value::text, '|' order by c.key)) from public.app_config c);
  v_cfg := (select md5(replace(prosrc, chr(13), '')) from pg_proc where oid = 'public.brain_config()'::regprocedure);
  v_wcfg := (select md5(replace(prosrc, chr(13), '')) from pg_proc where oid = 'public.brain_worker_config()'::regprocedure);
  select string_agg(md5(g::text), '') into v_big from generate_series(1, 80) g;    -- 2560 characters
  select string_agg(md5(g::text), '') into v_huge from generate_series(1, 600) g;  -- 19200 characters

  -- two students: u1 = a test account (added here if none, rolled back), u2 = not a test account
  select t.user_id into u1 from public.content_v2_testers t order by t.user_id limit 1;
  if u1 is null then
    select p.id into u1 from public.profiles p order by p.id limit 1;
    insert into public.content_v2_testers (user_id) values (u1);
  end if;
  select p.id into u2 from public.profiles p
   where not exists (select 1 from public.content_v2_testers t where t.user_id = p.id) order by p.id limit 1;
  if u1 is null or u2 is null then raise exception 'BRAIN STAGE 4 TEST: needs 2 students (1 not a tester)'; end if;
  insert into public.brain_settings (key, value) values ('mode', '"testers"')
    on conflict (key) do update set value = excluded.value;

  -- T1: stage4_models holds the 4 models with a known value; missing row = all shadow
  if (select count(*) from jsonb_each_text((select value from public.brain_settings where key = 'stage4_models')) e
       where e.key in ('calibration', 'fsrs', 'bandit', 'dropout') and e.value in ('shadow', 'auto', 'off')) <> 4 then
    raise exception 'BRAIN STAGE 4 TEST T1 FAILED: stage4_models row'; end if;
  delete from public.brain_settings where key = 'stage4_models';
  set local role service_role;
  r := public.brain_nightly_config();
  reset role;
  if r -> 'stage4_models' <> '{"calibration": "shadow", "fsrs": "shadow", "bandit": "shadow", "dropout": "shadow"}'::jsonb
     or r ->> 'mode' <> 'testers' or not (r ->> 'hints_table')::boolean or jsonb_typeof(r -> 'notif') <> 'array' then
    raise exception 'BRAIN STAGE 4 TEST T1 FAILED (defaults): %', r; end if;
  v_ok := v_ok + 1;

  -- T2: students cannot call the job's functions or read the tables; anon cannot call brain_get_my_params
  perform set_config('request.jwt.claims', json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u1::text, true);
  begin
    set local role authenticated;
    r := public.brain_nightly_config();
    reset role;
    raise exception 'BRAIN STAGE 4 TEST T2 FAILED: a student called brain_nightly_config';
  exception when insufficient_privilege then reset role;
  end;
  begin
    set local role authenticated;
    r := public.brain_nightly_write('[]'::jsonb);
    reset role;
    raise exception 'BRAIN STAGE 4 TEST T2 FAILED: a student called brain_nightly_write';
  exception when insufficient_privilege then reset role;
  end;
  begin
    set local role authenticated;
    r := public.brain_nightly_students_page(null, 10);
    reset role;
    raise exception 'BRAIN STAGE 4 TEST T2 FAILED: a student read the students page';
  exception when insufficient_privilege then reset role;
  end;
  begin
    set local role authenticated;
    r := public.brain_nightly_summary(14);
    reset role;
    raise exception 'BRAIN STAGE 4 TEST T2 FAILED: a student read the nightly runs';
  exception when insufficient_privilege then reset role;
  end;
  if has_table_privilege('authenticated', 'public.brain_student_params', 'select')
     or has_table_privilege('anon', 'public.brain_student_params', 'select')
     or has_table_privilege('authenticated', 'public.brain_nightly_runs', 'select')
     or has_table_privilege('anon', 'public.brain_nightly_runs', 'select')
     or has_function_privilege('anon', 'public.brain_get_my_params()', 'execute')
     or has_function_privilege('authenticated', 'public.brain_nightly_log(jsonb)', 'execute') then
    raise exception 'BRAIN STAGE 4 TEST T2 FAILED: grants too wide'; end if;
  v_ok := v_ok + 1;

  -- T3: the nightly write: params + hint for the tester; 6 bad items skipped (not a tester, bad kind, bad id,
  -- hint over 1 KB, params not an object, no id)
  v_items := jsonb_build_array(
    jsonb_build_object('u', u1, 'k', 'params', 'd', '{"v": 1, "w": [0.2, 1.3]}'::jsonb),
    jsonb_build_object('u', u1, 'k', 'hint', 'd', '{"m": 1110, "due": 3, "idle": 0}'::jsonb),
    jsonb_build_object('u', u2, 'k', 'hint', 'd', '{"m": 1201}'::jsonb),
    jsonb_build_object('u', u1, 'k', 'other', 'd', '{}'::jsonb),
    jsonb_build_object('u', 'not-a-uuid', 'k', 'hint', 'd', '{}'::jsonb),
    jsonb_build_object('u', u1, 'k', 'hint', 'd', jsonb_build_object('x', left(v_big, 1100))),
    jsonb_build_object('u', u1, 'k', 'params', 'd', '[1]'::jsonb),
    jsonb_build_object('k', 'hint', 'd', '{}'::jsonb));
  set local role service_role;
  r := public.brain_nightly_write(v_items);
  reset role;
  if (r ->> 'written')::int <> 2 or (r ->> 'skipped')::int <> 6
     or (select p.params -> 'w' ->> 0 from public.brain_student_params p where p.user_id = u1) <> '0.2'
     or (select h.hint ->> 'm' from public.brain_notif_hints h where h.user_id = u1) <> '1110'
     or exists (select 1 from public.brain_notif_hints h where h.user_id = u2 and h.hint ->> 'm' = '1201') then
    raise exception 'BRAIN STAGE 4 TEST T3 FAILED: %', r; end if;
  -- a second write updates the same row (upsert); params over 2 KB are skipped
  set local role service_role;
  r := public.brain_nightly_write(jsonb_build_array(
    jsonb_build_object('u', u1, 'k', 'params', 'd', '{"v": 2}'::jsonb),
    jsonb_build_object('u', u1, 'k', 'params', 'd', jsonb_build_object('x', v_big))));
  reset role;
  if (r ->> 'written')::int <> 1 or (r ->> 'skipped')::int <> 1
     or (select p.params ->> 'v' from public.brain_student_params p where p.user_id = u1) <> '2'
     or (select count(*) from public.brain_student_params p where p.user_id = u1) <> 1 then
    raise exception 'BRAIN STAGE 4 TEST T3 FAILED (upsert / size): %', r; end if;
  v_ok := v_ok + 1;

  -- T4: more than 500 items = refused, nothing written
  v_items := (select jsonb_agg(jsonb_build_object('u', u1, 'k', 'hint', 'd', '{"m": 1}'::jsonb))
                from generate_series(1, 501));
  set local role service_role;
  r := public.brain_nightly_write(v_items);
  reset role;
  if (r ->> 'ok')::boolean or r ->> 'error' <> 'too_many'
     or (select h.hint ->> 'm' from public.brain_notif_hints h where h.user_id = u1) <> '1110' then
    raise exception 'BRAIN STAGE 4 TEST T4 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T5: brain_get_my_params: my own row; not a tester = no params; brain off = no params; signed out = error
  insert into public.brain_student_params (user_id, params) values (u2, '{"v": 9}')
    on conflict (user_id) do update set params = excluded.params;
  perform set_config('request.jwt.claims', json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u1::text, true);
  set local role authenticated;
  r := public.brain_get_my_params();
  reset role;
  if r -> 'params' ->> 'v' <> '2' or not (r ->> 'enabled')::boolean then
    raise exception 'BRAIN STAGE 4 TEST T5 FAILED (tester): %', r; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u2, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u2::text, true);
  set local role authenticated;
  r := public.brain_get_my_params();
  reset role;
  if r -> 'params' <> 'null'::jsonb or (r ->> 'enabled')::boolean then
    raise exception 'BRAIN STAGE 4 TEST T5 FAILED (not a tester): %', r; end if;
  update public.brain_settings set value = '"off"' where key = 'mode';
  perform set_config('request.jwt.claims', json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u1::text, true);
  set local role authenticated;
  r := public.brain_get_my_params();
  reset role;
  if r -> 'params' <> 'null'::jsonb then
    raise exception 'BRAIN STAGE 4 TEST T5 FAILED (brain off): %', r; end if;
  perform set_config('request.jwt.claims', '{}', true);
  perform set_config('request.jwt.claim.sub', '', true);
  r := public.brain_get_my_params();
  if (r ->> 'ok')::boolean or r ? 'params' then
    raise exception 'BRAIN STAGE 4 TEST T5 FAILED (signed out): %', r; end if;
  update public.brain_settings set value = '"testers"' where key = 'mode';
  v_ok := v_ok + 1;

  -- T6: the run log: an object <= 16 KB without ids; the 08:00 line
  set local role service_role;
  r := public.brain_nightly_log('{"v": 1, "night": "2026-12-19", "line": {"shadow": 4, "live": 0, "undone": 0, "off": 0, "undo": 0, "students": 312}}'::jsonb);
  reset role;
  if not (r ->> 'ok')::boolean then raise exception 'BRAIN STAGE 4 TEST T6 FAILED (log): %', r; end if;
  if (public.brain_nightly_log(jsonb_build_object('x', u1::text)) ->> 'error') <> 'has_id'
     or (public.brain_nightly_log(jsonb_build_object('x', md5('a') || md5('b'))) ->> 'error') <> 'has_id'
     or (public.brain_nightly_log(jsonb_build_object('x', v_huge)) ->> 'error') <> 'too_big'
     or (public.brain_nightly_log('[1]'::jsonb) ->> 'error') <> 'invalid' then
    raise exception 'BRAIN STAGE 4 TEST T6 FAILED (refusals)'; end if;
  set local role service_role;
  r := public.brain_nightly_summary(14);
  reset role;
  if r ->> 'line' <> 'Brain night: 4 models shadow, 0 live, 0 undo, 312 students'
     or jsonb_array_length(r -> 'runs') < 1 or r -> 'runs' -> 0 ->> 'night' <> '2026-12-19' then
    raise exception 'BRAIN STAGE 4 TEST T6 FAILED (summary): %', r; end if;
  v_ok := v_ok + 1;

  -- T7: students page = brain-on students with brain data only (u1 yes, u2 no), with params; paging
  set local role service_role;
  r := public.brain_nightly_students_page(null, 200);
  reset role;
  if not exists (select 1 from jsonb_array_elements(r -> 'rows') x where (x ->> 'u')::uuid = u1 and x -> 'p' ->> 'v' = '2'
                   and jsonb_typeof(x -> 'c') = 'array')
     or exists (select 1 from jsonb_array_elements(r -> 'rows') x where (x ->> 'u')::uuid = u2) then
    raise exception 'BRAIN STAGE 4 TEST T7 FAILED (testers): %', left(r::text, 300); end if;
  r := public.brain_nightly_students_page(null, 1);
  if jsonb_array_length(r -> 'rows') <> 1 or r -> 'next_after' <> r -> 'rows' -> 0 -> 'u' then
    raise exception 'BRAIN STAGE 4 TEST T7 FAILED (paging): %', left(r::text, 300); end if;
  update public.brain_settings set value = '"off"' where key = 'mode';
  r := public.brain_nightly_students_page(null, 200);
  if jsonb_array_length(r -> 'rows') <> 0 then
    raise exception 'BRAIN STAGE 4 TEST T7 FAILED (brain off): %', left(r::text, 300); end if;
  update public.brain_settings set value = '"testers"' where key = 'mode';
  v_ok := v_ok + 1;

  -- T8: the job's config carries the last run (its state for tonight)
  set local role service_role;
  r := public.brain_nightly_config();
  reset role;
  if r -> 'last_run' ->> 'night' <> '2026-12-19' then
    raise exception 'BRAIN STAGE 4 TEST T8 FAILED: %', left(r::text, 300); end if;
  v_ok := v_ok + 1;

  -- T9: app_config (1.4.0 catalog), brain_config() and brain_worker_config() did not change; RLS on; a deleted
  -- account takes its params with it
  if (select md5(string_agg(c.key || '=' || c.value::text, '|' order by c.key)) from public.app_config c) <> v_app
     or (select md5(replace(prosrc, chr(13), '')) from pg_proc where oid = 'public.brain_config()'::regprocedure) <> v_cfg
     or (select md5(replace(prosrc, chr(13), '')) from pg_proc where oid = 'public.brain_worker_config()'::regprocedure) <> v_wcfg
     or position('stage4' in (select prosrc from pg_proc where oid = 'public.brain_worker_config()'::regprocedure)) > 0
     or not (select bool_and(relrowsecurity) from pg_class
              where oid in ('public.brain_student_params'::regclass, 'public.brain_nightly_runs'::regclass))
     or not exists (select 1 from pg_constraint where conrelid = 'public.brain_student_params'::regclass
                     and contype = 'f' and confdeltype = 'c' and confrelid = 'public.profiles'::regclass) then
    raise exception 'BRAIN STAGE 4 TEST T9 FAILED: app_config / brain functions changed, RLS off or no cascade'; end if;
  v_ok := v_ok + 1;

  raise exception 'BRAIN STAGE 4 TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
