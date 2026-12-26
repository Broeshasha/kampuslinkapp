"""Skill A: drawings and long texts of the new lessons (V2) -> archive + Cloudflare; the row keeps a link. One module per night.
Skill B: the same for the old type (V1) of modules that have the new type. The work is in SQL 250 and 252; this file asks, compares and carries.

Three proofs before a module changes: the archive was read back; every text of the module is equal in the files the phones read on Cloudflare; the
database computes the checksum of its rows again in the moment of the change. The undo takes the archive, and when that file cannot be opened, the
Cloudflare files: the database takes a text back only when it has exactly the checksum of its link."""
import hashlib
import http.client
import json
import re
import time
import urllib.request

import core
import pg

CDN = "https://files.kampus-link.com/"
SPLIT = 1_000_000               # characters per call when texts go back
core.PARAMS.update(slim_lesson_ready=("p_skill",), slim_lesson_lines=("p_skill", "p_unit", "p_part"), slim_lesson_change=("p_token", "p_skill", "p_unit", "p_rest"), slim_lesson_check=("p_unit",),
                   slim_lesson_links=("p_unit",), slim_lesson_put=("p_token", "p_unit", "p_rows", "p_first"), slim_lesson_restore=("p_token", "p_skill", "p_unit"))


def public_get(path):
    """One public file (the same address the phones use). OSError when it does not answer."""
    q = urllib.request.Request(CDN + path, headers={"User-Agent": "KampusLink-publisher/1.0"})
    for left in (2, 1, 0):
        try:
            with urllib.request.urlopen(q, timeout=60) as r:
                return r.read()
        except (OSError, http.client.HTTPException) as e:
            if not left:
                raise OSError("Cloudflare did not give a lesson file") from e
            time.sleep(3)


def sha(b):
    return hashlib.sha256(b).hexdigest()


def same(a, b):
    """Equal as JSON; 1 and 1.0 are the same number, but true is not 1."""
    if isinstance(a, dict) and isinstance(b, dict):
        return a.keys() == b.keys() and all(same(v, b[k]) for k, v in a.items())
    if isinstance(a, list) and isinstance(b, list):
        return len(a) == len(b) and all(map(same, a, b))
    return isinstance(a, bool) == isinstance(b, bool) and a == b


class Lessons(core.Skill):
    def __init__(self, name, title, order, part):
        self.name, self.title, self.order, self.part, self.get, self.last, self.short = name, title, order, part, public_get, None, []

    # ------------------------------------------------------------ what could be done
    def ready(self, ctx):
        self.last = ctx.db.call("slim_lesson_ready", self.name)      # core.Missing when SQL 250 has not run: the core says so
        return self.last

    def gates(self, ctx):
        """asked by the core after plan(): the reasons, when no module may go"""
        return [] if any(x["why"] is None for x in self.last) else sorted({x["why"] for x in self.last})

    def room(self, ctx):
        """Postgres keeps freed room inside a table. The autopilot never rewrites a table; over 400 MB it tells which one line a person may run."""
        mb = float(ctx.db.call("slim_db_mb"))
        if self.part != "v2" or mb <= 400:
            return ""
        out = ctx.db.tx("""select jsonb_build_array(z.win, z.t, z.i) from (
            select round((pg_total_relation_size(c.oid) - case c.relname when 'learn_lesson_i18n' then (select sum(pg_column_size(t.*)) from public.learn_lesson_i18n t)
                when 'content_v2_items' then (select sum(pg_column_size(t.*)) from public.content_v2_items t) else (select sum(pg_column_size(t.*)) from public.learn_practice t) end * 1.35) / 1048576.0) as win,
              c.relname as t, (select i.indexrelid::regclass::text from pg_index i where i.indrelid = c.oid and i.indisprimary) as i
            from pg_class c where c.relnamespace = 'public'::regnamespace and c.relname in ('learn_lesson_i18n', 'content_v2_items', 'learn_practice')) z where z.win >= 5 order by 1 desc limit 1""", how="read only")
        if not out:
            return ""
        win, t, i = json.loads(out[0])
        return f"; DATABASE OVER 400 MB: about {win:.0f} MB come free when a person runs this one line at night (lessons do not load for some seconds): cluster public.{t} using {i.split('.')[-1]};"

    def plan(self, ctx):
        return [core.Unit(x["unit"], x["rows"], x["bytes"]) for x in self.ready(ctx) if x["why"] is None]

    def note(self, ctx):
        """for the report; the core asks it after plan()"""
        why = {}
        for x in self.last:
            if x["why"]:
                why[x["why"]] = why.get(x["why"], 0) + 1
        return f"{len(self.last)} modules are not slim yet, {core.mb(sum(x['bytes'] for x in self.last))}" + "".join(f"; {n} wait: {w}" for w, n in sorted(why.items())) + self.room(ctx)

    def stem(self, unit):
        module, part, rev = unit.split("/")
        return f"content/{module}/{part}-{rev}"

    # ------------------------------------------------------------ archive
    def sums(self, raw):
        lines = raw.decode("utf-8").split("\n")[:-1]
        return len(lines), sha("".join(sorted(sha(x.encode("utf-8")) for x in lines)).encode())

    def pack(self, ctx, unit):
        facts = ctx.db.call("slim_lesson_lines", self.name, unit.name, 0)
        cells, self.short = [], []
        for part in range(1, facts["parts"] + 1):
            for x in ctx.db.call("slim_lesson_lines", self.name, unit.name, part):
                (self.short if x.startswith('["=", ') else cells).append(x)
        raw = "".join(x + "\n" for x in cells).encode("utf-8")
        if not cells or len(self.short) != facts["short"] or self.sums(raw) != (facts["rows"], facts["sum_lines"]):
            raise core.Check("the lines that arrived are not the lines the database counted")
        return core.Pack(raw, facts["rows"], facts["sum_lines"], size=facts["bytes"], backup_night=ctx.backup()["night"], info={"rest": facts["rest"], "path": facts["path"]})

    # ------------------------------------------------------------ the copy that phones read
    def file(self, path, want=None):
        b = self.get(path)
        if want and sha(b) != want:
            raise core.Check("a lesson file on Cloudflare is damaged")
        try:
            return json.loads(b)
        except ValueError:
            raise core.Check("a lesson file on Cloudflare is damaged") from None

    def cdn(self, module, rev, path):
        """{(table, key, column): value} of everything a phone gets for this module, and the short texts."""
        big, short = {}, {}
        man = self.file(path)
        if self.part == "v2":
            if man.get("schema") != 1 or man.get("module_id") != module or man.get("rev") != rev or not man.get("chapters"):
                raise core.Check("the list of lesson files on Cloudflare is of another version")
            lessons = []
            for ref, c in man["chapters"].items():
                m = re.fullmatch(r"v2/b/([0-9a-f]{64})\.json", c["path"])
                p = self.file(c["path"], m[1] if m else "?")
                if p["module_id"] != module or p["rev"] != rev or p["chapter"] != ref:
                    raise core.Check("a lesson file on Cloudflare is of another version")
                lessons += p["lessons"]
                for i in p["items"]:
                    big["item", f"{i['kind']}/{i['ref']}", "body"] = i["body"]
        else:
            if man.get("schema") != 1 or man.get("module_id") != module or man.get("version") != rev or not man.get("lessons"):
                raise core.Check("the list of lesson files on Cloudflare is of another version")
            lessons = [self.file(x["path"], x["sha256"]) for x in man["lessons"]]
            for x in man["practice"]:
                p = self.file(x["path"], x["sha256"])
                for i in p if isinstance(p, list) else p["items"]:
                    for col, key in (("statement", "statement"), ("figure", "figure"), ("table_data", "table"), ("parts", "parts")):
                        big["practice", str(i["id"]), col] = i.get(key)
        for x in lessons:
            for lang, i in x["i18n"].items():
                big["i18n", f"{x['id']}/{lang}", "blocks"] = i["blocks"]
                short["i18n", f"{x['id']}/{lang}"] = {"title": i["title"], "summary": i["summary"]}
            for c in x["cards"]:
                big["card", str(c["id"]), "figure"] = c["figure"]
                for lang, i in c["i18n"].items():
                    short["card", f"{c['id']}/{lang}"] = {"front": i["front"], "back": i["back"]}
            for q in x["questions"]:
                for col in ("figure", "option_figures"):
                    big["question", str(q["id"]), col] = q[col]
                for lang, i in q["i18n"].items():
                    short["question", f"{q['id']}/{lang}"] = {**{k: i[k] for k in ("prompt", "options", "explanation")}, "correct_index": q["correct_index"]}
        return big, short

    def before(self, ctx, unit, pack):
        module, _, rev = unit.name.split("/")
        big, short = self.cdn(int(module), int(rev[1:]), pack.info["path"])
        cells = [json.loads(x) for x in pack.raw.decode("utf-8").split("\n")[:-1]]
        wrong = sum(1 for t, k, c, x in cells if (t, k, c) not in big or not same(big[t, k, c], json.loads(x)))
        mine = {(t, k): v for _, t, k, v in map(json.loads, self.short)}
        wrong += sum(1 for k in mine.keys() | short.keys() if k not in mine or k not in short or not same(mine[k], short[k]))
        if wrong:
            raise core.Check(f"{wrong} texts on Cloudflare are not equal to the database")

    # ------------------------------------------------------------ change and check
    def change(self, ctx, unit, pack):
        r = ctx.db.call("slim_lesson_change", ctx.token, self.name, unit.name, pack.info["rest"])
        if r.get("links") != pack.rows:
            raise core.Check("another number of texts changed than was archived")

    def after(self, ctx, step):
        c = ctx.db.call("slim_lesson_check", step["unit"])
        if not c["slim"] or c["links"] != step["rows"] or c["left"]:
            raise core.Check("the module is not slim after the change")
        if self.sums(ctx.archive_read(step["archive_key"], step["archive_sha"])) != (step["rows"], step["sum_lines"]):
            raise core.Check("the archive does not read back with the same rows")

    # ------------------------------------------------------------ undo
    def undo(self, ctx, step):
        unit, source = step["unit"], "archive"
        try:
            raw = ctx.archive_read(step["archive_key"], step["archive_sha"])
            rows = [json.loads(x) for x in raw.decode("utf-8").split("\n")[:-1]]
        except (core.Check, core.r2.StoreError, OSError):
            source = "Cloudflare lesson files"
            module, _, rev = unit.split("/")
            try:
                big, _ = self.cdn(int(module), int(rev[1:]), ctx.db.call("slim_lesson_check", unit)["path"])
            except OSError:
                raise core.Check("the archive and Cloudflare do not answer: try again later") from None
            rows = [[t, k, c, json.dumps(big.get((t, k, c)), ensure_ascii=False)] for t, k, c, _, _ in ctx.db.call("slim_lesson_links", unit)]
        first, part, size = True, [], 0
        for i, r in enumerate(rows):
            part.append(r)
            size += len(r[3])
            if size > SPLIT or i == len(rows) - 1:
                ctx.db.call("slim_lesson_put", ctx.token, unit, {"rows": part}, first)
                first, part, size = False, [], 0
        r = ctx.db.call("slim_lesson_restore", ctx.token, self.name, unit)
        return f"{unit}: {r['put_back']} texts are back (from the {source})"

    def prepare_copy(self, q):
        """rehearsal: every student studied today with build 22, and the big lesson update counts as done; the other gates look at the real copy"""
        q("insert into public.app_config (key, value) values ('v2_big_update', '\"done\"') on conflict (key) do update set value = excluded.value;")
        q("insert into public.kl_app_seen (user_id, day, build) select id, (now() at time zone 'Africa/Algiers')::date, 22 from public.profiles on conflict (user_id, day) do update set build = excluded.build;")


SKILL = Lessons("slim_lessons", "A new lessons", 40, "v2")
