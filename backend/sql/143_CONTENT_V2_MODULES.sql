-- 143_CONTENT_V2_MODULES.sql  (Content V2; run AFTER 139. Founder decisions 9 + 16 Dec 2026)
--
-- What it does (nothing deleted, no DROP, no lesson touched, nothing copied except the module NAMES):
--   1) study_modules 3015 = TM maths (stream TM = MTM, speciality 76), year 3AS, bac domain. Same domain / year /
--      semester / name code as M maths 3014.
--   2) study_modules 3020 = philosophy for TM + GE: owned by TM (76) and linked to GE (77). Same domain / year /
--      name code as SE philosophy 3006 (TM + GE sit their own philosophy paper: tm/TM_MODULES.md).
--   3) Their names in kl_module_meta, copied from 3014 / 3006 (ar / fr / en, icon, colour). An existing name row is
--      never overwritten.
--   4) The id sequence moves to at least 3020, so a university module created later never takes 3015-3020.
--      (3016-3019 stay free for the TM technology modules, made later by hand like these.)
-- Students see NOTHING in 1.4.0: a bac subject appears only once it has PUBLISHED lessons, and 3015 / 3020 get V2
-- rows only (never 'published'). The new app shows them through get_my_content_v2 once they are imported.
--
-- STOPS (changes nothing) if: 139 has not run, stream MTM is not 76 or GE is not 77, the bac domain is missing,
-- 3014 or 3006 is missing, or id 3015 / 3020 is already used by another module. Safe to run twice.
-- Test: 144_TEST_CONTENT_V2_MODULES.sql. Rollback: 143_ROLLBACK_CONTENT_V2_MODULES.sql (removes the link and the
-- name rows this file added; the two module rows stay, because module rows are never deleted: hard rule 3).
-- Expected result (last select): modules = 2 | names = 2 | ge_link = true | seq_at_least_3020 = true | ready = true

begin;

do $chk$
declare v_bad text;
begin
  if to_regclass('public.content_v2_log') is null then raise exception '143 STOPPED: run 139 first. Nothing changed.'; end if;
  if (select speciality_id from public.kl_bac_streams where code = 'MTM') is distinct from 76
     or (select speciality_id from public.kl_bac_streams where code = 'GE') is distinct from 77 then
    raise exception '143 STOPPED: stream MTM must be 76 and GE 77. Nothing changed. Send this line to Claude.';
  end if;
  if not exists (select 1 from public.domains where code = 'bac') then raise exception '143 STOPPED: bac domain missing'; end if;
  if not exists (select 1 from public.study_modules where id = 3014) or not exists (select 1 from public.study_modules where id = 3006) then
    raise exception '143 STOPPED: module 3014 or 3006 missing. Nothing changed.';
  end if;
  -- 3015 / 3020 must be free, or already be exactly these modules (second run)
  select string_agg(m.id || ' = "' || coalesce(m.name, '') || '" speciality ' || coalesce(m.speciality_id::text, '-'), ', ')
    into v_bad
    from public.study_modules m
   where m.id in (3015, 3020)
     and not (m.speciality_id = 76 and m.university_id is null
              and m.academic_year is not distinct from (select academic_year from public.study_modules where id = 3014));
  if v_bad is not null then
    raise exception '143 STOPPED: id already used in production (%). Nothing changed. Send this line to Claude.', v_bad;
  end if;
end $chk$;

do $m$
declare r record; n int;
begin
  for r in select * from (values (3015::bigint, 3014::bigint), (3020::bigint, 3006::bigint)) as t(id, src) loop
    insert into public.study_modules (id, domain_id, speciality_id, university_id, academic_year, semester, ue_category, name)
    select r.id, s.domain_id, 76, null, s.academic_year, s.semester, s.ue_category, s.name
      from public.study_modules s where s.id = r.src
    on conflict (id) do nothing;
    get diagnostics n = row_count;
    if n > 0 then insert into public.content_v2_log (file, action, detail)
                  values ('143', 'study_module', jsonb_build_object('module_id', r.id, 'copied_from', r.src)); end if;
    insert into public.kl_module_meta (module_id, name_i18n, display_name, icon, color)
    select r.id, mm.name_i18n, mm.display_name, mm.icon, mm.color from public.kl_module_meta mm where mm.module_id = r.src
    on conflict (module_id) do nothing;
    get diagnostics n = row_count;
    if n > 0 then insert into public.content_v2_log (file, action, detail)
                  values ('143', 'module_meta', jsonb_build_object('module_id', r.id)); end if;
  end loop;
  perform setval(pg_get_serial_sequence('public.study_modules', 'id'),
                 greatest((select max(id) from public.study_modules), 3020));
  -- philosophy 3020 also for GE
  if not exists (select 1 from public.kl_module_links where module_id = 3020 and speciality_id = 77) then
    insert into public.kl_module_links (module_id, speciality_id) values (3020, 77);
    insert into public.content_v2_log (file, action, detail)
    values ('143', 'module_link', jsonb_build_object('module_id', 3020, 'speciality_id', 77));
  end if;
end $m$;

commit;

-- Check (read only)
select
  (select count(*) from public.study_modules where id in (3015, 3020) and speciality_id = 76) as modules,
  (select count(*) from public.kl_module_meta where module_id in (3015, 3020)) as names,
  exists (select 1 from public.kl_module_links where module_id = 3020 and speciality_id = 77) as ge_link,
  (select last_value >= 3020 from public.study_modules_id_seq) as seq_at_least_3020,
  (select count(*) from public.study_modules where id in (3015, 3020) and speciality_id = 76) = 2
    and (select count(*) from public.kl_module_meta where module_id in (3015, 3020)) = 2
    and exists (select 1 from public.kl_module_links where module_id = 3020 and speciality_id = 77) as ready;
