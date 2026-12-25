-- 228_TEST_TECH_FOR_OLD_BUILDS.sql - run AFTER 227. Changes nothing: it ends with a red error on purpose (everything is rolled back).
-- Expected last line: "TECH OLD BUILDS TEST: ALL 7 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; u uuid; a bigint[]; b bigint[]; c jsonb;
begin
  if (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids') <> '1c111c9872ea496f2af481f458bb63ea' or (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'get_my_catalog') <> '7da39cad698e5acd76db406b2707b1d8' then
    raise exception 'TECH OLD BUILDS TEST T1 FAILED: 227 has not run'; end if;
  select id into u from public.profiles p where not exists (select 1 from public.content_v2_testers t where t.user_id = p.id) order by id limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  update public.profiles set speciality_id = 76, academic_year = '3AS', track = 'bac', bac_stream = 'MTM' where id = u;
  delete from public.kl_tech_options where user_id = u;
  insert into public.content_v2_releases (module_id) values (3016), (3017), (3018), (3019) on conflict (module_id) do nothing;
  update public.content_v2_releases set state = 'draft' where module_id between 3016 and 3019;
  a := array(select x from public.my_module_ids() x where x between 3016 and 3019 order by x);
  if a <> '{}' then raise exception 'TECH OLD BUILDS TEST T1 FAILED: closed modules are shown %', a; end if;
  v_ok := v_ok + 1;
  update public.content_v2_releases set state = 'live' where module_id between 3016 and 3019;
  a := array(select x from public.my_module_ids() x where x between 3016 and 3019 order by x);
  if a <> array[3016, 3017, 3018, 3019]::bigint[] then raise exception 'TECH OLD BUILDS TEST T2 FAILED: before the choice %', a; end if;
  v_ok := v_ok + 1;
  c := public.get_my_catalog();
  if (select count(*) from jsonb_array_elements(c -> 'modules') m where (m ->> 'id')::bigint between 3016 and 3019 and m -> 'name_i18n' ->> 'ar' like 'التكنولوجيا%') <> 4 then
    raise exception 'TECH OLD BUILDS TEST T3 FAILED: names %', c -> 'modules'; end if;
  v_ok := v_ok + 1;
  if public.set_my_tech_option('mechanical') ->> 'ok' <> 'true' then raise exception 'TECH OLD BUILDS TEST T4 FAILED'; end if;
  a := array(select x from public.my_module_ids() x where x between 3016 and 3019);
  if a <> array[3018]::bigint[] then raise exception 'TECH OLD BUILDS TEST T4 FAILED: after the choice %', a; end if;
  v_ok := v_ok + 1;
  -- the other TM subjects do not depend on the choice
  a := array(select x from public.my_module_ids() x where x not between 3016 and 3019 order by x);
  delete from public.kl_tech_options where user_id = u;
  b := array(select x from public.my_module_ids() x where x not between 3016 and 3019 order by x);
  if a <> b then raise exception 'TECH OLD BUILDS TEST T5 FAILED'; end if;
  v_ok := v_ok + 1;
  update public.profiles set speciality_id = 74, bac_stream = 'SE' where id = u;
  if exists (select 1 from public.my_module_ids() x where x >= 3015) or not exists (select 1 from public.my_module_ids() x where x = 3004) then raise exception 'TECH OLD BUILDS TEST T6 FAILED: SE list'; end if;
  v_ok := v_ok + 1;
  -- a subject with neither published nor live lessons stays out of the catalogue
  update public.profiles set speciality_id = 76, bac_stream = 'MTM' where id = u;
  update public.content_v2_releases set state = 'draft' where module_id between 3016 and 3019;
  if exists (select 1 from jsonb_array_elements(public.get_my_catalog() -> 'modules') m where (m ->> 'id')::bigint between 3016 and 3019) then raise exception 'TECH OLD BUILDS TEST T7 FAILED: empty subject'; end if;
  v_ok := v_ok + 1;
  raise exception 'TECH OLD BUILDS TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
