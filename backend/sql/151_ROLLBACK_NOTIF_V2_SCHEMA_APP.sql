-- 151_ROLLBACK_NOTIF_V2_SCHEMA_APP.sql - ONLY if Claude asks. Undoes 151 without deleting anything:
-- notif_v2 mode = off (V2 sends nothing) and the students can no longer call the 4 new app functions.
-- The new tables and the new push_tokens columns stay (empty / unused, harmless; no DROP). register_push_token
-- (Play 1.4.0) was never changed. Safe to run twice.
-- Expected result: mode_off = true | app_functions_callable = 0
begin;
update public.app_config set value = value || '{"mode": "off"}'::jsonb, updated_at = now() where key = 'notif_v2';
do $r$ begin
  if to_regprocedure('public.register_push_token_v2(text, text, smallint, integer, text, boolean, text[])') is not null then
    revoke all on function public.register_push_token_v2(text, text, smallint, int, text, boolean, text[]) from public, anon, authenticated;
  end if;
  if to_regprocedure('public.get_notif_prefs()') is not null then
    revoke all on function public.get_notif_prefs() from public, anon, authenticated;
  end if;
  if to_regprocedure('public.set_notif_prefs(jsonb)') is not null then
    revoke all on function public.set_notif_prefs(jsonb) from public, anon, authenticated;
  end if;
  if to_regprocedure('public.notif_events(jsonb)') is not null then
    revoke all on function public.notif_events(jsonb) from public, anon, authenticated;
  end if;
end $r$;
commit;
select coalesce((select value ->> 'mode' from public.app_config where key = 'notif_v2'), 'off') = 'off' as mode_off,
  (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in
    ('register_push_token_v2', 'get_notif_prefs', 'set_notif_prefs', 'notif_events')
    and has_function_privilege('authenticated', oid, 'execute')) as app_functions_callable;
