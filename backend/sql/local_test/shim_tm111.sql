-- LOCAL TEST ONLY: what 111/112 need (get_my_catalog of file 50 + stubs). Never on Supabase.
alter table public.profiles add column if not exists track text, add column if not exists bac_stream text,
  add column if not exists academic_year text, add column if not exists current_semester int,
  add column if not exists speciality_id int, add column if not exists university_id int,
  add column if not exists is_admin boolean default false;
alter table public.specialities add column if not exists year_system text default 'bac',
  add column if not exists learn_enabled boolean default true;
create table if not exists public.kl_speciality_meta (speciality_id int primary key, name_i18n jsonb);
create table if not exists public.kl_study_levels (year_system text, year text);
alter table public.kl_study_levels add column if not exists position int, add column if not exists semesters int[], add column if not exists label jsonb;
create or replace function public._speciality_name(int) returns text language sql as $$ select 'x' $$;
create or replace function public._levels_for(p_speciality integer) returns setof public.kl_study_levels
  language sql as $$ select * from public.kl_study_levels where false $$;
alter table public.kl_module_meta add column if not exists icon text, add column if not exists color text;
alter table public.learn_lessons add column if not exists status text default 'published';
create table if not exists public.learn_lesson_progress (user_id uuid, lesson_id bigint);
create table if not exists public.learn_card_sets (module_id bigint, status text, hidden boolean);
create table if not exists public.learn_practice (module_id bigint, status text, hidden boolean);
create table if not exists public.learn_exam_papers (module_id bigint, status text, hidden boolean);
create table if not exists public.study_resources (module_id bigint, status text);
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
