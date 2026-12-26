-- 248_ROLLBACK_SLIM_ROWS.sql : ONLY if the advisor asks. Safe to run twice. Deletes nothing.
-- Skills D and E go off and their functions are closed. Rows already archived stay archived; to put a day back, undo it BEFORE this file.
begin;
update public.app_config set value = 'false'::jsonb where key in ('slim_raw', 'slim_logs');
do $r$
declare f text;
begin
  for f in select oid::regprocedure::text from pg_proc where pronamespace = 'public'::regnamespace
      and proname in ('slim_ready', 'slim_prepare', 'slim_lines', 'slim_rows_remove', 'slim_rows_left', 'slim_rows_restore') loop
    execute 'revoke all on function ' || f || ' from public, anon, authenticated, service_role';
    if exists (select 1 from pg_roles where rolname = 'kl_backup') then execute 'revoke all on function ' || f || ' from kl_backup'; end if;
  end loop;
end $r$;
commit;
select not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and proname = 'slim_rows_remove' and has_function_privilege('service_role', oid, 'execute')) as closed;
