-- 171_ROLLBACK_BRAIN_STAGE4.sql - ONLY if Claude asks. Stage 4 OFF for everyone:
--   every model back to "shadow" (computes, changes nothing), and nobody can call the 6 new functions any more
--   (the nightly job then stops with "SQL 171 not run", the phone keeps the default FSRS / normal plans).
-- No DROP, nothing deleted: the two tables and their rows stay (nobody can read them from the app). Safe to run twice.
-- Expected result: stage4_models = {"fsrs": "shadow", "bandit": "shadow", "dropout": "shadow", "calibration": "shadow"}
--   | job_can_call = false | students_can_call_params = false
begin;
update public.brain_settings
   set value = '{"calibration": "shadow", "fsrs": "shadow", "bandit": "shadow", "dropout": "shadow"}'::jsonb,
       updated_at = now()
 where key = 'stage4_models';
do $rb$
declare f text;
begin
  foreach f in array array['public.brain_get_my_params()', 'public.brain_nightly_config()',
                           'public.brain_nightly_students_page(uuid, int)', 'public.brain_nightly_write(jsonb)',
                           'public.brain_nightly_log(jsonb)', 'public.brain_nightly_summary(int)'] loop
    if to_regprocedure(f) is not null then
      execute format('revoke all on function %s from public, anon, authenticated, service_role', f);
    end if;
  end loop;
end $rb$;
commit;
select (select value from public.brain_settings where key = 'stage4_models') as stage4_models,
  coalesce(has_function_privilege('service_role', to_regprocedure('public.brain_nightly_write(jsonb)'), 'execute'), false)
    as job_can_call,
  coalesce(has_function_privilege('authenticated', to_regprocedure('public.brain_get_my_params()'), 'execute'), false)
    as students_can_call_params;
