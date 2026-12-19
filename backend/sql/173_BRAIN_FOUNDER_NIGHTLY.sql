-- 173_BRAIN_FOUNDER_NIGHTLY.sql - Brain stage 4: the founder's read of the nightly job on /founder/brain.
-- What it does (only ONE new function; nothing else is changed, app_config is NOT touched):
--   brain_founder_nightly(p_last): an ADMIN account (profiles.is_admin) reads the last nights of the brain job
--   (same answer as brain_nightly_summary from SQL 171: one line, per-model state, undo) plus three counts
--   (students with params, students with a push hint, stage4_models). Counts only, no ids. Any other account gets
--   {"ok": false, "error": "not_admin"}. Signed out (anon) cannot call it.
-- STOPS (changes nothing) if 171 has not run. Safe to run twice. Test: 174_TEST_BRAIN_FOUNDER_NIGHTLY.sql.
-- Rollback (only if Claude asks): 173_ROLLBACK_BRAIN_FOUNDER_NIGHTLY.sql.
-- Expected result (last select): admins_can_call = true | anon_can_call = false | ready = true

begin;

do $chk$
begin
  if to_regprocedure('public.brain_nightly_summary(int)') is null or to_regclass('public.brain_student_params') is null
     or to_regclass('public.brain_notif_hints') is null or to_regprocedure('public.is_admin()') is null then
    raise exception 'STOP: run 169 and 171 first (brain_nightly_summary missing). Nothing changed.';
  end if;
end $chk$;

create or replace function public.brain_founder_nightly(p_last int default 7)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare r jsonb;
begin
  if auth.uid() is null or not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'not_admin'); end if;
  r := public.brain_nightly_summary(least(greatest(coalesce(p_last, 7), 1), 14));
  return r || jsonb_build_object(
    'params_rows', (select count(*) from public.brain_student_params),
    'hint_rows', (select count(*) from public.brain_notif_hints),
    'stage4_models', (select s.value from public.brain_settings s where s.key = 'stage4_models'));
end $$;

revoke all on function public.brain_founder_nightly(int) from public, anon;
grant execute on function public.brain_founder_nightly(int) to authenticated;

commit;

select has_function_privilege('authenticated', 'public.brain_founder_nightly(int)', 'execute') as admins_can_call,
  has_function_privilege('anon', 'public.brain_founder_nightly(int)', 'execute') as anon_can_call,
  (has_function_privilege('authenticated', 'public.brain_founder_nightly(int)', 'execute')
   and not has_function_privilege('anon', 'public.brain_founder_nightly(int)', 'execute')) as ready;
