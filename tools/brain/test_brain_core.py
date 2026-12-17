"""Runs brain_core.py against the shared vectors. Run: python -m unittest tools.brain.test_brain_core"""

import json
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import brain_core as bc  # noqa: E402

TOL = 1e-9
GRADES = bc.GRADE_NAMES


def load(name):
    with open(os.path.join(HERE, "vectors", name), encoding="utf-8") as f:
        return json.load(f)


class EloTest(unittest.TestCase):
    def test_single(self):
        v = load("elo.json")
        for case in v["single"]:
            i, o = case["in"], case["out"]
            b = bc.b_from_difficulty(i["difficulty"])
            score = bc.answer_score(i["correct"], i["hint"])
            w = bc.source_weight(i["source"])
            t2, n2 = bc.elo_update(i["theta"], i["n"], b, score, w)
            self.assertEqual(b, o["b"])
            self.assertEqual(score, o["score"])
            self.assertEqual(w, o["weight"])
            self.assertAlmostEqual(bc.p_success(i["theta"], b), o["p"], delta=TOL)
            self.assertAlmostEqual(bc.k_factor(i["n"]), o["k"], delta=TOL)
            self.assertAlmostEqual(t2, o["theta"], delta=TOL)
            self.assertAlmostEqual(n2, o["n"], delta=TOL)

    def test_sequences(self):
        for seq in load("elo.json")["sequences"]:
            theta, n = 0.0, 0.0
            for s in seq["steps"]:
                theta, n = bc.elo_update(theta, n, bc.b_from_difficulty(s["difficulty"]),
                                         bc.answer_score(s["correct"], s["hint"]), bc.source_weight(s["source"]))
                self.assertAlmostEqual(theta, s["theta"], delta=TOL, msg=seq["name"])
                self.assertAlmostEqual(n, s["n"], delta=TOL)
                self.assertEqual(bc.skill_level(theta, n), s["level"])

    def test_theta_is_clamped(self):
        t, _ = bc.elo_update(3.99, 0, -1.0, 1.0)
        self.assertLessEqual(t, 4.0)


class LevelTest(unittest.TestCase):
    def test_levels(self):
        for c in load("levels.json")["levels"]:
            self.assertEqual(bc.skill_level(c["theta"], c["n"]), c["level"], msg=str(c))

    def test_readiness(self):
        r = load("levels.json")["readiness"]
        states = {k: tuple(v) for k, v in r["states"].items()}
        for c in r["cases"]:
            known = set(c["known"]) if c["known"] is not None else None
            self.assertEqual(bc.is_ready(c["prereqs"], states, known), c["ready"], msg=str(c))


class FsrsTest(unittest.TestCase):
    def setUp(self):
        self.v = load("fsrs.json")
        self.f = bc.Fsrs(self.v["w"], self.v["retention"], self.v["max_interval"])

    def test_defaults(self):
        self.assertEqual(len(bc.FSRS6_DEFAULT_W), 21)
        self.assertEqual(list(bc.FSRS6_DEFAULT_W), self.v["w"])
        self.assertAlmostEqual(self.f.factor, self.v["factor"], delta=TOL)
        # at t = S the retrievability is exactly the 0.9 the curve is built on
        self.assertAlmostEqual(self.f.retrievability(10, 10), 0.9, delta=1e-12)

    def test_formulas(self):
        for c in self.v["formulas"]:
            self.assertAlmostEqual(self.f.retrievability(c["t"], c["s"]), c["r"], delta=TOL)
            self.assertEqual(self.f.interval_days(c["s"]), c["interval"])

    def test_sequences(self):
        for seq in self.v["sequences"]:
            card = dict(seq["start"]) if seq["start"] else None
            for st in seq["steps"]:
                if card is not None and st["r_before"] is not None:
                    self.assertAlmostEqual(self.f.retrievability(st["day"] - card["last"], card["s"]),
                                           st["r_before"], delta=TOL)
                card, ivl = self.f.review(card, GRADES[st["grade"]], st["day"], card_id=101)
                for k in ("s", "d"):
                    self.assertAlmostEqual(card[k], st[k], delta=TOL, msg=f'{seq["name"]} {k}')
                for k in ("due", "last", "reps", "lapses"):
                    self.assertEqual(card[k], st[k], msg=f'{seq["name"]} {k}')
                self.assertEqual(ivl, st["interval"])
                self.assertEqual(bc.box_from_interval(ivl), st["box"])
            ref = seq.get("reference")
            if ref:  # numbers published by py-fsrs (FSRS-6) in its own test suite
                self.assertAlmostEqual(card["s"], ref["s"], delta=ref["tolerance"])
                self.assertAlmostEqual(card["d"], ref["d"], delta=ref["tolerance"])

    def test_grades(self):
        for c in self.v["grades"]:
            g = bc.grade_from_answer(c["correct"], c["hint"], c["time_ms"], c["expected_time_s"], c["level"])
            self.assertEqual(g, GRADES[c["grade"]], msg=str(c))


class BacCapTest(unittest.TestCase):
    """Advisor 17 Dec: no due day after (bac day - 14); capped cards spread over the 3-5 weeks before."""

    def setUp(self):
        self.v = load("bac_cap.json")

    def test_cases(self):
        for h in self.v["hash31"]:
            self.assertEqual(bc.hash31(h["in"]), h["out"])
        for c in self.v["cases"]:
            self.assertEqual(bc.bac_cap_due(c["id"], c["due"], c["today"], c["bac_day"]), c["out"], msg=str(c))

    def test_last_due(self):
        """Never a due day after bac - 3 while today is before it; earlier due days and the last 3 days unchanged."""
        bac = self.v["bac_day"]
        for today in range(bac - 40, bac + 2):
            for due in range(today, bac + 60, 3):
                for cid in (0, 7, 101):
                    d = bc.bac_cap_due(cid, due, today, bac)
                    self.assertLessEqual(d, due)
                    if today < bac - bc.BAC_LAST_DUE_DAYS:
                        self.assertLessEqual(d, bac - bc.BAC_LAST_DUE_DAYS)
                        self.assertGreater(d, today - 1 if due == today else today)
                    else:
                        self.assertEqual(d, due)

    def test_rules(self):
        bac, cap = self.v["bac_day"], self.v["cap_day"]
        for today in range(1000, cap + 5):
            for cid in range(40):
                due = bc.bac_cap_due(cid, cap + 50, today, bac)
                if today >= cap - bc.BAC_SPREAD_DAYS + 1:
                    # reviewed inside the window: normal interval, but never a due day after bac - 3 (advisor 17 Dec,
                    # evening): spread over [max(today + 1, bac - 13), bac - 3]
                    self.assertLessEqual(due, bac - bc.BAC_LAST_DUE_DAYS)
                    self.assertGreaterEqual(due, max(today + 1, bac - bc.BAC_CAP_DAYS + 1))
                else:
                    self.assertLessEqual(due, cap)
                    self.assertGreaterEqual(due, cap - bc.BAC_SPREAD_DAYS + 1)
                    lo = max(cap - bc.BAC_SPREAD_DAYS + 1,
                             min(cap - bc.BAC_SPREAD_MIN_DAYS + 1, today + (cap - today + 1) // 2))
                    self.assertGreaterEqual(due, lo)
                    self.assertLessEqual(lo, cap - bc.BAC_SPREAD_MIN_DAYS + 1)   # window >= 3 weeks
                    self.assertGreater(due - today, 14)                         # never pulled to the next days
        # spread: 1000 capped cards fill the 35-day window, no day gets more than ~2x its share
        days = {}
        for cid in range(1000):
            d = bc.bac_cap_due(cid, cap + 100, 1100, bac)
            days[d] = days.get(d, 0) + 1
        self.assertEqual(len(days), bc.BAC_SPREAD_DAYS)
        self.assertLess(max(days.values()), 2 * 1000 / bc.BAC_SPREAD_DAYS)

    def test_review_sequences(self):
        f = bc.Fsrs()
        for seq in self.v["sequences"]:
            card = None
            for st in seq["steps"]:
                card, ivl = f.review(card, GRADES[st["grade"]], st["day"], card_id=seq["id"], bac_day=self.v["bac_day"])
                self.assertAlmostEqual(card["s"], st["s"], delta=TOL)
                for k in ("due", "last", "reps", "lapses"):
                    self.assertEqual(card[k], st[k], msg=f'{seq["name"]} {k}')
                self.assertEqual(ivl, st["interval"])
                self.assertEqual(bc.box_from_interval(ivl), st["box"])

    def test_apply(self):
        a = self.v["apply"]
        cards = [dict(c) for c in a["before"]]
        self.assertEqual(bc.apply_bac_cap(cards, a["today"], self.v["bac_day"]), a["changed"])
        self.assertEqual(cards, a["after"])


class BoxTest(unittest.TestCase):
    def test_migration(self):
        for c in load("boxes.json")["migration"]:
            i = c["in"]
            out = bc.migrate_box(i["id"], i["box"], i["due"], i["last"], i["today"], i["reps"], i["lapses"])
            self.assertEqual(out, c["out"], msg=str(i))

    def test_box_from_interval(self):
        for c in load("boxes.json")["box_from_interval"]:
            self.assertEqual(bc.box_from_interval(c["interval"]), c["box"])

    def test_pull_skill(self):
        p = load("boxes.json")["pull_skill"]
        cards = [dict(c) for c in p["before"]]
        changed = bc.pull_skill_cards(cards, {int(k): v for k, v in p["card_skill"].items()}, p["missed_skill"],
                                      p["today"])
        self.assertEqual(changed, p["changed"])
        self.assertEqual(cards, p["after"])


class PackTest(unittest.TestCase):
    def test_pack(self):
        v = load("card_pack.json")
        self.assertEqual(bc.pack_cards(v["cards"]), v["base64"])
        self.assertEqual(bc.unpack_cards(v["base64"]), v["decoded"])
        self.assertEqual(bc.pack_cards([]), v["empty_base64"])
        self.assertEqual(bc.unpack_cards(v["empty_base64"]), [])
        # decode -> encode gives the same text (stable round trip)
        self.assertEqual(bc.pack_cards(bc.unpack_cards(v["base64"])), v["base64"])
        self.assertLessEqual(v["raw_bytes"] / len(v["cards"]), 16)

    def test_rejects(self):
        with self.assertRaises(ValueError):
            bc.unpack_cards("Ag==")  # version 2
        with self.assertRaises(ValueError):
            bc.pack_cards([{"id": 1, "s": 1, "d": 5, "due": 1, "last": 1, "reps": 1, "lapses": 0}] * 2)


class SkillStateTest(unittest.TestCase):
    def test_encode_decode(self):
        v = load("skill_state.json")
        skills = {k: tuple(x) for k, x in v["in"]["skills"].items()}
        enc = bc.encode_skill_state(skills, v["in"]["extra"])
        self.assertEqual(enc, v["encoded"])
        dec, extra = bc.decode_skill_state(v["encoded"])
        self.assertEqual(extra, v["in"]["extra"])
        for k, (t, n, last) in dec.items():
            self.assertEqual([t, n, last], v["encoded"]["s"][k])
        with self.assertRaises(ValueError):
            bc.decode_skill_state({"v": 2, "s": {}})


if __name__ == "__main__":
    unittest.main()
