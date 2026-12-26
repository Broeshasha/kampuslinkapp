-- 261_TEST_ANSWER_MEMORY.sql - run AFTER 260. Changes nothing: it ends with an error on purpose (all rolled back).
-- It uses two made-up accounts with answers of the year 2001 that exist only inside this test. No real student is touched.
-- Expected last line: "ANSWER MEMORY TEST: ALL 8 PASSED (rolled back on purpose)"
do $t$
declare v_ok int := 0; a uuid := gen_random_uuid(); c uuid := gen_random_uuid(); q bigint[]; ls bigint; k uuid; p jsonb; v_unit text; v_day date; v_code text; v_old text; v_new text;
  v_sha text := repeat('c', 64); v_cols text[]; v_rows jsonb; v_keep jsonb := '{}'::jsonb; m0 bigint; r record;
  c_stats text := 'select md5(coalesce(string_agg(question_id || '':'' || n || '':'' || wrong, '','' order by question_id), '''')) from public.kl_question_stats';
begin
  if to_regclass('public.kl_answer_memory') is null then raise exception 'ANSWER MEMORY TEST T1 FAILED: 260 has not run'; end if;
  set local lock_timeout = '5s'; set local timezone = 'UTC'; set local datestyle = 'ISO, MDY';
  if (select until > now() from public.kl_slim_lock) then raise exception 'ANSWER MEMORY TEST: the autopilot works right now. Try again in an hour. Nothing changed.'; end if;
  -- T1: closed for students and for the job
  if exists (select 1 from unnest(array['anon', 'authenticated', 'service_role']) x where has_table_privilege(x, 'public.kl_answer_memory', 'select') or has_table_privilege(x, 'public.kl_answer_memory', 'update')
       or has_function_privilege(x, 'public._slim_memory_add(date)', 'execute') or has_function_privilege(x, 'public._slim_memory_undo(date)', 'execute')
       or has_function_privilege(x, 'public._answer_left(uuid, bigint)', 'execute') or has_function_privilege(x, 'public._answer_left_modules(uuid)', 'execute'))
     or not (select relrowsecurity from pg_class where oid = 'public.kl_answer_memory'::regclass) or has_function_privilege('authenticated', 'public._refresh_question_stats()', 'execute')
    then raise exception 'ANSWER MEMORY TEST T1 FAILED'; end if;
  v_ok := v_ok + 1;
  -- made-up answers: day 1: q1 wrong then right, q2 right; day 2: q1 right again, q3 wrong; today: q1 and q2 again
  select array_agg(x.id order by x.id), min(x.lesson_id) into q, ls from (select id, lesson_id from public.learn_questions order by id limit 3) x;
  if cardinality(q) is distinct from 3 then raise exception 'ANSWER MEMORY TEST FAILED: no questions in this database'; end if;
  insert into auth.users (id) values (a), (c);
  insert into public.profiles (id) values (a), (c) on conflict (id) do nothing;
  insert into public.learn_quiz_attempts (user_id, lesson_id, question_id, chosen_index, is_correct, created_at) values
    (a, ls, q[1], 0, false, '2001-01-10 08:00+00'), (a, ls, q[1], 1, true, '2001-01-10 09:00+00'), (a, ls, q[2], 1, true, '2001-01-10 10:00+00'), (c, ls, q[1], 1, true, '2001-01-10 23:59:59+00'),
    (a, ls, q[1], 1, true, '2001-01-11 08:00+00'), (a, ls, q[3], 0, false, '2001-01-11 08:00+00'),
    (a, ls, q[1], 1, true, now()), (a, ls, q[2], 0, false, now());
  select count(*) into m0 from public.kl_answer_memory;
  -- T2: nobody remembered yet: the new count is the old count (checked only while the memory is empty)
  perform public._refresh_question_stats();
  execute c_stats into v_old;
  if m0 = 0 then
    if exists (select 1 from (select f.question_id, count(*) as n, count(*) filter (where not f.is_correct) as wrong from
          (select distinct on (t.user_id, t.question_id) t.question_id, t.is_correct from public.learn_quiz_attempts t where t.question_id is not null order by t.user_id, t.question_id, t.created_at) f group by 1) o
        left join public.kl_question_stats s using (question_id) where (s.n, s.wrong) is distinct from (o.n, o.wrong))
      then raise exception 'ANSWER MEMORY TEST T2 FAILED (if two answers have the same time this can happen: run it again)'; end if;
  end if;
  v_ok := v_ok + 1;
  -- T3: two days leave; the numbers stay
  update public.kl_slim_skills set halted = false, max_units = 50, max_rows = 1000000, max_mb = 1000 where skill = 'slim_raw';
  insert into public.app_config (key, value) values ('slim_autopilot', 'true'), ('slim_raw', 'true') on conflict (key) do update set value = 'true'::jsonb;
  delete from public.kl_slim_steps where unit like 'learn_quiz_attempts/2001-01-%';
  select array_agg(attname::text order by attnum) into v_cols from pg_attribute where attrelid = 'public.learn_quiz_attempts'::regclass and attnum > 0 and not attisdropped and attgenerated = '';
  k := (public.slim_begin('live', now()) ->> 'token')::uuid;
  foreach v_day in array array['2001-01-10', '2001-01-11']::date[] loop
    v_unit := 'learn_quiz_attempts/' || v_day;
    execute format('select jsonb_agg(jsonb_build_array(%s)) from public.learn_quiz_attempts t where (t.created_at at time zone ''UTC'')::date = $1', (select string_agg(format('t.%I::text', x), ', ') from unnest(v_cols) x)) into v_rows using v_day;
    v_keep := v_keep || jsonb_build_object(v_day::text, v_rows);
    perform public.slim_step(k, 'slim_raw', v_unit, 'planned');
    p := public.slim_prepare(k, v_unit);
    perform public.slim_step(k, 'slim_raw', v_unit, 'archived', p || jsonb_build_object('archive_sha', v_sha, 'archive_key', 'db-archive/v1/test', 'backup_night', current_date));
    perform public.slim_step(k, 'slim_raw', v_unit, 'verified', p || jsonb_build_object('archive_sha', v_sha));
    if v_day = '2001-01-10' then
      -- T4 inside: a removal that is refused remembers nothing
      v_code := null;
      begin
        update public.learn_quiz_attempts set chosen_index = 3 where user_id = c;
        perform public.slim_rows_remove(k, 'slim_raw', v_unit);
      exception when others then v_code := sqlstate; end;
      if v_code is distinct from 'KL006' or (select count(*) from public.kl_answer_memory) <> m0 then raise exception 'ANSWER MEMORY TEST T4 FAILED: %', v_code; end if;
    end if;
    perform public.slim_rows_remove(k, 'slim_raw', v_unit);
    perform public.slim_step(k, 'slim_raw', v_unit, 'done');
  end loop;
  perform public.slim_end(k, 'ok');
  select * into r from public.kl_answer_memory where user_id = a;
  if r.q is distinct from array[-q[1], q[2], -q[3]]::int[] or r.d[1] <> r.d[2] or r.d[3] <> r.d[2] + 1 then raise exception 'ANSWER MEMORY TEST T3 FAILED: memory'; end if;
  perform public._refresh_question_stats();
  execute c_stats into v_new;
  if v_new <> v_old then raise exception 'ANSWER MEMORY TEST T3 FAILED: other numbers'; end if;
  v_ok := v_ok + 2;
  -- T5: what the push asks: answered before, and the subjects he studied
  if not public._answer_left(a, q[1]) or not public._answer_left(a, q[3]) or public._answer_left(c, q[3]) or public._answer_left(gen_random_uuid(), q[1])
     or not exists (select 1 from public._answer_left_modules(a) x join public.learn_lessons l on l.module_id = x join public.learn_questions y on y.lesson_id = l.id and y.id = q[1])
     or exists (select 1 from public._answer_left_modules(gen_random_uuid())) then raise exception 'ANSWER MEMORY TEST T5 FAILED'; end if;
  v_ok := v_ok + 1;
  -- T6: only the first day comes back: exactly its questions are forgotten, the numbers stay
  k := (public.slim_begin('undo') ->> 'token')::uuid;
  perform public.slim_rows_restore(k, 'slim_raw', 'learn_quiz_attempts/2001-01-10', v_cols, v_keep -> '2001-01-10');
  if (select m.q from public.kl_answer_memory m where m.user_id = a) is distinct from array[-q[3]]::int[] or exists (select 1 from public.kl_answer_memory where user_id = c) then raise exception 'ANSWER MEMORY TEST T6 FAILED'; end if;
  perform public._refresh_question_stats();
  execute c_stats into v_new;
  if v_new <> v_old then raise exception 'ANSWER MEMORY TEST T6 FAILED: other numbers'; end if;
  v_ok := v_ok + 1;
  -- T7: the second day too: nothing is remembered any more
  perform public.slim_rows_restore(k, 'slim_raw', 'learn_quiz_attempts/2001-01-11', v_cols, v_keep -> '2001-01-11');
  perform public.slim_end(k, 'ok');
  if (select count(*) from public.kl_answer_memory) <> m0 then raise exception 'ANSWER MEMORY TEST T7 FAILED'; end if;
  v_ok := v_ok + 1;
  -- T8: account deleted by the app's own function = memory deleted
  perform public._slim_memory_add('2001-01-10');
  if not exists (select 1 from public.kl_answer_memory where user_id = a) then raise exception 'ANSWER MEMORY TEST T8 FAILED: add'; end if;
  perform set_config('request.jwt.claims', jsonb_build_object('sub', a, 'role', 'authenticated')::text, true), set_config('request.jwt.claim.sub', a::text, true);
  perform public.delete_my_account();          -- the real way
  if exists (select 1 from public.kl_answer_memory where user_id = a) then raise exception 'ANSWER MEMORY TEST T8 FAILED'; end if;
  v_ok := v_ok + 1;
  raise exception 'ANSWER MEMORY TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
