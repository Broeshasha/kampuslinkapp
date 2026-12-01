-- 73_DAILY5_SOURCES.sql  (Phase 2, backend step 2: Daily 5 picker)
-- One read-only function for the weekly Daily 5 picker (GitHub Actions,
-- tools/daily5/pick_daily5.py). It returns, for each bac stream in
-- app_config.bac_subjects, the live CDN manifest path of each module and
-- the subject coefficients. Nothing is written.
--
-- Callable with the anon key (the picker runs with the existing
-- SUPABASE_URL / SUPABASE_ANON_KEY GitHub secrets, no service key):
-- these manifest paths are already sent to every student by
-- get_my_cdn_paths(), and the files are public on files.kampus-link.com.
-- Only modules whose CDN copy is the current version are returned.
--
-- Safe to run twice. No DROP, no delete. Rollback: 73_ROLLBACK_DAILY5_SOURCES.sql
-- (revokes execute). Test: 74_TEST_DAILY5_SOURCES.sql.

begin;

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

revoke all on function public.daily5_sources() from public;
grant execute on function public.daily5_sources() to anon, authenticated, service_role;

commit;

-- Check (read only):
select public.daily5_sources();
