-- 188_ROLLBACK_GOD_JOURNEY.sql - undo of 188 WITHOUT deleting anything: the journey is switched off and nobody can
-- call its functions (the marketing agent then skips the journey with a note). Tables + decision log stay.
-- Safe to run twice. Expected result: enabled = false | callable = false
begin;
do $rb$
declare f text;
begin
  if to_regclass('public.god_journey_settings') is not null then
    update public.god_journey_settings set value = 'false', updated_at = now() where key = 'enabled';
  end if;
  foreach f in array array['public.god_journey_public(text)', 'public.god_decision_propose(text, date, jsonb)',
                           'public.god_decision_answer(text, text, integer, bigint)', 'public.god_journey_admin()',
                           'public.god_journey_set(text, jsonb)', 'public.god_milestone_save(bigint, text, integer, text)',
                           'public.god_decision_save(jsonb)'] loop
    if to_regprocedure(f) is not null then
      execute format('revoke all on function %s from public, anon, authenticated, service_role', f);
    end if;
  end loop;
end $rb$;
commit;
select (select value from public.god_journey_settings where key = 'enabled') as enabled,
  has_function_privilege('anon', 'public.god_journey_public(text)', 'execute')
  or has_function_privilege('authenticated', 'public.god_journey_admin()', 'execute')
  or has_function_privilege('service_role', 'public.god_journey_public(text)', 'execute') as callable;
