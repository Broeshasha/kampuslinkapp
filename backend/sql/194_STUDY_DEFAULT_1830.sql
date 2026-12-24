-- 194_STUDY_DEFAULT_1830.sql - one setting: the daily reminder time of students who never chose one becomes 18:30.
-- Before: 19:30 on school days, 17:30 on free days. A chosen time, or the time learned from study habits, still wins.
-- Ramadan (22:00, after the nudge hour) and the quiet times are NOT changed. Only app_config notif_v2.study_default.
-- Works from the next morning plan (06:30). Safe to run twice. Undo: 194_ROLLBACK_STUDY_DEFAULT_1830.sql
do $$
begin
  if not exists (select 1 from public.app_config where key = 'notif_v2' and jsonb_typeof(value) = 'object') then
    raise exception 'STOP: app_config notif_v2 is missing. Nothing changed.';
  end if;
  update public.app_config
     set value = jsonb_set(value, '{study_default}', '{"school": "18:30", "free": "18:30"}'::jsonb, true)
   where key = 'notif_v2';
end $$;
select value ->> 'mode' as mode, value -> 'study_default' as study_default from public.app_config where key = 'notif_v2';
