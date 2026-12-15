-- 157_ROLLBACK_NOTIF_V2_ON.sql - the "notifications V2 OFF" switch (runbook). In ONE transaction:
-- notif_v2 mode = off (kl-push goes back to the old push_batch path) AND the SQL 129 Night Battle server reminder
-- back on. Nothing deleted. Safe to run twice. Expected result: mode = off | nb_server_reminder_on = true
begin;
update public.app_config set value = value || '{"mode": "off"}'::jsonb, updated_at = now() where key = 'notif_v2';
update public.app_config set value = (case when jsonb_typeof(value) = 'object' then value else '{}'::jsonb end)
       || '{"enabled": true}'::jsonb, updated_at = now() where key = 'nb_server_reminder';
commit;
select (select value ->> 'mode' from public.app_config where key = 'notif_v2') as mode,
  (select value -> 'enabled' from public.app_config where key = 'nb_server_reminder') = 'true'::jsonb as nb_server_reminder_on;
