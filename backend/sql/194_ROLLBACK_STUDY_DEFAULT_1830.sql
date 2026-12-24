-- 194_ROLLBACK_STUDY_DEFAULT_1830.sql - back to 19:30 (school days) / 17:30 (free days).
update public.app_config
   set value = jsonb_set(value, '{study_default}', '{"school": "19:30", "free": "17:30"}'::jsonb, true)
 where key = 'notif_v2' and jsonb_typeof(value) = 'object';
select value -> 'study_default' as study_default from public.app_config where key = 'notif_v2';
