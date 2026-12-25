-- LOCAL ONLY: makes the V1 rows of the shim look like production (Arabic explanation, 3 blocks) for 226
insert into public.learn_question_i18n (question_id, lang, prompt, options, explanation)
select q.id, 'ar', 'سؤال', '["a","b","c"]', 'شرح طويل' from public.learn_questions q join public.learn_lessons l on l.id = q.lesson_id where l.v2_state is null
on conflict (question_id, lang) do update set explanation = excluded.explanation;
insert into public.learn_lesson_i18n (lesson_id, lang, title, blocks) select l.id, 'ar', 't', '[]' from public.learn_lessons l where l.v2_state is null on conflict (lesson_id, lang) do nothing;
update public.learn_lesson_i18n li set blocks = '[{"id":"a1","type":"paragraph"},{"id":"a2","type":"note"},{"id":"a3","type":"definition"}]' from public.learn_lessons l where l.id = li.lesson_id and l.v2_state is null;
