"""Nightly private backup of the database (founder order 26 Dec 2026). How it works, restore, limits: README.md here.

  python tools/backup/backup.py            the real run
  python tools/backup/backup.py --plan     reads sizes only: says how much would travel, saves nothing

Every table is cut in parts (whole table / one day / one module). The SERVER computes a checksum per part; only parts whose
checksum changed since the last backup travel. A night = one manifest that names every part needed for a full restore.
LOGS ARE PUBLIC: this program prints totals only. No rows, no names, no ids, no addresses, no counts per student.
Read only: one READ ONLY transaction; there is no write or delete on the database anywhere in this file.
"""
import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
from datetime import date, datetime, timedelta, timezone

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pg  # noqa: E402
import r2  # noqa: E402
from box import Box, BoxError  # noqa: E402

KEEP_NIGHTS = 14
MIN_NIGHTS = 7                  # never fewer than this many backups, even when the job was broken for weeks
MONTH_BUDGET = 500_000_000      # bytes out of Supabase in 30 days (plan: 5 GB)
SHRUNK_WAIT_DAYS = 30           # an old day that only LOST rows (a deleted account) is read again after this many days
NIGHTS, PARTS = r2.ROOT + "nights/", r2.ROOT + "parts/"

TABLES = """select jsonb_build_array(n.nspname || '.' || c.relname,
  (select jsonb_agg(jsonb_build_array(a.attname, format_type(a.atttypid, a.atttypmod)) order by a.attnum) from pg_attribute a
    where a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped and a.attgenerated = ''),
  has_schema_privilege(n.oid, 'USAGE') and has_table_privilege(c.oid, 'SELECT'))
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
 where c.relkind = 'r' and c.relpersistence = 'p' and n.nspname !~ '^pg_' order by 1"""

# everything that makes the "shape" of the database; when this text sum is the same, the shape file of the last backup is still right
SHAPE = """select to_jsonb(md5(string_agg(x, '|' order by x))) from (
  select md5(p.oid::regprocedure::text || pg_get_functiondef(p.oid) || coalesce(p.proacl::text, '')) from pg_proc p where p.pronamespace = any(%(ns)s) and p.prokind in ('f', 'p')
  union all select md5(c.oid::regclass::text || c.relkind::text || c.relrowsecurity::text || coalesce(c.relacl::text, '') || coalesce(c.reloptions::text, '')) from pg_class c where c.relnamespace = any(%(ns)s)
  union all select md5(a.attrelid::regclass::text || a.attnum || a.attname || a.attisdropped || format_type(a.atttypid, a.atttypmod) || a.attnotnull || coalesce(a.attacl::text, '') || coalesce(pg_get_expr(d.adbin, d.adrelid), ''))
    from pg_attribute a join pg_class c on c.oid = a.attrelid left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum where c.relnamespace = any(%(ns)s) and a.attnum > 0
  union all select md5(conrelid::regclass::text || conname || pg_get_constraintdef(oid)) from pg_constraint where connamespace = any(%(ns)s)
  union all select md5(pg_get_indexdef(i.indexrelid)) from pg_index i join pg_class c on c.oid = i.indrelid where c.relnamespace = any(%(ns)s)
  union all select md5(pg_get_triggerdef(t.oid) || t.tgenabled::text) from pg_trigger t join pg_class c on c.oid = t.tgrelid where c.relnamespace = any(%(ns)s) and not t.tgisinternal
  union all select md5(pg_get_viewdef(c.oid)) from pg_class c where c.relnamespace = any(%(ns)s) and c.relkind in ('v', 'm')
  union all select md5(p.polrelid::regclass::text || p.polname || p.polcmd::text || p.polpermissive::text || p.polroles::text || coalesce(pg_get_expr(p.polqual, p.polrelid), '') || coalesce(pg_get_expr(p.polwithcheck, p.polrelid), ''))
    from pg_policy p join pg_class c on c.oid = p.polrelid where c.relnamespace = any(%(ns)s)
  union all select md5(t.oid::regtype::text || t.typtype::text || coalesce((select string_agg(e.enumlabel, ',' order by e.enumsortorder) from pg_enum e where e.enumtypid = t.oid), '')) from pg_type t where t.typnamespace = any(%(ns)s)
) z(x)"""


class Stop(Exception):
    """Text safe for a public log."""


def rules_for(tables, conf):
    """The split rule of each table; a rule that does not fit the real columns is ignored (the table is then saved whole)."""
    out = {}
    names = {t for t, _, _ in tables}
    for t, cols, _ in tables:
        rule = conf["split"].get(t)
        types = dict(cols or [])
        if rule and rule["by"] == "day":
            rule = {**rule, "is_date": types[rule["col"]] == "date"} if rule["col"] in types else None
        elif rule:
            needs = set(re.findall(r"join (\S+)", rule.get("join", "")))
            own = set(re.findall(r"\bt\.(\w+)", rule.get("join", "") + " " + rule["key"]))
            rule = rule if needs <= names and own <= set(types) else None
        out[t] = rule
    return out


def decide(tables, rules, sums, last, today):
    """Which parts must travel. Returns (keep = parts of the last backup that are still right, need = parts to read)."""
    old = {(p["t"], p["k"]): p for p in (last or {}).get("parts", [])}
    cols = {t: [c for c, _ in cs or []] for t, cs, _ in tables}
    keep, need = [], []
    for t, k, n, h, b in sums:
        p = old.get((t, k))
        same_cols = p is not None and p["cols"] == cols[t]
        if same_cols and p["h"] == h and p["n"] == n:
            keep.append({**p, "late": False})
            continue
        rule = rules[t]
        if same_cols and rule and rule["by"] == "day" and n < p["n"] and (today - date.fromisoformat(p["on"])).days < SHRUNK_WAIT_DAYS:
            keep.append({**p, "late": False})      # only deleted rows: read again later (restore removes rows without an account)
            continue
        need.append({"t": t, "k": k, "n": n, "h": h, "b": int(b or 0), "cols": cols[t], "by": rule["by"] if rule else "all", "old": p if same_cols else None})
    return keep, need


def spent(last, today):
    return {d: b for d, b in (last or {}).get("traffic", {}).items() if (today - date.fromisoformat(d)).days < 30}


def fit_budget(need, used, budget):
    """Student data and logs always travel. Lesson content waits (its older copy stays in the backup) when the month would pass the budget."""
    first = [x for x in need if x["by"] != "module"]
    room = budget - used - sum(x["b"] for x in first)
    wait = []
    for x in sorted((x for x in need if x["by"] == "module"), key=lambda x: x["b"]):
        if x["old"] is None or x["b"] <= room:
            first.append(x)
            room -= x["b"]
        else:
            wait.append({**x["old"], "late": True})
    return first, wait


def load_last(store, box, nights):
    """The newest manifest we can open. A new passphrase = none opens = a full backup."""
    for n in sorted(nights, reverse=True):
        try:
            return json.loads(box.open(store.get(f"{NIGHTS}{n}/manifest.gpg")))
        except (BoxError, ValueError):
            continue
    return None


def night_names(store):
    return sorted({k[len(NIGHTS):].split("/")[0] for k in store.list(NIGHTS) if k.endswith("/manifest.gpg")})


def prune(store, box, today, now):
    """Deletes backups older than 14 days, then parts that no kept backup needs. Only inside our own folder of our own bucket."""
    nights = night_names(store)
    kept = [n for n in nights if (today - date.fromisoformat(n)).days < KEEP_NIGHTS]
    kept = sorted(set(kept) | set(nights[-MIN_NIGHTS:]))
    used = set()
    for n in kept:
        try:
            m = json.loads(box.open(store.get(f"{NIGHTS}{n}/manifest.gpg")))
        except (BoxError, ValueError):
            return None                               # an unreadable backup: we do not know what it needs, so nothing is deleted
        used |= {p["key"] for p in m["parts"]} | {m["shape"]["key"]}
    gone = [n for n in nights if n not in kept]
    for n in gone:
        store.delete(f"{NIGHTS}{n}/manifest.gpg")
    limit = (now - timedelta(days=2)).strftime("%Y%m%dT%H%M%S")
    dead = [k for k in store.list(PARTS) if k not in used and k[len(PARTS):].split("/")[0] < limit]
    for k in dead:
        store.delete(k)
    return len(gone), len(dead)


def dump_shape(env, schemas, path):
    e = {**os.environ, "PGCONNECT_TIMEOUT": "30", **env}
    args = [pg.tool("pg_dump"), "-Fc", "--schema-only", "--no-owner", "--no-subscriptions", "--no-publications", "-f", path]
    r = subprocess.run(args + [f"--schema={s}" for s in schemas], env=e, capture_output=True, text=True, encoding="utf-8", errors="replace")
    if r.returncode:
        raise Stop(f"pg_dump: {pg.reason(r.stderr)}")


def run(env, store, box, conf, now, plan=False, budget=MONTH_BUDGET, say=print):
    today = now.date()
    stamp = now.strftime("%Y%m%dT%H%M%S")
    nights = night_names(store)
    last = load_last(store, box, nights)
    say(f"last backup: {'none (this one is complete)' if last is None else last['night']}")
    s = pg.Session(env)
    notes = []
    with tempfile.TemporaryDirectory(prefix="klbk") as tmp:
        try:
            s.run("begin transaction isolation level repeatable read read only;")
            s.run(pg.SETTINGS)
            major = s.json("select to_jsonb(current_setting('server_version_num')::int / 10000)")[0]
            skip_s, skip_t = set(conf["skip_schemas"]), set(conf["skip_tables"]["names"])
            tables = [x for x in s.json(TABLES) if x[0].split(".")[0] not in skip_s and x[0] not in skip_t]
            closed = [t for t, _, ok in tables if not ok]
            if closed:
                raise Stop(f"{len(closed)} tables cannot be read by the backup user: {', '.join(closed[:10])}")
            missing = [t for t in conf["must_have"] if t not in {x[0] for x in tables}]
            if missing:
                raise Stop(f"not the expected database: {', '.join(missing)} missing")
            rules = rules_for(tables, conf)
            sums = [[t, *x] for t, _, _ in tables for x in s.json(pg.sums_sql(t, rules[t]))]
            if not any(t == "auth.users" for t, *_ in sums):
                raise Stop("no accounts found: not saved (a backup of an empty database would hide the problem)")
            keep, need = decide(tables, rules, sums, last, today)
            traffic = spent(last, today)
            need, wait = fit_budget(need, sum(traffic.values()), budget)
            keep += wait
            if wait:
                notes.append("Lesson content changed a lot this month: its newest changes wait for a later backup (an older copy is kept). Student data is saved.")
            schemas = sorted({t.split(".")[0] for t, _, _ in tables})
            ns = "array[" + ", ".join(f"{pg.lit(x)}::regnamespace::oid" for x in schemas) + "]"
            shape_sum = s.json(SHAPE % {"ns": ns})[0]
            new_shape = not last or last["shape"]["sum"] != shape_sum or last["major"] != major
            travel = sum(x["b"] for x in need)
            say(f"tables: {len(tables)}, parts: {len(sums)}, changed: {len(need)}, to read: {travel / 1e6:.1f} MB, shape of the database: {'changed' if new_shape else 'same'}")
            if plan:
                return {"plan": True, "bytes": travel, "notes": notes}
            meta = s.json("""select jsonb_build_object(
              'sequences', (select coalesce(jsonb_agg(jsonb_build_array(schemaname || '.' || sequencename, last_value)), '[]') from pg_sequences where last_value is not null and schemaname in (%s)),
              'roles', (select jsonb_agg(rolname) from pg_roles where rolname !~ '^pg_'),
              'extensions', (select jsonb_agg(jsonb_build_array(e.extname, n.nspname)) from pg_extension e join pg_namespace n on n.oid = e.extnamespace),
              'links', (select coalesce(jsonb_agg(jsonb_build_array(cn.nspname || '.' || c.relname, fn.nspname || '.' || f.relname,
                  (select jsonb_agg(a.attname order by k.o) from unnest(x.conkey) with ordinality k(n, o) join pg_attribute a on a.attrelid = x.conrelid and a.attnum = k.n),
                  (select jsonb_agg(a.attname order by k.o) from unnest(x.confkey) with ordinality k(n, o) join pg_attribute a on a.attrelid = x.confrelid and a.attnum = k.n))), '[]')
                from pg_constraint x join pg_class c on c.oid = x.conrelid join pg_namespace cn on cn.oid = c.relnamespace join pg_class f on f.oid = x.confrelid join pg_namespace fn on fn.oid = f.relnamespace where x.contype = 'f'))"""
                          % ", ".join(pg.lit(x) for x in schemas))[0]
            parts, sent = list(keep), 0
            for i, x in enumerate(need):
                f = os.path.join(tmp, "part").replace("\\", "/")
                src, key = pg.parts_sql(x["t"], rules[x["t"]])
                cols = ", ".join("t." + pg.ident(c) for c in x["cols"])
                s.run(f"\\copy (select {cols} {src} where {key} = {pg.lit(x['k'])}) to '{f}'")
                with open(f, "rb") as fh:
                    raw = fh.read()
                os.remove(f)
                sent += len(raw)
                parts.append(save(store, box, f"{PARTS}{stamp}/{i:05d}.gpg", raw,
                                  {"t": x["t"], "k": x["k"], "n": x["n"], "h": x["h"], "cols": x["cols"], "by": x["by"], "on": today.isoformat(), "late": False}))
            s.run("commit;")
        finally:
            s.close()
        if new_shape:
            f = os.path.join(tmp, "shape")
            dump_shape(env, schemas, f)
            with open(f, "rb") as fh:
                raw = fh.read()
            sent += 4 * len(raw)                      # pg_dump also asks many small questions: a careful guess
            shape = save(store, box, f"{PARTS}{stamp}/shape.gpg", raw, {"sum": shape_sum})
        else:
            shape = last["shape"]
    day = today.isoformat()
    traffic[day] = traffic.get(day, 0) + sent + s.read
    out = {"v": 1, "night": day, "taken_at": now.isoformat(timespec="seconds"), "major": major, "schemas": schemas, "shape": shape,
           "types": {t: cs for t, cs, _ in tables}, "parts": parts, "traffic": traffic, **meta}
    # the manifest goes LAST: a run that breaks half way leaves the backup of yesterday untouched
    key = f"{NIGHTS}{day}/manifest.gpg"
    store.put(key, box.seal(json.dumps(out).encode()))
    if json.loads(box.open(store.get(key))) != out:
        raise Stop("the saved manifest does not read back")
    used = sum(traffic.values())
    say(f"saved {day}: {len(parts)} parts, {len(need)} new, read back and equal; Supabase data out {(sent + s.read) / 1e6:.1f} MB, last 30 days {used / 1e6:.0f} MB")
    if used > budget:
        notes.append(f"The backup itself used {used / 1e6:.0f} MB of Supabase data out in 30 days (planned: {budget / 1e6:.0f}). Tell Claude.")
    gone = prune(store, box, today, now)
    say("old backups: kept all (one cannot be opened)" if gone is None else f"old backups removed: {gone[0]}, old parts removed: {gone[1]}")
    return {"plan": False, "bytes": sent + s.read, "notes": notes, "night": day}


def save(store, box, key, raw, info):
    store.put(key, box.seal(raw))
    if box.open(store.get(key)) != raw:
        raise Stop("a saved part does not read back")
    return {**info, "key": key, "sha": hashlib.sha256(raw).hexdigest(), "size": len(raw)}


NEEDED = ("SUPABASE_URL", "BACKUP_DB_HOST", "BACKUP_DB_PASSWORD", "BACKUP_PASSPHRASE", "BACKUP_R2_ACCESS_KEY_ID", "BACKUP_R2_SECRET",
          "CLOUDFLARE_ACCOUNT_ID", "CLOUDFLARE_API_TOKEN")


def live_store(env):
    r2.check_private(env["CLOUDFLARE_ACCOUNT_ID"], env["CLOUDFLARE_API_TOKEN"])
    print("bucket: private (no r2.dev link, no public domain)")
    return r2.R2(env["CLOUDFLARE_ACCOUNT_ID"], env["BACKUP_R2_ACCESS_KEY_ID"], env["BACKUP_R2_SECRET"])


def db_env(env):
    host = env["BACKUP_DB_HOST"].strip()
    if not re.fullmatch(r"[a-z0-9-]+\.pooler\.supabase\.com", host):
        raise Stop("BACKUP_DB_HOST must be only the host of the Session pooler (it ends with .pooler.supabase.com)")
    m = re.match(r"https://([a-z0-9]{20})\.supabase\.co", env["SUPABASE_URL"].strip())
    if not m:
        raise Stop("SUPABASE_URL is not a project address")
    return {"PGHOST": host, "PGPORT": "5432", "PGDATABASE": "postgres", "PGUSER": f"kl_backup.{m.group(1)}",
            "PGPASSWORD": env["BACKUP_DB_PASSWORD"].strip(), "PGSSLMODE": "require"}


def need_env(names):
    lost = [n for n in names if not os.environ.get(n, "").strip()]
    if lost:
        raise Stop(f"missing secrets: {', '.join(lost)}")


def main():
    a = argparse.ArgumentParser()
    a.add_argument("--plan", action="store_true")
    a.add_argument("--major", action="store_true", help="only print the server's major version")
    a = a.parse_args()
    box, note = None, ""
    try:
        if a.major:
            need_env(NEEDED[:3])
            s = pg.Session(db_env(os.environ))
            print(s.json("select to_jsonb(current_setting('server_version_num')::int / 10000)")[0])
            s.close()
            return 0
        need_env(NEEDED)
        box = Box(os.environ["BACKUP_PASSPHRASE"].strip())
        res = run(db_env(os.environ), live_store(os.environ), box, pg.config(), datetime.now(timezone.utc), plan=a.plan)
        note = " ".join(res["notes"])
        code = 0
    except (Stop, pg.PgError, r2.StoreError, BoxError) as e:
        print(f"BACKUP FAILED: {e}")
        code = 1
    except Exception as e:  # never a traceback in a public log: it can hold data
        print(f"BACKUP FAILED: {type(e).__name__}")
        code = 1
    finally:
        if box:
            box.close()
    if note and os.environ.get("GITHUB_OUTPUT"):
        with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as f:
            f.write(f"note={note}\n")
    return code


if __name__ == "__main__":
    sys.exit(main())
