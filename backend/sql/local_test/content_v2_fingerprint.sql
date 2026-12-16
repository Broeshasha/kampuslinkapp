-- LOCAL TEST ONLY (also safe read-only on production): what the Play app 1.4.0 sees. Run with psql -At.
-- The runner takes it before 139 and after every step: the output must stay identical line by line.
begin;
-- 1) per module: version, CDN pointer, the full 1.4.0 export, published counts, glossary
select 'module ' || v.module_id || ' v' || v.version || ' cdn ' || coalesce(v.cdn_version::text, '-') || ' ' || coalesce(v.cdn_path, '-')
       || ' export ' || md5(public.cdn_module_export(v.module_id)::text)
       || ' published ' || (select count(*) from public.learn_lessons l where l.module_id = v.module_id and l.status = 'published')
       || ' glossary ' || coalesce((select md5(string_agg(g.id || coalesce(g.fr, '') || coalesce(g.ar, '') || coalesce(g.en, ''), '|' order by g.id))
                                      from public.module_glossary g where g.module_id = v.module_id), '-')
  from public.module_content_versions v order by v.module_id;
-- 2) per student: the 1.4.0 catalog (without its clock) and CDN paths
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000001"}', true) is null;
select 'catalog SE ' || md5((public.get_my_catalog() - 'generated_at')::text) || ' cdn ' || md5(coalesce(public.get_my_cdn_paths()::text, '-'));
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000002"}', true) is null;
select 'catalog TM ' || md5((public.get_my_catalog() - 'generated_at')::text) || ' cdn ' || md5(coalesce(public.get_my_cdn_paths()::text, '-'));
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000003"}', true) is null;
select 'catalog SE2 ' || md5((public.get_my_catalog() - 'generated_at')::text);
-- 3) student progress rows (never moved)
select 'progress ' || md5(coalesce((select string_agg(user_id || ':' || card_id || ':' || box, ',' order by user_id, card_id) from public.learn_card_progress), '')
       || coalesce((select string_agg(user_id || ':' || lesson_id || ':' || score, ',' order by user_id, lesson_id) from public.learn_lesson_progress), '')
       || coalesce((select string_agg(user_id || ':' || card_id, ',' order by user_id, card_id) from public.learn_card_saves), ''));
-- 4) the old content rows themselves (V1 = v2_state null; before 139 every row)
select to_regclass('public.content_v2_items') is not null as has_v2 \gset
\if :has_v2
select 'v1 rows ' || (select count(*) from public.learn_lessons where v2_state is null) || ' '
       || (select count(*) from public.learn_cards c join public.learn_lessons l on l.id = c.lesson_id where l.v2_state is null) || ' '
       || (select count(*) from public.learn_questions q join public.learn_lessons l on l.id = q.lesson_id where l.v2_state is null)
       || ' sets ' || (select count(*) from public.learn_card_sets) || ' practice ' || (select count(*) from public.learn_practice)
       || ' exams ' || (select count(*) from public.learn_exam_papers);
\else
select 'v1 rows ' || (select count(*) from public.learn_lessons) || ' ' || (select count(*) from public.learn_cards) || ' '
       || (select count(*) from public.learn_questions) || ' sets ' || (select count(*) from public.learn_card_sets)
       || ' practice ' || (select count(*) from public.learn_practice) || ' exams ' || (select count(*) from public.learn_exam_papers);
\endif
rollback;
