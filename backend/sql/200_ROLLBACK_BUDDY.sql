-- 200_ROLLBACK_BUDDY.sql - ONLY if the advisor asks. Undoes 200 without deleting anything (no DROP, no row removed):
-- the switch goes off, students and the Worker can no longer call the functions, the block trigger is disabled.
-- The tables stay (unused, harmless). Running 200 again turns it all back on (the switch stays false).
-- Safe to run twice. Expected result: flag_off = true | callable = 0 | trigger_off = true
begin;
set local lock_timeout = '5s';
update public.app_config set value = 'false'::jsonb, updated_at = now() where key = 'social_buddy';
do $r$
declare f record;
begin
  for f in select p.oid::regprocedure as sig from pg_proc p where p.pronamespace = 'public'::regnamespace
             and p.proname in ('buddy_create_invite', 'buddy_preview', 'buddy_accept', 'buddy_list', 'buddy_seen',
                               'buddy_nudge', 'buddy_leave', 'buddy_block', 'buddy_nightly') loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f.sig);
  end loop;
  if exists (select 1 from pg_trigger where tgname = 'trg_buddy_on_block' and tgrelid = 'public.blocked_users'::regclass) then
    alter table public.blocked_users disable trigger trg_buddy_on_block;
  end if;
end $r$;
commit;
select (select value from public.app_config where key = 'social_buddy') = 'false'::jsonb as flag_off,
  (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'buddy\_%'
     and (has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('service_role', p.oid, 'execute'))) as callable,
  coalesce((select tgenabled = 'D' from pg_trigger where tgname = 'trg_buddy_on_block'), true) as trigger_off;
