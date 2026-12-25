-- 220_TEST_OPTION_ORDER.sql - run AFTER 219. Changes nothing: it ends with a red error on purpose (everything is rolled back).
-- It re-orders ONE real question inside the test, answers it as a student, and undoes everything.
-- Expected last line: "OPTION ORDER TEST: ALL 9 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; u uuid; q record; o jsonb; b text; a text; pay jsonb; r jsonb; bad int := 0; before_all jsonb; n int; perm jsonb; blocked boolean; q2 record; s record;
begin
  if to_regprocedure('public.content_reorder_options(jsonb)') is null then raise exception 'OPTION ORDER TEST T1 FAILED: 219 has not run'; end if;
  -- a published question with 3 options and a student who has its module
  select x.id, x.correct_index, l.module_id, i.lang, i.options, p.id as uid into q
    from public.learn_questions x join public.learn_lessons l on l.id = x.lesson_id
    join public.learn_question_i18n i on i.question_id = x.id
    join public.study_modules m on m.id = l.module_id
    join public.profiles p on p.speciality_id = m.speciality_id and p.academic_year = m.academic_year
   where l.status = 'published' and l.v2_state is null and x.kind = 'mcq' and jsonb_array_length(i.options) = 3 and x.option_figures is null
     and l.module_id between 3001 and 3014 and not exists (select 1 from public.learn_option_orders k where k.question_id = x.id)
   order by x.id, i.lang limit 1;
  if q.id is null then raise exception 'OPTION ORDER TEST T1 FAILED: no question to test with'; end if;
  u := q.uid; v_ok := v_ok + 1;
  perm := '[1, 2, 0]'::jsonb;                                -- old numbers in the new order: old 0 -> 2, 1 -> 0, 2 -> 1
  o := jsonb_build_array(q.options -> 1, q.options -> 2, q.options -> 0);
  b := public._opt_md5(q.options); a := public._opt_md5(o);
  n := (array[2, 0, 1])[q.correct_index + 1];
  pay := jsonb_build_object('module_id', q.module_id, 'v2', false, 'questions', jsonb_build_array(jsonb_build_object('id', q.id, 'lang', q.lang,
         'perm', perm, 'before', b, 'after', a, 'old', q.correct_index, 'new', n)));
  select jsonb_object_agg(i.lang, i.options -> q.correct_index) into before_all from public.learn_question_i18n i where i.question_id = q.id;
  r := public.content_reorder_options(pay);
  if (r ->> 'questions')::int <> 1 or (select correct_index from public.learn_questions where id = q.id) <> n
     or (select options from public.learn_question_i18n where question_id = q.id and lang = q.lang) is distinct from o then raise exception 'OPTION ORDER TEST T2 FAILED: %', r; end if;
  v_ok := v_ok + 1;
  -- the text of the right answer is the same in every language
  if (select jsonb_object_agg(i.lang, i.options -> n) from public.learn_question_i18n i where i.question_id = q.id) is distinct from before_all then raise exception 'OPTION ORDER TEST T3 FAILED'; end if;
  v_ok := v_ok + 1;
  r := public.content_reorder_options(pay);
  if (r ->> 'questions')::int <> 0 or (r ->> 'already')::int <> 1 then raise exception 'OPTION ORDER TEST T4 FAILED: second run %', r; end if;
  v_ok := v_ok + 1;
  begin perform public.content_reorder_options(jsonb_set(pay, '{questions,0,after}', '"x"')); exception when others then bad := bad + 1; end;
  begin perform public.content_reorder_options(jsonb_set(pay, '{questions,0,perm}', '[0, 0, 1]')); exception when others then bad := bad + 1; end;
  begin perform public.content_reorder_options(jsonb_set(pay, '{questions,0,new}', to_jsonb((n + 1) % 3))); exception when others then bad := bad + 1; end;
  begin perform public.content_reorder_options(jsonb_set(pay, '{module_id}', '3015')); exception when others then bad := bad + 1; end;
  if bad <> 4 then raise exception 'OPTION ORDER TEST T5 FAILED: % of 4 refused', bad; end if;
  v_ok := v_ok + 1;
  -- grading: the change was one hour ago
  update public.learn_option_orders set changed_at = now() - interval '1 hour' where question_id = q.id;
  perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
  if not (public.submit_answer(q.id, q.correct_index, now() - interval '2 hours') ->> 'correct')::boolean     -- offline, before the change
     or (public.submit_answer(q.id, n, now() - interval '2 hours') ->> 'correct')::boolean                       -- the new number did not exist then
     or not (public.submit_answer(q.id, n, now()) ->> 'correct')::boolean                                        -- new file
     or not (public.submit_answer(q.id, q.correct_index, now()) ->> 'correct')::boolean                          -- old file, still accepted
     or (public.submit_answer(q.id, 3 - n - q.correct_index, now()) ->> 'correct')::boolean                      -- wrong in both
  then raise exception 'OPTION ORDER TEST T6 FAILED'; end if;
  v_ok := v_ok + 1;
  update public.learn_option_orders set changed_at = now() - interval '15 days', grace_until = now() - interval '1 day' where question_id = q.id;
  if (public.submit_answer(q.id, q.correct_index, now()) ->> 'correct')::boolean or not (public.submit_answer(q.id, n, now()) ->> 'correct')::boolean then
    raise exception 'OPTION ORDER TEST T7 FAILED: after the 14 days'; end if;
  v_ok := v_ok + 1;
  -- a question that was never re-ordered is graded as before
  select x.id, x.correct_index into q2 from public.learn_questions x join public.learn_lessons l on l.id = x.lesson_id
   where l.module_id = q.module_id and l.status = 'published' and l.v2_state is null and x.id <> q.id
     and not exists (select 1 from public.learn_option_orders k where k.question_id = x.id) order by x.id limit 1;
  if not (public.submit_answer(q2.id, q2.correct_index, null) ->> 'correct')::boolean or (public.submit_answer(q2.id, q2.correct_index + 1, null) ->> 'correct')::boolean then
    raise exception 'OPTION ORDER TEST T8 FAILED'; end if;
  v_ok := v_ok + 1;
  blocked := false;
  begin set local role authenticated; perform public.content_reorder_options(pay); exception when insufficient_privilege then blocked := true; end;
  reset role;
  if not blocked then raise exception 'OPTION ORDER TEST T9 FAILED: a student can re-order'; end if;
  v_ok := v_ok + 1;
  raise exception 'OPTION ORDER TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
