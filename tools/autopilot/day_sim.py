"""DAY SIMULATOR (founder 4 Dec, AUTOPILOT part 1 item 4). Prints one full fake day, minute by minute, in plain
English: every automatic action with its Algiers time, for any date. Reads the same files the system uses:
  data/day_plan.json, data/nb_schedule.json, data/calendar_2026_27.json, data/maghrib_algiers_2026_27.json
The quiet-time rule here is the SAME rule as SQL _push_quiet_reason (115); crosscheck_sql.py proves it.

  python tools/autopilot/day_sim.py                       # the 5 standard days (school day, Thursday, Friday,
                                                          # holiday, Ramadan day)
  python tools/autopilot/day_sim.py 2026-12-13 2027-05-20 # any days
  python tools/autopilot/day_sim.py --nb-on               # as if Night Battle were switched on
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import sys
from pathlib import Path

DATA = Path(__file__).resolve().parent / 'data'
WEEKDAYS = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun']
STANDARD = [('school day', '2026-12-13'), ('Thursday', '2027-01-14'), ('Friday', '2026-12-11'),
            ('holiday (winter break)', '2026-12-21'), ('Ramadan day', '2027-02-15')]

for s in (sys.stdout, sys.stderr):
    try:
        s.reconfigure(encoding='utf-8')
    except Exception:
        pass


def load(name):
    return json.loads((DATA / name).read_text(encoding='utf-8'))


PLAN, NB, CAL, MAGHRIB = load('day_plan.json'), load('nb_schedule.json'), load('calendar_2026_27.json'), \
    load('maghrib_algiers_2026_27.json')


def hm(s: str) -> int:
    h, m = s.split(':')
    return int(h) * 60 + int(m)


def fmt(minute: int) -> str:
    return f'{minute // 60:02d}:{minute % 60:02d}'


def _in(day: dt.date, a: str, b: str) -> bool:
    return dt.date.fromisoformat(a) <= day <= dt.date.fromisoformat(b)


def free_day(day: dt.date) -> str | None:
    """'holiday id' / 'public_holiday id' when there is no school (same days as kl_calendar_days)."""
    for p in CAL['periods']:
        if p['kind'] == 'holiday' and _in(day, p['from'], p['to']):
            return p['id']
    for d in CAL['days']:
        if d['kind'] == 'public_holiday' and d['date'] == day.isoformat():
            return d['id']
    return None


def maghrib(day: dt.date) -> int | None:
    t = MAGHRIB['days'].get(day.isoformat())
    return hm(t) if t else None


def quiet_reason(day: dt.date, minute: int) -> str | None:
    """SAME rule as SQL public._push_quiet_reason (115)."""
    if minute < 7 * 60 or minute >= 22 * 60:
        return 'night'
    wd = day.weekday()  # Mon 0 .. Sun 6
    if wd in (6, 0, 1, 2, 3) and not free_day(day):
        end = 12 * 60 if wd == 1 else 17 * 60
        if 8 * 60 <= minute < end:
            return 'school'
    m = maghrib(day)
    if m is not None and m - 30 <= minute < m + 30:
        return 'maghrib'
    return None


def next_allowed(day: dt.date, minute: int, step: int = 1) -> int | None:
    t = minute
    while t < 22 * 60:
        if quiet_reason(day, t) is None:
            return t
        t += step
    return None


def next_tick_allowed(day: dt.date, minute: int) -> int | None:
    """push_batch runs every 15 min (kl-push cron)."""
    t = -(-minute // 15) * 15
    while t < 22 * 60:
        if quiet_reason(day, t) is None:
            return t
        t += 15
    return None


def ramadan(day: dt.date) -> bool:
    r = CAL.get('ramadan') or {}
    return bool(r.get('from')) and _in(day, r['from'], r['to'])


def exam_week(day: dt.date) -> str | None:
    for w in CAL.get('exam_weeks', []):
        if _in(day, w['from'], w['to']) and '3AS' in w.get('levels', ['3AS']):
            return w['id']
    return None


def bac_week(day: dt.date) -> bool:
    b = CAL.get('bac') or {}
    return bool(b.get('from')) and _in(day, b['from'], b['to'])


def shared_subject(day: dt.date, rot: dict) -> str:
    """Shared night subject: weeks since shared_epoch (a Monday), round the cycle (never jumps at New Year)."""
    weeks = (day - dt.date.fromisoformat(rot.get('shared_epoch', '2026-12-14'))).days // 7
    return rot['shared_cycle'][weeks % len(rot['shared_cycle'])]


def night_battle(day: dt.date, nb=NB) -> tuple[list[str], list[str]]:
    """(games, notes) for the day. games = plain English lines, empty = no game."""
    key = WEEKDAYS[day.weekday()]
    rot = nb['rotation'].get(key)
    notes = []
    if rot is None:
        return [], ['Friday: no Night Battle']
    if bac_week(day) and nb.get('bac_week') == 'none':
        return [], ['bac week: no Night Battle']
    if day.isoformat() in nb.get('off_days', []):
        return [], ['day off in the schedule']
    n = nb['questions']['bac_night'] if rot.get('bac_night') else nb['questions']['normal']
    if exam_week(day) and nb.get('exam_week') == 'lighter':
        n = nb['questions']['exam_week']
        notes.append(f'exam week ({exam_week(day)}): lighter game, {n} questions')
    if ramadan(day):
        notes.append('RAMADAN: 20:30 is during tarawih for many students; the founder decides the Ramadan time (part 2)')
    if rot.get('shared'):
        cycle = rot['shared_cycle']
        subj = shared_subject(day, rot)
        return [f'SHARED NIGHT: {subj}, all streams in ONE game, {n} questions'], notes
    label = '🔥 BAC NIGHT, all subjects mixed, special badge, ' if rot.get('bac_night') else ''
    games = []
    for stream in nb['streams']:
        subj = rot['games'].get(stream)
        fb = (rot.get('fallback') or {}).get(subj)
        games.append(f'{stream.upper()}: {label}{subj}{f" (until published: {fb})" if fb else ""}, {n} questions')
    return games, notes


def simulate(day: dt.date, nb_on: bool | None = None) -> list[tuple[int, str]]:
    ev: list[tuple[int, str]] = []
    wd = WEEKDAYS[day.weekday()]
    add = lambda t, s: ev.append((t, s))  # noqa: E731
    add(hm(PLAN['day_close']), 'Day close: streaks counted, freezes used, milestones (kl-push 00:10 job)')
    if wd == PLAN['prepare_weekly']['weekday']:
        add(hm(PLAN['prepare_weekly']['at']), 'Weekly preparation: Daily 5, channels, Night Battle games for the next 60 days (GitHub, started by kl-push)')
    add(hm(PLAN['health_checks'][0]), 'Autopilot health check (kl-push, then every hour until 22:00); alerts go to the founder only')
    add(hm(PLAN['home_phases']['morning']), "Home switches to MORNING: today's Daily 5 on top, quick review")
    add(hm(PLAN['early_check']), 'Early check of tomorrow + the day after (backup content if tomorrow is broken)')
    if wd == PLAN['weekly_summary']['weekday']:
        add(hm(PLAN['weekly_summary']['at']), 'Weekly summary to the founder (Telegram, private)')
    school = free_day(day) is None and day.weekday() in (6, 0, 1, 2, 3)
    if school:
        end = '12:00' if day.weekday() == 1 else '17:00'
        add(hm('08:00'), f'School hours start: no push of any kind until {end}')
    else:
        add(hm('08:00'), f'No school today ({free_day(day) or "weekend"}): pushes allowed from 07:00')
    add(hm(PLAN['telegram']['poll']), 'Telegram channel: «سؤال اليوم» quiz poll')
    if PLAN['channel_pushes']['enabled']:
        t = next_tick_allowed(day, hm(PLAN['channel_pushes']['from']))
        if t is not None:
            add(t, 'Channel bell pushes start (max 3 a day per student)')
    add(hm(PLAN['home_phases']['evening']), 'Home switches to EVENING: sessions, Night Battle, challenges')
    m = maghrib(day)
    if m is not None:
        add(m - 30, f'Maghrib window starts (Maghrib {fmt(m)}): no push until {fmt(m + 30)}')
    for slot, at in PLAN['reminder_slots'].items():
        t = hm(at)
        t2 = next_allowed(day, t)
        moved = '' if t2 == t else f' (moved from {at}: {quiet_reason(day, t)})'
        if t2 is not None:
            add(t2, f'Phone reminder for "{slot}" students, only if today\'s Daily 5 is not done (local, exact){moved}')
        nudge = min(hm(at) + PLAN['server_nudge']['after_slot_minutes'], hm(PLAN['server_nudge']['latest']))
        t3 = next_tick_allowed(day, nudge)
        if t3 is not None:
            add(t3, f'Server nudge for "{slot}" students who still have not done Daily 5 (or "save your streak" from a 2-day streak); max 1 server push a day')
    t = next_tick_allowed(day, hm(PLAN['server_nudge']['no_slot']))
    if t is not None:
        add(t, 'Server nudge for students with no reminder time (Daily 5 not done)')
    add(hm(PLAN['telegram']['card']), 'Telegram channel: «بطاقة اليوم» card of the day')
    games, notes = night_battle(day)
    on = NB.get('enabled') if nb_on is None else nb_on
    start = hm(NB['start'])
    if games:
        prefix = '' if on else '[switched OFF now] '
        r = start - NB['reminder_minutes_before']
        why = quiet_reason(day, r)
        add(r, f'{prefix}Night Battle reminder: phones that asked (local, exact) + FCM topic message (backup)'
               + (f' -- WARNING: this is inside the {why} quiet time' if why else ''))
        add(start - NB['lobby_minutes'], f'{prefix}Night Battle lobby opens')
        add(start, f'{prefix}NIGHT BATTLE starts: ' + ' | '.join(games))
        if m is not None and m - 30 <= start < m + 30:
            add(start, 'WARNING: Night Battle starts inside the Maghrib window: move the start time for this season')
    for n in notes:
        add(start, f'Night Battle note: {n}')
    add(hm(PLAN['telegram']['solution']), 'Telegram channel: full solution of the poll (reply)')
    add(hm(PLAN['home_phases']['night']), 'NIGHT: nothing new, no pushes until 07:00')
    if wd == PLAN['weekly_recap']['weekday']:
        add(hm(PLAN['weekly_recap']['at']), 'Weekly recap + next week plan (AUTOPILOT part 2, January: not built yet)')
    ev.sort(key=lambda e: e[0])
    return ev


def collisions(ev: list[tuple[int, str]]) -> list[str]:
    out = []
    nb = [t for t, s in ev if 'NIGHT BATTLE starts' in s]
    for t, s in ev:
        if s.startswith('Phone reminder') and nb and abs(t - nb[0]) <= 10:
            out.append(f'{fmt(t)}: a Daily 5 phone reminder rings within 10 min of the Night Battle start')
    return out


def show(label: str, day: dt.date, nb_on=None) -> str:
    title = f'{label}: {day:%A %d %B %Y}' if label else f'{day:%A %d %B %Y}'
    tags = [x for x in (free_day(day), exam_week(day), 'Ramadan' if ramadan(day) else None) if x]
    lines = ['=' * 78, title + (f'  [{", ".join(tags)}]' if tags else ''), '=' * 78]
    ev = simulate(day, nb_on)
    lines += [f'{fmt(t)}  {s}' for t, s in ev]
    for c in collisions(ev):
        lines.append(f'CHECK  {c}')
    return '\n'.join(lines)


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument('days', nargs='*')
    ap.add_argument('--nb-on', action='store_true', help='simulate with Night Battle switched on')
    a = ap.parse_args(argv)
    todo = [('', d) for d in a.days] if a.days else STANDARD
    for label, d in todo:
        print(show(label, dt.date.fromisoformat(d), True if a.nb_on else None))
        print()
    return 0


if __name__ == '__main__':
    sys.exit(main())
