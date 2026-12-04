"""Tests for prayer_times.py. Run: python -m unittest tools/autopilot/test_prayer_times.py"""
import datetime as dt
import json
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import prayer_times as pt  # noqa: E402

# Official Maghrib for Algiers, Ministry of Religious Affairs and Wakfs,
# calendar 1448 AH: https://marw.gov.dz/media/calendrier/1448/Alger.pdf
OFFICIAL = {
    "2026-06-16": "20:12", "2026-06-21": "20:13", "2026-07-15": "20:10",
    "2026-08-14": "19:44", "2026-09-01": "19:20", "2026-09-12": "19:04",
    "2026-11-11": "17:45", "2026-11-18": "17:40", "2026-12-04": "17:35",
    "2026-12-10": "17:35", "2027-02-08": "18:24", "2027-02-15": "18:31",
    "2027-03-09": "18:53", "2027-03-10": "18:54", "2027-03-20": "19:03",
    "2027-04-07": "19:19", "2027-05-08": "19:46", "2027-05-15": "19:52",
    "2027-06-05": "20:07",
}
TOLERANCE_MIN = 1  # measured worst case is 1 minute; brief allows 3


def _mins(hhmm):
    h, m = hhmm.split(":")
    return int(h) * 60 + int(m)


class MaghribTest(unittest.TestCase):
    def test_official_dates(self):
        for day, official in OFFICIAL.items():
            ours = pt.maghrib_hhmm(dt.date.fromisoformat(day))
            self.assertLessEqual(abs(_mins(ours) - _mins(official)), TOLERANCE_MIN,
                                 f"{day}: ours {ours}, official {official}")

    def test_table(self):
        table = pt.build_table()
        self.assertEqual(table["tz"], "Africa/Algiers")
        self.assertEqual(table["offset_min"], pt.MAGHRIB_OFFSET_MIN)
        days = table["days"]
        self.assertEqual(len(days), 365)
        self.assertEqual(min(days), "2026-09-01")
        self.assertEqual(max(days), "2027-08-31")
        vals = [_mins(days[k]) for k in sorted(days)]
        for a, b in zip(vals, vals[1:]):
            self.assertLessEqual(abs(a - b), 2, "day-to-day jump too large")
        # earliest sunset early December, latest late June
        earliest = min(days, key=lambda k: _mins(days[k]))
        latest = max(days, key=lambda k: _mins(days[k]))
        self.assertTrue("2026-11-25" <= earliest <= "2026-12-15", earliest)
        self.assertTrue("2027-06-15" <= latest <= "2027-07-05", latest)
        # autumn falling, spring rising
        self.assertGreater(_mins(days["2026-09-01"]), _mins(days["2026-11-01"]))
        self.assertLess(_mins(days["2027-01-15"]), _mins(days["2027-04-15"]))

    def test_json_file_matches(self):
        with open(pt.OUT_PATH, encoding="utf-8") as f:
            self.assertEqual(json.load(f), pt.build_table())

    def test_wilaya_shift(self):
        self.assertEqual(pt.wilaya_shift_minutes(pt.ALGIERS_LON), 0)
        self.assertLess(pt.wilaya_shift_minutes(7.75), 0)   # Annaba: earlier
        self.assertGreater(pt.wilaya_shift_minutes(-0.64), 0)  # Oran: later
        self.assertAlmostEqual(pt.wilaya_shift_minutes(-0.6412), 14.8, places=1)


if __name__ == "__main__":
    unittest.main()
