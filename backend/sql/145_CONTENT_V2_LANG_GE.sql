-- 145_CONTENT_V2_LANG_GE.sql  (Content V2; run AFTER 139. Founder decision 9 Dec 2026, Q5)
--
-- Arabic 3008 and French 3009 are for SE, M, TM and GE (the scientific papers; Arts skipped, literary streams never).
-- Today: owner SE (74), links M (75) + TM (76) (file 109). This file adds ONE link each: GE (77).
-- Nothing deleted, no DROP, no lesson touched. Effect: GE students get Arabic / French in their module list (in 1.4.0
-- too, once GE is offered in onboarding; their published V1 lessons are the same as for SE / M / TM).
-- STOPS (changes nothing) if 139 has not run, GE is not speciality 77, or 3008 / 3009 are missing. Safe to run twice.
-- Test: 146_TEST_CONTENT_V2_LANG_GE.sql. Rollback: 145_ROLLBACK_CONTENT_V2_LANG_GE.sql (removes only these 2 links).
-- Expected result (last select): ge_links = 2 | links_3008_3009 = 6 | ready = true

begin;

do $chk$ begin
  if to_regclass('public.content_v2_log') is null then raise exception '145 STOPPED: run 139 first. Nothing changed.'; end if;
  if (select speciality_id from public.kl_bac_streams where code = 'GE') is distinct from 77 then
    raise exception '145 STOPPED: stream GE is not speciality 77. Nothing changed. Send this line to Claude.';
  end if;
  if (select count(*) from public.study_modules where id in (3008, 3009)) <> 2 then
    raise exception '145 STOPPED: module 3008 or 3009 missing. Nothing changed.';
  end if;
end $chk$;

do $l$
declare x bigint;
begin
  foreach x in array array[3008, 3009]::bigint[] loop
    if not exists (select 1 from public.kl_module_links where module_id = x and speciality_id = 77) then
      insert into public.kl_module_links (module_id, speciality_id) values (x, 77);
      insert into public.content_v2_log (file, action, detail)
      values ('145', 'module_link', jsonb_build_object('module_id', x, 'speciality_id', 77));
    end if;
  end loop;
end $l$;

commit;

-- Check (read only)
select
  (select count(*) from public.kl_module_links where module_id in (3008, 3009) and speciality_id = 77) as ge_links,
  (select count(*) from public.kl_module_links where module_id in (3008, 3009)) as links_3008_3009,
  (select count(*) from public.kl_module_links where module_id in (3008, 3009) and speciality_id = 77) = 2 as ready;
