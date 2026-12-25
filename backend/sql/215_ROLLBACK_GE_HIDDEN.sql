-- 215_ROLLBACK_GE_HIDDEN.sql  (only if the advisor says so). Removes ONLY the links and names that 215 added and logged.
-- The module rows 3021-3024 STAY (module rows are never deleted) and the GE offer stays OFF. REFUSES if GE is open or if
-- 3021-3024 already have lessons. Safe to run twice. Expected result: links_left = 0 | names_left = 0 | ge_open = false
begin;
do $chk$ begin
  if exists (select 1 from public.learn_lessons where module_id between 3021 and 3024) or exists (select 1 from public.kl_offers where speciality_id = 77 and enabled) then
    raise exception '215 ROLLBACK STOPPED: GE has lessons or is open. Nothing changed.'; end if;
end $chk$;
delete from public.kl_module_links k using public.content_v2_log g where g.file = '215' and g.action = 'module_link'
   and k.module_id = (g.detail ->> 'module_id')::bigint and k.speciality_id = (g.detail ->> 'speciality_id')::int;
delete from public.kl_module_meta mm using public.content_v2_log g where g.file = '215' and g.action = 'module_meta' and mm.module_id = (g.detail ->> 'module_id')::bigint;
delete from public.content_v2_log where file = '215' and action in ('module_link', 'module_meta');
commit;
select (select count(*) from public.kl_module_links where speciality_id = 77 and module_id in (3005, 3007)) as links_left,
       (select count(*) from public.kl_module_meta where module_id between 3021 and 3024) as names_left,
       exists (select 1 from public.kl_offers where speciality_id = 77 and enabled) as ge_open;
