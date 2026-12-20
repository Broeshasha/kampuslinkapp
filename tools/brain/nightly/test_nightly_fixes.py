"""Stage 4 fixes after the simulator (advisor 19 Dec): calibration without hinted first answers, paired undo with
>= 30 students, hint m = first minute - 20, bandit per kind + form, NightLoop accepts digest events, io_live fills
notif from SQL 175.

Run: python -m unittest discover -s tools/brain -p "test_*.py"
"""

import json
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import brain_core as bc  # noqa: E402
from nightly import digest as dg  # noqa: E402
from nightly import models as md  # noqa: E402
from nightly.fake import iso_at  # noqa: E402
from nightly.io_live import IoError, LiveIO  # noqa: E402
from nightly.night import MODELS, NightLoop, run_night  # noqa: E402


def raw(anon, item, ok, day, kind="answer", minute=1200, hint=False, module=3013, diff=2):
    return {"anon": anon, "kind": kind, "item": item, "module_id": module, "difficulty": diff, "time_ms": 9000,
            "correct": ok, "hint_used": hint, "source": "plan", "at": iso_at(day, minute), "tz": 60}


def ev(*a, **k):
    return md.normalise(raw(*a, **k))


def anon(k):
    return f"{k:032x}"


def iso(day):
    return bc.DAY_EPOCH.fromordinal(bc.DAY_EPOCH.toordinal() + day).isoformat()


class CalibrationNoHint(unittest.TestCase):
    def test_hinted_first_answer_is_dropped_not_wrong(self):
        evs = [ev(anon(1), "q1", True, 1080, hint=True), ev(anon(1), "q1", True, 1081),   # first was hinted
               ev(anon(2), "q1", False, 1080), ev(anon(3), "q1", True, 1080)]
        fa = md.first_answers(evs)
        self.assertEqual([(a, y) for a, y, _b, _t in fa[(3013, "q1")]], [(anon(2), 0), (anon(3), 1)])

    def test_often_hinted_item_does_not_look_harder(self):
        # q1: every student right; half of them saw the hint first. Old rule: y = 0 for those -> b goes up.
        evs = [ev(anon(k), "q1", True, 1080, hint=k % 2 == 0) for k in range(60)]
        evs += [ev(anon(k), "q2", k % 2 == 0, 1080) for k in range(60)]   # an anchor item at 50 %
        cal = md.calibration(evs, {}, md.Rules(calib_min_first=20))
        self.assertLess(cal["target"][(3013, "q1")], 0.0)       # easier than its content b0 = 0, never harder
        self.assertEqual(cal["eligible"], 2)


class PairedUndo(unittest.TestCase):
    def _week(self, n, bad=False, mix=False):
        """n students x 21 days, 10 answers a day. mix=True: the strong half stops on the last 3 days (a change of
        WHO studies, not of quality). bad=True: everyone is worse on the last 3 days."""
        out = []
        for d in range(1090, 1111):
            for k in range(n):
                strong = k < n // 2
                if mix and strong and d >= 1108:
                    continue
                rate = 9 if strong else 5
                if bad and d >= 1108:
                    rate -= 3
                for j in range(10):
                    out.append(ev(anon(k), f"q{d}_{j}", j < rate, d))
        return out

    def test_change_of_who_studies_is_not_a_drop(self):
        m = md.safety_metrics(self._week(40, mix=True), 1110)
        self.assertEqual(m["students"][0], 20)
        self.assertLess(abs(m["success_14d"] - m["success_3d"]), 0.01)
        # the first (unpaired) version saw 50 % vs 70 % here and would have undone the models
        self.assertIsNone(md.undo_reason(m, md.Rules(undo_min_students=10)))

    def test_real_drop_fires_with_30_students(self):
        m = md.safety_metrics(self._week(40, bad=True), 1110)
        self.assertEqual(m["students"][0], 40)
        self.assertEqual(md.undo_check(m), "ok")
        self.assertEqual(md.undo_reason(m), "success")

    def test_fewer_than_30_students_no_decision(self):
        m = md.safety_metrics(self._week(20, bad=True), 1110)
        self.assertEqual(m["students"][0], 20)
        self.assertEqual(md.undo_check(m), "too_few_students")
        self.assertIsNone(md.undo_reason(m))

    def test_same_weekdays_only(self):
        # a student who studies only on Fridays in the old window and only on Sundays now: no pair -> not counted
        evs = [ev(anon(1), "a", True, 1091), ev(anon(1), "b", False, 1110)]
        self.assertEqual(md.safety_metrics(evs, 1110)["students"][0], 0)

    def test_run_row_logs_why_no_decision(self):
        out = run_night({"night": iso(1111), "events": [raw(anon(k), f"q{d}_{j}", True, d) for k in range(5)
                                                        for d in range(1100, 1111) for j in range(12)],
                         "students": [], "notif": [], "switches": None, "prev": None})
        self.assertEqual(out["summary"]["undo"]["check"], "too_few_students")


class HintMinute(unittest.TestCase):
    def test_m_is_median_first_minute_minus_20_and_clamped(self):
        evs = []
        for i, d in enumerate(range(1100, 1110)):
            start = 1200 + (i % 3) * 10          # starts 20:00 / 20:10 / 20:20 -> median 20:10
            evs += [raw(anon(1), f"q{d}_{j}", True, d, minute=start + 3 * j) for j in range(8)]
            evs += [raw(anon(2), f"p{d}", True, d, minute=430)]   # 07:10 -> 06:50 -> clamped to 07:00
            evs += [raw(anon(3), f"r{d}", True, d, minute=1335)]  # 22:15 -> 21:55 -> clamped to 21:44
        out = run_night({"night": iso(1110), "events": evs,
                         "students": [{"anon": anon(k), "params": None, "cards": []} for k in (1, 2, 3)],
                         "notif": [], "switches": None, "prev": None})
        self.assertEqual(out["hints"][anon(1)]["m"], 1210 - 20)
        self.assertEqual(out["hints"][anon(2)]["m"], 420)
        self.assertEqual(out["hints"][anon(3)]["m"], 1304)


class BanditGroups(unittest.TestCase):
    def test_group_per_kind_and_form(self):
        self.assertEqual(md.bandit_group("study", "streak", "study.streak.02"), "study.streak")
        self.assertEqual(md.bandit_group("study", None, "study.daily5.01"), "study.daily5")
        self.assertEqual(md.bandit_group("study", None, "study_a_1"), "study")      # old / fake rows keep their kind

    def test_rare_form_no_longer_blocks_the_others(self):
        rows = []
        for d in range(1080, 1110):
            for v in ("study.streak.01", "study.streak.02", "study.streak.03"):
                rows.append({"day": d, "kind": "study", "variant": v, "sent": 20, "opened": 5})
            if d == 1085:
                rows.append({"day": d, "kind": "study", "form": "fresh_start", "variant": "study.fresh_start.01",
                             "sent": 1, "opened": 0})
        res = md.bandit(rows, {}, 1110)
        self.assertEqual(sorted(res["kinds"]), ["study.streak"])
        self.assertEqual(sorted(res["kinds"]["study.streak"]["apply"]),
                         ["study.streak.01", "study.streak.02", "study.streak.03"])


class CalibrationGate(unittest.TestCase):
    """Advisor 20 Dec: >= 30 unhinted first answers to move, a step that shrinks with the standard error, and a
    hard converge block."""

    def _hard_item(self, n, item="q1"):
        # every student misses q1 (content b0 = 0 for difficulty 2); q2 is an anchor at 50 %
        out = [ev(anon(k), item, False, 1080) for k in range(n)]
        out += [ev(anon(k), "q2", k % 2 == 0, 1080) for k in range(n)]
        return out

    def test_item_needs_30_unhinted_first_answers_to_move(self):
        r = md.Rules(calib_min_first=8)
        few = md.calibration(self._hard_item(20), {}, r)
        self.assertEqual(few["movable"], 0)
        self.assertEqual(few["apply"][(3013, "q1")][0], 0.0)          # scored, but never moved
        many = md.calibration(self._hard_item(40), {}, r)
        self.assertEqual(many["movable"], 2)
        self.assertGreater(many["apply"][(3013, "q1")][0], 0.0)

    def test_hinted_answers_do_not_count_for_the_30(self):
        evs = self._hard_item(25) + [ev(anon(100 + k), "q1", True, 1080, hint=True) for k in range(20)]
        self.assertEqual(md.calibration(evs, {}, md.Rules(calib_min_first=8))["movable"], 0)

    def test_step_formula(self):
        self.assertEqual(md.calib_step(0.10, 0.2, 0.15), 0.0)               # inside one SE: no move
        self.assertAlmostEqual(md.calib_step(0.30, 0.2, 0.15), 0.10)        # only the part beyond one SE
        self.assertAlmostEqual(md.calib_step(-0.30, 0.1, 0.15), -0.15)      # never more than 0.15
        self.assertAlmostEqual(md.calib_step(-0.12, 0.05, 0.15), -0.07)

    def test_converge_test_needs_held_out_data_and_a_margin(self):
        c = md.calibration(self._hard_item(20), {}, md.Rules(calib_min_first=8))
        self.assertFalse(c["converge"])
        self.assertIn(c["converge_why"], ("too_few_held_out", "no_item_with_30"))

    def _night(self, prev_cal, n=12):
        evs = [raw(anon(k), f"q{j}", (k + j) % 2 == 0, 1100) for k in range(n) for j in range(10)]
        prev = {"models": {"calibration": prev_cal}}
        return run_night({"night": iso(1101), "events": evs, "students": [], "notif": [],
                          "switches": {m: "auto" for m in MODELS}, "prev": prev, "calib_prev": None},
                         md.Rules(calib_min_first=8))

    def test_never_live_without_converge_even_after_7_wins(self):
        out = self._night({"state": "shadow", "streak": 9})
        c = out["summary"]["models"]["calibration"]
        self.assertEqual(c["state"], "shadow")
        self.assertFalse(c["converge"])
        self.assertEqual(c["streak"], 0)

    def test_live_calibration_that_fails_the_test_goes_back_to_shadow(self):
        out = self._night({"state": "live", "streak": 12, "live_since": iso(1090)})
        c = out["summary"]["models"]["calibration"]
        self.assertEqual(c["state"], "shadow")
        self.assertIn("calibration", out["summary"]["reverted"])


class ResidualUndo(unittest.TestCase):
    """Advisor 20 Dec: the undo compares OBSERVED success with what the model PREDICTED for the same answers."""

    def _weeks(self, n, recent_diff=2, bad=False):
        out = []
        for d in range(1090, 1111):
            recent = d >= 1108
            diff = recent_diff if recent else 2
            for k in range(n):
                for j in range(10):
                    b = bc.b_from_difficulty(diff)
                    p = bc.p_success(0.5 * ((k % 5) - 2), b)
                    ok = ((j * 7 + k * 3 + d) % 10) < round(p * 10)
                    if bad and recent:
                        ok = ok and j % 2 == 0
                    out.append(ev(anon(k), f"q{d}_{j}", ok, d, diff=diff))
        return out

    def test_harder_content_is_not_a_drop(self):
        m = md.safety_metrics(self._weeks(40, recent_diff=3), 1110)
        self.assertGreater(m["success_14d"] - m["success_3d"], 0.05)   # observed success falls ...
        self.assertLess(abs(m["res_drop"][0]), 0.03)                   # ... exactly as predicted
        self.assertIsNone(md.undo_reason(m))

    def test_worse_than_predicted_is_a_drop(self):
        m = md.safety_metrics(self._weeks(40, bad=True), 1110)
        self.assertGreater(m["res_drop"][0], 0.03)
        self.assertEqual(md.undo_reason(m), "success")

    def test_more_hints_shown_is_not_a_drop(self):
        # 40 students: 80 % right without a hint, 40 % right with one; recently the hint is shown far more often
        out = []
        for d in range(1090, 1111):
            for k in range(40):
                for j in range(10):
                    hint = j < (7 if d >= 1108 else 2)
                    ok = ((j * 7 + k * 3 + d) % 10) < (4 if hint else 8)
                    out.append(ev(anon(k), f"q{d}_{j}", ok, d, hint=hint))
        m = md.safety_metrics(out, 1110)
        self.assertGreater(m["success_14d"] - m["success_3d"], 0.1)    # observed success falls a lot ...
        self.assertLess(abs(m["res_drop"][0]), 0.03)                   # ... as predicted per condition
        self.assertIsNone(md.undo_reason(m))

    def test_still_needs_30_students(self):
        m = md.safety_metrics(self._weeks(20, bad=True), 1110)
        self.assertIsNone(md.undo_reason(m))
        self.assertEqual(md.undo_check(m), "too_few_students")

    def test_review_prediction_uses_default_fsrs(self):
        evs = []
        for d in range(1090, 1111, 2):
            for k in range(3):
                evs.append(ev(anon(k), f"c{k}", True, d, kind="review"))
        preds = [x for x in md._predictions(evs, 1110) if x[1] == "review"]
        self.assertTrue(preds)
        self.assertTrue(all(0.0 < p < 1.0 and y == 1 for _a, _k, _d, y, p in preds))


class LoopDigest(unittest.TestCase):
    def test_nightloop_accepts_digest_events(self):
        days = range(1100, 1106)
        raws = {d: [raw(anon(k), f"q{k}_{d}", (k + d) % 3 > 0, d, minute=1100 + k) for k in range(12)] for d in days}
        a, b = NightLoop(), NightLoop()
        for d in days:
            norm = [md.normalise(e) for e in raws[d]]
            got, _files = dg.decode(dg.encode(iso(d), norm, 1), iso(d))
            out_a = a.night(iso(d + 1), raws[d])
            out_b = b.night(iso(d + 1), got)
            self.assertEqual(json.dumps(out_a, sort_keys=True, default=str),
                             json.dumps(out_b, sort_keys=True, default=str))
        self.assertEqual(len(b.events), sum(len(v) for v in raws.values()))


class _Supa:
    def __init__(self, notif):
        self.notif = notif

    def rpc(self, fn, body):
        if fn != "brain_nightly_notif":
            raise AssertionError(fn)
        if self.notif is None:
            raise IoError("Supabase brain_nightly_notif: HTTP 404")
        return {"ok": True, "v": 1, "rows": self.notif}


class IoNotif(unittest.TestCase):
    def test_reads_the_send_log_totals(self):
        obj = LiveIO.__new__(LiveIO)
        rows = [{"day": "2027-01-10", "kind": "study", "form": "streak", "variant": "study.streak.01", "sent": 7,
                 "opened": 2}]
        obj.sb = _Supa(rows)
        self.assertEqual(obj.notif({"notif": []}), (rows, "brain_nightly_notif"))

    def test_falls_back_before_sql_175(self):
        obj = LiveIO.__new__(LiveIO)
        obj.sb = _Supa(None)
        self.assertEqual(obj.notif({"notif": [{"x": 1}]}), ([{"x": 1}], "brain_nightly_config"))


if __name__ == "__main__":
    unittest.main()
