"""The autopilot that keeps the database small: the part every skill shares. Rules and how to add a skill: docs/claude/AUTOPILOT_INTERFACE.md.

What it promises (founder + advisor order, 26 Dec 2026):
  * archive -> read back -> compare rows + checksum -> only then change. The database checks everything again itself (SQL 246, 248, 250-259).
  * This program cannot delete or change rows: it reads as the backup user kl_backup, and everything that writes is one call of a granted
    slim_ function with the server key (PostgREST). Each call is one transaction in the database.
  * A failed check halts the skill until a person clears it. A lost connection never counts as "done": the journal in the database tells the truth.
  * LOGS ARE PUBLIC: totals only. No rows, names, ids, addresses, error texts of the database.
"""
import hashlib
import importlib
import json
import os
import pkgutil
import re
import sys
import time
import urllib.error
import urllib.request
from datetime import date, datetime, timedelta, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "backup"))
import backup as bk  # noqa: E402
import pg  # noqa: E402
import r2  # noqa: E402
from box import Box, BoxError  # noqa: E402

BACKUP_HOURS = 36
MAX_TRIES = 5                   # nights a unit may wait or break before the skill is halted
RUN_MINUTES = 40                # no new unit is started after this
CODES = {"KL001": "another run took over", "KL002": "switched off", "KL003": "halted", "KL004": "wrong order of steps", "KL005": "night limit reached",
         "KL006": "rows or checksums differ", "KL007": "not in the allowed list", "KL008": "no fresh backup", "KL009": "the gate is closed", "KL010": "wrong mode"}


NIGHTS = 7                      # clean nights before the report says "safe to switch on"
READS = {"slim_state", "slim_db_mb", "slim_build_share", "slim_open_steps"}         # the only functions the backup user may call
# everything else goes with the server key: names of the parameters, in order. A skill adds its own: core.PARAMS["slim_x"] = ("p_token", ...)
PARAMS = {"slim_begin": ("p_mode", "p_backup_at"), "slim_end": ("p_token", "p_status", "p_summary"), "slim_step": ("p_token", "p_skill", "p_unit", "p_state", "p_data"),
          "slim_fail": ("p_token", "p_skill", "p_unit", "p_reason"), "slim_daily": (), "slim_ready": ("p_skill",), "slim_prepare": ("p_token", "p_unit"),
          "slim_rows_remove": ("p_token", "p_skill", "p_unit"), "slim_rows_left": ("p_unit",), "slim_rows_restore": ("p_token", "p_skill", "p_unit", "p_cols", "p_rows")}


class Refused(Exception):
    """The database said no (KL001 to KL010). Nothing was changed."""

    def __init__(self, code):
        super().__init__(f"{code} {CODES.get(code, 'refused')}")
        self.code = code


class Check(Exception):
    """A check failed: the skill is halted and the founder is told. Text safe for a public log."""


class Missing(Exception):
    """A function is not in the database: that SQL file has not run. Nothing is wrong."""


class Wait(Exception):
    """This unit is not ready tonight; nothing is wrong. Text safe for a public log."""


INFRA = (pg.PgError, r2.StoreError, BoxError, OSError)      # network, Supabase or R2 away, damaged file


def http_send(url, headers, body, timeout=120):
    """(status, bytes) of one POST. Never sent a second time: the journal in the database tells what happened."""
    req = urllib.request.Request(url, data=body, headers=headers, method="POST")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.status, r.read()
    except urllib.error.HTTPError as e:
        return e.code, e.read()


class Rest:
    """The writing calls: one function = one request = one transaction. Errors: codes only, never the text of the server."""

    def __init__(self, url, key, send=http_send):
        self.url, self.send = url.strip().rstrip("/"), send
        key = key.strip()
        self.headers = {"apikey": key, "Content-Type": "application/json", "Accept": "application/json", "User-Agent": "kl-slim"}
        if key.startswith("eyJ"):                                  # an old key is a JWT and also goes as Bearer; a new sb_ key must not
            self.headers["Authorization"] = f"Bearer {key}"

    def call(self, fn, args):
        try:
            status, raw = self.send(f"{self.url}/rest/v1/rpc/{fn}", self.headers, json.dumps(args, ensure_ascii=False).encode("utf-8"))
        except OSError:
            raise pg.PgError("server: connection lost or refused") from None
        try:
            out = json.loads(raw) if raw else None
        except ValueError:
            raise pg.PgError(f"server: HTTP {status}, no readable answer") from None
        if 200 <= status < 300:
            return out
        code = str(out.get("code", "")) if isinstance(out, dict) else ""
        if code in CODES:
            raise Refused(code)
        if code == "PGRST202":
            raise Missing(fn)
        raise pg.PgError(f"server: SQLSTATE {code}" if re.fullmatch(r"[0-9A-Z]{5,8}", code) else f"server: HTTP {status}")


class Db:
    """Reads: one psql connection as the backup user, opened again after an error. Writes: Rest. Every call is its own transaction."""

    def __init__(self, env, server):
        self.env, self.server, self.s = env, server, None

    def tx(self, *sql, how="read only"):
        """Runs the statements in one transaction; gives the lines of all of them."""
        try:
            if self.s is None:
                self.s = pg.Session(self.env)
                self.s.run(pg.SETTINGS)
            self.s.run(f"begin transaction isolation level repeatable read {how};")
            out = [x for q in sql for x in self.s.run(q.rstrip().rstrip(";") + ";")]
            self.s.run("commit;")
            return out
        except pg.PgError as e:
            self.close()
            code = str(e).rsplit(" ", 1)[-1]
            if code in CODES:
                raise Refused(code) from None
            raise

    def call(self, fn, *args):
        """public.fn(args) -> the JSON answer. The four reading functions as the backup user, all others with the server key."""
        if fn not in READS:
            return self.server.call(fn, dict(zip(PARAMS[fn], args, strict=False)))
        return json.loads(self.tx(f"select to_jsonb({call_sql(fn, *args)})")[0])

    def rows(self, fn, *args):
        """Only for the reading functions: with the server key a list would be cut after 1,000 lines. There a function gives ONE JSON list."""
        return [json.loads(x) for x in self.tx(f"select to_jsonb(x) from {call_sql(fn, *args)} x")]

    def close(self):
        if self.s:
            try:
                self.s.close()
            except OSError:
                pass
            self.s = None


def call_sql(fn, *args):
    def one(v):
        if v is None:
            return "null"
        if isinstance(v, bool):
            return "true" if v else "false"
        if isinstance(v, int):
            return str(v)
        if isinstance(v, (dict,)):
            return pg.lit(json.dumps(v, ensure_ascii=False)) + "::jsonb"
        return pg.lit(str(v))
    return f"public.{fn}({', '.join(one(a) for a in args)})"


class Unit:
    """What a skill can do in one step: a day of a table, a module ... name = letters, digits and _ . / : - only, never an id of a student."""

    def __init__(self, name, rows=0, size=0):
        self.name, self.rows, self.bytes = name, int(rows), int(size)


class Pack:
    """What goes into the archive for one unit. raw = bytes; sum_lines must be what skill.sums(raw) gives AND what the database computes itself."""

    def __init__(self, raw, rows, sum_lines, sum_raw=None, size=None, backup_night=None, info=None):
        self.raw, self.rows, self.sum_lines, self.sum_raw = raw, rows, sum_lines, sum_raw
        self.bytes, self.backup_night, self.info = len(raw) if size is None else size, backup_night, info or {}
        self.sha = hashlib.sha256(raw).hexdigest()


class Skill:
    """Base class. A skill = one file in tools/slim/skills/ with SKILL = YourClass(). See the interface document."""
    name = ""                   # = the switch in app_config and the line in kl_slim_skills, e.g. "slim_raw"
    title = ""                  # for people, in the report
    order = 100
    has_work = True             # False: a skill that never has work (F), so there is nothing to switch on

    def gates(self, ctx):
        """Reasons why this skill may not work tonight (empty list = open). The fresh backup is checked by the core."""
        return []

    def plan(self, ctx):
        """[Unit] that could be done now, oldest or most useful first. Must only read."""
        return []

    def stem(self, unit):
        """Folder and file start below db-archive/v1/, e.g. 'public.learn_quiz_attempts/2026-09/14'."""
        raise NotImplementedError

    def pack(self, ctx, unit):
        raise NotImplementedError

    def sums(self, raw):
        """(rows, sum_lines) computed from the bytes that were read back."""
        raise NotImplementedError

    def before(self, ctx, unit, pack):
        """Last checks outside the database (for example: the copy on the CDN is complete). Raise Check or Wait."""

    def change(self, ctx, unit, pack):
        """Calls ONE database function that starts with _slim_guard and ends with _slim_changed."""
        raise NotImplementedError

    def after(self, ctx, step):
        """The change is committed: check the result. Raise Check when something is wrong. Also used after a crash."""

    def harmless(self, ctx, unit, pack):
        """The database said "rows differ" and changed nothing: True only if the reason is known and harmless (an account was deleted)."""
        return False

    def prepare_copy(self, q):
        """Only for the rehearsal, on a throw-away copy: make the made-up situation in which this skill has work (for example: old days).
        q(sql) runs SQL on the copy as its owner. Never called on production."""

    def undo(self, ctx, step):
        """Puts one unit back with ONE database function that starts with _slim_undo_guard and ends with _slim_undone. Returns a short text."""
        raise NotImplementedError

    def note(self, ctx):
        """One extra line for the report, or None."""


class Ctx:
    def __init__(self, env, server, store, box, now=None, say=print, alert=None, clock=time.monotonic):
        """env = the backup user, only reads. server = Rest, the server key."""
        self.db, self.store, self.box, self.say = Db(env, server), store, box, say
        self.now = now or datetime.now(timezone.utc)
        self._alert, self.alerts = alert or (lambda text: None), []
        self.token = self.manifest = None
        self.clock, self.start = clock, clock()

    # ---------------------------------------------------------- backup
    def backup(self):
        """The newest nightly backup that can be opened, or None."""
        if self.manifest is None:
            self.manifest = bk.load_last(self.store, self.box, bk.night_names(self.store)) or False
        return self.manifest or None

    def backup_at(self):
        m = self.backup()
        return datetime.fromisoformat(m["taken_at"]) if m else None

    def backup_fresh(self):
        at = self.backup_at()
        return at is not None and timedelta(minutes=-10) <= self.now - at < timedelta(hours=BACKUP_HOURS)

    # ---------------------------------------------------------- gates
    def build_share(self, build, days=7):
        """Share (0 to 1) of the active students on this app build or newer; None = unknown = closed."""
        return self.db.call("slim_build_share", build, days).get("share")

    # ---------------------------------------------------------- archive
    def archive_write(self, stem, pack, skill):
        """Writes (never over another file), reads back, compares. The name holds the checksum, so the same content = the same file."""
        key = f"{r2.COLD}{stem}.{pack.sha[:20]}.gpg"
        if key not in self.store.list(key):
            self.store.put(key, self.box.seal(pack.raw))
        back = self.archive_read(key, pack.sha)
        if skill.sums(back) != (pack.rows, pack.sum_lines):
            raise Check("the archive does not read back with the same rows")
        return key, back

    def archive_read(self, key, sha):
        try:
            raw = self.box.open(self.store.get(key))
        except (BoxError, EOFError, ValueError):
            raise Check("an archive file cannot be opened") from None
        if hashlib.sha256(raw).hexdigest() != sha:
            raise Check("an archive file is not the one in the journal")
        return raw

    def alert(self, text):
        self.alerts.append(text)
        try:
            self._alert(text)
        except Exception as e:  # an alert that cannot be sent never changes what the run does
            self.say(f"alert not sent ({type(e).__name__})")


def skills():
    """Every file in tools/slim/skills/ that has SKILL."""
    if HERE not in sys.path:
        sys.path.insert(0, HERE)
    import skills as folder
    out = [importlib.import_module(f"skills.{m.name}") for m in pkgutil.iter_modules(folder.__path__)]
    return sorted((m.SKILL for m in out if hasattr(m, "SKILL")), key=lambda k: (k.order, k.name))


def mb(n):
    return f"{n / 1048576:.1f} MB"


def one_unit(ctx, skill, unit):
    """planned -> archived -> verified -> changed -> done. Every arrow is written in the database first; a crash leaves the truth there."""
    step = ctx.db.call("slim_step", ctx.token, skill.name, unit.name, "planned", {"rows": unit.rows, "bytes": unit.bytes})
    if step["tries"] > MAX_TRIES:
        raise Check(f"{unit.name} did not work {MAX_TRIES} times")
    pack = skill.pack(ctx, unit)
    key, back = ctx.archive_write(skill.stem(unit.name), pack, skill)
    ctx.db.call("slim_step", ctx.token, skill.name, unit.name, "archived", {"rows": pack.rows, "bytes": pack.bytes, "sum_lines": pack.sum_lines, "sum_raw": pack.sum_raw,
                                                                         "archive_key": key, "archive_sha": pack.sha, "backup_night": pack.backup_night, "info": pack.info})
    rows, lines = skill.sums(back)
    ctx.db.call("slim_step", ctx.token, skill.name, unit.name, "verified", {"rows": rows, "sum_lines": lines, "archive_sha": hashlib.sha256(back).hexdigest()})
    skill.before(ctx, unit, pack)
    try:
        skill.change(ctx, unit, pack)
    except Refused as e:
        if e.code == "KL006" and skill.harmless(ctx, unit, pack):
            raise Wait("an account was deleted meanwhile") from None
        raise
    except pg.PgError:
        # the line broke: did the database finish? Only the journal knows. Never send the change a second time.
        if state_of(ctx, skill, unit.name) != "changed":
            raise
    finish(ctx, skill, unit.name)
    return pack


def step_of(ctx, skill, unit):
    return next((x for x in ctx.db.rows("slim_open_steps", skill.name) if x["unit"] == unit), None)


def state_of(ctx, skill, unit):
    return (step_of(ctx, skill, unit) or {}).get("state")


def finish(ctx, skill, unit):
    skill.after(ctx, step_of(ctx, skill, unit))
    ctx.db.call("slim_step", ctx.token, skill.name, unit, "done")


def one_skill(ctx, skill, state, live):
    """Report or work of one skill. Gives its line for the journal: totals only."""
    st = state["skills"].get(skill.name)
    out = {"mode": "report", "units": 0, "rows": 0, "bytes": 0}
    if st is None:
        ctx.say(f"{skill.title}: not known in the database (SQL not run): left alone")
        return {**out, "note": "unknown"}
    steps = ctx.db.rows("slim_open_steps", skill.name)
    closed = {x["unit"] for x in steps if x["state"] in ("changed", "done", "undone", "failed")}
    broken = [x["unit"] for x in steps if x["state"] == "changed"]
    work = live and st["on"]
    if work:
        out["mode"] = "live"
        for name in broken:                                   # a crash after the change: only the check afterwards is missing
            try:
                finish(ctx, skill, name)
            except (Check, Refused) as e:
                e.unit = name
                raise
            ctx.say(f"{skill.title}: finished {name} of an earlier night")
    if st["halted"]:
        ctx.say(f"{skill.title}: HALTED ({st['why']})")
        return {**out, "note": "halted"}
    try:
        todo = [u for u in skill.plan(ctx) if u.name not in closed]
    except Missing as e:
        ctx.say(f"{skill.title}: {e} is not in the database (its SQL has not run): left alone")
        return {**out, "note": "sql missing"}
    why = ([] if ctx.backup_fresh() else ["no fresh backup"]) + skill.gates(ctx)
    used, take, r, b = st["used"], [], st["used"]["rows"], st["used"]["bytes"]
    for u in todo:
        if len(take) + used["units"] >= st["max_units"] or r + u.rows > st["max_rows"] or b + u.bytes > st["max_mb"] * 1048576:
            break
        take.append(u)
        r, b = r + u.rows, b + u.bytes
    ready = f"ready {len(todo)} units, {sum(u.rows for u in todo)} rows, {mb(sum(u.bytes for u in todo))}"
    extra = skill.note(ctx)
    if extra:
        ctx.say(f"{skill.title}: {extra}")
    if todo and not take and not used["units"]:
        ctx.alert(f"{skill.title}: the next unit is bigger than the night limit, so it cannot start. See the runbook, 'Night limit too small'.")
    if not work or why:
        would = "nothing (gate closed: " + "; ".join(why) + ")" if why else f"{len(take)} units, {sum(u.rows for u in take)} rows, {mb(sum(u.bytes for u in take))}"
        ctx.say(f"{skill.title}: {ready}. {'Tonight' if work else 'WOULD do tonight'}: {would}")
        return {**out, "ready": len(todo), "would": 0 if why else len(take), "gate": why}
    waits = 0
    for u in take:
        if ctx.clock() - ctx.start > RUN_MINUTES * 60:
            ctx.say(f"{skill.title}: time is up, the rest comes the next night")
            break
        try:
            pack = one_unit(ctx, skill, u)
        except Wait as e:
            waits += 1
            ctx.say(f"{skill.title}: {u.name} waits: {e}")
            continue
        except Refused as e:
            if e.code in ("KL002", "KL003", "KL005", "KL008", "KL009"):   # switched off meanwhile, night limit, gate closed: a clean stop
                ctx.say(f"{skill.title}: stopped, {e}")
                break
            e.unit = u.name
            raise
        except (Check, *INFRA) as e:
            e.unit = u.name
            raise
        out["units"], out["rows"], out["bytes"] = out["units"] + 1, out["rows"] + pack.rows, out["bytes"] + pack.bytes
    ctx.say(f"{skill.title}: {ready}. Done tonight: {out['units']} units, {out['rows']} rows, {mb(out['bytes'])}" + (f"; waiting: {waits}" if waits else ""))
    return {**out, "ready": len(todo), "waits": waits}


def judge(skill, st, line, today):
    """{"yes", "why"}: may the founder switch this skill on? Yes only after NIGHTS clean nights, with an open gate and no halt."""
    if not skill.has_work:
        return {"yes": False, "why": "it has nothing to do, leave it off"}
    no = {"unknown": "its SQL has not run", "sql missing": "its SQL has not run", "halted": "it stopped itself", "failed": "a check failed tonight", "broken line": "tonight broke off",
          "not ready": ""}
    note = line.get("note")
    clean = (st or {}).get("clean") or {"nights": 0, "last": None}
    nights = 0 if note else clean["nights"] + (clean["last"] != today)
    why = [x for x in (no.get(note, note) if note else "", *line.get("gate", [])) if x] + [f"{min(nights, NIGHTS)} of {NIGHTS} clean nights"]
    return {"yes": note is None and not line.get("gate") and nights >= NIGHTS, "why": "; ".join(why)[:160]}


def safe_line(name, j):
    return f"SAFE TO SWITCH ON {name}: {'yes' if j['yes'] else 'no'} ({j['why']}). SQL{'' if j['yes'] else ', only after a yes'}: " \
           f"update public.app_config set value = 'true'::jsonb where key in ('slim_autopilot', '{name}');"


def night(ctx, all_skills, report_only=False):
    """One run. Live only when the master switch is on; a skill works only when its own switch is on too. Gives 0 when all is well."""
    state = ctx.db.call("slim_state")
    live = state["master"] and not report_only
    at = ctx.backup_at()
    begin = ctx.db.call("slim_begin", "live" if live else "report", at.isoformat() if at else None)
    if not begin["ok"]:
        ctx.say("another run is working: nothing done")
        return 0
    ctx.token = begin["token"]
    ctx.say(f"mode: {'LIVE' if live else 'REPORT ONLY (nothing is changed)'}; newest backup: {'none' if not at else at.strftime('%Y-%m-%d %H:%M UTC')}")
    if live and not ctx.backup_fresh():
        ctx.alert("The autopilot did nothing tonight: there is no good backup of the last 36 hours. The backup must work first. See the runbook, 'Backup'.")
    daily = ctx.db.call("slim_daily")
    ctx.say(forecast_line(daily))
    result, bad, status = {}, False, "ok"
    for k in all_skills:
        try:
            result[k.name] = one_skill(ctx, k, state, live)
        except (Check, Refused) as e:
            if isinstance(e, Refused) and e.code == "KL001":
                ctx.say("another run took over: stopped")
                return 1
            bad, text = True, str(e)
            result[k.name] = {"note": "failed"}
            ctx.say(f"{k.title}: CHECK FAILED: {text}")
            if live and state["skills"].get(k.name, {}).get("on"):
                ctx.db.call("slim_fail", ctx.token, k.name, getattr(e, "unit", None), text)
                ctx.alert(f"{k.title} STOPPED itself: {text}. Nothing is lost and students are not affected. It stays off until you clear it. See the runbook, 'A skill stopped itself'.")
        except Missing as e:                                 # half of the SQL is there: a person must run the rest
            bad = True
            result[k.name] = {"note": "sql missing"}
            ctx.say(f"{k.title}: {e} is not in the database")
        except INFRA as e:                                   # nothing is wrong with the data: tomorrow it goes on from the journal
            bad = True
            result[k.name] = {"note": "broken line"}
            ctx.say(f"{k.title}: broken off: {type(e).__name__}: {e if isinstance(e, (pg.PgError, r2.StoreError, BoxError)) else ''}")
            ctx.alert(f"{k.title} broke off tonight (network, Supabase or Cloudflare did not answer). Nothing is lost. It goes on by itself tomorrow night.")
            break
    status = "failed" if bad else "ok"
    lines = []
    for k in all_skills:
        st = state["skills"].get(k.name) or {}
        if live and st.get("on"):
            lines.append(f"{k.name} is ON")
            continue
        j = judge(k, st, result.get(k.name, {"note": "broken line"}), ctx.now.date().isoformat())
        if bad:
            j = {"yes": False, "why": j["why"] if not j["yes"] else "tonight was not clean"}
        result.setdefault(k.name, {"note": "broken line"})["safe"] = j
        lines.append(safe_line(k.name, j))
    ctx.db.call("slim_end", ctx.token, status, {"skills": result, "db_mb": daily["db_mb"], "weeks_to_400": daily["weeks_to_400"], "backup_ok": ctx.backup_fresh()})
    ctx.say(f"RUN: {status.upper()}")
    for x in lines:
        ctx.say(x)
    return 1 if bad else 0


def undo(ctx, all_skills, name, unit):
    """A person puts one unit back. Works with every switch off."""
    skill = next((k for k in all_skills if k.name == name), None)
    if skill is None:
        ctx.say("unknown skill")
        return 1
    begin = ctx.db.call("slim_begin", "undo")
    if not begin["ok"]:
        ctx.say("a run is working right now: try again in an hour")
        return 1
    ctx.token = begin["token"]
    status = "failed"
    try:
        step = step_of(ctx, skill, unit)
        if step is None or step["state"] not in ("changed", "done"):
            ctx.say("nothing to undo: this unit was never changed, or it is already back")
            return 1
        ctx.say(f"UNDONE: {skill.undo(ctx, step)}")
        status = "ok"
        return 0
    except (Check, Refused, Wait, Missing) as e:
        ctx.say(f"UNDO REFUSED, nothing changed: {e}")
        return 1
    finally:
        ctx.db.call("slim_end", ctx.token, status, {"undo": unit})


def forecast_line(d):
    if d["weeks_to_400"] == 0:
        f = "already above 400 MB"
    elif d["weeks_to_400"] is not None:
        f = f"400 MB in about {d['weeks_to_400']} weeks ({d['mb_per_week']:+} MB a week)" if d["weeks_to_400"] < 999 else "400 MB is years away"
    else:
        f = "not growing" if d["mb_per_week"] is not None else f"forecast after 14 days (now {d['days']})"
    bloat = "; free space to win back: " + ", ".join(f"{x['t']} {x['mb']} MB" for x in d["bloat"]) if d["bloat"] else ""
    return f"database {d['db_mb']} MB, {f}{bloat}"
