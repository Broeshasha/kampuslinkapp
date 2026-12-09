-- 132_TEST_CHANNEL_READS.sql - run AFTER 131 (any time). Changes nothing (ends with an error on purpose, so every
-- change made by the test is rolled back). Expected last line:
-- "CHANNEL READS TEST: ALL 7 PASSED (rolled back on purpose)".
do $t$
declare
  v_uid uuid; v_other uuid; r jsonb; v_ok int := 0; v_err text;
begin
  select p.id into v_uid from public.profiles p order by p.id limit 1;
  select p.id into v_other from public.profiles p where p.id <> v_uid order by p.id limit 1;
  if v_uid is null then raise exception 'CHANNEL READS TEST: no profile'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
  set local role authenticated;

  -- T1: a mark is saved and read back
  perform public.set_channel_reads('[{"channel":"zz-test-physics","read_at":"2026-12-08T10:00:00Z","post":"p1"}]');
  r := public.get_channel_reads();
  if not exists (select 1 from jsonb_array_elements(r) x where x ->> 'channel' = 'zz-test-physics' and x ->> 'post' = 'p1') then
    reset role; raise exception 'CHANNEL READS TEST T1 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T2: only forward: an older mark (late outbox from another phone) changes nothing
  perform public.set_channel_reads('[{"channel":"zz-test-physics","read_at":"2026-12-08T09:00:00Z","post":"p0"}]');
  perform public.set_channel_reads('[{"channel":"zz-test-physics","read_at":"2026-12-08T11:00:00Z","post":"p2"}]');
  r := public.get_channel_reads();
  if not exists (select 1 from jsonb_array_elements(r) x where x ->> 'channel' = 'zz-test-physics' and x ->> 'post' = 'p2') then
    reset role; raise exception 'CHANNEL READS TEST T2 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T3: a phone clock in the future is capped at now + 5 minutes
  perform public.set_channel_reads('[{"channel":"zz-test-math","read_at":"2030-01-01T00:00:00Z","post":"f"}]');
  r := public.get_channel_reads();
  if exists (select 1 from jsonb_array_elements(r) x where x ->> 'channel' = 'zz-test-math'
                and (x ->> 'read_at')::timestamptz > now() + interval '6 minutes') then
    reset role; raise exception 'CHANNEL READS TEST T3 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T4: bad entries are skipped, the good one in the same batch is kept
  r := public.set_channel_reads('[{"channel":"Bad!","read_at":"2026-12-08T10:00:00Z"},{"channel":"zz-test-sci","read_at":"nope"},{"channel":"zz-test-sci","read_at":"2026-12-08T10:00:00Z"}]');
  if (r ->> 'seen')::int <> 1 then reset role; raise exception 'CHANNEL READS TEST T4 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T5: more than 50 at once is refused; the table is not readable directly
  begin
    perform public.set_channel_reads((select jsonb_agg(jsonb_build_object('channel', 'zz-c', 'read_at', now())) from generate_series(1, 51)));
    reset role; raise exception 'CHANNEL READS TEST T5 FAILED: 51 accepted';
  exception when others then
    get stacked diagnostics v_err = message_text;
    if v_err like 'CHANNEL READS TEST%' then raise; end if;
  end;
  begin
    perform 1 from public.kl_channel_reads limit 1;
    reset role; raise exception 'CHANNEL READS TEST T5 FAILED: table readable';
  exception when others then
    get stacked diagnostics v_err = message_text;
    if v_err like 'CHANNEL READS TEST%' then raise; end if;
  end;
  v_ok := v_ok + 1;

  -- T6: another student sees only their own rows (none of mine)
  if v_other is not null then
    reset role;
    perform set_config('request.jwt.claims', json_build_object('sub', v_other, 'role', 'authenticated')::text, true);
    set local role authenticated;
    r := public.get_channel_reads();
    if exists (select 1 from jsonb_array_elements(r) x where x ->> 'channel' like 'zz-test-%') then
      reset role; raise exception 'CHANNEL READS TEST T6 FAILED: sees another student''s rows'; end if;
  end if;
  reset role;
  v_ok := v_ok + 1;

  -- T7: a signed-in user with no profile row yet gets ok=false / no_profile, no error, nothing saved
  perform set_config('request.jwt.claims', json_build_object('sub', '99999999-9999-9999-9999-999999999999', 'role', 'authenticated')::text, true);
  set local role authenticated;
  r := public.set_channel_reads('[{"channel":"zz-test-physics","read_at":"2026-12-08T10:00:00Z"}]');
  if (r ->> 'ok')::boolean or r ->> 'reason' <> 'no_profile' then
    reset role; raise exception 'CHANNEL READS TEST T7 FAILED: %', r; end if;
  reset role;
  v_ok := v_ok + 1;

  raise exception 'CHANNEL READS TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
