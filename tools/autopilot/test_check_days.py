import json
import tempfile
import unittest
import datetime as dt
from pathlib import Path

import sys
sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_days as c  # noqa: E402


def q(i, correct=0, opts=None):
    opts = opts or ['a', 'b', 'c']
    return {'id': f'q{i}', 'correct': correct, 'ar': {'prompt': f'س{i}', 'options': opts},
            'en': {'prompt': f'Q{i}', 'options': opts}}


GOOD = {'day': 'X', 'questions': [q(i) for i in range(5)]}


class Daily5(unittest.TestCase):
    def test_good(self):
        self.assertEqual(c.daily5_problems(GOOD, 'se', '2026-12-07'), [])

    def test_missing_short_bad(self):
        self.assertIn('file missing', c.daily5_problems(None, 'se', 'd')[0])
        self.assertIn('4 questions', c.daily5_problems({'questions': [q(i) for i in range(4)]}, 'm', 'd')[0])
        bad = {'questions': [q(0, correct=7)] + [q(i) for i in range(1, 5)]}
        self.assertIn('no valid right answer', c.daily5_problems(bad, 'se', 'd')[0])
        dup = {'questions': [q(0, opts=['a', 'a'])] + [q(i) for i in range(1, 5)]}
        self.assertIn('same option twice', c.daily5_problems(dup, 'se', 'd')[0])
        self.assertIn('not valid JSON', c.daily5_problems({'_invalid_json': True}, 'se', 'd')[0])


class Others(unittest.TestCase):
    def test_home(self):
        self.assertEqual(c.home_problems({'spotlight': [], 'shelves': []}), [])
        self.assertTrue(c.home_problems(None))
        self.assertTrue(c.home_problems({'spotlight': {}}))

    def test_channels(self):
        idx = {'channels': [{'id': 'svt'}, {'id': 'math'}]}
        feeds = {'svt': {'posts': [{'day': '2026-12-07'}]}, 'math': {'posts': [{'day': '2026-12-06'}]}}
        self.assertEqual(c.channel_problems(idx, feeds, '2026-12-07'), ['Channel math: no post for 2026-12-07'])

    def test_night_battle(self):
        on = {'enabled': True}
        self.assertEqual(c.nb_problems(None, None, '2026-12-07'), [])            # switched off: nothing
        self.assertEqual(c.nb_problems(on, None, '2026-12-11'), [])              # Friday: no game
        self.assertIn('missing', c.nb_problems(on, None, '2026-12-07')[0])
        game = {'games': [{'id': 'se', 'questions': [1] * 12}, {'id': 'm', 'questions': [1] * 3}]}
        self.assertEqual(c.nb_problems(on, game, '2026-12-07'), ['Night Battle 2026-12-07: game m has 3 questions'])


class Run(unittest.TestCase):
    def cdn(self, files):
        root = Path(tempfile.mkdtemp())
        for path, doc in files.items():
            p = root / path
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text(json.dumps(doc), encoding='utf-8')
        return root

    def test_backup_for_tomorrow_only(self):
        today = dt.date(2026, 12, 7)
        root = self.cdn({
            'v1/daily5/se/index.json': {'days': {}},
            'v1/daily5/m/index.json': {'days': {}},
            'v1/daily5/se/2026-12-08.json': GOOD, 'v1/daily5/se/2026-12-09.json': GOOD,
            'v1/daily5/m/2026-12-05.json': GOOD,                       # m: tomorrow + day after missing
            'v1/home/config.json': {'spotlight': [], 'shelves': []},
        })
        out = Path(tempfile.mkdtemp())
        r = c.run(c.Cdn(str(root)), today, out, backup=True, telegram=False)
        self.assertEqual(r['streams'], ['se', 'm'])
        self.assertEqual(r['backups'], ['Daily 5 m 2026-12-08: backup questions from 2026-12-05'])
        written = json.loads((out / 'v1/daily5/m/2026-12-08.json').read_text(encoding='utf-8'))
        self.assertTrue(written['backup'])
        self.assertEqual(written['day'], '2026-12-08')
        self.assertFalse(r['ok'])                                       # day after tomorrow still missing
        self.assertEqual(r['problems'], ['Daily 5 m 2026-12-09: file missing'])
        saved = json.loads((out / 'v1/autopilot/check.json').read_text(encoding='utf-8'))
        self.assertEqual(saved['day'], '2026-12-07')

    def test_all_ready(self):
        today = dt.date(2026, 12, 7)
        root = self.cdn({'v1/daily5/se/index.json': {'days': {}}, 'v1/daily5/se/2026-12-08.json': GOOD,
                         'v1/daily5/se/2026-12-09.json': GOOD, 'v1/home/config.json': {}})
        r = c.run(c.Cdn(str(root)), today, Path(tempfile.mkdtemp()), backup=True, telegram=False)
        self.assertTrue(r['ok'])
        self.assertIn('ALL READY', c.report(r))


if __name__ == '__main__':
    unittest.main()
