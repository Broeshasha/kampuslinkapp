-- 210_PRIVATE_NOTES.sql  (Social, +22: Buddy + PRIVATE notes; public notes stay closed; HANDOVER_SOCIAL.md)
-- Run AFTER 200, 202, 204 and 208. 206 (Desk) may run before or after: 210 changes no function that 206 changes (tested in both orders).
--
-- What it does (no DROP, no row deleted):
--   1) app_config: social_notes_public = false, social_check_private = false (only if the key does not exist yet).
--   2) While social_notes_public is false the SERVER keeps every note private:
--        note_begin and note_set_public refuse public ("public_off"); note_publish saves an older public draft as private;
--        feed_notes and notes_home answer "off"; _note_visible hides notes that were public before (the owner still sees them).
--        Making a note private is always possible.
--   3) report_item: a report from an account younger than 3 days (at the moment of the report) is stored and listed for the admin, but does
--        not count toward "3 reports = hidden". Guests could not report before and still cannot.
--   4) social_check_private (OFF; founder decision B is open): when it is turned on, the 15-minute round of kl-media also gets private photos,
--        for NUDITY ONLY. New table kl_private_checks (RLS on, no policy) keeps the answer per photo: clean or flagged (nudity / unsure).
--        A flagged private photo: the answer is written down, nothing else. The student keeps it and is not told, nobody else sees it,
--        nobody gets a message, nothing is deleted. The daily report shows how many, never whose.
--        A separate table on purpose: an answer about nudity only can never count as the full check that makes a note public.
-- 10 functions get a new text. Each is the live text of 204 + the lines marked 210. STOPS if a live text is not the text of 204.
-- Safe to run twice. Test: 211_TEST_PRIVATE_NOTES.sql. Rollback: 210_ROLLBACK_PRIVATE_NOTES.sql (only if the advisor asks).
-- Expected result (last select): switches_off = true | functions = 10 | rights_ok = true | table_closed = true

begin;
set local lock_timeout = '5s';

do $chk$
declare c record; b text;
begin
  if to_regclass('public.kl_notes') is null or to_regclass('public.kl_photo_checks') is null or to_regclass('public.kl_user_reports') is null then
    raise exception 'STOP: run 204 and 208 first. Nothing changed.'; end if;
  for c in select * from (values
      ('_note_visible', '92800656266f33b168792cdf10daf6b8'),
      ('note_begin', '6524833887241d09f4f841407cc30729'),
      ('note_publish', 'be705fa3fe5deb40a966166b56a1bef9'),
      ('note_set_public', '365a2fb8699bef0d62718c052a105a52'),
      ('feed_notes', 'af04f0d0a1d2fbd569bd5f173500d37b'),
      ('notes_home', '43b30ee1f418235cf6c2f541b078ba0a'),
      ('report_item', 'b81c931f7803833be4e0843ca85a408e'),
      ('media_check_claim', '7ca8d65060bbd4d1030f37c1ce9a5eb8'),
      ('media_check_done', 'd597c1876e60f83b0c7733c32763555f'),
      ('media_check_report', 'c7f3c34d25a2935bd7e4e1d61b2c6819')) v(f, h) loop
    select replace(p.prosrc, chr(13), '') into b from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = c.f;
    if b is null or (md5(b) <> c.h and position('210' in b) = 0) then
      raise exception 'STOP: the live text of % is not the text of 204, send this line to Claude. Nothing changed.', c.f; end if;
  end loop;
end $chk$;

insert into public.app_config (key, value) values ('social_notes_public', 'false'::jsonb), ('social_check_private', 'false'::jsonb)
on conflict (key) do nothing;

create table if not exists public.kl_private_checks (   -- one row per PRIVATE photo that was asked about nudity; empty while the switch is off
  id         uuid primary key references public.kl_note_pages(id) on delete cascade,
  item_id    uuid not null,
  owner      uuid not null references public.profiles(id) on delete cascade,
  state      text not null default 'waiting' check (state in ('waiting', 'clean', 'flagged', 'stopped')),
  why        text[],                                  -- nudity | unsure
  tries      smallint not null default 0,
  next_at    timestamptz not null default now(),
  day        date,
  reserved   numeric not null default 0,
  created_at timestamptz not null default now(),
  checked_at timestamptz
);
create index if not exists kl_private_checks_next on public.kl_private_checks (next_at) where state = 'waiting';
create index if not exists kl_private_checks_owner on public.kl_private_checks (owner);
alter table public.kl_private_checks enable row level security;
revoke all on public.kl_private_checks from public, anon, authenticated;

create or replace function public._note_visible(p_user uuid, p_owner uuid, p_public boolean, p_state text)
returns boolean language sql stable security definer set search_path = public as $f$
  -- THE one rule for reading a note. Private = owner only. 210: others see a public note only while social_notes_public is on.
  select case when p_owner = p_user then p_state in ('live', 'hidden')
              else p_public and p_state = 'live' and public._social_on('social_notes_public', p_user) and not public._social_blocked(p_user, p_owner) end
$f$;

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
  if p_public and not public._social_on('social_notes_public', uid) then return jsonb_build_object('ok', false, 'error', 'public_off'); end if;   -- 210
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
  if n.wants_public and not public._social_on('social_notes_public', uid) then      -- 210: closed since the draft was made: it is saved private
    update public.kl_notes set wants_public = false where id = p_note; n.wants_public := false;
  end if;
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
  if not public._social_on('social_notes_public', uid) then return jsonb_build_object('ok', false, 'error', 'public_off'); end if;   -- 210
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

create or replace function public.feed_notes(p_filter text default 'all', p_subject text default null, p_cursor jsonb default null)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
-- 10 public notes: people I follow, then my stream, then the others; newest first inside each.
-- p_filter: all | following | stream. p_cursor = "next" of the page before. My own notes are not in the feed.
declare uid uuid := auth.uid(); e text := public._note_gate(); v_spec int; r record; a jsonb := '[]'::jsonb; nx jsonb; k int := 0;
  c_t int; c_at timestamptz; c_id uuid;
begin
  if e is not null then return jsonb_build_object('ok', false, 'error', e); end if;
  if not public._social_on('social_notes_public', uid) then return jsonb_build_object('ok', false, 'error', 'off'); end if;   -- 210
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
  if not public._social_on('social_notes_public', uid) then return jsonb_build_object('ok', false, 'error', 'off'); end if;   -- 210
  return jsonb_build_object('ok', true, 'folders', coalesce((select jsonb_agg(jsonb_build_object('subject', z.subject, 'n', z.n) order by z.n desc, z.subject)
    from (select n.subject, count(*)::int as n from public.kl_notes n join public.profiles p on p.id = n.owner
           where n.state = 'live' and n.is_public and n.owner <> uid and n.published_at > now() - interval '30 days'
             and p.speciality_id = (select speciality_id from public.profiles where id = uid)
             and not public._social_blocked(uid, n.owner)
           group by n.subject order by count(*) desc, n.subject limit 3) z), '[]'::jsonb));
end
$f$;

create or replace function public.report_item(p_kind text, p_item uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- 3 different students = hidden at once + one Telegram line to the founder. The reporter is never shown to anyone.
-- 210: a report sent by an account younger than 3 days is stored and shown to the admin, but does not count toward the 3. Guests cannot report.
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
  select count(*) into n from public.kl_reports q join public.profiles p on p.id = q.reporter
   where q.item_kind = p_kind and q.item_id = p_item and q.resolved_at is null and q.created_at >= p.created_at + interval '3 days';
  if n >= 3 and public._item_hide(p_kind, p_item) then
    insert into public.kl_social_alerts (item_kind, item_id, reports) values (p_kind, p_item, n);
  end if;
  return jsonb_build_object('ok', true);
end
$f$;

create or replace function public.media_check_claim(p_user uuid default null, p_item uuid default null, p_limit int default 5)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- 210: the round also gives PRIVATE photos ("only": "nudity") while social_check_private is on, after the photos that others wait for.
-- photos to check now, oldest first. p_item + p_user = only this item of this student (just posted); both null = the 15-minute round.
-- The neurons are set aside BEFORE the call, so many calls at once can never pass the limit of the day.
declare v_day date := (now() at time zone 'UTC')::date; d public.kl_photo_check_days; v_max numeric; v_cost numeric; n int; c record; k text; a jsonb := '[]'::jsonb; m int;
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
  if p_item is not null or not exists (select 1 from public.app_config where key = 'social_check_private' and value not in ('false'::jsonb, 'null'::jsonb)) then
    return jsonb_build_object('ok', true, 'files', a); end if;
  -- private photos: with what is left. While something public is open they stop at half of the day, so public photos never wait for them.
  if exists (select 1 from public.app_config where key in ('social_notes_public', 'social_desk') and value not in ('false'::jsonb, 'null'::jsonb)) then v_max := v_max / 2; end if;
  select neurons into d.neurons from public.kl_photo_check_days where day = v_day;
  m := least(n - jsonb_array_length(a), greatest(floor((v_max - d.neurons) / v_cost), 0)::int);
  if m < 1 then return jsonb_build_object('ok', true, 'files', a); end if;
  insert into public.kl_private_checks (id, item_id, owner)      -- also the notes made before the switch was turned on
  select g.id, x.id, x.owner from public.kl_notes x join public.kl_note_pages g on g.note_id = x.id
   where x.state = 'live' and not x.is_public and not x.wants_public and g.state = 'stored'
     and not exists (select 1 from public.kl_private_checks q where q.id = g.id and q.state <> 'stopped')
     and not exists (select 1 from public.kl_photo_checks q where q.id = g.id and q.state <> 'stopped')      -- the full check has its answer
     and public._social_on('social_notes', x.owner) and public._social_on('social_check_private', x.owner)
   order by x.published_at, g.position limit m
  on conflict (id) do update set state = 'waiting', next_at = now() where kl_private_checks.state = 'stopped';
  for c in select q.* from public.kl_private_checks q
            where q.state = 'waiting' and q.next_at <= now() and public._social_on('social_notes', q.owner) and public._social_on('social_check_private', q.owner)
            order by q.next_at, q.created_at, q.id limit m for update skip locked loop
    select g.file_key into k from public.kl_note_pages g join public.kl_notes x on x.id = g.note_id
     where g.id = c.id and g.state = 'stored' and x.state = 'live' and not x.is_public and not x.wants_public;
    if k is null then update public.kl_private_checks set state = 'stopped' where id = c.id; continue; end if;   -- deleted, or it gets the full check
    update public.kl_private_checks set tries = least(c.tries + 1, 1000), next_at = now() + interval '5 minutes' * (2 ^ least(c.tries, 5)),
           day = v_day, reserved = v_cost where id = c.id;
    update public.kl_photo_check_days set neurons = neurons + v_cost, calls = calls + 1 where day = v_day;
    a := a || jsonb_build_object('id', c.id, 'key', k, 'only', 'nudity');
  end loop;
  return jsonb_build_object('ok', true, 'files', a);
end
$f$;

create or replace function public.media_check_done(p_results jsonb)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- p_results = [{"id", "nudity", "face", "personal_info", "unsure", "neurons"}] or [{"id", "error": "failed" | "quota"}].
-- 210: {"id", "only": "nudity", "nudity", "unsure", "neurons"} = a private photo. The answer is only written down: nothing is hidden, sent or deleted.
-- Clean only if all four are exactly false. Anything missing, null or not true/false = unsure = blocked. An error = still waiting.
declare x jsonb; c public.kl_photo_checks; p public.kl_private_checks; w text[]; k text; v_real numeric; out jsonb := '[]'::jsonb; it record; seen uuid[] := '{}'; kinds text[] := '{}'; i int;
begin
  if jsonb_typeof(p_results) is distinct from 'array' or jsonb_array_length(p_results) > 20 then return jsonb_build_object('ok', false, 'error', 'bad_input'); end if;
  for x in select e from jsonb_array_elements(p_results) e order by e ->> 'id' loop
    if coalesce(x ->> 'id', '') !~ '^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$' then continue; end if;
    if x ? 'only' then
      select * into p from public.kl_private_checks where id = (x ->> 'id')::uuid and state = 'waiting' and tries > 0 for update;
      if p.id is null or x ->> 'only' is distinct from 'nudity' then continue; end if;
      if x ? 'error' then
        update public.kl_photo_check_days set errors = errors + 1, stopped = stopped or x ->> 'error' = 'quota' where day = p.day;
        update public.kl_private_checks set reserved = 0 where id = p.id;
        continue;
      end if;
      w := case when x -> 'nudity' = 'true'::jsonb then array['nudity']
                when x -> 'nudity' = 'false'::jsonb and x -> 'unsure' = 'false'::jsonb then null else array['unsure'] end;
      v_real := case when jsonb_typeof(x -> 'neurons') = 'number' and (x ->> 'neurons')::numeric between 0 and 1000 then (x ->> 'neurons')::numeric else p.reserved end;
      update public.kl_private_checks set state = case when w is null then 'clean' else 'flagged' end, why = w, reserved = 0, checked_at = now() where id = p.id;
      update public.kl_photo_check_days set neurons = greatest(neurons - p.reserved + v_real, 0) where day = p.day;
      continue;
    end if;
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
  -- for the founder's daily report: numbers only. 210: private = the private photos (never which one, never whose). today / yesterday = UTC days (the day of the free neurons).
  select jsonb_build_object('limit', (select value from public.app_config where key = 'social.ai_day_limit'),
    'waiting', (select count(*) from public.kl_photo_checks where state = 'waiting'),
    'oldest_waiting_min', (select floor(extract(epoch from now() - min(created_at)) / 60) from public.kl_photo_checks where state = 'waiting'),
    'today', coalesce((select to_jsonb(d) from public.kl_photo_check_days d where d.day = (now() at time zone 'UTC')::date), '{}'::jsonb),
    'yesterday', coalesce((select to_jsonb(d) from public.kl_photo_check_days d where d.day = (now() at time zone 'UTC')::date - 1), '{}'::jsonb),
    'private', (select jsonb_build_object('waiting', count(*) filter (where q.state = 'waiting'), 'clean', count(*) filter (where q.state = 'clean'),
                       'nudity', count(*) filter (where q.why @> array['nudity']), 'unsure', count(*) filter (where q.why @> array['unsure'])) from public.kl_private_checks q))
$f$;

commit;

select
  (select count(*) from public.app_config where key in ('social_notes_public', 'social_check_private') and value = 'false'::jsonb) = 2 as switches_off,
  (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and position('210' in p.prosrc) > 0
     and p.proname in ('_note_visible', 'note_begin', 'note_publish', 'note_set_public', 'feed_notes', 'notes_home', 'report_item', 'media_check_claim', 'media_check_done', 'media_check_report')) as functions,
  (select bool_and(not has_function_privilege('anon', p.oid, 'execute')
     and has_function_privilege('authenticated', p.oid, 'execute') = (p.proname in ('note_begin', 'note_publish', 'note_set_public', 'feed_notes', 'notes_home', 'report_item'))
     and (p.proname not like 'media%' or has_function_privilege('service_role', p.oid, 'execute')))
     from pg_proc p where p.pronamespace = 'public'::regnamespace
      and p.proname in ('_note_visible', 'note_begin', 'note_publish', 'note_set_public', 'feed_notes', 'notes_home', 'report_item', 'media_check_claim', 'media_check_done', 'media_check_report')) as rights_ok,
  (select c.relrowsecurity and not has_table_privilege('authenticated', c.oid, 'select') and not has_table_privilege('anon', c.oid, 'select')
     from pg_class c where c.oid = 'public.kl_private_checks'::regclass) as table_closed;
