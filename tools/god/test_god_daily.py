import datetime as dt
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))
import god_daily as g  # noqa: E402


class PlanDays(unittest.TestCase):
    def test_always_yesterday_and_today_with_lists(self):
        t = dt.date(2026, 12, 21)
        out = g.plan_days(t, set(), 0)
        self.assertEqual(out, [(dt.date(2026, 12, 20), True), (t, True)])

    def test_backfill_only_missing_days_without_lists(self):
        t = dt.date(2026, 12, 21)
        have = {"2026-12-19", "2026-12-17"}
        out = g.plan_days(t, have, 3)
        self.assertEqual(out[2:], [(dt.date(2026, 12, 18), False), (dt.date(2026, 12, 16), False),
                                   (dt.date(2026, 12, 15), False)])

    def test_backfill_capped_at_31_and_90_days(self):
        t = dt.date(2026, 12, 21)
        self.assertEqual(len(g.plan_days(t, set(), 500)), 2 + 31)
        have = {(t - dt.timedelta(days=i)).isoformat() for i in range(2, 80)}
        out = g.plan_days(t, have, 31)
        self.assertTrue(all(d >= t - dt.timedelta(days=90) for d, _ in out))
        self.assertEqual(len(out), 2 + 11)

    def test_algiers_day_is_utc_plus_1(self):
        late = dt.datetime(2026, 12, 21, 23, 30, tzinfo=dt.timezone.utc)
        self.assertEqual(g.algiers_today(late), dt.date(2026, 12, 22))

    def test_no_secrets_is_a_quiet_no_op(self):
        old = {k: os.environ.pop(k, None) for k in ("SUPABASE_URL", "SUPABASE_SECRET_KEY")}
        try:
            self.assertEqual(g.main([]), 0)
        finally:
            for k, v in old.items():
                if v is not None:
                    os.environ[k] = v


if __name__ == "__main__":
    unittest.main()
