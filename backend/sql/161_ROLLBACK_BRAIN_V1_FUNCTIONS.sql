-- 161_ROLLBACK_BRAIN_V1_FUNCTIONS.sql - ONLY if Claude asks. Undoes 161 without deleting anything (no DROP):
-- brain mode = off, and students can no longer call the 3 brain functions (the phone then keeps its brain
-- on the phone only). sync_progress and every other existing function were never changed. Safe to run twice.
-- Expected result: mode_off = true | students_can_call = 0
begin;
do $r$ begin
  if to_regclass('public.brain_settings') is not null then
    update public.brain_settings set value = '"off"'::jsonb, updated_at = now() where key = 'mode';
  end if;
  if to_regprocedure('public.brain_config()') is not null then
    revoke all on function public.brain_config() from public, anon, authenticated;
  end if;
  if to_regprocedure('public.brain_save(jsonb)') is not null then
    revoke all on function public.brain_save(jsonb) from public, anon, authenticated;
  end if;
  if to_regprocedure('public.brain_get_my_state(bigint)') is not null then
    revoke all on function public.brain_get_my_state(bigint) from public, anon, authenticated;
  end if;
end $r$;
commit;
select coalesce((select value #>> '{}' from public.brain_settings where key = 'mode'), 'off') = 'off' as mode_off,
  (select count(*) from pg_proc where pronamespace = 'public'::regnamespace
    and proname in ('brain_config', 'brain_save', 'brain_get_my_state')
    and has_function_privilege('authenticated', oid, 'execute')) as students_can_call;
