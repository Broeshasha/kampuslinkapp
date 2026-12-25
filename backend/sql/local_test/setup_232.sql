-- LOCAL ONLY: one V1 card text, one published V1 practice problem, one V2 practice item, for 232 (after setup_226.sql)
insert into public.learn_practice (module_id, ref, chapter_ref, title, statement, parts, status)
select module_id, 'chapter_09/p_test', 'chapter_09', '{"ar":"عنوان"}', '{"ar":"نص التمرين"}', '[]', 'published' from public.module_content_versions order by module_id limit 1 on conflict do nothing;
insert into public.learn_card_i18n (card_id, lang, front, back) select c.id, 'ar', 'وجه', 'ظهر' from public.learn_cards c join public.learn_lessons l on l.id = c.lesson_id where l.v2_state is null order by c.id limit 1 on conflict do nothing;
