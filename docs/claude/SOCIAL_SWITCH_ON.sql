-- SOCIAL_SWITCH_ON.sql (for +22): opens Study Buddy and PRIVATE notes ("Ma bibliotheque") for EVERYONE. Founder, 25 Dec 2026.
-- Public notes, the feed, Following and the Study Desk stay CLOSED (SOCIAL_SWITCH_ON_PARKED.sql opens them later).
-- PREPARED, NOT REVIEWED YET. Send it to the advisor just before it is needed.
-- Run ONLY when all of this is true:
--   1) SQL 200 to 205, 208 to 211 ran, all tests passed (206 / 207 are not needed for this).
--   2) kl-push (social version) and kl-media are deployed; kl-media /health shows "key":true, "bucket":true and "round":true.
--   3) Build 22 is live on Google Play. It must be the build that knows social_notes_public: an older social build would still show "Publique"
--      (the server refuses it, but the student would see an error).
--   4) kampus-site PR 8 (the short legal pages: Buddy + private notes) is live and Data safety is filled in.
--   5) The founder gave the written OK for deleting photo files. The legal pages PROMISE that a deleted note is really deleted.
--      With the OK, run the ONE line at the end of this file too (it is a comment on purpose).
-- Older app versions do not know these switches and stay the same. Undo: SOCIAL_SWITCH_OFF.sql.
-- Expected result: social_buddy = true, social_notes = true, social_min_build = 22, all the others false (social.terms_version = 1).
begin;
set local lock_timeout = '5s';
do $chk$
declare n int;
begin
  if to_regprocedure('public.buddy_list()') is null or to_regprocedure('public.social_due(timestamptz)') is null
     or to_regprocedure('public.social_terms_accept(int)') is null or to_regprocedure('public.report_user(text, text)') is null
     or to_regclass('public.kl_private_checks') is null
     or not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = 'note_set_public' and position('social_notes_public' in p.prosrc) > 0) then
    raise exception 'STOP: SQL 200 to 210 did not all run (or 210 was rolled back). Nothing changed.'; end if;
  if not has_function_privilege('authenticated', 'public.note_begin(uuid, text, boolean, jsonb, text, int)', 'execute')
     or not has_function_privilege('authenticated', 'public.buddy_list()', 'execute') then
    raise exception 'STOP: a part was rolled back. Nothing changed.'; end if;
  update public.app_config set value = 'false'::jsonb where key in ('social_notes_public', 'social_follow', 'social_desk', 'show_follower_count', 'social_check_private');
  update public.app_config set value = '22'::jsonb where key = 'social_min_build';
  get diagnostics n = row_count;
  if n <> 1 then raise exception 'STOP: social_min_build is missing. Nothing changed.'; end if;
  update public.app_config set value = 'true'::jsonb where key in ('social_buddy', 'social_notes');
  get diagnostics n = row_count;
  if n <> 2 then raise exception 'STOP: % switches found, 2 expected. Nothing changed.', n; end if;
end $chk$;
commit;
select key, value from public.app_config
 where key in ('social_buddy', 'social_notes', 'social_notes_public', 'social_follow', 'social_desk', 'show_follower_count', 'social_check_private',
               'social_min_build', 'social.terms_version', 'social_file_delete', 'desk_expiry') order by key;

-- ONLY with the founder's written OK (kl-media then deletes, once a night, the photo files of deleted notes and deleted accounts):
-- update public.app_config set value = 'true'::jsonb where key = 'social_file_delete';
