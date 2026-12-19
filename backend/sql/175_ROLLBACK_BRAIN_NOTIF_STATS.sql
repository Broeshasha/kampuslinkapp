-- 175_ROLLBACK_BRAIN_NOTIF_STATS.sql - ONLY if Claude asks. The nightly job can no longer call brain_nightly_notif;
-- it then falls back to brain_nightly_config's 'notif' (the bandit gets no data, as before 175). No DROP, nothing
-- deleted. Safe to run twice.
-- Expected result: job_can_call = false
begin;
do $rb$
begin
  if to_regprocedure('public.brain_nightly_notif(int)') is not null then
    revoke all on function public.brain_nightly_notif(int) from public, anon, authenticated, service_role;
  end if;
end $rb$;
commit;
select coalesce(has_function_privilege('service_role', to_regprocedure('public.brain_nightly_notif(int)'), 'execute'), false)
       as job_can_call;
