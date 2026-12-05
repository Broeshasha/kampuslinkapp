-- 91_BAC_M_OPEN.sql  (1.5.0, launch job 1: open Bac M / Mathématiques next to Bac SE)
--
-- What it does (3 small changes, nothing deleted, no DROP):
--   1) kl_offers: Bac M, year 3AS, enabled  -> the stream can be picked in onboarding.
--   2) app_config.bac_subjects gets an "m" entry: the Daily 5 subject mix and the readiness bars of M students.
--      Only the 3 coefficients confirmed by the founder (bac 2027 = old system):
--        maths 7 (module 3014), physical sciences 6 (3012 physics + 3013 chemistry = one bar, like SE),
--        natural sciences 2 (3011).
--      The other M subjects (Arabic, French, English, philosophy, history-geography, Islamic sciences) have no
--      content module yet, so they are NOT in this list; their coefficients are still being verified.
--   3) Nothing else: the modules 3011-3014 and their names ALREADY exist (founder, 29 Nov) and are not touched.
--
-- Safety checks first: the file STOPS (and changes nothing) if
--   - the stream M is missing, or
--   - one of the modules 3011-3014 is missing or belongs to another stream, or
--   - one of them is not published on the CDN (current version).
--
-- IMPORTANT: this also opens Bac M in TODAY's app (1.4.0): an M student who installs it can pick M and gets the
-- 4 M modules. Same content, same rules as SE.
--
-- Safe to run twice. Test: 92_TEST_BAC_M_OPEN.sql (changes nothing).
-- Expected result (last select): m_offered = true, m_subjects = 3, m_daily5_modules = 4.

begin;

do $chk$
declare v_m int; v_bad text;
begin
  select speciality_id into v_m from public.kl_bac_streams where code = 'M';
  if v_m is null then raise exception 'BAC M STOPPED: stream M missing in kl_bac_streams'; end if;
  select string_agg(x::text, ', ') into v_bad
    from unnest(array[3011, 3012, 3013, 3014]) x
   where not exists (select 1 from public.study_modules m where m.id = x and m.speciality_id = v_m);
  if v_bad is not null then raise exception 'BAC M STOPPED: module(s) % missing or not in stream M', v_bad; end if;
  select string_agg(x::text, ', ') into v_bad
    from unnest(array[3011, 3012, 3013, 3014]) x
   where not exists (select 1 from public.module_content_versions v
                      where v.module_id = x and v.cdn_path is not null and v.cdn_version = v.version);
  if v_bad is not null then raise exception 'BAC M STOPPED: module(s) % not published on the CDN yet', v_bad; end if;
end $chk$;

-- 1) the offer
update public.kl_offers o set enabled = true
  from public.kl_bac_streams b
 where b.code = 'M' and o.speciality_id = b.speciality_id and o.year = '3AS' and not o.enabled;
insert into public.kl_offers (speciality_id, year, enabled)
select b.speciality_id, '3AS', true from public.kl_bac_streams b
 where b.code = 'M'
   and not exists (select 1 from public.kl_offers o where o.speciality_id = b.speciality_id and o.year = '3AS');

-- 2) subjects + coefficients (only if "m" is not there yet: a later manual change is never overwritten)
update public.app_config
   set value = value || jsonb_build_object('m', '[{"key":"svt","modules":[3011],"coef":2},
                                                  {"key":"math","modules":[3014],"coef":7},
                                                  {"key":"phys","modules":[3012,3013],"coef":6}]'::jsonb)
 where key = 'bac_subjects' and not (value ? 'm');

commit;

-- Check (read only)
select
  (select public._is_offered(b.speciality_id, '3AS') from public.kl_bac_streams b where b.code = 'M') as m_offered,
  (select jsonb_array_length(value -> 'm') from public.app_config where key = 'bac_subjects') as m_subjects,
  (select jsonb_array_length(public.daily5_sources() -> 'streams' -> 'm')) as m_daily5_modules;
