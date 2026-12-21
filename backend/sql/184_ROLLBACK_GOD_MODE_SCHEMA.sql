-- 184_ROLLBACK_GOD_MODE_SCHEMA.sql - undo of 184 WITHOUT deleting anything: the new app's app_seen() can no longer
-- be called (the app then simply skips its once-a-day report). The 4 tables stay (no access for students anyway).
-- Run 186_ROLLBACK first if 186 ran. Safe to run twice. Expected result: students_can_call_seen = false
begin;
do $rb$
begin
  if to_regprocedure('public.app_seen(integer, jsonb)') is not null then
    revoke all on function public.app_seen(integer, jsonb) from public, anon, authenticated;
  end if;
end $rb$;
commit;
select coalesce(has_function_privilege('authenticated', 'public.app_seen(integer, jsonb)', 'execute'), false) as students_can_call_seen;
