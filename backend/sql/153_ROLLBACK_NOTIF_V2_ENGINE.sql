-- 153_ROLLBACK_NOTIF_V2_ENGINE.sql - ONLY if Claude asks. Undoes 153 without deleting anything:
-- notif_v2 mode = off, the Worker can no longer call the 12 engine functions, the daily 'notif-retention' job (only
-- if pg_cron had it) is stopped. Tables, log rows and functions stay (no DROP). Safe to run twice.
-- Expected result: mode_off = true | worker_functions_callable = 0
begin;
update public.app_config set value = value || '{"mode": "off"}'::jsonb, updated_at = now() where key = 'notif_v2';
do $r$
declare f text;
begin
  foreach f in array array['public.notif_day_windows(date)', 'public.notif_plan_inputs(date, timestamptz, uuid, integer)',
      'public.notif_plan_commit(date, text, jsonb)', 'public.notif_due(timestamptz, jsonb)', 'public.notif_report(jsonb)',
      'public.notif_event_commit(jsonb)', 'public.notif_close_day(date)', 'public.notif_broadcasts_active(timestamptz)',
      'public.notif_hold_kind(text, text)', 'public.notif_release_kind(text)', 'public.notif_watch(date)',
      'public.notif_retention(integer)'] loop
    if to_regprocedure(f) is not null then
      execute 'revoke all on function ' || f || ' from public, anon, authenticated';
      if exists (select 1 from pg_roles where rolname = 'service_role') then
        execute 'revoke all on function ' || f || ' from service_role';
      end if;
    end if;
  end loop;
  if to_regclass('cron.job') is not null then
    perform cron.unschedule(jobid) from cron.job where jobname = 'notif-retention';
    raise notice 'pg_cron job notif-retention stopped';
  end if;
end $r$;
commit;
select coalesce((select value ->> 'mode' from public.app_config where key = 'notif_v2'), 'off') = 'off' as mode_off,
  (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'notif\_%'
     and p.proname not in ('notif_events') and exists (select 1 from pg_roles where rolname = 'service_role')
     and has_function_privilege('service_role', p.oid, 'execute')
     and p.proname in ('notif_day_windows', 'notif_plan_inputs', 'notif_plan_commit', 'notif_due', 'notif_report',
       'notif_event_commit', 'notif_close_day', 'notif_broadcasts_active', 'notif_hold_kind', 'notif_release_kind',
       'notif_watch', 'notif_retention')) as worker_functions_callable;
