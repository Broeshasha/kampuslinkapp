-- 215_GE_HIDDEN.sql  (founder 25 Dec 2026: GE prepared, HIDDEN as "coming soon")
--
-- What it does (no DROP, nothing deleted, no lesson touched):
--   1) study_modules 3021 accounting, 3022 economics, 3023 maths, 3024 law: owned by GE (speciality 77), same domain /
--      year / semester as SE maths 3004, and their names in kl_module_meta.
--   2) Links the shared subjects to GE: History-Geography 3005 and English 3007.
--      Already linked before: Arabic 3008 + French 3009 (file 145), philosophy 3020 (file 143).
--   3) kl_offers: makes sure a GE line exists and is OFF. GE stays "Soon" in onboarding: nobody can pick it.
--   4) The id sequence moves to at least 3024.
-- Opening GE later = its own small file (kl_offers on), only when the founder says so.
-- French and philosophy stay in GE: ministry decision no. 36 of 9 Sept 2026 cancelled decision no. 20 of 28 July 2026.
-- STOPS (changes nothing) if 143 / 145 have not run, GE is not 77, GE is already open, or an id 3021-3024 is used.
-- Safe to run twice. Test: 216_TEST_GE_HIDDEN.sql. Rollback: 215_ROLLBACK_GE_HIDDEN.sql.
-- Expected result: modules = 4 | names = 4 | shared_links = 5 | ge_open = false | ready = true (ge_accounts = information)
begin;
set local lock_timeout = '5s';

do $chk$
declare v_bad text;
begin
  if to_regclass('public.content_v2_log') is null then raise exception '215 STOPPED: run 139 first. Nothing changed.'; end if;
  if (select speciality_id from public.kl_bac_streams where code = 'GE') is distinct from 77 then
    raise exception '215 STOPPED: stream GE is not speciality 77. Nothing changed. Send this line to Claude.'; end if;
  if (select count(*) from public.kl_module_links where speciality_id = 77 and module_id in (3008, 3009, 3020)) <> 3 then
    raise exception '215 STOPPED: run 143 and 145 first. Nothing changed.'; end if;
  if (select count(*) from public.study_modules where id in (3004, 3005, 3007)) <> 3 then
    raise exception '215 STOPPED: module 3004, 3005 or 3007 missing. Nothing changed.'; end if;
  if exists (select 1 from public.kl_offers where speciality_id = 77 and enabled) then
    raise exception '215 STOPPED: GE is already open in onboarding. Nothing changed. Send this line to Claude.'; end if;
  select string_agg(m.id || ' = "' || coalesce(m.name, '') || '"', ', ') into v_bad from public.study_modules m
   where m.id between 3021 and 3024 and not (m.speciality_id = 77 and m.university_id is null and m.name like 'GE\_%');
  if v_bad is not null then raise exception '215 STOPPED: id already used in production (%). Nothing changed. Send this line to Claude.', v_bad; end if;
end $chk$;

do $m$
declare r record; n int; x bigint;
begin
  for r in select * from (values
      (3021::bigint, 'GE_ACCOUNTING', '{"ar":"التسيير المحاسبي والمالي","fr":"Gestion comptable et financière","en":"Accounting and finance"}'::jsonb, '#1F7A5C'),
      (3022::bigint, 'GE_ECONOMICS',  '{"ar":"الاقتصاد والمناجمنت","fr":"Économie et management","en":"Economics and management"}'::jsonb, '#B5651D'),
      (3023::bigint, 'GE_MATH',       '{"ar":"الرياضيات","fr":"Mathématiques","en":"Mathematics"}'::jsonb, null),
      (3024::bigint, 'GE_LAW',        '{"ar":"القانون","fr":"Droit","en":"Law"}'::jsonb, '#7A3B4F')) as t(id, code, names, color) loop
    insert into public.study_modules (id, domain_id, speciality_id, university_id, academic_year, semester, ue_category, name)
    select r.id, s.domain_id, 77, null, s.academic_year, s.semester, s.ue_category, r.code from public.study_modules s where s.id = 3004
    on conflict (id) do nothing;
    get diagnostics n = row_count;
    if n > 0 then insert into public.content_v2_log (file, action, detail) values ('215', 'study_module', jsonb_build_object('module_id', r.id)); end if;
    insert into public.kl_module_meta (module_id, name_i18n, display_name, icon, color)
    select r.id, r.names, r.names ->> 'fr', case when r.id = 3023 then mm.icon end, coalesce(r.color, mm.color)
      from (select 1) one left join public.kl_module_meta mm on mm.module_id = 3004
    on conflict (module_id) do nothing;
    get diagnostics n = row_count;
    if n > 0 then insert into public.content_v2_log (file, action, detail) values ('215', 'module_meta', jsonb_build_object('module_id', r.id)); end if;
  end loop;
  foreach x in array array[3005, 3007]::bigint[] loop
    if not exists (select 1 from public.kl_module_links where module_id = x and speciality_id = 77) then
      insert into public.kl_module_links (module_id, speciality_id) values (x, 77);
      insert into public.content_v2_log (file, action, detail) values ('215', 'module_link', jsonb_build_object('module_id', x, 'speciality_id', 77));
    end if;
  end loop;
  insert into public.kl_offers (speciality_id, year, enabled)
  select 77, '3AS', false where not exists (select 1 from public.kl_offers where speciality_id = 77 and year = '3AS');
  perform setval(pg_get_serial_sequence('public.study_modules', 'id'), greatest((select max(id) from public.study_modules), 3024,
                 (select last_value from public.study_modules_id_seq)));
end $m$;

commit;

select x.*, (x.modules = 4 and x.names = 4 and x.shared_links = 5 and not x.ge_open) as ready from (select
  (select count(*) from public.study_modules where id between 3021 and 3024 and speciality_id = 77) as modules,
  (select count(*) from public.kl_module_meta where module_id between 3021 and 3024) as names,
  (select count(*) from public.kl_module_links where speciality_id = 77 and module_id in (3005, 3007, 3008, 3009, 3020)) as shared_links,
  exists (select 1 from public.kl_offers where speciality_id = 77 and enabled) as ge_open,
  (select count(*) from public.profiles where speciality_id = 77) as ge_accounts) x;
