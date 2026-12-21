-- 186_ROLLBACK_GOD_MODE_FUNCTIONS.sql - undo of 186 WITHOUT deleting anything: nobody (admin, student, job) can call
-- the God mode functions any more; the God mode page then shows "not available". Saved rows and the audit stay.
-- Switch values are NOT touched (a switch changed in God mode is turned back in God mode or with its own rollback).
-- Safe to run twice. Expected result: callable = false
begin;
do $rb$
declare f text;
begin
  foreach f in array array['public.god_today()', 'public.god_days(integer)', 'public.god_system()', 'public.god_switches()',
                           'public.god_set_switch(text, jsonb, text)', 'public.god_set_manual(text, jsonb)',
                           'public.god_refresh(date)', 'public.god_compute_day(date, boolean, text)'] loop
    if to_regprocedure(f) is not null then
      execute format('revoke all on function %s from public, anon, authenticated', f);
      if exists (select 1 from pg_roles where rolname = 'service_role') then
        execute format('revoke all on function %s from service_role', f);
      end if;
    end if;
  end loop;
end $rb$;
commit;
select coalesce(has_function_privilege('authenticated', 'public.god_today()', 'execute'), false)
    or (exists (select 1 from pg_roles where rolname = 'service_role')
        and has_function_privilege('service_role', 'public.god_compute_day(date, boolean, text)', 'execute')) as callable;
