-- 148_TEST_TM_ENGLISH.sql - run AFTER 147. Changes nothing: it ends with an error on purpose (if no TM student
-- exists yet, one profile is switched to TM INSIDE the test only; rolled back).
-- Expected last line: "TM ENGLISH TEST: ALL 3 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; u uuid; ids bigint[];
begin
  -- T1: the link exists, owner of 3007 unchanged (SE 74)
  if not exists (select 1 from public.kl_module_links where module_id = 3007 and speciality_id = 76) then
    raise exception 'TM ENGLISH TEST T1 FAILED: 147 has not run (or was rolled back)'; end if;
  if (select speciality_id from public.study_modules where id = 3007) is distinct from 74 then
    raise exception 'TM ENGLISH TEST T1 FAILED: owner of 3007 changed'; end if;
  v_ok := v_ok + 1;

  -- T2: a TM student now has English and still has the other shared modules
  select id into u from public.profiles where speciality_id = 76 and academic_year = '3AS' order by id limit 1;
  if u is null then
    select id into u from public.profiles order by id limit 1;
    update public.profiles set speciality_id = 76, academic_year = '3AS' where id = u;
  end if;
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  ids := array(select public.my_module_ids());
  if not (3007 = any(ids) and 3008 = any(ids) and 3009 = any(ids) and 3012 = any(ids) and 3013 = any(ids)) then
    raise exception 'TM ENGLISH TEST T2 FAILED: TM modules %', ids; end if;
  v_ok := v_ok + 1;

  -- T3: exactly one TM link to 3007 (no duplicate)
  if (select count(*) from public.kl_module_links where module_id = 3007 and speciality_id = 76) <> 1 then
    raise exception 'TM ENGLISH TEST T3 FAILED: duplicate link'; end if;
  v_ok := v_ok + 1;

  raise exception 'TM ENGLISH TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
