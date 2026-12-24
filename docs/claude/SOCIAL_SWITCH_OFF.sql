-- SOCIAL_SWITCH_OFF.sql: closes Buddy, Notes, Following and Desk for everyone. Deletes nothing: notes, flames and follows come back with ON.
-- PREPARED, NOT REVIEWED YET. This is the emergency button. Safe to run twice.
-- The app hides everything the next time it reads its settings; the server refuses at once.
-- Expected result: 4 rows, all false.
begin;
set local lock_timeout = '5s';
update public.app_config set value = 'false'::jsonb where key in ('social_buddy', 'social_notes', 'social_follow', 'social_desk');
commit;
select key, value from public.app_config where key in ('social_buddy', 'social_notes', 'social_follow', 'social_desk') order by key;
