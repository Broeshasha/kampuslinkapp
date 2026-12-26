"""Monthly cold archive of old raw rows (founder + advisor 26 Dec 2026, point 4). BY HAND ONLY, no schedule.
The monthly work is done by the autopilot now (tools/slim, SQL 248). Do not use both on the same month.

  python tools/backup/archive.py                      dry report: rows and MB per table and month that could go. Writes nothing.
  python tools/backup/archive.py --write --sql DIR    archive -> read back -> check -> writes the delete SQL as a FILE for the advisor

NO STUDENT ID: each student gets a random number (SQL 242). The database puts it in place of the id, so this program and the archive
never see an id. The link id -> number is only in the database and goes with the account. Row ids and exact times are left out: day only.
The archive can answer "how did students do", it cannot rebuild the old table: after the delete SQL the exact rows are gone for good.

This program NEVER deletes a database row (its database user can only read). The founder runs the SQL after the advisor's yes.
Only whole months, only the tables in tables.json "archive", and only when a fresh nightly backup holds the same rows.
The report shows totals; run it on the founder's PC, not in a public log.
"""
import argparse
import hashlib
import json
import os
import sys
from collections import Counter
from datetime import date, datetime, timedelta, timezone

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import backup as bk  # noqa: E402
import pg  # noqa: E402
import r2  # noqa: E402
from box import Box, BoxError  # noqa: E402
from nightly.io_live import IoError, Supa  # noqa: E402  (path set by r2.py)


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


# What is kept of a row: the number, the day (UTC), and these. Everything else stays out: user_id, row id, exact time, number of phones.
# try = first, second ... answer of this student to this question on that day (instead of the exact time).
KEPT = {
    "public.learn_quiz_attempts": [("lesson_id", "t.lesson_id"), ("question_id", "t.question_id"), ("chosen_index", "t.chosen_index"), ("is_correct", "t.is_correct"),
                                   ("try", "row_number() over (partition by t.user_id, t.question_id, {day} order by t.created_at, t.id)")],
    "public.kl_push_log": [("step", "t.step"), ("kind", "t.kind")],
    "public.kl_channel_push_log": [("channel_id", "t.channel_id")],
    "public.kl_nb_push_log": [],
}
LINK = "public.kl_archive_numbers"


def span_sql(rule, first, last):
    c = f"t.{pg.ident(rule['col'])}"
    if rule["is_date"]:
        return f"{c} between date '{first}' and date '{last}'"
    return f"{c} >= timestamptz '{first} 00:00+00' and {c} < timestamptz '{last} 00:00+00' + interval '1 day'"


def lines_sql(t, rule, first, last):
    """One JSON line per row, without the student id: [number, day, kept columns]."""
    src, day = pg.parts_sql(t, rule)
    cols = "".join(", " + e.format(day=day) for _, e in KEPT[t])
    return f"select {day} as k, jsonb_build_array(a.num, {day}{cols})::text as line {src} join {LINK} a on a.user_id = t.user_id where {span_sql(rule, first, last)}"


def day_sums(lines):
    """{day: [rows, checksum]}: the same sum as SUMS makes in the database."""
    by = {}
    for x in lines:
        by.setdefault(json.loads(x)[1], []).append(hashlib.md5(x.encode("utf-8")).hexdigest())
    return {d: [len(h), hashlib.md5("".join(sorted(h)).encode()).hexdigest()] for d, h in sorted(by.items())}


SUMS = "select k, count(*) as n, md5(string_agg(md5(line), '' order by md5(line))) as h from ({q}) z group by k"


def delete_sql(t, rule, month, days, sums, info):
    """The file for the advisor: it makes the archive lines again from the live rows and deletes only when every day is equal."""
    first, last = days[0], days[-1]
    span = span_sql(rule, first, last)
    want = ",\n    ".join(f"('{d}', {n}, '{h}')" for d, (n, h) in sums.items())
    n = sum(x[0] for x in sums.values())
    return f"""-- DELETE of archived rows: {t}, {month}. Made by tools/backup/archive.py on {info['made']}. NEEDS the advisor's yes AND the founder's written OK.
-- Archived and read back: {n} rows, sha256 {info['sha']}, file {info['key']} (private bucket). No student id is in the archive or in this file.
-- It makes every archived line again from the live rows and stops, changing nothing, if one line differs (for example: an account was
-- deleted since. Then run archive.py again: it writes a new file).
-- FINAL: the archive holds the day and the answer, not the exact time or the row id. The exact rows cannot come back after the
-- nightly backups of the last 14 days have expired.
begin;
set local lock_timeout = '5s'; set local statement_timeout = '10min';
set local timezone = 'UTC'; set local datestyle = 'ISO, MDY';
do $del$
declare bad int; gone bigint;
begin
  lock table {pg.full(t)} in share row exclusive mode;
  with want(d, n, h) as (values
    {want}),
  got as ({SUMS.format(q=lines_sql(t, rule, first, last))})
  select count(*) into bad from want full join got on got.k = want.d where want.d is null or got.k is null or got.n <> want.n or got.h <> want.h;
  if bad > 0 then raise exception 'STOPPED: % days differ from the archive. Nothing deleted. Send this line to Claude.', bad; end if;
  delete from only {pg.full(t)} t where {span};
  get diagnostics gone = row_count;
  if gone <> {n} then raise exception 'STOPPED: % rows instead of {n}. Nothing deleted. Send this line to Claude.', gone; end if;
end $del$;
commit;
select {n} as deleted_rows, count(*) as left_of_these_days from only {pg.full(t)} t where {span};
"""


def place(store, box, stem, raw, s, now):
    """Where the file goes. An earlier file of the same month is replaced only if every line it has and we do not have belongs to a
    deleted account (its number is gone from the link). Otherwise (rows already deleted from the database) both files stay."""
    key = f"{stem}.gpg"
    if key not in store.list(stem):
        return key
    lost = Counter(box.open(store.get(key)).decode("utf-8").splitlines()) - Counter(raw.decode("utf-8").splitlines())
    nums = {json.loads(x)[0] for x in lost}
    alive = set()
    if nums:
        alive = set(s.json(f"select to_jsonb(num) from {LINK}")) & nums
    return f"{stem}.{now.strftime('%Y%m%dT%H%M%S')}.gpg" if alive else key


def run(env, store, box, conf, now, write=False, sql_dir=None, make_numbers=None, say=print):
    """make_numbers(table, first day, last day): SQL 242, called with the server key (the backup user cannot write)."""
    today = now.date()
    m = bk.load_last(store, box, bk.night_names(store))
    if m is None:
        raise bk.Stop("no backup that can be opened: make a backup first")
    if (today - date.fromisoformat(m["night"])).days > 2:
        raise bk.Stop("the newest backup is older than 2 days")
    rules = bk.rules_for([[t, c, True] for t, c in m["types"].items()], conf)
    todo, result = [], []
    s = pg.Session(env)
    snapshot = "begin transaction isolation level repeatable read read only;"
    try:
        s.run(snapshot)
        s.run(pg.SETTINGS)
        for t, keep in conf["archive"]["tables"].items():
            rule = rules.get(t)
            if not rule or rule["by"] != "day" or keep < 31 or t not in KEPT:
                say(f"{t}: no archive rule that fits: left alone")
                continue
            parts = {p["k"]: p for p in m["parts"] if p["t"] == t}
            live = {k: (n, h) for k, n, h, _ in s.json(pg.sums_sql(t, rule))}
            size = s.json(f"select to_jsonb(pg_total_relation_size({pg.lit(pg.full(t))}::regclass))")[0]
            rows = sum(x[0] for x in live.values())
            ready = months_ready(live, today, keep)
            old = sum(live[d][0] for ds in ready.values() for d in ds)
            say(f"{t}: {size / 1e6:.1f} MB, {rows} rows; older than {keep} days (whole months): {old} rows, about {size * old / max(rows, 1) / 1e6:.1f} MB")
            for month, days in ready.items():
                n = sum(live[d][0] for d in days)
                # fewer rows than in the backup = accounts deleted since (backup.py reads such old days again only after 30 days): fine
                differs = [d for d in days if d not in parts or parts[d]["n"] < live[d][0] or (parts[d]["n"] == live[d][0] and parts[d]["h"] != live[d][1])]
                if differs:
                    say(f"  {month}: {len(differs)} days differ from the backup: this month waits")
                    continue
                say(f"  {month}: {n} rows, ready")
                todo.append((t, rule, month, days, n))
        s.run("commit;")
        if not write:
            return [{"t": t, "month": month, "rows": n} for t, _, month, _, n in todo]
        for t, _, _, days, _ in todo:
            make_numbers(t, days[0], days[-1])
        s.run(snapshot)
        for t, rule, month, days, n in todo:
            q = lines_sql(t, rule, days[0], days[-1])
            lines = sorted(s.run(f"select line from ({q}) z;"))           # sorted by the random number: the order tells nothing
            sums = {k: [c, h] for k, c, h in s.json(f"select jsonb_build_array(k, n, h) from ({SUMS.format(q=q)}) y order by k")}
            if len(lines) != n or day_sums(lines) != sums:
                raise bk.Stop(f"{t} {month}: rows changed or have no archive number. No delete SQL made. Try again.")
            raw = "".join(x + "\n" for x in lines).encode("utf-8")
            sha = hashlib.sha256(raw).hexdigest()
            stem = f"{r2.COLD}{t}/{month}"
            key = place(store, box, stem, raw, s, now)
            info = {"t": t, "month": month, "rows": n, "sha": sha, "bytes": len(raw), "cols": ["number", "day"] + [c for c, _ in KEPT[t]], "days": sums,
                    "key": key, "made": today.isoformat(), "how": "one JSON list per row, gzip, GnuPG AES-256 (passphrase = BACKUP_PASSPHRASE)"}
            store.put(key, box.seal(raw))
            store.put(key.replace(f"/{month}", f"/info-{month}"), box.seal(json.dumps(info).encode()))
            back = box.open(store.get(key))
            if hashlib.sha256(back).hexdigest() != sha or day_sums(back.decode("utf-8").splitlines()) != sums:
                raise bk.Stop(f"{t} {month}: the archive does not read back. No delete SQL made.")
            path = os.path.join(sql_dir, f"DELETE_{t.split('.')[1]}_{month}.sql")
            with open(path, "w", encoding="utf-8", newline="\n") as f:
                f.write(delete_sql(t, rule, month, days, sums, info))
            say(f"  {t} {month}: {n} rows archived without student ids, read back, counts and checksums equal. Delete SQL (not run): {os.path.basename(path)}")
            result.append({"t": t, "month": month, "rows": n, "sql": path, "key": key})
        s.run("commit;")
    finally:
        s.close()
    return result


def numbers_by_server(env):
    """SQL 242 over the API with the server key. It answers with a count, never with a number or an id."""
    sb = Supa(env["SUPABASE_URL"], env["SUPABASE_SECRET_KEY"])

    def make(t, first, last):
        try:
            sb.rpc("archive_numbers_make", {"p_table": t.split(".")[1], "p_first": first, "p_last": last})
        except IoError as e:
            raise bk.Stop(f"{e} (has SQL 242 run?)") from None
    return make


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
        bk.need_env(bk.NEEDED + (("SUPABASE_SECRET_KEY",) if a.write else ()))
        box = Box(os.environ["BACKUP_PASSPHRASE"].strip())
        run(bk.db_env(os.environ), bk.live_store(os.environ), box, pg.config(), datetime.now(timezone.utc), a.write, a.sql,
            numbers_by_server(os.environ) if a.write else None)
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
