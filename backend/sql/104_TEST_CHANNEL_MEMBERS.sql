-- 104_TEST_CHANNEL_MEMBERS.sql - run AFTER 103 (any time). Changes nothing (ends with an error on purpose, so every
-- change made by the test is rolled back). Expected last line:
-- "CHANNEL MEMBERS TEST: ALL 5 PASSED (rolled back on purpose)".
do $t$
declare
  v_uid uuid; r jsonb; v_ok int := 0; v_err text;
begin
  select p.id into v_uid from public.profiles p order by p.id limit 1;
  if v_uid is null then raise exception 'CHANNEL MEMBERS TEST: no profile'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
  set local role authenticated;

  -- T1: joining does NOT turn pushes on
  r := public.set_channel('zz-test-physics', true);
  if (r ->> 'joined')::boolean is not true or (r ->> 'push')::boolean then
    reset role; raise exception 'CHANNEL MEMBERS TEST T1 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T2: the bell is a second, separate switch
  r := public.set_channel('zz-test-physics', null, true);
  if not (r ->> 'push')::boolean then reset role; raise exception 'CHANNEL MEMBERS TEST T2 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T3: my channels lists it, with its push setting
  r := public.get_my_channels();
  if not exists (select 1 from jsonb_array_elements(r) x where x ->> 'channel' = 'zz-test-physics' and (x ->> 'push')::boolean) then
    reset role; raise exception 'CHANNEL MEMBERS TEST T3 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T4: leaving = one tap, pushes off with it, not in my channels any more (row kept, nothing deleted)
  r := public.set_channel('zz-test-physics', false);
  if (r ->> 'joined')::boolean or (r ->> 'push')::boolean
     or exists (select 1 from jsonb_array_elements(public.get_my_channels()) x where x ->> 'channel' = 'zz-test-physics') then
    reset role; raise exception 'CHANNEL MEMBERS TEST T4 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T5: a bad channel id is refused; the table is not readable directly
  begin
    perform public.set_channel('Bad Channel!', true);
    reset role; raise exception 'CHANNEL MEMBERS TEST T5 FAILED: bad id accepted';
  exception when others then
    get stacked diagnostics v_err = message_text;
    if v_err like 'CHANNEL MEMBERS TEST%' then raise; end if;
  end;
  begin
    perform 1 from public.kl_channel_members limit 1;
    reset role; raise exception 'CHANNEL MEMBERS TEST T5 FAILED: table readable';
  exception when others then
    get stacked diagnostics v_err = message_text;
    if v_err like 'CHANNEL MEMBERS TEST%' then raise; end if;
  end;
  reset role;
  v_ok := v_ok + 1;

  raise exception 'CHANNEL MEMBERS TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
