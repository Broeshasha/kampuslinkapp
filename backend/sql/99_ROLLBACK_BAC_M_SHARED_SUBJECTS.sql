-- 99_ROLLBACK_BAC_M_SHARED_SUBJECTS.sql - ONLY if the engineer asks. Never part of a normal hand-off.
-- daily5_sources back to the file-73 text; the M Daily 5 mix emptied. The 3 link rows are NOT content; removing
-- them needs the founder's OK and is not done here (no delete): M students keep seeing the 3 modules.
begin;
update public.app_config set value = '{}'::jsonb where key = 'daily5_mix_subjects';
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
  subj as (
    select st.stream,
           x->>'key' as subject,
           coalesce((x->>'coef')::numeric, 1) as coef,
           (m.value)::int as module_id
    from streams st,
         jsonb_array_elements(st.subjects) x,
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
select 'daily5_sources back to 73' as result;
