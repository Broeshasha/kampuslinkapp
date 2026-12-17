"""Stage 2 tests: replays tools/brain/vectors/{picker,planner,placement,daily5,day}.json and checks the spec's rules.

Run: python -m unittest discover -s tools/brain -p "test_*.py"
"""

import json
import os
import sys
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import brain_core as bc  # noqa: E402
import brain_plan as bp  # noqa: E402
import make_plan_vectors as mv  # noqa: E402

TOL = 1e-9


def load(name):
    with open(os.path.join(HERE, "vectors", name), encoding="utf-8") as f:
        return json.load(f)


def fx_from(v):
    fx = v["fixture"]
    return fx


class Basics(unittest.TestCase):
    def test_hash_rng(self):
        b = load("picker.json")["basics"]
        for c in b["hash31"]:
            self.assertEqual(bp.hash31(c["in"]), c["out"])
        for c in b["rng"]:
            r = bp.Rng(c["seed"])
            self.assertEqual([r.next_int() for _ in range(5)], c["ints"])

    def test_context_numbers(self):
        v = load("picker.json")
        ctx = mv.make_ctx(v["fixture"])
        b = v["basics"]
        self.assertAlmostEqual(ctx.prior, b["prior"], delta=1e-8)
        for s, w in b["bac_weight"].items():
            self.assertAlmostEqual(ctx.bac_w(s), w, delta=1e-8)
        self.assertEqual(ctx.ready_skills(), b["ready"])
        self.assertEqual(ctx.weak_skills(), b["weak"])
        self.assertEqual(ctx.due_cards(), b["due"])
        self.assertEqual(ctx.learn_skill(), b["learn_skill"])
        for i, p in b["question_p"].items():
            self.assertAlmostEqual(ctx.qp(ctx.items[i]), p, delta=1e-8)
        for c in b["speed_update"]:
            self.assertAlmostEqual(bp.speed_update(c["speed"], c["time_ms"], c["expected"]), c["out"], delta=1e-8)
        for c in b["explanation_for"]:
            self.assertEqual(bp.explanation_for(ctx.items[c["item"]], c["chosen"]), c["out"])


class PickerVectors(unittest.TestCase):
    def test_sessions(self):
        v = load("picker.json")
        for s in v["sessions"]:
            prm = dict(bp.PARAMS, **s.get("params", {}))
            ctx = mv.make_ctx(v["fixture"], params=prm, extra_cards=s.get("extra_cards"))
            out = mv.run_script(ctx, s["blocks"], s["finish_s"], s["answers"])
            exp = s["out"]
            self.assertEqual(len(out["steps"]), len(exp["steps"]), s["name"])
            for a, e in zip(out["steps"], exp["steps"]):
                for k in ("item", "kind", "skill", "group", "reason", "hint"):
                    self.assertEqual(a["pick"][k], e["pick"][k], (s["name"], k))
                if e["pick"]["p"] is not None:
                    self.assertAlmostEqual(a["pick"]["p"], e["pick"]["p"], delta=1e-8)
                self.assertAlmostEqual(a["elapsed"], e["elapsed"], delta=1e-6)
            self.assertEqual(out["ended"], exp["ended"])
            self.assertEqual(out["resting"], exp["resting"])
            for k, st in exp["states"].items():
                self.assertAlmostEqual(out["states"][k][0], st[0], delta=1e-8)
                self.assertEqual(out["states"][k][1], st[1])


    def test_again_next_session(self):
        """Advisor 17 Dec: a card graded Again never comes back in the same session, but first in the next one."""
        v = load("picker.json")
        a = v["again_next_session"]
        ctx = mv.make_ctx(v["fixture"])
        first = mv.run_script(ctx, a["blocks"], a["finish_s"], a["answers_first"])
        second = mv.run_script(ctx, a["blocks"], a["finish_s"], a["answers_second"])
        self.assertEqual([x["pick"]["item"] for x in first["steps"]], [x["pick"]["item"] for x in a["first"]["steps"]])
        self.assertEqual([x["pick"]["item"] for x in second["steps"]],
                         [x["pick"]["item"] for x in a["second"]["steps"]])
        missed = [x["pick"]["item"] for x in first["steps"] if x["result"].get("correct") is False]
        items1 = [x["pick"]["item"] for x in first["steps"]]
        self.assertTrue(missed)
        for m in missed:
            self.assertEqual(items1.count(m), 1)
            self.assertIn(m, [x["pick"]["item"] for x in second["steps"]])


class PickerRules(unittest.TestCase):
    def setUp(self):
        self.fx = load("picker.json")["fixture"]

    def run_session(self, answers, minutes=15, params=None):
        ctx = mv.make_ctx(self.fx, params=params)
        ses = bp.Session(ctx, [{"kind": "mixed", "budget_s": minutes * 60}], minutes * 60)
        picks, k = [], 0
        while True:
            pk = ses.next()
            if pk is None:
                break
            if pk["kind"] in ("question", "card"):
                ok = answers[k] if k < len(answers) else True
                k += 1
                ses.record(pk, correct=ok, time_ms=int(ctx.items[pk["item"]]["expected_time_s"] * 1000),
                           hint_used=pk["hint"], chosen="0")
                picks.append((pk, ok))
            else:
                ses.record(pk, time_ms=0)
                picks.append((pk, None))
        return ses, picks

    def test_never_same_item_twice(self):
        ses, picks = self.run_session([True, False] * 40, minutes=30)
        ids = [p["item"] for p, _ in picks if p["kind"] in ("question", "card")]
        self.assertEqual(len(ids), len(set(ids)))

    def test_never_third_hard_item(self):
        """After 2 misses in a row, the next item is a safe item or a ladder item (easier)."""
        ses, picks = self.run_session([False] * 12, minutes=20)
        answered = [(p, ok) for p, ok in picks if ok is not None]
        for i in range(2, len(answered)):
            if answered[i - 1][1] is False and answered[i - 2][1] is False:
                self.assertIn(answered[i][0]["group"], ("safe", "ladder"), answered[i][0])

    def test_ladder_ends_with_rest(self):
        ses, picks = self.run_session([False] * 30, minutes=30)
        reasons = [p["reason"] for p, _ in picks]
        self.assertIn("ladder: worked example", reasons)
        self.assertTrue(ses.ctx.resting)
        # a resting skill is never picked again today
        rest_at = {}
        for i, (p, _) in enumerate(picks):
            if p["kind"] == "worked_example":
                rest_at[p["skill"]] = i
        for s, i in rest_at.items():
            self.assertFalse([p for p, _ in picks[i + 1:] if p.get("skill") == s])

    def test_reasons_present(self):
        ses, picks = self.run_session([True, False, True] * 10)
        for p, _ in picks:
            self.assertTrue(p["reason"])
            self.assertIn("p", p)

    def test_floor(self):
        """No pick under the floor (as shown) except the easiest-available / safe / ladder fallbacks."""
        import math
        ses, picks = self.run_session([True] * 60, minutes=30)
        for p, _ in picks:
            if p["kind"] == "question" and p["group"] in ("ready", "weak", "learn"):
                shown = p["p"]
                if p["hint"]:
                    shown = 1 / (1 + math.exp(-(math.log(p["p"] / (1 - p["p"])) + bp.PARAMS["hint_b"])))
                self.assertGreaterEqual(shown, bp.PARAMS["floor_p"] - 1e-9, p)

    def test_finish_line(self):
        for minutes in (2, 5, 10):
            ses, _ = self.run_session([True] * 100, minutes=minutes)
            self.assertLessEqual(ses.elapsed, minutes * 60 + bp.PARAMS["grace_s"] + 1e-9)

    def test_hint_first_meter(self):
        """A brain hint = item 1 easier, normal score (spec 9.9)."""
        ctx = mv.make_ctx(self.fx)
        ses = bp.Session(ctx, [{"kind": "mixed", "budget_s": 600}], 600)
        it = ctx.items["C/q2"]
        pk = bp._pick(it, "question", "weak", "test", ctx.qp(it), ctx, hint=True)
        th, n = ctx.states["C"][:2]
        ses.record(pk, correct=True, time_ms=20000, hint_used=True)
        exp, _ = bc.elo_update(th, n, bp.item_b(it) - 1.0, 1.0, 1.0)
        self.assertAlmostEqual(ctx.states["C"][0], exp, delta=TOL)


class PlannerVectors(unittest.TestCase):
    def test_plans(self):
        v = load("planner.json")
        for c in v["plans"]:
            kw = dict(c["in"])
            speed = kw.pop("speed")
            ctx = mv.make_ctx(v["fixture"], speed=speed, today=kw.pop("today", None),
                              extra_cards=kw.pop("extra_cards", None))
            out = bp.build_plan(ctx, **kw)
            self.assertEqual(json.loads(json.dumps(out)), c["out"], c["name"])

    def test_rules(self):
        v = load("planner.json")
        for c in v["plan_minutes"]:
            self.assertEqual(list(bp.plan_minutes(c["chosen"], c["history"])), [c["minutes"], c["short"]])
        for c in v["bac_line"]:
            self.assertEqual(bp.bac_line(c["today"], c["bac_day"], c["estimate"], c["hide"]), c["out"])
        for c in v["extra_allowed"]:
            self.assertEqual(bp.extra_allowed(c["extras_today"]), c["allowed"])
        for c in v["longer_offer"]:
            self.assertEqual(bp.longer_offer(c["today"], c["short"], c["last_offer_day"]), c["out"])
        for c in v["done_line"]:
            self.assertEqual(bp.done_line(c["answers"], c["struggling"], c["rested"]), c["out"])
        self.assertEqual(v["done_texts_en"], bp.DONE_TEXTS_EN)
        for c in v["review_share"]:
            self.assertEqual(bp.review_share(c["due"]), c["out"])
        for c in v["valve_open"]:
            self.assertEqual(bp.valve_open(c["history"]), c["out"])
        for c in v["bac_mode"]:
            self.assertEqual(bp.in_bac_mode(c["today"], c["bac_day"]), c["out"])

    def test_bac_mode_no_new_cards(self):
        """Bac mode (advisor 17 Dec, evening): no learn block, practice optional and past-paper, no week count."""
        v = load("planner.json")
        for c in v["plans"]:
            if c["out"].get("bac_mode"):
                self.assertNotIn("learn", [b["kind"] for b in c["out"]["blocks"]], c["name"])
                self.assertTrue(all(b.get("past_paper") for b in c["out"]["blocks"] if b["kind"] == "practice"))
                self.assertNotIn("weeks", c["out"]["bac"] or {})

    def test_done_texts_calm(self):
        """The bad-day line: no score, no number, no guilt (advisor 17 Dec)."""
        for key, text in bp.DONE_TEXTS_EN.items():
            low = text.lower()
            self.assertFalse(any(ch.isdigit() for ch in low), key)
            for bad in ("%", "only", "should", "failed", "wrong", "bad", "score", "behind", "lazy", "stop"):
                self.assertNotIn(bad, low.replace("stopping", ""), key)

    def test_longer_plan(self):
        fx = load("planner.json")["fixture"]
        hist = [{"done_s": 290, "quit": True}] * 3
        self.assertTrue(bp.build_plan(mv.make_ctx(fx), chosen_minutes=15, history=hist)["short"])
        long = bp.build_plan(mv.make_ctx(fx), chosen_minutes=15, history=hist, longer=True)
        self.assertFalse(long["short"])
        self.assertEqual(long["minutes"], 15)

    def test_plan_shape(self):
        fx = load("planner.json")["fixture"]
        for m in bp.MINUTE_CHOICES:
            ctx = mv.make_ctx(fx)
            plan = bp.build_plan(ctx, chosen_minutes=m, daily5=["A/q2", "B/q2", "C/q0", "E/q2", "F/q0"])
            self.assertEqual(plan["finish_s"], m * 60)
            total = sum(b["budget_s"] for b in plan["blocks"])
            self.assertLessEqual(total, m * 60 + 1e-6)
            rv = sum(b["budget_s"] for b in plan["blocks"] if b["kind"] == "review")
            self.assertLessEqual(rv, 0.40 * m * 60 + 1e-6)
            self.assertEqual(plan["bac"]["key"], "bac_weeks")
            self.assertTrue(plan["bac"]["estimate"])


class DayVectors(unittest.TestCase):
    """Spec 10.7: a day across the stream's subjects (advisor 17 Dec)."""

    def mods(self, v, speed=1.0, today=None, extra=False):
        pre = {"m1": "", "m2": "Y"}
        return [(m, mv.make_ctx(v["fixtures"][m], speed=speed, today=today,
                                extra_cards=mv.extra_due(pre[m]) if extra and m in pre else None), c)
                for m, c in v["coefs"]]

    def test_vectors(self):
        v = load("day.json")
        for k, exp in v["stream_modules"].items():
            self.assertEqual([list(x) for x in bp.stream_modules(v["bac_subjects"], k)], exp)
        for k, exp in v["placement_official"].items():
            self.assertEqual(bp.placement_allocate(bp.subject_coefs(v["bac_subjects"], k)), exp)
        for m, ctx, c in self.mods(v):
            self.assertAlmostEqual(bp.module_need(ctx, c), v["needs"][m], delta=1e-8)
        for c in v["focus"]:
            self.assertEqual(bp.choose_focus(self.mods(v), c["focus_s"], c["finish_s"], c.get("exclude", ())),
                             c["out"])
        for d in v["days"]:
            kw = dict(d["in"])
            speed = kw.pop("speed", 1.0)
            today = kw.pop("today", None)
            extra = kw.pop("extra_cards", False)
            if "daily5" in kw:
                kw["daily5"] = [tuple(x) for x in kw["daily5"]]
            out = bp.build_day_plan(self.mods(v, speed, today, extra), **kw)
            self.assertEqual(json.loads(json.dumps(out)), d["out"], d["name"])
            self.assertEqual(json.loads(json.dumps(bp.focus_credit(out))), d["focus_credit"], d["name"])
        for c in v["day_modules"]:
            self.assertEqual([list(x) for x in bp.day_modules(v["bac_subjects"], c["stream"], c["ids"])], c["out"])

    def test_shape(self):
        v = load("day.json")
        for m in bp.MINUTE_CHOICES:
            plan = bp.build_day_plan(self.mods(v), chosen_minutes=m)
            blocks = [b for s in plan["segments"] for b in s["blocks"]]
            self.assertLessEqual(sum(b["budget_s"] for b in blocks), m * 60 + 1e-6)
            self.assertLessEqual(sum(b["budget_s"] for b in blocks if b["kind"] == "review"), 0.4 * m * 60 + 1e-6)
            # 1 focus module; 2 when the plan is 30 minutes or more (advisor 17 Dec, evening)
            self.assertEqual(sum(1 for s in plan["segments"] if s.get("focus")), 2 if m >= 30 else 1)
            self.assertAlmostEqual(sum(bp.focus_credit(plan).values()), m * 60, delta=1e-6)

    def test_official_coefficients(self):
        """Placement only on subjects with coefficient >= 3, from app_config.bac_subjects (not from memory)."""
        v = load("day.json")
        self.assertEqual(v["placement_official"]["m"], {"math": 5, "phys": 5})   # svt (coef 2) starts from the prior
        self.assertEqual(sum(v["placement_official"]["se"].values()), 10)


class PlacementVectors(unittest.TestCase):
    def test_all(self):
        v = load("placement.json")
        for c in v["allocate"]:
            self.assertEqual(bp.placement_allocate([tuple(x) for x in c["coefs"]]), c["out"])
            self.assertEqual(sum(c["out"].values()), 10)
        for s in v["sequences"]:
            if s["name"] == "skip_after_one":
                continue
            pl = bp.Placement([("svt", 6), ("phy", 5), ("math", 5), ("ar", 3), ("fr", 2)], v["bank"])
            for a, e in zip(s["answers"], s["asked"]):
                q = pl.next()
                self.assertEqual(q["id"], e["id"])
                pl.record(q, a)
            self.assertEqual(pl.result(), s["result"])
            self.assertEqual(pl.done(), s["done"])
        for c in v["apply"]:
            st = {k: tuple(x) for k, x in c["in"].items()}
            bp.apply_placement(st, ["A", "B", "C", "D"], c["theta"], mv.TODAY, recheck=c["recheck"])
            for k, e in c["out"].items():
                self.assertAlmostEqual(st[k][0], e[0], delta=1e-8)
                self.assertEqual(st[k][1], e[1])
        for c in v["recheck"]:
            self.assertEqual(bp.recheck_allowed(tuple(c["last"]) if c["last"] else None, tuple(c["today"])),
                             c["allowed"])

    def test_adaptive(self):
        v = load("placement.json")
        right = next(s for s in v["sequences"] if s["name"] == "all_right")
        wrong = next(s for s in v["sequences"] if s["name"] == "all_wrong")
        self.assertEqual(len(right["asked"]), 10)
        self.assertTrue(all(r > 0 for r in right["result"].values()))
        self.assertTrue(all(r < 0 for r in wrong["result"].values()))
        self.assertTrue(all(abs(r) <= bp.PLACEMENT_RESULT_MAX for r in right["result"].values()))


class Daily5AndNotes(unittest.TestCase):
    def test_vectors(self):
        v = load("daily5.json")
        ctx = mv.make_ctx(v["fixture"])
        self.assertEqual(json.loads(json.dumps(ctx.daily5_fill())), v["fill"])
        for c in v["cases"]:
            items = {**ctx.items, **{x["id"]: x for x in c["extra_items"]}}
            cands = [items[i] for i in c["candidates"]]
            out = bp.daily5_select(cands, ctx.states, ctx.today, weak=ctx.weak_skills(),
                                   bac_w={s: ctx.bac_w(s) for s in "ABCDEF"}, prior=ctx.prior, **c["kw"])
            self.assertEqual(out, c["out"], c["name"])
            self.assertLessEqual(len(out), 5)
        for g in v["games"]:
            self.assertEqual(bp.order_game_pool([ctx.items[i] for i in g["pool"]], ctx.states, prior=ctx.prior),
                             g["out"])
        st = {k: tuple(x) for k, x in v["recap_states"].items()}
        for r in v["recaps"]:
            self.assertEqual(bp.recap_line(r["answers"], st, ["A", "B", "C", "D"]), r["out"])
        for n in v["notes"]:
            kw = dict(n["in"])
            kw["notes_log"] = [tuple(x) for x in kw.get("notes_log", [])]
            self.assertEqual(bp.pick_note(mv.TODAY, **kw), n["out"], n["name"])

    def test_note_texts_have_no_countdown(self):
        for key, text in bp.NOTE_TEXTS_EN.items():
            low = text.lower()
            words = set(low.replace(".", " ").replace(",", " ").split())
            self.assertNotIn("bac", words, key)
            for bad in ("days to", "weeks to", "days left", "behind", "other students", "lose", "%"):
                self.assertNotIn(bad, low, key)


if __name__ == "__main__":
    unittest.main()
