"""Brain V1 stage 2: build the slim CDN files the app reads, from the content
repo's brain batches (READ ONLY there). Writes into --out only; nothing is
uploaded. Output, per subject (math phy chem svt hg philo eng ar fr):

  v2/brain/<subject>/ladder.json        skills{id: short_title, key_idea, hint,
                                        worked_example} + option_misconceptions
                                        {"<module>:<chapter>:<q_ref>": {opt: MC}}
  v2/brain/<subject>/bac_frequency.json copied as is
  v2/brain/<subject>/placement.json     copied as is
  v2/brain/misconceptions/<subject>.json copied as is

Usage (PowerShell):
  python tools/brain/make_brain_cdn.py --content C:\\kampuslink-content --out C:\\kampuslink-content\\_cdn_out
Then the content session uploads _cdn_out/v2/brain like v2/art.
"""
from __future__ import annotations

import argparse
import json
import re
from pathlib import Path

SUBJECTS = ["math", "phy", "chem", "svt", "hg", "philo", "eng", "ar", "fr"]
SKILL_KEYS = ("short_title", "key_idea", "hint", "worked_example")


def load(p: Path):
    return json.loads(p.read_text(encoding="utf-8"))


def write(p: Path, data) -> None:
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")


def build(content: Path, out: Path, tree: str = "v2") -> dict:
    src = content / tree / "brain"
    report = {}
    for subject in SUBJECTS:
        skills: dict = {}
        options: dict = {}
        batches = sorted(p for p in src.glob(f"{subject}_*.json") if re.fullmatch(rf"{subject}_[a-z]*\d+\.json", p.name))
        for b in batches:
            d = load(b)
            for sid, card in (d.get("skill_cards") or {}).items():
                slim = {k: card[k] for k in SKILL_KEYS if card.get(k)}
                if slim:
                    skills[sid] = slim
            chapters = d.get("modules") or {}
            for module, per_q in (d.get("option_misconceptions") or {}).items():
                chapter = chapters.get(module)
                if not chapter:
                    continue
                for q_ref, opts in per_q.items():
                    options[f"{module}:{chapter}:{q_ref}"] = {str(k): v for k, v in opts.items() if isinstance(v, str)}
        files = []
        if skills or options:
            write(out / tree / "brain" / subject / "ladder.json",
                  {"version": 1, "skills": skills, "option_misconceptions": options})
            files.append("ladder.json")
        for name in ("bac_frequency.json", "placement.json"):
            f = src / subject / name
            if f.exists():
                write(out / tree / "brain" / subject / name, load(f))
                files.append(name)
        mc = src / "misconceptions" / f"{subject}.json"
        if mc.exists():
            write(out / tree / "brain" / "misconceptions" / f"{subject}.json", load(mc))
            files.append(f"misconceptions/{subject}.json")
        report[subject] = {"batches": len(batches), "skills": len(skills), "options": len(options), "files": files}
    return report


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--content", required=True, type=Path)
    ap.add_argument("--out", required=True, type=Path)
    a = ap.parse_args()
    if not re.search(r"out", a.out.name, re.I) and a.out.resolve() == (a.content / "v2").resolve():
        raise SystemExit("--out must be an output folder, not the source tree")
    for s, r in build(a.content, a.out).items():
        print(f"{s:6} batches {r['batches']:3}  skills {r['skills']:4}  options {r['options']:5}  {', '.join(r['files'])}")


if __name__ == "__main__":
    main()
