-- 229_GE_OPEN.sql  (founder 25 Dec 2026: open GE "Gestion et économie", speciality 77)
-- RUN IT ONLY ON THE DAY BUILD 22 IS ON PLAY. The onboarding of builds 18 to 21 has three fixed buttons (SE, M, TM): with GE open, GE leaves the
-- "Soon" list there and cannot be picked at all, and a student on the GE waiting list would be told "open" without being able to enter.
--
-- What it does (nothing deleted): 1) kl_offers GE, 3AS, enabled. 2) app_config.daily5_only_subjects gets a "ge" entry (the same way as TM in 111:
--   equal mix, coefficients not official): the daily job then also makes the Daily 5 of GE. The other streams' entries are not touched.
-- STOPS (changes nothing) if one of the GE modules 3021-3024 has no live lessons (old type = published, or V2 with a live release), or a shared subject is not linked. Safe to run twice.
-- Test: 230_TEST_GE_OPEN.sql. Rollback: 229_ROLLBACK_GE_OPEN.sql (closes GE for NEW students; GE accounts keep their lessons).
-- Expected result: ge_open = true | ge_modules_live = 4 | ge_subjects = 9 | daily5 = true | ready = true
begin;
do $chk$ begin
  if (select count(distinct l.module_id) from public.learn_lessons l where l.module_id between 3021 and 3024 and (l.status = 'published' and l.v2_state is null or l.v2_state = 'v2' and exists (select 1 from public.content_v2_releases r where r.module_id = l.module_id and r.state = 'live'))) <> 4 then raise exception '229 STOPPED: the 4 GE modules do not all have live lessons. Nothing changed.'; end if;
  if (select count(*) from public.kl_module_links where speciality_id = 77 and module_id in (3005, 3007, 3008, 3009, 3020)) <> 5 then raise exception '229 STOPPED: run 215 first. Nothing changed.'; end if;
end $chk$;
insert into public.kl_offers (speciality_id, year, enabled) select 77, '3AS', true where not exists (select 1 from public.kl_offers where speciality_id = 77 and year = '3AS');
update public.kl_offers set enabled = true where speciality_id = 77 and year = '3AS' and not enabled;
update public.app_config set value = value || '{"ge":[{"key":"accounting","modules":[3021],"coef":1},{"key":"economics","modules":[3022],"coef":1},
  {"key":"math","modules":[3023],"coef":1},{"key":"law","modules":[3024],"coef":1},{"key":"hg","modules":[3005],"coef":1}]}'::jsonb
 where key = 'daily5_only_subjects' and not (value ? 'ge');
commit;
select x.*, (x.ge_open and x.ge_modules_live = 4 and x.ge_subjects = 9 and x.daily5) as ready from (select
  exists (select 1 from public.kl_offers where speciality_id = 77 and year = '3AS' and enabled) as ge_open,
  (select count(distinct l.module_id) from public.learn_lessons l where l.module_id between 3021 and 3024 and (l.status = 'published' and l.v2_state is null or l.v2_state = 'v2' and exists (select 1 from public.content_v2_releases r where r.module_id = l.module_id and r.state = 'live'))) as ge_modules_live,
  (select count(*) from public.study_modules m where m.academic_year = '3AS' and (m.speciality_id = 77 or exists (select 1 from public.kl_module_links l where l.module_id = m.id and l.speciality_id = 77))) as ge_subjects,
  coalesce((select value ? 'ge' from public.app_config where key = 'daily5_only_subjects'), false) as daily5) x;
