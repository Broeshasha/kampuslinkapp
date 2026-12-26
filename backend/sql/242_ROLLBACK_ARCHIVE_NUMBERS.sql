-- 242_ROLLBACK_ARCHIVE_NUMBERS.sql : ONLY if the advisor asks. Safe to run twice. Deletes nothing.
-- The function is closed, so no new archive can be made. The table and its lines stay (they still go with a deleted account).
begin;
do $r$ begin
  if to_regprocedure('public.archive_numbers_make(text, date, date)') is not null then
    revoke all on function public.archive_numbers_make(text, date, date) from public, anon, authenticated, service_role; end if;
end $r$;
commit;
select coalesce(not has_function_privilege('service_role', to_regprocedure('public.archive_numbers_make(text, date, date)'), 'execute'), true) as closed;
