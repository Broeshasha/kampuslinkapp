-- 81_ROLLBACK_REMINDER_SLOTS.sql - ONLY if 81 causes a problem. Nobody can call the 3 new functions any more.
-- The setting, the column and the saved slots and times stay (no DROP, no delete). Safe to run twice.
begin;
do $r$
declare f text;
begin
  foreach f in array array['public.get_reminder_slots()', 'public.set_reminder_slot(text)', 'public.apply_reminder_slots()'] loop
    if to_regprocedure(f) is not null then
      execute 'revoke all on function ' || f || ' from public, anon, authenticated, service_role';
    end if;
  end loop;
end $r$;
commit;

select not has_function_privilege('authenticated', 'public.set_reminder_slot(text)', 'execute') as slots_switched_off;
