"""Whole chain with made-up data: a local Postgres as "Supabase", a folder as R2, then the restore into a second Postgres.
Run:  python -m unittest tools/backup/test_backup.py   (needs PostgreSQL + gpg; nothing touches the internet)"""
import http.server
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import unittest
from datetime import datetime, timedelta, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import archive as ar  # noqa: E402
import backup as bk  # noqa: E402
import pg  # noqa: E402
import r2  # noqa: E402
import restore_local as rl  # noqa: E402
import setup_secrets as ss  # noqa: E402
from box import Box, BoxError  # noqa: E402

SQL = os.path.join(HERE, "..", "..", "backend", "sql")
NOW = datetime(2026, 12, 27, 1, 40, tzinfo=timezone.utc)
SOURCE = r"""
create role anon nologin; create role authenticated nologin;
create schema extensions; create extension pgcrypto with schema extensions; create schema auth;
create table auth.users (id uuid primary key, email text, raw jsonb, created_at timestamptz default now());
create table auth.sessions (id uuid primary key default gen_random_uuid(), user_id uuid references auth.users(id) on delete cascade, secret text);
create type public.mood as enum ('ok', 'bad');
create table public.profiles (id uuid primary key references auth.users(id) on delete cascade, username text unique, pic bytea, mood public.mood default 'ok',
  low text generated always as (lower(username)) stored, score double precision, gone int);
alter table public.profiles drop column gone; alter table public.profiles enable row level security;
create policy own on public.profiles for select to authenticated using (id = null);
create table public.learn_lessons (id uuid primary key default gen_random_uuid(), module_id int not null, title text);
create table public.learn_cards (id uuid primary key default gen_random_uuid(), lesson_id uuid references public.learn_lessons(id) on delete cascade, front text);
create table public.learn_card_i18n (card_id uuid references public.learn_cards(id) on delete cascade, lang text, front text, primary key (card_id, lang));
create table public.learn_quiz_attempts (id bigint generated always as identity primary key, user_id uuid not null references public.profiles(id) on delete cascade,
  lesson_id uuid references public.learn_lessons(id), ok boolean, created_at timestamptz not null default now());
create table public.study_daily (user_id uuid references public.profiles(id) on delete cascade, day date, xp int, primary key (user_id, day));
create table public.ks_settings (key text primary key, value jsonb);
create table public.empty_one (id int primary key);
create function public.f_xp(u uuid) returns int language sql security definer as 'select 1';
revoke all on function public.f_xp(uuid) from public; grant execute on function public.f_xp(uuid) to authenticated;
insert into auth.users (id, email, raw) select md5(i::text)::uuid, 'made_up_' || i, jsonb_build_object('n', i, 't', E'tab\t "q" \\ \n line') from generate_series(1, 40) i;
insert into auth.sessions (user_id, secret) select id, 'TOKEN_NEVER_SAVED' from auth.users;
insert into public.profiles (id, username, pic, score) select id, 'Élève_فهمت_' || email, decode('00ff0a5c', 'hex'), 1.0/3 from auth.users;
insert into public.learn_lessons (module_id, title) select 3000 + i % 3, 'درس ' || i from generate_series(1, 30) i;
insert into public.learn_cards (lesson_id, front) select id, repeat(title || E'\\frac{a}{b}\n', 20) from public.learn_lessons, generate_series(1, 5);
insert into public.learn_card_i18n select id, 'fr', front from public.learn_cards;
insert into public.learn_quiz_attempts (user_id, lesson_id, ok, created_at) select p.id, (select id from public.learn_lessons limit 1), true, timestamptz '2026-12-20 23:30+00' + d * interval '1 day'
  from public.profiles p, generate_series(0, 5) d;
insert into public.study_daily select id, date '2026-12-20' + d, d from public.profiles, generate_series(0, 6) d;
insert into public.ks_settings values ('a', '{"x": 1}');
"""


def read(path):
    with open(path, "rb") as f:
        return f.read()


class Chain(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.src = rl.Local(55441)
        cls.src.__enter__()
        cls.q(SOURCE)
        for f in ("238_BACKUP_READER.sql", "238_BACKUP_READER.sql"):
            cls.q(read(os.path.join(SQL, f)).decode())
        cls.reader = {**cls.src.env, "PGUSER": "kl_backup"}

    @classmethod
    def tearDownClass(cls):
        cls.src.__exit__()

    def setUp(self):
        self.dir = tempfile.mkdtemp(prefix="kltest")
        self.store = r2.Folder(self.dir)
        self.box = Box("made-up-passphrase-for-tests-only")
        self.log = []

    def tearDown(self):
        self.box.close()
        shutil.rmtree(self.dir, ignore_errors=True)

    @classmethod
    def q(cls, sql, env=None):
        s = pg.Session(env or cls.src.env)
        try:
            return s.run(sql)
        finally:
            s.close()

    def night(self, days=0, **kw):
        return bk.run(self.reader, self.store, self.box, pg.config(), NOW + timedelta(days=days), say=self.log.append, **kw)

    def manifest(self, days=0):
        n = (NOW + timedelta(days=days)).date().isoformat()
        return json.loads(self.box.open(self.store.get(f"{bk.NIGHTS}{n}/manifest.gpg")))

    def back(self, **kw):
        with rl.Local(55442) as local:
            r = rl.restore(self.store, self.box, pg.config(), local, say=self.log.append, **kw)
            s = pg.Session(local.env)
            try:
                r["f"] = s.json("select to_jsonb(has_function_privilege('authenticated', 'public.f_xp(uuid)', 'execute') and not has_function_privilege('anon', 'public.f_xp(uuid)', 'execute'))")[0]
                r["rls"] = s.json("select to_jsonb(relrowsecurity) from pg_class where oid = 'public.profiles'::regclass")[0]
                r["users"] = s.json("select to_jsonb(count(*)) from auth.users")[0]
                r["sessions"] = s.json("select to_jsonb(count(*)) from auth.sessions")[0]
                r["next"] = s.json("insert into public.learn_quiz_attempts (user_id, ok) select id, true from public.profiles limit 1 returning to_jsonb(id)")[0]
                r["maxid"] = s.json("select to_jsonb(max(id)) from public.learn_quiz_attempts")[0]
            finally:
                s.close()
        return r

    def test_1_full_then_small_then_restore(self):
        first = self.night(0)
        # nothing changed: nothing travels except the checksums
        second = self.night(1)
        self.assertLess(second["bytes"], first["bytes"] / 3)
        self.assertTrue(any(", changed: 0, to read: 0.0 MB, shape of the database: same" in x for x in self.log), self.log)
        # one lesson text changes, answers arrive late for an old day, one account is deleted
        self.q("""update public.learn_lessons set title = 'fixed' where id = (select id from public.learn_lessons where module_id = 3001 limit 1);
          insert into public.learn_quiz_attempts (user_id, ok, created_at) select id, false, '2026-12-22 10:00+00' from public.profiles limit 3;
          delete from auth.users where id = md5('7')::uuid;""")
        self.night(2)
        new = [(p["t"], p["k"]) for p in self.manifest(2)["parts"] if p["on"] == "2026-12-29"]
        self.assertIn(("public.learn_lessons", "3001"), new)
        self.assertNotIn(("public.learn_lessons", "3002"), new)
        self.assertNotIn(("public.learn_cards", "3001"), new)
        self.assertIn(("public.learn_quiz_attempts", "2026-12-22"), new)
        self.assertNotIn(("public.learn_quiz_attempts", "2026-12-23"), new)
        r = self.back()
        self.assertTrue(r["ok"], self.log)
        self.assertEqual(r["users"], 39)
        self.assertGreater(r["orphans"], 0)          # the deleted student's old answers do not come back
        self.assertEqual(r["sessions"], 0)           # login tokens are never in a backup
        self.assertTrue(r["f"] and r["rls"])         # rights and student rules come back
        self.assertEqual(r["next"], r["maxid"])      # numbering goes on after the last row
        # the older night still restores as it was
        old = self.back(night="2026-12-27")
        self.assertTrue(old["ok"], self.log)
        self.assertEqual(old["users"], 40)
        text = "\n".join(self.log)
        for secret in ("made_up_", "فهمت", "TOKEN", "درس", "made-up-passphrase"):
            self.assertNotIn(secret, text)

    def test_2_nothing_readable_in_the_store(self):
        self.night(0)
        blob = b"".join(read(os.path.join(d, f)) for d, _, fs in os.walk(self.dir) for f in fs)
        for word in (b"made_up_", b"profiles", b"TOKEN_NEVER_SAVED", "درس".encode()):
            self.assertNotIn(word, blob)
        m = self.manifest()
        self.assertNotIn("auth.sessions", {p["t"] for p in m["parts"]})
        self.assertIn("public.ks_settings", {p["t"] for p in m["parts"]})
        wrong = Box("another-passphrase-also-long-enough")
        try:
            with self.assertRaises(BoxError):
                wrong.open(self.store.get(self.store.list(bk.NIGHTS)[0]))
        finally:
            wrong.close()

    def test_3_damage_is_found(self):
        self.night(0)
        m = self.manifest()
        a, b = [p for p in m["parts"] if p["t"] == "public.study_daily"][:2]
        self.store.put(a["key"], self.store.get(b["key"]))
        with self.assertRaises(bk.Stop):
            self.back()

    def test_4_old_backups_go_needed_parts_stay(self):
        self.night(0)
        for d in (1, 2, 3, 4, 5, 6, 7, 8):
            self.night(d)
        self.night(20)
        names = bk.night_names(self.store)
        self.assertEqual(names[-1], "2027-01-16")
        self.assertEqual(len(names), 7)              # after a long break: the 7 newest stay, not only the ones of 14 days
        self.assertNotIn("2026-12-27", names)
        self.assertTrue(self.back()["ok"], self.log)

    def test_5_budget_students_first(self):
        self.night(0)
        self.q("update public.learn_cards set front = front || '.'; update public.ks_settings set value = '{\"x\": 2}'")
        r = self.night(1, budget=1000)
        self.assertTrue(any("wait for a later backup" in n for n in r["notes"]))
        parts = self.manifest(1)["parts"]
        self.assertTrue(all(p["late"] for p in parts if p["t"] == "public.learn_cards"))
        self.assertTrue([p for p in parts if p["t"] == "public.ks_settings" and p["on"] == "2026-12-28"])
        self.assertTrue(self.back()["ok"], self.log)
        self.night(2)
        self.assertFalse([p for p in self.manifest(2)["parts"] if p["late"]])

    def test_6_it_refuses_instead_of_saving_half(self):
        self.q("create role half login; grant select on all tables in schema public to half; grant usage on schema auth to half; grant select on all tables in schema auth to half; grant usage on schema public to half")
        with self.assertRaises(pg.PgError):          # a user under student rules (RLS) would miss rows: error, not a small backup
            bk.run({**self.src.env, "PGUSER": "half"}, self.store, self.box, pg.config(), NOW, say=self.log.append)
        self.q("create table public.shut (id int)")
        with self.assertRaises(bk.Stop):
            bk.run({**self.src.env, "PGUSER": "half"}, self.store, self.box, pg.config(), NOW, say=self.log.append)
        self.q("drop table public.shut")
        self.assertEqual(self.store.list(bk.NIGHTS), [])

    def test_7_the_user_cannot_write(self):
        for sql in ("delete from public.ks_settings", "begin read write; delete from public.ks_settings", "create table public.x (i int)"):
            with self.assertRaises(pg.PgError):
                self.q(sql + ";", self.reader)

    def test_8_sql_files_and_scrambled_password(self):
        def psql(f):
            r = subprocess.run([pg.tool("psql"), "-X", "-A", "-t", "-f", os.path.join(SQL, f)], env={**os.environ, **self.src.env}, capture_output=True, text=True)
            return r.stdout + r.stderr
        self.assertIn("t|f|t|t", psql("238_BACKUP_READER.sql"))
        self.assertIn("ALL 4 PASSED", psql("239_TEST_BACKUP_READER.sql"))
        self.assertIn("t", psql("238_ROLLBACK_BACKUP_READER.sql").splitlines())
        self.assertIn("t", psql("238_ROLLBACK_BACKUP_READER.sql").splitlines())
        self.assertIn("T1 FAILED", psql("239_TEST_BACKUP_READER.sql"))
        self.assertIn("t|f|t|t", psql("238_BACKUP_READER.sql"))
        # the scrambled line of setup_secrets.py really opens the door for that password only
        self.q(f"alter role kl_backup with login password '{ss.scram('made-up-pw_1')}';")
        hba = os.path.join(self.src.data, "pg_hba.conf")
        old = read(hba).decode()
        try:
            with open(hba, "w") as f:
                f.write("host all kl_backup 127.0.0.1/32 scram-sha-256\n" + old)
            self.q("select pg_reload_conf();")
            import time
            time.sleep(1)
            self.q("select 1;", {**self.reader, "PGPASSWORD": "made-up-pw_1"})
            with self.assertRaisesRegex(pg.PgError, "wrong password|28P01"):
                self.q("select 1;", {**self.reader, "PGPASSWORD": "other"})
        finally:
            with open(hba, "w") as f:
                f.write(old)
            self.q("select pg_reload_conf();")


    def test_9_archive_check_then_sql_only(self):
        self.q("""insert into public.learn_quiz_attempts (user_id, ok, created_at) select id, true, timestamptz '2026-08-30 12:00+00' + d * interval '1 day' from public.profiles, generate_series(0, 4) d;
          insert into public.learn_quiz_attempts (user_id, ok, created_at) select id, true, '2026-09-29 12:00+00' from public.profiles;""")
        count = "select count(*) from public.learn_quiz_attempts"
        before = int(self.q(count + ";")[0])
        self.night(0)
        go = lambda **k: ar.run(self.reader, self.store, self.box, pg.config(), NOW, say=self.log.append, **k)  # noqa: E731
        dry = go()
        users = int(self.q("select count(*) from public.profiles;")[0])
        # 27 Dec - 90 days = 28 Sep: August is ready, September (last day 30 Sep) is not
        self.assertEqual([(x["month"], x["rows"]) for x in dry], [("2026-08", 2 * users)])
        self.assertEqual(self.store.list(r2.COLD), [])
        out = go(write=True, sql_dir=self.dir)
        self.assertEqual(len(self.store.list(r2.COLD)), 2)
        self.assertEqual(int(self.q(count + ";")[0]), before)          # nothing deleted by the program
        with self.assertRaises(r2.StoreError):
            self.store.delete(out[0]["key"])
        sql = read(out[0]["sql"]).decode()
        with self.assertRaises(pg.PgError):                            # the backup user cannot run it
            self.q(sql, self.reader)
        self.q("update public.learn_quiz_attempts set ok = false where id = (select min(id) from public.learn_quiz_attempts where created_at < '2026-09-01')")
        with self.assertRaises(pg.PgError):                            # one changed row: it stops
            self.q(sql)
        self.assertEqual(int(self.q(count + ";")[0]), before)
        self.assertEqual(go(), [])                                     # and the month waits for a new backup
        self.q("update public.learn_quiz_attempts set ok = true where created_at < '2026-09-01'")
        self.assertEqual(self.q(sql)[-1], f"{2 * users}|0")
        self.assertEqual(int(self.q(count + ";")[0]), before - 2 * users)
        # the archive file alone gives the rows back
        self.q("create table public.back (like public.learn_quiz_attempts)")
        f = os.path.join(self.dir, "back").replace("\\", "/")
        with open(f, "wb") as fh:
            fh.write(self.box.open(self.store.get(out[0]["key"])))
        s = pg.Session(self.src.env)
        s.run(f"\\copy public.back from '{f}'")
        self.assertEqual(int(s.run("select count(*) from public.back where ok and created_at < '2026-09-01';")[0]), 2 * users)
        s.run("drop table public.back;")
        s.close()


class Web(unittest.TestCase):
    """R2 client and the "is it private" check against a small fake server."""

    def setUp(self):
        t = self
        t.files, t.api, t.auth = {}, {}, []

        class H(http.server.BaseHTTPRequestHandler):
            def log_message(self, *_):
                pass

            def _go(self):
                path, _, query = self.path.partition("?")
                body = self.rfile.read(int(self.headers.get("content-length") or 0))
                t.auth.append(self.headers.get("authorization", ""))
                code, out = 200, b""
                if path.startswith("/accounts/"):
                    code, out = t.api.get(path.rsplit("/", 1)[1], (404, b"{}"))
                elif self.command == "PUT":
                    t.files[path] = body
                elif self.command == "DELETE":
                    t.files.pop(path, None)
                elif query:
                    keys = sorted(k[len("/kl-db-backup/"):] for k in t.files)
                    first = "continuation-token" not in query
                    part = keys[:1] if first else keys[1:]
                    out = ("<ListBucketResult xmlns='x'>" + "".join(f"<Contents><Key>{k}</Key></Contents>" for k in part)
                           + ("<IsTruncated>true</IsTruncated><NextContinuationToken>n</NextContinuationToken>" if first and len(keys) > 1 else "<IsTruncated>false</IsTruncated>") + "</ListBucketResult>").encode()
                elif path in t.files:
                    out = t.files[path]
                else:
                    code = 404
                self.send_response(code)
                self.send_header("content-length", str(len(out)))
                self.end_headers()
                self.wfile.write(out)
            do_GET = do_PUT = do_DELETE = _go

        self.srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
        threading.Thread(target=self.srv.serve_forever, daemon=True).start()
        self.base = f"http://127.0.0.1:{self.srv.server_port}"

    def tearDown(self):
        self.srv.shutdown()
        self.srv.server_close()

    def test_store(self):
        s = r2.R2("acc", "id", "secret", base=self.base)
        for n in ("a", "b", "c"):
            s.put(bk.PARTS + n, n.encode())
        self.assertEqual(s.list(bk.PARTS), [bk.PARTS + n for n in "abc"])
        self.assertEqual(s.get(bk.PARTS + "b"), b"b")
        s.delete(bk.PARTS + "a")
        self.assertEqual(len(s.list(bk.PARTS)), 2)
        with self.assertRaises(r2.StoreError) as e:
            s.get(bk.PARTS + "a")
        self.assertNotIn("secret", str(e.exception))
        for bad in ("v1/lessons/x", "db-backup/v1/../x"):
            for f in (s.get, s.delete, s.list):
                with self.assertRaises(r2.StoreError):
                    f(bad)
        self.assertTrue(all(a.startswith("AWS4-HMAC-SHA256 Credential=id/") for a in self.auth))

    def test_private_or_refuse(self):
        def ok(x):
            return 200, json.dumps({"success": True, "result": x}).encode()
        def go():
            r2.check_private("acc", "tok", base=self.base)
        with self.assertRaisesRegex(r2.StoreError, "REFUSED.*404"):
            go()
        self.api = {"managed": ok({"enabled": False}), "custom": ok({"domains": []})}
        go()
        for bad in ({"managed": ok({"enabled": True})}, {"managed": ok({})}, {"custom": ok({"domains": [{"domain": "x"}]})}, {"custom": ok({})}, {"custom": (403, b"{}")}, {"managed": (200, b"?")}):
            keep, self.api = self.api, {**self.api, **bad}
            with self.assertRaisesRegex(r2.StoreError, "REFUSED"):
                go()
            self.api = keep


if __name__ == "__main__":
    unittest.main()
