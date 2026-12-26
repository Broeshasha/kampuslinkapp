"""Rehearsal of the big lesson update on a throw-away local Postgres with the REAL lessons (saved exports) and the REAL frozen packages.
Run:  KL_V2_FROZEN=C:/kampuslink-content/_cdn_out/_v2auto python -W ignore -m unittest tools/v2auto/test_v2auto.py -v      (slow laptop: about 15 minutes)
Nothing touches the internet, Supabase or Cloudflare: the database is local, Cloudflare is a dictionary, Telegram is a list."""
import json
import os
import re
import subprocess
import sys
import unittest
from datetime import datetime, timedelta, timezone

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import localdb as L  # noqa: E402
import run  # noqa: E402

FROZEN = os.environ.get("KL_V2_FROZEN", "C:/kampuslink-content/_cdn_out/_v2auto")
MODS = [int(x) for x in os.environ.get("KL_V2_MODULES", "3003,3012,3014").split(",")]
PACK = {m: json.load(open(os.path.join(FROZEN, f"{m}.json"), encoding="utf-8")) for m in MODS}
NOW = datetime(2027, 1, 13, 4, 0, tzinfo=timezone.utc)      # a Wednesday; only the job reads this clock, the database uses its own


class Killed(BaseException):
    """like kill -9: nothing of the program runs after it"""


class Io:
    wait = 0

    def __init__(self, t, cdn):
        self.t, self.cdn, self.told, self.calls, self.kill = t, cdn, [], 0, None
        self.down, self.backup, self.lose = False, datetime.now(timezone.utc) - timedelta(hours=2), None

    def step(self, do):
        """kill = (n, 'before' | 'after'): the program dies at its n-th contact with the outside"""
        self.calls += 1
        if self.kill == (self.calls, "before"):
            raise Killed
        r = do()
        if self.kill == (self.calls, "after"):
            raise Killed
        return r

    def rpc(self, fn, **a):
        args = ", ".join(f"{k} => {'null' if v is None else str(v).lower() if isinstance(v, bool) else v if isinstance(v, int) else L.pg.lit(v)}" for k, v in a.items())

        def do():
            out, err = L.psql(self.t.env, f"select public.{fn}({args});", ok=False, role="service_role")
            if err:
                raise run.Broke(re.sub(r"\s+", " ", err)[:200])
            if self.lose == fn:                                # the database did it, the answer never came
                self.lose = None
                raise run.Broke("connection lost")
            return json.loads(out)
        return self.step(do)

    def cdn_get(self, path, fresh=False):
        def do():
            if self.down:
                raise run.Broke("Cloudflare files: HTTP 503")
            return self.cdn.get(path)
        return self.step(do)

    def cdn_put(self, path, data):
        self.step(lambda: self.cdn.__setitem__(path, data))

    def backup_at(self):
        return self.backup

    def tell(self, text):
        self.told.append(text)


def files():
    cdn = {f["path"]: open(os.path.join(FROZEN, "files", *f["path"].split("/")), "rb").read() for p in PACK.values() for f in p["body"]["files"]}
    keys = {}
    for p in PACK.values():
        keys.setdefault(p["body"]["ladder"]["subject"], {}).update(p["body"]["ladder"]["keys"])
    for s, k in keys.items():
        cdn[f"v2/brain/{s}/ladder.json"] = json.dumps({"skills": {}, "option_misconceptions": {**{x: v["old"] for x, v in k.items()}, "untouched": {"1": "MC"}}}).encode()
    return cdn


class T(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.pg = L.server()
        cls.pg.__enter__()
        cls.addClassCleanup(cls.pg.__exit__)
        e = cls.pg.env
        L.build(e, MODS, {m: PACK[m]["body"]["old_manifest"] for m in MODS})
        L.psql(e, file=os.path.join(L.OWN, "280_V2_BIG_UPDATE.sql"))
        for m in MODS:
            L.psql(e, f"select public.v2_update_load({L.lit(PACK[m])});", role="service_role")
        # 40 students, 36 of them with the new app = 90 %
        L.psql(e, "insert into kl_app_seen select md5(i::text)::uuid, (now() at time zone 'Africa/Algiers')::date, case when i <= 36 then 22 else 21 end from generate_series(1, 40) i;"
                  "create or replace function public.v2_update_arm_test() returns void language sql as $$ update app_config set value = '\"armed\"' where key = 'v2_big_update' $$;")

    def setUp(self):
        o = {**self.pg.env, "PGDATABASE": "postgres"}
        L.hang_up("one")
        L.hang_up("restored")
        L.psql(o, "drop database if exists one;")
        L.psql(o, "create database one template restored;")
        self.env = {**self.pg.env, "PGDATABASE": "one"}
        self.cdn, self.log = files(), []
        self.arm()

    def q(self, sql):
        return L.psql(self.env, sql)[0]

    def arm(self):
        self.q("select v2_update_arm_test();")

    def io(self, **kw):
        x = Io(self, self.cdn)
        for k, v in kw.items():
            setattr(x, k, v)
        return x

    def night(self, io=None, now=NOW):
        io = io or self.io()
        return run.night(io, now, self.log.append), io

    def tomorrow(self):
        self.q("update kl_v2_update set changed_at = changed_at - interval '1 day';")

    def switch(self):
        return self.q("select value #>> '{}' from app_config where key = 'v2_big_update';")

    def where(self, m):
        """'old' or 'new'; anything between fails the test"""
        b = PACK[m]["body"]
        r = json.loads(self.q(f"select jsonb_build_array(public._v2u_print({m}), (select jsonb_build_array(rev, cdn_rev, cdn_path) from content_v2_releases where module_id = {m}));"))
        if r == [b["base"], [b["base_rev"], b["base_rev"], b["old_manifest"]]]:
            return "old"
        self.assertEqual(r, [b["new"], [b["new_rev"], b["new_rev"], b["manifest"]]])
        return "new"

    def brain(self, m, want):
        lad = PACK[m]["body"]["ladder"]
        d = json.loads(self.cdn[f"v2/brain/{lad['subject']}/ladder.json"])["option_misconceptions"]
        self.assertEqual({k: d[k] for k in lad["keys"]}, {k: v[want] for k, v in lad["keys"].items()})
        self.assertEqual(d["untouched"], {"1": "MC"})

    def places(self):
        return [self.where(m) for m in MODS]

    def test_01_closed_doors(self):
        old = ["old"] * len(MODS)
        self.q("update app_config set value = '\"off\"' where key = 'v2_big_update';")
        self.assertEqual(self.night()[0], 0)
        self.arm()
        self.q("update kl_app_seen set build = 21 where user_id = md5('1')::uuid;")                        # 35 of 40 = 87.5 %
        r, io = self.night()
        self.assertEqual((r, io.told, self.places()), (0, [], old))
        r, io = self.night(now=NOW + timedelta(days=4))                                                    # Sunday: one line
        self.assertIn("88 %", io.told[0])
        self.q("update kl_app_seen set build = 22 where user_id = md5('1')::uuid; insert into study_daily values (md5('new')::uuid, (now() at time zone 'Africa/Algiers')::date, 5);")
        self.night()                                                                                       # 36 of 41: a student whose app does not report counts as old
        self.assertEqual(self.places(), old)
        self.q("delete from study_daily; delete from kl_app_seen where user_id not in (select md5(i::text)::uuid from generate_series(1, 19) i);")
        self.night()                                                                                       # 19 of 19: too few to know
        self.assertEqual(self.places(), old)
        self.q("insert into kl_app_seen select md5(i::text)::uuid, (now() at time zone 'Africa/Algiers')::date, 22 from generate_series(20, 40) i;")
        r, io = self.night(self.io(backup=NOW - timedelta(hours=37)))
        self.assertIn("no good backup", io.told[0])
        r, io = self.night(self.io(backup=None))
        self.assertEqual(self.places(), old)
        # the database itself refuses too, whatever the program says
        for at, code in (("null", "no_backup"), ("now() - interval '37 hours'", "no_backup"), ("now() + interval '1 hour'", "no_backup")):
            self.assertIn(code, self.q(f"select v2_update_apply({MODS[0]}, {at});"))
        self.q("update kl_app_seen set build = 21 where user_id in (select user_id from kl_app_seen limit 10);")
        self.assertIn("gate_closed", self.q(f"select v2_update_apply({MODS[0]}, now());"))
        self.assertEqual(self.places(), old)

    def go(self, **kw):
        io = self.io(backup=NOW - timedelta(hours=2), **kw)
        # the database has the real clock: the backup time the job hands over must be fresh there
        real = io.rpc
        io.rpc = lambda fn, **a: real(fn, **{**a, **({"p_backup_at": datetime.now(timezone.utc).isoformat()} if a.get("p_backup_at") else {})})
        return io

    def test_02_all_nights_then_undo(self):
        for i, m in enumerate(MODS):
            r, io = self.night(self.go())
            self.assertEqual((r, len(io.told)), (0, 1), self.log)
            self.assertIn(f"{m} is updated ({i + 1} of {len(MODS)})", io.told[0])
            self.assertEqual(self.places(), ["new"] * (i + 1) + ["old"] * (len(MODS) - i - 1))
            self.brain(m, "new")
            before = self.places()
            r, io = self.night(self.go())                                                                  # second run the same night
            self.assertEqual((r, io.told, self.places()), (0, [], before))
            self.tomorrow()
        self.assertEqual(self.switch(), "done")
        r, io = self.night(self.go())
        self.assertEqual((r, io.told), (0, []))
        for m in MODS:                                                                                     # a person takes all of it back
            self.assertIn("UNDONE", self.q(f"select v2_update_undo({m});"))
        self.assertEqual((self.places(), self.switch()), (["old"] * len(MODS), "halted"))
        r, io = self.night(self.go())
        self.assertEqual(len(io.told), len(MODS))
        for m in MODS:
            self.brain(m, "old")
        self.assertEqual(self.places(), ["old"] * len(MODS))

    def test_03_killed_at_every_step(self):
        m, n = MODS[0], 0
        seen = set()
        while True:
            n += 1
            for when in ("before", "after"):
                self.setUp()
                io = self.go(kill=(n, when))
                try:
                    self.night(io)
                    if when == "before":
                        self.assertGreater(n, 8)
                        self.assertEqual(seen, {"old", "new"})
                        return
                except Killed:
                    pass
                seen.add(self.where(m))                                                                    # never between
                r, io = self.night(self.go())
                self.assertEqual((r, self.where(m)), (0, "new"), (n, when, self.log[-4:]))
                self.brain(m, "new")
                self.assertEqual(self.places()[1:], ["old"] * (len(MODS) - 1))
                self.assertEqual(self.switch(), "armed")

    def test_04_cloudflare_away_or_wrong(self):
        for i in range(3):
            r, io = self.night(self.go(down=True))
            self.assertEqual((r, len(io.told)), (1, 1))
        self.assertIn("STOPPED itself", io.told[0])
        self.assertEqual((self.places(), self.switch()), (["old"] * len(MODS), "halted"))
        self.setUp()
        p = PACK[MODS[0]]["body"]["files"][0]["path"]
        for wrong in (None, b"{}"):
            self.arm()
            self.cdn[p] = wrong
            r, io = self.night(self.go())
            self.assertEqual((r, self.switch(), self.places()), (1, "halted", ["old"] * len(MODS)))
            self.assertIn("missing or different", io.told[0])

    def test_05_live_row_changed(self):
        m = MODS[0]
        self.q(f"update learn_card_i18n set back = back || '.' where card_id = (select min(c.id) from learn_cards c join learn_lessons l on l.id = c.lesson_id where l.module_id = {m});")
        mine = self.q(f"select _v2u_print({m});")
        r, io = self.night(self.go())
        self.assertIn("SKIPPED", io.told[0])
        self.assertEqual((self.q(f"select _v2u_print({m});"), self.q(f"select rev from content_v2_releases where module_id = {m};")), (mine, str(PACK[m]["body"]["base_rev"])))
        for _ in MODS[1:]:
            r, io = self.night(self.go())                                                                  # the others go on
            self.tomorrow()
        self.assertEqual((self.places_from(1), self.switch()), (["new"] * (len(MODS) - 1), "done"))
        self.assertIn("Left as they were", io.told[-1])

    def places_from(self, i):
        return [self.where(m) for m in MODS[i:]]

    def test_06_not_the_prepared_result(self):
        self.q(f"update kl_v2_update set new = jsonb_set(new, '{{chapter_01}}', '\"x\"') where module_id = {MODS[0]};")
        r, io = self.night(self.go())
        self.assertEqual((r, self.switch(), self.places()), (1, "halted", ["old"] * len(MODS)))
        self.assertIn("taken back", io.told[0])
        self.assertEqual(self.q("select count(*) from learn_option_orders;"), "0")
        self.assertEqual(self.q("select count(*) from content_v2_log where file in ('219', '225');"), "0")

    def test_07_answer_lost(self):
        r, io = self.night(self.go(lose="v2_update_apply"))
        self.assertEqual((r, self.where(MODS[0])), (0, "new"), self.log)
        self.assertIn("is updated", io.told[0])

    def test_08_two_at_once(self):
        cmd = [L.pg.tool("psql"), "-X", "-q", "-A", "-t", "-c", f"select v2_update_apply({MODS[0]}, now()) ->> 'code'"]
        env = {**os.environ, **self.env}
        ps = [subprocess.Popen(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE) for _ in range(2)]
        got = sorted(p.communicate()[0].decode().strip() for p in ps)
        self.assertIn(got, (["busy", "done"], ["done", "done"]))
        self.assertEqual(self.where(MODS[0]), "new")
        self.assertEqual(self.q("select count(*) from content_v2_log where action = 'big_update';"), "1")

    def test_09_phones(self):
        """What every app version reads, and how the server marks the answers of a phone that still has the old file."""
        m = MODS[0]
        b = PACK[m]["body"]
        qs = json.loads(self.q(f"select jsonb_agg(jsonb_build_array(q.id, q.correct_index)) from jsonb_array_elements((select payload -> 'questions' from kl_v2_update where module_id = {m})) p"
                               f" join learn_lessons l on l.module_id = {m} and l.chapter_ref = p.value ->> 'chapter' join learn_questions q on q.lesson_id = l.id and q.ref = p.value ->> 'ref';"))
        old = {i: c for i, c in qs}
        self.night(self.go())
        new = {i: c for i, c in json.loads(self.q(f"select jsonb_agg(jsonb_build_array(id, correct_index)) from learn_questions where id in ({','.join(map(str, old))});"))}
        self.assertEqual(len(old), len(b["payload"]["questions"]))
        old = {i: c for i, c in old.items() if c != new[i]}                                                # sometimes only the wrong options moved
        new = {i: new[i] for i in old}
        self.assertGreater(len(old), 20)
        # builds 18-21 read get_my_content_v2 (here as a test account), 22+ the files: the same lessons
        self.q("insert into profiles (id) values (md5('s')::uuid) on conflict do nothing; insert into content_v2_testers (user_id) values (md5('s')::uuid);"
               "alter function public.user_in_module(bigint) rename to user_in_module_real; create function public.user_in_module(bigint) returns boolean language sql as 'select true';"
               "alter function public.my_module_ids() rename to my_module_ids_real; create function public.my_module_ids() returns setof bigint language sql as 'select id from study_modules';")
        me = "select set_config('request.jwt.claims', json_build_object('sub', md5('s')::uuid)::text, false);"
        for c, want in b["new"].items():
            got = self.q(me + f"select md5((get_my_content_v2({m}, '{c}') - 'rev')::text);").split("\n")[-1]
            self.assertEqual(got, want)
        ix = json.loads(self.q(me + "select content_v2_index(22);").split("\n")[-1])["modules"][str(m)]
        self.assertEqual((ix["rev"], ix["cdn_path"]), (b["new_rev"], b["manifest"]))
        self.assertEqual(json.loads(self.cdn[ix["cdn_path"]])["rev"], ix["rev"])

        def marks(numbers, at):
            sql = me + "".join(f"select (submit_answer({i}, {c}, {at}) ->> 'correct');" for i, c in numbers.items())
            return set(self.q(sql).split("\n")[1:])
        self.assertEqual(marks(old, "now()"), {"true"})                                                    # old file, right answer
        self.assertEqual(marks(new, "now()"), {"true"})                                                    # new file, right answer
        self.assertEqual(marks(old, "now() - interval '1 day'"), {"true"})                                 # answered offline before the change, sent after it
        self.q("update learn_option_orders set changed_at = now() - interval '15 days', grace_until = now() - interval '1 day';")
        self.assertEqual(marks(new, "now()"), {"true"})
        self.assertEqual(marks(old, "now()"), {"false"})                                                   # known limit: 15 days without opening the app online
        self.assertEqual(marks(old, "now() - interval '3 days'"), {"true"})

    def test_10_check_changes_nothing(self):
        io = self.go()
        self.assertEqual(run.check(io, NOW, self.log.append), 0 if len(MODS) == 9 else 1)
        print("", *self.log, sep="\n   ")
        self.assertEqual(sum("works, taken back" in x for x in self.log), len(MODS), self.log)
        self.assertEqual((self.places(), io.told), (["old"] * len(MODS), []))

    def test_11_doors_for_people_only(self):
        for f in ("v2_update_arm()", f"v2_update_undo({MODS[0]})"):
            self.assertIn("42501", L.psql(self.env, f"select public.{f};", ok=False, role="service_role")[1])
        for r in ("anon", "authenticated"):
            self.assertIn("42501", L.psql(self.env, "select public.v2_update_state();", ok=False, role=r)[1])
        self.assertIn("P0001", L.psql(self.env, f"select public.v2_update_load({L.lit(PACK[MODS[0]])});", ok=False, role="service_role")[1])

    def test_12_sql_files(self):
        """281 as the founder runs it, 280 a second time, the rollback, 280 again"""
        def run_file(name):
            r = subprocess.run([L.pg.tool("psql"), "-X", "-q", "-A", "-t", "-f", os.path.join(L.OWN, name)], capture_output=True, stdin=subprocess.DEVNULL, env={**os.environ, "PGCLIENTENCODING": "UTF8", **self.env})
            return (r.stdout + r.stderr).decode("utf-8", "replace")
        self.q("update app_config set value = '\"off\"' where key = 'v2_big_update';")
        self.assertIn("BIG UPDATE TEST: ALL 9 PASSED", run_file("281_TEST_V2_BIG_UPDATE.sql"))
        self.assertEqual(self.places(), ["old"] * len(MODS))
        self.assertIn(f'"off"|{len(MODS)}|t|t|t|t', run_file("280_V2_BIG_UPDATE.sql"))
        self.assertIn('"off"|t', run_file("280_ROLLBACK_V2_BIG_UPDATE.sql"))
        self.assertIn("42501", L.psql(self.env, f"select public.v2_update_apply({MODS[0]}, now());", ok=False, role="service_role")[1])
        self.assertIn("|t|t|t|t", run_file("280_V2_BIG_UPDATE.sql"))


if __name__ == "__main__":
    unittest.main()
