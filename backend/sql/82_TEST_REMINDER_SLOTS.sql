-- 82_TEST_REMINDER_SLOTS.sql - run AFTER 81. Changes nothing (ends with an error on purpose, so every change made by
-- the test is rolled back). Expected last line: "SLOTS TEST: ALL 5 PASSED (rolled back on purpose)".
do $t$
declare v_uid uuid; r jsonb; v_ok int := 0; n int; v_err text;
begin
  select p.id into v_uid from public.profiles p order by p.id limit 1;
  if v_uid is null then raise exception 'SLOTS TEST: no profile'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', v_uid, 'role', 'authenticated')::text, true);
  update public.app_config set value = '{"after_school": "18:30", "after_dinner": "20:30", "late_evening": "21:30"}'::jsonb
   where key = 'reminder_slots';

  -- T1: the 3 slots
  set local role authenticated;
  r := public.get_reminder_slots();
  reset role;
  if r -> 'slots' ->> 'after_school' <> '18:30' or r -> 'slots' ->> 'after_dinner' <> '20:30'
     or r -> 'slots' ->> 'late_evening' <> '21:30' then raise exception 'SLOTS TEST T1 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T2: choose "after school" -> reminder on at 18:30, slot saved
  set local role authenticated;
  r := public.set_reminder_slot('after_school');
  reset role;
  if (select study_time || '/' || study_slot || '/' || unsubscribed::text from public.user_reminder_state where user_id = v_uid)
     <> '18:30/after_school/false' or r ->> 'slot' <> 'after_school' then
    raise exception 'SLOTS TEST T2 FAILED: %', r; end if;
  v_ok := v_ok + 1;

  -- T3: "not now" (null) changes nothing; an unknown slot is refused
  set local role authenticated;
  r := public.set_reminder_slot(null);
  begin
    perform public.set_reminder_slot('midnight');
    v_err := 'accepted';
  exception when others then v_err := sqlerrm;
  end;
  reset role;
  if (select study_time from public.user_reminder_state where user_id = v_uid) <> '18:30' or v_err <> 'invalid_slot'
     or r ->> 'slot' <> 'after_school' then
    raise exception 'SLOTS TEST T3 FAILED: % %', v_err, r; end if;
  v_ok := v_ok + 1;

  -- T4: the founder moves "after school" to 19:00 -> apply_reminder_slots moves the student
  update public.app_config set value = jsonb_set(value, '{after_school}', '"19:00"') where key = 'reminder_slots';
  n := public.apply_reminder_slots();
  if n < 1 or (select study_time from public.user_reminder_state where user_id = v_uid) <> '19:00' then
    raise exception 'SLOTS TEST T4 FAILED: % moved', n; end if;
  v_ok := v_ok + 1;

  -- T5: students cannot move everyone; they can read and choose
  if has_function_privilege('authenticated', 'public.apply_reminder_slots()', 'execute')
     or has_function_privilege('anon', 'public.set_reminder_slot(text)', 'execute')
     or not has_function_privilege('authenticated', 'public.set_reminder_slot(text)', 'execute')
     or not has_function_privilege('service_role', 'public.apply_reminder_slots()', 'execute') then
    raise exception 'SLOTS TEST T5 FAILED: grants'; end if;
  v_ok := v_ok + 1;

  raise exception 'SLOTS TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
