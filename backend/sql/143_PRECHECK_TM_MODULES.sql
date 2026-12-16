-- 143_PRECHECK_TM_MODULES.sql  (READ ONLY, run before 143; changes nothing)
-- Question (advisor 16 Dec): do TM (76) students get 3014 (M maths) or 3006 (SE philosophy) today?
-- A student's modules = modules of their speciality + kl_module_links (my_module_ids()).
-- Expected (baseline 138): tm_gets_3014 = false, tm_gets_3006 = false, tm_linked_modules = 3008, 3009.
select
  exists (select 1 from public.study_modules m where m.id = 3014 and m.speciality_id = 76)
    or exists (select 1 from public.kl_module_links l where l.module_id = 3014 and l.speciality_id = 76) as tm_gets_3014,
  exists (select 1 from public.study_modules m where m.id = 3006 and m.speciality_id = 76)
    or exists (select 1 from public.kl_module_links l where l.module_id = 3006 and l.speciality_id = 76) as tm_gets_3006,
  (select string_agg(module_id::text, ', ' order by module_id) from public.kl_module_links where speciality_id = 76)
    as tm_linked_modules,
  (select string_agg(id::text, ', ' order by id) from public.study_modules where speciality_id = 76 and id >= 3000)
    as tm_own_bac_modules;
