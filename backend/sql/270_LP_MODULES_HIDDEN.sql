-- 270_LP_MODULES_HIDDEN.sql  (founder + advisor 26 Dec 2026 15:30: the 7 modules of LP "Lettres et philosophie", speciality 78)
--
-- What it does (no DROP, nothing deleted, no lesson touched, no app_config touched, LP stays CLOSED):
--   1) study_modules 3025 Arabic, 3026 philosophy, 3027 maths, 3029 History-Geography extra, 3030 English extra, 3031 French
--      extra and 3028 Islamic sciences: all owned by LP (78), same domain / year / semester as SE maths 3004; names (ar, fr, en).
--   2) Links to LP: History-Geography 3005, English 3007, French 3009. NOT 3006 and NOT 3008 (LP has its own philosophy and Arabic).
--   3) The skills of French 3009 also get the tag LP (a label only: no app and no function filters on it).
--   4) kl_offers: makes sure an LP line exists and is OFF (LP stays "Soon"). The id sequence moves to at least 3031.
--   5) ISLAMIC SCIENCES 3028 = UNSEEN, two locks that do not depend on each other:
--        lock A: my_module_ids(), the one list every function uses, gives 3028 to test accounts only (content_v2_testers).
--                So even a release made live by mistake, or a wrong link, shows nothing to any student of any stream.
--        lock B: its release is never put live and its files never go to the CDN (the tools refuse 3028; LP_IMPORT_STEPS.md).
--      It has NO link to SE, M, TM, GE or LE. Those links come only with 274, on the founder's word.
-- Students of SE, M, TM and GE: every answer stays exactly the same (271 compares old and new lists).
-- STOPS (changes nothing) if LP is not 78, LP is already open, an id is used, 3028 is already live, or my_module_ids is not the known text.
-- Safe to run twice. Do not run it again after 274 (it stops by itself).
-- NOTE: test 146 T3 ("3009 is not linked to LP") and test 228 T1 (old text of my_module_ids) fail from now on. That is expected.
-- Test: 271_TEST_LP_MODULES_HIDDEN.sql. Rollback: 270_ROLLBACK_LP_MODULES_HIDDEN.sql.
-- Expected result: modules = 7 | names = 7 | shared_links = 3 | islamic_locked = true | french_skills_without_lp = 0 | lp_open = false | ready = true
--                  (french_skills and lp_accounts = information)
begin;
set local lock_timeout = '5s';

do $chk$
declare v_bad text;
begin
  if to_regclass('public.content_v2_log') is null then raise exception '270 STOPPED: run 139 first. Nothing changed.'; end if;
  if (select speciality_id from public.kl_bac_streams where code = 'LP') is distinct from 78 then
    raise exception '270 STOPPED: stream LP is not speciality 78. Nothing changed. Send this line to Claude.'; end if;
  if (select count(*) from public.study_modules where id in (3004, 3005, 3007, 3009)) <> 4 then
    raise exception '270 STOPPED: module 3004, 3005, 3007 or 3009 missing. Nothing changed.'; end if;
  if exists (select 1 from public.kl_offers where speciality_id = 78 and enabled) then
    raise exception '270 STOPPED: LP is already open in onboarding. Nothing changed. Send this line to Claude.'; end if;
  select string_agg(m.id || ' = "' || coalesce(m.name, '') || '"', ', ') into v_bad from public.study_modules m
   where m.id between 3025 and 3031 and not (m.speciality_id = 78 and m.university_id is null and m.academic_year = '3AS'
     and m.name = (array['LP_ARABIC', 'LP_PHILO', 'LP_MATH', 'BAC_3028', 'LP_HG_EXTRA', 'LP_ENGLISH_EXTRA', 'LP_FRENCH_EXTRA'])[(m.id - 3024)::int]);
  if v_bad is not null then raise exception '270 STOPPED: id already used in production (%). Nothing changed. Send this line to Claude.', v_bad; end if;
  if exists (select 1 from public.content_v2_releases where module_id = 3028 and (state = 'live' or cdn_path is not null)) then
    raise exception '270 STOPPED: Islamic sciences 3028 is already live or on the CDN. Nothing changed. Send this line to Claude.'; end if;
  if (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids') not in ('1c111c9872ea496f2af481f458bb63ea', '144a70125123064555198b1c301e5da9') then
    raise exception '270 STOPPED: my_module_ids is not the known text (%). Nothing changed. Send this line to Claude.', (select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids'); end if;
end $chk$;

-- the lock first: 3028 never exists without it
create or replace function public.my_module_ids()
 returns setof bigint
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  select m.id
  from public.profiles p
  join public.specialities s on s.id = p.speciality_id
  join public.study_modules m
    on m.academic_year = p.academic_year
   and (m.speciality_id = p.speciality_id
        or (m.speciality_id is null and m.domain_id = s.domain_id)
        or exists (select 1 from public.kl_module_links ml where ml.module_id = m.id and ml.speciality_id = p.speciality_id))
   and (m.university_id is null or m.university_id = p.university_id)
  where p.id = auth.uid()
    and not exists (select 1 from public.kl_module_hidden h where h.module_id = m.id)
    -- 227: technology 3016-3019 only when open; the chosen option, or all four until the student has chosen (test accounts: all four)
    and (m.id not between 3016 and 3019
         or exists (select 1 from public.content_v2_testers t where t.user_id = p.id)
         or (exists (select 1 from public.content_v2_releases r where r.module_id = m.id and r.state = 'live')
             and not exists (select 1 from public.kl_tech_options o where o.user_id = p.id and o.module_id <> m.id)))
    -- 270: Islamic sciences 3028 is closed for every student of every stream; only test accounts get it (opened by 274)
    and (m.id <> 3028 or exists (select 1 from public.content_v2_testers t where t.user_id = p.id))
$function$;

do $m$
declare r record; n int; x bigint;
begin
  for r in select * from (values                                    -- native check: ar names of 3029, 3030, 3031
      (3025::bigint, 'LP_ARABIC',        3008::bigint, '{"ar":"اللغة العربية وآدابها","fr":"Langue arabe et littérature","en":"Arabic language and literature"}'::jsonb, '#1F7A5C'),
      (3026::bigint, 'LP_PHILO',         3006::bigint, '{"ar":"الفلسفة","fr":"Philosophie","en":"Philosophy"}'::jsonb, '#7A4FA8'),
      (3027::bigint, 'LP_MATH',          3004::bigint, '{"ar":"الرياضيات","fr":"Mathématiques","en":"Mathematics"}'::jsonb, null),
      (3028::bigint, 'BAC_3028',         null::bigint, '{"ar":"العلوم الإسلامية","fr":"Sciences islamiques","en":"Islamic sciences"}'::jsonb, '#2E7D6B'),
      -- "History and Geography (Literature and Philosophy supplement)", same pattern for English and French
      (3029::bigint, 'LP_HG_EXTRA',      3005::bigint, '{"ar":"التاريخ والجغرافيا (تكملة آداب وفلسفة)","fr":"Histoire-Géographie (complément Lettres)","en":"History-Geography (Literature extra)"}'::jsonb, null),
      (3030::bigint, 'LP_ENGLISH_EXTRA', 3007::bigint, '{"ar":"اللغة الإنجليزية (تكملة آداب وفلسفة)","fr":"Anglais (complément Lettres)","en":"English (Literature extra)"}'::jsonb, null),
      (3031::bigint, 'LP_FRENCH_EXTRA',  3009::bigint, '{"ar":"اللغة الفرنسية (تكملة آداب وفلسفة)","fr":"Français (complément Lettres)","en":"French (Literature extra)"}'::jsonb, null)
    ) as t(id, code, src, names, color) loop
    insert into public.study_modules (id, domain_id, speciality_id, university_id, academic_year, semester, ue_category, name)
    select r.id, s.domain_id, 78, null, '3AS', s.semester, s.ue_category, r.code from public.study_modules s where s.id = 3004
    on conflict (id) do nothing;
    get diagnostics n = row_count;
    if n > 0 then insert into public.content_v2_log (file, action, detail) values ('270', 'study_module', jsonb_build_object('module_id', r.id)); end if;
    insert into public.kl_module_meta (module_id, name_i18n, display_name, icon, color)
    select r.id, r.names, r.names ->> 'fr', mm.icon, coalesce(mm.color, r.color)
      from (select 1) one left join public.kl_module_meta mm on mm.module_id = r.src
    on conflict (module_id) do nothing;
    get diagnostics n = row_count;
    if n > 0 then insert into public.content_v2_log (file, action, detail) values ('270', 'module_meta', jsonb_build_object('module_id', r.id)); end if;
  end loop;
  foreach x in array array[3005, 3007, 3009]::bigint[] loop
    if not exists (select 1 from public.kl_module_links where module_id = x and speciality_id = 78) then
      insert into public.kl_module_links (module_id, speciality_id) values (x, 78);
      insert into public.content_v2_log (file, action, detail) values ('270', 'module_link', jsonb_build_object('module_id', x, 'speciality_id', 78));
    end if;
  end loop;
  -- the V2 import never changes an existing skill, so the label of the 3009 skills is added here (the other labels stay)
  update public.learn_skills set streams = array_append(streams, 'LP') where module_id = 3009 and not ('LP' = any (streams));
  get diagnostics n = row_count;
  if n > 0 then insert into public.content_v2_log (file, action, detail) values ('270', 'skills_lp', jsonb_build_object('module_id', 3009, 'skills', n)); end if;
  insert into public.kl_offers (speciality_id, year, enabled)
  select 78, '3AS', false where not exists (select 1 from public.kl_offers where speciality_id = 78 and year = '3AS');
  perform setval(pg_get_serial_sequence('public.study_modules', 'id'), greatest((select max(id) from public.study_modules), 3031,
                 (select last_value from public.study_modules_id_seq)));
end $m$;

commit;

select x.*, (x.modules = 7 and x.names = 7 and x.shared_links = 3 and x.islamic_locked and x.french_skills_without_lp = 0 and not x.lp_open) as ready from (select
  (select count(*) from public.study_modules where id between 3025 and 3031 and speciality_id = 78) as modules,
  (select count(*) from public.kl_module_meta where module_id between 3025 and 3031) as names,
  (select count(*) from public.kl_module_links where speciality_id = 78 and module_id in (3005, 3007, 3009)) as shared_links,
  ((select md5(replace(p.prosrc, chr(13), '')) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'my_module_ids') = '144a70125123064555198b1c301e5da9'
    and not exists (select 1 from public.kl_module_links where module_id = 3028)
    and not exists (select 1 from public.content_v2_releases where module_id = 3028 and (state = 'live' or cdn_path is not null))) as islamic_locked,
  (select count(*) from public.learn_skills where module_id = 3009 and not ('LP' = any (streams))) as french_skills_without_lp,
  exists (select 1 from public.kl_offers where speciality_id = 78 and enabled) as lp_open,
  (select count(*) from public.learn_skills where module_id = 3009) as french_skills,
  (select count(*) from public.profiles where speciality_id = 78) as lp_accounts) x;
