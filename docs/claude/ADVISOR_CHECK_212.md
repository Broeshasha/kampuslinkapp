# SQL 212: one read-only check (content + Brain), 25 Dec 2026

Changes nothing. Totals only, no student data. Tested on a throw-away database, empty and filled.
Needed for the content report (what is live) and the Brain health check. Run the whole block, then send the full result (copy as JSON).
A line that says "error" is fine: send it too.

```sql
-- 212_CHECK_CONTENT_AND_BRAIN.sql  (founder order 25 Dec 2026) - READ ONLY. Changes nothing. No rollback needed.
-- Totals only: no student id, no name, no school. Two reports use it: the content upload and the Brain health check.
--   A. content: per bac module, what students have (V1 published), what testers have (V2), CDN version, release state
--   B. Brain: switches, nightly runs, how many students / answers / skill estimates, do the estimates change
--   C. notifications of the last 7 days: rules_v1 times against the time the Brain would have used
--   D. study per day, 21 days: students the Brain knows, and the others (before / after home_ranker)
--   E. usernames that are the same when capitals are ignored
-- One single command, no helper table (25 Dec: the first version needed one and stopped with "_chk does not exist").
-- A missing table gives a line "error: missing ...".
-- Result: ONE table (section, item, detail). Send all of it to Claude (copy as JSON).
with checks as (
  select c.s, c.i from unnest(array[
  -- A
  $q$select 'A module', m.id::text, jsonb_build_object('name', m.name, 'speciality', m.speciality_id,
      'v1_published', (select count(*) from public.learn_lessons l where l.module_id = m.id and l.v2_state is null and l.status = 'published'),
      'v1_draft', (select count(*) from public.learn_lessons l where l.module_id = m.id and l.v2_state is null and l.status = 'draft'),
      'v2', (select jsonb_object_agg(x.s, x.k) from (select l.v2_state s, count(*) k from public.learn_lessons l
              where l.module_id = m.id and l.v2_state is not null group by 1) x),
      'v2_questions', (select count(*) from public.learn_questions q join public.learn_lessons l on l.id = q.lesson_id
              where l.module_id = m.id and l.v2_state is not null),
      'v1_questions', (select count(*) from public.learn_questions q join public.learn_lessons l on l.id = q.lesson_id
              where l.module_id = m.id and l.v2_state is null),
      'exams', (select count(*) from public.learn_exam_papers e where e.module_id = m.id),
      'version', (select v.version from public.module_content_versions v where v.module_id = m.id),
      'cdn_version', (select v.cdn_version from public.module_content_versions v where v.module_id = m.id),
      'release', (select r.state || ' rev ' || r.rev from public.content_v2_releases r where r.module_id = m.id))::text
     from public.study_modules m where m.id between 3001 and 3099 order by m.id$q$,
  $q$select 'A links', l.module_id::text, string_agg(l.speciality_id::text, ', ' order by l.speciality_id)
     from public.kl_module_links l where l.module_id between 3001 and 3099 group by l.module_id order by l.module_id$q$,
  $q$select 'A setting', s.key, s.value::text from public.content_v2_settings s order by s.key$q$,
  $q$select 'A testers', 'count', count(*)::text from public.content_v2_testers$q$,
  $q$select 'A size', 'database', pg_size_pretty(pg_database_size(current_database()))$q$,
  $q$select 'A stream', s.code, (select count(*) from public.profiles p where p.speciality_id = s.speciality_id)::text || ' students'
     from public.kl_bac_streams s order by s.speciality_id$q$,
  -- B
  $q$select 'B switch', s.key, left(s.value::text, 300) || ' | set ' || to_char(s.updated_at at time zone 'Africa/Algiers', 'YYYY-MM-DD HH24:MI')
     from public.brain_settings s where s.key in ('mode', 'home_ranker', 'notif_planner', 'stage4_models') order by s.key$q$,
  $q$select 'B night', to_char(r.ran_at at time zone 'Africa/Algiers', 'YYYY-MM-DD HH24:MI'), left(r.summary::text, 260)
     from public.brain_nightly_runs r order by r.id desc limit 10$q$,
  $q$select 'B skills', 'totals', jsonb_build_object('students', count(distinct b.user_id), 'student_modules', count(*),
      'skill_estimates', sum((select count(*) from jsonb_each(coalesce(b.state -> 's', '{}')))),
      'answers_in_estimates', round(sum((select coalesce(sum((e.value ->> 1)::numeric), 0) from jsonb_each(coalesce(b.state -> 's', '{}')) e))),
      'saves_average', round(avg(b.rev), 1), 'saved_more_than_once', count(*) filter (where b.rev > 1),
      'first_row_day', min((b.updated_at at time zone 'Africa/Algiers')::date), 'updated_last_24h', count(*) filter (where b.updated_at > now() - interval '24 hours'))::text
     from public.brain_skill_state b$q$,
  $q$select 'B skills by answers', x.g, jsonb_build_object('estimates', count(*), 'average_level', round(avg(x.t), 3), 'spread', round(coalesce(stddev_pop(x.t), 0), 3))::text
     from (select (e.value ->> 0)::numeric t, case when (e.value ->> 1)::numeric < 3 then '1) under 3 answers' when (e.value ->> 1)::numeric < 10 then '2) 3 to 9 answers'
             when (e.value ->> 1)::numeric < 30 then '3) 10 to 29 answers' else '4) 30 answers or more' end g
           from public.brain_skill_state b, jsonb_each(coalesce(b.state -> 's', '{}')) e) x group by x.g order by x.g$q$,
  $q$select 'B cards', 'totals', jsonb_build_object('students', count(distinct c.user_id), 'cards', sum(c.cards))::text from public.brain_card_memory c$q$,
  $q$select 'B hints', 'totals', jsonb_build_object('students', count(*), 'with_a_study_time', count(*) filter (where h.hint ? 'm'),
      'updated_last_36h', count(*) filter (where h.updated_at > now() - interval '36 hours'))::text from public.brain_notif_hints h$q$,
  -- C
  $q$select 'C pushes', s.day::text || ' ' || s.kind || ' ' || s.planner || ' ' || s.status, jsonb_build_object('n', count(*), 'opened', count(s.opened_at),
      'studied_2h', count(*) filter (where s.studied_2h))::text
     from public.kl_notif_sends s where not s.test and s.day >= (now() at time zone 'Africa/Algiers')::date - 7
     group by s.day, s.kind, s.planner, s.status order by s.day, s.kind, s.planner, s.status$q$,
  -- the first answer of the day = the start of study. The push is best 0 to 120 minutes BEFORE it.
  -- brain time = rules time moved toward the hint, 30 minutes at most (the planner's own limit). Today's hint is used for past days.
  $q$with st as (select a.user_id, (a.created_at at time zone 'Africa/Algiers')::date d,
                    min(extract(hour from a.created_at at time zone 'Africa/Algiers') * 60 + extract(minute from a.created_at at time zone 'Africa/Algiers')) m
               from public.learn_quiz_attempts a where a.created_at > now() - interval '9 days' group by 1, 2),
          p as (select s.user_id, s.day, s.planned_minute r, (h.hint ->> 'm')::int hm, st.m
                  from public.kl_notif_sends s join public.brain_notif_hints h on h.user_id = s.user_id and h.hint ? 'm'
                  left join st on st.user_id = s.user_id and st.d = s.day
                 where s.kind = 'study' and not s.test and s.planned_minute is not null and s.status in ('sent', 'planned', 'queued')
                   and s.day >= (now() at time zone 'Africa/Algiers')::date - 7 and s.day < (now() at time zone 'Africa/Algiers')::date),
          q as (select p.*, p.r + greatest(-30, least(30, p.hm - p.r)) b from p)
     select 'C planner', 'study pushes with a hint', jsonb_build_object('pushes', count(*), 'students', count(distinct user_id),
       'brain_would_move_10_min_or_more', count(*) filter (where abs(b - r) >= 10), 'average_move_min', round(avg(abs(b - r)), 1),
       'studied_that_day', count(m), 'rules_0_to_120_min_before_study', count(*) filter (where m - r between 0 and 120),
       'brain_0_to_120_min_before_study', count(*) filter (where m - b between 0 and 120),
       'rules_after_study_started', count(*) filter (where m < r), 'brain_after_study_started', count(*) filter (where m < b),
       'rules_middle_distance_min', percentile_cont(0.5) within group (order by abs(m - r)),
       'brain_middle_distance_min', percentile_cont(0.5) within group (order by abs(m - b)))::text from q$q$,
  -- D
  $q$select 'D study per day', d.day::text || case when d.b then ' brain students' else ' other students' end,
       jsonb_build_object('students', count(*), 'minutes_each', round(avg(d.active_seconds) / 60.0, 1), 'cards_each', round(avg(d.cards_reviewed), 1))::text
     from (select s.*, exists (select 1 from public.brain_skill_state b where b.user_id = s.user_id) b from public.study_daily s
            where s.day >= (now() at time zone 'Africa/Algiers')::date - 21 and (s.active_seconds > 0 or s.cards_reviewed > 0)) d
     group by d.day, d.b order by d.day, d.b$q$,
  $q$select 'D daily 5 per day', r.day::text, count(*)::text from public.kl_daily5_results r
     where r.day >= (now() at time zone 'Africa/Algiers')::date - 21 group by r.day order by r.day$q$,
  $q$select 'D answers per day', x.d::text, jsonb_build_object('answers', count(*), 'students', count(distinct x.user_id))::text
     from (select a.user_id, (a.created_at at time zone 'Africa/Algiers')::date d from public.learn_quiz_attempts a
            where a.created_at > now() - interval '21 days') x group by x.d order by x.d$q$,
  $q$select 'D app builds', x.build::text, count(*)::text || ' students, last 7 days' from (select distinct on (s.user_id) s.user_id, s.build
       from public.kl_app_seen s where s.day >= (now() at time zone 'Africa/Algiers')::date - 7 order by s.user_id, s.day desc) x group by x.build order by x.build$q$,
  -- E
  $q$select 'E usernames', 'same name if capitals are ignored', jsonb_build_object('names', count(*), 'accounts', coalesce(sum(x.k), 0))::text
     from (select count(*) k from public.profiles p where p.username is not null group by lower(p.username) having count(*) > 1) x$q$,
  $q$select 'E username rules', i.indexname, i.indexdef from pg_indexes i where i.schemaname = 'public' and i.tablename = 'profiles' and i.indexdef ilike '%username%'$q$
  ]::text[]) with ordinality c(s, i)),
ready as (   -- a check runs only if all its tables exist
  select k.s, k.i, (select string_agg(distinct t.m[1], ', ') from regexp_matches(k.s, 'public\.(\w+)', 'g') t(m) where to_regclass('public.' || t.m[1]) is null) as missing
    from checks k),
ran as (
  select r.i, r.missing, r.s, case when r.missing is null then
    query_to_xml('select * from (' || r.s || ') z(section, item, detail)', true, false, '') end as x
    from ready r)
select f.section, f.item, f.detail from (
  select r.i, t.n, t.section, t.item, t.detail from ran r, xmltable('/table/row' passing r.x
         columns n for ordinality, section text path 'section', item text path 'item', detail text path 'detail') t
  union all
  select r.i, 1, left(split_part(r.s, '''', 2), 40), 'error', 'missing: ' || r.missing from ran r where r.missing is not null) f
order by f.i, f.n;
```
