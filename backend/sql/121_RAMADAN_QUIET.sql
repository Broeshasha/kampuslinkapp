-- 121_RAMADAN_QUIET.sql  (founder 5 Dec: RAMADAN MODE + "Test channel push" + one quiet rule everywhere)
--
-- 1) app_config 'ramadan' (sent to every phone in the catalog, read by SQL, the app, the Night Battle builder and the
--    day simulator = ONE rule everywhere). Dates are an ESTIMATE ("estimated": true): Ministry of Religious Affairs
--    calculated calendar 1448, 1 Ramadan = Mon 8 Feb 2027, 30 days to Tue 9 Mar. When Algeria announces, the founder
--    changes only the dates (no new app, no new SQL), e.g.:
--      update public.app_config set value = value || '{"from": "2027-02-09", "to": "2027-03-10", "estimated": false}'::jsonb,
--             updated_at = now() where key = 'ramadan';
--    In Ramadan: no push / reminder from 30 min before Maghrib to 30 min after (iftar); night quiet from 23:30 (not
--    22:00); school hours unchanged; Night Battle 21:45 (reminder 21:35, except Friday as usual); Daily 5 slots
--    later (after school 21:15, after dinner 22:15, late evening 22:45); server nudges between 22:00 and 23:15.
--    "enabled": false switches all Ramadan rules off at once. A broken value = the normal rules (never an error).
-- 2) _push_quiet_reason (115) reads it. New helpers _ramadan_cfg, _push_nudge_minute, _channel_push_body,
--    _cfg_hm, _cfg_minutes.
-- 3) push_batch: same rules as 115, the body moves to _push_batch_at(p_limit, p_now) (clock as a parameter so
--    122 can test Maghrib / Ramadan / school moments); push_batch(p_limit) calls it with now(). Changes inside:
--    the night limit comes from the quiet rule (Ramadan 23:30), nudge times from _push_nudge_minute, channel
--    pushes also for the TM physics channel (mtm-physics), the founder channel test is sent first.
--    Channel pushes keep every rule: bell ON only, 13:05-21:59, max 3 a day, never in school hours, never in the
--    Maghrib window (since 115) or the night.
-- 4) Founder-only "Test channel push": table kl_channel_push_tests + channel_push_test_me() (testers only: SQL 66
--    kl_push_testers or app_config push_channel_testers fingerprints). No new Worker code: kl-push sends what
--    push_batch returns.
-- 5) autopilot_watch_state (113) also returns the ramadan setting (kl-push skips its 21:00 "no push today" alert
--    on Ramadan days, when the pushes come after 22:00).
-- STOPS (changes nothing) if push_batch is not the 115 version or autopilot_watch_state not the 113 version.
-- Safe to run twice (the ramadan / testers values are NOT overwritten on a second run). Nothing deleted, no DROP.
-- Test: 122_TEST_RAMADAN_QUIET.sql (changes nothing). Rollback: 121_ROLLBACK_RAMADAN_QUIET.sql (only if asked).
-- Expected result (last select): ramadan = true | ramadan_on_15_feb = true | push_batch_121 = true | watch_121 = true | ready = true

begin;

do $chk$
declare h text; w text;
begin
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'push_batch';
  if h is distinct from '1bc312ab1f1af029ffdcce998228e1d3' and h is distinct from '261dba98b9d2e6957ddfa6529c7b649a' then
    raise exception '121 STOPPED: the live push_batch is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
  select md5(replace(p.prosrc, chr(13), '')) into w from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'autopilot_watch_state';
  if w is distinct from '1fea9bc1f73a76cdcdd6f924f6e41685' and w is distinct from '809ce3ad0e55e3bb9a3da66167afd145' then
    raise exception '121 STOPPED: the live autopilot_watch_state is not the expected version (md5 %). Nothing changed. Send this line to Claude.', w;
  end if;
  if to_regclass('public.kl_prayer_times') is null or to_regclass('public.kl_channel_members') is null
     or to_regclass('public.kl_push_testers') is null then
    raise exception '121 STOPPED: 66, 103 and 115 must run first. Nothing changed.';
  end if;
end $chk$;

insert into public.app_config (key, value) values
  ('ramadan', '{"enabled": true, "from": "2027-02-08", "to": "2027-03-09", "estimated": true, "source": "Ministry of Religious Affairs calculated calendar 1448 (marw.gov.dz/media/calendrier/1448/Alger.pdf): 1 Ramadan = Mon 8 Feb 2027, 30 days to Tue 9 Mar, Eid al-Fitr Wed 10 Mar. Astronomy agrees (new moon 6 Feb 2027 ~16:00 UTC, crescent visible in Algeria on the evening of 7 Feb). Fixed by moon sighting: may move by 1 day. The founder confirms when Algeria announces.", "nb_start": "21:45", "nb_reminder_minutes_before": 10, "night_quiet_from": "23:30", "maghrib_quiet_before": 30, "maghrib_quiet_after": 30, "daily5_slots": {"after_school": "21:15", "after_dinner": "22:15", "late_evening": "22:45"}, "server_nudge": {"earliest": "22:00", "latest": "23:15"}}'::jsonb),
  ('push_channel_testers', '["sha256:308557ff6aa683cfe4737c3f65b8f5ce00cc022d1a6d0cee06f27abb4db042a7"]'::jsonb)
on conflict (key) do nothing;

create or replace function public._cfg_hm(p text, p_default int)
returns int
language sql
immutable
as $h$
  -- 'HH:MM' -> minute of the day; anything else -> p_default (a typo in app_config never stops the push job)
  select case when p ~ '^[0-9]{1,2}:[0-9]{1,2}$' and split_part(p, ':', 1)::int <= 23 and split_part(p, ':', 2)::int <= 59
              then split_part(p, ':', 1)::int * 60 + split_part(p, ':', 2)::int else p_default end
$h$;

create or replace function public._cfg_minutes(p jsonb, p_default int, p_max int)
returns int
language sql
immutable
as $h$
  -- a whole number of minutes 0..p_max; anything else -> p_default
  select case when jsonb_typeof(p) = 'number' and (p #>> '{}') ~ '^[0-9]{1,3}$' and (p #>> '{}')::int <= p_max
              then (p #>> '{}')::int else p_default end
$h$;

create or replace function public._ramadan_cfg(p_day date)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $r$
-- app_config 'ramadan' for [p_day] in minutes, null = not Ramadan (or switched off / unreadable: normal rules).
-- SAME as tools/autopilot/day_sim.py ramadan_cfg and lib/data/reminders/ramadan.dart.
declare v jsonb; f date; t date;
begin
  select c.value into v from public.app_config c where c.key = 'ramadan';
  if v is null or jsonb_typeof(v) <> 'object' or v -> 'enabled' = 'false'::jsonb
     or coalesce(v ->> 'from', '') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
     or coalesce(v ->> 'to', '') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
    return null;
  end if;
  begin
    f := (v ->> 'from')::date;
    t := (v ->> 'to')::date;
  exception when others then
    return null;
  end;
  if p_day < f or p_day > t then return null; end if;
  return jsonb_build_object(
    'night_from',     public._cfg_hm(v ->> 'night_quiet_from', 22 * 60),
    'maghrib_before', public._cfg_minutes(v -> 'maghrib_quiet_before', 30, 180),
    'maghrib_after',  public._cfg_minutes(v -> 'maghrib_quiet_after', 30, 180),
    'nb_start',       public._cfg_hm(v ->> 'nb_start', 20 * 60 + 30),
    'nudge_earliest', public._cfg_hm(v #>> '{server_nudge,earliest}', 22 * 60),
    'nudge_latest',   public._cfg_hm(v #>> '{server_nudge,latest}', 23 * 60 + 15),
    'slots', coalesce((select jsonb_object_agg(e.key, public._cfg_hm(e.value, -1))
                         from jsonb_each_text(case when jsonb_typeof(v -> 'daily5_slots') = 'object'
                                                   then v -> 'daily5_slots' else '{}'::jsonb end) e
                        where public._cfg_hm(e.value, -1) >= 0), '{}'::jsonb));
end
$r$;

create or replace function public._push_quiet_reason(p_at timestamp)
returns text
language plpgsql
stable
security definer
set search_path = public
as $q$
-- p_at = Algiers local time. Same rule as tools/autopilot/day_sim.py quiet_reason (crosscheck_sql.py) and the app
-- (lib/data/reminders/quiet_rule.dart). 115 rule + 121 Ramadan (app_config 'ramadan'):
--   night:   before 07:00 or from 22:00 (Ramadan: from night_quiet_from, 23:30)
--   school:  Sun/Mon/Wed/Thu 08:00-16:59, Tue 08:00-11:59, not on holidays (unchanged in Ramadan)
--   maghrib: 30 min before to 30 min after Maghrib (Ramadan: maghrib_quiet_before / _after, iftar)
declare
  r   jsonb := public._ramadan_cfg(p_at::date);
  mn  int := extract(hour from p_at)::int * 60 + extract(minute from p_at)::int;
  dow int := extract(isodow from p_at)::int;
  mg  time;
begin
  if mn < 7 * 60 or mn >= coalesce((r ->> 'night_from')::int, 22 * 60) then return 'night'; end if;
  if dow in (7, 1, 2, 3, 4)
     and not exists (select 1 from public.kl_calendar_days c where c.day = p_at::date)
     and mn >= 8 * 60 and mn < (case dow when 2 then 12 * 60 else 17 * 60 end) then
    return 'school';
  end if;
  select t.maghrib into mg from public.kl_prayer_times t where t.day = p_at::date;
  if mg is not null
     and p_at >= p_at::date + mg - make_interval(mins => coalesce((r ->> 'maghrib_before')::int, 30))
     and p_at <  p_at::date + mg + make_interval(mins => coalesce((r ->> 'maghrib_after')::int, 30)) then
    return 'maghrib';
  end if;
  return null;
end
$q$;

create or replace function public._push_nudge_minute(p_day date, p_time text, p_default text)
returns int
language plpgsql
stable
security definer
set search_path = public
as $n$
-- When a server nudge (Daily 5 / comeback) may go out: the student's time + 60 min, latest 21:30 (as 83/85).
-- Ramadan: a student on a reminder slot (time = a slot of app_config reminder_slots) uses that slot's Ramadan time
-- (daily5_slots), others their own time; + 60 min, kept between server_nudge earliest (22:00) and latest (23:15).
-- SAME as tools/autopilot/day_sim.py nudge_minute.
declare
  r    jsonb := public._ramadan_cfg(p_day);
  t    text := coalesce(nullif(p_time, ''), p_default);
  own  int := split_part(t, ':', 1)::int * 60 + split_part(t, ':', 2)::int;
  slot text;
begin
  if r is null then return least(own + 60, 21 * 60 + 30); end if;
  if nullif(p_time, '') is not null then
    select e.key into slot
      from jsonb_each_text(coalesce((select c.value from public.app_config c where c.key = 'reminder_slots'),
                                    '{"after_school": "18:30", "after_dinner": "20:30", "late_evening": "21:30"}'::jsonb)) e
     where e.value = p_time order by e.key limit 1;
  end if;
  return least(greatest(coalesce((r -> 'slots' ->> slot)::int, own) + 60, (r ->> 'nudge_earliest')::int),
               (r ->> 'nudge_latest')::int);
end
$n$;

create or replace function public._channel_push_body(p_lang text, p_channel text)
returns text
language sql
immutable
set search_path = public
as $b$
  -- the 105 texts of a channel push («سؤال اليوم في قناة ...»), one place for the real push and the founder test
  select case p_lang
    when 'ar' then 'سؤال اليوم في قناة ' || case split_part(p_channel, '-', 2) when 'maths' then 'الرياضيات'
                     when 'physics' then 'العلوم الفيزيائية' else 'علوم الطبيعة والحياة' end || ': هل تعرف الإجابة؟'
    when 'en' then 'Today''s question in the ' || case split_part(p_channel, '-', 2) when 'maths' then 'Mathematics'
                     when 'physics' then 'Physical sciences' else 'Natural and life sciences' end
                   || ' channel: do you know the answer?'
    else 'Question du jour dans la chaîne ' || case split_part(p_channel, '-', 2) when 'maths' then 'Mathématiques'
           when 'physics' then 'Sciences physiques' else 'SVT' end || ' : tu connais la réponse ?' end
$b$;

create table if not exists public.kl_channel_push_tests (
  id         bigint generated by default as identity primary key,
  user_id    uuid not null references public.profiles(id) on delete cascade,
  channel_id text not null,
  tokens     text[] not null default '{}',
  asked_at   timestamptz not null default now(),
  sent_at    timestamptz
);
create index if not exists kl_channel_push_tests_open on public.kl_channel_push_tests (asked_at) where sent_at is null;
alter table public.kl_channel_push_tests enable row level security;   -- no policy: functions only
revoke all on public.kl_channel_push_tests from anon, authenticated;

create or replace function public.channel_push_test_me(p_token text default null, p_send boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = public
as $t$
-- Founder-only "Test channel push" (Reminders diagnostics panel). Allowed: push testers (kl_push_testers, SQL 66) or
-- an account whose fingerprint is in app_config push_channel_testers (sha256 of the lowercase user id, like the
-- p2_* switches; never a raw id). Everybody else: 'not_allowed', nothing happens.
-- Answers the server check (what a REAL channel push would do right now for this account) and, when p_send, queues
-- ONE channel-style push to this phone (p_token, when it is one of this account's tokens; else all its phones).
-- push_batch sends it at the next 15-minute run. Max one test a minute. Never returns a token or a user id.
declare
  uid    uuid := auth.uid();
  now_dz timestamp := now() at time zone 'Africa/Algiers';
  today  date := (now() at time zone 'Africa/Algiers')::date;
  mn     int := extract(hour from now_dz)::int * 60 + extract(minute from now_dz)::int;
  v_switch boolean; v_quiet text; v_window boolean; v_bell int; v_sent int; v_max int; v_phones int;
  v_channel text; v_tokens text[]; v_check jsonb; v_last jsonb;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if not exists (select 1 from public.kl_push_testers k where k.user_id = uid)
     and not coalesce((select c.value from public.app_config c where c.key = 'push_channel_testers'), '[]'::jsonb)
             ? ('sha256:' || encode(sha256(convert_to(lower(uid::text), 'UTF8')), 'hex')) then
    return jsonb_build_object('ok', false, 'error', 'not_allowed');
  end if;
  v_switch := coalesce((select c.value from public.app_config c where c.key = 'push_channels_enabled'), 'false'::jsonb) = 'true'::jsonb;
  v_quiet := public._push_quiet_reason(now_dz);
  v_window := mn between 13 * 60 + 5 and 21 * 60 + 59
              and mn >= (case extract(isodow from now_dz)::int when 2 then 12 * 60 when 5 then 0 when 6 then 0 else 17 * 60 end);
  select count(*) into v_bell from public.kl_channel_members m
   where m.user_id = uid and m.joined and m.push and m.channel_id ~ '^(se|m|mtm)-(maths|physics|svt)$';
  select count(*) into v_sent from public.kl_channel_push_log l where l.user_id = uid and l.day = today;
  v_max := public._cfg_int('push_channels_max_day', 3);
  select count(*) into v_phones from public.push_tokens t where t.user_id = uid;
  select m.channel_id into v_channel from public.kl_channel_members m
   where m.user_id = uid and m.joined and m.channel_id ~ '^(se|m|mtm)-(maths|physics|svt)$'
   order by m.push desc, m.channel_id limit 1;
  v_channel := coalesce(v_channel, 'se-maths');
  v_check := jsonb_build_object('switch_on', v_switch, 'quiet', v_quiet, 'window_open', v_window,
    'bell_channels', v_bell, 'sent_today', v_sent, 'max_day', v_max, 'phones', v_phones,
    'ramadan', public._ramadan_cfg(today) is not null, 'time', to_char(now_dz, 'HH24:MI'),
    'would_send_now', v_switch and v_quiet is null and v_window and v_bell > 0 and v_sent < v_max and v_phones > 0);
  select jsonb_build_object('asked', to_char(t.asked_at at time zone 'Africa/Algiers', 'HH24:MI'),
                            'sent', to_char(t.sent_at at time zone 'Africa/Algiers', 'HH24:MI'), 'channel', t.channel_id)
    into v_last from public.kl_channel_push_tests t where t.user_id = uid order by t.id desc limit 1;
  if not coalesce(p_send, true) then
    return jsonb_build_object('ok', true, 'queued', false, 'channel', v_channel, 'check', v_check, 'last', v_last);
  end if;
  if exists (select 1 from public.kl_channel_push_tests t where t.user_id = uid and t.asked_at > now() - interval '60 seconds') then
    return jsonb_build_object('ok', false, 'error', 'too_soon', 'check', v_check, 'last', v_last);
  end if;
  select array_agg(t.token) into v_tokens from public.push_tokens t where t.user_id = uid and t.token = p_token;
  if v_tokens is null then
    select array_agg(t.token order by t.updated_at desc) into v_tokens from public.push_tokens t where t.user_id = uid;
  end if;
  if v_tokens is null then
    return jsonb_build_object('ok', false, 'error', 'no_token', 'check', v_check, 'last', v_last);
  end if;
  insert into public.kl_channel_push_tests (user_id, channel_id, tokens) values (uid, v_channel, v_tokens);
  return jsonb_build_object('ok', true, 'queued', true, 'channel', v_channel, 'this_phone', p_token is not null
                            and cardinality(v_tokens) = 1 and v_tokens[1] = p_token, 'check', v_check, 'last', v_last);
end
$t$;

CREATE OR REPLACE FUNCTION public._push_batch_at(p_limit integer, p_now timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  now_dz timestamp := p_now at time zone 'Africa/Algiers';   -- 121: the clock is a parameter (tests)
  today  date := (p_now at time zone 'Africa/Algiers')::date;
  steps  jsonb := coalesce((select value from public.app_config where key = 'push_missed_days'), '[1,3,6,13]');
  out    jsonb := '[]'::jsonb;
  r      record;
  tpl    record;
  title  text; body text;
  v_kind text;   -- 83
  v_q bigint; v_n int;   -- 85
begin
  if coalesce((select value from public.app_config where key = 'push_enabled'), 'true'::jsonb) <> 'true'::jsonb then
    return out;
  end if;
  -- 121: founder "Test channel push" (Reminders diagnostics; testers only, channel_push_test_me): sent at this
  -- run even in a quiet time (it is a test, the panel says so), the same text as a real channel push, never counted
  -- in the 3-a-day channel log.
  for r in
    select t.id, t.channel_id, t.tokens, coalesce(p.preferred_language, 'fr') as lang
      from public.kl_channel_push_tests t
      join public.profiles p on p.id = t.user_id
     where t.sent_at is null and t.asked_at > p_now - interval '1 hour'
     order by t.id
     limit 5
  loop
    update public.kl_channel_push_tests set sent_at = p_now where id = r.id;
    out := out || jsonb_build_object('tokens', to_jsonb(r.tokens), 'title', 'Fhemt',
                                     'body', public._channel_push_body(r.lang, r.channel_id),
                                     'kind', 'channel', 'channel', r.channel_id, 'step', 0, 'test', true);
  end loop;
  -- 115 + 121: night (22:00, Ramadan 23:30) / school / Maghrib (Ramadan: iftar) -> nothing else this run
  if public._push_quiet_reason(now_dz) is not null then return out; end if;
  -- 85: question stats for the comeback text, refreshed at most once every 20 hours (one batch, not per push)
  if coalesce((select max(q.updated_at) from public.kl_question_stats q), '-infinity'::timestamptz) < p_now - interval '20 hours' then
    perform public._refresh_question_stats();
  end if;

  for r in
    select s.user_id, s.step, coalesce(p.preferred_language, 'fr') as lang,
           array_agg(t.token) as tokens
      from public.user_reminder_state s
      join public.profiles p on p.id = s.user_id
      join public.push_tokens t on t.user_id = s.user_id
     where not coalesce(s.unsubscribed, false)
       and not coalesce(s.stopped, false)
       and (s.paused_until is null or s.paused_until < p_now)
       and s.step < jsonb_array_length(steps)   -- 85: one step per entry of push_missed_days
       and extract(isodow from now_dz)::smallint = any(coalesce(s.study_days, '{1,2,3,4,5,6,7}'::smallint[]))
       and extract(hour from now_dz) * 60 + extract(minute from now_dz) >=
           public._push_nudge_minute(today, s.study_time, '18:00')   -- 121: own time + 60, latest 21:30 (Ramadan: 22:00-23:15)
       and today - (s.last_active_at at time zone 'Africa/Algiers')::date - 1 >= (steps ->> s.step::int)::int
       and (s.last_sent_at is null or s.last_sent_at < p_now - interval '20 hours')
       and not exists (select 1 from public.kl_push_log l where l.user_id = s.user_id and l.day = today)
     group by s.user_id, s.step, p.preferred_language
     order by s.last_active_at desc
     limit greatest(p_limit, 0)
  loop
    select t.title, t.body into tpl
      from public.kl_notification_templates t
     where t.enabled and t.kind = 'comeback' and t.lang = r.lang and t.weight > 0
       and position('{name}' in t.title || t.body) = 0
     order by random() * t.weight desc limit 1;
    if tpl.body is not null then
      title := tpl.title; body := tpl.body;
    elsif r.lang = 'ar' then
      title := 'KampusLink'; body := 'بطاقاتك في انتظارك. 10 دقائق تكفي اليوم.';
    elsif r.lang = 'en' then
      title := 'KampusLink'; body := 'Your cards are waiting. 10 minutes is enough today.';
    else
      title := 'KampusLink'; body := 'Tes cartes t''attendent. 10 minutes suffisent aujourd''hui.';
    end if;
    -- 85: students on the new app (they did «تحدي اليوم») get a real bac question to come back to:
    -- "N of 10 students got this wrong. Do you know the answer?" - N from real first answers, only when at least
    -- push_pct_min_answers (30) students answered it; else "A bac question for you. 30 seconds?".
    -- The question is from a subject they studied and one they never answered. The app opens it (question_id).
    v_q := null; v_n := null;
    if exists (select 1 from public.kl_daily5_results d where d.user_id = r.user_id) then
      select qs.question_id, round(10.0 * qs.wrong / qs.n)::int into v_q, v_n
        from public.kl_question_stats qs
        join public.learn_questions q on q.id = qs.question_id
        join public.learn_lessons l on l.id = q.lesson_id and l.status = 'published'
       where qs.n >= public._cfg_int('push_pct_min_answers', 30)
         and round(10.0 * qs.wrong / qs.n) between 3 and 9
         and l.module_id in (select l2.module_id from public.learn_quiz_attempts a2
                               join public.learn_lessons l2 on l2.id = a2.lesson_id where a2.user_id = r.user_id)
         and not exists (select 1 from public.learn_quiz_attempts a3
                          where a3.user_id = r.user_id and a3.question_id = qs.question_id)
       order by md5(qs.question_id::text || today::text || r.user_id::text)
       limit 1;
      title := 'Fhemt';
      if v_q is not null then
        body := case r.lang when 'ar' then v_n || ' من 10 تلاميذ أخطأوا في هذا السؤال. هل تعرف الإجابة؟'
                            when 'en' then v_n || ' of 10 students got this wrong. Do you know the answer?'
                            else v_n || ' élèves sur 10 se sont trompés. Tu connais la réponse ?' end;
      else
        body := case r.lang when 'ar' then 'سؤال من البكالوريا ينتظرك. 30 ثانية؟'
                            when 'en' then 'A bac question for you. 30 seconds?'
                            else 'Une question du bac pour toi. 30 secondes ?' end;
      end if;
    end if;
    -- mark first (at most once), the Worker sends right after
    update public.user_reminder_state set step = r.step + 1, last_sent_at = p_now where user_id = r.user_id;
    insert into public.kl_push_log (user_id, day, step, tokens) values (r.user_id, today, r.step + 1, cardinality(r.tokens))
      on conflict (user_id, day) do nothing;
    out := out || jsonb_build_object('tokens', to_jsonb(r.tokens), 'title', title, 'body', body,
                                     'kind', 'comeback', 'step', r.step + 1, 'question_id', v_q);   -- 85
  end loop;
  -- 83: the daily push «تحدي اليوم». Only students on the new app (they finished a challenge before), who studied
  -- yesterday or today (step 0: the comeback push above is for the others), have not done today's challenge
  -- and whose day does not count yet. Still max 1 server push a day (kl_push_log user+day) and the phone's own
  -- reminder first (their time + 60 min, latest 21:30; no time = 20:00). Never in school hours (Sun-Thu before
  -- 17:00, Tuesday before 12:00). Streak of 2+ = "your streak" text, else "today's challenge" text.
  if coalesce((select value from public.app_config where key = 'push_daily5_enabled'), 'true'::jsonb) = 'true'::jsonb then
    for r in
      select s.user_id, coalesce(p.preferred_language, 'fr') as lang, array_agg(t.token) as tokens,
             case when st.last_active_date >= today - 1 then coalesce(st.current_streak, 0) else 0 end as streak
        from public.user_reminder_state s
        join public.profiles p on p.id = s.user_id
        join public.push_tokens t on t.user_id = s.user_id
        left join public.study_stats st on st.user_id = s.user_id
       where not coalesce(s.unsubscribed, false)
         and not coalesce(s.stopped, false)
         and (s.paused_until is null or s.paused_until < p_now)
         and s.step = 0
         and extract(isodow from now_dz)::smallint = any(coalesce(s.study_days, '{1,2,3,4,5,6,7}'::smallint[]))
         and extract(hour from now_dz) * 60 + extract(minute from now_dz) >=
             greatest(public._push_nudge_minute(today, s.study_time, '19:00'),   -- 121 (Ramadan: later)
                      case extract(isodow from now_dz)::int when 2 then 12 * 60 when 5 then 0 when 6 then 0 else 17 * 60 end)
         and exists (select 1 from public.kl_daily5_results d where d.user_id = s.user_id)
         and not exists (select 1 from public.kl_daily5_results d where d.user_id = s.user_id and d.day = today)
         and not exists (select 1 from public.study_daily x where x.user_id = s.user_id and x.day = today
                                                              and x.streak_state = 'done')
         and (s.last_sent_at is null or s.last_sent_at < p_now - interval '20 hours')
         and not exists (select 1 from public.kl_push_log l where l.user_id = s.user_id and l.day = today)
       group by s.user_id, p.preferred_language, st.last_active_date, st.current_streak
       order by s.user_id
       limit greatest(p_limit - jsonb_array_length(out), 0)
    loop
      v_kind := case when r.streak >= 2 then 'streak_save' else 'daily5' end;

      select t.title, t.body into tpl
        from public.kl_notification_templates t
       where t.enabled and t.kind = v_kind and t.lang = r.lang and t.weight > 0
         and position('{name}' in t.title || t.body) = 0
       order by random() * t.weight desc limit 1;
      if tpl.body is not null then
        title := tpl.title; body := tpl.body;
      elsif v_kind = 'streak_save' then
        title := 'Fhemt 🔥 ' || r.streak;
        body := case r.lang when 'ar' then 'تحدي اليوم يكمّل سلسلتك: 5 أسئلة فقط.'
                            when 'en' then 'Today''s challenge keeps your streak going: just 5 questions.'
                            else 'Le défi du jour prolonge ta série : juste 5 questions.' end;
      else
        title := 'Fhemt';
        body := case r.lang when 'ar' then 'تحدي اليوم جاهز: 5 أسئلة بمستوى البكالوريا.'
                            when 'en' then 'Today''s challenge is ready: 5 bac-level questions.'
                            else 'Le défi du jour est prêt : 5 questions niveau bac.' end;
      end if;
      title := replace(title, '{streak}', r.streak::text);
      body := replace(body, '{streak}', r.streak::text);
      update public.user_reminder_state set last_sent_at = p_now where user_id = r.user_id;
      insert into public.kl_push_log (user_id, day, step, tokens, kind)
      values (r.user_id, today, 0, cardinality(r.tokens), v_kind)
      on conflict (user_id, day) do nothing;
      out := out || jsonb_build_object('tokens', to_jsonb(r.tokens), 'title', title, 'body', body,
                                       'kind', v_kind, 'step', 0);
    end loop;
  end if;
  -- 105: channel pushes. Each joined subject channel with the bell ON: «سؤال اليوم» of that channel, once a day per
  -- channel, max push_channels_max_day (3) a day per student, own log (the 1-a-day rule above is untouched), never in
  -- school hours (same rule as the daily push), only 13:05-21:59 (the poll is at 13:00, nothing after 22:00).
  if coalesce((select value from public.app_config where key = 'push_channels_enabled'), 'false'::jsonb) = 'true'::jsonb
     and extract(hour from now_dz) * 60 + extract(minute from now_dz) between 13 * 60 + 5 and 21 * 60 + 59
     and extract(hour from now_dz) * 60 + extract(minute from now_dz) >=
         (case extract(isodow from now_dz)::int when 2 then 12 * 60 when 5 then 0 when 6 then 0 else 17 * 60 end) then
    for r in
      select m.user_id, m.channel_id, coalesce(p.preferred_language, 'fr') as lang, array_agg(t.token) as tokens
        from public.kl_channel_members m
        join public.profiles p on p.id = m.user_id
        join public.push_tokens t on t.user_id = m.user_id
        left join public.user_reminder_state s on s.user_id = m.user_id
       where m.joined and m.push
         and m.channel_id ~ '^(se|m|mtm)-(maths|physics|svt)$'   -- 121: + TM physics channel
         and not coalesce(s.unsubscribed, false)
         and not coalesce(s.stopped, false)
         and (s.paused_until is null or s.paused_until < p_now)
         and not exists (select 1 from public.kl_channel_push_log l
                          where l.user_id = m.user_id and l.day = today and l.channel_id = m.channel_id)
       group by m.user_id, m.channel_id, p.preferred_language
       order by m.user_id, m.channel_id
       limit greatest(p_limit - jsonb_array_length(out), 0)
    loop
      -- max a day per student, counted again here (several channels of one student in this same run)
      continue when (select count(*) from public.kl_channel_push_log l where l.user_id = r.user_id and l.day = today)
                    >= public._cfg_int('push_channels_max_day', 3);
      insert into public.kl_channel_push_log (user_id, day, channel_id, tokens)
      values (r.user_id, today, r.channel_id, cardinality(r.tokens))
      on conflict (user_id, day, channel_id) do nothing;
      continue when not found;
      title := 'Fhemt';
      body := public._channel_push_body(r.lang, r.channel_id);   -- 121: one text (also the founder test)
      out := out || jsonb_build_object('tokens', to_jsonb(r.tokens), 'title', title, 'body', body,
                                       'kind', 'channel', 'channel', r.channel_id, 'step', 0);
    end loop;
  end if;
  return out;
end
$function$;

CREATE OR REPLACE FUNCTION public.push_batch(p_limit integer DEFAULT 300)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  -- 121: the 15-minute push job (kl-push Worker). The whole rule is in _push_batch_at (clock as a parameter, so the
  -- test can check any moment: Maghrib, Ramadan nights, school hours).
  return public._push_batch_at(p_limit, now());
end
$function$;

create or replace function public.autopilot_watch_state()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'today', public.algiers_today(),
    'pushes_today', (select count(*) from public.kl_push_log where day = public.algiers_today()),
    'pushes_by_kind', coalesce((select jsonb_object_agg(kind, n) from (
        select kind, count(*) n from public.kl_push_log where day = public.algiers_today() group by kind) k), '{}'::jsonb),
    'pushes_7d_avg', (select round(count(*) / 7.0, 1) from public.kl_push_log
                       where day >= public.algiers_today() - 7 and day < public.algiers_today()),
    'channel_pushes_today', (select count(*) from public.kl_channel_push_log where day = public.algiers_today()),
    'daily5_done_today', (select count(*) from public.kl_daily5_results where day = public.algiers_today()),
    'config', coalesce((select jsonb_object_agg(key, value) from public.app_config
        where key in ('push_daily5_enabled', 'push_channels_enabled', 'push_kind_caps', 'push_paused_kinds', 'ramadan')), '{}'::jsonb),
    'ramadan_today', public._ramadan_cfg(public.algiers_today()) is not null   -- 121: kl-push skips the 21:00 'no push' alert
  )
$$;

revoke all on function public._cfg_hm(text, int) from public, anon, authenticated;
revoke all on function public._cfg_minutes(jsonb, int, int) from public, anon, authenticated;
revoke all on function public._ramadan_cfg(date) from public, anon, authenticated;
revoke all on function public._push_quiet_reason(timestamp) from public, anon, authenticated;
revoke all on function public._push_nudge_minute(date, text, text) from public, anon, authenticated;
revoke all on function public._channel_push_body(text, text) from public, anon, authenticated;
revoke all on function public._push_batch_at(integer, timestamp with time zone) from public, anon, authenticated;
revoke all on function public.push_batch(integer) from public, anon, authenticated;
revoke all on function public.autopilot_watch_state() from public, anon, authenticated;
revoke all on function public.channel_push_test_me(text, boolean) from public, anon;
grant execute on function public._push_quiet_reason(timestamp) to service_role;
grant execute on function public._push_batch_at(integer, timestamp with time zone) to service_role;
grant execute on function public.push_batch(integer) to service_role;
grant execute on function public.autopilot_watch_state() to service_role;
grant execute on function public.channel_push_test_me(text, boolean) to authenticated;

commit;

-- Check (read only)
select
  (select value ? 'from' from public.app_config where key = 'ramadan') as ramadan,
  public._ramadan_cfg('2027-02-15') is not null as ramadan_on_15_feb,
  (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'push_batch') = '261dba98b9d2e6957ddfa6529c7b649a' as push_batch_121,
  (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'autopilot_watch_state') = '809ce3ad0e55e3bb9a3da66167afd145' as watch_121,
  (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'push_batch') = '261dba98b9d2e6957ddfa6529c7b649a'
    and (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'autopilot_watch_state') = '809ce3ad0e55e3bb9a3da66167afd145'
    and public._push_quiet_reason('2027-02-15 23:00') is null and public._push_quiet_reason('2026-12-15 23:00') = 'night' as ready;
