-- 275_TEST_ISLAMIC_OPEN.sql - run AFTER 274. Changes nothing: it ends with a red error on purpose (everything is rolled back).
-- Expected last line: "ISLAMIC OPEN TEST: ALL 4 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; u uuid; st record; a bigint[]; c jsonb;
begin
  if (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids') <> '1c111c9872ea496f2af481f458bb63ea' then raise exception 'ISLAMIC OPEN TEST T1 FAILED: 274 has not run'; end if;
  if exists (select 1 from public.brain_settings b, jsonb_each(b.value) e where b.key = 'bac_subjects' and jsonb_typeof(e.value) = 'array'
              and (select count(*) from jsonb_array_elements(e.value) x where x ->> 'key' = 'islamic' and (x ->> 'coef')::int = 2) <> 1) then raise exception 'ISLAMIC OPEN TEST T1 FAILED: Brain'; end if;
  v_ok := v_ok + 1;
  select id into u from public.profiles p where not exists (select 1 from public.content_v2_testers t where t.user_id = p.id) order by id limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  -- T2: every stream has it once, with its name, lessons and files (build 22); build 21 gets no V2 list
  for st in select * from public.kl_bac_streams order by position loop
    update public.profiles set speciality_id = st.speciality_id, academic_year = '3AS', track = 'bac', bac_stream = st.code where id = u;
    if (select count(*) from public.my_module_ids() x where x = 3028) <> 1 then raise exception 'ISLAMIC OPEN TEST T2 FAILED: % does not have it', st.code; end if;
    if (select count(*) from jsonb_array_elements(public.get_my_catalog() -> 'modules') m where (m ->> 'id')::bigint = 3028 and m -> 'name_i18n' ->> 'ar' = 'العلوم الإسلامية') <> 1 then raise exception 'ISLAMIC OPEN TEST T2 FAILED: % name', st.code; end if;
    c := public.content_v2_index(22) -> 'modules' -> '3028';
    if c ->> 'cdn_path' is null or jsonb_array_length(c -> 'chapters') = 0 then raise exception 'ISLAMIC OPEN TEST T2 FAILED: % lessons', st.code; end if;
    if public.content_v2_index(21) ->> 'enabled' <> 'false' then raise exception 'ISLAMIC OPEN TEST T2 FAILED: build 21'; end if;
    -- T3: nothing else of LP reached another stream
    a := array(select x from public.my_module_ids() x where x between 3025 and 3031 and x <> 3028);
    if st.code <> 'LP' and a <> '{}' then raise exception 'ISLAMIC OPEN TEST T3 FAILED: % got %', st.code, a; end if;
  end loop;
  v_ok := v_ok + 2;
  -- T4: switched off per module, it is gone again
  perform public.content_v2_set_state(3028, 'off');
  if public.content_v2_index(22) -> 'modules' ? '3028' or exists (select 1 from jsonb_array_elements(public.get_my_catalog() -> 'modules') m where (m ->> 'id')::bigint = 3028) then raise exception 'ISLAMIC OPEN TEST T4 FAILED: the off switch'; end if;
  v_ok := v_ok + 1;
  raise exception 'ISLAMIC OPEN TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
