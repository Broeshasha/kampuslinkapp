-- 110_TEST_BAC_LANG_MODULES.sql - run AFTER 109 (any time). Changes nothing (ends with an error on purpose,
-- so every change made by the test is rolled back). Expected last line:
-- "LANG MODULES TEST: ALL 4 PASSED (rolled back on purpose)".
do $t$
declare
  v_uid uuid; v_ok int := 0; v_se int; v_m int; v_tm int; n int;
begin
  select speciality_id into v_se from public.kl_bac_streams where code = 'SE';
  select speciality_id into v_m from public.kl_bac_streams where code = 'M';
  select speciality_id into v_tm from public.kl_bac_streams where code = 'MTM';
  select p.id into v_uid from public.profiles p order by p.id limit 1;
  if v_se is null or v_m is null or v_tm is null or v_uid is null then raise exception 'LANG MODULES TEST: missing data'; end if;

  -- T1: the 2 modules, owned by SE, 3AS, bac domain, with their 3 names
  if (select count(*) from public.study_modules m join public.domains d on d.id = m.domain_id and d.code = 'bac'
       where m.id in (3008, 3009) and m.speciality_id = v_se and m.academic_year = '3AS' and m.university_id is null) <> 2
     or (select count(*) from public.kl_module_meta where module_id in (3008, 3009)
          and name_i18n ? 'ar' and name_i18n ? 'fr' and name_i18n ? 'en') <> 2 then
    raise exception 'LANG MODULES TEST T1 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T2: links M + TM, none for another stream
  if (select count(*) from public.kl_module_links where module_id in (3008, 3009) and speciality_id in (v_m, v_tm)) <> 4
     or exists (select 1 from public.kl_module_links where module_id in (3008, 3009) and speciality_id not in (v_m, v_tm)) then
    raise exception 'LANG MODULES TEST T2 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T3: SE, M and TM students all get both modules (the live my_module_ids())
  for n in select unnest(array[v_se, v_m, v_tm]) loop
    update public.profiles set speciality_id = n, academic_year = '3AS', university_id = null where id = v_uid;
    perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    if (select count(*) from public.my_module_ids() t(id) where t.id in (3008, 3009)) <> 2 then
      reset role;
      raise exception 'LANG MODULES TEST T3 FAILED for speciality %', n;
    end if;
    reset role;
  end loop;
  v_ok := v_ok + 1;

  -- T4: no other stream gets them (Letters-Philosophy = a different paper)
  update public.profiles set speciality_id = (select speciality_id from public.kl_bac_streams where code = 'LP'),
         academic_year = '3AS', university_id = null where id = v_uid;
  set local role authenticated;
  if exists (select 1 from public.my_module_ids() t(id) where t.id in (3008, 3009)) then
    reset role; raise exception 'LANG MODULES TEST T4 FAILED'; end if;
  reset role;
  v_ok := v_ok + 1;

  raise exception 'LANG MODULES TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
