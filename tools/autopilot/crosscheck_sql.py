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
sys.exit(1 if bad or not out else 0)
