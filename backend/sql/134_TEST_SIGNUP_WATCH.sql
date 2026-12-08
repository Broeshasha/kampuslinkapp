-- 134_TEST_SIGNUP_WATCH.sql - run AFTER 133. Changes nothing (ends with an error on purpose: all rolled back).
-- Expected last line: "SIGNUP WATCH TEST: ALL 4 PASSED (rolled back on purpose)".
do $t$
declare r jsonb; base_hour bigint; base_7d bigint; v_ok int := 0; v_err text;
begin
  r := public.autopilot_signup_state();
  base_hour := (r ->> 'last_hour')::bigint; base_7d := (r ->> 'total_7d')::bigint;

  -- T1: shape + thresholds present
  if r ->> 'avg_hour_7d' is null or (r -> 'cfg' ->> 'max_hour') is null then
    raise exception 'SIGNUP WATCH TEST T1 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T2: 3 guests now + 2 guests 3 days ago + 1 normal account now -> last_hour +3, total_7d +5 (normal not counted)
  insert into auth.users (id, is_anonymous, created_at) values
    (gen_random_uuid(), true, now()), (gen_random_uuid(), true, now()), (gen_random_uuid(), true, now() - interval '10 minutes'),
    (gen_random_uuid(), true, now() - interval '3 days'), (gen_random_uuid(), true, now() - interval '3 days'),
    (gen_random_uuid(), false, now());
  r := public.autopilot_signup_state();
  if (r ->> 'last_hour')::bigint <> base_hour + 3 or (r ->> 'total_7d')::bigint <> base_7d + 5 then
    raise exception 'SIGNUP WATCH TEST T2 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T3: older than 7 days is not counted
  insert into auth.users (id, is_anonymous, created_at) values (gen_random_uuid(), true, now() - interval '8 days');
  if (public.autopilot_signup_state() ->> 'total_7d')::bigint <> base_7d + 5 then
    raise exception 'SIGNUP WATCH TEST T3 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T4: students (authenticated / anon) cannot call it
  begin
    set local role authenticated;
    perform public.autopilot_signup_state();
    reset role; raise exception 'SIGNUP WATCH TEST T4 FAILED: callable by a student';
  exception when others then
    get stacked diagnostics v_err = message_text;
    reset role;
    if v_err like 'SIGNUP WATCH TEST%' then raise; end if;
  end;
  v_ok := v_ok + 1;

  raise exception 'SIGNUP WATCH TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
