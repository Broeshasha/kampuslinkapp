-- 153_NOTIF_V2_ENGINE.sql  (Notifications V2 engine for the kl-push Worker; NOTIF_V2_DECISIONS.md + design 4-7)
--
-- What it does (only NEW things; no existing function changed, no DROP; the old push path keeps running):
--   * Worker functions (service key only, students cannot call them):
--       notif_day_windows(day)          allowed minutes of the day from THE ONE quiet rule _push_quiet_reason
--       notif_plan_inputs(day, ...)     the planner's input, paged (500 students per call)
--       notif_plan_commit(day, ...)     saves the plan; refuses (as 'skipped' + reason) anything over a hard limit
--       notif_due(now, ctx)             every 5 min: re-checks and hands out what is due (tokens included)
--       notif_report(results)           what Firebase answered (sent only after FCM said OK) + dead tokens
--       notif_event_commit(events)      challenge results (max 3 a day, then one grouped)
--       notif_close_day(day)            00:10: expires leftovers, studied-within-2h fallback, back-off
--       notif_broadcasts_active(now)    founder announcements live or starting within 10 min (Home card mirror)
--       notif_hold_kind / notif_release_kind   the Worker's auto-pause of one kind (app_config notif_v2_held)
--       notif_watch(day)                numbers for the daily Telegram summary + the auto-pause checks
--       notif_retention(days)           approved exception (decision 9): rolls the log up into kl_notif_daily_stats,
--                                       then removes kl_notif_sends rows older than 90 days. LOGS ONLY.
--   * New tables: kl_notif_daily_stats (roll-up), kl_notif_counters (dead tokens per day).
--   * pg_cron installed -> daily job 'notif-retention' (02:40 UTC); else the Worker calls notif_retention() daily.
-- Hard limits live HERE (a planner bug can never break them): quiet minutes, switches, pause week, max 2 unasked
-- per student per day, 60 min gap, 20 min from Night Battle, old app (1.4.0) tokens only get the study "comeback",
-- notif_perm = false tokens never get anything, challenge max 3 + 1 grouped, held kinds send nothing.
-- mode (app_config notif_v2): off = nothing (only founder tests are handed out) | shadow = plan + log, every due
-- row ends 'skipped' reason 'shadow' (send nothing) | on = send.
-- STOPS (changes nothing) if a function it depends on changed or 151 did not run.
-- Safe to run twice. Test: 154_TEST_NOTIF_V2_ENGINE.sql. Rollback: 153_ROLLBACK_NOTIF_V2_ENGINE.sql.
-- Expected result (last select): worker_functions = 12 | students_blocked = true | retention = cron / worker | ready = true

begin;

do $chk$
declare h text; f text; want text;
begin
  for f, want in select * from (values
      ('_push_quiet_reason', '71c1cac8eea7c35f3e4bd2aa7865310b'),
      ('_ramadan_cfg',       '0aa7c5a5e5a0625542d11bdc55c77400'),
      ('_cfg_hm',            'c5d8b49bdde7b8da128520b0f7b6794b'),
      ('push_dead_tokens',   'e4cc1cf6cd304d55471732fb17bb96a2'),
      ('register_push_token','ee2d74da3aa5f254820707b94fe2881e')) v(a, b)
  loop
    select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname = f;
    if h is distinct from want then
      raise exception 'STOP: % changed (md5 %), send this line to Claude. Nothing changed.', f, h;
    end if;
  end loop;
  if to_regclass('public.kl_notif_sends') is null or to_regclass('public.kl_notif_prefs') is null
     or (select value ->> 'mode' from public.app_config where key = 'notif_v2') is null then
    raise exception 'STOP: 151 must run first, send this line to Claude. Nothing changed.';
  end if;
  if to_regclass('public.kl_channel_members') is null or to_regclass('public.kl_channel_reads') is null
     or to_regclass('public.kl_bac_streams') is null or to_regclass('public.kl_daily5_results') is null
     or to_regclass('public.study_daily') is null or to_regclass('public.study_stats') is null
     or to_regclass('public.kl_calendar_days') is null or to_regclass('public.kl_nb_reminders') is null then
    raise exception 'STOP: a table 153 reads is missing, send this line to Claude. Nothing changed.';
  end if;
end $chk$;

create table if not exists public.kl_notif_daily_stats (
  day        date not null,
  kind       text not null,
  form       text not null default '',
  variant_id text not null default '',
  status     text not null,
  reason     text not null default '',
  test       boolean not null default false,
  n          int not null default 0,
  opened     int not null default 0,
  studied_2h int not null default 0,
  primary key (day, kind, form, variant_id, status, reason, test)
);
create table if not exists public.kl_notif_counters (
  day  date not null,
  key  text not null check (length(key) <= 40),
  n    int not null default 0,
  primary key (day, key)
);
alter table public.kl_notif_daily_stats enable row level security;   -- no policy: functions only
alter table public.kl_notif_counters enable row level security;
revoke all on public.kl_notif_daily_stats, public.kl_notif_counters from anon, authenticated;

insert into public.app_config (key, value) values ('notif_v2_held', '{}'::jsonb) on conflict (key) do nothing;

-- ===== helpers (internal: nobody can call them directly) =====
create or replace function public._notif_cfg()
returns jsonb language sql stable security definer set search_path = public as $f$
  -- 153: app_config notif_v2 on top of the defaults (a missing key never breaks a run)
  select '{"mode": "off", "ttl_s": 3600, "nb_minutes_before": 10, "nb_start_ttl_s": 300, "test_ttl_s": 600,
    "budget": 2, "gap_min": 60, "nb_gap_min": 20,
    "channels": {"school": ["17:05", "19:00"], "afternoon": ["13:00", "17:00"]},
    "study_default": {"school": "19:30", "free": "17:30"},
    "backoff": {"ignored_pause": 2, "pause_days": 3, "ignored_stop": 1, "fresh_start_after_days": 30},
    "ladder_days": [2, 4, 7, 14], "challenge": {"single_max": 3, "group_after_min": 60, "hold_max_h": 12},
    "broadcast": {"spread_min": 120, "max_per_day": 1}, "plan_page": 500, "due_max": 1000}'::jsonb
    || coalesce((select c.value from public.app_config c where c.key = 'notif_v2' and jsonb_typeof(c.value) = 'object'), '{}'::jsonb)
$f$;

create or replace function public._notif_android_channel(p_kind text)
returns text language sql immutable set search_path = public as $f$
  select case p_kind when 'study' then 'study_v3' when 'channels' then 'channels_v3' when 'nb' then 'night_battle_v3'
                     when 'challenge' then 'challenges_v3' when 'broadcast' then 'announcements_v3' else 'study_v3' end
$f$;

create or replace function public._notif_switch_on(p_user uuid, p_kind text)
returns boolean language sql stable security definer set search_path = public as $f$
  select coalesce((select case p_kind when 'study' then p.study when 'channels' then p.channels when 'nb' then p.nb
                                      when 'challenge' then p.challenges when 'broadcast' then p.announcements else true end
                     from public.kl_notif_prefs p where p.user_id = p_user), true)
$f$;

create or replace function public._notif_paused(p_user uuid, p_at timestamptz)
returns boolean language sql stable security definer set search_path = public as $f$
  select coalesce((select p.paused_until > p_at from public.kl_notif_prefs p where p.user_id = p_user), false)
$f$;

create or replace function public._notif_studied(p_user uuid, p_day date)
returns boolean language sql stable security definer set search_path = public as $f$
  -- decision 3: Daily 5 done OR 2+ minutes of study OR a card reviewed that day
  select exists (select 1 from public.kl_daily5_results d where d.user_id = p_user and d.day = p_day)
      or exists (select 1 from public.study_daily s where s.user_id = p_user and s.day = p_day
                  and (s.active_seconds >= 120 or s.cards_reviewed > 0))
$f$;

create or replace function public._notif_held(p_kind text)
returns boolean language sql stable security definer set search_path = public as $f$
  select coalesce((select c.value ? p_kind from public.app_config c where c.key = 'notif_v2_held' and jsonb_typeof(c.value) = 'object'), false)
$f$;

create or replace function public._notif_stream(p_user uuid)
returns text language sql stable security definer set search_path = public as $f$
  select lower(b.code) from public.profiles p join public.kl_bac_streams b on b.speciality_id = p.speciality_id where p.id = p_user
$f$;

create or replace function public._notif_in_audience(p_user uuid, p_aud jsonb)
returns boolean language sql stable security definer set search_path = public as $f$
  -- {"all": true} | {"streams": ["se", "m"]} | {"langs": ["ar"]} | both (AND)
  select case when p_aud is null or jsonb_typeof(p_aud) <> 'object' then false
              when not (p_aud ? 'streams') and not (p_aud ? 'langs') then coalesce((p_aud ->> 'all')::boolean, false)
              else (not (p_aud ? 'streams') or coalesce(p_aud -> 'streams' ? public._notif_stream(p_user), false))
               and (not (p_aud ? 'langs') or coalesce(p_aud -> 'langs' ? (select coalesce(p.preferred_language, 'fr')
                                                                    from public.profiles p where p.id = p_user), false)) end
$f$;

create or replace function public._notif_next_allowed(p_local timestamp, p_max_min int)
returns timestamp language plpgsql stable security definer set search_path = public as $f$
-- 153: the first minute from p_local (Algiers time) that is not quiet, at most p_max_min minutes later; null = none
declare t timestamp := date_trunc('minute', p_local); i int := 0;
begin
  while i <= p_max_min loop
    if public._push_quiet_reason(t) is null then return t; end if;
    t := t + interval '1 minute'; i := i + 1;
  end loop;
  return null;
end
$f$;

create or replace function public._notif_tokens(p_user uuid, p_kind text, p_form text)
returns jsonb language sql stable security definer set search_path = public as $f$
  -- 153: the phones that may get this notification: [{t, legacy, lang}] + counts of the ones left out.
  -- NEVER notif_perm = false (decision 15). New build: not if the student blocked that Android channel.
  -- Old app (notif_v null = Play 1.4.0): ONLY the study "comeback", and not if 1.4.0's own switch is off.
  with t as (
    select k.token, k.notif_v, k.lang, k.notif_perm, k.blocked_channels,
           (k.notif_perm is distinct from false) as perm_ok,
           (k.notif_v >= 3 and not coalesce(public._notif_android_channel(p_kind) = any(k.blocked_channels), false)) as v3_ok,
           (k.notif_v is null and p_kind = 'study' and p_form = 'comeback'
              and not exists (select 1 from public.user_reminder_state s where s.user_id = p_user
                               and (coalesce(s.unsubscribed, false) or coalesce(s.stopped, false)))) as legacy_ok
      from public.push_tokens k where k.user_id = p_user)
  select jsonb_build_object(
    'tokens', coalesce((select jsonb_agg(jsonb_build_object('t', token, 'legacy', notif_v is null, 'lang', lang) order by token)
                          from t where perm_ok and (v3_ok or legacy_ok)), '[]'::jsonb),
    'perm_off', (select count(*) from t where not perm_ok),
    'blocked', (select count(*) from t where perm_ok and notif_v >= 3 and not v3_ok),
    'legacy_left_out', (select count(*) from t where perm_ok and notif_v is null and not legacy_ok))
$f$;

-- ===== Worker functions =====
create or replace function public.notif_day_windows(p_day date)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
-- 153: the allowed minutes of [p_day] (Algiers), from _push_quiet_reason called for every minute (the ONE rule,
-- never copied), + the channel window + day type. Intervals are [from, to) in minutes of the day.
declare
  cfg jsonb := public._notif_cfg(); r jsonb := public._ramadan_cfg(p_day);
  m int; st int; q text; allowed jsonb := '[]'::jsonb; ch jsonb := '[]'::jsonb; cf int; ct int; dt text;
  a jsonb; lo int; hi int;
begin
  for m in 0..1439 loop
    q := public._push_quiet_reason(p_day + make_interval(mins => m));
    if q is null and st is null then st := m;
    elsif q is not null and st is not null then allowed := allowed || jsonb_build_array(jsonb_build_array(st, m)); st := null;
    end if;
  end loop;
  if st is not null then allowed := allowed || jsonb_build_array(jsonb_build_array(st, 1440)); end if;
  dt := case when r is not null then 'ramadan'
             when exists (select 1 from public.kl_calendar_days c where c.day = p_day) then 'holiday'
             else case extract(isodow from p_day)::int when 5 then 'fri' when 6 then 'sat' when 2 then 'tue' else 'school' end end;
  if r is not null and (r ->> 'channel_from') is not null then
    cf := (r ->> 'channel_from')::int; ct := (r ->> 'channel_to')::int;
  elsif dt = 'school' then
    cf := public._cfg_hm(cfg #>> '{channels,school,0}', 17 * 60 + 5); ct := public._cfg_hm(cfg #>> '{channels,school,1}', 19 * 60);
  else
    cf := public._cfg_hm(cfg #>> '{channels,afternoon,0}', 13 * 60); ct := public._cfg_hm(cfg #>> '{channels,afternoon,1}', 17 * 60);
  end if;
  for a in select x from jsonb_array_elements(allowed) x loop
    lo := greatest((a ->> 0)::int, cf); hi := least((a ->> 1)::int, ct);
    if lo < hi then ch := ch || jsonb_build_array(jsonb_build_array(lo, hi)); end if;
  end loop;
  return jsonb_build_object('day', p_day, 'day_type', dt, 'ramadan', r is not null, 'allowed', allowed,
    'channels', jsonb_build_array(cf, ct), 'channels_allowed', ch,
    'night_from', coalesce((r ->> 'night_from')::int, 22 * 60),
    'study_default', case when r is not null then coalesce((r ->> 'nudge_earliest')::int, 22 * 60)
                          when dt in ('school', 'tue') then public._cfg_hm(cfg #>> '{study_default,school}', 19 * 60 + 30)
                          else public._cfg_hm(cfg #>> '{study_default,free}', 17 * 60 + 30) end,
    'maghrib', (select to_char(t.maghrib, 'HH24:MI') from public.kl_prayer_times t where t.day = p_day));
end
$f$;

create or replace function public.notif_plan_inputs(p_day date, p_since timestamptz default null,
  p_after uuid default null, p_limit int default null)
returns jsonb language plpgsql stable security definer set search_path = public as $f$
-- 153: PlanInput (design 6), paged: students with at least one phone that may get something (notif_perm not false),
-- ordered by id, after p_after, max p_limit (default plan_page 500). next_after = the last id (null = no more pages).
-- p_since: only students whose switches / phones / Night Battle choice / back-off changed since (null = all);
-- a broadcast confirmed since p_since = everybody. Counts and ids only, never a name or a token.
declare
  cfg jsonb := public._notif_cfg(); lim int; v_all boolean; students jsonb; v_last uuid; v_bc jsonb;
  today date := (now() at time zone 'Africa/Algiers')::date;
begin
  lim := least(greatest(coalesce(p_limit, (cfg ->> 'plan_page')::int, 500), 1), 2000);
  v_all := p_since is null or exists (select 1 from public.kl_broadcasts b where b.confirmed_at > p_since);
  select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'starts_at', b.starts_at, 'ends_at', b.ends_at,
           'audience', b.audience) order by b.id), '[]'::jsonb) into v_bc
    from public.kl_broadcasts b
   where b.status in ('scheduled', 'sending') and b.push and (b.starts_at at time zone 'Africa/Algiers')::date = p_day;
  with s as (
    select p.id as u from public.profiles p
     where (p_after is null or p.id > p_after)
       and exists (select 1 from public.push_tokens t where t.user_id = p.id and t.notif_perm is distinct from false)
       and (v_all
            or exists (select 1 from public.kl_notif_prefs x where x.user_id = p.id and x.updated_at > p_since)
            or exists (select 1 from public.push_tokens x where x.user_id = p.id and greatest(x.updated_at, x.last_seen_at) > p_since)
            or exists (select 1 from public.kl_nb_reminders x where x.user_id = p.id and x.updated_at > p_since)
            or exists (select 1 from public.kl_notif_state x where x.user_id = p.id and x.updated_at > p_since))
     order by p.id limit lim)
  select jsonb_agg(jsonb_build_object(
      'u', s.u,
      'v3', exists (select 1 from public.push_tokens t where t.user_id = s.u and t.notif_v >= 3 and t.notif_perm is distinct from false),
      'legacy', exists (select 1 from public.push_tokens t where t.user_id = s.u and t.notif_v is null and t.notif_perm is distinct from false),
      'legacy_off', exists (select 1 from public.user_reminder_state r where r.user_id = s.u
                             and (coalesce(r.unsubscribed, false) or coalesce(r.stopped, false))),
      'lang', (select coalesce(p.preferred_language, 'fr') from public.profiles p where p.id = s.u),
      'stream', public._notif_stream(s.u),
      'prefs', jsonb_build_object('study', public._notif_switch_on(s.u, 'study'), 'channels', public._notif_switch_on(s.u, 'channels'),
                 'nb', public._notif_switch_on(s.u, 'nb'), 'challenges', public._notif_switch_on(s.u, 'challenge'),
                 'announcements', public._notif_switch_on(s.u, 'broadcast'),
                 'paused', public._notif_paused(s.u, (p_day + time '23:59') at time zone 'Africa/Algiers')),
      'paused_until', (select x.paused_until from public.kl_notif_prefs x where x.user_id = s.u and x.paused_until > now()),
      'study_minute', coalesce(public._cfg_hm((select x.study_time from public.kl_notif_prefs x where x.user_id = s.u), -1),
                               public._cfg_hm((select r.study_time from public.user_reminder_state r where r.user_id = s.u), -1)),
      'study_minute_ema', (select x.study_minute_ema from public.kl_notif_state x where x.user_id = s.u),
      'days_inactive', p_day - greatest((select st.last_active_date from public.study_stats st where st.user_id = s.u),
                                        (select (r.last_active_at at time zone 'Africa/Algiers')::date
                                           from public.user_reminder_state r where r.user_id = s.u)),
      'studied_today', case when p_day = today then public._notif_studied(s.u, p_day) else false end,
      'studied_yesterday', public._notif_studied(s.u, p_day - 1),
      'streak', coalesce((select case when st.last_active_date >= p_day - 1 then st.current_streak else 0 end
                            from public.study_stats st where st.user_id = s.u), 0),
      'did_daily5_before', exists (select 1 from public.kl_daily5_results d where d.user_id = s.u),
      'backoff', coalesce((select jsonb_build_object('ignored_in_row', x.ignored_in_row, 'paused_until', x.paused_until,
                   'stopped_on', x.stopped_on, 'fresh_start_on', x.fresh_start_on, 'ladder_step', x.ladder_step)
                   from public.kl_notif_state x where x.user_id = s.u),
                   '{"ignored_in_row": 0, "paused_until": null, "stopped_on": null, "fresh_start_on": null, "ladder_step": 0}'::jsonb),
      'nb_sub', (select case when n.mode = 'every' then 'every' when n.mode = 'tonight' and n.tonight_day = p_day then 'tonight' end
                   from public.kl_nb_reminders n where n.user_id = s.u),
      'bell_channels', (select count(*) from public.kl_channel_members m where m.user_id = s.u and m.joined and m.push),
      'bc', coalesce((select jsonb_agg((b ->> 'id')::bigint) from jsonb_array_elements(v_bc) b
                       where public._notif_switch_on(s.u, 'broadcast') and public._notif_in_audience(s.u, b -> 'audience')
                         and exists (select 1 from public.push_tokens t where t.user_id = s.u and t.notif_v >= 3
                                      and t.notif_perm is distinct from false)), '[]'::jsonb),
      'already', jsonb_build_object(
         'study', (select count(*) from public.kl_notif_sends x where x.user_id = s.u and x.day = p_day and not x.test and x.kind = 'study' and x.status in ('planned', 'queued', 'sent')),
         'channels', (select count(*) from public.kl_notif_sends x where x.user_id = s.u and x.day = p_day and not x.test and x.kind = 'channels' and x.status in ('planned', 'queued', 'sent')),
         'broadcast', (select count(*) from public.kl_notif_sends x where x.user_id = s.u and x.day = p_day and not x.test and x.kind = 'broadcast' and x.status in ('planned', 'queued', 'sent')),
         'nb', (select count(*) from public.kl_notif_sends x where x.user_id = s.u and x.day = p_day and not x.test and x.kind = 'nb' and x.status in ('planned', 'queued', 'sent'))))
      order by s.u), max(s.u::text)::uuid
    into students, v_last from s;
  return jsonb_build_object('day', p_day, 'mode', cfg ->> 'mode',
    'windows', case when p_after is null then public.notif_day_windows(p_day) end,
    'cfg', jsonb_build_object('budget', cfg -> 'budget', 'gap_min', cfg -> 'gap_min', 'nb_gap_min', cfg -> 'nb_gap_min',
             'ladder_days', cfg -> 'ladder_days', 'study_default', cfg -> 'study_default', 'backoff', cfg -> 'backoff',
             'broadcast', cfg -> 'broadcast'),
    'broadcasts', v_bc, 'students', coalesce(students, '[]'::jsonb),
    'next_after', case when jsonb_array_length(coalesce(students, '[]'::jsonb)) >= lim then v_last end);
end
$f$;

create or replace function public.notif_plan_commit(p_day date, p_planner text, p_rows jsonb)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- 153: saves the planner's output. p_rows = {"rows": [...], "skips": [...]} (PlanOutput) or just the rows array.
-- row: {"u", "kind": study|channels|nb|broadcast, "seq", "form", "minute" (or "exact_at" for nb), "ref", "params",
-- "features"}. Each row is checked against the HARD LIMITS; a row that breaks one is saved as 'skipped' + reason
-- (never planned). A 'skipped' row of the same slot may be re-planned later (hourly delta); a planned row is kept.
-- Order inside one call: nb, broadcast, study, channels (priority when the budget is tight).
declare
  cfg jsonb := public._notif_cfg(); mode text := public._notif_cfg() ->> 'mode';
  today date := (now() at time zone 'Africa/Algiers')::date;
  rows jsonb; skips jsonb; e jsonb; u uuid; k text; sq int; fm text; mn int; ex timestamptz; why text; v_ref text;
  planner text := left(coalesce(nullif(p_planner, ''), 'rules_v1'), 30);
  budget int := coalesce((cfg ->> 'budget')::int, 2); gap int := coalesce((cfg ->> 'gap_min')::int, 60);
  nbgap int := coalesce((cfg ->> 'nb_gap_min')::int, 20);
  n_plan int := 0; n_skip int := 0; reasons jsonb := '{}'::jsonb; c int; st public.kl_notif_state; bc public.kl_broadcasts;
  at_local timestamp;
  v3 boolean; leg boolean;
begin
  if mode not in ('shadow', 'on') then return jsonb_build_object('ok', false, 'error', 'mode_off'); end if;
  if p_day is null or p_day < today or p_day > today + 1 then return jsonb_build_object('ok', false, 'error', 'bad_day'); end if;
  if jsonb_typeof(p_rows) = 'array' then rows := p_rows; skips := '[]'::jsonb;
  elsif jsonb_typeof(p_rows) = 'object' then rows := coalesce(p_rows -> 'rows', '[]'::jsonb); skips := coalesce(p_rows -> 'skips', '[]'::jsonb);
  else return jsonb_build_object('ok', false, 'error', 'bad_rows'); end if;
  if jsonb_typeof(rows) <> 'array' or jsonb_typeof(skips) <> 'array' or jsonb_array_length(rows) + jsonb_array_length(skips) > 5000 then
    return jsonb_build_object('ok', false, 'error', 'bad_rows');
  end if;

  for e in select x from jsonb_array_elements(rows) x
            order by case x ->> 'kind' when 'nb' then 0 when 'broadcast' then 1 when 'study' then 2 else 3 end loop
    why := null; u := null; mn := null; ex := null; v_ref := null;
    k := e ->> 'kind'; fm := nullif(left(e ->> 'form', 30), ''); sq := coalesce((e ->> 'seq')::int, 1);
    begin
      u := (e ->> 'u')::uuid;
      if k = 'nb' then
        ex := (e ->> 'exact_at')::timestamptz;
        mn := extract(hour from ex at time zone 'Africa/Algiers')::int * 60 + extract(minute from ex at time zone 'Africa/Algiers')::int;
        if (ex at time zone 'Africa/Algiers')::date <> p_day then why := 'bad_row'; end if;
      else
        mn := (e ->> 'minute')::int;
      end if;
    exception when others then why := 'bad_row';
    end;
    if why is null and (u is null or k is null or k not in ('study', 'channels', 'nb', 'broadcast') or mn is null or mn not between 0 and 1439
        or (k = 'nb' and sq not in (1, 2)) or (k <> 'nb' and sq <> 1) or (fm is not null and fm !~ '^[a-z0-9_]{1,30}$')) then
      why := 'bad_row';
    end if;
    if why = 'bad_row' and (u is null or k is null or k not in ('study', 'channels', 'nb', 'broadcast')
                            or not exists (select 1 from public.profiles where id = u)) then
      n_skip := n_skip + 1; reasons := jsonb_set(reasons, '{bad_row}', to_jsonb(coalesce((reasons ->> 'bad_row')::int, 0) + 1));
      continue;   -- cannot even be logged
    end if;
    if why = 'bad_row' then mn := null; ex := null; if sq not between 1 and 9 then sq := 1; end if; end if;
    if fm is not null and fm !~ '^[a-z0-9_]{1,30}$' then fm := null; end if;
    at_local := p_day + make_interval(mins => coalesce(mn, 0));
    if why is null then
      v3 := exists (select 1 from public.push_tokens t where t.user_id = u and t.notif_v >= 3 and t.notif_perm is distinct from false);
      leg := exists (select 1 from public.push_tokens t where t.user_id = u and t.notif_v is null and t.notif_perm is distinct from false);
      if not v3 and not leg then why := 'no_token';
      elsif not v3 and not (k = 'study' and fm = 'comeback') then why := 'legacy_kind';
      elsif not v3 and exists (select 1 from public.user_reminder_state s where s.user_id = u
                                and (coalesce(s.unsubscribed, false) or coalesce(s.stopped, false))) then why := 'legacy_unsub';
      elsif not public._notif_switch_on(u, k) then why := 'switch_off';
      elsif public._notif_paused(u, at_local at time zone 'Africa/Algiers') then why := 'paused';
      elsif public._push_quiet_reason(at_local) is not null then why := 'quiet';
      end if;
    end if;
    if why is null and k = 'nb' then
      if not exists (select 1 from public.kl_nb_reminders n where n.user_id = u
                      and (n.mode = 'every' or (n.mode = 'tonight' and n.tonight_day = p_day))) then why := 'not_subscribed'; end if;
      fm := case sq when 1 then 'nb_before' else 'nb_start' end;
    end if;
    if why is null and k = 'study' then
      select * into st from public.kl_notif_state s where s.user_id = u;
      if p_day = today and public._notif_studied(u, p_day) then why := 'studied';
      elsif st.paused_until >= p_day then why := 'backoff_paused';
      elsif fm = 'fresh_start' and not (st.stopped_on is not null and st.fresh_start_on is null
              and p_day >= st.stopped_on + coalesce((cfg #>> '{backoff,fresh_start_after_days}')::int, 30)) then why := 'backoff_stopped';
      elsif st.stopped_on is not null and fm is distinct from 'fresh_start' then why := 'backoff_stopped';
      elsif exists (select 1 from public.kl_notif_sends x where x.user_id = u and x.day = p_day and not x.test and x.kind = 'nb'
                     and x.status in ('planned', 'queued', 'sent') and abs(x.planned_minute - mn) < nbgap) then why := 'nb_gap';
      end if;
    end if;
    if why is null and k = 'broadcast' then
      v_ref := e ->> 'ref';
      select * into bc from public.kl_broadcasts b where v_ref ~ '^[0-9]{1,18}$' and b.id = v_ref::bigint;
      if bc.id is null or bc.status not in ('scheduled', 'sending') or not bc.push
         or (at_local at time zone 'Africa/Algiers') < bc.starts_at
         or (at_local at time zone 'Africa/Algiers') >= least(bc.ends_at, bc.starts_at + make_interval(mins => coalesce((cfg #>> '{broadcast,spread_min}')::int, 120)))
         or not public._notif_in_audience(u, bc.audience) or not v3 then
        why := 'broadcast_bad';
      end if;
    end if;
    if why is null and k in ('study', 'channels', 'broadcast') then
      select count(*) into c from public.kl_notif_sends x where x.user_id = u and x.day = p_day and not x.test
         and x.kind in ('study', 'channels', 'broadcast') and x.kind <> k and x.status in ('planned', 'queued', 'sent');
      if c >= budget then why := 'budget';
      elsif exists (select 1 from public.kl_notif_sends x where x.user_id = u and x.day = p_day and not x.test
                     and x.kind in ('study', 'channels', 'broadcast') and x.kind <> k and x.status in ('planned', 'queued', 'sent')
                     and abs(x.planned_minute - mn) < gap) then why := 'gap';
      end if;
    end if;
    if why is null then
      insert into public.kl_notif_sends as s (user_id, day, kind, seq, form, planner, planned_minute, exact_at, status, ref,
                                              params, features)
      values (u, p_day, k, sq, fm, planner, mn, ex, 'planned', left(coalesce(v_ref, e ->> 'ref'), 80),
              case when length((e -> 'params')::text) <= 600 then e -> 'params' end,
              case when length((e -> 'features')::text) <= 600 then e -> 'features' end)
      on conflict (user_id, day, kind, seq) where not test do update
        set form = excluded.form, planner = excluded.planner, planned_minute = excluded.planned_minute,
            exact_at = excluded.exact_at, status = 'planned', reason = null, ref = excluded.ref, params = excluded.params,
            features = excluded.features, created_at = now()
        where s.status = 'skipped' and s.queued_at is null;
      get diagnostics c = row_count;
      if c = 1 then n_plan := n_plan + 1; continue; end if;
      why := 'exists';
    end if;
    n_skip := n_skip + 1; reasons := jsonb_set(reasons, array[why], to_jsonb(coalesce((reasons ->> why)::int, 0) + 1));
    if why <> 'exists' then
      insert into public.kl_notif_sends (user_id, day, kind, seq, form, planner, planned_minute, exact_at, status, reason, ref, features)
      values (u, p_day, k, sq, fm, planner, mn, ex, 'skipped', why, left(e ->> 'ref', 80),
              case when length((e -> 'features')::text) <= 600 then e -> 'features' end)
      on conflict (user_id, day, kind, seq) where not test do nothing;
    end if;
  end loop;

  for e in select x from jsonb_array_elements(skips) x loop
    begin
      u := (e ->> 'u')::uuid;
    exception when others then u := null;
    end;
    k := e ->> 'kind';
    continue when u is null or k is null or k not in ('study', 'channels', 'nb', 'broadcast')
               or not exists (select 1 from public.profiles where id = u);
    why := coalesce(nullif(left(regexp_replace(coalesce(e ->> 'reason', ''), '[^a-z0-9_]', '', 'g'), 40), ''), 'planner');
    insert into public.kl_notif_sends (user_id, day, kind, seq, planner, status, reason, features)
    values (u, p_day, k, 1, planner, 'skipped', why, case when length((e -> 'features')::text) <= 600 then e -> 'features' end)
    on conflict (user_id, day, kind, seq) where not test do nothing;
    n_skip := n_skip + 1; reasons := jsonb_set(reasons, array[why], to_jsonb(coalesce((reasons ->> why)::int, 0) + 1));
  end loop;
  return jsonb_build_object('ok', true, 'mode', mode, 'planned', n_plan, 'skipped', n_skip, 'reasons', reasons);
end
$f$;

create or replace function public._notif_dispatch(p_now timestamptz, p_ctx jsonb, p_ids bigint[])
returns jsonb language plpgsql security definer set search_path = public as $f$
-- 153: the heart of notif_due / notif_event_commit. Re-checks every due row at send time (hard limits again) and
-- flips it to queued (on) / skipped 'shadow' (shadow) / skipped + reason / held; returns what to send now.
declare
  cfg jsonb := public._notif_cfg(); mode text := coalesce(public._notif_cfg() ->> 'mode', 'off');
  loc timestamp := p_now at time zone 'Africa/Algiers'; today date := (p_now at time zone 'Africa/Algiers')::date;
  mn int := extract(hour from p_now at time zone 'Africa/Algiers')::int * 60 + extract(minute from p_now at time zone 'Africa/Algiers')::int;
  budget int := coalesce((cfg ->> 'budget')::int, 2); gap int := coalesce((cfg ->> 'gap_min')::int, 60);
  nbb int := coalesce((cfg ->> 'nb_minutes_before')::int, 10);
  hold_h int := coalesce((cfg #>> '{challenge,hold_max_h}')::int, 12);
  lim int := least(greatest(coalesce((cfg ->> 'due_max')::int, 1000), 1), 5000);
  r record; why text; tk jsonb; sends jsonb := '[]'::jsonb; cnt jsonb := '{}'::jsonb; nxt timestamp; v_chs text[];
  v_par jsonb; v_ref text; bc public.kl_broadcasts; bc0 public.kl_broadcasts; ttl int; obj jsonb; v_lang text; c int;
begin
  for r in
    select s.* from public.kl_notif_sends s
     where (p_ids is null or s.id = any(p_ids))
       and ((s.status = 'planned' and (s.test and s.created_at > p_now - interval '1 hour'
                                       or (s.exact_at is null and s.day = today and s.planned_minute <= mn)
                                       or (s.exact_at is not null and s.exact_at <= p_now + make_interval(mins => nbb)
                                           and s.exact_at > p_now - interval '5 minutes')))
         or (p_ids is null and s.status = 'queued' and s.queued_at < p_now - interval '3 minutes' and s.sent_at is null
             and s.attempts < 2 and s.day = today))
       and (s.test or mode in ('shadow', 'on'))
     order by coalesce(s.exact_at, s.created_at), s.id
     limit lim
     for update skip locked
  loop
    why := null; v_par := r.params; v_ref := r.ref; bc := bc0;
    if r.status = 'planned' and not r.test then
      if public._notif_held(r.kind) then
        update public.kl_notif_sends set status = 'held', reason = 'held' where id = r.id;
        cnt := jsonb_set(cnt, '{held}', to_jsonb(coalesce((cnt ->> 'held')::int, 0) + 1)); continue;
      end if;
      if public._notif_paused(r.user_id, p_now) then why := 'paused';
      elsif not public._notif_switch_on(r.user_id, r.kind) then why := 'switch_off';
      elsif public._push_quiet_reason(coalesce(r.exact_at at time zone 'Africa/Algiers', loc)) is not null then
        if r.kind = 'challenge' then
          nxt := public._notif_next_allowed(loc, hold_h * 60);
          if nxt is not null and nxt <= (r.created_at at time zone 'Africa/Algiers') + make_interval(hours => hold_h) then
            begin
              update public.kl_notif_sends set day = nxt::date,
                     planned_minute = extract(hour from nxt)::int * 60 + extract(minute from nxt)::int where id = r.id;
              cnt := jsonb_set(cnt, '{waiting}', to_jsonb(coalesce((cnt ->> 'waiting')::int, 0) + 1)); continue;
            exception when unique_violation then why := 'cap';
            end;
          else
            update public.kl_notif_sends set status = 'expired', reason = 'hold_max' where id = r.id;
            cnt := jsonb_set(cnt, '{expired}', to_jsonb(coalesce((cnt ->> 'expired')::int, 0) + 1)); continue;
          end if;
        else
          why := 'quiet';
        end if;
      elsif r.kind = 'study' and public._notif_studied(r.user_id, today) then why := 'studied';
      elsif r.kind = 'nb' and not exists (select 1 from public.kl_nb_reminders n where n.user_id = r.user_id
                                            and (n.mode = 'every' or (n.mode = 'tonight' and n.tonight_day = r.day))) then
        why := 'not_subscribed';
      elsif r.kind = 'nb' and r.seq = 2 and exists (select 1 from public.kl_notif_sends x where x.user_id = r.user_id
                                and x.day = r.day and x.kind = 'nb' and x.seq = 1 and not x.test and x.opened_at is not null) then
        why := 'opened_before';
      elsif r.kind = 'nb' and coalesce(p_ctx -> 'nb_lobby' ? r.user_id::text, false) then why := 'in_lobby';
      elsif r.kind = 'broadcast' then
        select * into bc from public.kl_broadcasts b where r.ref ~ '^[0-9]{1,18}$' and b.id = r.ref::bigint;
        if bc.id is null or bc.status not in ('scheduled', 'sending') or bc.ends_at <= p_now then why := 'cancelled'; end if;
      end if;
      if why is null and r.kind = 'channels' then
        -- news since the student last read that channel (or joined it): channel_latest comes from the CDN feeds
        select array_agg(m.channel_id order by m.channel_id) into v_chs
          from public.kl_channel_members m
          left join public.kl_channel_reads cr on cr.user_id = m.user_id and cr.channel_id = m.channel_id
         where m.user_id = r.user_id and m.joined and m.push
           and coalesce(p_ctx -> 'channel_latest' ->> m.channel_id, '') ~ '^[0-9]{4}-'
           and (p_ctx -> 'channel_latest' ->> m.channel_id)::timestamptz > coalesce(cr.read_at, m.joined_at)
           and (p_ctx -> 'channel_latest' ->> m.channel_id)::timestamptz <= p_now;
        if v_chs is null then why := 'no_news';
        else v_par := coalesce(v_par, '{}'::jsonb) || jsonb_build_object('channels', to_jsonb(v_chs[1:6]));
             v_ref := left(array_to_string(v_chs, ','), 80);
        end if;
      end if;
      if why is null and r.kind in ('study', 'channels', 'broadcast') then
        select count(*) into c from public.kl_notif_sends x where x.user_id = r.user_id and x.day = r.day and not x.test
           and x.id <> r.id and x.kind in ('study', 'channels', 'broadcast') and x.status in ('queued', 'sent');
        if c >= budget then why := 'budget';
        elsif exists (select 1 from public.kl_notif_sends x where x.user_id = r.user_id and x.day = r.day and not x.test
                       and x.id <> r.id and x.kind in ('study', 'channels', 'broadcast') and x.status in ('queued', 'sent')
                       and coalesce(x.sent_at, x.queued_at) > p_now - make_interval(mins => gap)) then why := 'gap';
        end if;
      end if;
    end if;
    if why is null then
      tk := public._notif_tokens(r.user_id, r.kind, r.form);
      if jsonb_array_length(tk -> 'tokens') = 0 then why := 'no_token'; end if;
    end if;
    if why is not null then
      update public.kl_notif_sends set status = 'skipped', reason = why where id = r.id;
      cnt := jsonb_set(cnt, '{skipped}', to_jsonb(coalesce((cnt ->> 'skipped')::int, 0) + 1)); continue;
    end if;
    if mode = 'shadow' and not r.test then
      update public.kl_notif_sends set status = 'skipped', reason = 'shadow', params = v_par, ref = v_ref,
             tokens = jsonb_array_length(tk -> 'tokens') where id = r.id;
      cnt := jsonb_set(cnt, '{shadow}', to_jsonb(coalesce((cnt ->> 'shadow')::int, 0) + 1)); continue;
    end if;
    select coalesce(p.preferred_language, 'fr') into v_lang from public.profiles p where p.id = r.user_id;
    ttl := case when r.test then coalesce((cfg ->> 'test_ttl_s')::int, 600)
                when r.kind = 'nb' and r.seq = 1 then greatest(60, extract(epoch from r.exact_at + make_interval(mins => nbb) - p_now)::int)
                when r.kind = 'nb' then coalesce((cfg ->> 'nb_start_ttl_s')::int, 300)
                when r.kind = 'broadcast' then greatest(60, least(coalesce((cfg ->> 'ttl_s')::int, 3600), extract(epoch from bc.ends_at - p_now)::int))
                else coalesce((cfg ->> 'ttl_s')::int, 3600) end;
    update public.kl_notif_sends set status = 'queued', queued_at = p_now, attempts = attempts + 1, params = v_par, ref = v_ref,
           lang = v_lang, tokens = jsonb_array_length(tk -> 'tokens'),
           tokens_legacy = (select count(*) from jsonb_array_elements(tk -> 'tokens') t where (t ->> 'legacy')::boolean)
     where id = r.id;
    obj := jsonb_build_object('sid', r.id, 'u', r.user_id, 'kind', r.kind, 'form', r.form, 'seq', r.seq, 'day', r.day, 'lang', v_lang,
      'ref', v_ref, 'params', v_par, 'exact_at', r.exact_at, 'ttl_s', ttl, 'test', r.test, 'retry', r.status = 'queued',
      'channel_id', public._notif_android_channel(r.kind),
      'recent_variants', coalesce((select jsonb_agg(v.variant_id) from (select x.variant_id from public.kl_notif_sends x
          where x.user_id = r.user_id and x.kind = r.kind and x.variant_id is not null and x.status = 'sent'
          order by x.sent_at desc nulls last limit 7) v), '[]'::jsonb),
      'tokens', tk -> 'tokens');
    if r.kind = 'broadcast' then
      if bc.id is null then select * into bc from public.kl_broadcasts b where r.ref ~ '^[0-9]{1,18}$' and b.id = r.ref::bigint; end if;
      obj := obj || jsonb_build_object('broadcast', jsonb_build_object('id', bc.id, 'title', bc.title, 'body', bc.body, 'route', bc.route));
    end if;
    sends := sends || obj;
    cnt := jsonb_set(cnt, '{queued}', to_jsonb(coalesce((cnt ->> 'queued')::int, 0) + 1));
  end loop;
  return jsonb_build_object('mode', mode, 'now', p_now, 'sends', sends, 'counts', cnt);
end
$f$;

create or replace function public.notif_due(p_now timestamptz default now(), p_ctx jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- 153: every 5 min. p_ctx = {"channel_latest": {"se-maths": "2026-12-13T17:00:00+01:00", ...}, "nb_lobby": [uuids]}.
-- First housekeeping (broadcast status, late rows expire), then _notif_dispatch. Mode off: only founder tests.
-- A row 'queued' for 3+ minutes and never reported (Worker crash) is handed back ONCE ("retry": true).
declare
  cfg jsonb := public._notif_cfg(); mode text := coalesce(public._notif_cfg() ->> 'mode', 'off');
  today date := (p_now at time zone 'Africa/Algiers')::date;
  mn int := extract(hour from p_now at time zone 'Africa/Algiers')::int * 60 + extract(minute from p_now at time zone 'Africa/Algiers')::int;
  n_exp int := 0; c int;
begin
  if p_now is null or p_now > now() + interval '2 days' or p_now < now() - interval '2 days' then
    return jsonb_build_object('mode', mode, 'error', 'bad_now', 'sends', '[]'::jsonb);
  end if;
  update public.kl_broadcasts set status = 'sending', sent_at = coalesce(sent_at, p_now), updated_at = now()
   where status = 'scheduled' and starts_at <= p_now and ends_at > p_now;
  update public.kl_broadcasts set status = 'done', updated_at = now()
   where status in ('scheduled', 'sending') and ends_at <= p_now;
  if mode in ('shadow', 'on') then
    update public.kl_notif_sends set status = 'expired', reason = 'late'
     where status = 'planned' and not test
       and ((exact_at is null and kind <> 'challenge' and (day < today or (day = today and planned_minute < mn - 60)))
         or (exact_at is not null and exact_at < p_now - interval '5 minutes'));
    get diagnostics c = row_count; n_exp := n_exp + c;
  end if;
  update public.kl_notif_sends set status = 'expired', reason = 'late'
   where status = 'planned' and test and created_at < p_now - interval '1 hour';
  get diagnostics c = row_count; n_exp := n_exp + c;
  return public._notif_dispatch(p_now, coalesce(p_ctx, '{}'::jsonb), null) || jsonb_build_object('expired_late', n_exp);
end
$f$;

create or replace function public.notif_report(p_results jsonb)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- 153: ONE call per Outbox flush. p_results = {"results": [{"sid", "status": sent|failed|held|expired|skipped,
-- "reason" (skipped only, a-z0-9_), "ok", "legacy",
-- "variant", "error"}], "dead": ["token", ...]} (or just the results array). 'sent' only when Firebase said OK for
-- at least one phone (ok >= 1). Only rows still 'queued' change. Dead tokens: the SAME push_dead_tokens as today.
declare
  res jsonb; dead text[]; e jsonb; n int := 0; c int; v_dead int := 0; st text; v_ok int;
  today date := (now() at time zone 'Africa/Algiers')::date;
begin
  if jsonb_typeof(p_results) = 'array' then res := p_results;
  elsif jsonb_typeof(p_results) = 'object' then res := coalesce(p_results -> 'results', '[]'::jsonb);
    select array_agg(x) into dead from jsonb_array_elements_text(case when jsonb_typeof(p_results -> 'dead') = 'array'
                                                                      then p_results -> 'dead' else '[]'::jsonb end) x
     where length(x) between 20 and 4096;
  else return jsonb_build_object('ok', false, 'error', 'bad_results'); end if;
  if jsonb_typeof(res) <> 'array' or jsonb_array_length(res) > 2000 then return jsonb_build_object('ok', false, 'error', 'bad_results'); end if;
  for e in select x from jsonb_array_elements(res) x loop
    continue when coalesce(e ->> 'sid', '') !~ '^[0-9]{1,18}$';
    v_ok := case when coalesce(e ->> 'ok', '') ~ '^[0-9]{1,4}$' then (e ->> 'ok')::int else 0 end;
    st := case when e ->> 'status' = 'sent' and v_ok >= 1 then 'sent'
               when e ->> 'status' in ('held', 'expired', 'skipped') then e ->> 'status' else 'failed' end;
    update public.kl_notif_sends set status = st,
           sent_at = case when st = 'sent' then now() end,
           tokens_ok = v_ok,
           tokens_legacy = case when coalesce(e ->> 'legacy', '') ~ '^[0-9]{1,4}$' then (e ->> 'legacy')::int else tokens_legacy end,
           variant_id = case when coalesce(e ->> 'variant', '') ~ '^[a-z0-9_.]{1,60}$' then e ->> 'variant' else variant_id end,
           error = left(nullif(e ->> 'error', ''), 60),
           reason = case when st = 'held' then 'held_outbox' when st = 'expired' then 'ttl'
                         when st = 'skipped' then coalesce(nullif(left(regexp_replace(coalesce(e ->> 'reason', ''), '[^a-z0-9_]', '', 'g'), 40), ''), 'worker')
                         else reason end
     where id = (e ->> 'sid')::bigint and status = 'queued';
    get diagnostics c = row_count; n := n + c;
  end loop;
  if dead is not null then
    v_dead := public.push_dead_tokens(dead);
    insert into public.kl_notif_counters (day, key, n) values (today, 'dead_tokens', v_dead)
    on conflict (day, key) do update set n = public.kl_notif_counters.n + excluded.n;
  end if;
  return jsonb_build_object('ok', true, 'updated', n, 'dead', v_dead);
end
$f$;

create or replace function public.notif_event_commit(p_events jsonb)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- 153: challenge results from kl-challenge: [{"creator", "code", "friend", "their", "mine", "n", "at"}] (max 100).
-- Only the creator, only the new app, switch Challenges ON, not paused. Max 3 single results a day, then ONE grouped
-- row (seq 4, "N more friends"), at least 60 min after the last single. In a quiet time it WAITS for the next allowed
-- minute (max 12 h, then expired). Duplicates (same creator + code + friend that day) are ignored. Skips are counted,
-- not logged (a skipped challenge would take one of the 3 slots). Returns the sends due now (same shape as notif_due).
declare
  cfg jsonb := public._notif_cfg(); mode text := coalesce(public._notif_cfg() ->> 'mode', 'off');
  e jsonb; u uuid; v_code text; v_friend text; th int; mi int; nn int; why text; loc timestamp; nxt timestamp;
  d date; m int; sq int; ids bigint[] := '{}'; v_id bigint; n_plan int := 0; n_skip int := 0; reasons jsonb := '{}'::jsonb;
  smax int := least(coalesce((cfg #>> '{challenge,single_max}')::int, 3), 3);
  gmin int := coalesce((cfg #>> '{challenge,group_after_min}')::int, 60);
  hold_h int := coalesce((cfg #>> '{challenge,hold_max_h}')::int, 12);
  today date := (now() at time zone 'Africa/Algiers')::date; out jsonb; last_m int;
begin
  if mode not in ('shadow', 'on') then return jsonb_build_object('ok', false, 'error', 'mode_off', 'sends', '[]'::jsonb); end if;
  if p_events is null or jsonb_typeof(p_events) <> 'array' or jsonb_array_length(p_events) > 100 then
    return jsonb_build_object('ok', false, 'error', 'bad_events', 'sends', '[]'::jsonb);
  end if;
  loc := now() at time zone 'Africa/Algiers';
  for e in select x from jsonb_array_elements(p_events) x loop
    why := null; u := null;
    begin
      u := (e ->> 'creator')::uuid;
      th := (e ->> 'their')::int; mi := (e ->> 'mine')::int; nn := (e ->> 'n')::int;
    exception when others then why := 'bad_event';
    end;
    v_code := e ->> 'code'; v_friend := e ->> 'friend';
    if why is null and (u is null or coalesce(v_code, '') !~ '^[A-Za-z0-9]{4,12}$' or coalesce(v_friend, '') !~ '^[a-z0-9_.]{3,20}$'
        or th not between 0 and 1000 or mi not between 0 and 1000 or nn not between 1 and 1000
        or not exists (select 1 from public.profiles where id = u)) then why := 'bad_event'; end if;
    if why is null then
      if not exists (select 1 from public.push_tokens t where t.user_id = u and t.notif_v >= 3 and t.notif_perm is distinct from false) then
        why := case when exists (select 1 from public.push_tokens t where t.user_id = u and t.notif_v is null) then 'legacy_kind' else 'no_token' end;
      elsif not public._notif_switch_on(u, 'challenge') then why := 'switch_off';
      elsif public._notif_paused(u, now()) then why := 'paused';
      elsif exists (select 1 from public.kl_notif_sends x where x.user_id = u and x.kind = 'challenge' and not x.test
                     and x.day >= today and x.created_at > now() - interval '24 hours'
                     and ((x.ref = v_code and x.params ->> 'friend' = v_friend)
                          or coalesce(x.params -> 'keys' ? (v_code || ':' || v_friend), false))) then why := 'dup';
      end if;
    end if;
    if why is null then
      nxt := public._notif_next_allowed(loc, hold_h * 60);
      if nxt is null then why := 'hold_max'; end if;
    end if;
    if why is null then
      d := nxt::date; m := extract(hour from nxt)::int * 60 + extract(minute from nxt)::int;
      select min(g) into sq from generate_series(1, smax) g
       where not exists (select 1 from public.kl_notif_sends x where x.user_id = u and x.day = d and x.kind = 'challenge'
                          and x.seq = g and not x.test);
      if sq is not null then
        insert into public.kl_notif_sends (user_id, day, kind, seq, form, planner, planned_minute, status, ref, params)
        values (u, d, 'challenge', sq, 'single', 'event', m, 'planned', v_code,
                jsonb_build_object('friend', v_friend, 'their', th, 'mine', mi, 'n', nn))
        returning id into v_id;
        n_plan := n_plan + 1;
        if d = today and m <= extract(hour from loc)::int * 60 + extract(minute from loc)::int then ids := ids || v_id; end if;
      else
        -- the grouped row (seq 4): one per day, at least gmin minutes after the last single
        update public.kl_notif_sends set params = jsonb_build_object('count', coalesce((params ->> 'count')::int, 1) + 1,
                 'keys', coalesce(params -> 'keys', '[]'::jsonb) || to_jsonb(v_code || ':' || v_friend)), ref = v_code
         where user_id = u and day = d and kind = 'challenge' and seq = 4 and not test and status = 'planned';
        if found then n_plan := n_plan + 1;
        elsif exists (select 1 from public.kl_notif_sends x where x.user_id = u and x.day = d and x.kind = 'challenge'
                       and x.seq = 4 and not x.test) then why := 'cap';
        else
          select max(coalesce(x.planned_minute, 0)) into last_m from public.kl_notif_sends x
           where x.user_id = u and x.day = d and x.kind = 'challenge' and x.seq <= 3 and not x.test;
          nxt := public._notif_next_allowed(d + make_interval(mins => greatest(m, coalesce(last_m, 0) + gmin)), 12 * 60);
          if nxt is null or nxt::date <> d then why := 'cap';
          else
            insert into public.kl_notif_sends (user_id, day, kind, seq, form, planner, planned_minute, status, ref, params)
            values (u, d, 'challenge', 4, 'group', 'event', extract(hour from nxt)::int * 60 + extract(minute from nxt)::int,
                    'planned', v_code, jsonb_build_object('count', 1, 'keys', jsonb_build_array(v_code || ':' || v_friend)));
            n_plan := n_plan + 1;
          end if;
        end if;
      end if;
    end if;
    if why is not null then
      n_skip := n_skip + 1; reasons := jsonb_set(reasons, array[why], to_jsonb(coalesce((reasons ->> why)::int, 0) + 1));
    end if;
  end loop;
  out := case when cardinality(ids) > 0 then public._notif_dispatch(now(), '{}'::jsonb, ids)
              else jsonb_build_object('mode', mode, 'sends', '[]'::jsonb) end;
  return out || jsonb_build_object('ok', true, 'planned', n_plan, 'skipped', n_skip, 'reasons', reasons);
end
$f$;

create or replace function public.notif_close_day(p_day date default null)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- 153: the 00:10 run closes YESTERDAY (default). planned/queued left -> expired; studied_2h fallback for phones
-- without study_start events (1.4.0): Daily 5 done or last activity within 2 h after the send; back-off (decision 4):
-- ignored = sent, not opened, no study within 2 h (a dismiss is ignored too); 2 ignored in a row -> pause 3 days;
-- after a pause 1 more ignored -> stopped (one fresh_start 30 days later); opened or studied = all reset.
-- Ladder step +1 after a comeback was sent (max 4). Touches only V2 tables.
declare
  cfg jsonb := public._notif_cfg(); d date := coalesce(p_day, (now() at time zone 'Africa/Algiers')::date - 1);
  ip int := coalesce((cfg #>> '{backoff,ignored_pause}')::int, 2); pd int := coalesce((cfg #>> '{backoff,pause_days}')::int, 3);
  ist int := coalesce((cfg #>> '{backoff,ignored_stop}')::int, 1);
  n_exp int; n_st int; r record; n_paused int := 0; n_stopped int := 0; n_reset int := 0;
begin
  if d > (now() at time zone 'Africa/Algiers')::date - 1 then return jsonb_build_object('ok', false, 'error', 'day_not_over'); end if;
  update public.kl_notif_sends set status = 'expired', reason = coalesce(reason, 'day_closed')
   where day <= d and status in ('planned', 'queued');
  get diagnostics n_exp = row_count;
  update public.kl_notif_sends s set studied_2h =
         exists (select 1 from public.kl_daily5_results k where k.user_id = s.user_id and k.done_at between s.sent_at and s.sent_at + interval '2 hours')
      or exists (select 1 from public.user_reminder_state k where k.user_id = s.user_id and k.last_active_at between s.sent_at and s.sent_at + interval '2 hours')
   where s.day = d and s.status = 'sent' and s.studied_2h is null;
  get diagnostics n_st = row_count;
  -- back-off once per day (a second close of the same day changes nothing more)
  insert into public.kl_notif_counters (day, key, n) values (d, 'closed', 1) on conflict (day, key) do nothing;
  if not found then
    return jsonb_build_object('ok', true, 'day', d, 'expired', n_exp, 'studied_2h_checked', n_st, 'already_closed', true);
  end if;
  for r in
    select s.user_id,
           bool_or(s.opened_at is not null or coalesce(s.studied_2h, false)) or public._notif_studied(s.user_id, d) as engaged,
           bool_or(s.form = 'fresh_start') as fresh, bool_or(s.form in ('comeback', 'comeback_q')) as ladder
      from public.kl_notif_sends s
     where s.day = d and s.status = 'sent' and not s.test and s.kind in ('study', 'channels', 'broadcast')
     group by s.user_id
  loop
    insert into public.kl_notif_state (user_id) values (r.user_id) on conflict (user_id) do nothing;
    if r.engaged then
      update public.kl_notif_state set ignored_in_row = 0, paused_until = null, stopped_on = null,
             ladder_step = case when public._notif_studied(r.user_id, d) then 0 else ladder_step end, updated_at = now()
       where user_id = r.user_id;
      n_reset := n_reset + 1;
    else
      update public.kl_notif_state set ignored_in_row = ignored_in_row + 1, updated_at = now() where user_id = r.user_id;
      update public.kl_notif_state set stopped_on = d, updated_at = now()
       where user_id = r.user_id and stopped_on is null and paused_until is not null and paused_until < d + 1
         and ignored_in_row >= ist;
      if found then n_stopped := n_stopped + 1;
      else
        update public.kl_notif_state set paused_until = d + pd, ignored_in_row = 0, updated_at = now()
         where user_id = r.user_id and stopped_on is null and paused_until is null and ignored_in_row >= ip;
        if found then n_paused := n_paused + 1; end if;
      end if;
    end if;
    if r.fresh then update public.kl_notif_state set fresh_start_on = d, updated_at = now() where user_id = r.user_id; end if;
    if r.ladder then update public.kl_notif_state set ladder_step = least(ladder_step + 1, 4), updated_at = now() where user_id = r.user_id; end if;
  end loop;
  -- studied that day without any push: back to the start of the ladder, back-off cleared
  update public.kl_notif_state x set ladder_step = 0, ignored_in_row = 0, paused_until = null, stopped_on = null, updated_at = now()
   where (x.ladder_step > 0 or x.ignored_in_row > 0 or x.paused_until is not null or x.stopped_on is not null)
     and public._notif_studied(x.user_id, d);
  return jsonb_build_object('ok', true, 'day', d, 'expired', n_exp, 'studied_2h_checked', n_st, 'reset', n_reset,
                            'paused', n_paused, 'stopped', n_stopped);
end
$f$;

create or replace function public.notif_broadcasts_active(p_now timestamptz default now())
returns jsonb language sql stable security definer set search_path = public as $f$
  -- 153: for the R2 mirror v1/notif/active.json (Home card): live now or starting within 10 min, card ON.
  -- No counts, no user data.
  select coalesce(jsonb_agg(jsonb_build_object('id', 'bc_' || b.id, 'title', b.title, 'body', b.body,
           'route', coalesce(b.route, '/home'), 'audience', b.audience, 'starts_at', b.starts_at, 'ends_at', b.ends_at,
           'dismissible', true) order by b.starts_at, b.id), '[]'::jsonb)
    from public.kl_broadcasts b
   where b.status in ('scheduled', 'sending') and b.card and b.starts_at <= p_now + interval '10 minutes' and b.ends_at > p_now
$f$;

create or replace function public.notif_hold_kind(p_kind text, p_why text default null)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- 153: the Worker's auto-pause (self-protection): from now on rows of this kind end 'held' (kept, never sent) until
-- notif_release_kind. Kinds: study, channels, broadcast, nb, challenge.
begin
  if p_kind not in ('study', 'channels', 'broadcast', 'nb', 'challenge') then return jsonb_build_object('ok', false, 'error', 'bad_kind'); end if;
  insert into public.app_config (key, value) values ('notif_v2_held', '{}'::jsonb) on conflict (key) do nothing;
  update public.app_config set value = (case when jsonb_typeof(value) = 'object' then value else '{}'::jsonb end)
           || jsonb_build_object(p_kind, jsonb_build_object('at', now(), 'why', left(coalesce(p_why, ''), 200))), updated_at = now()
   where key = 'notif_v2_held';
  return jsonb_build_object('ok', true, 'held', (select value from public.app_config where key = 'notif_v2_held'));
end
$f$;

create or replace function public.notif_release_kind(p_kind text)
returns jsonb language plpgsql security definer set search_path = public as $f$
begin
  update public.app_config set value = value - p_kind, updated_at = now() where key = 'notif_v2_held' and jsonb_typeof(value) = 'object';
  return jsonb_build_object('ok', true, 'held', (select value from public.app_config where key = 'notif_v2_held'));
end
$f$;

create or replace function public.notif_watch(p_day date default null)
returns jsonb language sql stable security definer set search_path = public as $f$
  -- 153: numbers for the 08:00 Telegram summary (p_day = yesterday) and the Worker's auto-pause checks (p_day = today).
  -- Counts only.
  with d as (select coalesce(p_day, (now() at time zone 'Africa/Algiers')::date - 1) as day)
  select jsonb_build_object(
    'day', (select day from d), 'mode', public._notif_cfg() ->> 'mode',
    'by_kind', coalesce((select jsonb_object_agg(kind, j) from (
        select s.kind, jsonb_build_object('planned', count(*) filter (where status = 'planned'),
          'queued', count(*) filter (where status = 'queued'), 'sent', count(*) filter (where status = 'sent'),
          'failed', count(*) filter (where status = 'failed'), 'skipped', count(*) filter (where status = 'skipped'),
          'shadow', count(*) filter (where reason = 'shadow'), 'held', count(*) filter (where status = 'held'),
          'expired', count(*) filter (where status = 'expired'), 'opened', count(opened_at),
          'studied_2h', count(*) filter (where studied_2h)) j
        from public.kl_notif_sends s, d where s.day = d.day and not s.test group by s.kind) x), '{}'::jsonb),
    'avg7_sent', coalesce((select jsonb_object_agg(kind, a) from (
        select s.kind, round(count(*) / 7.0, 1) a from public.kl_notif_sends s, d
         where s.day between d.day - 7 and d.day - 1 and s.status = 'sent' and not s.test group by s.kind) x), '{}'::jsonb),
    'over_budget', (select count(*) from (select s.user_id from public.kl_notif_sends s, d where s.day = d.day and not s.test
        and s.kind in ('study', 'channels', 'broadcast') and s.status in ('queued', 'sent')
        group by s.user_id having count(*) > coalesce((public._notif_cfg() ->> 'budget')::int, 2)) x),
    'tokens', (select jsonb_build_object('total', count(*), 'new_app', count(*) filter (where notif_v >= 3),
        'old_app', count(*) filter (where notif_v is null), 'perm_off', count(*) filter (where notif_perm = false))
        from public.push_tokens),
    'dead_tokens', coalesce((select n from public.kl_notif_counters c, d where c.day = d.day and c.key = 'dead_tokens'), 0),
    'held', coalesce((select value from public.app_config where key = 'notif_v2_held'), '{}'::jsonb),
    'prayer_days_left', (select max(day) - (now() at time zone 'Africa/Algiers')::date from public.kl_prayer_times),
    'calendar_last_day', (select max(day) from public.kl_calendar_days),
    'log_rows', (select count(*) from public.kl_notif_sends))
$f$;

create or replace function public.notif_retention(p_keep_days int default 90)
returns jsonb language plpgsql security definer set search_path = public as $f$
-- 153: APPROVED EXCEPTION (decision 9), logs only: kl_notif_sends rows older than p_keep_days (min 90) are first
-- added to kl_notif_daily_stats (counts per day / kind / form / variant / status / reason), then removed, in the
-- same statement (max 50,000 rows per call). Never touches any other table.
declare v_cut date := (now() at time zone 'Africa/Algiers')::date - greatest(coalesce(p_keep_days, 90), 90); n int;
begin
  with gone as (
    delete from public.kl_notif_sends where id in (select id from public.kl_notif_sends where day < v_cut order by id limit 50000)
    returning day, kind, coalesce(form, '') as form, coalesce(variant_id, '') as variant_id, status,
              coalesce(reason, '') as reason, test, opened_at, studied_2h),
  ins as (
    insert into public.kl_notif_daily_stats as t (day, kind, form, variant_id, status, reason, test, n, opened, studied_2h)
    select day, kind, form, variant_id, status, reason, test, count(*), count(opened_at), count(*) filter (where studied_2h)
      from gone group by day, kind, form, variant_id, status, reason, test
    on conflict (day, kind, form, variant_id, status, reason, test) do update
      set n = t.n + excluded.n, opened = t.opened + excluded.opened, studied_2h = t.studied_2h + excluded.studied_2h
    returning 1)
  select count(*) into n from gone;
  return jsonb_build_object('ok', true, 'removed', n, 'before', v_cut);
end
$f$;

-- grants: Worker (service key) only; helpers: nobody
do $g$
declare f text;
begin
  foreach f in array array['public._notif_cfg()', 'public._notif_android_channel(text)', 'public._notif_switch_on(uuid, text)',
      'public._notif_paused(uuid, timestamptz)', 'public._notif_studied(uuid, date)', 'public._notif_held(text)',
      'public._notif_stream(uuid)', 'public._notif_in_audience(uuid, jsonb)', 'public._notif_next_allowed(timestamp, int)',
      'public._notif_tokens(uuid, text, text)', 'public._notif_dispatch(timestamptz, jsonb, bigint[])'] loop
    execute 'revoke all on function ' || f || ' from public, anon, authenticated';
  end loop;
  foreach f in array array['public.notif_day_windows(date)', 'public.notif_plan_inputs(date, timestamptz, uuid, int)',
      'public.notif_plan_commit(date, text, jsonb)', 'public.notif_due(timestamptz, jsonb)', 'public.notif_report(jsonb)',
      'public.notif_event_commit(jsonb)', 'public.notif_close_day(date)', 'public.notif_broadcasts_active(timestamptz)',
      'public.notif_hold_kind(text, text)', 'public.notif_release_kind(text)', 'public.notif_watch(date)',
      'public.notif_retention(int)'] loop
    execute 'revoke all on function ' || f || ' from public, anon, authenticated';
    if exists (select 1 from pg_roles where rolname = 'service_role') then
      execute 'grant execute on function ' || f || ' to service_role';
    end if;
  end loop;
end $g$;

-- daily retention job: only if pg_cron is installed (it is used by SQL 44 'purge-client-ops'); else the Worker calls it
do $cron$
begin
  if to_regclass('cron.job') is not null then
    perform cron.unschedule(jobid) from cron.job where jobname = 'notif-retention';
    perform cron.schedule('notif-retention', '40 2 * * *', $c$select public.notif_retention(90)$c$);
  end if;
end $cron$;

commit;

-- Check (read only)
select
  (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('notif_day_windows',
     'notif_plan_inputs', 'notif_plan_commit', 'notif_due', 'notif_report', 'notif_event_commit', 'notif_close_day',
     'notif_broadcasts_active', 'notif_hold_kind', 'notif_release_kind', 'notif_watch', 'notif_retention')) as worker_functions,
  not has_function_privilege('authenticated', 'public.notif_due(timestamptz, jsonb)', 'execute')
    and not has_function_privilege('anon', 'public.notif_plan_commit(date, text, jsonb)', 'execute') as students_blocked,
  case when to_regclass('cron.job') is not null then 'cron' else 'worker' end as retention,
  (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = '_push_quiet_reason') = '71c1cac8eea7c35f3e4bd2aa7865310b'
    and (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'register_push_token') = 'ee2d74da3aa5f254820707b94fe2881e' as ready;
