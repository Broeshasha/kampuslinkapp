-- 90_TEST_ONBOARDING_USERNAMES.sql - run AFTER 89 (any time). Changes nothing (ends with an error on purpose, so
-- every change made by the test is rolled back). Expected last line:
-- "USERNAME TEST: ALL 7 PASSED (rolled back on purpose)".
do $t$
declare
  v_uid uuid; v_other uuid; r jsonb; v_ok int := 0; v_err text; v_stream text; v_year text; s text; v_taken text;
begin
  select p.id into v_uid from public.profiles p order by p.id limit 1;
  select p.id into v_other from public.profiles p where p.id <> v_uid and p.username is not null order by p.id limit 1;
  select b.code, l.year into v_stream, v_year
    from public.kl_bac_streams b join public.kl_study_levels l on l.year_system = 'bac'
   where public._is_offered(b.speciality_id, l.year) limit 1;
  if v_uid is null or v_other is null or v_stream is null then raise exception 'USERNAME TEST: missing data'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);

  -- T1: 3 free, allowed suggestions
  set local role authenticated;
  r := public.suggest_usernames();
  reset role;
  if jsonb_array_length(r) <> 3 then raise exception 'USERNAME TEST T1 FAILED: %', r; end if;
  for s in select jsonb_array_elements_text(r) loop
    if s !~ '^[a-z0-9_.]{3,20}$' or public._username_blocked(s)
       or exists (select 1 from public.profiles x where lower(x.username) = s) then
      raise exception 'USERNAME TEST T1 FAILED: %', s; end if;
  end loop;
  v_ok := v_ok + 1;

  -- T2: bad words refused (plain, hidden with digits / dots, arabizi); normal words that only look close are fine
  if not (public._username_blocked('fuck_you') and public._username_blocked('f.u.c.k') and public._username_blocked('sh1t99')
          and public._username_blocked('zebi_dz') and public._username_blocked('9ahba') and public._username_blocked('nik_12')
          and public._username_blocked('admin_bac') and public._username_blocked('bot')) then
    raise exception 'USERNAME TEST T2 FAILED: a bad name passed'; end if;
  if public._username_blocked('nike_fan') or public._username_blocked('sextant') or public._username_blocked('swift_comet42')
     or public._username_blocked('therapist') or public._username_blocked('botanic') then
    raise exception 'USERNAME TEST T2 FAILED: a normal name was refused'; end if;
  v_ok := v_ok + 1;

  -- T3: check_username reasons
  select username into v_taken from public.profiles where id = v_other;
  set local role authenticated;
  if public.check_username('ab') ->> 'reason' <> 'format'
     or public.check_username('pute_42') ->> 'reason' <> 'not_allowed'
     or public.check_username(v_taken) ->> 'reason' <> 'taken'
     or not (public.check_username('calm_prism07') ->> 'ok')::boolean then
    reset role; raise exception 'USERNAME TEST T3 FAILED'; end if;
  reset role;
  v_ok := v_ok + 1;

  -- T4: onboarding WITHOUT a wilaya works (new app); the old wilaya is kept
  update public.profiles set wilaya_code = 16 where id = v_uid;
  set local role authenticated;
  r := public.set_bac_profile(v_stream, v_year, null, 'ar', 'calm_prism07');
  reset role;
  if (select username || '/' || coalesce(wilaya_code::text, 'none') from public.profiles where id = v_uid) <> 'calm_prism07/16' then
    raise exception 'USERNAME TEST T4 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T5: a given wilaya is still checked; old apps still send one
  set local role authenticated;
  begin
    perform public.set_bac_profile(v_stream, v_year, 77::smallint, 'ar', null);
    v_err := 'accepted';
  exception when others then v_err := sqlerrm;
  end;
  r := public.set_bac_profile(v_stream, v_year, 31::smallint, 'fr', null);
  reset role;
  if v_err <> 'invalid_wilaya' or (select wilaya_code from public.profiles where id = v_uid) <> 31 then
    raise exception 'USERNAME TEST T5 FAILED: %', v_err; end if;
  v_ok := v_ok + 1;

  -- T6: a bad username is refused by set_bac_profile too
  set local role authenticated;
  begin
    perform public.set_bac_profile(v_stream, v_year, null, 'ar', 'zebi_99');
    v_err := 'accepted';
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  if v_err <> 'username_not_allowed' then raise exception 'USERNAME TEST T6 FAILED: %', v_err; end if;
  v_ok := v_ok + 1;

  -- T7: grants (students: suggest + check; never the lists or the filter itself)
  if has_function_privilege('anon', 'public.suggest_usernames()', 'execute')
     or has_function_privilege('authenticated', 'public._username_blocked(text)', 'execute')
     or has_table_privilege('authenticated', 'public.kl_bad_words', 'select')
     or not has_function_privilege('authenticated', 'public.check_username(text)', 'execute') then
    raise exception 'USERNAME TEST T7 FAILED: grants'; end if;
  v_ok := v_ok + 1;

  raise exception 'USERNAME TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
