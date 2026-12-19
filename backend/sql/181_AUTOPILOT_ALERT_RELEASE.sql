-- 181_AUTOPILOT_ALERT_RELEASE.sql  (autopilot health check 19 Dec 2026, advisor OK: fix 6)
--
-- Problem: kl-push first marks an alert "sent today" (113 autopilot_alert_once), THEN calls Telegram. When Telegram
-- fails at that moment, the alert is lost for the whole day.
-- What it does (only NEW things; 113 is not changed, no table changed, no DROP):
--   autopilot_alert_release(key): removes TODAY's mark of that one key (Algiers day), so the next kl-push run sends
--   the alert again. Only today's row of that key; older days are never touched. Returns true when a mark was removed.
-- Only the service key (kl-push Worker) can call it. Students cannot see or call it.
-- kl-push calls it only after a failed Telegram send. Before this file runs, kl-push behaves exactly as today.
-- Safe to run twice. Test: 182_TEST_AUTOPILOT_ALERT_RELEASE.sql (changes nothing). Rollback: 181_ROLLBACK_...
-- Expected result (last select): release_fn = true | students_blocked = true | ready = true

begin;

create or replace function public.autopilot_alert_release(p_key text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare n int;
begin
  delete from public.kl_autopilot_alerts
   where key = left(coalesce(p_key, 'unknown'), 120)
     and day = public.algiers_today();
  get diagnostics n = row_count;
  return n > 0;
end $$;

revoke all on function public.autopilot_alert_release(text) from public, anon, authenticated;
grant execute on function public.autopilot_alert_release(text) to service_role;

select to_regprocedure('public.autopilot_alert_release(text)') is not null as release_fn,
       not has_function_privilege('authenticated', 'public.autopilot_alert_release(text)', 'execute')
         and not has_function_privilege('anon', 'public.autopilot_alert_release(text)', 'execute') as students_blocked,
       to_regprocedure('public.autopilot_alert_release(text)') is not null
         and to_regclass('public.kl_autopilot_alerts') is not null as ready;

commit;
