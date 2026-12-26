-- 200_BUDDY.sql  (Social Phase 1: Study Buddy + block, founder decisions 24 Dec 2026, HANDOVER_SOCIAL.md)
--
-- What it does (only NEW things; no DROP, no row deleted, no existing function changed):
--   1) app_config: the social switches, all false (never overwritten later).
--   2) New tables (RLS on, no policy: students reach them only through the functions below):
--      kl_buddy_invites, kl_buddy_tries, kl_buddy_pairs, kl_buddy_days, kl_buddy_nudges, kl_buddy_seen.
--   3) Student functions: buddy_create_invite, buddy_preview, buddy_accept, buddy_list, buddy_nudge, buddy_leave,
--      buddy_block, buddy_seen. They answer {"ok": false, "error": "off"} while social_buddy is false.
--      A student sees of the other ONLY: username, stream, studied today yes/no, the common flame. Never an id.
--   4) Server function: buddy_nightly (kl-push, after the streak close).
--   5) One new trigger on blocked_users: a block, wherever it comes from, ends the pair (silently).
-- Limits in the database: code 48 h, 1 use, 3 codes a day, 3 active buddies, 10 wrong codes a day, 1 nudge per
-- sender, pair and day.
-- "Studied" = _buddy_studied, its OWN rule: Daily 5, or 1 lesson, or 5 answers, or 5 cards, or 1 Night Battle. It does
-- not read streak_rule, so a later switch to "qualify" does not change the flame.
-- STOPS (changes nothing) if a table or column it needs is missing. Safe to run twice.
-- Test: 201_TEST_BUDDY.sql. Rollback: 200_ROLLBACK_BUDDY.sql (only if the advisor asks).
-- Expected result (last select): tables = 6 | student_functions = 8 | flags_off = true | students_blocked = true | ready = true

begin;
set local lock_timeout = '5s';

do $chk$
declare c record;
begin
  for c in select * from (values
      ('profiles', 'id'), ('profiles', 'username'), ('app_config', 'value'), ('blocked_users', 'blocker_id'),
      ('blocked_users', 'blocked_id'), ('study_daily', 'answers'), ('study_daily', 'episodes'),
      ('study_daily', 'cards_reviewed'), ('kl_daily5_results', 'day'), ('live_results', 'created_at'),
      ('kl_streak_pause_days', 'day')) v(t, col) loop
    if not exists (select 1 from information_schema.columns x
                    where x.table_schema = 'public' and x.table_name = c.t and x.column_name = c.col) then
      raise exception 'STOP: %.% is missing, send this line to Claude. Nothing changed.', c.t, c.col;
    end if;
  end loop;
  if to_regprocedure('public._is_guest()') is null or to_regprocedure('public._notif_stream(uuid)') is null
     or to_regprocedure('public.algiers_today()') is null then
    raise exception 'STOP: a function 200 needs is missing (_is_guest / _notif_stream / algiers_today), send this line to Claude. Nothing changed.';
  end if;
end $chk$;

-- 1) switches. true = everyone, ["sha256:..."] = only these accounts (same rule as the app), false = off.
insert into public.app_config (key, value) values
  ('social_buddy', 'false'::jsonb), ('social_notes', 'false'::jsonb), ('social_desk', 'false'::jsonb),
  ('social_follow', 'false'::jsonb), ('show_follower_count', 'false'::jsonb)
on conflict (key) do nothing;

-- 2) tables
create table if not exists public.kl_buddy_invites (
  code       text primary key check (code ~ '^FH-[A-HJ-NP-Z2-9]{6}$'),
  owner      uuid not null references public.profiles(id) on delete cascade,
  day        date not null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  used_by    uuid references public.profiles(id) on delete set null,
  used_at    timestamptz
);
create index if not exists kl_buddy_invites_owner on public.kl_buddy_invites (owner, day);

create table if not exists public.kl_buddy_tries (
  user_id uuid not null references public.profiles(id) on delete cascade,
  day     date not null,
  n       smallint not null default 0,
  primary key (user_id, day)
);

create table if not exists public.kl_buddy_pairs (
  id             uuid primary key default gen_random_uuid(),
  user_a         uuid not null references public.profiles(id) on delete cascade,
  user_b         uuid not null references public.profiles(id) on delete cascade,
  flame          int not null default 0 check (flame >= 0),
  best_flame     int not null default 0 check (best_flame >= 0),
  first_day      date not null,                 -- first day that counts = the day after the pair starts
  closed_through date,                          -- last day the night job has closed
  created_at     timestamptz not null default now(),
  ended_at       timestamptz,
  end_reason     text check (end_reason in ('left', 'blocked')),
  check (user_a < user_b)
);
-- one ACTIVE pair per two students; two friends who stopped can start again
create unique index if not exists kl_buddy_pairs_active on public.kl_buddy_pairs (user_a, user_b) where ended_at is null;
create index if not exists kl_buddy_pairs_b on public.kl_buddy_pairs (user_b) where ended_at is null;

create table if not exists public.kl_buddy_days (
  pair_id      uuid not null references public.kl_buddy_pairs(id) on delete cascade,
  day          date not null,
  a_studied    boolean not null,
  b_studied    boolean not null,
  result       text not null check (result in ('kept', 'rest', 'broken', 'none', 'pause')),
  flame_before int not null,
  flame_after  int not null,
  primary key (pair_id, day)
);

create table if not exists public.kl_buddy_nudges (
  id         bigint generated always as identity primary key,
  pair_id    uuid not null references public.kl_buddy_pairs(id) on delete cascade,
  from_user  uuid not null references public.profiles(id) on delete cascade,
  to_user    uuid not null references public.profiles(id) on delete cascade,
  day        date not null,
  created_at timestamptz not null default now(),
  state      text not null default 'new' check (state in ('new', 'sent', 'skipped')),
  reason     text check (length(reason) <= 40),
  sent_at    timestamptz,
  unique (pair_id, from_user, day)
);
create index if not exists kl_buddy_nudges_new on public.kl_buddy_nudges (day) where state = 'new';

create table if not exists public.kl_buddy_seen (
  pair_id   uuid not null references public.kl_buddy_pairs(id) on delete cascade,
  user_id   uuid not null references public.profiles(id) on delete cascade,
  kept_on   date,
  broken_on date,
  milestone smallint not null default 0,
  primary key (pair_id, user_id)
);

alter table public.kl_buddy_invites enable row level security;   -- no policy: functions only
alter table public.kl_buddy_tries enable row level security;
alter table public.kl_buddy_pairs enable row level security;
alter table public.kl_buddy_days enable row level security;
alter table public.kl_buddy_nudges enable row level security;
alter table public.kl_buddy_seen enable row level security;
revoke all on public.kl_buddy_invites, public.kl_buddy_tries, public.kl_buddy_pairs, public.kl_buddy_days,
              public.kl_buddy_nudges, public.kl_buddy_seen from public, anon, authenticated;

-- 3) helpers (nobody can call them directly)
create or replace function public._social_on(p_flag text, p_user uuid)
returns boolean language sql stable security definer set search_path = public as $f$
  -- same rule as the app (phase2_flags.dart flagOn): true, or a list with the id or its sha256 fingerprint
  select coalesce((select case jsonb_typeof(c.value)
                            when 'boolean' then c.value = 'true'::jsonb
                            when 'array' then p_user is not null and (c.value ? p_user::text
                                 or c.value ? ('sha256:' || encode(sha256(convert_to(p_user::text, 'UTF8')), 'hex')))
                            else false end
                     from public.app_config c where c.key = p_flag), false)
$f$;

create or replace function public._social_blocked(p_a uuid, p_b uuid)
returns boolean language sql stable security definer set search_path = public as $f$
  select exists (select 1 from public.blocked_users b
                  where (b.blocker_id = p_a and b.blocked_id = p_b) or (b.blocker_id = p_b and b.blocked_id = p_a))
$f$;

create or replace function public._social_gate(p_flag text)
returns text language sql stable security definer set search_path = public as $f$
  -- null = may go on, else the error to answer
  select case when auth.uid() is null then 'signed_out'
              when not public._social_on(p_flag, auth.uid()) then 'off'
              when public._is_guest() then 'guest'
              when not exists (select 1 from public.profiles p where p.id = auth.uid() and nullif(p.username, '') is not null)
                then 'no_username' end
$f$;

create or replace function public._buddy_studied(p_user uuid, p_day date)
returns boolean language sql stable security definer set search_path = public as $f$
  select exists (select 1 from public.study_daily d where d.user_id = p_user and d.day = p_day
                  and (d.episodes >= 1 or d.answers >= 5 or d.cards_reviewed >= 5))
      or exists (select 1 from public.kl_daily5_results r where r.user_id = p_user and r.day = p_day)
      or exists (select 1 from public.live_results l where l.user_id = p_user
                  and l.created_at >= (p_day::timestamp at time zone 'Africa/Algiers')
                  and l.created_at < ((p_day + 1)::timestamp at time zone 'Africa/Algiers'))
$f$;

create or replace function public._buddy_count(p_user uuid)
returns int language sql stable security definer set search_path = public as $f$
  select count(*)::int from public.kl_buddy_pairs where ended_at is null and p_user in (user_a, user_b)
$f$;

create or replace function public._buddy_check(p_uid uuid, p_code text)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
-- {"owner": uuid} or {"error": ...}. A blocked student gets the same answer as a wrong code (never tells).
declare i public.kl_buddy_invites;
begin
  select * into i from public.kl_buddy_invites where code = p_code;
  if i.code is null or i.used_at is not null or i.expires_at <= now() or public._social_blocked(p_uid, i.owner) then
    return jsonb_build_object('error', 'bad_code');
  end if;
  if i.owner = p_uid then return jsonb_build_object('error', 'own_code'); end if;
  if exists (select 1 from public.kl_buddy_pairs p where p.ended_at is null
              and p.user_a = least(p_uid, i.owner) and p.user_b = greatest(p_uid, i.owner)) then
    return jsonb_build_object('error', 'already');
  end if;
  if public._buddy_count(p_uid) >= 3 then return jsonb_build_object('error', 'full_me'); end if;
  if public._buddy_count(i.owner) >= 3 then return jsonb_build_object('error', 'full_them'); end if;
  return jsonb_build_object('owner', i.owner, 'expires_at', i.expires_at);
end
$f$;

create or replace function public._buddy_code(p_code text)
returns text language sql immutable set search_path = public as $f$
  -- "fh abc234", "ABC234", "FH-ABC234" -> FH-ABC234 (the code alphabet has no I, O, 0, 1)
  select 'FH-' || regexp_replace(regexp_replace(upper(left(coalesce(p_code, ''), 40)), '[^A-Z0-9]', '', 'g'), '^FH(?=.{6}$)', '')
$f$;

create or replace function public._buddy_tries_used(p_uid uuid)
returns boolean language sql stable security definer set search_path = public as $f$
  select coalesce((select n >= 10 from public.kl_buddy_tries where user_id = p_uid and day = public.algiers_today()), false)
$f$;

create or replace function public._buddy_wrong(p_uid uuid)
returns void language sql security definer set search_path = public as $f$
  insert into public.kl_buddy_tries as t (user_id, day, n) values (p_uid, public.algiers_today(), 1)
  on conflict (user_id, day) do update set n = least(t.n + 1, 1000)
$f$;

create or replace function public._buddy_lock(p_a uuid, p_b uuid)
returns void language plpgsql security definer set search_path = public as $f$
-- two accepts at the same moment wait for each other (always the same order: no deadlock)
begin
  perform pg_advisory_xact_lock(hashtextextended('kl_buddy:' || least(p_a, p_b)::text, 0));
  if p_a <> p_b then perform pg_advisory_xact_lock(hashtextextended('kl_buddy:' || greatest(p_a, p_b)::text, 0)); end if;
end
$f$;

-- 4) student functions (auth.uid() only, never a user id as input or output)
create or replace function public.buddy_create_invite()
returns jsonb language plpgsql security definer set search_path = public as $f$
declare
  uid uuid := auth.uid(); why text := public._social_gate('social_buddy'); n int; v text; b bytea; i int; t int;
  abc constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  today date := public.algiers_today();
begin
  if why is not null then return jsonb_build_object('ok', false, 'error', why); end if;
  perform public._buddy_lock(uid, uid);
  if public._buddy_count(uid) >= 3 then return jsonb_build_object('ok', false, 'error', 'full_me'); end if;
  select count(*) into n from public.kl_buddy_invites where owner = uid and day = today;
  if n >= 3 then return jsonb_build_object('ok', false, 'error', 'daily_limit'); end if;
  for t in 1..10 loop
    b := uuid_send(gen_random_uuid());          -- bytes 0-5 of a v4 uuid are fully random; 32 letters = no bias
    v := 'FH-';
    for i in 0..5 loop v := v || substr(abc, (get_byte(b, i) & 31) + 1, 1); end loop;
    insert into public.kl_buddy_invites (code, owner, day, expires_at) values (v, uid, today, now() + interval '48 hours')
    on conflict (code) do nothing;
    if found then
      return jsonb_build_object('ok', true, 'code', v, 'expires_at', now() + interval '48 hours', 'left_today', 2 - n);
    end if;
  end loop;
  return jsonb_build_object('ok', false, 'error', 'try_again');
end
$f$;

create or replace function public.buddy_preview(p_code text)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- the accept screen: username + stream of the inviter, nothing else
declare uid uuid := auth.uid(); why text := public._social_gate('social_buddy'); r jsonb;
begin
  if why is not null then return jsonb_build_object('ok', false, 'error', why); end if;
  if public._buddy_tries_used(uid) then return jsonb_build_object('ok', false, 'error', 'too_many_tries'); end if;
  r := public._buddy_check(uid, public._buddy_code(p_code));
  if r ->> 'error' = 'bad_code' then perform public._buddy_wrong(uid); end if;
  if r ? 'error' then return jsonb_build_object('ok', false, 'error', r ->> 'error'); end if;
  return (select jsonb_build_object('ok', true, 'code', public._buddy_code(p_code), 'nickname', p.username,
                 'stream', public._notif_stream(p.id), 'expires_at', r -> 'expires_at')
            from public.profiles p where p.id = (r ->> 'owner')::uuid);
end
$f$;

create or replace function public.buddy_accept(p_code text)
returns jsonb language plpgsql security definer set search_path = public as $f$
declare uid uuid := auth.uid(); why text := public._social_gate('social_buddy'); r jsonb; o uuid; v_id uuid;
  v_code text := public._buddy_code(p_code);
begin
  if why is not null then return jsonb_build_object('ok', false, 'error', why); end if;
  if public._buddy_tries_used(uid) then return jsonb_build_object('ok', false, 'error', 'too_many_tries'); end if;
  select owner into o from public.kl_buddy_invites where code = v_code;
  perform public._buddy_lock(uid, coalesce(o, uid));
  r := public._buddy_check(uid, v_code);         -- checked again AFTER the lock
  if r ->> 'error' = 'bad_code' then perform public._buddy_wrong(uid); end if;
  if r ? 'error' then return jsonb_build_object('ok', false, 'error', r ->> 'error'); end if;
  update public.kl_buddy_invites set used_by = uid, used_at = now() where code = v_code and used_at is null;
  if not found then return jsonb_build_object('ok', false, 'error', 'bad_code'); end if;
  insert into public.kl_buddy_pairs (user_a, user_b, first_day)
  values (least(uid, o), greatest(uid, o), public.algiers_today() + 1) returning id into v_id;
  return jsonb_build_object('ok', true, 'pair', v_id);
end
$f$;

create or replace function public.buddy_list()
returns jsonb language plpgsql stable security definer set search_path = public as $f$
-- Everything the Buddy card and page need, in ONE call. moments = the sheets to show now (see buddy_seen).
--   kept      both studied today (once a day)
--   milestone the biggest of 7/14/30/50/66 reached and not yet shown for this pair
--   broken    the flame went out; only when the day is FINAL (the night job re-checks the last 2 days for late syncs)
-- While a break is not final: "checking": true and "flame" keeps the number from before.
declare uid uuid := auth.uid(); why text := public._social_gate('social_buddy'); today date := public.algiers_today();
  mine boolean; list jsonb := '[]'::jsonb; mo jsonb := '[]'::jsonb; r record; bs boolean; f int; chk boolean; v_both boolean;
  m int; nud boolean; brk record;
begin
  if why is not null then return jsonb_build_object('ok', false, 'error', why); end if;
  mine := public._buddy_studied(uid, today);
  for r in select p.*, o.id as other, o.username, coalesce(s.milestone, 0) as seen_m, s.kept_on, s.broken_on
             from public.kl_buddy_pairs p
             join public.profiles o on o.id = case when p.user_a = uid then p.user_b else p.user_a end
             left join public.kl_buddy_seen s on s.pair_id = p.id and s.user_id = uid
            where p.ended_at is null and uid in (p.user_a, p.user_b) order by p.created_at, p.id loop
    bs := public._buddy_studied(r.other, today);
    v_both := mine and bs and today >= r.first_day
            and not exists (select 1 from public.kl_streak_pause_days x where x.day = today);
    select d.day, d.flame_before into brk from public.kl_buddy_days d
     where d.pair_id = r.id and d.result = 'broken' order by d.day desc limit 1;
    chk := brk.day is not null and brk.day > r.closed_through - 2 and r.flame = 0;
    f := case when chk then brk.flame_before else r.flame end + case when v_both then 1 else 0 end;
    nud := exists (select 1 from public.kl_buddy_nudges n where n.pair_id = r.id and n.from_user = uid and n.day = today);
    list := list || jsonb_build_object('pair', r.id, 'nickname', r.username, 'stream', public._notif_stream(r.other),
      'flame', f, 'best', greatest(r.best_flame, f), 'checking', chk, 'starts_tomorrow', today < r.first_day,
      'buddy_studied', bs, 'both_today', v_both,
      'rest_used', exists (select 1 from public.kl_buddy_days d where d.pair_id = r.id and d.result = 'rest'
                            and d.day >= date_trunc('week', today::timestamp)::date),
      'can_nudge', mine and not bs and not nud, 'nudged', nud,
      -- this week, Monday first: both | one | none | rest | pause | today | "" (not started, or still to come)
      'week', (select jsonb_agg(case
                 when g.x = today then case when v_both then 'both' else 'today' end
                 when d.result = 'kept' then 'both' when d.result in ('rest', 'pause') then d.result
                 when d.a_studied or d.b_studied then 'one' when d.day is not null then 'none' else '' end order by g.x)
               from (select date_trunc('week', today::timestamp)::date + i as x from generate_series(0, 6) i) g
               left join public.kl_buddy_days d on d.pair_id = r.id and d.day = g.x and g.x < today));
    m := (select max(x) from unnest(array[7, 14, 30, 50, 66]) x where x <= f);
    if m is not null and m > r.seen_m and not chk then
      mo := mo || jsonb_build_object('type', 'milestone', 'pair', r.id, 'nickname', r.username, 'n', m, 'flame', f);
    elsif v_both and r.kept_on is distinct from today then
      mo := mo || jsonb_build_object('type', 'kept', 'pair', r.id, 'nickname', r.username, 'flame', f);
    elsif brk.day is not null and brk.day <= r.closed_through - 2 and brk.day >= today - 14
          and (r.broken_on is null or r.broken_on < brk.day) then
      mo := mo || jsonb_build_object('type', 'broken', 'pair', r.id, 'nickname', r.username, 'best', r.best_flame,
                                     'flame', f);
    end if;
  end loop;
  return jsonb_build_object('ok', true, 'today', today, 'me_studied', mine, 'buddies', list, 'moments', mo,
    'codes', coalesce((select jsonb_agg(jsonb_build_object('code', i.code, 'expires_at', i.expires_at) order by i.created_at desc)
                         from public.kl_buddy_invites i where i.owner = uid and i.used_at is null and i.expires_at > now()), '[]'::jsonb),
    'codes_left', greatest(3 - (select count(*) from public.kl_buddy_invites i where i.owner = uid and i.day = today), 0));
end
$f$;

create or replace function public.buddy_seen(p_pair uuid, p_type text, p_n int default null)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- the sheet was shown on one phone: never again on another one
declare uid uuid := auth.uid(); why text := public._social_gate('social_buddy'); today date := public.algiers_today();
begin
  if why is not null then return jsonb_build_object('ok', false, 'error', why); end if;
  if p_type is null or p_type not in ('kept', 'milestone', 'broken')
     or (p_type = 'milestone' and (p_n is null or p_n not in (7, 14, 30, 50, 66))) then
    return jsonb_build_object('ok', false, 'error', 'bad_type');
  end if;
  if not exists (select 1 from public.kl_buddy_pairs where id = p_pair and uid in (user_a, user_b)) then
    return jsonb_build_object('ok', false, 'error', 'not_found');
  end if;
  insert into public.kl_buddy_seen as s (pair_id, user_id, kept_on, broken_on, milestone)
  values (p_pair, uid, case when p_type in ('kept', 'milestone') then today end,
          case when p_type = 'broken' then (select max(d.day) from public.kl_buddy_days d join public.kl_buddy_pairs q on q.id = d.pair_id
                 where d.pair_id = p_pair and d.result = 'broken' and d.day <= q.closed_through - 2) end,
          case when p_type = 'milestone' then p_n else 0 end)
  on conflict (pair_id, user_id) do update set
    kept_on = coalesce(excluded.kept_on, s.kept_on), broken_on = coalesce(excluded.broken_on, s.broken_on),
    milestone = greatest(s.milestone, excluded.milestone);
  return jsonb_build_object('ok', true);
end
$f$;

create or replace function public.buddy_nudge(p_pair uuid)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- "Encourager": only when I studied today and my buddy did not; once per day and pair. The push itself is sent by
-- kl-push (SQL 202), only if the buddy switched it on. The sender is never told whether it was delivered.
declare uid uuid := auth.uid(); why text := public._social_gate('social_buddy'); o uuid; today date := public.algiers_today();
begin
  if why is not null then return jsonb_build_object('ok', false, 'error', why); end if;
  select case when user_a = uid then user_b else user_a end into o from public.kl_buddy_pairs
   where id = p_pair and ended_at is null and uid in (user_a, user_b);
  if o is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if not public._buddy_studied(uid, today) then return jsonb_build_object('ok', false, 'error', 'study_first'); end if;
  if public._buddy_studied(o, today) then return jsonb_build_object('ok', false, 'error', 'already_studied'); end if;
  insert into public.kl_buddy_nudges (pair_id, from_user, to_user, day) values (p_pair, uid, o, today)
  on conflict (pair_id, from_user, day) do nothing;
  if not found then return jsonb_build_object('ok', false, 'error', 'already_nudged'); end if;
  return jsonb_build_object('ok', true);
end
$f$;

create or replace function public.buddy_leave(p_pair uuid)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- silent: nobody is told. Works for guests and with the switch off too (a student can always leave).
declare uid uuid := auth.uid();
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  update public.kl_buddy_pairs set ended_at = now(), end_reason = 'left'
   where id = p_pair and ended_at is null and uid in (user_a, user_b);
  if not found then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  return jsonb_build_object('ok', true);
end
$f$;

create or replace function public.buddy_block(p_pair uuid)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- block my buddy (also after the pair ended). Uses the existing blocked_users table; the trigger below ends the pair.
declare uid uuid := auth.uid(); o uuid;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  select case when user_a = uid then user_b else user_a end into o from public.kl_buddy_pairs
   where id = p_pair and uid in (user_a, user_b);
  if o is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  insert into public.blocked_users (blocker_id, blocked_id)
  select uid, o where not exists (select 1 from public.blocked_users b where b.blocker_id = uid and b.blocked_id = o);
  return jsonb_build_object('ok', true);
end
$f$;

create or replace function public._buddy_on_block() returns trigger
language plpgsql security definer set search_path = public as $f$
begin
  update public.kl_buddy_pairs set ended_at = now(), end_reason = 'blocked'
   where ended_at is null and user_a = least(new.blocker_id, new.blocked_id) and user_b = greatest(new.blocker_id, new.blocked_id);
  return new;
end
$f$;
create or replace trigger trg_buddy_on_block after insert on public.blocked_users
  for each row execute function public._buddy_on_block();
alter table public.blocked_users enable trigger trg_buddy_on_block;   -- (200_ROLLBACK switches it off)

-- 5) the night job (kl-push, after 00:05 Algiers, after the streak close)
create or replace function public.buddy_nightly(p_day date default null, p_limit int default 500)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- Closes [p_day] (default yesterday) for up to p_limit active pairs; "more": true = call again. A second call for the
-- same day changes nothing. Missed nights are caught up. The last 2 days are counted AGAIN, so a student who
-- studied offline and synced late gets the flame back; a day older than that is final.
-- Rule per day: pause day = nothing; both studied = +1 (kept); flame already 0 = none; no rest day used this
-- week (Mon-Sun) = rest (flame unchanged); else broken (flame 0). best_flame never goes down.
declare
  y date := (now() at time zone 'Africa/Algiers')::date - 1; dd date := coalesce(p_day, y); p public.kl_buddy_pairs;
  d date; f0 int; f int; best int; a boolean; b boolean; res text; from_d date; n int := 0; cnt jsonb := '{}'::jsonb;
  lim int := least(greatest(coalesce(p_limit, 500), 1), 2000);
begin
  if dd > y then return jsonb_build_object('ok', false, 'error', 'day_not_over'); end if;
  for p in select * from public.kl_buddy_pairs x
            where x.ended_at is null and x.first_day <= dd and (x.closed_through is null or x.closed_through < dd)
            order by x.id limit lim for update skip locked loop
    from_d := greatest(p.first_day, least(coalesce(p.closed_through + 1, p.first_day), dd - 2));
    f := coalesce((select x.flame_after from public.kl_buddy_days x where x.pair_id = p.id and x.day = from_d - 1), 0);
    best := p.best_flame; d := from_d;
    while d <= dd loop
      a := public._buddy_studied(p.user_a, d); b := public._buddy_studied(p.user_b, d); f0 := f;
      if exists (select 1 from public.kl_streak_pause_days x where x.day = d) then res := 'pause';
      elsif a and b then res := 'kept'; f := f + 1;
      elsif f = 0 then res := 'none';
      elsif not exists (select 1 from public.kl_buddy_days x where x.pair_id = p.id and x.result = 'rest'
                         and x.day >= date_trunc('week', d::timestamp)::date and x.day < d) then res := 'rest';
      else res := 'broken'; f := 0; end if;
      insert into public.kl_buddy_days (pair_id, day, a_studied, b_studied, result, flame_before, flame_after)
      values (p.id, d, a, b, res, f0, f)
      on conflict (pair_id, day) do update set a_studied = excluded.a_studied, b_studied = excluded.b_studied,
        result = excluded.result, flame_before = excluded.flame_before, flame_after = excluded.flame_after;
      best := greatest(best, f); d := d + 1;
    end loop;
    update public.kl_buddy_pairs set flame = f, best_flame = best, closed_through = dd where id = p.id;
    n := n + 1; cnt := jsonb_set(cnt, array[res], to_jsonb(coalesce((cnt ->> res)::int, 0) + 1));
  end loop;
  return jsonb_build_object('ok', true, 'day', dd, 'pairs', n, 'results', cnt, 'more', n >= lim);
end
$f$;

-- 6) who may call what
do $g$
declare f text;
begin
  foreach f in array array['_social_on(text, uuid)', '_social_blocked(uuid, uuid)', '_social_gate(text)',
      '_buddy_studied(uuid, date)', '_buddy_count(uuid)', '_buddy_check(uuid, text)', '_buddy_code(text)',
      '_buddy_tries_used(uuid)', '_buddy_wrong(uuid)', '_buddy_lock(uuid, uuid)', '_buddy_on_block()'] loop
    execute 'revoke all on function public.' || f || ' from public, anon, authenticated';
  end loop;
  foreach f in array array['buddy_create_invite()', 'buddy_preview(text)', 'buddy_accept(text)', 'buddy_list()',
      'buddy_seen(uuid, text, int)', 'buddy_nudge(uuid)', 'buddy_leave(uuid)', 'buddy_block(uuid)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
  revoke all on function public.buddy_nightly(date, int) from public, anon, authenticated;
  grant execute on function public.buddy_nightly(date, int) to service_role;
end $g$;

commit;

-- Check (read only)
select
  (select count(*) from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r' and relrowsecurity
     and relname in ('kl_buddy_invites', 'kl_buddy_tries', 'kl_buddy_pairs', 'kl_buddy_days', 'kl_buddy_nudges', 'kl_buddy_seen')) as tables,
  (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('buddy_create_invite',
     'buddy_preview', 'buddy_accept', 'buddy_list', 'buddy_seen', 'buddy_nudge', 'buddy_leave', 'buddy_block')
     and has_function_privilege('authenticated', p.oid, 'execute')) as student_functions,
  (select bool_and(value = 'false'::jsonb) from public.app_config
    where key in ('social_buddy', 'social_notes', 'social_desk', 'social_follow', 'show_follower_count')) as flags_off,
  not has_function_privilege('authenticated', 'public.buddy_nightly(date, int)', 'execute')
    and not has_table_privilege('authenticated', 'public.kl_buddy_pairs', 'select')
    and not has_function_privilege('anon', 'public.buddy_list()', 'execute') as students_blocked,
  exists (select 1 from pg_trigger where tgname = 'trg_buddy_on_block') as ready;
