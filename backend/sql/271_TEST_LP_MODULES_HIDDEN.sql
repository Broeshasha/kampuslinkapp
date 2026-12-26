-- 271_TEST_LP_MODULES_HIDDEN.sql - run AFTER 270 (also after the import). Changes nothing: it ends with a red error on purpose
-- (everything is rolled back). Works while LP is closed and while it is open; not after 274 (Islamic sciences opened).
-- Expected last line: "LP MODULES TEST: ALL 7 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; u uuid; st record; a bigint[]; b bigint[]; c text; n int;
begin
  -- T1: rows, names, links, sequence
  if (select count(*) from public.study_modules where id between 3025 and 3031 and speciality_id = 78 and academic_year = '3AS') <> 7
     or (select count(*) from public.kl_module_meta where module_id between 3025 and 3031 and name_i18n ?& array['ar', 'fr', 'en']) <> 7 then
    raise exception 'LP MODULES TEST T1 FAILED: modules or names missing (270 has not run)'; end if;
  a := array(select module_id from public.kl_module_links where speciality_id = 78 order by module_id);
  if a <> array[3005, 3007, 3009]::bigint[] then raise exception 'LP MODULES TEST T1 FAILED: links of LP = %', a; end if;
  if exists (select 1 from public.kl_module_links where module_id between 3025 and 3031) then raise exception 'LP MODULES TEST T1 FAILED: a new module is linked to another stream'; end if;
  if (select last_value from public.study_modules_id_seq) < 3031 then raise exception 'LP MODULES TEST T1 FAILED: id sequence'; end if;
  v_ok := v_ok + 1;

  -- T2: the lock is in place, 3028 is not released and not on the CDN
  if (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids') <> '144a70125123064555198b1c301e5da9' then
    raise exception 'LP MODULES TEST T2 FAILED: the lock of 3028 is not in my_module_ids'; end if;
  if exists (select 1 from public.content_v2_releases where module_id = 3028 and (state <> 'draft' or cdn_path is not null)) then
    raise exception 'LP MODULES TEST T2 FAILED: 3028 is released or on the CDN'; end if;
  if exists (select 1 from public.app_config where value::text ~ '\m3028\M') then raise exception 'LP MODULES TEST T2 FAILED: 3028 is named in app_config'; end if;
  v_ok := v_ok + 1;

  select id into u from public.profiles p where not exists (select 1 from public.content_v2_testers t where t.user_id = p.id) order by id limit 1;
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);

  -- T3: for SE, M, TM, GE and LE students the subject list is the same as with the old text (the old query, written out)
  for st in select * from public.kl_bac_streams where code <> 'LP' order by position loop
    update public.profiles set speciality_id = st.speciality_id, academic_year = '3AS', track = 'bac', bac_stream = st.code where id = u;
    a := array(select x from public.my_module_ids() x order by x);
    b := array(select x from (
      select m.id
      from public.profiles p
      join public.specialities s on s.id = p.speciality_id
      join public.study_modules m
        on m.academic_year = p.academic_year
       and (m.speciality_id = p.speciality_id
            or (m.speciality_id is null and m.domain_id = s.domain_id)
            or exists (select 1 from public.kl_module_links ml where ml.module_id = m.id and ml.speciality_id = p.speciality_id))
       and (m.university_id is null or m.university_id = p.university_id)
      where p.id = auth.uid()
        and not exists (select 1 from public.kl_module_hidden h where h.module_id = m.id)
        and (m.id not between 3016 and 3019
             or exists (select 1 from public.content_v2_testers t where t.user_id = p.id)
             or (exists (select 1 from public.content_v2_releases r where r.module_id = m.id and r.state = 'live')
                 and not exists (select 1 from public.kl_tech_options o where o.user_id = p.id and o.module_id <> m.id)))) o(x) order by x);
    if a <> b then raise exception 'LP MODULES TEST T3 FAILED: % list was %, is %', st.code, b, a; end if;
    if a && array[3025, 3026, 3027, 3028, 3029, 3030, 3031]::bigint[] then raise exception 'LP MODULES TEST T3 FAILED: % sees an LP module %', st.code, a; end if;
  end loop;
  v_ok := v_ok + 1;

  -- T4: an LP student: 9 subjects, without Islamic sciences
  update public.profiles set speciality_id = 78, bac_stream = 'LP' where id = u;
  a := array(select x from public.my_module_ids() x order by x);
  if a <> array[3005, 3007, 3009, 3025, 3026, 3027, 3029, 3030, 3031]::bigint[] then raise exception 'LP MODULES TEST T4 FAILED: LP subjects %', a; end if;
  v_ok := v_ok + 1;

  -- T5: the worst mistakes together (3028 released, on the CDN, V2 for everybody, linked to every stream): still nothing for any student
  insert into public.content_v2_releases (module_id, rev) values (3028, 1) on conflict (module_id) do nothing;
  update public.content_v2_releases set state = 'live', cdn_rev = rev, cdn_path = 'v2/m/3028/' || rev || '-0123456789abcdef/manifest.json' where module_id = 3028;
  update public.content_v2_settings set value = '100'::jsonb where key in ('percent', 'cdn_percent');
  insert into public.kl_module_links (module_id, speciality_id) select 3028, k.speciality_id from public.kl_bac_streams k where k.code <> 'LP' on conflict do nothing;
  insert into public.learn_lessons (module_id, position, status, source_lang, chapter_ref, unit_number, unit_title, ref, v2_state)
  values (3028, 1999901, 'draft', 'ar', 'chapter_99', 99, '{}'::jsonb, 'v2/chapter_99/test270', 'v2');
  for st in select * from public.kl_bac_streams order by position loop
    update public.profiles set speciality_id = st.speciality_id, academic_year = '3AS', track = 'bac', bac_stream = st.code where id = u;
    c := concat_ws(' | ', case when exists (select 1 from public.my_module_ids() x where x = 3028) then 'my_module_ids' end,
      case when public.user_in_module(3028) then 'user_in_module' end,
      case when exists (select 1 from jsonb_array_elements(public.get_my_catalog() -> 'modules') m where (m ->> 'id')::bigint = 3028) then 'get_my_catalog' end,
      case when public.content_v2_index(99) -> 'modules' ? '3028' then 'content_v2_index' end,
      case when public.get_my_content_v2() -> 'modules' ? '3028' then 'get_my_content_v2' end,
      case when public.get_my_content_v2(3028, 'chapter_99') ->> 'error' is distinct from 'not_available' then 'get_my_content_v2(3028)' end);
    if c <> '' then raise exception 'LP MODULES TEST T5 FAILED: a % student sees 3028 in: %', st.code, c; end if;
  end loop;
  v_ok := v_ok + 1;

  -- T6: a test account on LP gets it (the founder's review)
  insert into public.content_v2_testers (user_id, note) values (u, 'test 271') on conflict (user_id) do nothing;
  update public.profiles set speciality_id = 78, bac_stream = 'LP' where id = u;
  if not public.user_in_module(3028) or not (public.content_v2_index(99) -> 'modules' ? '3028') then raise exception 'LP MODULES TEST T6 FAILED: a test account does not see 3028'; end if;
  v_ok := v_ok + 1;

  -- T7: French skills: LP added, the other labels still there
  select count(*) into n from public.learn_skills where module_id = 3009 and not (streams @> array['SE', 'M', 'TM', 'GE', 'LP']);
  if n > 0 then raise exception 'LP MODULES TEST T7 FAILED: % French skills without all 5 labels', n; end if;
  v_ok := v_ok + 1;

  raise exception 'LP MODULES TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
