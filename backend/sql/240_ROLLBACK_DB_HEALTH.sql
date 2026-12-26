-- 240_ROLLBACK_DB_HEALTH.sql : ONLY if the advisor asks. Safe to run twice. Deletes nothing.
-- The function is closed for everybody; the 08:00 report then leaves its database lines out.
begin;
do $r$ begin
  if to_regprocedure('public.db_health()') is not null then
    revoke all on function public.db_health() from public, anon, authenticated, service_role; end if;
end $r$;
commit;
select coalesce(not has_function_privilege('service_role', to_regprocedure('public.db_health()'), 'execute'), true) as closed;
