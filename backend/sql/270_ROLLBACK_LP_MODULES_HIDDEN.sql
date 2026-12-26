-- 270_ROLLBACK_LP_MODULES_HIDDEN.sql  (only if the advisor says so). Removes ONLY what 270 added and logged: links to LP, names, the LP
-- label on the French skills. The module rows 3025-3031 STAY (module rows are never deleted), LP stays closed.
-- my_module_ids goes back to its text before 270 (file 227), so REFUSES if one of the 7 modules has lessons, or if LP is open.
-- Safe to run twice. Expected result: links_left = 0 | names_left = 0 | list_227 = true | lp_open = false
begin;
set local lock_timeout = '5s';
do $chk$ begin
  if exists (select 1 from public.learn_lessons where module_id between 3025 and 3031) or exists (select 1 from public.content_v2_items where module_id between 3025 and 3031)
     or exists (select 1 from public.kl_offers where speciality_id = 78 and enabled) then
    raise exception '270 ROLLBACK STOPPED: an LP module has lessons, or LP is open. Nothing changed.'; end if;
  if (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids') not in ('1c111c9872ea496f2af481f458bb63ea', '144a70125123064555198b1c301e5da9') then
    raise exception '270 ROLLBACK STOPPED: my_module_ids is not the known text (%). Nothing changed. Send this line to Claude.', (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids'); end if;
end $chk$;
delete from public.kl_module_links k using public.content_v2_log g where g.file = '270' and g.action = 'module_link'
   and k.module_id = (g.detail ->> 'module_id')::bigint and k.speciality_id = (g.detail ->> 'speciality_id')::int;
delete from public.kl_module_meta mm using public.content_v2_log g where g.file = '270' and g.action = 'module_meta' and mm.module_id = (g.detail ->> 'module_id')::bigint;
update public.learn_skills set streams = array_remove(streams, 'LP')
 where module_id = 3009 and 'LP' = any (streams) and exists (select 1 from public.content_v2_log where file = '270' and action = 'skills_lp');
delete from public.content_v2_log where file = '270' and action in ('module_link', 'module_meta', 'skills_lp');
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
commit;
select (select count(*) from public.kl_module_links where speciality_id = 78 and module_id in (3005, 3007, 3009)) as links_left,
       (select count(*) from public.kl_module_meta where module_id between 3025 and 3031) as names_left,
       (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids') = '1c111c9872ea496f2af481f458bb63ea' as list_227,
       exists (select 1 from public.kl_offers where speciality_id = 78 and enabled) as lp_open;
