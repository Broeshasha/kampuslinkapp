-- SOCIAL_SWITCH_ON_PARKED.sql (LATER, not for +22): opens public notes + feed, Following, reactions / reports and the Study Desk for everyone.
-- PREPARED, NOT REVIEWED YET. Send it to the advisor just before it is needed. The checklist is in HANDOVER_SOCIAL.md ("Opening the parked parts").
-- Run ONLY when all of this is true:
--   1) SOCIAL_SWITCH_ON.sql ran and Buddy + private notes work. SQL 206 / 207 ran too, the test passed.
--   2) kl-media /health shows "ai":true and "round":true (every photo is checked before others see it).
--   3) The LONG legal pages (draft PR "later: public notes, desk, following" on kampus-site) are live and Data safety is changed.
--   4) The founder's written OKs: open the public parts; delete photo files; delete old desks (desk_expiry).
--   5) The founder decided what happens to a photo flagged for nudity (A), and to a desk that waits more than 12 hours (C).
-- It also raises social.terms_version by 1: until now the students accepted a text about PRIVATE notes only. Everyone sees the full rules once,
--   before the next photo.
-- Undo only these parts: set social_notes_public, social_follow and social_desk back to false (one line at the end). Undo everything: SOCIAL_SWITCH_OFF.sql.
-- Expected result: social_notes_public, social_follow, social_desk = true, social.terms_version = 2 (one more than before).
begin;
set local lock_timeout = '5s';
do $chk$
declare n int;
begin
  if to_regprocedure('public.desk_stories()') is null or not has_function_privilege('authenticated', 'public.desk_begin(uuid, int, int, text)', 'execute') then
    raise exception 'STOP: SQL 206 did not run (or was rolled back). Nothing changed.'; end if;
  if (select count(*) from public.app_config where key in ('social_buddy', 'social_notes') and value = 'true'::jsonb) <> 2 then
    raise exception 'STOP: run SOCIAL_SWITCH_ON.sql first. Nothing changed.'; end if;
  if (select count(*) from public.app_config where key in ('social_file_delete', 'desk_expiry') and value = 'true'::jsonb) <> 2 then
    raise exception 'STOP: the two deletions are off, but the legal pages promise them. Written OK of the founder first. Nothing changed.'; end if;
  if exists (select 1 from public.app_config where key = 'social_notes_public' and value = 'false'::jsonb) then      -- a second run does not ask everyone again
    update public.app_config set value = to_jsonb(public._terms_version() + 1) where key = 'social.terms_version'; end if;
  update public.app_config set value = 'true'::jsonb where key in ('social_notes_public', 'social_follow', 'social_desk');
  get diagnostics n = row_count;
  if n <> 3 then raise exception 'STOP: % switches found, 3 expected. Nothing changed.', n; end if;
end $chk$;
commit;
select key, value from public.app_config
 where key in ('social_buddy', 'social_notes', 'social_notes_public', 'social_follow', 'social_desk', 'show_follower_count', 'social_check_private',
               'social_min_build', 'social.terms_version', 'social.desk_scope', 'social_file_delete', 'desk_expiry', 'social.ai_day_limit') order by key;

-- to close only the public parts again (private notes and Buddy stay open; public notes are hidden from the others at once, nothing is deleted):
-- update public.app_config set value = 'false'::jsonb where key in ('social_notes_public', 'social_follow', 'social_desk');
