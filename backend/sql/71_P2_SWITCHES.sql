-- 71_P2_SWITCHES.sql  (Phase 2, backend step 1)
-- Phase 2 switches in app_config, ON ONLY FOR THE FOUNDER'S ACCOUNT.
--
-- app_config is sent to EVERY phone (get_my_catalog -> catalog.config), so a
-- raw user id must never go here. Each value is a list of fingerprints:
--   "sha256:" || hex(sha256(lower(user id)))
-- The app (lib/core/config/phase2_flags.dart) hashes the signed-in id and
-- compares. The fingerprint below is the founder's (given 1 Dec 2026).
-- Other values a key may take later: true (everyone) or false (off).
--
-- Safe to run twice (on conflict do nothing). Touches app_config only.
-- No DROP, no delete. Rollback: 71_ROLLBACK_P2_SWITCHES.sql (sets them off).
-- Test: 72_TEST_P2_SWITCHES.sql.

begin;

insert into public.app_config (key, value) values
  ('p2_new_look',     '["sha256:308557ff6aa683cfe4737c3f65b8f5ce00cc022d1a6d0cee06f27abb4db042a7"]'::jsonb),
  ('p2_home_v2',      '["sha256:308557ff6aa683cfe4737c3f65b8f5ce00cc022d1a6d0cee06f27abb4db042a7"]'::jsonb),
  ('p2_channels',     '["sha256:308557ff6aa683cfe4737c3f65b8f5ce00cc022d1a6d0cee06f27abb4db042a7"]'::jsonb),
  ('p2_streak_v2',    '["sha256:308557ff6aa683cfe4737c3f65b8f5ce00cc022d1a6d0cee06f27abb4db042a7"]'::jsonb),
  ('p2_lite_default', 'false'::jsonb)
on conflict (key) do nothing;

commit;

-- Check (read only): the five keys and their values.
select key, value, updated_at
from public.app_config
where key like 'p2\_%'
order by key;
