-- 170_TEST_BRAIN_STAGE3.sql - run AFTER 169 (any time). Changes nothing: it ends with an error on purpose,
-- so every test row and every switch change is rolled back. Nothing deleted.
-- Expected last line: "BRAIN STAGE 3 TEST: ALL 9 PASSED (rolled back on purpose)".
do $t$
declare
  u1 uuid; u2 uuid; r jsonb; v_ok int := 0; v_app text; v_cfg text; v_big text;
begin
  if to_regclass('public.brain_notif_hints') is null or to_regprocedure('public.brain_worker_config()') is null
     or to_regprocedure('public.brain_home_config()') is null
     or to_regprocedure('public.brain_notif_hints_page(uuid, int)') is null then
    raise exception 'BRAIN STAGE 3 TEST: 169 has not run'; end if;
  if not has_function_privilege('service_role', 'public.brain_worker_config()', 'execute') then
    raise exception 'BRAIN STAGE 3 TEST: kl-push cannot call brain_worker_config (169 rolled back?)'; end if;
  v_app := (select md5(string_agg(c.key || '=' || c.value::text, '|' order by c.key)) from public.app_config c);
  v_cfg := (select md5(replace(prosrc, chr(13), '')) from pg_proc where oid = 'public.brain_config()'::regprocedure);

  -- two students: u1 = a test account (added here if none, rolled back), u2 = not a test account
  select t.user_id into u1 from public.content_v2_testers t order by t.user_id limit 1;
  if u1 is null then
    select p.id into u1 from public.profiles p order by p.id limit 1;
    insert into public.content_v2_testers (user_id) values (u1);
  end if;
  select p.id into u2 from public.profiles p
   where not exists (select 1 from public.content_v2_testers t where t.user_id = p.id) order by p.id limit 1;
  if u1 is null or u2 is null then raise exception 'BRAIN STAGE 3 TEST: needs 2 students (1 not a tester)'; end if;

  -- T1: kl-push reads the switches; defaults when the rows are missing
  set local role service_role;
  r := public.brain_worker_config();
  reset role;
  if r ->> 'home_ranker' is null or r ->> 'notif_planner' is null or r ->> 'mode' is null then
    raise exception 'BRAIN STAGE 3 TEST T1 FAILED: %', r; end if;
  delete from public.brain_settings where key in ('home_ranker', 'notif_planner');
  r := public.brain_worker_config();
  if r ->> 'home_ranker' <> 'off' or r ->> 'notif_planner' <> 'rules_v1' then
    raise exception 'BRAIN STAGE 3 TEST T1 FAILED (defaults): %', r; end if;
  v_ok := v_ok + 1;

  -- T2: students cannot call the kl-push functions, cannot read the hint table; anon cannot call brain_home_config
  perform set_config('request.jwt.claims', json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u1::text, true);
  begin
    set local role authenticated;
    r := public.brain_worker_config();
    reset role;
    raise exception 'BRAIN STAGE 3 TEST T2 FAILED: a student called brain_worker_config';
  exception when insufficient_privilege then reset role;
  end;
  begin
    set local role authenticated;
    r := public.brain_notif_hints_page(null, 10);
    reset role;
    raise exception 'BRAIN STAGE 3 TEST T2 FAILED: a student read the hints';
  exception when insufficient_privilege then reset role;
  end;
  if has_table_privilege('authenticated', 'public.brain_notif_hints', 'select')
     or has_table_privilege('anon', 'public.brain_notif_hints', 'select')
     or has_function_privilege('anon', 'public.brain_home_config()', 'execute') then
    raise exception 'BRAIN STAGE 3 TEST T2 FAILED: grants too wide'; end if;
  v_ok := v_ok + 1;

  -- T3: signed out = off
  perform set_config('request.jwt.claims', '{}', true);
  perform set_config('request.jwt.claim.sub', '', true);
  r := public.brain_home_config();
  if r ->> 'home_ranker' <> 'off' or (r ->> 'ok')::boolean then
    raise exception 'BRAIN STAGE 3 TEST T3 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T4: home_ranker = on but the brain is off = off for everybody
  insert into public.brain_settings (key, value) values ('home_ranker', '"on"'), ('notif_planner', '"brain_v1"')
    on conflict (key) do update set value = excluded.value;
  update public.brain_settings set value = '"off"' where key = 'mode';
  perform set_config('request.jwt.claims', json_build_object('sub', u1, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u1::text, true);
  set local role authenticated;
  r := public.brain_home_config();
  reset role;
  if r ->> 'home_ranker' <> 'off' or (r ->> 'enabled')::boolean then
    raise exception 'BRAIN STAGE 3 TEST T4 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T5: brain = testers: the tester gets "on", the other student "off"
  update public.brain_settings set value = '"testers"' where key = 'mode';
  set local role authenticated;
  r := public.brain_home_config();
  reset role;
  if r ->> 'home_ranker' <> 'on' or not (r ->> 'enabled')::boolean then
    raise exception 'BRAIN STAGE 3 TEST T5 FAILED (tester): %', r; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u2, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u2::text, true);
  set local role authenticated;
  r := public.brain_home_config();
  reset role;
  if r ->> 'home_ranker' <> 'off' then
    raise exception 'BRAIN STAGE 3 TEST T5 FAILED (not a tester): %', r; end if;
  v_ok := v_ok + 1;

  -- T6: a hint must be an object of at most 1 KB
  begin
    insert into public.brain_notif_hints (user_id, hint) values (u1, '[1,2]');
    raise exception 'BRAIN STAGE 3 TEST T6 FAILED: an array was accepted';
  exception when check_violation then null;
  end;
  select string_agg(md5(g::text), '') into v_big from generate_series(1, 40) g;   -- 1280 characters
  begin
    insert into public.brain_notif_hints (user_id, hint) values (u1, jsonb_build_object('x', v_big));
    raise exception 'BRAIN STAGE 3 TEST T6 FAILED: a hint over 1 KB was accepted';
  exception when check_violation then null;
  end;
  v_ok := v_ok + 1;

  -- T7: kl-push page = brain-on students only (testers: u1 yes, u2 no); brain off = nothing
  insert into public.brain_notif_hints (user_id, hint) values
    (u1, '{"m": 1110, "due": 4, "idle": 1, "gentle": false, "w": {"study_q_1": 0.5}}'),
    (u2, '{"m": 1200, "due": 2}')
  on conflict (user_id) do update set hint = excluded.hint;
  set local role service_role;
  r := public.brain_notif_hints_page(null, 500);
  reset role;
  if not exists (select 1 from jsonb_array_elements(r -> 'rows') x where (x ->> 'u')::uuid = u1 and (x -> 'h' ->> 'm')::int = 1110)
     or exists (select 1 from jsonb_array_elements(r -> 'rows') x where (x ->> 'u')::uuid = u2) then
    raise exception 'BRAIN STAGE 3 TEST T7 FAILED (testers): %', r; end if;
  update public.brain_settings set value = '"off"' where key = 'mode';
  r := public.brain_notif_hints_page(null, 500);
  if jsonb_array_length(r -> 'rows') <> 0 or r -> 'next_after' <> 'null'::jsonb then
    raise exception 'BRAIN STAGE 3 TEST T7 FAILED (off): %', r; end if;
  v_ok := v_ok + 1;

  -- T8: paging (brain on for all): limit 1 gives next_after = its last row; a page starts AFTER p_after
  update public.brain_settings set value = '"on"' where key = 'mode';
  r := public.brain_notif_hints_page(null, 1);
  if jsonb_array_length(r -> 'rows') <> 1 or r -> 'next_after' = 'null'::jsonb
     or r -> 'next_after' <> r -> 'rows' -> 0 -> 'u' then
    raise exception 'BRAIN STAGE 3 TEST T8 FAILED (page 1): %', r; end if;
  r := public.brain_notif_hints_page(least(u1, u2), 1000);
  if exists (select 1 from jsonb_array_elements(r -> 'rows') x where (x ->> 'u')::uuid = least(u1, u2))
     or not exists (select 1 from jsonb_array_elements(r -> 'rows') x where (x ->> 'u')::uuid = greatest(u1, u2)) then
    raise exception 'BRAIN STAGE 3 TEST T8 FAILED (page 2): %', r; end if;
  v_ok := v_ok + 1;

  -- T9: app_config (1.4.0 catalog) and brain_config() did not change; a deleted account takes its hint with it
  if (select md5(string_agg(c.key || '=' || c.value::text, '|' order by c.key)) from public.app_config c) <> v_app
     or (select md5(replace(prosrc, chr(13), '')) from pg_proc where oid = 'public.brain_config()'::regprocedure) <> v_cfg
     or not exists (select 1 from pg_constraint where conrelid = 'public.brain_notif_hints'::regclass
                     and contype = 'f' and confdeltype = 'c' and confrelid = 'public.profiles'::regclass) then
    raise exception 'BRAIN STAGE 3 TEST T9 FAILED: app_config / brain_config changed or no cascade'; end if;
  v_ok := v_ok + 1;

  raise exception 'BRAIN STAGE 3 TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
