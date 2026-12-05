-- 92_TEST_BAC_M_OPEN.sql - run AFTER 91 (any time). Changes nothing (ends with an error on purpose, so every
-- change made by the test is rolled back). Expected last line:
-- "BAC M TEST: ALL 5 PASSED (rolled back on purpose)".
do $t$
declare
  v_uid uuid; r jsonb; v_ok int := 0; v_m int;
begin
  select p.id into v_uid from public.profiles p order by p.id limit 1;
  select speciality_id into v_m from public.kl_bac_streams where code = 'M';
  if v_uid is null or v_m is null then raise exception 'BAC M TEST: missing data'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);

  -- T1: onboarding shows M as open, and SE is still open
  set local role authenticated;
  r := public.get_onboarding_options() -> 'bac' -> 'streams';
  reset role;
  if not exists (select 1 from jsonb_array_elements(r) x where x ->> 'code' = 'M' and (x ->> 'active')::boolean)
     or not exists (select 1 from jsonb_array_elements(r) x where x ->> 'code' = 'SE' and (x ->> 'active')::boolean) then
    raise exception 'BAC M TEST T1 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T2: a student can choose M (new app: no wilaya)
  set local role authenticated;
  perform public.set_bac_profile('M', '3AS', null, 'ar', 'calm_prism07');
  reset role;
  if (select speciality_id from public.profiles where id = v_uid) is distinct from v_m then
    raise exception 'BAC M TEST T2 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T3: the Daily 5 picker sees the 4 M modules with the confirmed coefficients
  -- (file 99 adds shared subjects marked mix_only: only the 4 M modules are counted here)
  r := (select coalesce(jsonb_agg(x), '[]'::jsonb) from jsonb_array_elements(public.daily5_sources() -> 'streams' -> 'm') x
         where not coalesce((x ->> 'mix_only')::boolean, false));
  if jsonb_array_length(r) <> 4
     or (select (x ->> 'coef')::numeric from jsonb_array_elements(r) x where (x ->> 'module_id')::int = 3014) <> 7
     or (select (x ->> 'coef')::numeric from jsonb_array_elements(r) x where (x ->> 'module_id')::int = 3012) <> 6
     or (select (x ->> 'coef')::numeric from jsonb_array_elements(r) x where (x ->> 'module_id')::int = 3011) <> 2 then
    raise exception 'BAC M TEST T3 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T4: SE is unchanged (still 3 subjects, svt coefficient 6)
  r := (select value -> 'se' from public.app_config where key = 'bac_subjects');
  if jsonb_array_length(r) <> 3
     or (select (x ->> 'coef')::numeric from jsonb_array_elements(r) x where x ->> 'key' = 'svt') <> 6 then
    raise exception 'BAC M TEST T4 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T5: the M modules belong to stream M (what the catalog sends to M students)
  if (select count(*) from public.study_modules where id between 3011 and 3014 and speciality_id = v_m) <> 4 then
    raise exception 'BAC M TEST T5 FAILED'; end if;
  v_ok := v_ok + 1;

  raise exception 'BAC M TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
