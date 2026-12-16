-- 145_ROLLBACK_CONTENT_V2_LANG_GE.sql  (undo of 145)
-- Removes ONLY the links 3008 / 3009 -> GE that 145 added (logged in content_v2_log). The SE / M / TM links of
-- file 109 are never touched. No module, no lesson touched. Safe to run twice.
-- Expected result: ge_links = 0 | links_3008_3009 = 4
begin;

delete from public.kl_module_links k
 using public.content_v2_log g
 where g.file = '145' and g.action = 'module_link'
   and k.module_id = (g.detail ->> 'module_id')::bigint and k.speciality_id = (g.detail ->> 'speciality_id')::int;
delete from public.content_v2_log where file = '145' and action = 'module_link';

commit;

select (select count(*) from public.kl_module_links where module_id in (3008, 3009) and speciality_id = 77) as ge_links,
       (select count(*) from public.kl_module_links where module_id in (3008, 3009)) as links_3008_3009;
