-- 204_NOTES.sql  (Social Phase 2: Study Notes 1-10 pages, Following, reactions, reports; HANDOVER_SOCIAL.md)
-- Run AFTER 200 and 202.
--
-- What it does (only NEW things; no DROP, no row deleted, no function that is live today changed):
--   1) app_config: social.terms_version = 1; social_file_delete = false (nothing is ever deleted from Cloudflare until the founder says so in writing).
--   2) New tables (RLS on, no policy: students reach them only through functions): kl_notes, kl_note_pages, kl_follows,
--      kl_reactions, kl_reports, kl_social_standing, kl_media_bans, kl_media_deletes, kl_social_alerts, kl_social_terms (who accepted
--      which version of the rules, and when), kl_photo_checks (photos to check before others see them), kl_photo_check_days (AI use per day).
--   3) Student functions: note_begin, note_publish, note_set_public, note_delete, feed_notes, notes_home, notes_folders,
--      notes_folder, note_open, profile_public, follow_user, react_item, report_item, block_user, social_terms, social_terms_accept.
--      They never answer an id of a student or a file key, only usernames (public nicknames) and note ids.
--   4) Admin functions (is_admin() only): admin_reports_list, admin_report_resolve.
--   5) Server functions (service_role only, for the kl-media and kl-push Workers): media_claim, media_stored, media_read,
--      media_delete_due, media_deleted, media_check_claim, media_check_done, media_check_report, social_alerts_due, social_alert_done.
--   6) social_due (made by 202, not used by any app yet) also gives the note reactions and the new followers.
--   7) Two new triggers: a block ends the follows both ways; a deleted account puts its photo files in the delete list.
-- PHOTO CHECK (founder, 25 Dec 2026): a note is private until kl-media has checked EVERY page (nudity, face, personal information).
--      note_publish / note_set_public only ask; the note stays private with check_state = 'pending'. Only _item_checked, called with the
--      answers of the Worker, makes it public. A table rule refuses is_public without check_state = 'clean', whatever a function does.
--      One bad or unsure page = 'blocked' (stays private, the student sees which page). No answer from the AI = still pending, tried
--      again later (5, 10, 20 ... 160 minutes). The daily AI use is counted here: over social.ai_day_limit (9000 of the 10000 free
--      neurons) nothing is asked until the next UTC day. Private notes are never checked.
-- Limits in the database: 1-10 pages, 200 notes per student, 10 public notes a day, public only for accounts of 3 days or
-- more with a username (no guest), 3 reports = hidden, 2 removed by the admin = public posting paused 14 days, a removed
-- photo (SHA-256) is refused for everyone.
-- No first photo without the accepted rules: note_begin (private too), "make public" and desk_begin (206) answer "terms" until the student
-- accepted the current version. Raising social.terms_version asks everyone again before the next photo.
-- Photo files: the EXISTING private bucket kl-live-private, only under social/notes/ and social/desk/ (rules on the columns; the Worker
-- kl-media checks it again). The same bucket holds the Night Battle answers under live/.
-- A private note is readable by its owner only. No exception, not even the admin.
-- STOPS (changes nothing) if something it needs is missing. Safe to run twice.
-- Test: 205_TEST_NOTES.sql. Rollback: 204_ROLLBACK_NOTES.sql (only if the advisor asks).
-- Expected result (last select): tables = 12 | student_functions = 16 | admin_functions = 2 | server_functions = 10 |
--                                file_delete_off = true | ready = true

begin;
set local lock_timeout = '5s';

do $chk$
declare c record;
begin
  for c in select * from (values
      ('profiles', 'username'), ('profiles', 'is_admin'), ('profiles', 'created_at'), ('blocked_users', 'blocker_id'),
      ('study_stats', 'current_streak'), ('study_stats', 'last_active_date'), ('learn_lesson_progress', 'lesson_id'),
      ('kl_social_prefs', 'note_reactions'), ('kl_buddy_pairs', 'user_a'), ('app_config', 'value')) v(t, col) loop
    if not exists (select 1 from information_schema.columns x
                    where x.table_schema = 'public' and x.table_name = c.t and x.column_name = c.col) then
      raise exception 'STOP: %.% is missing (did 200 and 202 run?), send this line to Claude. Nothing changed.', c.t, c.col;
    end if;
  end loop;
  if to_regprocedure('public._social_gate(text)') is null or to_regprocedure('public._social_blocked(uuid, uuid)') is null
     or to_regprocedure('public._social_due_buddy(timestamptz)') is null or to_regprocedure('public.is_admin()') is null
     or to_regprocedure('public._social_send(uuid, text, text, timestamptz, text, jsonb)') is null then
    raise exception 'STOP: run 200 and 202 first. Nothing changed.';
  end if;
end $chk$;

insert into public.app_config (key, value) values ('social_file_delete', 'false'::jsonb), ('social.terms_version', '1'::jsonb),
  ('social.ai_day_limit', '9000'::jsonb), ('social.ai_check_cost', '10'::jsonb)   -- neurons a day; neurons set aside before each check
on conflict (key) do nothing;

-- 2) tables
create table if not exists public.kl_notes (
  id           uuid primary key,                      -- made by the phone (a retry never makes a second note)
  owner        uuid not null references public.profiles(id) on delete cascade,
  subject      text not null check (subject in ('svt', 'physics', 'chemistry', 'maths', 'historyGeo', 'philosophy', 'english',
                 'arabic', 'french', 'islamic', 'tamazight', 'general')),
  chapter      text check (length(chapter) between 1 and 80),   -- picked from the app's own chapters, never typed
  chapter_no   smallint check (chapter_no between 1 and 99),
  wants_public boolean not null,                      -- the choice of the student; no default on purpose
  is_public    boolean not null default false,        -- others can see it: only after a clean check
  check_state  text not null default 'none' check (check_state in ('none', 'pending', 'clean', 'blocked')),
  bad_page     smallint,                              -- blocked: the first page that did not pass
  pages        smallint not null check (pages between 1 and 10),
  state        text not null default 'draft' check (state in ('draft', 'live', 'hidden', 'removed', 'deleted')),
  created_at   timestamptz not null default now(),
  published_at timestamptz,                           -- when it was finished (private or public)
  public_at    timestamptz,                           -- first time the student asked for public (the 10 a day count)
  ended_at     timestamptz,
  constraint kl_notes_public_is_checked check (not is_public or check_state = 'clean')
);
create index if not exists kl_notes_owner on public.kl_notes (owner, state);
create index if not exists kl_notes_feed on public.kl_notes (published_at desc) where state = 'live' and is_public;

create table if not exists public.kl_note_pages (
  id         uuid primary key default gen_random_uuid(),        -- also the upload id: works once
  note_id    uuid not null references public.kl_notes(id) on delete cascade,
  position   smallint not null check (position between 1 and 10),
  file_key   text not null unique check (file_key ~ '^social/notes/[0-9a-f-]{36}/[0-9a-f-]{36}\.jpg$'),
  width      smallint not null check (width between 1 and 1280),
  height     smallint not null check (height between 1 and 1280),
  state      text not null default 'new' check (state in ('new', 'claimed', 'stored')),
  sha256     text check (sha256 ~ '^[0-9a-f]{64}$'),
  bytes      int check (bytes between 1 and 700000),
  claimed_at timestamptz,
  unique (note_id, position)
);

create table if not exists public.kl_follows (
  follower    uuid not null references public.profiles(id) on delete cascade,
  followee    uuid not null references public.profiles(id) on delete cascade,
  since       timestamptz not null default now(),
  ended_at    timestamptz,                            -- unfollow = ended, the row stays
  notified_at timestamptz,
  primary key (follower, followee),
  check (follower <> followee)
);
create index if not exists kl_follows_followee on public.kl_follows (followee) where ended_at is null;

create table if not exists public.kl_reactions (
  item_kind   text not null check (item_kind in ('note', 'desk')),
  item_id     uuid not null,
  user_id     uuid not null references public.profiles(id) on delete cascade,
  owner       uuid not null references public.profiles(id) on delete cascade,
  reaction    text check (reaction in ('heart', 'fire', 'courage')),   -- null = taken back, the row stays
  created_at  timestamptz not null default now(),
  notified_at timestamptz,
  primary key (item_kind, item_id, user_id)
);
create index if not exists kl_reactions_new on public.kl_reactions (item_kind, owner) where notified_at is null and reaction is not null;

create table if not exists public.kl_reports (
  id          bigint generated always as identity primary key,
  item_kind   text not null check (item_kind in ('note', 'desk')),
  item_id     uuid not null,
  reporter    uuid not null references public.profiles(id) on delete cascade,
  reason      text not null check (reason in ('face', 'name', 'school', 'insult', 'shocking', 'other')),
  created_at  timestamptz not null default now(),
  resolved_at timestamptz,
  unique (item_kind, item_id, reporter)
);

create table if not exists public.kl_social_standing (
  user_id      uuid primary key references public.profiles(id) on delete cascade,
  removed      smallint not null default 0,           -- removed by the admin since the last pause
  removed_all  smallint not null default 0,
  paused_until timestamptz
);

create table if not exists public.kl_media_bans (      -- no student in it: only the fingerprint of a removed photo
  sha256 text primary key check (sha256 ~ '^[0-9a-f]{64}$'), at timestamptz not null default now());

create table if not exists public.kl_media_deletes (
  id        bigint generated always as identity primary key,
  file_key  text not null check (file_key = 'done' or file_key ~ '^social/(notes|desk)/[0-9a-f-]{36}/[0-9a-f-]{36}\.jpg$'),   -- 'done' = the file is gone
  reason    text not null check (reason in ('deleted', 'removed', 'draft', 'account', 'expired')),
  queued_at timestamptz not null default now(),
  done_at   timestamptz
);
create unique index if not exists kl_media_deletes_open on public.kl_media_deletes (file_key) where done_at is null;

create table if not exists public.kl_social_alerts (   -- "a photo was hidden" / "a student was reported" (208): Telegram text to the founder
  id        bigint generated always as identity primary key,
  item_kind text not null check (item_kind in ('note', 'desk', 'user')),
  item_id   uuid not null,
  reports   smallint not null,
  at        timestamptz not null default now(),
  tries     smallint not null default 0,
  sent_at   timestamptz
);

create table if not exists public.kl_social_terms (    -- one row per student and version of the rules: proof of the yes
  user_id     uuid not null references public.profiles(id) on delete cascade,
  version     int not null check (version between 1 and 1000),
  accepted_at timestamptz not null default now(),
  primary key (user_id, version)
);

create table if not exists public.kl_photo_checks (    -- one row per photo that should become visible to others; the answer is kept
  id         uuid primary key,                        -- the page of a note (or the desk, 206)
  item_kind  text not null check (item_kind in ('note', 'desk')),
  item_id    uuid not null,
  owner      uuid not null references public.profiles(id) on delete cascade,
  state      text not null default 'waiting' check (state in ('waiting', 'clean', 'blocked', 'stopped')),
  why        text[],                                  -- nudity, face, personal_info, unsure
  tries      smallint not null default 0,
  next_at    timestamptz not null default now(),
  day        date,                                    -- the UTC day its neurons were set aside in
  reserved   numeric not null default 0,
  created_at timestamptz not null default now(),
  checked_at timestamptz
);
create index if not exists kl_photo_checks_next on public.kl_photo_checks (next_at) where state = 'waiting';
create index if not exists kl_photo_checks_item on public.kl_photo_checks (item_id);

create table if not exists public.kl_photo_check_days ( -- Workers AI: 10,000 free neurons a day for the whole Cloudflare account, reset 00:00 UTC
  day     date primary key,
  neurons numeric not null default 0,
  calls   int not null default 0,
  clean   int not null default 0,
  blocked int not null default 0,
  errors  int not null default 0,
  stopped boolean not null default false              -- Cloudflare said "daily allocation used": nothing more today
);

do $rls$
declare t text;
begin
  foreach t in array array['kl_notes', 'kl_note_pages', 'kl_follows', 'kl_reactions', 'kl_reports', 'kl_social_standing',
                           'kl_media_bans', 'kl_media_deletes', 'kl_social_alerts', 'kl_social_terms', 'kl_photo_checks', 'kl_photo_check_days'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
  end loop;
end $rls$;

-- 3) helpers (nobody can call them directly)
create or replace function public._note_visible(p_user uuid, p_owner uuid, p_public boolean, p_state text)
returns boolean language sql stable security definer set search_path = public as $f$
  -- THE one rule for reading a note. Private = owner only.
  select case when p_owner = p_user then p_state in ('live', 'hidden')
              else p_public and p_state = 'live' and not public._social_blocked(p_user, p_owner) end
$f$;

create or replace function public._public_problem(p_user uuid)
returns text language sql stable security definer set search_path = public as $f$
  -- null = this student may post something public now
  select case when public._is_guest() then 'guest'
              when nullif(p.username, '') is null then 'no_username'
              when p.created_at > now() - interval '3 days' then 'new_account'
              when exists (select 1 from public.kl_social_standing s where s.user_id = p_user and s.paused_until > now()) then 'paused' end
    from public.profiles p where p.id = p_user
$f$;

create or replace function public._terms_version()
returns int language sql stable security definer set search_path = public as $f$
  select coalesce((select case when jsonb_typeof(value) = 'number' then (value #>> '{}')::numeric::int end
                     from public.app_config where key = 'social.terms_version'), 1)
$f$;

create or replace function public._terms_ok(p_user uuid)
returns boolean language sql stable security definer set search_path = public as $f$
  select exists (select 1 from public.kl_social_terms where user_id = p_user and version >= public._terms_version())
$f$;

create or replace function public.social_terms()
returns jsonb language plpgsql stable security definer set search_path = public as $f$
declare uid uuid := auth.uid();
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if not (public._social_on('social_notes', uid) or public._social_on('social_desk', uid)) then return jsonb_build_object('ok', false, 'error', 'off'); end if;
  return jsonb_build_object('ok', true, 'version', public._terms_version(), 'accepted', public._terms_ok(uid));
end
$f$;

create or replace function public.social_terms_accept(p_version int)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- only the current version: a page opened before a change cannot say yes to the new rules
declare uid uuid := auth.uid();
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if not (public._social_on('social_notes', uid) or public._social_on('social_desk', uid)) then return jsonb_build_object('ok', false, 'error', 'off'); end if;
  if p_version is distinct from public._terms_version() then return jsonb_build_object('ok', false, 'error', 'old_version'); end if;
  insert into public.kl_social_terms (user_id, version) values (uid, p_version) on conflict (user_id, version) do nothing;
  return jsonb_build_object('ok', true, 'version', p_version, 'accepted', true);
end
$f$;

create or replace function public._note_public_today(p_user uuid)
returns int language sql stable security definer set search_path = public as $f$
  select count(*)::int from public.kl_notes where owner = p_user
     and public_at >= (public.algiers_today()::timestamp at time zone 'Africa/Algiers')
$f$;

create or replace function public._note_gate()
returns text language sql stable security definer set search_path = public as $f$
  -- reading and private notes: guests may
  select case when auth.uid() is null then 'signed_out' when not public._social_on('social_notes', auth.uid()) then 'off' end
$f$;

create or replace function public._social_uid(p_name text)
returns uuid language sql stable security definer set search_path = public as $f$
  select id from public.profiles where lower(username) = lower(trim(p_name)) limit 1
$f$;

create or replace function public._profile_open(p_me uuid, p_user uuid)
returns boolean language sql stable security definer set search_path = public as $f$
  -- a page exists only for a student who shares something public now. So names cannot be searched one by one.
  select p_user is not null and not public._social_blocked(p_me, p_user)
     and (p_user = p_me or exists (select 1 from public.kl_notes n where n.owner = p_user and n.is_public and n.state = 'live'))
$f$;

create or replace function public._note_card(n public.kl_notes, p_me uuid)
returns jsonb language sql stable security definer set search_path = public as $f$
  select jsonb_build_object('id', n.id, 'u', p.username, 'stream', public._notif_stream(n.owner), 'subject', n.subject,
    'chapter', n.chapter, 'chapter_no', n.chapter_no, 'pages', n.pages, 'at', n.published_at, 'public', n.is_public,
    'state', n.state, 'mine', n.owner = p_me, 'check', case when n.owner = p_me then n.check_state end,
    'bad_page', case when n.owner = p_me and n.check_state = 'blocked' then n.bad_page end,
    'following', exists (select 1 from public.kl_follows f where f.follower = p_me and f.followee = n.owner and f.ended_at is null),
    'sizes', (select jsonb_agg(jsonb_build_array(g.width, g.height) order by g.position) from public.kl_note_pages g where g.note_id = n.id),
    'heart', r.h, 'fire', r.f, 'courage', r.c, 'my', r.my)
    from public.profiles p,
         lateral (select count(*) filter (where x.reaction = 'heart') as h, count(*) filter (where x.reaction = 'fire') as f,
                         count(*) filter (where x.reaction = 'courage') as c, max(x.reaction) filter (where x.user_id = p_me) as my
                    from public.kl_reactions x where x.item_kind = 'note' and x.item_id = n.id) r
   where p.id = n.owner
$f$;

create or replace function public._note_files_out(p_note uuid, p_reason text)
returns void language sql security definer set search_path = public as $f$
  -- puts the files in the delete list. The Worker empties the list only when social_file_delete is true.
  insert into public.kl_media_deletes (file_key, reason)
  select file_key, p_reason from public.kl_note_pages where note_id = p_note and state <> 'new'
  on conflict (file_key) where done_at is null do nothing
$f$;

create or replace function public._check_key(p_kind text, p_id uuid)
returns text language sql stable security definer set search_path = public as $f$
  -- the file of a photo that waits for its check (206 adds the desk)
  select file_key from public.kl_note_pages where p_kind = 'note' and id = p_id and state = 'stored'
$f$;

create or replace function public._check_stop(p_item uuid)
returns void language sql security definer set search_path = public as $f$
  -- the student changed their mind: do not spend AI on it
  update public.kl_photo_checks set state = 'stopped' where item_id = p_item and state = 'waiting'
$f$;

create or replace function public._item_checked(p_kind text, p_item uuid)
returns void language plpgsql security definer set search_path = public as $f$
-- THE one place where a note becomes public: every page has a clean answer, no page is a removed photo, the student is not paused.
declare n public.kl_notes; v_bad int;
begin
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

create or replace function public._note_check_start(p_note uuid)
returns void language plpgsql security definer set search_path = public as $f$
-- asks for the check of every page; pages that already have an answer keep it (the photo of a page never changes)
begin
  insert into public.kl_photo_checks (id, item_kind, item_id, owner)
  select g.id, 'note', n.id, n.owner from public.kl_notes n join public.kl_note_pages g on g.note_id = n.id where n.id = p_note
  on conflict (id) do update set state = 'waiting', next_at = now() where kl_photo_checks.state = 'stopped';
  update public.kl_notes set wants_public = true, check_state = 'pending', public_at = coalesce(public_at, now()) where id = p_note;
  perform public._item_checked('note', p_note);
end
$f$;

create or replace function public._note_answer(p_note uuid)
returns jsonb language sql stable security definer set search_path = public as $f$
  select jsonb_build_object('ok', true, 'public', is_public, 'check', check_state, 'page', case when check_state = 'blocked' then bad_page end)
    from public.kl_notes where id = p_note
$f$;

-- 4) student functions
create or replace function public.note_begin(p_note uuid, p_subject text, p_public boolean, p_pages jsonb,
  p_chapter text default null, p_chapter_no int default null)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- p_pages = [[width, height], ...] in order. Answers one upload id per page. The same p_note again = the same answer.
-- p_public = the wish of the student: nobody sees the note before the check of the photos.
declare uid uuid := auth.uid(); e text := public._note_gate(); n public.kl_notes; c int; v_ch text := nullif(trim(p_chapter), ''); i int;
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  if p_note is null or p_public is null or p_subject is null or jsonb_typeof(p_pages) is distinct from 'array' then
    return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  c := jsonb_array_length(p_pages);
  if c < 1 or c > 10 then return jsonb_build_object('ok', false, 'error', 'bad_pages'); end if;
  if p_subject not in ('svt', 'physics', 'chemistry', 'maths', 'historyGeo', 'philosophy', 'english', 'arabic', 'french',
                       'islamic', 'tamazight', 'general')
     or length(v_ch) > 80 or v_ch ~ '[0-9]{5}|@|https?:|www\.' or p_chapter_no not between 1 and 99
     or exists (select 1 from jsonb_array_elements(p_pages) x
                 where not coalesce(jsonb_typeof(x) = 'array' and jsonb_array_length(x) = 2
                        and jsonb_typeof(x -> 0) = 'number' and jsonb_typeof(x -> 1) = 'number'
                        and (x ->> 0)::numeric between 1 and 1280 and (x ->> 1)::numeric between 1 and 1280, false)) then
    return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  perform pg_advisory_xact_lock(hashtextextended('kl_note:' || uid::text, 0));
  select * into n from public.kl_notes where id = p_note;
  if n.id is not null then
    if n.owner <> uid or n.state <> 'draft' or n.pages <> c then return jsonb_build_object('ok', false, 'error', 'bad_id'); end if;
  else
    if not public._terms_ok(uid) then return jsonb_build_object('ok', false, 'error', 'terms'); end if;
    if p_public then
      e := public._public_problem(uid);
      if e is null and public._note_public_today(uid) >= 10 then e := 'daily_limit'; end if;
      if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
    end if;
    if (select count(*) from public.kl_notes where owner = uid and state in ('live', 'hidden')) >= 200 then
      return jsonb_build_object('ok', false, 'error', 'full'); end if;
    -- unfinished posts too: nobody can fill the storage with drafts
    if (select count(*) from public.kl_notes where owner = uid and created_at > now() - interval '24 hours') >= 40 then
      return jsonb_build_object('ok', false, 'error', 'daily_limit'); end if;
    insert into public.kl_notes (id, owner, subject, chapter, chapter_no, wants_public, pages)
    values (p_note, uid, p_subject, v_ch, p_chapter_no, p_public, c);
    for i in 1..c loop
      insert into public.kl_note_pages (note_id, position, file_key, width, height)
      values (p_note, i, 'social/notes/' || uid || '/' || gen_random_uuid() || '.jpg',
              (p_pages -> (i - 1) ->> 0)::numeric::int, (p_pages -> (i - 1) ->> 1)::numeric::int);
    end loop;
  end if;
  return jsonb_build_object('ok', true, 'note', p_note, 'uploads', (select jsonb_agg(jsonb_build_object('id', g.id,
    'position', g.position, 'done', g.state = 'stored') order by g.position) from public.kl_note_pages g where g.note_id = p_note));
end
$f$;

create or replace function public.note_publish(p_note uuid)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- the draft becomes a real note once every page is stored. For "public" it asks for the check. Call it again to know the answer:
-- check = none (private) | pending | clean (public now) | blocked (stays private, page = the first bad page)
declare uid uuid := auth.uid(); e text := public._note_gate(); n public.kl_notes;
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  perform pg_advisory_xact_lock(hashtextextended('kl_note:' || uid::text, 0));
  select * into n from public.kl_notes where id = p_note and owner = uid for update;
  if n.id is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if n.state = 'live' then return public._note_answer(p_note); end if;
  if n.state <> 'draft' then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if (select count(*) from public.kl_note_pages where note_id = p_note and state = 'stored') < n.pages then
    return jsonb_build_object('ok', false, 'error', 'pages_missing'); end if;
  if n.wants_public then
    e := public._public_problem(uid);
    if e is null and public._note_public_today(uid) >= 10 then e := 'daily_limit'; end if;
    if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  end if;
  update public.kl_notes set state = 'live', published_at = now() where id = p_note;
  if n.wants_public then perform public._note_check_start(p_note); end if;
  return (select public._note_answer(p_note));
end
$f$;

create or replace function public.note_set_public(p_note uuid, p_public boolean)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare uid uuid := auth.uid(); e text := public._note_gate(); n public.kl_notes;
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  if p_public is null then return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  perform pg_advisory_xact_lock(hashtextextended('kl_note:' || uid::text, 0));
  select * into n from public.kl_notes where id = p_note and owner = uid and state in ('draft', 'live', 'hidden') for update;
  if n.id is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if n.state = 'hidden' then
    if n.is_public = p_public then return public._note_answer(p_note); end if;
    return jsonb_build_object('ok', false, 'error', 'hidden');                       -- under review: no change
  end if;
  if not p_public then
    update public.kl_notes set wants_public = false, is_public = false,
           check_state = case when check_state = 'pending' then 'none' else check_state end where id = p_note;
    perform public._check_stop(p_note);
    return public._note_answer(p_note);
  end if;
  if n.is_public or (n.wants_public and n.check_state = 'pending') then return public._note_answer(p_note); end if;
  if n.check_state = 'blocked' then return jsonb_build_object('ok', false, 'error', 'blocked', 'page', n.bad_page); end if;
  e := case when not public._terms_ok(uid) then 'terms' else public._public_problem(uid) end;
  if e is null and n.public_at is null and public._note_public_today(uid) >= 10 then e := 'daily_limit'; end if;
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  if n.state = 'draft' then update public.kl_notes set wants_public = true where id = p_note;      -- checked when it is finished
  else perform public._note_check_start(p_note); end if;
  return (select public._note_answer(p_note));
end
$f$;

create or replace function public.note_delete(p_note uuid)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- hidden from everyone at once (the row stays); the files go to the delete list
declare uid uuid := auth.uid(); v_id uuid;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  update public.kl_notes set state = 'deleted', ended_at = now()
   where id = p_note and owner = uid and state in ('draft', 'live', 'hidden') returning id into v_id;
  if v_id is null then
    return case when exists (select 1 from public.kl_notes where id = p_note and owner = uid and state = 'deleted')
                then jsonb_build_object('ok', true) else jsonb_build_object('ok', false, 'error', 'not_found') end;
  end if;
  perform public._check_stop(p_note);
  perform public._note_files_out(p_note, 'deleted');
  return jsonb_build_object('ok', true);
end
$f$;

create or replace function public.feed_notes(p_filter text default 'all', p_subject text default null, p_cursor jsonb default null)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
-- 10 public notes: people I follow, then my stream, then the others; newest first inside each.
-- p_filter: all | following | stream. p_cursor = "next" of the page before. My own notes are not in the feed.
declare uid uuid := auth.uid(); e text := public._note_gate(); v_spec int; r record; a jsonb := '[]'::jsonb; nx jsonb; k int := 0;
  c_t int; c_at timestamptz; c_id uuid;
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  if coalesce(p_filter, 'all') not in ('all', 'following', 'stream') then return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  if jsonb_typeof(p_cursor) = 'object' then
    begin c_t := (p_cursor ->> 't')::int; c_at := (p_cursor ->> 'at')::timestamptz; c_id := (p_cursor ->> 'id')::uuid;
    exception when others then return jsonb_build_object('ok', false, 'error', 'bad_input'); end;
  end if;
  select speciality_id into v_spec from public.profiles where id = uid;
  for r in
    select n as note, x.t from public.kl_notes n join public.profiles p on p.id = n.owner,
      lateral (select case when exists (select 1 from public.kl_follows f where f.follower = uid and f.followee = n.owner and f.ended_at is null) then 0
                           when p.speciality_id = v_spec then 1 else 2 end as t) x
     where n.state = 'live' and n.is_public and n.owner <> uid and nullif(p.username, '') is not null
       and (p_subject is null or n.subject = p_subject)
       and case coalesce(p_filter, 'all') when 'following' then x.t = 0 when 'stream' then p.speciality_id = v_spec else true end
       and (c_t is null or x.t > c_t or (x.t = c_t and (n.published_at, n.id) < (c_at, c_id)))
       and not public._social_blocked(uid, n.owner)
     order by x.t, n.published_at desc, n.id desc limit 11 loop
    k := k + 1;
    if k > 10 then return jsonb_build_object('ok', true, 'notes', a, 'next', nx); end if;
    a := a || public._note_card(r.note, uid);
    nx := jsonb_build_object('t', r.t, 'at', (r.note).published_at, 'id', (r.note).id);
  end loop;
  return jsonb_build_object('ok', true, 'notes', a, 'next', null);
end
$f$;

create or replace function public.notes_home()
returns jsonb language plpgsql stable security definer set search_path = public as $f$
-- Home shelf: the 3 subjects of MY stream with the most public notes of the last 30 days
declare uid uuid := auth.uid(); e text := public._note_gate();
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  return jsonb_build_object('ok', true, 'folders', coalesce((select jsonb_agg(jsonb_build_object('subject', z.subject, 'n', z.n) order by z.n desc, z.subject)
    from (select n.subject, count(*)::int as n from public.kl_notes n join public.profiles p on p.id = n.owner
           where n.state = 'live' and n.is_public and n.owner <> uid and n.published_at > now() - interval '30 days'
             and p.speciality_id = (select speciality_id from public.profiles where id = uid)
             and not public._social_blocked(uid, n.owner)
           group by n.subject order by count(*) desc, n.subject limit 3) z), '[]'::jsonb));
end
$f$;

create or replace function public.notes_folders(p_filter text default 'all')
returns jsonb language plpgsql stable security definer set search_path = public as $f$
-- "Ma bibliotheque": my notes by subject. p_filter: all | public | private
declare uid uuid := auth.uid(); e text := public._note_gate();
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  return jsonb_build_object('ok', true,
    'total', (select count(*) from public.kl_notes where owner = uid and state in ('live', 'hidden')),
    'folders', coalesce((select jsonb_agg(jsonb_build_object('subject', z.subject, 'n', z.n, 'private', z.priv) order by z.n desc, z.subject)
      from (select n.subject, count(*)::int as n, count(*) filter (where not n.is_public)::int as priv from public.kl_notes n
             where n.owner = uid and n.state in ('live', 'hidden')
               and (coalesce(p_filter, 'all') = 'all' or n.is_public = (p_filter = 'public'))
             group by n.subject) z), '[]'::jsonb));
end
$f$;

create or replace function public.notes_folder(p_subject text, p_user text default null, p_filter text default 'all')
returns jsonb language plpgsql stable security definer set search_path = public as $f$
-- one folder, by chapter. p_user = a username (public notes only), null = mine
declare uid uuid := auth.uid(); e text := public._note_gate(); o uuid;
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  o := case when p_user is null then uid else public._social_uid(p_user) end;
  if not coalesce(public._profile_open(uid, o), false) then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  return jsonb_build_object('ok', true, 'notes', coalesce((select jsonb_agg(public._note_card(n, uid) order by n.chapter_no nulls last, n.published_at desc)
    from public.kl_notes n where n.owner = o and n.subject = p_subject and public._note_visible(uid, n.owner, n.is_public, n.state)
     and (o = uid or n.is_public) and (coalesce(p_filter, 'all') = 'all' or n.is_public = (p_filter = 'public'))), '[]'::jsonb));
end
$f$;

create or replace function public.note_open(p_note uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
declare uid uuid := auth.uid(); e text := public._note_gate(); n public.kl_notes;
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  select * into n from public.kl_notes where id = p_note;
  if n.id is null or not public._note_visible(uid, n.owner, n.is_public, n.state) then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  return jsonb_build_object('ok', true, 'note', public._note_card(n, uid));
end
$f$;

create or replace function public.profile_public(p_user text)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
-- another student's page: nickname, stream, streak, lessons, public folders. No id, no wilaya, no list of people.
declare uid uuid := auth.uid(); e text := public._note_gate(); o uuid := public._social_uid(p_user);
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  if not coalesce(public._profile_open(uid, o), false) then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  return (select jsonb_build_object('ok', true, 'u', p.username, 'stream', public._notif_stream(o), 'mine', o = uid,
      'streak', coalesce((select case when s.last_active_date >= public.algiers_today() - 1 then s.current_streak else 0 end
                            from public.study_stats s where s.user_id = o), 0),
      'lessons', (select count(*) from public.learn_lesson_progress l where l.user_id = o),
      'notes', (select count(*) from public.kl_notes n where n.owner = o and n.is_public and n.state = 'live'),
      'following', exists (select 1 from public.kl_follows f where f.follower = uid and f.followee = o and f.ended_at is null),
      'can_follow', o <> uid and public._social_gate('social_follow') is null,
      'folders', coalesce((select jsonb_agg(jsonb_build_object('subject', z.subject, 'n', z.n) order by z.n desc, z.subject)
         from (select n.subject, count(*)::int as n from public.kl_notes n
                where n.owner = o and n.is_public and n.state = 'live' group by n.subject) z), '[]'::jsonb))
    || case when public._social_on('show_follower_count', uid)
            then jsonb_build_object('followers', (select count(*) from public.kl_follows f where f.followee = o and f.ended_at is null))
            else '{}'::jsonb end
    from public.profiles p where p.id = o);
end
$f$;

create or replace function public.follow_user(p_user text, p_on boolean default true)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare uid uuid := auth.uid(); e text := public._social_gate('social_follow'); o uuid := public._social_uid(p_user);
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  if o = uid then return jsonb_build_object('ok', false, 'error', 'self'); end if;
  if not coalesce(p_on, false) then
    update public.kl_follows set ended_at = now() where follower = uid and followee = o and ended_at is null;
    return jsonb_build_object('ok', true, 'following', false);
  end if;
  if not coalesce(public._profile_open(uid, o), false) then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if (select count(*) from public.kl_follows where follower = uid and ended_at is null) >= 500 then
    return jsonb_build_object('ok', false, 'error', 'full'); end if;
  -- follow / unfollow / follow again never gives a second alert (notified_at stays)
  insert into public.kl_follows (follower, followee) values (uid, o)
  on conflict (follower, followee) do update set ended_at = null, since = case when kl_follows.ended_at is null then kl_follows.since else now() end;
  return jsonb_build_object('ok', true, 'following', true);
end
$f$;

create or replace function public._item_owner(p_me uuid, p_kind text, p_item uuid)
returns uuid language sql stable security definer set search_path = public as $f$
  -- the owner of an item this student may see now, else null. (Phase 3 adds 'desk'.)
  select n.owner from public.kl_notes n where p_kind = 'note' and n.id = p_item and public._note_visible(p_me, n.owner, n.is_public, n.state)
$f$;

create or replace function public.react_item(p_kind text, p_item uuid, p_reaction text default null)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- one reaction per student and item; null = take it back
declare uid uuid := auth.uid(); e text := public._social_gate(case p_kind when 'desk' then 'social_desk' else 'social_notes' end); o uuid;
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  if p_reaction is not null and p_reaction not in ('heart', 'fire', 'courage') then return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  o := public._item_owner(uid, p_kind, p_item);
  if o is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if o = uid then return jsonb_build_object('ok', false, 'error', 'self'); end if;
  if p_reaction is null then
    update public.kl_reactions set reaction = null where item_kind = p_kind and item_id = p_item and user_id = uid;
  else
    insert into public.kl_reactions (item_kind, item_id, user_id, owner, reaction) values (p_kind, p_item, uid, o, p_reaction)
    on conflict (item_kind, item_id, user_id) do update set reaction = excluded.reaction;
  end if;
  return jsonb_build_object('ok', true, 'my', p_reaction);
end
$f$;

create or replace function public._item_hide(p_kind text, p_item uuid)
returns boolean language plpgsql security definer set search_path = public as $f$
declare v uuid;
begin
  if p_kind = 'note' then update public.kl_notes set state = 'hidden' where id = p_item and state = 'live' returning id into v; end if;
  return v is not null;
end
$f$;

create or replace function public.report_item(p_kind text, p_item uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- 3 different students = hidden at once + one Telegram line to the founder. The reporter is never shown to anyone.
declare uid uuid := auth.uid(); e text := public._social_gate(case p_kind when 'desk' then 'social_desk' else 'social_notes' end); o uuid; n int;
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  if coalesce(p_reason, '') not in ('face', 'name', 'school', 'insult', 'shocking', 'other') then return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  perform pg_advisory_xact_lock(hashtextextended('kl_report:' || p_item::text, 0));
  if exists (select 1 from public.kl_reports where item_kind = p_kind and item_id = p_item and reporter = uid) then
    return jsonb_build_object('ok', true, 'again', true); end if;
  o := public._item_owner(uid, p_kind, p_item);
  if o is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if o = uid then return jsonb_build_object('ok', false, 'error', 'self'); end if;
  if (select count(*) from public.kl_reports where reporter = uid and created_at > now() - interval '24 hours') >= 20 then
    return jsonb_build_object('ok', false, 'error', 'daily_limit'); end if;
  insert into public.kl_reports (item_kind, item_id, reporter, reason) values (p_kind, p_item, uid, p_reason);
  select count(*) into n from public.kl_reports where item_kind = p_kind and item_id = p_item and resolved_at is null;
  if n >= 3 and public._item_hide(p_kind, p_item) then
    insert into public.kl_social_alerts (item_kind, item_id, reports) values (p_kind, p_item, n);
  end if;
  return jsonb_build_object('ok', true);
end
$f$;

create or replace function public.block_user(p_user text)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare uid uuid := auth.uid(); o uuid := public._social_uid(p_user);
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if o = uid then return jsonb_build_object('ok', false, 'error', 'self'); end if;
  if o is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  insert into public.blocked_users (blocker_id, blocked_id)
  select uid, o where not exists (select 1 from public.blocked_users b where b.blocker_id = uid and b.blocked_id = o);
  return jsonb_build_object('ok', true);
end
$f$;

-- 5) admin (Eagle Eye "Reports")
create or replace function public._report_items()
returns table (item_kind text, item_id uuid, owner uuid, subject text, pages int, state text, at timestamptz)
language sql stable security definer set search_path = public as $f$
  -- only PUBLIC items that somebody reported and nobody has decided yet
  select 'note', n.id, n.owner, n.subject, n.pages::int, n.state, n.published_at from public.kl_notes n
   where n.is_public and n.state in ('live', 'hidden')
     and exists (select 1 from public.kl_reports r where r.item_kind = 'note' and r.item_id = n.id and r.resolved_at is null)
$f$;

create or replace function public.admin_reports_list()
returns jsonb language plpgsql stable security definer set search_path = public as $f$
begin
  if not public.is_admin() then raise exception 'not_admin' using errcode = '42501'; end if;
  return jsonb_build_object('ok', true, 'items', coalesce((select jsonb_agg(jsonb_build_object('kind', i.item_kind, 'id', i.item_id,
      'u', p.username, 'subject', i.subject, 'pages', i.pages, 'state', i.state, 'at', i.at, 'reports', r.n, 'reasons', r.reasons,
      'removed_before', coalesce(s.removed_all, 0)) order by (i.state = 'hidden') desc, r.last desc)
    from public._report_items() i join public.profiles p on p.id = i.owner left join public.kl_social_standing s on s.user_id = i.owner,
      lateral (select count(*)::int as n, max(x.created_at) as last, jsonb_agg(distinct x.reason) as reasons from public.kl_reports x
                where x.item_kind = i.item_kind and x.item_id = i.item_id and x.resolved_at is null) r), '[]'::jsonb));
end
$f$;

create or replace function public._item_remove(p_kind text, p_item uuid)
returns void language plpgsql security definer set search_path = public as $f$
begin
  if p_kind = 'note' then
    update public.kl_notes set state = 'removed', ended_at = now() where id = p_item;
    insert into public.kl_media_bans (sha256) select distinct sha256 from public.kl_note_pages where note_id = p_item and sha256 is not null
    on conflict (sha256) do nothing;
    perform public._note_files_out(p_item, 'removed');
  end if;
end
$f$;

create or replace function public._item_restore(p_kind text, p_item uuid)
returns void language sql security definer set search_path = public as $f$
  update public.kl_notes set state = 'live' where p_kind = 'note' and id = p_item and state = 'hidden'
$f$;

create or replace function public.admin_report_resolve(p_kind text, p_item uuid, p_action text)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- restore = visible again, its reports are closed. remove = gone for everyone, photo refused for ever, counts for the pause.
declare o uuid; s public.kl_social_standing;
begin
  if not public.is_admin() then raise exception 'not_admin' using errcode = '42501'; end if;
  if coalesce(p_action, '') not in ('restore', 'remove') then return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  perform pg_advisory_xact_lock(hashtextextended('kl_report:' || p_item::text, 0));
  select i.owner into o from public._report_items() i where i.item_kind = p_kind and i.item_id = p_item;
  if o is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if p_action = 'restore' then perform public._item_restore(p_kind, p_item);
  else
    perform public._item_remove(p_kind, p_item);
    insert into public.kl_social_standing (user_id, removed, removed_all) values (o, 1, 1)
    on conflict (user_id) do update set removed = kl_social_standing.removed + 1, removed_all = kl_social_standing.removed_all + 1
    returning * into s;
    if s.removed >= 2 then
      update public.kl_social_standing set removed = 0, paused_until = now() + interval '14 days' where user_id = o returning * into s;
    end if;
  end if;
  update public.kl_reports set resolved_at = now() where item_kind = p_kind and item_id = p_item and resolved_at is null;
  return jsonb_build_object('ok', true, 'paused_until', s.paused_until);
end
$f$;

-- 6) server functions (Workers). p_user = the student whose login the Worker has checked.
create or replace function public.media_claim(p_user uuid, p_page uuid, p_sha256 text, p_bytes int)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- before the file is written: the page is mine, not stored yet, not a removed photo. Answers the file key (Worker only).
declare g public.kl_note_pages; n public.kl_notes;
begin
  if not public._social_on('social_notes', p_user) then return jsonb_build_object('ok', false, 'error', 'off'); end if;
  if coalesce(p_sha256, '') !~ '^[0-9a-f]{64}$' or coalesce(p_bytes, 0) not between 1 and 700000 then
    return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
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
  return jsonb_build_object('ok', v is not null);
end
$f$;

create or replace function public.media_read(p_user uuid, p_items jsonb)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
-- p_items = [{"k": "note", "id": uuid, "p": 1}, ...] at most 20. Answers the file keys in the same order, null = not allowed.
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
    end if;
    a := a || jsonb_build_array(v);
  end loop;
  return a;
end
$f$;

create or replace function public.media_delete_due(p_limit int default 200)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- the files to delete in Cloudflare. EMPTY while app_config.social_file_delete is not true (founder: written OK needed).
declare r record;
begin
  if not coalesce((select value = 'true'::jsonb from public.app_config where key = 'social_file_delete'), false) then
    return jsonb_build_object('on', false, 'files', '[]'::jsonb); end if;
  for r in update public.kl_notes set state = 'deleted', ended_at = now()          -- posts never finished, after 3 days
            where state = 'draft' and created_at < now() - interval '3 days' returning id loop
    perform public._note_files_out(r.id, 'draft');
  end loop;
  return jsonb_build_object('on', true, 'files', coalesce((select jsonb_agg(jsonb_build_object('id', z.id, 'key', z.file_key)) from
    (select id, file_key from public.kl_media_deletes where done_at is null order by id limit least(greatest(coalesce(p_limit, 200), 1), 400)) z), '[]'::jsonb));
end
$f$;

create or replace function public.media_deleted(p_ids bigint[])
returns int language plpgsql security definer set search_path = public as $f$
-- done: the key (it contains the student's id) is wiped from the list
declare n int;
begin
  update public.kl_media_deletes set done_at = now(), file_key = 'done' where id = any(p_ids) and done_at is null;
  get diagnostics n = row_count;
  return n;
end
$f$;

create or replace function public.media_check_claim(p_user uuid default null, p_item uuid default null, p_limit int default 5)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- photos to check now, oldest first. p_item + p_user = only this item of this student (just posted); both null = the 15-minute round.
-- The neurons are set aside BEFORE the call, so many calls at once can never pass the limit of the day.
declare v_day date := (now() at time zone 'UTC')::date; d public.kl_photo_check_days; v_max numeric; v_cost numeric; n int; c record; k text; a jsonb := '[]'::jsonb;
begin
  if (p_item is null) <> (p_user is null) then return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  select case when jsonb_typeof(value) = 'number' then (value #>> '{}')::numeric end into v_max from public.app_config where key = 'social.ai_day_limit';
  select case when jsonb_typeof(value) = 'number' then (value #>> '{}')::numeric end into v_cost from public.app_config where key = 'social.ai_check_cost';
  v_max := coalesce(v_max, 9000); v_cost := greatest(coalesce(v_cost, 10), 1);
  insert into public.kl_photo_check_days (day) values (v_day) on conflict (day) do nothing;
  select * into d from public.kl_photo_check_days where day = v_day for update;
  n := least(greatest(coalesce(p_limit, 5), 1), 10, greatest(floor((v_max - d.neurons) / v_cost), 0)::int);
  if d.stopped or n < 1 then return jsonb_build_object('ok', true, 'stop', 'budget', 'files', a); end if;
  for c in select q.* from public.kl_photo_checks q
            where q.state = 'waiting' and q.next_at <= now() and (p_item is null or (q.item_id = p_item and q.owner = p_user))
              and public._social_on(case q.item_kind when 'desk' then 'social_desk' else 'social_notes' end, q.owner)
            order by q.next_at, q.created_at, q.id limit n for update skip locked loop
    k := public._check_key(c.item_kind, c.id);
    if k is null then update public.kl_photo_checks set state = 'stopped' where id = c.id; continue; end if;
    update public.kl_photo_checks set tries = least(c.tries + 1, 1000), next_at = now() + interval '5 minutes' * (2 ^ least(c.tries, 5)),
           day = v_day, reserved = v_cost where id = c.id;
    update public.kl_photo_check_days set neurons = neurons + v_cost, calls = calls + 1 where day = v_day;
    a := a || jsonb_build_object('id', c.id, 'key', k);
  end loop;
  return jsonb_build_object('ok', true, 'files', a);
end
$f$;

create or replace function public.media_check_done(p_results jsonb)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- p_results = [{"id", "nudity", "face", "personal_info", "unsure", "neurons"}] or [{"id", "error": "failed" | "quota"}].
-- Clean only if all four are exactly false. Anything missing, null or not true/false = unsure = blocked. An error = still waiting.
declare x jsonb; c public.kl_photo_checks; w text[]; k text; v_real numeric; out jsonb := '[]'::jsonb; it record; seen uuid[] := '{}'; kinds text[] := '{}'; i int;
begin
  if jsonb_typeof(p_results) is distinct from 'array' or jsonb_array_length(p_results) > 20 then return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  for x in select e from jsonb_array_elements(p_results) e order by e ->> 'id' loop
    if coalesce(x ->> 'id', '') !~ '^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$' then continue; end if;
    select * into c from public.kl_photo_checks where id = (x ->> 'id')::uuid for update;
    if c.id is null or c.tries = 0 or c.state not in ('waiting', 'stopped') then continue; end if;
    if x ? 'error' then
      update public.kl_photo_check_days set errors = errors + 1, stopped = stopped or x ->> 'error' = 'quota' where day = c.day;
      update public.kl_photo_checks set reserved = 0 where id = c.id;                 -- the neurons set aside stay counted
      continue;
    end if;
    w := '{}';
    foreach k in array array['nudity', 'face', 'personal_info', 'unsure'] loop
      if jsonb_typeof(x -> k) is distinct from 'boolean' then w := w || 'unsure'::text; elsif x -> k = 'true'::jsonb then w := w || k; end if;
    end loop;
    select array_agg(distinct z) into w from unnest(w) z;
    v_real := case when jsonb_typeof(x -> 'neurons') = 'number' and (x ->> 'neurons')::numeric between 0 and 1000 then (x ->> 'neurons')::numeric else c.reserved end;
    update public.kl_photo_checks set state = case when w is null then 'clean' else 'blocked' end, why = w, reserved = 0, checked_at = now() where id = c.id;
    update public.kl_photo_check_days set neurons = greatest(neurons - c.reserved + v_real, 0),
           clean = clean + case when w is null then 1 else 0 end, blocked = blocked + case when w is null then 0 else 1 end where day = c.day;
    if not c.item_id = any(seen) then seen := seen || c.item_id; kinds := kinds || c.item_kind; end if;
  end loop;
  for i in 1..cardinality(seen) loop perform public._item_checked(kinds[i], seen[i]); end loop;
  return jsonb_build_object('ok', true, 'items', cardinality(seen));
end
$f$;

create or replace function public.media_check_report()
returns jsonb language sql stable security definer set search_path = public as $f$
  -- for the founder's daily report: numbers only. today / yesterday = UTC days (the day of the free neurons).
  select jsonb_build_object('limit', (select value from public.app_config where key = 'social.ai_day_limit'),
    'waiting', (select count(*) from public.kl_photo_checks where state = 'waiting'),
    'oldest_waiting_min', (select floor(extract(epoch from now() - min(created_at)) / 60) from public.kl_photo_checks where state = 'waiting'),
    'today', coalesce((select to_jsonb(d) from public.kl_photo_check_days d where d.day = (now() at time zone 'UTC')::date), '{}'::jsonb),
    'yesterday', coalesce((select to_jsonb(d) from public.kl_photo_check_days d where d.day = (now() at time zone 'UTC')::date - 1), '{}'::jsonb))
$f$;

create or replace function public.social_alerts_due()
returns jsonb language sql stable security definer set search_path = public as $f$
  -- for one Telegram text: the kind and the number. Never a name, never a photo.
  select jsonb_build_object('alerts', coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'kind', a.item_kind, 'reports', a.reports) order by a.id), '[]'::jsonb))
    from (select * from public.kl_social_alerts where sent_at is null and tries < 20 order by id limit 20) a
$f$;

create or replace function public.social_alert_done(p_ids bigint[], p_ok boolean)
returns int language plpgsql security definer set search_path = public as $f$
declare n int;
begin
  update public.kl_social_alerts set tries = tries + 1, sent_at = case when p_ok then now() end where id = any(p_ids) and sent_at is null;
  get diagnostics n = row_count;
  return n;
end
$f$;

-- 7) alerts to students: bundled, no names
create or replace function public._social_due_reactions(p_now timestamptz, p_item_kind text)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- one alert per owner and kind, at most every 2 hours; outside quiet times; reactions older than a day are not announced
declare out jsonb := '[]'::jsonb; r record; s jsonb; v_kind text := p_item_kind || '_reaction'; v_flag text := case p_item_kind when 'desk' then 'social_desk' else 'social_notes' end;
begin
  if public._social_quiet(p_now at time zone 'Africa/Algiers') then return out; end if;
  for r in
    select x.owner, count(distinct x.user_id)::int as n from public.kl_reactions x
     where x.item_kind = p_item_kind and x.notified_at is null and x.reaction is not null and x.created_at > p_now - interval '24 hours'
       and public._social_on(v_flag, x.owner) and public._social_switch_on(x.owner, v_kind)
       and not public._social_blocked(x.owner, x.user_id)
       and not exists (select 1 from public.kl_notif_sends k where k.user_id = x.owner and k.kind = v_kind and not k.test
                        and coalesce(k.queued_at, k.created_at) > p_now - interval '2 hours')
     group by x.owner order by x.owner limit 500 loop
    s := public._social_send(r.owner, v_kind, 'bundle', p_now, null, jsonb_build_object('n', r.n));
    update public.kl_reactions set notified_at = p_now where item_kind = p_item_kind and owner = r.owner and notified_at is null and reaction is not null;
    if s is not null then out := out || s; end if;
  end loop;
  return out;
end
$f$;

create or replace function public._social_due_followers(p_now timestamptz)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- 18:00, once a day, a number only. Not sent while the follower number is hidden in the app (show_follower_count).
declare out jsonb := '[]'::jsonb; r record; s jsonb; loc timestamp := p_now at time zone 'Africa/Algiers';
begin
  if extract(hour from loc) not in (18, 19, 20) or public._social_quiet(loc) then return out; end if;
  for r in
    select f.followee, count(*)::int as n from public.kl_follows f
     where f.notified_at is null and f.ended_at is null and f.since > p_now - interval '3 days'
       and public._social_on('social_follow', f.followee) and public._social_on('show_follower_count', f.followee)
       and public._social_switch_on(f.followee, 'new_followers')
       and not exists (select 1 from public.kl_notif_sends k where k.user_id = f.followee and k.kind = 'new_followers' and k.day = loc::date and not k.test)
     group by f.followee order by f.followee limit 500 loop
    s := public._social_send(r.followee, 'new_followers', 'daily', p_now, null, jsonb_build_object('n', r.n));
    update public.kl_follows set notified_at = p_now where followee = r.followee and notified_at is null and ended_at is null;
    if s is not null then out := out || s; end if;
  end loop;
  return out;
end
$f$;

create or replace function public.social_due(p_now timestamptz default now())
returns jsonb language plpgsql security definer set search_path = public as $f$
-- kl-push, every 5 min, only while notif_v2 is on.  202 + the note reactions and the new followers
declare mode text := coalesce(public._notif_cfg() ->> 'mode', 'off');
begin
  if p_now is null or p_now > now() + interval '2 days' or p_now < now() - interval '2 days' then
    return jsonb_build_object('mode', mode, 'error', 'bad_now', 'sends', '[]'::jsonb);
  end if;
  if mode <> 'on' then return jsonb_build_object('mode', mode, 'sends', '[]'::jsonb); end if;
  return jsonb_build_object('mode', mode, 'sends', public._social_due_buddy(p_now) || public._social_due_reactions(p_now, 'note')
    || public._social_due_reactions(p_now, 'desk') || public._social_due_followers(p_now));
end
$f$;

-- 8) triggers
create or replace function public._follow_on_block() returns trigger
language plpgsql security definer set search_path = public as $f$
begin
  update public.kl_follows set ended_at = now() where ended_at is null
     and ((follower = new.blocker_id and followee = new.blocked_id) or (follower = new.blocked_id and followee = new.blocker_id));
  return new;
end
$f$;
create or replace trigger trg_follow_on_block after insert on public.blocked_users
  for each row execute function public._follow_on_block();
alter table public.blocked_users enable trigger trg_follow_on_block;

create or replace function public._note_page_gone() returns trigger
language plpgsql security definer set search_path = public as $f$
-- account deleted: its notes and pages go with it (existing cascade); the photo files must go too
begin
  if old.state <> 'new' then
    insert into public.kl_media_deletes (file_key, reason) values (old.file_key, 'account')
    on conflict (file_key) where done_at is null do nothing;
  end if;
  return old;
end
$f$;
create or replace trigger trg_note_page_gone after delete on public.kl_note_pages
  for each row execute function public._note_page_gone();

-- 9) rights
do $g$
declare f text;
begin
  foreach f in array array['_note_visible(uuid, uuid, boolean, text)', '_public_problem(uuid)', '_note_public_today(uuid)', '_note_gate()',
      '_social_uid(text)', '_profile_open(uuid, uuid)', '_note_card(public.kl_notes, uuid)', '_note_files_out(uuid, text)',
      '_item_owner(uuid, text, uuid)', '_item_hide(text, uuid)', '_report_items()', '_item_remove(text, uuid)', '_item_restore(text, uuid)',
      '_social_due_reactions(timestamptz, text)', '_social_due_followers(timestamptz)', '_follow_on_block()', '_note_page_gone()', '_terms_version()',
      '_terms_ok(uuid)', '_check_key(text, uuid)', '_check_stop(uuid)', '_item_checked(text, uuid)', '_note_check_start(uuid)', '_note_answer(uuid)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon, authenticated';
  end loop;
  foreach f in array array['note_begin(uuid, text, boolean, jsonb, text, int)', 'note_publish(uuid)', 'note_set_public(uuid, boolean)',
      'note_delete(uuid)', 'feed_notes(text, text, jsonb)', 'notes_home()', 'notes_folders(text)', 'notes_folder(text, text, text)',
      'note_open(uuid)', 'profile_public(text)', 'follow_user(text, boolean)', 'react_item(text, uuid, text)',
      'report_item(text, uuid, text)', 'block_user(text)', 'social_terms()', 'social_terms_accept(int)', 'admin_reports_list()', 'admin_report_resolve(text, uuid, text)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
  foreach f in array array['media_claim(uuid, uuid, text, int)', 'media_stored(uuid, uuid, text)', 'media_read(uuid, jsonb)', 'media_delete_due(int)',
      'media_deleted(bigint[])', 'media_check_claim(uuid, uuid, int)', 'media_check_done(jsonb)', 'media_check_report()', 'social_alerts_due()', 'social_alert_done(bigint[], boolean)', 'social_due(timestamptz)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon, authenticated';
    execute 'grant execute on function public.' || f || ' to service_role';
  end loop;
end $g$;

commit;

with f as (select p.proname, p.oid from pg_proc p where p.pronamespace = 'public'::regnamespace)
select
  (select count(*) from pg_class c where c.relnamespace = 'public'::regnamespace and c.relrowsecurity and c.relname in ('kl_notes', 'kl_note_pages',
     'kl_follows', 'kl_reactions', 'kl_reports', 'kl_social_standing', 'kl_media_bans', 'kl_media_deletes', 'kl_social_alerts', 'kl_social_terms',
     'kl_photo_checks', 'kl_photo_check_days')) as tables,
  (select count(*) from f where proname in ('note_begin', 'note_publish', 'note_set_public', 'note_delete', 'feed_notes', 'notes_home', 'notes_folders',
     'notes_folder', 'note_open', 'profile_public', 'follow_user', 'react_item', 'report_item', 'block_user', 'social_terms', 'social_terms_accept')
     and has_function_privilege('authenticated', oid, 'execute') and not has_function_privilege('anon', oid, 'execute')) as student_functions,
  (select count(*) from f where proname in ('admin_reports_list', 'admin_report_resolve') and not has_function_privilege('anon', oid, 'execute')) as admin_functions,
  (select count(*) from f where proname in ('media_claim', 'media_stored', 'media_read', 'media_delete_due', 'media_deleted', 'media_check_claim',
     'media_check_done', 'media_check_report', 'social_alerts_due', 'social_alert_done') and has_function_privilege('service_role', oid, 'execute') and not has_function_privilege('authenticated', oid, 'execute')) as server_functions,
  (select value = 'false'::jsonb from public.app_config where key = 'social_file_delete') as file_delete_off,
  not exists (select 1 from pg_class c where c.relnamespace = 'public'::regnamespace and c.relname in ('kl_notes', 'kl_note_pages', 'kl_follows',
     'kl_reactions', 'kl_reports', 'kl_social_standing', 'kl_media_bans', 'kl_media_deletes', 'kl_social_alerts', 'kl_social_terms', 'kl_photo_checks', 'kl_photo_check_days')
     and (has_table_privilege('authenticated', c.oid, 'select') or has_table_privilege('anon', c.oid, 'select'))) as ready;
