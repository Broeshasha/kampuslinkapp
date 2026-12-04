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
        for d in ('2026-12-13', '2027-02-15', '2027-05-20', '2026-12-21'):
            for t, line in s.simulate(D(d), True):
                if line.startswith(('Server nudge', 'Phone reminder', 'Channel bell')):
                    self.assertIsNone(s.quiet_reason(D(d), t), f'{d} {s.fmt(t)} {line}')

    def test_maghrib_moves_the_after_school_reminder_in_ramadan(self):
        lines = [l for t, l in s.simulate(D('2027-02-15')) if 'after_school' in l and l.startswith('Phone')]
        self.assertIn('moved from 18:30: maghrib', lines[0])


if __name__ == '__main__':
    unittest.main()
