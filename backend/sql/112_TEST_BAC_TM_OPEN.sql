-- 112_TEST_BAC_TM_OPEN.sql - run AFTER 111 (any time). Changes nothing (ends with an error on purpose,
-- so every change made by the test is rolled back). Expected last line:
-- "TM OPEN TEST: ALL 3 PASSED (rolled back on purpose)".
do $t$
declare v_uid uuid; v_ok int := 0; n int;
begin
  select p.id into v_uid from public.profiles p order by p.id limit 1;
  if v_uid is null then raise exception 'TM OPEN TEST: missing data'; end if;

  -- T1: TM is offered for 3AS
  if not coalesce((select enabled from public.kl_offers where speciality_id = 76 and year = '3AS'), false) then
    raise exception 'TM OPEN TEST T1 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T2: a TM student gets exactly 3005, 3008, 3009, 3012, 3013 among the bac modules (no English 3007, no M maths)
  update public.profiles set speciality_id = 76, academic_year = '3AS', university_id = null where id = v_uid;
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into n from public.my_module_ids() t(id) where t.id between 3001 and 3099;
  if n <> 5 or (select count(*) from public.my_module_ids() t(id) where t.id in (3005, 3008, 3009, 3012, 3013)) <> 5 then
    reset role; raise exception 'TM OPEN TEST T2 FAILED: % bac modules', n; end if;
  reset role;
  v_ok := v_ok + 1;

  -- T3: M students unchanged (4 M modules + 3 shared + 3008/3009)
  update public.profiles set speciality_id = (select speciality_id from public.kl_bac_streams where code = 'M') where id = v_uid;
  set local role authenticated;
  select count(*) into n from public.my_module_ids() t(id) where t.id between 3001 and 3099;
  reset role;
  if n <> 9 then raise exception 'TM OPEN TEST T3 FAILED: % M modules', n; end if;
  v_ok := v_ok + 1;

  raise exception 'TM OPEN TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
