-- 164_ROLLBACK_BRAIN_BAC_SETTINGS.sql - ONLY if Claude asks. Puts brain_config() back as 161 made it (the 3 bac
-- keys are no longer returned; the app then uses app_config.bac_date / bac_subjects as before). Deletes nothing:
-- brain_settings rows stay. Safe to run twice.
-- Expected result: returns_bac_keys = false | students_can_call = true
begin;
create or replace function public.brain_config()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare uid uuid := auth.uid();
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out', 'enabled', false); end if;
  return jsonb_build_object('ok', true, 'v', 1, 'enabled', public._brain_on(uid),
    'mode', coalesce((select c.value #>> '{}' from public.brain_settings c where c.key = 'mode'), 'off'));
end $$;
revoke all on function public.brain_config() from public, anon;
grant execute on function public.brain_config() to authenticated;
commit;
select position('bac_subjects' in (select prosrc from pg_proc where oid = 'public.brain_config()'::regprocedure)) > 0 as returns_bac_keys,
  has_function_privilege('authenticated', 'public.brain_config()', 'execute') as students_can_call;
