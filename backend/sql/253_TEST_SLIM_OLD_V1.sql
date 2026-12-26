-- 253_TEST_SLIM_OLD_V1.sql : run after 252. Read only: changes nothing.
-- Expected result: every line "ok" = true.
select * from (values
  (1, 'the switch is off and no old module is slim', (select value = 'false'::jsonb from public.app_config where key = 'slim_old_v1') and not exists (select 1 from public.kl_slim_modules where part = 'v1')),
  (2, 'five readers know slim modules', (select count(*) = 5 from pg_proc where pronamespace = 'public'::regnamespace and proname in ('get_module_manifest', 'get_practice', 'get_lesson_bundle', 'get_module_bundle', 'cdn_module_export') and prosrc ~ '_slim_(stop|open)\(')),
  (3, 'the exam papers and slides are read as before', (select count(*) = 2 and bool_and(prosrc !~ '_slim_') from pg_proc where pronamespace = 'public'::regnamespace and proname in ('get_exam_paper', 'get_module_extras'))),
  (4, 'students may call the four readers', (select bool_and(has_function_privilege('authenticated', oid, 'execute')) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('get_module_manifest', 'get_practice', 'get_lesson_bundle', 'get_module_bundle'))),
  (5, 'an old module can be exported as always', (select jsonb_array_length((public.cdn_module_export(v.module_id))::jsonb -> 'lessons') > 0 from public.module_content_versions v where v.cdn_path is not null and exists (select 1 from public.content_v2_releases r where r.module_id = v.module_id) order by v.module_id limit 1))
) x(n, what, ok) order by n;
