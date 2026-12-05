-- 119_ROLLBACK_CHANNEL_PUSH_ON.sql - ONLY if the engineer asks. Never part of a normal hand-off.
-- Channel bell pushes OFF again (push_channels_enabled = false). Nothing else changes. Safe to run twice.
-- Expected result (last select): switch_on = false
begin;
update public.app_config set value = 'false'::jsonb, updated_at = now() where key = 'push_channels_enabled';
commit;
select (select value from public.app_config where key = 'push_channels_enabled') = 'true'::jsonb as switch_on;
