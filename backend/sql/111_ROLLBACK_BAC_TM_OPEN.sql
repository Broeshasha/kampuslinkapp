-- 111_ROLLBACK_BAC_TM_OPEN.sql - ONLY if the engineer asks. Never part of a hand-off.
-- Closes TM again (students who picked TM keep their profile), functions back to 99 / 50, TM Daily 5 emptied.
begin;
update public.kl_offers set enabled = false where speciality_id = 76 and year = '3AS';
update public.app_config set value = '{}'::jsonb where key = 'daily5_only_subjects';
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
    'config', coalesce((select jsonb_object_agg(c.key, c.value) from public.app_config c), '{}'::jsonb),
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
    where c.key = 'bac_subjects'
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
