"""Advisor pack: a header (markdown) + SQL files embedded byte-for-byte (no edits, CRLF/LF kept).

    python tools/sqlgen/make_advisor.py <out.md> <header.md> <file.sql> [<file.sql> ...]
A file whose name has ROLLBACK is titled "(only if asked)". The script checks each embedded block equals the file.
"""
import sys
from pathlib import Path

out, header, files = Path(sys.argv[1]), Path(sys.argv[2]), [Path(p) for p in sys.argv[3:]]
parts = [header.read_bytes().rstrip(b"\r\n") + b"\n"]
for f in files:
    data = f.read_bytes()
    title = f.name + (" (only if asked)" if "ROLLBACK" in f.name else "")
    parts.append(b"\n## " + title.encode() + b"\n\n```sql\n" + data + (b"" if data.endswith(b"\n") else b"\n") + b"```\n")
out.write_bytes(b"".join(parts))
text = out.read_bytes()
for f in files:
    assert f.read_bytes() in text, f"{f} not embedded byte-for-byte"
print(f"{out}: {len(files)} files embedded byte-for-byte")
