-- LOCAL TEST ONLY: the same 1.4.0 progress ops on OLD rows, then a dump of every row they wrote and every answer.
-- Rolled back. The runner runs it before 141 and after every step: the output must be identical (V1 byte-for-byte).
-- Times: one fixed moment (yesterday 10:00 UTC) so the rows are the same in every run.
begin;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000001"}', true) is null;
select 'review ' || public.review_card(101, true, date_trunc('day', now()) - interval '14 hours')::text;
select 'review ' || public.review_card(103, false, date_trunc('day', now()) - interval '14 hours')::text;
select 'answer ' || public.submit_answer(201, 0, date_trunc('day', now()) - interval '14 hours')::text;
select 'answer ' || public.submit_answer(202, 0, date_trunc('day', now()) - interval '14 hours')::text;
select 'lesson ' || public.complete_lesson(1, 90, date_trunc('day', now()) - interval '14 hours')::text;
select 'lesson ' || public.complete_lesson(2, 70, date_trunc('day', now()) - interval '14 hours')::text;
select 'reading ' || coalesce(public.save_reading_position(1, 'b1', 0.5, date_trunc('day', now()) - interval '14 hours')::text, 'void');
select 'sync ' || public.sync_progress(('[{"op_id":"11111111-1111-1111-1111-111111111111","kind":"like","payload":{"card_id":101,"on":true}},'
  || '{"op_id":"11111111-1111-1111-1111-111111111112","kind":"save","payload":{"card_id":102,"on":false}},'
  || '{"op_id":"11111111-1111-1111-1111-111111111113","kind":"save","payload":{"card_id":103,"on":true}},'
  || '{"op_id":"11111111-1111-1111-1111-111111111114","kind":"answer","payload":{"question_id":203,"choice":2}},'
  || '{"op_id":"11111111-1111-1111-1111-111111111115","kind":"like","payload":{"card_id":999999,"on":true}}]')::jsonb)::text;
-- draft lesson 3: refused before and after (not published, not V2)
select 'draft ' || coalesce((select 'x' from (select public.complete_lesson(3, 1, now())) z), 'x');
rollback;
begin;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000001"}', true) is null;
select public.review_card(101, true, date_trunc('day', now()) - interval '14 hours') is null;
select public.review_card(103, false, date_trunc('day', now()) - interval '14 hours') is null;
select public.submit_answer(201, 0, date_trunc('day', now()) - interval '14 hours') is null;
select public.submit_answer(202, 0, date_trunc('day', now()) - interval '14 hours') is null;
select public.complete_lesson(1, 90, date_trunc('day', now()) - interval '14 hours') is null;
select public.save_reading_position(1, 'b1', 0.5, date_trunc('day', now()) - interval '14 hours') is null;
select public.sync_progress(('[{"op_id":"11111111-1111-1111-1111-111111111111","kind":"like","payload":{"card_id":101,"on":true}},'
  || '{"op_id":"11111111-1111-1111-1111-111111111113","kind":"save","payload":{"card_id":103,"on":true}}]')::jsonb) is null;
select 'rows card_progress ' || string_agg(user_id || ':' || card_id || ':' || box || ':' || due_at || ':' || coalesce(last_reviewed_at::text, '-')
       || ':' || reps || ':' || lapses, ' | ' order by card_id) from public.learn_card_progress;
select 'rows attempts ' || string_agg(lesson_id || ':' || question_id || ':' || chosen_index || ':' || is_correct || ':' || created_at, ' | '
       order by question_id) from public.learn_quiz_attempts;
select 'rows lessons ' || string_agg(user_id || ':' || lesson_id || ':' || score || ':' || completed_at, ' | ' order by lesson_id) from public.learn_lesson_progress;
select 'rows reading ' || string_agg(lesson_id || ':' || block_id || ':' || progress || ':' || updated_at, ' | ') from public.learn_reading_position;
select 'rows daily ' || string_agg(day || ':' || cards_reviewed || ':' || answers || ':' || episodes, ' | ') from public.study_daily;
select 'rows likes ' || coalesce(string_agg(card_id::text, ',' order by card_id), '-') from public.learn_card_likes;
select 'rows saves ' || coalesce(string_agg(card_id::text, ',' order by card_id), '-') from public.learn_card_saves;
select 'rows ops ' || string_agg(kind || ':' || status || ':' || coalesce(message, '-'), ' | ' order by op_id) from public.client_ops;
select 'versions ' || string_agg(module_id || ':' || version, ',' order by module_id) from public.module_content_versions;
rollback;
