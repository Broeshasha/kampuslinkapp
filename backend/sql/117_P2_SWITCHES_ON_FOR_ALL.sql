-- 117_P2_SWITCHES_ON_FOR_ALL.sql  (founder decision, 4 Dec 2026)
-- Turns ON, for EVERYONE (value true), every app-side Phase 2 switch in app_config.
--
-- Why this is safe for today's students:
--   * Only the NEW app (1.4.1 and later) reads these p2_* keys. The app on Play today (1.4.0) has no code that
--     reads any p2_* key, so nothing changes for students until the new build is on Play.
--   * No server job reads these keys (checked 5 Dec: only lib/ in the new app uses them).
--   * Touches 13 rows of app_config only. No DROP, no delete, no other table.
--   * p2_lite_default is NOT touched (it stays as it is).
--   * NOT in this file, kept OFF until launch day: French 3009 publish, SQL 95 streak rule "qualify",
--     Supabase anonymous sign-ins (guest mode).
--
-- Before: most keys were ON for the founder's account only (a list with his sha256 fingerprint) or missing.
-- After:  all 13 keys = true.
-- Safe to run twice. Test: 118_TEST_P2_SWITCHES_ON_FOR_ALL.sql (read only).
-- To go back to "founder only": 117_ROLLBACK_P2_SWITCHES_ON_FOR_ALL.sql (do NOT run it unless asked).
-- To turn ONE feature off later, set just that key to false.

begin;

insert into public.app_config (key, value) values
  ('p2_new_look',          'true'::jsonb),  -- new Fhemt look
  ('p2_home_v2',           'true'::jsonb),  -- new Home (spotlight, Daily 5 card)
  ('p2_onboarding',        'true'::jsonb),  -- new first-launch screens
  ('p2_channels',          'true'::jsonb),  -- subject channels
  ('p2_challenge',         'true'::jsonb),  -- challenge a friend
  ('p2_streak_v2',         'true'::jsonb),  -- new streak screens (server rule stays as it is)
  ('p2_night_battle',      'true'::jsonb),  -- Night Battle screens + 20:20 reminder
  ('p2_exact_reminders',   'true'::jsonb),  -- exact-time Daily 5 reminder
  ('p2_world_map',         'true'::jsonb),  -- games: world map, Play tab, Continue card
  ('p2_episode_cards',     'true'::jsonb),  -- games: episode cards in lessons
  ('p2_game_modes',        'true'::jsonb),  -- games: modes and lengths
  ('p2_smart_timers',      'true'::jsonb),  -- games: smart timers, "no timer"
  ('p2_bot_personality',   'true'::jsonb)   -- games: labelled bot lines
on conflict (key) do update set value = excluded.value, updated_at = now();

commit;

-- Check (read only): every p2 key and its value.
select key, value, updated_at
from public.app_config
where key like 'p2\_%'
order by key;
