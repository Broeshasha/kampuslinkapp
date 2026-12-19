-- 181_ROLLBACK_AUTOPILOT_ALERT_RELEASE.sql - undo 181. Removes only the new function (the alert rows stay).
-- kl-push keeps working: without the function a failed Telegram alert is simply not retried (behaviour before 181).
-- Safe to run twice. Expected result: release_fn = false
begin;
drop function if exists public.autopilot_alert_release(text);
select to_regprocedure('public.autopilot_alert_release(text)') is not null as release_fn;
commit;
