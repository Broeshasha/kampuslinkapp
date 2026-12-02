-- 100_TEST_BAC_M_SHARED_SUBJECTS.sql - run AFTER 99 (any time). Changes nothing (ends with an error on purpose,
-- so every change made by the test is rolled back). Expected last line:
-- "SHARED SUBJECTS TEST: ALL 4 PASSED (rolled back on purpose)".
do $t$
declare
  v_uid uuid; r jsonb; v_ok int := 0; v_m int; v_se int; n int;
begin
  select speciality_id into v_m from public.kl_bac_streams where code = 'M';
  select speciality_id into v_se from public.kl_bac_streams where code = 'SE';
  select p.id into v_uid from public.profiles p order by p.id limit 1;
  if v_m is null or v_se is null or v_uid is null then raise exception 'SHARED SUBJECTS TEST: missing data'; end if;

  -- T1: the 3 link rows exist for M, none was added for SE (SE owns the modules)
  if (select count(*) from public.kl_module_links where speciality_id = v_m and module_id in (3005, 3006, 3007)) <> 3 then
    raise exception 'SHARED SUBJECTS TEST T1 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T2: an M student's modules = the 4 M modules + the 3 shared ones (the live my_module_ids())
  update public.profiles set speciality_id = v_m, academic_year = '3AS', university_id = null where id = v_uid;
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into n from public.my_module_ids() t(id) where t.id in (3005, 3006, 3007, 3011, 3012, 3013, 3014);
  reset role;
  if n <> 7 then raise exception 'SHARED SUBJECTS TEST T2 FAILED: % of 7 modules', n; end if;
  v_ok := v_ok + 1;

  -- T3: the M Daily 5 mixes the 3 shared subjects in (mix_only), the M verified ones stay as they were
  r := public.daily5_sources() -> 'streams' -> 'm';
  if (select count(*) from jsonb_array_elements(r) x where (x ->> 'mix_only')::boolean) <> 3
     or (select (x ->> 'coef')::numeric from jsonb_array_elements(r) x where (x ->> 'module_id')::int = 3014) <> 7 then
    raise exception 'SHARED SUBJECTS TEST T3 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T4: SE unchanged (no mix_only subject), readiness bars (bac_subjects) unchanged
  r := public.daily5_sources() -> 'streams' -> 'se';
  if exists (select 1 from jsonb_array_elements(r) x where (x ->> 'mix_only')::boolean)
     or (select jsonb_array_length(value -> 'm') from public.app_config where key = 'bac_subjects') <> 3 then
    raise exception 'SHARED SUBJECTS TEST T4 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  raise exception 'SHARED SUBJECTS TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
