-- 227_TECH_FOR_OLD_BUILDS.sql  (founder 25 Dec 2026: TM students on builds 18 to 21 must see technology too)
--
-- The lessons of 3016-3019 are already uploaded; nobody sees them until this file runs.
-- What it does (no DROP, nothing deleted, no lesson touched):
--   1) my_module_ids(): ONE condition changes, only about ids 3016-3019. Before: a TM student saw technology only after choosing the option, and
--      only build 22 asks. Now: until the choice, all four options; after it, only the chosen one. A module shows only when it is live.
--      Every other subject of every student: exactly as today.
--   2) get_my_catalog(): ONE condition added. The catalogue gives the phone the subject NAMES (Arabic, French, English), but only for subjects
--      with old-style lessons. French, TM maths, TM philosophy and technology have new-style lessons only, so phones show their code name today.
--      Now a subject with live V2 lessons gets its name too. Nothing else in the answer changes.
-- STOPS (changes nothing) if one of the two functions is not the text we know. Safe to run twice.
-- Test: 228_TEST_TECH_FOR_OLD_BUILDS.sql. Rollback: 227_ROLLBACK_TECH_FOR_OLD_BUILDS.sql.
-- Expected result: list_updated = true | names_updated = true | tech_open = 4 | ready = true
begin;
set local lock_timeout = '5s';
do $chk$ begin
  if (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids') not in ('f47468e5c5c237afbefd40813eb05137', '1c111c9872ea496f2af481f458bb63ea') then
    raise exception '227 STOPPED: my_module_ids is not the known text (%). Nothing changed. Send this line to Claude.', (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids'); end if;
  if (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'get_my_catalog') not in ('3fa3550dc64626a1686a3729b59485e1', '7da39cad698e5acd76db406b2707b1d8') then
    raise exception '227 STOPPED: get_my_catalog is not the known text (%). Nothing changed. Send this line to Claude.', (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'get_my_catalog'); end if;
end $chk$;
create or replace function public.my_module_ids()
 returns setof bigint
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  select m.id
  from public.profiles p
  join public.specialities s on s.id = p.speciality_id
  join public.study_modules m
    on m.academic_year = p.academic_year
   and (m.speciality_id = p.speciality_id
        or (m.speciality_id is null and m.domain_id = s.domain_id)
        or exists (select 1 from public.kl_module_links ml where ml.module_id = m.id and ml.speciality_id = p.speciality_id))
   and (m.university_id is null or m.university_id = p.university_id)
  where p.id = auth.uid()
    and not exists (select 1 from public.kl_module_hidden h where h.module_id = m.id)
    -- 227: technology 3016-3019 only when open; the chosen option, or all four until the student has chosen (test accounts: all four)
    and (m.id not between 3016 and 3019
         or exists (select 1 from public.content_v2_testers t where t.user_id = p.id)
         or (exists (select 1 from public.content_v2_releases r where r.module_id = m.id and r.state = 'live')
             and not exists (select 1 from public.kl_tech_options o where o.user_id = p.id and o.module_id <> m.id)))
$function$;

CREATE OR REPLACE FUNCTION public.get_my_catalog()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare uid uuid := auth.uid(); p public.profiles;
begin
  if uid is null then raise exception 'not_authenticated'; end if;
  select * into p from public.profiles where id = uid;
  if not found then raise exception 'profile_missing'; end if;
  return jsonb_build_object(
    'schema', 1, 'generated_at', now(),
    -- 111: a bac student gets only their own stream's bac_subjects (readiness bars, coefficients)
    'config', coalesce((select jsonb_object_agg(c.key, case
                          when c.key = 'bac_subjects' and p.track = 'bac'
                            then jsonb_build_object(lower(coalesce(p.bac_stream, '')),
                                                    coalesce(c.value -> lower(coalesce(p.bac_stream, '')), '[]'::jsonb))
                          else c.value end) from public.app_config c), '{}'::jsonb),
    'me', jsonb_build_object('track', p.track, 'bac_stream', p.bac_stream, 'academic_year', p.academic_year, 'current_semester', p.current_semester,
                             'speciality_id', p.speciality_id, 'university_id', p.university_id, 'is_admin', p.is_admin),
    'speciality', (select jsonb_build_object('id', s.id, 'name', public._speciality_name(s.id), 'name_i18n', coalesce(sm.name_i18n, '{}'::jsonb),
                                             'year_system', s.year_system, 'learn_enabled', coalesce(s.learn_enabled, false))
                     from public.specialities s left join public.kl_speciality_meta sm on sm.speciality_id = s.id where s.id = p.speciality_id),
    'levels', coalesce((select jsonb_agg(jsonb_build_object('year', l.year, 'position', l.position,
                               'semesters', to_jsonb(l.semesters), 'label', l.label) order by l.position)
                          from public._levels_for(p.speciality_id) l), '[]'::jsonb),
    'modules', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', m.id, 'name', coalesce(mm.display_name, m.name), 'name_i18n', coalesce(mm.name_i18n, '{}'::jsonb), 'icon', mm.icon, 'color', mm.color,
        'semester', m.semester, 'ue_category', m.ue_category, 'academic_year', m.academic_year, 'version', coalesce(v.version, 0),
        'counts', jsonb_build_object(
          'lessons', (select count(*)::int from public.learn_lessons l where l.module_id = m.id and l.status = 'published'),
          'lessons_done', (select count(*)::int from public.learn_lesson_progress lp join public.learn_lessons l on l.id = lp.lesson_id
                            where lp.user_id = uid and l.module_id = m.id and l.status = 'published'),
          'sets', (select count(*)::int from public.learn_card_sets s where s.module_id = m.id and s.status = 'published' and not s.hidden),
          'practice', (select count(*)::int from public.learn_practice x where x.module_id = m.id and x.status = 'published' and not x.hidden),
          'exams', (select count(*)::int from public.learn_exam_papers x where x.module_id = m.id and x.status = 'published' and not x.hidden),
          'resources', (select count(*)::int from public.study_resources r where r.module_id = m.id and r.status = 'visible'))
      ) order by m.semester nulls first, coalesce(mm.name_i18n ->> 'fr', m.name))
      from public.study_modules m
      left join public.kl_module_meta mm on mm.module_id = m.id
      left join public.module_content_versions v on v.module_id = m.id
      where m.id in (select public.my_module_ids())
        -- BAC-1: a bac subject appears only once it has published content
        and (p.track is distinct from 'bac'
             or exists (select 1 from public.learn_lessons l where l.module_id = m.id and l.status = 'published')
             -- 227: or live V2 lessons (French, TM maths, philosophy, technology): without this the phone shows the code name
             or exists (select 1 from public.content_v2_releases r where r.module_id = m.id and r.state = 'live'))), '[]'::jsonb));
end
$function$;
commit;
select x.*, (x.list_updated and x.names_updated and x.tech_open = 4) as ready from (select
  (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids') = '1c111c9872ea496f2af481f458bb63ea' as list_updated,
  (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'get_my_catalog') = '7da39cad698e5acd76db406b2707b1d8' as names_updated,
  (select count(*) from public.content_v2_releases where module_id between 3016 and 3019 and state = 'live') as tech_open) x;
