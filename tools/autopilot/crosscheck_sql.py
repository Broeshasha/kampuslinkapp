"""Proves the day simulator's quiet-time rule == SQL public._push_quiet_reason (115), every 5 minutes of the whole
school year (105,120 moments), and (123) the channel push window
= SQL public._push_channel_open. Needs a local Postgres with 115 applied (engineer PC only, not CI):
  python tools/autopilot/crosscheck_sql.py --db t115 --port 5499
"""
import argparse
import datetime as dt
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import day_sim  # noqa: E402

ap = argparse.ArgumentParser()
ap.add_argument('--db', required=True)
ap.add_argument('--port', default='5499')
ap.add_argument('--psql', default='psql')
ap.add_argument('--no-spacing', action='store_true')
a = ap.parse_args()
sql = ("select to_char(t, 'YYYY-MM-DD HH24:MI'), coalesce(public._push_quiet_reason(t), '-'), "
       "case when to_regprocedure('public._push_channel_open(timestamp)') is null then '?' "
       "when public._push_channel_open(t) then 'open' else 'closed' end "
       "from generate_series('2026-09-01 00:00'::timestamp, '2027-08-31 23:55', interval '5 minutes') t")
out = subprocess.run([a.psql, '-p', a.port, '-U', 'postgres', '-d', a.db, '-At', '-F', '|', '-c', sql],
                     capture_output=True, text=True, check=True).stdout.splitlines()
bad = 0
chans = 0
for line in out:
    ts, reason, chan = line.split('|')
    t = dt.datetime.strptime(ts, '%Y-%m-%d %H:%M')
    mine = day_sim.quiet_reason(t.date(), t.hour * 60 + t.minute) or '-'
    if mine != reason:
        bad += 1
        if bad <= 10:
            print(f'DIFFERENT {ts}: sql={reason} simulator={mine}')
    if chan != '?':   # 123: the channel push window (Ramadan 22:00-23:15, else 13:05-21:59 + school rule)
        chans += 1
        sim = 'open' if day_sim.channel_open(t.date(), t.hour * 60 + t.minute) else 'closed'
        if sim != chan:
            bad += 1
            if bad <= 10:
                print(f'DIFFERENT channel window {ts}: sql={chan} simulator={sim}')
print(f'{len(out)} moments compared (quiet rule; channel window: {chans}), {bad} different')

# 125: the channel push TIMES of one student with 4 bell channels (one per run, 60 min apart, max 3 a day; Ramadan
# one combined push) = SQL _push_batch_at run every 15 minutes, every day of the year. In a transaction, rolled back.
spacing = """
begin;
insert into public.profiles (id, preferred_language) values ('00000000-0000-0000-0000-0000000000c1', 'fr') on conflict do nothing;
insert into public.push_tokens (token, user_id) values ('zz-crosscheck', '00000000-0000-0000-0000-0000000000c1') on conflict do nothing;
insert into public.kl_channel_members (user_id, channel_id, joined, push) values
  ('00000000-0000-0000-0000-0000000000c1', 'm-maths', true, true), ('00000000-0000-0000-0000-0000000000c1', 'mtm-physics', true, true),
  ('00000000-0000-0000-0000-0000000000c1', 'se-maths', true, true), ('00000000-0000-0000-0000-0000000000c1', 'se-physics', true, true)
on conflict (user_id, channel_id) do update set joined = true, push = true;
insert into public.app_config (key, value) values ('push_channels_enabled', 'true'), ('push_missed_days', '[]'),
  ('push_daily5_enabled', 'false'), ('push_channels_max_day', '3')
on conflict (key) do update set value = excluded.value;
create temp table cc (at timestamp, n int);
do $c$
declare t timestamptz; r jsonb;
begin
  for t in select generate_series(timestamptz '2026-09-01 12:00+01', timestamptz '2027-08-31 23:45+01', interval '15 minutes') loop
    continue when extract(hour from t at time zone 'Africa/Algiers') < 12;
    r := public._push_batch_at(100, t);
    insert into cc select t at time zone 'Africa/Algiers', case when x ? 'channels' then jsonb_array_length(x -> 'channels') else 1 end
      from jsonb_array_elements(r) x where x -> 'tokens' ? 'zz-crosscheck';
  end loop;
end $c$;
select to_char(at, 'YYYY-MM-DD HH24:MI'), n from cc order by at;
rollback;
"""
if not a.no_spacing:
    res = subprocess.run([a.psql, '-p', a.port, '-U', 'postgres', '-d', a.db, '-At', '-F', '|', '-q'],
                         input=spacing, capture_output=True, text=True, encoding='utf-8')
    rows = [l for l in res.stdout.splitlines() if '|' in l]
    sql_times: dict[str, list[tuple[int, int]]] = {}
    for line in rows:
        ts, n = line.split('|')
        t = dt.datetime.strptime(ts, '%Y-%m-%d %H:%M')
        sql_times.setdefault(t.date().isoformat(), []).append((t.hour * 60 + t.minute, int(n)))
    days = 0
    d = dt.date(2026, 9, 1)
    while d <= dt.date(2027, 8, 31):
        mine = day_sim.channel_push_times(d)
        theirs = sql_times.get(d.isoformat(), [])
        days += 1
        if mine != theirs:
            bad += 1
            if bad <= 10:
                print(f'DIFFERENT channel pushes {d}: sql={theirs} simulator={mine}')
        d += dt.timedelta(days=1)
    if not rows:
        bad += 1
        print('no channel push from SQL at all:', res.stderr[-300:])
    print(f'channel push times: {days} days compared ({len(rows)} pushes), {bad} different in total')
sys.exit(1 if bad or not out else 0)
