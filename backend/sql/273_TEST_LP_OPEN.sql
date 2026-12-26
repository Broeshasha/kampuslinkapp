-- 273_TEST_LP_OPEN.sql - run AFTER 272 (before 274). Changes nothing: it ends with a red error on purpose (everything is rolled back).
-- Expected last line: "LP OPEN TEST: ALL 6 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; u uuid; a bigint[]; c jsonb; o jsonb;
begin
  select id into u from public.profiles p where not exists (select 1 from public.content_v2_testers t where t.user_id = p.id) order by id limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  -- T1: the app gets LP as an open stream; SE, M and TM are still open
  o := public.get_onboarding_options() -> 'bac' -> 'streams';
  if not exists (select 1 from jsonb_array_elements(o) s where s ->> 'code' = 'LP' and (s ->> 'active')::boolean) then raise exception 'LP OPEN TEST T1 FAILED: LP is closed'; end if;
  if (select count(*) from jsonb_array_elements(o) s where s ->> 'code' in ('SE', 'M', 'MTM') and (s ->> 'active')::boolean) <> 3 then raise exception 'LP OPEN TEST T1 FAILED: another stream is closed'; end if;
  v_ok := v_ok + 1;
  -- T2: an LP student: 9 subjects, never 3028
  update public.profiles set speciality_id = 78, academic_year = '3AS', track = 'bac', bac_stream = 'LP' where id = u;
  a := array(select x from public.my_module_ids() x order by x);
  if a <> array[3005, 3007, 3009, 3025, 3026, 3027, 3029, 3030, 3031]::bigint[] then raise exception 'LP OPEN TEST T2 FAILED: subjects %', a; end if;
  v_ok := v_ok + 1;
  -- T3: names in 3 languages for all 9
  c := public.get_my_catalog() -> 'modules';
  if (select count(*) from jsonb_array_elements(c) m where m -> 'name_i18n' ?& array['ar', 'fr', 'en']) <> 9 or jsonb_array_length(c) <> 9 then raise exception 'LP OPEN TEST T3 FAILED: names %', c; end if;
  v_ok := v_ok + 1;
  -- T4: build 22 gets the six modules with files and chapters; build 21 gets no V2 list
  c := public.content_v2_index(22);
  if (select count(*) from jsonb_each(c -> 'modules') m where m.key::bigint in (3025, 3026, 3027, 3029, 3030, 3031) and m.value ->> 'cdn_path' is not null and jsonb_array_length(m.value -> 'chapters') > 0) <> 6
     or c -> 'modules' ? '3028' then raise exception 'LP OPEN TEST T4 FAILED: V2 list'; end if;
  if public.content_v2_index(21) ->> 'enabled' <> 'false' then raise exception 'LP OPEN TEST T4 FAILED: build 21'; end if;
  v_ok := v_ok + 1;
  -- T5: Daily 5 and Brain: 6 subjects, never 3028; the other streams are still there
  if (select jsonb_array_length(value -> 'lp') from public.app_config where key = 'daily5_only_subjects') <> 6 or (select value -> 'mtm' from public.app_config where key = 'daily5_only_subjects') is null
     or (select jsonb_array_length(value -> 'lp') from public.brain_settings where key = 'bac_subjects') <> 6 or (select value -> 'se' from public.brain_settings where key = 'bac_subjects') is null
     or not (public.daily5_sources() -> 'streams' ? 'lp') then raise exception 'LP OPEN TEST T5 FAILED: Daily 5 or Brain'; end if;
  if (select string_agg(value::text, ' ') from public.app_config) ~ '\m3028\M' or (select string_agg(value::text, ' ') from public.brain_settings) ~ '\m3028\M' then raise exception 'LP OPEN TEST T5 FAILED: 3028 is named'; end if;
  v_ok := v_ok + 1;
  -- T6: the lock of 3028 is in place
  if (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids') <> '144a70125123064555198b1c301e5da9' or public.user_in_module(3028) then raise exception 'LP OPEN TEST T6 FAILED: 3028 is not locked'; end if;
  v_ok := v_ok + 1;
  raise exception 'LP OPEN TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
