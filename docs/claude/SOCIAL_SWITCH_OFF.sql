-- SOCIAL_SWITCH_OFF.sql: closes EVERYTHING of the social work for everyone: Buddy, notes (private and public), Following, Desk.
-- Deletes nothing: notes, flames and follows come back with ON.
-- PREPARED, NOT REVIEWED YET. This is the emergency button. Safe to run twice, at any time, whatever ran before.
-- The app hides everything the next time it reads its settings; the server refuses at once.
-- Expected result: one row per switch that exists (4 to 6), all false.
begin;
set local lock_timeout = '5s';
update public.app_config set value = 'false'::jsonb where key in ('social_buddy', 'social_notes', 'social_notes_public', 'social_follow', 'social_desk', 'social_check_private');
commit;
select key, value from public.app_config where key in ('social_buddy', 'social_notes', 'social_notes_public', 'social_follow', 'social_desk', 'social_check_private') order by key;
