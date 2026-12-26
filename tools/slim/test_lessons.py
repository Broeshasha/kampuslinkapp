"""Tests of the lesson skills (A new lessons, B old lessons) with made-up lessons, the real server functions, a folder as bucket and a made-up Cloudflare.
Run:  python -m unittest tools/slim/test_lessons.py        (PostgreSQL + gpg; one class: ... test_lessons.Damage)"""
import json
import os
import shutil
import sys
import tempfile
import unittest
from datetime import datetime, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import core  # noqa: E402
import demo_lessons  # noqa: E402
import pg  # noqa: E402
import rehearse as rh  # noqa: E402
import restore_local as rl  # noqa: E402
import test_slim  # noqa: E402
from core import bk, r2  # noqa: E402
from test_slim import Killed  # noqa: E402

A, B = "slim_lessons", "slim_old_v1"
SKILLS = {k.name: k for k in core.skills() if k.name in (A, B)}
STUDENT = "select set_config('request.jwt.claims', json_build_object('sub', md5('1')::uuid)::text, false);"
STATE = ("public.app_config", "public.kl_slim_modules")


class Base(test_slim.Base):
    @classmethod
    def setUpClass(cls):
        cls.pg = rl.Local(55467)
        cls.pg.__enter__()
        cls.box = core.Box("made-up-passphrase-for-tests-only")
        cls.home = tempfile.mkdtemp(prefix="klless")
        cls.files, out = demo_lessons.build(cls.pg)
        assert out[-2:] == ["0|11|t|t|t", "0|5|t|t"], out
        rh.switches(cls.pg.env, [A, B], True)
        bk.run(rh.reader(cls.pg.env), r2.Folder(os.path.join(cls.home, "0")), cls.box, pg.config(), datetime.now(timezone.utc), say=lambda *_: None)
        cls.first = rh.fingerprint(cls.pg.env)

    def setUp(self):
        super().setUp()
        self.cdn = dict(self.files)
        for k in SKILLS.values():
            k.get = self.get

    def get(self, path):
        if path not in self.cdn:
            raise OSError("HTTP 404")
        return self.cdn[path]

    def night(self, skills=(A,), ctx=None, **kw):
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

    def halted(self, skill=A):
        return super().halted(skill)

    def slim(self):
        return self.q("select unit from public.kl_slim_modules order by unit;")

    def all_nights(self, skills=(A, B)):
        for _ in range(4):
            self.assertEqual(self.night(skills), 0, self.log)
            rh.next_night(self.env)

    def refused(self, sql, why):
        out = test_slim.demo_db.psql(self.env, "-c", STUDENT + sql)
        self.assertIn(why, out, sql)

    def ask(self, sql):
        """as a student"""
        return json.loads(self.q(STUDENT + sql)[-1])


class Normal(Base):
    def test_report_changes_nothing(self):
        self.q("update public.app_config set value = 'false'::jsonb where key = 'slim_autopilot';")
        before = rh.fingerprint(self.env)
        self.assertEqual(self.night((A, B)), 0, self.log)
        self.assertEqual(rh.fingerprint(self.env), before)
        self.assertEqual((self.slim(), self.state(), self.store.list(r2.COLD)), ([], {}, []))
        self.assertTrue(any("WOULD do tonight: 1 units, 28 rows" in x for x in self.log), self.log)

    def test_one_module_per_night_then_undo_identical(self):
        self.assertEqual(self.night((A, B)), 0, self.log)
        self.assertEqual(self.slim(), ["3001/v1/r41", "3015/v2/r5"])                     # one of each skill
        self.assertEqual(self.night((A, B)), 0, self.log)                               # the same night again
        self.assertEqual(len(self.slim()), 2)
        rh.next_night(self.env)
        self.all_nights()
        self.assertEqual(self.slim(), ["3001/v1/r41", "3001/v2/r7", "3002/v1/r42", "3002/v2/r3", "3015/v2/r5"])
        self.assertEqual((self.alerts, set(self.state().values())), ([], {"done"}))
        now = rh.fingerprint(self.env)
        changed = {t for t in self.first if now.get(t) != self.first[t] and t not in STATE}
        self.assertEqual(changed, {"public." + t for t in ("content_v2_items", "learn_cards", "learn_lesson_i18n", "learn_practice", "learn_questions")})
        self.assertEqual({t: v[0] for t, v in now.items() if t in changed}, {t: v[0] for t, v in self.first.items() if t in changed})   # not one row less
        self.undo_all()
        self.same_as_first(STATE)
        self.assertEqual(self.slim(), [])
        self.all_nights()                                                               # an undone module is left alone for good
        self.same_as_first(STATE)

    def test_what_the_apps_get(self):
        v2 = "select to_json(public.get_my_content_v2({}, 'chapter_01'));"
        manifest = "select to_json(public.get_module_manifest(3001, array['ar']));"
        keep = ["select to_json(public.get_exam_paper(3001, array['ar']));", "select to_json(public.get_module_extras(3001, array['ar']));", "select to_json(public.content_v2_index(22));"]
        full, old, same = self.ask(v2.format(3002)), self.ask(manifest), [self.ask(x) for x in keep]
        self.assertEqual(len(full["lessons"]), 2)
        self.assertEqual(self.night((A, B)), 0, self.log)                               # slim: 3015 new, 3001 old
        self.assertEqual(self.ask(v2.format(3015))["error"], "not_available")
        self.assertEqual(self.ask(v2.format(3002)), full)
        self.assertEqual([self.ask(x) for x in keep], same)                             # lists, papers with marks, slides: as before
        self.assertEqual(len(old["lessons"]), 4)
        for f in ("get_module_manifest(3001, array['ar'])", "get_lesson_bundle(30011, array['ar'])", "get_practice(3001, 'chapter_01', array['ar'])", "get_module_bundle(3001, array['ar'])",
                  "cdn_module_export(3001)", "content_v2_export(3015)", "content_v2_export(3015, 'chapter_01')"):
            self.refused(f"select public.{f};", "content_on_cdn")
        self.assertEqual(len(self.ask(manifest.replace("3001", "3002"))["lessons"]), 4)  # the other module as always
        self.assertEqual(len(self.ask("select to_json(public.cdn_module_export(3002));")["lessons"]), 4)

    def test_nobody_breaks_a_slim_module(self):
        self.assertEqual(self.night((A, B)), 0, self.log)
        before = rh.fingerprint(self.env)
        for x in ("update learn_lesson_i18n set title = 'x' where lesson_id = 301501", "update learn_lesson_i18n set blocks = '[]' where lesson_id = 30011", "delete from learn_lessons where id = 301501",
                  "delete from learn_cards where lesson_id = 30011", "update learn_questions set correct_index = 2 where lesson_id = 301501", "update content_v2_items set body = '{}' where module_id = 3015",
                  "insert into learn_lessons (module_id, position, status, rights_status) values (3001, 77, 'published', 'own_work')", "update learn_practice set statement = null where module_id = 3001",
                  "update content_v2_releases set rev = 6 where module_id = 3015", "update content_v2_releases set state = 'off' where module_id = 3015", "update content_v2_releases set cdn_path = null where module_id = 3015",
                  "delete from content_v2_releases where module_id = 3015", "update content_v2_settings set value = '0' where key = 'cdn_percent'", "update content_v2_settings set value = '99' where key = 'cdn_min_build'",
                  "update module_content_versions set cdn_path = null where module_id = 3001", "select public.content_v2_cdn_set(3015, 5, null)", "select public.content_v2_set_state(3015, 'off')"):
            self.refused(x + ";", "content_on_cdn")
        self.assertEqual(rh.fingerprint(self.env), before)
        # what stays possible: hide a card after reports; phones stay on the Cloudflare version; other modules
        self.q("update public.learn_cards set hidden = true where id = 300111; update public.learn_lesson_i18n set title = 'new' where lesson_id = 30021;")
        self.assertEqual(self.q("select version = cdn_version from public.module_content_versions where module_id = 3001;"), ["t"])

    def test_undo_from_cloudflare_when_the_archive_is_lost(self):
        self.all_nights()
        for k in self.store.list(r2.COLD):
            os.remove(os.path.join(self.store.path, *k.split("/")))
        # 3002 has a number written 1.50; the publish tools write 1.5: not the exact text, so the database refuses it and nothing changes
        self.assertEqual(self.undo(A, "3002/v2/r3"), 1)
        self.assertEqual(self.state("3002/v2/r3"), "done")
        for skill, unit in ((A, "3001/v2/r7"), (A, "3015/v2/r5"), (B, "3001/v1/r41"), (B, "3002/v1/r42")):
            self.assertEqual(self.undo(skill, unit), 0, self.log)
        self.assertEqual(self.slim(), ["3002/v2/r3"])
        now = rh.fingerprint(self.env)
        self.assertEqual({t for t in self.first if now.get(t) != self.first[t] and t not in STATE}, {"public." + t for t in ("content_v2_items", "learn_cards", "learn_lesson_i18n", "learn_questions")})
        self.assertTrue(any("from the Cloudflare lesson files" in x for x in self.log))

    def test_undo_when_both_copies_are_away_or_wrong(self):
        self.night()
        for k in self.store.list(r2.COLD):
            os.remove(os.path.join(self.store.path, *k.split("/")))
        before, good, self.cdn = rh.fingerprint(self.env), self.cdn, {}
        self.assertEqual(self.undo(A, "3015/v2/r5"), 1)
        self.cdn = good
        cdn = SKILLS[A].cdn

        def other(*a):
            big, short = cdn(*a)
            k = sorted(big)[0]
            return {**big, k: [{"other": 1}]}, short
        SKILLS[A].cdn = other
        try:
            self.assertEqual(self.undo(A, "3015/v2/r5"), 1)
        finally:
            del SKILLS[A].cdn
        self.assertEqual(rh.fingerprint(self.env), before)
        self.assertEqual(self.state("3015/v2/r5"), "done")
        self.assertEqual(self.undo(A, "3015/v2/r5"), 0, self.log)
        self.same_as_first(STATE)

    def test_undo_works_with_every_switch_off(self):
        self.night()
        self.q("update public.app_config set value = 'false'::jsonb where key like 'slim%';")
        self.undo_all()
        self.same_as_first(STATE)


class Gates(Base):
    def waits(self, sql, why, skill=A):
        self.setUp()
        self.q("set search_path = public; " + sql)
        self.assertEqual(self.night((skill,)), 0, self.log)
        self.assertEqual((self.slim(), self.halted(skill), self.alerts), ([], False, []), sql)
        self.assertTrue(any(why in x for x in self.log), (sql, self.log))

    def test_every_gate(self):
        self.waits("update kl_app_seen set build = 21 where user_id in (select id from profiles limit 6);", "under 90 %")
        self.waits("delete from kl_app_seen;", "under 90 %")
        self.waits("update content_v2_releases set cdn_rev = rev - 1;", "not complete on Cloudflare")
        self.waits("update content_v2_releases set state = 'off';", "not complete on Cloudflare")
        self.waits("update content_v2_settings set value = '50' where key = 'cdn_percent';", "not open for everybody")
        self.waits("update content_v2_settings set value = '23' where key = 'cdn_min_build';", "not open for everybody")
        self.waits("update kl_app_seen set build = 21 where user_id in (select id from profiles limit 2);", "under 98 %", B)
        self.waits("update app_config set value = '\"on\"' where key = 'v2_big_update'; delete from content_v2_releases where module_id = 3015;", "waits for the big lesson update")
        self.waits("delete from app_config where key = 'v2_big_update'; delete from content_v2_releases where module_id = 3015;", "waits for the big lesson update")   # SQL 280 never ran
        self.waits("delete from app_config where key = 'v2_big_update';", "waits for the big lesson update", B)
        self.waits("update app_config set value = '50' where key = 'cdn_percent';", "not open for everybody", B)
        self.waits("update module_content_versions set version = version + 1;", "old lessons are not complete", B)

    def test_96_percent_takes_only_modules_with_an_old_type(self):
        self.q("update public.kl_app_seen set build = 21 where user_id in (select id from public.profiles limit 2);")
        self.all_nights((A,))
        self.assertEqual(self.slim(), ["3001/v2/r7", "3002/v2/r3"])
        self.assertTrue(any("1 wait: only new lessons" in x for x in self.log), self.log)

    def test_sql_251(self):
        """the TEST file for the founder: every line true, whether the big update (SQL 280) never ran, waits, or is done"""
        self.q("update public.app_config set value = 'false'::jsonb where key like 'slim%';")
        for sql, says in (("delete from public.app_config where key = 'v2_big_update';", "waits for the big lesson update"),
                          ("insert into public.app_config (key, value) values ('v2_big_update', '\"armed\"');", "waits for the big lesson update"),
                          ("update public.app_config set value = '\"done\"' where key = 'v2_big_update';", "3 modules, 0.1 MB|t|ready")):
            self.q(sql)
            out = test_slim.demo_db.psql(self.env, "-f", os.path.join(test_slim.demo_db.SQL, "251_TEST_SLIM_LESSONS.sql"))
            lines = [x for x in out.splitlines() if x.strip()]
            self.assertEqual([x.split("|")[2] for x in lines], ["t"] * 9, out)
            self.assertIn(says, out)

    def test_a_draft_module_is_never_slimmed(self):
        """LP 3028: new type only, draft, not on Cloudflare"""
        self.q("update public.content_v2_releases set state = 'draft', cdn_path = null, cdn_rev = null where module_id = 3015;")
        self.all_nights((A,))
        self.assertEqual(self.slim(), ["3001/v2/r7", "3002/v2/r3"])
        c = self.ctx()
        with self.assertRaisesRegex(core.Refused, "KL009"):
            c.db.call("slim_lesson_lines", A, "3015/v2/r5", 1)

    def test_over_400_mb_the_report_gives_one_line(self):
        self.q("alter table public.learn_lesson_i18n set (autovacuum_enabled = off, toast.autovacuum_enabled = off); alter table public.learn_lesson_i18n disable trigger user; update public.learn_lesson_i18n set body_md = (select string_agg(md5(i || lesson_id::text), '') from generate_series(1, 14000) i);"
               "update public.learn_lesson_i18n set body_md = ''; alter table public.learn_lesson_i18n enable trigger user;")
        size = "select pg_total_relation_size('public.learn_lesson_i18n');"
        text = "select md5(string_agg(t::text, '' order by lesson_id, lang)) from public.learn_lesson_i18n t;"
        for mb, says in ((203, False), (400, False), (401, True)):
            self.log.clear()
            self.q(f"create or replace function public.slim_db_mb() returns numeric language sql stable as 'select {mb}::numeric';")
            self.assertEqual(self.night((A, B), report_only=True), 0, self.log)
            self.assertEqual(sum("OVER 400 MB" in x for x in self.log), int(says), self.log)
        before, same = int(self.q(size)[0]), self.q(text)
        self.q(next(x for x in self.log if "OVER 400 MB" in x).split("seconds): ")[1])     # the line itself works, and changes nothing but the room
        self.assertLess(int(self.q(size)[0]), before - 4_000_000)
        self.assertEqual(self.q(text), same)

    def test_without_sql_252_no_old_lesson_moves(self):
        self.assertEqual(test_slim.demo_db.run_file(self.env, "252_ROLLBACK_SLIM_OLD_V1.sql"), "t")
        rh.switches(self.env, [B], True)
        self.assertEqual(self.night((B,)), 0, self.log)
        self.assertEqual(self.slim(), [])
        self.assertTrue(any("SQL 252 has not run" in x for x in self.log))

    def test_without_sql_250_the_night_goes_on(self):
        self.q("alter function public.slim_lesson_ready(text) rename to x;")
        self.assertEqual(self.night((A, B)), 0, self.log)
        self.assertTrue(any("slim_lesson_ready is not in the database" in x for x in self.log))

    def test_rollbacks(self):
        self.night((A, B))
        for f in ("250_ROLLBACK_SLIM_LESSONS.sql", "252_ROLLBACK_SLIM_OLD_V1.sql"):
            self.assertIn("Undo", test_slim.demo_db.psql(self.env, "-f", os.path.join(test_slim.demo_db.SQL, f)))
        self.undo_all()
        for f in ("252_ROLLBACK_SLIM_OLD_V1.sql", "250_ROLLBACK_SLIM_LESSONS.sql"):
            self.assertEqual(test_slim.demo_db.run_file(self.env, f), "t")
        self.same_as_first(STATE)
        self.q("update public.learn_lesson_i18n set title = title;")                    # editing works as before

    def test_no_backup(self):
        shutil.rmtree(os.path.join(self.store.path, "db-backup"))
        self.assertEqual(self.night((A, B)), 0)
        self.assertEqual((self.slim(), self.state()), ([], {}))
        self.assertIn("no good backup", self.alerts[-1])

    def test_the_job_cannot_write_by_itself(self):
        c = self.ctx()
        for sql in ("update public.learn_lesson_i18n set blocks = null", "insert into public.kl_slim_modules (module_id, part, unit, cells, bytes) values (3001, 'v2', 'x', 1, 1)",
                    "select public._slim_lesson_write('kl_slim_now')", "update public.content_v2_items set body = null", "select public.slim_lesson_ready('slim_lessons')",
                    "select public.slim_lesson_change(null, 'slim_lessons', '3015/v2/r5', 'x')", "select public.slim_lesson_put(null, 'x', '{}')", "select public.slim_lesson_restore(null, 'slim_lessons', 'x')"):
            with self.assertRaisesRegex(pg.PgError, "42501"):
                c.db.tx(sql, how="read write")


class Damage(Base):
    def stops(self, says):
        self.assertEqual(self.night(), 1)
        self.assertEqual((self.slim(), self.halted()), ([], True))
        self.assertIn("STOPPED itself", self.alerts[-1])
        self.assertIn(says, self.alerts[-1])
        self.assertEqual(self.night(), 0)                                               # never again alone
        self.assertEqual(self.slim(), [])
        self.same_as_first(STATE)

    def manifest(self):
        return next(k for k in self.cdn if k.startswith("v2/m/3015/"))

    def chapter(self, change):
        """another chapter file on Cloudflare, with a right checksum: only the comparison with the database can find it"""
        man = json.loads(self.cdn[self.manifest()])
        c = json.loads(self.cdn[man["chapters"]["chapter_01"]["path"]])
        change(c)
        b = demo_lessons.dump(c)
        path = f"v2/b/{demo_lessons.hashlib.sha256(b).hexdigest()}.json"
        self.cdn[path] = b
        man["chapters"]["chapter_01"]["path"] = path
        self.cdn[self.manifest()] = demo_lessons.dump(man)

    def test_another_drawing_on_cloudflare(self):
        self.chapter(lambda c: c["lessons"][0]["i18n"]["ar"]["blocks"].pop())
        self.stops("1 texts on Cloudflare are not equal")

    def test_another_answer_on_cloudflare(self):
        self.chapter(lambda c: c["lessons"][0]["questions"][0].update(correct_index=3))
        self.stops("1 texts on Cloudflare are not equal")

    def test_a_lesson_is_missing_on_cloudflare(self):
        self.chapter(lambda c: c["lessons"].pop())
        self.stops("texts on Cloudflare are not equal")

    def test_damaged_file(self):
        k = next(k for k in self.cdn if k.startswith("v2/b/") and b'"module_id":3015' in self.cdn[k])
        self.cdn[k] = self.cdn[k][:-3]
        self.stops("damaged")

    def test_old_file_list(self):
        self.cdn[self.manifest()] = self.cdn[self.manifest()].replace(b'"rev":5', b'"rev":4')
        self.stops("another version")

    def test_cloudflare_down(self):
        self.cdn = {}
        self.assertEqual(self.night(), 1)
        self.assertEqual((self.slim(), self.halted()), ([], False))
        self.assertIn("goes on by itself", self.alerts[-1])
        self.cdn = dict(self.files)
        self.assertEqual(self.night(), 0, self.log)
        self.assertEqual(self.slim(), ["3015/v2/r5"])

    def test_archive_down_and_damaged(self):
        put = self.store.put

        def down(*_):
            raise r2.StoreError("R2 PUT: HTTP 503")
        self.store.put = down
        self.assertEqual(self.night(), 1)
        self.assertEqual((self.slim(), self.halted()), ([], False))
        self.store.put = lambda k, d: put(k, self.box.seal(self.box.open(d)[:-9]))
        self.stops("archive")

    def changed_meanwhile(self, sql):
        k = SKILLS[A]
        before = k.before
        k.before = lambda *a: (before(*a), self.q("set search_path = public; " + sql))
        try:
            return self.night()
        finally:
            del k.before

    def test_somebody_changes_the_module_at_the_last_moment(self):
        for sql in ("update learn_lesson_i18n set blocks = blocks || '[1]' where lesson_id = 301501", "update learn_lesson_i18n set title = 'x' where lesson_id = 301501", "update learn_questions set correct_index = 3 where lesson_id = 301501",
                    "update learn_cards set hidden = true where lesson_id = 301501"):
            self.setUp()
            self.assertEqual(self.changed_meanwhile(sql), 1, sql)
            self.assertEqual((self.slim(), self.halted()), ([], True), sql)
            self.assertIn("KL006", self.alerts[-1])

    def test_gate_or_switch_closes_at_the_last_moment(self):
        for sql in ("delete from kl_app_seen", "update app_config set value = 'false' where key = 'slim_autopilot'", "update app_config set value = 'false' where key = 'slim_lessons'"):
            self.setUp()
            self.assertEqual(self.changed_meanwhile(sql), 0, (sql, self.log))
            self.assertEqual((self.slim(), self.halted(), self.alerts), ([], False, []), sql)

    def test_two_runs_at_once(self):
        a = self.ctx()
        self.assertTrue(a.db.call("slim_begin", "live", None)["ok"])
        self.assertEqual(self.night(), 0)
        self.assertEqual(self.undo(A, "3015/v2/r5"), 1)
        self.assertEqual((self.slim(), self.state()), ([], {}))

    def test_supabase_goes_away(self):
        for fn, after in (("slim_lesson_change", False), ("slim_lesson_change", True), ("slim_lesson_check", False)):
            self.setUp()
            c = self.ctx()
            call, sent = c.db.call, []

            def cut(f, *a):
                if f != fn or sent:
                    return call(f, *a)
                sent.append(f)
                if after:
                    call(f, *a)
                    c.db.close()
                raise pg.PgError("psql: timeout")
            c.db.call = cut
            self.night(ctx=c)
            self.assertFalse(self.halted())
            self.assertEqual(sent, [fn])
            self.assertEqual(self.night(), 0, self.log)
            rh.next_night(self.env)
            self.assertEqual(self.state("3015/v2/r5"), "done", (fn, after))
            self.undo_all()
            self.same_as_first(STATE)


class Kill(Base):
    def rounds(self, work, check, step=1):
        """Kill before AND after every call to the database, the bucket and Cloudflare; then look and run again."""
        point = 0
        step = int(os.environ.get("KILL_STEP", step))                                    # a slow computer: 7 = every 7th place (before and after calls in turn)
        while True:
            self.tearDown()
            self.setUp()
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

            def arm():
                c.db.tx, c.store.put, c.store.get = wrap(c.db.tx), wrap(c.store.put), wrap(c.store.get)
                c.db.server.send = wrap(c.db.server.send)
                for k in SKILLS.values():
                    k.get = wrap(self.get)
            try:
                work(c, arm)
                return point
            except Killed:
                c.db.close()
            for k in SKILLS.values():
                k.get = self.get
            self.expire_lock()
            check(point)
            point += step

    def after_night(self, skill, unit):
        def check(point):
            self.assertEqual(self.night((skill,)), 0, (point, self.log))
            self.assertEqual((self.slim(), self.halted(skill), self.state()), ([unit], False, {unit: "done"}), point)
            self.assertEqual(self.undo(skill, unit), 0, (point, self.log))
            self.same_as_first(STATE)
        return check

    def test_kill_new_lessons(self):
        n = self.rounds(lambda c, arm: (arm(), core.night(c, [SKILLS[A]])), self.after_night(A, "3015/v2/r5"))
        self.assertGreater(n, 24, 'too few places')

    def test_kill_old_lessons(self):
        n = self.rounds(lambda c, arm: (arm(), core.night(c, [SKILLS[B]])), self.after_night(B, "3001/v1/r41"), step=3)
        self.assertGreater(n, 24, 'too few places')

    def test_kill_undo(self):
        def work(c, arm):
            self.assertEqual(self.night(), 0, self.log)
            arm()
            core.undo(c, list(SKILLS.values()), A, "3015/v2/r5")

        def check(point):
            if self.state("3015/v2/r5") != "undone":
                self.assertEqual(self.slim(), ["3015/v2/r5"])                            # all or nothing
                self.assertEqual(self.undo(A, "3015/v2/r5"), 0, (point, self.log))
            self.same_as_first(STATE)
        self.assertGreater(self.rounds(work, check), 10)


class Small(unittest.TestCase):
    def test_same(self):
        same = sys.modules["skills.lessons"].same
        self.assertTrue(same({"a": [1, None, "x"]}, {"a": [1.0, None, "x"]}))
        for a, b in ((1, True), ({"a": None}, {}), ([1], [1, 2]), ("1", 1), (0, False), (None, False)):
            self.assertFalse(same(a, b), (a, b))


if __name__ == "__main__":
    unittest.main()
