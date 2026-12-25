-- 216_TEST_GE_HIDDEN.sql - run AFTER 215. Changes nothing: it ends with a red error on purpose (everything is rolled back).
-- Expected last line: "GE HIDDEN TEST: ALL 5 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; u_ge uuid; u_se uuid; a bigint[]; r jsonb;
begin
  if (select count(*) from public.study_modules where id between 3021 and 3024 and speciality_id = 77 and university_id is null) <> 4
     or (select count(*) from public.kl_module_meta where module_id between 3021 and 3024 and name_i18n ? 'ar' and name_i18n ? 'fr') <> 4
     or (select last_value from public.study_modules_id_seq) < 3024 then raise exception 'GE HIDDEN TEST T1 FAILED: 215 has not run'; end if;
  v_ok := v_ok + 1;
  if exists (select 1 from public.kl_offers where speciality_id = 77 and enabled)
     or not exists (select 1 from public.kl_offers where speciality_id = 77 and year = '3AS') then raise exception 'GE HIDDEN TEST T2 FAILED: GE is open'; end if;
  v_ok := v_ok + 1;
  select id into u_ge from public.profiles where speciality_id = 77 and academic_year = '3AS' order by id limit 1;
  if u_ge is null then
    select id into u_ge from public.profiles order by id limit 1;
    update public.profiles set speciality_id = 77, academic_year = '3AS', track = 'bac', bac_stream = 'ge' where id = u_ge;   -- rolled back
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u_ge, 'role', 'authenticated')::text, true);
  a := array(select public.my_module_ids());
  if not (a @> array[3005, 3007, 3008, 3009, 3020, 3021, 3022, 3023, 3024]::bigint[]) or 3004 = any(a) or 3006 = any(a) then
    raise exception 'GE HIDDEN TEST T3 FAILED: GE list %', a; end if;
  v_ok := v_ok + 1;
  r := public.get_my_catalog();
  if exists (select 1 from jsonb_array_elements(r -> 'modules') x where (x ->> 'id')::bigint between 3021 and 3024)
     and not exists (select 1 from public.learn_lessons where module_id between 3021 and 3024 and status = 'published') then
    raise exception 'GE HIDDEN TEST T4 FAILED: an empty GE subject is shown'; end if;
  v_ok := v_ok + 1;
  select id into u_se from public.profiles where speciality_id = 74 and academic_year = '3AS' and id <> u_ge order by id limit 1;
  if u_se is not null then
    perform set_config('request.jwt.claims', json_build_object('sub', u_se, 'role', 'authenticated')::text, true);
    if exists (select 1 from public.my_module_ids() x where x between 3020 and 3024) then raise exception 'GE HIDDEN TEST T5 FAILED: SE sees GE'; end if;
  end if;
  v_ok := v_ok + 1;
  raise exception 'GE HIDDEN TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
