-- 246_ROLLBACK_SLIM_CORE.sql : ONLY if the advisor asks. Safe to run twice. Deletes nothing (the journal stays).
-- All switches of the autopilot go off and every function is closed for the job: it can then do nothing at all.
begin;
update public.app_config set value = 'false'::jsonb where key in ('slim_autopilot', 'slim_lessons', 'slim_old_v1', 'slim_leftovers', 'slim_raw', 'slim_logs', 'slim_brain');
do $r$
declare f text;
begin
  for f in select oid::regprocedure::text from pg_proc where pronamespace = 'public'::regnamespace and proname ~ '^_?slim_' loop
    execute 'revoke all on function ' || f || ' from public, anon, authenticated, service_role';
    if exists (select 1 from pg_roles where rolname = 'kl_backup') then execute 'revoke all on function ' || f || ' from kl_backup'; end if;
  end loop;
end $r$;
commit;
select not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and proname ~ '^_?slim_' and has_function_privilege('service_role', oid, 'execute')) as closed;
