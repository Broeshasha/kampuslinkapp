-- 144_TEST_CONTENT_V2_MODULES.sql - run AFTER 143 (any time). Changes nothing: it ends with an error on purpose (if no
-- TM / GE student exists yet, one profile is switched to TM / GE INSIDE the test only; rolled back). Nothing deleted.
-- Expected last line: "CONTENT V2 MODULES TEST: ALL 4 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; u_tm uuid; u_ge uuid; r jsonb; ids bigint[];
begin
  -- T1: the two modules, their names, the GE link and the sequence
  if (select count(*) from public.study_modules where id in (3015, 3020) and speciality_id = 76 and university_id is null) <> 2
     or (select count(*) from public.kl_module_meta where module_id in (3015, 3020)) <> 2
     or not exists (select 1 from public.kl_module_links where module_id = 3020 and speciality_id = 77)
     or (select last_value from public.study_modules_id_seq) < 3020 then
    raise exception 'CONTENT V2 MODULES TEST T1 FAILED: 143 has not run (or was rolled back)'; end if;
  if (select name_i18n from public.kl_module_meta where module_id = 3015) is distinct from
     (select name_i18n from public.kl_module_meta where module_id = 3014) then
    raise exception 'CONTENT V2 MODULES TEST T1 FAILED: 3015 name differs from 3014'; end if;
  v_ok := v_ok + 1;

  -- a TM student and a GE student (or a profile switched to them inside this rolled-back test)
  select id into u_tm from public.profiles where speciality_id = 76 and academic_year = '3AS' order by id limit 1;
  if u_tm is null then
    select id into u_tm from public.profiles order by id limit 1;
    update public.profiles set speciality_id = 76, academic_year = '3AS' where id = u_tm;
  end if;
  select id into u_ge from public.profiles where speciality_id = 77 and academic_year = '3AS' and id <> u_tm order by id limit 1;
  if u_ge is null then
    select id into u_ge from public.profiles where id <> u_tm order by id limit 1;
    update public.profiles set speciality_id = 77, academic_year = '3AS' where id = u_ge;
  end if;

  -- T2: TM students have 3015 and 3020 in their modules (the new app can read V2 for them)
  perform set_config('request.jwt.claims', json_build_object('sub', u_tm, 'role', 'authenticated')::text, true);
  ids := array(select public.my_module_ids());
  if not (3015 = any(ids) and 3020 = any(ids)) then raise exception 'CONTENT V2 MODULES TEST T2 FAILED: TM modules %', ids; end if;
  v_ok := v_ok + 1;

  -- T3: ...but 1.4.0 shows neither (no published lesson): not in the catalog
  r := public.get_my_catalog();
  if exists (select 1 from jsonb_array_elements(r -> 'modules') x where (x ->> 'id')::bigint in (3015, 3020))
     and not exists (select 1 from public.learn_lessons where module_id in (3015, 3020) and status = 'published') then
    raise exception 'CONTENT V2 MODULES TEST T3 FAILED: 1.4.0 catalog lists 3015/3020'; end if;
  if exists (select 1 from public.learn_lessons where module_id in (3015, 3020) and status = 'published') then
    raise exception 'CONTENT V2 MODULES TEST T3 FAILED: a published lesson exists in 3015/3020 (V2 must never be published)'; end if;
  v_ok := v_ok + 1;

  -- T4: GE students get philosophy 3020, not maths 3015
  perform set_config('request.jwt.claims', json_build_object('sub', u_ge, 'role', 'authenticated')::text, true);
  ids := array(select public.my_module_ids());
  if not (3020 = any(ids)) or 3015 = any(ids) then raise exception 'CONTENT V2 MODULES TEST T4 FAILED: GE modules %', ids; end if;
  v_ok := v_ok + 1;

  raise exception 'CONTENT V2 MODULES TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
