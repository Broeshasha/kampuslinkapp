-- 133_ROLLBACK_SIGNUP_WATCH.sql - undoes 133: removes the function (the autopilot then skips the sign-up check
-- quietly). The app_config row signup_alert is kept (harmless; run 133 again to bring the function back).
-- Safe to run twice. Expected result: rolled_back = true.
begin;
drop function if exists public.autopilot_signup_state();
commit;
select to_regprocedure('public.autopilot_signup_state()') is null as rolled_back;
