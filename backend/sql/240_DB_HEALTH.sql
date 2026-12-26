-- 240_DB_HEALTH.sql  (founder + advisor 26 Dec 2026: "watch the database size")
--
-- What it does: one small function, db_health(). kl-push asks it once a day for the 08:00 Telegram report.
--   Totals only: database size, size of lessons / student data, the 5 biggest tables, number of students active in 7 days.
--   No id, no name, no row of any student. It reads sizes from Postgres itself (no table is read, except study_daily for the count).
--   Only the server key may call it. No table changed, nothing deleted.
-- Safe to run twice. Test: 241_TEST_DB_HEALTH.sql. Rollback: 240_ROLLBACK_DB_HEALTH.sql.
-- Expected result: ready = true  (the other columns are information)
begin;
set local lock_timeout = '5s';
create or replace function public.db_health()
returns jsonb language sql stable security definer set search_path = pg_catalog, pg_temp set statement_timeout = '15s' as $f$
  with t as materialized (
    select n.nspname as s, c.relname as name, pg_total_relation_size(c.oid) as b,
           -- lessons: the same for every student count. Everything else in public + auth grows with students.
           n.nspname = 'public' and (c.relname ~ '^(content_v2_|module_|specialities$|universities$|study_modules$|dz_communes$|wilayas$)'
             or c.relname in ('learn_lessons', 'learn_lesson_i18n', 'learn_cards', 'learn_card_i18n', 'learn_questions', 'learn_question_i18n', 'learn_practice',
                              'learn_exam_papers', 'learn_card_sets', 'learn_skills', 'learn_lesson_resources', 'learn_option_orders', 'study_resources'))
             and c.relname not in ('module_chat_messages') as lesson
      from pg_class c join pg_namespace n on n.oid = c.relnamespace
     where c.relkind in ('r', 'm') and n.nspname <> 'information_schema' and n.nspname !~ '^pg_'
  ), x as (
    select coalesce(sum(b) filter (where lesson), 0) as lessons, coalesce(sum(b) filter (where not lesson and s in ('public', 'auth')), 0) as students from t
  ), a as (
    select count(distinct d.user_id) as n from public.study_daily d where d.day > (now() at time zone 'Africa/Algiers')::date - 7
  )
  select jsonb_build_object(
    -- all databases of the project together: that is what Supabase counts for the 500 MB
    'db_mb', (select round(sum(pg_database_size(d.oid)) / 1048576.0, 1) from pg_database d where has_database_privilege(d.oid, 'CONNECT')),
    'lessons_mb', round(x.lessons / 1048576.0, 1),
    'students_mb', round(x.students / 1048576.0, 1),
    'active_7d', a.n,
    'mb_per_active', case when a.n > 0 then round(x.students / 1048576.0 / a.n, 3) end,
    'top', (select jsonb_agg(jsonb_build_object('t', y.name, 'mb', round(y.b / 1048576.0, 1)) order by y.b desc, y.name)
              from (select case when s = 'public' then t.name else s || '.' || t.name end as name, b from t order by b desc, t.name limit 5) y))
    from x, a
$f$;
revoke all on function public.db_health() from public, anon, authenticated;
grant execute on function public.db_health() to service_role;
commit;

select x.h ->> 'db_mb' as db_mb, x.h ->> 'lessons_mb' as lessons_mb, x.h ->> 'students_mb' as students_mb,
  (x.h ->> 'db_mb')::numeric > 0 and jsonb_array_length(x.h -> 'top') = 5 and has_function_privilege('service_role', 'public.db_health()', 'execute')
    and not has_function_privilege('authenticated', 'public.db_health()', 'execute') and not has_function_privilege('anon', 'public.db_health()', 'execute') as ready
  from (select public.db_health() as h) x;
