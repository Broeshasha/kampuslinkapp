"""TEST1: the test video catalog from the video factory output (phase D, until the real catalog is published).

Reads C:\\fhemt-video-factory\\test1 (scripts/<id>.json = job + script, out/<id>.ar.mp4 + out/<id>.ar.json = timings)
and writes, in the ONE format of docs/claude/VIDEO_CATALOG_SCHEMA.md:
  C:\\kampuslink-content\\_cdn_out\\v2\\video\\_test\\TEST1\\<module>.json   (one per module, also_modules included)
  ...\\TEST1\\f\\<id>\\720.mp4   (the ARABIC mp4)   ...\\TEST1\\f\\<id>\\ar.vtt   (from the script's caption_ar + scene times)
Kinds: chapter -> chapter, key_idea -> skill (job.skill), mistake / mkt_* with a misconception -> mistake.
Misconception ids are checked against the brain files (v2/brain/misconceptions/*.json); a missing one is reported.
No 480p file (the test files are ~0.3 Mbit/s already): the catalog has no "sd", the phone streams 720.mp4.
No "qa" field (test set: shown without QA). Nothing is uploaded: the founder runs the printed line.

Usage: python tools/video/make_test_catalog.py [--factory C:\\fhemt-video-factory\\test1] [--out C:\\kampuslink-content\\_cdn_out]
"""
import argparse
import hashlib
import json
import re
import shutil
from pathlib import Path

BASE = "v2/video/_test/TEST1"
KINDS = {"chapter": "chapter", "key_idea": "skill", "skill": "skill", "mistake": "mistake"}


def vtt_time(s: float) -> str:
    m, sec = divmod(max(0.0, s), 60)
    return f"{int(m):02d}:{sec:06.3f}"


def make_vtt(script: dict, timing: dict) -> str:
    """One cue per scene: hook, scenes..., (end card has no caption). Times from the rendered file."""
    parts = [script.get("hook") or {}] + list(script.get("scenes") or [])
    cues = ["WEBVTT", ""]
    for i, scene in enumerate(parts):
        if i >= len(timing.get("scenes", [])):
            break
        text = (scene.get("caption_ar") or "").strip()
        if not text:
            continue
        t = timing["scenes"][i]
        cues += [f"{vtt_time(t['start'])} --> {vtt_time(t['start'] + t['dur'])}", text, ""]
    return "\n".join(cues)


def known_misconceptions(brain: Path) -> set[str]:
    ids: set[str] = set()
    for f in (brain / "misconceptions").glob("*.json"):
        ids |= set(re.findall(r'"(MC-[A-Z]+-\d+)"', f.read_text(encoding="utf-8")))
    return ids


def build(factory: Path, out: Path, brain: Path) -> tuple[dict[int, dict], list[str]]:
    known = known_misconceptions(brain)
    notes: list[str] = []
    cats: dict[int, dict] = {}
    order = json.loads((factory / "ids.json").read_text(encoding="utf-8"))
    for vid in order:
        doc = json.loads((factory / "scripts" / f"{vid}.json").read_text(encoding="utf-8"))
        job, script = doc["job"], doc["script"]
        timing = json.loads((factory / "out" / f"{vid}.ar.json").read_text(encoding="utf-8"))
        mp4 = factory / "out" / f"{vid}.ar.mp4"
        mc = job.get("misconception")
        kind = KINDS.get(job["kind"]) or ("mistake" if mc else None)
        if kind is None:
            notes.append(f"{vid}: kind {job['kind']} skipped")
            continue
        if mc and mc not in known:
            notes.append(f"{vid}: misconception {mc} is NOT in the brain files (Watch why can never show it)")
        folder = out / BASE / "f" / vid
        folder.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(mp4, folder / "720.mp4")
        (folder / "ar.vtt").write_text(make_vtt(script, timing), encoding="utf-8")
        ch = re.search(r"(\d+)", str(job.get("chapter") or ""))
        bac = job.get("bac_count")
        row = {
            "id": vid,
            "kind": kind,
            "chapter": int(ch.group(1)) if ch else None,
            "skill": job.get("skill"),
            "mc": mc if kind == "mistake" else None,
            "style": (script.get("styles") or [""])[0],
            "title": {k: v for k, v in (script.get("title") or {}).items() if k in ("ar", "fr", "en") and v},
            "dur": round(timing["seconds"]),
            "bac": round(min(1.0, bac / 15), 2) if isinstance(bac, (int, float)) else 0,
            "hd": f"{BASE}/f/{vid}/720.mp4",
            "cc": {"ar": f"{BASE}/f/{vid}/ar.vtt"},
            "sizes": {"hd": mp4.stat().st_size},
            "hash": {"hd": hashlib.sha256(mp4.read_bytes()).hexdigest()},
        }
        row = {k: v for k, v in row.items() if v is not None}
        modules = [int(job["module"])] + [int(m) for m in (job.get("also_modules") or [])]
        for m in modules:
            cats.setdefault(m, {"v": 1, "module": m, "videos": []})["videos"].append(row)
    (out / BASE).mkdir(parents=True, exist_ok=True)
    for m, c in cats.items():
        (out / BASE / f"{m}.json").write_text(json.dumps(c, ensure_ascii=False, indent=1), encoding="utf-8")
    return cats, notes


UPLOAD = (
    "cd C:\\kampuslink\\backend\\workers\\kl-brain; $root='C:\\kampuslink-content\\_cdn_out\\'; "
    "Get-ChildItem -Recurse -File \"$root\\v2\\video\\_test\\TEST1\" | ForEach-Object { "
    "$key = $_.FullName.Substring($root.Length).Replace('\\','/'); "
    "$type = @{'.mp4'='video/mp4'; '.vtt'='text/vtt; charset=utf-8'; '.json'='application/json'}[$_.Extension]; "
    "Write-Host $key; npx wrangler r2 object put \"kampuslink-uploads/$key\" --file $_.FullName --content-type $type --remote }"
)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--factory", type=Path, default=Path(r"C:\fhemt-video-factory\test1"))
    ap.add_argument("--out", type=Path, default=Path(r"C:\kampuslink-content\_cdn_out"))
    ap.add_argument("--brain", type=Path, default=Path(r"C:\kampuslink-content\_cdn_out\v2\brain"))
    a = ap.parse_args()
    cats, notes = build(a.factory, a.out, a.brain)
    for m, c in sorted(cats.items()):
        print(m, [f"{v['id']} ({v['kind']})" for v in c["videos"]])
    for n in notes:
        print("NOTE:", n)
    print("\nUpload (founder, PowerShell, one line):\n" + UPLOAD)


if __name__ == "__main__":
    main()
