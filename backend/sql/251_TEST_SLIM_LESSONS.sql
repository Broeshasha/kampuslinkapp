-- 251_TEST_SLIM_LESSONS.sql : run after 250 (and again after 252). Read only: changes nothing.
-- Expected result: every line "ok" = true. The last lines are numbers for the report: what the skill would find, and why it waits.
select * from (values
  (1, 'both switches are off', (select count(*) = 2 and bool_and(value = 'false'::jsonb) from public.app_config where key in ('slim_lessons', 'slim_old_v1')), null),
  (2, 'no module is slim', (select count(*) = 0 from public.kl_slim_modules), null),
  (3, '11 guards are awake', (select count(*) = 11 from pg_trigger where tgname = 'trg_slim_keep' and tgenabled = 'O'), null),
  (4, 'students cannot call or read anything of it', not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and proname ~ '^_?slim_' and (has_function_privilege('anon', oid, 'execute') or has_function_privilege('authenticated', oid, 'execute')))
      and not has_table_privilege('authenticated', 'public.kl_slim_modules', 'select') and not has_table_privilege('authenticated', 'public.kl_slim_back', 'select'), null),
  (5, 'only the server key may call the 7 functions; the backup role may not', (select count(*) = 7 and bool_and(not has_function_privilege('kl_backup', oid, 'execute') and has_function_privilege('service_role', oid, 'execute'))
        and count(*) filter (where provolatile = 's') = 4 from pg_proc where pronamespace = 'public'::regnamespace and proname ~ '^slim_lesson_')
      and not has_table_privilege('kl_backup', 'public.learn_lesson_i18n', 'update') and not has_table_privilege('service_role', 'public.kl_slim_modules', 'insert'), null),
  (6, 'students still get the new lessons', (select prosrc ~ '_slim_is' from pg_proc where oid = 'public.get_my_content_v2(bigint, text)'::regprocedure) and has_function_privilege('authenticated', 'public.get_my_content_v2(bigint, text)', 'execute'), null),
  (7, 'the nine modules of the big update wait until it is done (or no longer wait, when it is)', (select bool_and((public._slim_lesson_gate(k.s, m.id) is not distinct from 'waits for the big lesson update')
      = (coalesce((select c.value #>> '{}' from public.app_config c where c.key = 'v2_big_update'), 'off') <> 'done'))
      from unnest(array[3001, 3002, 3003, 3005, 3007, 3011, 3012, 3014, 3020]) m(id), (values ('slim_lessons'), ('slim_old_v1')) k(s))
    and (select bool_and(public._slim_lesson_gate('slim_lessons', m.id) is distinct from 'waits for the big lesson update') from unnest(array[3004, 3006, 3008, 3009, 3013, 3015]) m(id)), null)
) x(n, what, ok, note)
union all
select 10 + row_number() over (order by k.skill), k.skill || ': ' || count(r.x) || ' modules, ' || round(coalesce(sum((r.x ->> 'bytes')::numeric), 0) / 1048576, 1) || ' MB', true,
       string_agg(distinct case when r.x is null then 'nothing left' else coalesce(r.x ->> 'why', 'ready') end, ' / ')
  from (values ('slim_lessons'), ('slim_old_v1')) k(skill) left join lateral jsonb_array_elements(public.slim_lesson_ready(k.skill)) r(x) on true group by k.skill
order by 1;
