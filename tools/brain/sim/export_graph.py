"""Exports ONE real module's skill graph + item metadata from the content repo (READ ONLY) for the simulator.

Run: python tools/brain/sim/export_graph.py [--content C:/kampuslink-content] [--module 3013]
Writes tools/brain/sim/data/module_<id>.json: ids and numbers only (no lesson text; "tf" marks true/false questions), so the simulator runs without
the content repo. Sources (content repo, never written):
  v2/skills/<module>/chapter_NN.json          skills, prerequisites, order
  v2/out/<module>/chapter_NN/extras.json      questions + flash cards (skill_id, difficulty)
  v2/brain/<subject>_chNN.json                item_meta (expected_time_s), option misconceptions, template instances
  v2/brain/<subject>/bac_frequency.json       bac count / points per skill
  v2/brain/<subject>/placement.json           placement bank (ids, skill, difficulty)
"""

import argparse
import glob
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))


def lj(p):
    with open(p, encoding="utf-8") as f:
        return json.load(f)


def tpl_expected_time(difficulty):
    # BRAIN_DATA_SCHEMA.md 2: mcq base 20 s x (1 / 1.8 / 3) + ~8 s reading, rounded to 5 s
    raw = 20 * {1: 1.0, 2: 1.8, 3: 3.0}.get(difficulty, 1.8) + 8
    return int(5 * int(raw / 5 + 0.5))


def export(content, module):
    v2 = os.path.join(content, "v2")
    skills, chapters = [], []
    for f in sorted(glob.glob(os.path.join(v2, "skills", str(module), "chapter_*.json"))):
        d = lj(f)
        chapters.append({"chapter": d["chapter"], "batch": d.get("batch")})
        for s in d["skills"]:
            skills.append({"id": s["skill_id"], "chapter": d["chapter"], "order": s.get("order") or 0,
                           "prereqs": s.get("prerequisites") or [], "bac_priority": s.get("bac_priority")})
    known = {s["id"] for s in skills}
    subject = None
    items = []
    for ch in chapters:
        batch = lj(os.path.join(v2, "brain", ch["batch"] + ".json"))
        subject = batch.get("subject", subject)
        meta = batch.get("item_meta", {})
        omc = batch.get("option_misconceptions", {}).get(str(module), {})
        ex = lj(os.path.join(v2, "out", str(module), ch["chapter"], "extras.json"))
        for q in ex.get("questions", []):
            if q.get("skill_id") not in known:
                continue
            m = meta.get(f"{module}/{q['id']}", {})
            items.append({"id": f"{ch['chapter']}/{q['id']}", "kind": "q", "skill": q["skill_id"],
                          "difficulty": q.get("difficulty") or 2, "expected_time_s": m.get("expected_time_s") or 30,
                          "mc": {k: v for k, v in (omc.get(q["id"]) or {}).items() if v},
                          **({"tf": True} if (q.get("qtype") or q.get("type")) == "true_false" else {})})
        for c in ex.get("cards", []):
            if c.get("skill_id") not in known:
                continue
            m = meta.get(f"{module}/{c['id']}", {})
            items.append({"id": f"{ch['chapter']}/{c['id']}", "kind": "card", "skill": c["skill_id"],
                          "difficulty": c.get("difficulty") or 2, "expected_time_s": m.get("expected_time_s") or 12})
        for t in batch.get("templates", []):
            if t.get("skill_id") not in known:
                continue
            for i, inst in enumerate(t.get("instances", [])):
                items.append({"id": f"{t['template_id']}#{i}", "kind": "q", "skill": t["skill_id"],
                              "difficulty": t.get("difficulty") or 2,
                              "expected_time_s": tpl_expected_time(t.get("difficulty")),
                              "mc": {k: v for k, v in (inst.get("option_misconceptions") or {}).items() if v}})
    sub_dir = os.path.join(v2, "brain", subject)
    freq = lj(os.path.join(sub_dir, "bac_frequency.json")).get("skills", {})
    bac = {k: {"count": v.get("count", 0), "points": v.get("points", 0)} for k, v in freq.items() if k in known}
    placement = []
    pl_path = os.path.join(sub_dir, "placement.json")
    if os.path.isfile(pl_path):
        for c in lj(pl_path).get("clusters", []):
            for q in c.get("questions", []):
                placement.append({"id": q["id"], "cluster": c["cluster_id"], "skill": q.get("skill_id"),
                                  "difficulty": q.get("difficulty") or 2})
    return {"source": f"content repo v2, module {module} ({subject}), exported for tools/brain/sim (ids only)",
            "module": module, "subject": subject, "chapters": [c["chapter"] for c in chapters],
            "skills": skills, "items": items, "bac_frequency": bac, "placement": placement}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--content", default="C:/kampuslink-content")
    ap.add_argument("--module", type=int, default=3013)
    a = ap.parse_args()
    g = export(a.content, a.module)
    out = os.path.join(HERE, "data", f"module_{a.module}.json")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        json.dump(g, f, separators=(",", ":"), ensure_ascii=False)
        f.write("\n")
    kinds = {}
    for it in g["items"]:
        kinds[it["kind"]] = kinds.get(it["kind"], 0) + 1
    print(f"{out}: {len(g['skills'])} skills, items {kinds}, bac {len(g['bac_frequency'])}, "
          f"placement {len(g['placement'])}")


if __name__ == "__main__":
    main()
