-- 230_TEST_GE_OPEN.sql - run AFTER 229. Changes nothing: it ends with a red error on purpose (everything is rolled back).
-- Expected last line: "GE OPEN TEST: ALL 4 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; u uuid; a bigint[];
begin
  if not exists (select 1 from public.kl_offers where speciality_id = 77 and year = '3AS' and enabled) then raise exception 'GE OPEN TEST T1 FAILED: GE is closed'; end if;
  v_ok := v_ok + 1;
  select id into u from public.profiles order by id limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  update public.profiles set speciality_id = 77, academic_year = '3AS' where id = u;
  a := array(select x from public.my_module_ids() x order by x);
  if a <> array[3005, 3007, 3008, 3009, 3020, 3021, 3022, 3023, 3024]::bigint[] then raise exception 'GE OPEN TEST T2 FAILED: subjects %', a; end if;
  v_ok := v_ok + 1;
  if (select count(*) from public.kl_offers where enabled and speciality_id in (74, 75, 76)) < 3 then raise exception 'GE OPEN TEST T3 FAILED: another stream is closed'; end if;
  v_ok := v_ok + 1;
  if (select value ->> 'mtm' from public.app_config where key = 'daily5_only_subjects') is null or (select jsonb_array_length(value -> 'ge') from public.app_config where key = 'daily5_only_subjects') <> 5 then raise exception 'GE OPEN TEST T4 FAILED: Daily 5'; end if;
  v_ok := v_ok + 1;
  raise exception 'GE OPEN TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
