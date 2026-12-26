-- 251_TEST_SLIM_LESSONS.sql : run after 250 (and again after 252). Read only: changes nothing.
-- Expected result: every line "ok" = true. The last lines are numbers for the report: what the skill would find, and why it waits.
select * from (values
  (1, 'both switches are off', (select count(*) = 2 and bool_and(value = 'false'::jsonb) from public.app_config where key in ('slim_lessons', 'slim_old_v1')), null),
  (2, 'no module is slim', (select count(*) = 0 from public.kl_slim_modules), null),
  (3, '11 guards are awake', (select count(*) = 11 from pg_trigger where tgname = 'trg_slim_keep' and tgenabled = 'O'), null),
  (4, 'students cannot call or read anything of it', not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and proname ~ '^_?slim_' and (has_function_privilege('anon', oid, 'execute') or has_function_privilege('authenticated', oid, 'execute')))
      and not has_table_privilege('authenticated', 'public.kl_slim_modules', 'select') and not has_table_privilege('authenticated', 'public.kl_slim_back', 'select'), null),
  (5, 'the backup role may only look (4 functions), the 3 that write need the server key', (select count(*) = 7 and bool_and(case when proname in ('slim_lesson_ready', 'slim_lesson_lines', 'slim_lesson_links', 'slim_lesson_check')
        then provolatile = 's' and has_function_privilege('kl_backup', oid, 'execute') else not has_function_privilege('kl_backup', oid, 'execute') and has_function_privilege('service_role', oid, 'execute') end)
        from pg_proc where pronamespace = 'public'::regnamespace and proname ~ '^slim_lesson_')
      and not has_table_privilege('kl_backup', 'public.learn_lesson_i18n', 'update') and not has_table_privilege('kl_backup', 'public.content_v2_items', 'update') and not has_table_privilege('service_role', 'public.kl_slim_modules', 'insert'), null),
  (6, 'students still get the new lessons', (select prosrc ~ '_slim_is' from pg_proc where oid = 'public.get_my_content_v2(bigint, text)'::regprocedure) and has_function_privilege('authenticated', 'public.get_my_content_v2(bigint, text)', 'execute'), null)
) x(n, what, ok, note)
union all
select 10 + row_number() over (order by k.skill), k.skill || ': ' || count(*) || ' modules, ' || round(coalesce(sum((r.x ->> 'bytes')::numeric), 0) / 1048576, 1) || ' MB', true,
       string_agg(distinct coalesce(r.x ->> 'why', 'ready'), ' / ')
  from (values ('slim_lessons'), ('slim_old_v1')) k(skill) cross join lateral public.slim_lesson_ready(k.skill) r(x) group by k.skill
order by 1;
