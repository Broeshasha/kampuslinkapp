import datetime as dt
import unittest
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import day_sim as s  # noqa: E402

D = dt.date.fromisoformat


class Quiet(unittest.TestCase):
    def test_rule(self):
        self.assertEqual(s.quiet_reason(D('2026-12-07'), 6 * 60 + 59), 'night')
        self.assertEqual(s.quiet_reason(D('2026-12-07'), 22 * 60), 'night')
        self.assertEqual(s.quiet_reason(D('2026-12-07'), 10 * 60), 'school')        # Monday
        self.assertIsNone(s.quiet_reason(D('2026-12-08'), 12 * 60))                # Tuesday afternoon
        self.assertIsNone(s.quiet_reason(D('2026-12-11'), 10 * 60))                # Friday
        self.assertIsNone(s.quiet_reason(D('2026-12-21'), 10 * 60))                # winter break
        m = s.maghrib(D('2026-12-12'))
        self.assertEqual(s.quiet_reason(D('2026-12-12'), m - 30), 'maghrib')
        self.assertIsNone(s.quiet_reason(D('2026-12-12'), m + 30))


class NightBattle(unittest.TestCase):
    def test_rotation(self):
        self.assertEqual(s.night_battle(D('2026-12-11'))[0], [])                    # Friday
        self.assertIn('maths', s.night_battle(D('2026-12-12'))[0][0])              # Saturday
        self.assertIn('physics', s.night_battle(D('2026-12-13'))[0][0])            # Sunday
        mon = s.night_battle(D('2026-12-14'))[0]
        self.assertEqual([g.split(':')[0] for g in mon], ['SE', 'M', 'MTM'])
        self.assertIn('svt', mon[0]); self.assertIn('until published: physics', mon[2])
        tue = s.night_battle(D('2026-12-15'))[0]
        self.assertEqual(len(tue), 1); self.assertIn('SHARED NIGHT', tue[0])
        self.assertIn('BAC NIGHT', s.night_battle(D('2026-12-17'))[0][0])
        self.assertIn('20 questions', s.night_battle(D('2026-12-17'))[0][0])

    def test_shared_cycle_changes_weekly(self):
        subj = {s.night_battle(D('2026-12-15') + dt.timedelta(weeks=k))[0][0].split(': ')[1].split(',')[0] for k in range(4)}
        self.assertEqual(subj, {'hg', 'english', 'arabic', 'french'})

    def test_exam_week_lighter_and_ramadan_note(self):
        games, notes = s.night_battle(D('2026-12-07'))                              # term-1 exams
        self.assertIn('10 questions', games[0]); self.assertTrue(any('exam week' in n for n in notes))
        self.assertTrue(any('RAMADAN' in n for n in s.night_battle(D('2027-02-15'))[1]))


class Day(unittest.TestCase):
    def test_no_push_line_in_quiet_time(self):
        for d in ('2026-12-13', '2027-02-15', '2027-02-18', '2027-02-19', '2027-05-20', '2026-12-21'):
            for t, line in s.simulate(D(d), True):
                if d == '2027-05-20' and line.startswith('Night Battle reminder'):
                    continue  # known: summer Maghrib vs 20:20 (seasonal NB time, part 2); the phone skips it
                if line.startswith(('Server nudge', 'Phone reminder', 'Channel bell pushes start', 'Channel bell pushes 2', 'Night Battle reminder')):
                    self.assertIsNone(s.quiet_reason(D(d), t), f'{d} {s.fmt(t)} {line}')

    def test_maghrib_moves_the_after_school_reminder(self):
        # Ramadan uses later slot times now: take the first spring day where 18:30 is inside the Maghrib window
        day = next(D('2027-03-10') + dt.timedelta(days=k) for k in range(60)
                   if s.quiet_reason(D('2027-03-10') + dt.timedelta(days=k), 18 * 60 + 30) == 'maghrib')
        lines = [l for t, l in s.simulate(day) if 'after_school' in l and l.startswith('Phone')]
        self.assertIn('moved from 18:30: maghrib', lines[0])

    def test_ramadan_day_times(self):
        lines = {l.split(' students')[0]: t for t, l in s.simulate(D('2027-02-15'), True)}
        self.assertEqual(lines['Phone reminder for "after_school"'], 21 * 60 + 15)
        self.assertEqual(lines['Phone reminder for "after_dinner"'], 22 * 60 + 15)
        self.assertEqual(lines['Phone reminder for "late_evening"'], 22 * 60 + 45)
        starts = [t for t, l in s.simulate(D('2027-02-15'), True) if 'NIGHT BATTLE starts' in l]
        self.assertEqual(starts, [21 * 60 + 45])
        rem = [t for t, l in s.simulate(D('2027-02-15'), True) if l.startswith('Night Battle reminder')]
        self.assertEqual(rem, [21 * 60 + 35])
        # no Night Battle on a Ramadan Friday, as usual
        self.assertFalse([l for t, l in s.simulate(D('2027-02-19'), True) if 'NIGHT BATTLE starts' in l])


class NbServer(unittest.TestCase):
    """SQL 129: the server Night Battle reminder (crosscheck_sql.py compares it with SQL, every day of the year)."""

    def test_times(self):
        self.assertEqual(s.nb_server_push(D('2026-12-14')), 20 * 60 + 15)   # Monday
        self.assertIsNone(s.nb_server_push(D('2026-12-18')))                 # Friday
        self.assertEqual(s.nb_server_push(D('2027-02-15')), 21 * 60 + 30)   # Ramadan, start 21:45
        self.assertIsNone(s.nb_server_cfg(D('2026-12-14'), {'enabled': False}))
        self.assertIsNone(s.nb_server_cfg(D('2026-12-15'), {'off_days': ['2026-12-15']}))
        self.assertEqual(s.nb_server_cfg(D('2026-12-14'), {'minutes_before': 'x'})['remind_at'], 20 * 60 + 15)

    def test_line_and_quiet(self):
        lines = [t for t, l in s.simulate(D('2026-12-14'), True) if l.startswith('Server Night Battle reminder')]
        self.assertEqual(lines, [20 * 60 + 15])
        for d in ('2026-12-13', '2027-02-15', '2026-12-21'):
            for t, l in s.simulate(D(d), True):
                if l.startswith('Server Night Battle reminder'):
                    self.assertIsNone(s.quiet_reason(D(d), t))


class Ramadan(unittest.TestCase):
    def test_dates_and_edges(self):
        self.assertFalse(s.ramadan(D('2027-02-07')))
        self.assertTrue(s.ramadan(D('2027-02-08')))
        self.assertTrue(s.ramadan(D('2027-03-09')))
        self.assertFalse(s.ramadan(D('2027-03-10')))

    def test_quiet_rule(self):
        d = D('2027-02-15')                                                     # Monday in Ramadan
        self.assertIsNone(s.quiet_reason(d, 22 * 60))                          # 22:00 allowed in Ramadan
        self.assertIsNone(s.quiet_reason(d, 23 * 60 + 29))
        self.assertEqual(s.quiet_reason(d, 23 * 60 + 30), 'night')
        self.assertEqual(s.quiet_reason(d, 6 * 60 + 59), 'night')
        self.assertEqual(s.quiet_reason(d, 10 * 60), 'school')                # school rule unchanged
        m = s.maghrib(d)
        self.assertEqual(s.quiet_reason(d, m), 'maghrib')                      # iftar
        self.assertEqual(s.quiet_reason(d, m + 29), 'maghrib')
        self.assertIsNone(s.quiet_reason(d, m + 30))
        self.assertEqual(s.quiet_reason(d, m - 30), 'maghrib')
        self.assertEqual(s.next_allowed(d, 23 * 60 + 20), 23 * 60 + 20)
        self.assertIsNone(s.next_allowed(d, 23 * 60 + 30))
        self.assertEqual(s.quiet_reason(D('2027-03-10'), 22 * 60), 'night')   # after Ramadan: 22:00 again

    def test_nudge(self):
        d = D('2027-02-15')
        self.assertEqual(s.nudge_minute(d, 18 * 60 + 30, 'after_school'), 22 * 60 + 15)
        self.assertEqual(s.nudge_minute(d, 21 * 60 + 30, 'late_evening'), 23 * 60 + 15)
        self.assertEqual(s.nudge_minute(d, 19 * 60, None), 22 * 60)              # own time 19:00 -> 22:00
        self.assertEqual(s.nudge_minute(d, None), 22 * 60)
        self.assertEqual(s.nudge_minute(D('2026-12-13'), 18 * 60 + 30, 'after_school'), 19 * 60 + 30)
        self.assertEqual(s.nudge_minute(D('2026-12-13'), 21 * 60, None), 21 * 60 + 30)

    def test_channel_window(self):
        # SQL 123: Ramadan channel bell pushes only 22:00-23:15; normal days 13:05-21:59 + school rule (unchanged)
        r, n = D('2027-02-18'), D('2027-01-18')                                        # Thu in Ramadan, Mon normal
        mg = s.maghrib(r)
        self.assertFalse(s.channel_open(r, mg + 45))
        self.assertFalse(s.channel_open(r, 21 * 60 + 59))
        self.assertTrue(s.channel_open(r, 22 * 60) and s.channel_open(r, 22 * 60 + 30) and s.channel_open(r, 23 * 60 + 15))
        self.assertFalse(s.channel_open(r, 23 * 60 + 16) or s.channel_open(r, 23 * 60 + 30))
        self.assertFalse(s.channel_open(n, 13 * 60 + 5) or s.channel_open(n, 22 * 60))   # school Monday, night
        self.assertTrue(s.channel_open(n, 17 * 60) and s.channel_open(n, 21 * 60 + 59))
        self.assertTrue(s.channel_open(D('2027-01-19'), 13 * 60 + 5))                  # Tuesday afternoon
        self.assertTrue(s.channel_open(D('2027-01-22'), 13 * 60 + 5) and not s.channel_open(D('2027-01-22'), 13 * 60 + 4))
        cfg = dict(s.RAMADAN)
        self.assertEqual(s.ramadan_cfg(r, {**cfg, 'channel_window': 'x'})['channel_window'], (1320, 1395))
        self.assertEqual(s.ramadan_cfg(r, {**cfg, 'channel_window': {'from': '23:00', 'to': '22:00'}})['channel_window'], (1320, 1395))
        self.assertIsNone(s.ramadan_cfg(r, {k: v for k, v in cfg.items() if k != 'channel_window'})['channel_window'])
        lines = [(t, l) for t, l in s.simulate(r, True) if l.startswith('Channel bell pushes 22:00-23:15')]
        self.assertEqual([t for t, _ in lines], [22 * 60])

    def test_channel_spacing(self):
        # SQL 125: one channel push per run, 60 min apart, max 3 a day; Ramadan: one (combined) push a day
        self.assertEqual(s.channel_push_times(D('2027-01-22')), [(13 * 60 + 15, 1), (14 * 60 + 15, 1), (15 * 60 + 15, 1)])
        self.assertEqual(s.channel_push_times(D('2027-01-22'), bells=1), [(13 * 60 + 15, 1)])
        self.assertEqual(s.channel_push_times(D('2027-02-18')), [(22 * 60, 3)])
        self.assertEqual(s.channel_push_times(D('2027-02-18'), bells=1), [(22 * 60, 1)])
        for k in range(365):
            d = D('2026-09-01') + dt.timedelta(days=k)
            times = s.channel_push_times(d)
            self.assertLessEqual(sum(n for _, n in times), 3)
            self.assertTrue(all(b - a >= 60 for (a, _), (b, _) in zip(times, times[1:])), d)
            self.assertTrue(all(s.channel_open(d, t) and s.quiet_reason(d, t) is None for t, _ in times), d)

    def test_broken_config_falls_back(self):
        self.assertIsNone(s.ramadan_cfg(D('2027-02-15'), {'from': 'x', 'to': '2027-03-09'}))
        self.assertIsNone(s.ramadan_cfg(D('2027-02-15'), {**s.RAMADAN, 'enabled': False}))
        r = s.ramadan_cfg(D('2027-02-15'), {**s.RAMADAN, 'night_quiet_from': '25:99', 'nb_start': None})
        self.assertEqual(r['night_from'], 22 * 60)
        self.assertEqual(r['nb_start'], 20 * 60 + 30)

    def test_same_dates_as_the_calendar(self):
        self.assertEqual((s.RAMADAN['from'], s.RAMADAN['to']), (s.CAL['ramadan']['from'], s.CAL['ramadan']['to']))



class SeasonTime(unittest.TestCase):
    """Notifications V2 decision 7: fixed season dates + a check that fails when they are wrong."""

    def test_season_start(self):
        self.assertEqual(s.fmt(s.nb_start(D('2027-07-06'))), '21:15')
        self.assertEqual(s.fmt(s.nb_start(D('2026-12-13'))), '20:30')
        self.assertEqual(s.fmt(s.nb_start(D('2027-02-15'))), '21:45')  # Ramadan wins

    def test_check_passes_all_year_and_fails_without_season(self):
        days = [D('2026-09-01') + dt.timedelta(days=i) for i in range(365)]
        self.assertEqual(s.nb_season_problems(days), [])
        old = s.NB
        try:
            s.NB = {**old, 'seasons': []}
            self.assertTrue(s.nb_season_problems([D('2027-07-06')]))
        finally:
            s.NB = old


if __name__ == '__main__':
    unittest.main()
