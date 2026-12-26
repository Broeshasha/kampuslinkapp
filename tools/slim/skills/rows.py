"""Skills D (old raw answers) and E (old logs): one unit = one UTC day of one table. The work is in SQL 248; this file only asks and compares."""
import hashlib
import json
from collections import Counter

import core
import pg

ESC = {"b": "\b", "f": "\f", "n": "\n", "r": "\r", "t": "\t", "v": "\v"}


def copy_rows(raw):
    """The text of a COPY file (the nightly backup) -> [[value or None, ...], ...]"""
    def value(x):
        if x == "\\N":
            return None
        if "\\" not in x:
            return x
        out, i = [], 0
        while i < len(x):
            c = x[i]
            if c == "\\" and i + 1 < len(x):
                i += 1
                c = ESC.get(x[i], x[i])
            out.append(c)
            i += 1
        return "".join(out)
    lines = raw.decode("utf-8").split("\n")
    return [[value(v) for v in x.removesuffix("\r").split("\t")] for x in lines if x not in ("", "\r")]


class Rows(core.Skill):
    def __init__(self, name, title, order):
        self.name, self.title, self.order = name, title, order

    def plan(self, ctx):
        return [core.Unit(x["unit"], x["rows"], x["bytes"]) for x in ctx.db.rows("slim_ready", self.name)]

    def stem(self, unit):
        t, d = unit.split("/")
        return f"public.{t}/{d[:7]}/{d[8:]}"

    def sums(self, raw):
        lines = raw.decode("utf-8").splitlines()
        return len(lines), hashlib.md5("".join(sorted(hashlib.md5(x.encode("utf-8")).hexdigest() for x in lines)).encode()).hexdigest()

    def part(self, ctx, unit, night=None):
        t, d = unit.split("/")
        m = ctx.backup() if night is None else json.loads(ctx.box.open(ctx.store.get(f"{core.bk.NIGHTS}{night}/manifest.gpg")))
        return next((p for p in (m or {}).get("parts", []) if p["t"] == f"public.{t}" and p["k"] == d), None)

    def lines(self, ctx, unit):
        """In one snapshot: numbers where missing + sums, then the lines."""
        both = ctx.db.tx(f"select to_jsonb({core.call_sql('slim_prepare', ctx.token, unit)})", f"select x from {core.call_sql('slim_lines', ctx.token, unit)} x")
        return json.loads(both[0]), both[1:]

    def pack(self, ctx, unit):
        p, lines = self.lines(ctx, unit.name)
        old = self.part(ctx, unit.name)
        # fewer rows than in the backup = accounts deleted since. More rows, or other rows: the next backup reads this day again.
        if old is None or old["n"] < p["rows"] or (old["n"] == p["rows"] and old["h"] != p["sum_raw"]):
            raise core.Wait("not the same rows as in the backup of tonight")
        raw = "".join(x + "\n" for x in lines).encode("utf-8")
        if self.sums(raw) != (p["rows"], p["sum_lines"]):
            raise core.Check("the lines that arrived are not the lines the database counted")
        return core.Pack(raw, p["rows"], p["sum_lines"], p["sum_raw"], p["bytes"], ctx.backup()["night"])

    def change(self, ctx, unit, pack):
        r = ctx.db.call("slim_rows_remove", ctx.token, self.name, unit.name)
        if r.get("removed") != pack.rows:
            raise core.Check("another number of rows went than was archived")

    def after(self, ctx, step):
        if ctx.db.call("slim_rows_left", step["unit"]) != 0:
            raise core.Check("rows are left after the removal")
        ctx.archive_read(step["archive_key"], step["archive_sha"])

    def harmless(self, ctx, unit, pack):
        _, now = self.lines(ctx, unit.name)
        return len(now) < pack.rows and not Counter(now) - Counter(pack.raw.decode("utf-8").splitlines())

    def prepare_copy(self, q):
        """Real rows are too young to go. On the copy every day of these tables becomes 6 months older."""
        if self.name == "slim_raw":
            q("update public.learn_quiz_attempts set created_at = created_at - interval '183 days';")
        else:
            q("update public.kl_push_log set sent_at = sent_at - interval '183 days'; update public.kl_notif_sends set created_at = created_at - interval '183 days';"
              "update public.kl_channel_push_log set day = day - 183; update public.kl_nb_push_log set day = day - 183; update public.kl_app_seen set day = day - 183;")

    def undo(self, ctx, step):
        """Exact rows are only in the nightly backup (about 14 days). The archive has no row ids and no times, on purpose."""
        if step["backup_night"] not in core.bk.night_names(ctx.store):
            raise core.Check("the nightly backup with these rows is gone (older than about 14 days). The answers are still in the archive, under a number")
        p = self.part(ctx, step["unit"], step["backup_night"])
        if p is None:
            raise core.Check("this day is not in that backup")
        raw = ctx.archive_read(p["key"], p["sha"])
        rows = json.dumps(copy_rows(raw), ensure_ascii=False)
        cols = "array[" + ", ".join(pg.lit(c) for c in p["cols"]) + "]"
        args = ", ".join(pg.lit(x) for x in (ctx.token, self.name, step["unit"]))
        r = json.loads(ctx.db.tx(f"select public.slim_rows_restore({args}, {cols}, {pg.lit(rows)}::jsonb)")[0])
        return f"{step['unit']}: {r['put_back']} rows are back" + (f", {r['accounts_gone_rows']} rows of deleted accounts stay away" if r["accounts_gone_rows"] else "")


SKILL = Rows("slim_raw", "D old answers", 10)
