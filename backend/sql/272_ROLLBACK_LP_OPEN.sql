-- 272_ROLLBACK_LP_OPEN.sql  (only if the advisor says so). LP is "Soon" again for new students; LP accounts keep their lessons. Nothing is deleted.
-- Expected result: lp_open = false | entries_left = 0
begin;
update public.kl_offers set enabled = false where speciality_id = 78 and enabled;
update public.app_config set value = value - 'lp' where key = 'daily5_only_subjects' and value ? 'lp';
update public.brain_settings set value = value - 'lp', updated_at = now() where key = 'bac_subjects' and value ? 'lp';
commit;
select exists (select 1 from public.kl_offers where speciality_id = 78 and enabled) as lp_open,
       (select count(*) from public.app_config where key = 'daily5_only_subjects' and value ? 'lp') + (select count(*) from public.brain_settings where key = 'bac_subjects' and value ? 'lp') as entries_left;
