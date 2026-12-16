"""Advisor bundle: one markdown file, sections in run order; each section = purpose, expected result, rollback NAME
(not embedded: rollbacks are never run by the founder), then the RUN and TEST files embedded byte-for-byte.

    python tools/sqlgen/make_bundle.py <out.md> <spec.json>
spec.json: {"header": "<markdown>", "sections": [{"title", "purpose", "expected", "rollback", "files": [paths]}]}
The script checks each embedded block equals its file.
"""
import json
import sys
from pathlib import Path

out, spec = Path(sys.argv[1]), json.loads(Path(sys.argv[2]).read_text(encoding="utf-8"))
parts = [spec["header"].rstrip("\n").encode() + b"\n"]
files = []
for i, s in enumerate(spec["sections"], 1):
    parts.append(f"\n---\n\n# STEP {i}: {s['title']}\n\n**Purpose:** {s['purpose']}\n\n"
                 f"**Expected result:** {s['expected']}\n\n**Rollback (NOT to be run, kept in the repo):** "
                 f"`{s['rollback']}`\n".encode())
    for p in s["files"]:
        f = Path(p)
        data = f.read_bytes()
        files.append(f)
        parts.append(b"\n## " + f.name.encode() + b"\n\n```sql\n" + data + (b"" if data.endswith(b"\n") else b"\n") + b"```\n")
out.write_bytes(b"".join(parts))
text = out.read_bytes()
for f in files:
    assert f.read_bytes() in text, f"{f} not embedded byte-for-byte"
print(f"{out}: {len(spec['sections'])} steps, {len(files)} files embedded byte-for-byte, {len(text)//1024} kB")
