-- 164_BRAIN_BAC_SETTINGS.sql - Brain V1: the brain's own bac settings (advisor 17 Dec, evening, answer 0).
-- What it does: brain_config() (from 161) also returns 3 brain-only settings from brain_settings:
--   bac_subjects        official coefficients per stream for the brain's day plan + placement (same shape as
--                       app_config.bac_subjects). Not set by this file: the advisor sends the official numbers
--                       (with sources) later, as one small insert.
--   bac_date            optional brain override of the bac day (else the app keeps app_config.bac_date, already set
--   bac_date_confirmed  by SQL 61 as an estimate).
-- Why here and not in app_config: app_config goes into every app version's catalog (1.4.0 too). A change there
-- changes 1.4.0's catalog fingerprint and its readiness bars. brain_settings is read ONLY by the brain (new app).
-- Nothing is inserted, app_config is not touched, no other function changes. Safe to run twice.
-- Test: 165_TEST_BRAIN_BAC_SETTINGS.sql. Rollback: 164_ROLLBACK_BRAIN_BAC_SETTINGS.sql.
-- Expected result (last select): returns_bac_keys = true | students_can_call = true | anon_can_call = false | ready = true

begin;

do $chk$
begin
  if to_regclass('public.brain_settings') is null or to_regprocedure('public._brain_on(uuid)') is null then
    raise exception 'STOP: run 160 and 161 first (brain_settings / _brain_on missing). Nothing changed.';
  end if;
end $chk$;

create or replace function public.brain_config()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare uid uuid := auth.uid();
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out', 'enabled', false); end if;
  return jsonb_build_object('ok', true, 'v', 2, 'enabled', public._brain_on(uid),
    'mode', coalesce((select c.value #>> '{}' from public.brain_settings c where c.key = 'mode'), 'off'),
    'bac_subjects', (select c.value from public.brain_settings c where c.key = 'bac_subjects'),
    'bac_date', (select c.value #>> '{}' from public.brain_settings c where c.key = 'bac_date'),
    'bac_date_confirmed', (select c.value from public.brain_settings c where c.key = 'bac_date_confirmed'));
end $$;

revoke all on function public.brain_config() from public, anon;
grant execute on function public.brain_config() to authenticated;

commit;

-- Check (read only)
select
  position('bac_subjects' in (select prosrc from pg_proc where oid = 'public.brain_config()'::regprocedure)) > 0 as returns_bac_keys,
  has_function_privilege('authenticated', 'public.brain_config()', 'execute') as students_can_call,
  has_function_privilege('anon', 'public.brain_config()', 'execute') as anon_can_call,
  position('bac_subjects' in (select prosrc from pg_proc where oid = 'public.brain_config()'::regprocedure)) > 0
    and has_function_privilege('authenticated', 'public.brain_config()', 'execute')
    and not has_function_privilege('anon', 'public.brain_config()', 'execute') as ready;
