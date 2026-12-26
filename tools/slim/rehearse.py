"""Full rehearsal on a THROW-AWAY COPY: restore the newest backup, let every skill work, undo everything, compare with the original.

  python tools/slim/rehearse.py            the real nightly backup (needs the backup secrets to READ it), copy on this computer / runner only
  python tools/slim/rehearse.py --demo     made-up data, no internet

It has no way to reach Supabase: it only gets the address of its own Postgres on 127.0.0.1. The copy, its own backup and its archive are in a
temporary folder that is deleted at the end. Prints totals and table names only.
"""
import argparse
import os
import shutil
import sys
import tempfile
from datetime import datetime, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import core  # noqa: E402
import demo_db  # noqa: E402
import pg  # noqa: E402
import restore_local as rl  # noqa: E402
from core import bk, r2  # noqa: E402

# what the autopilot writes itself; everything else must come back exactly
OWN = ("public.kl_slim_", "public.kl_archive_numbers")
NIGHTS = 60


def run_sql(env, sql):
    s = pg.Session(env)
    try:
        return s.run(sql)
    finally:
        s.close()


def fingerprint(env):
    """{table: (rows, checksum of every row in any order)} of the whole database."""
    s = pg.Session(env)
    try:
        s.run(pg.SETTINGS)
        names = [x[0] for x in s.json(bk.TABLES) if not x[0].startswith(("information_schema.", *OWN))]
        return {t: tuple(s.json(pg.sums_sql(t, None))[0][1:3]) if s.json(f"select to_jsonb(exists (select 1 from only {pg.full(t)}))")[0] else (0, None) for t in names}
    finally:
        s.close()


def reader(env):
    return {**env, "PGUSER": "kl_backup"}


def switches(env, skills, on):
    keys = ", ".join(pg.lit(k) for k in ["slim_autopilot", *skills])
    run_sql(env, f"update public.app_config set value = '{'true' if on else 'false'}'::jsonb where key in ({keys});")


def next_night(env):
    """The night limits look 20 hours back: on the copy we move the clock of the journal."""
    run_sql(env, "update public.kl_slim_steps set changed_at = changed_at - interval '1 day' where changed_at is not null;")


def rehearse(env, box, skills, folder, say=print):
    """env = owner of the copy. Gives True when every table is identical after the undo."""
    for k in skills:
        k.prepare_copy(lambda sql: run_sql(env, sql))
    store, now = r2.Folder(folder), datetime.now(timezone.utc)
    bk.run(reader(env), store, box, pg.config(), now, say=lambda *_: None)
    names = [k.name for k in skills]
    before_all = fingerprint(env)
    run_sql(env, "update public.kl_slim_skills set halted = false;")
    switches(env, names, True)
    before = fingerprint(env)                                 # with the switches on: they are rows too
    alerts = []

    def ctx(log):
        return core.Ctx(reader(env), store, box, datetime.now(timezone.utc), say=log, alert=alerts.append)
    for n in range(NIGHTS):
        c = ctx(say if n == 0 else lambda *_: None)
        try:
            if core.night(c, skills):
                say("REHEARSAL: a night failed")
                return False
        finally:
            c.db.close()
        done = run_sql(env, "select to_jsonb(coalesce(sum((summary -> 'skills' -> k ->> 'units')::int), 0)) from (select summary from public.kl_slim_runs order by id desc limit 1) r, jsonb_object_keys(summary -> 'skills') k;")
        if done == ["0"]:
            break
        next_night(env)
    after = fingerprint(env)
    changed = sorted(t for t in before if after.get(t) != before[t])
    steps = [tuple(x) for x in _json(env, "select jsonb_build_array(skill, unit, rows_n) from public.kl_slim_steps where state = 'done' order by id desc")]
    say(f"worked: {n + 1} nights, {len(steps)} units, {sum(x[2] for x in steps)} rows; tables changed: {', '.join(changed) or 'none'}")
    for skill, unit, _ in steps:
        c = ctx(lambda *_: None)
        try:
            if core.undo(c, skills, skill, unit):
                say(f"REHEARSAL: undo of {unit} failed")
                return False
        finally:
            c.db.close()
    back = fingerprint(env)
    differ = sorted(t for t in set(before) | set(back) if back.get(t) != before.get(t))
    switches(env, names, False)
    say(f"undone: {len(steps)} units; tables compared with the original: {len(before)}, different: {len(differ)} {' '.join(differ)}")
    if alerts:
        say(f"REHEARSAL: {len(alerts)} unexpected alerts")
    ok = not differ and not alerts and set(before) == set(before_all)
    if not steps:
        say("note: no skill had work on this copy")
    say("REHEARSAL: " + ("PASSED, identical" if ok else "FAILED"))
    return ok


def _json(env, q):
    s = pg.Session(env)
    try:
        return s.json(q)
    finally:
        s.close()


def main():
    a = argparse.ArgumentParser()
    a.add_argument("--demo", action="store_true")
    a.add_argument("--port", type=int, default=55446)
    a.add_argument("--only", help="one skill, e.g. slim_raw")
    a = a.parse_args()
    folder, box = tempfile.mkdtemp(prefix="klreh"), None
    try:
        box = core.Box(os.environ["BACKUP_PASSPHRASE"].strip() if not a.demo else "made-up-passphrase-for-tests-only")
        with rl.Local(a.port) as local:
            if a.demo:
                demo_db.build(local, slim=False)
            else:
                store = r2.R2(os.environ["CLOUDFLARE_ACCOUNT_ID"], os.environ["BACKUP_R2_ACCESS_KEY_ID"], os.environ["BACKUP_R2_SECRET"])
                if not rl.restore(store, box, pg.config(), local)["ok"]:
                    return 1
                demo_db.run_file(local.env, "238_BACKUP_READER.sql")
            # always the SQL of this folder: the rehearsal tests the files we have, not only what production already runs
            for f in demo_db.slim_files():
                print(f"{f}: {demo_db.run_file(local.env, f)[:80]}")
            skills = [k for k in core.skills() if not a.only or k.name == a.only]
            return 0 if rehearse(local.env, box, skills, folder) else 1
    except (bk.Stop, pg.PgError, r2.StoreError, core.BoxError, core.Refused) as e:
        print(f"REHEARSAL FAILED: {e}")
    except Exception as e:
        print(f"REHEARSAL FAILED: {type(e).__name__}")
    finally:
        if box:
            box.close()
        shutil.rmtree(folder, ignore_errors=True)
    return 1


if __name__ == "__main__":
    sys.exit(main())
