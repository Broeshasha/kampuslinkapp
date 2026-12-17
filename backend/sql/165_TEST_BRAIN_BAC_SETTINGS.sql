-- 165_TEST_BRAIN_BAC_SETTINGS.sql - run AFTER 164 (any time). Changes nothing: it ends with an error on purpose,
-- so every test row is rolled back. Nothing deleted.
-- Expected last line: "BRAIN BAC SETTINGS TEST: ALL 4 PASSED (rolled back on purpose)".
do $t$
declare
  u uuid; r jsonb; v_ok int := 0; v_app text;
begin
  if position('bac_subjects' in coalesce((select prosrc from pg_proc where oid = to_regprocedure('public.brain_config()')), '')) = 0 then
    raise exception 'BRAIN BAC SETTINGS TEST: 164 has not run (or was rolled back)'; end if;
  select p.id into u from public.profiles p order by p.id limit 1;
  if u is null then raise exception 'BRAIN BAC SETTINGS TEST: needs one student'; end if;
  v_app := (select md5(string_agg(c.key || '=' || c.value::text, '|' order by c.key)) from public.app_config c);

  -- T1: signed out = off, no settings given out
  perform set_config('request.jwt.claims', '{}', true);
  perform set_config('request.jwt.claim.sub', '', true);
  r := public.brain_config();
  if (r ->> 'enabled')::boolean or r ? 'bac_subjects' then
    raise exception 'BRAIN BAC SETTINGS TEST T1 FAILED: signed out: %', r; end if;
  v_ok := v_ok + 1;

  -- T2: nothing set = the 3 keys are null (the app keeps app_config.bac_date / bac_subjects)
  delete from public.brain_settings where key in ('bac_subjects', 'bac_date', 'bac_date_confirmed');
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  set local role authenticated;
  r := public.brain_config();
  reset role;
  if not (r ? 'bac_subjects') or r -> 'bac_subjects' <> 'null'::jsonb or r -> 'bac_date' <> 'null'::jsonb
     or r -> 'bac_date_confirmed' <> 'null'::jsonb or (r ->> 'ok')::boolean is not true then
    raise exception 'BRAIN BAC SETTINGS TEST T2 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T3: set (test values only, rolled back) = returned as stored
  insert into public.brain_settings (key, value) values
    ('bac_subjects', '{"m":[{"key":"math","modules":[3014],"coef":7}]}'::jsonb),
    ('bac_date', '"2027-06-13T08:30:00+01:00"'::jsonb), ('bac_date_confirmed', 'false'::jsonb);
  set local role authenticated;
  r := public.brain_config();
  reset role;
  if r -> 'bac_subjects' -> 'm' -> 0 ->> 'coef' <> '7' or r ->> 'bac_date' <> '2027-06-13T08:30:00+01:00'
     or r -> 'bac_date_confirmed' <> 'false'::jsonb then
    raise exception 'BRAIN BAC SETTINGS TEST T3 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T4: app_config (= what every app version downloads) did not change; students cannot read brain_settings
  if (select md5(string_agg(c.key || '=' || c.value::text, '|' order by c.key)) from public.app_config c) <> v_app
     or has_table_privilege('authenticated', 'public.brain_settings', 'select') then
    raise exception 'BRAIN BAC SETTINGS TEST T4 FAILED: app_config changed or brain_settings readable'; end if;
  v_ok := v_ok + 1;

  raise exception 'BRAIN BAC SETTINGS TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
