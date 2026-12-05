-- 71_ROLLBACK_P2_SWITCHES.sql
-- Turns every Phase 2 switch OFF for everyone (no delete: the rows stay with
-- value false, which the app reads as off). Safe to run twice.

begin;

update public.app_config
set value = 'false'::jsonb, updated_at = now()
where key in ('p2_new_look', 'p2_home_v2', 'p2_channels', 'p2_streak_v2', 'p2_lite_default');

commit;

select key, value, updated_at
from public.app_config
where key like 'p2\_%'
order by key;
