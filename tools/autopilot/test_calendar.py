"""Shape checks for data/calendar_2026_27.json. Run: python -m unittest tools/autopilot/test_calendar.py"""
import datetime as dt
import json
import os
import unittest

PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "data", "calendar_2026_27.json")
KINDS = {"holiday", "public_holiday", "exam_week", "ramadan", "bac", "mock_bac_week"}
YEAR_START, YEAR_END = dt.date(2026, 9, 1), dt.date(2027, 8, 31)


def _d(s):
    return dt.date.fromisoformat(s)


class CalendarTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with open(PATH, encoding="utf-8") as f:
            cls.cal = json.load(f)

    def test_top_level(self):
        c = self.cal
        self.assertEqual(c["version"], 1)
        self.assertEqual(c["tz"], "Africa/Algiers")
        self.assertEqual(c["school_year"], "2026-27")
        for key in ("periods", "days", "ramadan", "bac", "exam_weeks", "streak_pause_days"):
            self.assertIn(key, c)
        self.assertIsInstance(c["streak_pause_days"], list)

    def _check_range(self, item):
        self.assertIsInstance(item["confirmed"], bool)
        self.assertIn("source", item)
        if item["confirmed"]:
            self.assertTrue(str(item["source"]).startswith("https://"), item)
        if item.get("from") is None:
            self.assertIsNone(item.get("to"))
            self.assertFalse(item["confirmed"])
            return
        a, b = _d(item["from"]), _d(item["to"])
        self.assertLessEqual(a, b, item)
        self.assertTrue(YEAR_START <= a and b <= YEAR_END, item)

    def test_periods(self):
        for p in self.cal["periods"]:
            self.assertIn(p["kind"], KINDS)
            self.assertTrue(p["id"])
            self._check_range(p)

    def test_exam_weeks(self):
        for e in self.cal["exam_weeks"]:
            self.assertEqual(e.get("kind", "exam_week"), "exam_week")
            self._check_range(e)

    def test_single_blocks(self):
        self._check_range(self.cal["ramadan"])
        self._check_range(self.cal["bac"])
        p = [x for x in self.cal["periods"] if x["kind"] == "ramadan"]
        self.assertEqual(len(p), 1)
        self.assertEqual((p[0]["from"], p[0]["to"]), (self.cal["ramadan"]["from"], self.cal["ramadan"]["to"]))

    def test_days(self):
        seen = set()
        prev = None
        for d in self.cal["days"]:
            self.assertIn(d["kind"], KINDS)
            day = _d(d["date"])
            self.assertTrue(YEAR_START <= day <= YEAR_END, d)
            self.assertIsInstance(d["confirmed"], bool)
            self.assertNotIn((d["kind"], d["date"]), seen, "duplicate day")
            seen.add((d["kind"], d["date"]))
            if prev:
                self.assertLess(prev, day, "days must be sorted")
            prev = day
        ids = [d["id"] for d in self.cal["days"]]
        self.assertEqual(len(ids), len(set(ids)))

    def test_no_overlap_same_kind(self):
        items = list(self.cal["periods"]) + [dict(e, kind="exam_week") for e in self.cal["exam_weeks"]]
        by_kind = {}
        for it in items:
            if it.get("from"):
                by_kind.setdefault(it["kind"], []).append(it)
        for kind, lst in by_kind.items():
            if kind == "exam_week":
                # exam weeks may overlap only if they target different levels
                for i, a in enumerate(lst):
                    for b in lst[i + 1:]:
                        if set(a.get("levels", [])) & set(b.get("levels", [])):
                            self.assertFalse(_d(a["from"]) <= _d(b["to"]) and _d(b["from"]) <= _d(a["to"]), (a["id"], b["id"]))
                continue
            lst = sorted(lst, key=lambda x: x["from"])
            for a, b in zip(lst, lst[1:]):
                self.assertLess(_d(a["to"]), _d(b["from"]), f"{kind}: {a['id']} overlaps {b['id']}")

    def test_exams_not_in_breaks(self):
        breaks = [(_d(p["from"]), _d(p["to"])) for p in self.cal["periods"] if p["kind"] == "holiday"]
        for e in self.cal["exam_weeks"]:
            a, b = _d(e["from"]), _d(e["to"])
            for x, y in breaks:
                self.assertFalse(a <= y and x <= b, e["id"])


if __name__ == "__main__":
    unittest.main()
