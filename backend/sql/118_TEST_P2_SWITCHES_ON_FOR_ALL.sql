-- 118_TEST_P2_SWITCHES_ON_FOR_ALL.sql  (read only checks; changes nothing)
-- Run after 117. Every line must say PASS.

with c as (select key, value from public.app_config where key like 'p2\_%'),
want(key) as (values
  ('p2_new_look'), ('p2_home_v2'), ('p2_onboarding'), ('p2_channels'), ('p2_challenge'), ('p2_streak_v2'),
  ('p2_night_battle'), ('p2_exact_reminders'), ('p2_world_map'), ('p2_episode_cards'), ('p2_game_modes'),
  ('p2_smart_timers'), ('p2_bot_personality')),
checks as (
  select '1 all 13 switches exist' as name,
         (select count(*) from want join c using (key)) = 13 as ok
  union all
  select '2 all 13 switches are ON for everyone (true)',
         (select count(*) from want join c using (key) where c.value = 'true'::jsonb) = 13
  union all
  select '3 lite default not switched on',
         coalesce((select value from c where key = 'p2_lite_default'), 'false'::jsonb) <> 'true'::jsonb
  union all
  select '4 no raw user id anywhere in p2 values (only sha256 fingerprints in lists)',
         not exists (
           select 1 from c, jsonb_array_elements_text(
             case when jsonb_typeof(c.value) = 'array' then c.value else '[]'::jsonb end) e
           where e !~ '^sha256:[0-9a-f]{64}$')
  union all
  select '5 every p2 value is true, false or a list',
         not exists (select 1 from c where jsonb_typeof(value) not in ('boolean', 'array'))
)
select name, case when ok then 'PASS' else 'FAIL' end as result
from checks
order by name;
