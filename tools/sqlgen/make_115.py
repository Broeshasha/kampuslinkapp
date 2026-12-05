"""Builds backend/sql/115_PUSH_QUIET_TIMES.sql (+ rollback) - founder 4 Dec, AUTOPILOT part 1 item 4.

ONE rule for "may a push go out now?" used by EVERY push kind of push_batch (comeback, daily5, streak_save, channel):
  - night: before 07:00 or from 22:00 Algiers
  - school hours on school days: Sun, Mon, Wed, Thu 08:00-16:59, Tue 08:00-11:59 (Fri + Sat free), but NOT on the
    holidays / public holidays of the calendar (kl_calendar_days)
  - Maghrib: 30 minutes before to 30 minutes after (kl_prayer_times, Algiers, from the Ministry-checked table)
New: tables kl_prayer_times (365 days) and kl_calendar_days (holidays), function _push_quiet_reason(timestamp) ->
'night' | 'school' | 'maghrib' | null. push_batch (105 version, live) gets ONE line: it returns nothing while
_push_quiet_reason(now) is not null. The per-kind rules inside push_batch stay as they are.
The day simulator (tools/autopilot/day_sim.py) implements the same rule from the same JSON files and is
cross-checked against this function (tools/autopilot/crosscheck_sql.py).
  python tools/sqlgen/make_115.py
"""
import hashlib
import json
import datetime as dt
from pathlib import Path

root = Path(__file__).resolve().parents[2]
data = root / 'tools/autopilot/data'
s105 = (root / 'backend/sql/105_CHANNEL_PUSH.sql').read_bytes().decode('utf-8')
i = s105.index('CREATE OR REPLACE FUNCTION public.push_batch')
head, rest = s105[i:].split('AS $function$', 1)
body = rest.split('$function$;', 1)[0]
assert '\r\n' in body and 'v_subj text;   -- 105' in body


def md5_nocr(s):
    return hashlib.md5(s.replace('\r', '').encode('utf-8')).hexdigest()


def patch(b, anchor, new):
    assert b.count(anchor) == 1, anchor
    return b.replace(anchor, new)


anchor = "  if extract(hour from now_dz) < 7 or extract(hour from now_dz) >= 22 then return out; end if;\r\n"
nb = patch(body, anchor, anchor + "  if public._push_quiet_reason(now_dz) is not null then return out; end if;   -- 115: night / school / Maghrib\r\n")


def fn(b):
    return head + 'AS $function$' + b + '$function$;\n'


maghrib = json.loads((data / 'maghrib_algiers_2026_27.json').read_text(encoding='utf-8'))
cal = json.loads((data / 'calendar_2026_27.json').read_text(encoding='utf-8'))
free = {}
for p in cal['periods']:
    if p['kind'] == 'holiday':
        d = dt.date.fromisoformat(p['from'])
        while d <= dt.date.fromisoformat(p['to']):
            free[d.isoformat()] = ('holiday', p['id'])
            d += dt.timedelta(days=1)
for x in cal['days']:
    if x['kind'] == 'public_holiday':
        free.setdefault(x['date'], ('public_holiday', x['id']))

prayer_rows = ',\n'.join(f"  ('{d}', '{t}')" for d, t in sorted(maghrib['days'].items()))
cal_rows = ',\n'.join(f"  ('{d}', '{k}', '{lab}')" for d, (k, lab) in sorted(free.items()))
n_prayer, n_cal = len(maghrib['days']), len(free)

quiet_fn = """create or replace function public._push_quiet_reason(p_at timestamp)
returns text
language sql
stable
security definer
set search_path = public
as $q$
  -- p_at = Algiers local time. Same rule as tools/autopilot/day_sim.py (cross-checked).
  select case
    when extract(hour from p_at) < 7 or extract(hour from p_at) >= 22 then 'night'
    when extract(isodow from p_at)::int in (7, 1, 2, 3, 4)
         and not exists (select 1 from public.kl_calendar_days c where c.day = p_at::date)
         and extract(hour from p_at) * 60 + extract(minute from p_at) >= 8 * 60
         and extract(hour from p_at) * 60 + extract(minute from p_at)
             < case extract(isodow from p_at)::int when 2 then 12 * 60 else 17 * 60 end then 'school'
    when exists (select 1 from public.kl_prayer_times t where t.day = p_at::date
                  and p_at >= p_at::date + t.maghrib - interval '30 minutes'
                  and p_at <  p_at::date + t.maghrib + interval '30 minutes') then 'maghrib'
  end
$q$;
revoke all on function public._push_quiet_reason(timestamp) from public, anon, authenticated;
grant execute on function public._push_quiet_reason(timestamp) to service_role;"""

up = f"""-- 115_PUSH_QUIET_TIMES.sql  (founder 4 Dec, AUTOPILOT part 1: one quiet-time rule for EVERY push)
--
-- No push of any kind (comeback, Daily 5 reminder, streak save, channel) goes out:
--   - at night (before 07:00, from 22:00 Algiers),
--   - in school hours on school days (Sun/Mon/Wed/Thu 08:00-17:00, Tue 08:00-12:00; Fri + Sat free;
--     holidays and public holidays of the 2026-27 calendar are free),
--   - from 30 minutes before to 30 minutes after Maghrib (Algiers, official Ministry table, checked).
-- New tables kl_prayer_times ({n_prayer} days, Sep 2026 - Aug 2027) and kl_calendar_days ({n_cal} holiday days), new function
-- _push_quiet_reason(). push_batch gets ONE extra line (it sends nothing during a quiet time). Nothing deleted.
-- STOPS (changes nothing) if the live push_batch is not the 105 version. Safe to run twice.
-- Test: 116_TEST_PUSH_QUIET_TIMES.sql (changes nothing).
-- Expected result (last select): prayer_days = {n_prayer} | holiday_days = {n_cal} | push_batch_115 = true | ready = true

begin;

do $chk$
declare h text;
begin
  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'push_batch';
  if h is distinct from '{md5_nocr(body)}' and h is distinct from '{md5_nocr(nb)}' then
    raise exception '115 STOPPED: the live push_batch is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;
end $chk$;

create table if not exists public.kl_prayer_times (
  day     date primary key,
  maghrib time not null
);
alter table public.kl_prayer_times enable row level security;   -- no policy: functions only
revoke all on public.kl_prayer_times from anon, authenticated;

create table if not exists public.kl_calendar_days (
  day   date primary key,
  kind  text not null check (kind in ('holiday', 'public_holiday')),
  label text not null default ''
);
alter table public.kl_calendar_days enable row level security;
revoke all on public.kl_calendar_days from anon, authenticated;

insert into public.kl_prayer_times (day, maghrib) values
{prayer_rows}
on conflict (day) do update set maghrib = excluded.maghrib;

insert into public.kl_calendar_days (day, kind, label) values
{cal_rows}
on conflict (day) do update set kind = excluded.kind, label = excluded.label;

{quiet_fn}

{fn(nb)}
commit;

-- Check (read only)
select
  (select count(*) from public.kl_prayer_times where day between '2026-09-01' and '2027-08-31') as prayer_days,
  (select count(*) from public.kl_calendar_days) as holiday_days,
  (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'push_batch') = '{md5_nocr(nb)}' as push_batch_115,
  (select count(*) from public.kl_prayer_times) >= {n_prayer}
    and (select md5(replace(prosrc, chr(13), '')) from pg_proc where proname = 'push_batch') = '{md5_nocr(nb)}' as ready;
"""

down = f"""-- 115_ROLLBACK_PUSH_QUIET_TIMES.sql - ONLY if the engineer asks. Never part of a normal hand-off.
-- push_batch back to the 105 version. The two tables and the function stay (unused, harmless). No DROP.
begin;
{fn(body)}commit;
select md5(replace(prosrc, chr(13), '')) = '{md5_nocr(body)}' as push_batch_back_to_105
  from pg_proc where proname = 'push_batch';
"""

test = f"""-- 116_TEST_PUSH_QUIET_TIMES.sql - run AFTER 115 (any time). Changes nothing (ends with an error on purpose).
-- Expected last line: "QUIET TIMES TEST: ALL 4 PASSED (rolled back on purpose)".
do $t$
declare v_ok int := 0; m time; r text;
begin
  -- T1: night + school days (Mon 7 Dec 2026 = school day, Tue 8 Dec, Fri 11 Dec, Sat 12 Dec)
  if public._push_quiet_reason('2026-12-07 06:59') is distinct from 'night'
     or public._push_quiet_reason('2026-12-07 22:00') is distinct from 'night'
     or public._push_quiet_reason('2026-12-07 10:00') is distinct from 'school'
     or public._push_quiet_reason('2026-12-07 16:59') is distinct from 'school'
     or public._push_quiet_reason('2026-12-08 12:00') is not null           -- Tuesday afternoon is free
     or public._push_quiet_reason('2026-12-11 10:00') is not null           -- Friday
     or public._push_quiet_reason('2026-12-12 10:00') is not null then      -- Saturday
    raise exception 'QUIET TIMES TEST T1 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T2: holidays have no school rule (winter break Mon 21 Dec 2026, Yennayer Tue 12 Jan 2027)
  if public._push_quiet_reason('2026-12-21 10:00') is not null
     or public._push_quiet_reason('2027-01-12 09:00') is not null then
    raise exception 'QUIET TIMES TEST T2 FAILED'; end if;
  v_ok := v_ok + 1;

  -- T3: Maghrib +-30 min (Sat 12 Dec 2026 from the table)
  select maghrib into m from public.kl_prayer_times where day = '2026-12-12';
  if m is null
     or public._push_quiet_reason('2026-12-12'::date + m - interval '31 minutes') is not null
     or public._push_quiet_reason('2026-12-12'::date + m - interval '30 minutes') is distinct from 'maghrib'
     or public._push_quiet_reason('2026-12-12'::date + m + interval '29 minutes') is distinct from 'maghrib'
     or public._push_quiet_reason('2026-12-12'::date + m + interval '30 minutes') is not null then
    raise exception 'QUIET TIMES TEST T3 FAILED (maghrib %)', m; end if;
  v_ok := v_ok + 1;

  -- T4: push_batch uses the rule; right now it gives nothing during a quiet time
  if position('_push_quiet_reason(now_dz)' in (select prosrc from pg_proc where proname = 'push_batch')) = 0 then
    raise exception 'QUIET TIMES TEST T4 FAILED: push_batch does not use the rule'; end if;
  r := public._push_quiet_reason((now() at time zone 'Africa/Algiers')::timestamp);
  if r is not null and jsonb_array_length(coalesce(to_jsonb(public.push_batch(50)), '[]'::jsonb)) > 0 then
    raise exception 'QUIET TIMES TEST T4 FAILED: pushes during %', r; end if;
  v_ok := v_ok + 1;

  raise exception 'QUIET TIMES TEST: ALL % PASSED (rolled back on purpose)', v_ok;
end $t$;
"""

(root / 'backend/sql/115_PUSH_QUIET_TIMES.sql').write_text(up, encoding='utf-8', newline='\n')
(root / 'backend/sql/115_ROLLBACK_PUSH_QUIET_TIMES.sql').write_text(down, encoding='utf-8', newline='\n')
(root / 'backend/sql/116_TEST_PUSH_QUIET_TIMES.sql').write_text(test, encoding='utf-8', newline='\n')
print('105', md5_nocr(body), '115', md5_nocr(nb), 'prayer', n_prayer, 'holiday days', n_cal)
