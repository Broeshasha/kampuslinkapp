"""Generates backend/sql/121_RAMADAN_QUIET.sql, 121_ROLLBACK_RAMADAN_QUIET.sql and local_test/shim_push121.sql
from the live texts in 115 (push_batch, _push_quiet_reason) and 113 (autopilot_watch_state).
  python make_121.py <repo> [md5_121_push_batch] [md5_121_watch]"""
import json
import re
import sys
from pathlib import Path

repo = Path(sys.argv[1])
MD5_PB_121 = sys.argv[2] if len(sys.argv) > 2 else '261dba98b9d2e6957ddfa6529c7b649a'
MD5_WS_121 = sys.argv[3] if len(sys.argv) > 3 else '809ce3ad0e55e3bb9a3da66167afd145'
sql = repo / 'backend/sql'
f115 = (sql / '115_PUSH_QUIET_TIMES.sql').read_text(encoding='utf-8')
f113 = (sql / '113_AUTOPILOT.sql').read_text(encoding='utf-8')

pb115 = f115[f115.index('CREATE OR REPLACE FUNCTION public.push_batch'):]
pb115 = pb115[:pb115.index('$function$;') + len('$function$;')]
qr115 = f115[f115.index('create or replace function public._push_quiet_reason'):]
qr115 = qr115[:qr115.index('$q$;') + len('$q$;')]
ws113 = f113[f113.index('create or replace function public.autopilot_watch_state()'):]
ws113 = ws113[:ws113.index('$$;') + len('$$;')]
RAMADAN = json.loads((repo / 'tools/autopilot/data/ramadan.json').read_text(encoding='utf-8'))
FOUNDER = 'sha256:308557ff6aa683cfe4737c3f65b8f5ce00cc022d1a6d0cee06f27abb4db042a7'
MD5_PB_115 = '1bc312ab1f1af029ffdcce998228e1d3'
MD5_WS_113 = '1fea9bc1f73a76cdcdd6f924f6e41685'


def rep(s, a, b, n=1):
    assert s.count(a) == n, (a, s.count(a))
    return s.replace(a, b)


# ---- _push_batch_at (the 115 body, clock as a parameter, Ramadan-aware times, founder channel test) ----
pb = pb115
pb = rep(pb, 'CREATE OR REPLACE FUNCTION public.push_batch(p_limit integer DEFAULT 300)',
         'CREATE OR REPLACE FUNCTION public._push_batch_at(p_limit integer, p_now timestamp with time zone)')
pb = rep(pb, "  now_dz timestamp := now() at time zone 'Africa/Algiers';\n  today  date := (now() at time zone 'Africa/Algiers')::date;",
         "  now_dz timestamp := p_now at time zone 'Africa/Algiers';   -- 121: the clock is a parameter (tests)\n"
         "  today  date := (p_now at time zone 'Africa/Algiers')::date;")
pb = rep(pb, '  v_subj text;   -- 105\n', '')
pb = rep(pb, """  if extract(hour from now_dz) < 7 or extract(hour from now_dz) >= 22 then return out; end if;
  if public._push_quiet_reason(now_dz) is not null then return out; end if;   -- 115: night / school / Maghrib
""", """  -- 121: founder "Test channel push" (Reminders diagnostics; testers only, channel_push_test_me): sent at this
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
""")
pb = rep(pb, """  if coalesce((select max(q.updated_at) from public.kl_question_stats q), '-infinity'::timestamptz) < now() - interval '20 hours' then""",
         """  if coalesce((select max(q.updated_at) from public.kl_question_stats q), '-infinity'::timestamptz) < p_now - interval '20 hours' then""")
pb = rep(pb, '(s.paused_until is null or s.paused_until < now())', '(s.paused_until is null or s.paused_until < p_now)', 3)
pb = rep(pb, '(s.last_sent_at is null or s.last_sent_at < now() - interval', '(s.last_sent_at is null or s.last_sent_at < p_now - interval', 2)
pb = rep(pb, 'last_sent_at = now()', 'last_sent_at = p_now', 2)
pb = rep(pb, """       and extract(hour from now_dz) * 60 + extract(minute from now_dz) >=
           least(split_part(coalesce(nullif(s.study_time, ''), '18:00'), ':', 1)::int * 60
                 + split_part(coalesce(nullif(s.study_time, ''), '18:00'), ':', 2)::int + 60, 21 * 60 + 30)""",
         """       and extract(hour from now_dz) * 60 + extract(minute from now_dz) >=
           public._push_nudge_minute(today, s.study_time, '18:00')   -- 121: own time + 60, latest 21:30 (Ramadan: 22:00-23:15)""")
pb = rep(pb, """             greatest(least(split_part(coalesce(nullif(s.study_time, ''), '19:00'), ':', 1)::int * 60
                            + split_part(coalesce(nullif(s.study_time, ''), '19:00'), ':', 2)::int + 60, 21 * 60 + 30),""",
         """             greatest(public._push_nudge_minute(today, s.study_time, '19:00'),   -- 121 (Ramadan: later)""")
pb = rep(pb, "         and m.channel_id ~ '^(se|m)-(maths|physics|svt)$'",
         "         and m.channel_id ~ '^(se|m|mtm)-(maths|physics|svt)$'   -- 121: + TM physics channel")
body_old = pb[pb.index("      v_subj := split_part(r.channel_id, '-', 2);"):]
body_old = body_old[:body_old.index("else 'SVT' end || ' : tu connais la réponse ?' end;") + len("else 'SVT' end || ' : tu connais la réponse ?' end;")]
pb = rep(pb, body_old, """      title := 'Fhemt';
      body := public._channel_push_body(r.lang, r.channel_id);   -- 121: one text (also the founder test)""")
assert 'now()' not in pb, 'now() left in _push_batch_at'
assert ">= 22" not in pb
pb_at = pb

# _channel_push_body: the 105 texts, verbatim
ch_body = """create or replace function public._channel_push_body(p_lang text, p_channel text)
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
$b$;"""
# sanity: same words as 105/115
for w in ("'سؤال اليوم في قناة '", "'Natural and life sciences'", "' : tu connais la réponse ?'"):
    assert w in pb115, w

wrapper = """CREATE OR REPLACE FUNCTION public.push_batch(p_limit integer DEFAULT 300)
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
$function$;"""

ramadan_json = json.dumps(RAMADAN, ensure_ascii=False, indent=None, separators=(', ', ': ')).replace("'", "''")

helpers = """create or replace function public._cfg_hm(p text, p_default int)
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
$n$;"""

test_fn = """create table if not exists public.kl_channel_push_tests (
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
$t$;"""

ws121 = rep(ws113, "        where key in ('push_daily5_enabled', 'push_channels_enabled', 'push_kind_caps', 'push_paused_kinds')), '{}'::jsonb)\n  )",
            "        where key in ('push_daily5_enabled', 'push_channels_enabled', 'push_kind_caps', 'push_paused_kinds', 'ramadan')), '{}'::jsonb),\n"
            "    'ramadan_today', public._ramadan_cfg(public.algiers_today()) is not null   -- 121: kl-push skips the 21:00 'no push' alert\n  )")

guard = f"""do $chk$
declare h text; w text;
begin
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'push_batch';
  if h is distinct from '{MD5_PB_115}' and h is distinct from '{MD5_PB_121}' then
    raise exception '121 STOPPED: the live push_batch is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
  select md5(replace(p.prosrc, chr(13), '')) into w from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'autopilot_watch_state';
  if w is distinct from '{MD5_WS_113}' and w is distinct from '{MD5_WS_121}' then
    raise exception '121 STOPPED: the live autopilot_watch_state is not the expected version (md5 %). Nothing changed. Send this line to Claude.', w;
  end if;
  if to_regclass('public.kl_prayer_times') is null or to_regclass('public.kl_channel_members') is null
     or to_regclass('public.kl_push_testers') is null then
    raise exception '121 STOPPED: 66, 103 and 115 must run first. Nothing changed.';
  end if;
end $chk$;"""

header = f"""-- 121_RAMADAN_QUIET.sql  (founder 5 Dec: RAMADAN MODE + "Test channel push" + one quiet rule everywhere)
--
-- 1) app_config 'ramadan' (sent to every phone in the catalog, read by SQL, the app, the Night Battle builder and the
--    day simulator = ONE rule everywhere). Dates are an ESTIMATE ("estimated": true): Ministry of Religious Affairs
--    calculated calendar 1448, 1 Ramadan = Mon 8 Feb 2027, 30 days to Tue 9 Mar. When Algeria announces, the founder
--    changes only the dates (no new app, no new SQL), e.g.:
--      update public.app_config set value = value || '{{"from": "2027-02-09", "to": "2027-03-10", "estimated": false}}'::jsonb,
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
"""

out121 = f"""{header}
begin;

{guard}

insert into public.app_config (key, value) values
  ('ramadan', '{ramadan_json}'::jsonb),
  ('push_channel_testers', '["{FOUNDER}"]'::jsonb)
on conflict (key) do nothing;

{helpers}

{ch_body}

{test_fn}

{pb_at}

{wrapper}

{ws121}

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
  (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'push_batch') = '{MD5_PB_121}' as push_batch_121,
  (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'autopilot_watch_state') = '{MD5_WS_121}' as watch_121,
  (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'push_batch') = '{MD5_PB_121}'
    and (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'autopilot_watch_state') = '{MD5_WS_121}'
    and public._push_quiet_reason('2027-02-15 23:00') is null and public._push_quiet_reason('2026-12-15 23:00') = 'night' as ready;
"""

rollback = f"""-- 121_ROLLBACK_RAMADAN_QUIET.sql - ONLY if the engineer asks. Never part of a normal hand-off.
-- Back to the 115 push_batch + quiet rule and the 113 autopilot_watch_state. app_config 'ramadan' is switched off
-- ("enabled": false: the app stops using it too), the founder channel test can no longer be called. The new tables
-- and helper functions stay (no DROP, no delete). Safe to run twice.
-- Expected result (last select): push_batch_115 = true | watch_113 = true | ramadan_off = true
begin;

{qr115}
revoke all on function public._push_quiet_reason(timestamp) from public, anon, authenticated;
grant execute on function public._push_quiet_reason(timestamp) to service_role;

{pb115}

{ws113}

update public.app_config set value = value || '{{"enabled": false}}'::jsonb, updated_at = now() where key = 'ramadan';
revoke all on function public.channel_push_test_me(text, boolean) from public, anon, authenticated;

commit;

select
  (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'push_batch') = '{MD5_PB_115}' as push_batch_115,
  (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'autopilot_watch_state') = '{MD5_WS_113}' as watch_113,
  (select value -> 'enabled' = 'false'::jsonb from public.app_config where key = 'ramadan') as ramadan_off;
"""

shim = f"""-- LOCAL TEST ONLY (throw-away Postgres): what 115/116, 119/120 and 121/122 need. Never run on Supabase.
-- push_batch = the live 115 text, autopilot_watch_state = the live 113 text (copied from those files).
create extension if not exists pgcrypto;
do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin; end if;
end $$;
create schema if not exists auth;
create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(coalesce(current_setting('request.jwt.claim.sub', true),
                         (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')), '')::uuid $$;
create table public.app_config (key text primary key, value jsonb not null, updated_at timestamptz not null default now());
create table public.profiles (id uuid primary key, preferred_language text);
create table public.push_tokens (token text primary key, user_id uuid not null references public.profiles(id) on delete cascade,
  platform text not null default 'android', updated_at timestamptz not null default now());
create table public.user_reminder_state (user_id uuid primary key references public.profiles(id), step int not null default 0,
  last_active_at timestamptz not null default now(), last_sent_at timestamptz, unsubscribed boolean not null default false,
  stopped boolean not null default false, paused_until timestamptz, study_time text,
  study_days smallint[] not null default '{{1,2,3,4,5,6,7}}', study_slot text);
create table public.kl_push_log (id bigint generated by default as identity primary key,
  user_id uuid not null references public.profiles(id) on delete cascade, day date not null, step smallint not null,
  sent_at timestamptz not null default now(), tokens int not null default 0, kind text);
create unique index kl_push_log_user_day on public.kl_push_log (user_id, day);
create table public.kl_notification_templates (id bigint generated by default as identity primary key, kind text not null,
  lang text not null, title text not null, body text not null, weight smallint not null default 1,
  enabled boolean not null default true);
create table public.kl_question_stats (question_id bigint primary key, n int, wrong int, updated_at timestamptz default now());
create table public.learn_lessons (id bigint primary key, module_id bigint, status text);
create table public.learn_questions (id bigint primary key, lesson_id bigint);
create table public.learn_quiz_attempts (user_id uuid, lesson_id bigint, question_id bigint);
create table public.kl_daily5_results (user_id uuid, day date);
create table public.study_stats (user_id uuid primary key, last_active_date date, current_streak int);
create table public.study_daily (user_id uuid, day date, streak_state text);
create table public.kl_channel_members (user_id uuid not null references public.profiles(id) on delete cascade,
  channel_id text not null check (channel_id ~ '^[a-z0-9-]{{2,40}}$'), joined boolean not null default true,
  push boolean not null default false, joined_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  primary key (user_id, channel_id));
create table public.kl_channel_push_log (user_id uuid not null references public.profiles(id) on delete cascade, day date not null,
  channel_id text not null, tokens int not null default 0, created_at timestamptz not null default now(),
  primary key (user_id, day, channel_id));
create table public.kl_push_testers (user_id uuid primary key references public.profiles(id) on delete cascade,
  added_at timestamptz not null default now());
create or replace function public._refresh_question_stats() returns void language sql as $$
  update public.kl_question_stats set updated_at = now() $$;
create or replace function public._cfg_int(p_key text, p_default int)
returns int language sql stable security definer set search_path = public as $f$
  select coalesce((select (c.value #>> '{{}}')::int from public.app_config c where c.key = p_key), p_default)
$f$;
create or replace function public.algiers_today()
returns date language sql stable as $$
  select (now() at time zone 'Africa/Algiers')::date
$$;
insert into public.app_config (key, value) values
  ('push_enabled', 'true'), ('push_missed_days', '[1,3,6,13]'), ('push_daily5_enabled', 'true'),
  ('push_channels_enabled', 'false'), ('push_channels_max_day', '3'),
  ('reminder_slots', '{{"after_school": "18:30", "after_dinner": "20:30", "late_evening": "21:30"}}');
insert into public.profiles values ('00000000-0000-0000-0000-000000000001', 'fr'), ('00000000-0000-0000-0000-000000000002', 'ar'),
  ('00000000-0000-0000-0000-000000000003', 'en');
insert into public.kl_push_testers values ('00000000-0000-0000-0000-000000000003');
{pb115}
{ws113}
"""

(sql / '121_RAMADAN_QUIET.sql').write_text(out121, encoding='utf-8', newline='\n')
(sql / '121_ROLLBACK_RAMADAN_QUIET.sql').write_text(rollback, encoding='utf-8', newline='\n')
(sql / 'local_test/shim_push121.sql').write_text(shim, encoding='utf-8', newline='\n')
print('written')
