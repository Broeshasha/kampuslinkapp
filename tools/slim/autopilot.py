"""The nightly run of the autopilot, and the undo tool. What it may do is decided by the switches in the database, not here.

  python tools/slim/autopilot.py                 the night run: works only where the switches are on, everything else is a report
  python tools/slim/autopilot.py --report        report only, whatever the switches say
  python tools/slim/autopilot.py --undo slim_raw learn_quiz_attempts/2026-09-14

Secrets: the same as the nightly backup (its read-only database user, its private bucket, its passphrase), and SUPABASE_SECRET_KEY for the calls that
write: with it this program only calls the slim_ functions of SQL 246 to 259. Never a table.
"""
import argparse
import os
import sys
from datetime import datetime, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE, os.path.join(HERE, "..", "autopilot")]
import core  # noqa: E402
from alert import send  # noqa: E402  (Telegram; without its secrets it only prints a note)


def main():
    a = argparse.ArgumentParser()
    a.add_argument("--report", action="store_true")
    a.add_argument("--undo", nargs=2, metavar=("SKILL", "UNIT"))
    a = a.parse_args()
    box = ctx = None
    try:
        core.bk.need_env((*core.bk.NEEDED, "SUPABASE_URL", "SUPABASE_SECRET_KEY"))
        box = core.Box(os.environ["BACKUP_PASSPHRASE"].strip())
        ctx = core.Ctx(core.bk.db_env(os.environ), core.Rest(os.environ["SUPABASE_URL"], os.environ["SUPABASE_SECRET_KEY"]), core.bk.live_store(os.environ), box, datetime.now(timezone.utc), alert=send)
        return core.undo(ctx, core.skills(), *a.undo) if a.undo else core.night(ctx, core.skills(), a.report)
    except core.Refused as e:
        text = str(e)
    except core.Missing as e:
        text = f"{e} is not in the database: SQL 246 has not run"
    except (core.bk.Stop, core.Check, *core.INFRA) as e:
        text = f"{type(e).__name__}: {e}" if not isinstance(e, OSError) else type(e).__name__
    except Exception as e:  # never a traceback in a public log: it can hold data
        text = type(e).__name__
    finally:
        if ctx:
            ctx.db.close()
        if box:
            box.close()
    print(f"AUTOPILOT STOPPED: {text}")
    if ctx is None or not ctx.alerts:
        send(f"The database autopilot could not run ({text}). Nothing is lost, students are not affected. It tries again tomorrow night. "
             "If you get this 3 days in a row: runbook, 'The autopilot cannot run'.")
    return 1


if __name__ == "__main__":
    sys.exit(main())
