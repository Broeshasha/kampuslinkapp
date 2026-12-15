-- 151_NOTIF_V2_SCHEMA_APP.sql  (Notifications V2, founder + advisor 10 Dec 2026: NOTIF_V2_DECISIONS.md, design 3 + 7)
--
-- What it does (only NEW things; nothing deleted, no DROP; Play 1.4.0 keeps working exactly as today):
--   1) push_tokens: 6 new EMPTY columns (notif_v, app_build, lang, notif_perm, blocked_channels, last_seen_at).
--      1.4.0's register_push_token is NOT changed (checked below): its tokens keep notif_v = null = "old app".
--   2) New tables (RLS on, no policy, students cannot read them): kl_notif_prefs (the 5 switches + pause 1 week +
--      study time), kl_notif_state (server back-off), kl_notif_sends (one row per notification decision: the log),
--      kl_broadcasts (founder announcements), kl_notif_admins (founder role; filled by 155).
--   3) app_config notif_v2 = {"mode": "off", ...}: V2 sends NOTHING until 157 (mode on). Never overwritten later.
--   4) App functions for the NEW build only (signed-in students, own rows only):
--      register_push_token_v2, get_notif_prefs, set_notif_prefs, notif_events.
-- STOPS (changes nothing) if register_push_token is not the live 1.4.0 text (md5 from SQL 150).
-- Safe to run twice. Test: 152_TEST_NOTIF_V2_SCHEMA_APP.sql. Rollback: 151_ROLLBACK_NOTIF_V2_SCHEMA_APP.sql.
-- Expected result (last select): tables = 5 | token_columns = 6 | mode_off = true | app_functions = 4 | v140_untouched = true | ready = true

begin;

do $chk$
declare h text;
begin
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname = 'register_push_token';
  if h is distinct from 'ee2d74da3aa5f254820707b94fe2881e' then
    raise exception 'STOP: register_push_token changed (md5 %), send this line to Claude. Nothing changed.', h;
  end if;
  if to_regclass('public.push_tokens') is null or to_regclass('public.profiles') is null
     or to_regclass('public.app_config') is null or to_regclass('public.kl_nb_reminders') is null
     or to_regclass('public.user_reminder_state') is null then
    raise exception 'STOP: a table 151 needs is missing (push_tokens / profiles / app_config / kl_nb_reminders / user_reminder_state), send this line to Claude. Nothing changed.';
  end if;
  -- a column that already exists with another type would be skipped silently by "add column if not exists"
  if exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'push_tokens'
              and (c.column_name, c.data_type) in (('notif_v', 'integer'), ('app_build', 'text'), ('lang', 'integer'),
                   ('notif_perm', 'text'), ('blocked_channels', 'text'), ('last_seen_at', 'text'))) then
    raise exception 'STOP: push_tokens already has a V2 column with another type, send this line to Claude. Nothing changed.';
  end if;
end $chk$;

-- 1) push_tokens: new nullable columns (null = the old app wrote this token)
alter table public.push_tokens add column if not exists notif_v smallint;
alter table public.push_tokens add column if not exists app_build int;
alter table public.push_tokens add column if not exists lang text;
alter table public.push_tokens add column if not exists notif_perm boolean;
alter table public.push_tokens add column if not exists blocked_channels text[];
alter table public.push_tokens add column if not exists last_seen_at timestamptz;
do $c$ begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.push_tokens'::regclass and conname = 'push_tokens_lang_v2_check') then
    alter table public.push_tokens add constraint push_tokens_lang_v2_check check (lang is null or lang in ('ar', 'fr', 'en'));
  end if;
end $c$;
create index if not exists push_tokens_v3 on public.push_tokens (user_id) where notif_v >= 3;

-- 2) tables
create table if not exists public.kl_notif_prefs (
  user_id       uuid primary key references public.profiles(id) on delete cascade,
  study         boolean not null default true,
  channels      boolean not null default true,
  nb            boolean not null default true,
  challenges    boolean not null default true,
  announcements boolean not null default true,
  paused_until  timestamptz,
  study_time    text check (study_time ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'),
  updated_at    timestamptz not null default now()
);
create index if not exists kl_notif_prefs_updated on public.kl_notif_prefs (updated_at);

create table if not exists public.kl_notif_state (
  user_id          uuid primary key references public.profiles(id) on delete cascade,
  ignored_in_row   smallint not null default 0,
  paused_until     date,
  stopped_on       date,
  fresh_start_on   date,
  ladder_step      smallint not null default 0 check (ladder_step between 0 and 4),
  study_minute_ema smallint check (study_minute_ema between 0 and 1439),
  ema_day          date,
  updated_at       timestamptz not null default now()
);

create table if not exists public.kl_notif_sends (
  id             bigint generated always as identity primary key,
  user_id        uuid not null references public.profiles(id) on delete cascade,
  day            date not null,
  kind           text not null check (kind in ('study', 'channels', 'broadcast', 'nb', 'challenge', 'test')),
  seq            smallint not null default 1 check (seq between 1 and 9),
  form           text check (form is null or form ~ '^[a-z0-9_]{1,30}$'),
  planner        text not null default 'rules_v1' check (length(planner) <= 30),
  planned_minute smallint check (planned_minute between 0 and 1439),
  exact_at       timestamptz,
  status         text not null check (status in ('planned', 'queued', 'sent', 'failed', 'skipped', 'held', 'expired')),
  reason         text check (length(reason) <= 40),
  variant_id     text check (length(variant_id) <= 60),
  lang           text check (lang is null or lang in ('ar', 'fr', 'en')),
  ref            text check (length(ref) <= 80),
  params         jsonb check (params is null or length(params::text) <= 600),
  features       jsonb check (features is null or length(features::text) <= 600),
  tokens         smallint,
  tokens_ok      smallint,
  tokens_legacy  smallint,
  attempts       smallint not null default 0,
  error          text check (length(error) <= 60),
  test           boolean not null default false,
  created_at     timestamptz not null default now(),
  queued_at      timestamptz,
  sent_at        timestamptz,
  opened_at      timestamptz,
  dismissed_at   timestamptz,
  received_at    timestamptz,
  studied_2h     boolean
);
create unique index if not exists kl_notif_sends_one on public.kl_notif_sends (user_id, day, kind, seq) where not test;
create index if not exists kl_notif_sends_due on public.kl_notif_sends (day, status, planned_minute) where status in ('planned', 'queued');
create index if not exists kl_notif_sends_user_day on public.kl_notif_sends (user_id, day);
create index if not exists kl_notif_sends_stats on public.kl_notif_sends (day, kind, status);

create table if not exists public.kl_broadcasts (
  id           bigint generated always as identity primary key,
  title        jsonb not null,
  body         jsonb not null,
  route        text check (route is null or route ~ '^/[A-Za-z0-9/_?=&,.%:-]{0,199}$'),
  audience     jsonb not null default '{"all": true}'::jsonb,
  starts_at    timestamptz not null,
  ends_at      timestamptz not null,
  push         boolean not null default true,
  card         boolean not null default true,
  status       text not null default 'draft' check (status in ('draft', 'scheduled', 'sending', 'done', 'cancelled')),
  preview_n    int,
  confirmed_n  int,
  confirmed_at timestamptz,
  created_by   uuid not null,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  sent_at      timestamptz,
  cancelled_at timestamptz,
  check (ends_at > starts_at and ends_at <= starts_at + interval '14 days'),
  check (position('{name}' in title::text || body::text) = 0)
);
create index if not exists kl_broadcasts_status on public.kl_broadcasts (status, starts_at);

create table if not exists public.kl_notif_admins (
  user_id  uuid primary key references public.profiles(id) on delete cascade,
  added_at timestamptz not null default now()
);

alter table public.kl_notif_prefs enable row level security;    -- no policy: only the functions below
alter table public.kl_notif_state enable row level security;
alter table public.kl_notif_sends enable row level security;
alter table public.kl_broadcasts enable row level security;
alter table public.kl_notif_admins enable row level security;
revoke all on public.kl_notif_prefs, public.kl_notif_state, public.kl_notif_sends, public.kl_broadcasts,
              public.kl_notif_admins from anon, authenticated;

-- 3) the switch: off until 157. A second run never overwrites it.
insert into public.app_config (key, value) values ('notif_v2', '{"mode": "off",
  "ttl_s": 3600, "nb_minutes_before": 10, "nb_start_ttl_s": 300, "test_ttl_s": 600,
  "budget": 2, "gap_min": 60, "nb_gap_min": 20,
  "channels": {"school": ["17:05", "19:00"], "afternoon": ["13:00", "17:00"]},
  "study_default": {"school": "19:30", "free": "17:30"},
  "backoff": {"ignored_pause": 2, "pause_days": 3, "ignored_stop": 1, "fresh_start_after_days": 30},
  "ladder_days": [2, 4, 7, 14],
  "challenge": {"single_max": 3, "group_after_min": 60, "hold_max_h": 12},
  "broadcast": {"spread_min": 120, "max_per_day": 1},
  "plan_page": 500, "due_max": 1000}'::jsonb)
on conflict (key) do nothing;

-- 4) app functions (new build). Never a user id parameter: auth.uid() only.
create or replace function public.register_push_token_v2(p_token text, p_platform text default 'android',
  p_notif_v smallint default 3, p_app_build int default null, p_lang text default null, p_perm boolean default null,
  p_blocked text[] default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $f$
-- 151: the NEW build registers its token on every start (if changed, else once a day), on token refresh, language
-- change and permission change. Also when notifications are OFF on the phone (notif_perm = false): such a token is
-- for stats only and is NEVER sent to (decision 15). Same token on another account = moves to this account
-- (like register_push_token). Language per token (decision 10). Old app (1.4.0) never calls this.
declare
  uid uuid := auth.uid();
  v_lang text := case when lower(p_lang) in ('ar', 'fr', 'en') then lower(p_lang) end;
  v_bl text[];
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if p_token is null or char_length(p_token) < 20 or char_length(p_token) > 4096 then
    return jsonb_build_object('ok', false, 'error', 'invalid_token');
  end if;
  if not exists (select 1 from public.profiles where id = uid) then
    return jsonb_build_object('ok', false, 'error', 'no_profile');
  end if;
  select array_agg(distinct b order by b) into v_bl
    from unnest(coalesce(p_blocked, '{}'::text[])) b where b ~ '^[a-z0-9_]{1,40}$';
  if cardinality(v_bl) > 10 then v_bl := v_bl[1:10]; end if;
  insert into public.push_tokens (token, user_id, platform, updated_at, notif_v, app_build, lang, notif_perm,
                                  blocked_channels, last_seen_at)
  values (p_token, uid, left(coalesce(nullif(p_platform, ''), 'android'), 20), now(),
          greatest(coalesce(p_notif_v, 3), 3)::smallint, case when p_app_build between 1 and 100000000 then p_app_build end,
          v_lang, p_perm, coalesce(v_bl, '{}'), now())
  on conflict (token) do update
    set user_id = excluded.user_id, platform = excluded.platform, updated_at = now(), notif_v = excluded.notif_v,
        app_build = excluded.app_build, lang = coalesce(excluded.lang, public.push_tokens.lang),
        notif_perm = excluded.notif_perm, blocked_channels = excluded.blocked_channels, last_seen_at = now();
  return jsonb_build_object('ok', true, 'notif_v', greatest(coalesce(p_notif_v, 3), 3), 'perm', p_perm,
                            'lang', v_lang, 'blocked', to_jsonb(coalesce(v_bl, '{}')));
end
$f$;

create or replace function public.get_notif_prefs()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $f$
-- 151: the student's 5 switches + pause + study time (no row = all ON, no pause, smart study time) + server time.
declare uid uuid := auth.uid(); p record; v_nb text;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  select * into p from public.kl_notif_prefs where user_id = uid;
  select case when n.mode = 'every' then 'every'
              when n.mode = 'tonight' and n.tonight_day >= (now() at time zone 'Africa/Algiers')::date then 'tonight'
              else 'off' end into v_nb
    from public.kl_nb_reminders n where n.user_id = uid;
  return jsonb_build_object('ok', true,
    'study', coalesce(p.study, true), 'channels', coalesce(p.channels, true), 'nb', coalesce(p.nb, true),
    'challenges', coalesce(p.challenges, true), 'announcements', coalesce(p.announcements, true),
    'paused', coalesce(p.paused_until > now(), false),
    'paused_until', case when p.paused_until > now() then p.paused_until end,
    'study_time', p.study_time, 'nb_reminder', coalesce(v_nb, 'off'), 'server_now', now());
end
$f$;

create or replace function public.set_notif_prefs(p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $f$
-- 151: partial change, only the keys sent: {"channels": false} | {"pause_week": true} | {"pause_week": false} |
-- {"study_time": "18:30"} | {"study_time": null}. Keys: study, channels, nb, challenges, announcements (true/false),
-- pause_week (true = paused for 7 days from now, false = not paused), study_time ("HH:MM" or null = smart default).
-- Never touches another switch, never the token, never the Night Battle «Remind me» row.
declare
  uid uuid := auth.uid(); k text;
  sw text[] := array['study', 'channels', 'nb', 'challenges', 'announcements'];
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if p is null or jsonb_typeof(p) <> 'object' or p = '{}'::jsonb then
    return jsonb_build_object('ok', false, 'error', 'bad_prefs');
  end if;
  for k in select jsonb_object_keys(p) loop
    if k = any(sw) then
      if jsonb_typeof(p -> k) <> 'boolean' then return jsonb_build_object('ok', false, 'error', 'bad_value', 'key', k); end if;
    elsif k = 'pause_week' then
      if jsonb_typeof(p -> k) <> 'boolean' then return jsonb_build_object('ok', false, 'error', 'bad_value', 'key', k); end if;
    elsif k = 'study_time' then
      if jsonb_typeof(p -> k) <> 'null' and coalesce(p ->> k, '') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then
        return jsonb_build_object('ok', false, 'error', 'bad_value', 'key', k);
      end if;
    else
      return jsonb_build_object('ok', false, 'error', 'bad_key', 'key', left(k, 40));
    end if;
  end loop;
  if not exists (select 1 from public.profiles where id = uid) then
    return jsonb_build_object('ok', false, 'error', 'no_profile');
  end if;
  insert into public.kl_notif_prefs (user_id) values (uid) on conflict (user_id) do nothing;
  update public.kl_notif_prefs set
    study         = case when p ? 'study' then (p ->> 'study')::boolean else study end,
    channels      = case when p ? 'channels' then (p ->> 'channels')::boolean else channels end,
    nb            = case when p ? 'nb' then (p ->> 'nb')::boolean else nb end,
    challenges    = case when p ? 'challenges' then (p ->> 'challenges')::boolean else challenges end,
    announcements = case when p ? 'announcements' then (p ->> 'announcements')::boolean else announcements end,
    paused_until  = case when not p ? 'pause_week' then paused_until
                         when (p ->> 'pause_week')::boolean then now() + interval '7 days' else null end,
    study_time    = case when p ? 'study_time' then p ->> 'study_time' else study_time end,
    updated_at    = now()
  where user_id = uid;
  return public.get_notif_prefs();
end
$f$;

create or replace function public.notif_events(p_events jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $f$
-- 151: the phone's batched events (max 50): {"sid": 123, "type": "opened" | "dismissed" | "received", "at": "..."}
-- and {"type": "study_start" | "nb_lobby", "at": "..."} (nb_lobby: tonight's Night Battle start push is skipped). A sid of another student is ignored. study_start marks studied_2h on
-- the student's notifications sent in the 2 hours before it, and (first study of the day) learns the usual study
-- minute (study_minute_ema). A phone clock in the future is capped at now + 5 min; older than 7 days = now.
declare
  uid uuid := auth.uid(); e jsonb; v_at timestamptz; v_sid bigint; v_type text; n int := 0; c int;
  v_day date; v_min int;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if p_events is null or jsonb_typeof(p_events) <> 'array' then return jsonb_build_object('ok', false, 'error', 'bad_events'); end if;
  if jsonb_array_length(p_events) > 50 then return jsonb_build_object('ok', false, 'error', 'too_many'); end if;
  for e in select x from jsonb_array_elements(p_events) x loop
    continue when jsonb_typeof(e) <> 'object';
    v_type := e ->> 'type';
    begin
      v_at := (e ->> 'at')::timestamptz;
    exception when others then v_at := null;
    end;
    if v_at is null or v_at < now() - interval '7 days' then v_at := now(); end if;
    if v_at > now() + interval '5 minutes' then v_at := now() + interval '5 minutes'; end if;
    if v_type in ('opened', 'dismissed', 'received') then
      continue when coalesce(e ->> 'sid', '') !~ '^[0-9]{1,18}$';
      v_sid := (e ->> 'sid')::bigint;
      update public.kl_notif_sends s set
        opened_at    = case when v_type = 'opened' then coalesce(s.opened_at, v_at) else s.opened_at end,
        dismissed_at = case when v_type = 'dismissed' then coalesce(s.dismissed_at, v_at) else s.dismissed_at end,
        received_at  = case when v_type = 'received' then coalesce(s.received_at, v_at)
                            when v_type = 'opened' then coalesce(s.received_at, v_at) else s.received_at end
       where s.id = v_sid and s.user_id = uid and s.status in ('queued', 'sent');
      get diagnostics c = row_count; n := n + c;
    elsif v_type = 'nb_lobby' then
      -- the student is in the Night Battle lobby: tonight's start push (nb, seq 2) is not needed any more
      update public.kl_notif_sends s set status = 'skipped', reason = 'in_lobby'
       where s.user_id = uid and s.kind = 'nb' and s.seq = 2 and not s.test and s.status = 'planned'
         and s.day = (v_at at time zone 'Africa/Algiers')::date;
      n := n + 1;
    elsif v_type = 'study_start' then
      update public.kl_notif_sends s set studied_2h = true
       where s.user_id = uid and s.status = 'sent' and s.sent_at between v_at - interval '2 hours' and v_at
         and s.studied_2h is distinct from true;
      v_day := (v_at at time zone 'Africa/Algiers')::date;
      v_min := extract(hour from v_at at time zone 'Africa/Algiers')::int * 60 + extract(minute from v_at at time zone 'Africa/Algiers')::int;
      if exists (select 1 from public.profiles where id = uid) then
        insert into public.kl_notif_state (user_id, study_minute_ema, ema_day) values (uid, v_min, v_day)
        on conflict (user_id) do update
          set study_minute_ema = case when public.kl_notif_state.study_minute_ema is null then v_min
                                      else round(0.7 * public.kl_notif_state.study_minute_ema + 0.3 * v_min)::int end,
              ema_day = v_day, updated_at = now()
          where public.kl_notif_state.ema_day is distinct from v_day and v_day >= coalesce(public.kl_notif_state.ema_day, v_day);
      end if;
      n := n + 1;
    end if;
  end loop;
  return jsonb_build_object('ok', true, 'n', n);
end
$f$;

revoke all on function public.register_push_token_v2(text, text, smallint, int, text, boolean, text[]) from public, anon;
revoke all on function public.get_notif_prefs() from public, anon;
revoke all on function public.set_notif_prefs(jsonb) from public, anon;
revoke all on function public.notif_events(jsonb) from public, anon;
grant execute on function public.register_push_token_v2(text, text, smallint, int, text, boolean, text[]) to authenticated;
grant execute on function public.get_notif_prefs() to authenticated;
grant execute on function public.set_notif_prefs(jsonb) to authenticated;
grant execute on function public.notif_events(jsonb) to authenticated;

commit;

-- Check (read only)
select
  (select count(*) from pg_class where relnamespace = 'public'::regnamespace and relname in
    ('kl_notif_prefs', 'kl_notif_state', 'kl_notif_sends', 'kl_broadcasts', 'kl_notif_admins')) as tables,
  (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'push_tokens'
    and column_name in ('notif_v', 'app_build', 'lang', 'notif_perm', 'blocked_channels', 'last_seen_at')) as token_columns,
  (select value ->> 'mode' from public.app_config where key = 'notif_v2') = 'off' as mode_off,
  (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in
    ('register_push_token_v2', 'get_notif_prefs', 'set_notif_prefs', 'notif_events')
    and has_function_privilege('authenticated', oid, 'execute')) as app_functions,
  (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'register_push_token') = 'ee2d74da3aa5f254820707b94fe2881e' as v140_untouched,
  (select value ->> 'mode' from public.app_config where key = 'notif_v2') is not null
    and (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'register_push_token') = 'ee2d74da3aa5f254820707b94fe2881e' as ready;
