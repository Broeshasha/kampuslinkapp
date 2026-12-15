"""DAY SIMULATOR (founder 4 Dec, AUTOPILOT part 1 item 4). Prints one full fake day, minute by minute, in plain
English: every automatic action with its Algiers time, for any date. Reads the same files the system uses:
  data/day_plan.json, data/nb_schedule.json, data/calendar_2026_27.json, data/maghrib_algiers_2026_27.json,
  data/ramadan.json (= app_config 'ramadan', SQL 121: dates, Night Battle time, quiet times, Daily 5 times)
The quiet-time rule here is the SAME rule as SQL _push_quiet_reason (115, Ramadan 121) and the app's
lib/data/reminders/quiet_rule.dart; crosscheck_sql.py proves SQL == simulator, the Dart test proves app == simulator.

  python tools/autopilot/day_sim.py                       # the 5 standard days (school day, Thursday, Friday,
                                                          # holiday, Ramadan days)
  python tools/autopilot/day_sim.py --ramadan             # the Ramadan days only
  python tools/autopilot/day_sim.py 2026-12-13 2027-05-20 # any days
  python tools/autopilot/day_sim.py --nb-on               # as if Night Battle were switched on
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import re
import sys
from pathlib import Path

DATA = Path(__file__).resolve().parent / 'data'
WEEKDAYS = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun']
STANDARD = [('school day', '2026-12-13'), ('Thursday', '2027-01-14'), ('Friday', '2026-12-11'),
            ('holiday (winter break)', '2026-12-21'), ('Ramadan day', '2027-02-15')]
RAMADAN_DAYS = [('Ramadan, school day (Sunday)', '2027-02-14'), ('Ramadan, Tuesday', '2027-02-16'),
                ('Ramadan, Thursday (Bac Night)', '2027-02-18'), ('Ramadan, Friday', '2027-02-19'),
                ('Ramadan, Saturday', '2027-02-20'), ('Ramadan, school day in the spring break', '2027-03-21'),
                ('Ramadan first day (estimated)', '2027-02-08'), ('Ramadan last day (estimated)', '2027-03-09'),
                ('day after Ramadan (Eid al-Fitr, estimated)', '2027-03-10')]

for s in (sys.stdout, sys.stderr):
    try:
        s.reconfigure(encoding='utf-8')
    except Exception:
        pass


def load(name):
    return json.loads((DATA / name).read_text(encoding='utf-8'))


PLAN, NB, CAL, MAGHRIB = load('day_plan.json'), load('nb_schedule.json'), load('calendar_2026_27.json'), \
    load('maghrib_algiers_2026_27.json')
RAMADAN = load('ramadan.json')
NIGHT_FROM = 22 * 60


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


def _hm_or(s, default: int) -> int:
    """'HH:MM' -> minute of the day, else default (SAME as SQL _cfg_hm and ramadan.dart hmOr)."""
    if not isinstance(s, str) or not re.fullmatch(r'[0-9]{1,2}:[0-9]{1,2}', s):
        return default
    h, m = (int(x) for x in s.split(':'))
    return h * 60 + m if h <= 23 and m <= 59 else default


def _int_or(v, default: int, lo: int = 0, hi: int = 180) -> int:
    return v if isinstance(v, int) and not isinstance(v, bool) and lo <= v <= hi else default


def ramadan_cfg(day: dt.date, cfg: dict | None = None) -> dict | None:
    """The Ramadan settings for [day] (minutes), None = not Ramadan. SAME as SQL public._ramadan_cfg (121) and
    lib/data/reminders/ramadan.dart. A broken value falls back to the normal rule (never stops a push job)."""
    r = RAMADAN if cfg is None else cfg
    if not isinstance(r, dict) or r.get('enabled') is False:
        return None
    if not all(isinstance(r.get(k), str) and re.fullmatch(r'[0-9]{4}-[0-9]{2}-[0-9]{2}', r[k]) for k in ('from', 'to')):
        return None
    try:
        a, b = dt.date.fromisoformat(r['from']), dt.date.fromisoformat(r['to'])
    except ValueError:
        return None
    if not a <= day <= b:
        return None
    slots = r.get('daily5_slots') if isinstance(r.get('daily5_slots'), dict) else {}
    nudge = r.get('server_nudge') if isinstance(r.get('server_nudge'), dict) else {}
    return {
        'night_from': _hm_or(r.get('night_quiet_from'), NIGHT_FROM),
        'maghrib_before': _int_or(r.get('maghrib_quiet_before'), 30),
        'maghrib_after': _int_or(r.get('maghrib_quiet_after'), 30),
        'nb_start': _hm_or(r.get('nb_start'), hm(NB['start'])),
        'nb_reminder_before': _int_or(r.get('nb_reminder_minutes_before'), NB['reminder_minutes_before'], 0, 120),
        'slots': {k: _hm_or(v, -1) for k, v in slots.items() if _hm_or(v, -1) >= 0},
        'nudge_earliest': _hm_or(nudge.get('earliest'), 22 * 60),
        'nudge_latest': _hm_or(nudge.get('latest'), 23 * 60 + 15),
        'channel_window': _channel_window(r),
    }


def _channel_window(r: dict) -> tuple[int, int] | None:
    """SQL 123: channel bell pushes in Ramadan only channel_window from-to (22:00-23:15). No key = None (the normal
    13:05-21:59 window); a broken value = 22:00 / 23:15 (SAME as SQL _ramadan_cfg and ramadan.dart)."""
    if 'channel_window' not in r:
        return None
    w = r['channel_window'] if isinstance(r['channel_window'], dict) else {}
    a, b = _hm_or(w.get('from'), 22 * 60), _hm_or(w.get('to'), 23 * 60 + 15)
    return (a, b) if a <= b else (22 * 60, 23 * 60 + 15)


def channel_open(day: dt.date, minute: int) -> bool:
    """SAME as SQL public._push_channel_open (123) and the channel part of _push_batch_at: 13:05-21:59 (Ramadan with
    a channel_window: from-to), never in school hours (Tue from 12:00, Fri/Sat any time, else from 17:00). The quiet
    rule (night / school / Maghrib) is checked on top of this."""
    r = ramadan_cfg(day)
    cw = r['channel_window'] if r else None
    a, b = cw if cw else (13 * 60 + 5, 21 * 60 + 59)
    school_end = {1: 12 * 60, 4: 0, 5: 0}.get(day.weekday(), 17 * 60)
    return a <= minute <= b and minute >= school_end


CHANNEL_GAP = 60   # SQL 125: minutes between two channel pushes of one student


def channel_push_times(day: dt.date, bells: int = 4, max_day: int = 3) -> list[tuple[int, int]]:
    """SAME as the channel part of SQL _push_batch_at (125), for one student with [bells] bell channels: a run every
    15 minutes; at most ONE push per run, at least 60 minutes after the last one, max [max_day] a day, one per
    channel; only when channel_open and no quiet time. Ramadan (channel_window): ONE push a day, combined (all its
    channels, max [max_day]) when 2+. Returns [(minute, channels in that push)] (crosscheck_sql.py compares)."""
    r = ramadan_cfg(day)
    ram = bool(r and r['channel_window'])
    cap = min(bells, max_day)
    out: list[tuple[int, int]] = []
    sent = last = 0
    for t in range(0, 24 * 60, 15):
        if not channel_open(day, t) or quiet_reason(day, t) is not None:
            continue
        if sent >= cap or (out and t - last < CHANNEL_GAP) or (ram and sent > 0):
            continue
        n = cap if ram else 1
        out.append((t, n))
        sent += n
        last = t
    return out


def night_from(day: dt.date) -> int:
    """Night quiet time starts here (22:00; Ramadan 23:30)."""
    r = ramadan_cfg(day)
    return r['night_from'] if r else NIGHT_FROM


def quiet_reason(day: dt.date, minute: int) -> str | None:
    """SAME rule as SQL public._push_quiet_reason (115 + Ramadan 121) and lib/data/reminders/quiet_rule.dart."""
    r = ramadan_cfg(day)
    if minute < 7 * 60 or minute >= (r['night_from'] if r else NIGHT_FROM):
        return 'night'
    wd = day.weekday()  # Mon 0 .. Sun 6
    if wd in (6, 0, 1, 2, 3) and not free_day(day):
        end = 12 * 60 if wd == 1 else 17 * 60
        if 8 * 60 <= minute < end:
            return 'school'
    m = maghrib(day)
    before, after = (r['maghrib_before'], r['maghrib_after']) if r else (30, 30)
    if m is not None and m - before <= minute < m + after:
        return 'maghrib'
    return None


def season_start(day: dt.date, nb: dict | None = None) -> int | None:
    """Season time (Notifications V2, founder decision 7): nb_schedule.json "seasons" = fixed dates
    [{"from": "05-15", "to": "08-15", "start": "21:15"}] (inclusive, every year). None = not in a season."""
    md = day.strftime('%m-%d')
    for se in (nb or NB).get('seasons') or []:
        if not isinstance(se, dict):
            continue
        a, b, st = se.get('from'), se.get('to'), _hm_or(se.get('start'), -1)
        if isinstance(a, str) and isinstance(b, str) and st >= 0 and a <= md <= b:
            return st
    return None


def nb_start(day: dt.date) -> int:
    """Night Battle start (20:30; Ramadan 21:45; season time 15 May-15 Aug 21:15). build_nb.py stamps it into the
    day files. Ramadan wins over the season."""
    r = ramadan_cfg(day)
    if r:
        return r['nb_start']
    st = season_start(day)
    return st if st is not None else hm(NB['start'])


def nb_season_problems(days) -> list[str]:
    """The failing check (decision 7): the 10-min push or the start of a Night Battle in quiet time (Maghrib +-30 or
    night) = the fixed season dates are wrong for that day. build_nb.py stops, the autopilot alerts."""
    out = []
    for day in days:
        start = nb_start(day)
        before = start - nb_reminder_before(day)
        for label, m in (('10-min push', before), ('start', start)):
            why = quiet_reason(day, m)
            if why in ('maghrib', 'night'):
                out.append(f'Night Battle {day}: {label} {fmt(m)} is in quiet time ({why}); fix "seasons" in nb_schedule.json')
    return out


def nb_reminder_before(day: dt.date) -> int:
    r = ramadan_cfg(day)
    return r['nb_reminder_before'] if r else NB['reminder_minutes_before']


# SQL 129: app_config 'nb_server_reminder' (the default the SQL inserts). Change it here when the founder changes it.
NB_SERVER = {'enabled': True, 'minutes_before': 15}


def nb_server_cfg(day: dt.date, cfg: dict | None = None) -> dict | None:
    """SAME as SQL public._nb_server_cfg (129): the server Night Battle reminder of [day] in minutes, None = none.
    Never Friday, never an off_day of the switch; start 20:30 (Ramadan nb_start 21:45); minutes_before 15 (broken = 15).
    The database cannot read schedule.json, so a bac week / schedule off day is NOT known here (simulate warns)."""
    v = NB_SERVER if cfg is None else cfg
    if not isinstance(v, dict):
        v = {}
    if v.get('enabled') is False or day.isoweekday() == 5:
        return None
    if isinstance(v.get('off_days'), list) and day.isoformat() in v['off_days']:
        return None
    r = ramadan_cfg(day)
    start = r['nb_start'] if r else _hm_or(v.get('start'), 20 * 60 + 30)
    b = v.get('minutes_before')
    b = b if isinstance(b, int) and not isinstance(b, bool) and 1 <= b <= 120 else 15
    return {'start': start, 'remind_at': start - b, 'minutes_before': b}


def nb_server_push(day: dt.date) -> int | None:
    """SAME as the NB part of SQL _push_batch_at (129), run every 15 minutes: the first run from remind_at to before
    the start that is not in a quiet time; None = no server Night Battle reminder that night."""
    c = nb_server_cfg(day)
    if c is None:
        return None
    t = -(-c['remind_at'] // 15) * 15
    while t < c['start']:
        if quiet_reason(day, t) is None:
            return t
        t += 15
    return None


def slot_time(day: dt.date, slot: str) -> int:
    """Daily 5 reminder time of a slot (Ramadan: later, after tarawih)."""
    r = ramadan_cfg(day)
    if r and slot in r['slots']:
        return r['slots'][slot]
    return hm(PLAN['reminder_slots'][slot])


def nudge_minute(day: dt.date, own: int | None, slot: str | None = None) -> int:
    """Server nudge time (SQL public._push_nudge_minute, 121): own time + 60, latest 21:30. Ramadan: the slot's
    Ramadan time (or own time) + 60, kept between 22:00 and 23:15."""
    r = ramadan_cfg(day)
    if r is None:
        base = own if own is not None else hm(PLAN['server_nudge']['no_slot']) - PLAN['server_nudge']['after_slot_minutes']
        return min(base + PLAN['server_nudge']['after_slot_minutes'], hm(PLAN['server_nudge']['latest']))
    base = r['slots'].get(slot) if slot else None
    if base is None:
        base = own if own is not None else hm(PLAN['server_nudge']['no_slot']) - PLAN['server_nudge']['after_slot_minutes']
    return min(max(base + PLAN['server_nudge']['after_slot_minutes'], r['nudge_earliest']), r['nudge_latest'])


def next_allowed(day: dt.date, minute: int, step: int = 1) -> int | None:
    t = minute
    while t < night_from(day):
        if quiet_reason(day, t) is None:
            return t
        t += step
    return None


def next_tick_allowed(day: dt.date, minute: int) -> int | None:
    """push_batch runs every 15 min (kl-push cron)."""
    t = -(-minute // 15) * 15
    while t < night_from(day):
        if quiet_reason(day, t) is None:
            return t
        t += 15
    return None


def ramadan(day: dt.date) -> bool:
    """data/ramadan.json (= app_config 'ramadan'): the dates the rules use."""
    return ramadan_cfg(day) is not None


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
        notes.append(f'RAMADAN: the game starts at {fmt(nb_start(day))} (after tarawih), reminder '
                     f'{fmt(nb_start(day) - nb_reminder_before(day))}')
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
    rcfg = ramadan_cfg(day)
    if rcfg:
        mg = maghrib(day)
        add(hm('07:00'), 'RAMADAN rules today: no push from '
                         + (f'{fmt(mg - rcfg["maghrib_before"])} to {fmt(mg + rcfg["maghrib_after"])} (Maghrib {fmt(mg)}, iftar)'
                            if mg is not None else '? (no Maghrib time)')
                         + f', night quiet from {fmt(rcfg["night_from"])}, Night Battle {fmt(rcfg["nb_start"])}, '
                           'school hours unchanged')
    if PLAN['channel_pushes']['enabled']:
        cw = rcfg['channel_window'] if rcfg else None
        end = cw[1] if cw else hm(PLAN['channel_pushes']['to'])
        times = channel_push_times(day)
        if times and cw:
            add(times[0][0], f'Channel bell pushes {fmt(cw[0])}-{fmt(cw[1])} (Ramadan): ONE push a day per student, '
                             'bell ON only (2+ bell channels = one combined push «أسئلة جديدة في قنواتك», opens Home), '
                             'never in a quiet time')
            add(end, 'Channel bell pushes end for today')
        elif times:
            add(times[0][0], 'Channel bell pushes start (bell ON only, one per run, 60 min apart, max 3 a day per '
                             f'student, until {PLAN["channel_pushes"]["to"]}, never in a quiet time; a student with '
                             '3 bells: ' + ', '.join(fmt(t) for t, _ in times) + ')')
            add(end, 'Channel bell pushes end for today')
    add(hm(PLAN['home_phases']['evening']), 'Home switches to EVENING: sessions, Night Battle, challenges')
    m = maghrib(day)
    if m is not None:
        before, after = (rcfg['maghrib_before'], rcfg['maghrib_after']) if rcfg else (30, 30)
        add(m - before, f'Maghrib window starts (Maghrib {fmt(m)}{", iftar" if rcfg else ""}): no push until {fmt(m + after)}')
    for slot, at in PLAN['reminder_slots'].items():
        t = slot_time(day, slot)
        t2 = next_allowed(day, t)
        moved = '' if t2 == t else f' (moved from {fmt(t)}: {quiet_reason(day, t)})'
        rtime = f' (Ramadan time, normally {at})' if t != hm(at) else ''
        if t2 is not None:
            add(t2, f'Phone reminder for "{slot}" students, only if today\'s Daily 5 is not done (local, exact){rtime}{moved}')
        nudge = nudge_minute(day, hm(at), slot)
        t3 = next_tick_allowed(day, nudge)
        if t3 is not None:
            add(t3, f'Server nudge for "{slot}" students who still have not done Daily 5 (or "save your streak" from a 2-day streak); max 1 server push a day')
    t = next_tick_allowed(day, nudge_minute(day, None))
    if t is not None:
        add(t, 'Server nudge for students with no reminder time (Daily 5 not done)')
    add(hm(PLAN['telegram']['card']), 'Telegram channel: «بطاقة اليوم» card of the day')
    games, notes = night_battle(day)
    on = NB.get('enabled') if nb_on is None else nb_on
    start = nb_start(day)
    if games:
        prefix = '' if on else '[switched OFF now] '
        r = start - nb_reminder_before(day)
        why = quiet_reason(day, r)
        add(r, f'{prefix}Night Battle reminder: phones that asked (local, exact) + FCM topic message (backup)'
               + (f' -- WARNING: this is inside the {why} quiet time' if why else ''))
        t_srv = nb_server_push(day)
        if t_srv is not None:
            add(t_srv, f'{prefix}Server Night Battle reminder (SQL 129, kl-push): students who asked (every night / '
                       'tonight) get ONE push «starts in 15 minutes»; their phone then drops its own alarm')
        add(start - NB['lobby_minutes'], f'{prefix}Night Battle lobby opens')
        add(start, f'{prefix}NIGHT BATTLE starts: ' + ' | '.join(games))
        if quiet_reason(day, start) == 'maghrib':
            add(start, 'WARNING: Night Battle starts inside the Maghrib window: move the start time for this season')
    if not games and nb_server_push(day) is not None:
        add(nb_server_push(day), 'WARNING: the server Night Battle reminder (SQL 129) would go out but there is no game '
                                 f'tonight ({"; ".join(notes) or "no game"}): add this day to app_config '
                                 'nb_server_reminder off_days')
    for n in notes:
        add(start, f'Night Battle note: {n}')
    add(hm(PLAN['telegram']['solution']), 'Telegram channel: full solution of the poll (reply)')
    if rcfg:
        add(hm(PLAN['home_phases']['night']), 'Home switches to NIGHT (Ramadan: pushes and reminders still allowed until '
                                              f'{fmt(rcfg["night_from"])})')
        add(rcfg['night_from'], 'NIGHT (Ramadan): no pushes until 07:00')
    else:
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
    ap.add_argument('--ramadan', action='store_true', help='the Ramadan days only')
    a = ap.parse_args(argv)
    todo = [('', d) for d in a.days] if a.days else (RAMADAN_DAYS if a.ramadan else STANDARD)
    for label, d in todo:
        print(show(label, dt.date.fromisoformat(d), True if a.nb_on else None))
        print()
    return 0


if __name__ == '__main__':
    sys.exit(main())
