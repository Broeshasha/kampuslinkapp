"""FHEMT EAGLE EYE (founder dashboard): the daily numbers job (docs/claude/EAGLE_EYE_GUIDE.md).

Calls the database function god_compute_day (SQL 186) for yesterday and today WITH the lists (retention table,
top 10 lists, version split) and, the first times, for older missing days WITHOUT the lists (up to --backfill days,
max 31 per run, oldest last). Totals only: the function never returns a student id.

Env: SUPABASE_URL, SUPABASE_SECRET_KEY (the same two secrets as the brain nightly job).
Missing secrets or SQL 186 not run -> one clear line, exit 0 (nothing to do yet).
Usage: python tools/god/god_daily.py [--backfill 31] [--dry-run]
"""
import argparse
import datetime as dt
import json
import os
import sys
import urllib.error
import urllib.request

ALGIERS = dt.timezone(dt.timedelta(hours=1))  # Algeria has no summer time


def algiers_today(now=None):
    now = now or dt.datetime.now(dt.timezone.utc)
    return now.astimezone(ALGIERS).date()


def plan_days(today, have, backfill):
    """Days to compute: (day, with_lists). Yesterday + today always (lists on); then up to `backfill` older days
    that have no saved row yet (newest first, lists off)."""
    out = [(today - dt.timedelta(days=1), True), (today, True)]
    n = max(0, min(int(backfill), 31))
    d = today - dt.timedelta(days=2)
    oldest = today - dt.timedelta(days=90)
    while n > 0 and d >= oldest:
        if d.isoformat() not in have:
            out.append((d, False))
            n -= 1
        d -= dt.timedelta(days=1)
    return out


class Supa:
    def __init__(self, url, key, timeout=120):
        self.base = url.strip().rstrip("/")
        key = key.strip()
        self.headers = {"apikey": key, "content-type": "application/json"}
        if key.startswith("eyJ"):
            self.headers["authorization"] = f"Bearer {key}"
        self.timeout = timeout

    def _req(self, path, body=None, method="POST"):
        data = json.dumps(body).encode("utf-8") if body is not None else None
        req = urllib.request.Request(f"{self.base}{path}", data=data, headers=self.headers, method=method)
        with urllib.request.urlopen(req, timeout=self.timeout) as res:
            raw = res.read().decode("utf-8")
            return json.loads(raw) if raw else None

    def rpc(self, fn, body):
        return self._req(f"/rest/v1/rpc/{fn}", body)

    def saved_days(self):
        rows = self._req("/rest/v1/god_daily?select=day&order=day.desc&limit=120", method="GET") or []
        return {r["day"] for r in rows}


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--backfill", type=int, default=31)
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args(argv)
    url, key = os.environ.get("SUPABASE_URL", ""), os.environ.get("SUPABASE_SECRET_KEY", "")
    if not url or not key:
        print("Eagle Eye daily: SUPABASE_URL / SUPABASE_SECRET_KEY missing -> nothing done.")
        return 0
    sb = Supa(url, key)
    today = algiers_today()
    try:
        have = sb.saved_days()
    except urllib.error.HTTPError as e:
        if e.code in (401, 403, 404):
            print(f"Eagle Eye daily: god_daily not readable (HTTP {e.code}; SQL 184 not run yet?) -> nothing done.")
            return 0
        raise
    days = plan_days(today, have, a.backfill)
    print(f"Eagle Eye daily: today {today}, {len(have)} days saved, computing {len(days)}"
          + (" (DRY RUN: nothing written)" if a.dry_run else ""))
    bad = 0
    for d, lists in days:
        if a.dry_run:
            print(f"  {d} lists={lists} (dry)")
            continue
        try:
            r = sb.rpc("god_compute_day", {"p_day": d.isoformat(), "p_snapshot": lists, "p_by": "job"})
        except urllib.error.HTTPError as e:
            if e.code == 404:
                print("Eagle Eye daily: god_compute_day missing (SQL 186 not run yet) -> nothing done.")
                return 0
            print(f"  {d} HTTP {e.code}")
            bad += 1
            continue
        ok = isinstance(r, dict) and r.get("ok")
        print(f"  {d} lists={lists} -> {'ok' if ok else r} {r.get('bytes', '') if ok else ''}")
        bad += 0 if ok else 1
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
