-- 102_TEST_HOME_STATE.sql - run AFTER 101 (any time). Changes nothing (ends with an error on purpose, so every
-- change made by the test is rolled back). Nothing is deleted. Expected last line:
-- "HOME STATE TEST: ALL 4 PASSED (rolled back on purpose)".
do $t$
declare
  v_uid uuid; r jsonb; v_ok int := 0; v_err text;
begin
  select p.id into v_uid from public.profiles p order by p.id limit 1;
  if v_uid is null then raise exception 'HOME STATE TEST: no profile'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);

  -- T1: every key the Worker reads is there; no name / wilaya / email
  set local role authenticated;
  r := public.get_home_state();
  reset role;
  if not (r ? 'stream' and r ? 'new_student' and r ? 'first_match_done' and r ? 'daily5_today'
          and r ? 'streak' and r ? 'bac' and r ? 'lang')
     or r ? 'username' or r ? 'wilaya' or r ? 'email' then
    raise exception 'HOME STATE TEST T1 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T2: an M bac student is "m"
  update public.profiles set track = 'bac', bac_stream = 'M' where id = v_uid;
  set local role authenticated;
  r := public.get_home_state();
  reset role;
  if r ->> 'stream' is distinct from 'm' then raise exception 'HOME STATE TEST T2 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T3: days to the bac is never negative
  if (r -> 'bac' ->> 'days_left') is not null and (r -> 'bac' ->> 'days_left')::int < 0 then
    raise exception 'HOME STATE TEST T3 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T4: not callable without a login
  perform set_config('request.jwt.claims', '', true);
  begin
    set local role anon;
    perform public.get_home_state();
    reset role;
    raise exception 'HOME STATE TEST T4 FAILED: anon got an answer';
  exception when others then
    get stacked diagnostics v_err = message_text;
    reset role;
    if v_err like 'HOME STATE TEST%' then raise; end if;
  end;
  v_ok := v_ok + 1;

  raise exception 'HOME STATE TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
