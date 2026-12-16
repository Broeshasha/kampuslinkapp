-- 147_ROLLBACK_TM_ENGLISH.sql  (only if the advisor says so). Removes ONLY the link (3007, 76) added by 147.
begin;
delete from public.kl_module_links where module_id = 3007 and speciality_id = 76;
commit;
select not exists (select 1 from public.kl_module_links where module_id = 3007 and speciality_id = 76) as rolled_back;
