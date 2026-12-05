-- 109_BAC_LANG_MODULES.sql  (founder 4 Dec: new bac modules Arabic 3008 and French 3009, bac/3AS/COMMON)
--
-- What it does (nothing deleted, no DROP, no lesson touched):
--   1) study_modules 3008 (Arabic) and 3009 (French), year 3AS, in the bac domain, owned by stream SE (like 3005-3007).
--   2) Their names in kl_module_meta (ar / fr / en).
--   3) kl_module_links: both also go to stream M and stream TM (MTM). One module, several streams: nothing copied.
--      SE needs no link row: it owns the modules.
--
-- Students see NOTHING yet: a bac subject appears only once it has published lessons (the upload comes after this
-- file). TM itself is NOT opened here (separate file).
--
-- STOPS (changes nothing) if:
--   - id 3008 or 3009 is already used by something else (checks they are free in production),
--   - stream SE, M or MTM is missing, or MTM is not speciality 76,
--   - the bac domain or kl_module_meta / kl_module_links is missing.
-- Safe to run twice. Test: 110_TEST_BAC_LANG_MODULES.sql (changes nothing).
-- Expected result (last select): modules = 2 | names = 2 | links = 4 | ready = true

begin;

do $chk$
declare v_se int; v_m int; v_tm int; v_bad text;
begin
  select speciality_id into v_se from public.kl_bac_streams where code = 'SE';
  select speciality_id into v_m  from public.kl_bac_streams where code = 'M';
  select speciality_id into v_tm from public.kl_bac_streams where code = 'MTM';
  if v_se is null or v_m is null then raise exception '109 STOPPED: stream SE or M missing'; end if;
  if v_tm is distinct from 76 then
    raise exception '109 STOPPED: stream TM (MTM) is speciality %, expected 76. Nothing changed. Send this line to Claude.', v_tm;
  end if;
  if not exists (select 1 from public.domains where code = 'bac') then raise exception '109 STOPPED: bac domain missing'; end if;
  if to_regclass('public.kl_module_meta') is null or to_regclass('public.kl_module_links') is null then
    raise exception '109 STOPPED: kl_module_meta or kl_module_links missing. Send this line to Claude.';
  end if;
  -- 3008 / 3009 must be free, or already be exactly these modules (second run)
  select string_agg(m.id || ' = "' || coalesce(m.name, '') || '"', ', ') into v_bad
    from public.study_modules m
   where m.id in (3008, 3009)
     and not (m.speciality_id = v_se and m.academic_year = '3AS' and m.university_id is null
              and m.name = case m.id when 3008 then 'ARAB' else 'FRAN' end);
  if v_bad is not null then
    raise exception '109 STOPPED: id already used in production (%). Nothing changed. Send this line to Claude.', v_bad;
  end if;
end $chk$;

do $m$
declare v_se int := (select speciality_id from public.kl_bac_streams where code = 'SE');
        v_dom int := (select id from public.domains where code = 'bac');
        r record;
begin
  for r in select * from (values
      (3008, 'ARAB', 'Langue arabe et littérature',
       '{"ar":"اللغة العربية وآدابها","fr":"Langue arabe et littérature","en":"Arabic language and literature"}'),
      (3009, 'FRAN', 'Langue française',
       '{"ar":"اللغة الفرنسية","fr":"Langue française","en":"French language"}')
    ) as t(id, code, name, i18n) loop
    insert into public.study_modules (id, domain_id, speciality_id, university_id, academic_year, semester, ue_category, name)
    values (r.id, v_dom, v_se, null, '3AS', null, null, r.code)
    on conflict (id) do nothing;
    insert into public.kl_module_meta (module_id, name_i18n, display_name)
    values (r.id, r.i18n::jsonb, r.name)
    on conflict (module_id) do update set name_i18n = excluded.name_i18n, display_name = excluded.display_name, updated_at = now();
  end loop;
  -- university modules created later must never take these ids
  perform setval(pg_get_serial_sequence('public.study_modules', 'id'),
                 greatest((select max(id) from public.study_modules), 3009));
end $m$;

-- links: M and TM (MTM)
insert into public.kl_module_links (module_id, speciality_id)
select x, b.speciality_id
  from unnest(array[3008, 3009]) x, public.kl_bac_streams b
 where b.code in ('M', 'MTM')
   and not exists (select 1 from public.kl_module_links l where l.module_id = x and l.speciality_id = b.speciality_id);

commit;

-- Check (read only)
select
  (select count(*) from public.study_modules where id in (3008, 3009)) as modules,
  (select count(*) from public.kl_module_meta where module_id in (3008, 3009)) as names,
  (select count(*) from public.kl_module_links where module_id in (3008, 3009)) as links,
  (select count(*) from public.study_modules where id in (3008, 3009)) = 2
    and (select count(*) from public.kl_module_links where module_id in (3008, 3009)) = 4 as ready;
