"""Stage 4 nightly job: shadow changes nothing, shadow -> live rules, limits over 60 nights, automatic undo,
no ids in the outputs, dry-run writes nothing, secrets missing = nothing done, 500 per write call.

Run: python -m unittest discover -s tools/brain -p "test_*.py"
"""

import contextlib
import io
import json
import os
import re
import sys
import tempfile
import unittest
import uuid
from collections import defaultdict

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import brain_core as bc  # noqa: E402
from nightly import fake as fk  # noqa: E402
from nightly import models as md  # noqa: E402
from nightly import run as runner  # noqa: E402
from nightly import digest as dg  # noqa: E402
from nightly.io_live import IoError, LiveIO, anon_id, read_events  # noqa: E402
from nightly.night import MODELS, NightLoop, run_night  # noqa: E402

AUTO = {m: "auto" for m in MODELS}
FAST = md.Rules(calib_min_first=12, fsrs_min_reviews=200, dropout_min_students=20, fsrs_passes=1, bandit_draws=500)
UUID_RE = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")


def day_iso(d):
    return fk.datetime(2024, 1, 1).date().fromordinal(bc.DAY_EPOCH.toordinal() + d).isoformat()


def strip_model_fields(hints):
    return {a: {k: v for k, v in h.items() if k not in ("gentle", "w")} for a, h in hints.items()}


class Shadow(unittest.TestCase):
    def test_shadow_changes_nothing(self):
        inp = fk.fake_inputs(seed=2, students=30, reviewers=2, reviews_per_day=12)
        shadow = run_night(dict(inp, switches=None), FAST)
        off = run_night(dict(inp, switches={m: "off" for m in MODELS}), FAST)
        s = shadow["summary"]["models"]
        self.assertTrue(all(s[m]["state"] == "shadow" for m in MODELS))
        self.assertTrue(any(s[m]["beat"] for m in MODELS), "at least one model computed a better score")
        self.assertEqual(shadow["params"], {})
        self.assertEqual(shadow["calib"], {})
        self.assertEqual(shadow["hints"], off["hints"])  # same as with every model OFF
        self.assertTrue(all("w" not in h and "gentle" not in h for h in shadow["hints"].values()))
        self.assertEqual(set(shadow["settings"]["models"].values()), {"shadow"})

    def test_live_needs_auto_and_7_nights(self):
        world = fk.FakeWorld(seed=4, students=30, quitters=0.0)
        loops = {"shadow": NightLoop(FAST, {"calibration": "shadow", "bandit": "shadow"}),
                 "auto": NightLoop(FAST, {"calibration": "auto", "bandit": "auto"})}
        warm_events, warm_notif = [], []
        for d in range(world.start_day, world.start_day + 25):
            warm_events += world.day_events(d)
            warm_notif += world.notif_rows(d)
        states = defaultdict(list)
        for k, (night, evs, rows) in enumerate(fk.nights(world, world.start_day + 25, 10)):
            for name, loop in loops.items():
                out = loop.night(night, (warm_events if k == 0 else []) + evs, notif=(warm_notif if k == 0 else []) + rows)
                states[name].append((out["summary"]["models"]["bandit"]["state"],
                                     out["summary"]["models"]["bandit"]["streak"]))
        self.assertTrue(all(st == "shadow" for st, _ in states["shadow"]))
        self.assertGreaterEqual(max(n for _, n in states["shadow"]), 7)
        first_live = next(i for i, (st, _) in enumerate(states["auto"]) if st == "live")
        self.assertEqual(states["auto"][first_live][1], 7)  # exactly after 7 winning nights in a row
        self.assertTrue(all(st == "shadow" for st, _ in states["auto"][:first_live]))


class SixtyNights(unittest.TestCase):
    def test_limits_never_exceeded_over_60_nights(self):
        # 45 students: an item moves only with >= 30 unhinted first answers (advisor 20 Dec)
        world = fk.FakeWorld(seed=11, students=45, reviewers=2, reviews_per_day=10, quitters=0.2)
        world.fsrs = bc.Fsrs([0.6, 1.2931, 4.0] + list(bc.FSRS6_DEFAULT_W[3:]))
        loop = NightLoop(FAST, AUTO)
        prev_b, prev_w, prev_bw, gentle_run, worst_gentle = {}, {}, {}, defaultdict(int), 0
        live_seen = set()
        for night, evs, rows in fk.nights(world, world.start_day + 1, 60):
            cards = {a: world.cards_for(a) for a in world.students}
            out = loop.night(night, evs, cards=cards, notif=rows)
            for m in MODELS:
                if out["summary"]["models"][m]["state"] == "live":
                    live_seen.add(m)
            # calibration: <= 0.15 per night, <= 1.0 from the content value
            for mod, f in loop.calib.items():
                for it, row in f["items"].items():
                    old = prev_b.get((mod, it), row["b0"])
                    self.assertLessEqual(abs(row["b"] - old), 0.15 + 1e-6)
                    self.assertLessEqual(abs(row["b"] - row["b0"]), 1.0 + 1e-6)
                    prev_b[(mod, it)] = row["b"]
            # FSRS: <= 10 % per night, inside the bounds
            for a, p in loop.params.items():
                w = p.get("w")
                if w:
                    old = prev_w.get(a, list(bc.FSRS6_DEFAULT_W))
                    for i, (v, o) in enumerate(zip(w, old)):
                        lo, hi = md.FSRS_BOUNDS[i]
                        self.assertTrue(lo <= v <= hi)
                        self.assertLessEqual(abs(v - o), 0.10 * max(abs(o), 0.01) + 1e-6)
                    prev_w[a] = w
                gentle_run[a] = gentle_run[a] + 1 if p.get("gentle") else 0
                worst_gentle = max(worst_gentle, gentle_run[a])
            # bandit: <= 10 points per night, every variant >= 10 %, sums to 1
            for kind, ws in (out["summary"].get("bandit") or {}).items():
                self.assertAlmostEqual(sum(ws.values()), 1.0, places=2)
                for v, x in ws.items():
                    self.assertGreaterEqual(x, 0.10 - 1e-6)
                    self.assertLessEqual(abs(x - prev_bw.get((kind, v), 1.0 / len(ws))), 0.10 + 1e-3)
                    prev_bw[(kind, v)] = x
            for h in out["hints"].values():
                self.assertLessEqual(len(json.dumps(h, separators=(",", ":"))), 1000)
            self.assertLessEqual(len(json.dumps(out["summary"], separators=(",", ":"))), 16000)
        self.assertLessEqual(worst_gentle, 7)
        self.assertIn("calibration", live_seen)
        self.assertIn("bandit", live_seen)
        self.assertTrue(prev_b, "calibration moved some items")
        # advisor 20 Dec: the live b converges (closer to the fake world's true b than the content b), never drifts
        rows = [(row["b"], row["b0"], world.items[(int(m), k)][1]) for m, f in loop.calib.items()
                for k, row in f["items"].items()]
        err0 = sum(abs(b0 - t) for _b, b0, t in rows) / len(rows)
        err = sum(abs(b - t) for b, _b0, t in rows) / len(rows)
        self.assertLess(err, err0 - 0.05)
        self.assertTrue(prev_bw, "the bandit moved weights")


class AutomaticUndo(unittest.TestCase):
    def setUp(self):
        self.world = fk.FakeWorld(seed=6, students=45, quitters=0.0)  # paired undo: >= 30 students in both windows
        self.night_day = self.world.start_day + 30
        self.events = []
        for d in range(self.world.start_day, self.night_day):
            self.events += self.world.day_events(d, bad=d >= self.night_day - 3)
        self.anons = sorted(self.world.students)
        live = {"state": "live", "switch": "auto", "streak": 9, "live_since": day_iso(self.night_day - 2)}
        old_live = dict(live, live_since=day_iso(self.night_day - 20))
        self.prev = {"v": 1, "models": {"calibration": live, "fsrs": live, "bandit": live, "dropout": old_live},
                     "calib_modules": [3013], "bandit": {"study": {"study_a_1": 0.2, "study_b_1": 0.6, "study_c_1": 0.2}}}
        self.calib = {3013: {"v": 1, "module": 3013, "items": {"q3013_0": {"b": -0.4, "b0": -1.0, "n": 40}}}}
        w = [round(x * 1.05, 6) for x in bc.FSRS6_DEFAULT_W]
        self.students = [{"anon": a, "params": {"v": 1, "w": w, "gentle": True, "gs": self.night_day - 2},
                          "cards": []} for a in self.anons]

    def night(self, switches, prev=None):
        return run_night({"night": day_iso(self.night_day), "events": self.events, "students": self.students,
                          "notif": [], "switches": switches, "prev": prev or self.prev, "calib_prev": self.calib})

    def test_bad_night_undoes_recent_models_and_restores_values(self):
        out = self.night(AUTO)
        s = out["summary"]
        self.assertTrue(s["undo"]["fired"])
        self.assertEqual(s["undo"]["why"], "success")
        self.assertEqual(sorted(s["undo"]["models"]), ["bandit", "calibration", "fsrs"])
        self.assertEqual(s["models"]["dropout"]["state"], "live")  # live for 20 nights: not undone
        self.assertEqual(out["calib"][3013]["items"], {})           # content b back
        self.assertNotIn("bandit", s)                               # rules_v1 variant choice back
        for a in self.anons:
            self.assertNotIn("w", out["params"][a])                 # default FSRS back
            self.assertNotIn("w", out["hints"][a])
        self.assertEqual(set(out["settings"]["models"].values()), {"undone", "live"})
        # next night, switch still auto: stays undone (no going live by itself)
        nxt = run_night({"night": day_iso(self.night_day + 1), "events": self.events, "students": self.students,
                         "notif": [], "switches": AUTO, "prev": s, "calib_prev": out["calib"]})
        self.assertEqual(nxt["summary"]["models"]["calibration"]["state"], "undone")
        # the advisor sets it back to shadow: shadow again (and must win 7 nights again)
        back = run_night({"night": day_iso(self.night_day + 1), "events": self.events, "students": self.students,
                          "notif": [], "switches": dict(AUTO, calibration="shadow"), "prev": s,
                          "calib_prev": out["calib"]})
        self.assertEqual(back["summary"]["models"]["calibration"]["state"], "shadow")
        self.assertEqual(back["summary"]["models"]["calibration"]["streak"] <= 1, True)

    def test_switch_back_to_shadow_reverts_a_live_model(self):
        good = [e for e in self.events if fk.datetime.fromisoformat(e["at"][:10]).date().isoformat()
                < day_iso(self.night_day - 4)]
        out = run_night({"night": day_iso(self.night_day), "events": good, "students": self.students, "notif": [],
                         "switches": dict(AUTO, fsrs="shadow"), "prev": self.prev, "calib_prev": self.calib})
        self.assertEqual(out["summary"]["models"]["fsrs"]["state"], "shadow")
        self.assertIn("fsrs", out["summary"]["reverted"])
        self.assertTrue(all("w" not in p for p in out["params"].values()))


class Hints(unittest.TestCase):
    def test_due_count_from_packed_cards(self):
        from nightly.night import due_count
        cards = [{"id": 1, "s": 2.0, "d": 5.0, "due": 1100, "last": 1095, "reps": 2, "lapses": 0},
                 {"id": 2, "s": 2.0, "d": 5.0, "due": 1101, "last": 1095, "reps": 2, "lapses": 0},
                 {"id": 3, "s": 2.0, "d": 5.0, "due": 1099, "last": 1095, "reps": 2, "lapses": 0}]
        packed = [{"m": 3013, "mem": bc.pack_cards(cards)}, {"m": 3014, "mem": "not base64!"}]
        self.assertEqual(due_count(packed, 1100), 2)


class Privacy(unittest.TestCase):
    def test_outputs_contain_no_ids(self):
        inp = fk.fake_inputs(seed=3, students=30)
        prev = {"models": {"calibration": {"state": "live", "switch": "auto", "streak": 8,
                                           "live_since": inp["night"]}}, "calib_modules": [3013]}
        calib = {3013: {"v": 1, "module": 3013, "items": {"q3013_0": {"b": -0.9, "b0": -1.0, "n": 40}}}}
        out = run_night(dict(inp, switches={"calibration": "auto"}, prev=prev, calib_prev=calib), FAST)
        self.assertTrue(out["calib"], "calibration wrote files")
        public = json.dumps([out["summary"], out["settings"], out["calib"]])
        for s in inp["students"]:
            self.assertNotIn(s["anon"], public)
        self.assertIsNone(UUID_RE.search(public))
        self.assertIsNone(re.search(r"[0-9a-f]{32}", public))


# ---------------------------------------------------------------------------- run.py with fake Supabase / R2

class FakeSupa:
    def __init__(self, uids, page=100):
        self.uids, self.page, self.calls = sorted(uids), page, defaultdict(list)

    def rpc(self, fn, body):
        self.calls[fn].append(body)
        if fn == "brain_nightly_config":
            return {"ok": True, "mode": "testers", "stage4_models": None, "last_run": None, "notif": [],
                    "hints_table": True}
        if fn == "brain_nightly_students_page":
            after = body["p_after"]
            rest = [u for u in self.uids if after is None or u > after][: body["p_limit"]]
            return {"ok": True, "rows": [{"u": u, "p": None, "c": []} for u in rest],
                    "next_after": rest[-1] if len(rest) == body["p_limit"] else None}
        if fn == "brain_nightly_write":
            return {"ok": True, "written": len(body["p_items"]), "skipped": 0}
        if fn == "brain_nightly_log":
            return {"ok": True, "id": 1}
        if fn == "brain_nightly_notif":   # SQL 175 not run in these tests: the job falls back to the config's notif
            raise IoError("Supabase brain_nightly_notif: HTTP 404")
        raise AssertionError(fn)


class FakeR2:
    def __init__(self, files, put_fails=False):
        self.files, self.put_fails = files, put_fails
        self.gets, self.puts = [], []

    def list(self, prefix):
        return sorted(k for k in self.files if k.startswith(prefix))

    def get(self, key):
        self.gets.append(key)
        return self.files[key]

    def get_opt(self, key):
        self.gets.append(key)
        return self.files.get(key)

    def put(self, key, data):
        if self.put_fails:
            raise IoError("R2 put: HTTP 403")
        self.puts.append(key)
        self.files[key] = data


def fake_io(n_students=1200, key="k-test"):
    uids = [str(uuid.UUID(int=i + 1)) for i in range(n_students)]
    world = fk.FakeWorld(seed=9, students=40, quitters=0.0)
    to_anon = dict(zip(sorted(world.students), [anon_id(key, u) for u in uids]))
    files = defaultdict(list)
    for d in range(world.start_day, world.start_day + 10):
        for e in world.day_events(d):
            e["anon"] = to_anon[e["anon"]]
            files[f"brain/events/{day_iso(d)}/{e['anon']}/1-{d}.ndjson"].append(e)
    obj = LiveIO.__new__(LiveIO)
    obj.sb = FakeSupa(uids)
    obj.r2 = FakeR2({k: "\n".join(json.dumps(x) for x in v).encode() for k, v in files.items()})
    obj.id_key, obj.cdn, obj._uid, obj.counts = key, "http://invalid.test", {}, {}
    return obj, uids, day_iso(world.start_day + 10)


ENV = {k: f"secret-value-{i}" for i, k in enumerate(runner.SECRETS)}


class Runner(unittest.TestCase):
    def run_main(self, argv, env, io_obj=None):
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            code = runner.main(argv, env, io_factory=lambda _env: io_obj)
        return code, buf.getvalue()

    def test_missing_secrets_does_nothing(self):
        env = dict(ENV, BRAIN_ID_KEY="")
        code, text = self.run_main([], env, None)
        self.assertEqual(code, 0)
        self.assertIn("Missing GitHub secrets: BRAIN_ID_KEY", text)
        self.assertNotIn("secret-value", text)

    def test_dry_run_writes_nothing(self):
        obj, uids, night = fake_io(300)
        with tempfile.TemporaryDirectory() as tmp:
            out_dir = os.path.join(tmp, "o")
            code, text = self.run_main(["--dry-run", "--night", night, "--out", out_dir, "--window-days", "12"], ENV, obj)
            self.assertEqual(code, 0)
            self.assertFalse(os.path.exists(out_dir))
        self.assertEqual(obj.sb.calls["brain_nightly_write"], [])
        self.assertEqual(obj.sb.calls["brain_nightly_log"], [])
        self.assertIn("DRY RUN", text)
        self.assert_no_ids(text, uids, obj)

    def test_real_run_batches_500_and_logs_counts_only(self):
        obj, uids, night = fake_io(1200)
        with tempfile.TemporaryDirectory() as tmp:
            code, text = self.run_main(["--night", night, "--out", tmp, "--window-days", "12"], ENV, obj)
            self.assertEqual(code, 0)
            self.assertTrue(os.path.exists(os.path.join(tmp, "v2", "brain", "settings.json")))
        sizes = [len(c["p_items"]) for c in obj.sb.calls["brain_nightly_write"]]
        self.assertEqual(sizes, [500, 500, 200])  # 1200 hints, no params (all shadow)
        self.assertEqual(len(obj.sb.calls["brain_nightly_log"]), 1)
        self.assertEqual(len(obj.sb.calls["brain_nightly_students_page"]), 13)
        self.assertIn("40 active", text)
        self.assert_no_ids(text, uids, obj)

    def assert_no_ids(self, text, uids, obj):
        self.assertNotIn("secret-value", text)
        self.assertIsNone(UUID_RE.search(text))
        self.assertIsNone(re.search(r"[0-9a-f]{32}", text))

    def test_fake_mode_runs_offline(self):
        with tempfile.TemporaryDirectory() as tmp:
            code, text = self.run_main(["--fake", "--dry-run", "--out", tmp], {}, None)
            self.assertEqual(code, 0)
            self.assertEqual(os.listdir(tmp), [])
        self.assertIn("Brain night", text)

    def test_dry_run_writes_no_digest(self):
        obj, uids, night = fake_io(100)
        self.run_main(["--dry-run", "--night", night, "--window-days", "12"], ENV, obj)
        self.assertEqual(obj.r2.puts, [])


class Digest(unittest.TestCase):
    """Advisor 19 Dec: read only the new day + small daily files, never 60 days of raw uploads every night."""

    def test_round_trip_keeps_what_the_models_read(self):
        obj, _, night = fake_io(50)
        raw = [json.loads(l) | {"anon": k.split("/")[3]} for k, v in obj.r2.files.items() for l in v.decode().splitlines()]
        norm = [md.normalise(x) for x in raw]
        norm = [e for e in norm if e is not None]
        data = dg.encode("2027-01-10", norm, 7)
        back, files = dg.decode(data, "2027-01-10")
        self.assertEqual(files, 7)
        strip = lambda e: {k: v for k, v in e.items() if k not in ("_n", "source")}  # noqa: E731
        self.assertEqual([strip(e) for e in back], [strip(e) for e in norm])
        self.assertIsNone(dg.decode(data, "2027-01-11"))   # another day
        self.assertIsNone(dg.decode(b"broken", "2027-01-10"))
        self.assertLess(len(data), sum(len(v) for v in obj.r2.files.values()) / 3)
        self.assertIsNone(UUID_RE.search(json.dumps(back)))

    def test_second_night_reads_digests_only_and_gives_the_same_result(self):
        obj, _, night = fake_io(50)
        ev1, c1 = read_events(obj.r2, night, 12, write_digests=True)
        self.assertEqual(c1["digests_read"], 0)
        self.assertEqual(c1["digests_built"], 10)            # 10 days with uploads, 2 empty days
        raw_gets = len(obj.r2.gets)
        obj.r2.gets.clear()
        ev2, c2 = read_events(obj.r2, night, 12, write_digests=True)
        self.assertEqual(c2["digests_read"], 10)
        self.assertEqual(c2["digests_built"], 0)
        self.assertEqual(len(obj.r2.gets), 12)               # one read per day, no raw file read
        self.assertLess(len(obj.r2.gets), raw_gets)
        self.assertEqual((c2["files"], c2["lines"]), (c1["files"], c1["lines"]))
        base = {"night": night, "students": [], "notif": [], "switches": AUTO, "prev": None, "calib_prev": {}}
        o1 = run_night(dict(base, events=ev1), FAST)
        o2 = run_night(dict(base, events=ev2), FAST)
        self.assertEqual(o1["summary"], o2["summary"])

    def test_raw_events_and_digest_events_give_the_same_night(self):
        obj, _, night = fake_io(50)
        raw = [json.loads(l) | {"anon": k.split("/")[3]} for k, v in obj.r2.files.items() for l in v.decode().splitlines()]
        ev, _ = read_events(obj.r2, night, 12, write_digests=False)
        base = {"night": night, "students": [], "notif": [], "switches": AUTO, "prev": None, "calib_prev": {}}
        self.assertEqual(run_night(dict(base, events=raw), FAST)["summary"],
                         run_night(dict(base, events=ev), FAST)["summary"])

    def test_read_only_key_still_works(self):
        obj, _, night = fake_io(50)
        obj.r2.put_fails = True
        ev, c = read_events(obj.r2, night, 12, write_digests=True)
        self.assertEqual(c["digests_built"], 0)
        self.assertEqual(c["digest_write_errors"], 10)
        self.assertGreater(len(ev), 0)


if __name__ == "__main__":
    unittest.main()
