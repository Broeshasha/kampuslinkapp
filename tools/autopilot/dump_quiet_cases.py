"""Dumps ~2,000 (day, minute) -> (quiet_reason, next_allowed) cases from day_sim.py for the app's Dart port of the
quiet rule (lib/data/reminders/quiet_rule.dart). The Dart test asserts Dart == Python on every case.

  python tools/autopilot/dump_quiet_cases.py      # writes test/data/fixtures/quiet_rule_cases.json

Run it again after a change to day_sim.quiet_reason or to the calendar / Maghrib / ramadan files, then run the
Dart test (it reads the same ramadan.json).
"""
from __future__ import annotations

import datetime as dt
import json
import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import day_sim  # noqa: E402

OUT = Path(__file__).resolve().parents[2] / 'test' / 'data' / 'fixtures' / 'quiet_rule_cases.json'


def cases() -> list[dict]:
    rnd = random.Random(20261204)
    first, last = dt.date(2026, 8, 25), dt.date(2027, 9, 6)  # a few days outside the Maghrib file on both sides
    out = []
    day = first
    while day <= last:
        minutes = {rnd.randrange(0, 24 * 60) for _ in range(2)}
        if day.toordinal() % 3 == 0:
            minutes |= {419, 420, 479, 480, 719, 720, 1019, 1020, 1319, 1320}
        m = day_sim.maghrib(day)
        if m is not None and day.toordinal() % 2 == 0:
            minutes |= {m - 31, m - 30, m + 29, m + 30}
        if day_sim.ramadan(day) or day in (dt.date(2027, 2, 7), dt.date(2027, 3, 10)):
            # Ramadan (data/ramadan.json): night from 23:30, iftar window, every day + the day before / after
            minutes |= {1259, 1260, 1319, 1320, 1350, 1380, 1409, 1410, 1439}
            if m is not None:
                minutes |= {m - 31, m - 30, m - 1, m, m + 29, m + 30}
        for minute in sorted(minutes):
            out.append({'day': day.isoformat(), 'minute': minute,
                        'reason': day_sim.quiet_reason(day, minute),
                        'next': day_sim.next_allowed(day, minute)})
        day += dt.timedelta(days=1)
    return out


def main() -> int:
    c = cases()
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps({'source': 'tools/autopilot/day_sim.py quiet_reason + next_allowed',
                               'ramadan': 'tools/autopilot/data/ramadan.json', 'cases': c},
                              separators=(',', ':')) + '\n', encoding='utf-8')
    print(f'{len(c)} cases -> {OUT}')
    return 0


if __name__ == '__main__':
    sys.exit(main())
