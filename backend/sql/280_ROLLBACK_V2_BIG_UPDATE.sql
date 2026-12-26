-- 280_ROLLBACK_V2_BIG_UPDATE.sql : switches the big lesson update off for good. No DROP, no lesson touched, the packages stay (closed table).
-- A module that was already changed stays changed: to put one back FIRST run  select public.v2_update_undo(3003);
-- Expected result: switch = "off" | server_blocked = true
begin;
update public.app_config set value = '"off"'::jsonb where key = 'v2_big_update';
revoke all on function public.v2_update_load(jsonb), public.v2_update_state(), public.v2_update_mark(bigint, text, text),
  public.v2_update_apply(bigint, timestamptz, boolean), public.content_fix_summaries(jsonb) from public, anon, authenticated, service_role;
commit;
select (select value from public.app_config where key = 'v2_big_update') as switch,
  not has_function_privilege('service_role', 'public.v2_update_apply(bigint, timestamptz, boolean)', 'execute') as server_blocked;
