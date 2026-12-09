"""Generates backend/sql/123_RAMADAN_CHANNEL_WINDOW.sql and 123_ROLLBACK_RAMADAN_CHANNEL_WINDOW.sql from the RUN
121 file (never edited): the 121 function texts are cut out of 121, changed by exact replacements (each must hit
once) and their md5 (\\r stripped, as the guard computes it) is written into the guard / check.
  python tools/sqlgen/make_123.py
"""
import hashlib
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SQL = ROOT / 'backend' / 'sql'
SRC = (SQL / '121_RAMADAN_QUIET.sql').read_text(encoding='utf-8').replace('\r\n', '\n')


def block(start: str, end: str) -> str:
    i = SRC.index(start)
    j = SRC.index(end, i) + len(end)
    return SRC[i:j]


def body_md5(fn_sql: str) -> str:
    """md5 of prosrc: the text between the first dollar-quote tag and its closing tag."""
    m = re.search(r'(\$[a-z]*\$)', fn_sql)
    tag = m.group(1)
    a = fn_sql.index(tag) + len(tag)
    b = fn_sql.index(tag, a)
    return hashlib.md5(fn_sql[a:b].encode('utf-8')).hexdigest()


def sub(text: str, old: str, new: str) -> str:
    assert text.count(old) == 1, (text.count(old), old[:80])
    return text.replace(old, new)


cfg121 = block('create or replace function public._ramadan_cfg(', '$r$;\n')
test121 = block('create or replace function public.channel_push_test_me(', '$t$;\n')
batch121 = block('CREATE OR REPLACE FUNCTION public._push_batch_at(', '$function$;\n')
PUSH_BATCH_121 = '261dba98b9d2e6957ddfa6529c7b649a'
M121 = {'_ramadan_cfg': body_md5(cfg121), 'channel_push_test_me': body_md5(test121), '_push_batch_at': body_md5(batch121)}

# ---- _ramadan_cfg: + channel_from / channel_to
cfg = sub(cfg121, 'declare v jsonb; f date; t date;', 'declare v jsonb; f date; t date; cf int; ct int;')
cfg = sub(cfg, "-- SAME as tools/autopilot/day_sim.py ramadan_cfg and lib/data/reminders/ramadan.dart.\n",
          "-- SAME as tools/autopilot/day_sim.py ramadan_cfg and lib/data/reminders/ramadan.dart.\n"
          "-- 123: channel_from / channel_to = channel bell pushes only then (channel_window, 22:00-23:15). No\n"
          "-- channel_window key = null = the normal 13:05-21:59 window; a broken value (or from after to) = 22:00 / 23:15.\n")
cfg = sub(cfg, "  if p_day < f or p_day > t then return null; end if;\n",
          "  if p_day < f or p_day > t then return null; end if;\n"
          "  if v ? 'channel_window' then\n"
          "    cf := public._cfg_hm(case when jsonb_typeof(v -> 'channel_window') = 'object' then v #>> '{channel_window,from}' end, 22 * 60);\n"
          "    ct := public._cfg_hm(case when jsonb_typeof(v -> 'channel_window') = 'object' then v #>> '{channel_window,to}' end, 23 * 60 + 15);\n"
          "    if cf > ct then cf := 22 * 60; ct := 23 * 60 + 15; end if;\n"
          "  end if;\n")
cfg = sub(cfg, "    'nudge_latest',   public._cfg_hm(v #>> '{server_nudge,latest}', 23 * 60 + 15),\n",
          "    'nudge_latest',   public._cfg_hm(v #>> '{server_nudge,latest}', 23 * 60 + 15),\n"
          "    'channel_from',   cf,\n"
          "    'channel_to',     ct,\n")

# ---- new helper: the channel window (founder test panel + crosscheck_sql.py; _push_batch_at has the same rule inline)
OPEN = """create or replace function public._push_channel_open(p_at timestamp)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $o$
-- 123: may channel bell pushes go out at p_at (Algiers local time)? SAME rule as the channel part of _push_batch_at
-- and tools/autopilot/day_sim.py channel_open: 13:05-21:59 (Ramadan with channel_window: from-to, 22:00-23:15),
-- never in school hours (Tue from 12:00, Fri/Sat any time, else from 17:00). The quiet rule comes on top.
declare
  r  jsonb := public._ramadan_cfg(p_at::date);
  mn int := extract(hour from p_at)::int * 60 + extract(minute from p_at)::int;
begin
  return (case when (r ->> 'channel_from') is not null
               then mn between (r ->> 'channel_from')::int and (r ->> 'channel_to')::int
               else mn between 13 * 60 + 5 and 21 * 60 + 59 end)
     and mn >= (case extract(isodow from p_at)::int when 2 then 12 * 60 when 5 then 0 when 6 then 0 else 17 * 60 end);
end
$o$;
"""

# ---- channel_push_test_me: window_open = the same rule
test = sub(test121,
           "  v_window := mn between 13 * 60 + 5 and 21 * 60 + 59\n"
           "              and mn >= (case extract(isodow from now_dz)::int when 2 then 12 * 60 when 5 then 0 when 6 then 0 else 17 * 60 end);\n",
           "  v_window := public._push_channel_open(now_dz);   -- 123: Ramadan 22:00-23:15, else 13:05-21:59 + school\n")
test = sub(test, "  mn     int := extract(hour from now_dz)::int * 60 + extract(minute from now_dz)::int;\n", "")

# ---- _push_batch_at: the channel part
batch = sub(batch121, "  v_q bigint; v_n int;   -- 85\n",
            "  v_q bigint; v_n int;   -- 85\n"
            "  v_ram  jsonb := public._ramadan_cfg((p_now at time zone 'Africa/Algiers')::date);   -- 123\n")
batch = sub(batch,
            "  -- school hours (same rule as the daily push), only 13:05-21:59 (the poll is at 13:00, nothing after 22:00).\n"
            "  if coalesce((select value from public.app_config where key = 'push_channels_enabled'), 'false'::jsonb) = 'true'::jsonb\n"
            "     and extract(hour from now_dz) * 60 + extract(minute from now_dz) between 13 * 60 + 5 and 21 * 60 + 59\n",
            "  -- school hours (same rule as the daily push), only 13:05-21:59 (the poll is at 13:00, nothing after 22:00).\n"
            "  -- 123: on a Ramadan day with a channel_window: only channel_from-channel_to (22:00-23:15), not before.\n"
            "  if coalesce((select value from public.app_config where key = 'push_channels_enabled'), 'false'::jsonb) = 'true'::jsonb\n"
            "     and (case when (v_ram ->> 'channel_from') is not null\n"
            "               then extract(hour from now_dz) * 60 + extract(minute from now_dz)\n"
            "                    between (v_ram ->> 'channel_from')::int and (v_ram ->> 'channel_to')::int\n"
            "               else extract(hour from now_dz) * 60 + extract(minute from now_dz) between 13 * 60 + 5 and 21 * 60 + 59 end)\n")
for bad in ('>= 22', 'now()'):
    assert bad not in batch.split('AS $function$', 1)[1], bad

M123 = {'_ramadan_cfg': body_md5(cfg), 'channel_push_test_me': body_md5(test), '_push_batch_at': body_md5(batch),
        '_push_channel_open': body_md5(OPEN)}


def guard(name: str, allowed: list[str]) -> str:
    cond = ' and '.join(f"h is distinct from '{x}'" for x in allowed)
    return (f"  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p\n"
            f"    join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = '{name}';\n"
            f"  if {cond} then\n"
            f"    raise exception '123 STOPPED: the live {name} is not the expected version (md5 %). Nothing changed. "
            f"Send this line to Claude.', h;\n"
            f"  end if;\n")


def md5_is(name: str, v: str) -> str:
    return f"(select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = '{name}') = '{v}'"


GRANTS = """revoke all on function public._ramadan_cfg(date) from public, anon, authenticated;
revoke all on function public._push_channel_open(timestamp) from public, anon, authenticated;
revoke all on function public._push_batch_at(integer, timestamp with time zone) from public, anon, authenticated;
revoke all on function public.channel_push_test_me(text, boolean) from public, anon;
grant execute on function public._push_batch_at(integer, timestamp with time zone) to service_role;
grant execute on function public.channel_push_test_me(text, boolean) to authenticated;
"""

up = f"""-- 123_RAMADAN_CHANNEL_WINDOW.sql  (advisor, 6 Dec: "In Ramadan, channel pushes only 22:00-23:15")
-- Generated by tools/sqlgen/make_123.py from the run 121 file (121 / 122 are never edited).
--
-- In Ramadan the channel bell pushes («سؤال اليوم» of each subject channel with the bell ON) go out only between
-- 22:00 and 23:15 (after iftar and tarawih): none at Maghrib + 45, yes at 22:30, none at 23:16 or 23:30. Every other
-- rule stays: bell ON only, max 3 a day, TM physics in, never school hours, never a quiet time (Maghrib / night).
-- Normal days unchanged: 13:05-21:59 + the school rule.
-- 1) app_config 'ramadan' gets "channel_window": {{"from": "22:00", "to": "23:15"}} ONLY if it has none (the founder's
--    dates and values are never overwritten). Without the key = the normal 13:05-21:59 window (as 121); a broken
--    value = 22:00 / 23:15 (never an error).
-- 2) _ramadan_cfg returns channel_from / channel_to. New helper _push_channel_open(p_at) (the founder test panel).
-- 3) _push_batch_at: the channel part uses channel_from-channel_to on a Ramadan day. channel_push_test_me: its
--    "window open" answer uses the same rule. push_batch (the wrapper) and the quiet rule are unchanged.
-- STOPS (changes nothing) unless push_batch, _push_batch_at, _ramadan_cfg and channel_push_test_me are the 121
-- versions (or already 123: safe to run twice). Nothing deleted, no DROP.
-- Test: 124_TEST_RAMADAN_CHANNEL_WINDOW.sql (changes nothing). Rollback: 123_ROLLBACK_RAMADAN_CHANNEL_WINDOW.sql.
-- Expected result (last select): channel_window = true | ramadan_2230 = true | ramadan_1930 = false | normal_1930 = true | ready = true

begin;

do $chk$
declare h text;
begin
{guard('push_batch', [PUSH_BATCH_121])}{guard('_push_batch_at', [M121['_push_batch_at'], M123['_push_batch_at']])}{guard('_ramadan_cfg', [M121['_ramadan_cfg'], M123['_ramadan_cfg']])}{guard('channel_push_test_me', [M121['channel_push_test_me'], M123['channel_push_test_me']])}end $chk$;

update public.app_config
   set value = value || '{{"channel_window": {{"from": "22:00", "to": "23:15"}}}}'::jsonb, updated_at = now()
 where key = 'ramadan' and jsonb_typeof(value) = 'object' and not (value ? 'channel_window');

{cfg}
{OPEN}
{test}
{batch}
{GRANTS}
commit;

-- Check (read only)
select
  (select value ? 'channel_window' from public.app_config where key = 'ramadan') as channel_window,
  public._push_channel_open('2027-02-15 22:30') as ramadan_2230,
  public._push_channel_open('2027-02-15 19:30') as ramadan_1930,
  public._push_channel_open('2026-12-15 19:30') as normal_1930,
  {md5_is('push_batch', PUSH_BATCH_121)}
    and {md5_is('_push_batch_at', M123['_push_batch_at'])}
    and {md5_is('_ramadan_cfg', M123['_ramadan_cfg'])}
    and {md5_is('channel_push_test_me', M123['channel_push_test_me'])}
    and public._push_channel_open('2026-12-15 19:30') and not public._push_channel_open('2026-12-15 22:00') as ready;
"""

down = f"""-- 123_ROLLBACK_RAMADAN_CHANNEL_WINDOW.sql  (ONLY if the founder asks) - back to the exact 121 texts of
-- _ramadan_cfg, channel_push_test_me and _push_batch_at (Ramadan channel pushes 13:05-21:59 again).
-- Generated by tools/sqlgen/make_123.py. Kept (harmless, unused by 121): the channel_window value in app_config
-- 'ramadan' and the helper _push_channel_open (no DROP). Safe to run twice.
-- Expected result (last select): back_to_121 = true

begin;

{cfg121}
{test121}
{batch121}
{GRANTS}
commit;

select {md5_is('_push_batch_at', M121['_push_batch_at'])}
   and {md5_is('_ramadan_cfg', M121['_ramadan_cfg'])}
   and {md5_is('channel_push_test_me', M121['channel_push_test_me'])} as back_to_121;
"""

(SQL / '123_RAMADAN_CHANNEL_WINDOW.sql').write_text(up, encoding='utf-8', newline='\n')
(SQL / '123_ROLLBACK_RAMADAN_CHANNEL_WINDOW.sql').write_text(down, encoding='utf-8', newline='\n')
print('121', M121)
print('123', M123)
