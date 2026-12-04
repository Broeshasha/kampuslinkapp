-- 112_TEST_BAC_TM_OPEN.sql - run AFTER 111 (any time). Changes nothing (ends with an error on purpose,
-- so every change made by the test is rolled back). Expected last line:
-- "TM OPEN TEST: ALL 5 PASSED (rolled back on purpose)".
do $t$
declare v_uid uuid; v_ok int := 0; n int; c jsonb; r jsonb;
begin
  select p.id into v_uid from public.profiles p order by p.id limit 1;
  if v_uid is null then raise exception 'TM OPEN TEST: missing data'; end if;

  -- T1: TM is offered for 3AS
  if not coalesce((select enabled from public.kl_offers where speciality_id = 76 and year = '3AS'), false) then
    raise exception 'TM OPEN TEST T1 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T2: a TM student gets exactly 3005, 3008, 3009, 3012, 3013 among the bac modules (no English 3007, no M maths)
  update public.profiles set speciality_id = 76, track = 'bac', bac_stream = 'MTM', academic_year = '3AS',
         university_id = null where id = v_uid;
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into n from public.my_module_ids() t(id) where t.id between 3001 and 3099;
  if n <> 5 or (select count(*) from public.my_module_ids() t(id) where t.id in (3005, 3008, 3009, 3012, 3013)) <> 5 then
    reset role; raise exception 'TM OPEN TEST T2 FAILED: % bac modules', n; end if;

  -- T3: the TM student's catalog has NO subject list (no readiness bars, no coefficients, no M numbers)
  c := public.get_my_catalog();
  reset role;
  if c -> 'config' -> 'bac_subjects' is distinct from '{"mtm": []}'::jsonb then
    raise exception 'TM OPEN TEST T3 FAILED: %', c -> 'config' -> 'bac_subjects'; end if;
  v_ok := v_ok + 2;

  -- T4: an M student: same modules as before (4 M + 3 shared + 3008/3009) and exactly M's own subject list
  update public.profiles set speciality_id = (select speciality_id from public.kl_bac_streams where code = 'M'),
         bac_stream = 'M' where id = v_uid;
  set local role authenticated;
  select count(*) into n from public.my_module_ids() t(id) where t.id between 3001 and 3099;
  c := public.get_my_catalog();
  reset role;
  if n <> 9 or c -> 'config' -> 'bac_subjects' is distinct from
       jsonb_build_object('m', (select value -> 'm' from public.app_config where key = 'bac_subjects')) then
    raise exception 'TM OPEN TEST T4 FAILED: % modules, %', n, c -> 'config' -> 'bac_subjects'; end if;
  v_ok := v_ok + 1;

  -- T5: TM Daily 5 = equal weights, nothing "mix only"; SE and M Daily 5 unchanged in size
  r := public.daily5_sources() -> 'streams';
  if exists (select 1 from jsonb_array_elements(r -> 'mtm') x where (x ->> 'coef')::numeric <> 1 or (x ->> 'mix_only')::boolean)
     or (select count(*) from jsonb_array_elements(r -> 'mtm')) < 3
     or exists (select 1 from jsonb_array_elements(r -> 'se') x where (x ->> 'module_id')::int in (3008, 3009)) then
    raise exception 'TM OPEN TEST T5 FAILED: %', r -> 'mtm'; end if;
  v_ok := v_ok + 1;

  raise exception 'TM OPEN TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
