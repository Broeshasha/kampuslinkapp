"""TEST1: a test video catalog from 9 local mp4 files (phase D, until the real catalog is published).

Usage (PowerShell):
  python tools/video/make_test_catalog.py --videos C:\\path\\to\\9_mp4_files --module 3013 [--module 3012 ...]
         [--skill chem.c1.s1] [--mc chem_mc_1]

Writes C:\\kampuslink-content\\_cdn_out\\v2\\video\\_test\\TEST1\\ :
  <module>.json            one catalog per module (the 9 videos spread over the modules)
  f/t1-<n>/720.mp4 (+ 480.mp4 = the same file unless a "<name>_480.mp4" sits next to it)
  f/t1-<n>/ar.vtt          a 2-line test caption (so captions can be checked on the phone)
Kinds: videos 1-3 = chapter videos (chapters 1, 2, 3), 4-7 = skill videos, 8-9 = mistake videos (--mc).
The test build reads them with --dart-define=FHEMT_VIDEO_PATH=v2/video/_test/TEST1
Upload: the printed wrangler loop (founder, bucket kampuslink-uploads). Nothing here uploads by itself.
"""
import argparse
import json
import shutil
from pathlib import Path

OUT = Path(r"C:\kampuslink-content\_cdn_out")
BASE = "v2/video/_test/TEST1"
STYLES = ["board", "animation", "experiment"]


def build(videos: list[Path], modules: list[int], skill: str | None, mc: str | None, out: Path = OUT) -> dict[int, dict]:
    if len(videos) < 1:
        raise SystemExit("no mp4 files found")
    cats: dict[int, dict] = {m: {"v": 1, "module": m, "videos": []} for m in modules}
    for i, src in enumerate(sorted(videos)[:9], start=1):
        vid = f"t1-{i}"
        m = modules[(i - 1) % len(modules)]
        folder = out / BASE / "f" / vid
        folder.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(src, folder / "720.mp4")
        lite = src.with_name(src.stem + "_480.mp4")
        shutil.copyfile(lite if lite.exists() else src, folder / "480.mp4")
        (folder / "ar.vtt").write_text(
            "WEBVTT\n\n00:00.000 --> 00:04.000\nفيديو تجريبي رقم %d\n\n00:04.000 --> 00:08.000\nTEST1 video %d\n" % (i, i),
            encoding="utf-8",
        )
        kind = "chapter" if i <= 3 else ("skill" if i <= 7 else "mistake")
        row = {
            "id": vid,
            "kind": kind,
            "style": STYLES[i % len(STYLES)],
            "title": {"ar": f"فيديو تجريبي {i}", "fr": f"Vidéo test {i}", "en": f"Test video {i}"},
            "dur": 30,
            "bac": round(1 - i / 10, 2),
            "hd": f"{BASE}/f/{vid}/720.mp4",
            "sd": f"{BASE}/f/{vid}/480.mp4",
            "cc": {"ar": f"{BASE}/f/{vid}/ar.vtt"},
        }
        if kind == "chapter":
            row["chapter"] = i
        else:
            row["chapter"] = 1
        if skill:
            row["skill"] = skill
        if kind == "mistake":
            row["mc"] = mc or "test_mc"
        cats[m]["videos"].append(row)
    for m, c in cats.items():
        (out / BASE).mkdir(parents=True, exist_ok=True)
        (out / BASE / f"{m}.json").write_text(json.dumps(c, ensure_ascii=False, indent=1), encoding="utf-8")
    return cats


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--videos", required=True, type=Path)
    ap.add_argument("--module", type=int, action="append", required=True)
    ap.add_argument("--skill")
    ap.add_argument("--mc")
    a = ap.parse_args()
    files = [p for p in a.videos.glob("*.mp4") if not p.stem.endswith("_480")]
    cats = build(files, a.module, a.skill, a.mc)
    print("written:", {m: len(c["videos"]) for m, c in cats.items()})
    print("Upload (founder, PowerShell, one line):")
    print(
        "cd C:\\kampuslink\\backend\\workers\\kl-brain; $root='C:\\kampuslink-content\\_cdn_out\\'; "
        "Get-ChildItem -Recurse -File \"$root\\v2\\video\\_test\\TEST1\" | ForEach-Object { "
        "$key = $_.FullName.Substring($root.Length).Replace('\\','/'); Write-Host $key; "
        "npx wrangler r2 object put \"kampuslink-uploads/$key\" --file $_.FullName --remote }"
    )


if __name__ == "__main__":
    main()
