-- 111_BAC_TM_OPEN.sql  (founder 4 Dec: open the TM stream "Techniques mathématiques", speciality 76)
--
-- What it does (nothing deleted, no DROP, no lesson touched, nothing copied):
--   1) TM students also get physics 3012 + chemistry 3013 (same paper as M) and History-Geography 3005.
--      Arabic 3008 + French 3009 are already linked to TM (file 109). English 3007 is NOT linked (paper check first).
--   2) kl_offers: TM, year 3AS, enabled -> TM can be picked in onboarding, ALSO in today's app (1.4.0).
--   3) No coefficient screens for TM: get_my_catalog() sends each bac student only their OWN stream's subject list
--      (bac_subjects). TM has none -> no readiness bars, no coefficients, in the new app and in 1.4.0.
--      SE and M see exactly what they see today.
--   4) TM Daily 5: new setting daily5_only_subjects, TM subjects mixed equally (coefficient 1 each). Read by
--      daily5_sources() only (the weekly Daily 5 job then writes the TM files). Arabic and French join by themselves
--      once their lessons are published.
--
-- STOPS (changes nothing) if: TM (MTM) is not speciality 76, file 109 has not run, one of 3005/3012/3013 is missing
-- or not published, or daily5_sources / get_my_catalog are not the expected versions.
-- Safe to run twice. Test: 112_TEST_BAC_TM_OPEN.sql (changes nothing).
-- Expected result (last select): tm_offered = true | tm_links = 5 | tm_daily5_subjects >= 2 | ready = true

begin;

do $chk$
declare v_tm int; v_bad text; h text;
begin
  select speciality_id into v_tm from public.kl_bac_streams where code = 'MTM';
  if v_tm is distinct from 76 then
    raise exception '111 STOPPED: stream TM (MTM) is speciality %, expected 76. Nothing changed. Send this line to Claude.', v_tm;
  end if;
  if (select count(*) from public.kl_module_links where module_id in (3008, 3009) and speciality_id = v_tm) <> 2 then
    raise exception '111 STOPPED: run 109_BAC_LANG_MODULES.sql first. Nothing changed.';
  end if;
  select string_agg(x::text, ', ') into v_bad from unnest(array[3005, 3012, 3013]) x
   where not exists (select 1 from public.study_modules m where m.id = x)
      or not exists (select 1 from public.module_content_versions v
                      where v.module_id = x and v.cdn_path is not null and v.cdn_version = v.version);
  if v_bad is not null then raise exception '111 STOPPED: module(s) % missing or not published', v_bad; end if;
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p   -- line ends: the SQL editor may store CRLF
   where p.proname = 'daily5_sources' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from 'c9e347f81889d4695c2d82c6aa41f8cd' and h is distinct from '93d2707d1e0298916fde891a36444a8c' then
    raise exception '111 STOPPED: daily5_sources is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p
   where p.proname = 'get_my_catalog' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from '9beae3c99a5bc0103536b62c63392a42' and h is distinct from '3fa3550dc64626a1686a3729b59485e1' then
    raise exception '111 STOPPED: get_my_catalog is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
end $chk$;

-- 1) links
insert into public.kl_module_links (module_id, speciality_id)
select x, 76 from unnest(array[3005, 3012, 3013]) x
 where not exists (select 1 from public.kl_module_links l where l.module_id = x and l.speciality_id = 76);

-- 2) the offer
update public.kl_offers set enabled = true where speciality_id = 76 and year = '3AS' and not enabled;
insert into public.kl_offers (speciality_id, year, enabled)
select 76, '3AS', true
 where not exists (select 1 from public.kl_offers where speciality_id = 76 and year = '3AS');

-- 3) each bac student gets only their own stream's subject list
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
             or exists (select 1 from public.learn_lessons l where l.module_id = m.id and l.status = 'published'))), '[]'::jsonb));
end
$function$;

-- 4) TM Daily 5: equal mix (no official coefficients yet)
insert into public.app_config (key, value) values
  ('daily5_only_subjects', '{"mtm":[{"key":"phys","modules":[3012,3013],"coef":1},
                                 {"key":"hg","modules":[3005],"coef":1},
                                 {"key":"arabic","modules":[3008],"coef":1},
                                 {"key":"french","modules":[3009],"coef":1}]}'::jsonb)
on conflict (key) do nothing;

create or replace function public.daily5_sources()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  with streams as (
    select s.key as stream, s.value as subjects
    from public.app_config c,
         jsonb_each(coalesce(c.value, '{}'::jsonb)) s
    where c.key in ('bac_subjects', 'daily5_only_subjects')   -- 111: streams without verified coefficients
  ),
  mix as (   -- 99: subjects only for the Daily 5 mix (shared subjects, coefficients not verified officially)
    select s.key as stream, s.value as subjects
    from public.app_config c,
         jsonb_each(coalesce(c.value, '{}'::jsonb)) s
    where c.key = 'daily5_mix_subjects'
  ),
  subj as (
    select st.stream,
           x->>'key' as subject,
           coalesce((x->>'coef')::numeric, 1) as coef,
           (m.value)::int as module_id,
           false as mix_only
    from streams st,
         jsonb_array_elements(st.subjects) x,
         jsonb_array_elements_text(coalesce(x->'modules', '[]'::jsonb)) m
    union all
    select mx.stream,
           x->>'key',
           coalesce((x->>'coef')::numeric, 1),
           (m.value)::int,
           true
    from mix mx,
         jsonb_array_elements(mx.subjects) x,
         jsonb_array_elements_text(coalesce(x->'modules', '[]'::jsonb)) m
  )
  select jsonb_build_object(
    'generated_at', now(),
    'streams', coalesce(jsonb_object_agg(stream, mods), '{}'::jsonb)
  )
  from (
    select s.stream,
           jsonb_agg(jsonb_build_object(
             'module_id', s.module_id,
             'subject', s.subject,
             'coef', s.coef,
             'mix_only', s.mix_only,
             'cdn_path', v.cdn_path
           ) order by s.module_id) as mods
    from subj s
    join public.module_content_versions v on v.module_id = s.module_id
    where v.cdn_path is not null
      and v.cdn_version = v.version
    group by s.stream
  ) t;
$$;

commit;

-- Check (read only)
select
  (select enabled from public.kl_offers where speciality_id = 76 and year = '3AS') as tm_offered,
  (select count(*) from public.kl_module_links where speciality_id = 76
     and module_id in (3005, 3008, 3009, 3012, 3013)) as tm_links,
  (select count(distinct x ->> 'subject') from jsonb_array_elements(public.daily5_sources() -> 'streams' -> 'mtm') x)
    as tm_daily5_subjects,
  coalesce((select enabled from public.kl_offers where speciality_id = 76 and year = '3AS'), false)
    and (select count(*) from public.kl_module_links where speciality_id = 76
           and module_id in (3005, 3008, 3009, 3012, 3013)) = 5
    and (select count(distinct x ->> 'subject') from jsonb_array_elements(public.daily5_sources() -> 'streams' -> 'mtm') x) >= 2
    as ready;
