#!/usr/bin/env python3
"""Prepares the big lesson update (SQL 280) once: exact changes, fingerprints before and after, the finished files for Cloudflare.
It does the real change on a throw-away local Postgres that holds the live lessons (saved exports) and writes down what came out.
Nothing is sent anywhere. The output holds right answers: keep it out of this public repo.
  python tools/v2auto/freeze.py --content C:/kampuslink-content --old-paths old_paths.json --out C:/kampuslink-content/_cdn_out/_v2auto
old_paths.json = {"3001": "v2/m/3001/11-....../manifest.json", ...} = content_v2_releases.cdn_path now.
Output: <module>.json (package for v2_update_load), files/<path> (upload with send.py), report.txt"""
import argparse
import contextlib
import hashlib
import io
import json
import os
import sys

import localdb as L

SUBJECT = {3001: "svt", 3011: "svt", 3002: "phy", 3012: "phy", 3003: "chem", 3005: "hg", 3007: "eng", 3014: "math", 3020: "philo"}
# The Daily 5 of TM and GE is made from 3020's own rows, 60 days ahead, with the option numbers of today. The server accepts old numbers for 14 days only,
# so the order of its QUESTIONS must stay. Its texts and card sets change like the others.
KEEP_ORDER = {3020}
dump = lambda o: json.dumps(o, ensure_ascii=False, separators=(",", ":"), sort_keys=True).encode()      # the form of v2_cdn_publish.py


class Saved:
    """The three reads the content tools do, answered from the saved exports instead of the live database."""

    def __init__(self, *_):
        pass

    def get(self, table, q):
        if table == "learn_questions":
            want = set(q["lesson_id"][4:-1].split(","))
            return [{"id": x["id"], "ref": x["ref"], "lesson_id": l["id"], "correct_index": x["correct_index"], "learn_question_i18n": [{"lang": g, **t} for g, t in x["i18n"].items()]}
                    for l in self.lessons() if str(l["id"]) in want for x in l["questions"]]
        m = int(q["module_id"][3:])
        self.m = m
        if table == "learn_lessons":
            return [{"id": l["id"], "chapter_ref": l["unit"]["ref"]} for l in self.lessons()]
        if table == "content_v2_items":
            return [{"ref": i["ref"], "slides": i["body"]["slides"]} for t in L.chapters(m)[1].values() for i in json.loads(t)["items"] if i["kind"] == "set"]
        raise SystemExit(f"unexpected read of {table}")

    def lessons(self):
        return [l for t in L.chapters(self.m)[1].values() for l in json.loads(t)["lessons"]]


def changes(content, m):
    """The payloads of the existing tools (fix_texts_live, reorder_live with the texts done), in dry mode."""
    sys.path.insert(0, os.path.join(content, "tools"))
    import cdn_publish as cp
    import fix_texts_live as ft
    import import_v2 as iv
    import reorder_live as rl
    os.environ.setdefault("KAMPUS_SERVICE_KEY", "not-used")
    cp.ask_missing, iv.Db, rl.OUT = (lambda *_: None), Saved, os.path.join(os.path.dirname(L.HERE), "v2auto", "_tmp")
    os.makedirs(rl.OUT, exist_ok=True)
    say, argv = io.StringIO(), sys.argv
    with contextlib.redirect_stdout(say):
        sys.argv = ["x", str(m)]
        ft.main()
    sys.argv = argv
    if "PROBLEMS 0" not in say.getvalue():
        raise SystemExit(f"{m} texts: {say.getvalue()[:600]}")
    t = json.load(open(os.path.join(rl.OUT, f"texts_{m}.json"), encoding="utf-8"))
    pay, n, bad = rl.check(str(m), Saved(), texts_done=True)
    # a question whose option texts were corrected on 25 Dec (SQL 231) is not in the old copy any more: it keeps its order
    if len(bad) > 3 or any("live options are not the ones in the backup" not in x for x in bad):
        raise SystemExit(f"{m} order: {len(bad)} problems, first: {bad[:3]}")
    kept = len(bad)
    if m in KEEP_ORDER:
        kept, pay["questions"] = kept + len(pay["questions"]), []
    summaries = []
    audit = json.load(open(os.path.join(content, "_cdn_out", "_audit26", f"res_v2_{m}.json"), encoding="utf-8"))
    for kind, ref, path, want, now in audit["text"]:
        if kind == "lesson" and path.endswith("/summary"):
            summaries.append({"chapter": ref.split("/")[1], "ref": ref, "lang": path.split("/")[1], "before": now, "after": want})
    return {"texts": t["texts"], "blocks": t["blocks"], "summaries": summaries, "questions": pay["questions"], "sets": pay["sets"]}, {**n, "order_kept": kept}


def ladder(content, m, pay):
    """What changes in v2/brain/<subject>/ladder.json: {question: {old, new}}. The numbers of the options move with the options."""
    s = SUBJECT[m]
    import urllib.request
    p = os.path.join(L.HERE, "_tmp", f"ladder_{s}.json")
    if not os.path.exists(p):
        r = urllib.request.Request(f"https://files.kampus-link.com/v2/brain/{s}/ladder.json", headers={"User-Agent": "Mozilla/5.0"})
        open(p, "wb").write(urllib.request.urlopen(r, timeout=60).read())
    have = json.load(open(p, encoding="utf-8"))["option_misconceptions"]
    truth = json.load(open(os.path.join(content, "_cdn_out", "_shuffle", "brain_option_misconceptions.json"), encoding="utf-8"))
    perms = {f"{m}:{q['chapter']}:{q['ref']}": q["perm"] for q in pay["questions"]}
    perms.update({f"{m}:{t['ref'].replace('/', ':', 1)}/s{x['i'] + 1}": x["perm"] for t in pay["sets"] for x in t["slides"]})
    out = {}
    for k, perm in perms.items():
        if k in have:
            new = dict(sorted((str(perm.index(int(i))), v) for i, v in have[k].items()))
            if k in truth and truth[k] != new:
                raise SystemExit(f"{k}: the brain file and the shuffle tool do not agree")
            if new != have[k]:
                out[k] = {"old": have[k], "new": new}
    return {"subject": s, "keys": out}


def main():
    a = argparse.ArgumentParser()
    for k in ("--content", "--old-paths", "--out"):
        a.add_argument(k, required=True)
    a = a.parse_args()
    old = {int(k): v for k, v in json.load(open(a.old_paths, encoding="utf-8")).items()}
    os.makedirs(a.out, exist_ok=True)
    report = open(os.path.join(a.out, "report.txt"), "w", encoding="utf-8", newline="\n")

    def say(*x):
        print(*x, flush=True)
        print(*x, file=report, flush=True)
    with L.server() as s:
        L.build(s.env, L.MODULES, old)
        L.psql(s.env, file=os.path.join(L.OWN, "280_V2_BIG_UPDATE.sql"))
        for place, m in enumerate(L.MODULES, 1):
            ix, texts = L.chapters(m)
            base = json.loads(L.psql(s.env, f"select public._v2u_print({m})")[0])
            if base != L.prints_of(s.env, m, texts):
                raise SystemExit(f"{m}: the local copy is not the live module")
            pay, n = changes(a.content, m)
            q = L.lit({"module_id": m, "v2": True, **pay})
            calls = [f"select public.{f}({q});" for f, on in (("content_fix_texts", pay["texts"] or pay["blocks"]), ("content_fix_summaries", pay["summaries"]),
                                                             ("content_reorder_options", pay["questions"] or pay["sets"])) if on]
            L.psql(s.env, "begin;" + "".join(calls) + "commit;")
            rev = int(L.psql(s.env, f"select rev from public.content_v2_releases where module_id = {m}")[0])
            new = json.loads(L.psql(s.env, f"select public._v2u_print({m})")[0])
            files, chapters, made = [], {}, {}
            for c in ix["chapters"]:
                made[c] = L.psql(s.env, f"select public._content_v2_chapter({m}, {L.pg.lit(c)}, {rev}, array['v2'])")[0]
                b = dump(json.loads(made[c]))
                sha = hashlib.sha256(b).hexdigest()
                chapters[c] = {"path": f"v2/b/{sha}.json", "bytes": len(b)}
                files.append({"path": f"v2/b/{sha}.json", "sha256": sha, "bytes": len(b), "_": b})
            man = dump({"schema": 1, "module_id": m, "rev": rev, "chapters": chapters})
            sha = hashlib.sha256(man).hexdigest()
            manifest = f"v2/m/{m}/{rev}-{sha[:16]}/manifest.json"
            files.append({"path": manifest, "sha256": sha, "bytes": len(man), "_": man})
            for f in files:
                p = os.path.join(a.out, "files", *f["path"].split("/"))
                os.makedirs(os.path.dirname(p), exist_ok=True)
                with open(p, "wb") as h:
                    h.write(f.pop("_"))
            # the finished files, read from the disk again, must be what the database will hold
            back = {c: open(os.path.join(a.out, "files", *x["path"].split("/")), encoding="utf-8").read() for c, x in chapters.items()}
            if L.prints_of(s.env, m, back) != new or any(json.loads(t)["rev"] != rev for t in back.values()):
                raise SystemExit(f"{m}: the files are not the lessons")
            body = {"module_id": m, "place": place, "base_rev": ix["rev"], "new_rev": rev, "base": base, "new": new, "payload": pay, "files": files,
                    "old_manifest": old[m], "manifest": manifest, "ladder": ladder(a.content, m, pay)}
            md5 = L.psql(s.env, f"select md5(({L.lit(body)})::text)")[0]
            with open(os.path.join(a.out, f"{m}.json"), "w", encoding="utf-8", newline="\n") as h:
                json.dump({"md5": md5, "body": body}, h, ensure_ascii=False)
            say(f"{m}: revision {ix['rev']} -> {rev}; texts {len(pay['texts'])}, notes out {len(pay['blocks'])}, summaries {len(pay['summaries'])}, questions re-ordered {len(pay['questions'])}, "
                f"card slides {sum(len(x['slides']) for x in pay['sets'])}; order kept on purpose {n['order_kept']}; chapters changed {sum(base[c] != new[c] for c in base)} of {len(base)}; "
                f"files {len(files)}, {sum(f['bytes'] for f in files) / 1e6:.1f} MB; brain keys {len(body['ladder']['keys'])}; package {md5}")
    say("FROZEN")


if __name__ == "__main__":
    main()
