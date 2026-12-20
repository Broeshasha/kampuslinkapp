import datetime as dt
import unittest
from pathlib import Path

import sys
sys.path.insert(0, str(Path(__file__).resolve().parent))
import heartbeat as h  # noqa: E402

NOW = dt.datetime(2026, 12, 20, 12, 0, tzinfo=dt.timezone.utc)


class Heartbeat(unittest.TestCase):
    def test_missing_file_is_quiet(self):
        self.assertIsNone(h.verdict(404, None, NOW)[0])

    def test_unreadable_is_quiet(self):
        self.assertIsNone(h.verdict(0, None, NOW)[0])
        self.assertIsNone(h.verdict(200, {'at': 'nonsense'}, NOW)[0])

    def test_fresh(self):
        text, note = h.verdict(200, {'at': '2026-12-20T11:10:00.000Z'}, NOW)
        self.assertIsNone(text)
        self.assertIn('alive', note)

    def test_stale_alerts(self):
        text, note = h.verdict(200, {'at': '2026-12-20T07:00:00.000Z'}, NOW)
        self.assertIn('silent for 5 hours', text)
        self.assertIn('STALE', note)


if __name__ == '__main__':
    unittest.main()
