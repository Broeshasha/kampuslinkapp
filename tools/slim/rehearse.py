"""Full rehearsal on a THROW-AWAY COPY: restore the newest backup, let every skill work, undo everything, compare with the original.

  python tools/slim/rehearse.py            the real nightly backup (needs the backup secrets to READ it), copy on this computer / runner only
  python tools/slim/rehearse.py --demo     made-up data, no internet

It has no way to reach Supabase: it only gets the address of its own Postgres on 127.0.0.1. The copy, its own backup and its archive are in a
temporary folder that is deleted at the end. Prints totals and table names only.
"""
import argparse
import json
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


def server(env):
    """Stands for Supabase's server interface: the same program code (core.Rest), but the request ends in this local Postgres, as service_role.
    Like the real one: named arguments, one transaction, error = JSON with the code. The real address and key are not known here."""
    def send(url, headers, body):
        fn, args = url.rsplit("/", 1)[1], json.loads(body)

        def value(name, v):
            if v is None:
                return "null"
            if name == "p_cols":
                return f"array(select jsonb_array_elements_text({pg.lit(json.dumps(v))}::jsonb))"
            return pg.lit(v if isinstance(v, str) else json.dumps(v, ensure_ascii=False))
        s = pg.Session(env)
        try:
            s.run("begin; set local role service_role;")
            out = s.run(f"select to_jsonb(public.{fn}({', '.join(f'{k} => {value(k, v)}' for k, v in args.items())}));")
            s.run("commit;")
            return 200, out[0].encode("utf-8")
        except pg.PgError as e:
            code = str(e).rsplit(" ", 1)[-1]
            return (404, b'{"code": "PGRST202"}') if code == "42883" else (400, json.dumps({"code": code}).encode())
        finally:
            s.close()
    return core.Rest("http://127.0.0.1", "made-up-key", send)


def switches(env, skills, on):
    keys = ", ".join(pg.lit(k) for k in ["slim_autopilot", *skills])
    run_sql(env, f"update public.app_config set value = '{'true' if on else 'false'}'::jsonb where key in ({keys});")


def answers(env):
    """What the live functions see of all answers: [numbers per question after a refresh, who answered what, who studied which subject]. Rolled back.
    Before SQL 260 is there: None."""
    if run_sql(env, "select to_regclass('public.kl_answer_memory') is null;") == ["t"]:
        return None
    s = pg.Session(env)
    try:
        s.run("begin;")
        s.run("select public._refresh_question_stats();")
        out = [s.run(q)[0] for q in (
            "select md5(coalesce(string_agg(question_id || ':' || n || ':' || wrong, ',' order by question_id), '')) from public.kl_question_stats;",
            "select md5(coalesce(string_agg(u || ':' || q, ',' order by u, q), '')) from (select user_id as u, question_id as q from public.learn_quiz_attempts union select user_id, abs(x) from public.kl_answer_memory, unnest(q) x) z;",
            "select md5(coalesce(string_agg(u || ':' || m, ',' order by u, m), '')) from (select a.user_id as u, l.module_id as m from public.learn_quiz_attempts a join public.learn_lessons l on l.id = a.lesson_id "
            "union select k.user_id, x from public.kl_answer_memory k, public._answer_left_modules(k.user_id) x) z;")]
        s.run("rollback;")
        return out
    finally:
        s.close()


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
    alerts, seen = [], answers(env)

    def ctx(log):
        return core.Ctx(reader(env), server(env), store, box, datetime.now(timezone.utc), say=log, alert=alerts.append)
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
    seen_after = answers(env)
    if seen:
        same = [a == b for a, b in zip(seen, seen_after)]
        used = _json(env, "select to_jsonb(count(*)) from (select 1 from public.kl_answer_memory limit 1) z")[0]
        say(f"answers: numbers per question {'the same' if same[0] else 'DIFFERENT'}, answered questions {'the same' if same[1] else 'DIFFERENT'}, subjects {'the same' if same[2] else 'DIFFERENT'}; memory used: {'yes' if used else 'no'}")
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
    ok = seen == seen_after and not differ and not alerts and set(before) == set(before_all)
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
