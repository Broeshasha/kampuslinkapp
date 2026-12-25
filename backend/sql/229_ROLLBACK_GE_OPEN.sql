-- 229_ROLLBACK_GE_OPEN.sql  (only if the advisor says so). GE is "Soon" again for new students. Nothing is deleted.
-- Expected result: ge_open = false
begin;
update public.kl_offers set enabled = false where speciality_id = 77 and enabled;
update public.app_config set value = value - 'ge' where key = 'daily5_only_subjects' and value ? 'ge';
commit;
select exists (select 1 from public.kl_offers where speciality_id = 77 and enabled) as ge_open;
