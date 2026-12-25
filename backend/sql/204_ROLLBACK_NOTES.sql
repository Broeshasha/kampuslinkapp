-- 204_ROLLBACK_NOTES.sql - ONLY if the advisor asks. Switches everything of 204 off, deletes nothing (no DROP).
-- The notes, photos lists and reports stay. social_due goes back to the text of 202. Running 204 again turns it back on.
-- One thing stays on purpose: the trigger that puts the photo files of a deleted account in the delete list.
-- Expected result: callable = 0 | social_due_back = true
begin;
create or replace function public.social_due(p_now timestamptz default now())
returns jsonb language plpgsql security definer set search_path = public as $f$
-- kl-push, every 5 min, only while notif_v2 is on. Later phases add their alerts here.
declare mode text := coalesce(public._notif_cfg() ->> 'mode', 'off');
begin
  if p_now is null or p_now > now() + interval '2 days' or p_now < now() - interval '2 days' then
    return jsonb_build_object('mode', mode, 'error', 'bad_now', 'sends', '[]'::jsonb);
  end if;
  if mode <> 'on' then return jsonb_build_object('mode', mode, 'sends', '[]'::jsonb); end if;
  return jsonb_build_object('mode', mode, 'sends', public._social_due_buddy(p_now));
end
$f$;
alter table public.blocked_users disable trigger trg_follow_on_block;
do $r$
declare f record;
begin
  for f in select p.oid::regprocedure as sig from pg_proc p where p.pronamespace = 'public'::regnamespace
             and p.proname in ('note_begin', 'note_publish', 'note_set_public', 'note_delete', 'feed_notes', 'notes_home', 'notes_folders', 'notes_folder',
               'note_open', 'profile_public', 'follow_user', 'react_item', 'report_item', 'block_user', 'social_terms', 'social_terms_accept', 'admin_reports_list', 'admin_report_resolve',
               'media_claim', 'media_stored', 'media_read', 'media_delete_due', 'media_deleted', 'media_check_claim', 'media_check_done', 'media_check_report', 'social_alerts_due', 'social_alert_done') loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f.sig);
  end loop;
end $r$;
commit;
select (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('note_begin', 'note_publish', 'note_set_public',
          'note_delete', 'feed_notes', 'notes_home', 'notes_folders', 'notes_folder', 'note_open', 'profile_public', 'follow_user', 'react_item',
          'report_item', 'block_user', 'social_terms', 'social_terms_accept', 'admin_reports_list', 'admin_report_resolve', 'media_claim', 'media_stored', 'media_read', 'media_delete_due',
          'media_deleted', 'media_check_claim', 'media_check_done', 'media_check_report', 'social_alerts_due', 'social_alert_done')
          and (has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('service_role', p.oid, 'execute'))) as callable,
  (select position('_social_due_reactions' in p.prosrc) = 0 from pg_proc p where p.oid = 'public.social_due(timestamptz)'::regprocedure) as social_due_back;
