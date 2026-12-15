-- 155_ROLLBACK_NOTIF_V2_FOUNDER_DATA.sql - ONLY if Claude asks. Undoes 155:
--   * students (and the founder) can no longer call the founder functions (the kl_notif_admins row stays, harmless)
--   * the {name} templates that 155 switched off are switched on again (EXACTLY the ids 155 noted, no others)
--   * the summer calendar rows that 155 inserted (source = 'notif_v2_155') are removed (approved, decision 8);
--     every other calendar row is untouched. The "source" column stays (no DROP).
-- Safe to run twice. Expected result: founder_functions_callable = 0 | marked_calendar_rows = 0 | templates_reenabled
begin;
do $r$
declare f text;
begin
  foreach f in array array['public.notif_admin_whoami()', 'public.notif_broadcast_save(jsonb)', 'public.notif_broadcast_preview(bigint)',
      'public.notif_broadcast_send(bigint, integer)', 'public.notif_broadcast_cancel(bigint)', 'public.notif_broadcast_list(integer)',
      'public.notif_admin_stats(integer)', 'public.notif_test_me(text, text)'] loop
    if to_regprocedure(f) is not null then
      execute 'revoke all on function ' || f || ' from public, anon, authenticated';
    end if;
  end loop;
end $r$;

create temp table _r155 on commit drop as
select coalesce((select count(*) from public.kl_notification_templates t
                  where t.id::text in (select jsonb_array_elements_text(c.value -> 'disabled_templates')
                                         from public.app_config c where c.key = 'notif_v2_155'
                                          and jsonb_typeof(c.value -> 'disabled_templates') = 'array')), 0) as n;
update public.kl_notification_templates t set enabled = true
 where t.id::text in (select jsonb_array_elements_text(c.value -> 'disabled_templates') from public.app_config c
                       where c.key = 'notif_v2_155' and jsonb_typeof(c.value -> 'disabled_templates') = 'array');
update public.app_config set value = value || '{"disabled_templates": []}'::jsonb, updated_at = now() where key = 'notif_v2_155';

do $c$ begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'kl_calendar_days'
              and column_name = 'source') then
    delete from public.kl_calendar_days where source = 'notif_v2_155';
  end if;
end $c$;

select
  (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('notif_admin_whoami',
     'notif_broadcast_save', 'notif_broadcast_preview', 'notif_broadcast_send', 'notif_broadcast_cancel', 'notif_broadcast_list',
     'notif_admin_stats', 'notif_test_me') and has_function_privilege('authenticated', oid, 'execute')) as founder_functions_callable,
  (select count(*) from public.kl_calendar_days where to_jsonb(kl_calendar_days) ->> 'source' = 'notif_v2_155') as marked_calendar_rows,
  (select n from _r155) as templates_reenabled;
commit;
