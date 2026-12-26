-- 208_ROLLBACK_REPORT_STUDENT.sql - ONLY if the advisor asks. Closes the 3 functions, deletes nothing (no DROP). 208 again = back on.
-- Expected result: callable = 0
begin;
do $r$
declare f text;
begin
  foreach f in array array['report_user(text, text)', 'admin_user_reports_list()', 'admin_user_report_resolve(text, text)'] loop
    if to_regprocedure('public.' || f) is not null then execute 'revoke all on function public.' || f || ' from public, anon, authenticated'; end if;
  end loop;
end $r$;
commit;
select count(*) as callable from pg_proc p where p.pronamespace = 'public'::regnamespace
   and p.proname in ('report_user', 'admin_user_reports_list', 'admin_user_report_resolve') and has_function_privilege('authenticated', p.oid, 'execute');
