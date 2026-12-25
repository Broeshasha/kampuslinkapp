-- 214_TEST_TM_TECHNOLOGY.sql - run AFTER 213. Changes nothing: it ends with a red error on purpose (everything is rolled back).
-- Expected last line: "TM TECHNOLOGY TEST: ALL 9 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; u_tm uuid; u_se uuid; r jsonb; a bigint[]; b bigint[]; blocked boolean;
begin
  if (select count(*) from public.study_modules where id between 3016 and 3019 and speciality_id = 76 and university_id is null) <> 4
     or (select count(*) from public.kl_module_meta where module_id between 3016 and 3019) <> 4 then
    raise exception 'TM TECHNOLOGY TEST T1 FAILED: 213 has not run'; end if;
  v_ok := v_ok + 1;
  select id into u_tm from public.profiles where speciality_id = 76 and academic_year = '3AS'
     and not exists (select 1 from public.content_v2_testers t where t.user_id = profiles.id) order by id limit 1;
  if u_tm is null then
    select id into u_tm from public.profiles where not exists (select 1 from public.content_v2_testers t where t.user_id = profiles.id) order by id limit 1;
    update public.profiles set speciality_id = 76, academic_year = '3AS' where id = u_tm;
  end if;
  delete from public.kl_tech_options where user_id = u_tm;   -- inside this rolled-back test only
  perform set_config('request.jwt.claims', json_build_object('sub', u_tm, 'role', 'authenticated')::text, true);
  a := array(select public.my_module_ids() order by 1);
  if exists (select 1 from unnest(a) x where x between 3016 and 3019) then raise exception 'TM TECHNOLOGY TEST T2 FAILED: option shown before the choice'; end if;
  if not (3015 = any(a)) then raise exception 'TM TECHNOLOGY TEST T2 FAILED: TM maths missing'; end if;
  v_ok := v_ok + 1;
  -- the app asks only when a technology module is open for students
  update public.content_v2_releases set state = 'draft' where module_id between 3016 and 3019;
  if (public.get_my_tech_option() ->> 'needed')::boolean then raise exception 'TM TECHNOLOGY TEST T3 FAILED: asked before anything is open'; end if;
  insert into public.content_v2_releases (module_id, state) values (3017, 'live') on conflict (module_id) do update set state = 'live';
  if not (public.get_my_tech_option() ->> 'needed')::boolean then raise exception 'TM TECHNOLOGY TEST T3 FAILED: not asked'; end if;
  v_ok := v_ok + 1;
  r := public.set_my_tech_option('electrical');
  b := array(select public.my_module_ids() order by 1);
  if r ->> 'ok' <> 'true' or b is distinct from array(select x from unnest(a || 3017::bigint) x order by 1) then raise exception 'TM TECHNOLOGY TEST T4 FAILED: % %', r, b; end if;
  if (public.get_my_tech_option() ->> 'needed')::boolean then raise exception 'TM TECHNOLOGY TEST T4 FAILED: asked twice'; end if;
  v_ok := v_ok + 1;
  perform public.set_my_tech_option('process');
  b := array(select public.my_module_ids() order by 1);
  if 3017 = any(b) or not (3019 = any(b)) or (select count(*) from public.kl_tech_options where user_id = u_tm) <> 1 then raise exception 'TM TECHNOLOGY TEST T5 FAILED: change'; end if;
  v_ok := v_ok + 1;
  if public.set_my_tech_option('chemistry') ->> 'error' <> 'bad_option' or public.set_my_tech_option(null) ->> 'error' <> 'bad_option' then raise exception 'TM TECHNOLOGY TEST T6 FAILED'; end if;
  v_ok := v_ok + 1;
  -- another stream: nothing changes, and it cannot choose
  select id into u_se from public.profiles where speciality_id = 74 and academic_year = '3AS' and id <> u_tm
     and not exists (select 1 from public.content_v2_testers t where t.user_id = profiles.id) order by id limit 1;
  if u_se is not null then
    perform set_config('request.jwt.claims', json_build_object('sub', u_se, 'role', 'authenticated')::text, true);
    if public.set_my_tech_option('civil') ->> 'error' <> 'not_tm' or (public.get_my_tech_option() ->> 'needed')::boolean
       or exists (select 1 from public.my_module_ids() x where x between 3016 and 3019) or not (3004 in (select public.my_module_ids())) then
      raise exception 'TM TECHNOLOGY TEST T7 FAILED'; end if;
  end if;
  v_ok := v_ok + 1;
  -- a test account sees all four without choosing
  perform set_config('request.jwt.claims', json_build_object('sub', u_tm, 'role', 'authenticated')::text, true);
  delete from public.kl_tech_options where user_id = u_tm;
  insert into public.content_v2_testers (user_id, note) values (u_tm, 'test 214');
  if (select count(*) from public.my_module_ids() x where x between 3016 and 3019) <> 4 then raise exception 'TM TECHNOLOGY TEST T8 FAILED'; end if;
  v_ok := v_ok + 1;
  blocked := false;
  begin set local role authenticated; perform 1 from public.kl_tech_options limit 1;
  exception when insufficient_privilege then blocked := true; end;
  reset role;
  if not blocked then raise exception 'TM TECHNOLOGY TEST T9 FAILED: a student can read the choices'; end if;
  v_ok := v_ok + 1;
  raise exception 'TM TECHNOLOGY TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
