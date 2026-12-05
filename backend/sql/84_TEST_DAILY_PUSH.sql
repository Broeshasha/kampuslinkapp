-- 84_TEST_DAILY_PUSH.sql - run AFTER 83, best between 17:00 and 21:59 (Algiers), when the daily push may go out.
-- Changes nothing (ends with an error on purpose, so every change made by the test is rolled back; no push is sent:
-- only kl-push sends, and it never sees this test). Expected last line:
-- "DAILY PUSH TEST: ALL 6 PASSED - full check (rolled back on purpose)".
-- Outside those hours it says "time window closed - partial check" instead: then run it again in the evening.
do $t$
declare
  now_dz timestamp := now() at time zone 'Africa/Algiers';
  today date := (now() at time zone 'Africa/Algiers')::date;
  v_min int := extract(hour from now_dz)::int * 60 + extract(minute from now_dz)::int;
  v_open boolean;
  a uuid; b uuid; r jsonb; e jsonb; v_ok int := 0;
begin
  v_open := v_min >= 7 * 60 and v_min < 22 * 60
            and v_min >= case extract(isodow from now_dz)::int when 2 then 12 * 60 when 5 then 0 when 6 then 0 else 17 * 60 end
            and v_min >= 60;
  select p.id into a from public.profiles p order by p.id limit 1;
  select p.id into b from public.profiles p where p.id <> a order by p.id limit 1;
  if b is null then raise exception 'DAILY PUSH TEST: needs 2 profiles'; end if;

  -- A = on the new app (did «تحدي اليوم» yesterday), B = old app (never did it). Both studied today (no comeback),
  -- notifications on, reminder 00:00 (so only the school-hours / quiet-hours rules decide the time).
  update public.app_config set value = 'true'::jsonb where key = 'push_daily5_enabled';
  delete from public.kl_daily5_results where user_id in (a, b);
  delete from public.kl_push_log where user_id in (a, b) and day = today;
  delete from public.study_daily where user_id in (a, b) and day = today;
  insert into public.kl_daily5_results (user_id, day, stream, score, seconds, done_at) values (a, today - 1, 'se', 4, 100, now());
  insert into public.user_reminder_state (user_id) values (a), (b) on conflict (user_id) do nothing;
  update public.user_reminder_state set unsubscribed = false, stopped = false, paused_until = null, step = 0,
         last_active_at = now(), last_sent_at = null, study_time = '00:00', study_days = '{1,2,3,4,5,6,7}'
   where user_id in (a, b);
  insert into public.study_stats (user_id) values (a), (b) on conflict (user_id) do nothing;
  update public.study_stats set current_streak = 0, last_active_date = today where user_id in (a, b);
  insert into public.push_tokens (token, user_id) values ('kl-test-84-a', a), ('kl-test-84-b', b);

  -- T1: A gets the "today's challenge" push (window open) / nothing (window closed); B (old app) never
  r := public.push_batch(100000);
  e := (select x from jsonb_array_elements(r) x where x -> 'tokens' ? 'kl-test-84-a');
  if (v_open and (e is null or e ->> 'kind' <> 'daily5'
                  or (select kind from public.kl_push_log where user_id = a and day = today) <> 'daily5'))
     or (not v_open and e is not null)
     or exists (select 1 from jsonb_array_elements(r) x where x -> 'tokens' ? 'kl-test-84-b') then
    raise exception 'DAILY PUSH TEST T1 FAILED: open % got %', v_open, e; end if;
  v_ok := v_ok + 1;

  -- T2: a second batch the same day: nothing more for A (max 1 a day)
  r := public.push_batch(100000);
  if exists (select 1 from jsonb_array_elements(r) x where x -> 'tokens' ? 'kl-test-84-a') then
    raise exception 'DAILY PUSH TEST T2 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T3: streak 3 -> the "your streak" text with the number
  delete from public.kl_push_log where user_id = a and day = today;
  update public.user_reminder_state set last_sent_at = null where user_id = a;
  update public.study_stats set current_streak = 3, last_active_date = today - 1 where user_id = a;
  r := public.push_batch(100000);
  e := (select x from jsonb_array_elements(r) x where x -> 'tokens' ? 'kl-test-84-a');
  if (v_open and (e is null or e ->> 'kind' <> 'streak_save' or position('3' in e ->> 'title') = 0
                  or position('{' in (e ->> 'title') || (e ->> 'body')) > 0))
     or (not v_open and e is not null) then
    raise exception 'DAILY PUSH TEST T3 FAILED: open % got %', v_open, e; end if;
  v_ok := v_ok + 1;

  -- T4: today's challenge already done -> nothing
  delete from public.kl_push_log where user_id = a and day = today;
  update public.user_reminder_state set last_sent_at = null where user_id = a;
  insert into public.kl_daily5_results (user_id, day, stream, score, seconds, done_at) values (a, today, 'se', 5, 90, now());
  r := public.push_batch(100000);
  if exists (select 1 from jsonb_array_elements(r) x where x -> 'tokens' ? 'kl-test-84-a') then
    raise exception 'DAILY PUSH TEST T4 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T5: switch off -> nothing (comeback pushes keep working: unchanged code)
  delete from public.kl_daily5_results where user_id = a and day = today;
  update public.app_config set value = 'false'::jsonb where key = 'push_daily5_enabled';
  r := public.push_batch(100000);
  if exists (select 1 from jsonb_array_elements(r) x where x -> 'tokens' ? 'kl-test-84-a') then
    raise exception 'DAILY PUSH TEST T5 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T6: students cannot call push_batch; the server key can
  if has_function_privilege('authenticated', 'public.push_batch(integer)', 'execute')
     or has_function_privilege('anon', 'public.push_batch(integer)', 'execute')
     or not has_function_privilege('service_role', 'public.push_batch(integer)', 'execute') then
    raise exception 'DAILY PUSH TEST T6 FAILED: grants'; end if;
  v_ok := v_ok + 1;

  raise exception 'DAILY PUSH TEST: ALL % PASSED - % (rolled back on purpose)', v_ok,
    case when v_open then 'full check' else 'time window closed - partial check, run again between 17:00 and 21:59' end;
end $t$;
