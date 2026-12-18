-- 167_ROLLBACK_BRAIN_BAC_COEFFICIENTS.sql - ONLY if Claude asks. The brain stops using these coefficients and goes
-- back to app_config.bac_subjects (SE + M only). No delete: the row value becomes null (= not set). Safe to run twice.
-- Expected result: brain_bac_subjects_set = false
begin;
update public.brain_settings set value = 'null'::jsonb, updated_at = now() where key = 'bac_subjects';
commit;
select coalesce((select jsonb_typeof(value) = 'object' from public.brain_settings where key = 'bac_subjects'), false)
  as brain_bac_subjects_set;
