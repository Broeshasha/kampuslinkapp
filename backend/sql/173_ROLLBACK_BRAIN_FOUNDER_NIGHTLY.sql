-- 173_ROLLBACK_BRAIN_FOUNDER_NIGHTLY.sql - ONLY if Claude asks. Nobody can call brain_founder_nightly any more
-- (/founder/brain then shows "nightly: not available"). No DROP, nothing deleted. Safe to run twice.
-- Expected result: admins_can_call = false
begin;
do $rb$
begin
  if to_regprocedure('public.brain_founder_nightly(int)') is not null then
    revoke all on function public.brain_founder_nightly(int) from public, anon, authenticated;
  end if;
end $rb$;
commit;
select coalesce(has_function_privilege('authenticated', to_regprocedure('public.brain_founder_nightly(int)'), 'execute'), false)
  as admins_can_call;
