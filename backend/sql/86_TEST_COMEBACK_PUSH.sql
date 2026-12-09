-- 86_TEST_COMEBACK_PUSH.sql - run AFTER 85, between 07:00 and 21:59 (Algiers). Changes nothing (ends with an error
-- on purpose, so every change made by the test is rolled back; nothing is sent: only kl-push sends). Expected last
-- line: "COMEBACK TEST: ALL 6 PASSED - full check (rolled back on purpose)".
do $t$
declare
  now_dz timestamp := now() at time zone 'Africa/Algiers';
  today date := (now() at time zone 'Africa/Algiers')::date;
  v_open boolean := extract(hour from now_dz) between 7 and 21 and extract(hour from now_dz) * 60 + extract(minute from now_dz) >= 60;
  a uuid; b uuid; v_q bigint; r jsonb; e jsonb; v_ok int := 0; v_cnt int;
begin
  -- A = a student on the new app with answers in a subject + a question of that subject they never answered
  select x.user_id, q.id into a, v_q
    from public.learn_quiz_attempts x
    join public.learn_lessons l on l.id = x.lesson_id
    join public.learn_lessons l2 on l2.module_id = l.module_id and l2.status = 'published'
    join public.learn_questions q on q.lesson_id = l2.id
   where not exists (select 1 from public.learn_quiz_attempts y where y.user_id = x.user_id and y.question_id = q.id)
   limit 1;
  select p.id into b from public.profiles p where p.id <> a order by p.id limit 1;
  if a is null or b is null then raise exception 'COMEBACK TEST: no student / question found'; end if;

  -- both away for 3 days (= 2 missed days: first comeback step), notifications on, reminder 00:00
  update public.app_config set value = '[2,4,7,14,30]'::jsonb where key = 'push_missed_days';
  update public.app_config set value = 'true'::jsonb where key = 'push_enabled';
  delete from public.kl_push_log where user_id in (a, b) and day = today;
  delete from public.kl_daily5_results where user_id in (a, b);
  insert into public.kl_daily5_results (user_id, day, stream, score, seconds, done_at) values (a, today - 5, 'se', 3, 100, now());
  insert into public.user_reminder_state (user_id) values (a), (b) on conflict (user_id) do nothing;
  update public.user_reminder_state set unsubscribed = false, stopped = false, paused_until = null, step = 0,
         last_active_at = now() - interval '3 days', last_sent_at = null, study_time = '00:00',
         study_days = '{1,2,3,4,5,6,7}' where user_id in (a, b);
  insert into public.push_tokens (token, user_id) values ('kl-test-86-a', a), ('kl-test-86-b', b);
  -- a real-looking stat for A's question: 40 students, 28 wrong first answers = 7 of 10 (fresh: no rebuild)
  insert into public.kl_question_stats (question_id, n, wrong, updated_at) values (v_q, 40, 28, now())
  on conflict (question_id) do update set n = 40, wrong = 28, updated_at = now();

  -- T1: A (new app) gets "N of 10 students got this wrong" with a question to open
  r := public.push_batch(100000);
  e := (select x from jsonb_array_elements(r) x where x -> 'tokens' ? 'kl-test-86-a');
  if (v_open and (e is null or e ->> 'kind' <> 'comeback' or e ->> 'question_id' is null
                  or (e ->> 'body') !~ '^[3-9] ' or (e ->> 'step')::int <> 1))
     or (not v_open and e is not null) then
    raise exception 'COMEBACK TEST T1 FAILED: open % got %', v_open, e; end if;
  v_ok := v_ok + 1;

  -- T2: B (old app) gets today's comeback text, no question
  e := (select x from jsonb_array_elements(r) x where x -> 'tokens' ? 'kl-test-86-b');
  if (v_open and (e is null or e ->> 'question_id' is not null or (e ->> 'body') ~ '^[3-9] '))
     or (not v_open and e is not null) then
    raise exception 'COMEBACK TEST T2 FAILED: %', e; end if;
  v_ok := v_ok + 1;

  -- T3: fewer than 30 students on every question -> the plain text, no number
  update public.kl_question_stats set n = least(n, 29), updated_at = now();
  delete from public.kl_push_log where user_id = a and day = today;
  update public.user_reminder_state set step = 0, last_sent_at = null where user_id = a;
  r := public.push_batch(100000);
  e := (select x from jsonb_array_elements(r) x where x -> 'tokens' ? 'kl-test-86-a');
  if (v_open and (e is null or e ->> 'question_id' is not null or (e ->> 'body') ~ '[0-9] (of|sur|من) 10'))
     or (not v_open and e is not null) then
    raise exception 'COMEBACK TEST T3 FAILED: %', e; end if;
  v_ok := v_ok + 1;

  -- T4: 5th step after 30 days away, then silence
  delete from public.kl_push_log where user_id = a and day = today;
  update public.user_reminder_state set step = 4, last_sent_at = null, last_active_at = now() - interval '32 days'
   where user_id = a;
  r := public.push_batch(100000);
  e := (select x from jsonb_array_elements(r) x where x -> 'tokens' ? 'kl-test-86-a');
  if (v_open and (e is null or (e ->> 'step')::int <> 5)) or (not v_open and e is not null) then
    raise exception 'COMEBACK TEST T4 FAILED: %', e; end if;
  delete from public.kl_push_log where user_id = a and day = today;
  update public.user_reminder_state set last_sent_at = null where user_id = a;
  r := public.push_batch(100000);
  if exists (select 1 from jsonb_array_elements(r) x where x -> 'tokens' ? 'kl-test-86-a') then
    raise exception 'COMEBACK TEST T4 FAILED: a 6th push'; end if;
  v_ok := v_ok + 1;

  -- T5: the stats rebuild runs (one batch)
  v_cnt := public._refresh_question_stats();
  if v_cnt is null or v_cnt < 0 then raise exception 'COMEBACK TEST T5 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T6: students cannot call push_batch nor read the stats
  if has_function_privilege('authenticated', 'public.push_batch(integer)', 'execute')
     or has_function_privilege('authenticated', 'public._refresh_question_stats()', 'execute')
     or has_table_privilege('authenticated', 'public.kl_question_stats', 'select') then
    raise exception 'COMEBACK TEST T6 FAILED: grants'; end if;
  v_ok := v_ok + 1;

  raise exception 'COMEBACK TEST: ALL % PASSED - % (rolled back on purpose)', v_ok,
    case when v_open then 'full check' else 'time window closed - partial check, run again between 07:00 and 21:59' end;
end $t$;
