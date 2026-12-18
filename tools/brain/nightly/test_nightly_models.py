"""Stage 4 nightly models: determinism, switch-on data rules, hard limits, undo trigger, SigV4 + anon id.

Run: python -m unittest discover -s tools/brain -p "test_*.py"
"""

import os
import sys
import unittest
from datetime import datetime, timezone

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import brain_core as bc  # noqa: E402
from nightly import models as md  # noqa: E402
from nightly.fake import FakeWorld, iso_at  # noqa: E402
from nightly.io_live import anon_id, sigv4_headers  # noqa: E402

A = "a" * 32


def ev(anon, item, ok, day, kind="answer", module=3013, diff=2, minute=1200, hint=False):
    return md.normalise({"anon": anon, "kind": kind, "item": item, "module_id": module, "difficulty": diff,
                         "time_ms": 9000, "correct": ok, "hint_used": hint, "source": "plan",
                         "at": iso_at(day, minute), "tz": 60})


class Events(unittest.TestCase):
    def test_normalise(self):
        e = ev(A, "q1", True, 1080, minute=1201)
        self.assertEqual((e["day"], e["minute"], e["b0"]), (1080, 1201, 0.0))
        self.assertIsNone(md.normalise({"anon": A, "kind": "answer"}))
        self.assertIsNone(md.normalise({"anon": A, "kind": "chat", "item": 1, "module_id": 1, "at": "2026-12-01"}))
        self.assertIsNone(md.normalise("x"))


class Calibration(unittest.TestCase):
    def _events(self, n_students, item="q1"):
        out = []
        for k in range(n_students):
            anon = f"{k:032x}"
            out.append(ev(anon, item, k % 4 == 0, 1080))       # q1 is much harder than its content b0 = 0
            out.append(ev(anon, "easy", True, 1080, diff=1))
            out.append(ev(anon, item, True, 1081))              # a later answer: not a FIRST answer
        return out

    def test_switch_on_rule_30_first_answers(self):
        self.assertEqual(md.calibration(self._events(29), {})["eligible"], 0)
        self.assertEqual(md.calibration(self._events(30), {})["eligible"], 2)

    def test_deterministic_and_limited(self):
        evs = self._events(80)
        r1, r2 = md.calibration(evs, {}), md.calibration(evs, {})
        self.assertEqual(r1["apply"], r2["apply"])
        self.assertEqual(r1["score"], r2["score"])
        b_new, b0 = r1["apply"][(3013, "q1")]
        self.assertGreater(r1["target"][(3013, "q1")], 0.5)   # the fit sees q1 is hard ...
        self.assertAlmostEqual(b_new, 0.15)                    # ... but moves only 0.15 tonight
        self.assertGreater(r1["limit_hits"], 0)
        # total limit: never more than 1.0 from the content value, whatever the current value
        b_new, b0 = md.calibration(evs, {(3013, "q1"): (0.95, 0.0)})["apply"][(3013, "q1")]
        self.assertLessEqual(abs(b_new - b0), 1.0 + 1e-9)


class Fsrs(unittest.TestCase):
    def _log(self, n, seed=3):
        w_true = list(bc.FSRS6_DEFAULT_W)
        w_true[0], w_true[2] = 0.6, 4.0
        world = FakeWorld(seed=seed, students=1, reviewers=1, reviews_per_day=n // 50 + 1, quitters=0.0)
        world.fsrs = bc.Fsrs(w_true)
        world.students[next(iter(world.students))]["p_active"] = 1.0
        evs = []
        for d in range(1080, 1130):
            evs += [md.normalise(e) for e in world.day_events(d) if e["kind"] == "review"]
        return next(iter(md.review_logs(evs).values()))

    def test_needs_1000_reviews(self):
        log = self._log(900)
        self.assertLess(len(log), 1000)
        self.assertIsNone(md.personal_fsrs(log, list(bc.FSRS6_DEFAULT_W)))

    def test_deterministic_bounded_limited(self):
        log = self._log(1100)
        self.assertGreaterEqual(len(log), 1000)
        rules = md.Rules(fsrs_passes=1)
        w0 = list(bc.FSRS6_DEFAULT_W)
        r1, r2 = md.personal_fsrs(log, w0, rules), md.personal_fsrs(log, w0, rules)
        self.assertEqual(r1["apply"], r2["apply"])
        for i, (v, old) in enumerate(zip(r1["apply"], w0)):
            lo, hi = md.FSRS_BOUNDS[i]
            self.assertTrue(lo <= v <= hi, i)
            self.assertLessEqual(abs(v - old), 0.10 * max(abs(old), 0.01) + 1e-9, i)
        self.assertIsNotNone(r1["score"])


class Bandit(unittest.TestCase):
    def _stats(self, sends_b=60):
        rows = []
        for d in range(1080, 1110):
            rows.append({"day": d, "kind": "study", "variant": "a", "sent": 60, "opened": 6})
            rows.append({"day": d, "kind": "study", "variant": "b", "sent": sends_b, "opened": sends_b // 4})
            rows.append({"day": d, "kind": "study", "variant": "c", "sent": 60, "opened": 9})
        return rows

    def test_switch_on_rule_200_sends(self):
        # variant b: 199 sends in the training days (days < night - 7) -> kind not eligible
        rows = [r for r in self._stats() if r["variant"] != "b"]
        rows.append({"day": 1081, "kind": "study", "variant": "b", "sent": 199, "opened": 50})
        self.assertEqual(md.bandit(rows, {}, 1110)["eligible"], 0)
        rows.append({"day": 1082, "kind": "study", "variant": "b", "sent": 1, "opened": 0})
        self.assertEqual(md.bandit(rows, {}, 1110)["eligible"], 1)

    def test_deterministic_floor_step(self):
        r1, r2 = md.bandit(self._stats(), {}, 1110), md.bandit(self._stats(), {}, 1110)
        self.assertEqual(r1, r2)
        k = r1["kinds"]["study"]
        self.assertGreater(k["target"]["b"], 0.7)  # b opens most
        now = 1.0 / 3
        for v, w in k["apply"].items():
            self.assertGreaterEqual(w, 0.10 - 1e-9)
            self.assertLessEqual(abs(w - now), 0.10 + 1e-4)
        self.assertAlmostEqual(sum(k["apply"].values()), 1.0, places=3)
        self.assertGreater(k["score"]["new"], k["score"]["cur"])


class Dropout(unittest.TestCase):
    def test_needs_500_students_and_is_deterministic(self):
        world = FakeWorld(seed=5, students=60, quitters=0.4)
        evs = []
        for d in range(1080, 1125):
            evs += [md.normalise(e) for e in world.day_events(d)]
        act = md.activity(evs)
        self.assertIsNone(md.dropout(act, 1124)["coef"])  # 60 < 500
        rules = md.Rules(dropout_min_students=30)
        r1, r2 = md.dropout(act, 1124, rules), md.dropout(act, 1124, rules)
        self.assertIsNotNone(r1["coef"])
        self.assertEqual(r1, r2)

    def test_gentle_never_more_than_7_days(self):
        p, run, worst = {}, 0, 0
        for day in range(1000, 1060):
            p = md.gentle_next(p, True, day)
            run = run + 1 if p["gentle"] else 0
            worst = max(worst, run)
        self.assertEqual(worst, 7)
        self.assertFalse(md.gentle_next({"gentle": True, "gs": 1000}, False, 1001)["gentle"])


class Undo(unittest.TestCase):
    def _evs(self, bad):
        out = []
        for d in range(1090, 1110):
            for k in range(30):
                ok = (k % 10) < (4 if (bad and d >= 1107) else 7)
                out.append(ev(f"{k:032x}", f"q{d}", ok, d))
                out.append(ev(f"{k:032x}", f"c{d}", ok, d, kind="review"))
        return out

    def test_drop_fires_only_with_enough_data(self):
        self.assertIsNone(md.undo_reason(md.safety_metrics(self._evs(False), 1109)))
        self.assertEqual(md.undo_reason(md.safety_metrics(self._evs(True), 1109)), "success")
        few = md.safety_metrics(self._evs(True)[:40], 1109)
        self.assertIsNone(md.undo_reason(few))


class Io(unittest.TestCase):
    def test_sigv4_matches_the_aws_examples(self):
        when = datetime(2013, 5, 24, tzinfo=timezone.utc)
        key, sec = "AKIAIOSFODNN7EXAMPLE", "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY"
        h = sigv4_headers("GET", "examplebucket.s3.amazonaws.com", "/test.txt", {}, key, sec, when,
                          region="us-east-1", extra={"Range": "bytes=0-9"})
        self.assertTrue(h["authorization"].endswith(
            "Signature=f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41"))
        h = sigv4_headers("GET", "examplebucket.s3.amazonaws.com", "/", {"max-keys": "2", "prefix": "J"}, key, sec,
                          when, region="us-east-1")
        self.assertTrue(h["authorization"].endswith(
            "Signature=34b48302e7b5fa45bde8084f4b7868a86f0a534bc59db6670ed5711ef69dc6f7"))

    def test_anon_id_same_as_the_worker(self):
        # value from backend/workers/kl-brain/worker.js anonId(uid, 'test-key-1\n') (trimmed key)
        self.assertEqual(anon_id("test-key-1\n", "00000000-0000-4000-8000-000000000001"),
                         "fa7a18bebe565324a07c67c1aa137d73")


if __name__ == "__main__":
    unittest.main()
