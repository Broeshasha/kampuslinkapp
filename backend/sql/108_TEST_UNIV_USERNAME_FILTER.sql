-- 108_TEST_UNIV_USERNAME_FILTER.sql - run AFTER 107 (any time). Changes nothing (ends with an error on purpose, so
-- every change made by the test is rolled back). Nothing is deleted. Expected last line:
-- "UNIV USERNAME TEST: ALL 3 PASSED (rolled back on purpose)".
do $t$
declare
  v_uid uuid; v_ok int := 0; v_err text;
begin
  select p.id into v_uid from public.profiles p order by p.id limit 1;
  if v_uid is null then raise exception 'UNIV USERNAME TEST: no profile'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);

  -- T1: a bad name is refused with the same answer as the bac form
  begin
    set local role authenticated;
    perform public.complete_onboarding('fuck_you', -1, -1, '1', 'fr');
    reset role;
    raise exception 'UNIV USERNAME TEST T1 FAILED: bad name accepted';
  exception when others then
    get stacked diagnostics v_err = message_text;
    reset role;
    if v_err <> 'username_not_allowed' then raise exception 'UNIV USERNAME TEST T1 FAILED: %', v_err; end if;
  end;
  v_ok := v_ok + 1;

  -- T2: a name hidden with digits / dots is refused too
  begin
    set local role authenticated;
    perform public.complete_onboarding('f.u.c.k', -1, -1, '1', 'fr');
    reset role;
    raise exception 'UNIV USERNAME TEST T2 FAILED: hidden bad name accepted';
  exception when others then
    get stacked diagnostics v_err = message_text;
    reset role;
    if v_err <> 'username_not_allowed' then raise exception 'UNIV USERNAME TEST T2 FAILED: %', v_err; end if;
  end;
  v_ok := v_ok + 1;

  -- T3: a clean name passes the filter (it then stops at the made-up university -1, as before)
  begin
    set local role authenticated;
    perform public.complete_onboarding('gu_' || substr(md5(random()::text), 1, 10), -1, -1, '1', 'fr');
    reset role;
    raise exception 'UNIV USERNAME TEST T3 FAILED: made-up university accepted';
  exception when others then
    get stacked diagnostics v_err = message_text;
    reset role;
    if v_err <> 'invalid_university' then raise exception 'UNIV USERNAME TEST T3 FAILED: %', v_err; end if;
  end;
  v_ok := v_ok + 1;

  raise exception 'UNIV USERNAME TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
