-- 174_TEST_BRAIN_FOUNDER_NIGHTLY.sql - run AFTER 173 (any time). Changes nothing: it ends with an error on purpose,
-- so every test row is rolled back. Nothing deleted.
-- Expected last line: "BRAIN FOUNDER NIGHTLY TEST: ALL 4 PASSED (rolled back on purpose)".
do $t$
declare u_admin uuid; u_kid uuid; r jsonb; v_ok int := 0; v_app text; v_sum text;
begin
  if to_regprocedure('public.brain_founder_nightly(int)') is null
     or not has_function_privilege('authenticated', 'public.brain_founder_nightly(int)', 'execute') then
    raise exception 'BRAIN FOUNDER NIGHTLY TEST: 173 has not run (or was rolled back)'; end if;
  v_app := (select md5(string_agg(c.key || '=' || c.value::text, '|' order by c.key)) from public.app_config c);
  v_sum := (select md5(replace(prosrc, chr(13), '')) from pg_proc where oid = 'public.brain_nightly_summary(int)'::regprocedure);

  -- two accounts: one made admin here (rolled back), one not admin
  select p.id into u_admin from public.profiles p order by p.id limit 1;
  select p.id into u_kid from public.profiles p where p.id <> u_admin order by p.id limit 1;
  if u_admin is null or u_kid is null then raise exception 'BRAIN FOUNDER NIGHTLY TEST: needs 2 profiles'; end if;
  update public.profiles set is_admin = true where id = u_admin;
  update public.profiles set is_admin = false where id = u_kid;

  -- T1: a student (not admin) gets not_admin
  perform set_config('request.jwt.claims', json_build_object('sub', u_kid, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u_kid::text, true);
  set local role authenticated;
  r := public.brain_founder_nightly(7);
  reset role;
  if r ->> 'ok' <> 'false' or r ->> 'error' <> 'not_admin' then
    raise exception 'BRAIN FOUNDER NIGHTLY TEST T1 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T2: the admin reads the runs (one run logged here, rolled back) + counts, no ids
  insert into public.brain_nightly_runs (summary) values
    ('{"v": 1, "night": "2027-01-10", "line": {"shadow": 4, "live": 0, "undone": 0, "off": 0, "undo": 0, "students": 3}}'::jsonb);
  perform set_config('request.jwt.claims', json_build_object('sub', u_admin, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', u_admin::text, true);
  set local role authenticated;
  r := public.brain_founder_nightly(7);
  reset role;
  if r ->> 'ok' <> 'true' or r ->> 'night' <> '2027-01-10' or r ->> 'line' not like 'Brain night: 4 models shadow%'
     or jsonb_typeof(r -> 'runs') <> 'array' or jsonb_array_length(r -> 'runs') < 1
     or jsonb_typeof(r -> 'params_rows') <> 'number' or jsonb_typeof(r -> 'hint_rows') <> 'number'
     or lower(r::text) ~ '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' then
    raise exception 'BRAIN FOUNDER NIGHTLY TEST T2 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T3: signed out cannot call it; students still cannot call the job's summary directly
  if has_function_privilege('anon', 'public.brain_founder_nightly(int)', 'execute')
     or has_function_privilege('authenticated', 'public.brain_nightly_summary(int)', 'execute') then
    raise exception 'BRAIN FOUNDER NIGHTLY TEST T3 FAILED: anon can call it or students can call brain_nightly_summary'; end if;
  v_ok := v_ok + 1;

  -- T4: app_config and brain_nightly_summary unchanged
  if (select md5(string_agg(c.key || '=' || c.value::text, '|' order by c.key)) from public.app_config c) <> v_app
     or (select md5(replace(prosrc, chr(13), '')) from pg_proc where oid = 'public.brain_nightly_summary(int)'::regprocedure) <> v_sum then
    raise exception 'BRAIN FOUNDER NIGHTLY TEST T4 FAILED: app_config or brain_nightly_summary changed'; end if;
  v_ok := v_ok + 1;

  raise exception 'BRAIN FOUNDER NIGHTLY TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
