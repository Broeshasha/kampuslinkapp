-- 146_TEST_CONTENT_V2_LANG_GE.sql - run AFTER 145 (any time). Changes nothing: it ends with an error on purpose (if no
-- GE student exists yet, one profile is switched to GE INSIDE the test only; rolled back). Nothing deleted.
-- Expected last line: "CONTENT V2 LANG GE TEST: ALL 3 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; u uuid; ids bigint[];
begin
  -- T1: 3008 and 3009 linked to GE (77), the 109 links (M 75, TM 76) still there, owner still SE
  if (select count(*) from public.kl_module_links where module_id in (3008, 3009) and speciality_id = 77) <> 2 then
    raise exception 'CONTENT V2 LANG GE TEST T1 FAILED: 145 has not run (or was rolled back)'; end if;
  if (select count(*) from public.kl_module_links where module_id in (3008, 3009) and speciality_id in (75, 76)) <> 4
     or (select count(*) from public.study_modules where id in (3008, 3009) and speciality_id = 74) <> 2 then
    raise exception 'CONTENT V2 LANG GE TEST T1 FAILED: the 109 links / owner changed'; end if;
  v_ok := v_ok + 1;

  -- T2: a GE student has Arabic and French
  select id into u from public.profiles where speciality_id = 77 and academic_year = '3AS' order by id limit 1;
  if u is null then
    select id into u from public.profiles order by id limit 1;
    update public.profiles set speciality_id = 77, academic_year = '3AS' where id = u;
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  ids := array(select public.my_module_ids());
  if not (3008 = any(ids) and 3009 = any(ids)) then raise exception 'CONTENT V2 LANG GE TEST T2 FAILED: GE modules %', ids; end if;
  v_ok := v_ok + 1;

  -- T3: the literary streams (LP 78, LE 79) are still NOT linked (they sit another paper)
  if exists (select 1 from public.kl_module_links where module_id in (3008, 3009) and speciality_id in (78, 79)) then
    raise exception 'CONTENT V2 LANG GE TEST T3 FAILED: a literary stream is linked'; end if;
  v_ok := v_ok + 1;

  raise exception 'CONTENT V2 LANG GE TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
