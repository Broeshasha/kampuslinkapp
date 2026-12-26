-- 274_ROLLBACK_ISLAMIC_OPEN.sql  Hides Islamic sciences 3028 again for every student at once (emergency: run this one).
-- The lock of 270 comes back, the links and the Brain entries of 274 go away, the release is draft again and its CDN path is taken out.
-- No lesson and no progress is deleted. Files already on the CDN stay there (nothing points to them any more). Safe to run twice.
-- Expected result: locked = true | links_left = 0 | state = draft | brain_left = 0
begin;
set local lock_timeout = '5s';
do $chk$ begin
  if (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids') not in ('1c111c9872ea496f2af481f458bb63ea', '144a70125123064555198b1c301e5da9') then
    raise exception '274 ROLLBACK STOPPED: my_module_ids is not the known text (%). Nothing changed. Send this line to Claude.', (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids'); end if;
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
    -- 270: Islamic sciences 3028 is closed for every student of every stream; only test accounts get it (opened by 274)
    and (m.id <> 3028 or exists (select 1 from public.content_v2_testers t where t.user_id = p.id))
$function$;
delete from public.kl_module_links k using public.content_v2_log g where g.file = '274' and g.action = 'module_link'
   and k.module_id = 3028 and k.speciality_id = (g.detail ->> 'speciality_id')::int;
delete from public.content_v2_log where file = '274' and action = 'module_link';
update public.brain_settings b set updated_at = now(), value = (
    select jsonb_object_agg(e.key, case when jsonb_typeof(e.value) = 'array' then coalesce((select jsonb_agg(x.v order by x.n) from jsonb_array_elements(e.value) with ordinality x(v, n) where x.v ->> 'key' <> 'islamic'), '[]'::jsonb) else e.value end) from jsonb_each(b.value) e)
 where b.key = 'bac_subjects';
select public.content_v2_cdn_set(3028, null, null) ->> 'ok' as cdn_off, public.content_v2_set_state(3028, 'v2_draft') ->> 'state' as state
 where exists (select 1 from public.content_v2_releases where module_id = 3028);
commit;
select (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids') = '144a70125123064555198b1c301e5da9' as locked,
  (select count(*) from public.kl_module_links where module_id = 3028) as links_left,
  (select state from public.content_v2_releases where module_id = 3028) as state,
  (select count(*) from public.brain_settings b, jsonb_each(b.value) e where b.key = 'bac_subjects' and jsonb_typeof(e.value) = 'array' and e.value @> '[{"key":"islamic"}]'::jsonb) as brain_left;
