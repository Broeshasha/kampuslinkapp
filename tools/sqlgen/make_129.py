"""Generates backend/sql/129_NB_SERVER_REMINDER.sql, its rollback and 130_TEST_NB_SERVER_REMINDER.sql from the
written file 127 (127 / 128 are never edited). Founder items D12-D18 (8 Dec 2026): the Night Battle reminders never
reached his phone (local alarm + FCM topic nb_<stream> unreliable on budget phones). 129 saves the student's
"Remind me" on the server and sends the Night Battle reminder from push_batch (kl-push), like the other pushes.
  python tools/sqlgen/make_129.py
"""
import hashlib
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SQL = ROOT / 'backend' / 'sql'
S125 = (SQL / '125_PUSH_SPACING.sql').read_text(encoding='utf-8').replace('\r\n', '\n')
S127 = (SQL / '127_PUSH_STEP_CAP.sql').read_text(encoding='utf-8').replace('\r\n', '\n')


def block(src, start, end):
    i = src.index(start)
    j = src.index(end, i) + len(end)
    return src[i:j]


def body_md5(fn_sql):
    tag = re.search(r'(\$[a-z]*\$)', fn_sql).group(1)
    a = fn_sql.index(tag) + len(tag)
    b = fn_sql.index(tag, a)
    return hashlib.md5(fn_sql[a:b].encode('utf-8')).hexdigest()


def once(s, old, new):
    assert s.count(old) == 1, old
    return s.replace(old, new)


PUSH_BATCH_MD5 = '261dba98b9d2e6957ddfa6529c7b649a'
FN125 = block(S125, 'CREATE OR REPLACE FUNCTION public._push_batch_at', '$function$;')
FN127 = block(S127, 'CREATE OR REPLACE FUNCTION public._push_batch_at', '$function$;')
MD5_125 = body_md5(FN125)
MD5_127 = body_md5(FN127)
assert MD5_125 == '8385eb056d2af5ce7587da9c0ffab394', MD5_125
assert MD5_127 == '6f7d735286c71b1f07999387a7b98ade', MD5_127

# ------------------------------------------------------------------------------------------- _push_batch_at (129)
NEW_FN = FN127
NEW_FN = once(NEW_FN,
              '  v_chs  text[]; v_sent int; v_max int;   -- 125\n',
              '  v_chs  text[]; v_sent int; v_max int;   -- 125\n'
              '  v_nb   jsonb := public._nb_server_cfg((p_now at time zone \'Africa/Algiers\')::date);   -- 129: null = no NB reminder\n'
              '  v_mn   int := extract(hour from p_now at time zone \'Africa/Algiers\')::int * 60\n'
              '               + extract(minute from p_now at time zone \'Africa/Algiers\')::int;   -- 129: minute of the day\n'
              '  v_txt  jsonb;   -- 129\n')
TESTS = """  -- 129: founder server tests of the other kinds (push_test_me 'nb' / 'daily5' / 'comeback'; testers only), like
  -- the channel test above: sent at this run even in a quiet time, title "Test: ...", flagged test, never logged
  -- (no kl_push_log / kl_nb_push_log row: the real pushes of the day are not changed by a test).
  for r in
    select t.id, t.kind, t.tokens, coalesce(p.preferred_language, 'fr') as lang
      from public.kl_push_tests t
      join public.profiles p on p.id = t.user_id
     where t.sent_at is null and t.asked_at > p_now - interval '1 hour'
     order by t.id
     limit 5
  loop
    update public.kl_push_tests set sent_at = p_now where id = r.id;
    if r.kind = 'nb' then
      v_txt := public._nb_push_text(r.lang, coalesce((v_nb ->> 'start')::int, 20 * 60 + 30),
                                    coalesce((v_nb ->> 'minutes_before')::int, 15));
      out := out || jsonb_build_object('tokens', to_jsonb(r.tokens), 'title', 'Test: ' || (v_txt ->> 'title'),
                                       'body', v_txt ->> 'body', 'kind', 'nb', 'day', today::text, 'step', 0, 'test', true);
    elsif r.kind = 'daily5' then
      out := out || jsonb_build_object('tokens', to_jsonb(r.tokens), 'title', 'Test: Fhemt',
        'body', case r.lang when 'ar' then 'تحدي اليوم جاهز: 5 أسئلة بمستوى البكالوريا.'
                            when 'en' then 'Today''s challenge is ready: 5 bac-level questions.'
                            else 'Le défi du jour est prêt : 5 questions niveau bac.' end,
        'kind', 'daily5', 'step', 0, 'test', true);
    else
      out := out || jsonb_build_object('tokens', to_jsonb(r.tokens), 'title', 'Test: Fhemt',
        'body', case r.lang when 'ar' then 'بطاقاتك في انتظارك. 10 دقائق تكفي اليوم.'
                            when 'en' then 'Your cards are waiting. 10 minutes is enough today.'
                            else 'Tes cartes t''attendent. 10 minutes suffisent aujourd''hui.' end,
        'kind', 'comeback', 'step', 0, 'test', true);
    end if;
  end loop;
"""
NEW_FN = once(NEW_FN, '  -- 115 + 121: night (22:00, Ramadan 23:30)', TESTS + '  -- 115 + 121: night (22:00, Ramadan 23:30)')
NB_PART = """  -- 129: the Night Battle reminder from the server (founder 8 Dec: the phone's own alarm and the FCM topic did
  -- not reach budget phones). Students who asked for it (kl_nb_reminders: every night, or tonight = today; their own
  -- switch, so the study-reminder state is not looked at), from the reminder minute to the start (normal 20:15-20:29,
  -- Ramadan 21:30-21:44: kl-push runs every 15 min), game nights only (_nb_server_cfg: never Friday, no off day,
  -- switch app_config nb_server_reminder), ONCE a night (kl_nb_push_log), never in a quiet time (above), never
  -- counted in the 1-a-day rule (kl_push_log untouched). The app drops its own alarm for tonight when it arrives.
  if v_nb is not null and v_mn >= (v_nb ->> 'remind_at')::int and v_mn < (v_nb ->> 'start')::int then
    for r in
      select k.user_id, coalesce(p.preferred_language, 'fr') as lang,
             (select array_agg(t.token order by t.token) from public.push_tokens t where t.user_id = k.user_id) as tokens
        from public.kl_nb_reminders k
        join public.profiles p on p.id = k.user_id
       where (k.mode = 'every' or (k.mode = 'tonight' and k.tonight_day = today))
         and exists (select 1 from public.push_tokens t where t.user_id = k.user_id)
         and not exists (select 1 from public.kl_nb_push_log l where l.user_id = k.user_id and l.day = today)
       order by k.user_id
       limit greatest(p_limit, (v_nb ->> 'max_per_run')::int, 0)
    loop
      insert into public.kl_nb_push_log (user_id, day, tokens, created_at)
      values (r.user_id, today, cardinality(r.tokens), p_now)
      on conflict (user_id, day) do nothing;
      continue when not found;
      v_txt := public._nb_push_text(r.lang, (v_nb ->> 'start')::int, (v_nb ->> 'start')::int - v_mn);
      out := out || jsonb_build_object('tokens', to_jsonb(r.tokens), 'title', v_txt ->> 'title', 'body', v_txt ->> 'body',
                                       'kind', 'nb', 'day', today::text, 'step', 0);
    end loop;
  end if;
"""
QUIET = '  if public._push_quiet_reason(now_dz) is not null then return out; end if;\n'
NEW_FN = once(NEW_FN, QUIET, QUIET + NB_PART)
NEW_MD5 = body_md5(NEW_FN)
assert 'now()' not in NEW_FN.split('$function$')[1], 'no clock but p_now inside _push_batch_at'
assert '>= 22' not in NEW_FN

GRANTS = ('revoke all on function public._push_batch_at(integer, timestamp with time zone) from public, anon, authenticated;\n'
          'grant execute on function public._push_batch_at(integer, timestamp with time zone) to service_role;\n')

HELPERS = r"""create or replace function public._nb_server_cfg(p_day date)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $c$
-- 129: the server Night Battle reminder of [p_day] (Algiers), in minutes of the day; null = none that day.
-- Game nights = SAME rule as tools/nb/build_nb.py and tools/autopilot/day_sim.py night_battle (v1/nb/schedule.json
-- on files.kampus-link.com, which the database cannot read): every day except Friday, minus the founder's
-- off_days. Start 20:30 (Ramadan: _ramadan_cfg nb_start, 21:45). app_config 'nb_server_reminder':
--   {"enabled": true, "minutes_before": 15}  (+ optional "start": "20:30", "off_days": ["2026-12-31"],
--   "max_per_run": 1000). No row / a broken value = enabled, 15 minutes (never an error in the push job).
declare
  v  jsonb := (select c.value from public.app_config c where c.key = 'nb_server_reminder');
  r  jsonb := public._ramadan_cfg(p_day);
  st int; b int;
begin
  if v is null or jsonb_typeof(v) <> 'object' then v := '{}'::jsonb; end if;
  if v -> 'enabled' = 'false'::jsonb then return null; end if;
  if extract(isodow from p_day)::int = 5 then return null; end if;                 -- no game on Friday
  if jsonb_typeof(v -> 'off_days') = 'array' and (v -> 'off_days') ? p_day::text then return null; end if;
  st := coalesce((r ->> 'nb_start')::int, public._cfg_hm(v ->> 'start', 20 * 60 + 30));
  b := public._cfg_minutes(v -> 'minutes_before', 15, 120);
  if b < 1 then b := 15; end if;
  return jsonb_build_object('start', st, 'remind_at', st - b, 'minutes_before', b,
                            'max_per_run', public._cfg_minutes(v -> 'max_per_run', 1000, 999));
end
$c$;

create or replace function public._nb_push_text(p_lang text, p_start int, p_left int)
returns jsonb
language sql
immutable
set search_path = public
as $x$
  -- 129: the Night Battle reminder text (title = the app's own local reminder title, ARABIC_GLOSSARY «سهرة المنافسة»;
  -- body = when it starts, honest minutes). One place for the real push and the founder test.
  select jsonb_build_object(
    'title', case p_lang when 'ar' then 'سهرة المنافسة على الساعة ' when 'en' then 'Night Battle at '
                         else 'Night Battle à ' end
             || lpad((p_start / 60)::text, 2, '0') || ':' || lpad((p_start % 60)::text, 2, '0'),
    'body', case p_lang
      when 'ar' then 'تبدأ بعد ' || greatest(p_left, 1) || case when greatest(p_left, 1) between 3 and 10 then ' دقائق' else ' دقيقة' end
                     || '. انضمّ إن أردت.'
      when 'en' then 'It starts in ' || greatest(p_left, 1) || case when p_left <= 1 then ' minute' else ' minutes' end
                     || '. Join if you feel like it.'
      else 'Ça commence dans ' || greatest(p_left, 1) || case when p_left <= 1 then ' minute' else ' minutes' end
           || '. Rejoins-nous si tu veux.' end)
$x$;
"""

TABLES = """insert into public.app_config (key, value) values
  ('nb_server_reminder', '{"enabled": true, "minutes_before": 15}'::jsonb)
on conflict (key) do nothing;

-- the student's «Remind me» for Night Battle (the phone keeps its own copy; this one is for the server push)
create table if not exists public.kl_nb_reminders (
  user_id     uuid primary key references public.profiles(id) on delete cascade,
  mode        text not null check (mode in ('tonight', 'every')),
  tonight_day date,
  updated_at  timestamptz not null default now(),
  check (mode <> 'tonight' or tonight_day is not null)
);
alter table public.kl_nb_reminders enable row level security;
do $p$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'kl_nb_reminders'
                                             and policyname = 'kl_nb_reminders_select_own') then
    create policy kl_nb_reminders_select_own on public.kl_nb_reminders for select to authenticated
      using (user_id = auth.uid());
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'kl_nb_reminders'
                                             and policyname = 'kl_nb_reminders_insert_own') then
    create policy kl_nb_reminders_insert_own on public.kl_nb_reminders for insert to authenticated
      with check (user_id = auth.uid());
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'kl_nb_reminders'
                                             and policyname = 'kl_nb_reminders_update_own') then
    create policy kl_nb_reminders_update_own on public.kl_nb_reminders for update to authenticated
      using (user_id = auth.uid()) with check (user_id = auth.uid());
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'kl_nb_reminders'
                                             and policyname = 'kl_nb_reminders_delete_own') then
    create policy kl_nb_reminders_delete_own on public.kl_nb_reminders for delete to authenticated
      using (user_id = auth.uid());
  end if;
end $p$;
revoke all on public.kl_nb_reminders from anon;
grant select, insert, update, delete on public.kl_nb_reminders to authenticated;

-- one server Night Battle reminder per student per night (NOT the 1-a-day kl_push_log)
create table if not exists public.kl_nb_push_log (
  user_id    uuid not null references public.profiles(id) on delete cascade,
  day        date not null,
  tokens     int not null default 0,
  created_at timestamptz not null default now(),
  primary key (user_id, day)
);
alter table public.kl_nb_push_log enable row level security;   -- no policy: functions only
revoke all on public.kl_nb_push_log from anon, authenticated;

-- founder server tests of the kinds nb / daily5 / comeback (channel: kl_channel_push_tests, SQL 121)
create table if not exists public.kl_push_tests (
  id       bigint generated by default as identity primary key,
  user_id  uuid not null references public.profiles(id) on delete cascade,
  kind     text not null check (kind in ('nb', 'daily5', 'comeback')),
  tokens   text[] not null default '{}',
  asked_at timestamptz not null default now(),
  sent_at  timestamptz
);
create index if not exists kl_push_tests_open on public.kl_push_tests (asked_at) where sent_at is null;
alter table public.kl_push_tests enable row level security;   -- no policy: functions only
revoke all on public.kl_push_tests from anon, authenticated;
"""

RPCS = r"""create or replace function public.get_nb_reminder()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $g$
-- 129: the student's server copy of «Remind me» (the app reads it back at start: a new phone gets its choice back)
-- + tonight's server reminder time. 'tonight' of an older day = off.
declare
  uid   uuid := auth.uid();
  today date := (now() at time zone 'Africa/Algiers')::date;
  k     record;
  c     jsonb := public._nb_server_cfg((now() at time zone 'Africa/Algiers')::date);
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  select n.mode, n.tonight_day into k from public.kl_nb_reminders n where n.user_id = uid;
  return jsonb_build_object('ok', true,
    'mode', case when k.mode = 'every' then 'every'
                 when k.mode = 'tonight' and k.tonight_day >= today then 'tonight' else 'off' end,
    'day', case when k.mode = 'tonight' and k.tonight_day >= today then k.tonight_day::text end,
    'server', jsonb_build_object('on_tonight', c is not null,
      'remind_at', case when c is not null then lpad(((c ->> 'remind_at')::int / 60)::text, 2, '0') || ':'
                                                || lpad(((c ->> 'remind_at')::int % 60)::text, 2, '0') end,
      'start', case when c is not null then lpad(((c ->> 'start')::int / 60)::text, 2, '0') || ':'
                                            || lpad(((c ->> 'start')::int % 60)::text, 2, '0') end));
end
$g$;

create or replace function public.set_nb_reminder(p_mode text, p_day date default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $s$
-- 129: «Remind me» Night Battle, saved on the server as well as on the phone (the app sends its whole choice:
-- 'every' / 'tonight' (+ the Algiers day, default today) / 'off'). A 'tonight' sent late (queued offline, the day
-- is over) = off. Answers get_nb_reminder().
declare
  uid   uuid := auth.uid();
  today date := (now() at time zone 'Africa/Algiers')::date;
  m     text := lower(coalesce(p_mode, ''));
  d     date := coalesce(p_day, (now() at time zone 'Africa/Algiers')::date);
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if m not in ('off', 'tonight', 'every') then return jsonb_build_object('ok', false, 'error', 'bad_mode'); end if;
  if m = 'tonight' and d > today + 3 then return jsonb_build_object('ok', false, 'error', 'bad_day'); end if;
  if m = 'off' or (m = 'tonight' and d < today) then
    delete from public.kl_nb_reminders where user_id = uid;
  else
    insert into public.kl_nb_reminders (user_id, mode, tonight_day, updated_at)
    values (uid, m, case when m = 'tonight' then d end, now())
    on conflict (user_id) do update set mode = excluded.mode, tonight_day = excluded.tonight_day, updated_at = now();
  end if;
  return public.get_nb_reminder();
end
$s$;

create or replace function public.push_test_me(p_kind text, p_token text default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $t$
-- 129: founder-only server test push of one kind ('nb', 'daily5', 'comeback', 'channel') through the SAME path as
-- the real pushes (push_batch -> kl-push -> FCM), sent at the next 15-minute run even in a quiet time, labelled
-- "Test:". Allowed: push testers (kl_push_testers, SQL 66) or app_config push_channel_testers fingerprints;
-- everybody else 'not_allowed', nothing happens. 'channel' = channel_push_test_me (SQL 121/123/125).
-- 'nb' also answers the server check for tonight. Max one test a minute. Never returns a token or a user id.
declare
  uid    uuid := auth.uid();
  now_dz timestamp := now() at time zone 'Africa/Algiers';
  today  date := (now() at time zone 'Africa/Algiers')::date;
  k      text := lower(coalesce(p_kind, ''));
  c      jsonb := public._nb_server_cfg((now() at time zone 'Africa/Algiers')::date);
  v_tokens text[]; v_mode text; v_phones int; v_check jsonb; v_last jsonb; v_sent boolean;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'signed_out'); end if;
  if not exists (select 1 from public.kl_push_testers t where t.user_id = uid)
     and not coalesce((select a.value from public.app_config a where a.key = 'push_channel_testers'), '[]'::jsonb)
             ? ('sha256:' || encode(sha256(convert_to(lower(uid::text), 'UTF8')), 'hex')) then
    return jsonb_build_object('ok', false, 'error', 'not_allowed');
  end if;
  if k not in ('nb', 'daily5', 'comeback', 'channel') then
    return jsonb_build_object('ok', false, 'error', 'bad_kind');
  end if;
  if k = 'channel' then
    return public.channel_push_test_me(p_token, true) || jsonb_build_object('kind', 'channel');
  end if;
  select case when n.mode = 'every' then 'every' when n.mode = 'tonight' and n.tonight_day = today then 'tonight'
              else 'off' end into v_mode from public.kl_nb_reminders n where n.user_id = uid;
  select count(*) into v_phones from public.push_tokens t where t.user_id = uid;
  select exists (select 1 from public.kl_nb_push_log l where l.user_id = uid and l.day = today) into v_sent;
  v_check := jsonb_build_object('kind', k, 'time', to_char(now_dz, 'HH24:MI'), 'phones', v_phones,
    'quiet', public._push_quiet_reason(now_dz));
  if k = 'nb' then
    v_check := v_check || jsonb_build_object('game_night', c is not null, 'mode', coalesce(v_mode, 'off'),
      'sent_tonight', v_sent,
      'remind_at', case when c is not null then lpad(((c ->> 'remind_at')::int / 60)::text, 2, '0') || ':'
                                                || lpad(((c ->> 'remind_at')::int % 60)::text, 2, '0') end,
      'quiet_at_reminder', case when c is not null then public._push_quiet_reason(
                               today + make_interval(mins => (c ->> 'remind_at')::int)) end,
      'would_send_tonight', c is not null and coalesce(v_mode, 'off') <> 'off' and v_phones > 0 and not v_sent
        and public._push_quiet_reason(today + make_interval(mins => (c ->> 'remind_at')::int)) is null);
  end if;
  select jsonb_build_object('kind', t.kind, 'asked', to_char(t.asked_at at time zone 'Africa/Algiers', 'HH24:MI'),
                            'sent', to_char(t.sent_at at time zone 'Africa/Algiers', 'HH24:MI'))
    into v_last from public.kl_push_tests t where t.user_id = uid order by t.id desc limit 1;
  if exists (select 1 from public.kl_push_tests t where t.user_id = uid and t.asked_at > now() - interval '60 seconds') then
    return jsonb_build_object('ok', false, 'error', 'too_soon', 'kind', k, 'check', v_check, 'last', v_last);
  end if;
  select array_agg(t.token) into v_tokens from public.push_tokens t where t.user_id = uid and t.token = p_token;
  if v_tokens is null then
    select array_agg(t.token order by t.updated_at desc) into v_tokens from public.push_tokens t where t.user_id = uid;
  end if;
  if v_tokens is null then
    return jsonb_build_object('ok', false, 'error', 'no_token', 'kind', k, 'check', v_check, 'last', v_last);
  end if;
  insert into public.kl_push_tests (user_id, kind, tokens) values (uid, k, v_tokens);
  return jsonb_build_object('ok', true, 'queued', true, 'kind', k, 'this_phone', p_token is not null
                            and cardinality(v_tokens) = 1 and v_tokens[1] = p_token, 'check', v_check, 'last', v_last);
end
$t$;

create or replace function public.nb_push_test_me(p_token text default null)
returns jsonb
language sql
security definer
set search_path = public
as $n$
  -- 129: the founder's «Test reminder now» (Reminders diagnostics): the SAME server path as the real reminder
  select public.push_test_me('nb', p_token)
$n$;
"""

RPC_GRANTS = """revoke all on function public._nb_server_cfg(date) from public, anon, authenticated;
revoke all on function public._nb_push_text(text, int, int) from public, anon, authenticated;
revoke all on function public.get_nb_reminder() from public, anon;
revoke all on function public.set_nb_reminder(text, date) from public, anon;
revoke all on function public.push_test_me(text, text) from public, anon;
revoke all on function public.nb_push_test_me(text) from public, anon;
grant execute on function public.get_nb_reminder() to authenticated;
grant execute on function public.set_nb_reminder(text, date) to authenticated;
grant execute on function public.push_test_me(text, text) to authenticated;
grant execute on function public.nb_push_test_me(text) to authenticated;
"""

RUN = f"""-- 129_NB_SERVER_REMINDER.sql  (founder items D12-D18, 8 Dec 2026: Night Battle reminders never reached his phone)
-- Generated by tools/sqlgen/make_129.py from the written file 127 (127 / 128 are never edited).
--
-- 127 IS LIVE (the founder ran 127 + 128 on 8 Dec: step_cap = true, ALL 9 PASSED). 129's _push_batch_at is the
-- 127 text + the parts below, so it keeps the comeback step cap (it would also bring it if 127 were not live; the
-- guard still accepts the 125 text for that reason). Run order: 129, then the test 130.
--
-- 1) «Remind me» Night Battle (tonight / every night) is saved ON THE SERVER as well as on the phone: table
--    kl_nb_reminders (own rows only, RLS) + set_nb_reminder(p_mode, p_day) / get_nb_reminder() for the app.
-- 2) push_batch (kl-push, every 15 min) sends the Night Battle reminder itself: at start - 15 min (20:15 for 20:30;
--    Ramadan 21:30 for 21:45), game nights only (never Friday, like the Night Battle builder), to students who
--    asked (every night, or tonight = today), in their language, once a night (kl_nb_push_log), never in a quiet
--    time, NOT counted in the 1-a-day server push rule. Switch: app_config nb_server_reminder
--    {{"enabled": true, "minutes_before": 15}} ("enabled": false = no server Night Battle reminder).
-- 3) Founder-only server test pushes of every kind: push_test_me('nb' | 'daily5' | 'comeback' | 'channel') and
--    nb_push_test_me() (= «Test reminder now»): queued, sent at the next run even in a quiet time, title "Test:".
-- Nothing deleted, no DROP, no table changed (3 new tables). The kl-live topic push (old app versions) is unchanged.
-- STOPS (changes nothing) unless push_batch is the live 121 version and _push_batch_at the 125 or 127 version
-- (or already 129). Safe to run twice (the switch is NOT overwritten on a second run).
-- Test: 130_TEST_NB_SERVER_REMINDER.sql (changes nothing). Rollback: 129_ROLLBACK_NB_SERVER_REMINDER.sql (only if asked).
-- Expected result (last select): nb_tables = true | switch_on = true | step_cap = true | ready = true

begin;

do $chk$
declare h text;
begin
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'push_batch';
  if h is distinct from '{PUSH_BATCH_MD5}' then
    raise exception '129 STOPPED: the live push_batch is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = '_push_batch_at';
  if h is distinct from '{MD5_125}' and h is distinct from '{MD5_127}' and h is distinct from '{NEW_MD5}' then
    raise exception '129 STOPPED: the live _push_batch_at is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
  if to_regclass('public.kl_push_testers') is null or to_regclass('public.kl_channel_push_tests') is null
     or to_regprocedure('public.channel_push_test_me(text, boolean)') is null
     or to_regprocedure('public._ramadan_cfg(date)') is null then
    raise exception '129 STOPPED: 66 and 121 must run first. Nothing changed.';
  end if;
end $chk$;

{TABLES}
{HELPERS}
{NEW_FN}

{RPCS}
{GRANTS}{RPC_GRANTS}
commit;

-- Check (read only)
select
  to_regclass('public.kl_nb_reminders') is not null and to_regclass('public.kl_nb_push_log') is not null
    and to_regclass('public.kl_push_tests') is not null as nb_tables,
  public._nb_server_cfg('2026-12-14') is not null as switch_on,
  position('least(jsonb_array_length(steps), 4)' in (select prosrc from pg_proc where proname = '_push_batch_at')) > 0 as step_cap,
  (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'push_batch') = '{PUSH_BATCH_MD5}'
    and (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = '_push_batch_at') = '{NEW_MD5}' as ready;
"""

ROLLBACK = f"""-- 129_ROLLBACK_NB_SERVER_REMINDER.sql - ONLY if the engineer asks. Never part of a normal hand-off.
-- Puts back the exact 127 _push_batch_at (127 = the comeback step cap: it is KEPT, it is a fix). The server Night
-- Battle reminder stops (switch nb_server_reminder "enabled": false; the phone keeps its own alarm), the app can no
-- longer call set_nb_reminder / get_nb_reminder / push_test_me / nb_push_test_me (it keeps its queue and retries).
-- The 3 new tables and the helpers stay (no DROP, nothing deleted). Safe to run twice.
-- Expected result (last select): back_to_127 = true | rpcs_closed = true | switch_off = true
begin;

do $chk$
declare h text;
begin
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = '_push_batch_at';
  if h is distinct from '{NEW_MD5}' and h is distinct from '{MD5_127}' then
    raise exception '129 ROLLBACK STOPPED: the live _push_batch_at is not 129 or 127 (md5 %). Nothing changed.', h;
  end if;
end $chk$;

{FN127}

{GRANTS}
update public.app_config set value = value || '{{"enabled": false}}'::jsonb, updated_at = now()
 where key = 'nb_server_reminder' and jsonb_typeof(value) = 'object';
revoke all on function public.get_nb_reminder() from public, anon, authenticated;
revoke all on function public.set_nb_reminder(text, date) from public, anon, authenticated;
revoke all on function public.push_test_me(text, text) from public, anon, authenticated;
revoke all on function public.nb_push_test_me(text) from public, anon, authenticated;

commit;

select
  (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = '_push_batch_at') = '{MD5_127}' as back_to_127,
  not has_function_privilege('authenticated', 'public.set_nb_reminder(text, date)', 'execute')
    and not has_function_privilege('authenticated', 'public.push_test_me(text, text)', 'execute') as rpcs_closed,
  public._nb_server_cfg('2026-12-14') is null as switch_off;
"""

TEST = r"""-- 130_TEST_NB_SERVER_REMINDER.sql - run AFTER 129 (any time of day). Generated by tools/sqlgen/make_129.py.
-- Changes nothing: it ends with an error on purpose, so everything it does (4 test phones, test choices, test
-- settings, test pushes) is rolled back. Nothing is deleted. Chosen clocks (_push_batch_at): any hour works.
-- Expected last line: "NB SERVER REMINDER TEST: ALL 10 PASSED (rolled back on purpose)".
do $t$
declare
  v_ok int := 0; u uuid[]; v_tester uuid; r jsonb; x jsonb; v_n int; v_src text; v_today date := public.algiers_today();
begin
  -- 4 test students (not push testers), each with one test phone and a clean reminder state; the founder tester
  select array_agg(id order by id) into u from (select p.id from public.profiles p
    where not exists (select 1 from public.kl_push_testers k where k.user_id = p.id) order by p.id limit 4) s;
  if coalesce(cardinality(u), 0) < 4 then raise exception 'NB SERVER REMINDER TEST: needs 4 students'; end if;
  select k.user_id into v_tester from public.kl_push_testers k order by k.user_id limit 1;
  for i in 1..4 loop
    insert into public.push_tokens (token, user_id, platform, updated_at) values ('zz-test-token-130-' || i, u[i], 'android', now())
    on conflict (token) do update set user_id = excluded.user_id;
  end loop;
  update public.app_config set value = '{"enabled": true, "minutes_before": 15}'::jsonb where key = 'nb_server_reminder';
  update public.app_config set value = '{"enabled": true, "from": "2027-02-08", "to": "2027-03-09", "estimated": true,
    "nb_start": "21:45", "nb_reminder_minutes_before": 10, "night_quiet_from": "23:30", "maghrib_quiet_before": 30,
    "maghrib_quiet_after": 30, "daily5_slots": {"after_school": "21:15", "after_dinner": "22:15", "late_evening": "22:45"},
    "server_nudge": {"earliest": "22:00", "latest": "23:15"}, "channel_window": {"from": "22:00", "to": "23:15"}}'::jsonb
   where key = 'ramadan';
  update public.profiles set preferred_language = 'ar' where id = u[2];
  update public.profiles set preferred_language = 'fr' where id = u[1];

  -- T1: game nights + times: Monday 20:15 (start 20:30), Friday none, Ramadan 21:30 (start 21:45), switch off none,
  -- off day none, a broken minutes_before = 15
  r := public._nb_server_cfg('2026-12-14');
  if (r ->> 'start')::int <> 20 * 60 + 30 or (r ->> 'remind_at')::int <> 20 * 60 + 15
     or public._nb_server_cfg('2026-12-18') is not null
     or (public._nb_server_cfg('2027-02-15') ->> 'start')::int <> 21 * 60 + 45
     or (public._nb_server_cfg('2027-02-15') ->> 'remind_at')::int <> 21 * 60 + 30 then
    raise exception 'NB SERVER REMINDER TEST T1 FAILED: times (%)', r; end if;
  update public.app_config set value = '{"enabled": true, "minutes_before": "x", "off_days": ["2026-12-15"]}'::jsonb
   where key = 'nb_server_reminder';
  if (public._nb_server_cfg('2026-12-14') ->> 'remind_at')::int <> 20 * 60 + 15
     or public._nb_server_cfg('2026-12-15') is not null then
    raise exception 'NB SERVER REMINDER TEST T1 FAILED: broken value / off day'; end if;
  update public.app_config set value = '{"enabled": false, "minutes_before": 15}'::jsonb where key = 'nb_server_reminder';
  if public._nb_server_cfg('2026-12-14') is not null then raise exception 'NB SERVER REMINDER TEST T1 FAILED: switch off'; end if;
  update public.app_config set value = '{"enabled": true, "minutes_before": 15}'::jsonb where key = 'nb_server_reminder';
  v_ok := v_ok + 1;

  -- T2: set_nb_reminder / get_nb_reminder as student 1 (the app's calls)
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  r := public.set_nb_reminder('every');
  if r ->> 'mode' <> 'every' or public.get_nb_reminder() ->> 'mode' <> 'every' then
    raise exception 'NB SERVER REMINDER TEST T2 FAILED: every (%)', r; end if;
  r := public.set_nb_reminder('tonight', v_today);
  if r ->> 'mode' <> 'tonight' or r ->> 'day' <> v_today::text then
    raise exception 'NB SERVER REMINDER TEST T2 FAILED: tonight (%)', r; end if;
  r := public.set_nb_reminder('tonight', v_today - 1);   -- queued offline, sent the next day = off
  if r ->> 'mode' <> 'off' or exists (select 1 from public.kl_nb_reminders where user_id = u[1]) then
    raise exception 'NB SERVER REMINDER TEST T2 FAILED: late tonight (%)', r; end if;
  r := public.set_nb_reminder('TONIGHT');
  if r ->> 'mode' <> 'tonight' then raise exception 'NB SERVER REMINDER TEST T2 FAILED: default day (%)', r; end if;
  r := public.set_nb_reminder('off');
  if r ->> 'mode' <> 'off' or exists (select 1 from public.kl_nb_reminders where user_id = u[1]) then
    raise exception 'NB SERVER REMINDER TEST T2 FAILED: off (%)', r; end if;
  if public.set_nb_reminder('sometimes') ->> 'error' <> 'bad_mode'
     or public.set_nb_reminder('tonight', v_today + 10) ->> 'error' <> 'bad_day' then
    raise exception 'NB SERVER REMINDER TEST T2 FAILED: bad input'; end if;
  perform set_config('request.jwt.claims', '', true);
  if public.set_nb_reminder('every') ->> 'error' <> 'signed_out' or public.get_nb_reminder() ->> 'error' <> 'signed_out' then
    raise exception 'NB SERVER REMINDER TEST T2 FAILED: signed out'; end if;
  v_ok := v_ok + 1;

  -- T3: RLS, own rows only: student 1 sees / changes only its own row; anon nothing
  insert into public.kl_nb_reminders (user_id, mode) values (u[2], 'every')
  on conflict (user_id) do update set mode = 'every', tonight_day = null;
  perform set_config('request.jwt.claims', json_build_object('sub', u[1], 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.kl_nb_reminders (user_id, mode, tonight_day) values (u[1], 'tonight', v_today);
  select count(*) into v_n from public.kl_nb_reminders;
  if v_n <> 1 then reset role; raise exception 'NB SERVER REMINDER TEST T3 FAILED: sees % rows', v_n; end if;
  update public.kl_nb_reminders set mode = 'every', tonight_day = null where user_id = u[2];
  get diagnostics v_n = row_count;
  if v_n <> 0 then reset role; raise exception 'NB SERVER REMINDER TEST T3 FAILED: changed another student'; end if;
  begin
    insert into public.kl_nb_reminders (user_id, mode) values (u[3], 'every');
    reset role; raise exception 'NB SERVER REMINDER TEST T3 FAILED: wrote a row for another student';
  exception when insufficient_privilege then null;
  end;
  delete from public.kl_nb_reminders where user_id = u[1];
  get diagnostics v_n = row_count;
  if v_n <> 1 then reset role; raise exception 'NB SERVER REMINDER TEST T3 FAILED: own delete'; end if;
  begin
    perform 1 from public.kl_nb_push_log limit 1;
    reset role; raise exception 'NB SERVER REMINDER TEST T3 FAILED: push log readable';
  exception when insufficient_privilege then null;
  end;
  reset role;
  set local role anon;
  begin
    perform 1 from public.kl_nb_reminders limit 1;
    reset role; raise exception 'NB SERVER REMINDER TEST T3 FAILED: anon reads';
  exception when insufficient_privilege then null;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  v_ok := v_ok + 1;

  -- choices for the push runs: 1 every night, 2 tonight (Mon 14 Dec), 3 tonight of the day before, 4 none
  delete from public.kl_nb_reminders where user_id = any(u);
  insert into public.kl_nb_reminders (user_id, mode, tonight_day) values
    (u[1], 'every', null), (u[2], 'tonight', '2026-12-14'), (u[3], 'tonight', '2026-12-13');
  update public.user_reminder_state set stopped = true where user_id = u[1];   -- study reminders stopped: NB still sent

  -- T4: Monday 14 Dec 20:15: students 1 and 2 only, kind nb, their language, "20:30", "15"; nothing counted in kl_push_log
  r := public._push_batch_at(5000, timestamptz '2026-12-14 20:15+01');
  x := (select e from jsonb_array_elements(r) e where e -> 'tokens' ? 'zz-test-token-130-1' and e ->> 'kind' = 'nb');
  if x is null or x ->> 'title' <> 'Night Battle à 20:30' or position('15 minutes' in x ->> 'body') = 0
     or x ->> 'day' <> '2026-12-14' or x ? 'test' then
    raise exception 'NB SERVER REMINDER TEST T4 FAILED: student 1 (%)', x; end if;
  x := (select e from jsonb_array_elements(r) e where e -> 'tokens' ? 'zz-test-token-130-2' and e ->> 'kind' = 'nb');
  if x is null or x ->> 'title' <> 'سهرة المنافسة على الساعة 20:30' or position('15 دقيقة' in x ->> 'body') = 0 then
    raise exception 'NB SERVER REMINDER TEST T4 FAILED: student 2 (%)', x; end if;
  if exists (select 1 from jsonb_array_elements(r) e where e ->> 'kind' = 'nb'
              and (e -> 'tokens' ? 'zz-test-token-130-3' or e -> 'tokens' ? 'zz-test-token-130-4')) then
    raise exception 'NB SERVER REMINDER TEST T4 FAILED: a student who did not ask'; end if;
  if (select count(*) from public.kl_nb_push_log where user_id = any(u) and day = '2026-12-14') <> 2
     or exists (select 1 from public.kl_push_log where user_id = any(u[1:2]) and day = '2026-12-14' and kind = 'nb') then
    raise exception 'NB SERVER REMINDER TEST T4 FAILED: logs'; end if;
  v_ok := v_ok + 1;

  -- T5: once a night: the 20:25 run sends nothing more; 20:14 and 20:30 runs (other day) are outside the window
  r := public._push_batch_at(5000, timestamptz '2026-12-14 20:25+01');
  if exists (select 1 from jsonb_array_elements(r) e where e ->> 'kind' = 'nb' and e -> 'tokens' ?| array['zz-test-token-130-1', 'zz-test-token-130-2']) then
    raise exception 'NB SERVER REMINDER TEST T5 FAILED: a second reminder the same night'; end if;
  r := public._push_batch_at(5000, timestamptz '2026-12-16 20:14+01');
  if exists (select 1 from jsonb_array_elements(r) e where e ->> 'kind' = 'nb' and e -> 'tokens' ? 'zz-test-token-130-1') then
    raise exception 'NB SERVER REMINDER TEST T5 FAILED: before the reminder minute'; end if;
  r := public._push_batch_at(5000, timestamptz '2026-12-16 20:30+01');
  if exists (select 1 from jsonb_array_elements(r) e where e ->> 'kind' = 'nb' and e -> 'tokens' ? 'zz-test-token-130-1') then
    raise exception 'NB SERVER REMINDER TEST T5 FAILED: at the start'; end if;
  r := public._push_batch_at(5000, timestamptz '2026-12-16 20:29+01');   -- a late run, 1 minute left
  x := (select e from jsonb_array_elements(r) e where e -> 'tokens' ? 'zz-test-token-130-1' and e ->> 'kind' = 'nb');
  if x is null or position('dans 1 minute.' in x ->> 'body') = 0 then
    raise exception 'NB SERVER REMINDER TEST T5 FAILED: late run (%)', x; end if;
  v_ok := v_ok + 1;

  -- T6: Friday none; switch off none; a quiet time (Maghrib moved to 20:00 for the test) none
  r := public._push_batch_at(5000, timestamptz '2026-12-18 20:15+01');
  if exists (select 1 from jsonb_array_elements(r) e where e ->> 'kind' = 'nb') then
    raise exception 'NB SERVER REMINDER TEST T6 FAILED: Friday'; end if;
  update public.app_config set value = '{"enabled": false, "minutes_before": 15}'::jsonb where key = 'nb_server_reminder';
  r := public._push_batch_at(5000, timestamptz '2026-12-17 20:15+01');
  if exists (select 1 from jsonb_array_elements(r) e where e ->> 'kind' = 'nb') then
    raise exception 'NB SERVER REMINDER TEST T6 FAILED: switch off'; end if;
  update public.app_config set value = '{"enabled": true, "minutes_before": 15}'::jsonb where key = 'nb_server_reminder';
  insert into public.kl_prayer_times (day, maghrib) values ('2026-12-21', '20:00')
  on conflict (day) do update set maghrib = excluded.maghrib;
  r := public._push_batch_at(5000, timestamptz '2026-12-21 20:15+01');
  if exists (select 1 from jsonb_array_elements(r) e where e ->> 'kind' = 'nb') then
    raise exception 'NB SERVER REMINDER TEST T6 FAILED: quiet time'; end if;
  v_ok := v_ok + 1;

  -- T7: Ramadan (test dates): 20:15 nothing, 21:30 the reminder for the 21:45 start
  r := public._push_batch_at(5000, timestamptz '2027-02-15 20:15+01');
  if exists (select 1 from jsonb_array_elements(r) e where e ->> 'kind' = 'nb') then
    raise exception 'NB SERVER REMINDER TEST T7 FAILED: Ramadan 20:15'; end if;
  r := public._push_batch_at(5000, timestamptz '2027-02-15 21:30+01');
  x := (select e from jsonb_array_elements(r) e where e -> 'tokens' ? 'zz-test-token-130-1' and e ->> 'kind' = 'nb');
  if x is null or x ->> 'title' <> 'Night Battle à 21:45' then
    raise exception 'NB SERVER REMINDER TEST T7 FAILED: Ramadan 21:30 (%)', x; end if;
  v_ok := v_ok + 1;

  -- T8: founder server tests (push_test_me / nb_push_test_me): testers only, every kind, sent at the next run even
  -- in a quiet time (23:00), labelled "Test:", flagged test, once
  perform set_config('request.jwt.claims', json_build_object('sub', u[4], 'role', 'authenticated')::text, true);
  if public.push_test_me('nb') ->> 'error' <> 'not_allowed' or public.nb_push_test_me() ->> 'error' <> 'not_allowed' then
    raise exception 'NB SERVER REMINDER TEST T8 FAILED: a student may test'; end if;
  if v_tester is not null then
    insert into public.push_tokens (token, user_id, platform, updated_at) values ('zz-test-token-130-f', v_tester, 'android', now())
    on conflict (token) do update set user_id = excluded.user_id;
    perform set_config('request.jwt.claims', json_build_object('sub', v_tester, 'role', 'authenticated')::text, true);
    if public.push_test_me('weather') ->> 'error' <> 'bad_kind' then raise exception 'NB SERVER REMINDER TEST T8 FAILED: bad kind'; end if;
    r := public.nb_push_test_me('zz-test-token-130-f');
    if r ->> 'queued' <> 'true' or r ->> 'this_phone' <> 'true' or r -> 'check' ->> 'kind' <> 'nb'
       or not (r -> 'check' ? 'would_send_tonight') then
      raise exception 'NB SERVER REMINDER TEST T8 FAILED: nb queued (%)', r; end if;
    if public.push_test_me('daily5', 'zz-test-token-130-f') ->> 'error' <> 'too_soon' then
      raise exception 'NB SERVER REMINDER TEST T8 FAILED: one a minute'; end if;
    update public.kl_push_tests set asked_at = asked_at - interval '2 minutes' where user_id = v_tester and sent_at is null;
    if public.push_test_me('daily5', 'zz-test-token-130-f') ->> 'queued' <> 'true' then
      raise exception 'NB SERVER REMINDER TEST T8 FAILED: daily5 queued'; end if;
    update public.kl_push_tests set asked_at = asked_at - interval '2 minutes' where user_id = v_tester and sent_at is null;
    if public.push_test_me('comeback', 'zz-test-token-130-f') ->> 'queued' <> 'true' then
      raise exception 'NB SERVER REMINDER TEST T8 FAILED: comeback queued'; end if;
    r := public.push_test_me('channel', 'zz-test-token-130-f');
    if r ->> 'kind' <> 'channel' or not (r ? 'ok') then raise exception 'NB SERVER REMINDER TEST T8 FAILED: channel (%)', r; end if;
    perform set_config('request.jwt.claims', '', true);
    update public.kl_push_tests set asked_at = timestamptz '2026-12-14 22:59+01' where user_id = v_tester and sent_at is null;
    r := public._push_batch_at(5000, timestamptz '2026-12-14 23:00+01');
    if (select count(*) from jsonb_array_elements(r) e
         where e -> 'tokens' ? 'zz-test-token-130-f' and e ->> 'test' = 'true' and e ->> 'title' like 'Test: %'
           and e ->> 'kind' in ('nb', 'daily5', 'comeback')) <> 3 then
      raise exception 'NB SERVER REMINDER TEST T8 FAILED: tests not sent in the quiet time (%)', r; end if;
    r := public._push_batch_at(5000, timestamptz '2026-12-14 23:15+01');
    if exists (select 1 from jsonb_array_elements(r) e where e -> 'tokens' ? 'zz-test-token-130-f' and e ->> 'kind' <> 'channel') then
      raise exception 'NB SERVER REMINDER TEST T8 FAILED: a test sent twice'; end if;
  end if;
  perform set_config('request.jwt.claims', '', true);
  v_ok := v_ok + 1;

  -- T9: the old parts unchanged: 127 step cap in place, no clock but p_now, comeback / daily5 still use kl_push_log
  select prosrc into v_src from pg_proc where proname = '_push_batch_at';
  if position('least(jsonb_array_length(steps), 4)' in v_src) = 0 or position('now()' in v_src) > 0
     or position('l.created_at > p_now - interval ''60 minutes''' in v_src) = 0
     or position('not exists (select 1 from public.kl_push_log l where l.user_id = s.user_id and l.day = today)' in v_src) = 0 then
    raise exception 'NB SERVER REMINDER TEST T9 FAILED: _push_batch_at'; end if;
  select prosrc into v_src from pg_proc where proname = 'push_batch';
  if position('_push_batch_at(p_limit, now())' in v_src) = 0 then raise exception 'NB SERVER REMINDER TEST T9 FAILED: push_batch'; end if;
  v_ok := v_ok + 1;

  -- T10: grants + RLS switched on
  if has_function_privilege('anon', 'public.set_nb_reminder(text, date)', 'execute')
     or has_function_privilege('anon', 'public.get_nb_reminder()', 'execute')
     or has_function_privilege('anon', 'public.push_test_me(text, text)', 'execute')
     or has_function_privilege('anon', 'public.nb_push_test_me(text)', 'execute')
     or not has_function_privilege('authenticated', 'public.set_nb_reminder(text, date)', 'execute')
     or not has_function_privilege('authenticated', 'public.get_nb_reminder()', 'execute')
     or not has_function_privilege('authenticated', 'public.push_test_me(text, text)', 'execute')
     or not has_function_privilege('authenticated', 'public.nb_push_test_me(text)', 'execute')
     or has_function_privilege('authenticated', 'public._nb_server_cfg(date)', 'execute')
     or has_function_privilege('authenticated', 'public._nb_push_text(text, integer, integer)', 'execute')
     or has_function_privilege('authenticated', 'public._push_batch_at(integer, timestamp with time zone)', 'execute')
     or has_table_privilege('authenticated', 'public.kl_push_tests', 'select')
     or has_table_privilege('anon', 'public.kl_nb_reminders', 'select')
     or exists (select 1 from pg_class c where c.relnamespace = 'public'::regnamespace
                 and c.relname in ('kl_nb_reminders', 'kl_nb_push_log', 'kl_push_tests') and not c.relrowsecurity) then
    raise exception 'NB SERVER REMINDER TEST T10 FAILED: grants / RLS'; end if;
  v_ok := v_ok + 1;

  raise exception 'NB SERVER REMINDER TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
"""
assert TEST.count('%') - TEST.count("'%'") >= 1
assert "raise exception 'NB SERVER REMINDER TEST: ALL % PASSED (rolled back on purpose)', v_ok;" in TEST

(SQL / '129_NB_SERVER_REMINDER.sql').write_text(RUN, encoding='utf-8', newline='\n')
(SQL / '129_ROLLBACK_NB_SERVER_REMINDER.sql').write_text(ROLLBACK, encoding='utf-8', newline='\n')
(SQL / '130_TEST_NB_SERVER_REMINDER.sql').write_text(TEST, encoding='utf-8', newline='\n')
print('125 md5', MD5_125, '| 127 md5', MD5_127, '-> 129 md5', NEW_MD5)
