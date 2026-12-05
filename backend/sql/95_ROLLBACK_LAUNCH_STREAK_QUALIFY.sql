-- 95_ROLLBACK_LAUNCH_STREAK_QUALIFY.sql - ONLY if the engineer asks. Never part of a normal hand-off.
-- Back to the old rule ("opened the app" counts). Freezes already given stay; nothing deleted.
begin;
update public.app_config set value = '"any"'::jsonb, updated_at = now() where key = 'streak_rule';
commit;
select public._streak_rule() as rule;
