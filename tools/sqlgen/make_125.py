"""Generates backend/sql/125_PUSH_SPACING.sql and 125_ROLLBACK_PUSH_SPACING.sql from the RUN files 121 and 123 (never
edited): the live function texts are cut out of them, changed by exact replacements (each must hit once) and their
md5 (\\r stripped, as the guard computes it) is written into the guard / check.
  python tools/sqlgen/make_125.py
Advisor notes (6 Dec): 1) fallback title 'KampusLink' -> 'Fhemt'; 2) _push_nudge_minute never throws on a bad
study_time; 4) channel pushes spaced: one per student per run, 60 min apart, max 3 a day; Ramadan: one (combined) a day.
"""
import hashlib
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SQL = ROOT / 'backend' / 'sql'
SRC121 = (SQL / '121_RAMADAN_QUIET.sql').read_text(encoding='utf-8').replace('\r\n', '\n')
SRC123 = (SQL / '123_RAMADAN_CHANNEL_WINDOW.sql').read_text(encoding='utf-8').replace('\r\n', '\n')


def block(src: str, start: str, end: str) -> str:
    i = src.index(start)
    j = src.index(end, i) + len(end)
    return src[i:j]


def body_md5(fn_sql: str) -> str:
    m = re.search(r'(\$[a-z]*\$)', fn_sql)
    tag = m.group(1)
    a = fn_sql.index(tag) + len(tag)
    b = fn_sql.index(tag, a)
    return hashlib.md5(fn_sql[a:b].encode('utf-8')).hexdigest()


def sub(text: str, old: str, new: str) -> str:
    assert text.count(old) == 1, (text.count(old), old[:80])
    return text.replace(old, new)


nudge121 = block(SRC121, 'create or replace function public._push_nudge_minute(', '$n$;\n')
test123 = block(SRC123, 'create or replace function public.channel_push_test_me(', '$t$;\n')
batch123 = block(SRC123, 'CREATE OR REPLACE FUNCTION public._push_batch_at(', '$function$;\n')
open123 = block(SRC123, 'create or replace function public._push_channel_open(', '$o$;\n')
cfg123 = block(SRC123, 'create or replace function public._ramadan_cfg(', '$r$;\n')
PUSH_BATCH = '261dba98b9d2e6957ddfa6529c7b649a'
LIVE = {'_push_nudge_minute': body_md5(nudge121), 'channel_push_test_me': body_md5(test123),
        '_push_batch_at': body_md5(batch123), '_push_channel_open': body_md5(open123), '_ramadan_cfg': body_md5(cfg123)}
# the 123 texts the founder ran (6 Dec, check row all true)
assert LIVE['_push_batch_at'] == 'fe62daed6ac0fbffaa0b053dafe4bce9', LIVE
assert LIVE['channel_push_test_me'] == '273fee293b3012b36c9206867ec9b0e1', LIVE
assert LIVE['_ramadan_cfg'] == '0aa7c5a5e5a0625542d11bdc55c77400', LIVE

# ---- 2) _push_nudge_minute: a bad study_time ('18h', '25:00', 'abc') = the default time, never an error
nudge = sub(nudge121, "-- SAME as tools/autopilot/day_sim.py nudge_minute.\n",
            "-- SAME as tools/autopilot/day_sim.py nudge_minute.\n"
            "-- 125: a study_time that is not a real HH:MM (or HH:MM:SS) time ('18h', '25:00', 'abc') counts as no time\n"
            "-- (p_default), never an error: one bad row must not stop the push run for everybody.\n")
nudge = sub(nudge, "  t    text := coalesce(nullif(p_time, ''), p_default);\n"
                   "  own  int := split_part(t, ':', 1)::int * 60 + split_part(t, ':', 2)::int;\n",
            "  own  int := public._cfg_hm(substring(p_time from '^\\s*([0-9]{1,2}:[0-9]{1,2})(:[0-9]{1,2}(\\.[0-9]+)?)?\\s*$'),\n"
            "                             public._cfg_hm(p_default, 20 * 60));\n")

# ---- channel_push_test_me: "would send now" follows the 125 spacing rule
test = sub(test123, "  v_channel text; v_tokens text[]; v_check jsonb; v_last jsonb;\n",
           "  v_channel text; v_tokens text[]; v_check jsonb; v_last jsonb;\n"
           "  v_spaced boolean;   -- 125\n")
test = sub(test, "  v_max := public._cfg_int('push_channels_max_day', 3);\n",
           "  v_max := public._cfg_int('push_channels_max_day', 3);\n"
           "  -- 125: Ramadan (channel_window) = one channel push a day; else 60 minutes after the last one\n"
           "  if (public._ramadan_cfg(today) ->> 'channel_from') is not null then v_max := least(v_max, 1); end if;\n"
           "  v_spaced := not exists (select 1 from public.kl_channel_push_log l where l.user_id = uid and l.day = today\n"
           "                                and l.created_at > now() - interval '60 minutes');\n")
test = sub(test, "    'would_send_now', v_switch and v_quiet is null and v_window and v_bell > 0 and v_sent < v_max and v_phones > 0);\n",
           "    'spaced', v_spaced,\n"
           "    'would_send_now', v_switch and v_quiet is null and v_window and v_bell > 0 and v_sent < v_max and v_phones > 0\n"
           "                      and v_spaced);\n")

# ---- _push_batch_at: 1) Fhemt titles, 4) spaced channel pushes
batch = batch123
for lang_line in ("      title := 'KampusLink'; body := 'بطاقاتك في انتظارك. 10 دقائق تكفي اليوم.';\n",
                  "      title := 'KampusLink'; body := 'Your cards are waiting. 10 minutes is enough today.';\n",
                  "      title := 'KampusLink'; body := 'Tes cartes t''attendent. 10 minutes suffisent aujourd''hui.';\n"):
    batch = sub(batch, lang_line, lang_line.replace("'KampusLink'", "'Fhemt'"))
assert 'KampusLink' not in batch
batch = sub(batch, "  v_ram  jsonb := public._ramadan_cfg((p_now at time zone 'Africa/Algiers')::date);   -- 123\n",
            "  v_ram  jsonb := public._ramadan_cfg((p_now at time zone 'Africa/Algiers')::date);   -- 123\n"
            "  v_chs  text[]; v_sent int; v_max int;   -- 125\n")
batch = sub(batch, "  -- 123: on a Ramadan day with a channel_window: only channel_from-channel_to (22:00-23:15), not before.\n",
            "  -- 123: on a Ramadan day with a channel_window: only channel_from-channel_to (22:00-23:15), not before.\n"
            "  -- 125: never all at once: max ONE channel push per student per run, and at least 60 minutes after that student's\n"
            "  -- last channel push (kl_channel_push_log.created_at = this run's clock); still max 3 a day, one per channel.\n"
            "  -- Ramadan (channel_window 22:00-23:15 has no room for 3 pushes 60 minutes apart): ONE push a day; with 2+ bell\n"
            "  -- channels it is one combined push «أسئلة جديدة في قنواتك» (no channel id: the app opens Home, «قنواتي»),\n"
            "  -- logged for each of its channels (max 3).\n")
OLD_LOOP = block(batch, "    for r in\n      select m.user_id, m.channel_id, coalesce(p.preferred_language, 'fr') as lang, array_agg(t.token) as tokens\n",
                 "    end loop;\n  end if;\n  return out;\n")
NEW_LOOP = """    v_max := public._cfg_int('push_channels_max_day', 3);
    for r in
      select m.user_id, coalesce(p.preferred_language, 'fr') as lang,
             (select array_agg(t.token order by t.token) from public.push_tokens t where t.user_id = m.user_id) as tokens,
             array_agg(m.channel_id order by m.channel_id) as channels
        from public.kl_channel_members m
        join public.profiles p on p.id = m.user_id
        left join public.user_reminder_state s on s.user_id = m.user_id
       where m.joined and m.push
         and m.channel_id ~ '^(se|m|mtm)-(maths|physics|svt)$'   -- 121: + TM physics channel
         and not coalesce(s.unsubscribed, false)
         and not coalesce(s.stopped, false)
         and (s.paused_until is null or s.paused_until < p_now)
         and exists (select 1 from public.push_tokens t where t.user_id = m.user_id)
         and not exists (select 1 from public.kl_channel_push_log l
                          where l.user_id = m.user_id and l.day = today and l.channel_id = m.channel_id)
         and not exists (select 1 from public.kl_channel_push_log l   -- 125: 60 minutes after the last one
                          where l.user_id = m.user_id and l.day = today and l.created_at > p_now - interval '60 minutes')
       group by m.user_id, p.preferred_language
       order by m.user_id
       limit greatest(p_limit - jsonb_array_length(out), 0)
    loop
      select count(*) into v_sent from public.kl_channel_push_log l where l.user_id = r.user_id and l.day = today;
      continue when v_sent >= v_max;
      if (v_ram ->> 'channel_from') is not null then
        continue when v_sent > 0;                                  -- 125: Ramadan, one push a day
        v_chs := r.channels[1:v_max];
      else
        v_chs := r.channels[1:1];                                  -- 125: one per run
      end if;
      insert into public.kl_channel_push_log (user_id, day, channel_id, tokens, created_at)
      select r.user_id, today, c, cardinality(r.tokens), p_now from unnest(v_chs) c
      on conflict (user_id, day, channel_id) do nothing;
      continue when not found;
      title := 'Fhemt';
      if cardinality(v_chs) = 1 then
        body := public._channel_push_body(r.lang, v_chs[1]);   -- 121: one text (also the founder test)
        out := out || jsonb_build_object('tokens', to_jsonb(r.tokens), 'title', title, 'body', body,
                                         'kind', 'channel', 'channel', v_chs[1], 'step', 0);
      else
        body := case r.lang when 'ar' then 'أسئلة جديدة في قنواتك: هل تعرف الإجابات؟'
                            when 'en' then 'New questions in your channels: do you know the answers?'
                            else 'Nouvelles questions dans tes chaînes : tu connais les réponses ?' end;
        out := out || jsonb_build_object('tokens', to_jsonb(r.tokens), 'title', title, 'body', body,
                                         'kind', 'channel', 'channels', to_jsonb(v_chs), 'step', 0);
      end if;
    end loop;
  end if;
  return out;
"""
batch = sub(batch, OLD_LOOP, NEW_LOOP)
for bad in ('>= 22', 'now()', 'KampusLink'):
    assert bad not in batch.split('AS $function$', 1)[1], bad

NEW = {'_push_nudge_minute': body_md5(nudge), 'channel_push_test_me': body_md5(test), '_push_batch_at': body_md5(batch)}


def guard(name: str, allowed: list[str]) -> str:
    cond = ' and '.join(f"h is distinct from '{x}'" for x in allowed)
    return (f"  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p\n"
            f"    join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = '{name}';\n"
            f"  if {cond} then\n"
            f"    raise exception '125 STOPPED: the live {name} is not the expected version (md5 %). Nothing changed. "
            f"Send this line to Claude.', h;\n"
            f"  end if;\n")


def md5_is(name: str, v: str) -> str:
    return f"(select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = '{name}') = '{v}'"


GRANTS = """revoke all on function public._push_nudge_minute(date, text, text) from public, anon, authenticated;
revoke all on function public._push_batch_at(integer, timestamp with time zone) from public, anon, authenticated;
revoke all on function public.channel_push_test_me(text, boolean) from public, anon;
grant execute on function public._push_batch_at(integer, timestamp with time zone) to service_role;
grant execute on function public.channel_push_test_me(text, boolean) to authenticated;
"""

up = f"""-- 125_PUSH_SPACING.sql  (advisor notes, 6 Dec)
-- Generated by tools/sqlgen/make_125.py from the run files 121 and 123 (121-124 are never edited).
--
-- 1) Comeback push fallback title (no template found): 'KampusLink' -> 'Fhemt' (3 languages).
-- 2) _push_nudge_minute: a study_time that is not a real time ('18h', '25:00', 'abc', '') = the default time, never
--    an error (before: one bad row stopped the whole push run for everybody).
-- 4) Channel bell pushes never arrive all at once: max ONE channel push per student per run, and at least 60 minutes
--    between two channel pushes of the same student. Still max 3 a day, one per channel a day, bell ON only, TM
--    physics in, never school hours, never a quiet time, normal window 13:05-21:59.
--    Ramadan (channel_window 22:00-23:15, too short for 3 pushes 60 minutes apart): ONE push a day. One bell
--    channel = that channel's usual text; 2 or more = one combined push «أسئلة جديدة في قنواتك» / "Nouvelles questions
--    dans tes chaînes" (no channel id: the app opens Home with «قنواتي»; old app versions too), logged for each of
--    its channels so the day max stays honest.
--    channel_push_test_me (founder panel): "would send now" follows the same rule (new answer "spaced").
-- kl_channel_push_log.created_at (exists since 105) now gets the run's clock. No new table or column.
-- STOPS (changes nothing) unless push_batch, _push_batch_at, _push_nudge_minute, _ramadan_cfg, _push_channel_open
-- and channel_push_test_me are the 123 versions (or already 125: safe to run twice). Nothing deleted, no DROP.
-- No app build and no Worker deploy needed.
-- Test: 126_TEST_PUSH_SPACING.sql (changes nothing). Rollback: 125_ROLLBACK_PUSH_SPACING.sql.
-- Expected result (last select): bad_time_ok = true | normal_nudge = true | fhemt_title = true | ready = true

begin;

do $chk$
declare h text;
begin
{guard('push_batch', [PUSH_BATCH])}{guard('_push_batch_at', [LIVE['_push_batch_at'], NEW['_push_batch_at']])}{guard('_push_nudge_minute', [LIVE['_push_nudge_minute'], NEW['_push_nudge_minute']])}{guard('channel_push_test_me', [LIVE['channel_push_test_me'], NEW['channel_push_test_me']])}{guard('_ramadan_cfg', [LIVE['_ramadan_cfg']])}{guard('_push_channel_open', [LIVE['_push_channel_open']])}end $chk$;

{nudge}
{test}
{batch}
{GRANTS}
commit;

-- Check (read only)
select
  public._push_nudge_minute('2026-12-15', '18h', '19:00') = 20 * 60
    and public._push_nudge_minute('2026-12-15', '25:00', '19:00') = 20 * 60
    and public._push_nudge_minute('2026-12-15', 'abc', '18:00') = 19 * 60 as bad_time_ok,
  public._push_nudge_minute('2026-12-15', '18:30', '19:00') = 19 * 60 + 30 as normal_nudge,
  position('KampusLink' in (select prosrc from pg_proc where proname = '_push_batch_at')) = 0 as fhemt_title,
  {md5_is('push_batch', PUSH_BATCH)}
    and {md5_is('_push_batch_at', NEW['_push_batch_at'])}
    and {md5_is('_push_nudge_minute', NEW['_push_nudge_minute'])}
    and {md5_is('channel_push_test_me', NEW['channel_push_test_me'])} as ready;
"""

down = f"""-- 125_ROLLBACK_PUSH_SPACING.sql  (ONLY if the founder asks) - back to the exact 123 texts of _push_batch_at and
-- channel_push_test_me and the 121 text of _push_nudge_minute (channel pushes not spaced again, 'KampusLink' title,
-- a bad study_time stops the run again). Generated by tools/sqlgen/make_125.py. Nothing deleted. Safe to run twice.
-- Expected result (last select): back_to_123 = true

begin;

{nudge121}
{test123}
{batch123}
{GRANTS}
commit;

select {md5_is('_push_batch_at', LIVE['_push_batch_at'])}
   and {md5_is('_push_nudge_minute', LIVE['_push_nudge_minute'])}
   and {md5_is('channel_push_test_me', LIVE['channel_push_test_me'])} as back_to_123;
"""

(SQL / '125_PUSH_SPACING.sql').write_text(up, encoding='utf-8', newline='\n')
(SQL / '125_ROLLBACK_PUSH_SPACING.sql').write_text(down, encoding='utf-8', newline='\n')
print('live (123)', LIVE)
print('125', NEW)
