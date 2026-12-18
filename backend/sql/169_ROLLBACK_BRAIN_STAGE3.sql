-- 169_ROLLBACK_BRAIN_STAGE3.sql - ONLY if Claude asks. Stage 3 OFF for everyone:
--   switches back to the defaults (home_ranker = off, notif_planner = rules_v1), and nobody can call the 3 new
--   functions any more (kl-push then falls back to rules_v1 = today's plan; the phone keeps the old Home order).
-- No DROP, nothing deleted: the hint table and its rows stay (nobody can read them from the app). Safe to run twice.
-- Expected result: home_ranker = off | notif_planner = rules_v1 | worker_can_call = false | students_can_call_home = false
begin;
update public.brain_settings set value = '"off"'::jsonb, updated_at = now() where key = 'home_ranker';
update public.brain_settings set value = '"rules_v1"'::jsonb, updated_at = now() where key = 'notif_planner';
do $rb$
begin
  if to_regprocedure('public.brain_notif_hints_page(uuid, int)') is not null then
    revoke all on function public.brain_notif_hints_page(uuid, int) from public, anon, authenticated, service_role;
  end if;
  if to_regprocedure('public.brain_worker_config()') is not null then
    revoke all on function public.brain_worker_config() from public, anon, authenticated, service_role;
  end if;
  if to_regprocedure('public.brain_home_config()') is not null then
    revoke all on function public.brain_home_config() from public, anon, authenticated, service_role;
  end if;
end $rb$;
commit;
select (select value #>> '{}' from public.brain_settings where key = 'home_ranker') as home_ranker,
  (select value #>> '{}' from public.brain_settings where key = 'notif_planner') as notif_planner,
  coalesce(has_function_privilege('service_role', to_regprocedure('public.brain_worker_config()'), 'execute'), false) as worker_can_call,
  coalesce(has_function_privilege('authenticated', to_regprocedure('public.brain_home_config()'), 'execute'), false) as students_can_call_home;
