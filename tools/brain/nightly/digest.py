"""Brain stage 4: the daily digest (advisor 19 Dec: "don't re-read 60 days every night").

One small gzip file per UTC upload day in the private bucket: brain/events/<day>/digest.json.gz (same folder as that
day's raw files, so the existing 60-day lifecycle rule brain-events-60d deletes it too; no new founder step).
It holds ONLY the fields the 4 models read, per event, as compact rows with an anonymous-id table:
  {"v": 1, "day": "YYYY-MM-DD", "files": n, "a": [anon, ...],
   "e": [[a_index, kind_index, module, item, b0, correct(1/0/-1), hint(0/1), time_ms, ts, day, minute], ...]}
Why rows and not pure totals: personal FSRS needs each student's review history and calibration needs each first
answer; totals cannot rebuild them. gzip makes a day ~10x smaller than its raw files, and the job reads 1 object per
day instead of one per upload. No user id, no name, nothing new: the same anonymous ids as the raw files.
"""

from __future__ import annotations

import gzip
import json

from .models import _KINDS

DIGEST_NAME = "digest.json.gz"
VERSION = 1


def encode(day_iso: str, events, files: int) -> bytes:
    """events: normalised events (models.normalise) of one upload day -> gzip bytes."""
    anons, idx, rows = [], {}, []
    for e in events:
        a = e["anon"]
        if a not in idx:
            idx[a] = len(anons)
            anons.append(a)
        c = e["correct"]
        rows.append([idx[a], _KINDS.index(e["kind"]), int(e["module"]), str(e["item"]), round(float(e["b0"]), 4),
                     -1 if c is None else (1 if c else 0), 1 if e["hint"] else 0,
                     int(e["time_ms"] or 0), round(float(e["ts"]), 3), int(e["day"]), int(e["minute"])])
    doc = {"v": VERSION, "day": day_iso, "files": int(files), "a": anons, "e": rows}
    return gzip.compress(json.dumps(doc, separators=(",", ":")).encode("utf-8"), mtime=0)


def decode(data: bytes, day_iso: str):
    """gzip bytes -> (normalised events, files) or None when the file is broken / of another day / version."""
    try:
        doc = json.loads(gzip.decompress(data).decode("utf-8"))
        if not isinstance(doc, dict) or doc.get("v") != VERSION or doc.get("day") != day_iso:
            return None
        anons = doc["a"]
        out = []
        for r in doc["e"]:
            ai, ki, mod, item, b0, c, h, tm, ts, day, minute = r
            out.append({"anon": anons[ai], "kind": _KINDS[ki], "item": str(item), "module": int(mod),
                        "b0": float(b0), "correct": None if c == -1 else bool(c), "hint": bool(h),
                        "time_ms": int(tm), "source": None, "ts": float(ts), "day": int(day), "minute": int(minute),
                        "_n": 1})
        return out, int(doc.get("files", 0))
    except (OSError, EOFError, ValueError, KeyError, TypeError, IndexError):
        return None
