-- 272_LP_OPEN.sql  (founder + advisor 26 Dec 2026: open LP "Lettres et philosophie", speciality 78)
-- DO NOT RUN NOW. RUN IT ONLY WHEN BUILD 22 OR LATER IS ON PLAY FOR EVERYBODY: builds 18 to 21 have three fixed buttons (SE, M, TM). With LP open,
-- LP leaves the "Soon" list there and cannot be picked, and the V2-only subjects of LP have no lessons in those builds.
-- BEFORE: 270 ran, the six modules are live and on the CDN, the Daily 5 files of LP are online (LP_IMPORT_STEPS.md, part 5).
--
-- What it does (nothing deleted, no lesson touched): 1) kl_offers LP, 3AS, enabled. 2) app_config.daily5_only_subjects gets an "lp" entry.
--   3) brain_settings.bac_subjects gets an "lp" entry. Coefficients: Arabic 6, philosophy 6, History-Geography 4, French 3, English 3, maths 2
--   (founder 26 Dec). The entries of the other streams are not touched. ISLAMIC SCIENCES 3028 IS NOT IN IT and stays unseen.
--   Not in app_config.bac_subjects: daily5_sources reads both lists, a stream in both would be counted twice (TM and GE are done the same way).
-- EFFECT: students who asked to be told about LP get their one push within minutes (file 233), only on build 22 or later.
-- STOPS (changes nothing) if 270 or 233 is missing, one of the six modules is not live and on the CDN, a shared subject has no live lessons,
--   V2 is not open to 100 % of the students, or 3028 is not locked. Safe to run twice.
-- NOTE: test 168 (Brain coefficients: exactly 4 streams) may fail from now on. Expected.
-- Test: 273_TEST_LP_OPEN.sql. Rollback: 272_ROLLBACK_LP_OPEN.sql (closes LP for NEW students; LP accounts keep their lessons).
-- Expected result: lp_open = true | lp_modules_live = 6 | lp_subjects = 9 | daily5 = true | brain = true | islamic_hidden = true | ready = true
begin;
set local lock_timeout = '5s';
do $chk$ begin
  if (select speciality_id from public.kl_bac_streams where code = 'LP') is distinct from 78 then raise exception '272 STOPPED: LP is not speciality 78. Nothing changed.'; end if;
  if not ((select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids') = '144a70125123064555198b1c301e5da9'     and not exists (select 1 from public.content_v2_releases where module_id = 3028 and state = 'live')) then
    raise exception '272 STOPPED: run 270 first, and Islamic sciences 3028 must be locked and not live. Nothing changed. Send this line to Claude.'; end if;
  if (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'get_onboarding_options') is distinct from 'd1e88c5afe24e42aab0a39b5d28f30f7' or to_regprocedure('public.stream_open_due(timestamptz)') is null then
    raise exception '272 STOPPED: file 233 (stream buttons from the server) is missing or changed. Nothing changed. Send this line to Claude.'; end if;
  if (select count(*) from public.content_v2_releases r where r.module_id in (3025, 3026, 3027, 3029, 3030, 3031) and r.state = 'live' and r.cdn_path is not null
     and exists (select 1 from public.learn_lessons l where l.module_id = r.module_id and l.v2_state = 'v2')) <> 6 then raise exception '272 STOPPED: the 6 LP modules are not all live and on the CDN. Nothing changed.'; end if;
  if (select count(*) from public.kl_module_links where speciality_id = 78 and module_id in (3005, 3007, 3009)) <> 3 then raise exception '272 STOPPED: run 270 first (links). Nothing changed.'; end if;
  if (select count(distinct l.module_id) from public.learn_lessons l where l.module_id in (3005, 3007, 3009) and (l.status = 'published' and l.v2_state is null
      or l.v2_state = 'v2' and exists (select 1 from public.content_v2_releases r where r.module_id = l.module_id and r.state = 'live'))) <> 3 then
    raise exception '272 STOPPED: 3005, 3007 or 3009 has no live lessons. Nothing changed.'; end if;
  if (select value from public.content_v2_settings where key = 'cdn_percent') is distinct from '100'::jsonb then
    raise exception '272 STOPPED: V2 is not open for 100 %% of the students, LP students would see empty subjects. Nothing changed.'; end if;
  if not exists (select 1 from public.app_config where key = 'daily5_only_subjects') or not exists (select 1 from public.brain_settings where key = 'bac_subjects') then
    raise exception '272 STOPPED: daily5_only_subjects (111) or the Brain coefficients (167) are missing. Nothing changed.'; end if;
end $chk$;
insert into public.kl_offers (speciality_id, year, enabled) select 78, '3AS', true where not exists (select 1 from public.kl_offers where speciality_id = 78 and year = '3AS');
update public.kl_offers set enabled = true where speciality_id = 78 and year = '3AS' and not enabled;
update public.app_config set value = value || '{"lp":[{"key":"arabic","modules":[3025],"coef":6},{"key":"philo","modules":[3026],"coef":6},{"key":"hg","modules":[3005,3029],"coef":4},
  {"key":"french","modules":[3009,3031],"coef":3},{"key":"eng","modules":[3007,3030],"coef":3},{"key":"math","modules":[3027],"coef":2}]}'::jsonb
 where key = 'daily5_only_subjects' and not (value ? 'lp');
update public.brain_settings set value = value || '{"lp":[{"key":"ar","modules":[3025],"coef":6},{"key":"philo","modules":[3026],"coef":6},{"key":"hg","modules":[3005,3029],"coef":4},
  {"key":"fr","modules":[3009,3031],"coef":3},{"key":"eng","modules":[3007,3030],"coef":3},{"key":"math","modules":[3027],"coef":2}]}'::jsonb, updated_at = now()
 where key = 'bac_subjects' and not (value ? 'lp');
commit;
select x.*, (x.lp_open and x.lp_modules_live = 6 and x.lp_subjects = 9 and x.daily5 and x.brain and x.islamic_hidden) as ready from (select
  exists (select 1 from public.kl_offers where speciality_id = 78 and year = '3AS' and enabled) as lp_open,
  (select count(*) from public.content_v2_releases r where r.module_id in (3025, 3026, 3027, 3029, 3030, 3031) and r.state = 'live' and r.cdn_path is not null
     and exists (select 1 from public.learn_lessons l where l.module_id = r.module_id and l.v2_state = 'v2')) as lp_modules_live,
  (select count(*) from public.study_modules m where m.academic_year = '3AS' and m.id <> 3028 and (m.speciality_id = 78 or exists (select 1 from public.kl_module_links l where l.module_id = m.id and l.speciality_id = 78))) as lp_subjects,
  coalesce((select jsonb_array_length(value -> 'lp') = 6 from public.app_config where key = 'daily5_only_subjects'), false) as daily5,
  coalesce((select jsonb_array_length(value -> 'lp') = 6 from public.brain_settings where key = 'bac_subjects'), false) as brain,
  ((select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids') = '144a70125123064555198b1c301e5da9'
    and not exists (select 1 from public.content_v2_releases where module_id = 3028 and state = 'live')) as islamic_hidden) x;
