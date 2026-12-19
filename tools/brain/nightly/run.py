"""Brain V1 stage 4: the nightly job (GitHub Actions brain_nightly.yml, 02:10 UTC).

  python tools/brain/nightly/run.py --out _brain_out              real run (reads, computes, writes)
  python tools/brain/nightly/run.py --dry-run                     reads + computes, writes NOTHING, prints counts
  python tools/brain/nightly/run.py --fake [--dry-run]            generated data, no network at all

Environment (GitHub secrets, typed by the founder; never printed): SUPABASE_URL, SUPABASE_SECRET_KEY,
CLOUDFLARE_ACCOUNT_ID, BRAIN_R2_ACCESS_KEY_ID, BRAIN_R2_SECRET, BRAIN_ID_KEY. Optional: BRAIN_R2_BUCKET
(default kl-brain-private), BRAIN_CDN_BASE (default https://files.kampus-link.com).

Safe by default:
- a missing secret, or SQL 171 not run yet -> a clear line, exit 0, nothing read or written;
- brain_settings.stage4_models missing -> every model is shadow (computes, changes nothing);
- logs are counts only: no secret, no student id, no anonymous id.
Writes (real run only): Supabase brain_nightly_write (500 per call) + brain_nightly_log, and the public files
<out>/v2/brain/settings.json + <out>/v2/brain/calib/<module>.json (the workflow uploads them to R2).
"""

from __future__ import annotations

import argparse
import json
import os
import sys
from datetime import datetime, timedelta, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))  # tools/brain (brain_core + the nightly package)

from nightly import fake as fk  # noqa: E402
from nightly.io_live import IoError, LiveIO  # noqa: E402
from nightly.models import DEFAULT_RULES  # noqa: E402
from nightly.night import MODELS, run_night  # noqa: E402

SECRETS = ("SUPABASE_URL", "SUPABASE_SECRET_KEY", "CLOUDFLARE_ACCOUNT_ID", "BRAIN_R2_ACCESS_KEY_ID",
           "BRAIN_R2_SECRET", "BRAIN_ID_KEY")
WINDOW_DAYS = 60


def algiers_today() -> str:
    return (datetime.now(timezone.utc) + timedelta(hours=1)).date().isoformat()


def write_files(out, out_dir):
    """Public files (anonymous totals only). Returns the number of files written."""
    n = 0
    base = os.path.join(out_dir, "v2", "brain")
    os.makedirs(os.path.join(base, "calib"), exist_ok=True)
    with open(os.path.join(base, "settings.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(out["settings"], f, separators=(",", ":"), ensure_ascii=False)
    n += 1
    for mod, data in sorted(out["calib"].items()):
        with open(os.path.join(base, "calib", f"{int(mod)}.json"), "w", encoding="utf-8", newline="\n") as f:
            json.dump(data, f, separators=(",", ":"), ensure_ascii=False)
        n += 1
    return n


def report_lines(out, io_counts=None, write_counts=None, dry=False):
    s = out["summary"]
    lines = [f"Brain night {s['night']}{' (DRY RUN: nothing written)' if dry else ''}: "
             f"{s['line']['shadow']} shadow, {s['line']['live']} live, {s['line']['undone']} undone, "
             f"{s['line']['off']} off, undo {s['line']['undo']}, {s['students']} students, "
             f"{s['events']} events, {s['active']} active"]
    for m in MODELS:
        r = s["models"][m]
        sc = r["score"]
        sc_txt = f"new {sc['new']} vs now {sc['cur']} (n {sc['n']})" if sc else "no score"
        lines.append(f"  {m}: {r['state']} (switch {r['switch']}), eligible {r['eligible']}, streak {r['streak']}, "
                     f"{sc_txt}, moved {r['moved']}, limit hits {r['limit_hits']}")
    mt = s["metrics"]
    lines.append(f"  safety: success 3d {mt['success_3d']} vs 14d {mt['success_14d']}, retention 3d "
                 f"{mt['retention_3d']} vs 14d {mt['retention_14d']}, drop seen: {s['undo']['drop_seen'] or 'none'}")
    lines.append(f"  outputs: params {len(out['params'])}, hints {len(out['hints'])}, calib files {len(out['calib'])}")
    if io_counts:
        lines.append("  read: " + ", ".join(f"{k} {v}" for k, v in sorted(io_counts.items())))
    if write_counts:
        lines.append("  written: " + ", ".join(f"{k} {v}" for k, v in sorted(write_counts.items())))
    return lines


def main(argv=None, env=None, io_factory=LiveIO):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--dry-run", action="store_true", help="read + compute, write nothing")
    ap.add_argument("--fake", action="store_true", help="generated data, no network")
    ap.add_argument("--out", default="_brain_out", help="folder for the public files (real run only)")
    ap.add_argument("--night", default=None, help="YYYY-MM-DD (default: today in Algiers)")
    ap.add_argument("--window-days", type=int, default=WINDOW_DAYS)
    a = ap.parse_args(argv)
    env = os.environ if env is None else env

    if a.fake:
        inp = fk.fake_inputs()
        out = run_night(inp, DEFAULT_RULES)
        print("\n".join(report_lines(out, {"students": len(inp["students"]), "lines": len(inp["events"])},
                                     dry=a.dry_run)))
        if not a.dry_run:
            print(f"  files: {write_files(out, a.out)} (fake data, Supabase not called)")
        return 0

    missing = [k for k in SECRETS if not (env.get(k) or "").strip()]
    if missing:
        print("BRAIN NIGHTLY: not set up yet, nothing done. Missing GitHub secrets: " + ", ".join(missing))
        return 0
    night = a.night or algiers_today()
    io = io_factory(env)
    try:
        try:
            cfg = io.config()
        except IoError as e:
            if "HTTP 404" in str(e) or "HTTP 403" in str(e):  # not created yet, or 171 rolled back (no grant)
                print("BRAIN NIGHTLY: SQL 171 has not run on Supabase (or was rolled back), nothing done.")
                return 0
            raise
        if cfg.get("mode", "off") == "off":
            print("BRAIN NIGHTLY: the brain is off (brain_settings mode = off), nothing done.")
            return 0
        if not cfg.get("hints_table"):
            print("BRAIN NIGHTLY: SQL 169 (stage 3) has not run, nothing done.")
            return 0
        io.dry = a.dry_run   # a dry run writes nothing, not even the daily digests
        inp = io.load(night, a.window_days, cfg)
        out = run_night(inp, DEFAULT_RULES)
        if a.dry_run:
            print("\n".join(report_lines(out, io.counts, dry=True)))
            return 0
        wc = io.write(out)
        wc["files"] = write_files(out, a.out)
        print("\n".join(report_lines(out, io.counts, wc)))
        return 0
    except IoError as e:
        print(f"BRAIN NIGHTLY FAILED: {e}")
        return 1


if __name__ == "__main__":
    sys.exit(main())
