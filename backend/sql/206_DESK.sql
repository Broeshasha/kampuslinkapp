-- 206_DESK.sql  (Social Phase 3: the Study Desk, one photo of my desk for 24 hours; HANDOVER_SOCIAL.md)
-- Run AFTER 200, 202 and 204. If 204 is ever run again, run 206 again after it (206 teaches the functions of 204 the desk).
--
-- What it does (no DROP, no row deleted, nothing that is live today changed):
--   1) app_config (kept if already there): social.desk_scope = "all" (all | stream | auto), social.desk_stream_min = 20,
--      desk_expiry = false.
--      "auto", per student: if at least desk_stream_min different students of their stream showed a desk in the last 24 h,
--      they see buddies + people they follow + their stream; if not, everyone.
--   2) New table kl_desk_snaps (RLS on, no policy: students reach it only through functions).
--   3) Student functions: desk_begin, desk_publish, desk_delete, desk_stories. They never answer an id of a student or a file key.
--   4) The functions of 204 that work on "an item" also know the desk (12): _profile_open, _item_owner, _item_hide, _item_remove,
--      _item_restore, _report_items, media_claim, media_stored, media_read, media_delete_due, _check_key, _item_checked.
--      For notes they do exactly the same as before (test 205 passes before and after).
--   5) desk_expiry: written, OFF. While it is false an old desk is only hidden (24 h), its photo file stays. When the founder says
--      yes in writing: the photo FILE is deleted the night after; the row stays, without its file key. No row is deleted.
-- PHOTO CHECK (see 204): desk_publish only asks. The desk is 'pending' (nobody sees it) until kl-media has checked the photo; the 24 hours start
-- with the clean answer. A bad or unsure photo = 'blocked': never shown, its file goes to the delete list. A table rule refuses a visible desk
-- without the check.
-- Accepted rules (204) are needed before the first desk too. Photo files: private bucket kl-live-private, only under social/desk/.
-- Limits in the database: 5 desks a day (Algiers day), no guest, a username, an account of 3 days or more,
-- not paused; 3 reports = hidden, a removed photo is refused for everyone (same rules as the notes).
-- STOPS (changes nothing) if something it needs is missing. Safe to run twice.
-- Test: 207_TEST_DESK.sql. Rollback: 206_ROLLBACK_DESK.sql (only if the advisor asks).
-- Expected result (last select): student_functions = 4 | server_functions = 4 | checks = 2 | scope = "all" | expiry_off = true | ready = true

begin;
set local lock_timeout = '5s';

do $chk$
begin
  if to_regprocedure('public.media_read(uuid, jsonb)') is null or to_regprocedure('public._public_problem(uuid)') is null
     or to_regprocedure('public._item_owner(uuid, text, uuid)') is null or to_regclass('public.kl_buddy_pairs') is null
     or to_regprocedure('public._terms_ok(uuid)') is null or to_regprocedure('public._item_checked(text, uuid)') is null then
    raise exception 'STOP: run 200, 202 and 204 first. Nothing changed.';
  end if;
end $chk$;

insert into public.app_config (key, value) values
  ('social.desk_scope', '"all"'::jsonb), ('social.desk_stream_min', '20'::jsonb), ('desk_expiry', 'false'::jsonb)
on conflict (key) do nothing;

create table if not exists public.kl_desk_snaps (
  id         uuid primary key,                        -- made by the phone; also the upload id: works once
  owner      uuid not null references public.profiles(id) on delete cascade,
  subject    text check (subject in ('svt', 'physics', 'chemistry', 'maths', 'historyGeo', 'philosophy', 'english',
               'arabic', 'french', 'islamic', 'tamazight', 'general')),   -- optional: "En train de reviser <matiere>"
  file_key   text unique check (file_key ~ '^social/desk/[0-9a-f-]{36}/[0-9a-f-]{36}\.jpg$'),   -- null once the file is deleted
  width      smallint not null check (width between 1 and 1280),
  height     smallint not null check (height between 1 and 1280),
  sha256     text check (sha256 ~ '^[0-9a-f]{64}$'),
  bytes      int check (bytes between 1 and 700000),
  state      text not null default 'new' check (state in ('new', 'claimed', 'stored', 'pending', 'blocked', 'live', 'hidden', 'removed', 'deleted', 'expired')),
  checked    boolean not null default false,          -- the photo check answered "clean"
  created_at timestamptz not null default now(),
  asked_at   timestamptz,                             -- when the student posted it (the 5 a day count)
  live_at    timestamptz,                             -- when the check was clean
  expires_at timestamptz,                             -- live_at + 24 hours
  ended_at   timestamptz,
  check (state <> 'live' or (live_at is not null and expires_at is not null)),
  constraint kl_desk_snaps_visible_is_checked check (state not in ('live', 'hidden') or checked)
);
create index if not exists kl_desk_snaps_live on public.kl_desk_snaps (expires_at) where state = 'live';
create index if not exists kl_desk_snaps_owner on public.kl_desk_snaps (owner, created_at);
alter table public.kl_desk_snaps enable row level security;
revoke all on public.kl_desk_snaps from public, anon, authenticated;

-- helpers
create or replace function public._desk_visible(p_user uuid, p_owner uuid, p_state text, p_expires timestamptz)
returns boolean language sql stable security definer set search_path = public as $f$
  -- THE one rule for seeing a desk: 24 hours, then nobody (not even its owner)
  select p_expires > now() and case when p_owner = p_user then p_state in ('live', 'hidden')
                                    else p_state = 'live' and not public._social_blocked(p_user, p_owner) end
$f$;

create or replace function public._desk_gate()
returns text language sql stable security definer set search_path = public as $f$
  -- looking: guests may. Posting and reacting ask for more.
  select case when auth.uid() is null then 'signed_out' when not public._social_on('social_desk', auth.uid()) then 'off' end
$f$;

create or replace function public._desk_today(p_user uuid)
returns int language sql stable security definer set search_path = public as $f$
  -- a deleted, removed or refused desk still counts
  select count(*)::int from public.kl_desk_snaps where owner = p_user
     and asked_at >= (public.algiers_today()::timestamp at time zone 'Africa/Algiers')
$f$;

create or replace function public._desk_file_out(p_snap uuid, p_reason text)
returns void language sql security definer set search_path = public as $f$
  insert into public.kl_media_deletes (file_key, reason)
  select file_key, p_reason from public.kl_desk_snaps where id = p_snap and state <> 'new' and file_key is not null
  on conflict (file_key) where done_at is null do nothing
$f$;

create or replace function public._desk_narrow(p_user uuid)
returns boolean language plpgsql stable security definer set search_path = public as $f$
-- true = this student sees only buddies + people they follow + their stream
declare v_scope text; v_min int; v_spec int;
begin
  select value #>> '{}' into v_scope from public.app_config where key = 'social.desk_scope';
  if v_scope = 'stream' then return true; end if;
  if v_scope is distinct from 'auto' then return false; end if;     -- all, missing or a typing mistake = everyone
  select case when jsonb_typeof(value) = 'number' then (value #>> '{}')::numeric::int end into v_min from public.app_config where key = 'social.desk_stream_min';
  select speciality_id into v_spec from public.profiles where id = p_user;
  return (select count(distinct d.owner) from public.kl_desk_snaps d join public.profiles p on p.id = d.owner
           where d.live_at > now() - interval '24 hours' and d.owner <> p_user and p.speciality_id = v_spec) >= coalesce(v_min, 20);
end
$f$;

-- student functions
create or replace function public.desk_begin(p_snap uuid, p_width int, p_height int, p_subject text default null)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- the upload id is p_snap itself. The same p_snap again = the same answer.
declare uid uuid := auth.uid(); e text := public._desk_gate(); d public.kl_desk_snaps;
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  if p_snap is null or p_width is null or p_height is null or p_width not between 1 and 1280 or p_height not between 1 and 1280
     or p_subject not in ('svt', 'physics', 'chemistry', 'maths', 'historyGeo', 'philosophy', 'english', 'arabic', 'french',
                          'islamic', 'tamazight', 'general') then
    return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  perform pg_advisory_xact_lock(hashtextextended('kl_desk:' || uid::text, 0));
  select * into d from public.kl_desk_snaps where id = p_snap;
  if d.id is not null then
    if d.owner <> uid or d.state not in ('new', 'claimed', 'stored') then return jsonb_build_object('ok', false, 'error', 'bad_id'); end if;
  else
    e := case when not public._terms_ok(uid) then 'terms' else public._public_problem(uid) end;
    if e is null and (public._desk_today(uid) >= 5
       or (select count(*) from public.kl_desk_snaps where owner = uid and created_at > now() - interval '24 hours') >= 20) then e := 'daily_limit'; end if;
    if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
    insert into public.kl_desk_snaps (id, owner, subject, file_key, width, height)
    values (p_snap, uid, p_subject, 'social/desk/' || uid || '/' || gen_random_uuid() || '.jpg', p_width, p_height) returning * into d;
  end if;
  return jsonb_build_object('ok', true, 'upload', d.id, 'done', d.state = 'stored');
end
$f$;

create or replace function public.desk_publish(p_snap uuid)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- asks for the check. Call it again to know the answer: check = pending | clean (visible for 24 hours) | blocked (nobody will see it)
declare uid uuid := auth.uid(); e text := public._desk_gate(); d public.kl_desk_snaps;
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  perform pg_advisory_xact_lock(hashtextextended('kl_desk:' || uid::text, 0));
  select * into d from public.kl_desk_snaps where id = p_snap and owner = uid for update;
  if d.id is null or d.state not in ('new', 'claimed', 'stored', 'pending', 'blocked', 'live') then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if d.state in ('new', 'claimed') then return jsonb_build_object('ok', false, 'error', 'pages_missing'); end if;
  if d.state = 'stored' then
    e := public._public_problem(uid);
    if e is null and public._desk_today(uid) >= 5 then e := 'daily_limit'; end if;
    if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
    update public.kl_desk_snaps set state = 'pending', asked_at = now() where id = p_snap returning * into d;
    insert into public.kl_photo_checks (id, item_kind, item_id, owner) values (p_snap, 'desk', p_snap, uid) on conflict (id) do nothing;
  end if;
  return jsonb_build_object('ok', true, 'check', case d.state when 'live' then 'clean' else d.state end, 'expires', d.expires_at,
    'left_today', greatest(5 - public._desk_today(uid), 0));
end
$f$;

create or replace function public.desk_delete(p_snap uuid)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare uid uuid := auth.uid(); v uuid;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  update public.kl_desk_snaps set state = 'deleted', ended_at = now()
   where id = p_snap and owner = uid and state in ('stored', 'pending', 'live', 'hidden') returning id into v;
  if v is null then
    return case when exists (select 1 from public.kl_desk_snaps where id = p_snap and owner = uid and state = 'deleted')
                then jsonb_build_object('ok', true) else jsonb_build_object('ok', false, 'error', 'not_found') end;
  end if;
  perform public._check_stop(p_snap);
  perform public._desk_file_out(p_snap, 'deleted');
  return jsonb_build_object('ok', true);
end
$f$;

create or replace function public.desk_stories()
returns jsonb language plpgsql stable security definer set search_path = public as $f$
-- The circles of Home: at most 60 students, buddies > people I follow > my stream > the others, newest first inside each.
-- "tier" goes with every student so the phone can put the ones already seen last inside each group (what I have seen stays on my
-- phone), and so a later ranker (the Brain's home_ranker) can order again without a new function.
declare uid uuid := auth.uid(); e text := public._desk_gate(); v_spec int; v_narrow boolean;
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  select speciality_id into v_spec from public.profiles where id = uid;
  v_narrow := public._desk_narrow(uid);
  return jsonb_build_object('ok', true,
    'can_post', not public._is_guest() and exists (select 1 from public.profiles where id = uid and nullif(username, '') is not null),
    'left_today', greatest(5 - public._desk_today(uid), 0),
    'pending', (select count(*) from public.kl_desk_snaps where owner = uid and state = 'pending'),
    'refused', (select count(*) from public.kl_desk_snaps where owner = uid and state = 'blocked' and asked_at > now() - interval '24 hours'),
    'mine', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'subject', d.subject, 'at', d.live_at, 'expires', d.expires_at, 'state', d.state,
        'heart', r.h, 'fire', r.f, 'courage', r.c) order by d.live_at)
      from public.kl_desk_snaps d,
           lateral (select count(*) filter (where x.reaction = 'heart') as h, count(*) filter (where x.reaction = 'fire') as f,
                           count(*) filter (where x.reaction = 'courage') as c from public.kl_reactions x where x.item_kind = 'desk' and x.item_id = d.id) r
     where d.owner = uid and public._desk_visible(uid, d.owner, d.state, d.expires_at)), '[]'::jsonb),
    'stories', coalesce((select jsonb_agg(jsonb_build_object('u', z.username, 'stream', public._notif_stream(z.owner), 'tier',
          (array['buddy', 'following', 'stream', 'other'])[z.t + 1], 'snaps', z.snaps) order by z.t, z.newest desc, z.username)
      from (select d.owner, p.username, x.t, max(d.live_at) as newest,
                   jsonb_agg(jsonb_build_object('id', d.id, 'subject', d.subject, 'at', d.live_at, 'expires', d.expires_at,
                     'my', (select q.reaction from public.kl_reactions q where q.item_kind = 'desk' and q.item_id = d.id and q.user_id = uid)) order by d.live_at) as snaps
              from public.kl_desk_snaps d join public.profiles p on p.id = d.owner,
                   lateral (select case
                      when exists (select 1 from public.kl_buddy_pairs b where b.ended_at is null and b.user_a = least(uid, d.owner) and b.user_b = greatest(uid, d.owner)) then 0
                      when exists (select 1 from public.kl_follows f where f.follower = uid and f.followee = d.owner and f.ended_at is null) then 1
                      when p.speciality_id = v_spec then 2 else 3 end as t) x
             where d.state = 'live' and d.expires_at > now() and d.owner <> uid and nullif(p.username, '') is not null
               and (not v_narrow or x.t < 3) and not public._social_blocked(uid, d.owner)
             group by d.owner, p.username, x.t order by x.t, max(d.live_at) desc, p.username limit 60) z), '[]'::jsonb));
end
$f$;

-- the functions of 204, now also for the desk (notes: same as before)
create or replace function public._check_key(p_kind text, p_id uuid)
returns text language sql stable security definer set search_path = public as $f$
  -- the file of a photo that waits for its check
  select file_key from public.kl_note_pages where p_kind = 'note' and id = p_id and state = 'stored'
  union all
  select file_key from public.kl_desk_snaps where p_kind = 'desk' and id = p_id and state = 'pending'
$f$;

create or replace function public._item_checked(p_kind text, p_item uuid)
returns void language plpgsql security definer set search_path = public as $f$
-- THE one place where a note or a desk becomes visible: clean answers only, no removed photo, the student is not paused.
declare n public.kl_notes; v_bad int; d public.kl_desk_snaps; c text;
begin
  if p_kind = 'desk' then
    select * into d from public.kl_desk_snaps where id = p_item for update;
    if d.id is null or d.state <> 'pending' then return; end if;
    select state into c from public.kl_photo_checks where id = p_item;
    if c = 'blocked' or exists (select 1 from public.kl_media_bans where sha256 = d.sha256)
       or (c = 'clean' and exists (select 1 from public.kl_social_standing where user_id = d.owner and paused_until > now())) then
      update public.kl_desk_snaps set state = 'blocked', ended_at = now() where id = p_item;
      perform public._check_stop(p_item);
      perform public._desk_file_out(p_item, 'deleted');
    elsif c = 'clean' then
      update public.kl_desk_snaps set state = 'live', checked = true, live_at = now(), expires_at = now() + interval '24 hours' where id = p_item;
    end if;
    return;
  end if;
  if p_kind <> 'note' then return; end if;
  select * into n from public.kl_notes where id = p_item for update;
  if n.id is null or n.state <> 'live' or not n.wants_public or n.check_state <> 'pending' then return; end if;
  select min(g.position) into v_bad from public.kl_note_pages g left join public.kl_photo_checks c on c.id = g.id
   where g.note_id = p_item and (c.state = 'blocked' or exists (select 1 from public.kl_media_bans b where b.sha256 = g.sha256));
  if v_bad is not null then
    update public.kl_notes set check_state = 'blocked', bad_page = v_bad, wants_public = false where id = p_item;
    perform public._check_stop(p_item);
  elsif (select count(*) from public.kl_note_pages g join public.kl_photo_checks c on c.id = g.id
          where g.note_id = p_item and g.state = 'stored' and c.state = 'clean') = n.pages then
    if exists (select 1 from public.kl_social_standing where user_id = n.owner and paused_until > now()) then
      update public.kl_notes set check_state = 'none', wants_public = false where id = p_item;
    else
      update public.kl_notes set check_state = 'clean', is_public = true where id = p_item;
    end if;
  end if;
end
$f$;
create or replace function public._profile_open(p_me uuid, p_user uuid)
returns boolean language sql stable security definer set search_path = public as $f$
  -- a page exists only for a student who shares something public now. So names cannot be searched one by one.
  select p_user is not null and not public._social_blocked(p_me, p_user)
     and (p_user = p_me or exists (select 1 from public.kl_notes n where n.owner = p_user and n.is_public and n.state = 'live')
          or (public._social_on('social_desk', p_me)
              and exists (select 1 from public.kl_desk_snaps d where d.owner = p_user and d.state = 'live' and d.expires_at > now())))
$f$;

create or replace function public._item_owner(p_me uuid, p_kind text, p_item uuid)
returns uuid language sql stable security definer set search_path = public as $f$
  -- the owner of an item this student may see now, else null
  select n.owner from public.kl_notes n where p_kind = 'note' and n.id = p_item and public._note_visible(p_me, n.owner, n.is_public, n.state)
  union all
  select d.owner from public.kl_desk_snaps d where p_kind = 'desk' and d.id = p_item and public._desk_visible(p_me, d.owner, d.state, d.expires_at)
$f$;

create or replace function public._item_hide(p_kind text, p_item uuid)
returns boolean language plpgsql security definer set search_path = public as $f$
declare v uuid;
begin
  if p_kind = 'note' then update public.kl_notes set state = 'hidden' where id = p_item and state = 'live' returning id into v;
  elsif p_kind = 'desk' then update public.kl_desk_snaps set state = 'hidden' where id = p_item and state = 'live' returning id into v; end if;
  return v is not null;
end
$f$;

create or replace function public._report_items()
returns table (item_kind text, item_id uuid, owner uuid, subject text, pages int, state text, at timestamptz)
language sql stable security definer set search_path = public as $f$
  -- only PUBLIC items that somebody reported and nobody has decided yet. A desk stays here after its 24 hours: the founder decides.
  select 'note', n.id, n.owner, n.subject, n.pages::int, n.state, n.published_at from public.kl_notes n
   where n.is_public and n.state in ('live', 'hidden')
     and exists (select 1 from public.kl_reports r where r.item_kind = 'note' and r.item_id = n.id and r.resolved_at is null)
  union all
  select 'desk', d.id, d.owner, d.subject, 1, d.state, d.live_at from public.kl_desk_snaps d
   where d.state in ('live', 'hidden')
     and exists (select 1 from public.kl_reports r where r.item_kind = 'desk' and r.item_id = d.id and r.resolved_at is null)
$f$;

create or replace function public._item_remove(p_kind text, p_item uuid)
returns void language plpgsql security definer set search_path = public as $f$
begin
  if p_kind = 'note' then
    update public.kl_notes set state = 'removed', ended_at = now() where id = p_item;
    insert into public.kl_media_bans (sha256) select distinct sha256 from public.kl_note_pages where note_id = p_item and sha256 is not null
    on conflict (sha256) do nothing;
    perform public._note_files_out(p_item, 'removed');
  elsif p_kind = 'desk' then
    update public.kl_desk_snaps set state = 'removed', ended_at = now() where id = p_item;
    insert into public.kl_media_bans (sha256) select sha256 from public.kl_desk_snaps where id = p_item and sha256 is not null
    on conflict (sha256) do nothing;
    perform public._desk_file_out(p_item, 'removed');
  end if;
end
$f$;

create or replace function public._item_restore(p_kind text, p_item uuid)
returns void language sql security definer set search_path = public as $f$
  update public.kl_notes set state = 'live' where p_kind = 'note' and id = p_item and state = 'hidden';
  update public.kl_desk_snaps set state = 'live' where p_kind = 'desk' and id = p_item and state = 'hidden'
$f$;

create or replace function public.media_claim(p_user uuid, p_page uuid, p_sha256 text, p_bytes int)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- before the file is written: the page is mine, not stored yet, not a removed photo. Answers the file key (Worker only).
declare g public.kl_note_pages; n public.kl_notes; d public.kl_desk_snaps;
begin
  if coalesce(p_sha256, '') !~ '^[0-9a-f]{64}$' or coalesce(p_bytes, 0) not between 1 and 700000 then
    return jsonb_build_object('ok', false, 'error', case when public._social_on('social_notes', p_user) or public._social_on('social_desk', p_user)
                                                         then 'bad_input' else 'off' end); end if;
  select * into d from public.kl_desk_snaps where id = p_page for update;
  if d.id is not null then
    if not public._social_on('social_desk', p_user) then return jsonb_build_object('ok', false, 'error', 'off'); end if;
    if d.owner <> p_user or d.state not in ('new', 'claimed', 'stored') or d.created_at < now() - interval '1 day' then
      return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
    if d.state = 'stored' then return jsonb_build_object('ok', false, 'error', 'used', 'same', d.sha256 = p_sha256); end if;
    if exists (select 1 from public.kl_media_bans where sha256 = p_sha256) then return jsonb_build_object('ok', false, 'error', 'refused'); end if;
    if d.state = 'claimed' then      -- a second try gets a new file (see 204)
      insert into public.kl_media_deletes (file_key, reason) values (d.file_key, 'draft') on conflict (file_key) where done_at is null do nothing;
      d.file_key := 'social/desk/' || p_user || '/' || gen_random_uuid() || '.jpg';
    end if;
    update public.kl_desk_snaps set state = 'claimed', file_key = d.file_key, sha256 = p_sha256, bytes = p_bytes where id = p_page;
    return jsonb_build_object('ok', true, 'key', d.file_key);
  end if;
  if not public._social_on('social_notes', p_user) then return jsonb_build_object('ok', false, 'error', 'off'); end if;
  select * into g from public.kl_note_pages where id = p_page for update;
  select * into n from public.kl_notes where id = g.note_id;
  if n.id is null or n.owner <> p_user or n.state <> 'draft' or n.created_at < now() - interval '2 days' then
    return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if g.state = 'stored' then return jsonb_build_object('ok', false, 'error', 'used', 'same', g.sha256 = p_sha256); end if;
  if exists (select 1 from public.kl_media_bans where sha256 = p_sha256) then return jsonb_build_object('ok', false, 'error', 'refused'); end if;
  if g.state = 'claimed' then      -- a second try gets a NEW file: a slow first upload can never replace a photo that was checked
    insert into public.kl_media_deletes (file_key, reason) values (g.file_key, 'draft') on conflict (file_key) where done_at is null do nothing;
    g.file_key := 'social/notes/' || p_user || '/' || gen_random_uuid() || '.jpg';
  end if;
  update public.kl_note_pages set state = 'claimed', file_key = g.file_key, sha256 = p_sha256, bytes = p_bytes, claimed_at = now() where id = p_page;
  return jsonb_build_object('ok', true, 'key', g.file_key);
end
$f$;

create or replace function public.media_stored(p_user uuid, p_page uuid, p_sha256 text)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare v uuid;
begin
  update public.kl_note_pages g set state = 'stored' from public.kl_notes n
   where g.id = p_page and n.id = g.note_id and n.owner = p_user and g.state = 'claimed' and g.sha256 = p_sha256 returning g.id into v;
  if v is null then
    update public.kl_desk_snaps set state = 'stored' where id = p_page and owner = p_user and state = 'claimed' and sha256 = p_sha256 returning id into v;
  end if;
  return jsonb_build_object('ok', v is not null);
end
$f$;

create or replace function public.media_read(p_user uuid, p_items jsonb)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
-- p_items = [{"k": "note" or "desk", "id": uuid, "p": 1}, ...] at most 20. Answers the file keys in the same order, null = not allowed.
declare a jsonb := '[]'::jsonb; x jsonb; v text; adm boolean;
begin
  if p_user is null or jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) > 20 then return a; end if;
  select coalesce(p.is_admin, false) into adm from public.profiles p where p.id = p_user;
  for x in select e from jsonb_array_elements(p_items) e loop
    v := null;
    if x ->> 'k' = 'note' and x ->> 'id' ~ '^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$' and x ->> 'p' ~ '^([1-9]|10)$' then
      select g.file_key into v from public.kl_notes n join public.kl_note_pages g on g.note_id = n.id and g.position = (x ->> 'p')::int
       where n.id = (x ->> 'id')::uuid and g.state = 'stored'
         and ((public._social_on('social_notes', p_user) and public._note_visible(p_user, n.owner, n.is_public, n.state))
              or (adm and exists (select 1 from public._report_items() i where i.item_kind = 'note' and i.item_id = n.id)));
    elsif x ->> 'k' = 'desk' and x ->> 'id' ~ '^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$' and x ->> 'p' = '1' then
      select d.file_key into v from public.kl_desk_snaps d
       where d.id = (x ->> 'id')::uuid
         and ((public._social_on('social_desk', p_user) and public._desk_visible(p_user, d.owner, d.state, d.expires_at))
              or (adm and exists (select 1 from public._report_items() i where i.item_kind = 'desk' and i.item_id = d.id)));
    end if;
    a := a || jsonb_build_array(v);
  end loop;
  return a;
end
$f$;

create or replace function public.media_delete_due(p_limit int default 200)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- the files to delete in Cloudflare. Two switches, both OFF until the founder says yes in writing:
--   social_file_delete = photos of deleted notes / desks / accounts;  desk_expiry = photos of desks older than 24 hours.
declare r record; v_files boolean; v_exp boolean;
begin
  v_files := coalesce((select value = 'true'::jsonb from public.app_config where key = 'social_file_delete'), false);
  v_exp := coalesce((select value = 'true'::jsonb from public.app_config where key = 'desk_expiry'), false);
  if not v_files and not v_exp then return jsonb_build_object('on', false, 'files', '[]'::jsonb); end if;
  if v_files then
    for r in update public.kl_notes set state = 'deleted', ended_at = now()          -- posts never finished, after 3 days
              where state = 'draft' and created_at < now() - interval '3 days' returning id loop
      perform public._note_files_out(r.id, 'draft');
    end loop;
    for r in update public.kl_desk_snaps set state = 'deleted', ended_at = now()
              where state in ('claimed', 'stored') and created_at < now() - interval '3 days' returning id loop
      perform public._desk_file_out(r.id, 'draft');
    end loop;
  end if;
  if v_exp then
    -- a reported desk waits for the founder's decision
    for r in update public.kl_desk_snaps d set state = 'expired', ended_at = now()
              where d.state = 'live' and d.expires_at < now()
                and not exists (select 1 from public.kl_reports q where q.item_kind = 'desk' and q.item_id = d.id and q.resolved_at is null) returning d.id loop
      perform public._desk_file_out(r.id, 'expired');
    end loop;
  end if;
  return jsonb_build_object('on', true, 'files', coalesce((select jsonb_agg(jsonb_build_object('id', z.id, 'key', z.file_key)) from
    (select id, file_key from public.kl_media_deletes where done_at is null and (case when reason = 'expired' then v_exp else v_files end)
      order by id limit least(greatest(coalesce(p_limit, 200), 1), 400)) z), '[]'::jsonb));
end
$f$;

create or replace function public._desk_gone() returns trigger
language plpgsql security definer set search_path = public as $f$
-- account deleted: its desks go with it (cascade); the photo files must go too
begin
  if old.state <> 'new' and old.file_key is not null then
    insert into public.kl_media_deletes (file_key, reason) values (old.file_key, 'account')
    on conflict (file_key) where done_at is null do nothing;
  end if;
  return old;
end
$f$;
create or replace trigger trg_desk_gone after delete on public.kl_desk_snaps for each row execute function public._desk_gone();

-- rights
do $g$
declare f text;
begin
  foreach f in array array['_desk_visible(uuid, uuid, text, timestamptz)', '_desk_gate()', '_desk_today(uuid)', '_desk_file_out(uuid, text)',
      '_desk_narrow(uuid)', '_desk_gone()', '_profile_open(uuid, uuid)', '_item_owner(uuid, text, uuid)', '_item_hide(text, uuid)', '_report_items()',
      '_item_remove(text, uuid)', '_item_restore(text, uuid)', '_check_key(text, uuid)', '_item_checked(text, uuid)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon, authenticated';
  end loop;
  foreach f in array array['desk_begin(uuid, int, int, text)', 'desk_publish(uuid)', 'desk_delete(uuid)', 'desk_stories()'] loop
    execute 'revoke all on function public.' || f || ' from public, anon';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
  foreach f in array array['media_claim(uuid, uuid, text, int)', 'media_stored(uuid, uuid, text)', 'media_read(uuid, jsonb)', 'media_delete_due(int)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon, authenticated';
    execute 'grant execute on function public.' || f || ' to service_role';
  end loop;
end $g$;

commit;

select
  (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('desk_begin', 'desk_publish', 'desk_delete', 'desk_stories')
     and has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute')) as student_functions,
  (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('media_claim', 'media_stored', 'media_read', 'media_delete_due')
     and position('kl_desk_snaps' in p.prosrc) > 0 and not has_function_privilege('authenticated', p.oid, 'execute')) as server_functions,
  (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('_check_key', '_item_checked')
     and position('kl_desk_snaps' in p.prosrc) > 0 and not has_function_privilege('authenticated', p.oid, 'execute')) as checks,
  (select value from public.app_config where key = 'social.desk_scope') as scope,
  (select value = 'false'::jsonb from public.app_config where key = 'desk_expiry') as expiry_off,
  (select c.relrowsecurity and not has_table_privilege('authenticated', c.oid, 'select') from pg_class c where c.oid = 'public.kl_desk_snaps'::regclass) as ready;
