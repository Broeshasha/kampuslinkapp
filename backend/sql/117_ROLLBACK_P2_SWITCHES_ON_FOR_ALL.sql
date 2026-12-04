-- 117_ROLLBACK_P2_SWITCHES_ON_FOR_ALL.sql  -- DO NOT RUN unless the lead asks.
-- Puts the 13 switches back to "ON for the founder's account only" (his sha256 fingerprint list).
-- To turn off ONE feature for everyone, do not use this file: set that one key to false instead.

begin;

update public.app_config
set value = '["sha256:308557ff6aa683cfe4737c3f65b8f5ce00cc022d1a6d0cee06f27abb4db042a7"]'::jsonb,
    updated_at = now()
where key in ('p2_new_look', 'p2_home_v2', 'p2_onboarding', 'p2_channels', 'p2_challenge', 'p2_streak_v2',
              'p2_night_battle', 'p2_exact_reminders', 'p2_world_map', 'p2_episode_cards', 'p2_game_modes',
              'p2_smart_timers', 'p2_bot_personality');

commit;
