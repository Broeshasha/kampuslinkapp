-- 111_BAC_TM_OPEN.sql  (founder 4 Dec: open the TM stream "Techniques mathématiques", speciality 76, with what exists)
--
-- What it does (nothing deleted, no DROP, no lesson touched, nothing copied):
--   1) TM students also get: physics 3012 + chemistry 3013 (same paper as M), History-Geography 3005 (same
--      scientific paper). Arabic 3008 + French 3009 are already linked to TM by file 109.
--      English 3007 is NOT linked (waiting for the TM check of the paper). TM maths, technology and TM philosophy
--      come later (different papers).
--   2) kl_offers: TM, year 3AS, enabled -> TM can be picked in onboarding, ALSO in today's app (1.4.0).
--   3) NO TM coefficients are set: no official source found yet. TM gets no Daily 5 for now (the app shows Daily 5
--      only for SE and M). Note: the readiness bars come from app_config bac_subjects of any stream, so TM students
--      see ONE bar, physical sciences (3012+3013), with M's coefficient 6. Nothing else.
--
-- STOPS (changes nothing) if: TM (MTM) is not speciality 76, file 109 has not run (3008/3009 missing), or one of
-- 3005/3012/3013 is missing or not published on the CDN.
-- Safe to run twice. Test: 112_TEST_BAC_TM_OPEN.sql (changes nothing).
-- Expected result (last select): tm_offered = true | tm_links = 5 | ready = true

begin;

do $chk$
declare v_tm int; v_bad text;
begin
  select speciality_id into v_tm from public.kl_bac_streams where code = 'MTM';
  if v_tm is distinct from 76 then
    raise exception '111 STOPPED: stream TM (MTM) is speciality %, expected 76. Nothing changed. Send this line to Claude.', v_tm;
  end if;
  if (select count(*) from public.kl_module_links where module_id in (3008, 3009) and speciality_id = v_tm) <> 2 then
    raise exception '111 STOPPED: run 109_BAC_LANG_MODULES.sql first. Nothing changed.';
  end if;
  select string_agg(x::text, ', ') into v_bad from unnest(array[3005, 3012, 3013]) x
   where not exists (select 1 from public.study_modules m where m.id = x)
      or not exists (select 1 from public.module_content_versions v
                      where v.module_id = x and v.cdn_path is not null and v.cdn_version = v.version);
  if v_bad is not null then raise exception '111 STOPPED: module(s) % missing or not published', v_bad; end if;
end $chk$;

-- 1) links
insert into public.kl_module_links (module_id, speciality_id)
select x, 76 from unnest(array[3005, 3012, 3013]) x
 where not exists (select 1 from public.kl_module_links l where l.module_id = x and l.speciality_id = 76);

-- 2) the offer
update public.kl_offers set enabled = true where speciality_id = 76 and year = '3AS' and not enabled;
insert into public.kl_offers (speciality_id, year, enabled)
select 76, '3AS', true
 where not exists (select 1 from public.kl_offers where speciality_id = 76 and year = '3AS');

commit;

-- Check (read only)
select
  (select enabled from public.kl_offers where speciality_id = 76 and year = '3AS') as tm_offered,
  (select count(*) from public.kl_module_links where speciality_id = 76
     and module_id in (3005, 3008, 3009, 3012, 3013)) as tm_links,
  coalesce((select enabled from public.kl_offers where speciality_id = 76 and year = '3AS'), false)
    and (select count(*) from public.kl_module_links where speciality_id = 76
           and module_id in (3005, 3008, 3009, 3012, 3013)) = 5 as ready;
