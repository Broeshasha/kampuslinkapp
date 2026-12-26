"""Restores a backup into a THROW-AWAY Postgres on this computer (or the GitHub runner), checks it, and deletes it again.

  python tools/backup/restore_local.py [--night 2026-12-27] [--port 55439] [--keep]

It starts its own empty Postgres in a new folder and only ever talks to that one (127.0.0.1). It has no way to reach Supabase.
Checks: sha256 of every file; rows + checksum of every part, computed again by the restored database and compared with what
Supabase computed that night; then indexes, unique keys and links between tables are built (that fails if data is missing).
Prints totals and table names only. Needs the backup secrets of R2 + the passphrase in the environment, or asks (nothing is shown).
"""
import argparse
import getpass
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import backup as bk  # noqa: E402
import pg  # noqa: E402
import r2  # noqa: E402
from box import Box, BoxError  # noqa: E402

EXISTS = re.compile(r"already exists")


class Local:
    """Our own Postgres: new folder, 127.0.0.1 only, always stopped and deleted (unless keep)."""

    def __init__(self, port, keep=False, base=None):
        self.port, self.keep = str(port), keep
        self.dir = tempfile.mkdtemp(prefix="klrestore", dir=base)
        self.data = os.path.join(self.dir, "data")
        self.env = {"PGHOST": "127.0.0.1", "PGPORT": self.port, "PGUSER": "postgres", "PGDATABASE": "restored", "PGPASSWORD": "", "PGSSLMODE": "disable"}
        self.up = False

    def _t(self, name, *args):
        r = subprocess.run([pg.tool(name), *args], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env={**os.environ, **self.env})
        if r.returncode:
            raise bk.Stop(f"local {name} failed")

    def __enter__(self):
        try:
            self._t("initdb", "-D", self.data, "-U", "postgres", "-A", "trust", "-E", "UTF8", "--locale=C", "-N")
            with open(os.path.join(self.data, "postgresql.conf"), "a", encoding="utf-8") as f:
                f.write(f"\nport = {self.port}\nlisten_addresses = '127.0.0.1'\nunix_socket_directories = ''\nfsync = off\nshared_buffers = 64MB\n")
            self._t("pg_ctl", "-D", self.data, "-w", "-l", os.path.join(self.dir, "log"), "start")
            self.up = True
            self._t("createdb", "-T", "template0", "restored")
        except BaseException:
            self.__exit__()
            raise
        return self

    def __exit__(self, *_):
        if self.keep:
            print(f"kept: port {self.port}, folder {self.dir} (delete it yourself: it holds student data)")
            return
        if self.up:
            subprocess.run([pg.tool("pg_ctl"), "-D", self.data, "-m", "immediate", "-w", "stop"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            self.up = False
        shutil.rmtree(self.dir, ignore_errors=True)


def pg_restore(env, path, section):
    """Runs one section; gives the error lines (ERROR line only: the DETAIL line can hold a value of a row)."""
    r = subprocess.run([pg.tool("pg_restore"), "--no-owner", f"--section={section}", "-d", "restored", path],
                       env={**os.environ, **env}, capture_output=True, text=True, encoding="utf-8", errors="replace")
    errs = re.findall(r"ERROR:\s+(.*)", r.stderr)
    if r.returncode and not errs:
        raise bk.Stop(f"pg_restore could not read the shape file ({section})")
    return [e for e in errs if not EXISTS.search(e)]


def restore(store, box, conf, local, night=None, say=print):
    nights = bk.night_names(store)
    night = night or (nights[-1] if nights else None)
    if night not in nights:
        raise bk.Stop("no backup of that night")
    m = json.loads(box.open(store.get(f"{bk.NIGHTS}{night}/manifest.gpg")))
    say(f"backup of {night}: {len(m['parts'])} parts, {sum(p['size'] for p in m['parts']) / 1e6:.1f} MB unpacked")

    def fetch(info):
        raw = box.open(store.get(info["key"]))
        if hashlib.sha256(raw).hexdigest() != info["sha"]:
            raise bk.Stop("a file of the backup is damaged (sha256 differs)")
        return raw

    s = pg.Session(local.env)
    problems, away = [], []
    try:
        s.run(pg.SETTINGS)
        for role in m["roles"]:
            if role != "postgres":
                s.run(f"create role {pg.ident(role)} nologin;")
        have = set(s.json("select to_jsonb(name) from pg_available_extensions"))
        for name, schema in m["extensions"]:
            if name in have and name != "plpgsql":
                s.run(f"create schema if not exists {pg.ident(schema)}; create extension if not exists {pg.ident(name)} with schema {pg.ident(schema)} cascade;")
            elif name not in have:
                away.append(name)
        shape = os.path.join(local.dir, "shape")
        with open(shape, "wb") as f:
            f.write(fetch(m["shape"]))
        pre = pg_restore(local.env, shape, "pre-data")
        there = {x[0]: x[1] for x in s.json(bk.TABLES)}
        rules = bk.rules_for([[t, c, True] for t, c in m["types"].items()], conf)
        by_table = {}
        for p in m["parts"]:
            by_table.setdefault(p["t"], []).append(p)
        rows, skipped = 0, []
        for t, parts in sorted(by_table.items()):
            if t not in there:                       # a table that belongs to an extension this computer does not have (pg_cron)
                skipped.append(t)
                if t.split(".")[0] in ("public", "auth", "storage"):
                    problems.append(f"{t}: the table could not be made")
                for p in parts:
                    fetch(p)
                continue
            for p in parts:
                f = os.path.join(local.dir, "part").replace("\\", "/")
                with open(f, "wb") as fh:
                    fh.write(fetch(p))
                s.run(f"\\copy {pg.full(t)} ({', '.join(pg.ident(c) for c in p['cols'])}) from '{f}'")
                os.remove(f)
                rows += p["n"]
            s.run(f"analyze {pg.full(t)};")
        ok = bad = 0
        for t, parts in sorted(by_table.items()):
            if t in skipped:
                continue
            got = {k: (n, h) for k, n, h, _ in s.json(pg.sums_sql(t, rules[t]))}
            for p in parts:
                # a "late" lesson part was cut with the older lesson list: its file is checked by sha256, its rows by the total
                if got.get(p["k"]) == (p["n"], p["h"]):
                    ok += 1
                elif not p.get("late"):
                    bad += 1
                    problems.append(f"{t}: a part differs")
            if sum(p["n"] for p in parts) != sum(n for n, _ in got.values()):
                problems.append(f"{t}: row count differs")
        say(f"loaded {rows} rows in {len(by_table) - len(skipped)} tables; parts equal to Supabase: {ok}, different: {bad}")
        orphans = 0
        for t, ref, cols, rcols in m["links"]:       # old answers of accounts deleted since: never come back
            if (rules.get(t) or {}).get("by") == "day" and t in there and ref in there:
                on = " and ".join(f"r.{pg.ident(b)} = t.{pg.ident(a)}" for a, b in zip(cols, rcols))
                notnull = " and ".join(f"t.{pg.ident(a)} is not null" for a in cols)
                orphans += s.json(f"with d as (delete from {pg.full(t)} t where {notnull} and not exists (select 1 from {pg.full(ref)} r where {on}) returning 1) select to_jsonb(count(*)) from d")[0]
        for q, v in m["sequences"]:
            sch, name = q.split(".", 1)
            if s.json(f"select to_jsonb(exists (select 1 from pg_sequences where schemaname = {pg.lit(sch)} and sequencename = {pg.lit(name)}))")[0]:
                s.run(f"do $$ begin perform setval({pg.lit(pg.full(q))}::regclass, {int(v)}); end $$;")
        post = pg_restore(local.env, shape, "post-data")
        keys = s.json("select jsonb_build_array(count(*) filter (where contype in ('p','u')), count(*) filter (where contype = 'f' and convalidated)) from pg_constraint where connamespace <> 'pg_catalog'::regnamespace")[0]
    finally:
        s.close()
    # an error that comes only from an extension missing here is information; an error about data is a failure
    for e in pre + post:
        (problems if re.search(r"foreign key|unique|duplicate|check constraint|null value", e) else away).append(e[:160])
    say(f"built: {keys[0]} unique keys, {keys[1]} links between tables; old rows of deleted accounts left out: {orphans}")
    if skipped:
        say(f"checked but not loaded (needs a Supabase extension): {', '.join(skipped)}")
    for x in sorted(set(away)):
        say(f"note, not available on this computer: {x}")
    for x in sorted(set(problems)):
        say(f"PROBLEM: {x}")
    say("RESTORE TEST: " + ("FAILED" if problems else "PASSED"))
    return {"ok": not problems, "rows": rows, "parts_ok": ok, "orphans": orphans, "problems": problems, "night": night}


def main():
    a = argparse.ArgumentParser()
    a.add_argument("--night")
    a.add_argument("--port", type=int, default=55439)
    a.add_argument("--keep", action="store_true")
    a = a.parse_args()
    env = dict(os.environ)
    if sys.stdin.isatty():
        for n in ("CLOUDFLARE_ACCOUNT_ID", "BACKUP_R2_ACCESS_KEY_ID", "BACKUP_R2_SECRET", "BACKUP_PASSPHRASE"):
            env[n] = env.get(n) or getpass.getpass(f"{n} (right-click = paste, nothing is shown): ")
    box = None
    try:
        box = Box(env.get("BACKUP_PASSPHRASE", "").strip())
        store = r2.R2(env["CLOUDFLARE_ACCOUNT_ID"], env["BACKUP_R2_ACCESS_KEY_ID"], env["BACKUP_R2_SECRET"])
        with Local(a.port, a.keep) as local:
            return 0 if restore(store, box, pg.config(), local, a.night)["ok"] else 1
    except (bk.Stop, pg.PgError, r2.StoreError, BoxError) as e:
        print(f"RESTORE TEST FAILED: {e}")
    except Exception as e:
        print(f"RESTORE TEST FAILED: {type(e).__name__}")
    finally:
        if box:
            box.close()
    return 1


if __name__ == "__main__":
    sys.exit(main())
