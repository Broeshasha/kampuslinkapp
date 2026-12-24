-- 206_ROLLBACK_DESK.sql - ONLY if the advisor asks. Switches the desk off, deletes nothing (no DROP).
-- The desks stay in the table, nobody can call the functions. The functions of 204 keep their new text: with no desk posted they do the
-- same as before (tested). desk_expiry goes to false. Running 206 again turns it back on.
-- Expected result: callable = 0 | switch_off = true
begin;
update public.app_config set value = 'false'::jsonb where key in ('social_desk', 'desk_expiry');
do $r$
declare f record;
begin
  for f in select p.oid::regprocedure as sig from pg_proc p where p.pronamespace = 'public'::regnamespace
             and p.proname in ('desk_begin', 'desk_publish', 'desk_delete', 'desk_stories') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
  end loop;
end $r$;
commit;
select (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('desk_begin', 'desk_publish', 'desk_delete', 'desk_stories')
          and has_function_privilege('authenticated', p.oid, 'execute')) as callable,
  not exists (select 1 from public.app_config where key in ('social_desk', 'desk_expiry') and value <> 'false'::jsonb) as switch_off;
