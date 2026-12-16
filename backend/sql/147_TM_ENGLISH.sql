-- 147_TM_ENGLISH.sql  (advisor + founder 16 Dec 2026)
-- TM (stream MTM, speciality 76) sits the same English paper as SE / M, so TM students get English 3007 too.
-- Found on 16 Dec (143_PRECHECK): TM had 3005, 3008, 3009, 3012, 3013 but no 3007.
-- Adds ONE row: kl_module_links (3007, 76). Nothing deleted, no DROP, no lesson touched.
-- Effect: TM students see English in their subjects (also in 1.4.0: same published V1 lessons as SE / M).
-- STOPS (changes nothing) if MTM is not 76 or 3007 is missing. Safe to run twice.
-- Test: 148_TEST_TM_ENGLISH.sql. Rollback: 147_ROLLBACK_TM_ENGLISH.sql (removes only this link).
-- Expected result (last select): tm_has_english = true | links_3007 = 2 (M 75 + TM 76) | ready = true

begin;

do $chk$ begin
  if (select speciality_id from public.kl_bac_streams where code = 'MTM') is distinct from 76 then
    raise exception '147 STOPPED: stream MTM is not speciality 76. Nothing changed. Send this line to Claude.';
  end if;
  if not exists (select 1 from public.study_modules where id = 3007) then
    raise exception '147 STOPPED: module 3007 missing. Nothing changed.';
  end if;
end $chk$;

insert into public.kl_module_links (module_id, speciality_id)
select 3007, 76
 where not exists (select 1 from public.kl_module_links where module_id = 3007 and speciality_id = 76);

commit;

-- Check (read only)
select
  exists (select 1 from public.kl_module_links where module_id = 3007 and speciality_id = 76) as tm_has_english,
  (select count(*) from public.kl_module_links where module_id = 3007) as links_3007,
  exists (select 1 from public.kl_module_links where module_id = 3007 and speciality_id = 76) as ready;
