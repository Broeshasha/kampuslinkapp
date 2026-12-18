-- 167_BRAIN_BAC_COEFFICIENTS.sql - Brain V1: the OFFICIAL bac 2027 coefficients for the brain (advisor 18 Dec).
-- Source (advisor): decision no. 36 of 9 Sep 2026 cancelled the July 2026 decision no. 20, so decision no. 186 of
-- 23 Mar 2006 still applies (3AS coefficients). Philosophy and French stay in every stream.
-- What it does: ONE row in brain_settings, key bac_subjects (read only by the brain, through brain_config(), SQL 164).
-- app_config (readiness bars, 1.4.0 catalog) is NOT touched. If the ministry changes the coefficients again, only
-- this row changes (run a new version of this file).
-- Only subjects that have a module in the app are listed (a subject without a module cannot be planned):
--   left out for now: Islamic sciences (2, all streams), PE (1), TM technology (7), GE accounting (6),
--   GE economics & management (5), GE maths (5), GE history-geography (4), GE law (2).
-- Stream keys = profiles.bac_stream in lower case: se, m, mtm (TM), ge.
-- STOPS (changes nothing) if 164 has not run or a module id is missing. Safe to run twice.
-- Test: 168_TEST_BRAIN_BAC_COEFFICIENTS.sql. Rollback: 167_ROLLBACK_BRAIN_BAC_COEFFICIENTS.sql.
-- Expected result (last select): streams = 4 | subjects = 26 | modules_missing = 0 | ready = true

begin;

do $chk$
declare v_missing int;
begin
  if position('bac_subjects' in coalesce((select prosrc from pg_proc where oid = to_regprocedure('public.brain_config()')), '')) = 0 then
    raise exception 'STOP: run 164 first (brain_config does not return bac_subjects yet). Nothing changed.';
  end if;
  select count(*) into v_missing
    from unnest(array[3001, 3002, 3003, 3004, 3005, 3006, 3007, 3008, 3009, 3011, 3012, 3013, 3014, 3015, 3020]) as x(id)
   where not exists (select 1 from public.study_modules m where m.id = x.id);
  if v_missing > 0 then
    raise exception 'STOP: % module(s) of the list are missing in study_modules, send this line to Claude. Nothing changed.', v_missing;
  end if;
end $chk$;

insert into public.brain_settings (key, value, updated_at) values ('bac_subjects', '{
  "source": "decision 186 of 23 Mar 2006 (still in force: decision 36 of 9 Sep 2026 cancelled decision 20 of Jul 2026)",
  "se":  [{"key":"svt","modules":[3001],"coef":6}, {"key":"math","modules":[3004],"coef":5},
          {"key":"phys","modules":[3002,3003],"coef":5}, {"key":"ar","modules":[3008],"coef":3},
          {"key":"philo","modules":[3006],"coef":2}, {"key":"fr","modules":[3009],"coef":2},
          {"key":"eng","modules":[3007],"coef":2}, {"key":"hg","modules":[3005],"coef":2}],
  "m":   [{"key":"math","modules":[3014],"coef":7}, {"key":"phys","modules":[3012,3013],"coef":6},
          {"key":"svt","modules":[3011],"coef":2}, {"key":"ar","modules":[3008],"coef":3},
          {"key":"philo","modules":[3006],"coef":2}, {"key":"fr","modules":[3009],"coef":2},
          {"key":"eng","modules":[3007],"coef":2}, {"key":"hg","modules":[3005],"coef":2}],
  "mtm": [{"key":"math","modules":[3015],"coef":6}, {"key":"phys","modules":[3012,3013],"coef":6},
          {"key":"ar","modules":[3008],"coef":3}, {"key":"philo","modules":[3020],"coef":2},
          {"key":"fr","modules":[3009],"coef":2}, {"key":"eng","modules":[3007],"coef":2},
          {"key":"hg","modules":[3005],"coef":2}],
  "ge":  [{"key":"ar","modules":[3008],"coef":3}, {"key":"philo","modules":[3020],"coef":2},
          {"key":"fr","modules":[3009],"coef":2}]
}'::jsonb, now())
on conflict (key) do update set value = excluded.value, updated_at = now();

commit;

-- Check (read only)
with v as (select value from public.brain_settings where key = 'bac_subjects'),
     s as (select st.key as stream, x from v, jsonb_each(v.value) st, jsonb_array_elements(st.value) x
            where jsonb_typeof(st.value) = 'array')
select
  (select count(distinct stream) from s) as streams,
  (select count(*) from s) as subjects,
  (select count(*) from s, jsonb_array_elements_text(s.x -> 'modules') m
    where not exists (select 1 from public.study_modules sm where sm.id = m::bigint)) as modules_missing,
  (select count(distinct stream) from s) = 4 and (select count(*) from s) = 26
    and not exists (select 1 from s, jsonb_array_elements_text(s.x -> 'modules') m
                     where not exists (select 1 from public.study_modules sm where sm.id = m::bigint)) as ready;
