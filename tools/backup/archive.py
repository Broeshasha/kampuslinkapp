"""Monthly cold archive of old raw rows (founder + advisor 26 Dec 2026, point 4). PLAN AND CODE ONLY: no schedule, not switched on.

  python tools/backup/archive.py                      dry report: rows and MB per table and month that could go. Writes nothing.
  python tools/backup/archive.py --write --sql DIR    archive -> read back -> check -> writes the delete SQL as a FILE for the advisor

This program NEVER deletes a database row (its database user can only read). The founder runs the SQL after the advisor's yes.
The rows come from the nightly backup in R2, so the archive costs almost no Supabase traffic. Supabase only computes the checksum
of each day again; a day that differs from the backup stops that month (run the backup first, then try again).
Only whole months, only the tables in tables.json "archive". The report shows totals; run it on the founder's PC, not in a public log.
"""
import argparse
import hashlib
import json
import os
import sys
from datetime import date, datetime, timedelta, timezone

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import backup as bk  # noqa: E402
import pg  # noqa: E402
import r2  # noqa: E402
from box import Box, BoxError  # noqa: E402


def months_ready(days, today, keep):
    """{month: [days]} of the months whose LAST day is older than `keep` days."""
    out = {}
    for d in days:
        if d == "none":
            continue
        y, m = int(d[:4]), int(d[5:7])
        last = date(y + m // 12, m % 12 + 1, 1) - timedelta(days=1)
        if (today - last).days > keep:
            out.setdefault(d[:7], []).append(d)
    return {k: sorted(v) for k, v in sorted(out.items())}


def delete_sql(t, rule, month, days, sums, info):
    """The file for the advisor: it checks every archived day again and deletes only when nothing changed."""
    src, key = pg.parts_sql(t, rule)
    first, last = days[0], days[-1]
    c = f"t.{pg.ident(rule['col'])}"
    span = f"{c} between '{first}' and '{last}'" if rule["is_date"] else f"{c} >= timestamptz '{first} 00:00+00' and {c} < timestamptz '{last} 00:00+00' + interval '1 day'"
    want = ",\n    ".join(f"('{d}', {sums[d][0]}, '{sums[d][1]}')" for d in days)
    n = sum(sums[d][0] for d in days)
    return f"""-- DELETE of archived rows: {t}, {month}. Made by tools/backup/archive.py on {info['made']}. NEEDS the advisor's yes AND the founder's written OK.
-- Archived and read back: {n} rows, sha256 {info['sha']}, file {info['key']} (private bucket).
-- It stops and changes nothing if one single row of these days differs from the archive. There is no rollback file: the way back is the archive file.
begin;
set local lock_timeout = '5s'; set local statement_timeout = '10min';
set local timezone = 'UTC'; set local datestyle = 'ISO, MDY'; set local intervalstyle = 'postgres'; set local bytea_output = 'hex'; set local extra_float_digits = 1;
do $del$
declare bad int; gone bigint;
begin
  lock table {pg.full(t)} in share row exclusive mode;
  with want(d, n, h) as (values
    {want}),
  got as (select k, count(*) as n, md5(string_agg(h, '' order by h)) as h from (select {key} as k, md5(t::text) as h {src} where {span}) z group by k)
  select count(*) into bad from want full join got on got.k = want.d where want.d is null or got.k is null or got.n <> want.n or got.h <> want.h;
  if bad > 0 then raise exception 'STOPPED: % days differ from the archive. Nothing deleted. Send this line to Claude.', bad; end if;
  delete from only {pg.full(t)} t where {span};
  get diagnostics gone = row_count;
  if gone <> {n} then raise exception 'STOPPED: % rows instead of {n}. Nothing deleted. Send this line to Claude.', gone; end if;
end $del$;
commit;
select {n} as deleted_rows, count(*) as left_of_these_days from only {pg.full(t)} t where {span};
"""


def run(env, store, box, conf, now, write=False, sql_dir=None, say=print):
    today = now.date()
    nights = bk.night_names(store)
    m = bk.load_last(store, box, nights)
    if m is None:
        raise bk.Stop("no backup that can be opened: the archive is made from the backup")
    if (today - date.fromisoformat(m["night"])).days > 2:
        raise bk.Stop("the newest backup is older than 2 days")
    wanted = conf["archive"]["tables"]
    tables = [[t, c, True] for t, c in m["types"].items()]
    rules = bk.rules_for(tables, conf)
    result = []
    s = pg.Session(env)
    try:
        s.run("begin transaction isolation level repeatable read read only;")
        s.run(pg.SETTINGS)
        for t, keep in wanted.items():
            rule = rules.get(t)
            if not rule or rule["by"] != "day" or keep < 30:
                say(f"{t}: not in the backup by day: left alone")
                continue
            parts = {p["k"]: p for p in m["parts"] if p["t"] == t}
            live = {k: (n, h, int(b or 0)) for k, n, h, b in s.json(pg.sums_sql(t, rule))}
            size = s.json(f"select to_jsonb(pg_total_relation_size({pg.lit(pg.full(t))}::regclass))")[0]
            rows = sum(x[0] for x in live.values())
            ready = months_ready(live, today, keep)
            old = sum(live[d][0] for ds in ready.values() for d in ds)
            say(f"{t}: {size / 1e6:.1f} MB, {rows} rows; older than {keep} days (whole months): {old} rows, about {size * old / max(rows, 1) / 1e6:.1f} MB")
            for month, days in ready.items():
                differs = [d for d in days if d not in parts or (parts[d]["n"], parts[d]["h"]) != live[d][:2]]
                if differs:
                    say(f"  {month}: {len(differs)} days differ from the backup: this month waits")
                    continue
                if not write:
                    say(f"  {month}: {sum(live[d][0] for d in days)} rows, ready")
                    result.append({"t": t, "month": month, "rows": sum(live[d][0] for d in days)})
                    continue
                raw = b""
                for d in days:
                    piece = box.open(store.get(parts[d]["key"]))
                    if hashlib.sha256(piece).hexdigest() != parts[d]["sha"] or parts[d]["cols"] != parts[days[0]]["cols"]:
                        raise bk.Stop(f"{t} {month}: the backup of a day is damaged or has other columns")
                    raw += piece
                n = sum(live[d][0] for d in days)
                sha = hashlib.sha256(raw).hexdigest()
                stem = f"{r2.COLD}{t}/{month}"
                key = f"{stem}.copy.gpg"
                if key in store.list(stem):
                    if hashlib.sha256(box.open(store.get(key))).hexdigest() != sha:   # late rows after an earlier archive: keep both
                        key = f"{stem}.{now.strftime('%Y%m%d')}.copy.gpg"
                info = {"t": t, "month": month, "rows": n, "sha": sha, "bytes": len(raw), "cols": parts[days[0]]["cols"], "days": {d: list(live[d][:2]) for d in days},
                        "key": key, "made": now.date().isoformat(), "how": "PostgreSQL COPY text, gzip, GnuPG AES-256 (passphrase = BACKUP_PASSPHRASE)"}
                store.put(key, box.seal(raw))
                store.put(key.replace(".copy.gpg", ".info.gpg"), box.seal(json.dumps(info).encode()))
                back = box.open(store.get(key))
                if hashlib.sha256(back).hexdigest() != sha or back.count(b"\n") != n or json.loads(box.open(store.get(key.replace(".copy.gpg", ".info.gpg")))) != info:
                    raise bk.Stop(f"{t} {month}: the archive does not read back. No delete SQL made.")
                path = os.path.join(sql_dir, f"DELETE_{t.split('.')[1]}_{month}.sql")
                with open(path, "w", encoding="utf-8", newline="\n") as f:
                    f.write(delete_sql(t, rule, month, days, live, info))
                say(f"  {month}: {n} rows archived, read back, counts and sha256 equal. Delete SQL (not run): {os.path.basename(path)}")
                result.append({"t": t, "month": month, "rows": n, "sql": path, "key": key})
        s.run("commit;")
    finally:
        s.close()
    return result


def main():
    a = argparse.ArgumentParser()
    a.add_argument("--write", action="store_true")
    a.add_argument("--sql", help="folder for the delete SQL files")
    a = a.parse_args()
    if a.write and not (a.sql and os.path.isdir(a.sql)):
        print("--write needs --sql with an existing folder")
        return 1
    box = None
    try:
        bk.need_env(bk.NEEDED)
        box = Box(os.environ["BACKUP_PASSPHRASE"].strip())
        run(bk.db_env(os.environ), bk.live_store(os.environ), box, pg.config(), datetime.now(timezone.utc), a.write, a.sql)
        return 0
    except (bk.Stop, pg.PgError, r2.StoreError, BoxError) as e:
        print(f"ARCHIVE STOPPED: {e}")
    except Exception as e:
        print(f"ARCHIVE STOPPED: {type(e).__name__}")
    finally:
        if box:
            box.close()
    return 1


if __name__ == "__main__":
    sys.exit(main())
