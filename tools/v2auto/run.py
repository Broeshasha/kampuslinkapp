#!/usr/bin/env python3
"""The big lesson update that publishes itself (founder order 26 Dec 2026). Text for people: docs/claude/V2_AUTO_UPDATE.md. The database part: SQL 280.
  python tools/v2auto/run.py          the night run: at most ONE module, only when the switch is armed and every condition is true
  python tools/v2auto/run.py --check  rehearsal: tests every waiting module (files on Cloudflare, the change itself: done and taken back), changes nothing
Order inside a night: files on Cloudflare are read and compared -> ONE database transaction (lessons + phones pointed to the new files) -> brain file -> Telegram.
A stop at any point leaves either the old module or the new module, never something between; the next night finishes what is missing.
THE LOG IS PUBLIC: module numbers and totals only."""
import concurrent.futures as cf
import hashlib
import json
import os
import secrets
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from datetime import datetime, timedelta, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "backup"))
import backup as bk  # noqa: E402
import r2  # noqa: E402
from box import Box, BoxError  # noqa: E402
from nightly.io_live import IoError, Supa  # noqa: E402  (tools/brain, the path was added by r2)

CDN = "https://files.kampus-link.com/"
BUCKET = "kampuslink-uploads"
NAMES = {3001: "SVT (SE)", 3002: "Physics (SE)", 3003: "Chemistry (SE)", 3005: "History-geography", 3007: "English", 3011: "SVT (M)", 3012: "Physics (M)", 3014: "Maths (M)", 3020: "Philosophy (TM)"}
BOOK = " Runbook: 'Big lesson update'."


class Broke(Exception):
    """Network, Supabase or Cloudflare did not answer. Text safe for the public log."""


class Live:
    """The outside world. The tests put a local one in its place."""

    def __init__(self, env):
        self.env = env
        self.sb = Supa(env["SUPABASE_URL"], env["SUPABASE_SECRET_KEY"], timeout=120)

    def rpc(self, fn, **a):
        try:
            return self.sb.rpc(fn, a)
        except IoError as e:
            raise Broke(str(e)) from None

    def cdn_get(self, path, fresh=False):
        """The public file, None = not there."""
        why = ""
        for i in range(4):
            try:
                q = urllib.request.Request(CDN + path + (f"?x={secrets.token_hex(6)}" if fresh else ""), headers={"User-Agent": "Mozilla/5.0 (fhemt-update)"})
                with urllib.request.urlopen(q, timeout=60) as r:
                    return r.read()
            except urllib.error.HTTPError as e:
                if e.code == 404:
                    return None
                why = f"HTTP {e.code}"
            except (urllib.error.URLError, TimeoutError, OSError) as e:
                why = type(e).__name__
            time.sleep(5 * (i + 1))
        raise Broke(f"Cloudflare files: {why}")

    def cdn_put(self, path, data):
        """The same command as daily5.yml. Needs CLOUDFLARE_API_TOKEN + CLOUDFLARE_ACCOUNT_ID in the environment."""
        with tempfile.TemporaryDirectory() as d:
            f = os.path.join(d, "f.json")
            with open(f, "wb") as h:
                h.write(data)
            r = subprocess.run(["npx", "--yes", "wrangler@4", "r2", "object", "put", f"{BUCKET}/{path}", "--remote", "--file", f, "--content-type", "application/json; charset=utf-8",
                                "--cache-control", "public, max-age=300"], capture_output=True, timeout=300)
        if r.returncode:
            raise Broke("Cloudflare did not take the brain file")

    def backup_at(self):
        """When the newest backup that opens was taken (private bucket, same reader as the autopilot)."""
        e = self.env
        try:
            store, box = r2.R2(e["CLOUDFLARE_ACCOUNT_ID"], e["BACKUP_R2_ACCESS_KEY_ID"], e["BACKUP_R2_SECRET"]), Box(e["BACKUP_PASSPHRASE"])
            try:
                m = bk.load_last(store, box, bk.night_names(store))
            finally:
                box.close()
        except (r2.StoreError, BoxError) as x:
            raise Broke(f"backup store: {x}") from None
        return datetime.fromisoformat(m["taken_at"]) if m else None

    def tell(self, text):
        token, chat = self.env.get("TELEGRAM_BOT_TOKEN", "").strip(), self.env.get("FOUNDER_CHAT_ID", "").strip()
        body = json.dumps({"chat_id": chat, "text": "Fhemt lessons\n" + text[:3500]}).encode()
        try:
            with urllib.request.urlopen(urllib.request.Request(f"https://api.telegram.org/bot{token}/sendMessage", data=body, headers={"content-type": "application/json"}), timeout=20):
                return
        except Exception as e:  # noqa: BLE001  the message never carries the address (it holds the token)
            print(f"Telegram: not sent ({type(e).__name__})")


def files_ok(io, mod):
    """Every prepared file is on Cloudflare and is exactly the prepared one."""
    with cf.ThreadPoolExecutor(4) as ex:
        got = list(ex.map(lambda f: hashlib.sha256(io.cdn_get(f["path"]) or b"").hexdigest() == f["sha256"], mod["files"]))
    return bool(got) and all(got)


def ladder(io, mod, dry=False):
    """The brain file names wrong options by number: the numbers move with the options. Can run twice. Gives how many entries were not as expected (left alone)."""
    lad = mod["ladder"]
    if not lad["keys"]:
        return 0
    path, back = f"v2/brain/{lad['subject']}/ladder.json", mod["ladder_state"] == "back"
    raw = io.cdn_get(path, fresh=True)
    try:
        d = json.loads(raw or b"")
        have = d["option_misconceptions"]
    except (ValueError, KeyError, TypeError):
        raise Broke("the brain file cannot be read") from None
    odd = n = 0
    for k, v in lad["keys"].items():
        a, b = (v["new"], v["old"]) if back else (v["old"], v["new"])
        if have.get(k) == b:
            continue
        if have.get(k) != a:
            odd += 1
            continue
        have[k], n = b, n + 1
    if n and not dry:
        body = json.dumps(d, ensure_ascii=False, separators=(",", ":")).encode()
        io.cdn_put(path, body)
        if io.cdn_get(path, fresh=True) != body:
            raise Broke("the brain file reads back differently")
    return odd


def name(m):
    return f"{NAMES.get(m, 'module')} {m}"


def summary(mods):
    skipped = [name(x["module_id"]) for x in mods if x["state"] == "skipped"]
    return "ALL DONE: the big lesson update is finished. Nothing to do." + (f" Left as they were, because they had changed since: {', '.join(skipped)}." if skipped else "")


def finish(io, say, st, mod):
    """After the change (or after an undo): brain file, message, note. Also run the next night when this one broke off here."""
    odd = ladder(io, mod)
    mods, back = st["modules"], mod["ladder_state"] == "back"
    say(f"{mod['module_id']}: {'undo' if back else 'change'} finished" + (f", {odd} brain entries were different and left alone" if odd else ""))
    last = st["switch"] == "armed" and not any(x["state"] == "ready" or (x["ladder_state"] in ("forward", "back") and x is not mod) for x in mods)
    if back:
        io.tell(f"{name(mod['module_id'])} has its old lessons again. The update is stopped.{BOOK}")
    else:
        n = sum(x["state"] == "done" for x in mods)
        io.tell(f"✅ {name(mod['module_id'])} is updated ({n} of {len(mods)}). Checked: lessons, files and phones' list agree. Nothing to do." + ("\n" + summary(mods) if last else ""))
    io.rpc("v2_update_mark", p_module=mod["module_id"], p_what="ladder_ok")


def broke(io, say, mod, e):
    say(f"broken off: {e}")
    try:
        r = io.rpc("v2_update_mark", p_module=mod["module_id"], p_what="broke", p_why=str(e))
    except Broke:
        r = {}
    if r.get("switch") == "halted":
        io.tell(f"⚠ The lesson update STOPPED itself: {name(mod['module_id'])} did not work 3 times ({e}). Students are fine, nothing is half done.{BOOK}")
    else:
        io.tell(f"⚠ The lesson update of {name(mod['module_id'])} broke off tonight (network, Supabase or Cloudflare). Students are fine. It tries again tomorrow by itself.")
    return 1


def night(io, now=None, say=print):
    now = now or datetime.now(timezone.utc)
    st = io.rpc("v2_update_state")
    sw, mods, sunday = st["switch"], st["modules"], now.isoweekday() == 7
    say(f"switch: {sw}; " + ", ".join(f"{s} {sum(x['state'] == s for x in mods)}" for s in ("ready", "done", "skipped", "undone")))
    if sw == "off":
        return 0
    for mod in [x for x in mods if x["ladder_state"] in ("forward", "back")]:      # an earlier night broke off after the change, or a person has undone one
        try:
            finish(io, say, st, mod)
        except Broke as e:
            if sw == "armed" or sunday:
                return broke(io, say, mod, e)
            say(f"broken off: {e}")
            return 1
    if sw != "armed":
        if sw == "halted" and sunday:
            io.tell(f"The big lesson update is stopped (halted). Students are fine with the lessons they have. To go on or to leave it: see the runbook.{BOOK}")
        return 0
    todo = [x for x in mods if x["state"] == "ready"]
    if not todo:
        io.rpc("v2_update_mark", p_module=None, p_what="close")
        return 0
    g = st["gate"]
    say(f"active students {g.get('active')}, on build 22 or newer {g.get('new')}: gate {'open' if g['ok'] else 'closed (' + g['why'] + ')'}")
    if not g["ok"]:
        if sunday:
            pct = f"{100 * g['new'] / g['active']:.0f} %" if g.get("active") and g.get("new") is not None else "unknown"
            io.tell(f"The big lesson update waits ({len(todo)} modules): {pct} of the active students have the new app, it needs 90 %. Reason: {g['why']}. Nothing to do.")
        return 0
    if not st["rested"]:
        say("one module per night: enough for today")
        return 0
    mod = todo[0]
    m = mod["module_id"]
    try:
        at = io.backup_at()
        if at is None or not timedelta(minutes=-10) <= now - at < timedelta(hours=36):
            say("no good backup of the last 36 hours: nothing done")
            io.tell("The big lesson update waits: there is no good backup of the last 36 hours. Look at the backup first (runbook, 'No good backup').")
            return 0
        if not files_ok(io, mod):
            say(f"{m}: a prepared file is missing or different on Cloudflare: halted, nothing changed")
            io.rpc("v2_update_mark", p_module=m, p_what="halt", p_why="a prepared file is missing or different on Cloudflare")
            io.tell(f"⚠ The lesson update STOPPED itself before {name(m)}: a prepared file on Cloudflare is missing or different. Nothing was changed, students are fine.{BOOK}")
            return 1
        try:
            r = io.rpc("v2_update_apply", p_module=m, p_backup_at=at.isoformat())
        except Broke:
            time.sleep(getattr(io, "wait", 120))                      # the answer got lost: only the database knows whether it happened
            r = {"code": next(x["state"] for x in io.rpc("v2_update_state")["modules"] if x["module_id"] == m)}
            if r["code"] == "ready":
                raise
        say(f"{m}: {r['code']}")
        if r["code"] == "live_changed" or r["code"] == "skipped":
            io.tell(f"⚠ {name(m)} was SKIPPED: its lessons were changed by somebody since the update was prepared. It keeps the lessons it has. The other modules go on." + ("\n" + summary(io.rpc("v2_update_state")["modules"]) if r.get("closed") else ""))
            return 0
        if r["code"] == "failed":
            io.tell(f"⚠ The lesson update STOPPED itself: {name(m)} did not come out exactly as prepared, so all of it was taken back. Students are fine.{BOOK}")
            return 1
        if r["code"] != "done":                                       # busy, switched off, gate closed meanwhile ...: nothing was changed
            return 0
        st = io.rpc("v2_update_state")
        mod = next(x for x in st["modules"] if x["module_id"] == m)
        if not mod["live"]:
            io.rpc("v2_update_mark", p_module=m, p_what="halt", p_why="phones are not pointed to the new files")
            io.tell(f"⚠ The lesson update STOPPED itself after {name(m)}: the phones' list does not show the new files. Undo line in the runbook.{BOOK}")
            return 1
        if mod["ladder_state"] == "forward":
            finish(io, say, st, mod)
        return 0
    except Broke as e:
        return broke(io, say, mod, e)


def check(io, now=None, say=print):
    """Everything the nights will do, now, with every change taken back."""
    now, bad = now or datetime.now(timezone.utc), 0
    st = io.rpc("v2_update_state")
    g = st["gate"]
    say(f"switch: {st['switch']}; packages {len(st['modules'])}; active students {g.get('active')}, new app {g.get('new')}: gate {'open' if g['ok'] else 'closed (' + g['why'] + ')'}")
    at = io.backup_at()
    say(f"newest backup: {'none' if at is None else f'{(now - at).total_seconds() / 3600:.0f} hours old'}")
    for x in st["modules"]:
        m = x["module_id"]
        if x["state"] != "ready":
            say(f"{m}: {x['state']}")
            continue
        t = time.monotonic()
        f = files_ok(io, x)
        r = io.rpc("v2_update_apply", p_module=m, p_backup_at=None, p_rehearsal=True)
        good = f and r["ok"]
        bad += not good
        say(f"{m}: files on Cloudflare {'right' if f else 'MISSING OR DIFFERENT'}; change {'works, taken back' if r['ok'] else 'REFUSED: ' + r['code']} ({time.monotonic() - t:.0f} s)")
    after = io.rpc("v2_update_state")
    same = [{**x, "why": None} for x in after["modules"]] == [{**x, "why": None} for x in st["modules"]] and after["switch"] == st["switch"]
    ok = not bad and same and len(st["modules"]) == 9 and at is not None
    say(f"SAFE TO SWITCH ON big lesson update: {'yes' if ok else 'NO'}")
    if ok:
        say("select public.v2_update_arm();")
    return 0 if ok else 1


if __name__ == "__main__":
    try:
        sys.exit(check(Live(os.environ)) if "--check" in sys.argv else night(Live(os.environ)))
    except Broke as e:
        print(f"broken off: {e}. Nothing was changed.")
        if "--check" not in sys.argv:
            Live(os.environ).tell("⚠ The lesson update could not start tonight (Supabase or Cloudflare did not answer). Nothing was changed. It tries again tomorrow by itself.")
        sys.exit(1)
