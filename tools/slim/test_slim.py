"""Tests of the autopilot with made-up data: a local Postgres as Supabase, a folder as the private bucket. Nothing touches the internet.
Run:  python -m unittest tools/slim/test_slim.py        (needs PostgreSQL + gpg; about 10 minutes on a slow laptop: it kills the job at every single step)"""
import json
import os
import shutil
import sys
import tempfile
import unittest
from datetime import datetime, timedelta, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import core  # noqa: E402
import demo_db  # noqa: E402
import pg  # noqa: E402
import rehearse as rh  # noqa: E402
import restore_local as rl  # noqa: E402
from core import bk, r2  # noqa: E402

SKILLS = {k.name: k for k in core.skills()}


class Killed(BaseException):
    """like kill -9: nothing of the program runs after it"""


class Base(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.pg = rl.Local(55447)
        cls.pg.__enter__()
        cls.box = core.Box("made-up-passphrase-for-tests-only")
        cls.home = tempfile.mkdtemp(prefix="klslim")
        demo_db.build(cls.pg)
        rh.switches(cls.pg.env, ["slim_raw", "slim_logs", "slim_brain"], True)
        cls.at = datetime.now(timezone.utc)
        bk.run(rh.reader(cls.pg.env), r2.Folder(os.path.join(cls.home, "0")), cls.box, pg.config(), cls.at, say=lambda *_: None)
        cls.first = rh.fingerprint(cls.pg.env)

    @classmethod
    def tearDownClass(cls):
        cls.box.close()
        cls.pg.__exit__()
        shutil.rmtree(cls.home, ignore_errors=True)

    def setUp(self):
        """each test gets its own copy of the database and of the bucket"""
        self.owner = {**self.pg.env, "PGDATABASE": "postgres"}
        rh.run_sql(self.owner, 'drop database if exists one;')
        rh.run_sql(self.owner, "create database one template restored;")
        self.env = {**self.pg.env, "PGDATABASE": "one"}
        rh.run_sql(self.env, "grant connect on database one to kl_backup;")
        shutil.rmtree(os.path.join(self.home, "1"), ignore_errors=True)
        shutil.copytree(os.path.join(self.home, "0"), os.path.join(self.home, "1"))
        self.store = r2.Folder(os.path.join(self.home, "1"))
        self.alerts, self.log, self.open = [], [], []

    def tearDown(self):
        for c in self.open:
            c.db.close()

    def q(self, sql):
        return rh.run_sql(self.env, sql)

    def ctx(self, **kw):
        c = core.Ctx(rh.reader(self.env), kw.pop("store", self.store), self.box, kw.pop("now", datetime.now(timezone.utc)), say=self.log.append, alert=self.alerts.append, **kw)
        self.open.append(c)
        return c

    def night(self, skills=("slim_raw",), ctx=None, **kw):
        c = ctx or self.ctx()
        try:
            return core.night(c, [SKILLS[k] for k in skills], **kw)
        finally:
            c.db.close()

    def undo(self, skill, unit):
        c = self.ctx()
        try:
            return core.undo(c, list(SKILLS.values()), skill, unit)
        finally:
            c.db.close()

    def state(self, unit=None):
        return dict(tuple(json.loads(x)) for x in self.q("select jsonb_build_array(unit, state) from public.kl_slim_steps;")) if unit is None else self.state().get(unit)

    def halted(self, skill="slim_raw"):
        return self.q(f"select halted from public.kl_slim_skills where skill = '{skill}';") == ["t"]

    def old_rows(self):
        return int(self.q("select count(*) from public.learn_quiz_attempts where created_at < now() - interval '60 days';")[0])

    def one_unit_only(self):
        self.q("update public.kl_slim_skills set max_units = 1;")

    def expire_lock(self):
        self.q("update public.kl_slim_lock set until = now() - interval '1 second';")

    def undo_all(self):
        for x in self.q("select skill || ' ' || unit from public.kl_slim_steps where state in ('changed', 'done') order by id desc;"):
            self.assertEqual(self.undo(*x.split()), 0, self.log)

    def same_as_first(self, but=("public.app_config",)):
        now = rh.fingerprint(self.env)
        self.assertEqual([t for t in self.first if now.get(t) != self.first[t] and t not in but], [])


class Normal(Base):
    def test_report_changes_nothing(self):
        self.q("update public.app_config set value = 'false'::jsonb where key = 'slim_autopilot';")
        before, files = rh.fingerprint(self.env), sorted(os.listdir(self.store.path))
        self.assertEqual(self.night(SKILLS), 0, self.log)
        self.assertEqual(rh.fingerprint(self.env), before)
        self.assertEqual(sorted(os.listdir(self.store.path)), files)                    # no archive folder was made
        self.assertEqual(self.q("select count(*) from public.kl_archive_numbers;"), ["0"])
        self.assertEqual(self.state(), {})
        self.assertTrue(any("WOULD do tonight: 3 units, 1440 rows" in x for x in self.log), self.log)
        self.assertEqual(self.q("select mode || status from public.kl_slim_runs;"), ["reportok"])

    def test_one_switch_only(self):
        self.q("update public.app_config set value = 'false'::jsonb where key = 'slim_raw';")
        self.assertEqual(self.night(("slim_raw", "slim_logs")), 0, self.log)
        self.assertEqual(self.old_rows(), 1440)
        self.assertEqual(set(self.state().values()), {"done"})
        self.assertFalse(any("learn_quiz" in u for u in self.state()))

    def test_work_undo_identical_and_no_id_in_the_archive(self):
        self.assertEqual(self.night(SKILLS), 0, self.log)
        self.assertEqual(self.old_rows(), 0)
        self.assertEqual(self.alerts, [])
        self.assertEqual(len(self.state()), 8)
        ids = self.q("select id from public.profiles;")
        nums = self.q("select num from public.kl_archive_numbers;")
        files = self.store.list(r2.COLD)
        self.assertEqual(len(files), 8)
        for k in files:
            raw = self.box.open(self.store.get(k)).decode()
            self.assertFalse(any(i in raw for i in ids), k)
            self.assertTrue({str(json.loads(x)[0]) for x in raw.splitlines()} <= set(nums))
        self.assertFalse(any(i in "\n".join(self.log) for i in ids + nums))              # the public log
        # a second night finds nothing, and does nothing
        self.assertEqual(self.night(SKILLS), 0)
        self.assertEqual(len(self.store.list(r2.COLD)), 8)
        self.undo_all()
        self.same_as_first()
        self.assertEqual(set(self.state().values()), {"undone"})
        # an undone day is left alone for good
        self.assertEqual(self.night(SKILLS), 0)
        self.same_as_first()

    def test_undo_after_an_account_was_deleted(self):
        self.one_unit_only()
        self.night()
        unit = next(iter(self.state()))
        self.q("delete from auth.users where id = md5('3')::uuid;")
        self.assertEqual(self.undo("slim_raw", unit), 0, self.log)
        self.assertTrue(any("464 rows are back, 16 rows of deleted accounts stay away" in x for x in self.log), self.log)

    def test_undo_refuses_when_the_backup_is_gone(self):
        self.one_unit_only()
        self.night()
        unit = next(iter(self.state()))
        shutil.rmtree(os.path.join(self.store.path, "db-backup"))
        self.assertEqual(self.undo("slim_raw", unit), 1)
        self.assertIn("nothing changed", self.log[-1])
        self.assertEqual(self.state(unit), "done")
        self.assertEqual(self.undo("slim_raw", "learn_quiz_attempts/2020-01-01"), 1)

    def test_35_days_only_above_350_mb(self):
        body = self.q("select replace(pg_get_functiondef('public.slim_db_mb()'::regprocedure), chr(10), ' ');")[0]
        keep = "select keep from public._slim_table('learn_quiz_attempts');"
        self.assertEqual(self.q(keep), ["90"])
        self.q("create or replace function public.slim_db_mb() returns numeric language sql stable security definer set search_path = pg_catalog, pg_temp as 'select 351.0';")
        self.assertEqual(self.q(keep), ["35"])
        self.assertIn("pg_database_size", body)

    def test_night_limits(self):
        self.one_unit_only()
        self.assertEqual(self.night(), 0)
        self.assertEqual(self.old_rows(), 960)
        self.assertEqual(self.night(), 0)                                               # the same night again: the limit is used up
        self.assertEqual(self.old_rows(), 960)
        rh.next_night(self.env)
        self.night()
        self.assertEqual(self.old_rows(), 480)
        self.q("update public.kl_slim_skills set max_rows = 10;")
        rh.next_night(self.env)
        self.night()
        self.assertEqual(self.old_rows(), 480)
        self.assertIn("bigger than the night limit", self.alerts[-1])


class Broken(Base):
    def test_no_backup_or_old_backup(self):
        self.assertEqual(self.night(ctx=self.ctx(now=datetime.now(timezone.utc) + timedelta(hours=37))), 0)
        self.assertIn("no good backup", self.alerts[-1])
        shutil.rmtree(os.path.join(self.store.path, "db-backup"))
        self.assertEqual(self.night(), 0)
        self.assertEqual((self.old_rows(), self.state(), len(self.alerts)), (1440, {}, 2))

    def test_gate_closed(self):
        k = SKILLS["slim_raw"]
        k.gates = lambda ctx: ["90 % on build 22: not yet"]
        try:
            self.assertEqual(self.night(), 0)
        finally:
            del k.gates
        self.assertEqual((self.old_rows(), self.state()), (1440, {}))
        self.assertTrue(any("gate closed" in x for x in self.log))

    def test_build_share(self):
        c = self.ctx()
        self.assertEqual(c.build_share(22), 1.0)
        self.assertEqual(c.build_share(23), 0.0)
        self.q("delete from public.kl_app_seen where user_id in (select id from public.profiles limit 6);")       # no report = old app
        self.assertEqual(c.build_share(22), 0.8)
        self.q("delete from auth.users where id in (select id from public.profiles limit 15);")
        self.assertIsNone(c.build_share(22))                                            # too few students to know

    def test_two_runs_at_once(self):
        a = self.ctx()
        self.assertTrue(a.db.call("slim_begin", "live", None)["ok"])
        self.assertEqual(self.night(), 0)
        self.assertIn("another run is working: nothing done", self.log)
        self.assertEqual(self.undo("slim_raw", "learn_quiz_attempts/2020-01-01"), 1)
        self.assertEqual((self.old_rows(), self.state()), (1440, {}))

    def test_switch_off_in_the_middle(self):
        self.one_unit_only()
        off = "update public.app_config set value = 'false'::jsonb where key = 'slim_autopilot';"
        put = self.store.put
        self.store.put = lambda k, d: (put(k, d), self.q(off))                          # while the archive is written
        self.assertEqual(self.night(), 0, self.log)
        self.assertEqual((self.old_rows(), self.halted(), self.alerts), (1440, False, []))
        self.store.put = put
        self.q(off.replace("false", "true"))
        self.night()
        self.assertEqual(self.old_rows(), 960)

    def test_bucket_down(self):
        def down(*_):
            raise r2.StoreError("R2 PUT: HTTP 503")
        put, self.store.put = self.store.put, down
        self.assertEqual(self.night(), 1)
        self.assertEqual((self.old_rows(), self.halted()), (1440, False))
        self.assertIn("goes on by itself", self.alerts[-1])
        self.store.put = put
        self.assertEqual(self.night(), 0, self.log)
        self.assertEqual(self.old_rows(), 0)

    def test_damaged_archive(self):
        get = self.store.get
        self.store.get = lambda k: get(k) if k.startswith(r2.ROOT) else self.box.seal(self.box.open(get(k))[:-2])
        self.assertEqual(self.night(), 1)
        self.assertEqual((self.old_rows(), self.halted(), set(self.state().values())), (1440, True, {"failed"}))
        self.assertIn("STOPPED itself", self.alerts[-1])
        self.store.get = get
        n = len(self.alerts)
        self.assertEqual(self.night(), 0)                                               # halted: it never tries again alone
        self.assertEqual((self.old_rows(), len(self.alerts)), (1440, n))
        self.q("select public.slim_clear('slim_raw');")
        self.assertEqual(self.night(), 0, self.log)
        self.assertEqual(self.old_rows(), 0)

    def test_rows_differ_at_the_last_moment(self):
        k = SKILLS["slim_raw"]
        self.one_unit_only()
        k.before = lambda ctx, u, p: self.q("update public.learn_quiz_attempts set chosen_index = 3 - chosen_index where created_at < now() - interval '60 days';")
        try:
            self.assertEqual(self.night(), 1)
        finally:
            del k.before
        self.assertEqual((self.old_rows(), self.halted()), (1440, True))
        self.assertIn("KL006", self.alerts[-1])

    def test_account_deleted_at_the_last_moment(self):
        k = SKILLS["slim_raw"]
        self.one_unit_only()
        k.before = lambda ctx, u, p: self.q("delete from auth.users where id = md5('5')::uuid;")
        try:
            self.assertEqual(self.night(), 0, self.log)
        finally:
            del k.before
        self.assertEqual((self.old_rows(), self.halted(), self.alerts), (1392, False, []))   # nothing removed, nobody woken up
        self.assertEqual(self.night(), 0)
        self.assertEqual(self.old_rows(), 928)

    def test_rows_that_the_backup_does_not_have(self):
        self.one_unit_only()
        self.q("insert into public.learn_quiz_attempts (user_id, lesson_id, question_id, chosen_index, is_correct, created_at) select user_id, lesson_id, question_id, 1, true, created_at from public.learn_quiz_attempts order by created_at limit 1;")
        for n in range(core.MAX_TRIES):
            self.assertEqual(self.night(), 0)
        self.assertEqual((self.old_rows(), self.halted()), (1441, False))
        self.assertEqual(self.night(), 1)                                               # it never became right: a person must look
        self.assertEqual((self.old_rows(), self.halted()), (1441, True))

    def test_supabase_goes_away_after_the_removal(self):
        """The answer of the removal never arrives. The journal tells that it happened; it is not sent again."""
        c = self.ctx()
        call, seen = c.db.call, []

        def cut(fn, *a):
            out = call(fn, *a)
            if fn == "slim_rows_remove":
                seen.append(a[-1])
                c.db.close()
                raise pg.PgError("psql: timeout")
            return out
        c.db.call = cut
        self.assertEqual(self.night(ctx=c), 0, self.log)
        self.assertEqual(len(seen), len(set(seen)))
        self.assertEqual((self.old_rows(), set(self.state().values())), (0, {"done"}))

    def test_supabase_away(self):
        def gone(*a, **k):
            raise pg.PgError("psql: timeout")
        for fn in ("slim_prepare", "slim_rows_remove"):
            c = self.ctx()
            call, tx = c.db.call, c.db.tx
            c.db.call = lambda f, *a: gone() if f == fn else call(f, *a)
            c.db.tx = lambda *s, **k: gone() if fn == "slim_prepare" and "slim_prepare" in s[0] else tx(*s, **k)
            self.assertEqual(self.night(ctx=c), 1)
            self.assertEqual((self.old_rows(), self.halted()), (1440, False))
            self.assertIn("broke off", self.alerts[-1])

    def test_the_job_cannot_write_by_itself(self):
        c = self.ctx()
        for sql in ("delete from public.learn_quiz_attempts where true", "update public.app_config set value = 'true'", "update public.kl_slim_skills set halted = false",
                    "insert into public.kl_slim_steps (run_id, skill, unit, state) values (1, 'slim_raw', 'x', 'verified')", "select public.slim_clear('slim_raw')",
                    "select public._slim_changed(1)", "truncate public.kl_push_log"):
            with self.assertRaisesRegex(pg.PgError, "42501"):
                c.db.tx(sql)

    def test_kill_at_every_step(self):
        """Kill the job before AND after every single call to the database and the bucket. Then run again: one day is archived, nothing is lost."""
        skill, point = SKILLS["slim_raw"], 0
        while True:
            self.tearDown()
            self.setUp()
            self.one_unit_only()
            c, count = self.ctx(store=r2.Folder(self.store.path)), [0]

            def wrap(f):
                def g(*a, **k):
                    count[0] += 1
                    if count[0] == point + 1:
                        raise Killed()
                    out = f(*a, **k)
                    count[0] += 1
                    if count[0] == point + 1:
                        raise Killed()
                    return out
                return g
            c.db.tx, c.store.put, c.store.get = wrap(c.db.tx), wrap(c.store.put), wrap(c.store.get)
            try:
                core.night(c, [skill])
                break                                                                    # no kill any more: every point was tried
            except Killed:
                c.db.close()
            self.assertIn(self.old_rows(), (1440, 960))
            if self.old_rows() == 960:                                                   # gone = it is in the archive, readable
                key = json.loads(self.q("select to_jsonb(archive_key) from public.kl_slim_steps;")[0])
                self.assertEqual(len(self.box.open(self.store.get(key)).splitlines()), 480)
            self.assertEqual(self.night(), 0)                                            # lock still there, or already free
            self.expire_lock()
            self.assertEqual(self.night(), 0, (point, self.log))
            self.assertEqual((self.old_rows(), self.halted(), set(self.state().values())), (960, False, {"done"}), point)
            self.undo_all()
            self.same_as_first()
            point += 1
        self.assertGreater(point, 24)


class Small(unittest.TestCase):
    def test_copy_text(self):
        import skills.rows as rows
        self.assertEqual(rows.copy_rows(b"a\\tb\t\\N\t\\\\N\t\n\\n\\r\tx\t\t{\"q\": \"\\\\n\"}\r\n"), [["a\tb", None, "\\N", ""], ["\n\r", "x", "", '{"q": "\\n"}']])

    def test_every_skill_fits(self):
        for k in SKILLS.values():
            self.assertRegex(k.name, r"^slim_[a-z0-9_]+$")
            self.assertTrue(k.title)
            for f in ("plan", "stem", "pack", "sums", "change", "undo"):
                if k.name != "slim_brain":
                    self.assertIsNot(getattr(type(k), f), getattr(core.Skill, f), (k.name, f))

    def test_watch(self):
        import watch
        now = datetime(2027, 3, 1, 5, tzinfo=timezone.utc)
        self.assertEqual(watch.heartbeat(200, {"at": "2027-03-01T04:00:00Z"}, now), (None, "kl-push: alive"))
        self.assertIn("silent for 29 hours", watch.heartbeat(200, {"at": "2027-02-28T00:00:00.000Z"}, now)[0])
        for x in ((404, None), (0, None), (200, {}), (200, {"at": "x"})):
            self.assertIsNone(watch.heartbeat(*x, now)[0])
        self.assertIsNone(watch.cloudflare(200, {"result": {"status": "active"}}, now)[0])
        self.assertIsNone(watch.cloudflare(500, None, now)[0])
        self.assertIn("ends in 14 days", watch.cloudflare(200, {"result": {"status": "active", "expires_on": "2027-03-15T06:00:00Z"}}, now)[0])
        self.assertIn("does not work", watch.cloudflare(401, None, now)[0])

    def test_forecast_text(self):
        d = {"db_mb": 210, "bloat": [], "days": 20, "mb_per_week": 5.0, "weeks_to_400": 38}
        self.assertIn("400 MB in about 38 weeks (+5.0 MB a week)", core.forecast_line(d))
        self.assertIn("forecast after 14 days", core.forecast_line({**d, "days": 3, "mb_per_week": None, "weeks_to_400": None}))
        self.assertIn("not growing", core.forecast_line({**d, "mb_per_week": -1, "weeks_to_400": None}))


if __name__ == "__main__":
    unittest.main()
