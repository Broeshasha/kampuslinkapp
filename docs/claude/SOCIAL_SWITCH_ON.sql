-- SOCIAL_SWITCH_ON.sql: opens Buddy, Notes, Following and Desk for EVERYONE (founder, 24 Dec 2026: no allowlist).
-- PREPARED, NOT REVIEWED YET. Send it to the advisor just before it is needed.
-- Run ONLY when all of this is true:
--   1) SQL 200 to 209 ran, all tests passed.          2) kl-push (social version) and kl-media are deployed; kl-media /health shows "ai":true and "round":true.
--   3) The social build is live on Google Play.        4) kampus-site PR 8 (legal pages) is live, Data safety is filled in.
--   5) The number 22 below (social_min_build) is the real number of that build. If not, change it here first: only phones with this build
--      or a newer one get the social alerts.
--   6) The founder decided about the two deletions. The legal pages PROMISE that deleted photos and old desks are deleted.
-- Changes 5 values in app_config. Older app versions do not know these switches and stay the same.
-- Undo: SOCIAL_SWITCH_OFF.sql.
-- Expected result: 4 rows "true" for the switches; look at the other rows before telling anyone.
begin;
set local lock_timeout = '5s';
do $chk$
declare n int;
begin
  if to_regprocedure('public.buddy_list()') is null or to_regprocedure('public.social_due(timestamptz)') is null
     or to_regprocedure('public.social_terms_accept(int)') is null or to_regprocedure('public.report_user(text, text)') is null
     or to_regprocedure('public.desk_stories()') is null then
    raise exception 'STOP: SQL 200 to 209 did not all run. Nothing changed.'; end if;
  if not has_function_privilege('authenticated', 'public.note_begin(uuid, text, boolean, jsonb, text, int)', 'execute')
     or not has_function_privilege('authenticated', 'public.desk_begin(uuid, int, int, text)', 'execute') then
    raise exception 'STOP: a part was rolled back. Nothing changed.'; end if;
  update public.app_config set value = '22'::jsonb where key = 'social_min_build';
  update public.app_config set value = 'true'::jsonb where key in ('social_buddy', 'social_notes', 'social_follow', 'social_desk');
  get diagnostics n = row_count;
  if n <> 4 then raise exception 'STOP: % switches found, 4 expected. Nothing changed.', n; end if;
end $chk$;
commit;
select key, value from public.app_config
 where key in ('social_buddy', 'social_notes', 'social_follow', 'social_desk', 'show_follower_count', 'social_min_build', 'social.terms_version',
               'social.desk_scope', 'social_file_delete', 'desk_expiry', 'social.ai_day_limit') order by key;
