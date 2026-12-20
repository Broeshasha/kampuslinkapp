import datetime as dt
import io
import json
import unittest
from pathlib import Path

import sys
sys.path.insert(0, str(Path(__file__).resolve().parent))
import alert as a  # noqa: E402

ENV = {'GH_TOKEN': 't', 'GITHUB_REPOSITORY': 'o/r', 'GITHUB_RUN_ID': '5',
       'GITHUB_WORKFLOW_REF': 'o/r/.github/workflows/night_battle.yml@refs/heads/main'}


class Resp(io.BytesIO):
    def __enter__(self): return self
    def __exit__(self, *x): return False


def opener_with(runs, seen=None):
    def op(req, timeout=0):
        if seen is not None:
            seen.append(req.full_url)
        return Resp(json.dumps({'workflow_runs': runs}).encode())
    return op


def broken(req, timeout=0):
    raise OSError('down')


class OncePerDay(unittest.TestCase):
    def test_midnight_algiers(self):
        now = dt.datetime(2026, 12, 19, 23, 30, tzinfo=dt.timezone.utc)  # 00:30 on 20 Dec in Algiers
        self.assertEqual(a.algiers_midnight_utc(now), '2026-12-19T23:00:00Z')
        now = dt.datetime(2026, 12, 19, 22, 30, tzinfo=dt.timezone.utc)  # 23:30 on 19 Dec in Algiers
        self.assertEqual(a.algiers_midnight_utc(now), '2026-12-18T23:00:00Z')

    def test_workflow_file(self):
        self.assertEqual(a.workflow_file(ENV['GITHUB_WORKFLOW_REF']), 'night_battle.yml')
        self.assertEqual(a.workflow_file(''), '')

    def test_first_failure_sends(self):
        seen = []
        self.assertFalse(a.already_told_today(ENV, opener_with([{'id': 5, 'conclusion': None}], seen)))
        self.assertIn('/workflows/night_battle.yml/runs?status=failure', seen[0])
        self.assertIn('created=%3E%3D', seen[0])

    def test_second_failure_silent(self):
        self.assertTrue(a.already_told_today(ENV, opener_with([{'id': 4, 'conclusion': 'failure'}])))

    def test_github_down_sends(self):
        self.assertFalse(a.already_told_today(ENV, broken))

    def test_outside_actions_sends(self):
        self.assertFalse(a.already_told_today({}, broken))


if __name__ == '__main__':
    unittest.main()
